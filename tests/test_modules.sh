#!/usr/bin/env bash
# ============================================================================
# test_modules.sh - lib/ 模块单元测试。跑法: bash tests/test_modules.sh
# ============================================================================

# 注意: 不使用 set -e，以便所有测试都能运行

# 测试计数器
TESTS_PASSED=0
TESTS_FAILED=0

# 颜色
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# 测试辅助函数
assert_equals() {
    local expected="$1"
    local actual="$2"
    local message="$3"

    if [[ "${expected}" == "${actual}" ]]; then
        echo -e "${GREEN}✓${NC} ${message}"
        ((TESTS_PASSED++))
    else
        echo -e "${RED}✗${NC} ${message}"
        echo -e "  Expected: ${expected}"
        echo -e "  Actual: ${actual}"
        ((TESTS_FAILED++))
    fi
}

assert_not_empty() {
    local value="$1"
    local message="$2"

    if [[ -n "${value}" ]]; then
        echo -e "${GREEN}✓${NC} ${message}"
        ((TESTS_PASSED++))
    else
        echo -e "${RED}✗${NC} ${message} (value is empty)"
        ((TESTS_FAILED++))
    fi
}

assert_empty() {
    local value="$1"
    local message="$2"

    if [[ -z "${value}" ]]; then
        echo -e "${GREEN}✓${NC} ${message}"
        ((TESTS_PASSED++))
    else
        echo -e "${RED}✗${NC} ${message} (expected empty, got: ${value})"
        ((TESTS_FAILED++))
    fi
}

assert_true() {
    local condition="$1"
    local message="$2"

    if eval "${condition}"; then
        echo -e "${GREEN}✓${NC} ${message}"
        ((TESTS_PASSED++))
    else
        echo -e "${RED}✗${NC} ${message}"
        ((TESTS_FAILED++))
    fi
}

# 切换到项目根目录
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "${SCRIPT_DIR}")"
cd "${PROJECT_ROOT}"

echo "=============================================="
echo "Proxy-agent 模块单元测试"
echo "=============================================="
echo ""

# ============================================================================
# 测试模块加载
# ============================================================================

echo -e "${YELLOW}=== 测试模块加载 ===${NC}"

# 测试 constants.sh 加载
source lib/constants.sh
assert_not_empty "${_CONSTANTS_LOADED}" "constants.sh 模块加载成功"

# 测试 utils.sh 加载
source lib/utils.sh
assert_not_empty "${_UTILS_LOADED}" "utils.sh 模块加载成功"

# 测试 json-utils.sh 加载
source lib/json-utils.sh
assert_not_empty "${_JSON_UTILS_LOADED}" "json-utils.sh 模块加载成功"

# 测试 protocol-registry.sh 加载
source lib/protocol-registry.sh
assert_not_empty "${_PROTOCOL_REGISTRY_LOADED}" "protocol-registry.sh 模块加载成功"

# 测试 system-detect.sh 加载
source lib/system-detect.sh
assert_not_empty "${_SYSTEM_DETECT_LOADED}" "system-detect.sh 模块加载成功"

echo ""

# ============================================================================
# 测试 utils.sh 函数
# ============================================================================

echo -e "${YELLOW}=== 测试 utils.sh 函数 ===${NC}"

# 测试 randomNum
num=$(randomNum 100 200)
assert_true "[[ ${num} -ge 100 && ${num} -le 200 ]]" "randomNum(100, 200) 生成有效数字: ${num}"

# 测试 randomPort
port=$(randomPort)
assert_true "[[ ${port} -ge 10000 && ${port} -le 30000 ]]" "randomPort() 生成有效端口: ${port}"

for port in 443 65535; do
    assert_true 'isValidPort "${port}"' "isValidPort：接受 ${port}"
done
for port in 0 08 0443 65536 18446744073709551616 '' ' 443' '443 '; do
    isValidPort "${port}"
    assert_equals "1" "$?" "isValidPort：拒绝 [${port}]"
done

# 测试 portListed / firstFreePort
assert_true 'portListed 443 "8443 443"' "portListed: 空格分隔的列表里找得到"
assert_true "portListed 443 \$'8443\\n443'" "portListed: 换行分隔也认"
assert_true '! portListed 44 "443 8443"' "portListed: 不按子串匹配"
assert_true '! portListed "" "443  8443"' "portListed: 空端口永远不算在列表里"
assert_equals "8443" "$(firstFreePort "443" 443 8443 2053)" "firstFreePort: 跳过已占的，取第一个空闲的"
assert_equals "443" "$(firstFreePort "" 443 8443)" "firstFreePort: 没有占用时取第一个"
assert_true '! firstFreePort "443 8443" 443 8443 >/dev/null' "firstFreePort: 全被占返回 1"

# 测试 trim
trimmed=$(trim "  hello  ")
assert_equals "hello" "${trimmed}" "trim() 去除空格"

# 测试 alignColumns：按显示宽度对齐（中文、全角算 2 列，其他非 ASCII 算 1 列），末列不补空格
assert_equals "$(printf '成员%9s已用%6s状态\nalice%8s0 B%7s正常\nlonger-name  12.5 GiB  未纳入拼车' '' '' '' '')" \
    "$(printf '成员\t已用\t状态\nalice\t0 B\t正常\nlonger-name\t12.5 GiB\t未纳入拼车\n' | alignColumns)" \
    "alignColumns: 中文表头与 ASCII 数据按显示宽度对齐，列宽取该列最宽的"
assert_equals "$(printf '（a  x\nabc  y\n→    z\n')" "$(printf '（a\tx\nabc\ty\n→\tz\n' | alignColumns)" \
    "alignColumns: 全角括号算 2 列，箭头这类窄字符算 1 列"
assert_equals "" "$(alignColumns </dev/null)" "alignColumns: 空输入不输出"

# 测试 versionGreaterThan
assert_true "versionGreaterThan '1.2.3' '1.2.0'" "versionGreaterThan('1.2.3', '1.2.0')"
assert_true "! versionGreaterThan '1.2.0' '1.2.3'" "!versionGreaterThan('1.2.0', '1.2.3')"

# 测试 xrayRollbackVersions：按 GitHub 的顺序给（新的在前、正式版与预发布混着），26.10 要比 26.3 新（不能按字符串比）
XRV_RELEASES='[{"tag_name":"v26.10.31","prerelease":false},{"tag_name":"v26.10.21","prerelease":false},{"tag_name":"v26.9.30","prerelease":true},
{"tag_name":"v26.3.27","prerelease":false},{"tag_name":"v26.2.6","prerelease":false},{"tag_name":"nightly","prerelease":false},
{"tag_name":"v26.1.23","prerelease":false},{"tag_name":"v25.12.8","prerelease":false},{"tag_name":"v25.10.15","prerelease":false},{"tag_name":"v25.9.11","prerelease":false}]'
assert_equals "v26.3.27 v26.2.6 v26.1.23 v25.12.8 v25.10.15" "$(xrayRollbackVersions v26.3.27 <<<"${XRV_RELEASES}" | paste -sd' ' -)" \
    "xrayRollbackVersions: 只列不高于钉版的最近五个正式版，跳过预发布与认不出的 tag"
assert_equals "v25.12.8 v25.10.15 v25.9.11" "$(xrayRollbackVersions v25.12.8 <<<"${XRV_RELEASES}" | paste -sd' ' -)" "xrayRollbackVersions: 不够五个就有几个列几个"
assert_equals "|0" "$(xrayRollbackVersions v26.3.27 <<<'{"message":"API rate limit exceeded"}' 2>&1)|$?" "xrayRollbackVersions: API 返回错误对象时什么都不列、也不报错"

# 测试 isYesInput - 接受 y/Y/yes/Yes 任意大小写组合
assert_true "isYesInput 'y'" "isYesInput('y') 返回 true"
assert_true "isYesInput 'Y'" "isYesInput('Y') 返回 true"
assert_true "isYesInput 'yes'" "isYesInput('yes') 返回 true"
assert_true "isYesInput 'YES'" "isYesInput('YES') 返回 true"
assert_true "isYesInput 'Yes'" "isYesInput('Yes') 返回 true"
# 拒绝模糊输入：yy 多为按键弹起延迟，不应解读为肯定
assert_true "! isYesInput 'yy'" "isYesInput('yy') 返回 false"
assert_true "! isYesInput 'yep'" "isYesInput('yep') 返回 false"
assert_true "! isYesInput 'n'" "isYesInput('n') 返回 false"
assert_true "! isYesInput ''" "isYesInput('') 返回 false"

assert_true 'isValidAccountName "a.b_c@d+e-f"' "isValidAccountName: 允许 . _ @ + -"
assert_true '! isValidAccountName "-abc"' "isValidAccountName: 不能以 - 开头"
assert_true '! isValidAccountName "a b"' "isValidAccountName: 不允许空格"
assert_true '! isValidAccountName ""' "isValidAccountName: 空串拒绝"
assert_equals "1" "$(isValidAccountName $'alice\n'; echo $?)" "isValidAccountName: 拒绝末尾换行"
assert_true 'isValidUuid "550e8400-e29b-41d4-a716-446655440000"' "isValidUuid: 合法"
assert_true '! isValidUuid "550e8400-e29b-41d4-a716"' "isValidUuid: 短了拒绝"
assert_equals "1" "$(isValidUuid $'550e8400-e29b-41d4-a716-446655440000\n'; echo $?)" "isValidUuid: 拒绝末尾换行"

# 测试 isDryRun / planAction（DRY_RUN 关闭时）
unset DRY_RUN
assert_true "! isDryRun" "isDryRun() 在 DRY_RUN 未设置时返回 false"
assert_true "! planAction 'should not print'" "planAction() 在非 dry-run 模式返回 1（调用方不短路）"

# 测试 DRY_RUN=1 时
DRY_RUN=1
assert_true "isDryRun" "isDryRun() 在 DRY_RUN=1 时返回 true"
assert_true "planAction 'test plan' >/dev/null" "planAction() 在 dry-run 模式返回 0（调用方应短路）"
# planAction 应输出 [plan] 前缀（黄色 ANSI 包裹），strip 后包含原文
plan_output=$(stripAnsi "$(planAction 'install reality')")
assert_equals "[plan] install reality" "${plan_output}" "planAction() 输出包含 [plan] 前缀和原 message"
unset DRY_RUN

# 测试 echoContent：红色是错误通道，返回 1，让「打了错误」等于「失败」；其余颜色返回 0
assert_equals 1 "$(echoContent red 'boom' >/dev/null; echo $?)" "echoContent red 返回 1"
assert_equals "boom" "$(stripAnsi "$(echoContent red 'boom')")" "echoContent red 仍把文本打到 stdout"
for _color in green yellow blue purple skyBlue white plain; do
    assert_equals 0 "$(echoContent "${_color}" 'ok' >/dev/null; echo $?)" "echoContent ${_color} 返回 0"
done

# 退出守卫栈。eg_run SNIPPET → 另起一个 bash 跑 SNIPPET（守卫函数 g 回显自己的参数），输出各行拼成一串，后面跟 |rc=退出码
eg_run() {
    local out rc
    out=$(bash -c 'source lib/utils.sh; g() { echo "$*"; }; '"$1" 2>/dev/null)
    rc=$?
    printf '%s|rc=%s' "$(printf '%s' "${out}" | tr '\n' ' ' | sed 's/ $//')" "${rc}"
}
assert_equals "outer 1|rc=1" "$(eg_run 'exitGuardPush g outer; inner() { exitGuardPush g inner; exitGuardPop g inner; }; inner; f() { exit 1; }; f')" \
    "退出守卫：嵌套登记，内层撤销后外层在被调函数 exit 时仍触发"
assert_equals "c 0 b 0 a 0|rc=0" "$(eg_run 'exitGuardPush g a; exitGuardPush g b; exitGuardPush g c; exit 0')" "退出守卫：后登记的先跑"
assert_equals "|rc=0" "$(eg_run 'exitGuardPush g a; exitGuardPop g a; exit 0')" "退出守卫：撤销后什么都不跑"
assert_equals "a 0|rc=0" "$(eg_run 'exitGuardPush g a; exitGuardPush g b; exitGuardPop g b; exitGuardPop g b')" "退出守卫：同一条撤两次，撤不到别人登记的"
assert_equals "b 0|rc=0" "$(eg_run 'exitGuardPush g a; exitGuardPush g b; exitGuardPop g a')" "退出守卫：按参数撤，不是撤栈顶"
assert_equals "x y z 7|rc=7" "$(eg_run 'exitGuardPush g "x y" z; exit 7')" "退出守卫：参数原样传给守卫（带空格的不拆），末尾是退出码"
assert_equals "b a|rc=5" "$(eg_run 'h() { echo "$1"; exit 9; }; exitGuardPush h a; exitGuardPush h b; exit 5')" \
    "退出守卫：守卫自己 exit 带不走排在后面的，进程退出码不变"
assert_equals "b a|rc=3" "$(eg_run 'h() { echo "$1"; false; }; exitGuardPush h a; exitGuardPush h b; exit 3')" "退出守卫：守卫返回非零，进程退出码不变"
for _sig in HUP:129 TERM:143 INT:130; do
    assert_equals "inner outer|rc=${_sig#*:}" "$(eg_run 'g() { echo "$1"; }; exitGuardPush g outer; exitGuardPush g inner; kill -'"${_sig%:*}"' $$; sleep 2; echo not-reached')" \
        "退出守卫：被 ${_sig%:*} 打断时先内后外都跑，进程仍死于该信号"
done
assert_equals "sub 3 after=3 parent 0|rc=0" "$(eg_run 'exitGuardPush g parent; r=$(exitGuardPush g sub; exit 3); echo "${r} after=$?"')" \
    '退出守卫：$( ) 里只跑它自己登记的，父进程登记的留到父进程退出'
assert_equals "sub after=129 parent|rc=0" "$(eg_run 'g() { echo "$1"; }; exitGuardPush g parent; r=$(exitGuardPush g sub; kill -HUP $BASHPID; sleep 2); echo "${r} after=$?"')" \
    '退出守卫：$( ) 被 HUP 时跑它自己登记的，父进程接着走'
assert_equals "after=4 parent 0|rc=0" "$(eg_run 'exitGuardPush g parent; (exit 4); echo "after=$?"')" "退出守卫：没登记过的子 shell 退出时不跑父进程的"
assert_equals "after=0 parent 0|rc=0" "$(eg_run 'exitGuardPush g parent; (exitGuardPop g parent); echo "after=$?"')" "退出守卫：子 shell 撤不掉父进程登记的"
assert_equals "caller|rc=0" "$(eg_run 'trap "echo caller" EXIT; true')" "退出守卫：只加载不登记时不动调用方的 EXIT trap"
# EXIT trap 一个 shell 只有一个：别处再设会顶掉守卫栈，trap - EXIT 会让登记着的守卫全都不跑
assert_equals "lib/utils.sh:    trap exitGuardRun EXIT" "$(grep -nE '^[^#]*\btrap\b[^#]*\bEXIT\b' install.sh lib/*.sh | sed -E 's/^([^:]+):[0-9]+:/\1:/')" \
    "静态守门：install.sh 与 lib/ 里设 EXIT trap 的只有 exitGuardPush 那一行（收尾一律走 exitGuardPush / exitGuardPop）"

echo ""

# ============================================================================
# 测试 protocol-registry.sh 函数
# ============================================================================

echo -e "${YELLOW}=== 测试 protocol-registry.sh 函数 ===${NC}"

# 测试 getProtocolConfigFileName
filename=$(getProtocolConfigFileName 0)
assert_equals "02_VLESS_TCP_inbounds.json" "${filename}" "getProtocolConfigFileName(0) = VLESS_TCP"

filename=$(getProtocolConfigFileName 6)
assert_equals "06_hysteria2_inbounds.json" "${filename}" "getProtocolConfigFileName(6) = hysteria2"

filename=$(getProtocolConfigFileName 7)
assert_equals "07_VLESS_vision_reality_inbounds.json" "${filename}" "getProtocolConfigFileName(7) = Reality"

# 测试 getProtocolDisplayName
name=$(getProtocolDisplayName 0)
assert_equals "VLESS+TCP[TLS_Vision]" "${name}" "getProtocolDisplayName(0)"

name=$(getProtocolDisplayName 6)
assert_equals "Hysteria2" "${name}" "getProtocolDisplayName(6)"

name=$(getProtocolDisplayName 7)
assert_equals "VLESS+Reality+Vision" "${name}" "getProtocolDisplayName(7)"

# 测试 protocolRequiresTLS
assert_true "protocolRequiresTLS 0" "VLESS_TCP_VISION requires TLS"
assert_true "protocolRequiresTLS 1" "VLESS_WS requires TLS"
assert_true "! protocolRequiresTLS 7" "VLESS_REALITY_VISION does not require TLS (uses Reality)"
assert_true "protocolRequiresTLS 6" "Hysteria2 requires TLS (ACME cert under tls/)"
assert_true "protocolRequiresTLS 9" "TUIC requires TLS (ACME cert under tls/)"
assert_true "! protocolRequiresTLS 14" "SS2022 does not require TLS"
assert_true "protocolRequiresTLS 15" "VLESS+XHTTP+TLS requires TLS (falls back from 0)"
assert_true "! protocolRequiresTLS 16" "ShadowTLS needs no certificate of its own (borrows the handshake target)"
assert_true "protocolRequiresTLS 17" "Xray-native Hysteria2 requires TLS (uses the domain certificate of 0)"

# 测试 getProtocolListenNetwork / protocolUsesPortPool：逐格钉住，错一格就会和别的协议撞端口或拿错默认端口
for _cell in 0:tcp 1:tcp 3:tcp 4:tcp 6:udp 7:tcp 9:udp 10:both 11:tcp 12:tcp 13:tcp 14:both 15:tcp 16:tcp 17:udp; do
    assert_equals "${_cell#*:}" "$(getProtocolListenNetwork "${_cell%%:*}")" "getProtocolListenNetwork(${_cell%%:*}) = ${_cell#*:}"
done
assert_true '! getProtocolListenNetwork 99 >/dev/null' "getProtocolListenNetwork: 未知 ID 返回 1"
for _id in 0 4 6 7 9 10 11 12 13 16 17; do
    assert_true "protocolUsesPortPool ${_id}" "protocolUsesPortPool(${_id}): 回车默认从 443 端口池取"
done
for _id in 1 3 14 15 20; do
    assert_true "! protocolUsesPortPool ${_id}" "protocolUsesPortPool(${_id}): 不进端口池，回车随机"
done
assert_equals "443 8443 2053 2083 2087 2096" "${TLS_PORT_POOL}" "TLS_PORT_POOL: 443 打头，其后是 Cloudflare 也转发的 HTTPS 端口"

# 测试 installableProtocols / protocolInstallableOn：两个安装菜单、拼车计量与账户事务都从这张表派生，逐格钉住
assert_equals "0 1 3 4 7 12 15 17" "$(installableProtocols 1)" "installableProtocols(1): Xray 个性化安装能装的"
assert_equals "0 1 3 4 6 7 9 10 11 13 14 16" "$(installableProtocols 2)" "installableProtocols(2): sing-box 个性化安装能装的"
assert_true '! installableProtocols 3 >/dev/null' "installableProtocols: 未知内核返回 1"
assert_true "protocolInstallableOn 1 15" "protocolInstallableOn(1,15): 两位数的也认"
assert_true "! protocolInstallableOn 1 6" "protocolInstallableOn(1,6): Xray 菜单不装 sing-box 的 Hysteria2"
assert_true "protocolInstallableOn 1 17 && ! protocolInstallableOn 2 17" "protocolInstallableOn(*,17): Xray 原生的 Hysteria2 只在 Xray 上装"
assert_true "! protocolInstallableOn 2 12" "protocolInstallableOn(2,12): sing-box 没有 XHTTP"
for _id in 2 5 8 20; do
    assert_true "! protocolInstallableOn 1 ${_id} && ! protocolInstallableOn 2 ${_id}" "protocolInstallableOn(*,${_id}): 已废弃与内部的协议哪边都不给装"
done
assert_true '! protocolInstallableOn 1 "3 4"' "protocolInstallableOn: 不是单个数字（带空格）不认"
assert_true '! protocolInstallableOn 1 ""' "protocolInstallableOn: 空串不认"

# 测试 anyProtocolRequiresTLS（三处装机白名单的派生源）
assert_true 'anyProtocolRequiresTLS ",0,7,"' "anyProtocolRequiresTLS: VLESS_TCP + Reality needs a cert"
assert_true 'anyProtocolRequiresTLS ",7,6,"' "anyProtocolRequiresTLS: Reality + Hysteria2 needs a cert"
assert_true '! anyProtocolRequiresTLS ",7,12,14,"' "anyProtocolRequiresTLS: Reality/XHTTP/SS2022 only needs none"
assert_true '! anyProtocolRequiresTLS ""' "anyProtocolRequiresTLS: empty selection needs none"

# 测试 parseProtocolIdFromFileName
id=$(parseProtocolIdFromFileName "02_VLESS_TCP_inbounds.json")
assert_equals "0" "${id}" "parseProtocolIdFromFileName(02_VLESS_TCP) = 0"

id=$(parseProtocolIdFromFileName "07_VLESS_vision_reality_inbounds.json")
assert_equals "7" "${id}" "parseProtocolIdFromFileName(07_Reality) = 7"

# 测试 scanInstalledProtocols（回归 finding C：链式入口须探测全部已注册 Xray 代理协议，
# 不能只认 02/07/04，否则 XHTTP/WS-only 安装会导致链式转发静默失效、真实 IP 泄露）
_scanTmp1=$(mktemp -d)
: >"${_scanTmp1}/12_VLESS_XHTTP_inbounds.json"
scanRes1=$(scanInstalledProtocols "${_scanTmp1}")
assert_true '[[ "${scanRes1}" == *",12,"* ]]' "scanInstalledProtocols detects XHTTP-only dir (id 12)"
assert_not_empty "${scanRes1//,/}" "scanInstalledProtocols non-empty for XHTTP-only dir"

# dokodemo 端口跳跃文件名以 _<port>.json 结尾，不匹配 *_inbounds.json，不应误判为代理协议
_scanTmp2=$(mktemp -d)
: >"${_scanTmp2}/02_dokodemodoor_inbounds_443.json"
scanRes2=$(scanInstalledProtocols "${_scanTmp2}")
assert_empty "${scanRes2//,/}" "scanInstalledProtocols excludes dokodemo port-hopping file"
rm -rf "${_scanTmp1}" "${_scanTmp2}"

# domain_strategy → domain_resolver 迁移过滤器语义（回归 N-3：sing-box 1.14 移除该字段，
# 镜像 install.sh singBoxMergeConfig 的迁移 jq）
_dsFilter='.outbounds |= map(if has("domain_strategy") then .domain_resolver = {server: "local", strategy: .domain_strategy} | del(.domain_strategy) else . end)'
_dsIn='{"outbounds":[{"type":"direct","tag":"IPv6_out","domain_strategy":"ipv6_only"},{"type":"direct","tag":"direct"}]}'
_dsOut=$(echo "${_dsIn}" | jq -c "${_dsFilter}")
assert_equals '{"outbounds":[{"type":"direct","tag":"IPv6_out","domain_resolver":{"server":"local","strategy":"ipv6_only"}},{"type":"direct","tag":"direct"}]}' "${_dsOut}" "domain_strategy migration rewrites field and keeps clean outbounds"
_dsDetect=$(echo "${_dsOut}" | jq -e '[.outbounds[]? | has("domain_strategy")] | any' >/dev/null 2>&1 && echo hit || echo clean)
assert_equals "clean" "${_dsDetect}" "migrated fragment no longer triggers detection filter"

# 账户字段映射三列契约（注册表 cell 错一格 = 账户操作静默写错文件/字段，B01/B02/X1/N-4 全是这一族）
# 每行 core:id:期望值；来源是真实模板与读取端（xray-07 用户在 inbounds[1]，[0] 是 dokodemo）
while IFS=: read -r _c _id _want; do
    assert_equals "${_want}" "$(getProtocolUsersPath "${_c}" "${_id}")" "usersPath(core=${_c},id=${_id})"
done <<'CELLS'
1:0:.inbounds[0].settings.clients
1:1:.inbounds[0].settings.clients
1:3:.inbounds[0].settings.clients
1:4:.inbounds[0].settings.clients
1:7:.inbounds[1].settings.clients
1:11:.inbounds[0].settings.clients
1:12:.inbounds[0].settings.clients
1:6:.inbounds[0].users
1:9:.inbounds[0].users
2:0:.inbounds[0].users
2:7:.inbounds[0].users
2:10:.inbounds[0].users
2:14:.inbounds[0].users
2:16:.inbounds[0].users
CELLS
while IFS=: read -r _c _id _want; do
    assert_equals "${_want}" "$(getProtocolIdField "${_c}" "${_id}")" "idField(core=${_c},id=${_id})"
done <<'CELLS'
1:0:id
1:4:password
1:6:password
1:9:uuid
1:12:id
1:15:id
1:17:auth
2:0:uuid
2:4:password
2:9:uuid
2:10:password
2:14:password
2:16:password
CELLS
while IFS=: read -r _c _id _want; do
    assert_equals "${_want}" "$(getProtocolNameField "${_c}" "${_id}")" "nameField(core=${_c},id=${_id})"
