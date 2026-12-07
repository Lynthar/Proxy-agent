#!/usr/bin/env bash
# 库加载不得探测宿主、联网或进入 doctor/菜单；配置函数由调用方显式执行。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/blocked" "$WORK/complete" "$WORK/incomplete/lib"
cp "$ROOT/install.sh" "$WORK/complete/"
cp -r "$ROOT/lib" "$ROOT/shell" "$WORK/complete/"
cp "$ROOT/install.sh" "$WORK/incomplete/"
cp "$ROOT/lib/constants.sh" "$WORK/incomplete/lib/"
cat > "$WORK/blocked/command" <<'SH'
#!/usr/bin/env bash
printf '%s %s\n' "${0##*/}" "$(umask)" >> "$LIBRARY_TEST_CALLS"
exit 87
SH
chmod 755 "$WORK/blocked/command"
for cmd in curl wget uname find systemctl id; do
    ln -s command "$WORK/blocked/$cmd"
done
export LIBRARY_TEST_CALLS="$WORK/calls"
# 下一行起 PATH 上的 find 是桩，deployed 查残留要用真的
REAL_FIND="$(command -v find)"
export PATH="$WORK/blocked:$PATH"

for arg in '' doctor --dry-run RenewTLS; do
    output="$(PROXY_AGENT_DIR="$WORK/output" bash -s -- "$WORK/complete/install.sh" "$arg" <<'SH'
set -eo pipefail
currentClients=preserved
trap 'printf "caller-trap\n"' EXIT
umask 077
# shellcheck source=/dev/null
source "$1" "$2"
[[ "$(umask)" == 0077 ]]
[[ "$currentClients" == preserved ]]
[[ "$XRAY_CONF_DIR" == "$PROXY_AGENT_DIR/xray/conf" ]]
[[ "$_SCRIPT_OWN_LIB" == 1 && -z "${_LIB_DIR:-}" ]]
declare -F initXrayConfig initSingBoxConfig initVar >/dev/null
initVar
[[ -z "$currentClients" ]]
printf 'loaded\n'
SH
    )"
    [[ "$output" == $'loaded\ncaller-trap' ]]
    [[ ! -e "$WORK/output" && ! -e "$LIBRARY_TEST_CALLS" ]]
done

for noBootstrap in '' 1; do
    if PROXY_AGENT_DIR="$WORK/output" PROXY_AGENT_NO_BOOTSTRAP="$noBootstrap" \
        bash -c 'source "$1"' _ "$WORK/incomplete/install.sh" \
        > "$WORK/failure.out" 2> "$WORK/failure.err"; then
        echo 'incomplete source unexpectedly loaded' >&2
        exit 1
    fi
    [[ ! -s "$WORK/failure.out" && ! -e "$LIBRARY_TEST_CALLS" ]]
    [[ "$(cat "$WORK/failure.err")" == '[Proxy-agent] source requires a complete local lib/ directory.' ]]
    [[ -f "$WORK/incomplete/lib/constants.sh" && ! -e "$WORK/output" ]]
done

cp -R "$WORK/complete" "$WORK/damaged"
constants="$WORK/damaged/lib/constants.sh"
badLoads=()
for damage in empty truncated XRAY_DIR SINGBOX_DIR TLS_DIR SUBSCRIBE_DIR SUBSCRIBE_LOCAL_DIR; do
    case "$damage" in
        empty) : > "$constants" ;;
        truncated) sed '/^readonly TLS_PORT_POOL=/,$d' "$ROOT/lib/constants.sh" > "$constants" ;;
        *) sed "s/^readonly ${damage}=.*/readonly ${damage}=\"\"/" "$ROOT/lib/constants.sh" > "$constants" ;;
    esac
    if ! PROXY_AGENT_DIR="$WORK/output" bash -c 'source "$1"; echo "source rc=$?"' _ "$WORK/damaged/install.sh" \
        > "$WORK/failure.out" 2> "$WORK/failure.err" || [[ "$(cat "$WORK/failure.out")" != 'source rc=1' ]] ||
        ! grep -Eq 'complete local lib/|\[FATAL\].*constants\.sh' "$WORK/failure.err"; then
        badLoads+=("$damage")
    fi