done <<'CELLS'
1:0:email
1:6:name
1:12:email
1:15:email
1:17:email
2:0:name
2:10:username
2:14:name
2:16:name
CELLS
assert_true "! getProtocolUsersPath 1 10" "usersPath rejects naive on Xray core"
assert_true "! getProtocolUsersPath 2 12" "usersPath rejects XHTTP on sing-box core"
assert_true "! getProtocolUsersPath 2 15" "usersPath rejects XHTTP+TLS on sing-box core"
assert_true "! getProtocolIdField 2 15" "idField rejects XHTTP+TLS on sing-box core"
assert_true "! getProtocolNameField 2 15" "nameField rejects XHTTP+TLS on sing-box core"
assert_equals ".inbounds[0].settings.clients" "$(getProtocolUsersPath 1 15)" "usersPath(core=1,id=15)"
assert_equals "15" "$(parseProtocolIdFromFileName 15_VLESS_XHTTP_TLS_inbounds.json)" "文件名解析：15 不被 12 的模式吞掉"
assert_equals "12" "$(parseProtocolIdFromFileName 12_VLESS_XHTTP_inbounds.json)" "文件名解析：12 不被 15 的模式吞掉"
assert_equals "15_VLESS_XHTTP_TLS_inbounds.json" "$(getProtocolConfigFileName 15)" "getProtocolConfigFileName(15)"
assert_equals "VLESS+XHTTP[TLS]" "$(getProtocolDisplayName 15)" "getProtocolDisplayName(15)"
assert_equals "VLESSXHTTPTLS" "$(getProtocolInboundTag 15)" "getProtocolInboundTag(15)"
assert_true "! getProtocolUsersPath 1 16" "usersPath rejects ShadowTLS on Xray core"
assert_true "! getProtocolIdField 1 16" "idField rejects ShadowTLS on Xray core"
assert_true "! getProtocolNameField 1 16" "nameField rejects ShadowTLS on Xray core"
assert_equals "16" "$(parseProtocolIdFromFileName 16_shadowtls_inbounds.json)" "文件名解析：16"
assert_equals "16_shadowtls_inbounds.json" "$(getProtocolConfigFileName 16)" "getProtocolConfigFileName(16)"
assert_equals "ShadowTLS+SS2022" "$(getProtocolDisplayName 16)" "getProtocolDisplayName(16)"
assert_equals "shadowtls-in" "$(getProtocolInboundTag 16)" "getProtocolInboundTag(16)"
assert_equals ".inbounds[0].settings.clients" "$(getProtocolUsersPath 1 17)" "usersPath(core=1,id=17)"
assert_true "! getProtocolUsersPath 2 17" "usersPath rejects Xray-native Hysteria2 on sing-box core"
assert_true "! getProtocolIdField 2 17" "idField rejects Xray-native Hysteria2 on sing-box core"
assert_equals "17_hysteria_inbounds.json" "$(getProtocolConfigFileName 17)" "getProtocolConfigFileName(17)"
assert_equals "17" "$(parseProtocolIdFromFileName 17_hysteria_inbounds.json)" "文件名解析：17 不被 6 的 hysteria2 模式吞掉"
assert_equals "6" "$(parseProtocolIdFromFileName 06_hysteria2_inbounds.json)" "文件名解析：6 不被 17 的 hysteria 模式吞掉"
assert_equals "Hysteria2" "$(getProtocolDisplayName 17)" "getProtocolDisplayName(17): 与 6 同名，节点也一样"
assert_equals "hysteria-in" "$(getProtocolInboundTag 17)" "getProtocolInboundTag(17)"
assert_true "! getProtocolNameField 2 20" "nameField rejects socks internal inbound (no name)"
assert_true "! getProtocolIdField 3 0" "idField rejects unknown core"

# jsonTx 事务契约：Rollback 恢复快照并删除事务内新建的文件；Commit 保留写入
_txDir=$(mktemp -d)
echo '{"a":1}' >"${_txDir}/x.json"
jsonTxBegin "${_txDir}"
jsonTxTrack "${_txDir}/x.json"
echo '{"a":2}' >"${_txDir}/x.json"
jsonTxTrack "${_txDir}/new.json"
echo '{"b":1}' >"${_txDir}/new.json"
jsonTxRollback
assert_equals '{"a":1}' "$(cat "${_txDir}/x.json")" "jsonTxRollback restores tracked file to snapshot"
assert_true "[[ ! -f ${_txDir}/new.json ]]" "jsonTxRollback deletes files created inside the tx"
assert_true "[[ -z \$(find "${_txDir}" -maxdepth 1 -name '.txn.*' -print -quit) ]]" "jsonTxRollback removes snapshot dir"
jsonTxBegin "${_txDir}"
jsonTxTrack "${_txDir}/x.json"
echo '{"a":3}' >"${_txDir}/x.json"
jsonTxCommit
assert_equals '{"a":3}' "$(cat "${_txDir}/x.json")" "jsonTxCommit keeps modifications"
assert_true "[[ -z \$(find "${_txDir}" -maxdepth 1 -name '.txn.*' -print -quit) ]]" "jsonTxCommit removes snapshot dir"
jsonTxBegin "${_txDir}"
jsonTxTrack "${_txDir}/x.json"
echo '{"a":4}' >"${_txDir}/x.json"
jsonTxBegin "${_txDir}"
assert_equals "1" "$?" "jsonTxBegin：已有事务没结束时再开一个返回 1"
jsonTxRollback
assert_equals '{"a":3}' "$(cat "${_txDir}/x.json")" "jsonTxBegin：被拒的那次没动外层事务的快照，回滚照样放得回"
assert_true "! jsonTxTrack ${_txDir}/x.json" "jsonTxTrack outside a tx returns error"
# 事务没走到 Commit / Rollback 进程就没了：退出时回滚。tx_run SNIPPET → 另起一个 bash，在 ${_txDir} 里开事务改 x.json 后跑 SNIPPET
tx_run() {
    rm -rf "${_txDir:?}"/.txn.*
    echo '{"a":1}' >"${_txDir}/x.json"
    TX_DIR="${_txDir}" bash -c 'source lib/utils.sh; source lib/json-utils.sh
        jsonTxBegin "${TX_DIR}"; jsonTxTrack "${TX_DIR}/x.json"; echo "{\"a\":2}" >"${TX_DIR}/x.json"; '"$1" >/dev/null 2>&1
    printf '%s|%s' "$(cat "${_txDir}/x.json")" "$(find "${_txDir}" -maxdepth 1 -name '.txn.*' | wc -l | tr -d ' ')"
}
assert_equals '{"a":1}|0' "$(tx_run 'kill -HUP $$; sleep 2')" "jsonTx：事务中途进程被 HUP，文件回到快照、不留快照目录"
assert_equals '{"a":1}|0' "$(tx_run 'exit 1')" "jsonTx：事务中途 exit，同样回滚"
assert_equals '{"a":2}|0' "$(tx_run 'jsonTxCommit; kill -HUP $$; sleep 2')" "jsonTx：提交之后进程被 HUP，写入保留"
assert_equals '{"a":3}|0' "$(tx_run 'jsonTxRollback; echo "{\"a\":3}" >"${TX_DIR}/x.json"; exit 1')" "jsonTx：回滚之后再改再退出，不再动文件"
rm -rf "${_txDir:?}"/.txn.*
echo '{"a":1}' >"${_txDir}/x.json"
TX_DIR="${_txDir}" bash -c 'source lib/utils.sh; source lib/json-utils.sh
    r=$(jsonTxBegin "${TX_DIR}"; jsonTxTrack "${TX_DIR}/x.json"; echo "{\"a\":2}" >"${TX_DIR}/x.json"; kill -HUP $BASHPID; sleep 2)
    echo "after=$?" >"${TX_DIR}/after"' >/dev/null 2>&1
assert_equals '{"a":1}|0|after=129' "$(cat "${_txDir}/x.json")|$(find "${_txDir}" -maxdepth 1 -name '.txn.*' | wc -l | tr -d ' ')|$(cat "${_txDir}/after")" \
    'jsonTx：$( ) 里开的事务被 HUP 时由那个子 shell 回滚，父进程接着走'
rm -rf "${_txDir}"

echo ""

# ============================================================================
# 测试 detectRelease（checkSystem 的发行版判定，只看 os-release 的 ID / ID_LIKE）
# ============================================================================
echo -e "${YELLOW}[system-detect.sh] detectRelease 测试${NC}"
_osrDir=$(mktemp -d)
_osr() { printf '%s\n' "$2" >"${_osrDir}/$1"; printf '%s' "${_osrDir}/$1"; }
assert_equals "ubuntu" "$(detectRelease "$(_osr ubuntu $'NAME="Ubuntu"\nVERSION_ID="22.04"\nID=ubuntu\nID_LIKE=debian')")" "detectRelease: Ubuntu 是 ubuntu，不因 ID_LIKE=debian 归成 debian"
assert_equals "debian" "$(detectRelease "$(_osr debian $'PRETTY_NAME="Debian GNU/Linux 12"\nID=debian\nVERSION_ID="12"')")" "detectRelease: Debian 是 debian"
assert_equals "debian" "$(detectRelease "$(_osr kali $'ID=kali\nID_LIKE=debian')")" "detectRelease: Debian 衍生版按 ID_LIKE 归 debian"
assert_equals "ubuntu" "$(detectRelease "$(_osr mint $'ID=linuxmint\nID_LIKE="ubuntu debian"')")" "detectRelease: Ubuntu 衍生版按 ID_LIKE 归 ubuntu"
assert_equals "alpine" "$(detectRelease "$(_osr alpine $'ID=alpine\nVERSION_ID=3.20.10')")" "detectRelease: Alpine 是 alpine"
assert_equals "centos" "$(detectRelease "$(_osr centos $'ID="centos"\nID_LIKE="rhel fedora"\nVERSION_ID="7"')")" "detectRelease: CentOS 是 centos"
assert_equals "centos" "$(detectRelease "$(_osr rocky $'ID="rocky"\nID_LIKE="rhel centos fedora"')")" "detectRelease: Rocky 按 ID_LIKE 归 centos"
assert_equals "centos" "$(detectRelease "$(_osr fedora $'ID=fedora')")" "detectRelease: Fedora 归 centos"
assert_true "! detectRelease $(_osr arch $'ID=arch')" "detectRelease: 认不出的发行版返回 1"
assert_equals "" "$(detectRelease "${_osrDir}/arch")" "detectRelease: 认不出时不输出"
assert_true "! detectRelease ${_osrDir}/missing" "detectRelease: 文件不存在返回 1"
rm -rf "${_osrDir}"

echo ""

# ============================================================================
# 测试 checkCPUVendor 的三个二进制后缀（uname 用函数顶替，Linux 以外也能跑）
# ============================================================================
echo -e "${YELLOW}[system-detect.sh] checkCPUVendor 测试${NC}"
_cpuVendorFor() {
    (
        _ARCH="$1"
        uname() { if [[ "${1:-}" == "-m" ]]; then echo "${_ARCH}"; else echo Linux; fi; }
        release="$2"
        checkCPUVendor
        echo "${singBoxCoreCPUVendor} ${xrayCoreCPUVendor} ${warpRegCoreCPUVendor}"
    )
}
assert_equals "-linux-arm64-musl Xray-linux-arm64-v8a main-linux-arm64" "$(_cpuVendorFor aarch64 alpine)" "checkCPUVendor: Alpine arm64 取 sing-box 的 -musl 包，Xray 包名不变"
assert_equals "-linux-amd64-musl Xray-linux-64 main-linux-amd64" "$(_cpuVendorFor x86_64 alpine)" "checkCPUVendor: Alpine amd64 取 sing-box 的 -musl 包"
assert_equals "-linux-arm64 Xray-linux-arm64-v8a main-linux-arm64" "$(_cpuVendorFor aarch64 debian)" "checkCPUVendor: glibc 系 arm64 仍取无后缀包"
assert_equals "-linux-amd64 Xray-linux-64 main-linux-amd64" "$(_cpuVendorFor x86_64 centos)" "checkCPUVendor: glibc 系 amd64 仍取无后缀包"
assert_equals "-linux-armv7 Xray-linux-arm32-v7a main-linux-arm" "$(_cpuVendorFor armv7l debian)" "checkCPUVendor: armv7 的三个二进制各取对应架构"

echo ""

# ============================================================================
# 测试 isPlausiblePublicIP（getPublicIP 的输出闸门）
# ============================================================================
echo -e "${YELLOW}[system-detect.sh] isPlausiblePublicIP 测试${NC}"
assert_true "isPlausiblePublicIP 203.0.113.7" "isPlausiblePublicIP 接受普通 IPv4"
assert_true "isPlausiblePublicIP 2001:db8::1" "isPlausiblePublicIP 接受普通 IPv6"
assert_true "isPlausiblePublicIP ::ffff:203.0.113.7" "isPlausiblePublicIP 接受 IPv4-mapped IPv6"
assert_true "! isPlausiblePublicIP ''" "isPlausiblePublicIP 拒绝空串"
assert_true "! isPlausiblePublicIP 'not-an-ip-or-html'" "isPlausiblePublicIP 拒绝提示文本"
assert_true "! isPlausiblePublicIP '<html><body>error</body></html>'" "isPlausiblePublicIP 拒绝 HTML 错误页"
assert_true "! isPlausiblePublicIP 'deadbeef'" "isPlausiblePublicIP 拒绝无冒号纯十六进制串"
assert_true "! isPlausiblePublicIP '203.0.113.7 x'" "isPlausiblePublicIP 拒绝带空白的响应"

echo ""

# ============================================================================
# 测试 checkCentosSELinux 的 doctor 放行（stub getenforce 模拟 Enforcing）
# ============================================================================
echo -e "${YELLOW}[system-detect.sh] checkCentosSELinux doctor 放行测试${NC}"
selinuxStubDir=$(mktemp -d)
printf '#!/bin/sh\necho Enforcing\n' >"${selinuxStubDir}/getenforce"
chmod +x "${selinuxStubDir}/getenforce"
(PATH="${selinuxStubDir}:${PATH}" checkCentosSELinux) >/dev/null 2>&1
assert_equals "1" "$?" "Enforcing 且无放行变量时 exit 1"
(PATH="${selinuxStubDir}:${PATH}" PROXY_AGENT_SELINUX_NONFATAL=1 checkCentosSELinux) >/dev/null 2>&1
assert_equals "0" "$?" "PROXY_AGENT_SELINUX_NONFATAL=1（doctor 入口）时放行"
rm -rf "${selinuxStubDir}"

echo ""

# ============================================================================
# 清理测试文件
# ============================================================================


# ============================================================================
# 测试结果汇总
# Reality 分享链接的 pqv 参数：verify 为空时不得产出 "pqv=&" 这种空参数
assert_equals "" "$(realityPqvParam "")" "realityPqvParam: empty verify yields nothing"
assert_equals "&pqv=abc_-123" "$(realityPqvParam "abc_-123")" "realityPqvParam: url form"

# URI 里的主机：IPv6 字面地址要包方括号，不然客户端按冒号切错主机与端口；其余原样
assert_equals "[2001:db8::9]" "$(uriHost 2001:db8::9)" "uriHost: bare IPv6 is bracketed"
assert_equals "[::ffff:192.0.2.1]" "$(uriHost ::ffff:192.0.2.1)" "uriHost: IPv4-mapped IPv6 is bracketed"
assert_equals "[2001:db8::9]" "$(uriHost "[2001:db8::9]")" "uriHost: already bracketed stays as is"
assert_equals "203.0.113.9|vps.example.net|" "$(uriHost 203.0.113.9)|$(uriHost vps.example.net)|$(uriHost "")" "uriHost: IPv4, domain and empty stay as is"

# acme.sh -d 参数：非通配符只签用户填的域名，不追加根域（公共后缀下根域不归用户）
assert_equals "-d 'a.b.example.com'" "$(acmeIssueDomainArgs "a.b.example.com" "b.example.com" "n")" "acmeIssueDomainArgs: non-wildcard signs only the requested host"
assert_equals "-d 'a.b.example.com'" "$(acmeIssueDomainArgs "a.b.example.com" "b.example.com" "")" "acmeIssueDomainArgs: empty answer means non-wildcard"
assert_equals "-d '*.b.example.com' -d 'b.example.com'" "$(acmeIssueDomainArgs "a.b.example.com" "b.example.com" "y")" "acmeIssueDomainArgs: wildcard signs *.parent plus parent"

# rule_set 下载通道字段按内核归一化（镜像 install.sh normalizeSingBoxRuleSetHttpClient 的两条 jq）
_rsFwd='.route.rule_set |= map(if has("download_detour") then .http_client = "rule_set_http" | del(.download_detour) else . end)'
_rsBack='.route.rule_set |= map(del(.http_client))'
_rsIn='{"route":{"rule_set":[{"tag":"a","type":"remote","url":"u","download_detour":"01_direct_outbound"},{"tag":"b","type":"local","path":"p"}]}}'
_rsOut=$(echo "${_rsIn}" | jq -c "${_rsFwd}")
assert_equals '{"route":{"rule_set":[{"tag":"a","type":"remote","url":"u","http_client":"rule_set_http"},{"tag":"b","type":"local","path":"p"}]}}' "${_rsOut}" "rule_set forward migration swaps download_detour for http_client"
assert_equals '{"route":{"rule_set":[{"tag":"a","type":"remote","url":"u"},{"tag":"b","type":"local","path":"p"}]}}' "$(echo "${_rsOut}" | jq -c "${_rsBack}")" "rule_set backward migration strips http_client for pre-1.14 cores"


# ============================================================================
# 测试 protocol-registry.sh 的 email 后缀列
# ============================================================================

echo -e "${YELLOW}=== 测试 getProtocolEmailSuffix ===${NC}"

assert_equals "VLESS_TCP/TLS_Vision" "$(getProtocolEmailSuffix 1 0)" "getProtocolEmailSuffix(1,0)"
assert_equals "VLESS_WS" "$(getProtocolEmailSuffix 1 1)" "getProtocolEmailSuffix(1,1)"
assert_equals "VMess_WS" "$(getProtocolEmailSuffix 1 3)" "getProtocolEmailSuffix(1,3)"
assert_equals "trojan_tcp" "$(getProtocolEmailSuffix 1 4)" "getProtocolEmailSuffix(1,4)"
assert_equals "vless_reality_vision" "$(getProtocolEmailSuffix 1 7)" "getProtocolEmailSuffix(1,7)"
assert_equals "VLESS_Reality_XHTTP" "$(getProtocolEmailSuffix 1 12)" "getProtocolEmailSuffix(1,12)"
assert_equals "VLESS_XHTTP_TLS" "$(getProtocolEmailSuffix 1 15)" "getProtocolEmailSuffix(1,15)"
assert_equals "ShadowTLS" "$(getProtocolEmailSuffix 2 16)" "getProtocolEmailSuffix(2,16)"
assert_true '! getProtocolEmailSuffix 1 16 >/dev/null' "getProtocolEmailSuffix(1,16): ShadowTLS 不在 Xray 下"
assert_true '! getProtocolEmailSuffix 2 15 >/dev/null' "getProtocolEmailSuffix(2,15): XHTTP 不在 sing-box 下"
assert_equals "Trojan_TCP" "$(getProtocolEmailSuffix 2 4)" "getProtocolEmailSuffix(2,4): sing-box 的大小写不同"
assert_equals "VLESS_Reality_Vision" "$(getProtocolEmailSuffix 2 7)" "getProtocolEmailSuffix(2,7)"
assert_equals "singbox_naive" "$(getProtocolEmailSuffix 2 10)" "getProtocolEmailSuffix(2,10)"
assert_true '! getProtocolEmailSuffix 2 20 >/dev/null' "getProtocolEmailSuffix(2,20): socks 无显示名，返回 1"
assert_true '! getProtocolEmailSuffix 1 10 >/dev/null' "getProtocolEmailSuffix(1,10): naive 不在 Xray 下"
assert_equals "xray_hysteria2" "$(getProtocolEmailSuffix 1 17)" "getProtocolEmailSuffix(1,17)"
assert_true '! getProtocolEmailSuffix 2 17 >/dev/null' "getProtocolEmailSuffix(2,17): 17 不在 sing-box 下"
_sfxWithDash=$(for _c in 1 2; do for _p in $(seq 0 20); do getProtocolEmailSuffix "${_c}" "${_p}" 2>/dev/null; done; done | grep -- '-')
assert_equals "" "${_sfxWithDash}" "getProtocolEmailSuffix: 后缀都不含连字符（\${name%-*} 才能无歧义剥回账户名）"

echo ""

# ============================================================================
# 测试 json-utils.sh 的写前校验
# ============================================================================

echo -e "${YELLOW}=== 测试 jsonIsSingleValue ===${NC}"

assert_true 'jsonIsSingleValue <<<"{\"a\": 1}"' "jsonIsSingleValue: 一个对象"
assert_true 'jsonIsSingleValue <<<"0"' "jsonIsSingleValue: 数字 0 也是一个值"
assert_true '! printf "" | jsonIsSingleValue' "jsonIsSingleValue: 空输入不算（jq -e . 对它返回 0）"
assert_true '! jsonIsSingleValue <<<"   "' "jsonIsSingleValue: 只有空白不算"
assert_true '! jsonIsSingleValue <<<"{} {}"' "jsonIsSingleValue: 两个值不算"
assert_true '! jsonIsSingleValue <<<"null"' "jsonIsSingleValue: null 不算"
assert_true '! jsonIsSingleValue <<<"false"' "jsonIsSingleValue: false 不算"
assert_true '! jsonIsSingleValue <<<"{"' "jsonIsSingleValue: 语法错误不算"

echo ""

# ============================================================================
# 测试 carpool.sh 函数
# ============================================================================

echo -e "${YELLOW}=== 测试 carpool.sh 函数 ===${NC}"

export V2RAY_LANG=zh_CN   # 文案断言按中文写，不随运行环境的语言漂
source lib/i18n.sh
source lib/carpool.sh
assert_not_empty "${_CARPOOL_LOADED}" "carpool.sh 模块加载成功"
assert_equals "zh_CN" "${CURRENT_LANG}" "测试以中文文案运行"

cp_assert_contains() {
    if [[ "$1" == *"$2"* ]]; then
        echo -e "${GREEN}✓${NC} $3"
        ((TESTS_PASSED++))
    else
        echo -e "${RED}✗${NC} $3"
        echo -e "  String '$2' not found in: $1"
        ((TESTS_FAILED++))
    fi
}
cp_assert_not_contains() {
    if [[ "$1" != *"$2"* ]]; then
        echo -e "${GREEN}✓${NC} $3"
        ((TESTS_PASSED++))
    else
        echo -e "${RED}✗${NC} $3"
        echo -e "  String '$2' must not appear"
        ((TESTS_FAILED++))
    fi
}

_cpDir=$(mktemp -d)

# --- 两个键 ---
assert_equals "3fa85f64-5717-4562-b3fc-2c963f66afa6" "$(carpoolMemberKey "3fa85f64-5717-4562-b3fc-2c963f66afa6-VLESS_WS")" "carpoolMemberKey: 默认 UUID 名只剥协议后缀"
assert_equals "john-doe" "$(carpoolMemberKey "john-doe-VLESS_TCP/TLS_Vision")" "carpoolMemberKey: 带连字符的名字保留"
assert_equals "noone" "$(carpoolMemberKey "noone")" "carpoolMemberKey: 无后缀的名字原样"
assert_equals "john" "$(carpoolSubscribeKey "john-doe")" "carpoolSubscribeKey: 取第一段"
assert_equals "[0,1,7,12]" "$(carpoolInstalledProtocolsJson ",0,1,6,7,9,12,")" "carpoolInstalledProtocolsJson: 6/9 不入拼车，升序"
assert_equals "[]" "$(carpoolInstalledProtocolsJson ",6,9,")" "carpoolInstalledProtocolsJson: 只装 6/9 时为空"
assert_equals "" "$(carpoolUnmanagedProtocols ",$(installableProtocols 1 | tr ' ' ','),")" "carpoolUnmanagedProtocols: 现在 Xray 能装的协议都计量"
_metered=$(for _id in $(seq 0 30); do carpoolMetered "${_id}" && echo "${_id}"; done | tr '\n' ' ')
assert_equals "$(installableProtocols 1) " "${_metered}" "carpoolMetered: 计量的正好是 Xray 的可装清单"
assert_equals "2 8" "$(carpoolUnmanagedProtocols ",2,7,8," | tr '\n' ' ' | sed 's/ $//')" "carpoolUnmanagedProtocols: v1.0.x 留下的 gRPC 2 / 8 带用户却不归拼车管，挑出来"
assert_equals "" "$(carpoolUnmanagedProtocols ",0,7,20,")" "carpoolUnmanagedProtocols: 没有用户的入站（20 SOCKS5）不算"

# --- 日期 ---
assert_true 'carpoolIsValidDate 2024-02-29' "carpoolIsValidDate: 闰年 2 月 29"
assert_true '! carpoolIsValidDate 2026-02-29' "carpoolIsValidDate: 平年 2 月 29 拒绝"
assert_true '! carpoolIsValidDate 2100-02-29' "carpoolIsValidDate: 2100 不是闰年"
assert_equals "2027-01-01|2028-02-29|2026-03-31" "$(carpoolAddDays 2026-12-31 1)|$(carpoolAddDays 2028-02-28 1)|$(carpoolAddDays 2026-03-28 3)" "carpoolAddDays: 跨年、闰日、跨夏令时那周都按日历算"
assert_equals "2026-12-02" "$(carpoolExpireFromInput +30 "" 2026-11-02)" "carpoolExpireFromInput: +N 在不限期时从今天算"
assert_equals "2027-01-30" "$(carpoolExpireFromInput +30 2026-12-31 2026-11-02)" "carpoolExpireFromInput: 没过期从原到期日往后加"
assert_equals "2026-12-02" "$(carpoolExpireFromInput +30 2026-10-01 2026-11-02)" "carpoolExpireFromInput: 已过期从今天算"
assert_equals "2026-12-02" "$(carpoolExpireFromInput +30 2026-11-02 2026-11-02)" "carpoolExpireFromInput: 今天到期的还没过期，从原到期日加"
assert_equals "2028-02-29|" "$(carpoolExpireFromInput 2028-02-29 "" x)|$(carpoolExpireFromInput "" 2026-12-31 x)" "carpoolExpireFromInput: 日期原样，空输入是不限期"
assert_equals "1|1|1|1" "$(carpoolExpireFromInput 2027-02-29 "" x >/dev/null; echo $?)|$(carpoolExpireFromInput +0 "" 2026-11-02 >/dev/null; echo $?)|$(carpoolExpireFromInput +3651 "" 2026-11-02 >/dev/null; echo $?)|$(carpoolExpireFromInput 30 "" 2026-11-02 >/dev/null; echo $?)" \
    "carpoolExpireFromInput: 不存在的日期、+0、超过 3650 天、不带加号的数字都拒绝"
assert_true 'carpoolIsValidDate 2000-02-29' "carpoolIsValidDate: 2000 是闰年"
assert_true '! carpoolIsValidDate 2026-04-31' "carpoolIsValidDate: 4 月 31 拒绝"
assert_true '! carpoolIsValidDate 2026-13-01' "carpoolIsValidDate: 13 月拒绝"
assert_true '! carpoolIsValidDate 31/12/2026' "carpoolIsValidDate: 非 YYYY-MM-DD 拒绝"
assert_true '! carpoolIsValidDate 2026-1-5' "carpoolIsValidDate: 不补零拒绝"
cp_days() { jq -rn --arg from "$1" --arg to "$2" "${_CARPOOL_JQ_DEFS}"'($to | carpoolDays) - ($from | carpoolDays)'; }
assert_equals "0" "$(cp_days 1970-01-01 1970-01-01)" "carpoolDays: 同一天差 0"
assert_equals "1" "$(cp_days 1970-01-01 1970-01-02)" "carpoolDays: 纪元次日差 1"
assert_equals "2" "$(cp_days 2000-02-28 2000-03-01)" "carpoolDays: 跨闰日"
assert_equals "61" "$(cp_days 2026-10-31 2026-12-31)" "carpoolDays: 10-31 到 12-31"
assert_equals "-1" "$(cp_days 2027-01-01 2026-12-31)" "carpoolDays: 反向为负"
assert_equals "2026-10-01" "$(carpoolPeriodStart 2026-10-31 1)" "carpoolPeriodStart: resetDay 1 取本月 1 日"
assert_equals "2026-09-15" "$(carpoolPeriodStart 2026-10-10 15)" "carpoolPeriodStart: 日期早于 resetDay 取上月"
assert_equals "2026-10-15" "$(carpoolPeriodStart 2026-10-15 15)" "carpoolPeriodStart: 当天就是 resetDay"
assert_equals "2025-12-28" "$(carpoolPeriodStart 2026-01-05 28)" "carpoolPeriodStart: 跨年取上一年 12 月"
assert_equals "2026-02-28" "$(carpoolPeriodStart 2026-03-01 28)" "carpoolPeriodStart: 2 月的 28 日"
assert_equals "2026-11-01" "$(carpoolNextPeriodStart 2026-10-31 1)" "carpoolNextPeriodStart: 下月 1 日"
assert_equals "2027-01-01" "$(carpoolNextPeriodStart 2026-12-31 1)" "carpoolNextPeriodStart: 跨年"
assert_equals "2026-10-15" "$(carpoolNextPeriodStart 2026-10-10 15)" "carpoolNextPeriodStart: 本月还没到 resetDay"
assert_equals "2026-11-15" "$(carpoolNextPeriodStart 2026-10-15 15)" "carpoolNextPeriodStart: 当天是 resetDay 则下月"
assert_equals "2026-01-31|2026-02-28" "$(carpoolPeriodStart 2026-02-27 31)|$(carpoolPeriodStart 2026-02-28 31)" "carpoolPeriodStart: 31 号在平年 2 月取 28 日，月末前还算上月 31 日起"
assert_equals "2028-01-31|2028-02-29" "$(carpoolPeriodStart 2028-02-28 31)|$(carpoolPeriodStart 2028-02-29 31)" "carpoolPeriodStart: 31 号在闰年 2 月取 29 日"
assert_equals "2026-02-28|2026-04-30|2025-12-31" "$(carpoolPeriodStart 2026-03-30 31)|$(carpoolPeriodStart 2026-04-30 31)|$(carpoolPeriodStart 2026-01-15 31)" \
    "carpoolPeriodStart: 上月是 2 月取月末，小月取 30 日，跨年取上一年 12 月 31 日"
assert_equals "2026-02-28|2026-03-31|2027-01-31" "$(carpoolNextPeriodStart 2026-01-31 31)|$(carpoolNextPeriodStart 2026-02-28 31)|$(carpoolNextPeriodStart 2026-12-31 31)" \
    "carpoolNextPeriodStart: 31 号依次落在 2 月 28 日、3 月 31 日，跨年到 1 月 31 日"
assert_equals "2026-04-30|2028-02-29" "$(carpoolNextPeriodStart 2026-04-29 30)|$(carpoolNextPeriodStart 2028-01-30 30)" "carpoolNextPeriodStart: 30 号在小月当月、在闰年 2 月取 29 日"

# --- members.json 校验 ---
_cpMembers="${_cpDir}/members.json"
cat > "${_cpMembers}" <<'EOF'
{"resetDay": 15, "notify": {"label": "小车", "warnPercent": 90, "digestHour": null, "expireNoticeDays": 5},
 "members": {
   "alice": {"quotaGiB": 100, "expire": "2026-12-31", "protocols": "all"},
   "bob-x": {"quotaGiB": 0, "expire": "", "protocols": [0, 7], "uuid": "550e8400-e29b-41d4-a716-446655440000"},
   "carol": {}
 }}
EOF
assert_equals "0" "$(carpoolValidateMembers "${_cpMembers}" ",0,7,12,"; echo $?)" "carpoolValidateMembers: 合法文件通过"
assert_equals "" "$(carpoolValidateMembers "${_cpMembers}" ",0,7,12,")" "carpoolValidateMembers: 合法文件不打印原因"
assert_equals "0" "$(carpoolValidateMembers "${_cpMembers}" ",0,7,12," '{"dave":"11111111-1111-1111-1111-111111111111"}'; echo $?)" "carpoolValidateMembers: 别人的 uuid 不同就不算撞车"
_cpOut=$(carpoolValidateMembers "${_cpMembers}" ",0,7,12," '{}' '[]' '{"alice":"550E8400-E29B-41D4-A716-446655440000"}')
assert_equals "1" "$?" "校验: 文件里的 uuid 撞上另一成员在 state 里的凭据，返回 1"
cp_assert_contains "${_cpOut}" "成员 bob-x 的 uuid 正被成员 alice 使用" "校验: 点名两个成员（大小写不同也算撞）"
assert_equals "0" "$(carpoolValidateMembers "${_cpMembers}" ",0,7,12," '{}' '[]' '{"bob-x":"550e8400-e29b-41d4-a716-446655440000","alice":"11111111-1111-1111-1111-111111111111"}' >/dev/null; echo $?)" "校验: 自己在 state 里的凭据不算撞车"
assert_equals '{"alice":"u1","bob":""}' "$(carpoolMemberUuids '{"members":{"alice":{"uuid":"u1"},"bob":{}}}')" "carpoolMemberUuids: 取每个成员的 uuid，没有的给空串"

# cp_expect_error JSON 期待子串 说明 [INSTALLED] [FOREIGN]
cp_expect_error() {
    printf '%s\n' "$1" > "${_cpMembers}"
    local out rc
    out=$(carpoolValidateMembers "${_cpMembers}" "${4:-,0,7,12,}" "${5:-{\}}")
    rc=$?
    assert_equals "1" "${rc}" "$3: 返回 1"
    cp_assert_contains "${out}" "$2" "$3: 原因里有「$2」"
}
cp_expect_error '{"members": {' "不是合法的 JSON" "校验: JSON 坏了"
cp_expect_error '[1,2]' "顶层必须是一个对象" "校验: 顶层不是对象"
cp_expect_error '{"resetDay": 1}' "缺少 members" "校验: 没有 members"
cp_expect_error '{"member": {}, "members": {}}' "不认识的字段 member" "校验: 顶层字段拼错"
cp_expect_error '{"resetDay": 0, "members": {}}' "resetDay 必须是 1–28 的整数，现在是 0" "校验: resetDay 0"
cp_expect_error '{"resetDay": 29, "members": {}}' "现在是 29" "校验: resetDay 29"
cp_expect_error '{"resetDay": 1.5, "members": {}}' "现在是 1.5" "校验: resetDay 小数"
cp_expect_error '{"resetDay": "1", "members": {}}' 'resetDay 必须是' "校验: resetDay 字符串"
cp_expect_error '{"notify": 1, "members": {}}' "notify.notify 的值不合法" "校验: notify 不是对象"
cp_expect_error '{"notify": {"label": ""}, "members": {}}' "notify.label 的值不合法" "校验: label 空"
cp_expect_error '{"notify": {"warnPercent": 101}, "members": {}}' "notify.warnPercent 的值不合法" "校验: warnPercent 超 100"
cp_expect_error '{"notify": {"digestHour": 24}, "members": {}}' "notify.digestHour 的值不合法" "校验: digestHour 24"
cp_expect_error '{"notify": {"expireNoticeDays": -1}, "members": {}}' "notify.expireNoticeDays 的值不合法" "校验: expireNoticeDays 负数"
cp_expect_error '{"notify": {"telegram": "x"}, "members": {}}' "不认识的字段 notify.telegram" "校验: notify 字段拼错"
cp_expect_error '{"members": {"-x": {}}}' "成员名 -x 不合法" "校验: 名字以 - 开头"
cp_expect_error '{"members": {"a b": {}}}' "成员名 a b 不合法" "校验: 名字带空格"
cp_expect_error '{"members": {"alice\n": {}}}' "成员名 alice 不合法" "校验: 名字末尾带换行"
cp_expect_error '{"members": {"alice": {}, "Alice": {}}}' "只差大小写：alice,Alice" "校验: 只差大小写"
cp_expect_error '{"members": {"john-a": {}, "john-b": {}}}' "成员 john-a,john-b 名字的第一段相同" "校验: 订阅键冲突"
cp_expect_error '{"members": {"alice": 1}}' "成员 alice 的值必须是对象" "校验: 成员不是对象"
cp_expect_error '{"members": {"alice": {"quotaGib": 1}}}' "不认识的字段 alice.quotaGib" "校验: 成员字段拼错"
cp_expect_error '{"members": {"alice": {"quotaGiB": -1}}}' "成员 alice 的 quotaGiB 必须是非负整数" "校验: 配额负数"
cp_expect_error '{"members": {"alice": {"quotaGiB": 1.5}}}' "quotaGiB 必须是非负整数" "校验: 配额小数"
cp_expect_error '{"members": {"alice": {"quotaGiB": "100"}}}' "quotaGiB 必须是非负整数" "校验: 配额字符串"
cp_expect_error '{"members": {"alice": {"expire": "2026-02-30"}}}' "成员 alice 的 expire 必须为空或真实存在的" "校验: 2 月 30 日"
cp_expect_error '{"members": {"alice": {"resetDay": 0}}}' "成员 alice 的 resetDay 必须是 1–31 的整数，现在是 0" "校验: 成员 resetDay 0"
cp_expect_error '{"members": {"alice": {"resetDay": 32}}}' "现在是 32" "校验: 成员 resetDay 32"
cp_expect_error '{"members": {"alice": {"resetDay": 3.5}}}' "现在是 3.5" "校验: 成员 resetDay 小数"
cp_expect_error '{"members": {"alice": {"resetDay": "3"}}}' '现在是 "3"' "校验: 成员 resetDay 字符串"
assert_equals "0" "$(printf '%s\n' '{"resetDay": 28, "members": {"alice": {"resetDay": 31}, "bob": {"resetDay": 1}, "carol": {}}}' > "${_cpMembers}"; carpoolValidateMembers "${_cpMembers}" ",0,7,"; echo $?)" \
    "校验: 成员 resetDay 1–31 合法（全局仍限 1–28），不写就跟全局"
cp_expect_error '{"members": {"alice": {"expire": "2026/12/31"}}}' "expire 必须为空或真实存在的" "校验: 日期分隔符错"
cp_expect_error '{"members": {"alice": {"expire": 20261231}}}' "expire 必须为空或真实存在的" "校验: 日期是数字"
cp_expect_error '{"members": {"alice": {"protocols": "x"}}}' 'protocols 必须是 "all" 或非空的协议 ID 数组' "校验: protocols 乱填"
cp_expect_error '{"members": {"alice": {"protocols": []}}}' 'protocols 必须是 "all"' "校验: protocols 空数组"
cp_expect_error '{"members": {"alice": {"protocols": [0, "7"]}}}' 'protocols 必须是 "all"' "校验: protocols 混字符串"
cp_expect_error '{"members": {"alice": {"protocols": [0, 7, 6]}}}' "成员 alice 的协议 6 不能纳入拼车" "校验: 6 不能入拼车"
cp_expect_error '{"members": {"alice": {"protocols": [0, 7, 99]}}}' "协议 99 不能纳入拼车" "校验: 不存在的 ID"
printf '%s\n' '{"members": {"alice": {"protocols": [0, 7, 1, 12]}, "bob": {"protocols": [0, 7]}, "carol": {}}}' > "${_cpMembers}"
assert_equals "0|" "$(carpoolValidateMembers "${_cpMembers}" ",0,7,"; echo "$?")|$(carpoolValidateMembers "${_cpMembers}" ",0,7," 2>&1)" "校验: 子集里点了名、本机没装的协议不算错（卸掉一个协议不该让整份文件校验不过）"
assert_equals "alice 1|alice 12" "$(carpoolPendingProtocols "${_cpMembers}" ",0,7," | tr '\t' ' ' | paste -sd'|' -)" "待生效的协议: 一行一个成员名与协议 ID，\"all\" 与全装了的成员不列"
assert_equals "" "$(carpoolPendingProtocols "${_cpMembers}" ",0,1,7,12,")" "待生效的协议: 都装了就什么都不打印"
_cpPendState=$(jq -c '{members: (.members | with_entries(.value = {status: "active", uuid: "u", protocols: (.value.protocols // "all")}))}' "${_cpMembers}")
assert_equals '["alice","bob","carol"]|["alice","carol"]' \
    "$(carpoolExpectedClients 0 "${_cpPendState}" '[]' | jq -c '[.[].email | sub("-[^-]*$"; "")]')|$(carpoolExpectedClients 1 "${_cpPendState}" '[]' | jq -c '[.[].email | sub("-[^-]*$"; "")]')" \
    "待生效的协议: 对账按协议放人，已装的 0 三个人都有；1 装上之后只有点了它的 alice 和 \"all\" 的 carol"
cp_expect_error '{"members": {"alice": {"protocols": [7, 12]}}}' "protocols 必须包含已安装的协议 0" "校验: 0 必含"
cp_expect_error '{"members": {"alice": {"protocols": [0, 12]}}}' "protocols 必须包含已安装的协议 7" "校验: 7 必含"
assert_equals "0" "$(printf '%s\n' '{"members": {"alice": {"protocols": [1, 12]}}}' > "${_cpMembers}"; carpoolValidateMembers "${_cpMembers}" ",1,12,"; echo $?)" "校验: 没装 0/7 时就不要求它们"
printf '%s\n' '{"members": {"alice": {"protocols": [7, 12]}, "bob": {"protocols": [12]}, "carol": {}, "dave": {"protocols": "all"}, "erin": {"protocols": [0, 7]}}}' > "${_cpMembers}"
assert_equals '{"alice":[0],"bob":[0,7]}|{"bob":[7]}|{}' \
    "$(carpoolMissingRequired "${_cpMembers}" ",0,7,12,")|$(carpoolMissingRequired "${_cpMembers}" ",7,12,")|$(carpoolMissingRequired "${_cpMembers}" ",1,12,")" \
    "缺的必选协议: 只列写了数组、缺了本机装着的 0 / 7 的成员，\"all\" 与没写的不列，没装的不要求"
cp_expect_error '{"members": {"alice": {"uuid": "nope"}}}' "成员 alice 的 uuid 格式不合法" "校验: uuid 格式"
cp_expect_error '{"members": {"alice": {"uuid": "550e8400-e29b-41d4-a716-446655440000\n"}}}' "成员 alice 的 uuid 格式不合法" "校验: uuid 末尾带换行"
cp_expect_error '{"members": {"alice": {"uuid": "550e8400-e29b-41d4-a716-446655440000"}, "bob": {"uuid": "550e8400-e29b-41d4-a716-446655440000"}}}' "成员 alice,bob 使用了同一个 uuid" "校验: 两人同 uuid"
cp_expect_error '{"members": {"alice": {"uuid": "550e8400-e29b-41d4-a716-446655440000"}}}' "成员 alice 的 uuid 已被不归拼车管的账号使用" "校验: uuid 撞上外部账号" ",0,7,12," '{"dave":"550e8400-e29b-41d4-a716-446655440000"}'
cp_expect_error '{"members": {"bob": {}}}' "成员 bob 与不归拼车管的账号 bob-laptop 名字的第一段相同" "校验: 订阅键撞上外部账号（停用时的占位会盖掉他的订阅）" ",0,7,12," '{"bob-laptop":"x"}'
printf '%s\n' '{"members": {"alice": {}, "tom-2": {}}}' > "${_cpMembers}"
_cpOut=$(carpoolValidateMembers "${_cpMembers}" ",0,7," '{}' '["alice","tom"]')
assert_equals "1" "$?" "校验: 新成员的第一段撞上已删除的成员，返回 1"
cp_assert_contains "${_cpOut}" "成员 tom-2 与已删除的成员 tom 名字的第一段相同" "校验: 说出撞上的是哪个已删成员（被删的人拿旧链接会拉到新成员的凭据）"
assert_equals "0" "$(printf '%s\n' '{"members": {"tom": {}}}' > "${_cpMembers}"; carpoolValidateMembers "${_cpMembers}" ",0,7," '{}' '["tom"]' >/dev/null; echo $?)" "校验: 原名加回同一个人不算撞车"
assert_equals "0" "$(printf '%s\n' '{"members": {"alice": {}, "bob": {}}}' > "${_cpMembers}"; carpoolValidateMembers "${_cpMembers}" ",0,7," '{}' '["alice","bob","carol"]' >/dev/null; echo $?)" "校验: 名单里仍在文件中的、第一段不同的都不算撞车"
printf '%s\n' '{"members": {"bob": {}}}' > "${_cpMembers}"
assert_equals "0" "$(carpoolValidateMembers "${_cpMembers}" ",0,7," '{"bob":"x","carol-a":"y"}' >/dev/null; echo $?)" "校验: 与外部账号同名不算订阅键撞车（那是纳入它的写法）"
assert_equals "1" "$(carpoolValidateMembers "${_cpDir}/nope.json" ",0,7," >/dev/null; echo $?)" "校验: 文件不存在返回 1"
printf '%s\n' '{"members": {"alice": {"uuid": "550e8400-e29b-41d4-a716-446655440000"}}}' > "${_cpMembers}"
_cpOut=$(carpoolValidateMembers "${_cpMembers}" ",0,7," '"not-an-object"')
assert_equals "1" "$?" "校验: FOREIGN 参数不是对象（调用方错误）也返回 1，不会当成合法"
cp_assert_contains "${_cpOut}" "INTERNAL" "校验: 调用方错误报成 INTERNAL 并带 jq 原话，不冒充「JSON 不合法」"

# 计费口径与套餐
for _b in out both max; do
    assert_equals "0" "$(printf '{"billing": "%s", "members": {}}\n' "${_b}" > "${_cpMembers}"; carpoolValidateMembers "${_cpMembers}" ",0,7,"; echo $?)" "校验: billing ${_b} 合法"
done
cp_expect_error '{"billing": "in", "members": {}}' 'billing 必须是 "out"、"both" 或 "max"，现在是 "in"' "校验: billing 拼错"
cp_expect_error '{"billing": 1, "members": {}}' "billing 必须是" "校验: billing 是数字"
cp_expect_error '{"billing": ["out"], "members": {}}' "billing 必须是" "校验: billing 是数组"
assert_equals "0" "$(printf '%s\n' '{"plan": {"sizeGB": 1000, "warnPercent": 0, "interface": "eth0"}, "members": {}}' > "${_cpMembers}"; carpoolValidateMembers "${_cpMembers}" ",0,7,"; echo $?)" "校验: plan 三项合法（warnPercent 0 = 关闭）"
assert_equals "0" "$(printf '%s\n' '{"plan": {}, "members": {}}' > "${_cpMembers}"; carpoolValidateMembers "${_cpMembers}" ",0,7,"; echo $?)" "校验: plan 空对象合法"
cp_expect_error '{"plan": 1000, "members": {}}' "plan.plan 的值不合法" "校验: plan 不是对象"
cp_expect_error '{"plan": {"sizeGB": -1}, "members": {}}' "plan.sizeGB 的值不合法" "校验: sizeGB 负数"
cp_expect_error '{"plan": {"sizeGB": 1.5}, "members": {}}' "plan.sizeGB 的值不合法" "校验: sizeGB 小数"
cp_expect_error '{"plan": {"sizeGB": "1000"}, "members": {}}' "plan.sizeGB 的值不合法" "校验: sizeGB 字符串"
cp_expect_error '{"plan": {"warnPercent": 101}, "members": {}}' "plan.warnPercent 的值不合法" "校验: plan.warnPercent 超 100"
cp_expect_error '{"plan": {"interface": ""}, "members": {}}' "plan.interface 的值不合法" "校验: interface 空串"
cp_expect_error '{"plan": {"interface": "a b"}, "members": {}}' "plan.interface 的值不合法" "校验: interface 带空格"
cp_expect_error '{"plan": {"interface": "abcdefghijklmnop"}, "members": {}}' "plan.interface 的值不合法" "校验: interface 16 个字符（内核上限 15）"
cp_expect_error '{"plan": {"interface": "-x"}, "members": {}}' "plan.interface 的值不合法" "校验: interface 以 - 开头"
cp_expect_error '{"plan": {"foo": 1}, "members": {}}' "不认识的字段 plan.foo" "校验: plan 字段拼错"
assert_equals "0" "$(printf '%s\n' '{"plan": {"interface": "abcdefghijklmno"}, "members": {}}' > "${_cpMembers}"; carpoolValidateMembers "${_cpMembers}" ",0,7,"; echo $?)" "校验: interface 正好 15 个字符合法"

# --- 归一化与播种 ---
cat > "${_cpMembers}" <<'EOF'
{"members": {"alice": {}, "bob": {"quotaGiB": 2, "expire": "2026-12-31", "protocols": [7, 0, 7]}}}
EOF
_cpNorm=$(carpoolNormalizeMembers "${_cpMembers}")
assert_equals "1" "$(jq -r '.resetDay' <<<"${_cpNorm}")" "carpoolNormalizeMembers: resetDay 默认 1"
assert_equals "拼车|80|8|3" "$(jq -r '.notify | "\(.label)|\(.warnPercent)|\(.digestHour)|\(.expireNoticeDays)"' <<<"${_cpNorm}")" "carpoolNormalizeMembers: notify 默认值"
assert_equals '"all"' "$(jq -c '.members.alice.protocols' <<<"${_cpNorm}")" "carpoolNormalizeMembers: 省略 protocols 等于 all，原样留到对账时再按已装解析"
assert_equals '0||' "$(jq -r '.members.alice | "\(.quotaBytes)|\(.expire)|\(.uuid)"' <<<"${_cpNorm}")" "carpoolNormalizeMembers: 省略字段的默认值"
assert_equals "2147483648" "$(jq -r '.members.bob.quotaBytes' <<<"${_cpNorm}")" "carpoolNormalizeMembers: quotaGiB 2 = 2×2^30 字节"
assert_equals "[0,7]" "$(jq -c '.members.bob.protocols' <<<"${_cpNorm}")" "carpoolNormalizeMembers: 显式 protocols 去重排序"
assert_equals "null|31" "$(printf '%s\n' '{"members": {"alice": {}, "bob": {"resetDay": 31}}}' > "${_cpMembers}"; carpoolNormalizeMembers "${_cpMembers}" | jq -r '"\(.members.alice.resetDay)|\(.members.bob.resetDay)"')" \
    "carpoolNormalizeMembers: 成员没写 resetDay 记 null（跟全局），写了原样"
printf '%s\n' '{"resetDay": 9.0, "members": {"alice": {"resetDay": 9.0}, "bob": {}}}' > "${_cpMembers}"
_cpNorm9=$(carpoolNormalizeMembers "${_cpMembers}")
assert_equals "9|9|null|2026-12-09|2026-11-09" \
    "$(jq -r '"\(.resetDay)|\(.members.alice.resetDay)|\(.members.bob.resetDay)"' <<<"${_cpNorm9}")|$(carpoolPeriodStart 2026-12-10 "$(jq -r '.resetDay' <<<"${_cpNorm9}")")|$(carpoolPeriodStart 2026-12-05 "$(jq -r '.members.alice.resetDay' <<<"${_cpNorm9}")")" \
    "carpoolNormalizeMembers: 全局与成员的 resetDay 写成 9.0 都取整成 9，拼出的周期起点是正常日期（jq 1.7 会把 9.0 原样拼成 2026-12-9.0）"
printf '%s\n' '{"notify": {"digestHour": null, "label": "L"}, "members": {}}' > "${_cpMembers}"
assert_equals "null|L" "$(carpoolNormalizeMembers "${_cpMembers}" | jq -r '.notify | "\(.digestHour)|\(.label)"')" "carpoolNormalizeMembers: digestHour null（关闭）保留为 null"
assert_equals 'both|{"sizeGB":0,"warnPercent":85,"interface":""}' "$(carpoolNormalizeMembers "${_cpMembers}" | jq -r '"\(.billing)|\(.plan | tojson)"')" "carpoolNormalizeMembers: 口径默认 both，套餐默认 0（不提醒）/ 85% / 自动找网卡"
printf '%s\n' '{"billing": "max", "plan": {"sizeGB": 2000, "warnPercent": 0, "interface": "ens5"}, "members": {}}' > "${_cpMembers}"
assert_equals 'max|{"sizeGB":2000,"warnPercent":0,"interface":"ens5"}' "$(carpoolNormalizeMembers "${_cpMembers}" | jq -r '"\(.billing)|\(.plan | tojson)"')" "carpoolNormalizeMembers: 显式口径与套餐原样保留，warnPercent 0 不被默认值顶掉"
printf '%s\n' '{"plan": {"sizeGB": 500}, "members": {}}' > "${_cpMembers}"
assert_equals '{"sizeGB":500,"warnPercent":85,"interface":""}' "$(carpoolNormalizeMembers "${_cpMembers}" | jq -c '.plan')" "carpoolNormalizeMembers: plan 只写 sizeGB 时其余补默认"

_cpAccounts='[{"name":"alice","uuid":"u1"},{"name":"bob-x","uuid":"u2"},{"name":"3fa85f64-5717-4562-b3fc","uuid":"u3"}]'
_cpSeed=$(carpoolSeedMembers "${_cpAccounts}")
assert_equals '["alice","bob-x","3fa85f64-5717-4562-b3fc"]' "$(jq -c '.members | keys_unsorted' <<<"${_cpSeed}")" "carpoolSeedMembers: 全部账号入册、顺序不变"
assert_equals '{"quotaGiB":0,"expire":"","protocols":"all"}' "$(jq -c '.members.alice' <<<"${_cpSeed}")" "carpoolSeedMembers: 不限额不限期全协议、不写 uuid"
assert_equals 'both|{"sizeGB":0,"warnPercent":85}' "$(jq -r '"\(.billing)|\(.plan | tojson)"' <<<"${_cpSeed}")" "carpoolSeedMembers: 写出口径 both 与套餐两项，车主一眼看得到该填哪里"
printf '%s\n' "${_cpSeed}" > "${_cpMembers}"
assert_equals "0" "$(carpoolValidateMembers "${_cpMembers}" ",0,4,"; echo $?)" "carpoolSeedMembers: 播种出来的文件本身通过校验"

# --- statsquery 汇总 ---
_cpStats='{"stat":[
  {"name":"user>>>alice-VLESS_WS>>>traffic>>>uplink","value":10},
  {"name":"user>>>alice-vless_reality_vision>>>traffic>>>uplink","value":"5"},
  {"name":"user>>>alice-VLESS_WS>>>traffic>>>downlink"},
  {"name":"user>>>bob-x-VLESS_WS>>>traffic>>>downlink","value":7},
  {"name":"inbound>>>VLESSTCP>>>traffic>>>uplink","value":99},
  {"name":"user>>>3fa85f64-5717-4562-b3fc-2c963f66afa6-VLESS_WS>>>traffic>>>uplink","value":1}]}'