done
if ((${#badLoads[@]})); then
    echo "source did not reject damaged constants.sh: ${badLoads[*]}" >&2
    exit 1
fi
[[ ! -e "$LIBRARY_TEST_CALLS" && ! -e "$WORK/output" ]]
# 直接执行时自举的提示要分得出「整个 lib/ 不在」与「缺了几个」；curl、wget 是立刻失败的桩，自举失败后模块自检以 1 退出
mkdir -p "$WORK/nolib"
cp "$ROOT/install.sh" "$WORK/nolib/"
for case in incomplete nolib; do
    if (umask 077; LIBRARY_TEST_CALLS="$WORK/calls-$case" PROXY_AGENT_DIR="$WORK/output" \
        bash "$WORK/$case/install.sh" </dev/null >/dev/null 2>"$WORK/boot-$case.err"); then
        echo "$case install.sh unexpectedly ran" >&2
        exit 1
    fi
done
missing='i18n.sh utils.sh json-utils.sh system-detect.sh protocol-registry.sh carpool.sh topo.sh'
if ! grep -qF "[bootstrap] lib/ 缺 7 个模块（${missing}）" "$WORK/boot-incomplete.err" \
    || grep -qF 'lib/ 不存在' "$WORK/boot-incomplete.err"; then
    echo 'bootstrap with a partial lib/ should name the missing modules' >&2
    cat "$WORK/boot-incomplete.err" >&2
    exit 1
fi
if ! grep -qF '[bootstrap] lib/ 不存在' "$WORK/boot-nolib.err"; then
    echo 'bootstrap without lib/ should say it does not exist' >&2
    cat "$WORK/boot-nolib.err" >&2
    exit 1
fi
# 已装机器上只重新下了一份 install.sh（同级没有 lib/）：安装根里的 lib 是上次装的，当成过期重新自举；拉不到才沿用它
mkdir -p "$WORK/stale" "$WORK/installed"
cp "$ROOT/install.sh" "$WORK/stale/"
cp -r "$ROOT/lib" "$WORK/installed/"
(LIBRARY_TEST_CALLS="$WORK/calls-stale" PROXY_AGENT_DIR="$WORK/installed" \
    bash "$WORK/stale/install.sh" </dev/null >/dev/null 2>"$WORK/boot-stale.err") || true
if ! grep -qF '来自上次安装' "$WORK/boot-stale.err" || ! grep -qF '[bootstrap] 没拉到，沿用' "$WORK/boot-stale.err" \
    || grep -qF '[FATAL]' "$WORK/boot-stale.err"; then
    echo 'a lone install.sh next to an installed root should re-bootstrap, and fall back to the installed lib/ when offline' >&2
    cat "$WORK/boot-stale.err" >&2
    exit 1
fi
# 沿用的那份 lib 没有退出守卫（比这份脚本旧）：带着它跑，装机中途退出时停掉的服务没人拉回，自检要拦下并点名
mkdir -p "$WORK/installed-old"
cp -r "$ROOT/lib" "$WORK/installed-old/"
sed -i '/^exitGuardPush() {/,/^}/d' "$WORK/installed-old/lib/utils.sh"
if (LIBRARY_TEST_CALLS="$WORK/calls-stale-old" PROXY_AGENT_DIR="$WORK/installed-old" \
    bash "$WORK/stale/install.sh" </dev/null >/dev/null 2>"$WORK/boot-stale-old.err"); then
    echo 'install.sh unexpectedly ran on an installed lib/ that has no exit guard' >&2
    exit 1
fi
if ! grep -F '[FATAL]' "$WORK/boot-stale-old.err" | grep -qF 'exitGuardPush'; then
    echo 'an installed lib/ without the exit guard must be fatal and named' >&2
    cat "$WORK/boot-stale-old.err" >&2
    exit 1
fi
# 从安装根自己跑（pasly）不算过期，不联网
cp "$ROOT/install.sh" "$WORK/installed/"
(LIBRARY_TEST_CALLS="$WORK/calls-own" PROXY_AGENT_DIR="$WORK/installed" \
    bash "$WORK/installed/install.sh" </dev/null >/dev/null 2>"$WORK/boot-own.err") || true
if grep -qF '[bootstrap]' "$WORK/boot-own.err"; then
    echo 'install.sh run from its own install root must not bootstrap' >&2
    cat "$WORK/boot-own.err" >&2
    exit 1
fi
# 拉得到时：最新 release 的 lib_bundle 校验 SHA256 后整套部署到安装根。curl 换成从本地目录取文件的桩，只认 releases/latest/download 下的地址
mkdir -p "$WORK/site" "$WORK/served"
(cd "$ROOT" && tar -czf "$WORK/site/lib_bundle.tar.gz" lib shell/lang VERSION)
(cd "$WORK/site" && sha256sum lib_bundle.tar.gz > lib_bundle.tar.gz.sha256)
cat > "$WORK/served/curl" <<'SH'
#!/usr/bin/env bash
while [[ $# -gt 0 ]]; do case "$1" in -o) out=$2; shift 2 ;; --connect-timeout | -m) shift 2 ;; -*) shift ;; *) url=$1; shift ;; esac; done
[[ "$url" == https://github.com/Lynthar/Proxy-agent/releases/latest/download/* && -f "$LIBRARY_TEST_SITE/${url##*/}" ]] || exit 22
cp "$LIBRARY_TEST_SITE/${url##*/}" "$out"
SH
chmod 755 "$WORK/served/curl"
# deployed DIR → DIR 里的 lib/、shell/lang/、VERSION 与这棵树逐个相同，没有落地用的中间文件
deployed() {
    diff -r "$ROOT/lib" "$1/lib" >/dev/null && diff -r "$ROOT/shell/lang" "$1/shell/lang" >/dev/null && cmp -s "$ROOT/VERSION" "$1/VERSION" \
        && [[ -z "$("$REAL_FIND" "$1" -name '*.new' -o -name '*.old')" ]]
}
(LIBRARY_TEST_SITE="$WORK/site" PATH="$WORK/served:$PATH" PROXY_AGENT_DIR="$WORK/fresh" \
    bash "$WORK/nolib/install.sh" </dev/null >/dev/null 2>"$WORK/boot-fresh.err") || true
if ! grep -qF '[bootstrap] 拉取完成' "$WORK/boot-fresh.err" || grep -qF '[FATAL]' "$WORK/boot-fresh.err" || ! deployed "$WORK/fresh"; then
    echo 'bootstrap should deploy the verified bundle into a fresh install root' >&2
    cat "$WORK/boot-fresh.err" >&2
    exit 1
fi
# 零字节模块语法合法，直接执行时也要从校验过的包补齐。
cp -R "$WORK/complete" "$WORK/empty-module"
: > "$WORK/empty-module/lib/i18n.sh"
(LIBRARY_TEST_SITE="$WORK/site" PATH="$WORK/served:$PATH" PROXY_AGENT_DIR="$WORK/empty-module" \
    bash "$WORK/empty-module/install.sh" unknown </dev/null >/dev/null 2>"$WORK/boot-empty.err") || true
if ! deployed "$WORK/empty-module"; then
    echo 'bootstrap did not replace the empty i18n module' >&2
    cat "$WORK/boot-empty.err" >&2
    exit 1
fi
# 已装机器上的那份：lib 整个换成 release 的，上个版本留下、这版没有的模块不留
mkdir -p "$WORK/stale2" "$WORK/installed2/lib"
cp "$ROOT/install.sh" "$WORK/stale2/"
cp "$ROOT/lib/"*.sh "$WORK/installed2/lib/"
echo '# gone in this version' > "$WORK/installed2/lib/retired.sh"
echo '# an older utils' > "$WORK/installed2/lib/utils.sh"
(LIBRARY_TEST_SITE="$WORK/site" PATH="$WORK/served:$PATH" PROXY_AGENT_DIR="$WORK/installed2" \
    bash "$WORK/stale2/install.sh" </dev/null >/dev/null 2>"$WORK/boot-stale2.err") || true
if ! grep -qF '来自上次安装' "$WORK/boot-stale2.err" || ! grep -qF '[bootstrap] 拉取完成' "$WORK/boot-stale2.err" || ! deployed "$WORK/installed2"; then
    echo 'a lone install.sh next to an installed root should replace its lib/ with the release bundle' >&2
    cat "$WORK/boot-stale2.err" >&2
    exit 1
fi
# 那份脚本和拉到的 lib 同一次落地：进菜单之前就退出的入口（doctor）跑完，安装根里不能是上次装的脚本配新 lib
mkdir -p "$WORK/stale3" "$WORK/installed3/lib"
cp "$ROOT/install.sh" "$WORK/stale3/"
cp "$ROOT/lib/"*.sh "$WORK/installed3/lib/"
echo '# the script from the last install' > "$WORK/installed3/install.sh"
(LIBRARY_TEST_SITE="$WORK/site" PATH="$WORK/served:$PATH" PROXY_AGENT_DIR="$WORK/installed3" \
    bash "$WORK/stale3/install.sh" doctor </dev/null >/dev/null 2>"$WORK/boot-stale3.err") || true
if ! deployed "$WORK/installed3" || ! cmp -s "$ROOT/install.sh" "$WORK/installed3/install.sh"; then
    echo 'a lone install.sh that re-bootstraps an installed root should land itself together with the lib/' >&2
    cat "$WORK/boot-stale3.err" >&2
    exit 1
fi
# 包被改过（SHA256 对不上）：一个文件都不部署
echo tampered >> "$WORK/site/lib_bundle.tar.gz"
(LIBRARY_TEST_SITE="$WORK/site" PATH="$WORK/served:$PATH" PROXY_AGENT_DIR="$WORK/fresh2" \
    bash "$WORK/nolib/install.sh" </dev/null >/dev/null 2>"$WORK/boot-bad.err") || true
if ! grep -qF 'SHA256' "$WORK/boot-bad.err" || grep -qF '[bootstrap] 拉取完成' "$WORK/boot-bad.err" || [[ -e "$WORK/fresh2/lib" ]]; then
    echo 'a bundle that fails its SHA256 must not be deployed' >&2
    cat "$WORK/boot-bad.err" >&2
    exit 1
fi
# 安装根里某个模块坏了又拉不到：坏文件被删、这次没加载，不能往下跑。这三个模块没有函数在自检清单里，
# 少了 constants.sh 整套路径常量是空的。用只读的 doctor 入口：检查失效时这一条跑下去也不写盘
mkdir -p "$WORK/broken"
cp "$ROOT/install.sh" "$WORK/broken/"
for module in constants i18n system-detect; do
    rm -rf "$WORK/broken/lib" "$WORK/broken/shell"
    cp -r "$ROOT/lib" "$ROOT/shell" "$WORK/broken/"
    echo 'if then' > "$WORK/broken/lib/$module.sh"
    if (PROXY_AGENT_DIR="$WORK/broken" bash "$WORK/broken/install.sh" doctor </dev/null >/dev/null 2>"$WORK/boot-broken.err"); then
        echo "install.sh ran without lib/$module.sh" >&2
        exit 1
    fi
    if ! grep -F '[FATAL]' "$WORK/boot-broken.err" | grep -qF "$module.sh"; then
        echo "a module that could not be loaded ($module.sh) must be fatal and named" >&2
        cat "$WORK/boot-broken.err" >&2
        exit 1
    fi
done
# 直接执行时统一成 umask 022（root 的 umask 严时 nginx 读不到新建的订阅），子进程看到的就是它
if [[ ! -s "$WORK/calls-nolib" ]] || awk '$2 != "0022"' "$WORK/calls-nolib" | grep -q .; then
    echo 'executed install.sh should run with umask 022' >&2
    cat "$WORK/calls-nolib" >&2
    exit 1
fi
echo '27 library loading cases passed'