_cpSums=$(carpoolSumStats "${_cpStats}")
assert_equals "15" "$(jq -r '.alice.up' <<<"${_cpSums}")" "carpoolSumStats: 数字与字符串形态跨协议相加"
assert_equals "0" "$(jq -r '.alice.down' <<<"${_cpSums}")" "carpoolSumStats: value 键省略当 0"
assert_equals "0|7" "$(jq -r '.["bob-x"] | "\(.up)|\(.down)"' <<<"${_cpSums}")" "carpoolSumStats: 带连字符的名字按成员键汇总"
assert_equals "1" "$(jq -r '.["3fa85f64-5717-4562-b3fc-2c963f66afa6"].up' <<<"${_cpSums}")" "carpoolSumStats: UUID 默认名只剥协议后缀"
# 开启前的裸 UUID 账号与它被拼车改写成「成员键-后缀」之后，计数器名不同，但两种剥法都落到同一个成员键
_cpSums=$(carpoolSumStats '{"stat":[{"name":"user>>>3fa85f64-5717-4562-b3fc-2c963f66afa6>>>traffic>>>uplink","value":3},{"name":"user>>>3fa85f64-5717-4562-b3fc-vless_reality_vision>>>traffic>>>uplink","value":4}]}')
assert_equals '{"3fa85f64-5717-4562-b3fc":{"up":7,"down":0}}' "${_cpSums}" "carpoolSumStats: 裸 UUID 名与改写后的「成员键-后缀」名汇总到同一个键"
assert_equals "3fa85f64-5717-4562-b3fc" "$(carpoolMemberKey "3fa85f64-5717-4562-b3fc-2c963f66afa6")" "carpoolMemberKey: 裸 UUID 名的成员键是去掉末段的 UUID（与 initXrayClients 的剥法一致）"
assert_equals "null" "$(jq -r '.inbound' <<<"${_cpSums}")" "carpoolSumStats: inbound 计数器忽略"
assert_equals "{}" "$(carpoolSumStats '{}')" "carpoolSumStats: 空响应得空对象"
assert_true '! carpoolSumStats "not json" >/dev/null 2>&1' "carpoolSumStats: 非 JSON 返回非零"

# --- state ---
cp_member() { # UUID QUOTA EXPIRE PROTOCOLS UP DOWN STATUS REASON
    jq -cn --arg u "$1" --argjson q "$2" --arg e "$3" --argjson p "$4" --argjson up "$5" --argjson dn "$6" --arg s "$7" --arg r "$8" \
        '{uuid: $u, quotaBytes: $q, expire: $e, protocols: $p, upBytes: $up, downBytes: $dn, status: $s, reason: $r}'
}
cp_state() { # PERIOD MEMBERS_JSON [NOTIFIED_JSON]；口径固定 out（系数 1），口径相关的用例自己改 .billing
    jq -cn --arg p "$1" --argjson m "$2" --argjson n "${3:-{\}}" \
        '{enabled: true, apiPort: 1, period: $p, lastTick: "", billing: "out", pageEnabled: false, pageToken: "", collectFailures: 0, notified: $n, events: [], members: $m}'
}
_cpU1="11111111-1111-1111-1111-111111111111"
_cpU2="22222222-2222-2222-2222-222222222222"
_cpU3="33333333-3333-3333-3333-333333333333"
_cpNotify='{"label":"x","warnPercent":80,"digestHour":8,"expireNoticeDays":3}'
GiB=1073741824

_cpInit=$(carpoolInitialState 23456 2026-10-01)
assert_equals "true|23456|2026-10-01|0" "$(jq -r '"\(.enabled)|\(.apiPort)|\(.period)|\(.members | length)"' <<<"${_cpInit}")" "carpoolInitialState: 开启态、端口、周期、无成员"
assert_equals "1|拼车|80|8|3" "$(jq -r '"\(.resetDay)|\(.notify.label)|\(.notify.warnPercent)|\(.notify.digestHour)|\(.notify.expireNoticeDays)"' <<<"${_cpInit}")" "carpoolInitialState: resetDay 与 notify 的已应用副本带默认值"
assert_equals 'both|{"sizeGB":0,"warnPercent":85,"interface":""}|{}' "$(jq -r '"\(.billing)|\(.plan | tojson)|\(.machine | tojson)"' <<<"${_cpInit}")" "carpoolInitialState: 口径 both、套餐默认、整机还没有读数"
assert_equals "0" "$(carpoolWriteState "${_cpInit}" "${_cpDir}/state.json"; echo $?)" "carpoolWriteState: 写入成功"
assert_equals "${_cpInit}" "$(carpoolReadState "${_cpDir}/state.json")" "carpoolReadState: 读回一致"
assert_equals "1" "$(carpoolReadState "${_cpDir}/absent.json" >/dev/null; echo $?)" "carpoolReadState: 缺文件返回 1"
assert_equals "" "$(ls "${_cpDir}"/state.json.bak.* 2>/dev/null)" "carpoolWriteState: 不留 .bak"

_cpOld=$(cp_state 2026-10-01 "{\"alice\": $(cp_member "${_cpU1}" 0 "" '[0,7]' 5 6 disabled quota), \"gone\": $(cp_member "${_cpU3}" 0 "" '[0]' 1 1 active "")}")
printf '%s\n' '{"members": {"bob": {"uuid": "22222222-2222-2222-2222-222222222222"}, "alice": {"quotaGiB": 1, "expire": "2026-12-31", "protocols": [0]}, "carol": {}, "dave": {}}}' > "${_cpMembers}"
_cpNorm=$(carpoolNormalizeMembers "${_cpMembers}")
_cpMerged=$(carpoolMergeState "${_cpOld}" "${_cpNorm}" "{\"carol\": \"${_cpU3}\", \"zed\": \"zz\"}" 2026-10-20)
assert_equals '["bob","alice","carol","dave"]' "$(jq -c '.members | keys_unsorted' <<<"${_cpMerged}")" "carpoolMergeState: 成员顺序随文件，文件里没有的 gone 删掉"
assert_equals "${_cpU2}" "$(jq -r '.members.bob.uuid' <<<"${_cpMerged}")" "carpoolMergeState: uuid 文件给的优先"
assert_equals "${_cpU1}" "$(jq -r '.members.alice.uuid' <<<"${_cpMerged}")" "carpoolMergeState: 文件没给则沿用旧 state"
assert_equals "${_cpU3}" "$(jq -r '.members.carol.uuid' <<<"${_cpMerged}")" "carpoolMergeState: 都没有则采用 inbound 同名账号"
assert_equals "" "$(jq -r '.members.dave.uuid' <<<"${_cpMerged}")" "carpoolMergeState: 到处都没有留空，由调用方生成"
assert_equals "5|6|disabled|quota" "$(jq -r '.members.alice | "\(.upBytes)|\(.downBytes)|\(.status)|\(.reason)"' <<<"${_cpMerged}")" "carpoolMergeState: 旧成员的计数与状态沿用"
assert_equals "${GiB}|2026-12-31|[0]" "$(jq -r '.members.alice | "\(.quotaBytes)|\(.expire)|\(.protocols | tojson)"' <<<"${_cpMerged}")" "carpoolMergeState: 限额三项同步成文件的"
assert_equals "0|0|active|" "$(jq -r '.members.bob | "\(.upBytes)|\(.downBytes)|\(.status)|\(.reason)"' <<<"${_cpMerged}")" "carpoolMergeState: 新成员从零开始、active"
assert_equals "2026-10-01|23456" "$(jq -r '"\(.period)|\(.apiPort)"' <<<"$(carpoolMergeState "${_cpInit}" "${_cpNorm}" '{}' 2026-10-20)")" "carpoolMergeState: 顶层字段不动"
printf '%s\n' '{"resetDay": 20, "notify": {"label": "L", "warnPercent": 50}, "members": {"alice": {}}}' > "${_cpMembers}"
assert_equals "20|L|50|8" "$(carpoolMergeState "${_cpInit}" "$(carpoolNormalizeMembers "${_cpMembers}")" '{}' 2026-10-20 | jq -r '"\(.resetDay)|\(.notify.label)|\(.notify.warnPercent)|\(.notify.digestHour)"')" "carpoolMergeState: resetDay 与 notify 跟文件走"
printf '%s\n' '{"billing": "out", "plan": {"sizeGB": 1000, "interface": "eth1"}, "members": {"alice": {}}}' > "${_cpMembers}"
_cpMerged2=$(carpoolMergeState "$(jq -c '.machine = {rx: 5, tx: 6}' <<<"${_cpInit}")" "$(carpoolNormalizeMembers "${_cpMembers}")" '{}' 2026-10-20)
assert_equals 'out|{"sizeGB":1000,"warnPercent":85,"interface":"eth1"}|{"rx":5,"tx":6}' "$(jq -r '"\(.billing)|\(.plan | tojson)|\(.machine | tojson)"' <<<"${_cpMerged2}")" "carpoolMergeState: 口径与套餐跟文件走，整机读数不动"
_cpOldR=$(cp_state 2026-10-01 "{\"alice\": $(cp_member "${_cpU1}" 0 "" '[0]' 5 6 active '' | jq -c '.resetDay = 3 | .period = "2026-10-03"'),
  \"bob\": $(cp_member "${_cpU2}" 0 "" '[0]' 1 1 active ''), \"erin\": $(cp_member "${_cpU3}" 0 "" '[0]' 1 1 active '' | jq -c '.resetDay = 9 | .period = "2026-10-09"')}")
printf '%s\n' '{"members": {"alice": {"resetDay": 3}, "bob": {"resetDay": 15}, "erin": {}, "carol": {"resetDay": 20}, "dave": {}}}' > "${_cpMembers}"
_cpNormR=$(carpoolNormalizeMembers "${_cpMembers}")
_cpMergedR=$(carpoolMergeState "${_cpOldR}" "${_cpNormR}" '{}' 2026-10-20)
assert_equals "3|2026-10-03|5" "$(jq -r '.members.alice | "\(.resetDay)|\(.period)|\(.upBytes)"' <<<"${_cpMergedR}")" "carpoolMergeState: 成员的重置日与他自己的周期起点沿用"
assert_equals '15|""|2' "$(jq -r '.members.bob | "\(.resetDay)|\(.period | tojson)|\(.upBytes + .downBytes)"' <<<"${_cpMergedR}")" \
    "carpoolMergeState: 老成员改成自己的重置日，起点记空串（判定时从他当天的周期起算、不清零），用量沿用"
assert_equals 'null|""' "$(jq -r '.members.erin | "\(.resetDay)|\(.period | tojson)"' <<<"${_cpMergedR}")" "carpoolMergeState: 改回跟全局的去掉 resetDay，起点同样记空串"
assert_equals "2026-10-01" "$(jq -r '.period' <<<"${_cpMergedR}")" "carpoolMergeState: 全局重置日没变，全局起点不动"
printf '%s\n' '{"resetDay": 9, "members": {"alice": {"resetDay": 3}}}' > "${_cpMembers}"
assert_equals "9|2026-10-09|2026-10-03" "$(carpoolMergeState "${_cpOldR}" "$(carpoolNormalizeMembers "${_cpMembers}")" '{}' 2026-10-20 | jq -r '"\(.resetDay)|\(.period)|\(.members.alice.period)"')" \
    "carpoolMergeState: 全局重置日变了，全局起点换成今天按新日子的本期起点；有自己日子的成员不动"
assert_equals '20|""' "$(jq -r '.members.carol | "\(.resetDay)|\(.period | tojson)"' <<<"${_cpMergedR}")" "carpoolMergeState: 新成员有自己的重置日，起点记空串（判定时不清零）"
assert_equals '["uuid","quotaBytes","expire","protocols","upBytes","downBytes","status","reason"]' "$(jq -c '.members.dave | keys_unsorted' <<<"${_cpMergedR}")" \
    "carpoolMergeState: 跟全局的新成员不写 resetDay 与 period"

# 即时类同步：notify / 在册成员的 quotaBytes 与 expire；resetDay、protocols、uuid、文件里没有的成员不动
printf '%s\n' '{"resetDay": 10, "notify": {"warnPercent": 70}, "members": {"alice": {"quotaGiB": 3, "expire": "2027-01-31", "protocols": [0], "uuid": "22222222-2222-2222-2222-222222222222"}, "newbie": {}}}' > "${_cpMembers}"
_cpSynced=$(carpoolSyncLimits "${_cpMerged}" "$(carpoolNormalizeMembers "${_cpMembers}")")
assert_equals "$(jq -r '.resetDay' <<<"${_cpMerged}")|70" "$(jq -r '"\(.resetDay)|\(.notify.warnPercent)"' <<<"${_cpSynced}")" "carpoolSyncLimits: notify 同步，resetDay 不动（要应用才生效）"
assert_equals "$((3 * GiB))|2027-01-31|[0]|${_cpU1}" "$(jq -r '.members.alice | "\(.quotaBytes)|\(.expire)|\(.protocols | tojson)|\(.uuid)"' <<<"${_cpSynced}")" "carpoolSyncLimits: 配额与到期同步，protocols 与 uuid 不动"
assert_equals '["bob","alice","carol","dave"]' "$(jq -c '.members | keys_unsorted' <<<"${_cpSynced}")" "carpoolSyncLimits: 不增不删成员"
assert_equals "0|" "$(jq -r '.members.bob | "\(.quotaBytes)|\(.expire)"' <<<"${_cpSynced}")" "carpoolSyncLimits: 文件里没有的成员原样"
assert_equals 'both|{"sizeGB":0,"warnPercent":85,"interface":""}' "$(jq -r '"\(.billing)|\(.plan | tojson)"' <<<"${_cpSynced}")" "carpoolSyncLimits: 文件没写口径与套餐时同步成默认值"
printf '%s\n' '{"billing": "max", "plan": {"sizeGB": 3000, "warnPercent": 90}, "members": {}}' > "${_cpMembers}"
_cpSynced2=$(carpoolSyncLimits "$(jq -c '.billing = "out" | .machine = {rx: 1, tx: 2}' <<<"${_cpMerged}")" "$(carpoolNormalizeMembers "${_cpMembers}")")
assert_equals 'max|{"sizeGB":3000,"warnPercent":90,"interface":""}|{"rx":1,"tx":2}' "$(jq -r '"\(.billing)|\(.plan | tojson)|\(.machine | tojson)"' <<<"${_cpSynced2}")" "carpoolSyncLimits: 口径与套餐是即时类字段，下一次 tick 就同步；整机读数不动"

_cpMap='{"0":[{"id":"zz","email":"zed-VLESS_TCP/TLS_Vision"},{"id":"'"${_cpU1}"'","email":"alice-VLESS_TCP/TLS_Vision"}],"4":[{"password":"pp","email":"pat-trojan_tcp"}]}'
assert_equals '{"zed":"zz","pat":"pp"}' "$(carpoolForeignAccounts "${_cpMerged}" "${_cpMap}")" "carpoolForeignAccounts: 不在册的账号 → {名: 凭据}，id 或 password 都认"
assert_equals '{"hy":"hh"}' "$(carpoolForeignAccounts "${_cpMerged}" '{"17":[{"auth":"hh","email":"hy-xray_hysteria2"}]}')" "carpoolForeignAccounts: 17 的凭据在 auth 里也认（撞车校验靠它）"
assert_equals '{}' "$(carpoolForeignAccounts "${_cpMerged}" '{}')" "carpoolForeignAccounts: 空映射得空对象"
assert_equals '{"pat":"pp"}' "$(carpoolForeignAccounts "$(jq -c '.removing = ["zed"]' <<<"${_cpMerged}")" "${_cpMap}")" "carpoolForeignAccounts: 待删的不算外部账号"
_cpRm=$(carpoolMarkRemoved "$(jq -c '.removing = ["zed"]' <<<"${_cpMerged}")" '["pat","zed"]')
assert_equals '["pat","zed"]' "$(jq -c '.removing' <<<"${_cpRm}")" "carpoolMarkRemoved: 并进 removing、去重"
assert_equals "null" "$(carpoolMarkRemoved "${_cpMerged}" '[]' | jq -c '.removing')" "carpoolMarkRemoved: 没人被删时不留空字段"
assert_equals '["gone"]' "$(jq -c '.retiredNames' <<<"${_cpMerged}")" "carpoolMergeState: 文件里没有了的成员记进 retiredNames"
assert_equals '["gone","tom"]' "$(carpoolMergeState "$(jq -c '.retiredNames = ["gone","tom"]' <<<"${_cpOld}")" "${_cpNorm}" '{}' 2026-10-20 | jq -c '.retiredNames')" "carpoolMergeState: 并进已有的 retiredNames、去重"
assert_equals "null" "$(carpoolMergeState "${_cpInit}" "${_cpNorm}" '{}' 2026-10-20 | jq -c '.retiredNames')" "carpoolMergeState: 没人离开时不加 retiredNames"
assert_equals '["alice","bob","carol","dave","pat","tom"]' "$(carpoolRetiredNames "$(jq -c '.retiredNames = ["tom"] | .removing = ["pat"]' <<<"${_cpMerged}")")" \
    "carpoolRetiredNames: 已删的、待删的与在册成员合在一起"
_cpRe=$(jq -c --arg u1 "${_cpU1}" '.members = {alice: {uuid: $u1}, bob: {uuid: "22222222-2222-2222-2222-222222222222"}, carol: {uuid: "33333333-3333-3333-3333-333333333333"}, newbie: {uuid: ""}}' <<<"${_cpMerged}")
assert_equals '{"restore":["bob"],"uuid":[{"name":"carol","from":"99999999-9999-9999-9999-999999999999","to":"33333333-3333-3333-3333-333333333333"}]}' \
    "$(carpoolReenableChanges "${_cpRe}" "{\"alice\": \"${_cpU1}\", \"carol\": \"99999999-9999-9999-9999-999999999999\", \"zed\": \"z\"}")" \
    "carpoolReenableChanges: 记着凭据却不在入站里的要恢复，入站里凭据不同的要改回；还没 UUID 的新成员与外部账号不算"
assert_equals '{"restore":[],"uuid":[]}' "$(carpoolReenableChanges "${_cpRe}" "{\"alice\": \"${_cpU1}\", \"bob\": \"22222222-2222-2222-2222-222222222222\", \"carol\": \"33333333-3333-3333-3333-333333333333\"}")" \
    "carpoolReenableChanges: 关着时没动过账号就没有改动"
assert_equals '{"restore":[],"uuid":[]}' \
    "$(carpoolReenableChanges "$(jq -c '.members.bob.status = "disabled" | .members.bob.reason = "expired" | .members.carol.status = "disabled" | .members.carol.reason = "quota"' <<<"${_cpRe}")" "{\"alice\": \"${_cpU1}\", \"carol\": \"99999999-9999-9999-9999-999999999999\"}")" \
    "carpoolReenableChanges: 已到期 / 超额停用的成员不进入站，不列成放回或改回"
assert_equals '["zed"]' "$(carpoolPruneRemoved "$(jq -c '.removing = ["zed","gone"]' <<<"${_cpMerged}")" "${_cpMap}" | jq -c '.removing')" "carpoolPruneRemoved: inbound 里已经没有的名字清掉"
assert_equals "null" "$(carpoolPruneRemoved "$(jq -c '.removing = ["alice"]' <<<"${_cpMerged}")" "${_cpMap}" | jq -c '.removing')" "carpoolPruneRemoved: 重新加回成员的名字清掉，清空后整个字段删掉"

_cpDiff=$(carpoolDiffMembers "${_cpOld}" "${_cpNorm}" "{\"carol\": \"${_cpU3}\", \"zed\": \"zz\"}")
assert_equals '["bob","carol","dave"]' "$(jq -c '.added' <<<"${_cpDiff}")" "carpoolDiffMembers: 新增"
assert_equals '["gone"]' "$(jq -c '.removed' <<<"${_cpDiff}")" "carpoolDiffMembers: 删除"
assert_equals '[{"name":"alice","from":[0,7],"to":[0]}]' "$(jq -c '.protocols' <<<"${_cpDiff}")" "carpoolDiffMembers: 协议变更"
assert_equals "[{\"name\":\"alice\",\"from\":0,\"to\":${GiB}}]" "$(jq -c '.quota' <<<"${_cpDiff}")" "carpoolDiffMembers: 配额变更"
assert_equals '[{"name":"alice","from":"","to":"2026-12-31"}]' "$(jq -c '.expire' <<<"${_cpDiff}")" "carpoolDiffMembers: 到期变更"
assert_equals '[]' "$(jq -c '.uuid' <<<"${_cpDiff}")" "carpoolDiffMembers: 文件没给 uuid 不算换凭据"
assert_equals '["zed"]' "$(jq -c '.unmanaged' <<<"${_cpDiff}")" "carpoolDiffMembers: 不在文件里的 inbound 账号只列出"
assert_equals '["zed"]' "$(carpoolDiffMembers "${_cpOld}" "${_cpNorm}" '{"gone": "g", "zed": "zz"}' | jq -c '.unmanaged')" \
    "carpoolDiffMembers: 这次要删的成员还在 inbound 里，不再同时列成「未纳入」"
assert_equals '[]' "$(carpoolDiffMembers "$(jq -c '.resetDay = 1' <<<"${_cpOld}")" "${_cpNorm}" '{}' | jq -c '.resetDay')" "carpoolDiffMembers: resetDay 没变不列"
assert_equals '[{"from":20,"to":1}]' "$(carpoolDiffMembers "$(jq -c '.resetDay = 20' <<<"${_cpOld}")" "${_cpNorm}" '{}' | jq -c '.resetDay')" "carpoolDiffMembers: resetDay 变了列出前后"
assert_equals '[{"name":"bob","from":null,"to":15,"sharedFrom":20,"sharedTo":1},{"name":"erin","from":9,"to":null,"sharedFrom":20,"sharedTo":1}]' \
    "$(carpoolDiffMembers "$(jq -c '.resetDay = 20' <<<"${_cpOldR}")" "${_cpNormR}" '{}' | jq -c '.memberResetDay')" \
    "carpoolDiffMembers: 成员重置日变了列出前后与前后的全局日子；没变的 alice、新加的 carol 不列"
assert_equals '[]' "$(carpoolDiffMembers "$(jq -c '.resetDay = 1' <<<"${_cpOld}")" "${_cpNorm}" '{}' | jq -c '.memberResetDay')" "carpoolDiffMembers: 都跟全局时成员重置日不列"
_cpSame=$(jq -c --argjson n "${_cpNorm}" '.billing = $n.billing | .notify = $n.notify | .plan = $n.plan' <<<"${_cpOld}")
assert_equals '[]' "$(carpoolDiffMembers "${_cpSame}" "${_cpNorm}" '{}' | jq -c '.settings')" "carpoolDiffMembers: billing / notify / plan 没变不列"
_cpDiff=$(carpoolDiffMembers "$(jq -c '.billing = "out" | .notify.warnPercent = 50 | .plan.interface = "eth1"' <<<"${_cpSame}")" "${_cpNorm}" '{}')
assert_equals "[\"billing\",\"notify.warnPercent\",\"plan.interface\"]" "$(jq -c '[.settings[].key]' <<<"${_cpDiff}")" "carpoolDiffMembers: 只改 billing / notify / plan 也列出，按子字段"
assert_true '! carpoolDiffIsEmpty "${_cpDiff}"' "carpoolDiffIsEmpty: 只改了设置也算差异"
cp_assert_contains "$(carpoolDiffText "${_cpDiff}")" "设置 notify.warnPercent：50 → 80" "carpoolDiffText: 设置变化写出前后值"
cp_assert_contains "$(carpoolDiffText "$(jq -c '.notify.digestHour = 8' <<<"${_cpSame}" | { read -r o; carpoolDiffMembers "${o}" "$(jq -c '.notify.digestHour = null' <<<"${_cpNorm}")" '{}'; })")" "设置 notify.digestHour：8 → -" "carpoolDiffText: 关掉（null）显示成 -"
printf '%s\n' "{\"members\": {\"alice\": {\"uuid\": \"${_cpU2}\"}}}" > "${_cpMembers}"
assert_equals '["alice"]' "$(carpoolDiffMembers "${_cpOld}" "$(carpoolNormalizeMembers "${_cpMembers}")" '{}' | jq -c '.uuid')" "carpoolDiffMembers: 文件给了不同的 uuid 算换凭据"
printf '%s\n' '{"members": {"alice": {}}}' > "${_cpMembers}"
_cpDiff=$(carpoolDiffMembers "${_cpOld}" "$(carpoolNormalizeMembers "${_cpMembers}")" '{}')
assert_equals '[{"name":"alice","from":[0,7],"to":"all"}]' "$(jq -c '.protocols' <<<"${_cpDiff}")" "carpoolDiffMembers: 数组改成 all 也列出"
cp_assert_contains "$(carpoolDiffText "${_cpDiff}")" "alice 的协议 [0,7] → all" "carpoolDiffText: all 不带引号"
assert_equals '[]' "$(carpoolDiffMembers "$(jq -c '.members.alice.protocols = "all"' <<<"${_cpOld}")" "$(carpoolNormalizeMembers "${_cpMembers}")" '{}' | jq -c '.protocols')" "carpoolDiffMembers: all 没变不列"

_cpUsed=$(carpoolAddUsage "${_cpMerged}" '{"alice":{"up":100,"down":200},"zed":{"up":1,"down":1}}')
assert_equals "105|206" "$(jq -r '.members.alice | "\(.upBytes)|\(.downBytes)"' <<<"${_cpUsed}")" "carpoolAddUsage: 增量累加"
assert_equals "0|0" "$(jq -r '.members.bob | "\(.upBytes)|\(.downBytes)"' <<<"${_cpUsed}")" "carpoolAddUsage: 没有增量的成员不变"
assert_equals "4" "$(jq -r '.members | length' <<<"${_cpUsed}")" "carpoolAddUsage: 不是成员的键丢弃"

# --- 整机网卡用量：默认路由网卡、/proc/net/dev、跨 tick 累加 ---
_cpR4=$'Iface\tDestination\tGateway \tFlags\tRefCnt\tUse\tMetric\tMask\t\tMTU\tWindow\tIRTT\neth1\t00000000\t0101A8C0\t0003\t0\t0\t200\t00000000\t0\t0\t0\neth0\t00000000\t0101A8C0\t0003\t0\t0\t100\t00000000\t0\t0\t0\neth2\t0001A8C0\t00000000\t0001\t0\t0\t0\t00FFFFFF\t0\t0\t0'
_cpV6Lo='00000000000000000000000000000000 00 00000000000000000000000000000000 00 00000000000000000000000000000000 ffffffff 00000001 00000000 00200200       lo'
_cpV6Ens='00000000000000000000000000000000 00 00000000000000000000000000000000 00 fe800000000000000000000000000001 00000400 00000001 00000000 00000003     ens5'
_cpV6Eth1='00000000000000000000000000000000 00 00000000000000000000000000000000 00 fe800000000000000000000000000001 00000100 00000001 00000000 00000003     eth1'
_cpV6Prefix='20010db8000000000000000000000000 40 00000000000000000000000000000000 00 00000000000000000000000000000000 00000100 00000001 00000000 00000001     eth3'
assert_equals '["eth0"]' "$(carpoolDefaultRouteIfaces "${_cpR4}" "")" "carpoolDefaultRouteIfaces: v4 取 metric 最小的默认路由，非默认路由（eth2）不算"
assert_equals '["eth0"]' "$(carpoolDefaultRouteIfaces "${_cpR4}" "${_cpV6Lo}")" "carpoolDefaultRouteIfaces: lo 上的 v6 默认路由（内核的 unreachable 占位）跳过"
assert_equals '["ens5","eth0"]' "$(carpoolDefaultRouteIfaces "${_cpR4}" "${_cpV6Ens}"$'\n'"${_cpV6Lo}")" "carpoolDefaultRouteIfaces: v4 与 v6 走不同网卡就两块都算，升序"
assert_equals '["eth1"]' "$(carpoolDefaultRouteIfaces "${_cpR4}" "${_cpV6Ens}"$'\n'"${_cpV6Eth1}" | jq -c 'map(select(. != "eth0"))')" "carpoolDefaultRouteIfaces: v6 也取 metric 最小的那条"
assert_equals '["eth0"]' "$(carpoolDefaultRouteIfaces $'Iface\tDestination\tGateway \tFlags\tRefCnt\tUse\tMetric\tMask\t\tMTU\tWindow\tIRTT\neth0\t00000000\t0101A8C0\t0003\t0\t0\t0\t00000000\t0\t0\t0' "${_cpV6Prefix}"$'\n00000000000000000000000000000000 00 00000000000000000000000000000000 00 fe800000000000000000000000000001 00000400 00000001 00000000 00000003     eth0')" "carpoolDefaultRouteIfaces: v4 与 v6 同一块网卡只算一次；带前缀的 v6 路由不算默认"
assert_equals '[]' "$(carpoolDefaultRouteIfaces "" "")" "carpoolDefaultRouteIfaces: 读不到路由表得空数组"

_cpDev=$'Inter-|   Receive                                                |  Transmit\n face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed\n    lo: 100 1 0 0 0 0 0 0 100 1 0 0 0 0 0 0\n  eth0: 5000 10 0 0 0 0 0 0 7000 12 0 0 0 0 0 0\n  ens5:123 1 0 0 0 0 0 0 456 2 0 0 0 0 0 0'
assert_equals '{"eth0":{"rx":5000,"tx":7000}}' "$(carpoolNetDevCounters "${_cpDev}" '["eth0"]')" "carpoolNetDevCounters: 取第 1 列收、第 9 列发，没要的网卡（lo、ens5）不出现"
assert_equals '{"ens5":{"rx":123,"tx":456}}' "$(carpoolNetDevCounters "${_cpDev}" '["ens5","nope"]')" "carpoolNetDevCounters: 冒号后不带空格也认；要了但不存在的网卡不出现"
assert_equals '{}' "$(carpoolNetDevCounters "${_cpDev}" '["Inter-","face"]')" "carpoolNetDevCounters: 两行表头不当网卡"
assert_equals '{}' "$(carpoolNetDevCounters "" '["eth0"]')" "carpoolNetDevCounters: 读不到文件得空对象"

cp_sample() { # BOOTID COUNTERS_JSON
    jq -cn --arg b "$1" --argjson c "$2" '{bootId: $b, counters: $c}'
}
_cpM=$(carpoolMachineAdvance '{}' "$(cp_sample b1 '{"eth0":{"rx":5000,"tx":7000}}')")
assert_equals '{"bootId":"b1","ifaces":["eth0"],"last":{"eth0":{"rx":5000,"tx":7000}},"rx":0,"tx":0}' "${_cpM}" "carpoolMachineAdvance: 第一次读数只记基线、不加"
assert_equals "${_cpM}" "$(carpoolMachineAdvance null "$(cp_sample b1 '{"eth0":{"rx":5000,"tx":7000}}')")" "carpoolMachineAdvance: 旧 state 没有 machine（null）同样只记基线"
_cpM=$(carpoolMachineAdvance "${_cpM}" "$(cp_sample b1 '{"eth0":{"rx":6000,"tx":9000},"ens5":{"rx":50,"tx":60}}')")
assert_equals '1000|2000|["ens5","eth0"]|{"rx":50,"tx":60}' "$(jq -r '"\(.rx)|\(.tx)|\(.ifaces | tojson)|\(.last.ens5 | tojson)"' <<<"${_cpM}")" "carpoolMachineAdvance: 同一次开机累加差值；新出现的网卡只记基线"
_cpM=$(carpoolMachineAdvance "${_cpM}" "$(cp_sample b1 '{"eth0":{"rx":6500,"tx":9100},"ens5":{"rx":80,"tx":90}}')")
assert_equals "1530|2130" "$(jq -r '"\(.rx)|\(.tx)"' <<<"${_cpM}")" "carpoolMachineAdvance: 两块网卡的差值相加"
_cpM=$(carpoolMachineAdvance "${_cpM}" "$(cp_sample b2 '{"eth0":{"rx":7000,"tx":10}}')")
assert_equals '8530|2140|b2|["eth0"]' "$(jq -r '"\(.rx)|\(.tx)|\(.bootId)|\(.ifaces | tojson)"' <<<"${_cpM}")" "carpoolMachineAdvance: 换了开机（bootId 变了）本次读数整段算增量，即使比上次大"
_cpM=$(carpoolMachineAdvance "${_cpM}" "$(cp_sample b2 '{"eth0":{"rx":100,"tx":20}}')")
assert_equals "8630|2150" "$(jq -r '"\(.rx)|\(.tx)"' <<<"${_cpM}")" "carpoolMachineAdvance: 同一次开机读数变小（网卡重建）也把本次读数整段算增量"
_cpM2=$(carpoolMachineAdvance "${_cpM}" "$(cp_sample "" '{"eth0":{"rx":150,"tx":30}}')")
assert_equals "8680|2160" "$(jq -r '"\(.rx)|\(.tx)"' <<<"${_cpM2}")" "carpoolMachineAdvance: 读不到 bootId（空）不当重启，照常算差值"
_cpM2=$(carpoolMachineAdvance "$(jq -c '.bootId = ""' <<<"${_cpM}")" "$(cp_sample b3 '{"eth0":{"rx":150,"tx":30}}')")
assert_equals "8680|2160|b3" "$(jq -r '"\(.rx)|\(.tx)|\(.bootId)"' <<<"${_cpM2}")" "carpoolMachineAdvance: 上次没记 bootId 也不当重启"

# --- 判定 ---
cp_judge() { carpoolJudge "$1" "${2:-${_cpNotify}}" "$3" "$4"; }
cp_one() { # NAME MEMBER_JSON [PERIOD] → state
    cp_state "${3:-2026-10-01}" "{\"$1\": $2}"
}
_cpJ=$(cp_judge "$(cp_one alice "$(cp_member "${_cpU1}" $((10 * GiB)) "" '[0]' $((6 * GiB)) $((4 * GiB)) active "")")" "" 2026-10-20 2026-10-01)
assert_equals "disabled|quota" "$(jq -r '.state.members.alice | "\(.status)|\(.reason)"' <<<"${_cpJ}")" "判定: 用量正好等于配额即停用"
assert_equals '[{"type":"disabled","name":"alice","reason":"quota"}]' "$(jq -c '.events' <<<"${_cpJ}")" "判定: 超额发停用事件"
_cpJ=$(cp_judge "$(cp_one alice "$(cp_member "${_cpU1}" $((10 * GiB)) "" '[0]' $((6 * GiB)) $((4 * GiB - 1)) active "")")" '{"label":"x","warnPercent":0,"digestHour":8,"expireNoticeDays":3}' 2026-10-20 2026-10-01)
assert_equals "active|[]" "$(jq -r '"\(.state.members.alice.status)|\(.events | tojson)"' <<<"${_cpJ}")" "判定: 差 1 字节不停用、无事件"
_cpJ=$(cp_judge "$(cp_one alice "$(cp_member "${_cpU1}" 0 "" '[0]' $((900 * GiB)) 0 active "")")" "" 2026-10-20 2026-10-01)
assert_equals "active" "$(jq -r '.state.members.alice.status' <<<"${_cpJ}")" "判定: 配额 0 不限"
_cpJ=$(cp_judge "$(cp_one alice "$(cp_member "${_cpU1}" 0 2026-10-19 '[0]' 0 0 active "")")" "" 2026-10-20 2026-10-01)
assert_equals "disabled|expired" "$(jq -r '.state.members.alice | "\(.status)|\(.reason)"' <<<"${_cpJ}")" "判定: 到期日已过即停用"
_cpJ=$(cp_judge "$(cp_one alice "$(cp_member "${_cpU1}" 0 2026-10-20 '[0]' 0 0 active "")")" "" 2026-10-20 2026-10-01)
assert_equals "active" "$(jq -r '.state.members.alice.status' <<<"${_cpJ}")" "判定: 到期当天仍可用（24:00 失效）"
_cpJ=$(cp_judge "$(cp_one alice "$(cp_member "${_cpU1}" ${GiB} 2026-10-19 '[0]' ${GiB} ${GiB} active "")")" "" 2026-10-20 2026-10-01)
assert_equals "expired" "$(jq -r '.state.members.alice.reason' <<<"${_cpJ}")" "判定: 超额又到期记 expired"
_cpJ=$(cp_judge "$(cp_one alice "$(cp_member "${_cpU1}" $((10 * GiB)) "" '[0]' $((6 * GiB)) $((4 * GiB)) disabled quota)")" "" 2026-10-20 2026-10-01)
assert_equals "disabled|[]" "$(jq -r '"\(.state.members.alice.status)|\(.events | tojson)"' <<<"${_cpJ}")" "判定: 已停用且仍超额，不重复发事件"
_cpJ=$(cp_judge "$(cp_one alice "$(cp_member "${_cpU1}" $((20 * GiB)) "" '[0]' $((6 * GiB)) $((4 * GiB)) disabled quota)")" "" 2026-10-20 2026-10-01)
assert_equals "active|" "$(jq -r '.state.members.alice | "\(.status)|\(.reason)"' <<<"${_cpJ}")" "判定: 配额调高到用量之上立即恢复"
assert_equals '[{"type":"restored","name":"alice"}]' "$(jq -c '.events' <<<"${_cpJ}")" "判定: 恢复发事件"
assert_equals "1" "$(jq -r '.state.subscribeStale' <<<"${_cpJ}")" "判定: 有人恢复就记下订阅待重建"
_cpJ=$(cp_judge "$(jq -c '.subscribeStale = 2' <<<"$(cp_one alice "$(cp_member "${_cpU1}" $((20 * GiB)) "" '[0]' $((6 * GiB)) $((4 * GiB)) disabled quota)")")" "" 2026-10-20 2026-10-01)
assert_equals "3" "$(jq -r '.state.subscribeStale' <<<"${_cpJ}")" "判定: 待重建记的是次数，上一次还没建完时接着加"
_cpJ=$(cp_judge "$(cp_one alice "$(cp_member "${_cpU1}" 0 "" '[0]' 0 0 active "")")" "" 2026-10-20 2026-10-01)
assert_equals "null|4" "$(jq -r '.state.subscribeStale' <<<"${_cpJ}")|$(carpoolSubscribeStaleMark '{"subscribeStale":3}' | jq -r '.subscribeStale')" \
    "判定: 没人恢复时 state 里没有这一项；carpoolSubscribeStaleMark 置位是加一"
_cpJ=$(cp_judge "$(cp_one alice "$(cp_member "${_cpU1}" 0 "" '[0]' $((6 * GiB)) $((4 * GiB)) disabled quota)")" "" 2026-10-20 2026-10-01)
assert_equals "active" "$(jq -r '.state.members.alice.status' <<<"${_cpJ}")" "判定: 配额改成 0（不限）立即恢复"
_cpJ=$(cp_judge "$(cp_one alice "$(cp_member "${_cpU1}" 0 2026-11-30 '[0]' 0 0 disabled expired)")" "" 2026-10-20 2026-10-01)
assert_equals "active" "$(jq -r '.state.members.alice.status' <<<"${_cpJ}")" "判定: 到期日延后立即恢复"
_cpJ=$(cp_judge "$(cp_one alice "$(cp_member "${_cpU1}" 0 "" '[0]' 0 0 disabled manual)")" "" 2026-10-20 2026-10-01)
assert_equals "disabled|manual|[]" "$(jq -r '"\(.state.members.alice.status)|\(.state.members.alice.reason)|\(.events | tojson)"' <<<"${_cpJ}")" "判定: manual 永不自动恢复"

# 计费口径：成员用量 = 系数 × 上下行合计，both 为 2，out / max 为 1；原始字节照存
_cpB=$(cp_one alice "$(cp_member "${_cpU1}" $((10 * GiB)) "" '[0]' $((3 * GiB)) $((2 * GiB)) active "")")
assert_equals "disabled|quota" "$(cp_judge "$(jq -c '.billing = "both"' <<<"${_cpB}")" "" 2026-10-20 2026-10-01 | jq -r '.state.members.alice | "\(.status)|\(.reason)"')" "口径 both: 3+2 GiB 按 10 GiB 计，正好到 10 GiB 配额即停用"
assert_equals "active" "$(cp_judge "$(jq -c '.billing = "out"' <<<"${_cpB}")" "" 2026-10-20 2026-10-01 | jq -r '.state.members.alice.status')" "口径 out: 按 5 GiB 计，不停用"
assert_equals "active" "$(cp_judge "$(jq -c '.billing = "max"' <<<"${_cpB}")" "" 2026-10-20 2026-10-01 | jq -r '.state.members.alice.status')" "口径 max: 按 5 GiB 计，不停用"
assert_equals "disabled" "$(cp_judge "$(jq -c 'del(.billing)' <<<"${_cpB}")" "" 2026-10-20 2026-10-01 | jq -r '.state.members.alice.status')" "state 没有 billing（升级前的旧 state）按 both 算"
assert_equals "$((3 * GiB))|$((2 * GiB))" "$(cp_judge "$(jq -c '.billing = "both"' <<<"${_cpB}")" "" 2026-10-20 2026-10-01 | jq -r '.state.members.alice | "\(.upBytes)|\(.downBytes)"')" "口径只在判定时乘，state 里存的还是原始字节"
_cpJ=$(cp_judge "$(cp_state 2026-10-01 "{\"alice\": $(cp_member "${_cpU1}" $((10 * GiB)) "" '[0]' $((3 * GiB)) $((1 * GiB)) active "")}" | jq -c '.billing = "both"')" "" 2026-10-20 2026-10-01)
assert_equals "warn|80|$((8 * GiB))|$((10 * GiB))" "$(jq -r '.events[0] | "\(.type)|\(.percent)|\(.used)|\(.quota)"' <<<"${_cpJ}")" "口径 both: 成员预警的百分比与已用都是按口径乘过的值"

# 新周期：清零、quota 停用者恢复、到期者不恢复、notified 清空、周期事件带上期用量
_cpS=$(cp_state 2026-09-01 "{
  \"alice\": $(cp_member "${_cpU1}" ${GiB} "" '[0]' ${GiB} 5 disabled quota),
  \"bob\": $(cp_member "${_cpU2}" ${GiB} 2026-09-30 '[0]' ${GiB} 0 disabled quota),
  \"carol\": $(cp_member "${_cpU3}" 0 2026-09-15 '[0]' 3 4 disabled expired),
  \"dave\": $(cp_member "44444444-4444-4444-4444-444444444444" 0 "" '[0]' 9 9 active '')}" '{"warn:alice":true}')
_cpJ=$(cp_judge "${_cpS}" "" 2026-10-02 2026-10-01)
assert_equals "2026-10-01" "$(jq -r '.state.period' <<<"${_cpJ}")" "新周期: period 更新"
assert_equals "0" "$(jq -r '[.state.members[] | .upBytes + .downBytes] | add' <<<"${_cpJ}")" "新周期: 全员清零"
assert_equals "{}" "$(jq -c '.state.notified' <<<"${_cpJ}")" "新周期: 预警去重键清掉"
_cpTickKeys='{"digest:2026-10-02":true,"invalid:f1":true,"collect:failed":true,"tx:failed":true}'
assert_equals "${_cpTickKeys}" "$(cp_judge "$(jq -c --argjson k "${_cpTickKeys}" '.notified += $k | .notified["expire:dave:2026-10-03"] = true' <<<"${_cpS}")" "" 2026-10-02 2026-10-01 | jq -c '.state.notified')" \
    "新周期: 摘要、文件无效、采集与对账失败的键留着，到期提醒键清掉"
assert_equals "active|" "$(jq -r '.state.members.alice | "\(.status)|\(.reason)"' <<<"${_cpJ}")" "新周期: 超额停用者恢复"
assert_equals "disabled|expired" "$(jq -r '.state.members.bob | "\(.status)|\(.reason)"' <<<"${_cpJ}")" "新周期: 超额且已到期的翻成 expired、不恢复"
assert_equals "disabled|expired" "$(jq -r '.state.members.carol | "\(.status)|\(.reason)"' <<<"${_cpJ}")" "新周期: 到期停用者保持"
assert_equals "active" "$(jq -r '.state.members.dave.status' <<<"${_cpJ}")" "新周期: 正常成员不动"
assert_equals "period|null|$((GiB + 5))|18|null" "$(jq -r '.events[0] | "\(.type)|\(.name)|\(.usage.alice)|\(.usage.dave)|\(.machine)"' <<<"${_cpJ}")" "新周期: 全局周期事件不带名字、带上期各人用量（按口径），没有整机读数时 machine 为 null"
assert_equals '["period","restored"]' "$(jq -c '[.events[].type]' <<<"${_cpJ}")" "新周期: 只有 alice 的恢复事件，bob 不发恢复"
_cpMach='{"bootId":"b1","ifaces":["eth0"],"last":{"eth0":{"rx":9000,"tx":8000}},"rx":300,"tx":200}'
_cpJ=$(cp_judge "$(jq -c --argjson m "${_cpMach}" '.machine = $m | .billing = "both" | .notified["plan:warn"] = true' <<<"${_cpS}")" "" 2026-10-02 2026-10-01)
assert_equals '0|0|b1|{"eth0":{"rx":9000,"tx":8000}}|["eth0"]' "$(jq -r '.state.machine | "\(.rx)|\(.tx)|\(.bootId)|\(.last | tojson)|\(.ifaces | tojson)"' <<<"${_cpJ}")" "新周期: 整机累计归零，基线与 bootId 保留（下个 tick 照常算差值）"
assert_equals "{}" "$(jq -c '.state.notified' <<<"${_cpJ}")" "新周期: 整机预警的去重键一起清掉"
assert_equals "500|$(((GiB + 5) * 2))" "$(jq -r '.events[0] | "\(.machine)|\(.usage.alice)"' <<<"${_cpJ}")" "新周期: 周期事件带上期整机用量（both = 收 + 发）与按口径乘过的成员用量"
assert_equals "300|200" "$(cp_judge "$(jq -c --argjson m "${_cpMach}" '.machine = $m' <<<"${_cpS}")" "" 2026-09-20 2026-09-01 | jq -r '.state.machine | "\(.rx)|\(.tx)"')" "同一周期内判定不动整机累计"

# 成员各自的重置日：有自己日子的按他的周期清零、起点记在他的 .period；跟全局的随全局周期
cp_used() { jq -r --arg n "$1" '.state.members[$n] | "\(.upBytes + .downBytes)|\(.period)"'; } # NAME → 已用|起点
_cpS=$(cp_state 2026-10-01 "{\"alice\": $(cp_member "${_cpU1}" $((10 * GiB)) "" '[0]' $((6 * GiB)) $((4 * GiB)) disabled quota | jq -c '.resetDay = 15 | .period = "2026-09-15"'),
  \"bob\": $(cp_member "${_cpU2}" 0 "" '[0]' 3 4 active '')}" '{"warn:alice":true,"expire:alice:2026-10-20":true,"warn:bob":true,"expire:bob:2026-10-20":true}')
_cpJ=$(cp_judge "${_cpS}" "" 2026-10-15 2026-10-01)
assert_equals "0|2026-10-15|active|7|null" "$(cp_used alice <<<"${_cpJ}")|$(jq -r '.state.members.alice.status' <<<"${_cpJ}")|$(cp_used bob <<<"${_cpJ}")" \
    "成员重置日: 到了他的日子只清他、超额停用的恢复，跟全局的不动"
assert_equals '{"warn:bob":true,"expire:bob:2026-10-20":true}' "$(jq -c '.state.notified' <<<"${_cpJ}")" "成员重置日: 只清他的预警与到期提醒键"
assert_equals "[{\"type\":\"period\",\"name\":\"alice\",\"usage\":{\"alice\":$((10 * GiB))},\"machine\":null},{\"type\":\"restored\",\"name\":\"alice\"}]" "$(jq -c '.events' <<<"${_cpJ}")" \
    "成员重置日: 他的周期事件带名字和他一人的用量，不发全局事件"
assert_equals "2026-10-01" "$(jq -r '.state.period' <<<"${_cpJ}")" "成员重置日: 全局周期起点不动"
_cpJ=$(cp_judge "$(jq -c '.period = "2026-09-01"' <<<"${_cpS}")" "" 2026-10-02 2026-10-01)
assert_equals "$((10 * GiB))|2026-09-15|0|null" "$(cp_used alice <<<"${_cpJ}")|$(cp_used bob <<<"${_cpJ}")" "成员重置日: 全局换周期清跟全局的，不碰有自己日子的"
assert_equals '{"warn:alice":true,"expire:alice:2026-10-20":true}' "$(jq -c '.state.notified' <<<"${_cpJ}")" "成员重置日: 全局换周期只清跟全局的人的键"
assert_equals '[{"type":"period","usage":{"bob":7},"machine":null}]' "$(jq -c '.events' <<<"${_cpJ}")" "成员重置日: 全局事件只列跟全局的成员"
_cpJ=$(cp_judge "$(cp_state 2026-10-01 "{\"carol\": $(cp_member "${_cpU3}" 0 "" '[0]' 5 0 active '' | jq -c '.resetDay = 25 | .period = ""')}")" "" 2026-10-20 2026-10-01)
assert_equals "5|2026-09-25|[]" "$(cp_used carol <<<"${_cpJ}")|$(jq -c '.events' <<<"${_cpJ}")" "成员重置日: 刚加的成员（起点空串）从他当前的周期起算，不清零、不发事件"
# 改重置日只挪下次重置、不清零：应用一次（合并后判定），到了新日子照常清
cp_change() { # OLD_STATE MEMBERS_FILE_JSON TODAY → 应用后判定的结果
    local merged
    printf '%s\n' "$2" >"${_cpMembers}"
    merged=$(carpoolMergeState "$1" "$(carpoolNormalizeMembers "${_cpMembers}")" '{}' "$3")
    cp_judge "${merged}" "" "$3" "$(carpoolPeriodStart "$3" "$(jq -r '.resetDay' <<<"${merged}")")"
}
_cpS=$(cp_state 2026-11-01 "{\"bob\": $(cp_member "${_cpU2}" 0 "" '[0]' 3 4 active '')}")
_cpJ=$(cp_change "${_cpS}" '{"members": {"bob": {"resetDay": 9}}}' 2026-11-30)
assert_equals "7|2026-11-09|[]" "$(cp_used bob <<<"${_cpJ}")|$(jq -c '.events' <<<"${_cpJ}")" "改重置日: 11-30 把跟全局（1 号）改成 9 号，不清零，起点落到 11-09"
assert_equals "2026-12-09" "$(carpoolUsageTable "$(jq -c '.state' <<<"${_cpJ}")" 2026-11-30 | cut -f6)" "改重置日: 下次重置挪到 12-09"
_cpJ=$(cp_judge "$(jq -c '.state' <<<"${_cpJ}")" "" 2026-12-09 2026-12-01)
assert_equals "0|2026-12-09|bob" "$(cp_used bob <<<"${_cpJ}")|$(jq -r '.events[0].name' <<<"${_cpJ}")" "改重置日: 到了新日子照常清零"
_cpJ=$(cp_change "$(jq -c '.members.bob.resetDay = 9 | .members.bob.period = "2026-11-09"' <<<"${_cpS}")" '{"members": {"bob": {"resetDay": 20}}}' 2026-11-30)
assert_equals "7|2026-11-20|[]" "$(cp_used bob <<<"${_cpJ}")|$(jq -c '.events' <<<"${_cpJ}")" "改重置日: 自己的 9 号改 20 号，新日子本月已过也不清零"
_cpJ=$(cp_change "$(jq -c '.members.bob.resetDay = 9 | .members.bob.period = "2026-10-09"' <<<"${_cpS}")" '{"members": {"bob": {}}}' 2026-11-05)
assert_equals "7|null|[]" "$(cp_used bob <<<"${_cpJ}")|$(jq -c '.events' <<<"${_cpJ}")" "改重置日: 改回跟全局，全局起点（11-01）晚于他的旧起点（10-09）也不清零"
_cpS=$(jq -c --argjson m "${_cpMach}" '.machine = $m' <<<"${_cpS}")
_cpJ=$(cp_change "${_cpS}" '{"resetDay": 9, "members": {"bob": {}}}' 2026-11-30)
assert_equals "2026-11-09|7|300|200|[]" "$(jq -r '"\(.state.period)|\(.state.members.bob.upBytes + .state.members.bob.downBytes)|\(.state.machine.rx)|\(.state.machine.tx)|\(.events | tojson)"' <<<"${_cpJ}")" \
    "改重置日: 全局 1 号改 9 号，整机与跟全局的成员都不清零，全局起点落到 11-09"
_cpJ=$(cp_change "$(jq -c '.resetDay = 20 | .period = "2026-11-20"' <<<"${_cpS}")" '{"resetDay": 1, "members": {"bob": {}}}' 2026-11-25)
assert_equals "2026-11-01|7|[]" "$(jq -r '"\(.state.period)|\(.state.members.bob.upBytes + .state.members.bob.downBytes)|\(.events | tojson)"' <<<"${_cpJ}")" \
    "改重置日: 全局 20 号改 1 号，起点前移、不清零"
_cpS=$(cp_state 2026-09-01 "{\"alice\": $(cp_member "${_cpU1}" 0 "" '[0]' 1 2 active '' | jq -c '.resetDay = 2 | .period = "2026-09-02"'),
  \"bob\": $(cp_member "${_cpU2}" 0 "" '[0]' 3 4 active '')}" '{"warn:gone":true,"expire:gone:2026-10-09":true,"plan:warn":true,"warn:alice":true,"digest:2026-10-01":true}')
_cpJ=$(cp_judge "${_cpS}" "" 2026-10-02 2026-10-01)
assert_equals '[{"type":"period","usage":{"bob":7},"machine":null},{"type":"period","name":"alice","usage":{"alice":3},"machine":null}]' "$(jq -c '.events' <<<"${_cpJ}")" \
    "成员重置日: 同一天全局与成员都换周期，全局事件在前"
assert_equals '{"digest:2026-10-01":true}' "$(jq -c '.state.notified' <<<"${_cpJ}")" "成员重置日: 全局换周期清掉已删成员的键与整机预警键，tick 级的键留着"
_cpS=$(cp_state 2026-09-01 "{\"alice\": $(cp_member "${_cpU1}" 0 "" '[0]' 1 2 active '' | jq -c '.resetDay = 20 | .period = "2026-09-20"')}")
assert_equals "[]" "$(cp_judge "${_cpS}" "" 2026-10-02 2026-10-01 | jq -c '.events')" "成员重置日: 全是有自己日子的成员又没有整机读数时，全局换周期不发空事件"
assert_equals '[{"type":"period","usage":{},"machine":200}]' "$(cp_judge "$(jq -c --argjson m "${_cpMach}" '.machine = $m' <<<"${_cpS}")" "" 2026-10-02 2026-10-01 | jq -c '.events')" \
    "成员重置日: 有整机读数时全局事件照发，只带整机（out 计发）"

# 整机套餐预警：sizeGB 按十进制 GB（1 = 10^9 字节），整机用量按口径（out = 发、both = 收 + 发、max = 取大）
_cpS=$(cp_state 2026-10-01 "{\"alice\": $(cp_member "${_cpU1}" 0 "" '[0]' 1 1 active '')}" | jq -c '
  .plan = {sizeGB: 1, warnPercent: 85, interface: ""}
  | .machine = {bootId: "b1", ifaces: ["eth0"], last: {}, rx: 500000000, tx: 400000000}')
_cpJ=$(cp_judge "$(jq -c '.billing = "both"' <<<"${_cpS}")" "" 2026-10-20 2026-10-01)
assert_equals '[{"type":"planWarn","percent":90,"used":900000000,"size":1000000000}]' "$(jq -c '.events' <<<"${_cpJ}")" "整机预警: both 下 90% ≥ 85%，发一次，带百分比、用量与套餐"
assert_equals "true" "$(jq -r '.state.notified["plan:warn"]' <<<"${_cpJ}")" "整机预警: 去重键记进 notified"
assert_equals "[]" "$(cp_judge "$(jq -c '.state' <<<"${_cpJ}")" "" 2026-10-21 2026-10-01 | jq -c '.events')" "整机预警: 同一周期不再重复"
assert_equals "[]" "$(cp_judge "$(jq -c '.billing = "out"' <<<"${_cpS}")" "" 2026-10-20 2026-10-01 | jq -c '.events')" "整机预警: out 只计发（40%），不发"
assert_equals "[]" "$(cp_judge "$(jq -c '.billing = "max"' <<<"${_cpS}")" "" 2026-10-20 2026-10-01 | jq -c '.events')" "整机预警: max 取大（50%），不发"
assert_equals "planWarn|50" "$(cp_judge "$(jq -c '.billing = "max" | .plan.warnPercent = 50' <<<"${_cpS}")" "" 2026-10-20 2026-10-01 | jq -r '.events[0] | "\(.type)|\(.percent)"')" "整机预警: max 取大正好到阈值就发"
assert_equals "[]" "$(cp_judge "$(jq -c '.billing = "both" | .plan.warnPercent = 0' <<<"${_cpS}")" "" 2026-10-20 2026-10-01 | jq -c '.events')" "整机预警: warnPercent 0 关闭"
assert_equals "[]" "$(cp_judge "$(jq -c '.billing = "both" | .plan.sizeGB = 0' <<<"${_cpS}")" "" 2026-10-20 2026-10-01 | jq -c '.events')" "整机预警: 没填套餐（sizeGB 0）不提醒"
assert_equals "[]" "$(cp_judge "$(jq -c '.billing = "both" | .machine = {}' <<<"${_cpS}")" "" 2026-10-20 2026-10-01 | jq -c '.events')" "整机预警: 还没有整机读数不提醒"
assert_equals "[]" "$(cp_judge "$(jq -c '.billing = "both" | .machine.ifaces = []' <<<"${_cpS}")" "" 2026-10-20 2026-10-01 | jq -c '.events')" "整机预警: 读数里没有网卡不提醒"
assert_equals "[]" "$(cp_judge "$(jq -c '.billing = "both" | del(.plan)' <<<"${_cpS}")" "" 2026-10-20 2026-10-01 | jq -c '.events')" "整机预警: state 没有 plan（旧 state）不提醒"
assert_equals "true|500000000" "$(carpoolResetUsageState "$(jq -c '.state' <<<"${_cpJ}")" | jq -r '"\(.notified["plan:warn"])|\(.machine.rx)"')" "carpoolResetUsageState: 清零成员不动整机读数与整机预警键（整机是服务商视角）"

# 预警与到期提醒：各发一次，去重键进 notified
_cpS=$(cp_state 2026-10-01 "{\"alice\": $(cp_member "${_cpU1}" $((10 * GiB)) 2026-10-22 '[0]' $((8 * GiB)) 0 active '')}")
_cpJ=$(cp_judge "${_cpS}" "" 2026-10-20 2026-10-01)
assert_equals '["warn","expiring"]' "$(jq -c '[.events[].type]' <<<"${_cpJ}")" "提醒: 用量 80% 与 2 天后到期各发一次"
assert_equals "80|$((8 * GiB))|$((10 * GiB))" "$(jq -r '.events[0] | "\(.percent)|\(.used)|\(.quota)"' <<<"${_cpJ}")" "提醒: 预警事件带百分比与用量"
assert_equals "2026-10-22|2" "$(jq -r '.events[1] | "\(.date)|\(.days)"' <<<"${_cpJ}")" "提醒: 到期事件带日期与剩余天数"
assert_equals '{"warn:alice":true,"expire:alice:2026-10-22":true}' "$(jq -c '.state.notified' <<<"${_cpJ}")" "提醒: 去重键记进 notified"
_cpJ2=$(cp_judge "$(jq -c '.state' <<<"${_cpJ}")" "" 2026-10-21 2026-10-01)
assert_equals "[]" "$(jq -c '.events' <<<"${_cpJ2}")" "提醒: 第二次 tick 不再重复"
_cpJ2=$(cp_judge "$(jq -c '.state | .members.alice.expire = "2026-10-23"' <<<"${_cpJ}")" "" 2026-10-21 2026-10-01)
assert_equals '["expiring"]' "$(jq -c '[.events[].type]' <<<"${_cpJ2}")" "提醒: 改了到期日就再提醒一次"
_cpJ=$(cp_judge "${_cpS}" '{"label":"x","warnPercent":0,"digestHour":8,"expireNoticeDays":0}' 2026-10-20 2026-10-01)
assert_equals "[]" "$(jq -c '.events' <<<"${_cpJ}")" "提醒: 阈值为 0 时关闭"
_cpJ=$(cp_judge "${_cpS}" "" 2026-10-18 2026-10-01)
assert_equals "[]" "$(jq -c '[.events[] | select(.type == "expiring")]' <<<"${_cpJ}")" "提醒: 还有 4 天不提醒（阈值 3）"
_cpJ=$(cp_judge "${_cpS}" "" 2026-10-19 2026-10-01)
assert_equals "3" "$(jq -r '.events[] | select(.type == "expiring") | .days' <<<"${_cpJ}")" "提醒: 正好 3 天提醒"
_cpS=$(cp_state 2026-10-01 "{\"alice\": $(cp_member "${_cpU1}" 0 "" '[0]' 1 1 active '')}")
assert_equals "$(jq -Sc . <<<"${_cpS}")" "$(cp_judge "${_cpS}" "" 2026-10-20 2026-10-01 | jq -Sc '.state')" "判定: 没有变化时 state 原样"
_cpS=$(cp_state 2026-10-01 "{\"alice\": $(cp_member "${_cpU1}" 0 "" '[0]' 1 1 active '' | jq -c '.resetDay = 15 | .period = "2026-10-15"'), \"bob\": $(cp_member "${_cpU2}" 0 "" '[0]' 1 1 active '')}")
assert_equals "$(jq -Sc . <<<"${_cpS}")" "$(cp_judge "${_cpS}" "" 2026-10-20 2026-10-01 | jq -Sc '.state')" "判定: 有自己重置日的成员没换周期时 state 也原样"

_cpEv=$(carpoolAppendEvents "${_cpS}" '[{"type":"period","previous":"x","usage":{"a":{"up":1,"down":2}}},{"type":"disabled","name":"alice","reason":"quota"}]' "2026-10-20 12:00")
assert_equals '[{"time":"2026-10-20 12:00","type":"period"},{"time":"2026-10-20 12:00","type":"disabled","name":"alice","reason":"quota"}]' "$(jq -c '.events' <<<"${_cpEv}")" "carpoolAppendEvents: 只留 type/name/reason 加时间"
_cpMany=$(jq -cn '[range(60) | {type: "restored", name: "m\(.)"}]')
assert_equals "50|m59" "$(carpoolAppendEvents "${_cpS}" "${_cpMany}" now | jq -r '"\(.events | length)|\(.events[-1].name)"')" "carpoolAppendEvents: 最多留 50 条、保最新"

# --- 期望 clients ---
_cpS=$(cp_state 2026-10-01 "{
  \"alice\": $(cp_member "${_cpU1}" 0 "" '[0,7,12]' 0 0 active ''),
  \"bob-x\": $(cp_member "${_cpU2}" 0 "" '[0,7]' 0 0 disabled quota),
  \"carol\": $(cp_member "${_cpU3}" 0 "" '[0,7]' 0 0 active ''),
  \"dave\": $(cp_member "" 0 "" '[0,7,12]' 0 0 active '')}")
_cpCur='[{"id":"zz","email":"zed-vless_reality_vision","flow":"xtls-rprx-vision"},{"id":"old","email":"alice"},{"id":"bb","email":"bob-x-vless_reality_vision"},{"id":"yy","email":"yan-vless_reality_vision"}]'
_cpExp=$(carpoolExpectedClients 7 "${_cpS}" "${_cpCur}")
assert_equals '["zed-vless_reality_vision","yan-vless_reality_vision","alice-vless_reality_vision","carol-vless_reality_vision"]' "$(jq -c '[.[].email]' <<<"${_cpExp}")" "期望 clients: 外部账号原序在前，成员按文件顺序在后，停用者与无 uuid 者不在"
assert_equals "${_cpU1}" "$(jq -r '.[2].id' <<<"${_cpExp}")" "期望 clients: 成员凭据来自 state，不是 inbound 里的旧值"
assert_equals '["zed-vless_reality_vision","alice-vless_reality_vision","carol-vless_reality_vision"]' "$(carpoolExpectedClients 7 "$(jq -c '.removing = ["yan"]' <<<"${_cpS}")" "${_cpCur}" | jq -c '[.[].email]')" "期望 clients: removing 里的名字不再当外部账号留下，即从 inbound 删掉"
assert_equals '{"id":"'"${_cpU1}"'","email":"alice-vless_reality_vision","flow":"xtls-rprx-vision"}' "$(jq -c '.[2]' <<<"${_cpExp}")" "期望 clients: 7 的形状 {id,email,flow}"
assert_equals '{"id":"'"${_cpU1}"'","flow":"xtls-rprx-vision","email":"alice-VLESS_TCP/TLS_Vision"}' "$(carpoolExpectedClients 0 "${_cpS}" '[]' | jq -c '.[0]')" "期望 clients: 0 的形状 {id,flow,email}"
assert_equals '{"id":"'"${_cpU1}"'","email":"alice-VLESS_WS"}' "$(carpoolExpectedClients 1 "$(jq -c '.members.alice.protocols = [0,1,7]' <<<"${_cpS}")" '[]' | jq -c '.[0]')" "期望 clients: 1 的形状 {id,email}"
assert_equals '{"id":"'"${_cpU1}"'","email":"alice-VLESS_Reality_XHTTP"}' "$(carpoolExpectedClients 12 "${_cpS}" '[]' | jq -c '.[0]')" "期望 clients: 12 的形状 {id,email}"
assert_equals '{"id":"'"${_cpU1}"'","email":"alice-VMess_WS","alterId":0}' "$(carpoolExpectedClients 3 "$(jq -c '.members.alice.protocols = [0,3,7]' <<<"${_cpS}")" '[]' | jq -c '.[0]')" "期望 clients: 3 的形状 {id,email,alterId}"
assert_equals '{"password":"'"${_cpU1}"'","email":"alice-trojan_tcp"}' "$(carpoolExpectedClients 4 "$(jq -c '.members.alice.protocols = [0,4,7]' <<<"${_cpS}")" '[]' | jq -c '.[0]')" "期望 clients: 4 的形状 {password,email}"
assert_equals '{"auth":"'"${_cpU1}"'","email":"alice-xray_hysteria2"}' "$(carpoolExpectedClients 17 "$(jq -c '.members.alice.protocols = [0,7,17]' <<<"${_cpS}")" '[]' | jq -c '.[0]')" "期望 clients: 17 的形状 {auth,email}"
assert_equals '["alice-VLESS_Reality_XHTTP"]' "$(carpoolExpectedClients 12 "${_cpS}" '[]' | jq -c '[.[].email]')" "期望 clients: 协议子集——carol 没有 12 就不进 12 的文件"
assert_equals "[]" "$(carpoolExpectedClients 4 "${_cpS}" '[]')" "期望 clients: 没人有该协议时为空数组"
assert_equals '["zed-VLESS_WS","alice-VLESS_WS"]' "$(carpoolExpectedClients 1 "$(jq -c '.members.alice.protocols = "all"' <<<"${_cpS}")" '[{"id":"zz","email":"zed-VLESS_WS"}]' | jq -c '[.[].email]')" \
    "期望 clients: \"all\" 的成员进任何可计量协议的文件，开启之后才装的也算"
assert_equals "1" "$(carpoolExpectedClients 6 "${_cpS}" '[]' >/dev/null 2>&1; echo $?)" "期望 clients: 6 不是拼车协议，返回 1"
assert_true 'carpoolClientsEqual "[{\"id\":\"a\",\"email\":\"x\"}]" "[{\"email\":\"x\",\"id\":\"a\"}]"' "carpoolClientsEqual: 键序无关"
assert_true '! carpoolClientsEqual "[{\"id\":\"a\"},{\"id\":\"b\"}]" "[{\"id\":\"b\"},{\"id\":\"a\"}]"' "carpoolClientsEqual: 元素顺序有关"
assert_true '! carpoolClientsEqual "[{\"id\":\"a\"}]" "[{\"id\":\"a\",\"flow\":\"x\"}]"' "carpoolClientsEqual: 字段多一个就不等"

# 对账载荷：只含有差异的协议；全部一致输出空
_cpMap=$(jq -cn --arg u "${_cpU1}" --arg u3 "${_cpU3}" '{
  "0": [{id: "zz", flow: "xtls-rprx-vision", email: "zed-VLESS_TCP/TLS_Vision"}, {id: $u, flow: "xtls-rprx-vision", email: "alice-VLESS_TCP/TLS_Vision"}, {id: $u3, flow: "xtls-rprx-vision", email: "carol-VLESS_TCP/TLS_Vision"}],
  "7": [{id: "zz", email: "zed-vless_reality_vision", flow: "xtls-rprx-vision"}, {id: "bb", email: "bob-x-vless_reality_vision", flow: "xtls-rprx-vision"}, {id: $u, email: "alice-vless_reality_vision", flow: "xtls-rprx-vision"}, {id: $u3, email: "carol-vless_reality_vision", flow: "xtls-rprx-vision"}],
  "12": [{id: $u, email: "alice-VLESS_Reality_XHTTP"}]}')
_cpPayload=$(carpoolReconcilePayload "${_cpS}" "${_cpMap}")
assert_equals '["7"]' "$(jq -c 'keys' <<<"${_cpPayload}")" "carpoolReconcilePayload: 只有 07 有差异（停用的 bob-x 还在里面）"
assert_equals '["zed-vless_reality_vision","alice-vless_reality_vision","carol-vless_reality_vision"]' "$(jq -c '.["7"] | [.[].email]' <<<"${_cpPayload}")" "carpoolReconcilePayload: 07 的期望值去掉 bob-x、保留外部账号 zed"
assert_equals "" "$(carpoolReconcilePayload "${_cpS}" "$(jq -c 'del(.["7"])' <<<"${_cpMap}")")" "carpoolReconcilePayload: 全部一致时输出空"
assert_equals "0" "$(carpoolReconcilePayload "${_cpS}" "$(jq -c 'del(.["7"])' <<<"${_cpMap}")" >/dev/null; echo $?)" "carpoolReconcilePayload: 全部一致时返回 0"
assert_equals "1" "$(carpoolReconcilePayload "${_cpS}" '{"6": []}' >/dev/null 2>&1; echo $?)" "carpoolReconcilePayload: 映射里出现非拼车协议返回 1"

# --- 占位订阅 ---
assert_equals "a%20b%2Fc%3F%23" "$(carpoolUrlEncode 'a b/c?#')" "carpoolUrlEncode: 保留字百分号编码"
assert_equals "A-z.~_09" "$(carpoolUrlEncode 'A-z.~_09')" "carpoolUrlEncode: unreserved 不动"
assert_equals "%E4%B8%AD" "$(carpoolUrlEncode '中')" "carpoolUrlEncode: 多字节按 UTF-8 字节编码"
_cpLink=$(carpoolPlaceholderDefault "$(carpoolReasonText quota)" | base64 -d)
assert_equals "vless://00000000-0000-0000-0000-000000000000@127.0.0.1:1?encryption=none&security=none&type=tcp#%E6%B5%81%E9%87%8F%E5%B7%B2%E7%94%A8%E5%B0%BD" "${_cpLink}" "占位 default: base64 里一条指向 127.0.0.1:1 的 vless，节点名是编码后的「流量已用尽」"
assert_equals "1" "$(carpoolPlaceholderDefault x | wc -l | tr -d ' ')" "占位 default: 单行 base64"
_cpClash=$(carpoolPlaceholderClash "$(carpoolReasonText expired)")
cp_assert_contains "${_cpClash}" $'proxies:\n  - name: "已到期"\n    type: socks5\n    server: 127.0.0.1\n    port: 1' "占位 clashMeta: socks5 指向 127.0.0.1:1，节点名是原因"
assert_equals '[{"tag":"已被车主停用","type":"socks","server":"127.0.0.1","server_port":1}]' "$(carpoolPlaceholderSingBoxProfile "$(carpoolReasonText manual)")" "占位 sing-box_profiles: 一个 socks 出站"
assert_equals "2|socks|direct" "$(carpoolPlaceholderSingBoxConfig x | jq -r '"\(.outbounds | length)|\(.outbounds[0].type)|\(.outbounds[1].type)"')" "占位 sing-box: 最小配置含该出站与 direct"
assert_equals "x" "$(carpoolReasonText x)" "carpoolReasonText: 未知原因原样返回"

# --- 文案与页面 ---
assert_equals "0 B|1 KiB|1 MiB|1.5 GiB|100 GiB" "$(printf '%s|%s|%s|%s|%s' "$(carpoolFormatBytes 0)" "$(carpoolFormatBytes 1024)" "$(carpoolFormatBytes 1048576)" "$(carpoolFormatBytes 1610612736)" "$(carpoolFormatBytes 107374182400)")" "carpoolFormatBytes: 四档"
assert_equals "alice 已停用（流量已用尽）" "$(carpoolEventText '{"type":"disabled","name":"alice","reason":"quota"}')" "carpoolEventText: 停用"
assert_equals "alice 已恢复" "$(carpoolEventText '{"type":"restored","name":"alice"}')" "carpoolEventText: 恢复"
assert_equals "alice 已用 85%（4.65 GiB / 5.58 GiB）" "$(carpoolEventText '{"type":"warn","name":"alice","percent":85,"used":5000000000,"quota":6000000000}')" "carpoolEventText: 预警"
assert_equals "alice 将于 2026-10-22 到期，还有 2 天" "$(carpoolEventText '{"type":"expiring","name":"alice","date":"2026-10-22","days":2}')" "carpoolEventText: 到期提醒"
assert_equals $'新周期开始，流量已清零；上期用量：\n  alice: 1 KiB\n  bob: 0 B' "$(carpoolEventText '{"type":"period","previous":"2026-09-01","usage":{"alice":1024,"bob":0},"machine":null}')" "carpoolEventText: 周期清零附上期用量"
assert_equals $'新周期开始，流量已清零；上期用量：\n  alice: 1 KiB\n  整机: 812.5 GB' "$(carpoolEventText '{"type":"period","previous":"2026-09-01","usage":{"alice":1024},"machine":812500000000}')" "carpoolEventText: 有整机读数时周期清零多一行整机（十进制单位）"
assert_equals "整机本周期已用套餐的 90%（900 MB / 1 GB）" "$(carpoolEventText '{"type":"planWarn","percent":90,"used":900000000,"size":1000000000}')" "carpoolEventText: 整机套餐预警，十进制单位"

_cpS=$(cp_state 2026-10-15 "{
  \"alice\": $(cp_member "${_cpU1}" $((100 * GiB)) 2026-12-31 '[0,7]' $((100 * GiB)) 1 disabled quota),
  \"bob-x\": $(cp_member "${_cpU2}" 0 "" '[0,7]' 5 6 active '')}")
_cpS=$(carpoolAppendEvents "${_cpS}" '[{"type":"disabled","name":"alice","reason":"quota"}]' "2026-10-31 11:55")
assert_equals $'alice\t100 GiB\t100 GiB\t2026-12-31\t流量已用尽\t2026-11-01\nbob-x\t11 B\t不限\t-\t正常\t2026-11-01' "$(carpoolUsageTable "${_cpS}" 2026-10-31)" "carpoolUsageTable: 名字 已用 配额 到期 状态 下次重置（state 没有 resetDay 按 1 号）"
assert_equals $'2026-11-30\n2026-11-15' "$(carpoolUsageTable "$(jq -c '.resetDay = 15 | .members.alice.resetDay = 31' <<<"${_cpS}")" 2026-10-31 | cut -f6)" "carpoolUsageTable: 有自己重置日的按他的（31 号在 11 月取 30 日），其余按全局"
assert_equals $'alice\tupload=0; download=107374182401; total=107374182400; expire=1798761599\nbob-x\tupload=0; download=11; total=0; expire=0' "$(carpoolUserinfoTable "${_cpS}")" \
    "carpoolUserinfoTable: 用量全记在 download，无配额、无到期发 0，到期算到当天结束（UTC）"
assert_equals "alice	upload=0; download=214748364802; total=107374182400; expire=1798761599" "$(carpoolUserinfoTable "$(jq -c '.billing = "both"' <<<"${_cpS}")" | head -n 1)" \
    "carpoolUserinfoTable: 用量与 carpoolUsage 同一口径，both 算 2 倍，才和配额判定对得上"
assert_equals "" "$(carpoolUserinfoTable "$(jq -c '.enabled = false' <<<"${_cpS}")")" "carpoolUserinfoTable: 没开拼车输出空，订阅响应就不带这个头"
_cpTable=$(carpoolUsageTable "$(jq -c '.billing = "both"' <<<"${_cpS}")" 2026-10-31)
assert_equals $'alice\t200 GiB\t100 GiB\t2026-12-31\t流量已用尽\nbob-x\t22 B\t不限\t-\t正常' "$(cut -f1-5 <<<"${_cpTable}")" "carpoolUsageTable: both 下已用列翻倍，配额列不变"
assert_equals "6" "$(head -1 <<<"${_cpTable}" | awk -F'\t' '{print NF}')" "carpoolUsageTable: 下次重置加在第 6 列，前五列不动（每日摘要按 \$1..\$5 取）"

assert_equals "只计出站|双向（进 + 出）|进出取大|双向（进 + 出）" "$(carpoolBillingText out)|$(carpoolBillingText both)|$(carpoolBillingText max)|$(carpoolBillingText "")" "carpoolBillingText: 三种口径，空按 both"
_cpSum=$(jq -c '.billing = "both" | .plan = {sizeGB: 1000, warnPercent: 85, interface: ""}
  | .members = {a: {upBytes: 200000000000, downBytes: 100000000000}, b: {upBytes: 50000000000, downBytes: 0}}
  | .machine = {bootId: "b", ifaces: ["eth0"], last: {}, rx: 400000000000, tx: 412345678901}' <<<"${_cpS}")
assert_equals "整机本周期 812.34 GB / 套餐 1000 GB（81%）· 成员合计 700 GB · 计费口径：双向（进 + 出）" "$(carpoolMachineSummary "${_cpSum}")" "carpoolMachineSummary: 有套餐有读数时带套餐与百分比，十进制单位，成员合计按口径"
assert_equals "整机本周期 412.34 GB · 成员合计 350 GB · 计费口径：只计出站" "$(carpoolMachineSummary "$(jq -c '.billing = "out" | .plan.sizeGB = 0' <<<"${_cpSum}")")" "carpoolMachineSummary: 没填套餐时只有整机与成员合计；out 只计发"
assert_equals "整机本周期 - · 成员合计 700 GB · 计费口径：双向（进 + 出）" "$(carpoolMachineSummary "$(jq -c '.machine = {}' <<<"${_cpSum}")")" "carpoolMachineSummary: 还没有整机读数时整机写 -，有套餐也不显示百分比"
assert_equals "整机本周期 412.34 GB · 成员合计 350 GB · 计费口径：进出取大" "$(carpoolMachineSummary "$(jq -c '.billing = "max" | del(.plan)' <<<"${_cpSum}")")" "carpoolMachineSummary: max 取大；旧 state 没有 plan 也能出"

printf '%s\n' '{"resetDay": 15, "notify": {"label": "<b>小车</b>&\"x\""}, "members": {"alice": {"quotaGiB": 100, "expire": "2026-12-31"}, "bob-x": {}}}' > "${_cpMembers}"
_cpNorm=$(carpoolNormalizeMembers "${_cpMembers}")
_cpPage=$(carpoolRenderOwnerPage "${_cpS}" "${_cpNorm}" 2026-10-31 "2026-10-31 12:00" '["zed<x>"]' "")
cp_assert_contains "${_cpPage}" '<title>&lt;b&gt;小车&lt;/b&gt;&amp;&quot;x&quot;</title>' "车主页: 标题 HTML 转义"
cp_assert_contains "${_cpPage}" 'zed&lt;x&gt;' "车主页: 未纳入拼车的账号名也转义"
cp_assert_contains "${_cpPage}" '<html lang="zh-CN">' "车主页: 语言跟随服务端"
cp_assert_contains "${_cpPage}" '全局周期自 2026-10-15 · 下次重置 2026-11-15' "车主页: 全局周期与下次重置日"
cp_assert_contains "${_cpPage}" '<tr class="disabled"><td>alice</td><td>100 GiB<div class="bar"><i class="hot" style="width:100%"></i></div></td><td>100 GiB</td><td>100%</td><td>2026-12-31</td><td>2026-11-15</td><td>已停用 · 流量已用尽</td></tr>' "车主页: 停用成员一行"
cp_assert_contains "${_cpPage}" '<tr class="active"><td>bob-x</td><td>11 B</td><td>不限</td><td>-</td><td>-</td><td>2026-11-15</td><td>正常</td></tr>' "车主页: 不限额成员一行"
cp_assert_contains "${_cpPage}" '<th>到期</th><th>下次重置</th><th>状态</th>' "车主页: 表头有下次重置"
cp_assert_contains "$(carpoolRenderOwnerPage "$(jq -c '.members["bob-x"].resetDay = 3' <<<"${_cpS}")" "${_cpNorm}" 2026-10-31 now '[]' '')" '<td>bob-x</td><td>11 B</td><td>不限</td><td>-</td><td>-</td><td>2026-11-03</td>' \
    "车主页: 有自己重置日的成员按他的日子"
cp_assert_contains "$(carpoolRenderOwnerPage "$(carpoolAppendEvents "${_cpS}" '[{"type":"period","name":"bob-x","usage":{"bob-x":1},"machine":null},{"type":"period","usage":{},"machine":1}]' "2026-10-31 12:06")" "${_cpNorm}" 2026-10-31 now '[]' '')" \
    '<li>2026-10-31 12:06 · 新周期开始，流量已清零</li><li>2026-10-31 12:06 · bob-x 的新周期开始，流量已清零</li>' "车主页: 成员自己的周期事件写出名字，全局的照旧"
cp_assert_contains "${_cpPage}" '<li>2026-10-31 11:55 · alice 已停用（流量已用尽）</li>' "车主页: 最近事件"
cp_assert_contains "${_cpPage}" '下次重置 2026-11-15</p><p>整机本周期 - · 成员合计 107.37 GB · 计费口径：只计出站</p><p class="muted">整机、套餐' "车主页: 周期行下面一行整机与成员合计"
cp_assert_contains "${_cpPage}" "1 GiB ≈ 1.074 GB" "车主页: 写明整机按十进制 GB、成员按 GiB"
_cpPage2=$(carpoolRenderOwnerPage "$(jq -c '.billing = "both" | .plan = {sizeGB: 1000, warnPercent: 85, interface: ""} | .machine = {bootId: "b", ifaces: ["eth0"], last: {}, rx: 100000000000, tx: 150000000000}' <<<"${_cpS}")" "${_cpNorm}" 2026-10-31 now '[]' '')
cp_assert_contains "${_cpPage2}" '<p>整机本周期 250 GB / 套餐 1000 GB（25%）· 成员合计 214.74 GB · 计费口径：双向（进 + 出）</p>' "车主页: 有套餐与读数时整机一行带百分比"
cp_assert_contains "${_cpPage2}" '<td>alice</td><td>200 GiB<div class="bar">' "车主页: both 下成员已用列按口径翻倍"
cp_assert_contains "${_cpPage2}" '<td>200%</td>' "车主页: 百分比也按口径算"
cp_assert_not_contains "${_cpPage2}" 'eth0' "车主页: 不写网卡名"
cp_assert_contains "$(carpoolRenderOwnerPage "$(carpoolAppendEvents "${_cpS}" '[{"type":"planWarn","percent":90,"used":1,"size":2}]' "2026-10-31 12:05")" "${_cpNorm}" 2026-10-31 now '[]' '')" '<li>2026-10-31 12:05 · 整机用量预警</li>' "车主页: 整机预警事件有文案"
cp_assert_not_contains "${_cpPage}" "${_cpU1}" "车主页: 不含任何 UUID"
cp_assert_not_contains "${_cpPage}" '<script' "车主页: 无脚本"
cp_assert_not_contains "${_cpPage}" 'http' "车主页: 无外链"
cp_assert_not_contains "${_cpPage}" 'Proxy-agent' "车主页: 无脚本名"
_cpPage=$(carpoolRenderOwnerPage "${_cpS}" "${_cpNorm}" 2026-10-31 now '[]' '配置文件有改动未应用')
cp_assert_contains "${_cpPage}" '<p class="warn">配置文件有改动未应用</p>' "车主页: 待应用提示"
cp_assert_not_contains "${_cpPage}" '未纳入拼车的账号' "车主页: 没有外部账号就不显示那段"
assert_equals "1" "$(grep -c '<p>还没有成员</p>' <<<"$(carpoolRenderOwnerPage "$(cp_state 2026-10-01 '{}')" "${_cpNorm}" 2026-10-31 now)")" "车主页: 没有成员时的提示"
_cpPage=$(carpoolRenderMemberPage "${_cpS}" "${_cpNorm}" bob-x 2026-10-31 "2026-10-31 12:00")
cp_assert_contains "${_cpPage}" '<h1>&lt;b&gt;小车&lt;/b&gt;&amp;&quot;x&quot; · bob-x</h1>' "成员页: 标题是标签加本人名"
cp_assert_contains "${_cpPage}" '本周期自 2026-10-15 · 下次重置 2026-11-15' "成员页: 跟全局的显示全局周期"
cp_assert_contains "$(carpoolRenderMemberPage "$(jq -c '.members["bob-x"] += {resetDay: 3, period: "2026-10-03"}' <<<"${_cpS}")" "${_cpNorm}" bob-x 2026-10-31 now)" '本周期自 2026-10-03 · 下次重置 2026-11-03' \
    "成员页: 有自己重置日的显示他自己的周期"
cp_assert_contains "$(carpoolRenderMemberPage "$(jq -c '.members["bob-x"] += {resetDay: 3, period: ""}' <<<"${_cpS}")" "${_cpNorm}" bob-x 2026-10-31 now)" '本周期自 2026-10-03 · 下次重置 2026-11-03' \
    "成员页: 刚加、还没判定过（起点是空串）的按今天算"
cp_assert_contains "${_cpPage}" '<tr><th>已用</th><td>11 B</td></tr><tr><th>配额</th><td>不限</td></tr><tr><th>计费口径</th><td>只计出站</td></tr><tr><th>到期</th><td>-</td></tr><tr><th>状态</th><td>正常</td></tr>' "成员页: 五行，含计费口径"
cp_assert_not_contains "${_cpPage}" 'alice' "成员页: 看不到别人"
cp_assert_not_contains "${_cpPage}" "${_cpU2}" "成员页: 不含本人 UUID"
_cpPage=$(carpoolRenderMemberPage "${_cpS}" "${_cpNorm}" alice 2026-10-31 now)
cp_assert_contains "${_cpPage}" '<td>100 GiB (100%)<div class="bar"><i class="hot" style="width:100%"></i></div></td>' "成员页: 有配额时带百分比"
_cpPage=$(carpoolRenderMemberPage "$(jq -c '.billing = "both" | .machine = {bootId: "b", ifaces: ["eth0"], last: {}, rx: 1, tx: 2}' <<<"${_cpS}")" "${_cpNorm}" alice 2026-10-31 now)
cp_assert_contains "${_cpPage}" '<td>200 GiB (200%)<div class="bar">' "成员页: both 下已用与百分比按口径翻倍"
cp_assert_contains "${_cpPage}" '<tr><th>计费口径</th><td>双向（进 + 出）</td></tr>' "成员页: 写明计费口径，成员看得懂为什么是两倍"
cp_assert_not_contains "${_cpPage}" '整机' "成员页: 不显示整机用量"
cp_assert_not_contains "${_cpPage}" "${_cpU1}" "成员页: 仍不含 UUID"
cp_assert_not_contains "${_cpPage}" '<script' "成员页: 无脚本"
cp_assert_not_contains "${_cpPage}" 'http' "成员页: 无外链"
assert_equals "1" "$(carpoolRenderMemberPage "${_cpS}" "${_cpNorm}" nobody 2026-10-31 now >/dev/null; echo $?)" "成员页: 不是成员返回 1"

# --- 关闭分组、清零、差异文案 ---
_cpS=$(cp_state 2026-10-01 "{
  \"a\": $(cp_member "${_cpU1}" ${GiB} "" '[0]' ${GiB} 0 disabled quota),
  \"b\": $(cp_member "${_cpU2}" ${GiB} 2026-10-19 '[0]' ${GiB} 0 disabled quota),
  \"c\": $(cp_member "${_cpU3}" 0 2026-09-01 '[0]' 1 1 disabled expired),
  \"d\": $(cp_member "44444444-4444-4444-4444-444444444444" 0 "" '[0]' 2 2 disabled manual),
  \"e\": $(cp_member "55555555-5555-5555-5555-555555555555" 0 "" '[0]' 3 3 active '')}" '{"warn:a":true,"warn:e":true,"expire:b:2026-10-19":true}')
_cpG=$(carpoolCloseGroups "${_cpS}" 2026-10-20)
assert_equals '{"restore":["a"],"expiredNow":["b"],"keepExpired":["c"],"keepManual":["d"]}' "${_cpG}" "carpoolCloseGroups: 超额未到期恢复、超额已到期翻 expired、到期与手动保持，active 不入组"
_cpClosed=$(carpoolApplyClose "${_cpS}" "${_cpG}" false)
assert_equals "active||disabled|expired|disabled|expired|disabled|manual|active|" "$(jq -r '[.members[] | .status, .reason] | join("|")' <<<"${_cpClosed}")" "carpoolApplyClose: 默认只恢复 restore 组，expiredNow 改 reason"
_cpClosed=$(carpoolApplyClose "${_cpS}" "${_cpG}" true)
assert_equals "active|active|active|active|active" "$(jq -r '[.members[] | .status] | join("|")' <<<"${_cpClosed}")" "carpoolApplyClose: 一并恢复时到期与手动的也放回"
assert_equals "active|" "$(jq -r '.members.b | "\(.status)|\(.reason)"' <<<"$(carpoolApplyClose "${_cpS}" "${_cpG}" true)")" "carpoolApplyClose: 一并恢复时「超额且已到期」的 b 也放回——它就列在「保持停用（已到期）」里，问的正是这一组"
_cpR=$(carpoolResetUsageState "${_cpS}" a)
assert_equals "0|$((GiB))|1" "$(jq -r '"\(.members.a.upBytes)|\(.members.b.upBytes)|\(.members.c.upBytes)"' <<<"${_cpR}")" "carpoolResetUsageState: 单人清零只动那个人"
assert_equals '{"warn:e":true,"expire:b:2026-10-19":true}' "$(jq -c '.notified' <<<"${_cpR}")" "carpoolResetUsageState: 只清那个人的预警去重键"
_cpR=$(carpoolResetUsageState "${_cpS}")
assert_equals "0" "$(jq -r '[.members[] | .upBytes + .downBytes] | add' <<<"${_cpR}")" "carpoolResetUsageState: 全员清零"
assert_equals '{"expire:b:2026-10-19":true}' "$(jq -c '.notified' <<<"${_cpR}")" "carpoolResetUsageState: 全员清零清掉所有预警键、保留到期提醒键"
assert_equals "active|" "$(carpoolJudge "${_cpR}" "${_cpNotify}" 2026-10-20 2026-10-01 | jq -r '.state.members.a | "\(.status)|\(.reason)"')" "清零后判定：超额停用者恢复"
_cpP=$(cp_one alice "$(cp_member "${_cpU1}" 0 "" '[0]' 5 6 active "")" 2026-10-20)
assert_equals "2026-10-01|5|[]" "$(cp_judge "${_cpP}" "" 2026-10-25 2026-10-01 | jq -r '"\(.state.period)|\(.state.members.alice.upBytes)|\(.events | tojson)"')" \
    "判定: 全局起点前移（10-20 → 10-01，如时钟往回拨过）只改起点、不清零"
assert_equals "2026-10-24|0|period" "$(cp_judge "${_cpP}" "" 2026-10-25 2026-10-24 | jq -r '"\(.state.period)|\(.state.members.alice.upBytes)|\(.events[0].type)"')" \
    "判定: 全局起点后移（10-20 → 10-24）就是换周期，当即清零；改重置日不走到这里，合并时已把起点换好"

_cpD='{"added":["new1"],"removed":["gone"],"protocols":[{"name":"alice","from":[0,7],"to":[0]}],"uuid":["bob"],"quota":[{"name":"alice","from":0,"to":1073741824}],"expire":[{"name":"alice","from":"","to":"2026-12-31"}],"resetDay":[{"from":1,"to":20}],"unmanaged":["zed"]}'
assert_true '! carpoolDiffIsEmpty "${_cpD}"' "carpoolDiffIsEmpty: 有差异"
assert_true 'carpoolDiffIsEmpty "{\"added\":[],\"removed\":[],\"protocols\":[],\"uuid\":[],\"quota\":[],\"expire\":[],\"resetDay\":[],\"unmanaged\":[\"zed\"]}"' "carpoolDiffIsEmpty: 只有未纳入账号不算差异"
assert_true '! carpoolDiffIsEmpty "{\"added\":[],\"removed\":[],\"protocols\":[],\"uuid\":[],\"quota\":[],\"expire\":[],\"resetDay\":[{\"from\":1,\"to\":20}],\"unmanaged\":[]}"' "carpoolDiffIsEmpty: 只改了 resetDay 也算差异"
assert_true 'carpoolDiffNeedsConfirm "${_cpD}"' "carpoolDiffNeedsConfirm: 含删除要确认"
assert_true '! carpoolDiffNeedsConfirm "{\"added\":[\"x\"],\"removed\":[],\"protocols\":[],\"uuid\":[],\"quota\":[],\"expire\":[],\"resetDay\":[],\"unmanaged\":[]}"' "carpoolDiffNeedsConfirm: 只新增不用确认"
assert_equals $'新增成员 new1\n删除成员 gone\nalice 的协议 [0,7] → [0]\nbob 换 UUID\nalice 的配额 不限 → 1 GiB\nalice 的到期 - → 2026-12-31\n全局重置日 1 号 → 20 号，管整机和没设自己重置日的成员（已用流量不清零，到下一个新重置日再清）\n未纳入拼车的账号（不动）: zed' "$(carpoolDiffText "${_cpD}")" "carpoolDiffText: 八类差异各一行"
_cpDm='{"added":[],"removed":[],"protocols":[],"uuid":[],"quota":[],"expire":[],"resetDay":[],"memberResetDay":[{"name":"bob","from":null,"to":15,"sharedFrom":1,"sharedTo":1},{"name":"alice","from":31,"to":null,"sharedFrom":1,"sharedTo":1}],"unmanaged":[]}'
assert_true '! carpoolDiffIsEmpty "${_cpDm}"' "carpoolDiffIsEmpty: 只改了成员的重置日也算差异"
assert_equals $'bob 的重置日 跟全局（1 号） → 15 号（已用流量不清零，到下一个新重置日再清）\nalice 的重置日 31 号 → 跟全局（1 号）（已用流量不清零，到下一个新重置日再清）' \
    "$(carpoolDiffText "${_cpDm}")" "carpoolDiffText: 成员重置日写出前后，跟全局的写明全局是几号"

# --- Telegram：配置解析、tick 级通知去重、文案 ---
_cpTg="${_cpDir}/telegram.conf"
printf 'TG_BOT_TOKEN=123456789:AAHxxxxxxxxxxxxxxxxxxxxxxxxxxxx-abc_DEF\nTG_CHAT_ID=-1001234567890\n' >"${_cpTg}"
assert_equals $'123456789:AAHxxxxxxxxxxxxxxxxxxxxxxxxxxxx-abc_DEF\n-1001234567890' "$(carpoolReadTelegramConf "${_cpTg}")" "carpoolReadTelegramConf: 两行输出 token 与 chat id"
printf 'TG_BOT_TOKEN="123456789:AAHxxxxxxxxxxxxxxxxxxxxxxxxxxxx-abc_DEF"\nTG_CHAT_ID= 42 \n' >"${_cpTg}"
assert_equals "42" "$(carpoolReadTelegramConf "${_cpTg}" | sed -n 2p)" "carpoolReadTelegramConf: 引号与空白容忍"
printf 'TG_BOT_TOKEN=nope\nTG_CHAT_ID=42\n' >"${_cpTg}"
assert_true '! carpoolReadTelegramConf "${_cpTg}" >/dev/null' "carpoolReadTelegramConf: token 格式不对返回 1"
printf 'TG_BOT_TOKEN=123456789:AAHxxxxxxxxxxxxxxxxxxxxxxxxxxxx-abc_DEF\nTG_CHAT_ID=abc\n' >"${_cpTg}"
assert_true '! carpoolReadTelegramConf "${_cpTg}" >/dev/null' "carpoolReadTelegramConf: chat id 不是整数返回 1"
printf 'TG_BOT_TOKEN=123456789:AAHxxxxxxxxxxxxxxxxxxxxxxxxxxxx-abc_DEF\n' >"${_cpTg}"
assert_true '! carpoolReadTelegramConf "${_cpTg}" >/dev/null' "carpoolReadTelegramConf: 缺 chat id 返回 1"
assert_true '! carpoolReadTelegramConf "${_cpDir}/absent.conf" >/dev/null' "carpoolReadTelegramConf: 文件缺失返回 1"

_cpS=$(cp_state 2026-10-01 "{\"alice\": $(cp_member "${_cpU1}" 0 "" '[0]' 1 2 active '')}")
_cpS=$(jq -c '.notify = {label: "车", warnPercent: 80, digestHour: 8, expireNoticeDays: 3}' <<<"${_cpS}")
_cpN=$(carpoolTickNotices "${_cpS}" 2026-10-20 7 true f1)
assert_equals "[]" "$(jq -c '.events' <<<"${_cpN}")" "tick 通知: 一切正常、未到摘要时间 → 无事件"
_cpN=$(carpoolTickNotices "${_cpS}" 2026-10-20 8 false f1)
assert_equals '["invalid","digest"]' "$(jq -c '[.events[].type]' <<<"${_cpN}")" "tick 通知: 文件无效 + 到点摘要"
assert_equals '{"invalid:f1":true,"digest:2026-10-20":true}' "$(jq -c '.state.notified' <<<"${_cpN}")" "tick 通知: 去重键记进 notified"
_cpN2=$(carpoolTickNotices "$(jq -c '.state' <<<"${_cpN}")" 2026-10-20 9 false f1)
assert_equals "[]" "$(jq -c '.events' <<<"${_cpN2}")" "tick 通知: 同一文件内容、同一天不再重复"
_cpN2=$(carpoolTickNotices "$(jq -c '.state' <<<"${_cpN}")" 2026-10-21 8 false f2)
assert_equals '["invalid","digest"]' "$(jq -c '[.events[].type]' <<<"${_cpN2}")" "tick 通知: 文件内容变了再提醒一次、新的一天再发摘要"
_cpN=$(carpoolTickNotices "$(jq -c '.notify.digestHour = null' <<<"${_cpS}")" 2026-10-20 23 true f1)
assert_equals "[]" "$(jq -c '.events' <<<"${_cpN}")" "tick 通知: digestHour 为 null 不发摘要"
_cpN=$(carpoolTickNotices "$(jq -c '.collectFailures = 2' <<<"${_cpS}")" 2026-10-20 0 true f1)
assert_equals "[]" "$(jq -c '.events' <<<"${_cpN}")" "tick 通知: 采集失败 2 次还不报"
_cpN=$(carpoolTickNotices "$(jq -c '.collectFailures = 3' <<<"${_cpS}")" 2026-10-20 0 true f1)
assert_equals '[{"type":"collectFailed","count":3}]' "$(jq -c '.events' <<<"${_cpN}")" "tick 通知: 连续 3 次报一次"
_cpN2=$(carpoolTickNotices "$(jq -c '.state | .collectFailures = 7' <<<"${_cpN}")" 2026-10-20 0 true f1)
assert_equals "[]" "$(jq -c '.events' <<<"${_cpN2}")" "tick 通知: 继续失败不重复"
_cpN2=$(carpoolTickNotices "$(jq -c '.state | .collectFailures = 0' <<<"${_cpN}")" 2026-10-20 0 true f1)
assert_equals '[{"type":"collectRecovered"}]|{}' "$(jq -c '.events' <<<"${_cpN2}")|$(jq -c '.state.notified' <<<"${_cpN2}")" "tick 通知: 恢复报一次并清键"
_cpN=$(carpoolTickNotices "$(jq -c '.notified = {"invalid:f1": true, "invalid:f0": true, "digest:2026-10-19": true}' <<<"${_cpS}")" 2026-10-20 8 true f2)
assert_equals '{"digest:2026-10-20":true}' "$(jq -c '.state.notified' <<<"${_cpN}")" "tick 通知: 文件恢复有效清掉文件无效的键，摘要只留当天的键"

assert_equals "配置已应用：新增成员 x" "$(carpoolEventText '{"type":"applied","summary":"新增成员 x"}')" "carpoolEventText: applied"
assert_equals "统计采集已连续失败 3 次" "$(carpoolEventText '{"type":"collectFailed","count":3}')" "carpoolEventText: collectFailed"
assert_equals "拼车已关闭。恢复：a, b；仍停用：c" "$(carpoolEventText '{"type":"closed","restored":"a, b","kept":"c"}')" "carpoolEventText: closed"
assert_equals $'[车]\nalice 已停用（流量已用尽）\nbob 已恢复' "$(carpoolNotifyText 车 '[{"type":"disabled","name":"alice","reason":"quota"},{"type":"restored","name":"bob"}]')" "carpoolNotifyText: 标签一行 + 每事件一行"
assert_equals "" "$(carpoolNotifyText 车 '[]')" "carpoolNotifyText: 没有事件输出空"
assert_equals $'每日摘要 2026-10-20\nalice: 3 B / 不限 · 正常\n整机本周期 - · 成员合计 3 B · 计费口径：只计出站' "$(carpoolDigestText "${_cpS}" 2026-10-20)" "carpoolDigestText: 标题 + 每人一行 + 末尾整机一行"
cp_assert_not_contains "$(carpoolNotifyText 车 '[{"type":"disabled","name":"alice","reason":"quota"}]')$(carpoolDigestText "${_cpS}" 2026-10-20)" "${_cpU1}" "通知文案: 不含 UUID"
_cpEv=$(carpoolAppendEvents "${_cpS}" '[{"type":"digest","date":"x"},{"type":"collectFailed","count":3}]' now)
assert_equals '[{"time":"now","type":"collectFailed","count":3}]' "$(jq -c '.events' <<<"${_cpEv}")" "carpoolAppendEvents: 摘要不进页面事件，collectFailed 带次数"
_cpPage=$(carpoolRenderOwnerPage "${_cpEv}" "${_cpNorm}" 2026-10-31 now '[]' '')
cp_assert_contains "${_cpPage}" "<li>now · 统计采集已连续失败 3 次</li>" "车主页: 采集失败事件有文案"

# --- nginx location 块 ---
_cpBlock=$(carpoolNginxLocationBlock /srv/sub/carpool)
cp_assert_contains "${_cpBlock}" 'location ~ "^/s/carpool/(?<paPageKey>[0-9a-f]{32,64})$" {' "nginx 块: 路径正则只收 32–64 位十六进制，且带引号（裸 {32,64} 会被 nginx 当块括号）"
cp_assert_contains "${_cpBlock}" 'root /srv/sub/carpool;' "nginx 块: 根目录是页面目录"
cp_assert_contains "${_cpBlock}" 'try_files /$paPageKey /s/-;' "nginx 块: 只取捕获名对应的文件；没有这个键就交回站点自己答，不在这个 location 里出 404"
cp_assert_contains "${_cpBlock}" "default-src 'none'; style-src 'unsafe-inline'" "nginx 块: CSP 只放行内联样式"
cp_assert_contains "${_cpBlock}" 'X-Robots-Tag noindex' "nginx 块: 不进搜索引擎"
cp_assert_contains "${_cpBlock}" "default_type 'text/html; charset=utf-8'" "nginx 块: HTML 类型"
assert_equals "1|1" "$(printf '%s|%s' "$(grep -c '# carpool-page-begin' <<<"${_cpBlock}")" "$(grep -c '# carpool-page-end' <<<"${_cpBlock}")")" "nginx 块: 起止标记各一个"
assert_equals "1" "$(grep -c '^    }$' <<<"${_cpBlock}")" "nginx 块: 只有一层花括号，撤掉时按标记删整段不会伤到别的 location"

rm -rf "${_cpDir}"
echo ""

# ============================================================================

# ============================================================================
# 路由总览：打码、账号行、收尾、渲染（lib/topo.sh）
# ============================================================================
echo ""
echo -e "${YELLOW}=== lib/topo.sh ===${NC}"
source lib/topo.sh

assert_equals "203.x.x.x" "$(topoMaskHost 203.0.113.10)" "打码: IPv4 留首段"
assert_equals "2001:x::" "$(topoMaskHost 2001:db8::1)" "打码: IPv6 留首组"
assert_equals "*.com" "$(topoMaskHost n1.example.com)" "打码: 域名只留顶级域"
assert_equals "" "$(topoMaskHost "")" "打码: 空地址还是空"

_tpLabels='{"foreign":"未纳入计量","expire":"到 %s","disabled":"停用：%s","reasonQuota":"超额","reasonExpired":"到期","reasonManual":"手动"}'
_tpIn='[{"id":0,"users":["alice","carol"]},{"id":7,"users":["alice"]},{"id":"chain","chain":true,"users":[]}]'
_tpAcc=$(topoAccounts "${_tpIn}" null '{"alice":"a"}' "${_tpLabels}")
assert_equals 'all|a|[0]|null' "$(jq -r '"\(.[0].protocols)|\(.[0].exit)|\(.[1].protocols | tojson)|\(.[1].exit)"' <<<"${_tpAcc}")" \
    "账号行: 开了全部入站的算 all，链式入站不算；指定的出口带上，其余为 null"
_tpState='{"billing":"both","members":{"alice":{"status":"active","upBytes":536870912,"downBytes":536870912,"quotaBytes":10737418240,"expire":"2026-12-01"},"bob":{"status":"disabled","reason":"quota","upBytes":1,"downBytes":1,"quotaBytes":1,"expire":""}}}'
_tpAcc=$(topoAccounts "${_tpIn}" "${_tpState}" '{}' "${_tpLabels}")
assert_equals '2 GiB|0.2|2 GiB / 10 GiB · 到 2026-12-01' "$(jq -r '.[0] | "\(.short)|\(.ratio)|\(.sub)"' <<<"${_tpAcc}")" \
    "账号行: 用量走 carpoolUsage，both 口径 ×2，手算会少一半"
assert_equals '未纳入计量|true' "$(jq -r '.[] | select(.name == "carol") | "\(.sub)|\(.warn)"' <<<"${_tpAcc}")" "账号行: 拼车开着时入站里有、成员表没有的标未纳入计量"
assert_equals 'disabled|停用：超额' "$(jq -r '.[] | select(.name == "bob") | "\(.status)|\(.sub)"' <<<"${_tpAcc}")" "账号行: 停用的成员不在入站里也列出来"

_tpFin='{"exits":[{"key":"a","rawHost":"198.51.100.20"},{"key":"w","host":"Cloudflare"}]}'
assert_equals '198.x.x.x|Cloudflare|false' "$(topoFinalize "${_tpFin}" false | jq -r '"\(.exits[0].host)|\(.exits[1].host)|\(.exits[0] | has("rawHost"))"')" \
    "收尾: 默认打码，不留原始地址；本来就不是地址的不动"
assert_equals '198.51.100.20' "$(topoFinalize "${_tpFin}" true | jq -r '.exits[0].host')" "收尾: --full 显示全"

_tpModel=$(jq -cn '{lang: "zh-CN", host: "h1", cores: "Xray 26.3.27", generated: "2026-11-06 14:03", maskNote: "已打码",
    labels: {title: "路由总览", colInbound: "入站", colAccount: "账号", colExit: "出口", allProtocols: "全部协议 %s 个账号", followDefault: "跟随默认 %s 个账号",
             pinned: "账号指定", pinnedN: "账号指定 %s 人", issuesTitle: "对不上", footnote: "说明",
             followDefaultPinned: "跟随默认 %s 个账号，%s 指定此出口", people: "%s 人", listSep: "、", onlyProtocols: "仅 %s",
             legendBundle: "图例全部协议", legendOnly: "图例仅这几个", legendRoute: "图例去出口", legendInbound: "图例由入站决定", legendHot: "图例用量", legendBad: "图例没生效", legendOff: "图例停用",
             tableTitle: "按账号", tableProtocols: "协议", tableUsage: "用量 · 到期", tableAll: "全部", tablePinned: "指定", tablePinnedDefault: "指定（也是默认）",
             tableFollow: "跟随默认", tableFollowRules: "跟随默认（按上面的分流）", tableRules: "跟随默认的账号：%s"},
    inbounds: [{id: 0, name: "VLESS+TCP[TLS_Vision]", sub: "tcp :443"}, {id: 7, name: "VLESS+Reality+Vision", sub: "tcp :2053"}],
    accounts: [{name: "alice", status: "active", protocols: "all", exit: "a", sub: "1 GiB", short: "1 GiB", ratio: 0.1},
               {name: "<img src=x>", status: "active", protocols: "all", exit: null, sub: "", short: "", ratio: null},
               {name: "carol", status: "active", protocols: [7], exit: null, sub: "9 GiB", short: "9 GiB", ratio: 0.9, hot: true},
               {name: "bob", status: "disabled", protocols: "all", exit: null, sub: "停用：超额", short: "停用：超额", ratio: null}],
    exits: [{key: "direct", name: "直连", kind: "本机", host: "203.x.x.x", port: ""},
            {key: "a", name: "节点 a", kind: "链式", host: "198.x.x.x", port: 50080, note: "下一跳是中继，共 2 跳"},
            {key: "gone", name: "rocky", kind: "", host: "192.x.x.x", port: "", bad: true, note: "状态文件有，生效配置没有"}],
    flows: [{exit: "a", when: "geosite:netflix"}, {exit: "direct", when: "其余（默认）"}],
    inboundExits: [], issues: ["链路 rocky 没有出站配置"]}')
_tpHtml=$(topoRenderHtml "${_tpModel}")
assert_equals "0" "$?" "渲染: 退出码 0"
cp_assert_contains "${_tpHtml}" "<!DOCTYPE html>" "渲染: 完整的 HTML"
cp_assert_contains "${_tpHtml}" "VLESS+TCP[TLS_Vision]" "渲染: 入站写全称"
cp_assert_contains "${_tpHtml}" "全部协议 2 个账号" "渲染: 全部协议的账号合成一束，不算只开部分协议的 carol 和停用的 bob"
cp_assert_contains "${_tpHtml}" "跟随默认 2 个账号" "渲染: 跟随默认的账号合成一束，算上只开部分协议的 carol"
cp_assert_contains "${_tpHtml}" "账号指定" "渲染: 指定出口的账号单独连线"
cp_assert_contains "${_tpHtml}" "geosite:netflix" "渲染: 分流条件写在连线上"
cp_assert_contains "${_tpHtml}" "下一跳是中继" "渲染: 下一跳是中继时注明"
cp_assert_contains "${_tpHtml}" "198.x.x.x" "渲染: 出口节点标地址"
cp_assert_contains "${_tpHtml}" ":50080" "渲染: 出口节点标端口"
cp_assert_contains "${_tpHtml}" "链路 rocky 没有出站配置" "渲染: 不一致的列在最前"
cp_assert_contains "${_tpHtml}" "node-bad" "渲染: 对不上的出口标红"
cp_assert_contains "${_tpHtml}" "&lt;img src=x&gt;" "渲染: 模型里的文本经过转义"
cp_assert_not_contains "${_tpHtml}" "<img" "渲染: 账号名不能变成标签"
cp_assert_not_contains "${_tpHtml}" "<script" "渲染: 无脚本"
cp_assert_not_contains "${_tpHtml}" "http" "渲染: 不加载外部资源"
assert_equals "0" "$(grep -o 'e-sub' <<<"${_tpHtml}" | grep -c .)" "渲染: 只开部分协议的账号不再连到入站（几个人协议各不相同时线会交叉成一片）"
cp_assert_contains "${_tpHtml}" ">仅 7</text>" "渲染: 只开部分协议的账号在行左侧写协议编号"
cp_assert_contains "${_tpHtml}" 'class="pid" text-anchor="end">7</text>' "渲染: 入站右侧写协议编号，和账号行的编号对得上"
assert_equals "图例全部协议|图例仅这几个|图例去出口|图例用量|图例没生效|图例停用" "$(grep -oE '<li>.*</li>' <<<"${_tpHtml}" | grep -oE '图例[^<]*' | paste -sd'|' -)" \
    "渲染: 图例只列这张图上出现的画法（没有入站直接决定出口的线，就不列虚线）"

_tpMany=$(jq -c '.accounts = ([range(0; 20) | {name: "m\(.)", status: "active", protocols: "all", exit: null, sub: "1 GiB", short: "1 GiB", ratio: 0.1}])
    | .exits = [.exits[0]] | .flows = [{exit: "direct", when: "全部"}] | .issues = []' <<<"${_tpModel}")
_tpHtml=$(topoRenderHtml "${_tpMany}")
cp_assert_contains "${_tpHtml}" "全部协议 20 个账号" "渲染: 20 个账号也只有一束，不是 20 根线"
assert_equals "0" "$(grep -o 'rx="9.5" class="badge"' <<<"${_tpHtml}" | grep -c .)" "渲染: 没有只开部分协议的账号就没有协议编号徽标"
assert_equals "图例全部协议|图例去出口" "$(grep -oE '图例[^<]*' <<<"${_tpHtml}" | paste -sd'|' -)" "渲染: 没有停用、超额、没生效的出口时图例不列这几项"
cp_assert_not_contains "${_tpHtml}" 'class="issues"' "渲染: 没有不一致就不显示那一块"

# 行为一致的账号只画一根线
_tpTwo=$(jq -c '.accounts = [{name: "alice", status: "active", protocols: "all", exit: "a", sub: "", short: "", ratio: null},
    {name: "ken", status: "active", protocols: "all", exit: "a", sub: "", short: "", ratio: null},
    {name: "carol", status: "active", protocols: [0, 7], exit: null, sub: "", short: "", ratio: null},
    {name: "peggy", status: "active", protocols: [0, 7], exit: null, sub: "", short: "", ratio: null},
    {name: "dave", status: "active", protocols: "all", exit: null, sub: "", short: "", ratio: null}] | .issues = []' <<<"${_tpModel}")
_tpHtml=$(topoRenderHtml "${_tpTwo}")
cp_assert_contains "${_tpHtml}" "账号指定 2 人" "连线: 指定同一出口的两个账号合一束，线上写人数"
assert_equals "1" "$(grep -o '账号指定' <<<"${_tpHtml}" | grep -c .)" "连线: 同一束只有一根线"
assert_equals "1" "$(grep -o 'rx="9.5" class="badge"' <<<"${_tpHtml}" | grep -c .)" "连线: 协议集合相同的两个账号合一束，只写一次协议编号"
cp_assert_contains "${_tpHtml}" ">仅 0 · 7</text>" "连线: 协议编号按 ID 写全"
_tpSame=$(jq -c '.flows = [{exit: "a", when: "全部"}] | .exits = [.exits[1]]
    | .accounts = [{name: "alice", status: "active", protocols: "all", exit: "a", sub: "", short: "", ratio: null},
                   {name: "dave", status: "active", protocols: "all", exit: null, sub: "", short: "", ratio: null}] | .issues = []' <<<"${_tpModel}")
_tpHtml=$(topoRenderHtml "${_tpSame}")
cp_assert_not_contains "${_tpHtml}" ">账号指定<" "连线: 默认只有一个去向、指定的又正好是它时行为一样，并进默认那束"
cp_assert_contains "${_tpHtml}" "跟随默认 1 个账号，alice 指定此出口" "连线: 并进来的指定账号在标签上写明，改了默认他不跟着走"
_tpOne=$(jq -c '.inbounds = [.inbounds[0]] | .flows = [{exit: "direct", when: "全部"}] | .exits = [.exits[0]]
    | .accounts = [{name: "solo", status: "active", protocols: "all", exit: null, sub: "", short: "", ratio: null}] | .issues = []' <<<"${_tpModel}")
assert_equals "0" "$(topoRenderHtml "${_tpOne}" | grep -o 'class="brace' | grep -c .)" "连线: 只有一个入站一个账号时不画大括号"

_tpBare=$(jq -c '.accounts = [] | .inbounds = [{id: "chain", chain: true, name: "链式入站", sub: "tcp :50080"}] | .exits = [.exits[0]] | .flows = []
    | .inboundExits = [{inbound: "chain", exit: "direct", when: "来自入口"}] | .issues = []' <<<"${_tpModel}")
_tpHtml=$(topoRenderHtml "${_tpBare}")
assert_equals "0" "$?" "渲染: 只当链式出口、没有账号的机器也能画"
cp_assert_contains "${_tpHtml}" "来自入口" "渲染: 入站直接决定出口的线标出来"
cp_assert_contains "${_tpHtml}" "图例由入站决定" "渲染: 有入站直接决定出口的线时图例列出虚线"

# 按账号的表：按名字排、停用的放最后；指定、并进默认的指定、跟随默认分开写；分流条件在表上方写一次
_tpHtml=$(topoRenderHtml "$(jq -c '.issues = []' <<<"${_tpModel}")")
_tpTable=$(grep -oE '<table class="acct">.*</table>' <<<"${_tpHtml}")
assert_equals "&lt;img src=x&gt;|alice|carol|bob" "$(grep -oE '<tr><td( class="off")?>[^<]*' <<<"${_tpTable}" | sed -E 's/<tr><td( class="off")?>//' | paste -sd'|' -)" \
    "按账号表: 按名字排，停用的放最后"
cp_assert_contains "${_tpTable}" '节点 a <span class="m">指定</span>' "按账号表: 指定了出口的写出口名和「指定」"
cp_assert_contains "${_tpTable}" '直连 <span class="m">跟随默认（按上面的分流）</span>' "按账号表: 跟随默认又有分流的，行里只写跟随默认，指向表上方的条件"
cp_assert_contains "${_tpHtml}" '跟随默认的账号：geosite:netflix → ' "按账号表: 分流条件在表上方写一次"
cp_assert_contains "${_tpTable}" '<td class="num">7</td><td class="num w">9 GiB</td>' "按账号表: 只开部分协议的写编号，用量过 80% 的标橙"
cp_assert_contains "${_tpTable}" '<td class="off">bob</td><td><span class="m">停用：超额</span>' "按账号表: 停用的划掉、写原因"
cp_assert_contains "$(topoRenderHtml "${_tpSame}")" '<span class="m">指定（也是默认）</span>' "按账号表: 指定到唯一默认出口的写明也是默认"
assert_equals "0" "$(topoRenderHtml "${_tpBare}" | grep -c '<table')" "按账号表: 没有账号（只当链式出口）时不出表"
_tpHtml=$(topoRenderHtml "$(jq -c '.flows = [{exit: "direct", when: "全部"}] | .inboundExits = [{inbound: "chain", exit: "a", when: "来自入口"}] | .issues = []' <<<"${_tpModel}")")
assert_equals "0" "$(grep -c '跟随默认的账号：' <<<"${_tpHtml}")" "按账号表: 经链路进来的流量不是账号的分流条件，不写进表上方那行"

# tpExitColors → 按图上从上到下列出「出口名=颜色」；tpEdges → 去出口的每根线一行「起点 y 终点 y」；tpCrossings → 互相交叉的线有几对
tpExitColors() { grep -oE 'class="f[0-9]"/><text x="[0-9.]+" y="[0-9.]+" class="n">[^<]*' | sed -E 's/^class="(f[0-9])".*class="n">(.*)$/\2=\1/'; }
tpEdges() { grep -oE 'M[0-9.]+ [0-9.]+ C[0-9. ]+ 959 [0-9.]+" class="edge' | sed -E 's/^M[0-9.]+ ([0-9.]+) C.* 959 ([0-9.]+)".*/\1 \2/'; }
tpCrossings() { tpEdges | awk '{ a[NR] = $1; b[NR] = $2 } END { n = 0; for (i = 1; i <= NR; i++) for (j = 1; j <= NR; j++) if (a[i] < a[j] && b[i] > b[j]) n++; print n }'; }

# 出口配色：直连固定第一色，其余在后四色里循环，第 7 个出口不会和直连同色
_tpSeven=$(jq -c '.exits = ([.exits[0]] + [range(1; 7) | {key: "c\(.)", name: "c\(.)", kind: "链式", host: "198.x.x.x", port: 1}])
    | .accounts = [range(1; 7) | {name: "u\(.)", status: "active", protocols: "all", exit: "c\(.)", sub: "", short: "", ratio: null}]
    | .flows = [{exit: "direct", when: "全部"}] | .issues = []' <<<"${_tpModel}")
assert_equals "c1=f1 c2=f2 c3=f3 c4=f4 c5=f1 c6=f2 直连=f0" "$(topoRenderHtml "${_tpSeven}" | tpExitColors | LC_ALL=C sort | paste -sd' ' -)" \
    "配色: 直连固定 f0，其余按配置顺序在 f1–f4 里循环，第 7 个出口不和直连同色；没人走的直连挪到最下面，颜色不跟着变"

# 出口按进来的线出自账号栏哪一段排、中心对着线的起点：账号指定的那束在最上，它的出口也在最上，和跟随默认那束不交叉
_tpPinTop=$(jq -c '.flows = [{exit: "direct", when: "全部"}] | .exits = [.exits[0], .exits[1]] | .issues = []
    | .accounts = ([{name: "pin", exit: "a"}] + [range(0; 9) | {name: "m\(.)", exit: null}] | map(. + {status: "active", protocols: "all", sub: "", short: "", ratio: null}))' <<<"${_tpModel}")
_tpHtml=$(topoRenderHtml "${_tpPinTop}")
assert_equals "节点 a|直连" "$(tpExitColors <<<"${_tpHtml}" | sed 's/=f[0-9]$//' | paste -sd'|' -)" "布局: 指定账号排在最上，它的出口也排在最上（原来直连在上，两根线交叉）"
assert_equals "0" "$(tpCrossings <<<"${_tpHtml}")" "布局: 去出口的线不交叉"
assert_equals "yes" "$(tpEdges <<<"${_tpHtml}" | awk '$1 > 100 { print ($1 == $2 ? "yes" : "no") }')" "布局: 跟随默认那束对着直连的中心，线是水平的"
_tpMix=$(jq -c '.exits = [.exits[0]] + [("A", "B", "C", "D") | {key: ., name: "出口 \(.)", kind: "链式", host: "198.x.x.x", port: 1}]
    | .flows = [{exit: "A", when: "geosite:netflix"}, {exit: "direct", when: "其余（默认）"}] | .issues = []
    | .accounts = ([{name: "x", exit: "B", protocols: "all"}, {name: "y", exit: "direct", protocols: "all"}, {name: "f1", exit: null, protocols: "all"},
                    {name: "f2", exit: null, protocols: "all"}, {name: "p1", exit: null, protocols: [0, 7]}, {name: "z", exit: "D", protocols: [7]},
                    {name: "w", exit: "A", protocols: [0]}] | map(. + {status: "active", sub: "", short: "", ratio: null}))' <<<"${_tpModel}")
_tpHtml=$(topoRenderHtml "${_tpMix}")
assert_equals "出口 B|直连|出口 A|出口 D|出口 C" "$(tpExitColors <<<"${_tpHtml}" | sed 's/=f[0-9]$//' | paste -sd'|' -)" \
    "布局: 只有上段指定的在上，上段指定加跟随默认的其次，跟随默认加下段指定的再次，只有下段指定的在下，没人走的最后"
assert_equals "0" "$(tpCrossings <<<"${_tpHtml}")" "布局: 五个出口、上下两段指定加分流，线也不交叉"
assert_equals "出口 A=f1 出口 B=f2 出口 C=f3 出口 D=f4" "$(tpExitColors <<<"${_tpHtml}" | grep -v 直连 | sort | paste -sd' ' -)" "布局: 出口换了位置，颜色仍按配置顺序"

# 进同一个出口的线终点错开，终点的标签各在各的线头上
_tpHtml=$(topoRenderHtml "$(jq -c '.issues = []' <<<"${_tpModel}")")
_tpEnds=$(grep -oE 'C[0-9. ]+ 959 [0-9.]+"' <<<"${_tpHtml}" | grep -oE '[0-9.]+"$' | tr -d '"')
assert_equals "$(grep -c . <<<"${_tpEnds}")" "$(sort -u <<<"${_tpEnds}" | grep -c .)" "连线: 进同一个出口的几根线终点都不重合"
assert_equals "3" "$(grep -c . <<<"${_tpEnds}")" "连线: alice 指定 a 一根，跟随默认的去 a、去直连各一根"

# 放不下的名字截断，完整的放进 title
_tpLong=$(jq -c '.accounts[0].name = "family-shared-ipad-in-the-living-room" | .exits[1].name = "HK-IPLC-01-hkg.example-provider.net-vless"
    | .flows[0].when = "geosite:netflix,disney,hbo,primevideo 等 9 项" | .issues = []' <<<"${_tpModel}")
_tpHtml=$(topoRenderHtml "${_tpLong}")
cp_assert_contains "${_tpHtml}" "<title>family-shared-ipad-in-the-living-room</title>" "截断: 长账号名截短，整串放进 title"
cp_assert_contains "${_tpHtml}" "<title>HK-IPLC-01-hkg.example-provider.net-vless</title>" "截断: 长出口名截短，不压右上角的类型"
cp_assert_contains "${_tpHtml}" "<title>geosite:netflix,disney,hbo,primevideo 等 9 项</title>" "截断: 长条件标签截短"
cp_assert_contains "${_tpHtml}" ">family-shared-ipa…<title>" "截断: 页面上显示截短的（带用量条的行名字留 18 个字宽）"

# 双栈的直连标两个地址
_tpHtml=$(topoRenderHtml "$(jq -c '.exits[0].host2 = "2001:x::" | .issues = []' <<<"${_tpModel}")")
cp_assert_contains "${_tpHtml}" 'class="ip2">2001:x::</text>' "双栈: 直连的第二个地址另起一行"

# 收尾：外部节点名来自导入链接的备注，默认换成「外部节点 N」，问题列表里提到的同名链路跟着换；第二个地址同样打码
_tpFin2='{"labels":{"externalMasked":"外部节点 %s"},"exits":[{"key":"direct","rawHost":"198.51.100.20","rawHost2":"2001:db8::1"},{"key":"jp_owner","rawName":"jp_owner","rawHost":"203.0.113.9"},{"key":"x","rawName":"备注 · 名字","rawHost":"203.0.113.10"}],"issues":["状态文件里的链路 jp_owner 没有出站配置","链路 jp_owner2 不受影响"]}'
assert_equals '2001:x::|外部节点 1|外部节点 2|状态文件里的链路 外部节点 1 没有出站配置|链路 jp_owner2 不受影响|false' \
    "$(topoFinalize "${_tpFin2}" false | jq -r '"\(.exits[0].host2)|\(.exits[1].name)|\(.exits[2].name)|\(.issues[0])|\(.issues[1])|\([.exits[] | has("rawName") or has("rawHost2")] | any)"')" \
    "收尾: 外部节点名默认打码，问题里同名的链路整词替换，别的链路名不动；不留原始字段"
assert_equals 'jp_owner|备注 · 名字|2001:db8::1' "$(topoFinalize "${_tpFin2}" true | jq -r '"\(.exits[1].name)|\(.exits[2].name)|\(.exits[0].host2)"')" "收尾: --full 显示原名与完整地址"

echo "=============================================="
echo -e "${YELLOW}测试结果汇总${NC}"
echo "=============================================="
echo -e "通过: ${GREEN}${TESTS_PASSED}${NC}"
echo -e "失败: ${RED}${TESTS_FAILED}${NC}"
echo ""

if [[ ${TESTS_FAILED} -eq 0 ]]; then
    echo -e "${GREEN}所有测试通过！${NC}"
    exit 0
else
    echo -e "${RED}有 ${TESTS_FAILED} 个测试失败！${NC}"
    exit 1
fi
