#!/usr/bin/env bash
# 检测区
# -------------------------------------------------------------
# 检查系统
export LANG=en_US.UTF-8

# ============================================================================
# 不用 set -e（大量命令允许失败），但开 pipefail 让管道错误可见
# ============================================================================
set -o pipefail

# Debian / RHEL 的 cron 给任务的 PATH 只有 /usr/bin:/bin，nginx、iptables、getenforce、rc-service 都在 sbin，
# 不补就当成没装：定时任务起不了 nginx，cron 里跑的 doctor 报假的「没有防火墙」
PATH="/usr/local/sbin:/usr/sbin:/sbin:${PATH}"

# root 的 umask 是 027 / 077 时，新建的订阅、伪装站文件 nginx 的 worker 读不到。私密文件靠 700 的目录与显式 chmod 收住，
# 不靠 umask，所以直接执行时统一成 022；被 source 时不动调用方的
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then umask 022; fi

# Bash 4.3+ 硬要求：用到 nameref（local -n）与负数组下标 ${arr[-1]}，CentOS 7 的
# 4.2.46 会在这些路径上静默失败。守卫自身只用 4.3 以前的语法。
if [[ -z "${BASH_VERSINFO:-}" ]] || (( BASH_VERSINFO[0] < 4 || (BASH_VERSINFO[0] == 4 && BASH_VERSINFO[1] < 3) )); then
    echo "[Proxy-agent] 需要 Bash 4.3 或更高版本，当前为 ${BASH_VERSION:-非 bash}。" >&2
    echo "[Proxy-agent] requires Bash >= 4.3, current: ${BASH_VERSION:-not bash}." >&2
    exit 1
fi

# ============================================================================
# 模块加载：lib/ 存在则加载模块化组件
# ============================================================================

# 解析符号链接：pasly 是 /usr/bin/pasly → ${PROXY_AGENT_DIR}/install.sh 的
# symlink。不解析的话 _SCRIPT_DIR 会停在 /usr/bin，找不到 lib/。
# readlink -f 在 BusyBox（Alpine）和 GNU coreutils 上都默认支持。
_SCRIPT_PATH="${BASH_SOURCE[0]}"
if command -v readlink >/dev/null 2>&1; then
    _SCRIPT_PATH="$(readlink -f "${_SCRIPT_PATH}" 2>/dev/null || echo "${_SCRIPT_PATH}")"
fi
_SCRIPT_DIR="$(cd "$(dirname "${_SCRIPT_PATH}")" && pwd)"

# 安装根：环境变量可覆盖，lib/constants.sh 的整套布局都从它派生。unInstall 会对它 rm -rf，
# 所以只收「至少两级、只含 [A-Za-z0-9._-]」的绝对路径，根目录 / 一级目录 / 带通配符的一律拒绝。
PROXY_AGENT_DIR="${PROXY_AGENT_DIR:-/etc/Proxy-agent}"
PROXY_AGENT_DIR="${PROXY_AGENT_DIR%/}"
if [[ ! "${PROXY_AGENT_DIR}" =~ ^(/\.*[A-Za-z0-9_-][A-Za-z0-9._-]*){2,}$ ]]; then
    echo "[Proxy-agent] PROXY_AGENT_DIR 必须是至少两级、只含 [A-Za-z0-9._-] 的绝对路径：${PROXY_AGENT_DIR}" >&2
    echo "[Proxy-agent] PROXY_AGENT_DIR must be an absolute path at least two levels deep, using only [A-Za-z0-9._-]: ${PROXY_AGENT_DIR}" >&2
    exit 1
fi

# lib/ 优先与 install.sh 同级；否则回退到运行时安装根下的 lib/。
# 让"pasly 调用"和"用户重新 wget /root/install.sh 但本机已装过一次"
# 这两条路径都能找到模块。
_LIB_FALLBACK_DIR="${PROXY_AGENT_DIR}/lib"
_LANG_FALLBACK_DIR="${PROXY_AGENT_DIR}/shell/lang"
_LIB_DIR="${_SCRIPT_DIR}/lib"
if [[ ! -d "${_LIB_DIR}" && -d "${_LIB_FALLBACK_DIR}" ]]; then
    _LIB_DIR="${_LIB_FALLBACK_DIR}"
fi

# lib/ 的模块，按加载顺序（不可换）。加模块改这里、下面带 .sh 的那行和 _required_lib_fns
_LIB_MODULES=(i18n constants utils json-utils system-detect protocol-registry carpool topo)
# v1.5.x 的回滚只装「目标版本的 install.sh 里出现过 <模块>.sh 字样」的模块，没出现的会被它从安装根删掉：
# i18n.sh constants.sh utils.sh json-utils.sh system-detect.sh protocol-registry.sh carpool.sh topo.sh

# releaseFetch URL FILE → 把 URL 下到 FILE，有 curl 用 curl，没有用 wget
releaseFetch() {
    if command -v curl >/dev/null 2>&1; then
        curl -fsSL --connect-timeout 10 -m 120 -o "$2" "$1" 2>/dev/null
    else
        wget -q -T 15 -O "$2" "$1" 2>/dev/null
    fi
}

# releaseTreeStage TAG [SCRIPT] → 把 TAG（空 = 最新）那版 release 的 lib_bundle（SCRIPT 非空时连 install.sh）下到临时目录并解开，打印目录。
# 每个文件的 SHA256、每个脚本的语法都过了才返回 0；失败返回 1、不留目录，原因在 stderr。目录由调用方删
releaseTreeStage() {
    local tag="$1" withScript="${2:-}" base="https://github.com/Lynthar/Proxy-agent/releases" dir name f want got why=
    if [[ -z "${tag}" ]]; then
        base="${base}/latest/download"
    elif [[ "${tag}" =~ ^v[0-9][0-9.]*$ ]]; then
        base="${base}/download/${tag}"
    else
        printf '\033[31m[release] 版本号不对 / not a release tag: %s\033[0m\n' "${tag}" >&2
        return 1
    fi
    if ! dir="$(mktemp -d -t proxy-agent-stage-XXXXXX 2>/dev/null)"; then
        printf '\033[31m[release] 建不了临时目录 / cannot create a temp dir\033[0m\n' >&2
        return 1
    fi
    for name in lib_bundle.tar.gz ${withScript:+install.sh}; do
        for f in "${name}" "${name}.sha256"; do
            if ! releaseFetch "${base}/${f}" "${dir}/${f}"; then
                why="下载失败（要有 curl 或 wget）/ download failed (needs curl or wget): ${base}/${f}"
                break 2
            fi
        done
        want="$(awk '{print $1; exit}' "${dir}/${name}.sha256" 2>/dev/null)"
        got="$(sha256sum "${dir}/${name}" 2>/dev/null | awk '{print $1}')"
        if [[ ! "${want}" =~ ^[0-9a-fA-F]{64}$ || "${got}" != "${want,,}" ]]; then
            why="${name} 的 SHA256 对不上，丢弃 / SHA256 mismatch, discarded: ${name}"
            break
        fi
    done
    if [[ -z "${why}" ]] && ! command -v tar >/dev/null 2>&1; then
        why="没有 tar，装上 tar 再跑 / tar is not installed: install tar and run again"
    fi
    # 不还原包里的属主：root 解包默认照搬，旧版 release 的包归 CI runner 的 uid，root 要 source 的脚本就归了它
    if [[ -z "${why}" ]] && ! tar --no-same-owner -xzf "${dir}/lib_bundle.tar.gz" -C "${dir}" 2>/dev/null; then
        why="lib_bundle.tar.gz 解不开 / cannot unpack lib_bundle.tar.gz"
    fi
    if [[ -z "${why}" ]]; then
        rm -f "${dir}/lib_bundle.tar.gz" "${dir}"/*.sha256
        for f in "${dir}"/lib/*.sh "${dir}"/shell/lang/*.sh ${withScript:+"${dir}/install.sh"}; do
            if [[ ! -s "${f}" ]] || ! bash -n "${f}" 2>/dev/null; then
                why="不是能用的脚本 / not a usable script: ${f#"${dir}/"}"
                break
            fi
        done
    fi
    if [[ -z "${why}" && ! -s "${dir}/VERSION" ]]; then
        why="包里没有 VERSION / no VERSION in the bundle"
    fi
    if [[ -n "${why}" ]]; then
        printf '\033[31m[release] %s\033[0m\n' "${why}" >&2
        rm -rf "${dir}"
        return 1
    fi
    printf '%s\n' "${dir}"
}

# scriptTreeCommit SRC → 把 SRC 里的 lib/、shell/lang/、VERSION、install.sh（有哪样换哪样）换进安装根，SRC 不动；一样都没有返回 1。
# 先在安装根里抄成 .new，全抄完才逐个改名换上：抄不全时原样不动，正在跑的脚本也不会被原地改写。目录整个换，SRC 没有的模块不留
scriptTreeCommit() {
    local src="$1" root="${PROXY_AGENT_DIR}" item staged=()
    mkdir -p "${root}/shell" || return 1
    for item in lib shell/lang VERSION install.sh; do
        [[ -e "${src}/${item}" ]] || continue
        staged+=("${item}")
        rm -rf "${root}/${item}.new"
        if ! cp -R "${src}/${item}" "${root}/${item}.new"; then
            for item in "${staged[@]}"; do rm -rf "${root}/${item}.new"; done
            return 1
        fi
    done
    [[ ${#staged[@]} -gt 0 ]] || return 1
    [[ ! -f "${root}/install.sh.new" ]] || chmod 700 "${root}/install.sh.new"
    for item in "${staged[@]}"; do
        # 目录不能直接改名盖上去，旧的先挪开
        if [[ -d "${root}/${item}" ]]; then
            rm -rf "${root}/${item}.old"
            mv "${root}/${item}" "${root}/${item}.old" || return 1
        fi
        mv -f "${root}/${item}.new" "${root}/${item}" || return 1
        rm -rf "${root}/${item}.old"
    done
}

# 自举：本机 lib 模块缺失、为空或语法不通过时，从最新 release 拉 lib_bundle。
# 旁路：PROXY_AGENT_NO_BOOTSTRAP
_lib_health_ok=1
_lib_missing=()
if [[ -z "${PROXY_AGENT_NO_BOOTSTRAP:-}" || "${BASH_SOURCE[0]}" != "$0" ]]; then
    for _f in "${_LIB_MODULES[@]}"; do
        if [[ ! -f "${_LIB_DIR}/${_f}.sh" || ! -s "${_LIB_DIR}/${_f}.sh" ]] || ! bash -n "${_LIB_DIR}/${_f}.sh" 2>/dev/null; then
            _lib_missing+=("${_f}.sh")
        fi
    done
    if [[ ${#_lib_missing[@]} -gt 0 ]]; then
        _lib_health_ok=
    fi
fi
# 脚本不在安装根、同级又没带 lib/（已装机器上重新下了一份 install.sh）：安装根里的 lib 是上次装的版本，
# 缺这份脚本要调的函数。当成缺失重新自举；拉不到才沿用旧的
_lib_stale=
if [[ -n "${_lib_health_ok}" && -z "${PROXY_AGENT_NO_BOOTSTRAP:-}" && "${BASH_SOURCE[0]}" == "$0" && "${_LIB_DIR}" == "${_LIB_FALLBACK_DIR}" \
    && "$(cd "${_SCRIPT_DIR}" && pwd -P)" != "$(cd "${PROXY_AGENT_DIR}" 2>/dev/null && pwd -P)" ]]; then
    _lib_health_ok=
    _lib_stale=1
fi
# source 只加载完整的本地库；自动修复会下载或删除文件，必须留给直接执行。
if [[ "${BASH_SOURCE[0]}" != "$0" && -z "${_lib_health_ok}" ]]; then
    printf '[Proxy-agent] source requires a complete local lib/ directory.\n' >&2
    return 1
fi
if [[ -z "${_lib_health_ok}" && -z "${PROXY_AGENT_NO_BOOTSTRAP:-}" ]]; then
    # 坏掉的模块先删：自举没拉到时，下面的加载不能把语法不通的文件 source 进来
    if [[ -d "${_LIB_DIR}" ]]; then
        for _f in "${_LIB_MODULES[@]}"; do
            if [[ -f "${_LIB_DIR}/${_f}.sh" ]] && ! bash -n "${_LIB_DIR}/${_f}.sh" 2>/dev/null; then
                printf '\033[33m[bootstrap] 检测到损坏的 %s/%s.sh，将重新下载\033[0m\n' "${_LIB_DIR}" "${_f}" >&2
                rm -f "${_LIB_DIR}/${_f}.sh"
            fi
        done
    fi
    if [[ -n "${_lib_stale}" ]]; then
        printf '\033[36m[bootstrap] %s 里的 lib/ 来自上次安装，按最新 release 重新拉取...\033[0m\n' "${PROXY_AGENT_DIR}" >&2
    elif [[ -d "${_LIB_DIR}" ]]; then
        printf '\033[36m[bootstrap] lib/ 缺 %s 个模块（%s），从最新 release 拉取...\033[0m\n' "${#_lib_missing[@]}" "${_lib_missing[*]}" >&2
    else
        printf '\033[36m[bootstrap] lib/ 不存在，从最新 release 拉取...\033[0m\n' >&2
    fi
    _boot_ok=
    if _stage="$(releaseTreeStage "")"; then
        # 这份脚本不在安装根里：和拉到的 lib 同一次落地。只换 lib 的话，进菜单之前就退出的入口（doctor、topo、--dry-run）
        # 会在安装根留下旧脚本配新 lib，pasly 与定时任务跑的就是这一对
        if [[ -f "${_SCRIPT_PATH}" && "$(cd "${_SCRIPT_DIR}" && pwd -P)" != "$(cd "${PROXY_AGENT_DIR}" 2>/dev/null && pwd -P)" ]]; then
            cp "${_SCRIPT_PATH}" "${_stage}/install.sh" 2>/dev/null || rm -f "${_stage}/install.sh"
        fi
        if scriptTreeCommit "${_stage}"; then
            _boot_ok=1
            _LIB_DIR="${_LIB_FALLBACK_DIR}"
            printf '\033[32m[bootstrap] 拉取完成：SHA256 校验通过，已部署到 %s\033[0m\n' "${PROXY_AGENT_DIR}" >&2
        else
            printf '\033[31m[bootstrap] 写不进 %s（要 root，磁盘不能满）/ cannot write to %s (needs root and free space)\033[0m\n' \
                "${PROXY_AGENT_DIR}" "${PROXY_AGENT_DIR}" >&2
        fi
        rm -rf "${_stage}"
    fi
    if [[ -z "${_boot_ok}" && -n "${_lib_stale}" ]]; then
        printf '\033[33m[bootstrap] 没拉到，沿用 %s 里原有的 lib/；它可能配不上这份脚本，联网后请重跑或用菜单 17 更新\033[0m\n' "${PROXY_AGENT_DIR}" >&2
        printf '\033[33m[bootstrap] Download failed; using the lib/ already in %s. It may not match this script: rerun when online, or update from menu 17.\033[0m\n' "${PROXY_AGENT_DIR}" >&2
    fi
fi

# 缺失或空的模块随下面的自检一起报。constants.sh 截在完整行后也能过语法检查，
# 要验清理用的路径和最后一个常量 TLS_PORT_POOL，否则递归删除可能落到根目录。
_missing_lib_fns=()
for _module in "${_LIB_MODULES[@]}"; do
    if [[ -f "${_LIB_DIR}/${_module}.sh" && -s "${_LIB_DIR}/${_module}.sh" ]]; then
        # shellcheck source=/dev/null
        source "${_LIB_DIR}/${_module}.sh"
        if [[ "${_module}" == constants && ( -z "${XRAY_DIR:-}" || -z "${SINGBOX_DIR:-}" || -z "${TLS_DIR:-}" ||
            -z "${SUBSCRIBE_DIR:-}" || -z "${SUBSCRIBE_LOCAL_DIR:-}" || -z "${TLS_PORT_POOL:-}" ) ]]; then
            _missing_lib_fns+=("constants.sh")
        fi
    else
        _missing_lib_fns+=("${_module}.sh")
    fi
done

# 模块加载自检：install.sh 直接调用、且无 inline 兜底的 lib 函数清单。
# 这些缺一个，脚本就会在中后段以"版本过低"/"链式信息写入失败"/"协议列表为空"
# 等误导性消息崩溃。在源头先打出明确诊断，避免后续让人误判。
_required_lib_fns=(
    versionGreaterOrEqual
    exitGuardPush
    jsonWriteFile
    parseProtocolIdFromFileName
    getProtocolDisplayName
    getProtocolInboundTag
    anyProtocolRequiresTLS
    carpoolJudge
    topoRenderHtml
)
for _fn in "${_required_lib_fns[@]}"; do
    if ! declare -F "${_fn}" >/dev/null 2>&1; then
        _missing_lib_fns+=("${_fn}")
    fi
done
if [[ ${#_missing_lib_fns[@]} -gt 0 ]]; then
    # echoContent 在本文件后段才定义；这里用裸 printf，确保自检在任何
    # 加载状态下都能打印诊断。
    printf '\033[31m[FATAL] 未能加载 lib/ 模块，缺失模块或关键函数: %s\033[0m\n' "${_missing_lib_fns[*]}" >&2
    printf '\033[31m[FATAL] Failed to load lib/ modules. Missing modules or required functions: %s\033[0m\n' "${_missing_lib_fns[*]}" >&2
    printf '\033[33m已查找路径 / Tried paths:\n  - %s/lib\n  - %s\033[0m\n' "${_SCRIPT_DIR}" "${_LIB_FALLBACK_DIR}" >&2
    printf '\033[33m请确认 lib/ 目录与 install.sh 同级，或位于 %s。\033[0m\n' "${_LIB_FALLBACK_DIR}" >&2
    printf '\033[33mEnsure lib/ is co-located with install.sh, or installed under %s.\033[0m\n' "${_LIB_FALLBACK_DIR}" >&2
    [[ "${BASH_SOURCE[0]}" == "$0" ]] || return 1
    exit 1
fi

# 加载的是不是脚本同级的那份 lib（clone 的目录、解开的源码包）：aliasInstall 靠它决定整套换进安装根还是只换脚本。
# 要在这里记下：下面清理之后 _LIB_DIR 就没有了
_SCRIPT_OWN_LIB=
if [[ "${_LIB_DIR}" == "${_SCRIPT_DIR}/lib" ]]; then
    _SCRIPT_OWN_LIB=1
fi
# 过期重新自举没拉到、这次沿用的是安装根里上次装的 lib：aliasInstall 见到它就不把这份脚本落进安装根。
# 落进去的话那里从此是新脚本配旧 lib，再从安装根跑不算过期，不会重新自举
_SCRIPT_STALE_LIB=
if [[ -n "${_lib_stale}" && -z "${_boot_ok:-}" ]]; then
    _SCRIPT_STALE_LIB=1
fi

# 清理临时变量
unset _LIB_DIR _LIB_FALLBACK_DIR _LANG_FALLBACK_DIR _SCRIPT_PATH _module _fn _required_lib_fns _missing_lib_fns _lib_health_ok _lib_missing _lib_stale _f _stage _boot_ok

# ============================================================================
# 版本号来源优先级：VERSION 文件 > GitHub Release > 硬编码默认值
# ============================================================================
_load_version() {
    local versionFile="${_SCRIPT_DIR}/VERSION"
    local installedVersionFile="${PROXY_AGENT_DIR}/VERSION"

    # 优先从脚本目录读取
    if [[ -f "${versionFile}" ]]; then
        SCRIPT_VERSION="v$(cat "${versionFile}" 2>/dev/null | tr -d '[:space:]')"
    # 其次从安装目录读取
    elif [[ -f "${installedVersionFile}" ]]; then
        SCRIPT_VERSION="v$(cat "${installedVersionFile}" 2>/dev/null | tr -d '[:space:]')"
    else
        # 尝试从 GitHub Releases 获取最新版本（初次安装时使用）
        local remoteVersion
        local apiUrl="https://api.github.com/repos/Lynthar/Proxy-agent/releases/latest"
        remoteVersion=$(curl -s --connect-timeout 3 -m 5 "${apiUrl}" 2>/dev/null | \
            sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -1)

        if [[ -n "${remoteVersion}" ]]; then
            # 确保版本号以 v 开头
            [[ "${remoteVersion}" != v* ]] && remoteVersion="v${remoteVersion}"
            SCRIPT_VERSION="${remoteVersion}"
        else
            # 网络不可用时显示初始版本标识
            SCRIPT_VERSION="(initial)"
        fi
    fi
    export SCRIPT_VERSION
}

# ============================================================================
# 从 GitHub API 取最新 Release 版本号
# ============================================================================
GITHUB_REPO="Lynthar/Proxy-agent"
GITHUB_API_URL="https://api.github.com/repos/${GITHUB_REPO}/releases/latest"

# 获取最新 Release 版本号
# 返回: 版本号 (如 v3.6.0) 或空字符串
getLatestReleaseVersion() {
    local response
    local version

    # 使用 curl 获取 GitHub API 响应
    response=$(curl -s --connect-timeout 5 -m 10 "${GITHUB_API_URL}" 2>/dev/null)

    if [[ -n "${response}" ]]; then
        # 提取 tag_name 字段
        version=$(echo "${response}" | grep -oP '"tag_name"\s*:\s*"\K[^"]+' 2>/dev/null)

        # 如果 grep -P 不可用，尝试其他方法
        if [[ -z "${version}" ]]; then
            version=$(echo "${response}" | sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -1)
        fi

        # 确保版本号以 v 开头
        if [[ -n "${version}" && "${version}" != v* ]]; then
            version="v${version}"
        fi

        echo "${version}"
    fi
}

# 比较版本号
# 参数: $1 = 当前版本, $2 = 远程版本
# 返回: 0 = 需要更新, 1 = 已是最新, 2 = 无法比较
compareVersions() {
    local current="$1"
    local remote="$2"

    # 去除 v 前缀
    current="${current#v}"
    remote="${remote#v}"

    if [[ -z "${current}" || -z "${remote}" ]]; then
        return 2
    fi

    if [[ "${current}" == "${remote}" ]]; then
        return 1
    fi

    # 使用 sort -V 比较版本号
    local higher
    higher=$(printf '%s\n%s' "${current}" "${remote}" | sort -V | tail -1)

    if [[ "${higher}" == "${remote}" ]]; then
        return 0  # 需要更新
    else
        return 1  # 已是最新
    fi
}

# checkForUpdates → 0 = 有新版本（LATEST_VERSION 导出给菜单头）。一天最多查一次，查到的版本与没查到（空文件）都进缓存：
# GitHub 不通时不必每次打开菜单都等满 curl 超时。手动更新入口（updateV2RayAgent）直接调 getLatestReleaseVersion，不走缓存
checkForUpdates() {
    local latestVersion= cacheMtime now
    local cacheFile="${PROXY_AGENT_DIR}/latest_version_cache"

    now=$(date +%s)
    cacheMtime=$(stat -c %Y "${cacheFile}" 2>/dev/null) || cacheMtime=
    # 缓存时间在未来（时钟曾经超前）算过期，不然它一直当新鲜、再也不查
    if [[ -n "${cacheMtime}" ]] && ((cacheMtime <= now && now - cacheMtime < 86400)); then
        latestVersion=$(cat "${cacheFile}")
    else
        latestVersion=$(getLatestReleaseVersion)
        [[ "${latestVersion}" =~ ^v[0-9][0-9.]*$ ]] || latestVersion=
        if [[ -d ${PROXY_AGENT_DIR} ]] && ! isDryRun; then
            printf '%s\n' "${latestVersion}" >"${cacheFile}"
        fi
    fi

    if [[ "${latestVersion}" =~ ^v[0-9][0-9.]*$ ]] && compareVersions "${SCRIPT_VERSION}" "${latestVersion}"; then
        export LATEST_VERSION="${latestVersion}"
        return 0
    fi
    return 1
}

# ============================================================================
# i18n 后备机制 - 当模块未加载时提供基本翻译支持
# ============================================================================
if ! type t &>/dev/null; then
    # t() 函数未定义，加载内嵌的基本语言消息
    # 基本消息定义（中文）
    MSG_MENU_AUTHOR="作者"
    MSG_MENU_VERSION="当前版本"
    MSG_MENU_GITHUB="Github"
    MSG_MENU_DESC="描述"
    MSG_MENU_TITLE="八合一共存脚本"
    MSG_MENU_INSTALL="安装"
    MSG_MENU_REINSTALL="重新安装"
    MSG_MENU_COMBO_INSTALL="任意组合安装"
    MSG_MENU_CHAIN_PROXY="链式与分流"
    MSG_MENU_HYSTERIA2="Hysteria2 管理"
    MSG_MENU_REALITY="REALITY 管理"
    MSG_MENU_REALITY_QUICK="一键无域名 Reality 安装"
    MSG_REALITY_QUICK_TITLE="一键无域名 Reality 安装"
    MSG_REALITY_QUICK_CORE_SELECT="请选择核心：1.Xray-core  2.sing-box"
    MSG_MENU_TUIC="Tuic 管理"
    MSG_MENU_USER="用户管理"
    MSG_MENU_DISGUISE="伪装站管理"
    MSG_MENU_CERT="证书管理"
    MSG_MENU_ADD_PORT="添加新端口"
    MSG_MENU_CORE="Core 管理"
    MSG_MENU_UPDATE_SCRIPT="更新脚本"
    MSG_MENU_BBR="BBR 与 TCP 优化"
    MSG_MENU_UNINSTALL="卸载脚本"
    MSG_MENU_TOOL_MGMT="工具管理"
    MSG_MENU_VERSION_MGMT="版本管理"
    MSG_MENU_SCRIPT_MGMT="脚本管理"
    MSG_MENU_SCRIPT_VERSION="脚本版本管理"
    MSG_PROMPT_SELECT="请选择"
    MSG_NOTICE="注意事项"
    MSG_SYS_SELINUX_NOTICE="检测到 SELinux 已启用，请手动禁用（在 /etc/selinux/config 设置 SELINUX=disabled 并重启）"
    MSG_SYS_NOT_SUPPORTED="本脚本不支持此系统，请将下方日志反馈给开发者"
    MSG_SYS_CPU_NOT_SUPPORTED="不支持此 CPU 架构"
    MSG_SYS_CPU_DEFAULT_AMD64="无法识别 CPU 架构，默认使用 amd64/x86_64"
    MSG_CORE_CURRENT_RUNNING="核心: %s [运行中]"
    MSG_CORE_CURRENT_STOPPED="核心: %s [未运行]"
    MSG_PROTOCOLS_INSTALLED="已安装协议"
    MSG_PROGRESS_STEP="进度 %s/%s"
    MSG_PROG_INSTALL_TOOLS="安装工具"
    MSG_INSTALL_CHECKING="检查、安装更新【新机器会很慢，如长时间无反应，请手动停止后重新执行】"
    MSG_INSTALL_TOOL="安装 %s"
    # 链式代理菜单
    MSG_CHAIN_MENU_WIZARD="快速配置向导"
    MSG_CHAIN_MENU_STATUS="查看状态"
    MSG_CHAIN_MENU_TEST="测试连通性"
    MSG_CHAIN_MENU_ADVANCED="高级设置"
    MSG_CHAIN_MENU_UNINSTALL="卸载链式与分流"
    MSG_EXT_MENU_TITLE="外部节点管理"
    MSG_RECOMMENDED="推荐"

    # === IP CIDR 和 GeoIP 相关 ===
    MSG_CHAIN_RULE_IP_CIDR="IP CIDR 规则"
    MSG_CHAIN_RULE_GEOIP="GeoIP 规则"
    MSG_CHAIN_IP_CIDR_HINT="请输入 IP CIDR (逗号分隔)"
    MSG_CHAIN_IP_CIDR_EXAMPLE="格式示例: 192.168.0.0/16,10.0.0.0/8,172.16.0.0/12"
    MSG_CHAIN_IP_CIDR_INVALID="IP CIDR 格式无效"
    MSG_IP_CIDR="IP CIDR"
    MSG_CHAIN_GEOIP_SELECT="选择 GeoIP 规则"
    MSG_CHAIN_GEOIP_CN="中国大陆"
    MSG_CHAIN_GEOIP_US="美国"
    MSG_CHAIN_GEOIP_JP="日本"
    MSG_CHAIN_GEOIP_HK="香港"
    MSG_CHAIN_GEOIP_TW="台湾"
    MSG_CHAIN_GEOIP_SG="新加坡"
    MSG_CHAIN_GEOIP_PRIVATE="私有 IP"
    MSG_CHAIN_GEOIP_CUSTOM="自定义 GeoIP"
    MSG_CHAIN_GEOIP_CUSTOM_HINT="请输入 GeoIP 代码 (如: kr, de, fr)"

    # === 多链路配置相关 ===
    MSG_CHAIN_MULTI_TITLE="配置链式与分流"
    MSG_CHAIN_MULTI_DESC="给本机的流量添加出口，不同流量可以分到不同的出口"
    MSG_CHAIN_MULTI_EXAMPLE="例如: Netflix → 美国出口, OpenAI → 香港出口"
    MSG_CHAIN_MULTI_EXISTS="检测到本机已有链式与分流配置"
    MSG_CHAIN_CONTINUE_ADD_NEW="继续添加新出口"
    MSG_CHAIN_RECONFIGURE="重新配置 (将清除现有配置)"
    MSG_CHAIN_CONFIRM_CLEAR="确认清除现有的链式与分流配置？"
    MSG_CHAIN_SELECT_CONFIG_MODE="请选择配置方式"
    MSG_CHAIN_ADD_INTERACTIVE="逐个添加出口"
    MSG_CHAIN_BATCH_IMPORT="批量导入配置码"
    MSG_CHAIN_BATCH_TITLE="批量导入配置码"
    MSG_CHAIN_BATCH_HINT="请逐行粘贴配置码，每行一个"
    MSG_CHAIN_BATCH_END_HINT="输入完成后输入空行结束"
    MSG_CHAIN_CODE_PROMPT="配置码"
    MSG_CHAIN_CODE_PARSE_FAILED="配置码解析失败，已跳过"
    MSG_CHAIN_NO_CHAINS_ADDED="未添加任何出口，配置已取消"
    MSG_CHAIN_IMPORT_SUCCESS="成功导入 %s 条链路"
    MSG_CHAIN_IMPORT_NONE="未导入任何链路，配置已取消"
    MSG_CHAIN_CONFIG_RULES_NOW="是否现在配置分流规则？"

    # === 规则配置相关 ===
    MSG_CHAIN_STEP_IMPORT="导入配置码"
    MSG_CHAIN_STEP_NAME="给这个出口起名"
    MSG_CHAIN_STEP_RULES="设置分流规则"
    MSG_CHAIN_RULES_SELECT="选择这个出口的分流规则"
    MSG_CHAIN_RULE_CUSTOM_DOMAIN="自定义域名"
    MSG_CHAIN_DEFAULT_HINT="提示: 如果不设置默认出口，未匹配规则的流量将从本机直连访问"
    MSG_CHAIN_PASTE_CODE="请粘贴出口/中继节点的配置码"
    MSG_CHAIN_CODE_EMPTY="配置码不能为空"
    MSG_CHAIN_PARSE_SUCCESS="解析成功"
    MSG_CHAIN_NODE_IP="节点IP"
    MSG_CHAIN_PORT="端口"
    MSG_CHAIN_PROTOCOL="协议"
    MSG_CHAIN_DOMAIN_HINT="请输入域名 (逗号分隔，如: example.com,test.org)"
    MSG_CHAIN_DOMAIN="域名"
    MSG_CHAIN_DOMAIN_EMPTY="域名不能为空"
    MSG_CHAIN_RULES_TITLE="配置分流规则"
    MSG_CHAIN_CURRENT_CHAINS="当前出口"
    MSG_CHAIN_SELECT_CHAIN="选择要添加规则的出口编号"
    MSG_CHAIN_INVALID_CHAIN="无效的选择"
    MSG_CHAIN_NO_CHAINS="没有可用的出口"
    MSG_CHAIN_NO_CONFIG="未找到链式与分流配置"
    MSG_CHAIN_RULE_FOR="为出口"
    MSG_CHAIN_RULE_TYPE_SELECT="选择规则类型"
    MSG_CHAIN_GENERATING="正在生成配置..."
    MSG_CHAIN_CONFIG_COMPLETE="链式与分流配置完成！"
    MSG_CHAIN_NO_DEFAULT_SET="当前未设置默认出口，未匹配规则的流量将直连访问"
    MSG_CHAIN_SET_DEFAULT_NOW="是否现在设置默认出口？"
    MSG_CHAIN_DEFAULT_DIRECT_OPTION="直连 (未匹配流量直连访问)"
    MSG_CHAIN_CONFIGURED_COUNT="已配置 %s 个出口"
    MSG_CHAIN_SET_DEFAULT_SUCCESS="已将 [%s] 设为默认出口"
    MSG_CHAIN_XRAY_DETECTED="检测到 Xray 的协议，会一并接进链式与分流"
    MSG_CHAIN_TARGET="目标"
    MSG_CHAIN_RULE_ADDED="规则已添加"
    MSG_CONFIRM="确认"
    MSG_CANCELLED="已取消"
    MSG_CHAIN_MERGING_SINGBOX="正在合并 sing-box 配置..."
    MSG_CHAIN_STARTING_SINGBOX="正在启动 sing-box..."
    MSG_CHAIN_SINGBOX_START_FAILED="sing-box 启动失败"
    MSG_CHAIN_SINGBOX_START_SUCCESS="sing-box 启动成功"
    MSG_CHAIN_SINGBOX_DEBUG="请手动执行:"
    MSG_CHAIN_CONFIGURING_XRAY="正在把 Xray 接进链式与分流..."
    MSG_CHAIN_RESTARTING_XRAY="正在重启 Xray..."
    MSG_CHAIN_TESTING_CONNECTIVITY="正在测试出口连通性..."
    MSG_CHAIN_TESTING_PARALLEL="正在并行测试 %s 个出口..."
    MSG_CHAIN_XRAY_RESTART_SUCCESS="Xray 重启成功，已接进链式与分流"
    MSG_CHAIN_XRAY_RESTART_FAILED="Xray 重启失败"
    MSG_CHAIN_XRAY_CHECK_CONFIG="请检查配置:"
    MSG_CHAIN_SUMMARY_NAME="出口名称"
    MSG_CHAIN_SUMMARY_TARGET="目标节点"
    MSG_CHAIN_SUMMARY_RULES="分流规则"
    MSG_CHAIN_RULE_PENDING="待配置"
    MSG_CHAIN_DEFAULT_ALL_TRAFFIC="默认 (所有其他流量)"
    MSG_CHAIN_DEFAULT_OUTBOUND="默认出站"
    MSG_CHAIN_DEFAULT_OUTBOUND_DIRECT="默认出站: 直连 (未匹配规则的流量直连访问)"
    MSG_CHAIN_TEST_MULTI_TITLE="测试各出口连通性"
    MSG_CHAIN_TEST_PROBE_OK="取到出口 IP %s，耗时 %sms"
    MSG_CHAIN_TEST_CONN_FAIL="经这个出口访问外网失败"
    MSG_CHAIN_TEST_COMPLETE="测试完成: %s 通过, %s 失败"
    MSG_CHAIN_TEST_CHECK_HINT="请检查失败的出口:"
    MSG_CHAIN_TEST_CHECK_1="1. 出口节点防火墙是否开放端口"
    MSG_CHAIN_TEST_CHECK_2="2. 出口节点 sing-box 是否运行"
    MSG_CHAIN_TEST_CHECK_3="3. IP、端口与密钥是否正确（出口重装过要重新导入配置码），出口是否只放行了别的入口"
    MSG_CHAIN_STATUS_RUNNING="运行中"
    MSG_CHAIN_STATUS_STOPPED="未运行"
    MSG_CHAIN_STATUS_TITLE="链式与分流状态"
    MSG_CHAIN_STATUS_ROLE="当前角色"
    MSG_CHAIN_STATUS_ROLE_ENTRY="链式与分流"
    MSG_CHAIN_STATUS_RUN="运行状态"
    MSG_CHAIN_STATUS_COUNT="出口数量"
    MSG_CHAIN_STATUS_DETAILS="出口详情"
    MSG_CHAIN_STATUS_DEFAULT_MARK="[默认]"

    # 协议分流相关

    # 后备 t() 函数
    t() {
        local key="MSG_$1"
        local text="${!key:-$1}"
        shift
        if [[ $# -gt 0 ]]; then
            # shellcheck disable=SC2059
            printf "${text}" "$@"
        else
            echo "${text}"
        fi
    }
fi

# ============================================================================

# 域名验证函数 - 防止命令注入
# 返回 0 表示有效，返回 1 表示无效
isValidDomain() {
    local domain="$1"
    # 空值无效
    [[ -z "${domain}" ]] && return 1
    # 基本域名格式验证（允许子域名、顶级域名等）
    # 格式: 允许字母、数字、连字符和点，但不能以点或连字符开头/结尾
    if [[ ! "${domain}" =~ ^[a-zA-Z0-9]([a-zA-Z0-9.-]*[a-zA-Z0-9])?$ ]]; then
        return 1
    fi
    # 不允许连续的点
    if [[ "${domain}" =~ \.\. ]]; then
        return 1
    fi
    return 0
}

# readValidPort PROMPT OUT_VAR [DEFAULT|"RANDOM"] [MIN] [MAX] → 0=成功，值写入 OUT_VAR
# DEFAULT="RANDOM" 时回车在 [MIN, MAX] 里取随机端口；手输的只要是 1-65535 就收。
# 空且无 default、或不是合法端口返回 1——统一入口，杜绝"先动手再校验"。
readValidPort() {
    local prompt="$1"
    local -n __rvp_out="$2"
    local default="${3:-}"
    local randomMin="${4:-1}"
    local randomMax="${5:-65535}"
    local __rvp_input
    read -r -p "${prompt}" __rvp_input
    if [[ -z "${__rvp_input}" ]]; then
        if [[ "${default}" == "RANDOM" ]]; then
            __rvp_out=$(randomNum "${randomMin}" "${randomMax}")
            return 0
        elif [[ -n "${default}" ]]; then
            __rvp_out="${default}"
            return 0
        fi
        echoContent red " ---> $(t ERR_PORT_EMPTY)"
        return 1
    fi
    if ! isValidPort "${__rvp_input}"; then
        echoContent red " ---> $(t ERR_PORT_RANGE 1 65535)"
        return 1
    fi
    __rvp_out="${__rvp_input}"
    return 0
}

# readValidDomain PROMPT OUT_VAR [DEFAULT] → 0=成功
# 校验走 isValidDomain（含命令注入字符过滤）。
readValidDomain() {
    local prompt="$1"
    local -n __rvd_out="$2"
    local default="${3:-}"
    local __rvd_input
    read -r -p "${prompt}" __rvd_input
    if [[ -z "${__rvd_input}" ]]; then
        if [[ -n "${default}" ]]; then
            __rvd_out="${default}"
            return 0
        fi
        echoContent red " ---> $(t ERR_DOMAIN_EMPTY)"
        return 1
    fi
    if ! isValidDomain "${__rvd_input}"; then
        echoContent red " ---> $(t ERR_DOMAIN_INVALID)"
        return 1
    fi
    __rvd_out="${__rvd_input}"
    return 0
}

# isValidRedirectUrl URL → http(s) 地址白名单。结果原样进 nginx 的 return 302 '…';，引号、分号、空白、$、花括号、反斜杠
# 都能改写那一行，一个都不放。不用黑名单：方括号字符类里写 \] 会让类提前结束，结果什么都放行
isValidRedirectUrl() {
    local pattern='^https?://[A-Za-z0-9.-]+(:[0-9]{1,5})?(/[A-Za-z0-9._~%/?=&+,:@-]*)?$'
    [[ "$1" =~ ${pattern} ]]
}

# SHA256校验和验证函数
# 用法: verifySHA256 <文件路径> <预期的SHA256值>
# 返回: 0=验证成功, 1=验证失败
verifySHA256() {
    local file="$1"
    local expectedHash="$2"

    if [[ ! -f "${file}" ]]; then
        echoContent red " ---> 校验失败: 文件不存在"
        return 1
    fi

    local actualHash
    if command -v sha256sum &>/dev/null; then
        actualHash=$(sha256sum "${file}" | awk '{print $1}')
    elif command -v shasum &>/dev/null; then
        actualHash=$(shasum -a 256 "${file}" | awk '{print $1}')
    else
        echoContent red " ---> $(t SHA256_TOOL_MISSING)"
        return 1
    fi

    if [[ "${actualHash,,}" == "${expectedHash,,}" ]]; then
        return 0
    else
        echoContent red " ---> 校验失败: SHA256不匹配"
        echoContent red "     预期: ${expectedHash}"
        echoContent red "     实际: ${actualHash}"
        return 1
    fi
}

# 从Xray .dgst文件中提取SHA256值
# 用法: extractXrayHash <dgst文件路径>
extractXrayHash() {
    local dgstFile="$1"
    if [[ -f "${dgstFile}" ]]; then
        grep "SHA2-256" "${dgstFile}" | awk '{print $2}' | head -1
    fi
}

# 从 GitHub releases API 响应里取某个资产的 SHA256（资产的 digest 字段）
# 用法: releaseAssetSHA256 <releases JSON> <tag> <资产文件名>；没有 sha256 摘要时输出为空
releaseAssetSHA256() {
    jq -r --arg tag "$2" --arg name "$3" '.[] | select(.tag_name == $tag) | .assets[]?
        | select(.name == $name) | .digest // "" | select(startswith("sha256:")) | ltrimstr("sha256:")' \
        <<<"$1" 2>/dev/null | head -1
}

# TLS证书与私钥匹配验证函数
# 用法: verifyCertKeyMatch <证书文件路径> <私钥文件路径>
# 返回: 0=匹配成功, 1=匹配失败或文件不存在
verifyCertKeyMatch() {
    local certFile="$1"
    local keyFile="$2"

    # 检查文件是否存在
    if [[ ! -f "${certFile}" ]]; then
        echoContent red " ---> 证书验证失败: 证书文件不存在 ${certFile}"
        return 1
    fi
    if [[ ! -f "${keyFile}" ]]; then
        echoContent red " ---> 证书验证失败: 私钥文件不存在 ${keyFile}"
        return 1
    fi

    # 检查文件是否为空
    if [[ ! -s "${certFile}" ]]; then
        echoContent red " ---> 证书验证失败: 证书文件为空"
        return 1
    fi
    if [[ ! -s "${keyFile}" ]]; then
        echoContent red " ---> 证书验证失败: 私钥文件为空"
        return 1
    fi

    # 比证书与私钥各自导出的公钥（PEM 的 SubjectPublicKeyInfo），RSA、EC 都适用。任何一边取不到就算不匹配：
    # 读失败时两边都是空的，拿空的去比（或去算哈希）就把坏文件判成了一对
    local certPub keyPub
    certPub=$(openssl x509 -in "${certFile}" -pubkey -noout 2>/dev/null)
    keyPub=$(openssl pkey -in "${keyFile}" -pubout 2>/dev/null)
    if [[ -z "${certPub}" || -z "${keyPub}" ]]; then
        echoContent red " ---> 证书验证失败: 读不出证书或私钥里的公钥"
        return 1
    fi
    if [[ "${certPub}" != "${keyPub}" ]]; then
        echoContent red " ---> 证书验证失败: 证书与私钥不匹配"
        return 1
    fi
    return 0
}

# 验证证书有效期
# 用法: verifyCertExpiry <证书文件路径>
# 返回: 0=有效, 1=已过期或即将过期(7天内)
verifyCertExpiry() {
    local certFile="$1"

    if [[ ! -f "${certFile}" ]]; then
        return 1
    fi

    # 用 openssl -checkend 判定有效期：避免 BusyBox(Alpine) 的 date -d 无法解析 openssl
    # enddate 文本（如 "Jul  2 12:00:00 2026 GMT"）。checkend N：N 秒后仍有效则退出 0。
    if ! openssl x509 -in "${certFile}" -noout -checkend 0 >/dev/null 2>&1; then
        echoContent red " ---> 证书已过期"
        return 1
    fi

    if ! openssl x509 -in "${certFile}" -noout -checkend 604800 >/dev/null 2>&1; then
        echoContent yellow " ---> 警告: 证书将在 7 天内过期"
    fi

    return 0
}

# echoContent 由 lib/utils.sh 提供（colors: red green yellow blue purple skyBlue white）。
# 旧 inline 版本依赖 ${echoType}（initVar 才赋值）和未定义的 ${printN}，启动早期
# 调用时实际是空命令；lib 版用裸 echo -e，不依赖任何先前初始化。

# 验证IP地址格式
# 参数1: IP地址字符串
# 返回: 0=有效, 1=无效
isValidIP() {
    local ip=$1
    # IPv4 验证
    if [[ "$ip" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]]; then
        local IFS='.'
        read -ra octets <<< "$ip"
        for octet in "${octets[@]}"; do
            if [[ $octet -gt 255 ]]; then
                return 1
            fi
        done
        return 0
    fi
    # IPv6 验证 (简化版，支持完整格式和压缩格式)
    if [[ "$ip" =~ ^([0-9a-fA-F]{0,4}:){1,7}[0-9a-fA-F]{0,4}$ ]] || \
       [[ "$ip" =~ ^([0-9a-fA-F]{1,4}:){7}[0-9a-fA-F]{1,4}$ ]] || \
       [[ "$ip" =~ ^::([0-9a-fA-F]{1,4}:){0,5}[0-9a-fA-F]{1,4}$ ]] || \
       [[ "$ip" =~ ^([0-9a-fA-F]{1,4}:){1,6}:$ ]]; then
        return 0
    fi
    return 1
}

# SELinux / 系统 / CPU 探测由 lib/system-detect.sh 提供；
# SELinux enforcing 与 checkSystem 失败都 exit 1。

# 初始化全局变量
initVar() {
    installType='yum -y install'
    removeType='yum -y remove'
    upgrade="yum -y update"
    #    sudoCMD=""

    # 核心支持的cpu版本
    xrayCoreCPUVendor=""
    warpRegCoreCPUVendor=""

    # 域名
    domain=
    # 安装总进度
    totalProgress=1

    # 当前安装的核心类型：1=xray-core，2=sing-box（早期的 v2ray 值已下线）
    coreKind=

    # 核心安装path
    # coreInstallPath=

    # v2ctl Path
    ctlPath=
    # 1.全部安装
    # 2.个性化安装
    # v2rayAgentInstallType=

    # 当前的个性化安装方式 01234
    currentInstallProtocolType=

    # 前置类型
    frontingType=

    # 选择的个性化安装方式
    selectCustomInstallType=

    # v2ray-core、xray-core配置文件的路径
    configPath=

    # xray-core reality状态
    realityStatus=

    # sing-box配置文件路径
    singBoxConfigPath=

    # sing-box端口

    singBoxVLESSVisionPort=
    singBoxVLESSRealityVisionPort=
    hysteria2InboundPort=
    singBoxTrojanPort=
    singBoxTuicPort=
    singBoxNaivePort=
    singBoxVMessWSPort=
    singBoxVLESSWSPort=
    singBoxVMessHTTPUpgradePort=

    # nginx订阅端口
    subscribePort=

    subscribeType=

    # 这次运行试过升级后的订阅重建：没建完也不在回主菜单时重跑，下次运行再试
    subscribeRebuildTried=

    # sing-box reality serverName publicKey
    singBoxVLESSRealityGRPCServerName=
    singBoxVLESSRealityVisionServerName=
    singBoxVLESSRealityPublicKey=

    # xray-core reality serverName publicKey
    xrayVLESSRealityServerName=
    xrayVLESSRealityPort=
    xrayVLESSRealityXHTTPServerName=
    xrayVLESSRealityXHTTPort=
    #    xrayVLESSRealityPublicKey=

    #    interfaceName=
    # 端口跳跃
    portHoppingStart=
    portHoppingEnd=

    hysteria2PortHoppingStart=
    hysteria2PortHoppingEnd=
    hysteria2PortHopping=

    # tuic配置文件路径
    #    tuicConfigPath=
    tuicAlgorithm=
    tuicPort=

    # 配置文件的path
    currentPath=

    # 配置文件的host
    currentHost=

    # 安装时选择的core类型
    selectCoreType=

    # 默认core版本
    #    v2rayCoreVersion=

    # 随机路径
    customPath=

    # centos version
    centosVersion=

    # UUID
    currentUUID=

    # clients
    currentClients=

    # previousClients
    #    previousClients=

    localIP=

    # 定时任务执行任务名称 RenewTLS-更新证书 UpdateGeo-更新geo文件 UpdateMainland-更新屏蔽大陆网站的清单
    cronName=${1:-}

    # tls安装失败后尝试的次数
    installTLSCount=

    # nginx配置文件路径
    nginxConfigPath=/etc/nginx/conf.d/
    nginxStaticPath=/usr/share/nginx/html/

    # 是否为预览版
    prereleaseStatus=false

    # ssl类型
    sslType=
    # SSL CF API Token
    cfAPIToken=

    # ssl邮箱
    sslEmail=

    # dns ssl状态
    #    dnsSSLStatus=

    # dns tls domain
    dnsTLSDomain=
    ipType=

    # 该域名是否通过dns安装通配符证书
    #    installDNSACMEStatus=

    # 自定义端口
    customPort=

    # hysteria端口
    hysteriaPort=

    # hysteria协议
    #    hysteriaProtocol=

    # hysteria延迟
    #    hysteriaLag=

    # hysteria下行速度
    hysteria2ClientDownloadSpeed=

    # hysteria上行速度
    hysteria2ClientUploadSpeed=

    # Hysteria2 混淆类型（salamander / gecko，空 = 不混淆）与密码
    hysteria2ObfsType=
    hysteria2ObfsPassword=

    # Reality
    realityPrivateKey=
    realityServerName=


    # wget show progress
    wgetShowProgressStatus=

    # warp
    reservedWarpReg=
    publicKeyWarpReg=
    addressWarpReg=
    secretKeyWarpReg=

    # 上次安装配置状态
    lastInstallationConfig=

}

# stripAnsi 由 lib/utils.sh 提供（同样的 [a-zA-Z] 宽匹配）。

# 读取tls证书详情
readAcmeTLS() {
    # 重置 DNS API 状态，避免上次调用的残留值
    installedDNSAPIStatus=""

    local readAcmeDomain=
    if [[ -n "${currentHost}" ]]; then
        readAcmeDomain="${currentHost}"
    fi

    if [[ -n "${domain}" ]]; then
        readAcmeDomain="${domain}"
    fi

    # 如果没有域名，直接返回
    if [[ -z "${readAcmeDomain}" ]]; then
        return
    fi

    dnsTLSDomain=$(echo "${readAcmeDomain}" | awk -F "." '{$1="";print $0}' | sed 's/^[[:space:]]*//' | sed 's/ /./g')
    # 检查通配符证书目录是否存在
    # 注意：通配符证书目录名以字面 "*." 开头，如 *.example.com_ecc
    # 使用 \* 匹配字面星号，避免匹配普通证书目录如 sub.example.com_ecc
    local acmeEccDir
    acmeEccDir=$(find "$HOME/.acme.sh" -maxdepth 1 -type d -name '\*.'"${dnsTLSDomain}_ecc" 2>/dev/null | head -1)
    if [[ -n "${acmeEccDir}" ]]; then
        local keyFile certFile
        # 通配符证书文件名也以字面 "*." 开头
        keyFile=$(find "${acmeEccDir}" -maxdepth 1 -type f -name '\*.'"${dnsTLSDomain}.key" 2>/dev/null | head -1)
        certFile=$(find "${acmeEccDir}" -maxdepth 1 -type f -name '\*.'"${dnsTLSDomain}.cer" 2>/dev/null | head -1)
        if [[ -n "${keyFile}" && -n "${certFile}" ]]; then
            installedDNSAPIStatus=true
        fi
    fi
}

# 读取默认自定义端口
readCustomPort() {
    if [[ -n "${configPath}" && -z "${realityStatus}" && "${coreKind}" == "1" ]]; then
        local port=
        port=$(jq -r .inbounds[0].port "${configPath}${frontingType}.json")
        if [[ "${port}" != "443" ]]; then
            customPort=${port}
        fi
    fi
}

# 读取nginx订阅端口
readNginxSubscribe() {
    local mergedHost
    subscribeType="https"
    # 并口：端口与域名取自带着订阅的那个站点（0 或目标是本机的 7），没有站点能带时算没装
    if [[ -f "${nginxConfigPath}subscribe.conf" ]] && grep -q '^# merged' "${nginxConfigPath}subscribe.conf"; then
        subscribePort=
        if mergedHost=$(subscribeMergedHost); then
            subscribePort=${mergedHost%% *}
            subscribeDomain=${mergedHost#* }
        else
            subscribeType=
        fi
        return 0
    fi
    if [[ -f "${nginxConfigPath}subscribe.conf" ]]; then
        if grep -q "sing-box" "${nginxConfigPath}subscribe.conf"; then
            subscribePort=$(grep -m1 "listen" "${nginxConfigPath}subscribe.conf" | awk '{print $2}')
            subscribeDomain=$(grep "server_name" "${nginxConfigPath}subscribe.conf" | awk '{print $2}')
            subscribeDomain=${subscribeDomain//;/}
            if [[ -n "${currentHost}" && "${subscribeDomain}" != "${currentHost}" ]]; then
                subscribePort=
                subscribeType=
            else
                if ! grep "listen" "${nginxConfigPath}subscribe.conf" | grep "ssl" >/dev/null; then
                    subscribeType="http"
                fi
            fi

        fi
    fi
}

# readInstallType [singbox]：换核时旧 Xray 仍在盘上，订阅站点按本次安装的 sing-box 取配置。
# coreKind: 1=xray-core, 2=sing-box, 空=未安装
readInstallType() {
    coreKind=
    configPath=
    singBoxConfigPath=

    if [[ "${1:-}" != singbox ]]; then
        [[ -d "${PROXY_AGENT_DIR}" ]] || return 0
        if [[ -f "${XRAY_BIN}" ]]; then
            # 检测xray-core
            if [[ -d "${XRAY_CONF_DIR}" ]] && [[ -f "${XRAY_CONF_DIR}/02_VLESS_TCP_inbounds.json" || -f "${XRAY_CONF_DIR}/04_trojan_TCP_inbounds.json" || -f "${XRAY_CONF_DIR}/07_VLESS_vision_reality_inbounds.json" ]]; then
                # xray-core
                configPath=${XRAY_CONF_DIR}/
                ctlPath=${XRAY_BIN}
                coreKind=1
                if [[ -f "${configPath}07_VLESS_vision_reality_inbounds.json" ]]; then
                    realityStatus=1
                fi
                if [[ -f "${SINGBOX_BIN}" ]] && [[ -f "${SINGBOX_FRAGMENT_DIR}/06_hysteria2_inbounds.json" || -f "${SINGBOX_FRAGMENT_DIR}/09_tuic_inbounds.json" ]]; then
                    singBoxConfigPath=${SINGBOX_FRAGMENT_DIR}/
                fi
            fi
            return 0
        fi
        [[ -f "${SINGBOX_BIN}" && -f "${SINGBOX_MERGED_CONFIG}" ]] || return 0
    fi
    ctlPath=${SINGBOX_BIN}
    coreKind=2
    configPath=${SINGBOX_FRAGMENT_DIR}/
    singBoxConfigPath=${configPath}
}

# 读取协议类型
readInstallProtocolType() {
    currentInstallProtocolType=
    frontingType=

    xrayVLESSRealityPort=
    xrayVLESSRealityServerName=

    xrayVLESSRealityXHTTPort=
    xrayVLESSRealityXHTTPServerName=

    currentRealityXHTTPPublicKey=
    currentRealityXHTTPShortId=

    currentRealityPrivateKey=
    currentRealityPublicKey=
    currentRealityShortId=
    currentRealityShortId2=
    realityDestHost=

    currentRealityMldsa65Seed=
    currentRealityMldsa65Verify=

    singBoxVLESSVisionPort=
    hysteria2InboundPort=
    singBoxTrojanPort=

    frontingTypeReality=
    singBoxVLESSRealityVisionPort=
    singBoxVLESSRealityVisionServerName=
    singBoxVLESSRealityGRPCServerName=
    singBoxAnyTLSPort=
    singBoxShadowTlsPort=
    singBoxTuicPort=
    singBoxNaivePort=
    singBoxVMessWSPort=

    local file protocolId
    # 安装根允许含点和下划线，协议只按文件名认（注册表的反查）
    while IFS= read -r file; do
        protocolId=$(parseProtocolIdFromFileName "${file}") || continue
        # 20 是内部用的 SOCKS5 入站，不算装了的协议
        [[ "${protocolId}" == 20 ]] && continue
        currentInstallProtocolType+="${protocolId},"
        case "${protocolId}" in
        0)
            frontingType=02_VLESS_TCP_inbounds
            if [[ "${coreKind}" == "2" ]]; then
                singBoxVLESSVisionPort=$(jq .inbounds[0].listen_port "${file}")
            fi
            ;;
        1)
            if [[ "${coreKind}" == "2" ]]; then
                frontingType=03_VLESS_WS_inbounds
                singBoxVLESSWSPort=$(jq .inbounds[0].listen_port "${file}")
            fi
            ;;
        3)
            if [[ "${coreKind}" == "2" ]]; then
                frontingType=05_VMess_WS_inbounds
                singBoxVMessWSPort=$(jq .inbounds[0].listen_port "${file}")
            fi
            ;;
        4)
            if [[ "${coreKind}" == "2" ]]; then
                frontingType=04_trojan_TCP_inbounds
                singBoxTrojanPort=$(jq .inbounds[0].listen_port "${file}")
            fi
            ;;
        6)
            if [[ "${coreKind}" == "2" ]]; then
                frontingType=06_hysteria2_inbounds
                hysteria2InboundPort=$(jq .inbounds[0].listen_port "${file}")
            fi
            ;;
        7)
            if [[ "${coreKind}" == "1" ]]; then
                xrayVLESSRealityServerName=$(jq -r .inbounds[1].streamSettings.realitySettings.serverNames[0] "${file}")
                realityServerName=${xrayVLESSRealityServerName}
                xrayVLESSRealityPort=$(jq -r .inbounds[0].port "${file}")

                realityDomainPort=$(jq -r '.inbounds[1].streamSettings.realitySettings | .target // .dest // ""' "${file}" | awk -F '[:]' '{print $2}')
                realityDestHost=$(jq -r '.inbounds[1].streamSettings.realitySettings | .target // .dest // "" | split(":")[0] | if . == "127.0.0.1" then . else empty end' "${file}")

                currentRealityPublicKey=$(jq -r .inbounds[1].streamSettings.realitySettings.publicKey "${file}")
                currentRealityPrivateKey=$(jq -r .inbounds[1].streamSettings.realitySettings.privateKey "${file}")
                currentRealityShortId=$(jq -r .inbounds[1].streamSettings.realitySettings.shortIds[0] "${file}")
                currentRealityShortId2=$(jq -r '.inbounds[1].streamSettings.realitySettings.shortIds[1] // empty' "${file}")

                # // empty 兜底：很老的 Vision 配置（mldsa65 特性引入之前生成）没这俩字段，
                # 不加 // empty 会让 jq -r 输出字面字符串 "null"，再被 initRealityMldsa65
                # 当作合法 seed 复用、写进新配置，PQ 握手会失败。
                currentRealityMldsa65Seed=$(jq -r '.inbounds[1].streamSettings.realitySettings.mldsa65Seed // empty' "${file}")
                currentRealityMldsa65Verify=$(jq -r '.inbounds[1].streamSettings.realitySettings.mldsa65Verify // empty' "${file}")

                frontingTypeReality=07_VLESS_vision_reality_inbounds

            elif [[ "${coreKind}" == "2" ]]; then
                frontingTypeReality=07_VLESS_vision_reality_inbounds
                singBoxVLESSRealityVisionPort=$(jq -r .inbounds[0].listen_port "${file}")
                singBoxVLESSRealityVisionServerName=$(jq -r .inbounds[0].tls.server_name "${file}")
                realityDomainPort=$(jq -r .inbounds[0].tls.reality.handshake.server_port "${file}")
                realityDestHost=$(jq -r '.inbounds[0].tls.reality.handshake.server // "" | if . == "127.0.0.1" then . else empty end' "${file}")
                currentRealityShortId=$(jq -r '.inbounds[0].tls.reality.short_id[0] // empty' "${file}")
                currentRealityShortId2=$(jq -r '.inbounds[0].tls.reality.short_id[1] // empty' "${file}")

                realityServerName=${singBoxVLESSRealityVisionServerName}
                if [[ -f "${configPath}reality_key" ]]; then
                    singBoxVLESSRealityPublicKey=$(grep "publicKey" <"${configPath}reality_key" | awk -F "[:]" '{print $2}')

                    currentRealityPrivateKey=$(jq -r .inbounds[0].tls.reality.private_key "${file}")
                    currentRealityPublicKey=${singBoxVLESSRealityPublicKey}
                fi
            fi
            ;;
        8)
            if [[ "${coreKind}" == "2" ]]; then
                frontingTypeReality=08_VLESS_vision_gRPC_inbounds
                singBoxVLESSRealityGRPCServerName=$(jq -r .inbounds[0].tls.server_name "${file}")
                if [[ -f "${configPath}reality_key" ]]; then
                    singBoxVLESSRealityPublicKey=$(grep "publicKey" <"${configPath}reality_key" | awk -F "[:]" '{print $2}')
                fi
            fi
            ;;
        9)
            if [[ "${coreKind}" == "2" ]]; then
                frontingType=09_tuic_inbounds
                singBoxTuicPort=$(jq .inbounds[0].listen_port "${file}")
            fi
            ;;
        10)
            if [[ "${coreKind}" == "2" ]]; then
                frontingType=10_naive_inbounds
                singBoxNaivePort=$(jq .inbounds[0].listen_port "${file}")
            fi
            ;;
        11)
            if [[ "${coreKind}" == "2" ]]; then
                frontingType=11_VMess_HTTPUpgrade_inbounds
                singBoxVMessHTTPUpgradePort=$(grep 'listen' <${nginxConfigPath}sing_box_VMess_HTTPUpgrade.conf | awk '{print $2}')
            fi
            ;;
        12)
            xrayVLESSRealityXHTTPort=$(jq -r .inbounds[0].port "${file}")

            xrayVLESSRealityXHTTPServerName=$(jq -r .inbounds[0].streamSettings.realitySettings.serverNames[0] "${file}")

            currentRealityXHTTPPublicKey=$(jq -r .inbounds[0].streamSettings.realitySettings.publicKey "${file}")
            currentRealityXHTTPShortId=$(jq -r .inbounds[0].streamSettings.realitySettings.shortIds[0] "${file}")

            # ML-DSA-65 后量子签名（与 Vision 配置对齐）。// empty 兜底见 Vision 分支注释——
            # 旧 XHTTP 配置缺这俩字段时不加兜底会得到字面 "null"，导致 initRealityMldsa65 复用
            # 假值。empty 兜底后 jq 返回空串，触发重新生成。
            currentRealityMldsa65Seed=$(jq -r '.inbounds[0].streamSettings.realitySettings.mldsa65Seed // empty' "${file}")
            currentRealityMldsa65Verify=$(jq -r '.inbounds[0].streamSettings.realitySettings.mldsa65Verify // empty' "${file}")

            # 7 与 12 共用一套 Reality 设置，没装 7 时从 12 读：只认 7 的话，0 + 12 的机器重装沿用配置时目标要重答、
            # 密钥与 shortId 重新生成，手里的 12 链接作废
            if [[ ! -f "${configPath}07_VLESS_vision_reality_inbounds.json" ]]; then
                realityServerName=${xrayVLESSRealityXHTTPServerName}
                realityDomainPort=$(jq -r '.inbounds[0].streamSettings.realitySettings | .target // .dest // ""' "${file}" | awk -F '[:]' '{print $2}')
                realityDestHost=$(jq -r '.inbounds[0].streamSettings.realitySettings | .target // .dest // "" | split(":")[0] | if . == "127.0.0.1" then . else empty end' "${file}")
                currentRealityPublicKey=${currentRealityXHTTPPublicKey}
                currentRealityPrivateKey=$(jq -r '.inbounds[0].streamSettings.realitySettings.privateKey // empty' "${file}")
                currentRealityShortId=${currentRealityXHTTPShortId}
                currentRealityShortId2=$(jq -r '.inbounds[0].streamSettings.realitySettings.shortIds[1] // empty' "${file}")
            fi
            ;;
        13)
            if [[ "${coreKind}" == "2" ]]; then
                frontingType=13_anytls_inbounds
                singBoxAnyTLSPort=$(jq .inbounds[0].listen_port "${file}")
            fi
            ;;
        14)
            if [[ "${coreKind}" == "2" ]]; then
                # ss2022 的 users[].password 是派生 uPSK，不能还原 UUID，只在没有其他身份源时使用。
                if [[ -z "${frontingType}" ]]; then
                    frontingType=14_ss2022_inbounds
                fi
                ss2022Port=$(jq .inbounds[0].listen_port "${file}")
            fi
            ;;
        16)
            if [[ "${coreKind}" == "2" ]]; then
                # 外层密码就是 UUID，比 ss2022 的派生 uPSK 适合当身份源
                if [[ -z "${frontingType}" || "${frontingType}" == "14_ss2022_inbounds" ]]; then
                    frontingType=16_shadowtls_inbounds
                fi
                singBoxShadowTlsPort=$(jq .inbounds[0].listen_port "${file}")
            fi
            ;;
        17)
            hysteria2InboundPort=$(jq .inbounds[0].port "${file}")
            ;;
        esac
    done < <([[ -n "${configPath}" ]] && find "${configPath}" -name "*inbounds.json" | sort)

    if [[ "${coreKind}" == "1" && -n "${singBoxConfigPath}" ]]; then
        if [[ -f "${singBoxConfigPath}06_hysteria2_inbounds.json" ]]; then
            currentInstallProtocolType="${currentInstallProtocolType}6,"
            hysteria2InboundPort=$(jq .inbounds[0].listen_port "${singBoxConfigPath}06_hysteria2_inbounds.json")
        fi
        if [[ -f "${singBoxConfigPath}09_tuic_inbounds.json" ]]; then
            currentInstallProtocolType="${currentInstallProtocolType}9,"
            singBoxTuicPort=$(jq .inbounds[0].listen_port "${singBoxConfigPath}09_tuic_inbounds.json")
        fi
    fi
    currentInstallProtocolType=",${currentInstallProtocolType}"
}

# debPackageInstalled NAME → 0=这个 deb 包装着。不经管道问 dpkg-query：pipefail 开着，`dpkg -l | grep -q` 里 grep 一命中就退出，
# dpkg 还在写就被 SIGPIPE 打断，整条管道算失败，装着也判成没装，后面的放行端口就静默跳过了
debPackageInstalled() {
    [[ "$(dpkg-query -W -f '${Status}' "$1" 2>/dev/null)" == *"ok installed" ]]
}

# allowPort PORT [TYPE] [SOURCE_IP] → 按在用的防火墙放行 PORT（a:b 是区间），TYPE 默认 tcp；SOURCE_IP 是单个地址，地址族在这里选，
# 调用方不拼 /32（IPv6 拼上就成了整段网段）。放行失败 exit 1；没有一支接得住而入站默认拒绝时只提示，端口得用户自己放行
allowPort() {
    local type=${2:-tcp}
    local sourceIP=$3 handled=
    # ufw 的状态行跟着会话语言翻译，Python gettext 的 LANGUAGE 优先于 LC_ALL。
    if { debPackageInstalled ufw || rc-update show 2>/dev/null | grep ufw >/dev/null; } &&
        LC_ALL=C LANGUAGE=C ufw status 2>/dev/null | grep -Fx 'Status: active' >/dev/null; then
        handled=true
        # ufw 自己跳过已有的同一条；按子串查重会把 8443/tcp 当成 443/tcp。
        if [[ -n "${sourceIP}" ]]; then
            ufw allow from "${sourceIP}" to any port "$1" proto "${type}"
        else
            ufw allow "$1/${type}"
        fi
        checkUFWAllowPort "$1" "${type}"
    elif systemctl status firewalld 2>/dev/null | grep "active (running)" >/dev/null; then
        # 不写 --zone：加、查、检查都落在默认区。写死 public 的话，默认区不是 public 的机器上规则全落进没挂网卡的区，一条不生效
        local updateFirewalldStatus=
        handled=true
        if [[ -n "${sourceIP}" ]]; then
            local richRule
            richRule=$(firewalldRichRule "$1" "${type}" "${sourceIP}")
            if ! firewall-cmd --permanent --query-rich-rule="${richRule}" >/dev/null 2>&1; then
                updateFirewalldStatus=true
                firewall-cmd --permanent --add-rich-rule="${richRule}"
                checkFirewalldAllowPort "$1"
            fi
        elif ! firewall-cmd --list-ports --permanent | grep -w "$1/${type}" >/dev/null; then
            updateFirewalldStatus=true
            local firewallPort=$1
            if echo "${firewallPort}" | grep -q ":"; then
                firewallPort=$(echo "${firewallPort}" | awk -F ":" '{print $1"-"$2}')
            fi
            firewall-cmd --add-port="${firewallPort}/${type}" --permanent
            checkFirewalldAllowPort "${firewallPort}"
        fi

        if echo "${updateFirewalldStatus}" | grep -q "true"; then
            firewall-cmd --reload
        fi
    elif command -v nft >/dev/null 2>&1 && systemctl is-active --quiet nftables 2>/dev/null; then
        if nft list chain inet filter input >/dev/null 2>&1; then
            handled=true
            allowPortNft "$1" "${type}" "${sourceIP}"
        fi
    elif debPackageInstalled netfilter-persistent && systemctl status netfilter-persistent 2>/dev/null | grep "active (exited)" >/dev/null; then
        handled=true
        allowPortIptables "$1" "${type}" "${sourceIP}"
    fi
    if [[ -z "${handled}" ]] && inboundDefaultDenies; then
        echoContent yellow " ---> $(t FIREWALL_UNHANDLED "$1/${type}")"
    fi
}

# firewalldRichRule PORT TYPE SOURCE_IP → allowPort 限来源时在 firewalld 上加的 rich rule，地址族按 SOURCE_IP 选
firewalldRichRule() {
    local family=ipv4
    [[ "$3" == *:* ]] && family=ipv6
    echo "rule family=\"${family}\" source address=\"$3\" port protocol=\"$2\" port=\"$1\" accept"
}

# revokePort PORT TYPE [SOURCE_IP] → 删掉 allowPort 同样参数在 ufw / firewalld 上加的那一条，同端口的别的规则不碰；没找到返回 1。
# 用户事先手加过一模一样的也会被删，只拿它收脚本自己独占的端口。ufw 关着也删（规则存着，一开又生效）；sshd 在用的端口留着
revokePort() {
    local ufwRule=() fwdRemove=() rich revoked=1 added src=${3:-} want line
    if command -v ufw >/dev/null 2>&1; then
        added=$(ufw show added 2>/dev/null)
        # ufw 把 IPv6 来源记成规范写法（小写、压缩），照存下的原文比认不出、收不掉：按 ipv6Hex 找到它记的那个写法
        if [[ "${src}" == *:* ]] && want=$(ipv6Hex "${src}"); then
            while read -r line; do
                [[ "${line}" == "ufw allow from "*" to any port $1 proto $2" ]] || continue
                line=${line#ufw allow from }
                [[ "$(ipv6Hex "${line%% *}")" == "${want}" ]] && src=${line%% *} && break
            done <<<"${added}"
        fi
        ufwRule=(allow "$1/$2")
        [[ -n "${src}" ]] && ufwRule=(allow from "${src}" to any port "$1" proto "$2")
        # show added 列的是 ufw 记下的命令；ufw 删不存在的规则也返回 0，不先查就分不清删没删到
        grep -xF "ufw ${ufwRule[*]}" <<<"${added}" >/dev/null || ufwRule=()
    fi
    if systemctl is-active --quiet firewalld 2>/dev/null; then
        if [[ -n "${3:-}" ]]; then
            rich=$(firewalldRichRule "$1" "$2" "$3")
            firewall-cmd --permanent --query-rich-rule="${rich}" >/dev/null 2>&1 && fwdRemove=(--remove-rich-rule="${rich}")
        elif firewall-cmd --permanent --list-ports 2>/dev/null | tr ' ' '\n' | grep -xF "$1/$2" >/dev/null; then
            # 整项比对，不用 --query-port：它把落在用户区间里的端口也算有，删了会把那段区间拆开
            fwdRemove=(--remove-port="$1/$2")
        fi
    fi
    [[ ${#ufwRule[@]} -gt 0 || ${#fwdRemove[@]} -gt 0 ]] || return 1
    if grep -qxF "$1" <<<"$(sshListenPorts)"; then
        echoContent yellow " ---> $(t UNINSTALL_KEEP_SSH_RULE)"
        return 0
    fi
    if [[ ${#ufwRule[@]} -gt 0 ]] && ufw delete "${ufwRule[@]}" >/dev/null; then
        revoked=0
    fi
    if [[ ${#fwdRemove[@]} -gt 0 ]] && firewall-cmd --permanent "${fwdRemove[@]}" >/dev/null && firewall-cmd --reload >/dev/null; then
        revoked=0
    fi
    return "${revoked}"
}

# inboundDefaultDenies → 0 = 入站默认拒绝：iptables 的 INPUT 策略是 DROP 或有一条无条件的 DROP / REJECT，
# 或 nft 里挂在 input 钩子上的链策略是 drop。看的是内核此刻的规则，不管是谁下的（手工下的 iptables 规则也算）
inboundDefaultDenies() {
    local rules nl=$'\n' iptRe nftRe
    iptRe="(^|${nl})(-P INPUT DROP|-A INPUT -j (DROP|REJECT))"
    nftRe="hook input[^${nl}]*policy drop"
    rules=$(iptables -S INPUT 2>/dev/null)
    [[ "${rules}" =~ ${iptRe} ]] && return 0
    rules=$(nft list ruleset 2>/dev/null)
    [[ "${rules}" =~ ${nftRe} ]]
}

# allowPortNft PORT TYPE [SOURCE_IP] → 在 inet filter input 最前面插一条带 (Proxy-agent) 注释的放行，再写回开机加载的配置。
# 不限来源就不写 saddr（ip saddr 只匹配 IPv4）；注释要套一层引号，nft 把参数拼成一行再解析，带空格的注释没引号就是语法错误
allowPortNft() {
    local comment="allow $1/$2(Proxy-agent)" match=() line addr
    if [[ -n "$3" ]]; then
        match=(ip saddr "$3")
        [[ "$3" == *:* ]] && match=(ip6 saddr "$3")
    fi
    # 同端口同协议、来源一致的已有就不加；nft 把 /32 打成裸地址、IPv6 打成压缩形式，IPv6 按 ipv6Hex 比
    while read -r line; do
        [[ "${line}" == *"comment \"${comment}\""* ]] || continue
        addr=$(sed -nE 's/.*ip6? saddr ([^ ]+).*/\1/p' <<<"${line}")
        [[ -z "$3" && -z "${addr}" ]] && return 0
        [[ -n "$3" && "${addr}" == "$3" ]] && return 0
        [[ "$3" == *:* && "${addr}" == *:* && "$(ipv6Hex "${addr}")" == "$(ipv6Hex "$3")" ]] && return 0
    done < <(nft list chain inet filter input)
    if ! nft insert rule inet filter input "${match[@]}" "$2" dport "${1/:/-}" counter accept comment "\"${comment}\""; then
        echoContent red " ---> $1端口开放失败"
        exit 1
    fi
    echoContent green " ---> $1端口开放成功"
    nftSaveOwnRules
}

# nftablesConfFile → nftables.service 开机加载的那份配置（Debian /etc/nftables.conf，RHEL /etc/sysconfig/nftables.conf），没有返回 1
nftablesConfFile() {
    local conf
    conf=$(systemctl show -p ExecStart --value nftables 2>/dev/null | grep -oE -- '-f [^ ;]+' | head -n 1 | cut -d' ' -f2)
    conf=${conf:-/etc/nftables.conf}
    [[ -f "${conf}" ]] && echo "${conf}"
}

# nftSaveOwnRules → 把 inet filter input 里带 (Proxy-agent) 的规则重写成配置末尾的标记段，管理员的其余内容一字不动。
# nft -f 是原子的：段里一条加载不了，开机时整套规则都起不来，所以先 nft -c 校验，不过就不写（这次开机内规则照样生效）
nftSaveOwnRules() {
    local conf rules tmp
    if ! conf=$(nftablesConfFile); then
        echoContent yellow " ---> $(t NFT_PERSIST_NO_CONF)"
        return 0
    fi
    rules=$(nft list chain inet filter input | grep -F '(Proxy-agent)' |
        sed -E 's/^[[:space:]]+//; s/counter packets [0-9]+ bytes [0-9]+/counter/; s/^/insert rule inet filter input /')
    tmp=$(mktemp "${conf}.XXXXXX") || return 0
    {
        sed '/^# Proxy-agent begin$/,/^# Proxy-agent end$/d' "${conf}"
        if [[ -n "${rules}" ]]; then
            printf '%s\n' '# Proxy-agent begin' "${rules}" '# Proxy-agent end'
        fi
    } >"${tmp}"
    if nft -c -f "${tmp}" >/dev/null 2>&1; then
        cat "${tmp}" >"${conf}"
    else
        echoContent yellow " ---> $(t NFT_PERSIST_CHECK_FAILED "${conf}")"
    fi
    rm -f "${tmp}"
}

# allowPortIptables PORT TYPE [SOURCE_IP] → INPUT 最前面插一条带注释的放行。不限来源时 iptables、ip6tables 各一条
# （IPv6 归 ip6tables 的策略管），限来源时按地址族只加一边
allowPortIptables() {
    local tool updated= src=() tools=(iptables ip6tables) rule
    if [[ -n "$3" ]]; then
        src=(-s "$3")
        tools=(iptables)
        [[ "$3" == *:* ]] && tools=(ip6tables)
    fi
    for tool in "${tools[@]}"; do
        command -v "${tool}" >/dev/null 2>&1 || continue
        # 不限来源的 IPv6 那条尽力而为：有的 VPS 内核没有 IPv6 的 netfilter 模块，ip6tables 一条都下不了，不该让整个安装停下
        if [[ "${tool}" == ip6tables && -z "$3" ]] && ! ip6tables -L INPUT -n >/dev/null 2>&1; then
            echoContent yellow " ---> $(t IPT6_UNAVAILABLE "$1")"
            continue
        fi
        rule=(INPUT -p "$2" "${src[@]}" --dport "$1" -m comment --comment "allow $1/$2(Proxy-agent)" -j ACCEPT)
        "${tool}" -C "${rule[@]}" 2>/dev/null && continue
        if ! "${tool}" -I "${rule[@]}"; then
            echoContent red " ---> $1端口开放失败"
            exit 1
        fi
        updated=true
    done
    if [[ -n "${updated}" ]]; then
        netfilter-persistent save
    fi
}

# firewallDefaultDenies → 0 = allowPort 会用的那个防火墙默认拒绝入站，按源放行才真把端口藏起来；
# 没有在用的防火墙、默认放行、firewalld 默认区 target 是 ACCEPT（trusted）都返回 1。判断顺序必须与 allowPort 一致
firewallDefaultDenies() {
    if { debPackageInstalled ufw || rc-update show 2>/dev/null | grep ufw >/dev/null; } &&
        LC_ALL=C LANGUAGE=C ufw status 2>/dev/null | grep -Fx 'Status: active' >/dev/null; then
        LC_ALL=C LANGUAGE=C ufw status verbose | grep -E "Default: (deny|reject) \(incoming\)" >/dev/null
    elif systemctl status firewalld 2>/dev/null | grep "active (running)" >/dev/null; then
        [[ "$(firewall-cmd --permanent --zone="$(firewall-cmd --get-default-zone)" --get-target 2>/dev/null)" != "ACCEPT" ]]
    elif command -v nft >/dev/null 2>&1 && systemctl is-active --quiet nftables 2>/dev/null; then
        nft list chain inet filter input 2>/dev/null | grep "policy drop" >/dev/null
    elif debPackageInstalled netfilter-persistent && systemctl status netfilter-persistent 2>/dev/null | grep "active (exited)" >/dev/null; then
        [[ "$(iptables -S INPUT 2>/dev/null)" =~ ^-P\ INPUT\ (DROP|REJECT) ]]
    else
        return 1
    fi
}
# externalListeners → 本机此刻对外在听的端口，一行一个「PORT/PROTO 进程名」。只听回环的不算，
# DHCP 客户端的 68、546/udp 也不算：ufw 自带的规则放行它们的回包
externalListeners() {
    ss -H -ltnup 2>/dev/null | awk '{
        n = split($5, a, ":"); port = a[n]; addr = substr($5, 1, length($5) - length(port) - 1)
        if (addr ~ /^(127\.|\[::1\]|\[::ffff:127\.)/ || ($1 == "udp" && (port == 68 || port == 546))) next
        proc = "-"; if (match($0, /"[^"]+"/)) proc = substr($0, RSTART + 1, RLENGTH - 2)
        print port "/" $1, proc
    }' | sort -u
}

# acme.sh 用 standalone 续签时才临时监听 80，两次续签之间也需要保留放行。
standaloneRenewalNeedsHttp() {
    grep -s "^Le_Webroot='no'" "$HOME"/.acme.sh/*/*.conf >/dev/null
}

# offerUfw → Debian / Ubuntu 装机时还没有防火墙在管（firewalld、nftables 服务没开，入站也不是默认拒绝；调用方已排除 ufw 与 netfilter-persistent），
# 就在终端里问要不要装 ufw 并启用，默认不要。0 = ufw 装上了（没能启用也算），调用方不能再装与它互斥的 iptables-persistent；不是终端、答 N、
# 装不上都返回 1。启用前放行 sshd 的端口（一个都认不出就放行 22）与本脚本在用的端口，不然连不进来；启用失败就 ufw disable 撤下半套规则
offerUfw() {
    local sshPorts ours others answer rule rules chainPort chainSource
    stdinIsTty || return 1
    # 入站已经默认拒绝（手工下的 iptables 规则这类）就不问：ufw 的链接在已有的 DROP 后面，放行全不生效。
    # 返回 1 由调用方装 iptables-persistent，allowPort 那一支把放行插在 INPUT 最前面
    if systemctl is-active --quiet firewalld 2>/dev/null || systemctl is-active --quiet nftables 2>/dev/null || inboundDefaultDenies; then
        return 1
    fi
    sshPorts=$(sshListenPorts | grep -E '^[0-9]+$' | sort -un)
    [[ -n "${sshPorts}" ]] || sshPorts=22
    # 本脚本在用的端口：协议入站、附加端口与订阅（proxyPortsInUse），nginx 的 80 跳转与 standalone 续签的 80。
    # 这次没重装的不会再走 allowPort，所以启用前一起放行；看配置不看监听，安装途中 nginx、内核可能正停着
    ours=$(proxyPortsInUse)
    if [[ -f "${nginxConfigPath}http_redirect.conf" ]] || standaloneRenewalNeedsHttp; then
        ours+=$'\n80/tcp'
    fi
    # 出口 / 中继收链路的端口不在协议入站里：不列进「别的程序在听」，放行时照向导的写法另加（限了来源的带来源）
    chainPort=$(jq -r '.inbounds[0].listen_port // empty' "${SINGBOX_FRAGMENT_DIR}/chain_inbound.json" 2>/dev/null)
    others=$(externalListeners | awk -v skip=" $(tr '\n' ' ' <<<"${sshPorts}") " -v ours=" $(tr '\n' ' ' <<<"${ours}") ${chainPort:+${chainPort}/tcp }" '{
        split($1, p, "/"); if (index(skip, " " p[1] " ") || index(ours, " " $1 " ")) next; print
    }')
    echoContent yellow "\n$(t UFW_OFFER "${sshPorts//$'\n'/, }")"
    if [[ -n "${others}" ]]; then
        echoContent yellow "$(t UFW_OFFER_OTHERS)"
        sed 's/^/    /' <<<"${others}"
    fi
    read -r -p "$(t UFW_OFFER_PROMPT)" answer
    isYesInput "${answer}" || return 1
    if ! ${installType} ufw >/dev/null 2>&1 || ! debPackageInstalled ufw; then
        echoContent yellow " ---> $(t UFW_INSTALL_FAILED)"
        return 1
    fi
    ufw default deny incoming >/dev/null
    ufw default allow outgoing >/dev/null
    rules=$(sed 's|$|/tcp|' <<<"${sshPorts}"; printf '%s\n' "${ours}")
    chainSource=$(chainInboundAllowedIP)
    if [[ -n "${chainPort}" && -n "${chainSource}" ]]; then
        rules+=$'\n'"from ${chainSource} to any port ${chainPort} proto tcp"
    elif [[ -n "${chainPort}" ]]; then
        rules+=$'\n'"${chainPort}/tcp"
    fi
    while IFS= read -r rule; do
        [[ -n "${rule}" ]] || continue
        # 有一条没放行成就不启用：默认拒绝已经写下，一启用它就进不来了（SSH 的话连当前的连接之后也进不来）
        # shellcheck disable=SC2086
        if ! ufw allow ${rule} >/dev/null; then
            echoContent yellow " ---> $(t UFW_ENABLE_FAILED)"
            return 0
        fi
    done <<<"${rules}"
    if ufw --force enable >/dev/null 2>&1 && LC_ALL=C LANGUAGE=C ufw status | grep "Status: active" >/dev/null; then
        echoContent green " ---> $(t UFW_ENABLED "${sshPorts//$'\n'/, }")"
    else
        # 启用失败时 ufw 只把开关改回 no，已加载的规则留在内核里、INPUT 策略停在 DROP，不关掉入站就被半套规则挡着
        ufw disable >/dev/null 2>&1
        echoContent yellow " ---> $(t UFW_ENABLE_FAILED)"
    fi
    return 0
}

# getPublicIP 由 lib/system-detect.sh 提供（同样的接口：默认 IPv4，
# 第一参数可指定 4/6；保留 currentHost==Reality serverName 时短路返回 currentHost）。

# checkUFWAllowPort PORT TYPE → 按「端口/协议」整列比对 ufw status 的第一列；子串比对会把 8443/tcp 当成 443/tcp
checkUFWAllowPort() {
    if ufw status | awk -v rule="$1/$2" '$1 == rule {found = 1} END {exit !found}'; then
        echoContent green " ---> $1端口开放成功"
    else
        echoContent red " ---> $1端口开放失败"
        exit 1
    fi
}

# 输出firewall-cmd端口开放状态
checkFirewalldAllowPort() {
    if firewall-cmd --list-ports --permanent | grep "$1" >/dev/null || firewall-cmd --list-rich-rules --permanent | grep "$1" >/dev/null; then
        echoContent green " ---> $1端口开放成功"
    else
        echoContent red " ---> $1端口开放失败"
        exit 1
    fi
}

# 读取Tuic配置
readSingBoxConfig() {
    tuicPort=
    hysteriaPort=
    if [[ -n "${singBoxConfigPath}" ]]; then

        if [[ -f "${singBoxConfigPath}09_tuic_inbounds.json" ]]; then
            tuicPort=$(jq -r '.inbounds[0].listen_port' "${singBoxConfigPath}09_tuic_inbounds.json")
            tuicAlgorithm=$(jq -r '.inbounds[0].congestion_control' "${singBoxConfigPath}09_tuic_inbounds.json")
        fi
        if [[ -f "${singBoxConfigPath}06_hysteria2_inbounds.json" ]]; then
            hysteriaPort=$(jq -r '.inbounds[0].listen_port' "${singBoxConfigPath}06_hysteria2_inbounds.json")
            # 落盘约定：up_mbps 存客户端下行、down_mbps 存客户端上行（服务端上行 = 客户端下行），读回按同一约定，
            # 否则重新生成订阅时上下行对调。BBR 的配置不写带宽，读回为空，订阅随之不给客户端带宽
            hysteria2ClientDownloadSpeed=$(jq -r '.inbounds[0].up_mbps // empty' "${singBoxConfigPath}06_hysteria2_inbounds.json")
            hysteria2ClientUploadSpeed=$(jq -r '.inbounds[0].down_mbps // empty' "${singBoxConfigPath}06_hysteria2_inbounds.json")
            hysteria2ObfsType=$(jq -r '.inbounds[0].obfs.type // empty' "${singBoxConfigPath}06_hysteria2_inbounds.json")
            hysteria2ObfsPassword=$(jq -r '.inbounds[0].obfs.password // empty' "${singBoxConfigPath}06_hysteria2_inbounds.json")
        fi
    fi
    # 17 是 Xray 的入站，读进 6 的这几个变量：一台机器上只有其中一个，订阅照同一套写。
    # brutalUp 是服务端上行即客户端下行；带 packetSize 的 salamander 就是 gecko
    local hy17="${XRAY_CONF_DIR}/17_hysteria_inbounds.json" mask='.inbounds[0].streamSettings.finalmask'
    if [[ "${coreKind}" == "1" && -f "${hy17}" ]]; then
        hysteriaPort=$(jq -r '.inbounds[0].port' "${hy17}")
        hysteria2ClientDownloadSpeed=$(jq -r "${mask}.quicParams | select(.congestion? == \"brutal\") | .brutalUp // empty | sub(\" *mbps\$\"; \"\")" "${hy17}")
        hysteria2ClientUploadSpeed=$(jq -r "${mask}.quicParams | select(.congestion? == \"brutal\") | .brutalDown // empty | sub(\" *mbps\$\"; \"\")" "${hy17}")
        hysteria2ObfsType=$(jq -r "${mask}.udp[0] | select(.type? == \"salamander\") | if .settings.packetSize then \"gecko\" else \"salamander\" end" "${hy17}")
        hysteria2ObfsPassword=$(jq -r "${mask}.udp[0].settings.password // empty" "${hy17}")
    fi
}

# 读取上次安装的配置
readLastInstallationConfig() {
    # 只有链式片段的 sing-box 机也有 configPath，那里没有可复用的协议配置
    if [[ -n "${configPath}" && "$(scanInstalledProtocols "${configPath}")" != "," ]]; then
        read -r -p "读取到上次安装的配置，是否使用 ？[y/n]:" lastInstallationConfigStatus
        if isYesInput "${lastInstallationConfigStatus}"; then
            lastInstallationConfig=true
        fi
    fi
}
# removeProtocolInbounds TYPE INBOUND [FILE...] → 先按入站里的端口收跳跃，再删除入站及其附加片段。
removeProtocolInbounds() {
    removeProtocolPortHopping "$1" "$2" || return 1
    rm -f -- "${@:2}"
}

# 卸载 sing-box
unInstallSingBox() {
    local type=$1 file restart= extra=()
    if [[ -n "${singBoxConfigPath}" ]] && grep -qF "${type}" "${SINGBOX_MERGED_CONFIG}"; then
        case "${type}" in
        tuic) file="${singBoxConfigPath}09_tuic_inbounds.json" ;;
        hysteria2)
            file="${singBoxConfigPath}06_hysteria2_inbounds.json"
            if [[ "${coreKind}" == 1 ]]; then
                extra=("${XRAY_CONF_DIR}"/02_dokodemodoor_inbounds_hysteria_*.json)
                [[ -f "${extra[0]}" ]] && restart=1
            fi
            ;;
        *) return 1 ;;
        esac
        removeProtocolInbounds "${type}" "${file}" "${extra[@]}" || exit 1
        echoContent green " ---> 删除sing-box ${type}配置成功"
    fi

    singBoxKeepOrRemove
    if [[ -n "${restart}" ]] && xrayDaemonRunning; then restartXray; fi
    refreshSubscribeAfterInstall
    if [[ -z "${coreKind}" && ! -e "${SINGBOX_BIN}" ]]; then
        echoContent yellow " ---> $(t NO_PROTOCOL_LEFT_HINT)"
    fi
}

# singBoxKeepOrRemove → 删过协议片段之后：片段里还有入站（6 / 9、链式的桥与出口）或还有协议的片段文件（坏的也算，留给合并去报）就重启 sing-box，
# 一个都不剩就连服务、二进制与合并出来的 config.json 一起删。按盘上的片段判，不看 config.json 在不在：它要留到新的合并通过才换
singBoxKeepOrRemove() {
    if singBoxFragmentsHaveInbounds || [[ "$(scanInstalledProtocols "${SINGBOX_FRAGMENT_DIR}")" == *[0-9]* ]]; then
        readInstallType
        echoContent yellow " ---> 检测到有其他配置，保留sing-box核心"
        handleSingBox start
    else
        handleSingBox stop
        singBoxAutostart off
        rm -f /etc/systemd/system/sing-box.service /etc/init.d/sing-box
        rm -f "${SINGBOX_MERGED_CONFIG}" || exit 1
        # 出口表与各出口的密钥重装协议后还用得上：有就先问；不在终端里问不了，留着
        local extNodes entry exits keepExits= answer
        exits=$(jq -r '.chains | length' "${CHAIN_MULTI_INFO}" 2>/dev/null)
        if [[ "${exits:-0}" -gt 0 ]]; then
            keepExits=1
            if stdinIsTty; then
                read -r -p "$(t CHAIN_EXITS_DELETE_CONFIRM "${exits}")" answer
                isYesInput "${answer}" && keepExits=
            fi
        fi
        # 外部节点清单是用户填的，没有片段能重建；清单空了才整个删
        extNodes=$(jq -r '.nodes | length' "${EXTERNAL_NODE_FILE}" 2>/dev/null)
        if [[ -n "${keepExits}" ]]; then
            for entry in "${SINGBOX_DIR:?}"/*; do
                [[ "${entry}" == "${SINGBOX_CONF_DIR}" ]] || rm -rf "${entry}"
            done
            echoContent yellow " ---> $(t CHAIN_EXITS_KEPT "${exits}")"
        elif [[ "${extNodes:-0}" -gt 0 ]]; then
            for entry in "${SINGBOX_DIR:?}"/* "${SINGBOX_CONF_DIR}"/*; do
                [[ "${entry}" == "${SINGBOX_CONF_DIR}" || "${entry}" == "${EXTERNAL_NODE_FILE}" ]] || rm -rf "${entry}"
            done
            echoContent yellow " ---> $(t EXT_NODES_KEPT "${extNodes}")"
        else
            rm -rf ${SINGBOX_DIR:?}/*
        fi
        readInstallType
        echoContent green " ---> sing-box 卸载完成"
    fi
}

# 检查文件目录以及path路径
readConfigHostPathUUID() {
    currentPath=
    currentDefaultPort=
    currentUUID=
    currentClients=
    currentHost=
    currentPort=
    currentCDNAddress=
    xrayVLESSRealityVisionPort=
    singBoxVMessWSPath=
    singBoxVLESSWSPath=
    singBoxVMessHTTPUpgradePath=

    if [[ "${coreKind}" == "1" ]]; then

        # 安装
        if [[ -n "${frontingType}" ]]; then
            currentHost=$(jq -r '.inbounds[0].streamSettings.tlsSettings.certificates[0].certificateFile | split("/")[-1] | rtrimstr(".crt")' "${configPath}${frontingType}.json")

            currentPort=$(jq .inbounds[0].port ${configPath}${frontingType}.json)

            currentDefaultPort=$(corePortDefault)
            if [[ -z "${currentDefaultPort}" ]]; then
                currentDefaultPort=$(jq -r .inbounds[0].port ${configPath}${frontingType}.json)
            fi
            currentUUID=$(jq -r .inbounds[0].settings.clients[0].id ${configPath}${frontingType}.json)
            currentClients=$(jq -r .inbounds[0].settings.clients ${configPath}${frontingType}.json)
        fi

        # reality
        if echo ${currentInstallProtocolType} | grep -q ",7,"; then

            currentClients=$(jq -r .inbounds[1].settings.clients ${configPath}07_VLESS_vision_reality_inbounds.json)
            currentUUID=$(jq -r .inbounds[1].settings.clients[0].id ${configPath}07_VLESS_vision_reality_inbounds.json)
            xrayVLESSRealityVisionPort=$(jq -r .inbounds[0].port ${configPath}07_VLESS_vision_reality_inbounds.json)
            if [[ "${currentPort}" == "${xrayVLESSRealityVisionPort}" ]]; then
                xrayVLESSRealityVisionPort="${currentDefaultPort}"
            elif [[ -z "${frontingType}" ]]; then
                # 没装 0 时附加端口转给的是 7（corePortTarget）：设了默认附加端口，7 的节点就发它
                local realityDefaultPort
                realityDefaultPort=$(corePortDefault)
                if [[ -n "${realityDefaultPort}" ]]; then
                    xrayVLESSRealityVisionPort=${realityDefaultPort}
                fi
            fi
        fi
    elif [[ "${coreKind}" == "2" ]]; then
        # fronting 落在 ss2022 上且装有 Reality 时改用 Reality 文件当身份源——ss2022 的 password 是派生 uPSK
        if [[ "${frontingType}" == "14_ss2022_inbounds" && -n "${frontingTypeReality}" ]]; then
            currentUUID=$(jq -r .inbounds[0].users[0].uuid ${configPath}${frontingTypeReality}.json)
            currentClients=$(jq -r .inbounds[0].users ${configPath}${frontingTypeReality}.json)
        elif [[ -n "${frontingType}" ]]; then
            # 14 / 16 没有 tls 块：读成字面 null 会被当成域名，订阅每次查看都重配、换端口
            currentHost=$(jq -r '.inbounds[0].tls.server_name // empty' "${configPath}${frontingType}.json")
            if echo ${currentInstallProtocolType} | grep -q ",11," && [[ -z "${currentHost}" ]]; then
                currentHost=$(grep 'server_name' <${nginxConfigPath}sing_box_VMess_HTTPUpgrade.conf | awk '{print $2}')
                currentHost=${currentHost//;/}
            fi
            # 4 / 6 / 10 / 13 / 16 的凭据在 password 里：只读 uuid 会得到字面 null，被当成有现成账号沿用下去
            currentUUID=$(jq -r '.inbounds[0].users[0] | .uuid // .password // empty' "${configPath}${frontingType}.json")
            currentClients=$(jq -r .inbounds[0].users ${configPath}${frontingType}.json)
        elif [[ -n "${frontingTypeReality}" ]]; then
            currentUUID=$(jq -r .inbounds[0].users[0].uuid ${configPath}${frontingTypeReality}.json)
            currentClients=$(jq -r .inbounds[0].users ${configPath}${frontingTypeReality}.json)
        fi
    fi

    # 读取path
    if [[ -n "${configPath}" && -n "${frontingType}" ]]; then
        if [[ "${coreKind}" == "1" ]]; then
            local fallback
            fallback=$(jq -r -c '.inbounds[0].settings.fallbacks[]|select(.path)' ${configPath}${frontingType}.json | head -1)

            local path
            path=$(jq -r '.path | ltrimstr("/")' <<<"${fallback}")
            case $(jq -r .dest <<<"${fallback}") in
            31297) currentPath=${path%ws} ;;
            31299) currentPath=${path%vws} ;;
            esac

            # 尝试读取alpn h2 Path
            if [[ -z "${currentPath}" ]]; then
                dest=$(jq -r -c '.inbounds[0].settings.fallbacks[]|select(.alpn)|.dest' ${configPath}${frontingType}.json | head -1)
                if [[ "${dest}" == "31302" || "${dest}" == "31304" ]]; then
                    if grep -q "trojangrpc {" <${nginxConfigPath}alone.conf; then
                        currentPath=$(grep "trojangrpc {" <${nginxConfigPath}alone.conf | awk -F "[/]" '{print $2}' | awk -F "[t][r][o][j][a][n]" '{print $1}')
                    elif grep -q "grpc {" <${nginxConfigPath}alone.conf; then
                        currentPath=$(grep "grpc {" <${nginxConfigPath}alone.conf | head -1 | awk -F "[/]" '{print $2}' | awk -F "[g][r][p][c]" '{print $1}')
                    fi
                fi
            fi
            if [[ -z "${currentPath}" && -f "${configPath}15_VLESS_XHTTP_TLS_inbounds.json" ]]; then
                currentPath=$(jq -r .inbounds[0].streamSettings.xhttpSettings.path "${configPath}15_VLESS_XHTTP_TLS_inbounds.json" | sed -e 's#^/##' -e 's#xhttp$##')
            fi
        elif [[ "${coreKind}" == "2" && -f "${singBoxConfigPath}05_VMess_WS_inbounds.json" ]]; then
            singBoxVMessWSPath=$(jq -r .inbounds[0].transport.path "${singBoxConfigPath}05_VMess_WS_inbounds.json")
            currentPath=$(jq -r .inbounds[0].transport.path "${singBoxConfigPath}05_VMess_WS_inbounds.json" | awk -F "[/]" '{print $2}')
        fi
        if [[ "${coreKind}" == "2" && -f "${singBoxConfigPath}03_VLESS_WS_inbounds.json" ]]; then
            singBoxVLESSWSPath=$(jq -r .inbounds[0].transport.path "${singBoxConfigPath}03_VLESS_WS_inbounds.json")
            currentPath=$(jq -r .inbounds[0].transport.path "${singBoxConfigPath}03_VLESS_WS_inbounds.json" | awk -F "[/]" '{print $2}')
            currentPath=${currentPath::-2}
        fi
        if [[ "${coreKind}" == "2" && -f "${singBoxConfigPath}11_VMess_HTTPUpgrade_inbounds.json" ]]; then
            singBoxVMessHTTPUpgradePath=$(jq -r .inbounds[0].transport.path "${singBoxConfigPath}11_VMess_HTTPUpgrade_inbounds.json")
            currentPath=$(jq -r .inbounds[0].transport.path "${singBoxConfigPath}11_VMess_HTTPUpgrade_inbounds.json" | awk -F "[/]" '{print $2}')
            # currentPath=${currentPath::-2}
        fi
    fi
    # 12 的 path 不靠 0：只装 7、12 的机器没有带证书的入站，上面整段不进，path 读不回来的话链接和菜单 5 的重配都会写成 /xHTTP
    if [[ -z "${currentPath}" && "${coreKind}" == "1" && -f "${configPath}12_VLESS_XHTTP_inbounds.json" ]]; then
        currentPath=$(jq -r .inbounds[0].streamSettings.xhttpSettings.path "${configPath}12_VLESS_XHTTP_inbounds.json" | sed -e 's#^/##' -e 's#xHTTP$##')
    fi
    if [[ -f "${PROXY_AGENT_DIR}/cdn" ]] && [[ -n "$(head -1 ${PROXY_AGENT_DIR}/cdn)" ]]; then
        currentCDNAddress=$(head -1 ${PROXY_AGENT_DIR}/cdn)
    else
        currentCDNAddress="${currentHost}"
    fi
}

# 状态展示
showInstallStatus() {
    if [[ -n "${coreKind}" ]]; then
        if [[ "${coreKind}" == 1 ]]; then
            if xrayDaemonRunning; then
                echoContent yellow "\n$(t CORE_CURRENT_RUNNING "Xray-core")"
            else
                echoContent yellow "\n$(t CORE_CURRENT_STOPPED "Xray-core")"
            fi

        elif [[ "${coreKind}" == 2 ]]; then
            if singBoxDaemonRunning; then
                echoContent yellow "\n$(t CORE_CURRENT_RUNNING "sing-box")"
            else
                echoContent yellow "\n$(t CORE_CURRENT_STOPPED "sing-box")"
            fi
        fi
        # 读取协议类型
        readInstallProtocolType

        if [[ -n ${currentInstallProtocolType} ]]; then
            local pid
            echoContent yellow "$(t PROTOCOLS_INSTALLED): \c"
            # 各项用 \c 抑制换行、按 ID 升序打印；末尾补一个换行，否则菜单首项会接在协议行末
            for pid in $(tr ',' '\n' <<<"${currentInstallProtocolType}" | sort -n); do
                echoContent yellow "$(getProtocolDisplayName "${pid}") \c"
            done
            echo
        fi
    fi
}

# chainRefuseCoreSwitch TARGET_CORE → 本机是链式入口时拒绝换内核：入口在两种内核下结构不同，换过去旧内核那半被删，
# 留下的那半再没有流量进来，链路静默失效。出口 / 中继只在 sing-box 片段里，换内核不受影响。
# 协议卸光了（coreKind 为空）出口表还可以留着：这时按 has_xray 认它是给哪个内核建的，不然装上另一个内核它就静默不生效
chainRefuseCoreSwitch() {
    local builtFor=${coreKind}
    [[ -f "${CHAIN_MULTI_INFO}" ]] || return 0
    if [[ -z "${builtFor}" ]]; then
        builtFor=2
        if jq -e '.has_xray == true' "${CHAIN_MULTI_INFO}" >/dev/null 2>&1; then builtFor=1; fi
    fi
    [[ "${builtFor}" != "$1" ]] || return 0
    echoContent red " ---> $(t CHAIN_REFUSE_CORE_SWITCH)"
    exit 1
}

# 清理旧残留。singBoxProtocolsDel PREV_CORE：Xray 安装只在从 sing-box 内核（PREV_CORE=2）切过来时删它的协议入站，
# 已是 Xray 内核时旁挂的 9 与链式出口 / 中继原样留着，旁挂的 6 在装了 17 时换掉；删完片段里还有入站就让 sing-box 接着跑
cleanUp() {
    if [[ "$1" == "xrayDel" ]]; then
        handleXray stop
        # 17 的跳跃规则随它走：Xray 删了，留着的规则把区间转进没人听的端口
        if [[ -f "${XRAY_CONF_DIR}/17_hysteria_inbounds.json" ]]; then
            removeProtocolPortHopping hysteria2 "${XRAY_CONF_DIR}/17_hysteria_inbounds.json"
        fi
        # 服务单元连同自启一起撤：留着的话每次开机都去拉一个已删掉的二进制
        if [[ "${release}" == "alpine" ]]; then
            rc-update del xray default >/dev/null 2>&1
            rm -f /etc/init.d/xray
        elif [[ -f /etc/systemd/system/xray.service ]]; then
            systemctl disable xray.service >/dev/null 2>&1
            rm -f /etc/systemd/system/xray.service
            systemctl daemon-reload >/dev/null 2>&1
        fi
        rm -rf ${XRAY_DIR:?}/*
        rm -f "${nginxConfigPath}http_redirect.conf"
    elif [[ "$1" == "singBoxProtocolsDel" ]]; then
        local file
        if [[ "$2" != "2" ]]; then
            # 两个 Hysteria2 抢同一个端口、拼车也只计得到 17：在 Xray 启动前停掉 sing-box 里的那个。跳跃规则由装 17 的那一步接过去
            if [[ -f "${XRAY_CONF_DIR}/17_hysteria_inbounds.json" && -f "${SINGBOX_FRAGMENT_DIR}/06_hysteria2_inbounds.json" ]]; then
                rm -f "${SINGBOX_FRAGMENT_DIR}/06_hysteria2_inbounds.json" "${SINGBOX_MERGED_CONFIG}"
                echoContent green " ---> $(t HY2_SIDECAR_REPLACED)"
                # 这里只停：别的片段还在的话 reloadCore 会再起它；一个片段都不剩时删二进制要等装机守卫撤掉（installSettle）
                handleSingBox stop
                hysteriaSidecarSwapped=1
            fi
            if [[ -f "${SINGBOX_FRAGMENT_DIR}/06_hysteria2_inbounds.json" || -f "${SINGBOX_FRAGMENT_DIR}/09_tuic_inbounds.json" ]]; then
                echoContent yellow " ---> $(t CLEANUP_SIDECAR_KEPT)"
            fi
            return 0
        fi
        handleSingBox stop
        rm -f "${SINGBOX_MERGED_CONFIG}"
        for file in "${SINGBOX_FRAGMENT_DIR}"/*_inbounds.json; do
            if [[ -f "${file}" && -n "$(parseProtocolIdFromFileName "${file}")" ]]; then
                rm -f "${file}"
            fi
        done
        # 11 的对外那一端在 nginx：入站删了它也得走，不然 nginx 接着占着那个端口，端口分配却已经不把它算在用
        rm -f "${nginxConfigPath}sing_box_VMess_HTTPUpgrade.conf"
        if singBoxFragmentsHaveInbounds; then
            handleSingBox start
        fi
    fi
}
# -------------------------------------------------------------

# 初始化安装目录
mkdirTools() {
    # TLS证书目录 - 设置严格权限保护私钥
    mkdir -p ${TLS_DIR}
    chmod 700 ${TLS_DIR}

    # subscribe_local/_remote 存明文节点配置（含 UUID），收紧到 root-only；
    # nginx 只读对外发布目录 subscribe/，不受影响
    mkdir -p ${SUBSCRIBE_LOCAL_DIR}/default
    mkdir -p ${SUBSCRIBE_LOCAL_DIR}/clashMeta
    chmod 700 ${SUBSCRIBE_LOCAL_DIR}

    mkdir -p ${SUBSCRIBE_REMOTE_DIR}/default
    mkdir -p ${SUBSCRIBE_REMOTE_DIR}/clashMeta
    chmod 700 ${SUBSCRIBE_REMOTE_DIR}

    mkdir -p ${SUBSCRIBE_DIR}/default
    mkdir -p ${SUBSCRIBE_DIR}/clashMetaProfiles
    mkdir -p ${SUBSCRIBE_DIR}/clashMeta

    mkdir -p ${SUBSCRIBE_DIR}/sing-box
    mkdir -p ${SUBSCRIBE_DIR}/sing-box_profiles
    mkdir -p ${SUBSCRIBE_LOCAL_DIR}/sing-box
    # nginx 的 worker 不是 root：要进得了安装根、读得到 subscribe/ 下的文件，否则订阅与拼车页一律 403。
    # umask 严的机器以前建出来的是 700 / 600，这里只补读与进入，不收任何权限
    chmod a+x "${PROXY_AGENT_DIR}"
    chmod -R a+rX "${SUBSCRIBE_DIR}"

    # Xray配置目录 - 设置适当权限
    mkdir -p ${XRAY_CONF_DIR}
    chmod 700 ${XRAY_CONF_DIR}
    mkdir -p ${XRAY_DIR}/tmp
    mkdir -p /etc/systemd/system/

    # WARP配置目录 - 包含私钥
    mkdir -p ${WARP_DIR}
    chmod 700 ${WARP_DIR}

    # sing-box配置目录 - 设置适当权限
    mkdir -p ${SINGBOX_FRAGMENT_DIR}
    chmod 700 ${SINGBOX_CONF_DIR}

    mkdir -p /usr/share/nginx/html/
}
# checkRoot 由 lib/system-detect.sh 提供（非 root 直接 exit 1；
# 旧 inline 仅打印不退出是隐藏 bug——后续大量写 /etc/、systemctl 操作必然失败）。

# 安装工具包
installTools() {
    echoContent skyBlue "\n$(t PROGRESS_STEP "$1" "${totalProgress}") : $(t PROG_INSTALL_TOOLS)"
    installBaseTools

    # 检测nginx版本，并提供是否卸载的选项
    # 个性化安装里一个要证书的协议都没选（7、12 这类 Reality）就不装 nginx 与 acme.sh；全部安装时清单为空，照装
    if [[ -n "${selectCustomInstallType}" ]] && ! anyProtocolRequiresTLS "${selectCustomInstallType}"; then
        echoContent green " ---> 检测到无需依赖Nginx的服务，跳过安装"
    else
        if ! command -v nginx >/dev/null 2>&1; then
            echoContent green " ---> 安装nginx"
            installNginxTools || exit 1
        elif ! nginxAtLeast 1.14; then
            read -r -p "读取到当前的Nginx版本过旧（低于1.14），是否卸载后重新安装 ？[y/n]:" unInstallNginxStatus
            if isYesInput "${unInstallNginxStatus}"; then
                ${removeType} nginx >/dev/null 2>&1
                echoContent yellow " ---> nginx卸载完成"
                echoContent green " ---> 安装nginx"
                installNginxTools || exit 1
            else
                exit 0
            fi
        fi
    fi

    if [[ -n "${selectCustomInstallType}" ]] && ! anyProtocolRequiresTLS "${selectCustomInstallType}"; then
        echoContent green " ---> 检测到无需依赖证书的服务，跳过安装"
    else
        if [[ ! -d "$HOME/.acme.sh" ]] || [[ -d "$HOME/.acme.sh" && -z $(find "$HOME/.acme.sh/acme.sh") ]]; then
            echoContent green " ---> 安装acme.sh"
            # acme.sh 把 curl 的响应头写进 HTTP_HEADER 指的文件；不给就自己在 /tmp 建一个、装完不删
            local acmeHttpHeader=
            acmeHttpHeader=$(mktemp "${TLS_DIR}/.acme-header.XXXXXX") || acmeHttpHeader=
            curl -s https://get.acme.sh | HTTP_HEADER="${acmeHttpHeader}" sh >${TLS_DIR}/acme.log 2>&1
            [[ -n "${acmeHttpHeader}" ]] && rm -f "${acmeHttpHeader}"

            if [[ ! -d "$HOME/.acme.sh" ]] || [[ -z $(find "$HOME/.acme.sh/acme.sh") ]]; then
                echoContent red "  acme安装失败--->"
                tail -n 100 ${TLS_DIR}/acme.log
                echoContent yellow "错误排查:"
                echoContent red "  1.获取Github文件失败，请等待Github恢复后尝试，恢复进度可查看 [https://www.githubstatus.com/]"
                echoContent red "  2.acme.sh脚本出现bug，可查看[https://github.com/acmesh-official/acme.sh] issues"
                echoContent red "  3.如纯IPv6机器，请设置NAT64,可执行下方命令，如果添加下方命令还是不可用，请尝试更换其他NAT64"
                echoContent skyBlue "  sed -i \"1i\\\nameserver 2a00:1098:2b::1\\\nnameserver 2a00:1098:2c::1\\\nnameserver 2a01:4f8:c2c:123f::1\\\nnameserver 2a01:4f9:c010:3f02::1\" /etc/resolv.conf"
                exit 1
            fi
        fi
    fi

}

# installBaseTools → 等包管理器空闲、刷新索引、补齐脚本自己要用的命令行工具（jq / wget / curl / tar 等，不含 nginx 与 acme.sh）。
# 只配链式角色的裸机从没跑过安装流程，也必须先过这里：installSingBox 缺 jq / wget 时会被误报成网络问题
installBaseTools() {
    # 修复ubuntu个别系统问题
    if [[ "${release}" == "ubuntu" ]]; then
        dpkg --configure -a
    fi

    # 等 apt/dpkg 跑完而不是 kill -9：SIGKILL 截断 dpkg 事务会损坏包数据库。unattended-upgrades 按命令行认——
    # 常驻的 unattended-upgrade-shutdown 进程名同样截断成 unattended-upgr，按名字认会等满超时、装机必败
    if [[ "${release}" == "debian" || "${release}" == "ubuntu" ]]; then
        local aptWaited=0
        while pgrep -x "apt|apt-get|dpkg|aptitude" >/dev/null 2>&1 || pgrep -f "(^|/)unattended-upgrade( |$)" >/dev/null 2>&1; do
            if [[ ${aptWaited} -eq 0 ]]; then
                echoContent yellow " ---> $(t PKG_MANAGER_WAIT)"
            fi
            if [[ ${aptWaited} -ge 120 ]]; then
                echoContent red " ---> $(t PKG_MANAGER_WAIT_TIMEOUT)"
                exit 1
            fi
            sleep 5
            aptWaited=$((aptWaited + 5))
        done
    fi

    echoContent green " ---> $(t INSTALL_CHECKING)"

    ${upgrade} >${PROXY_AGENT_DIR}/install.log 2>&1
    if grep <"${PROXY_AGENT_DIR}/install.log" -q "changed"; then
        ${updateReleaseInfoChange} >/dev/null 2>&1
    fi

    if [[ "${release}" == "centos" ]]; then
        # 只清确认已死的陈旧锁；删活锁会让两个 yum 并发写包数据库
        if [[ -f "/var/run/yum.pid" ]]; then
            local yumPid
            yumPid=$(cat /var/run/yum.pid 2>/dev/null)
            if [[ -n "${yumPid}" ]] && kill -0 "${yumPid}" 2>/dev/null; then
                echoContent red " ---> $(t PKG_MANAGER_YUM_LIVE "${yumPid}")"
                exit 1
            fi
            rm -f /var/run/yum.pid
        fi
        ${installType} epel-release >/dev/null 2>&1
    fi

    if ! wget --help >/dev/null 2>&1; then
        echoContent green " ---> $(t INSTALL_TOOL "wget")"
        ${installType} wget >/dev/null 2>&1
    fi

    # 装了 ufw 就不装 iptables-persistent：两包互斥，apt -y 会直接卸掉 ufw，用户的默认拒绝随之失效、整机全开
    if ! command -v netfilter-persistent >/dev/null 2>&1 && ! debPackageInstalled ufw; then
        if [[ "${release}" == "debian" || "${release}" == "ubuntu" ]] && ! offerUfw; then
            echoContent green " ---> $(t INSTALL_TOOL "iptables")"
            echo "iptables-persistent iptables-persistent/autosave_v4 boolean true" | debconf-set-selections
            echo "iptables-persistent iptables-persistent/autosave_v6 boolean true" | debconf-set-selections
            ${installType} iptables-persistent >/dev/null 2>&1
        fi
    fi

    if ! curl --help >/dev/null 2>&1; then
        echoContent green " ---> $(t INSTALL_TOOL "curl")"
        ${installType} curl >/dev/null 2>&1
    fi

    if ! unzip >/dev/null 2>&1; then
        echoContent green " ---> $(t INSTALL_TOOL "unzip")"
        ${installType} unzip >/dev/null 2>&1
    fi

    if ! socat -h >/dev/null 2>&1; then
        echoContent green " ---> $(t INSTALL_TOOL "socat")"
        ${installType} socat >/dev/null 2>&1
    fi

    if ! tar --help >/dev/null 2>&1; then
        echoContent green " ---> $(t INSTALL_TOOL "tar")"
        ${installType} tar >/dev/null 2>&1
    fi

    if ! crontab -l >/dev/null 2>&1; then
        echoContent green " ---> $(t INSTALL_TOOL "crontabs")"
        if [[ "${release}" == "ubuntu" || "${release}" == "debian" ]]; then
            # 不装推荐包：Debian 上 cron 推荐的 MTA 会拉进常驻 127.0.0.1:25 的 exim4，本脚本的定时任务输出都写日志、用不上邮件
            ${installType} --no-install-recommends cron >/dev/null 2>&1
        else
            ${installType} crontabs >/dev/null 2>&1
        fi
    fi
    ensureCronService
    if ! jq --help >/dev/null 2>&1; then
        echoContent green " ---> $(t INSTALL_TOOL "jq")"
        ${installType} jq >/dev/null 2>&1
    fi

    if ! command -v ld >/dev/null 2>&1; then
        echoContent green " ---> $(t INSTALL_TOOL "binutils")"
        ${installType} binutils >/dev/null 2>&1
    fi

    if ! openssl help >/dev/null 2>&1; then
        echoContent green " ---> 安装openssl"
        ${installType} openssl >/dev/null 2>&1
    fi

    if ! qrencode --help >/dev/null 2>&1; then
        echoContent green " ---> 安装qrencode"
        # Alpine 的命令行工具在 libqrencode-tools 里，没有叫 qrencode 的包，按这个名字装会静默失败、一直没有二维码
        if [[ "${release}" == "alpine" ]]; then
            ${installType} libqrencode-tools >/dev/null 2>&1
        else
            ${installType} qrencode >/dev/null 2>&1
        fi
    fi

    if ! command -v lsb_release >/dev/null 2>&1; then
        if [[ "${release}" == "ubuntu" || "${release}" == "debian" ]]; then
            ${installType} lsb-release >/dev/null 2>&1
        elif [[ "${release}" == "centos" ]]; then
            ${installType} redhat-lsb-core >/dev/null 2>&1
        else
            ${installType} lsb-release >/dev/null 2>&1
        fi
    fi

    if ! lsof -h >/dev/null 2>&1; then
        echoContent green " ---> 安装lsof"
        ${installType} lsof >/dev/null 2>&1
    fi

    ensureAlpineProcps

    if ! dig -h >/dev/null 2>&1; then
        echoContent green " ---> 安装dig"
        if echo "${installType}" | grep -qw "apt"; then
            ${installType} dnsutils >/dev/null 2>&1
        elif echo "${installType}" | grep -qw "yum"; then
            ${installType} bind-utils >/dev/null 2>&1
        elif echo "${installType}" | grep -qw "apk"; then
            ${installType} bind-tools >/dev/null 2>&1
        fi
    fi
}
# 开机启动
bootStartup() {
    local serviceName=$1
    if [[ "${release}" == "alpine" ]]; then
        rc-update add "${serviceName}" default
    else
        systemctl daemon-reload
        systemctl enable "${serviceName}"
    fi
}
# 让 cron 守护进程真的在跑：BusyBox 自带 crontab 但 Alpine 从不自启 crond，定时任务会静默不执行
ensureCronService() {
    local serviceName=cron
    if [[ "${release}" == "alpine" || "${release}" == "centos" ]]; then
        serviceName=crond
    fi
    if [[ "${release}" == "alpine" ]]; then
        rc-service "${serviceName}" status >/dev/null 2>&1 && return 0
    else
        systemctl is-active --quiet "${serviceName}" 2>/dev/null && return 0
    fi
    bootStartup "${serviceName}" >/dev/null 2>&1
    local startOk=true
    if [[ "${release}" == "alpine" ]]; then
        rc-service "${serviceName}" start >/dev/null 2>&1 || startOk=false
    else
        systemctl start "${serviceName}" >/dev/null 2>&1 || startOk=false
    fi
    if [[ "${startOk}" != "true" ]]; then
        echoContent yellow " ---> $(t CRON_SERVICE_START_FAILED "${serviceName}")"
        return 1
    fi
    echoContent green " ---> $(t CRON_SERVICE_STARTED "${serviceName}")"
}
# addNginxAptRepo debian|ubuntu → 配 nginx.org 的 mainline 源，签名钥只给这个源用（signed-by）。钥文件里没有官网公布的那把
# （NGINX_SIGNING_KEY_FPR）就不配、返回 1。钥下到 mktemp 里：固定的 /tmp 文件名能被别的本地账号抢先放一把自己的
addNginxAptRepo() {
    local keyring=/usr/share/keyrings/nginx-archive-keyring.gpg key gpgHome fprs codename
    apt install gnupg ca-certificates lsb-release -y >/dev/null 2>&1
    if ! command -v gpg >/dev/null 2>&1 || ! codename=$(lsb_release -cs 2>/dev/null) || [[ -z "${codename}" ]]; then
        echoContent red " ---> $(t NGINX_REPO_TOOLS_MISSING)"
        return 1
    fi
    key=$(mktemp) || return 1
    if ! gpgHome=$(mktemp -d); then
        rm -f "${key}"
        return 1
    fi
    if ! curl -fsSL -o "${key}" https://nginx.org/keys/nginx_signing.key; then
        rm -rf "${key}" "${gpgHome}"
        echoContent red " ---> $(t NGINX_KEY_DOWNLOAD_FAILED)"
        return 1
    fi
    # 只取主钥的指纹（紧跟 pub 的那行 fpr）；官网的核对办法就是看里面有没有这一把，别的钥可以有
    fprs=$(gpg --homedir "${gpgHome}" --dry-run --quiet --no-keyring --import --import-options import-show --with-colons "${key}" 2>/dev/null |
        awk -F: '$1 == "pub" {want = 1; next} $1 == "fpr" && want {print $10} {want = 0}')
    if ! grep -qxF "${NGINX_SIGNING_KEY_FPR}" <<<"${fprs}"; then
        rm -rf "${key}" "${gpgHome}"
        echoContent red " ---> $(t NGINX_KEY_FPR_MISMATCH "${NGINX_SIGNING_KEY_FPR}")"
        return 1
    fi
    if ! mkdir -p "${keyring%/*}" || ! gpg --homedir "${gpgHome}" --dearmor <"${key}" >"${keyring}.new" ||
        ! chmod 644 "${keyring}.new" || ! mv -f "${keyring}.new" "${keyring}"; then
        rm -rf "${key}" "${gpgHome}" "${keyring}.new"
        echoContent red " ---> $(t NGINX_KEY_DOWNLOAD_FAILED)"
        return 1
    fi
    rm -rf "${key}" "${gpgHome}"
    # trusted.gpg.d 里的钥对所有 apt 源都生效，脚本以前放在这里的同一把收掉
    rm -f /etc/apt/trusted.gpg.d/nginx_signing.asc
    echo "deb [signed-by=${keyring}] https://nginx.org/packages/mainline/$1 ${codename} nginx" >/etc/apt/sources.list.d/nginx.list
    printf 'Package: *\nPin: origin nginx.org\nPin: release o=nginx\nPin-Priority: 900\n' >/etc/apt/preferences.d/99nginx
    apt update >/dev/null 2>&1
    echoContent yellow " ---> $(t NGINX_REPO_NO_AUTO_UPDATE)"
}

# 安装Nginx
installNginxTools() {

    if [[ "${release}" == "debian" || "${release}" == "ubuntu" ]]; then
        addNginxAptRepo "${release}" || return 1
    elif [[ "${release}" == "centos" ]]; then
        ${installType} yum-utils >/dev/null 2>&1
        cat <<EOF >/etc/yum.repos.d/nginx.repo
[nginx-stable]
name=nginx stable repo
baseurl=https://nginx.org/packages/centos/\$releasever/\$basearch/
gpgcheck=1
enabled=1
gpgkey=https://nginx.org/keys/nginx_signing.key
module_hotfixes=true

[nginx-mainline]
name=nginx mainline repo
baseurl=https://nginx.org/packages/mainline/centos/\$releasever/\$basearch/
gpgcheck=1
enabled=0
gpgkey=https://nginx.org/keys/nginx_signing.key
module_hotfixes=true
EOF
        yum-config-manager --enable nginx-mainline >/dev/null 2>&1
    elif [[ "${release}" == "alpine" ]]; then
        rm "${nginxConfigPath}default.conf"
    fi
    if ! ${installType} nginx >/dev/null 2>&1; then
        echoContent red " ---> $(t NGINX_INSTALL_FAILED)"
        return 1
    fi
    bootStartup nginx
}

# 通过dns检查域名的IP
checkDNSIP() {
    local domain=$1
    local dnsIP=
    ipType=4
    dnsIP=$(dig @1.1.1.1 +time=2 +short "${domain}" | grep -E "^(([0-9]|[1-9][0-9]|1[0-9]{2}|2[0-4][0-9]|25[0-5])\.){3}([0-9]|[1-9][0-9]|1[0-9]{2}|2[0-4][0-9]|25[0-5])$")
    if [[ -z "${dnsIP}" ]]; then
        dnsIP=$(dig @8.8.8.8 +time=2 +short "${domain}" | grep -E "^(([0-9]|[1-9][0-9]|1[0-9]{2}|2[0-4][0-9]|25[0-5])\.){3}([0-9]|[1-9][0-9]|1[0-9]{2}|2[0-4][0-9]|25[0-5])$")
    fi
    if echo "${dnsIP}" | grep -q "timed out" || [[ -z "${dnsIP}" ]]; then
        echo
        echoContent red " ---> 无法通过DNS获取域名 IPv4 地址"
        echoContent green " ---> 尝试检查域名 IPv6 地址"
        dnsIP=$(dig @2606:4700:4700::1111 +time=2 aaaa +short "${domain}")
        ipType=6
        if echo "${dnsIP}" | grep -q "network unreachable" || [[ -z "${dnsIP}" ]]; then
            echoContent red " ---> 无法通过DNS获取域名IPv6地址，退出安装"
            exit 1
        fi
    fi
    local publicIP=

    publicIP=$(getPublicIP "${ipType}")
    if [[ "${publicIP}" != "${dnsIP}" ]]; then
        echoContent red " ---> 域名解析IP与当前服务器IP不一致\n"
        echoContent yellow " ---> 请检查域名解析是否生效以及正确"
        echoContent green " ---> 当前VPS IP：${publicIP}"
        echoContent green " ---> DNS解析 IP：${dnsIP}"
        exit 1
    else
        echoContent green " ---> 域名IP校验通过"
    fi
}
# checkPortOpenCleanup → 端口自检的收尾，自检期间也登记成退出守卫：删掉临时 server 块，停掉带着它起来的 nginx。
# 留着的话之后每次起 nginx 都多听这个端口；只删文件不停 nginx，在跑的那份还带着它
checkPortOpenCleanup() {
    rm -f "${nginxConfigPath}checkPortOpen.conf"
    handleNginx stop
}

# 检查端口实际开放状态
checkPortOpen() {
    handleSingBox stop
    handleXray stop

    local port=$1
    local domain=$2
    local checkPortOpenResult=
    allowPort "${port}"

    handleNginx stop
    # 初始化nginx配置
    exitGuardPush checkPortOpenCleanup
    touch ${nginxConfigPath}checkPortOpen.conf
    local listenIPv6PortConfig=

    if [[ -n $(curl -s -6 -m 4 https://www.cloudflare.com/cdn-cgi/trace | grep "ip" | cut -d "=" -f 2) ]]; then
        listenIPv6PortConfig="listen [::]:${port};"
    fi
    cat <<EOF >${nginxConfigPath}checkPortOpen.conf
server {
    listen ${port};
    ${listenIPv6PortConfig}
    server_name ${domain};
    location /checkPort {
        return 200 'fjkvymb6len';
    }
    location /ip {
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header REMOTE-HOST \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        default_type text/plain;
        return 200 \$proxy_add_x_forwarded_for;
    }
}
EOF
    handleNginx start
    # 检查域名+端口的开放
    checkPortOpenResult=$(curl -s -m 10 "http://${domain}:${port}/checkPort")
    localIP=$(curl -s -m 10 "http://${domain}:${port}/ip")
    checkPortOpenCleanup
    exitGuardPop checkPortOpenCleanup
    if [[ "${checkPortOpenResult}" == "fjkvymb6len" ]]; then
        echoContent green " ---> 检测到${port}端口已开放"
    else
        echoContent green " ---> 未检测到${port}端口开放，退出安装"
        if echo "${checkPortOpenResult}" | grep -q "cloudflare"; then
            echoContent yellow " ---> 请关闭云朵后等待三分钟重新尝试"
        else
            if [[ -z "${checkPortOpenResult}" ]]; then
                echoContent red " ---> 请检查是否有网页防火墙，比如Oracle等云服务商"
                echoContent red " ---> 检查是否自己安装过nginx并且有配置冲突，可以尝试DD纯净系统后重新尝试"
            else
                echoContent red " ---> 错误日志：${checkPortOpenResult}，请将此错误日志通过issues提交反馈"
            fi
        fi
        exit 1
    fi
    checkIP "${localIP}"
}

# 初始化Nginx申请证书配置
initTLSNginxConfig() {
    handleNginx stop
    echoContent skyBlue "\n进度  $1/${totalProgress} : 初始化Nginx申请证书配置"
    # 域名采集：复用 readValidDomain 做"输入即校验"，失败统一回到本函数自身重试
    if [[ -n "${currentHost}" && -z "${lastInstallationConfig}" ]]; then
        echo
        read -r -p "读取到上次安装记录，是否使用上次安装时的域名 ？[y/n]:" historyDomainStatus
        if isYesInput "${historyDomainStatus}"; then
            domain=${currentHost}
            echoContent yellow "\n ---> 域名: ${domain}"
        else
            echo
            echoContent yellow "请输入要配置的域名 例: example.com --->"
            if ! readValidDomain "域名:" domain; then
                initTLSNginxConfig 3
                return
            fi
        fi
    elif [[ -n "${currentHost}" && -n "${lastInstallationConfig}" ]]; then
        domain=${currentHost}
    else
        echo
        echoContent yellow "请输入要配置的域名 例: example.com --->"
        if ! readValidDomain "域名:" domain; then
            initTLSNginxConfig 3
            return
        fi
    fi

    # 沿用历史域名时再做一次校验（防止历史值被外部篡改）
    if ! isValidDomain "${domain}"; then
        echoContent red "  域名格式无效或包含不安全字符--->"
        initTLSNginxConfig 3
        return
    fi

    dnsTLSDomain=$(echo "${domain}" | awk -F "." '{$1="";print $0}' | sed 's/^[[:space:]]*//' | sed 's/ /./g')
    if [[ "${selectCoreType}" == "1" ]]; then
        customPortFunction
    fi
    # 修改配置
    handleNginx stop
}

# 删除nginx默认的配置
removeNginxDefaultConf() {
    if [[ -f "${nginxConfigPath}default.conf" ]]; then
        if [[ "$(grep -c "server_name" <"${nginxConfigPath}default.conf")" == "1" ]] && [[ "$(grep -c "server_name  localhost;" <"${nginxConfigPath}default.conf")" == "1" ]]; then
            echoContent green " ---> 删除Nginx默认配置"
            rm -rf "${nginxConfigPath}default.conf" >/dev/null 2>&1
        fi
    fi
}
# xhttpTlsNginxLocation CUSTOM_PATH → 15 在 h2 块里要的两样：server 级的 http2_body_preread_size 与 location（路径与入站同源，/CUSTOM_PATHxhttp）。
# 超时要长过 Xray 默认的 300 秒空闲：nginx 默认 60 秒，代理连接一空闲就被掐。一个包一条 POST，access_log 开着日志会暴涨。
# 两个 1m 是每条流的上传窗口（初始窗口取前者，之后取两者较大的）：不写只有 64 KB，上传约等于 64 KB ÷ 往返时间
xhttpTlsNginxLocation() {
    cat <<EOF
http2_body_preread_size 1m;
	location /${1}xhttp/ {
		access_log off;
		client_max_body_size 0;
		client_body_buffer_size 1m;
		client_body_timeout 5m;
		grpc_read_timeout 315s;
		grpc_send_timeout 5m;
		grpc_set_header X-Forwarded-For \$remote_addr;
		grpc_pass grpc://127.0.0.1:${XHTTP_TLS_LOCAL_PORT};
	}
EOF
}

# 修改nginx重定向配置。全部安装传 all（此时 selectCustomInstallType 是空的）
updateRedirectNginxConf() {
    local redirectDomain=
    redirectDomain=${domain}:${port}

    local xhttpLocation=
    if [[ "$1" == "all" || "${selectCustomInstallType}" == *",15,"* ]]; then
        xhttpLocation=$(xhttpTlsNginxLocation "${customPath}")
    fi

    local nginxH2Conf=
    nginxH2Conf="listen 127.0.0.1:31302 http2 so_keepalive=on proxy_protocol;"
    if nginxAtLeast 1.25.1; then
        nginxH2Conf="listen 127.0.0.1:31302 so_keepalive=on proxy_protocol;http2 on;"
    fi

    cat <<EOF >${nginxConfigPath}alone.conf
    server {
    		listen 127.0.0.1:31300;
    		server_name _;
    		server_tokens off;
    		return 403;
    }
EOF

    # gRPC nginx配置块已移除（协议2和5已废弃）
    cat <<EOF >>${nginxConfigPath}alone.conf
server {
	${nginxH2Conf}

	set_real_ip_from 127.0.0.1;
	real_ip_header proxy_protocol;

	server_name ${domain};
	root ${nginxStaticPath};

	# 安全头部
	server_tokens off;
	add_header X-Content-Type-Options "nosniff" always;
	add_header X-Frame-Options "SAMEORIGIN" always;

	${xhttpLocation}
	include ${nginxConfigPath}subscribe_locations*.inc;
	location / {
		try_files \$uri \$uri/ =404;
	}

	location = /favicon.ico { log_not_found off; access_log off; }
	location = /robots.txt { log_not_found off; access_log off; }
}
EOF

    cat <<EOF >>${nginxConfigPath}alone.conf
server {
	listen 127.0.0.1:31300 proxy_protocol;
	server_name ${domain};

	set_real_ip_from 127.0.0.1;
	real_ip_header proxy_protocol;

	root ${nginxStaticPath};

	# 安全头部
	server_tokens off;

	include ${nginxConfigPath}subscribe_locations*.inc;
	location / {
		try_files \$uri \$uri/ =404;
	}

	location = /favicon.ico { log_not_found off; access_log off; }
	location = /robots.txt { log_not_found off; access_log off; }
}
EOF
    handleNginx stop
    writeHttpRedirectNginxConf
}

# writeHttpRedirectNginxConf → 80 上把域名 301 到 https（跳到哪见 httpRedirectTarget），和普通网站一样。nginx 须已停：80 是否空闲靠它判
# 只给 Xray 的 0 用（443 背后有伪装站）；80 被别的程序占着就不写，免得 nginx 整个起不来
writeHttpRedirectNginxConf() {
    local conf="${nginxConfigPath}http_redirect.conf" listen="listen 80;" target
    rm -f "${conf}"
    if [[ "${port}" == "80" ]]; then
        return 0
    fi
    if portListed 80 "$(listeningPorts tcp)"; then
        echoContent yellow " ---> $(t NGINX_HTTP_REDIRECT_SKIPPED)"
        return 0
    fi
    if [[ -f /proc/net/if_inet6 ]]; then
        listen="${listen} listen [::]:80;"
    fi
    target=$(httpRedirectTarget "${domain}" "${port}")
    # 只对带本域名 Host 的请求跳转：这个块常是 :80 唯一的 server，别的 Host 也落到这里，跳转就把域名交给了按 IP 扫的人。
    # 看 $http_host 不看 $host：请求不带 Host 时 $host 回落成 server_name，照样会跳
    cat <<EOF >"${conf}"
server {
	${listen}
	server_name ${domain};
	server_tokens off;
	if (\$http_host !~* "^${domain//./\\.}(:80)?\$") {
		return 444;
	}
	return 301 ${target}\$request_uri;
}
EOF
    allowPort 80
}
# singbox Nginx config
singBoxNginxConfig() {
    local type=$1
    local port=$2

    local nginxH2Conf=
    nginxH2Conf="listen ${port} http2 so_keepalive=on ssl;"

    local singBoxNginxSSL=
    singBoxNginxSSL="ssl_certificate ${TLS_DIR}/${domain}.crt;ssl_certificate_key ${TLS_DIR}/${domain}.key;"

    if nginxAtLeast 1.25.1; then
        nginxH2Conf="listen ${port} so_keepalive=on ssl;http2 on;"
    fi

    if echo "${selectCustomInstallType}" | grep -q ",11," || [[ "$1" == "all" ]]; then
        cat <<EOF >>${nginxConfigPath}sing_box_VMess_HTTPUpgrade.conf
server {
	${nginxH2Conf}

	server_name ${domain};
	server_tokens off;
	root ${nginxStaticPath};
    ${singBoxNginxSSL}

    ssl_protocols              TLSv1.2 TLSv1.3;
    ssl_ciphers                TLS13_AES_128_GCM_SHA256:TLS13_AES_256_GCM_SHA384:TLS13_CHACHA20_POLY1305_SHA256:ECDHE-ECDSA-AES128-GCM-SHA256:ECDHE-ECDSA-AES256-GCM-SHA384:ECDHE-ECDSA-CHACHA20-POLY1305;
    ssl_prefer_server_ciphers  on;

    resolver                   1.1.1.1 valid=60s;
    resolver_timeout           2s;
    client_max_body_size 100m;

    location /${currentPath} {
    	if (\$http_upgrade != "websocket") {
            return 444;
        }

        proxy_pass                          http://127.0.0.1:31306;
        proxy_http_version                  1.1;
        proxy_set_header Upgrade            \$http_upgrade;
        proxy_set_header Connection         "upgrade";
        proxy_set_header X-Real-IP          \$remote_addr;
        proxy_set_header X-Forwarded-For    \$proxy_add_x_forwarded_for;
        proxy_set_header Host               \$host;
        proxy_redirect                      off;
	}
}
EOF
    fi
}

# 检查ip
checkIP() {
    echoContent skyBlue "\n ---> 检查域名ip中"
    local localIP=$1

    if [[ -z ${localIP} ]] || ! echo "${localIP}" | sed '1{s/[^(]*(//;s/).*//;q}' | grep -q '\.' && ! echo "${localIP}" | sed '1{s/[^(]*(//;s/).*//;q}' | grep -q ':'; then
        echoContent red "\n ---> 未检测到当前域名的ip"
        echoContent skyBlue " ---> 请依次进行下列检查"
        echoContent yellow " --->  1.检查域名是否书写正确"
        echoContent yellow " --->  2.检查域名dns解析是否正确"
        echoContent yellow " --->  3.如解析正确，请等待dns生效，预计三分钟内生效"
        echoContent yellow " --->  4.如报Nginx启动问题，请手动启动nginx查看错误，如自己无法处理请提issues"
        echo
        echoContent skyBlue " ---> 如以上设置都正确，请重新安装纯净系统后再次尝试"

        if [[ -n ${localIP} ]]; then
            echoContent yellow " ---> 检测返回值异常，建议手动卸载nginx后重新执行脚本"
            echoContent red " ---> 异常结果：${localIP}"
        fi
        exit 1
    else
        if echo "${localIP}" | awk -F "[,]" '{print $2}' | grep -q "." || echo "${localIP}" | awk -F "[,]" '{print $2}' | grep -q ":"; then
            echoContent red "\n ---> 检测到多个ip，请确认是否关闭cloudflare的云朵"
            echoContent yellow " ---> 关闭云朵后等待三分钟后重试"
            echoContent yellow " ---> 检测到的ip如下:[${localIP}]"
            exit 1
        fi
        echoContent green " ---> 检查当前域名IP正确"
    fi
}
# 自定义email
customSSLEmail() {
    if echo "$1" | grep -q "validate email"; then
        read -r -p "是否重新输入邮箱地址[y/n]:" sslEmailStatus
        if isYesInput "${sslEmailStatus}"; then
            sed '/ACCOUNT_EMAIL/d' /root/.acme.sh/account.conf >/root/.acme.sh/account.conf_tmp && mv /root/.acme.sh/account.conf_tmp /root/.acme.sh/account.conf
        else
            exit 0
        fi
    fi

    if [[ -d "/root/.acme.sh" && -f "/root/.acme.sh/account.conf" ]]; then
        if ! grep -q "ACCOUNT_EMAIL" <"/root/.acme.sh/account.conf" && ! echo "${sslType}" | grep -q "letsencrypt"; then
            read -r -p "请输入邮箱地址:" sslEmail
            if echo "${sslEmail}" | grep -q "@"; then
                echo "ACCOUNT_EMAIL='${sslEmail}'" >>/root/.acme.sh/account.conf
                echoContent green " ---> 添加完毕"
            else
                echoContent yellow "请重新输入正确的邮箱格式[例: username@example.com]"
                customSSLEmail
            fi
        fi
    fi

}
# DNS API申请证书
switchDNSAPI() {
    read -r -p "是否使用DNS API申请证书[支持NAT]？[y/n]:" dnsAPIStatus
    if isYesInput "${dnsAPIStatus}"; then
        echoContent red "\n=============================================================="
        echoContent yellow "1.cloudflare[默认]"
        echoContent yellow "2.aliyun"
        echoContent red "=============================================================="
        read -r -p "请选择[回车]使用默认:" selectDNSAPIType
        case ${selectDNSAPIType} in
        1)
            dnsAPIType="cloudflare"
            ;;
        2)
            dnsAPIType="aliyun"
            ;;
        *)
            dnsAPIType="cloudflare"
            ;;
        esac
        initDNSAPIConfig "${dnsAPIType}"
    fi
}
# 初始化dns配置
initDNSAPIConfig() {
    if [[ "$1" == "cloudflare" ]]; then
        echoContent yellow "\n 请在 Cloudflare 控制台为 DNS 编辑权限创建 API Token 并填入 CF_Token/CF_Account_ID。\n"
        read -r -p "请输入API Token:" cfAPIToken
        if [[ -z "${cfAPIToken}" ]]; then
            echoContent red " ---> 输入为空，请重新输入"
            initDNSAPIConfig "$1"
        else
            echo
            if ! echo "${dnsTLSDomain}" | grep -q "\." || [[ -z $(echo "${dnsTLSDomain}" | awk -F "[.]" '{print $1}') ]]; then
                echoContent red " ---> 不支持此域名申请通配符证书，建议使用此格式[xx.xx.xx]"
                exit 1
            fi
            read -r -p "是否使用*.${dnsTLSDomain}进行API申请通配符证书？[y/n]:" dnsAPIStatus
        fi
    elif [[ "$1" == "aliyun" ]]; then
        read -r -p "请输入Ali Key:" aliKey
        read -r -p "请输入Ali Secret:" aliSecret
        if [[ -z "${aliKey}" || -z "${aliSecret}" ]]; then
            echoContent red " ---> 输入为空，请重新输入"
            initDNSAPIConfig "$1"
        else
            echo
            if ! echo "${dnsTLSDomain}" | grep -q "\." || [[ -z $(echo "${dnsTLSDomain}" | awk -F "[.]" '{print $1}') ]]; then
                echoContent red " ---> 不支持此域名申请通配符证书，建议使用此格式[xx.xx.xx]"
                exit 1
            fi
            read -r -p "是否使用*.${dnsTLSDomain}进行API申请通配符证书？[y/n]:" dnsAPIStatus
        fi
    fi
}
# 选择ssl安装类型
switchSSLType() {
    if [[ -z "${sslType}" ]]; then
        echoContent red "\n=============================================================="
        echoContent yellow "1.letsencrypt[默认]"
        echoContent yellow "2.zerossl"
        echoContent red "=============================================================="
        read -r -p "请选择[回车]使用默认:" selectSSLType
        case ${selectSSLType} in
        1)
            sslType="letsencrypt"
            ;;
        2)
            sslType="zerossl"
            ;;
        *)
            sslType="letsencrypt"
            ;;
        esac
        echo "${sslType}" >${TLS_DIR}/ssl_type
    fi
}

# 选择acme安装证书方式
selectAcmeInstallSSL() {
    #    local sslIPv6=
    #    local currentIPType=
    if [[ "${ipType}" == "6" ]]; then
        sslIPv6="--listen-v6"
    fi


    acmeInstallSSL

    readAcmeTLS
}

# 安装SSL证书
acmeInstallSSL() {
    local acmeDomainArgs
    acmeDomainArgs=$(acmeIssueDomainArgs "${tlsDomain}" "${dnsTLSDomain}" "${dnsAPIStatus}")

    if [[ "${dnsAPIType}" == "cloudflare" ]]; then
        echoContent green " ---> DNS API 生成证书中"
        # 使用临时环境文件避免在进程列表中暴露API Token
        local acmeEnvFile
        acmeEnvFile=$(mktemp)
        chmod 600 "${acmeEnvFile}"
        cat > "${acmeEnvFile}" << ACME_ENV_EOF
export CF_Token="${cfAPIToken}"
ACME_ENV_EOF
        # shellcheck source=/dev/null
        bash -c "source '${acmeEnvFile}' && '$HOME/.acme.sh/acme.sh' --issue ${acmeDomainArgs} --dns dns_cf -k ec-256 --server '${sslType}' ${sslIPv6}" 2>&1 | tee -a ${TLS_DIR}/acme.log >/dev/null
        rm -f "${acmeEnvFile}"
    elif [[ "${dnsAPIType}" == "aliyun" ]]; then
        echoContent green " --->  DNS API 生成证书中"
        # 使用临时环境文件避免在进程列表中暴露API Key/Secret
        local acmeEnvFile
        acmeEnvFile=$(mktemp)
        chmod 600 "${acmeEnvFile}"
        cat > "${acmeEnvFile}" << ACME_ENV_EOF
export Ali_Key="${aliKey}"
export Ali_Secret="${aliSecret}"
ACME_ENV_EOF
        # shellcheck source=/dev/null
        bash -c "source '${acmeEnvFile}' && '$HOME/.acme.sh/acme.sh' --issue ${acmeDomainArgs} --dns dns_ali -k ec-256 --server '${sslType}' ${sslIPv6}" 2>&1 | tee -a ${TLS_DIR}/acme.log >/dev/null
        rm -f "${acmeEnvFile}"
    else
        echoContent green " ---> 生成证书中"
        "$HOME/.acme.sh/acme.sh" --issue -d "${tlsDomain}" --standalone -k ec-256 --server "${sslType}" ${sslIPv6} 2>&1 | tee -a ${TLS_DIR}/acme.log >/dev/null
    fi
}
# 自定义端口
customPortFunction() {
    local historyCustomPortStatus= reuseLastPort= name
    name=$(getProtocolDisplayName 0)
    if [[ -n "${customPort}" || -n "${currentPort}" ]]; then
        echo
        if [[ -z "${lastInstallationConfig}" ]]; then
            read -r -p "$(t PORT_REUSE_PROMPT "${name}" "${currentPort}")" historyCustomPortStatus
            if isYesInput "${historyCustomPortStatus}"; then
                port=${currentPort}
                reuseLastPort=true
                echoContent yellow "\n ---> ${name} 端口: ${port}"
            fi
        elif [[ -n "${lastInstallationConfig}" ]]; then
            port=${currentPort}
            reuseLastPort=true
        fi
    fi
    # 没明确沿用就重新问：回车之类的回答若两头都不进，port 为空，写出的入站配置不是合法 JSON
    if [[ -z "${currentPort}" || -z "${reuseLastPort}" ]]; then
        echo

        # 0 优先：KEEP 只列 0 自己（又被跳过），别的协议的旧端口都不算占用——它们都在 0 之后重配，撞上的会被改走。
        # 这样带域名的 Xray 不论先装过什么，0 都拿 443，和全新安装的布局一致
        port=$(pickInboundPort 0 "" "${XRAY_CONF_DIR}" ",0," "")
        if [[ "${port}" == "${xrayVLESSRealityPort}" ]]; then
            handleXray stop
        fi

        allowPort "${port}"
        echoContent yellow "\n ---> ${name} 端口: ${port}"
        checkDNSIP "${domain}"
        removeNginxDefaultConf
        checkPortOpen "${port}" "${domain}"
    fi
}

# listeningPorts tcp|udp → 本机此刻占着的端口，每行一个（TCP 只算 LISTEN，UDP 绑上就算）
# 读 /proc/net：UDP 套接字没有 LISTEN 状态，按 lsof 的 LISTEN 过滤查不出来
listeningPorts() {
    local state= hex file files=()
    [[ "$1" == "tcp" ]] && state=0A
    # 只读存在的表：内核关了 IPv6 就没有 tcp6 / udp6，awk 缺文件以非零退出，pipefail 下调用方接的管道跟着算失败、占着的端口判成空闲
    for file in "/proc/net/$1" "/proc/net/${1}6"; do
        [[ -r "${file}" ]] && files+=("${file}")
    done
    ((${#files[@]})) || return 0
    awk -v s="${state}" 'FNR > 1 && (s == "" || $4 == s) { split($2, a, ":"); print a[2] }' \
        "${files[@]}" | sort -u | while read -r hex; do
        printf '%d\n' "$((16#${hex}))"
    done
}

# portAvailable PORT tcp|udp|both [OWN] → 0=能用：该网络上没有程序在听 PORT，或 PORT 在 OWN（空白分隔，这个入口自己正占着的）里；
# 不能用时提示走 stderr。手输端口都要过这一步：内核的配置检查不 bind，被占的端口照样过检查，启动时整个内核起不来
portAvailable() {
    local port=$1 network=$2 net
    portListed "${port}" "${3:-}" && return 0
    for net in tcp udp; do
        [[ "${network}" == "both" || "${network}" == "${net}" ]] || continue
        if portListed "${port}" "$(listeningPorts "${net}")"; then
            echoContent yellow " ---> $(t PORT_TAKEN "${port}")" >&2
            return 1
        fi
    done
    return 0
}

# randomFreePort MIN MAX → MIN–MAX 里从随机一点往后数、TCP 与 UDP 上都没有程序在听的第一个端口；整段都被占返回 1。
# 带 portAvailable 的重问循环拿它当回车默认：默认值必过检查，stdin 关掉时循环才不会空转
randomFreePort() {
    local min=$1 max=$2 taken port i
    taken=$(listeningPorts tcp; listeningPorts udp)
    port=$(randomNum "${min}" "${max}")
    for ((i = min; i <= max; i++)); do
        if ! portListed "${port}" "${taken}"; then
            printf '%s\n' "${port}"
            return 0
        fi
        port=$((port < max ? port + 1 : min))
    done
    return 1
}

# configuredPorts DIR tcp|udp [KEEP] [SKIP] → DIR 下入站配置在该网络上的对外端口，每行一个
# KEEP 非空时只算其中的协议，SKIP 里的不算（都是 ",0,7," 形式）；只听 127.0.0.1 的回落入站不算
configuredPorts() {
    local dir=$1 network=$2 keep=${3:-} skip=${4:-} file id listenNetwork
    while IFS= read -r file; do
        id=$(parseProtocolIdFromFileName "${file}") || continue
        [[ -n "${keep}" && "${keep}" != *",${id},"* ]] && continue
        [[ "${skip}" == *",${id},"* ]] && continue
        listenNetwork=$(getProtocolListenNetwork "${id}") || continue
        [[ "${listenNetwork}" == "both" || "${listenNetwork}" == "${network}" ]] || continue
        if [[ "${id}" == "11" ]]; then
            # sing-box 的 11 入站只听回环，对外那一端是 nginx
            grep 'listen' <"${nginxConfigPath}sing_box_VMess_HTTPUpgrade.conf" 2>/dev/null | awk '{print $2}'
        else
            jq -r '.inbounds[]? | select((.listen // "") | startswith("127.") | not) | (.port // .listen_port // empty)' "${file}" 2>/dev/null
        fi
    done < <(find "${dir}" -maxdepth 1 -name '*_inbounds.json' -type f 2>/dev/null)
}

# corePortEntries [tcp|udp] → 每个片段只读第一个 JSON 值，端口读不出时保留路径以便删除。
corePortEntries() {
    local file stem net port
    for file in "${XRAY_CONF_DIR}"/02_dokodemodoor_inbounds_*.json; do
        [[ -f "${file}" ]] || continue
        stem=${file##*/02_dokodemodoor_inbounds_}
        net=tcp
        [[ "${stem}" == hysteria_* ]] && net=udp
        [[ $# == 0 || "$1" == "${net}" ]] || continue
        stem=${stem%.json}
        port=$(jq -nc 'input | .inbounds[0].port | numbers, strings' "${file}" 2>/dev/null) || port=
        jq -cn --argjson port "${port:-null}" --arg file "${file}" --arg stem "${stem%_default}" --arg net "${net}" \
            '{file: $file, port: $port, pair: ($stem | ltrimstr("hysteria_")), udp: ($net == "udp")}' || return 1
    done
}

# corePortExtras tcp|udp → 该网络上的数字端口，逐片段输出。没有片段时不调 jq：全新机器上装 jq 之前就会被问到（记放行的起点）
corePortExtras() {
    local entries
    entries=$(corePortEntries "$1") || return 1
    [[ -z "${entries}" ]] || jq -r '.port | numbers' <<<"${entries}"
}

# corePortList → 菜单里的 {port, files} 数组，同端口配套的 TCP、UDP 片段合在一行。
corePortList() {
    corePortEntries | jq -sc 'map(.port |= (. // "?" | tostring))
        | group_by([.port, (if .port == "?" then .file else .pair end)])
        | map((if length == 2 and .[0].udp != .[1].udp then . else .[] | [.] end)
              | {port: .[0].port, files: map(.file)})
        | sort_by((.port | tonumber? // 65536), .files[0])'
}

corePortDefault() {
    local file
    for file in "${XRAY_CONF_DIR}"/02_dokodemodoor_inbounds_*_default.json; do
        if [[ -f "${file}" ]] && jq -er '.inbounds[0].port | numbers' "${file}" 2>/dev/null; then
            return 0
        fi
    done
    return 0
}

# corePortWrite FILE PORT TARGET tcp|udp TAG → 写一份附加端口的片段：dokodemo-door 听 PORT，转给本机的 TARGET
corePortWrite() {
    local content
    content=$(jq -n --argjson port "$2" --argjson target "$3" --arg network "$4" --arg tag "$5" '{inbounds: [{listen: "0.0.0.0", port: $port,
        protocol: "dokodemo-door", settings: {address: "127.0.0.1", port: $target, network: $network, followRedirect: false}, tag: $tag}]}') || return 1
    jsonWriteFile "$1" "${content}" false
}

# portsTakenFor ID DIR KEEP SKIP [EXTRA...] → 给 ID 选端口时已被占的端口，每行一个。DIR 是 ID 所在内核的配置目录，
# KEEP / SKIP 同 configuredPorts（ID 自己总被跳过），EXTRA 是本次已选定、还没写进文件的端口
portsTakenFor() {
    local id=$1 dir=$2 keep=$3 skip="$4,$1," network ours port net
    shift 4
    network=$(getProtocolListenNetwork "${id}") || network=tcp
    for net in tcp udp; do
        [[ "${network}" == "both" || "${network}" == "${net}" ]] || continue
        configuredPorts "${dir}" "${net}" "${keep}" "${skip}"
        # 订阅端口是 nginx 在听，安装流程里 nginx 停着，/proc 看不到它
        [[ "${net}" == "tcp" ]] && subscribeConfPort
        # 附加端口的文件重装不删，Xray 停着时同样看不到；换到 sing-box 时它们随 Xray 一起删，不算
        [[ "${dir}" == "${XRAY_CONF_DIR}" ]] && corePortExtras "${net}"
        # 自己的内核可能还在跑旧配置，它占的端口由上一行按配置判；活着的监听只算本脚本配置里没有的
        ours=$(configuredPorts "${XRAY_CONF_DIR}" "${net}"; configuredPorts "${SINGBOX_FRAGMENT_DIR}" "${net}")
        while IFS= read -r port; do
            portListed "${port}" "${ours}" || printf '%s\n' "${port}"
        done < <(listeningPorts "${net}")
    done
    if (($#)); then printf '%s\n' "$@"; fi
}

# proxyPortsInUse → 本脚本配置里在用的对外端口，一行一个 PORT/tcp 或 PORT/udp：两个内核的协议入站、「添加新端口」的附加端口，加上独立端口的订阅
proxyPortsInUse() {
    local net port
    for net in tcp udp; do
        while IFS= read -r port; do
            [[ -n "${port}" ]] && printf '%s/%s\n' "${port}" "${net}"
        done < <(configuredPorts "${XRAY_CONF_DIR}" "${net}"; configuredPorts "${SINGBOX_FRAGMENT_DIR}" "${net}"; corePortExtras "${net}")
    done
    port=$(subscribeConfPort)
    [[ -n "${port}" ]] && printf '%s/tcp\n' "${port}"
    return 0
}

# releaseDroppedPorts BEFORE → BEFORE（早先一次 proxyPortsInUse 的输出）里配置已经不用、本机也没有程序在听的端口，收回它的放行：
# 带标记的（removeOwnFirewallRules）和 ufw / firewalld 上 allowPort 不限来源加的那一条（revokePort）。
# 还有程序在听的不动（可能是用户自己的服务）；ufw 上用户手加过一模一样的那条也会被删
releaseDroppedPorts() {
    local now entry hit
    now=$(proxyPortsInUse)
    while IFS= read -r entry; do
        [[ -n "${entry}" ]] || continue
        grep -qxF "${entry}" <<<"${now}" && continue
        [[ "${entry}" == "80/tcp" ]] && standaloneRenewalNeedsHttp && continue
        portListed "${entry%/*}" "$(listeningPorts "${entry#*/}")" && continue
        hit=
        removeOwnFirewallRules "${entry}" && hit=1
        revokePort "${entry%/*}" "${entry#*/}" && hit=1
        [[ -n "${hit}" ]] && echoContent green " ---> $(t PORT_RULE_RELEASED "${entry}")"
    done < <(sort -u <<<"$1")
    return 0
}

# settlePortRules → 改完协议、端口或订阅之后调：比本次运行开始时（portsAtStart）收回不再用的端口，再把现在记成新的起点，
# 菜单里连着做几件事时各比各的。portsAtStart 没记过（定时任务、测试）就什么都不收
settlePortRules() {
    releaseDroppedPorts "${portsAtStart:-}"
    portsAtStart=$(proxyPortsInUse)
}

# pickInboundPort ID OLD_PORT DIR KEEP SKIP [EXTRA...] → 选定的端口打到 stdout，提示走 stderr；其余参数同 portsTakenFor
# 跑在 $(…) / <(…) 里，所以不 exit：OLD_PORT 已被别的协议或程序占着就不再沿用，手输撞上已占端口就重问
pickInboundPort() {
    local id=$1 oldPort=$2 taken port= reuse= defaultPort= network name
    shift 2
    name=$(getProtocolDisplayName "${id}")
    taken=$(portsTakenFor "${id}" "$@")
    if [[ -n "${oldPort}" ]]; then
        if portListed "${oldPort}" "${taken}"; then
            echoContent yellow " ---> $(t PORT_REUSE_TAKEN "${name}" "${oldPort}")" >&2
        elif [[ -n "${lastInstallationConfig}" ]]; then
            port=${oldPort}
        else
            read -r -p "$(t PORT_REUSE_PROMPT "${name}" "${oldPort}")" reuse
            if isYesInput "${reuse}"; then
                port=${oldPort}
            fi
        fi
    fi
    if [[ -z "${port}" ]] && protocolUsesPortPool "${id}"; then
        network=$(getProtocolListenNetwork "${id}")
        # shellcheck disable=SC2086 # 池是空格分隔的端口表，按词展开
        if ! defaultPort=$(firstFreePort "${taken}" ${TLS_PORT_POOL}); then
            echoContent yellow " ---> $(t PORT_POOL_FULL "${TLS_PORT_POOL}")" >&2
        elif [[ "${defaultPort}" != "${TLS_PORT_POOL%% *}" ]]; then
            echoContent yellow " ---> $(t PORT_POOL_SHIFTED "${TLS_PORT_POOL%% *}/${network/both/tcp+udp}" "${defaultPort}")" >&2
        fi
    fi
    while [[ -z "${port}" ]]; do
        if [[ -n "${defaultPort}" ]]; then
            readValidPort "$(t PORT_PROMPT_DEFAULT "${name}" "${defaultPort}")" port "${defaultPort}" >&2 || continue
        else
            readValidPort "$(t PORT_PROMPT_RANDOM "${name}")" port RANDOM 10000 30000 >&2 || continue
        fi
        if portListed "${port}" "${taken}"; then
            echoContent yellow " ---> $(t PORT_TAKEN "${port}")" >&2
            port=
        fi
    done
    printf '%s\n' "${port}"
}

# 安装TLS
installTLS() {
    echoContent skyBlue "\n进度  $1/${totalProgress} : 申请TLS证书\n"
    readAcmeTLS
    local tlsDomain=${domain}

    # 安装tls
    if [[ -f "${TLS_DIR}/${tlsDomain}.crt" && -f "${TLS_DIR}/${tlsDomain}.key" && -n $(cat "${TLS_DIR}/${tlsDomain}.crt") ]] || [[ -d "$HOME/.acme.sh/${tlsDomain}_ecc" && -f "$HOME/.acme.sh/${tlsDomain}_ecc/${tlsDomain}.key" && -f "$HOME/.acme.sh/${tlsDomain}_ecc/${tlsDomain}.cer" ]] || [[ "${installedDNSAPIStatus}" == "true" ]]; then
        echoContent green " ---> 检测到证书"
        renewalTLS

        if [[ -z $(find ${TLS_DIR}/ -name "${tlsDomain}.crt") ]] || [[ -z $(find ${TLS_DIR}/ -name "${tlsDomain}.key") ]] || [[ -z $(cat "${TLS_DIR}/${tlsDomain}.crt") ]]; then
            if [[ "${installedDNSAPIStatus}" == "true" ]]; then
                # 验证通配符证书确实存在于 acme.sh 中（目录名以字面 *. 开头）
                local wildcardCertDir wildcardCertFile
                wildcardCertDir=$(find "$HOME/.acme.sh" -maxdepth 1 -type d -name '\*.'"${dnsTLSDomain}_ecc" 2>/dev/null | head -1)
                if [[ -n "${wildcardCertDir}" ]]; then
                    wildcardCertFile=$(find "${wildcardCertDir}" -maxdepth 1 -type f -name '\*.'"${dnsTLSDomain}.cer" 2>/dev/null | head -1)
                fi
                if [[ -n "${wildcardCertFile}" ]]; then
                    local wildcardDomain
                    wildcardDomain=$(basename "${wildcardCertDir}" | sed 's/_ecc$//')
                    "$HOME/.acme.sh/acme.sh" --installcert -d "${wildcardDomain}" --fullchainpath "${TLS_DIR}/${tlsDomain}.crt" --keypath "${TLS_DIR}/${tlsDomain}.key" --ecc >/dev/null
                else
                    echoContent red " ---> 未找到有效的通配符证书，将尝试申请新证书"
                    installedDNSAPIStatus=""
                    rm -rf ${TLS_DIR:?}/*
                    installTLS "$1"
                    return
                fi
            else
                "$HOME/.acme.sh/acme.sh" --installcert -d "${tlsDomain}" --fullchainpath "${TLS_DIR}/${tlsDomain}.crt" --keypath "${TLS_DIR}/${tlsDomain}.key" --ecc >/dev/null
            fi

        else
            if [[ -d "$HOME/.acme.sh/${tlsDomain}_ecc" && -f "$HOME/.acme.sh/${tlsDomain}_ecc/${tlsDomain}.key" && -f "$HOME/.acme.sh/${tlsDomain}_ecc/${tlsDomain}.cer" ]] || [[ "${installedDNSAPIStatus}" == "true" ]]; then
                if [[ -z "${lastInstallationConfig}" ]]; then
                    echoContent yellow " ---> 如未过期或者自定义证书请选择[n]\n"
                    read -r -p "是否重新安装？[y/n]:" reInstallStatus
                    if isYesInput "${reInstallStatus}"; then
                        rm -rf ${TLS_DIR:?}/*
                        installTLS "$1"
                    fi
                fi
            fi
        fi

        # 已有的证书（自定义的、上次留下的）也要对得上私钥：不查的话写完配置内核才起不来，那时服务已停、旧配置也没了
        if ! verifyCertKeyMatch "${TLS_DIR}/${tlsDomain}.crt" "${TLS_DIR}/${tlsDomain}.key"; then
            echoContent red " ---> 证书验证失败，请检查证书文件"
            exit 1
        fi

    elif [[ -d "$HOME/.acme.sh" ]] && [[ ! -f "$HOME/.acme.sh/${tlsDomain}_ecc/${tlsDomain}.cer" || ! -f "$HOME/.acme.sh/${tlsDomain}_ecc/${tlsDomain}.key" ]]; then
        switchDNSAPI
        if [[ -z "${dnsAPIType}" ]]; then
            echoContent yellow "\n ---> 不采用API申请证书"
            echoContent green " ---> 安装TLS证书，需要依赖80端口"
            allowPort 80
        fi

        switchSSLType
        customSSLEmail
        selectAcmeInstallSSL

        if [[ "${installedDNSAPIStatus}" == "true" ]]; then
            # 从实际目录名获取正确的证书域名
            local wildcardCertDir
            wildcardCertDir=$(find "$HOME/.acme.sh" -maxdepth 1 -type d -name '\*.'"${dnsTLSDomain}_ecc" 2>/dev/null | head -1)
            if [[ -n "${wildcardCertDir}" ]]; then
                local wildcardDomain
                wildcardDomain=$(basename "${wildcardCertDir}" | sed 's/_ecc$//')
                "$HOME/.acme.sh/acme.sh" --installcert -d "${wildcardDomain}" --fullchainpath "${TLS_DIR}/${tlsDomain}.crt" --keypath "${TLS_DIR}/${tlsDomain}.key" --ecc >/dev/null
            else
                echoContent red " ---> 通配符证书目录不存在"
            fi
        else
            "$HOME/.acme.sh/acme.sh" --installcert -d "${tlsDomain}" --fullchainpath "${TLS_DIR}/${tlsDomain}.crt" --keypath "${TLS_DIR}/${tlsDomain}.key" --ecc >/dev/null
        fi

        if [[ ! -f "${TLS_DIR}/${tlsDomain}.crt" || ! -f "${TLS_DIR}/${tlsDomain}.key" ]] || [[ -z $(cat "${TLS_DIR}/${tlsDomain}.key") || -z $(cat "${TLS_DIR}/${tlsDomain}.crt") ]]; then
            tail -n 10 ${TLS_DIR}/acme.log
            if [[ ${installTLSCount} == "1" ]]; then
                echoContent red " ---> TLS安装失败，请检查acme日志"
                echoContent yellow "     日志文件: ${TLS_DIR}/acme.log"
                if [[ -z "${dnsAPIType}" ]]; then
                    echoContent yellow "     $(t TLS_FAIL_CHECK_PORT80)"
                fi
                exit 1
            fi

            installTLSCount=1
            echo

            if tail -n 10 ${TLS_DIR}/acme.log | grep "Could not validate email address as valid" >/dev/null; then
                echoContent red " ---> 邮箱无法通过SSL厂商验证，请重新输入"
                echo
                customSSLEmail "validate email"
                installTLS "$1"
            else
                installTLS "$1"
            fi
        fi

        # 验证证书与私钥匹配
        echoContent green " ---> 验证证书与私钥..."
        if ! verifyCertKeyMatch "${TLS_DIR}/${tlsDomain}.crt" "${TLS_DIR}/${tlsDomain}.key"; then
            echoContent red " ---> 证书验证失败，请检查证书文件"
            exit 1
        fi

        # 验证证书有效期
        verifyCertExpiry "${TLS_DIR}/${tlsDomain}.crt"

        echoContent green " ---> TLS生成成功"
    else
        echoContent yellow " ---> 未安装acme.sh"
        exit 1
    fi
}

# 初始化随机字符串 - 使用更安全的随机源
initRandomPath() {
    local chars="abcdefghijklmnopqrtuxyz"
    local initCustomPath=
    local charLen=${#chars}
    # 8 位 ≈ 2^36（23^8）；4 位只有 28 万组合，对 nginx 枚举几分钟即穷尽
    for i in {1..8}; do
        local idx
        idx=$(randomNum 0 $((charLen - 1)))
        initCustomPath+="${chars:idx:1}"
    done
    customPath=${initCustomPath}
}

# randomPathFunction [STEP [PREVIOUS_PATH]] → 问路径，结果写进 customPath 与 currentPath。PREVIOUS_PATH 是这个协议上次的路径；
# 没给时拿本次安装里上一个协议刚定下的 currentPath 当「上次的」，所以一次装几个协议默认共用一条
randomPathFunction() {
    local previousPath=${2:-${currentPath}}
    if [[ -n $1 ]]; then
        echoContent skyBlue "\n进度  $1/${totalProgress} : 生成随机路径"
    else
        echoContent skyBlue "生成随机路径"
    fi

    if [[ -n "${previousPath}" ]]; then
        if [[ -n "${lastInstallationConfig}" ]]; then
            historyPathStatus="y"
        else
            echo
            read -r -p "读取到上次安装记录，是否使用上次安装时的path路径 ？[y/n]:" historyPathStatus
            echo
        fi
    fi

    if isYesInput "${historyPathStatus}"; then
        customPath=${previousPath}
        echoContent green " ---> 使用成功\n"
    else
        echoContent yellow "请输入自定义路径[例: alone]，不需要斜杠，[回车]随机路径"
        read -r -p '路径:' customPath
        if [[ -z "${customPath}" ]]; then
            initRandomPath
        else
            # URL path 片段白名单：字母数字与 . _ -，长度 4-32（点号放行是为了 api.v1 这种写法；
            # 下限 4 挡住 /a 这类可枚举短路径）。引号/斜杠/空白/jq-shell 元字符一律禁——
            # 它会同时嵌入 JSON、Nginx location 与 fallback path。
            if ! [[ "${customPath}" =~ ^[A-Za-z0-9._-]{4,32}$ ]]; then
                echoContent red " ---> 路径格式非法，仅允许字母数字及 . _ -，长度 4-32"
                # 重问不退出：sing-box 的安装走到这里时服务已停，退出会把整机留在断线状态
                randomPathFunction "$@"
                return
            fi
            if [[ "${customPath: -2}" == "ws" ]]; then
                echo
                echoContent red " ---> 自定义path结尾不可用ws结尾，否则无法区分分流路径"
                randomPathFunction "$@"
            fi
        fi
    fi
    currentPath=${customPath}
    echoContent yellow "\n path:${currentPath}"
    echoContent skyBlue "\n----------------------------"
}
# randomNum / randomPort 由 lib/utils.sh 提供（实现完全一致）。

# nginxStaticHasForeignContent → 0=伪装站目录里有不是本脚本、也不是 nginx 软件包放的东西（用户自己的站）。
# nginx 包自带的欢迎页、错误页与图标不算，否则新装的机器每次都要问
nginxStaticHasForeignContent() {
    local f
    [[ -d "${nginxStaticPath}" ]] || return 1
    for f in "${nginxStaticPath%/}"/* "${nginxStaticPath%/}"/.[!.]*; do
        [[ -e "${f}" ]] || continue
        case "${f##*/}" in
            50x.html | 404.html | nginx-logo.png | poweredby.png | system_noindex_logo.png | icons) continue ;;
            index.html) grep -qi 'nginx' "${f}" 2>/dev/null && continue ;;
        esac
        return 0
    done
    return 1
}

# blogSiteTemplate → 现在的伪装站目录是本脚本铺的就打印模板名、返回 0。标记记在安装根（目录、模板各一行）：
# 以前是站点目录里的 check 文件，对外取得到，一个请求就认出是这个脚本，见到就挪走
blogSiteTemplate() {
    if [[ -f "${nginxStaticPath}/check" ]]; then
        blogSiteMark "$(head -n 1 "${nginxStaticPath}/check")" && rm -f "${nginxStaticPath}/check"
    fi
    [[ -f "${BLOG_SITE_MARK_FILE}" && "$(sed -n 1p "${BLOG_SITE_MARK_FILE}")" == "${nginxStaticPath}" ]] || return 1
    sed -n 2p "${BLOG_SITE_MARK_FILE}"
}

# blogSiteMark TEMPLATE [personalized] → 记下现在的伪装站目录铺的是哪个模板；第三行是 personalized 时表示已改成这台机器独有的样子
blogSiteMark() {
    printf '%s\n%s\n%s\n' "${nginxStaticPath}" "$1" "${2:-}" >"${BLOG_SITE_MARK_FILE}"
}

# blogPick WORDS → 从空格分隔的词表里随机取一个
blogPick() {
    local -a words=()
    read -r -a words <<<"$1"
    echo "${words[$(randomNum 0 $((${#words[@]} - 1)))]}"
}

# blogTintCss FILE DR DG DB → CSS 变量里的十六进制颜色各通道整体偏移，接近纯白纯黑的不动。
# 配色是每台都不一样的实质差别：只加注释的话，去掉注释再比哈希还是对得上
blogTintCss() {
    local file=$1 line out= r g b
    while IFS= read -r line || [[ -n "${line}" ]]; do
        if [[ "${line}" =~ ^([[:space:]]*--[a-zA-Z0-9-]+:[[:space:]]*#)([0-9a-fA-F]{2})([0-9a-fA-F]{2})([0-9a-fA-F]{2})(\;.*)$ ]]; then
            r=$((16#${BASH_REMATCH[2]})) g=$((16#${BASH_REMATCH[3]})) b=$((16#${BASH_REMATCH[4]}))
            if ((r + g + b > 48 && r + g + b < 717)); then
                r=$((r + $2)) g=$((g + $3)) b=$((b + $4))
                ((r < 0)) && r=0
                ((g < 0)) && g=0
                ((b < 0)) && b=0
                ((r > 255)) && r=255
                ((g > 255)) && g=255
                ((b > 255)) && b=255
                line=$(printf '%s%02x%02x%02x%s' "${BASH_REMATCH[1]}" "${r}" "${g}" "${b}" "${BASH_REMATCH[5]}")
            fi
        fi
        out+="${line}"$'\n'
    done <"${file}"
    printf '%s' "${out}" >"${file}"
}

# blogSitePersonalize DIR → 把 DIR 里的模板改成这台机器独有的样子：站名、css / js 的文件名、pages 目录名、图标、robots.txt、配色。
# 同一份模板原样铺在每台机器上，按页面哈希、图标哈希或固定路径一扫就能把这些机器全认出来。DIR 应当是还没上线的临时副本；
# 返回 1 = 不是认得的模板结构，什么都没动
blogSitePersonalize() {
    local dir=${1%/} oldBrand oldSpaced brandHead brandTail brand cssName jsName pagesDir iconName f line disallow
    local -a files=() html=() pool=()
    [[ -f "${dir}/index.html" && -f "${dir}/css/style.css" && -f "${dir}/js/main.js" ]] || return 1
    mapfile -t files < <(find "${dir}" -type f \( -name '*.html' -o -name '*.css' -o -name '*.js' \))
    mapfile -t html < <(find "${dir}" -type f -name '*.html')

    brandHead=$(blogPick "${BLOG_BRAND_HEADS}")
    brandTail=$(blogPick "${BLOG_BRAND_TAILS}")
    brand="${brandHead}${brandTail}"
    oldBrand=$(sed -n 's/.*<title>\([A-Za-z][A-Za-z0-9]*\).*/\1/p' "${dir}/index.html" | head -n 1)
    if [[ -n "${oldBrand}" ]]; then
        oldSpaced=$(sed 's/\([a-z]\)\([A-Z]\)/\1 \2/g' <<<"${oldBrand}")
        [[ "${oldSpaced}" == "${oldBrand}" ]] || sed -i "s/${oldSpaced}/${brandHead} ${brandTail}/g" "${files[@]}"
        sed -i -e "s/${oldBrand}/${brand}/g" -e "s/${oldBrand,,}/${brand,,}/g" -e "s/${oldBrand^^}/${brand^^}/g" "${files[@]}"
    fi

    cssName="$(blogPick "${BLOG_ASSET_NAMES}").$(od -An -N4 -tx1 /dev/urandom | tr -d ' \n').css"
    jsName="$(blogPick "${BLOG_ASSET_NAMES}").$(od -An -N4 -tx1 /dev/urandom | tr -d ' \n').js"
    pagesDir=$(blogPick "${BLOG_PAGE_DIRS}")
    iconName="$(blogPick "favicon icon logo mark").svg"
    sed -i -e "s#css/style\\.css#css/${cssName}#g" -e "s#js/main\\.js#js/${jsName}#g" -e "s#favicon\\.ico#${iconName}#g" \
        -e '/apple-touch-icon/d' "${html[@]}"
    [[ -d "${dir}/pages" ]] && sed -i "s#pages/#${pagesDir}/#g" "${files[@]}"

    blogTintCss "${dir}/css/style.css" "$(($(randomNum 0 24) - 12))" "$(($(randomNum 0 24) - 12))" "$(($(randomNum 0 24) - 12))"
    for f in "${dir}/css/style.css" "${dir}/js/main.js"; do
        sed -i "1i /*! ${brand} v$(randomNum 1 5).$(randomNum 0 14).$(randomNum 0 40) */" "${f}"
    done

    printf '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64"><rect width="64" height="64" rx="%s" fill="#%02x%02x%02x"/><text x="32" y="45" font-family="Arial,Helvetica,sans-serif" font-size="38" font-weight="700" text-anchor="middle" fill="#fff">%s</text></svg>\n' \
        "$(randomNum 6 24)" "$(randomNum 20 150)" "$(randomNum 40 170)" "$(randomNum 90 230)" "${brand:0:1}" >"${dir}/${iconName}"
    # 上一版模板带的 sitemap.xml 里是原来的站名与 pages/ 路径，上面不改它；新的 robots.txt 也不指向它，删掉
    rm -f "${dir}/favicon.ico" "${dir}/apple-touch-icon.png" "${dir}/sitemap.xml"

    read -r -a pool <<<"/api/ /admin/ /private/ /account/ /search /tmp/ /cgi-bin/ /internal/ /checkout/ /login /assets/cache/ /user/"
    disallow=$(printf '%s\n' "${pool[@]}" | awk -v seed="$(randomNum 1 99999)" 'BEGIN { srand(seed) } { print rand() "\t" $0 }' | sort | cut -f2 | head -n "$(randomNum 1 4)")
    {
        echo "User-agent: *"
        while IFS= read -r line; do echo "Disallow: ${line}"; done <<<"${disallow}"
    } >"${dir}/robots.txt"

    mv "${dir}/css/style.css" "${dir}/css/${cssName}"
    mv "${dir}/js/main.js" "${dir}/js/${jsName}"
    [[ -d "${dir}/pages" && "${pagesDir}" != "pages" ]] && mv "${dir}/pages" "${dir}/${pagesDir}"
    return 0
}

# blogSiteLay TEMPLATE [LANG] → 下载模板仓库，把 TEMPLATE 个性化之后铺进伪装站目录并记下标记。LANG 是 en（默认）或 zh：
# 英文版在仓库的 en/ 下，仓库里没有就用中文那份。下载、解压、目录都对才动现有的站点；返回 1 = 没铺成，现有内容不变
blogSiteLay() {
    local template=$1 lang=${2:-en} tempDir src name personalized= wgetExit=0
    [[ -n "${nginxStaticPath}" ]] || return 1
    if ! tempDir=$(mktemp -d /tmp/website-examples.XXXXXX); then
        echoContent red " ---> $(t BLOG_DOWNLOAD_FAILED)"
        return 1
    fi
    if [[ "${release}" == "alpine" ]]; then
        wget -q -O "${tempDir}/repo.zip" "${BLOG_REPO_URL}" || wgetExit=$?
    else
        wget -q ${wgetShowProgressStatus} -O "${tempDir}/repo.zip" "${BLOG_REPO_URL}" || wgetExit=$?
    fi
    # wget -O 总会建出文件，下载失败时是空的或一页报错的 HTML：看退出码与大小，再看解不解得开
    if [[ ${wgetExit} -ne 0 || ! -s "${tempDir}/repo.zip" ]] || ! unzip -q -o "${tempDir}/repo.zip" -d "${tempDir}"; then
        rm -rf "${tempDir}"
        echoContent red " ---> $(t BLOG_DOWNLOAD_FAILED)"
        return 1
    fi
    name="${template}"
    [[ "${lang}" == "en" && -d "${tempDir}/website-examples-main/en/${template}" ]] && name="en/${template}"
    src="${tempDir}/website-examples-main/${name}"
    if [[ ! -d "${src}" ]]; then
        rm -rf "${tempDir}"
        echoContent red " ---> $(t BLOG_TEMPLATE_MISSING "${name}")"
        return 1
    fi
    blogSitePersonalize "${src}" && personalized=personalized
    rm -rf "${nginxStaticPath}"*
    mkdir -p "${nginxStaticPath}"
    if ! cp -rf "${src}/"* "${nginxStaticPath}"; then
        rm -rf "${tempDir}"
        return 1
    fi
    blogSiteMark "${name}" "${personalized}"
    rm -rf "${tempDir}"
    return 0
}

# ensureBlogSitePersonalized → 旧版原样铺下的伪装站就地个性化一次（理由见 blogSitePersonalize）。只动标记是本脚本铺的、
# 还没改过、首页和模板一字不差的：机主改过首页的不碰。先在临时副本上改，改成了再换进去
ensureBlogSitePersonalized() {
    local template sum tempDir
    template=$(blogSiteTemplate 2>/dev/null) || return 0
    [[ "$(sed -n 3p "${BLOG_SITE_MARK_FILE}" 2>/dev/null)" == "personalized" ]] && return 0
    sum=$(sha256sum "${nginxStaticPath%/}/index.html" 2>/dev/null | awk '{print $1}')
    [[ -n "${sum}" && " ${BLOG_PRISTINE_INDEX_SHA256} " == *" ${sum} "* ]] || return 0
    tempDir=$(mktemp -d /tmp/website-examples.XXXXXX) || return 0
    if cp -rf "${nginxStaticPath%/}"/* "${tempDir}/" && blogSitePersonalize "${tempDir}"; then
        rm -rf "${nginxStaticPath%/}"/*
        if ! cp -rf "${tempDir}"/* "${nginxStaticPath%/}/"; then
            rm -rf "${tempDir}"
            return 1
        fi
        blogSiteMark "${template}" personalized
        echoContent yellow " ---> $(t BLOG_PERSONALIZED)"
    fi
    rm -rf "${tempDir}"
}

# Nginx伪装博客
nginxBlog() {
    if [[ -n "${1:-}" ]]; then
        echoContent skyBlue "\n进度 $1/${totalProgress} : 添加伪装站点"
    else
        echoContent yellow "\n开始添加伪装站点"
    fi

    if [[ -d "${nginxStaticPath}" ]] && blogSiteTemplate >/dev/null; then
        echo
        if [[ -z "${lastInstallationConfig}" ]]; then
            read -r -p "检测到安装伪装站点，是否需要重新安装[y/n]:" nginxBlogInstallStatus
        else
            nginxBlogInstallStatus="n"
        fi
        isYesInput "${nginxBlogInstallStatus}" || return 0
    elif nginxStaticHasForeignContent; then
        read -r -p "$(t NGINX_BLOG_FOREIGN_CONFIRM "${nginxStaticPath}")" nginxBlogInstallStatus
        if ! isYesInput "${nginxBlogInstallStatus}"; then
            echoContent yellow " ---> $(t NGINX_BLOG_FOREIGN_KEPT "${nginxStaticPath}")"
            return 0
        fi
    fi
    # 模板随机选，默认铺英文版：机器都在境外，中文页面挂在那里本身就显眼
    blogSiteLay "$(blogPick "${BLOG_TEMPLATES}")" || return 1
    echoContent green " ---> 添加伪装站点成功 [$(blogSiteTemplate)]"
}

# 修改http_port_t端口
# BusyBox 的 pgrep -x 比对的是 argv[0] 而非进程名，认不出 nginx，nginx 的启停判定全靠它。
# 自更新不跑 installTools，所以服务控制函数也调一次，旧版装的 Alpine 机器更新后同样补上
ensureAlpineProcps() {
    # 一次运行只试一次：离线时 apk 装不上，不该让每次启停服务都再连一遍软件源
    if [[ "${release}" != "alpine" || -n "${alpineProcpsTried:-}" ]]; then
        return 0
    fi
    alpineProcpsTried=true
    if ! pgrep -V 2>&1 | grep procps >/dev/null; then
        echoContent green " ---> 安装procps"
        ${installType} procps >/dev/null 2>&1
        hash -r
    fi
}

# nginxPids → 本机 nginx 的进程号。按进程名精确匹配：-f 按整条命令行认，root 下会连 "vim nginx.conf" 一起 kill -9；
# 只认与脚本同一个 PID 命名空间的：宿主上看得到 Docker 容器里的 nginx，混进来的话启动时以为已在跑而跳过、停止时把它们一起杀掉
nginxPids() {
    pgrep --ns $$ --nslist pid -x nginx
}

# 操作Nginx
handleNginx() {
    ensureAlpineProcps

    # 只装 Reality 的安装流程不起 nginx（没有伪装站要它）；订阅这类确实要它的地方传 force
    if { [[ "$2" == "force" ]] || ! echo "${selectCustomInstallType}" | grep -qwE ",7,|,8,|,7,8,"; } && [[ -z $(nginxPids) ]] && [[ "$1" == "start" ]]; then
        labelNginxPorts
        if [[ "${release}" == "alpine" ]]; then
            rc-service nginx start
        else
            systemctl start nginx
        fi

        sleep 0.5

        if [[ -z $(nginxPids) ]]; then
            echoContent red " ---> Nginx启动失败"
            echoContent red " ---> 请将下方日志反馈给开发者"
            nginx
            # 这条 nginx 能救回 OpenRC 记成 started、进程却没了的情形
            if [[ -n $(nginxPids) ]]; then
                echoContent yellow " ---> $(t NGINX_STARTED_DIRECTLY)"
                return 0
            fi
            # 还是没起来就退出，调用方才不会接着打「成功」
            [[ -n $(nginxPids) ]] || exit 1
        else
            echoContent green " ---> Nginx启动成功"
        fi

    elif [[ -n $(nginxPids) ]] && [[ "$1" == "stop" ]]; then

        if [[ "${release}" == "alpine" ]]; then
            rc-service nginx stop
        else
            systemctl stop nginx
        fi
        sleep 0.5

        if [[ -n $(nginxPids) ]]; then
            nginxPids | xargs kill -9
        fi
        echoContent green " ---> Nginx关闭成功"
    fi
}

# crontabHas MARKER → crontab 里有含 MARKER（定长串）的行；没有 crontab 算没有
crontabHas() {
    local current
    current=$(crontab -l 2>/dev/null) || return 1
    grep -q -F -e "$1" <<<"${current}"
}

# crontabReplace LINE MARKER... → 删掉含任一 MARKER（定长串）的行，LINE 非空就补在末尾，再装回。
# 别的行原样保留；本来没有 crontab、又只是删行时什么都不写，不凭空建一张空表
crontabReplace() {
    local line=$1 current kept= marker
    local -a patterns=()
    shift
    if ! current=$(crontab -l 2>/dev/null); then
        [[ -n "${line}" ]] || return 0
        current=
    fi
    for marker in "$@"; do patterns+=(-e "${marker}"); done
    if [[ -n "${current}" ]]; then
        kept=$(grep -v -F "${patterns[@]}" <<<"${current}" || true)
    fi
    {
        if [[ -n "${kept}" ]]; then printf '%s\n' "${kept}"; fi
        if [[ -n "${line}" ]]; then printf '%s\n' "${line}"; fi
    } | crontab -
}

# 定时任务更新tls证书。cron 行带 PROXY_AGENT_DIR 前缀：脚本不记住安装根，非默认根的机器 cron 里才找得到自己
installCronTLS() {
    echoContent skyBlue "\n进度 $1/${totalProgress} : 添加定时维护证书"
    # 只换掉自己的 RenewTLS 行与 v2ray-agent / acme.sh 的遗留行，别的行（含 UpdateGeo）原样保留
    if ! crontabReplace "30 1 * * * PROXY_AGENT_DIR=${PROXY_AGENT_DIR} /bin/bash ${PROXY_AGENT_DIR}/install.sh RenewTLS >> ${PROXY_AGENT_DIR}/crontab_tls.log 2>&1" \
        "${PROXY_AGENT_DIR}/install.sh RenewTLS" "v2ray-agent" "acme.sh"; then
        echoContent yellow " ---> $(t CRON_ADD_FAILED)"
        return 0
    fi
    echoContent green "\n ---> 添加定时维护证书成功"
}
# 定时任务更新geo文件
installCronUpdateGeo() {
    if [[ "${coreKind}" == "1" ]]; then
        if crontabHas "${PROXY_AGENT_DIR}/install.sh UpdateGeo"; then
            echoContent red "\n ---> 已添加自动更新定时任务，请不要重复添加"
            exit 1
        fi
        echoContent skyBlue "\n进度 1/1 : 添加定时更新geo文件"
        if ! crontabReplace "35 1 * * * PROXY_AGENT_DIR=${PROXY_AGENT_DIR} /bin/bash ${PROXY_AGENT_DIR}/install.sh UpdateGeo >> ${PROXY_AGENT_DIR}/crontab_tls.log 2>&1" \
            "${PROXY_AGENT_DIR}/install.sh UpdateGeo"; then
            echoContent red " ---> $(t CRON_ADD_FAILED)"
            exit 1
        fi
        echoContent green "\n ---> 添加定时更新geo文件成功"
    fi
}
# 删掉 crontab 里指向本安装根 install.sh 的全部定时任务；卸载后它们只会指向一个不存在的脚本
removeOwnCronEntries() {
    if ! crontabReplace "" "${PROXY_AGENT_DIR}/install.sh"; then
        echoContent yellow " ---> $(t CRON_REMOVE_FAILED)"
        return 1
    fi
}

# renewalRestoreBackup CRT KEY → 续期前备下的两份 .renew-bak 齐全且是一对就放回原位、返回 0，否则不动、返回 1。
# 备份写到一半被打断会留下残缺的一份，放回去就是把好的证书或私钥盖成坏的。
renewalRestoreBackup() {
    [[ -s "$1.renew-bak" && -s "$2.renew-bak" ]] || return 1
    openssl x509 -in "$1.renew-bak" -noout >/dev/null 2>&1 || return 1
    verifyCertKeyMatch "$1.renew-bak" "$2.renew-bak" >/dev/null || return 1
    cp -fp "$1.renew-bak" "$1" && cp -fp "$2.renew-bak" "$2"
}

# renewalAbort CRT KEY → renewalTLS 停了 nginx 之后没走完就退出（被打断、nginx 起不来）时的退出守卫：放回续期前的证书、
# 拉起 nginx、删掉备份。nginx 还是起不来时 handleNginx 自己 exit，备份留着，下一次 renewalTLS 见到它会整套重来
renewalAbort() {
    renewalRestoreBackup "$1" "$2"
    handleNginx start
    rm -f "$1.renew-bak" "$2.renew-bak"
}

# 更新证书
renewalTLS() {

    if [[ -n $1 ]]; then
        echoContent skyBlue "\n进度  $1/1 : 更新证书"
    fi
    local domain=${currentHost:-${tlsDomain:-}}
    # Reality 片段缺少 SNI 时，读取到的 server_name / serverNames[0] 是字面值 null。
    if [[ -z "${domain}" && "${realityDestHost:-}" == "127.0.0.1" && "${realityServerName:-}" != null ]]; then
        domain=${realityServerName:-}
    fi
    if [[ -z "${domain}" && "${coreKind}" == 1 && -n "${singBoxConfigPath}" ]]; then
        local fragment
        for fragment in "${singBoxConfigPath}06_hysteria2_inbounds.json" "${singBoxConfigPath}09_tuic_inbounds.json"; do
            [[ -f "${fragment}" ]] || continue
            domain=$(jq -r '.inbounds[0].tls.server_name // empty' "${fragment}") || domain=
            [[ -z "${domain}" ]] || break
        done
    fi
    if [[ -z "${domain}" && -n "${nginxConfigPath}" ]] && ! subscribeIsMerged; then
        local subscribeDomain= subscribePort= subscribeType=
        if readNginxSubscribe && [[ "${subscribeType}" == https && -n "${subscribePort}" ]]; then
            domain=${subscribeDomain}
        fi
    fi

    # acme.sh 续期与安装都按证书名寻址：通配符证书名是字面的 *.<父域>，拿主机名去装会被拒。
    # 不调 readAcmeTLS：它按全局 domain 改写 installTLS 随后要用的通配符状态，换域名重装时两边不是同一个域名
    local acmeCertName=
    local wildcardCertName="*.${domain#*.}"
    if [[ -d "$HOME/.acme.sh/${domain}_ecc" && -f "$HOME/.acme.sh/${domain}_ecc/${domain}.key" && -f "$HOME/.acme.sh/${domain}_ecc/${domain}.cer" ]]; then
        acmeCertName=${domain}
    elif [[ -f "$HOME/.acme.sh/${wildcardCertName}_ecc/${wildcardCertName}.key" && -f "$HOME/.acme.sh/${wildcardCertName}_ecc/${wildcardCertName}.cer" ]]; then
        acmeCertName=${wildcardCertName}
    fi

    if [[ -n "${acmeCertName}" ]]; then
        # 按证书真实到期时间判窗口：CA 在缩短有效期（LE 2027 起 64 天、2028 起 45 天），按固定天数推算会过期了才续。
        # 用 -checkend 不用 date -d：BusyBox 的 date 解析不了 openssl 的日期格式
        local renewWindowDays=15
        local renewWindow=$((renewWindowDays * 86400))
        local renewCertFile="${TLS_DIR}/${domain}.crt"
        local renewKeyFile="${TLS_DIR}/${domain}.key"
        local acmeCertFile="$HOME/.acme.sh/${acmeCertName}_ecc/${acmeCertName}.cer"
        # 留着 .renew-bak 说明上一次没走完（进程被杀，或收尾时 nginx 没起来）：放回续期前那张，下面不看窗口整套重来，
        # 结尾把 nginx 拉起、内核重载。只看证书的话新证书已装上时会判「有效」，nginx 就一直停着
        local renewResumed=
        if [[ -e "${renewCertFile}.renew-bak" || -e "${renewKeyFile}.renew-bak" ]]; then
            if renewalRestoreBackup "${renewCertFile}" "${renewKeyFile}"; then
                renewResumed=true
                echoContent yellow " ---> $(t TLS_RENEW_RESUMED)"
            else
                rm -f "${renewCertFile}.renew-bak" "${renewKeyFile}.renew-bak"
            fi
        fi
        # tls/ 下还没装（重装途中）就判 acme.sh 那份：装进来归 installTLS，这里不在安装中途启停服务
        local checkCertFile=${renewCertFile}
        [[ -s "${checkCertFile}" ]] || checkCertFile=${acmeCertFile}

        echoContent skyBlue " ---> 证书检查日期:$(date "+%F %H:%M:%S")"
        echoContent skyBlue " ---> $(t TLS_RENEW_EXPIRY "$(openssl x509 -in "${checkCertFile}" -noout -enddate 2>/dev/null | cut -d= -f2)")"
        echoContent skyBlue " ---> $(t TLS_RENEW_POLICY "${renewWindowDays}")"

        if [[ -n "${renewResumed}" ]] || ! openssl x509 -in "${checkCertFile}" -noout -checkend "${renewWindow}" >/dev/null 2>&1; then
            echoContent yellow " ---> 重新生成证书"
            # 从停 nginx 到把它拉回来，中间不论怎么退出都由 renewalAbort 收尾；不挂的话被打断后 nginx 一直停着
            exitGuardPush renewalAbort "${renewCertFile}" "${renewKeyFile}"
            # 只停 nginx（standalone 验证要占 80）。内核留着跑、续成了才由 reloadCore 换：
            # 先停的话，新配置起不来（旁挂 sing-box 的片段合并不过）时没人再拉它，定时任务里就是一直断着
            handleNginx stop

            # 这是唯一的续期入口（acme.sh 自身的 cron 已被 installCronTLS 删除），
            # 写半截/错配直接 reload 会断线到下次人工介入——先备份，验证不过就还原旧证书再拉起服务
            cp -fp "${renewCertFile}" "${renewCertFile}.renew-bak" 2>/dev/null
            cp -fp "${renewKeyFile}" "${renewKeyFile}.renew-bak" 2>/dev/null

            # acme.sh 那张已在窗口外（它续过、只是没装进来）就只重装。必须 --force：
            # acme.sh ≤3.1.2 按签发后第 60 天排期且不看到期，遇上 45 天证书 --cron 永远轮不到
            local renewFailed=
            if ! openssl x509 -in "${acmeCertFile}" -noout -checkend "${renewWindow}" >/dev/null 2>&1 &&
                ! "$HOME/.acme.sh/acme.sh" --renew -d "${acmeCertName}" --ecc --force --home "$HOME/.acme.sh"; then
                echoContent red " ---> $(t TLS_RENEW_ACME_FAILED)"
                renewFailed=true
            elif ! "$HOME/.acme.sh/acme.sh" --installcert -d "${acmeCertName}" --fullchainpath "${renewCertFile}" --keypath "${renewKeyFile}" --ecc; then
                echoContent red " ---> $(t TLS_RENEW_INSTALL_FAILED)"
                renewFailed=true
            elif ! verifyCertKeyMatch "${renewCertFile}" "${renewKeyFile}"; then
                echoContent red " ---> $(t TLS_RENEW_VERIFY_FAILED)"
                renewFailed=true
            elif ! openssl x509 -in "${renewCertFile}" -noout -checkend "${renewWindow}" >/dev/null 2>&1; then
                echoContent red " ---> $(t TLS_RENEW_NOT_EXTENDED "${renewWindowDays}")"
                renewFailed=true
            fi

            # 内核重载了新证书才算续完。reloadCore 失败会 exit，放子 shell 里：重载不了就把旧证书放回去，
            # 下一次任务看到它还在窗口内会重来；留着新的，内核内存里那张旧的到期前没人再来换
            if [[ -z "${renewFailed}" ]] && ! (reloadCore); then
                echoContent red " ---> $(t TLS_RENEW_RELOAD_FAILED)"
                renewFailed=true
            fi
            if [[ -n "${renewFailed}" ]]; then
                renewalRestoreBackup "${renewCertFile}" "${renewKeyFile}"
            fi
            # 备份等 nginx 起来了才删：它起不来时备份就是「没走完」的记号，先删的话下次任务看到新证书有效就不再管 nginx
            handleNginx start
            rm -f "${renewCertFile}.renew-bak" "${renewKeyFile}.renew-bak"
            exitGuardPop renewalAbort "${renewCertFile}" "${renewKeyFile}"
            [[ -z "${renewFailed}" ]] || return 1
        else
            echoContent green " ---> 证书有效"
        fi
    elif [[ -f "${TLS_DIR}/${domain}.crt" && -f "${TLS_DIR}/${domain}.key" && -n $(cat "${TLS_DIR}/${domain}.crt") ]]; then
        echoContent yellow " ---> 检测到使用自定义证书，无法执行renew操作。"
    else
        echoContent red " ---> 未安装"
    fi
}

# labelNginxPorts → SELinux 没禁用时把 nginx 各 listen 端口登记成 http_port_t。不登记的话回到 Enforcing（含重启）后
# 订阅口、31300 这类端口绑不上，整个 nginx 起不来。只增不删；没有 semanage 就不管（labelCoreBinary 会去装它）
labelNginxPorts() {
    local httpPorts port upstreams
    command -v getenforce >/dev/null 2>&1 && command -v semanage >/dev/null 2>&1 || return 0
    [[ "$(getenforce 2>/dev/null)" == "Disabled" || -z "$(getenforce 2>/dev/null)" ]] && return 0
    httpPorts=$(semanage port -l 2>/dev/null | awk '$1 == "http_port_t" && $2 == "tcp" {$1 = $2 = ""; print}' | tr -d ' ' | tr ',' '\n')
    # 自家配置里 nginx 要连的回环端口（15 的 grpc_pass、11 的 proxy_pass）。只看这两个文件：别人的站点不该让脚本改策略
    upstreams=$(grep -hoE '^[[:space:]]*(grpc_pass[[:space:]]+grpc|proxy_pass[[:space:]]+http)://127\.0\.0\.1:[0-9]+' "${nginxConfigPath}alone.conf" "${nginxConfigPath}sing_box_VMess_HTTPUpgrade.conf" 2>/dev/null | grep -oE '[0-9]+$')
    for port in $({ grep -hoE '^[[:space:]]*listen[[:space:]]+(\[[^]]*\]:|[0-9.]+:)?[0-9]+' "${nginxConfigPath}"*.conf 2>/dev/null | grep -oE '[0-9]+$'; echo "${upstreams}"; } | sort -un); do
        grep -qx "${port}" <<<"${httpPorts}" && continue
        if ! semanage port -a -t http_port_t -p tcp "${port}" 2>/dev/null && ! semanage port -m -t http_port_t -p tcp "${port}" 2>/dev/null; then
            echoContent yellow " ---> $(t SELINUX_NGINX_PORT_FAILED "${port}")"
        fi
    done
    # 连回环也受策略管：端口是 http_port_t 还不够，不开这个布尔值 nginx 照样连不上，15 和 11 全 502
    if [[ -n "${upstreams}" && "$(getsebool httpd_can_network_relay 2>/dev/null)" != *" on" ]]; then
        setsebool -P httpd_can_network_relay on 2>/dev/null || echoContent yellow " ---> $(t SELINUX_NGINX_RELAY_FAILED)"
    fi
}

# ownCoreBinary BIN → 启动前把核心二进制收成 root:root 0755：属主或属组可写的话，那个账号就能改写 root 跑的程序
ownCoreBinary() {
    [[ -f "$1" && "$(stat -c '%u:%g:%a' "$1" 2>/dev/null)" != "0:0:755" ]] || return 0
    chown 0:0 "$1" && chmod 755 "$1"
}

# labelCoreBinary BIN → SELinux 没禁用时把核心二进制登记成 bin_t 并 restorecon：留在 etc_t 下 systemd 拉起后跑在 init_t，
# 连本机回环（Reality 的 dokodemo 那一跳）、拨目标站都被拒，bin_t 才跑成第三方服务的常规域 unconfined_service_t。
# 登记按路径，换版本、全盘 relabel 都照样适用；没有 semanage 又装不上时退回 chcon。只告警不失败
labelCoreBinary() {
    local bin=$1
    command -v getenforce >/dev/null 2>&1 || return 0
    [[ "$(getenforce 2>/dev/null)" == "Disabled" || -z "$(getenforce 2>/dev/null)" || ! -f "${bin}" ]] && return 0
    [[ "$(stat -c %C "${bin}" 2>/dev/null)" == *:bin_t:* ]] && return 0
    if ! command -v semanage >/dev/null 2>&1; then
        ${installType} policycoreutils-python-utils >/dev/null 2>&1
    fi
    if command -v semanage >/dev/null 2>&1; then
        if { semanage fcontext -a -t bin_t "${bin}" 2>/dev/null || semanage fcontext -m -t bin_t "${bin}"; } && restorecon "${bin}"; then
            return 0
        fi
    elif chcon -t bin_t "${bin}"; then
        echoContent yellow " ---> $(t SELINUX_LABEL_CHCON_ONLY "${bin}")"
        return 0
    fi
    echoContent yellow " ---> $(t SELINUX_LABEL_FAILED "${bin}")"
}

# singBoxFetch VERSION RELEASES_JSON DIR → VERSION 的发行包下到 DIR（空的暂存目录）、校验、解出，成了 DIR/sing-box 是能在本机跑的新二进制。
# 返回 0 成，1 没下到，2 没有摘要，3 校验不过，4 解不出，5 在本机跑不起来。上游不发校验和文件，摘要取 RELEASES_JSON 里 GitHub 给资产记的 digest
singBoxFetch() {
    local version=$1 releasesJson=$2 dir=$3 package tarName expectedHash
    package="sing-box-${version/v/}${singBoxCoreCPUVendor}"
    tarName="${package}.tar.gz"
    if [[ "${release}" == "alpine" ]]; then
        wget -q -P "${dir}/" "https://github.com/SagerNet/sing-box/releases/download/${version}/${tarName}"
    else
        wget -q ${wgetShowProgressStatus} -P "${dir}/" "https://github.com/SagerNet/sing-box/releases/download/${version}/${tarName}"
    fi
    [[ -s "${dir}/${tarName}" ]] || return 1
    expectedHash=$(releaseAssetSHA256 "${releasesJson}" "${version}" "${tarName}")
    [[ -n "${expectedHash}" ]] || return 2
    echoContent green " ---> 验证文件完整性..."
    verifySHA256 "${dir}/${tarName}" "${expectedHash}" || return 3
    echoContent green " ---> 文件校验通过"
    # 包里记的属主是上游打包机的 uid（1001），root 解包默认照搬：那个 uid 的本地账号就能改写 root 跑的二进制
    if ! tar --no-same-owner -xzf "${dir}/${tarName}" -C "${dir}/" || ! mv "${dir}/${package}/sing-box" "${dir}/sing-box"; then
        return 4
    fi
    chmod 755 "${dir}/sing-box"
    # 包与本机的架构或 libc 不配时文件在、exec 却报 not found，配置与服务都会建在它上面
    "${dir}/sing-box" version >/dev/null 2>&1 || return 5
}

# 安装 sing-box：没装就装；装着而没选沿用上次配置时问要不要更新。新的先在暂存目录里取齐（下载、校验、解包、试跑），在用的二进制
# 这时不动，取齐了才挪成 .update-bak、换上；更新时在新版本上起一次，起不来换回旧的。没下到、校验不过可以重试，不重试返回 1
installSingBox() {
    version=
    readInstallType
    local upgrading="" stage="" rc retry releasesJson= tarName stagedVer latestAnyVersion
    if [[ -n "${1:-}" ]]; then
        echoContent skyBlue "\n进度  $1/${totalProgress} : 安装sing-box"
    else
        echoContent skyBlue "\n安装sing-box"
    fi

    if [[ -f "${SINGBOX_BIN}" ]]; then
        echoContent green " ---> 当前版本:v$(singBoxInstalledVersion)"
    fi

    while :; do
        retry=
        if [[ -z "${version}" ]]; then
            releasesJson=$(curl -s --connect-timeout 10 "https://api.github.com/repos/SagerNet/sing-box/releases?per_page=30") || releasesJson=
            version=$(jq -r --argjson pre "${prereleaseStatus}" 'first(.[]? | objects | select(.prerelease == $pre) | .tag_name) // empty' <<<"${releasesJson}" 2>/dev/null) || version=
        fi
        if [[ -z "${upgrading}" && -f "${SINGBOX_BIN}" ]]; then
            if [[ -n "${version}" ]]; then
                echoContent green " ---> 最新版本:${version}"
            else
                echoContent yellow " ---> 无法获取最新版本信息"
            fi
            [[ -z "${lastInstallationConfig}" ]] || return 0
            read -r -p "是否更新、升级？[y/n]:" reInstallSingBoxStatus
            isYesInput "${reInstallSingBoxStatus}" || return 0
            upgrading=1
            [[ -n "${version}" ]] || continue
        fi

        # 30 个里都没有稳定版的极端情况下，让用户决定是否使用最新预览版
        if [[ -z "${version}" && "${prereleaseStatus}" == "false" && -n "${releasesJson}" ]]; then
            latestAnyVersion=$(jq -r 'first(.[]? | objects | .tag_name) // empty' <<<"${releasesJson}" 2>/dev/null) || latestAnyVersion=
            if [[ -n "${latestAnyVersion}" ]]; then
                echoContent yellow "\n ---> 最近 30 个 release 中没有找到稳定版"
                echoContent yellow " ---> 最新版本: ${latestAnyVersion} (预览版)"
                read -r -p "是否使用此预览版继续安装？[y/n]" usePrereleaseStatus
                if isYesInput "${usePrereleaseStatus}"; then
                    version="${latestAnyVersion}"
                else
                    echoContent yellow " ---> 已取消安装（如需稳定版请稍后重试，或从菜单选择预览版安装）"
                    [[ -z "${upgrading}" ]] || echoContent red " ---> $(t UPDATE_CORE_FAIL_RESTORED)"
                    return 1
                fi
            fi
        fi

        if [[ -z "${version}" ]]; then
            echoContent red " ---> 获取 sing-box 版本失败，请检查网络连接或 GitHub API 访问"
            echoContent yellow "     可能原因: 网络超时、GitHub API 限流、DNS 解析失败"
            read -r -p "是否重新尝试？[y/n]" retry
        else
            echoContent green " ---> 最新版本:${version}"
            # 下载前就拒绝低于最低版本的：路由级 sniff / resolve action 要 1.11，domain_resolver 与新格式 DNS 要 1.12
            if ! versionGreaterOrEqual "${version#v}" "${SINGBOX_MIN_VERSION}"; then
                echoContent red " ---> 目标 sing-box 版本 ${version} 低于本脚本要求的最低版本 ${SINGBOX_MIN_VERSION}"
                echoContent yellow " ---> 路由级 sniff/resolve action 需 1.11、domain_resolver 与新格式 DNS 需 1.12；旧版本会启动失败"
                echoContent yellow " ---> 参见 https://sing-box.sagernet.org/migration/"
                exit 1
            fi
            tarName="sing-box-${version/v/}${singBoxCoreCPUVendor}.tar.gz"
            stage=$(coreStageNew "${SINGBOX_DIR}") && singBoxFetch "${version}" "${releasesJson}" "${stage}" && break
            rc=$?
            [[ -z "${stage}" ]] || rm -rf "${stage}"
            case "${rc}" in
                2) echoContent red " ---> $(t SINGBOX_DIGEST_MISSING "${tarName}")" ;;
                3)
                    echoContent red " ---> 文件校验失败，可能已被篡改，请重新下载"
                    read -r -p "是否重新尝试？[y/n]" retry
                    ;;
                4) echoContent red " ---> $(t SINGBOX_UNPACK_FAILED "${tarName}")" ;;
                5) echoContent red " ---> $(t SINGBOX_NOT_RUNNABLE "${tarName}")" ;;
                *) read -r -p "核心下载失败，请重新尝试安装，是否重新尝试？[y/n]" retry ;;
            esac
        fi
        if ! isYesInput "${retry}"; then
            [[ -z "${upgrading}" ]] || echoContent red " ---> $(t UPDATE_CORE_FAIL_RESTORED)"
            return 1
        fi
    done

    # 兜底：按取到的二进制自己报的版本再验一次，解析不出来要说，不然这道检查被静默跳过
    stagedVer=$("${stage}/sing-box" version 2>/dev/null | awk '/^sing-box version/ {print $3; exit}')
    if [[ -z "${stagedVer}" ]]; then
        echoContent yellow " ---> 无法解析 sing-box 版本号（格式可能已变），跳过兜底版本校验"
    elif ! versionGreaterOrEqual "${stagedVer}" "${SINGBOX_MIN_VERSION}"; then
        rm -rf "${stage}"
        echoContent red " ---> 取到的 sing-box 版本 (${stagedVer}) 低于本脚本要求的最低版本 ${SINGBOX_MIN_VERSION}"
        echoContent yellow " ---> 路由级 sniff/resolve action 在 sing-box 1.11 引入；旧版本会启动失败"
        echoContent yellow " ---> 请安装 ≥ ${SINGBOX_MIN_VERSION} 版本后重试"
        exit 1
    fi

    if [[ -n "${upgrading}" ]]; then
        if [[ -d "${SINGBOX_BIN}.update-bak" ]] || ! mv -f "${SINGBOX_BIN}" "${SINGBOX_BIN}.update-bak"; then
            rm -rf "${stage}"
            echoContent red " ---> $(t UPDATE_CORE_BACKUP_FAILED "${SINGBOX_BIN}")"
            return 1
        fi
        exitGuardPush coreUpgradeAbort "${SINGBOX_BIN}"
    fi
    if ! mv -f "${stage}/sing-box" "${SINGBOX_BIN}"; then
        rm -rf "${stage}"
        if [[ -n "${upgrading}" ]]; then
            mv -f "${SINGBOX_BIN}.update-bak" "${SINGBOX_BIN}"
            exitGuardPop coreUpgradeAbort "${SINGBOX_BIN}"
            echoContent red " ---> $(t UPDATE_CORE_FAIL_RESTORED)"
        fi
        return 1
    fi
    rm -rf "${stage}"
    if [[ -n "${upgrading}" ]]; then
        # 新版本可能不认现在的配置，备份留到它起来之后才删
        if singBoxWanted && ! (handleSingBox start); then
            mv -f "${SINGBOX_BIN}.update-bak" "${SINGBOX_BIN}"
            exitGuardPop coreUpgradeAbort "${SINGBOX_BIN}"
            echoContent red " ---> $(t UPDATE_CORE_FAIL_RESTORED)"
            # 合并没过时旧进程没停，仍按原配置在跑；停了才用旧版再起
            singBoxDaemonRunning || (handleSingBox start)
            return 1
        fi
        rm -f "${SINGBOX_BIN}.update-bak"
        exitGuardPop coreUpgradeAbort "${SINGBOX_BIN}"
    fi
    return 0
}

# checkWgetShowProgress 由 lib/system-detect.sh 提供（Alpine 上跳过探测的语义已 port）。

# 回显要装的 Xray-core 标签：pinned 不联网，latest / prerelease 查 GitHub 取最新稳定版 / 预览版
resolveXrayVersion() {
    local mode=${1:-pinned}
    if [[ "${mode}" == "pinned" ]]; then
        echo "${XRAY_PINNED_VERSION}"
        return 0
    fi
    local wantPrerelease=false
    if [[ "${mode}" == "prerelease" ]]; then
        wantPrerelease=true
    fi
    # per_page=30：XTLS 偶尔会连续发好几个 prerelease，5 个窗口太窄
    curl -s --connect-timeout 10 -m 30 "https://api.github.com/repos/XTLS/Xray-core/releases?per_page=30" |
        jq -r --argjson pre "${wantPrerelease}" '.[] | select(.prerelease == $pre) | .tag_name' | head -1
}

# xrayFetch VERSION DIR → VERSION 的发行包与摘要下到 DIR（空的暂存目录）、校验、解在里面，成了 DIR/xray 是新二进制。
# 返回 0 成，1 没下到，2 摘要里没有这份包的哈希，3 校验不过，4 解不出二进制；摘要缺或不符时不解包。失败的提示由调用方按返回码说
xrayFetch() {
    local version=$1 dir=$2 expectedHash file
    local zip="${dir}/${xrayCoreCPUVendor}.zip"
    local url="https://github.com/XTLS/Xray-core/releases/download/${version}/${xrayCoreCPUVendor}.zip"
    if [[ "${release}" == "alpine" ]]; then
        wget -q -P "${dir}/" "${url}"
        wget -q -P "${dir}/" "${url}.dgst"
    else
        wget -q ${wgetShowProgressStatus} -P "${dir}/" "${url}"
        wget -q ${wgetShowProgressStatus} -P "${dir}/" "${url}.dgst"
    fi
    [[ -s "${zip}" ]] || return 1
    expectedHash=$(extractXrayHash "${zip}.dgst")
    [[ -n "${expectedHash}" ]] || return 2
    echoContent green " ---> 验证文件完整性..."
    verifySHA256 "${zip}" "${expectedHash}" || return 3
    echoContent green " ---> 文件校验通过"
    if ! unzip -o "${zip}" -d "${dir}" >/dev/null || [[ ! -f "${dir}/xray" ]]; then
        return 4
    fi
    rm -f "${zip}" "${zip}.dgst"
    # 包里带一份 v2fly 的 geo 文件：机器上已有的由 fetchGeoFiles 管（与 sing-box 同源），换内核不能把它盖回去
    for file in geosite.dat geoip.dat; do
        [[ ! -e "${XRAY_DIR}/${file}" ]] || rm -f "${dir}/${file}"
    done
    chmod 755 "${dir}/xray"
}

# coreStageNew DIR → 在 DIR（内核的安装目录）里建一个空的暂存目录并打印路径，上次没收掉的先清。和二进制同一个文件系统，换上去只是改名
coreStageNew() {
    rm -rf "$1"/.fetch.*
    mktemp -d "$1/.fetch.XXXXXX"
}

# 安装xray：没装就装；装着而没选沿用上次配置时问要不要更新。新的先在暂存目录里取齐（下载、校验、解包），在用的二进制这时不动，
# 取齐了才挪成 .update-bak、换上，二进制不在的时间只有两次改名之间。没下到、校验不过可以重试，不重试返回 1
installXray() {
    readInstallType
    local versionMode=pinned upgrading="" stage="" rc retry
    if [[ "$2" == "true" ]]; then
        versionMode=prerelease
    fi

    echoContent skyBlue "\n进度  $1/${totalProgress} : 安装Xray"

    if [[ -f "${XRAY_BIN}" ]]; then
        [[ -z "${lastInstallationConfig}" ]] || return 0
        echoContent green " ---> Xray-core版本:$(${XRAY_BIN} --version | awk '{print $2}' | head -1)"
        read -r -p "是否更新、升级？[y/n]:" reInstallXrayStatus
        isYesInput "${reInstallXrayStatus}" || return 0
        upgrading=1
    fi

    while :; do
        retry=
        version=$(resolveXrayVersion "${versionMode}")
        if [[ -z "${version}" ]]; then
            echoContent red " ---> 获取 Xray-core 版本失败，请检查网络连接或 GitHub API 访问"
            echoContent yellow "     可能原因: 网络超时、GitHub API 限流、DNS 解析失败"
            read -r -p "是否重新尝试？[y/n]" retry
        else
            echoContent green " ---> Xray-core版本:${version}"
            stage=$(coreStageNew "${XRAY_DIR}") && xrayFetch "${version}" "${stage}" && break
            rc=$?
            [[ -z "${stage}" ]] || rm -rf "${stage}"
            case "${rc}" in
                2) echoContent red " ---> $(t XRAY_DIGEST_MISSING "${xrayCoreCPUVendor}.zip")" ;;
                3)
                    echoContent red " ---> 文件校验失败，可能已被篡改，请重新下载"
                    read -r -p "是否重新尝试？[y/n]" retry
                    ;;
                4) echoContent red " ---> $(t SINGBOX_UNPACK_FAILED "${xrayCoreCPUVendor}.zip")" ;;
                *) read -r -p "核心下载失败，请重新尝试安装，是否重新尝试？[y/n]" retry ;;
            esac
        fi
        if ! isYesInput "${retry}"; then
            [[ -z "${upgrading}" ]] || echoContent red " ---> $(t UPDATE_CORE_FAIL_RESTORED)"
            return 1
        fi
    done

    if [[ -n "${upgrading}" ]]; then
        if [[ -d "${XRAY_BIN}.update-bak" ]] || ! mv -f "${XRAY_BIN}" "${XRAY_BIN}.update-bak"; then
            rm -rf "${stage}"
            echoContent red " ---> $(t UPDATE_CORE_BACKUP_FAILED "${XRAY_BIN}")"
            return 1
        fi
        exitGuardPush coreUpgradeAbort "${XRAY_BIN}"
    fi
    if ! mv -f "${stage}"/* "${XRAY_DIR}/" || [[ ! -f "${XRAY_BIN}" ]]; then
        rm -rf "${stage}"
        if [[ -n "${upgrading}" ]]; then
            mv -f "${XRAY_BIN}.update-bak" "${XRAY_BIN}"
            exitGuardPop coreUpgradeAbort "${XRAY_BIN}"
            echoContent red " ---> $(t UPDATE_CORE_FAIL_RESTORED)"
        fi
        return 1
    fi
    rm -rf "${stage}"
    # 只有屏蔽大陆网站与手写的 geo 规则读这两个文件：下载失败不值得中止安装（服务这时已停），但要说出来，不然用到时 Xray 才起不来
    if ! fetchGeoFiles "${XRAY_DIR}/"; then
        echoContent yellow " ---> $(t GEO_INSTALL_SKIPPED)"
    fi
    if [[ -n "${upgrading}" ]]; then
        rm -f "${XRAY_BIN}.update-bak"
        exitGuardPop coreUpgradeAbort "${XRAY_BIN}"
    fi
    return 0
}

# xray版本管理
xrayVersionManageMenu() {
    echoContent skyBlue "\n进度  $1/${totalProgress} : Xray版本管理"
    if [[ "${coreKind}" != "1" ]]; then
        echoContent red " ---> 没有检测到安装目录，请执行脚本安装内容"
        exit 1
    fi
    echoContent red "\n=============================================================="
    echoContent yellow "1.升级Xray-core"
    echoContent yellow "2.升级Xray-core 预览版"
    echoContent yellow "3.回退Xray-core"
    echoContent yellow "4.关闭Xray-core"
    echoContent yellow "5.打开Xray-core"
    echoContent yellow "6.重启Xray-core"
    echoContent yellow "7.更新geosite、geoip"
    echoContent yellow "8.设置自动更新geo文件[每天凌晨更新]"
    echoContent yellow "9.查看日志"
    echoContent yellow "$(t XRAY_MENU_LATEST)"
    echoContent red "=============================================================="
    echoContent yellow "$(t XRAY_PINNED_NOTE "${XRAY_PINNED_VERSION}")"
    read -r -p "请选择:" selectXrayType
    if [[ "${selectXrayType}" == "1" ]]; then
        xrayVersionMode=pinned
        updateXray
    elif [[ "${selectXrayType}" == "2" ]]; then
        xrayVersionMode=prerelease
        echoContent yellow " ---> $(t XRAY_UNPINNED_WARN)"
        updateXray
    elif [[ "${selectXrayType}" == "3" ]]; then
        local rollbackVersions
        echoContent yellow "\n$(t XRAY_ROLLBACK_SCOPE "${XRAY_PINNED_VERSION}")"
        echoContent yellow "2.不保证回退后一定可以正常使用"
        echoContent yellow "3.如果回退的版本不支持当前的config，则会无法连接，谨慎操作"
        echoContent skyBlue "------------------------Version-------------------------------"
        # 一页 50 条：前几条常是预发布与高于钉版的新版，只取 5 条时列表可能一个可回退的都没有
        rollbackVersions=$(curl -s "https://api.github.com/repos/XTLS/Xray-core/releases?per_page=50" | xrayRollbackVersions "${XRAY_PINNED_VERSION}")
        if [[ -z "${rollbackVersions}" ]]; then
            echoContent red " ---> $(t UPDATE_CORE_VERSION_FAIL)"
            exit 1
        fi
        awk '{print NR ":" $0}' <<<"${rollbackVersions}"
        echoContent skyBlue "--------------------------------------------------------------"
        read -r -p "请输入要回退的版本:" selectXrayVersionType
        version=
        if [[ "${selectXrayVersionType}" =~ ^[1-9][0-9]*$ ]]; then
            version=$(sed -n "${selectXrayVersionType}p" <<<"${rollbackVersions}")
        fi
        if [[ -n "${version}" ]]; then
            updateXray "${version}"
        else
            echoContent red "\n ---> 输入有误，请重新输入"
            xrayVersionManageMenu 1
        fi
    elif [[ "${selectXrayType}" == "4" ]]; then
        handleXray stop
    elif [[ "${selectXrayType}" == "5" ]]; then
        handleXray start
    elif [[ "${selectXrayType}" == "6" ]]; then
        reloadCore
    elif [[ "${selectXrayType}" == "7" ]]; then
        updateGeoSite
    elif [[ "${selectXrayType}" == "8" ]]; then
        installCronUpdateGeo
    elif [[ "${selectXrayType}" == "9" ]]; then
        checkLog 1
    elif [[ "${selectXrayType}" == "10" ]]; then
        xrayVersionMode=latest
        echoContent yellow " ---> $(t XRAY_UNPINNED_WARN)"
        updateXray
    fi
}

# fetchGeoFiles DIR → 把 DIR 里的 geosite.dat、geoip.dat 换成最新版，失败返回 1（已打印原因）。两个都下到、校验过才换，中途失败时 DIR 里还是旧文件。
# 与 sing-box 的规则集同源（MetaCubeX），屏蔽大陆网站时两个内核按同一份大陆 IP 库拦。走 releases/latest/download 的固定地址，
# 不查 GitHub API：未认证额度按出口 IP 算，一小时 60 次，用完就取不到版本号
fetchGeoFiles() {
    local geoDir=$1 stagingDir file hash base="https://github.com/MetaCubeX/meta-rules-dat/releases/latest/download"
    stagingDir=$(mktemp -d "${geoDir}geo-update.XXXXXX") || return 1
    for file in geosite.dat geoip.dat; do
        if ! wget -q --timeout=30 --tries=3 ${wgetShowProgressStatus} -O "${stagingDir}/${file}" "${base}/${file}" \
            || [[ ! -s "${stagingDir}/${file}" ]]; then
            rm -rf "${stagingDir}"
            echoContent red " ---> $(t GEO_DOWNLOAD_FAILED "${file}")"
            return 1
        fi
        # 上游每个文件旁边发一份「哈希  文件名」；同源，挡的是截断与损坏
        hash=
        wget -q --timeout=30 --tries=3 -O "${stagingDir}/${file}.sha256sum" "${base}/${file}.sha256sum" &&
            hash=$(awk 'NR == 1 {print $1}' "${stagingDir}/${file}.sha256sum")
        if [[ ! "${hash}" =~ ^[0-9a-fA-F]{64}$ ]] || ! verifySHA256 "${stagingDir}/${file}" "${hash}"; then
            rm -rf "${stagingDir}"
            echoContent red " ---> $(t GEO_VERIFY_FAILED "${file}")"
            return 1
        fi
    done
    if ! mv -f "${stagingDir}/geosite.dat" "${stagingDir}/geoip.dat" "${geoDir}"; then
        rm -rf "${stagingDir}"
        echoContent red " ---> $(t GEO_PUBLISH_FAILED "${geoDir}")"
        return 1
    fi
    rm -rf "${stagingDir}"
}

# xrayConfigUsesGeo → 配置片段里有没有引用 geo 文件的规则（geosite: / geoip: / ext:）：屏蔽大陆网站开着时的路由，或手写的规则
xrayConfigUsesGeo() {
    grep -lE '["!](geosite|geoip|ext|ext-ip|ext-domain):' "${configPath}"*.json >/dev/null 2>&1
}

# restoreGeoFiles DIR BACKUP → 恢复两份库，原来没有的删掉。备份保留到两份都恢复，被打断时守卫还能用它。
restoreGeoFiles() {
    local dir=$1 backup=$2 file failed=
    for file in geosite.dat geoip.dat; do
        if [[ -e "${backup}/${file}" || -L "${backup}/${file}" ]]; then
            cp -pP "${backup}/${file}" "${dir}${file}" || failed=1
        else
            rm -f "${dir}${file}" || failed=1
        fi
    done
    exitGuardPop restoreGeoFiles "${dir}" "${backup}"
    if [[ -n "${failed}" ]]; then
        echoContent red " ---> $(t GEO_RESTORE_FAILED "${backup}")"
        return 1
    fi
    rm -rf "${backup}"
}

# geoFilesRefresh DIR → 把 DIR 里的 geo 文件换成最新版，不重载内核。配置引用 geo 时新文件先过 xrayConfigTest，不过就放回旧的、返回 1：
# 上游可能删掉手写规则用的分类，换上去 Xray 下次启动就起不来
geoFilesRefresh() {
    local dir=$1 backup file
    if ! xrayConfigUsesGeo; then
        fetchGeoFiles "${dir}"
        return
    fi
    if ! backup=$(mktemp -d "${dir}geo-backup.XXXXXX"); then
        echoContent red " ---> $(t GEO_BACKUP_FAILED)"
        return 1
    fi
    for file in geosite.dat geoip.dat; do
        if [[ -e "${dir}${file}" || -L "${dir}${file}" ]] && ! cp -pP "${dir}${file}" "${backup}/${file}"; then
            rm -rf "${backup}"
            echoContent red " ---> $(t GEO_BACKUP_FAILED)"
            return 1
        fi
    done
    exitGuardPush restoreGeoFiles "${dir}" "${backup}"
    if ! fetchGeoFiles "${dir}"; then
        restoreGeoFiles "${dir}" "${backup}"
        return 1
    fi
    if ! xrayConfigTest; then
        restoreGeoFiles "${dir}" "${backup}" || return 1
        echoContent red " ---> $(t GEO_CONFIG_REJECTED)"
        return 1
    fi
    exitGuardPop restoreGeoFiles "${dir}" "${backup}"
    rm -rf "${backup}"
}

# 更新 geosite、geoip。内核只在启动时读这两个文件：没有规则引用它们时不重启，重启换不来东西，却断掉所有人的连接
# （开了每天自动更新的机器就是每天一次）
updateGeoSite() {
    echoContent yellow "\n来源 https://github.com/MetaCubeX/meta-rules-dat"
    if [[ -z "${configPath}" ]]; then
        echoContent red " ---> $(t GEO_NO_CORE)"
        return 1
    fi
    geoFilesRefresh "${configPath}../" || return 1
    if xrayConfigUsesGeo; then
        reloadCore || return 1
    else
        echoContent yellow " ---> $(t GEO_NO_RELOAD)"
    fi
    echoContent green " ---> 更新完毕"
}

# coreUpgradeRecover → 升级内核时旧二进制挪成 .update-bak、新的换上是两次改名，正好在这中间被 KILL 或断电的话退出守卫跑不到、没人放回：
# 在跑的进程一重启就起不来，菜单读成没装。二进制不在而备份在时放回去。只在进菜单时调：定时任务可能撞上另一个会话正在这两次改名之间
coreUpgradeRecover() {
    local bin
    for bin in "${XRAY_BIN}" "${SINGBOX_BIN}"; do
        if [[ ! -e "${bin}" && -f "${bin}.update-bak" ]] && mv -f "${bin}.update-bak" "${bin}"; then
            echoContent yellow " ---> $(t UPDATE_CORE_INTERRUPTED_RESTORED "${bin}")"
        fi
    done
}

# coreUpgradeAbort BIN → 升级内核的退出守卫，旧二进制挪成 BIN.update-bak 之后登记、升级走完（换上了或已换回）撤掉：
# 这中间进程没了（Ctrl-C、掉线、被调函数 exit）就当场放回，已经换上的新二进制一并盖掉。KILL 与断电由 coreUpgradeRecover 在进菜单时收
coreUpgradeAbort() {
    [[ -f "$1.update-bak" ]] || return 0
    mv -f "$1.update-bak" "$1" && echoContent yellow " ---> $(t UPDATE_CORE_ABORTED_RESTORED "$1")"
}

# 升级中断时先放回旧二进制。新进程也可能已经起来、还在等启动检查，要把它换回旧版。
xrayRestartAbort() {
    if [[ -n "$1" && -f "$1.update-bak" ]]; then
        # 输出已断时放回后的提示可能失败，仍要用已经放回的二进制启动。
        if ! (coreUpgradeAbort "$1") && [[ -e "$1.update-bak" ]]; then return 1; fi
        if xrayDaemonRunning; then handleXray stop >/dev/null 2>&1; fi
    fi
    xrayDaemonRunning || handleXray start >/dev/null 2>&1
}

# restartXray [BIN] → 停起期间退出就拉回 Xray。升级传入已有 .update-bak 的 BIN，新版起不来时换回旧版，返回 1。
restartXray() {
    local bin=${1:-} rc=0
    exitGuardPush xrayRestartAbort "${bin}"
    if [[ -n "${bin}" ]]; then
        exitGuardPop coreUpgradeAbort "${bin}"
    fi
    handleXray stop || exit 1
    if [[ -z "${bin}" ]]; then
        handleXray start || exit 1
    elif ! (handleXray start); then
        mv -f "${bin}.update-bak" "${bin}" || exit 1
        echoContent red " ---> $(t UPDATE_CORE_FAIL_RESTORED)"
        handleXray start || exit 1
        rc=1
    fi
    exitGuardPop xrayRestartAbort "${bin}"
    return "${rc}"
}

# xrayReplaceWith VERSION → 把在跑的 Xray 换成 VERSION：先在暂存目录里取齐，取成了才把在用的二进制挪成 .update-bak、换上、重启；
# 新的起不来（回退或预览版不认现在的配置）就换回备份再起。
xrayReplaceWith() {
    local version=$1 stage="" rc bak="${XRAY_BIN}.update-bak"
    echoContent green " ---> Xray-core版本:${version}"
    stage=$(coreStageNew "${XRAY_DIR}") && xrayFetch "${version}" "${stage}"
    rc=$?
    if [[ ${rc} -ne 0 ]]; then
        [[ -z "${stage}" ]] || rm -rf "${stage}"
        case "${rc}" in
            2) echoContent red " ---> $(t UPDATE_CORE_DIGEST_MISSING_KEEP "${xrayCoreCPUVendor}.zip")" ;;
            3) echoContent red " ---> $(t UPDATE_CORE_VERIFY_FAIL_KEEP)" ;;
            4) echoContent red " ---> $(t UPDATE_CORE_EXTRACT_FAIL_KEEP)" ;;
            *) echoContent red " ---> $(t UPDATE_CORE_DL_FAIL_KEEP)" ;;
        esac
        return 1
    fi
    if [[ -d "${bak}" ]] || ! mv -f "${XRAY_BIN}" "${bak}"; then
        rm -rf "${stage}"
        echoContent red " ---> $(t UPDATE_CORE_BACKUP_FAILED "${XRAY_BIN}")"
        return 1
    fi
    exitGuardPush coreUpgradeAbort "${XRAY_BIN}"
    if ! mv -f "${stage}"/* "${XRAY_DIR}/" || [[ ! -f "${XRAY_BIN}" ]]; then
        rm -rf "${stage}"
        mv -f "${bak}" "${XRAY_BIN}"
        exitGuardPop coreUpgradeAbort "${XRAY_BIN}"
        echoContent red " ---> $(t UPDATE_CORE_EXTRACT_FAIL_KEEP)"
        return 1
    fi
    rm -rf "${stage}"
    restartXray "${XRAY_BIN}" || return 1
    rm -f "${bak}"
    # 换内核之后老写法的节点可能被拒，进菜单时没建成的订阅这里再补一次
    subscribeRebuildAfterUpgrade
}

# updateXray [VERSION] → 菜单 16 的更新与回退：说明当前版本与目标版本，确认之后交给 xrayReplaceWith。给了 VERSION 就是回退到它，
# 没给按 xrayVersionMode 取；装上的就是确认时看到的那个版本
updateXray() {
    readInstallType
    local currentVersion answer
    currentVersion="v$(${XRAY_BIN} --version | awk '{print $2}' | head -1)"
    echoContent green " ---> 当前版本:${currentVersion}"

    if [[ -n "${1:-}" ]]; then
        version=$1
    else
        version=$(resolveXrayVersion "${xrayVersionMode:-pinned}")
    fi
    if [[ -z "${version}" ]]; then
        echoContent red " ---> $(t UPDATE_CORE_VERSION_FAIL)"
        return 1
    fi
    # 17 在更老的内核上能过配置检查，带 gecko 混淆的客户端却握手不上。
    if [[ -f "${XRAY_CONF_DIR}/17_hysteria_inbounds.json" ]] && ! versionGreaterOrEqual "${version#v}" "${HYSTERIA_XRAY_MIN_VERSION}"; then
        echoContent red " ---> $(t HY2_ROLLBACK_REFUSED "${version}" "${HYSTERIA_XRAY_MIN_VERSION}")"
        return 1
    fi
    echoContent green " ---> $(t XRAY_TARGET_VERSION "${version}")"

    if [[ -n "${1:-}" ]]; then
        read -r -p "回退版本为${version}，是否继续？[y/n]:" answer
        if ! isYesInput "${answer}"; then
            echoContent green " ---> 放弃回退版本"
            return 0
        fi
    elif [[ "${version}" == "${currentVersion}" ]]; then
        read -r -p "$(t XRAY_SAME_VERSION "${version}")" answer
        if ! isYesInput "${answer}"; then
            echoContent green " ---> 放弃重新安装"
            return 0
        fi
    else
        read -r -p "$(t XRAY_SWITCH_CONFIRM "${currentVersion}" "${version}")" answer
        if ! isYesInput "${answer}"; then
            echoContent green " ---> 放弃更新"
            return 0
        fi
    fi
    xrayReplaceWith "${version}"
}

# 验证整个服务是否可用
checkGFWStatue() {
    readInstallType
    echoContent skyBlue "\n进度 $1/${totalProgress} : 验证服务启动状态"
    if [[ "${coreKind}" == "1" ]] && xrayDaemonRunning; then
        echoContent green " ---> 服务启动成功"
    elif [[ "${coreKind}" == "2" ]] && singBoxDaemonRunning; then
        echoContent green " ---> 服务启动成功"
    else
        echoContent red " ---> 服务启动失败，请检查终端是否有日志打印"
        exit 1
    fi
    bbrInstallHint
}

# ensureOpenrcNofile SERVICE → 旧版写的 OpenRC 服务脚本没提描述符上限（理由见 OPENRC_NOFILE_LINE），没有 rc_ulimit 的补上那一行，写过的不动
ensureOpenrcNofile() {
    local script="/etc/init.d/$1"
    [[ -f "${script}" ]] || return 0
    grep -F 'rc_ulimit' "${script}" >/dev/null && return 0
    # 手改过的脚本可能不以换行结尾：直接追加会粘在最后一行上，脚本语法错、服务起不来
    [[ -z "$(tail -c 1 "${script}")" ]] || printf '\n' >>"${script}"
    printf '%s\n' "${OPENRC_NOFILE_LINE}" >>"${script}"
}

# 安装alpine开机启动
installAlpineStartup() {
    local serviceName=$1
    if [[ "${serviceName}" == "sing-box" ]]; then
        cat <<EOF >"/etc/init.d/${serviceName}"
#!/sbin/openrc-run

description="sing-box service"
command="${SINGBOX_BIN}"
command_args="run -c ${SINGBOX_MERGED_CONFIG}"
command_background=true
pidfile="/var/run/sing-box.pid"
${OPENRC_NOFILE_LINE}
EOF
    elif [[ "${serviceName}" == "xray" ]]; then
        cat <<EOF >"/etc/init.d/${serviceName}"
#!/sbin/openrc-run

description="xray service"
command="${XRAY_BIN}"
command_args="run -confdir ${XRAY_CONF_DIR}"
command_background=true
pidfile="/var/run/xray.pid"
${OPENRC_NOFILE_LINE}
EOF
    fi

    chmod +x "/etc/init.d/${serviceName}"
}

# writeSingBoxSystemdUnit → 只写 sing-box 的 systemd 单元文件；enable 还是只 daemon-reload 由调用方定
writeSingBoxSystemdUnit() {
    cat <<EOF >/etc/systemd/system/sing-box.service
[Unit]
Description=Sing-Box Service
Documentation=https://sing-box.sagernet.org
After=network.target nss-lookup.target

[Service]
User=root
WorkingDirectory=/root
CapabilityBoundingSet=CAP_NET_ADMIN CAP_NET_BIND_SERVICE CAP_SYS_PTRACE CAP_DAC_READ_SEARCH
AmbientCapabilities=CAP_NET_ADMIN CAP_NET_BIND_SERVICE CAP_SYS_PTRACE CAP_DAC_READ_SEARCH
ExecStart=${SINGBOX_BIN} run -c ${SINGBOX_MERGED_CONFIG}
ExecReload=/bin/kill -HUP \$MAINPID
Restart=on-failure
RestartSec=10
LimitNPROC=infinity
LimitNOFILE=infinity

[Install]
WantedBy=multi-user.target
EOF
}

# sing-box开机自启
installSingBoxService() {
    echoContent skyBlue "\n进度  $1/${totalProgress} : 配置sing-box开机自启"
    if [[ -n $(find /bin /usr/bin -name "systemctl") && "${release}" != "alpine" ]]; then
        rm -rf /etc/systemd/system/sing-box.service
        touch /etc/systemd/system/sing-box.service
        writeSingBoxSystemdUnit
        bootStartup "sing-box.service"
    elif [[ "${release}" == "alpine" ]]; then
        installAlpineStartup "sing-box"
        bootStartup "sing-box"
    fi

    echoContent green " ---> 配置sing-box开机启动完毕"
}

# Xray开机自启
installXrayService() {
    echoContent skyBlue "\n进度  $1/${totalProgress} : 配置Xray开机自启"
    execStart="${XRAY_BIN} run -confdir ${XRAY_CONF_DIR}"
    if [[ -n $(find /bin /usr/bin -name "systemctl") ]]; then
        rm -rf /etc/systemd/system/xray.service
        touch /etc/systemd/system/xray.service
        cat <<EOF >/etc/systemd/system/xray.service
[Unit]
Description=Xray Service
Documentation=https://github.com/xtls
After=network.target nss-lookup.target
[Service]
User=root
ExecStart=${execStart}
Restart=on-failure
RestartPreventExitStatus=23
LimitNPROC=infinity
LimitNOFILE=infinity
[Install]
WantedBy=multi-user.target
EOF
        bootStartup "xray.service"
        echoContent green " ---> 配置Xray开机自启成功"
    elif [[ "${release}" == "alpine" ]]; then
        installAlpineStartup "xray"
        bootStartup "xray"
    fi
}

# handleSingBox start|stop → start 也用来重启：先合并配置，过了才停掉在跑的进程再起；失败 exit 1
handleSingBox() {
    ensureAlpineProcps
    local startResult=0
    if [[ "$1" == "start" ]]; then
        ownCoreBinary "${SINGBOX_BIN}"
        labelCoreBinary "${SINGBOX_BIN}"
        ensureOpenrcNofile sing-box
        # 先合并、后停旧进程：新配置合并不出来时，在跑的那个按原配置继续服务，不至于所有人断线
        if ! singBoxMergeConfig; then
            if singBoxDaemonRunning; then
                echoContent red " ---> $(t SINGBOX_MERGE_FAILED_KEPT)"
            else
                echoContent red " ---> sing-box 配置合并失败，无法启动服务"
            fi
            exit 1
        fi
    fi

    if [[ -f "/etc/systemd/system/sing-box.service" ]]; then
        if [[ "$1" == "start" ]]; then
            # 先确保停止旧进程
            if singBoxDaemonRunning; then
                systemctl stop sing-box.service
                # 等待进程完全退出
                local waitCount=0
                while singBoxDaemonRunning && [[ ${waitCount} -lt 10 ]]; do
                    sleep 0.5
                    ((waitCount++))
                done
            fi
            systemctl start sing-box.service || startResult=$?
        elif [[ "$1" == "stop" ]] && singBoxDaemonRunning; then
            systemctl stop sing-box.service
            # 等待进程完全退出
            local waitCount=0
            while singBoxDaemonRunning && [[ ${waitCount} -lt 10 ]]; do
                sleep 0.5
                ((waitCount++))
            done
        fi
    elif [[ -f "/etc/init.d/sing-box" ]]; then
        if [[ "$1" == "start" ]]; then
            # 先确保停止旧进程
            if singBoxDaemonRunning; then
                rc-service sing-box stop
                local waitCount=0
                while singBoxDaemonRunning && [[ ${waitCount} -lt 10 ]]; do
                    sleep 0.5
                    ((waitCount++))
                done
            else
                # 进程退出过的服务停在 crashed，不先清掉 start 只说已经起了
                rc-service sing-box zap >/dev/null 2>&1
            fi
            rc-service sing-box start || startResult=$?
        elif [[ "$1" == "stop" ]] && singBoxDaemonRunning; then
            rc-service sing-box stop
            local waitCount=0
            while singBoxDaemonRunning && [[ ${waitCount} -lt 10 ]]; do
                sleep 0.5
                ((waitCount++))
            done
        fi
    fi
    sleep 1.5

    if [[ "$1" == "start" ]]; then
        # 用 -x（comm 精确匹配）而非 -f（命令行子串）。-f "sing-box" 会误匹配
        # 命令行里含该字符串的任意进程（例如 install.sh 自己派生的 sing-box 子调用），
        # 导致 sing-box 实际未起来时误报"启动成功"。stop 路径上方已统一用 -x。
        if singBoxDaemonRunning; then
            echoContent green " ---> sing-box启动成功"
            markCoreStarted "${SINGBOX_STARTED_VERSION_FILE}"
            singBoxAutostart on
        else
            echoContent red "sing-box启动失败 (systemctl 返回码: ${startResult})"
            # 显示 systemd 服务状态以帮助诊断
            if [[ -f "/etc/systemd/system/sing-box.service" ]]; then
                echoContent yellow "\n ---> systemd 服务状态:"
                systemctl status sing-box.service --no-pager -l 2>&1 | head -20
                echoContent yellow "\n ---> 最近日志:"
                journalctl -u sing-box.service --no-pager -n 15 2>/dev/null || true
            fi
            echoContent yellow "\n请手动执行【 ${SINGBOX_BIN} run -c ${SINGBOX_MERGED_CONFIG} 】，查看详细错误日志"
            exit 1
        fi
    elif [[ "$1" == "stop" ]]; then
        if ! singBoxDaemonRunning; then
            echoContent green " ---> sing-box关闭成功"
        else
            echoContent red " ---> sing-box关闭失败"
            echoContent red "请手动执行【ps -ef|grep -v grep|grep sing-box|awk '{print \$2}'|xargs kill -9】"
            exit 1
        fi
    fi
}

# 剥离旧版 socks5_outbound.json 里的 allowInsecure（Xray-core ≥ v26.2.6 遇 true 拒绝启动）。
# 只剥字段、保留出站与分流规则——删出站会让命中规则的流量静默直连。
removeLegacyAllowInsecure() {
    local legacySocks5Outbound="${XRAY_CONF_DIR}/socks5_outbound.json"
    if [[ -f "${legacySocks5Outbound}" ]] && grep -q '"allowInsecure"' "${legacySocks5Outbound}"; then
        if jsonModifyFile "${legacySocks5Outbound}" 'del(.outbounds[]?.streamSettings.tlsSettings.allowInsecure)' false; then
            echoContent yellow " ---> $(t XRAY_ALLOWINSECURE_STRIPPED)"
        else
            echoContent yellow " ---> $(t XRAY_ALLOWINSECURE_STRIP_FAILED)"
        fi
    fi
}

# ensureXrayLogPaths → 落在 /tmp/Proxy-agent 下的日志改到 Xray 目录：别的本地账号能抢先建好那个目录读日志、放符号链接让 root
# 往任意文件追加；/tmp 开机清空后目录没了，Xray 打不开日志文件就以 23 退出，服务单元不再重试
ensureXrayLogPaths() {
    local file="${XRAY_CONF_DIR}/00_log.json" dir
    [[ -f "${file}" ]] && grep -F '"/tmp/Proxy-agent/' "${file}" >/dev/null || return 0
    dir=$(jq -n --arg d "${XRAY_DIR}/" '$d')
    if jsonModifyFile "${file}" ".log |= with_entries(if (.key == \"access\" or .key == \"error\") and (.value | type) == \"string\" and (.value | startswith(\"/tmp/Proxy-agent/\")) then .value = (${dir} + (.value | ltrimstr(\"/tmp/Proxy-agent/\"))) else . end)" false; then
        echoContent yellow " ---> $(t XRAY_LOG_MOVED "${XRAY_DIR}/")"
    fi
}

# ensureXrayAccessLog → 00_log.json 有 log 段而没写 access 的补成 "none"：缺这一项时 Xray 把每条连接（来源、目标、用户）
# 记到标准输出，systemd 下全进 journal。已经写了路径的是在「查看日志」里自己开的，不动
ensureXrayAccessLog() {
    local file="${XRAY_CONF_DIR}/00_log.json"
    [[ -f "${file}" ]] || return 0
    jq -e '(.log | type) == "object" and (.log | has("access") | not)' "${file}" >/dev/null 2>&1 || return 0
    if jsonModifyFile "${file}" '.log.access = "none"' false; then
        echoContent yellow " ---> $(t XRAY_ACCESS_LOG_OFF)"
    fi
}

# ensureXrayOcspOff → 脚本以前给证书项写的 "ocspStapling": 3600 删掉：Let's Encrypt 的证书不再带 OCSP 地址，留着就每小时往
# error.log 记一条 ignoring invalid OCSP。证书文件变了 Xray 照旧每小时重读一次。别的值是手改的，不动
ensureXrayOcspOff() {
    local file
    while IFS= read -r file; do
        jq -e '[.inbounds[]?.streamSettings.tlsSettings.certificates[]?.ocspStapling == 3600] | any' "${file}" >/dev/null 2>&1 || continue
        jsonModifyFile "${file}" '(.inbounds[]?.streamSettings.tlsSettings.certificates[]? | select(.ocspStapling == 3600)) |= del(.ocspStapling)' false
    done < <(grep -l '"ocspStapling"' "${XRAY_CONF_DIR}"/*.json 2>/dev/null)
}

# 老 Reality 配置缺 minClientVer 的补成 REALITY_MIN_CLIENT_VER，已有值不动（理由见该常量）
ensureRealityMinClientVer() {
    local file
    for file in ${XRAY_CONF_DIR}/07_VLESS_vision_reality_inbounds.json ${XRAY_CONF_DIR}/12_VLESS_XHTTP_inbounds.json; do
        [[ -f "${file}" ]] || continue
        if jq -e '[.inbounds[]? | (.streamSettings.realitySettings | type) == "object" and (.streamSettings.realitySettings | has("minClientVer") | not)] | any' "${file}" >/dev/null 2>&1; then
            if jsonModifyFile "${file}" ".inbounds |= map(if (.streamSettings.realitySettings | type) == \"object\" and (.streamSettings.realitySettings | has(\"minClientVer\") | not) then .streamSettings.realitySettings.minClientVer = \"${REALITY_MIN_CLIENT_VER}\" else . end)" false; then
                echoContent yellow " ---> $(t XRAY_REALITY_MIN_CLIENT_VER_SET "${REALITY_MIN_CLIENT_VER}")"
            fi
        fi
    done
}

# 1–4 秒的 handshake 是脚本以前随机写的，删掉回到 Xray 默认 60 秒：0 号的 TLS 握手也算在这个时限里，丢包线路上 1 秒就断；
# 连上不说话几秒就被掐，探测一下就能和 nginx 的 60 秒区分开。其他值当作手改的，不动
ensureXrayHandshakePolicy() {
    local file="${XRAY_CONF_DIR}/12_policy.json"
    [[ -f "${file}" ]] || return 0
    jq -e '.policy.levels."0".handshake | type == "number" and . >= 1 and . <= 4' "${file}" >/dev/null 2>&1 || return 0
    if jsonModifyFile "${file}" 'del(.policy.levels."0".handshake)' false; then
        echoContent yellow " ---> $(t XRAY_HANDSHAKE_POLICY_RESET)"
    fi
}

# hostHasRouteTo IP → 0=内核有到它的路由。UDP connect 不发包，Xray 探测本机网络也是这个做法
hostHasRouteTo() {
    (exec 3<>"/dev/udp/$1/53") 2>/dev/null
}

# UseIP 每次从 A + AAAA 里随机选：机器缺一个地址族时选中它就拨不通，5 次全中就断连（约 1/32）。只改恰好是 UseIP 的，手改过的值不动。
# 别改成 AsIs（绕过内置 DNS，DNS 解锁的 hosts 失效），也别用 dns.queryStrategy（WARP 隧道里的解析会一起被过滤）
ensureXrayDirectStrategy() {
    local file="${XRAY_CONF_DIR}/z_direct_outbound.json" strategy hasV4=no hasV6=no
    [[ -f "${file}" ]] || return 0
    jq -e 'any(.outbounds[]?; .tag == "z_direct_outbound" and .settings.domainStrategy == "UseIP")' "${file}" >/dev/null 2>&1 || return 0
    hostHasRouteTo 192.33.4.12 && hasV4=yes
    hostHasRouteTo 2001:500:2::c && hasV6=yes
    case "${hasV4}${hasV6}" in
        yesno) strategy=UseIPv4v6 ;;
        noyes) strategy=UseIPv6v4 ;;
        *) return 0 ;;
    esac
    if jsonModifyFile "${file}" "(.outbounds[] | select(.tag == \"z_direct_outbound\")).settings.domainStrategy = \"${strategy}\"" false; then
        echoContent yellow " ---> $(t XRAY_DIRECT_STRATEGY_SET "${strategy}")"
    fi
}

# ensureXrayDirectFinalRules → 老安装的 z_direct_outbound 补上 XRAY_DIRECT_FINAL_RULES；已经有 finalRules 的（手改过的）不动
ensureXrayDirectFinalRules() {
    local file="${XRAY_CONF_DIR}/z_direct_outbound.json"
    [[ -f "${file}" ]] || return 0
    jq -e 'any(.outbounds[]?; .tag == "z_direct_outbound" and (.settings.finalRules == null))' "${file}" >/dev/null 2>&1 || return 0
    jsonModifyFile "${file}" "(.outbounds[] | select(.tag == \"z_direct_outbound\")).settings.finalRules = ${XRAY_DIRECT_FINAL_RULES}" false
}

# nginxConfSed FILE SCRIPT → 对一份 nginx 配置跑一条 sed 脚本；nginx -t 或 reload 不过就逐字还原，文件和在跑的配置不分叉。
# nginx 没在跑就只改文件。返回 0 = 改成了
nginxConfSed() {
    local conf=$1
    cp -f "${conf}" "${conf}.fix.bak" || return 1
    if sed -i "$2" "${conf}" && nginx -t >/dev/null 2>&1 && { [[ -z $(nginxPids) ]] || nginx -s reload >/dev/null 2>&1; }; then
        rm -f "${conf}.fix.bak"
        return 0
    fi
    mv -f "${conf}.fix.bak" "${conf}"
    return 1
}

# ensureXhttpNginxXff → 旧版给 15 的 location 发 $proxy_add_x_forwarded_for：客户端自带的 XFF 排在最前，会被 Xray 当成来源。
# 换成 $remote_addr，改不成就保持原样
ensureXhttpNginxXff() {
    local conf="${nginxConfigPath}alone.conf"
    [[ -n "${nginxConfigPath}" && -f "${conf}" ]] || return 0
    grep -F 'grpc_set_header X-Forwarded-For $proxy_add_x_forwarded_for;' "${conf}" >/dev/null || return 0
    nginxConfSed "${conf}" 's/grpc_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;/grpc_set_header X-Forwarded-For $remote_addr;/'
    return 0
}

# ensureXhttpNginxUpload → 旧版给 15 写的 alone.conf 缺上传窗口的两项（理由见 xhttpTlsNginxLocation），缺哪项补哪项：
# http2_body_preread_size 补在 15 的 location 前一行（server 级），client_body_buffer_size 补在它的 grpc_pass 前一行
ensureXhttpNginxUpload() {
    local conf="${nginxConfigPath}alone.conf" pass="grpc_pass grpc://127.0.0.1:${XHTTP_TLS_LOCAL_PORT};" script=
    [[ -n "${nginxConfigPath}" && -f "${conf}" ]] || return 0
    grep -F "${pass}" "${conf}" >/dev/null || return 0
    grep -F 'http2_body_preread_size' "${conf}" >/dev/null || script+="s|^\\([[:space:]]*\\)location /[^ ]*xhttp/ {|\\1http2_body_preread_size 1m;\\n&|;"
    grep -F 'client_body_buffer_size' "${conf}" >/dev/null || script+="s|^\\([[:space:]]*\\)${pass}|\\1client_body_buffer_size 1m;\\n&|;"
    [[ -n "${script}" ]] || return 0
    nginxConfSed "${conf}" "${script}"
    return 0
}

# realityLocalDestInUse [DIR...] → 0 = DIR（不给就是两个内核的片段目录）里有 Reality 入站把握手转给本机 nginx 的 reality_dest.conf。
# 这时 nginx 必须在跑：Reality 每次握手都去连目标，回环上没人听就全失败。按 jq 的输出判：1.6 的 -e 对空文件也返回 0
realityLocalDestInUse() {
    local dir file
    [[ $# -gt 0 ]] || set -- "${XRAY_CONF_DIR}" "${SINGBOX_FRAGMENT_DIR}"
    for dir in "$@"; do
        for file in "${dir}"/*_inbounds.json; do
            [[ -f "${file}" ]] || continue
            if [[ "$(jq --arg host 127.0.0.1 --argjson port "${REALITY_LOCAL_DEST_PORT}" 'any(.inbounds[]?;
                .streamSettings.realitySettings.target? == "\($host):\($port)"
                or (.tls.reality.handshake? | .server == $host and .server_port == $port))' "${file}" 2>/dev/null)" == true ]]; then
                return 0
            fi
        done
    done
    return 1
}

# nginxConfigRequired [xray|singbox] → 0 = 盘上的配置要 nginx 在跑：sing-box 的 11、装着订阅、Xray 的 0（回落到 nginx）、Reality 目标在本机。
# 装 sing-box 的收尾传 singbox：被换掉的 Xray 要留到撤守卫，它的片段这时还在盘上，不能算进来
nginxConfigRequired() {
    [[ -f "${SINGBOX_FRAGMENT_DIR}/11_VMess_HTTPUpgrade_inbounds.json" || \
        ( -n "${nginxConfigPath}" && -f "${nginxConfigPath}subscribe.conf" ) ]] && return 0
    if [[ "${1:-}" == singbox || ( -z "${1:-}" && "${coreKind:-}" == 2 ) ]]; then
        realityLocalDestInUse "${SINGBOX_FRAGMENT_DIR}"
        return
    fi
    [[ -f "${XRAY_CONF_DIR}/02_VLESS_TCP_inbounds.json" ]] || realityLocalDestInUse
}

# realityLocalOn443 DOMAIN → 0 = 443 上有 Reality 入站（7 或 12）把握手不对的连接转给本机的 reality_dest.conf，那里应答的正是 DOMAIN：
# 浏览器开 https://DOMAIN 看到的就是这个域名的证书和伪装站
realityLocalOn443() {
    local conf="${nginxConfigPath}reality_dest.conf" file
    [[ -n "${nginxConfigPath}" && -f "${conf}" ]] || return 1
    [[ "$(awk '$1 == "server_name" { sub(/;$/, "", $2); print $2; exit }' "${conf}")" == "$1" ]] || return 1
    for file in "${XRAY_CONF_DIR}/07_VLESS_vision_reality_inbounds.json" "${XRAY_CONF_DIR}/12_VLESS_XHTTP_inbounds.json"; do
        [[ -f "${file}" ]] || continue
        if jq -e --arg t "127.0.0.1:${REALITY_LOCAL_DEST_PORT}" '.inbounds[0].port == 443 and any(.inbounds[]; .streamSettings.realitySettings.target? == $t)' "${file}" >/dev/null 2>&1; then
            return 0
        fi
    done
    return 1
}

# httpRedirectTarget DOMAIN PORT → 80 上的 301 跳到哪，PORT 是 0 的端口。0 不在 443、443 上又是目标为本机域名的 Reality 时
# 跳 https://DOMAIN（那里出的也是这个站，和普通网站一样），否则带上 0 的端口
httpRedirectTarget() {
    if [[ "$2" == "443" ]] || realityLocalOn443 "$1"; then
        echo "https://$1"
    else
        echo "https://$1:$2"
    fi
}

# ensureHttpRedirectTarget → http_redirect.conf 的跳转目标和现在的配置对不上就改过来：Reality 的目标或端口、0 的端口都会让它变，
# 还指着 443 而 443 已经不出这个域名的站时，浏览器跟过去就是证书错误。改不成就保持原样，下次启动再试
ensureHttpRedirectTarget() {
    local conf="${nginxConfigPath}http_redirect.conf" name port0 want have
    [[ -n "${nginxConfigPath}" && -f "${conf}" ]] || return 0
    name=$(awk '$1 == "server_name" { sub(/;$/, "", $2); print $2; exit }' "${conf}")
    port0=$(jq -r '.inbounds[0].port // empty' "${XRAY_CONF_DIR}/02_VLESS_TCP_inbounds.json" 2>/dev/null)
    have=$(sed -n 's/^[[:space:]]*return 301 \(.*\)\$request_uri;$/\1/p' "${conf}")
    [[ -n "${name}" && -n "${have}" && "${port0}" =~ ^[0-9]+$ ]] || return 0
    want=$(httpRedirectTarget "${name}" "${port0}")
    [[ "${have}" != "${want}" ]] || return 0
    if nginxConfSed "${conf}" "s|^\\([[:space:]]*return 301 \\).*\\(\\\$request_uri;\\)\$|\\1${want}\\2|"; then
        echoContent yellow " ---> $(t NGINX_HTTP_REDIRECT_TARGET "${want}")"
    fi
}

# ensureXrayTrustedXff → 只有 15 采信 XFF，且要 nginx 给它发的是 $remote_addr。1 / 3 经 VLESS 回落进来，回落不加 XFF，请求里有的
# 只会是客户端自己写的，采信就等于让人自报来源地址。脚本写过的 ["X-Forwarded-For"] 照此补上或删掉，别的值不动；
# 读不到 alone.conf 时 15 不动。有文件写不成返回 1
ensureXrayTrustedXff() {
    local id file want trust15= rc=0
    ensureXhttpNginxXff
    if [[ -n "${nginxConfigPath}" && -f "${nginxConfigPath}alone.conf" ]]; then
        trust15=no
        grep -F 'grpc_set_header X-Forwarded-For $remote_addr;' "${nginxConfigPath}alone.conf" >/dev/null && trust15=yes
    fi
    for id in 1 3 15; do
        file="${XRAY_CONF_DIR}/$(getProtocolConfigFileName "${id}")"
        want=no
        [[ "${id}" == 15 ]] && want=${trust15}
        [[ -f "${file}" && -n "${want}" ]] || continue
        if [[ "${want}" == yes ]]; then
            jq -e '.inbounds[0].streamSettings.sockopt.trustedXForwardedFor == null' "${file}" >/dev/null 2>&1 || continue
            jsonModifyFile "${file}" '.inbounds[0].streamSettings.sockopt.trustedXForwardedFor = ["X-Forwarded-For"]' false || rc=1
        else
            jq -e '.inbounds[0].streamSettings.sockopt.trustedXForwardedFor == ["X-Forwarded-For"]' "${file}" >/dev/null 2>&1 || continue
            jsonModifyFile "${file}" '.inbounds[0].streamSettings |= (del(.sockopt.trustedXForwardedFor) | if .sockopt == {} then del(.sockopt) else . end)' false || rc=1
        fi
    done
    return "${rc}"
}

# localBlockApiPort → 拼车统计 API 的端口（12_stats_api.json 的 api.listen），没开拼车时为空
localBlockApiPort() {
    local file="${XRAY_CONF_DIR}/12_stats_api.json"
    [[ -f "${file}" ]] || return 0
    jq -r '.api.listen // "" | if test(":[0-9]+$") then sub("^.*:"; "") else "" end' "${file}"
}

# localGlobalAddrs → 本机网卡上的全局地址（JSON 数组）。发往它们的连接经 lo 送达、绕过 INPUT 防火墙，绑 0.0.0.0 靠防火墙挡外网的服务
# 会被经代理摸到。云厂商 NAT 的公网 IP 不在网卡上，走网关回来，防火墙看得到，不用管。没有 ip 命令时是空数组，封锁少这一块而已
localGlobalAddrs() {
    { ip -o addr show scope global 2>/dev/null || true; } | awk '{ sub(/\/.*/, "", $4); print $4 }' | jq -Rsc 'split("\n") | map(select(length > 0)) | unique'
}

# ipv6Hex IP → 32 位小写十六进制（展开 ::、补齐前导零），不是恰好 8 段时返回 1
ipv6Hex() {
    local ip=${1,,} part out="" n i head=() tail=()
    if [[ "${ip}" == *::* ]]; then
        IFS=: read -r -a head <<<"${ip%%::*}"
        IFS=: read -r -a tail <<<"${ip#*::}"
        n=$((8 - ${#head[@]} - ${#tail[@]}))
        ((n >= 1)) || return 1
        for ((i = 0; i < n; i++)); do head+=(0); done
        head+=("${tail[@]}")
    else
        IFS=: read -r -a head <<<"${ip}"
    fi
    ((${#head[@]} == 8)) || return 1
    for part in "${head[@]}"; do
        [[ "${part}" =~ ^[0-9a-f]{1,4}$ ]] || return 1
        out+=$(printf '%04x' "$((16#${part}))")
    done
    echo "${out}"
}

# isLocalBlockedIP IP → 0 = sing-box 本机封锁按 IP 拒的地址：ip_is_private（私网、回环、组播、链路本地、未指定）、0.0.0.0/8、
# 阿里云元数据地址、IPv4-mapped、本机网卡地址。必须与 localBlockInject 的 $ipBlock 同一套，否则输入时放过的地址经代理照样不通
isLocalBlockedIP() {
    local ip=$1 a b c d hex="" addr
    if [[ "${ip}" =~ ^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})$ ]]; then
        a=$((10#${BASH_REMATCH[1]})) b=$((10#${BASH_REMATCH[2]})) c=$((10#${BASH_REMATCH[3]})) d=$((10#${BASH_REMATCH[4]}))
        ((a == 0 || a == 10 || a == 127 || (a >= 224 && a <= 239))) && return 0
        ((a == 169 && b == 254 || a == 172 && b >= 16 && b <= 31 || a == 192 && b == 168)) && return 0
        # 阿里云的实例元数据地址，在 CGNAT 段里、不算私网
        ((a == 100 && b == 100 && c == 100 && d == 200)) && return 0
        ip="${a}.${b}.${c}.${d}"
    elif hex=$(ipv6Hex "${ip}"); then
        [[ "${hex}" =~ ^(0{31}[01]|0{20}ffff|f[cd]|fe[89ab]|ff) ]] && return 0
    else
        return 1
    fi
    while read -r addr; do
        if [[ "${addr}" == *:* ]]; then
            [[ -n "${hex}" && "$(ipv6Hex "${addr}")" == "${hex}" ]] && return 0
        elif [[ "${addr}" == "${ip}" ]]; then
            return 0
        fi
    done < <(localGlobalAddrs | jq -r '.[]')
    return 1
}

# writeXrayRouting → Xray 启动前整份生成 09_routing.json（没变不写），手改的规则不保留。最前三条封本机与内网：统计 API 与桥端口段
# 按端口封，回环 / 私网 / 本机网卡地址按字面 IP 封，不封的话成员能经代理清零自己的用量。后面接了链式是按账号的规则加一条交给桥的兜底
# （user 正则只转义 . 和 +，Xray 静默丢弃写坏的正则）；没接只有默认规则
writeXrayRouting() {
    local routing="${XRAY_CONF_DIR}/09_routing.json" outbound="${XRAY_CONF_DIR}/local_block_tail_outbound.json"
    local outbounds apiPort hops current="" updated file addrs rules state mainland=false list=/dev/null
    [[ -d "${XRAY_CONF_DIR}" ]] || return 0
    # 文件名必须带 tail：不带的出站会被插到最前，z_direct_outbound 不在时它就成了默认出站，全部流量进黑洞
    outbounds='{"outbounds":[{"tag":"local_block","protocol":"blackhole"},{"tag":"local_pass","protocol":"freedom"}]}'
    if [[ "$(jq -c . "${outbound}" 2>/dev/null)" != "${outbounds}" ]]; then
        jsonWriteFile "${outbound}" "${outbounds}" false || return 1
    fi
    apiPort=$(localBlockApiPort) || return 1
    # dokodemo-door 入站（Reality 的 443、附加端口）经路由把连接转给 127.0.0.1 上写死的端口，用户改不了目标：先放行，不然 Reality 全断
    if ! hops=$(jq -sc '[.[] | .inbounds[]? | select(.protocol == "dokodemo-door") | .tag | select(type == "string")] | unique' "${XRAY_CONF_DIR}"/*.json 2>/dev/null); then
        for file in "${XRAY_CONF_DIR}"/*.json; do
            jq -e . "${file}" >/dev/null || echoContent red " ---> $(t XRAY_CONF_UNPARSABLE "${file}")"
        done
        return 1
    fi
    if chainXrayWired; then
        state=$(chainAccountReadState) || return 1
        rules=$(jq -cn --argjson s "${state}" '
            ([($s.accounts // {}) | to_entries[]
                | {re: ("regexp:^" + ([.key | explode[] | if . == 46 or . == 43 then [92, .] else [.] end] | add | implode) + "-[^-]*$"),
                   tag: (if .value == "direct" then "chain_direct" else "chain_proxy_" + .value end)}]
               | group_by(.tag) | map({type: "field", user: map(.re), outboundTag: .[0].tag}))
            + [{type: "field", network: "tcp,udp", outboundTag: "chain_proxy"}]') || return 1
    else
        rules='[]'
        # Xray 对指向不存在出站的规则是直接断连接：直连出站不在就不写
        if [[ -f "${XRAY_CONF_DIR}/z_direct_outbound.json" ]]; then
            rules='[{"type":"field","domain":["domain:gstatic.com","domain:googleapis.com","domain:googleapis.cn"],"outboundTag":"z_direct_outbound"}]'
        fi
    fi
    addrs=$(localGlobalAddrs)
    if [[ -f "${MAINLAND_BLOCK_FILE}" ]]; then
        mainland=true
        mainlandListReady && list=${MAINLAND_BLOCK_LIST}
    fi
    # ruleTag 各不相同、都以 local-block 开头：Xray 26.9.9 起启动时就查 ruleTag 重复，撞了直接起不来。屏蔽大陆排在本机封锁之后，域名是清单加补充名单
    # （清单走 --slurpfile：一个参数超过 128 KB 系统就拒绝执行）；放行的 Google 域名照后面的规则走：后面每条各复制一份、条件加上这些域名，排在屏蔽之前。
    # AsIs 下 geoip 只对客户端直接给的 IP 生效，与 sing-box 一侧相同
    updated=$(jq -n --arg ports "${CHAIN_BRIDGE_PORT}-${CHAIN_BRIDGE_PORT_LAST}${apiPort:+,${apiPort}}" --argjson hops "${hops}" --argjson addrs "${addrs}" --argjson rules "${rules}" \
        --argjson mainland "${mainland}" --slurpfile list "${list}" --argjson extra "${MAINLAND_BLOCK_EXTRA}" --argjson exempt "${MAINLAND_BLOCK_EXEMPT}" '
        {routing: {domainStrategy: "AsIs", rules: (
            (if ($hops | length) > 0 then [{type: "field", ruleTag: "local-block-pass", inboundTag: $hops, outboundTag: "local_pass"}] else [] end)
            + [{type: "field", ruleTag: "local-block-port", port: $ports, outboundTag: "local_block"},
               {type: "field", ruleTag: "local-block-ip", outboundTag: "local_block",
                ip: (["0.0.0.0/8", "10.0.0.0/8", "127.0.0.0/8", "100.100.100.200/32", "169.254.0.0/16", "172.16.0.0/12", "192.168.0.0/16", "224.0.0.0/4",
                     "255.255.255.255/32", "::/128", "::1/128", "fc00::/7", "fe80::/10", "ff00::/8"] + $addrs)}]
            + (if $mainland then
                   [$rules[] + {domain: [$exempt[] | "domain:" + .]}]
                   + [{type: "field", ruleTag: "local-block-mainland", outboundTag: "local_block",
                       domain: ([$list[].rules[]? | (.domain_suffix[]? | "domain:" + .), (.domain[]? | "full:" + .),
                                 (.domain_keyword[]? | "keyword:" + .), (.domain_regex[]? | "regexp:" + .)] + [$extra[] | "domain:" + .])},
                      {type: "field", ruleTag: "local-block-mainland-ip", ip: ["geoip:cn"], outboundTag: "local_block"}]
               else [] end)
            + $rules)}}') || return 1
    rm -f "${routing}.bak.chain"
    [[ -f "${routing}" ]] && current=$(jq -cS . "${routing}" 2>/dev/null)
    [[ "${current}" == "$(jq -cS . <<<"${updated}")" ]] && return 0
    jsonWriteFile "${routing}" "${updated}" false
}

# localBlockInject MERGED → sing-box 那半：同一套封锁插到路由最前（旁挂的 6 / 9 连得到 Xray 统计 API、链式出口收入口的流量，一样要封）。
# 走 direct 类出站的规则与默认出站前再插「没解析就解析、按 IP 拒」：只封字面 IP 时，解析到内网或云元数据地址的域名照通。
# 解析器照抄该出站拨号时用的（同一份缓存与地址族，不多查一次）；DNS 分流解析过的不重解析，否则分流结果被覆盖
localBlockInject() {
    local merged=$1 apiPort out
    apiPort=$(localBlockApiPort) || return 1
    out=$(jq --arg ports "${CHAIN_BRIDGE_PORT}:${CHAIN_BRIDGE_PORT_LAST}" --arg api "${apiPort}" --argjson addrs "$(localGlobalAddrs)" '
        [{ip_is_private: true, action: "reject"}, {ip_cidr: (["0.0.0.0/8", "100.100.100.200/32", "::ffff:0:0/96"] + $addrs), action: "reject"}] as $ipBlock
        | ($ipBlock + [{port_range: [$ports], action: "reject"}]
           + (if $api == "" then [] else [{port: [($api | tonumber)], action: "reject"}] end)) as $block
        | ([.outbounds[]? | select(.type == "direct") | {key: .tag, value: .domain_resolver}] | from_entries) as $direct
        | .route.default_domain_resolver as $fallback
        | {ip_cidr: ["0.0.0.0/0", "::/0"], invert: true} as $unresolved
        | def resolveFor($tag): {action: "resolve"} + (($direct[$tag] // $fallback)
            | if type == "string" then {server: .}
              elif type == "object" then with_entries(select(.key | . == "server" or . == "strategy" or . == "disable_cache" or . == "rewrite_ttl" or . == "client_subnet"))
              else {} end);
          def guard($tag): del(.action, .outbound, .override_address, .override_port, .network_strategy, .network_type, .fallback_network_type,
                .fallback_delay, .udp_disable_domain_unmapping, .udp_connect, .udp_timeout, .tls_fragment, .tls_fragment_fallback_delay, .tls_record_fragment)
            | (if . == {} then $unresolved else {type: "logical", mode: "and", rules: [$unresolved, .]} end) + resolveFor($tag);
          (.route.final // .outbounds[0].tag // "") as $final
        | .route.rules = $block
            + [(.route.rules // [])[] | (.outbound // "") as $o
               | if (.action // "route") == "route" and ($direct | has($o)) then guard($o), $ipBlock[], . else . end]
            + (if $direct | has($final) then [$unresolved + resolveFor($final)] + $ipBlock else [] end)' "${merged}") || return 1
    jsonWriteFile "${merged}" "${out}" false
}

# mainlandListFetch → 取 v2fly 最新发布的 cn 清单（dlc.dat 的纯文本版，与它逐条相同），sha256 对上、条数对上它自己写的 length、
# 每条都认得，才转成 sing-box 的规则集换进 MAINLAND_BLOCK_LIST；失败返回 1（已打印原因），原来的清单不动。走固定地址，不查 GitHub API
mainlandListFetch() {
    local base="https://github.com/v2fly/domain-list-community/releases/latest/download" name="dlc.dat_plain.yml" stage hash lines list stale=false
    [[ -f "${MAINLAND_BLOCK_FILE}" && ! -f "${MAINLAND_BLOCK_LIST}" ]] && stale=true
    stage=$(mktemp -d "${PROXY_AGENT_DIR}/mainland-list.XXXXXX") || return 1
    if ! wget -q --timeout=30 --tries=3 -O "${stage}/${name}" "${base}/${name}"; then
        rm -rf "${stage}"
        echoContent red " ---> $(t MAINLAND_LIST_DOWNLOAD_FAILED "${base}/${name}")"
        return 1
    fi
    hash=
    wget -q --timeout=30 --tries=3 -O "${stage}/${name}.sha256sum" "${base}/${name}.sha256sum" &&
        hash=$(awk 'NR == 1 {print $1}' "${stage}/${name}.sha256sum")
    if [[ ! "${hash}" =~ ^[0-9a-fA-F]{64}$ ]] || ! verifySHA256 "${stage}/${name}" "${hash}"; then
        rm -rf "${stage}"
        echoContent red " ---> $(t MAINLAND_LIST_VERIFY_FAILED)"
        return 1
    fi
    # 只取 cn 那一段。每条是带引号的 YAML 字符串（这里出现的转义与 JSON 相同），属性跟在 :@ 后面
    if ! lines=$(awk '
            /^  - name: / { name = $0; sub(/^  - name: "?/, "", name); sub(/"$/, "", name); inList = (name == "cn"); next }
            inList && /^    length: / { want = $2 }
            inList && /^      - "/ { sub(/^      - /, ""); print; got++ }
            END { if (got == 0 || got != want + 0) exit 1 }' "${stage}/${name}") \
        || ! list=$(jq -cnR '[inputs | fromjson | capture("^(?<t>domain|full|keyword|regexp):(?<v>.+?)(:@[-!@,\\w]+)?$") // error("unknown rule")]
            | reduce .[] as $r ({}; .[$r.t] += [$r.v])
            | {version: 1, rules: [{domain: .full, domain_suffix: .domain, domain_keyword: .keyword, domain_regex: .regexp} | with_entries(select(.value != null))]}' <<<"${lines}"); then
        rm -rf "${stage}"
        echoContent red " ---> $(t MAINLAND_LIST_PARSE_FAILED)"
        return 1
    fi
    rm -rf "${stage}"
    if ! jsonWriteFile "${MAINLAND_BLOCK_LIST}" "${list}" false; then
        echoContent red " ---> $(t MAINLAND_LIST_WRITE_FAILED "${MAINLAND_BLOCK_LIST}")"
        return 1
    fi
    # 开着屏蔽、清单第一次落地：在跑的内核都不是按它生成的规则（新版脚本在它到之前也可能重启过它们，只拦补充名单）。
    # 清掉启动版本标记，进菜单时 offerCoreRestart 就会问要不要重启，答 n 下次再问
    if [[ "${stale}" == true ]]; then
        rm -f "${XRAY_STARTED_VERSION_FILE}" "${SINGBOX_STARTED_VERSION_FILE}"
    fi
}

# mainlandListReady → 清单在不在。不在（开关是只用 geo 规则集的版本开的，升上来还没取到）就说一声：这次只拦补充名单与大陆 IP，
# 内核照常起。进菜单时 mainlandBlockRecover 补取
mainlandListReady() {
    [[ -f "${MAINLAND_BLOCK_LIST}" ]] && return 0
    echoContent yellow " ---> $(t MAINLAND_LIST_MISSING)"
    return 1
}

# mainlandBlockSync DIR → 合并前按开关落屏蔽大陆的规则集片段，关着就删；没变不写。清单是本地规则集（文件一换 sing-box 当场重载），
# 补充名单内联，大陆 IP 是远程的 geoip-cn（带 cache_file）。定义走片段而不在合并后注入：http_client 按内核版本的改写
# （normalizeSingBoxRuleSetHttpClient）只看片段
mainlandBlockSync() {
    local file="${1}mainland_block.json" current=/dev/null list="" fragment
    if [[ ! -f "${MAINLAND_BLOCK_FILE}" ]]; then
        rm -f "${file}"
        return 0
    fi
    [[ -f "${file}" ]] && current=${file}
    mainlandListReady && list=${MAINLAND_BLOCK_LIST}
    fragment=$(jq -cn --slurpfile old "${current}" --arg list "${list}" --argjson extra "${MAINLAND_BLOCK_EXTRA}" --argjson ip "$(multiChainRuleSetDef geoip-cn)" \
        --arg cache "${SINGBOX_CONF_DIR}/cache.db" '
        {route: {rule_set: ((if $list == "" then [] else [{tag: "mainland-site", type: "local", format: "source", path: $list}] end)
                            + [{tag: "mainland-extra", type: "inline", rules: [{domain_suffix: $extra}]}, $ip])},
         experimental: {cache_file: {enabled: true, path: $cache}}} | select(. != $old[0])') || return 1
    [[ -z "${fragment}" ]] || jsonWriteFile "${file}" "${fragment}" false
}

# mainlandBlockInject MERGED → 开着屏蔽大陆网站时，拒绝清单与补充名单里的域名（放行 MAINLAND_BLOCK_EXEMPT）与客户端直接给的大陆 IP，
# 插到路由最前。这时还没解析，geoip 只认字面 IP。链式的规则里也用到 geoip-cn 时定义有两份，按 tag 去重；清单没取到时片段里没有它
mainlandBlockInject() {
    local merged=$1 out
    [[ -f "${MAINLAND_BLOCK_FILE}" ]] || return 0
    out=$(jq --argjson exempt "${MAINLAND_BLOCK_EXEMPT}" '
        .route.rule_set = ((.route.rule_set // []) | unique_by(.tag))
        | [.route.rule_set[].tag | select(. == "mainland-site" or . == "mainland-extra")] as $sites
        | .route.rules = [{type: "logical", mode: "and", rules: [{rule_set: $sites}, {domain_suffix: $exempt, invert: true}], action: "reject"},
                          {rule_set: ["geoip-cn"], action: "reject"}] + (.route.rules // [])' "${merged}") || return 1
    jsonWriteFile "${merged}" "${out}" false
}

# mainlandBlockApply → 开关改过之后：Xray 路由重写并过 -test，sing-box 重新合并（合并自带 check），两边都过了才重载内核。
# 重载放子 shell：起不来时它 exit 1，不隔开就到不了调用方的回滚（sing-box 首次下载规则集失败就会这样）
mainlandBlockApply() {
    if [[ "${coreKind}" == "1" ]]; then
        xrayChainSync || return 1
        xrayConfigTest || return 1
    fi
    if singBoxWanted; then
        singBoxMergeConfig || return 1
    fi
    (reloadCore)
}

# mainlandBlockWrite on|off → 只改开关文件
mainlandBlockWrite() {
    if [[ "$1" == on ]]; then
        : >"${MAINLAND_BLOCK_FILE}"
    else
        rm -f "${MAINLAND_BLOCK_FILE}"
    fi
}

# mainlandBlockSave on|off → 改开关并生效；没能生效就改回原样再生效一次。打开时先取清单；sing-box 要跑时先查 geoip-cn 取得到：
# 它起步时远程规则集有一个下载不到就整个退出。生效后按开关加上或撤掉每天换清单的定时任务
mainlandBlockSave() {
    local want=$1 was=off
    [[ -f "${MAINLAND_BLOCK_FILE}" ]] && was=on
    readInstallType
    if [[ -z "${coreKind}" ]]; then
        echoContent red " ---> $(t MAINLAND_BLOCK_NO_CORE)"
        return 1
    fi
    if [[ "${want}" == on ]] && singBoxWanted && ! multiChainRuleSetsAvailable geoip-cn; then
        return 1
    fi
    sidecarReloadGuard || return 1
    if [[ "${want}" == on ]] && ! mainlandListFetch; then
        echoContent red " ---> $(t MAINLAND_BLOCK_LIST_FAILED)"
        return 1
    fi
    # 老机器的 geo 文件是装机时从别处下的、不会自己换：先换成 MetaCubeX 的最新版，两个内核按同一份大陆 IP 库拦
    if [[ "${want}" == on && "${coreKind}" == "1" ]] && ! geoFilesRefresh "${XRAY_DIR}/"; then
        echoContent red " ---> $(t MAINLAND_BLOCK_GEO_FAILED)"
        return 1
    fi
    if ! mainlandBlockWrite "${want}"; then
        echoContent red " ---> $(t MAINLAND_BLOCK_WRITE_FAILED "${MAINLAND_BLOCK_FILE}")"
        return 1
    fi
    if mainlandBlockApply; then
        if [[ "${want}" == on ]]; then
            mainlandCronSet on || echoContent yellow " ---> $(t CRON_ADD_FAILED)"
            echoContent green " ---> $(t MAINLAND_BLOCK_ENABLED)"
            echoContent yellow " ---> $(t MAINLAND_BLOCK_MEMBER_HINT)"
            # 清单每天换，sing-box 当场用上，Xray 要等重启：没开 geo 每日更新（每天重启一次 Xray）就说一声，开不开由机主定
            if [[ "${coreKind}" == "1" ]] && ! crontabHas "${PROXY_AGENT_DIR}/install.sh UpdateGeo"; then
                echoContent yellow " ---> $(t MAINLAND_BLOCK_GEO_CRON_HINT)"
            fi
        else
            mainlandCronSet off || echoContent yellow " ---> $(t CRON_REMOVE_FAILED)"
            echoContent green " ---> $(t MAINLAND_BLOCK_DISABLED)"
        fi
        return 0
    fi
    mainlandBlockWrite "${was}" && mainlandBlockApply
    echoContent red " ---> $(t MAINLAND_BLOCK_APPLY_FAILED)"
    return 1
}

# mainlandBlockMenu → 菜单 3 里的开关：说明它拦什么、对成员有什么影响，再按当前状态问开还是关
mainlandBlockMenu() {
    local answer
    echoContent skyBlue "\n$(t MAINLAND_BLOCK_TITLE)"
    echoContent red "\n=============================================================="
    echoContent yellow "$(t MAINLAND_BLOCK_INTRO)\n"
    if [[ -f "${MAINLAND_BLOCK_FILE}" ]]; then
        echoContent green "$(t MAINLAND_BLOCK_STATUS_ON)"
        read -r -p "$(t MAINLAND_BLOCK_DISABLE_PROMPT)" answer
        if isYesInput "${answer}"; then
            mainlandBlockSave off
        fi
    else
        echoContent yellow "$(t MAINLAND_BLOCK_STATUS_OFF)"
        read -r -p "$(t MAINLAND_BLOCK_ENABLE_PROMPT)" answer || return 0
        if [[ -z "${answer}" ]] || isYesInput "${answer}"; then
            mainlandBlockSave on
        fi
    fi
}

# mainlandBlockOffer → 开拼车之后问一次要不要屏蔽大陆网站，回车即开；已经开着或不在终端上不问，读不到输入不开。
# 总是返回 0：没开成的原因 mainlandBlockSave 已经打出，拼车照样算开好了
mainlandBlockOffer() {
    local answer
    [[ ! -f "${MAINLAND_BLOCK_FILE}" ]] && stdinIsTty || return 0
    echoContent yellow "\n$(t MAINLAND_BLOCK_CARPOOL_OFFER)"
    read -r -p "$(t MAINLAND_BLOCK_ENABLE_PROMPT)" answer || return 0
    if [[ -z "${answer}" ]] || isYesInput "${answer}"; then
        mainlandBlockSave on || return 0
    fi
}

# mainlandCronSet on|off → 每天 01:20 换一次清单的定时任务。排在 geo 每日更新（01:35 重启 Xray）之前，开了它的机器那次重启就用上新清单
mainlandCronSet() {
    local line=
    if [[ "$1" == on ]]; then
        line="20 1 * * * PROXY_AGENT_DIR=${PROXY_AGENT_DIR} /bin/bash ${PROXY_AGENT_DIR}/install.sh UpdateMainland >> ${PROXY_AGENT_DIR}/crontab_tls.log 2>&1"
    fi
    crontabReplace "${line}" " ${PROXY_AGENT_DIR}/install.sh UpdateMainland"
}

# mainlandBlockRecover → 开着屏蔽时进菜单补齐：没有每天换清单的定时任务就加上，没有清单（开关是只用 geo 规则集的版本开的）就取一次，
# 紧接着的 offerCoreRestart 问要不要重启。取不到的话定时任务与下次进菜单都会再取
mainlandBlockRecover() {
    [[ -f "${MAINLAND_BLOCK_FILE}" ]] || return 0
    crontabHas " ${PROXY_AGENT_DIR}/install.sh UpdateMainland" || mainlandCronSet on || echoContent yellow " ---> $(t CRON_ADD_FAILED)"
    [[ -f "${MAINLAND_BLOCK_LIST}" ]] && return 0
    echoContent yellow "\n ---> $(t MAINLAND_LIST_RECOVERING)"
    mainlandListFetch || return 0
    echoContent green " ---> $(t MAINLAND_LIST_RECOVERED)"
}

# chainInboundSourceInject MERGED → 出口或中继限了来源时，别的来源连进 chain_inbound 一律 reject，TCP / UDP 都管，不靠防火墙。
# 状态读不懂让合并失败——跳过等于对所有人放开
chainInboundSourceInject() {
    local merged=$1 allowed out
    allowed=$(chainInboundAllowedIP) || return 1
    [[ -n "${allowed}" ]] || return 0
    jq -e 'any(.inbounds[]?; .tag == "chain_inbound")' "${merged}" >/dev/null || return 0
    out=$(jq --arg ip "${allowed}" '.route.rules = [{type: "logical", mode: "and",
        rules: [{inbound: ["chain_inbound"]}, {source_ip_cidr: [$ip], invert: true}], action: "reject"}] + (.route.rules // [])' "${merged}") || return 1
    jsonWriteFile "${merged}" "${out}" false
}

# defaultDomainResolverInject MERGED → 有两个以上 DNS server 又没定 default_domain_resolver 时指向 local（没有就补一个）：
# sing-box 1.13 起出站拨域名找不到解析器就拒绝启动。已有的值不碰，链式写的 google 靠这一条保住
defaultDomainResolverInject() {
    local merged=$1 out
    out=$(jq 'if ((.dns.servers // []) | length) > 1 and .route.default_domain_resolver == null
        then (if any(.dns.servers[]; .tag == "local") then . else .dns.servers += [{type: "local", tag: "local"}] end)
            | .route.default_domain_resolver = "local"
        else . end' "${merged}") || return 1
    jsonWriteFile "${merged}" "${out}" false
}

# singBoxDaemonPid → sing-box 服务的进程号。只认以 `<二进制> run -c <合并配置>` 开头的命令行：按名字认会把同机别的 sing-box
# （客户端、第二个实例）当成服务，不锚行首会把含这串的 bash -c、grep 算进来——停止报失败退出、服务停着不再拉起
singBoxDaemonPid() {
    pgrep -f "^${SINGBOX_BIN} run -c ${SINGBOX_MERGED_CONFIG}"
}

singBoxDaemonRunning() {
    [[ -n $(singBoxDaemonPid) ]]
}

# xrayDaemonPid → Xray 服务进程的 PID。只认服务那条 `run -confdir` 命令行：拼车统计的 `xray api statsquery`、配置检查的
# `xray run -test` 也含 xray/xray，算进来启动被跳过、停止报失败。模式里的 [x] 不能去掉：另一个脚本进程（定时任务）同时在判时，
# 两边的 pgrep 会在对方的命令行里认出这串，都以为 Xray 在跑，各自报停止失败退出，Xray 就一直停着
xrayDaemonPid() {
    pgrep -f "xray/[x]ray run -confdir"
}

xrayDaemonRunning() {
    [[ -n $(xrayDaemonPid) ]]
}

# markCoreStarted FILE → 记下这次起内核的脚本版本，入口靠它认出在跑的内核还没用上本版的启动前修正
markCoreStarted() {
    if ! printf '%s\n' "${SCRIPT_VERSION}" >"$1"; then
        echoContent yellow " ---> $(t CORE_STARTED_MARK_FAILED "$1")"
    fi
}

# coresStartedByOtherVersion → 在跑、却不是本版脚本起的内核名，一行一个。启动前修正只在脚本起内核时跑：
# 自更新不重启内核，开机与崩溃后 systemd 拉起读的都是上次脚本写下的配置
coresStartedByOtherVersion() {
    if xrayDaemonRunning && [[ "$(cat "${XRAY_STARTED_VERSION_FILE}" 2>/dev/null)" != "${SCRIPT_VERSION}" ]]; then
        echo Xray
    fi
    if singBoxDaemonRunning && [[ "$(cat "${SINGBOX_STARTED_VERSION_FILE}" 2>/dev/null)" != "${SCRIPT_VERSION}" ]]; then
        echo sing-box
    fi
}

# stdinIsTty → 0=标准输入是终端。要人逐项确认的操作只在终端上问，管道喂进来的输入不能被这些提问吃掉
stdinIsTty() {
    [[ -t 0 ]]
}

# offerCoreRestart → 菜单入口：有内核不是本版脚本起的，就说明并问要不要重启，回车即重启；不是终端只提示
offerCoreRestart() {
    local stale answer
    isDryRun && return 0
    stale=$(coresStartedByOtherVersion)
    [[ -n "${stale}" ]] || return 0
    echoContent yellow "\n ---> $(t CORE_RESTART_PENDING "${stale//$'\n'/ \/ }" "${SCRIPT_VERSION}")"
    if ! stdinIsTty; then
        echoContent yellow " ---> $(t CORE_RESTART_PENDING_HINT)"
        return 0
    fi
    read -r -p "$(t CORE_RESTART_PROMPT)" answer
    if [[ -z "${answer}" ]] || isYesInput "${answer}"; then
        reloadCore
    fi
}

# 操作xray
handleXray() {
    local startResult=0 started=

    if [[ "$1" == "start" ]]; then
        ownCoreBinary "${XRAY_BIN}"
        labelCoreBinary "${XRAY_BIN}"
        ensureOpenrcNofile xray
        removeLegacyAllowInsecure
        ensureXrayLogPaths
        ensureXrayAccessLog
        ensureXrayOcspOff
        ensureRealityMinClientVer
        ensureXrayHandshakePolicy
        ensureXrayDirectStrategy
        ensureXrayDirectFinalRules
        ensureXrayTrustedXff
        ensureXhttpNginxUpload
        ensureHttpRedirectTarget
        ensureCorePortTargets || echoContent yellow " ---> $(t CORE_PORT_TARGET_FAILED)"
        ensureCarpoolXray
        # 旧入口状态先转成现在的形状、旧分流工具的文件删掉，改了就把 sing-box 一起重启：下面写的 Xray 路由要和它的路由成对生效
        local chainEntryMigrated=false legacyRoutingCleared=false
        if ! migrateChainEntryState || ! legacyRoutingClear; then
            exit 1
        fi
        if [[ "${chainEntryMigrated}" == "true" || "${legacyRoutingCleared}" == "true" ]] && singBoxDaemonRunning; then
            handleSingBox start
        fi
        # 路由每次启动前从状态整份生成；接了链式的连桥的出站一起，写不出来就不启动：不然指定了出口的人静默走本机直连
        if ! xrayChainSync; then
            local message=XRAY_LOCAL_BLOCK_FAILED
            chainXrayWired && message=XRAY_CHAIN_ROUTING_FAILED
            echoContent red " ---> $(t "${message}" "${XRAY_CONF_DIR}/09_routing.json")"
            exit 1
        fi
    elif [[ "$1" == "stop" ]]; then
        carpoolCollectBeforeStop
    fi

    # 进程不在时先清服务状态再起：systemd 连崩几次就拒绝再起，OpenRC 停在 crashed、start 只说已经起了
    if [[ -n $(find /bin /usr/bin -name "systemctl") ]] && [[ -n $(find /etc/systemd/system/ -name "xray.service") ]]; then
        if ! xrayDaemonRunning && [[ "$1" == "start" ]]; then
            started=1
            systemctl reset-failed xray.service >/dev/null 2>&1
            systemctl start xray.service || startResult=$?
        elif xrayDaemonRunning && [[ "$1" == "stop" ]]; then
            systemctl stop xray.service
        fi
    elif [[ -f "/etc/init.d/xray" ]]; then
        if ! xrayDaemonRunning && [[ "$1" == "start" ]]; then
            started=1
            rc-service xray zap >/dev/null 2>&1
            rc-service xray start || startResult=$?
        elif xrayDaemonRunning && [[ "$1" == "stop" ]]; then
            rc-service xray stop
        fi
    fi

    sleep 1.5

    if [[ "$1" == "start" ]]; then
        if xrayDaemonRunning; then
            echoContent green " ---> Xray启动成功"
            # 已经在跑时进程没换，刚写下的启动前修正它没读到
            if [[ -n "${started}" ]]; then
                markCoreStarted "${XRAY_STARTED_VERSION_FILE}"
            fi
        else
            echoContent red "Xray启动失败 (systemctl 返回码: ${startResult})"
            # 显示 systemd 服务状态以帮助诊断
            if [[ -f "/etc/systemd/system/xray.service" ]]; then
                echoContent yellow "\n ---> systemd 服务状态:"
                systemctl status xray.service --no-pager -l 2>&1 | head -20
                echoContent yellow "\n ---> 最近日志:"
                journalctl -u xray.service --no-pager -n 15 2>/dev/null || true
            fi
            echoContent yellow "\n请手动执行【${XRAY_BIN} -confdir ${XRAY_CONF_DIR}】查看详细错误日志"
            exit 1
        fi
    elif [[ "$1" == "stop" ]]; then
        if ! xrayDaemonRunning; then
            echoContent green " ---> Xray关闭成功"
        else
            echoContent red "Xray关闭失败"
            echoContent red "请手动执行【ps -ef|grep -v grep|grep xray|awk '{print \$2}'|xargs kill -9】"
            exit 1
        fi
    fi
}

# 读取 currentClients 数组并重新映射到目标协议格式，可选追加一个新用户。
# 全量走 jq --arg/--argjson 参数化（§11.3）。
initXrayClients() {
    local type=",$1,"
    local newUUID="$2"
    local newEmail="$3"

    if [[ -n "${newUUID}" ]]; then
        currentClients=$(echo "${currentClients}" | jq \
            --arg id "${newUUID}" \
            --arg email "${newEmail}-VLESS_TCP/TLS_Vision" \
            '. += [{id: $id, flow: "xtls-rprx-vision", email: $email}]')
    fi

    local users="[]"
    local user uuid email
    while read -r user; do
        # 从 sing-box 内核换过来时名单是它那边的形状：trojan / hysteria2 / anytls / naive 的凭据在 password，naive 的名字在 username
        uuid=$(echo "${user}" | jq -r '.id // .uuid // .password')
        email=$(echo "${user}" | jq -r '.email // .name // .username')
        # 只剥最后一段 "-协议后缀"（后缀不含连字符）。按第一个连字符切会把含连字符的
        # 用户名与默认 email（完整 UUID）截断成第一段，每次 remap 都改写存量用户身份
        email="${email%-*}"

        # VLESS+TCP+Vision (id 0)
        if [[ "${type}" == *",0,"* ]]; then
            users=$(echo "${users}" | jq \
                --arg id "${uuid}" \
                --arg email "${email}-VLESS_TCP/TLS_Vision" \
                '. += [{id: $id, flow: "xtls-rprx-vision", email: $email}]')
        fi
        # VLESS WS (id 1)
        if [[ "${type}" == *",1,"* ]]; then
            users=$(echo "${users}" | jq \
                --arg id "${uuid}" \
                --arg email "${email}-VLESS_WS" \
                '. += [{id: $id, email: $email}]')
        fi
        # VLESS XHTTP (id 12)
        if [[ "${type}" == *",12,"* ]]; then
            users=$(echo "${users}" | jq \
                --arg id "${uuid}" \
                --arg email "${email}-VLESS_Reality_XHTTP" \
                '. += [{id: $id, email: $email}]')
        fi
        # VLESS XHTTP TLS (id 15)
        if [[ "${type}" == *",15,"* ]]; then
            users=$(echo "${users}" | jq \
                --arg id "${uuid}" \
                --arg email "${email}-VLESS_XHTTP_TLS" \
                '. += [{id: $id, email: $email}]')
        fi
        # VMess WS (id 3)
        if [[ "${type}" == *",3,"* ]]; then
            users=$(echo "${users}" | jq \
                --arg id "${uuid}" \
                --arg email "${email}-VMess_WS" \
                '. += [{id: $id, email: $email, alterId: 0}]')
        fi
        # Trojan TCP (id 4)
        if [[ "${type}" == *",4,"* ]]; then
            users=$(echo "${users}" | jq \
                --arg password "${uuid}" \
                --arg email "${email}-trojan_tcp" \
                '. += [{password: $password, email: $email}]')
        fi
        # Hysteria2 (id 6) -- 历史上 Xray 路径也写过这个分支，保留原 schema
        if [[ "${type}" == *",6,"* ]]; then
            users=$(echo "${users}" | jq \
                --arg password "${uuid}" \
                --arg name "${email}-singbox_hysteria2" \
                '. += [{password: $password, name: $name}]')
        fi
        # VLESS Reality Vision (id 7)
        if [[ "${type}" == *",7,"* ]]; then
            users=$(echo "${users}" | jq \
                --arg id "${uuid}" \
                --arg email "${email}-vless_reality_vision" \
                '. += [{id: $id, email: $email, flow: "xtls-rprx-vision"}]')
        fi
        # Hysteria2 (id 17)：Xray 的 hysteria 入站，凭据字段是 auth
        if [[ "${type}" == *",17,"* ]]; then
            users=$(echo "${users}" | jq \
                --arg auth "${uuid}" \
                --arg email "${email}-xray_hysteria2" \
                '. += [{auth: $auth, email: $email}]')
        fi
        # TUIC (id 9) -- Xray 路径与 sing-box 共用 currentClients，保留原 schema
        if [[ "${type}" == *",9,"* ]]; then
            users=$(echo "${users}" | jq \
                --arg uuid "${uuid}" \
                --arg name "${email}-singbox_tuic" \
                '. += [{uuid: $uuid, password: $uuid, name: $name}]')
        fi
    done < <(echo "${currentClients}" | jq -c '.[]')
    echo "${users}"
}
# 把 currentClients 重映射到目标协议的用户字段格式，可选追加一个新用户。
# jq 一律 --arg/--argjson，不做字符串拼接。协议 8（VLESS Reality gRPC）不实现。
initSingBoxClients() {
    local type=",$1,"
    local newUUID="$2"
    local newName="$3"

    if [[ -n "${newUUID}" ]]; then
        currentClients=$(echo "${currentClients}" | jq \
            --arg uuid "${newUUID}" \
            --arg name "${newName}-VLESS_TCP/TLS_Vision" \
            '. += [{uuid: $uuid, flow: "xtls-rprx-vision", name: $name}]')
    fi

    local users="[]"
    local user uuid name
    while read -r user; do
        uuid=$(echo "${user}" | jq -r '.uuid // .id // .password')
        name=$(echo "${user}" | jq -r '.name // .email // .username')
        # 同 initXrayClients：只剥最后一段协议后缀，不能按第一个连字符截断
        name="${name%-*}"

        # VLESS+TCP+Vision (id 0)
        if [[ "${type}" == *",0,"* ]]; then
            users=$(echo "${users}" | jq \
                --arg uuid "${uuid}" \
                --arg name "${name}-VLESS_TCP/TLS_Vision" \
                '. += [{uuid: $uuid, flow: "xtls-rprx-vision", name: $name}]')
        fi
        # VLESS WS (id 1)
        if [[ "${type}" == *",1,"* ]]; then
            users=$(echo "${users}" | jq \
                --arg uuid "${uuid}" \
                --arg name "${name}-VLESS_WS" \
                '. += [{uuid: $uuid, name: $name}]')
        fi
        # VMess WS (id 3)
        if [[ "${type}" == *",3,"* ]]; then
            users=$(echo "${users}" | jq \
                --arg uuid "${uuid}" \
                --arg name "${name}-VMess_WS" \
                '. += [{uuid: $uuid, name: $name, alterId: 0}]')
        fi
        # Trojan TCP (id 4)
        if [[ "${type}" == *",4,"* ]]; then
            users=$(echo "${users}" | jq \
                --arg password "${uuid}" \
                --arg name "${name}-Trojan_TCP" \
                '. += [{password: $password, name: $name}]')
        fi
        # Hysteria2 (id 6)
        if [[ "${type}" == *",6,"* ]]; then
            users=$(echo "${users}" | jq \
                --arg password "${uuid}" \
                --arg name "${name}-singbox_hysteria2" \
                '. += [{password: $password, name: $name}]')
        fi
        # VLESS Reality Vision (id 7)
        if [[ "${type}" == *",7,"* ]]; then
            users=$(echo "${users}" | jq \
                --arg uuid "${uuid}" \
                --arg name "${name}-VLESS_Reality_Vision" \
                '. += [{uuid: $uuid, flow: "xtls-rprx-vision", name: $name}]')
        fi
        # TUIC (id 9)
        if [[ "${type}" == *",9,"* ]]; then
            users=$(echo "${users}" | jq \
                --arg uuid "${uuid}" \
                --arg name "${name}-singbox_tuic" \
                '. += [{uuid: $uuid, password: $uuid, name: $name}]')
        fi
        # NaiveProxy (id 10) -- 使用 username 字段（sing-box docs 与其他协议不同）
        if [[ "${type}" == *",10,"* ]]; then
            users=$(echo "${users}" | jq \
                --arg password "${uuid}" \
                --arg username "${name}-singbox_naive" \
                '. += [{password: $password, username: $username}]')
        fi
        # VMess HTTPUpgrade (id 11)
        if [[ "${type}" == *",11,"* ]]; then
            users=$(echo "${users}" | jq \
                --arg uuid "${uuid}" \
                --arg name "${name}-VMess_HTTPUpgrade" \
                '. += [{uuid: $uuid, name: $name, alterId: 0}]')
        fi
        # AnyTLS (id 13)
        if [[ "${type}" == *",13,"* ]]; then
            users=$(echo "${users}" | jq \
                --arg password "${uuid}" \
                --arg name "${name}-anytls" \
                '. += [{password: $password, name: $name}]')
        fi
        # SS2022 (id 14) 的 uPSK 长度必须等于方法密钥长度（SIP022）：128-gcm=16B，其余 32B，
        # 否则 sing-box check 报 bad user PSK length。方法优先取全局，否则从现有 inbound 读。
        if [[ "${type}" == *",14,"* ]]; then
            local ss2022Method14="${ss2022Method:-}"
            if [[ -z "${ss2022Method14}" && -f "${singBoxConfigPath}14_ss2022_inbounds.json" ]]; then
                ss2022Method14=$(jq -r '.inbounds[0].method' "${singBoxConfigPath}14_ss2022_inbounds.json")
            fi
            local ss2022UserKeyLen=16
            if [[ "${ss2022Method14}" == "2022-blake3-aes-256-gcm" || "${ss2022Method14}" == "2022-blake3-chacha20-poly1305" ]]; then
                ss2022UserKeyLen=32
            fi
            local ss2022UserKey
            # currentClients 来自 ss2022 inbound 时 password 已是派生 uPSK（16B→22 字符+"=="、32B→43 字符+"="；
            # UUID 恒 36 位含连字符不会误中），二次派生会静默改写全部存量用户密码
            if [[ "${uuid}" =~ ^[A-Za-z0-9+/]{22}==$ || "${uuid}" =~ ^[A-Za-z0-9+/]{43}=$ ]]; then
                ss2022UserKey="${uuid}"
            else
                # 文件里还是旧派生（UUID 截断）的存量用户沿用，免得所有人重新导入；新账号与换过 UUID 的用哈希
                ss2022UserKey=$(echo -n "${uuid}" | head -c "${ss2022UserKeyLen}" | base64)
                if ! jq -e --arg p "${ss2022UserKey}" 'any(.inbounds[0].users[]?; .password == $p)' \
                    "${SINGBOX_FRAGMENT_DIR}/14_ss2022_inbounds.json" >/dev/null 2>&1; then
                    ss2022UserKey=$(ssUserKey "${uuid}" "${ss2022UserKeyLen}")
                fi
            fi
            users=$(echo "${users}" | jq \
                --arg password "${ss2022UserKey}" \
                --arg name "${name}-SS2022" \
                '. += [{password: $password, name: $name}]')
        fi
        # ShadowTLS (id 16) 外层：密码就是 UUID，内层 uPSK 由 shadowTlsWithInnerUsers 派生
        if [[ "${type}" == *",16,"* ]]; then
            users=$(echo "${users}" | jq \
                --arg password "${uuid}" \
                --arg name "${name}-ShadowTLS" \
                '. += [{password: $password, name: $name}]')
        fi
        # SOCKS5 内部 inbound (id 20) -- {username, password}，无 name 字段
        if [[ "${type}" == *",20,"* ]]; then
            users=$(echo "${users}" | jq \
                --arg username "${uuid}" \
                --arg password "${uuid}" \
                '. += [{username: $username, password: $password}]')
        fi
    done < <(echo "${currentClients}" | jq -c '.[]')
    echo "${users}"
}

# initHysteria2Network [xray] → 问拥塞控制与混淆。BBR 时 hysteria2ClientDownloadSpeed / UploadSpeed 为空，
# 不混淆时 hysteria2ObfsType / hysteria2ObfsPassword 为空；gecko 要 sing-box ≥ 1.14，低于它不给选，xray（17）的最低内核都带
initHysteria2Network() {
    local choice= gecko= keptObfsType=${hysteria2ObfsType:-} keptObfsPassword=${hysteria2ObfsPassword:-}
    hysteria2ClientDownloadSpeed=
    hysteria2ClientUploadSpeed=
    hysteria2ObfsType=
    hysteria2ObfsPassword=

    echoContent yellow "$(t HY2_CC_MENU)"
    read -r -p "$(t HY2_SELECT_DEFAULT_1)" choice
    if [[ "${choice}" == "2" ]]; then
        readHysteria2Speed "$(t HY2_SPEED_DOWN 100)" hysteria2ClientDownloadSpeed 100
        readHysteria2Speed "$(t HY2_SPEED_UP 50)" hysteria2ClientUploadSpeed 50
        echoContent green " ---> $(t HY2_BRUTAL_SET "${hysteria2ClientDownloadSpeed}" "${hysteria2ClientUploadSpeed}")"
    else
        echoContent green " ---> BBR"
    fi

    if [[ "${1:-}" == "xray" ]] || versionGreaterOrEqual "$(singBoxInstalledVersion)" 1.14.0; then
        gecko=true
    fi
    echoContent yellow "$(t HY2_OBFS_MENU)"
    if [[ -n "${gecko}" ]]; then
        echoContent yellow "$(t HY2_OBFS_GECKO)"
    fi
    # gecko 沿用不到认不得它的内核上：片段照样写得出，合并却过不了，换内核的那一步已经把另一个删了，两个都起不来
    if [[ "${keptObfsType}" == "gecko" && -z "${gecko}" ]]; then
        echoContent yellow " ---> $(t HY2_OBFS_GECKO_DROPPED)"
        keptObfsType=
    fi
    # 重装时原来开着混淆：回车沿用。回车算关闭的话，一路回车就让拿着分享链接的客户端全断
    if [[ -n "${keptObfsType}" && -n "${keptObfsPassword}" ]]; then
        read -r -p "$(t HY2_OBFS_KEEP_PROMPT "${keptObfsType}")" choice
        if [[ -z "${choice}" ]]; then
            hysteria2ObfsType=${keptObfsType}
            hysteria2ObfsPassword=${keptObfsPassword}
            echoContent green " ---> obfs: ${hysteria2ObfsType}"
            return 0
        fi
    else
        read -r -p "$(t HY2_SELECT_DEFAULT_1)" choice
    fi
    case "${choice}" in
    2) hysteria2ObfsType=salamander ;;
    3) [[ -n "${gecko}" ]] && hysteria2ObfsType=gecko ;;
    esac
    if [[ -z "${hysteria2ObfsType}" ]]; then
        echoContent green " ---> $(t HY2_OBFS_OFF)"
        return 0
    fi
    # 只收 URL 不保留字符：密码要原样进 hysteria2:// 链接与 clashMeta 的 YAML，别的字符会把两者写坏
    while true; do
        read -r -p "$(t HY2_OBFS_PASSWORD)" hysteria2ObfsPassword
        if [[ -z "${hysteria2ObfsPassword}" ]]; then
            hysteria2ObfsPassword=$(od -An -N16 -tx1 /dev/urandom | tr -d ' \n')
        fi
        if [[ "${hysteria2ObfsPassword}" =~ ^[A-Za-z0-9._~-]{1,128}$ ]]; then
            break
        fi
        echoContent red " ---> $(t HY2_OBFS_PASSWORD_INVALID)"
    done
    echoContent green " ---> obfs: ${hysteria2ObfsType}"
}

# readHysteria2Speed PROMPT OUT_VAR DEFAULT → 读 1-999999 的整数（Mbps）写进 OUT_VAR，回车取 DEFAULT，输错重问
readHysteria2Speed() {
    local -n __rhs_out="$2"
    local input
    while true; do
        read -r -p "$1" input
        input=${input:-$3}
        if [[ "${input}" =~ ^[1-9][0-9]{0,5}$ ]]; then
            __rhs_out=${input}
            return 0
        fi
        echoContent red " ---> $(t HY2_SPEED_INVALID)"
    done
}

# hysteria2InboundJson PORT USERS_JSON SNI UP DOWN OBFS_TYPE OBFS_PASSWORD SITE_DIR → 06 片段的完整 JSON
# UP / DOWN 是服务端的 up_mbps / down_mbps，留空即 BBR，并用 ignore_client_bandwidth 让客户端也走 BBR；
# OBFS_TYPE 空 = 不混淆；SITE_DIR 空 = 不配 masquerade，未认证的 HTTP/3 请求得到内核自带的 404
hysteria2InboundJson() {
    jq -n --argjson port "$1" --argjson users "$2" --arg sni "$3" --arg up "$4" --arg down "$5" \
        --arg obfsType "$6" --arg obfsPassword "$7" --arg site "$8" \
        --arg cert "${TLS_DIR}/$3.crt" --arg keyFile "${TLS_DIR}/$3.key" '
        {type: "hysteria2", tag: "hysteria2-in", listen: "::", listen_port: $port, users: $users}
        + (if $up == "" then {ignore_client_bandwidth: true}
           else {up_mbps: ($up | tonumber), down_mbps: ($down | tonumber), ignore_client_bandwidth: false} end)
        + (if $obfsType == "" then {} else {obfs: {type: $obfsType, password: $obfsPassword}} end)
        + (if $site == "" then {} else {masquerade: {type: "file", directory: $site}} end)
        + {tls: {enabled: true, server_name: $sni, alpn: ["h3"], certificate_path: $cert, key_path: $keyFile}}
        | {inbounds: [.]}'
}

# hysteriaXrayInboundJson PORT CLIENTS_JSON SNI UP DOWN OBFS_TYPE OBFS_PASSWORD SITE_DIR → 17 的完整 JSON，参数同 hysteria2InboundJson。
# Brutal 两个方向都要写，只写一个时 Xray 不认客户端报的带宽；gecko 是 salamander 加 packetSize，与 sing-box、mihomo 的 gecko 互通
hysteriaXrayInboundJson() {
    jq -n --argjson port "$1" --argjson clients "$2" --arg up "$4" --arg down "$5" \
        --arg obfsType "$6" --arg obfsPassword "$7" --arg site "$8" \
        --arg cert "${TLS_DIR}/$3.crt" --arg keyFile "${TLS_DIR}/$3.key" '
        (if $up == "" then {congestion: "bbr"}
         else {congestion: "brutal", brutalUp: "\($up) mbps", brutalDown: "\($down) mbps"} end) as $quic
        | (if $obfsType == "" then {}
           else {udp: [{type: "salamander", settings: ({password: $obfsPassword}
               + (if $obfsType == "gecko" then {packetSize: "512-1200"} else {} end))}]} end) as $obfs
        | {inbounds: [{tag: "hysteria-in", listen: "0.0.0.0", port: $port, protocol: "hysteria",
            settings: {version: 2, clients: $clients},
            streamSettings: {network: "hysteria", security: "tls",
                tlsSettings: {alpn: ["h3"], certificates: [{certificateFile: $cert, keyFile: $keyFile}]},
                hysteriaSettings: ({version: 2, udpIdleTimeout: 60}
                    + (if $site == "" then {} else {masquerade: {type: "file", dir: $site}} end)),
                finalmask: ($obfs + {quicParams: $quic})},
            sniffing: {enabled: true, destOverride: ["http", "tls", "quic"]}}]}'
}

# initSS2022Config KEEP → 初始化 Shadowsocks 2022 配置；KEEP 同 portsTakenFor，是这次安装留下的协议
initSS2022Config() {
    local taken ownPort=
    # 读取现有配置
    if [[ -f "${singBoxConfigPath}14_ss2022_inbounds.json" ]]; then
        ss2022Port=$(jq -r '.inbounds[0].listen_port' "${singBoxConfigPath}14_ss2022_inbounds.json")
        ownPort=${ss2022Port}
        ss2022ServerKey=$(jq -r '.inbounds[0].password' "${singBoxConfigPath}14_ss2022_inbounds.json")
        ss2022Method=$(jq -r '.inbounds[0].method' "${singBoxConfigPath}14_ss2022_inbounds.json")
    fi

    if [[ -n "${ss2022Port}" ]]; then
        read -r -p "读取到上次安装时的端口 ${ss2022Port}，是否使用？[y/n]:" historySS2022PortStatus
        if ! isYesInput "${historySS2022PortStatus}"; then
            ss2022Port=
            ss2022ServerKey=
        fi
    fi

    if [[ -z "${ss2022Port}" ]]; then
        echoContent yellow "请输入Shadowsocks 2022端口[回车随机10000-30000]"
        # 回车随机；非法或已被占着就重问、不退出：安装走到这里时服务已停，退出会把整机留在断线状态。
        # 配置里的端口也要查：这次安装里别的协议刚选走的还没人听，同一个端口写进两个入站 sing-box 起不来
        local freePort
        taken=$(portsTakenFor 14 "${SINGBOX_FRAGMENT_DIR}" "${1:-}" "")
        while :; do
            freePort=$(randomFreePort 10000 30000)
            if readValidPort "端口:" ss2022Port "${freePort}" && portAvailable "${ss2022Port}" both "${ownPort}"; then
                portListed "${ss2022Port}" "${taken}" || break
                echoContent yellow " ---> $(t PORT_TAKEN "${ss2022Port}")"
            fi
        done
        echoContent green "\n ---> 端口: ${ss2022Port}"
    fi
    # TCP、UDP 都监听，两个都要放行：漏了防火墙直接拒连
    allowPort "${ss2022Port}"
    allowPort "${ss2022Port}" udp

    # 选择加密方式
    if [[ -z "${ss2022Method}" ]]; then
        echoContent yellow "\n请选择加密方式:"
        echoContent yellow "1.2022-blake3-aes-128-gcm [推荐，密钥较短]"
        echoContent yellow "2.2022-blake3-aes-256-gcm"
        echoContent yellow "3.2022-blake3-chacha20-poly1305"
        read -r -p "请选择[默认1]:" ss2022MethodChoice
        case ${ss2022MethodChoice} in
        2)
            ss2022Method="2022-blake3-aes-256-gcm"
            ss2022KeyLen=32
            ;;
        3)
            ss2022Method="2022-blake3-chacha20-poly1305"
            ss2022KeyLen=32
            ;;
        *)
            ss2022Method="2022-blake3-aes-128-gcm"
            ss2022KeyLen=16
            ;;
        esac
        echoContent green "\n ---> 加密方式: ${ss2022Method}"
    else
        if [[ "${ss2022Method}" == "2022-blake3-aes-128-gcm" ]]; then
            ss2022KeyLen=16
        else
            ss2022KeyLen=32
        fi
    fi

    # 生成服务器密钥
    if [[ -z "${ss2022ServerKey}" ]]; then
        ss2022ServerKey=$(openssl rand -base64 ${ss2022KeyLen})
        echoContent green " ---> 服务器密钥已自动生成"
    fi
}

# ssUserKey PASSWORD [BYTES] → SS2022 的 uPSK：PASSWORD 的 SHA-256 取前 BYTES（默认 16）字节再 base64。
# 不能截断 UUID：前 16 个字符只有约 52 比特，路径上抓到一条连接就能离线试
ssUserKey() {
    printf '%s' "$1" | openssl dgst -sha256 -binary | head -c "${2:-16}" | base64
}

# shadowTlsWithInnerUsers CONFIG_JSON → 内层 users 按外层重写：名字相同，uPSK 由外层密码派生。
# auth_user 只认内层用户名，内层单密钥时按账号选出口静默失效；两层都按人发，删人也是两层都没了
shadowTlsWithInnerUsers() {
    local inner='[]' name password
    while IFS=$'\t' read -r name password; do
        inner=$(jq -c --arg n "${name}" --arg p "$(ssUserKey "${password}")" '. + [{name: $n, password: $p}]' <<<"${inner}") || return 1
    done < <(jq -r '.inbounds[0].users[] | [.name, .password] | @tsv' <<<"$1")
    jq --argjson inner "${inner}" '.inbounds[1].users = $inner' <<<"$1"
}

# shadowTlsInbound PORT TARGET SERVER_KEY USERS_JSON → 16 的配置（内层 users 待填）。内层只听回环、不开 UDP：
# ShadowTLS 只有 TCP，UDP 靠客户端的 multiplex 走同一条连接，所以 multiplex 不能关
shadowTlsInbound() {
    jq -n --argjson port "$1" --arg target "$2" --arg key "$3" --argjson users "$4" '{inbounds: [
        {type: "shadowtls", listen: "::", tag: "shadowtls-in", listen_port: $port, detour: "shadowtls-ss-in", version: 3, users: $users,
         handshake: {server: $target, server_port: 443, domain_resolver: "local"}, strict_mode: true},
        {type: "shadowsocks", tag: "shadowtls-ss-in", listen: "127.0.0.1", network: "tcp", method: "2022-blake3-aes-128-gcm",
         password: $key, users: [], multiplex: {enabled: true}}]}'
}

# destSupportsTls13 HOST → 0=目标在 443 上能谈 TLS 1.3。strict 模式只认这种目标，别的目标客户端全部握手失败、也不报错
destSupportsTls13() {
    echo | timeout 8 openssl s_client -connect "$1:443" -servername "$1" -tls1_3 2>/dev/null | grep 'TLSv1.3' >/dev/null
}

# initShadowTlsConfig → 定 16 的握手目标与内层服务端密钥，写进 shadowTlsTarget、shadowTlsServerKey。重装时沿用，已发出去的节点才不失效
initShadowTlsConfig() {
    local file="${SINGBOX_FRAGMENT_DIR}/$(getProtocolConfigFileName 16)" reuse probe tries=0
    shadowTlsTarget=
    shadowTlsServerKey=
    if [[ -f "${file}" ]]; then
        shadowTlsTarget=$(jq -r '.inbounds[0].handshake.server // empty' "${file}")
        shadowTlsServerKey=$(jq -r '.inbounds[1].password // empty' "${file}")
        if [[ -n "${shadowTlsTarget}" && -z "${lastInstallationConfig}" ]]; then
            read -r -p "$(t SHADOWTLS_TARGET_REUSE "${shadowTlsTarget}")" reuse
            isYesInput "${reuse}" || shadowTlsTarget=
        fi
    fi
    if [[ -n "${shadowTlsTarget}" ]]; then
        probe=$(destProbe "${shadowTlsTarget}")
        noteDestLatency "${shadowTlsTarget}" 443 "${probe%% *}"
    fi
    # 试几次还不行就用最后一个并告警：验证连不出去时不能卡死在这里，安装走到这儿服务已经停了
    while [[ -z "${shadowTlsTarget}" ]]; do
        tries=$((tries + 1))
        read -r -p "$(t SHADOWTLS_TARGET_PROMPT)" shadowTlsTarget
        if [[ -z "${shadowTlsTarget}" ]]; then
            shadowTlsTarget=$(pickRandomDest)
        elif ! isValidDomain "${shadowTlsTarget}"; then
            echoContent red " ---> $(t SHADOWTLS_TARGET_INVALID)"
            shadowTlsTarget=
            continue
        elif ! checkRealityDest "${shadowTlsTarget}" 443; then
            shadowTlsTarget=
            continue
        fi
        if ! destSupportsTls13 "${shadowTlsTarget}"; then
            echoContent yellow " ---> $(t SHADOWTLS_TARGET_NO_TLS13 "${shadowTlsTarget}")"
            ((tries < 5)) && shadowTlsTarget=
        fi
    done
    [[ -n "${shadowTlsServerKey}" ]] || shadowTlsServerKey=$(openssl rand -base64 16)
    # 从 Xray 切过来时 singBoxConfigPath 还是空的，它会什么都不写，握手目标就解析不了、sing-box 起不来
    singBoxConfigPath="${SINGBOX_FRAGMENT_DIR}/" ensureSingBoxLocalDns
    echoContent green "\n ---> $(t SHADOWTLS_TARGET_CHOSEN "${shadowTlsTarget}")"
}

# addFirewalldPortHopping START END TARGET → 一条区间转发：逐端口加的话 1000 个端口要一分半，删也一样。
# 本机转发落成 nft 的 redirect，用不着 masquerade；开 masquerade 会顺带打开 ip_forward，把主机变成路由器
# forward-port 只管 IPv4，IPv6 用富规则另加一条；那条尽力而为，加不上不该连 IPv4 的跳跃也丢掉
addFirewalldPortHopping() {
    firewall-cmd --permanent --add-forward-port=port="$1-$2":proto=udp:toport="$3" || return 1
    if ! firewall-cmd --permanent --add-rich-rule="$(firewallHopRichRule "$1" "$2" "$3")"; then
        echoContent yellow " ---> $(t PORT_HOPPING_NO_IPV6)"
    fi
    firewall-cmd --reload
}

# firewallHopRichRule START END TARGET → IPv6 跳跃的富规则，写法与 firewall-cmd --list-rich-rules 的输出逐字相同（删除按原文匹配）
firewallHopRichRule() {
    printf 'rule family="ipv6" forward-port port="%s-%s" protocol="udp" to-port="%s"' "$1" "$2" "$3"
}

# 端口跳跃
addPortHopping() {
    local type=$1
    local targetPort=$2
    if [[ -n "${portHoppingStart}" || -n "${portHoppingEnd}" ]]; then
        echoContent red " ---> 已添加不可重复添加，可删除后重新添加"
        exit 1
    fi
    if [[ "${release}" == "centos" ]]; then
        if ! systemctl status firewalld 2>/dev/null | grep "active (running)" >/dev/null; then
            echoContent red " ---> 未启动firewalld防火墙，无法设置端口跳跃。"
            exit 1
        fi
    fi

    echoContent skyBlue "\n进度 1/1 : 端口跳跃"
    echoContent red "\n=============================================================="
    echoContent yellow "# 注意事项\n"
    echoContent yellow "仅支持Hysteria2"
    echoContent yellow "端口跳跃的起始位置为30000"
    echoContent yellow "端口跳跃的结束位置为40000"
    echoContent yellow "可以在30000-40000范围中选一段"
    echoContent yellow "建议1000个左右"
    echoContent yellow "注意不要和其他的端口跳跃设置范围一样，设置相同会覆盖。"

    echoContent yellow "请输入端口跳跃的范围，例如[30000-31000]"

    read -r -p "范围:" portHoppingRange
    if [[ -z "${portHoppingRange}" ]]; then
        echoContent red " ---> 范围不可为空"
        addPortHopping "${type}" "${targetPort}"
    elif echo "${portHoppingRange}" | grep -q "-"; then

        local portStart=
        local portEnd=
        portStart=$(echo "${portHoppingRange}" | awk -F '-' '{print $1}')
        portEnd=$(echo "${portHoppingRange}" | awk -F '-' '{print $2}')

        if [[ -z "${portStart}" || -z "${portEnd}" ]]; then
            echoContent red " ---> 范围不合法"
            addPortHopping "${type}" "${targetPort}"
        elif ((portStart < 30000 || portStart > 40000 || portEnd < 30000 || portEnd > 40000 || portEnd < portStart)); then
            echoContent red " ---> 范围不合法"
            addPortHopping "${type}" "${targetPort}"
        else
            echoContent green "\n端口范围: ${portHoppingRange}\n"
            if [[ "${release}" == "centos" ]]; then
                addFirewalldPortHopping "${portStart}" "${portEnd}" "${targetPort}"
                if ! firewall-cmd --list-forward-ports | grep "toport=${targetPort}" >/dev/null; then
                    echoContent red " ---> 端口跳跃添加失败"
                    exit 1
                fi
            elif ! portHoppingApply "${type}" "${portStart}" "${portEnd}" "${targetPort}"; then
                echoContent red " ---> 端口跳跃添加失败"
                exit 1
            fi
            echoContent green " ---> 端口跳跃添加成功"
        fi
    fi
}

# portHoppingApply TYPE START END TARGET → 在 iptables 上加跳跃规则（IPv4、IPv6 各一条）、存盘、挂开机补规则的钩子。
# IPv4 那条没加上返回 1；IPv6 加不上、钩子挂不上只提示：挂不上的话规则只活到重启，要明说，不能只报成功
portHoppingApply() {
    local hopRule=()
    read -ra hopRule <<<"$(portHoppingRule "$1" "$2" "$3" "$4")"
    iptables -t nat -A "${hopRule[@]}"
    if ! iptables-save | grep "Proxy-agent_$1_portHopping" >/dev/null; then
        return 1
    fi
    if ! ip6tables -t nat -S PREROUTING >/dev/null 2>&1 || ! ip6tables -t nat -A "${hopRule[@]}"; then
        echoContent yellow " ---> $(t PORT_HOPPING_NO_IPV6)"
    fi
    if command -v netfilter-persistent >/dev/null 2>&1; then
        netfilter-persistent save >/dev/null 2>&1
    fi
    if ! portHoppingBootHook "$1" on "$2" "$3" "$4"; then
        echoContent yellow " ---> $(t PORT_HOPPING_NOT_PERSISTENT)"
    fi
    return 0
}

# firewallForwardPortSpecs TARGET → 转发到本机 TARGET 端口的 udp 规则的源端口，一行一个（30000 或 30000-30999）。
# 旧版逐端口加、现在一条区间，两种都认；转发到别的主机（toaddr 非空）的不是跳跃规则
firewallForwardPortSpecs() {
    [[ -n "$1" ]] || return 0
    firewall-cmd --list-forward-ports | sed -nE "s/^port=([0-9]+(-[0-9]+)?):proto=udp:toport=$1:toaddr=\$/\1/p"
}

# portHoppingRule TYPE START END TARGET → nat 表里那条跳跃规则的参数（链名起，不带 -t nat 与 -A / -C），各参数都不含空格。
# 只改发给本机地址的包：本机替 Docker、WireGuard 转发出去的同段 UDP 不能被截到 Hysteria2 上
portHoppingRule() {
    echo "PREROUTING -p udp --dport $2:$3 -m addrtype --dst-type LOCAL -m comment --comment Proxy-agent_$1_portHopping -j REDIRECT --to-ports $4"
}

# portHoppingBootHook TYPE on START END TARGET | TYPE off → 跳跃目标所在的内核每次启动前补回 iptables 的跳跃规则（-C 查到就不加），
# 17 在 Xray 上、别的在 sing-box 上，另一个内核上同类型的钩子撤掉。没有 netfilter-persistent 的机器（装了 ufw 的都是）规则只活到重启，
# 订阅里的跳跃区间也从活规则读，丢了一起丢。on 时承载它的服务两种都没有返回 1
portHoppingBootHook() {
    local type=$1 host=sing-box service rc=0
    [[ "${type}" == "hysteria2" && -f "${XRAY_CONF_DIR}/17_hysteria_inbounds.json" ]] && host=xray
    for service in sing-box xray; do
        if [[ "$2" == "on" && "${service}" == "${host}" ]]; then
            portHoppingServiceHook "${service}" "${type}" on "$3" "$4" "$5" || rc=1
        else
            portHoppingServiceHook "${service}" "${type}" off
        fi
    done
    return "${rc}"
}

# portHoppingServiceHook SERVICE TYPE on START END TARGET | SERVICE TYPE off → 在 SERVICE 上挂或撤那条启动前钩子：
# systemd 写 drop-in，OpenRC 写 conf.d 的 start_pre。on 时这个服务两种都没有返回 1；
# off 时服务单元已经先删了（整机卸载）也照样撤，不然留下一个孤立的 drop-in
portHoppingServiceHook() {
    local service=$1 type=$2 dropIn="/etc/systemd/system/$1.service.d/port-hopping-$2.conf" confD="/etc/conf.d/$1"
    local rule cmd= tool kept want
    if [[ "$3" == "on" ]]; then
        rule=$(portHoppingRule "${type}" "$4" "$5" "$6")
        for tool in iptables ip6tables; do
            cmd+="${tool} -t nat -C ${rule} 2>/dev/null || ${tool} -t nat -A ${rule} 2>/dev/null; "
        done
        cmd+="true"
    fi
    if [[ -f "/etc/systemd/system/${service}.service" || ("$3" != "on" && -e "${dropIn}") ]]; then
        want=$'[Service]\nExecStartPre=+/bin/sh -c '"'${cmd}'"
        if [[ "$3" == "on" ]]; then
            [[ "$(cat "${dropIn}" 2>/dev/null)" == "${want}" ]] && return 0
            mkdir -p "${dropIn%/*}" && printf '%s\n' "${want}" >"${dropIn}" || return 1
        elif [[ -e "${dropIn}" ]]; then
            rm -f "${dropIn}"
            rmdir "${dropIn%/*}" 2>/dev/null
        else
            return 0
        fi
        systemctl daemon-reload
    elif [[ -f "/etc/init.d/${service}" || ("$3" != "on" && -f "${confD}") ]]; then
        # 只认、只动自己的那一行（带类型标记）；init 脚本不定义 start_pre，openrc-run 先读 conf.d，这里定义的就是启动前钩子
        kept=$(grep -vF "Proxy-agent_${type}_portHopping" "${confD}" 2>/dev/null)
        want=${kept}
        [[ "$3" == "on" ]] && want=${kept:+${kept}$'\n'}"start_pre() { ${cmd}; }"
        [[ "${want}" == "$(cat "${confD}" 2>/dev/null)" ]] && return 0
        if [[ -z "${want}" ]]; then
            rm -f "${confD}"
        else
            printf '%s\n' "${want}" >"${confD}" || return 1
        fi
    else
        [[ "$3" != "on" ]]
    fi
}

# 读取端口跳跃的配置
readPortHopping() {
    local type=$1
    local targetPort=$2
    local portHoppingStart=
    local portHoppingEnd=

    if [[ "${release}" == "centos" ]]; then
        read -r portHoppingStart portHoppingEnd < <(firewallForwardPortSpecs "${targetPort}" | awk -F- '
            { s = $1 + 0; e = (NF > 1 ? $2 : $1) + 0; if (min == "" || s < min) min = s; if (max == "" || e > max) max = e }
            END { if (min != "") print min, max }')
    else
        if iptables-save | grep "Proxy-agent_${type}_portHopping" >/dev/null; then
            local portHopping=
            # 同一标记有两条时只认第一条：两行一起拼进订阅，链接断成几行、Clash 的 YAML 不合法
            portHopping=$(iptables-save | awk -v mark="Proxy-agent_${type}_portHopping" 'index($0, mark) && !seen++ { print $8 }')

            portHoppingStart=$(echo "${portHopping}" | cut -d ":" -f 1)
            portHoppingEnd=$(echo "${portHopping}" | cut -d ":" -f 2)
        fi
    fi
    if [[ "${type}" == "hysteria2" ]]; then
        hysteria2PortHoppingStart="${portHoppingStart}"
        hysteria2PortHoppingEnd=${portHoppingEnd}
        hysteria2PortHopping="${portHoppingStart}-${portHoppingEnd}"
    elif [[ "${type}" == "tuic" ]]; then
        tuicPortHoppingStart="${portHoppingStart}"
        tuicPortHoppingEnd="${portHoppingEnd}"
    fi
}
# 删除端口跳跃iptables规则
deletePortHoppingRules() {
    local type=$1
    local start=$2
    local end=$3
    local targetPort=$4

    if [[ "${release}" == "centos" ]]; then
        local spec rule
        while read -r spec; do
            [[ -n "${spec}" ]] && firewall-cmd --permanent --remove-forward-port=port="${spec}":proto=udp:toport="${targetPort}" >/dev/null
        done < <(firewallForwardPortSpecs "${targetPort}")
        # IPv6 那条富规则按原文删；带 to-addr 的是转发到别的主机，不是跳跃
        while read -r rule; do
            [[ -n "${rule}" ]] && firewall-cmd --permanent --remove-rich-rule="${rule}" >/dev/null
        done < <(firewall-cmd --list-rich-rules | grep -xE "rule family=\"ipv6\" forward-port port=\"[0-9]+-[0-9]+\" protocol=\"udp\" to-port=\"${targetPort}\"")
        firewall-cmd --reload >/dev/null
    else
        # 必须按读到的行号降序删：本脚本的规则是 -A 追加在链尾，固定删
        # PREROUTING 1 删的是别人的规则；升序删则每删一条后面的行号就前移一位。
        local hoppingLines line tool changed=
        for tool in iptables ip6tables; do
            command -v "${tool}" >/dev/null 2>&1 || continue
            hoppingLines=$("${tool}" -t nat -L PREROUTING --line-numbers 2>/dev/null | grep -F "Proxy-agent_${type}_portHopping" | awk '{print $1}' | sort -rn)
            while read -r line; do
                [[ -n "${line}" ]] && "${tool}" -t nat -D PREROUTING "${line}" && changed=true
            done <<<"${hoppingLines}"
        done
        if [[ -n "${changed}" ]] && command -v netfilter-persistent >/dev/null 2>&1; then
            netfilter-persistent save >/dev/null 2>&1
        fi
        portHoppingBootHook "${type}" off
    fi
}

# removeProtocolPortHopping TYPE INBOUND_FILE → 协议卸载时带走它的跳跃规则：留着的话重装换了端口，规则还指向旧端口。
# iptables 的规则带协议标记；firewalld 的只能按目标端口认，读不到端口就不动，否则 toport= 会匹配到用户自己的转发
removeProtocolPortHopping() {
    local type=$1 targetPort= start= end=
    targetPort=$(jq -r '.inbounds[0] | .listen_port // .port // empty' "$2" 2>/dev/null)
    if [[ "${release}" == "centos" ]]; then
        [[ -n "${targetPort}" ]] && systemctl is-active --quiet firewalld || return 0
    else
        # 规则这会儿不在（重启后 sing-box 还没起过）也要撤钩子，不然下次启动又按旧端口补回来
        portHoppingBootHook "${type}" off
        command -v iptables >/dev/null 2>&1 || return 0
    fi
    readPortHopping "${type}" "${targetPort}"
    case "${type}" in
        hysteria2) start=${hysteria2PortHoppingStart} end=${hysteria2PortHoppingEnd} ;;
        tuic) start=${tuicPortHoppingStart} end=${tuicPortHoppingEnd} ;;
    esac
    if [[ -n "${start}" && -n "${end}" ]]; then
        deletePortHoppingRules "${type}" "${start}" "${end}" "${targetPort}"
    fi
}

# hysteria2HoppingFollow OLD_PORT NEW_PORT → 重装 Hysteria2 或从 6 换成 17 之后跳跃规则跟着走：换了端口就删掉并提示（规则只认目标端口，
# 留着就把区间转进没人听的端口）；端口没变就按现在的写法重加一遍，钩子随之挂到现在跑它的内核上。
# 不重加的话，旧写法（DNAT）或指着别的端口的活规则和钩子里那条对不上，内核一启动钩子就再补一条，同一标记成了两条
hysteria2HoppingFollow() {
    [[ -n "$1" ]] || return 0
    [[ "${release}" == "centos" ]] || command -v iptables-save >/dev/null 2>&1 || return 0
    readPortHopping hysteria2 "$1"
    local start=${hysteria2PortHoppingStart} end=${hysteria2PortHoppingEnd}
    [[ -n "${start}" && -n "${end}" ]] || return 0
    if [[ "$1" != "$2" ]]; then
        deletePortHoppingRules hysteria2 "${start}" "${end}" "$1"
        echoContent yellow " ---> $(t HY2_HOPPING_DROPPED "$1")"
    elif [[ "${release}" != "centos" ]]; then
        deletePortHoppingRules hysteria2 "${start}" "${end}" "$2"
        if ! portHoppingApply hysteria2 "${start}" "${end}" "$2"; then
            echoContent yellow " ---> $(t HY2_HOPPING_READD_FAILED)"
        fi
    fi
}

# 端口跳跃菜单
portHoppingMenu() {
    local type=$1
    # 不能用 find | grep -q：grep 命中即退出，find 吃到 SIGPIPE，pipefail 下整条管道算失败，有 iptables 也常被判成没有。
    # 全文件同理：外部命令的输出接 grep 一律写 `grep … >/dev/null`（读完才退出），`grep -q` 只跟在 echo / printf 后面
    if ! command -v iptables >/dev/null 2>&1; then
        echoContent red " ---> 无法识别iptables工具，无法使用端口跳跃，退出安装"
        exit 1
    fi

    local targetPort=${hysteria2InboundPort}
    local portHoppingStart=
    local portHoppingEnd=

    readPortHopping "${type}" "${targetPort}"
    portHoppingStart=${hysteria2PortHoppingStart}
    portHoppingEnd=${hysteria2PortHoppingEnd}

    echoContent skyBlue "\n进度 1/1 : 端口跳跃"
    echoContent red "\n=============================================================="
    echoContent yellow "1.添加端口跳跃"
    echoContent yellow "2.删除端口跳跃"
    echoContent yellow "3.查看端口跳跃"
    read -r -p "请选择:" selectPortHoppingStatus
    # 加、删之后按原 salt 重建订阅：跳跃区间写在订阅里，不重建的话客户端拿到的还是旧端口
    if [[ "${selectPortHoppingStatus}" == "1" ]]; then
        addPortHopping "${type}" "${targetPort}"
        carpoolRefreshSubscribe
    elif [[ "${selectPortHoppingStatus}" == "2" ]]; then
        deletePortHoppingRules "${type}" "${portHoppingStart}" "${portHoppingEnd}" "${targetPort}"
        carpoolRefreshSubscribe
        echoContent green " ---> 删除成功"
    elif [[ "${selectPortHoppingStatus}" == "3" ]]; then
        if [[ -n "${portHoppingStart}" && -n "${portHoppingEnd}" ]]; then
            echoContent green " ---> 当前端口跳跃范围为: ${portHoppingStart}-${portHoppingEnd}"
        else
            echoContent yellow " ---> 未设置端口跳跃"
        fi
    else
        portHoppingMenu "${type}"
    fi
}

# 初始化tuic的协议
initTuicProtocol() {
    if [[ -n "${tuicAlgorithm}" && -z "${lastInstallationConfig}" ]]; then
        read -r -p "读取到上次使用的算法，是否使用 ？[y/n]:" historyTuicAlgorithm
        if ! isYesInput "${historyTuicAlgorithm}"; then
            tuicAlgorithm=
        else
            echoContent yellow "\n ---> 算法: ${tuicAlgorithm}\n"
        fi
    elif [[ -n "${tuicAlgorithm}" && -n "${lastInstallationConfig}" ]]; then
        echoContent yellow "\n ---> 算法: ${tuicAlgorithm}\n"
    fi

    if [[ -z "${tuicAlgorithm}" ]]; then

        echoContent skyBlue "\n请选择算法类型"
        echoContent red "=============================================================="
        echoContent yellow "1.bbr(默认)"
        echoContent yellow "2.cubic"
        echoContent yellow "3.new_reno"
        echoContent red "=============================================================="
        read -r -p "请选择:" selectTuicAlgorithm
        case ${selectTuicAlgorithm} in
        1)
            tuicAlgorithm="bbr"
            ;;
        2)
            tuicAlgorithm="cubic"
            ;;
        3)
            tuicAlgorithm="new_reno"
            ;;
        *)
            tuicAlgorithm="bbr"
            ;;
        esac
        echoContent yellow "\n ---> 算法: ${tuicAlgorithm}\n"
    fi
}

# 确保基础 direct 出站存在。tag 恒为 "direct"：路由里的直连都按这个名字引用
ensureDirectOutbound() {
    if [[ -z "${singBoxConfigPath}" ]]; then
        return 1
    fi
    cat <<'EOF' >"${singBoxConfigPath}01_direct_outbound.json"
{
    "outbounds": [
        {
            "type": "direct",
            "tag": "direct"
        }
    ]
}
EOF
}

# local 型 DNS server（走系统解析器），旧片段迁移出来的 domain_resolver 引用它。
# 文件名排在 01_dns.json 之后：dns.final 默认取首个 server，chain 场景的 google 不能被抢占。
ensureSingBoxLocalDns() {
    if [[ -z "${singBoxConfigPath}" ]]; then
        return 1
    fi
    jsonWriteFile "${singBoxConfigPath}02_dns_local.json" '{"dns":{"servers":[{"type":"local","tag":"local"}]}}' false
}

# 读运行中 sing-box 内核版本（形如 1.14.0）；二进制缺失或输出异常时为空
singBoxInstalledVersion() {
    ${SINGBOX_BIN} version 2>/dev/null | awk '/^sing-box version/ {print $3; exit}'
}

# 读装着的 Xray-core 版本（形如 26.11.9）；二进制缺失或输出异常时为空
xrayInstalledVersion() {
    ${XRAY_BIN} version 2>/dev/null | awk 'NR == 1 {print $2}'
}

# xrayHysteriaSupported → 0 = 装着的 Xray-core 不低于 17 要的 HYSTERIA_XRAY_MIN_VERSION
xrayHysteriaSupported() {
    versionGreaterOrEqual "$(xrayInstalledVersion)" "${HYSTERIA_XRAY_MIN_VERSION}"
}

# 顶层 http_clients 片段：remote rule_set 的下载通道，不带 detour 即直连拨号。别加 detour 指向 direct 出站：
# 指向无拨号参数的 direct 在 1.14 上启动即 FATAL（detour to an empty direct outbound makes no sense），sing-box check 查不出
ensureSingBoxHttpClient() {
    jsonWriteFile "${1}02_http_client.json" '{"http_clients":[{"tag":"rule_set_http"}],"route":{"default_http_client":"rule_set_http"}}' false
}

# ensureSingBoxLogLevel FRAGMENT_DIR → 脚本以前给 00_log.json 写的 info 改成 warn：info 逐条记连接和 DNS 查询，systemd 下全进 journal。
# 没有菜单能改这一项，info 只会是模板写的；别的值是手改的，不动
ensureSingBoxLogLevel() {
    local file="${1}00_log.json"
    [[ -f "${file}" ]] || return 0
    jq -e '.log.level == "info"' "${file}" >/dev/null 2>&1 || return 0
    if jsonModifyFile "${file}" '.log.level = "warn"' false; then
        echoContent yellow " ---> $(t SINGBOX_LOG_LEVEL_LOWERED)"
    fi
}

# sing-box 1.14 起 remote rule_set 用 http_client 引用顶层 http_clients（download_detour 与隐式
# 默认 client 同在 1.14 弃用、1.15 起启动 FATAL），1.14 以下又不识别这两个字段。写入端只写
# 新形态，这里在合并前按运行中的内核把片段统一成它认得的那一种。
normalizeSingBoxRuleSetHttpClient() {
    local fragmentDir="$1"
    local ver file hasRemote=0 changed=0
    ver=$(singBoxInstalledVersion)
    if [[ -z "${ver}" ]]; then
        return 0
    fi
    if versionGreaterOrEqual "${ver}" "1.14.0"; then
        for file in "${fragmentDir}"*.json; do
            [[ -f "${file}" ]] || continue
            if jq -e '[.route.rule_set[]? | has("download_detour")] | any' "${file}" >/dev/null 2>&1; then
                if jsonModifyFile "${file}" '.route.rule_set |= map(if has("download_detour") then .http_client = "rule_set_http" | del(.download_detour) else . end)' false; then
                    changed=1
                fi
            fi
            if jq -e '[.route.rule_set[]? | .type == "remote"] | any' "${file}" >/dev/null 2>&1; then
                hasRemote=1
            fi
        done
        if [[ ${hasRemote} -eq 1 ]]; then
            ensureSingBoxHttpClient "${fragmentDir}"
        fi
        if [[ ${changed} -eq 1 ]]; then
            echoContent yellow " ---> $(t SINGBOX_RULESET_HTTP_CLIENT_MIGRATED)"
        fi
    else
        for file in "${fragmentDir}"*.json; do
            [[ -f "${file}" ]] || continue
            if jq -e '[.route.rule_set[]? | has("http_client")] | any' "${file}" >/dev/null 2>&1; then
                if jsonModifyFile "${file}" '.route.rule_set |= map(del(.http_client))' false; then
                    changed=1
                fi
            fi
        done
        if [[ -f "${fragmentDir}02_http_client.json" ]]; then
            rm -f "${fragmentDir}02_http_client.json"
            changed=1
        fi
        if [[ ${changed} -eq 1 ]]; then
            echoContent yellow " ---> $(t SINGBOX_RULESET_HTTP_CLIENT_STRIPPED)"
        fi
    fi
}

# 片段里上游已撤的规则集换成替代名：sing-box 下载远程规则集 404 就拒绝启动，而旧版「开发者」预设写过 stackoverflow。
# 链路状态只存预设名，不改片段的话要等下次链路改动重新生成才换掉
migrateRetiredRuleSets() {
    local fragmentDir="$1" file changed=0
    for file in "${fragmentDir}"*.json; do
        [[ -f "${file}" ]] || continue
        jq -e 'any(.route.rule_set[]?; .tag == "geosite-stackoverflow")' "${file}" >/dev/null 2>&1 || continue
        if jsonModifyFile "${file}" '
            def rename: if . == "geosite-stackoverflow" then "geosite-stackexchange" else . end;
            .route.rule_set |= (map(if .tag == "geosite-stackoverflow"
                then .tag = "geosite-stackexchange" | .url |= sub("/stackoverflow[.]srs$"; "/stackexchange.srs")
                else . end) | unique_by(.tag))
            | if .route.rules then .route.rules |= map(if has("rule_set")
                then .rule_set |= (if type == "array" then map(rename) | unique else rename end)
                else . end) else . end' false; then
            changed=1
        fi
    done
    if [[ ${changed} -eq 1 ]]; then
        echoContent yellow " ---> $(t SINGBOX_RULESET_RENAMED geosite-stackoverflow geosite-stackexchange)"
    fi
}

# chainRouteLazyResolve → stdin 的链式路由改成惰性解析：桥上的 resolve 去掉，第一条按 IP 分流的规则（IP 段、geoip-*）前放一条
# 不带 inbound 的 resolve。排在它前面的域名规则照旧按域名命中、域名原样送给出口；带 inbound 的（中继认下一跳那条）不算。幂等
chainRouteLazyResolve() {
    jq '{action: "resolve", strategy: "prefer_ipv4"} as $lazy
        | if (.route.rules | type) == "array" then
            .route.rules |= ([.[] | select((. == $lazy or (.action == "resolve" and ([.inbound] | flatten) == ["chain_bridge_in"])) | not)]
                | ([.[] | (has("inbound") | not)
                        and (has("ip_cidr") or any([.rule_set] | flatten | .[]; type == "string" and startswith("geoip-")))]
                    | index(true)) as $at
                | if $at == null then . else .[:$at] + [$lazy] + .[$at:] end)
          else . end'
}

# migrateChainRouteResolve DIR → 旧版写的 chain_route.json 过一遍 chainRouteLazyResolve，只在真改了时写回并提示。
# 读不懂的文件不动（合并自己会报）；写回失败返回 1，合并必须随之失败
migrateChainRouteResolve() {
    local file="$1chain_route.json" out
    [[ -f "${file}" ]] || return 0
    out=$(chainRouteLazyResolve <"${file}" 2>/dev/null) || return 0
    [[ "$(jq -c . <<<"${out}")" == "$(jq -c . "${file}" 2>/dev/null)" ]] && return 0
    if ! jsonWriteFile "${file}" "${out}" false; then
        echoContent red " ---> $(t CHAIN_INFO_WRITE_FAIL "${file}")"
        return 1
    fi
    echoContent yellow " ---> $(t SINGBOX_CHAIN_ROUTE_MIGRATED)"
}

# migrateChainHopMultiplex DIR → 旧版给链式出站写的 multiplex 换成 udp_over_tcp（理由在 chainHopOutbounds）。只认和旧默认一字不差的，
# 手改过的不动；写不回去的片段留着旧的，照样能用
migrateChainHopMultiplex() {
    local file changed=0
    local isOld='(.type == "shadowsocks" and .multiplex == {enabled: true, protocol: "h2mux", max_connections: 4, min_streams: 4})'
    for file in "$1"chain_outbound*.json; do
        [[ -f "${file}" ]] || continue
        jq -e "any(.outbounds[]?; ${isOld})" "${file}" >/dev/null 2>&1 || continue
        if jsonModifyFile "${file}" ".outbounds |= map(if ${isOld} then del(.multiplex) | .udp_over_tcp = true else . end)" false; then
            changed=1
        fi
    done
    if [[ ${changed} -eq 1 ]]; then
        echoContent yellow " ---> $(t SINGBOX_CHAIN_MUX_MIGRATED)"
    fi
}

# addXrayOutbound TAG → 写一个 Xray 出站片段，文件名与 tag 相同：名字带 direct 是 freedom（UseIP），带 blackhole 是 blackhole
addXrayOutbound() {
    local tag=$1 body
    case "${tag}" in
        *direct*) body=$(jq -n --arg t "${tag}" --argjson r "${XRAY_DIRECT_FINAL_RULES}" \
            '{outbounds: [{protocol: "freedom", settings: {domainStrategy: "UseIP", finalRules: $r}, tag: $t}]}') ;;
        *blackhole*) body=$(jq -n --arg t "${tag}" '{outbounds: [{protocol: "blackhole", tag: $t}]}') ;;
        *) return 1 ;;
    esac
    jsonWriteFile "${XRAY_CONF_DIR}/${tag}.json" "${body}" false
}

# 删除 Xray-core出站
removeXrayOutbound() {
    local tag=$1
    if [[ -f "${XRAY_CONF_DIR}/${tag}.json" ]]; then
        rm "${XRAY_CONF_DIR}/${tag}.json" >/dev/null 2>&1
    fi
}
# 移除sing-box配置
removeSingBoxConfig() {

    local tag=$1
    if [[ -f "${singBoxConfigPath}${tag}.json" ]]; then
        rm "${singBoxConfigPath}${tag}.json"
    fi
}

# sing-box Tuic安装
singBoxTuicInstall() {
    carpoolRefuseIfEnabled
    if ! anyProtocolRequiresTLS "${currentInstallProtocolType}"; then
        echoContent red "\n ---> 由于需要依赖证书，如安装Tuic，请先安装带有TLS标识协议"
        exit 1
    fi

    totalProgress=5
    installSingBox 1 || { echoContent red "\n ---> sing-box 安装失败，已中止安装流程"; exit 1; }
    selectCustomInstallType=",9,"
    initSingBoxConfig custom 2 true
    installSingBoxService 3
    reloadCore
    # 订阅装过就按原 salt 重建：不然新装的协议进不了用户手里的订阅，要等下次手动「查看订阅」
    refreshSubscribeAfterInstall
    showAccounts 4
}

# sing-box hy2安装
singBoxHysteria2Install() {
    carpoolRefuseIfEnabled
    if ! anyProtocolRequiresTLS "${currentInstallProtocolType}"; then
        echoContent red "\n ---> 由于需要依赖证书，如安装Hysteria2，请先安装带有TLS标识协议"
        exit 1
    fi

    totalProgress=5
    installSingBox 1 || { echoContent red "\n ---> sing-box 安装失败，已中止安装流程"; exit 1; }
    selectCustomInstallType=",6,"
    initSingBoxConfig custom 2 true
    installSingBoxService 3
    reloadCore
    # 订阅装过就按原 salt 重建：不然新装的协议进不了用户手里的订阅，要等下次手动「查看订阅」
    refreshSubscribeAfterInstall
    showAccounts 4
}

# 原子写入 chain/external 状态 JSON：$1=路径 $2=JSON。走 jsonWriteFile，backup=false
# （避免 conf/ 堆积 .bak）。返回 1 时旧文件保持不变。
writeChainInfoAtomic() {
    local file="$1"
    local content="$2"
    if jsonWriteFile "${file}" "${content}" false; then
        return 0
    fi
    echoContent red " ---> $(t CHAIN_INFO_WRITE_FAIL "${file}")"
    return 1
}

# chainFileModify FILE FILTER [JQ_ARGS…] → 用 jq 改一份链式的 JSON（状态或片段）并原子写回。
# jq 失败或结果不是单个 JSON 值时旧文件不动、返回 1：直接重定向再 mv 的话，jq 一失败就把状态写成空文件
chainFileModify() {
    local file=$1 filter=$2 content
    shift 2
    content=$(jq -c "$@" "${filter}" "${file}" 2>/dev/null) || content=""
    writeChainInfoAtomic "${file}" "${content}"
}

# 合并 config：不先 rm 旧文件——merge 自带 O_TRUNC，先 rm 会制造"失败即丢文件"的窗口，
# systemd 会进 restart loop。输出到 mktemp，sing-box check 通过才原子 mv。
singBoxMergeConfig() {
    local targetFile="${SINGBOX_MERGED_CONFIG}"
    local fragmentDir="${SINGBOX_FRAGMENT_DIR}/"
    local tmpFile mergeOutput mergeResult checkOutput checkResult

    # 旧入口状态先转成现在的形状、旧分流工具的文件删掉，改了就把 Xray 一起重启：它的路由要和这次合并出来的成对生效
    local chainEntryMigrated=false legacyRoutingCleared=false
    migrateChainEntryState || return 1
    legacyRoutingClear || return 1
    if { [[ "${chainEntryMigrated}" == "true" ]] && chainXrayWired || [[ "${legacyRoutingCleared}" == "true" ]]; } && xrayDaemonRunning; then
        if ! (restartXray); then
            return 1
        fi
    fi
    chainBridgeSync || return 1
    mainlandBlockSync "${fragmentDir}" || return 1

    # 一次性迁移：移除已下线的「菜单 15 域名黑名单」遗留片段。
    # block 类 outbound 是 sing-box 1.11 起弃用的旧写法（1.14.4 的 check 还认），这些文件没有菜单管了，留着也用不上。
    # 没用过黑名单菜单的用户这些文件不存在；什么都不打印。
    local _orphanFile _orphanCleaned=0
    for _orphanFile in block_domain_outbound block_domain_route \
                       cn_block_outbound cn_block_route cn_01_google_play_route; do
        if [[ -f "${fragmentDir}${_orphanFile}.json" ]]; then
            rm -f "${fragmentDir}${_orphanFile}.json"
            _orphanCleaned=1
        fi
    done
    if [[ ${_orphanCleaned} -eq 1 ]]; then
        echoContent yellow " ---> 已移除已废弃的「域名黑名单」配置片段（功能已下线，详见用户指南「从旧版本升级」里的「域名黑名单（旧菜单 15）下线」）"
    fi

    # 一次性迁移：outbound 的 domain_strategy（1.12 弃用、1.14 移除）换成等价的
    # domain_resolver{local}——local 走系统解析器，与旧字段的隐式默认一致
    local _dsFile _dsMigrated=0
    for _dsFile in "${fragmentDir}"*.json; do
        [[ -f "${_dsFile}" ]] || continue
        if jq -e '[.outbounds[]? | has("domain_strategy")] | any' "${_dsFile}" >/dev/null 2>&1; then
            if jsonModifyFile "${_dsFile}" '.outbounds |= map(if has("domain_strategy") then .domain_resolver = {server: "local", strategy: .domain_strategy} | del(.domain_strategy) else . end)'; then
                _dsMigrated=1
            fi
        fi
    done
    if [[ ${_dsMigrated} -eq 1 ]]; then
        ensureSingBoxLocalDns
        echoContent yellow " ---> $(t SINGBOX_DOMAIN_STRATEGY_MIGRATED)"
    fi

    ensureSingBoxLogLevel "${fragmentDir}"
    migrateRetiredRuleSets "${fragmentDir}"
    if ! migrateChainRouteResolve "${fragmentDir}"; then
        return 1
    fi
    migrateChainHopMultiplex "${fragmentDir}"
    normalizeSingBoxRuleSetHttpClient "${fragmentDir}"

    # 建在 config.json 同目录：mv 才是同一文件系统里的原子替换，SELinux 下也不会带着 /tmp 的 user_tmp_t 标签过去。
    # 不能放进片段目录（merge 会把它当片段读）；BusyBox 的 mktemp 要求模板以 XXXXXX 结尾
    if ! tmpFile=$(mktemp "${SINGBOX_CONF_DIR}/.config.json.XXXXXX"); then
        echoContent red " ---> sing-box 配置合并失败：无法创建临时文件"
        return 1
    fi

    # sing-box merge 接受绝对输出路径；省 -D 避免它把相对名拼到 conf/ 根。
    mergeOutput=$(${SINGBOX_BIN} merge "${tmpFile}" -C "${fragmentDir}" 2>&1)
    mergeResult=$?

    if [[ ${mergeResult} -ne 0 ]]; then
        echoContent red " ---> sing-box 配置合并失败"
        echoContent red " ---> 错误信息:"
        echo "${mergeOutput}" | head -20
        rm -f "${tmpFile}"
        return 1
    fi

    if [[ ! -s "${tmpFile}" ]]; then
        echoContent red " ---> sing-box 配置合并失败：临时文件为空"
        rm -f "${tmpFile}"
        return 1
    fi

    if ! chainAccountInject "${tmpFile}"; then
        echoContent red " ---> $(t CHAIN_ACCOUNT_INJECT_FAILED)"
        rm -f "${tmpFile}"
        return 1
    fi
    if ! chainInboundSourceInject "${tmpFile}"; then
        echoContent red " ---> $(t CHAIN_SOURCE_INJECT_FAILED "$(chainRoleInfoFile)")"
        rm -f "${tmpFile}"
        return 1
    fi
    if ! defaultDomainResolverInject "${tmpFile}"; then
        echoContent red " ---> $(t SINGBOX_DNS_RESOLVER_INJECT_FAILED)"
        rm -f "${tmpFile}"
        return 1
    fi
    if ! mainlandBlockInject "${tmpFile}"; then
        echoContent red " ---> $(t SINGBOX_MAINLAND_BLOCK_FAILED)"
        rm -f "${tmpFile}"
        return 1
    fi
    # 排在账号规则与屏蔽大陆之后注入，插到最前，所以本机封锁在最前面
    if ! localBlockInject "${tmpFile}"; then
        echoContent red " ---> $(t SINGBOX_LOCAL_BLOCK_FAILED)"
        rm -f "${tmpFile}"
        return 1
    fi

    # 运行时校验：sing-box check 检查端口冲突、tag 唯一性、协议字段一致性
    # 等 merge 不查的项。失败保留旧 config.json，不替换。
    checkOutput=$(${SINGBOX_BIN} check -c "${tmpFile}" 2>&1)
    checkResult=$?
    if [[ ${checkResult} -ne 0 ]]; then
        echoContent red " ---> sing-box 配置校验失败（保留旧配置）"
        echoContent red " ---> 错误信息:"
        echo "${checkOutput}" | head -20
        rm -f "${tmpFile}"
        return 1
    fi

    if ! mv "${tmpFile}" "${targetFile}"; then
        echoContent red " ---> sing-box 配置写入失败：无法替换 ${targetFile}"
        rm -f "${tmpFile}"
        return 1
    fi

    return 0
}

# initSingBoxPort OLD_PORT [ID KEEP [TAKEN...]] → 端口打到最后一行。带 ID 按协议取默认端口并查重（KEEP 同 configuredPorts，TAKEN 另算占用），
# 防火墙只放该协议实际监听的网络；不带 ID 的是订阅端口（nginx，只放 TCP），回车随机
initSingBoxPort() {
    local port=$1 network
    if [[ -n "${2:-}" ]]; then
        port=$(pickInboundPort "$2" "${port}" "${SINGBOX_FRAGMENT_DIR}" "${3:-}" "" "${@:4}")
        network=$(getProtocolListenNetwork "$2") || network=both
        [[ "${network}" == "udp" ]] || allowPort "${port}"
        [[ "${network}" == "tcp" ]] || allowPort "${port}" "udp"
        echo "${port}"
        return 0
    fi
    if [[ -n "${port}" && -z "${lastInstallationConfig}" ]]; then
        read -r -p "读取到上次使用的端口，是否使用 ？[y/n]:" historyPort
        if ! isYesInput "${historyPort}"; then
            port=
        else
            echo "${port}"
        fi
    elif [[ -n "${port}" && -n "${lastInstallationConfig}" ]]; then
        echo "${port}"
    fi
    if [[ -z "${port}" ]]; then
        # 本函数跑在 <(...) 里，exit 只退子 shell、调用方会把报错当端口写进配置；输错就重问。
        # nginx 自己在听的端口不算被占：订阅可以和本机 nginx 的别的 server 块共用端口
        local freePort
        freePort=$(randomFreePort 10000 60000)
        until readValidPort '请输入自定义端口[需合法]，端口不可重复，[回车]随机端口:' port "${freePort}" >&2 &&
            portAvailable "${port}" tcp "$1 $(nginxListenPorts)"; do :; done
        allowPort "${port}"
        echo "${port}"
    fi
}

# 初始化Xray 配置文件
# readInstallAccount UUID_CMD → 问自定义 UUID 与用户名，写进 uuid、customEmail；UUID_CMD 生成随机 UUID。
# 输错重问不退出：安装走到这里时服务已停，退出会把整机留在断线状态
readInstallAccount() {
    while true; do
        echoContent yellow "请输入自定义UUID[需合法]，[回车]随机UUID"
        read -r -p 'UUID:' customUUID
        if [[ -z "${customUUID}" ]]; then
            uuid=$($1)
            break
        elif isValidUuid "${customUUID}"; then
            uuid=${customUUID}
            break
        fi
        echoContent red " ---> UUID 格式非法，需 8-4-4-4-12 位十六进制（例：550e8400-e29b-41d4-a716-446655440000）"
    done

    while true; do
        echoContent yellow "\n请输入自定义用户名[需合法]，[回车]取UUID第一段"
        read -r -p '用户名:' customEmail
        if [[ -z "${customEmail}" ]]; then
            # 默认值含 '/'（JSON 合法），不走下面的校验
            customEmail="$(echo "${uuid}" | cut -d "-" -f 1)-VLESS_TCP/TLS_Vision"
            break
        elif isValidAccountName "${customEmail}"; then
            # 和默认名一样带协议后缀：写入站时按最后一个 - 剥后缀，不带的话 my-phone 会变成 my
            customEmail="${customEmail}-VLESS_TCP/TLS_Vision"
            break
        fi
        echoContent red " ---> email 格式非法，仅允许字母数字及 . _ @ + -，长度 1-64"
    done
}

# reuseInstallAccounts APPEND → 0 = 这次安装沿用现有账号、不另建。重装全流程与追加安装（APPEND 非空）不问，其余问一次；没有现成账号返回 1。
# 追加时不问：答 n 会让这次写的协议用一份别的协议都没有的账号，下次加用户时被主名单整份盖掉（删用户只按名滤掉被删的人，它还留着）
reuseInstallAccounts() {
    [[ -n "${currentUUID}" ]] || return 1
    if [[ -z "${lastInstallationConfig}" && -z "${1:-}" ]]; then
        read -r -p "读取到上次用户配置，是否使用上次安装的配置 ？[y/n]:" historyUUIDStatus
        isYesInput "${historyUUIDStatus}" || return 1
        echoContent green "\n ---> 使用成功"
    fi
    return 0
}

initXrayConfig() {
    echoContent skyBlue "\n进度 $2/${totalProgress} : 初始化Xray配置"
    echo
    # 二进制预检：本函数依赖 ${XRAY_BIN} 生成 UUID（5152/5165 行）。
    # 主安装路径已在 installXray 失败时退出，这里是 belt-and-suspenders，覆盖 addUser 等独立调用。
    if [[ ! -f "${XRAY_BIN}" ]]; then
        echoContent red " ---> Xray-core 二进制不存在，无法初始化配置"
        echoContent yellow "     预期路径: ${XRAY_BIN}"
        exit 1
    fi
    # 端口查重：非追加的自定义安装里没选的协议随后会被删，旧端口不算占用；0 的端口已在 customPortFunction 定下、文件还没写
    local portKeep=${selectCustomInstallType} portSkip= portExtra=
    if [[ "$1" == "all" || -n "${3:-}" ]]; then
        portKeep=
    fi
    if [[ "$1" == "all" ]] || echo "${selectCustomInstallType}" | grep -q ",0,"; then
        portSkip=",0,"
        portExtra=${port}
    fi
    local uuid=
    local addClientsStatus=
    if reuseInstallAccounts "${3:-}"; then
        addClientsStatus=true
    fi

    if [[ -z "${addClientsStatus}" ]]; then
        readInstallAccount "${XRAY_BIN} uuid"
    fi

    if [[ -z "${addClientsStatus}" && -z "${uuid}" ]]; then
        addClientsStatus=
        echoContent red "\n ---> uuid读取错误，随机生成"
        uuid=$(${XRAY_BIN} uuid)
    fi

    if [[ -n "${uuid}" ]]; then
        currentClients='[{"id":"'${uuid}'","add":"'${add}'","flow":"xtls-rprx-vision","email":"'${customEmail}'"}]'
        echoContent green "\n ${customEmail}:${uuid}"
        echo
    fi

    # log
    if [[ ! -f "${XRAY_CONF_DIR}/00_log.json" ]]; then

        cat <<EOF >${XRAY_CONF_DIR}/00_log.json
{
  "log": {
    "access": "none",
    "error": "${XRAY_DIR}/error.log",
    "loglevel": "warning",
    "dnsLog": false
  }
}
EOF
    fi

    # 不写 handshake，用 Xray 默认的 60 秒（理由见 ensureXrayHandshakePolicy）
    if [[ ! -f "${XRAY_CONF_DIR}/12_policy.json" ]]; then
        local connIdleVal
        connIdleVal=$(randomNum 250 300)
        cat <<EOF >${XRAY_CONF_DIR}/12_policy.json
{
  "policy": {
      "levels": {
          "0": {
              "connIdle": ${connIdleVal}
          }
      }
  }
}
EOF
    fi

    addXrayOutbound "z_direct_outbound"
    # dns
    if [[ ! -f "${XRAY_CONF_DIR}/11_dns.json" ]]; then
        cat <<EOF >${XRAY_CONF_DIR}/11_dns.json
{
    "dns": {
        "servers": [
          "localhost"
        ]
  }
}
EOF
    fi
    # VLESS_TCP_TLS_Vision
    # 回落nginx
    local fallbacksList='{"dest":31300,"xver":1},{"alpn":"h2","dest":31302,"xver":1}'

    # trojan
    if echo "${selectCustomInstallType}" | grep -q ",4," || [[ "$1" == "all" ]]; then
        fallbacksList='{"dest":31296,"xver":1},{"alpn":"h2","dest":31302,"xver":1}'
        cat <<EOF >${XRAY_CONF_DIR}/04_trojan_TCP_inbounds.json
{
"inbounds":[
	{
	  "port": 31296,
	  "listen": "127.0.0.1",
	  "protocol": "trojan",
	  "tag":"trojanTCP",
	  "settings": {
		"clients": $(initXrayClients 4),
		"fallbacks":[
			{
			    "dest":"31300",
			    "xver":1
			}
		]
	  },
	  "streamSettings": {
		"network": "tcp",
		"security": "none",
		"tcpSettings": {
			"acceptProxyProtocol": true
		}
	  }
	}
	]
}
EOF
    elif [[ -z "${3:-}" ]]; then
        rm ${XRAY_CONF_DIR}/04_trojan_TCP_inbounds.json >/dev/null 2>&1
    fi

    # VLESS_WS_TLS
    if echo "${selectCustomInstallType}" | grep -q ",1," || [[ "$1" == "all" ]]; then
        fallbacksList=${fallbacksList}',{"path":"/'${customPath}'ws","dest":31297,"xver":1}'
        cat <<EOF >${XRAY_CONF_DIR}/03_VLESS_WS_inbounds.json
{
"inbounds":[
    {
	  "port": 31297,
	  "listen": "127.0.0.1",
	  "protocol": "vless",
	  "tag":"VLESSWS",
	  "settings": {
		"clients": $(initXrayClients 1),
		"decryption": "none"
	  },
	  "streamSettings": {
		"network": "ws",
		"security": "none",
		"wsSettings": {
		  "acceptProxyProtocol": true,
		  "path": "/${customPath}ws"
		}
	  }
	}
]
}
EOF
    elif [[ -z "${3:-}" ]]; then
        rm ${XRAY_CONF_DIR}/03_VLESS_WS_inbounds.json >/dev/null 2>&1
    fi
    # VLESS_Reality_XHTTP_TLS
    if echo "${selectCustomInstallType}" | grep -q ",12," || [[ "$1" == "all" ]]; then
        echoContent skyBlue "\n================== $(t CONFIG_PROTOCOL_TITLE "VLESS+Reality+XHTTP") ==================\n"
        initXrayXHTTPort "${portKeep}" "${portSkip}" ${portExtra:+"${portExtra}"}
        initRealityClientServersName
        initRealityKey
        initRealityShortIds
        initRealityMldsa65
        cat <<EOF >${XRAY_CONF_DIR}/12_VLESS_XHTTP_inbounds.json
{
"inbounds":[
    {
	  "port": ${xHTTPort},
	  "listen": "0.0.0.0",
	  "protocol": "vless",
	  "tag":"VLESSRealityXHTTP",
	  "settings": {
		"clients": $(initXrayClients 12),
		"decryption": "none"
	  },
	  "streamSettings": {
		"network": "xhttp",
		"security": "reality",
		"realitySettings": {
            "show": false,
            "target": "${realityDestHost:-${realityServerName}}:${realityDomainPort}",
            "xver": 0,
            "serverNames": [
                "${realityServerName}"
            ],
            "privateKey": "${realityPrivateKey}",
            "publicKey": "${realityPublicKey}",
            "mldsa65Seed": "${realityMldsa65Seed}",
            "mldsa65Verify": "${realityMldsa65Verify}",
            "minClientVer": "${REALITY_MIN_CLIENT_VER}",
            "maxTimeDiff": 60000,
            "shortIds": [
                "${realityShortId1}",
                "${realityShortId2}"
            ]
        },
        "xhttpSettings": {
            "host": "${realityServerName}",
            "path": "/${customPath}xHTTP",
            "mode": "auto",
            "extra": {
                "xPaddingBytes": "100-1000"
            }
        }
	  }
	}
]
}
EOF
    elif [[ -z "${3:-}" ]]; then
        rm ${XRAY_CONF_DIR}/12_VLESS_XHTTP_inbounds.json >/dev/null 2>&1
    fi
    # VLESS_XHTTP_TLS：只听回环，0 把 h2 回落给 nginx，nginx 按路径转进来；host 不写，校验交给 nginx 的 server_name
    if echo "${selectCustomInstallType}" | grep -q ",15," || [[ "$1" == "all" ]]; then
        # 重装沿用加密开关与密钥，和入站同一次写入：写成 none 再补的话，补不上时已发出去的 15 订阅全部连不上
        local xhttpTlsSettings
        xhttpTlsSettings=$(xhttpTlsSettingsLines)
        cat <<EOF >${XRAY_CONF_DIR}/15_VLESS_XHTTP_TLS_inbounds.json
{
"inbounds":[
    {
	  "port": ${XHTTP_TLS_LOCAL_PORT},
	  "listen": "127.0.0.1",
	  "protocol": "vless",
	  "tag":"VLESSXHTTPTLS",
	  "settings": {
		"clients": $(initXrayClients 15),
		${xhttpTlsSettings}
	  },
	  "streamSettings": {
		"network": "xhttp",
		"security": "none",
		"xhttpSettings": {
		  "path": "/${customPath}xhttp",
		  "mode": "auto"
		},
		"sockopt": {
		  "trustedXForwardedFor": ["X-Forwarded-For"]
		}
	  }
	}
]
}
EOF
    elif [[ -z "${3:-}" ]]; then
        rm ${XRAY_CONF_DIR}/15_VLESS_XHTTP_TLS_inbounds.json >/dev/null 2>&1
    fi
    if echo "${selectCustomInstallType}" | grep -q ",3," || [[ "$1" == "all" ]]; then
        fallbacksList=${fallbacksList}',{"path":"/'${customPath}'vws","dest":31299,"xver":1}'
        cat <<EOF >${XRAY_CONF_DIR}/05_VMess_WS_inbounds.json
{
    "inbounds":[
        {
          "listen": "127.0.0.1",
          "port": 31299,
          "protocol": "vmess",
          "tag":"VMessWS",
          "settings": {
            "clients": $(initXrayClients 3)
          },
          "streamSettings": {
            "network": "ws",
            "security": "none",
            "wsSettings": {
              "acceptProxyProtocol": true,
              "path": "/${customPath}vws"
            }
          }
        }
    ]
}
EOF
    elif [[ -z "${3:-}" ]]; then
        rm ${XRAY_CONF_DIR}/05_VMess_WS_inbounds.json >/dev/null 2>&1
    fi
    # VLESS_gRPC - 已移除，推荐使用XHTTP
    # gRPC协议已废弃，清理旧配置文件
    if [[ -z "${3:-}" ]]; then
        rm ${XRAY_CONF_DIR}/06_VLESS_gRPC_inbounds.json >/dev/null 2>&1
    fi

    # VLESS Vision
    if echo "${selectCustomInstallType}" | grep -q ",0," || [[ "$1" == "all" ]]; then

        cat <<EOF >${XRAY_CONF_DIR}/02_VLESS_TCP_inbounds.json
{
    "inbounds":[
        {
          "port": ${port},
          "protocol": "vless",
          "tag":"VLESSTCP",
          "settings": {
            "clients":$(initXrayClients 0),
            "decryption": "none",
            "fallbacks": [
                ${fallbacksList}
            ]
          },
          "streamSettings": {
            "network": "tcp",
            "security": "tls",
            "tlsSettings": {
              "alpn": ["h2", "http/1.1"],
              "rejectUnknownSni": true,
              "minVersion": "1.2",
              "certificates": [
                {
                  "certificateFile": "${TLS_DIR}/${domain}.crt",
                  "keyFile": "${TLS_DIR}/${domain}.key"
                }
              ]
            }
          }
        }
    ]
}
EOF
    elif [[ -z "${3:-}" ]]; then
        rm ${XRAY_CONF_DIR}/02_VLESS_TCP_inbounds.json >/dev/null 2>&1
        rm -f "${nginxConfigPath}http_redirect.conf"
    fi

    # VLESS_TCP/reality
    if echo "${selectCustomInstallType}" | grep -q ",7," || [[ "$1" == "all" ]]; then
        echoContent skyBlue "\n===================== 配置VLESS+Reality =====================\n"

        initXrayRealityPort "${portKeep}" "${portSkip}" ${portExtra:+"${portExtra}"}
        initRealityClientServersName
        initRealityKey
        initRealityShortIds
        initRealityMldsa65
        cat <<EOF >${XRAY_CONF_DIR}/07_VLESS_vision_reality_inbounds.json
{
  "inbounds": [
    {
      "tag": "dokodemo-in-VLESSReality",
      "port": ${realityPort},
      "protocol": "dokodemo-door",
      "settings": {
        "address": "127.0.0.1",
        "port": 45987,
        "network": "tcp"
      },
      "sniffing": {
        "enabled": true,
        "destOverride": [
          "tls"
        ],
        "routeOnly": true
      }
    },
    {
      "listen": "127.0.0.1",
      "port": 45987,
      "protocol": "vless",
      "settings": {
        "clients": $(initXrayClients 7),
        "decryption": "none"
      },
      "streamSettings": {
        "network": "tcp",
        "security": "reality",
        "realitySettings": {
          "show": false,
          "target": "${realityDestHost:-${realityServerName}}:${realityDomainPort}",
          "xver": 0,
          "serverNames": [
            "${realityServerName}"
          ],
          "privateKey": "${realityPrivateKey}",
          "publicKey": "${realityPublicKey}",
          "mldsa65Seed": "${realityMldsa65Seed}",
          "mldsa65Verify": "${realityMldsa65Verify}",
          "minClientVer": "${REALITY_MIN_CLIENT_VER}",
          "maxTimeDiff": 60000,
          "shortIds": [
            "${realityShortId1}",
            "${realityShortId2}"
          ]
        }
      },
      "sniffing": {
        "enabled": true,
        "destOverride": [
          "http",
          "tls",
          "quic"
        ],
        "routeOnly": true
      }
    }
  ],
  "routing": {
    "rules": [
      {
        "inboundTag": [
          "dokodemo-in"
        ],
        "domain": [
          "${realityServerName}"
        ],
        "outboundTag": "z_direct_outbound"
      },
      {
        "inboundTag": [
          "dokodemo-in"
        ],
        "outboundTag": "blackhole_out"
      }
    ]
  }
}
EOF
    # 上方两条 dokodemo-in 规则永不命中（tag 是精确字符串匹配），是有意保留的 dead routing：
    # Reality 靠内层 realitySettings.target 兜底反代真实伪装站，改成命中会让鉴权失败或暴露
    # fingerprint。不要"修"它们。
    elif [[ -z "${3:-}" ]]; then
        rm ${XRAY_CONF_DIR}/07_VLESS_vision_reality_inbounds.json >/dev/null 2>&1
        rm ${XRAY_CONF_DIR}/08_VLESS_vision_gRPC_inbounds.json >/dev/null 2>&1
    fi

    # Hysteria2（Xray 原生）：证书用 0 的域名，masquerade 用伪装站
    local hy17File="${XRAY_CONF_DIR}/17_hysteria_inbounds.json"
    if echo "${selectCustomInstallType}" | grep -q ",17," || [[ "$1" == "all" ]]; then
        if ! xrayHysteriaSupported; then
            echoContent yellow " ---> $(t HY2_XRAY_TOO_OLD "$(xrayInstalledVersion)" "${HYSTERIA_XRAY_MIN_VERSION}")"
        elif [[ -z "${3:-}" && "${previousCoreKind:-}" != "2" ]] && ! hysteriaSidecarConfirm; then
            # 没答应换：这次不装 17，旁挂的 6 连同它自己的账号原样留着。留着 17 的文件，随后的 cleanUp 会照样把 6 删掉。
            # 从 sing-box 内核换过来时不问：它的 6 随整套协议一起删，答否也留不住
            rm -f "${hy17File}"
            echoContent yellow " ---> $(t HY2_MIGRATE_SKIPPED)"
        else
            echoContent skyBlue "\n================== $(t CONFIG_PROTOCOL_TITLE "$(getProtocolDisplayName 17)") ==================\n"
            local hy17OldPort=${hysteria2InboundPort} hy17Site= hy17Json=
            initXrayHysteriaPort "${portKeep}" "${portSkip}"
            initHysteria2Network xray
            hy17Site=${nginxStaticPath%/}
            if ! hy17Json=$(hysteriaXrayInboundJson "${hysteria17Port}" "$(initXrayClients 17)" "${domain}" \
                "${hysteria2ClientDownloadSpeed}" "${hysteria2ClientUploadSpeed}" \
                "${hysteria2ObfsType}" "${hysteria2ObfsPassword}" "${hy17Site}") ||
                ! jsonWriteFile "${hy17File}" "${hy17Json}" false; then
                echoContent red " ---> $(t HY2_WRITE_FAILED)"
                exit 1
            fi
            # 追加安装（菜单 4）先过内核校验、不过就把 17 原样撤回：跳跃规则留给它验过之后再动
            if [[ -z "${3:-}" ]]; then
                hysteria2HoppingFollow "${hy17OldPort}" "${hysteria17Port}"
            fi
        fi
    elif [[ -z "${3:-}" && -f "${hy17File}" ]]; then
        removeProtocolPortHopping hysteria2 "${hy17File}"
        rm -f "${hy17File}"
    fi
    installSniffing
    if [[ -z "${3:-}" ]]; then
        removeXrayOutbound wireguard_out_IPv4_route
        removeXrayOutbound wireguard_out_IPv6_route
        removeXrayOutbound wireguard_outbound
        removeXrayOutbound IPv4_out
        removeXrayOutbound IPv6_out
        removeXrayOutbound socks5_outbound
        removeXrayOutbound blackhole_out
        removeXrayOutbound wireguard_out_IPv6
        removeXrayOutbound wireguard_out_IPv4
        addXrayOutbound z_direct_outbound
        addXrayOutbound blackhole_out
    fi
}

# 初始化sing-box配置文件
initSingBoxConfig() {
    echoContent skyBlue "\n进度 $2/${totalProgress} : 初始化sing-box配置"

    echo
    # 二进制预检：本函数依赖 ${SINGBOX_BIN} 生成 UUID。
    # 主安装路径已在 installSingBox 失败时退出，这里是 belt-and-suspenders，覆盖独立调用。
    if [[ ! -f "${SINGBOX_BIN}" ]]; then
        echoContent red " ---> sing-box 二进制不存在，无法初始化配置"
        echoContent yellow "     预期路径: ${SINGBOX_BIN}"
        exit 1
    fi
    # 端口查重：非追加的自定义安装里没选的协议随后会被删，旧端口不算占用
    local portKeep=${selectCustomInstallType}
    if [[ "$1" == "all" || -n "${3:-}" ]]; then
        portKeep=
    fi
    # 去掉 11 的入站与对外监听，正在服务的 nginx 重读后才能把旧端口给下一个协议。
    if [[ -n "${portKeep}" && "${portKeep}" != *",11,"* ]]; then
        local httpUpgradeConf="${nginxConfigPath}sing_box_VMess_HTTPUpgrade.conf" reloadNginx=
        [[ -f "${httpUpgradeConf}" && -n $(nginxPids) ]] && reloadNginx=1
        rm -f "${SINGBOX_FRAGMENT_DIR}/11_VMess_HTTPUpgrade_inbounds.json" "${httpUpgradeConf}" || exit 1
        if [[ -n "${reloadNginx}" ]] && ! { nginx -t && nginx -s reload; }; then
            echoContent red " ---> $(t HTTPUPGRADE_NGINX_RELOAD_FAILED)"
            exit 1
        fi
    fi
    local uuid=
    local addClientsStatus=
    local sslDomain=
    if [[ -n "${domain}" ]]; then
        sslDomain="${domain}"
    elif [[ -n "${currentHost}" ]]; then
        sslDomain="${currentHost}"
    fi
    if reuseInstallAccounts "${3:-}"; then
        addClientsStatus=true
    fi

    if [[ -z "${addClientsStatus}" ]]; then
        readInstallAccount "${SINGBOX_BIN} generate uuid"
    fi

    if [[ -z "${addClientsStatus}" && -z "${uuid}" ]]; then
        addClientsStatus=
        echoContent red "\n ---> uuid读取错误，随机生成"
        uuid=$(${SINGBOX_BIN} generate uuid)
    fi

    if [[ -n "${uuid}" ]]; then
        currentClients='[{"uuid":"'${uuid}'","flow":"xtls-rprx-vision","name":"'${customEmail}'"}]'
        echoContent yellow "\n ${customEmail}:${uuid}"
    fi

    # VLESS Vision
    if echo "${selectCustomInstallType}" | grep -q ",0," || [[ "$1" == "all" ]]; then
        echoContent yellow "\n===================== 配置VLESS+Vision =====================\n"
        echoContent skyBlue "\n开始配置VLESS+Vision协议端口"
        echo
        mapfile -t result < <(initSingBoxPort "${singBoxVLESSVisionPort}" 0 "${portKeep}")
        echoContent green "\n ---> VLESS_Vision端口：${result[-1]}"

        checkDNSIP "${domain}"
        removeNginxDefaultConf
        handleSingBox stop

        checkPortOpen "${result[-1]}" "${domain}"
        cat <<EOF >${SINGBOX_FRAGMENT_DIR}/02_VLESS_TCP_inbounds.json
{
    "inbounds":[
        {
          "type": "vless",
          "listen":"::",
          "listen_port":${result[-1]},
          "tag":"VLESSTCP",
          "users":$(initSingBoxClients 0),
          "tls":{
            "server_name": "${sslDomain}",
            "enabled": true,
            "certificate_path": "${TLS_DIR}/${sslDomain}.crt",
            "key_path": "${TLS_DIR}/${sslDomain}.key"
          }
        }
    ]
}
EOF
    elif [[ -z "${3:-}" ]]; then
        rm ${SINGBOX_FRAGMENT_DIR}/02_VLESS_TCP_inbounds.json >/dev/null 2>&1
    fi

    if echo "${selectCustomInstallType}" | grep -q ",1," || [[ "$1" == "all" ]]; then
        echoContent yellow "\n===================== 配置VLESS+WS =====================\n"
        echoContent skyBlue "\n开始配置VLESS+WS协议端口"
        echo
        mapfile -t result < <(initSingBoxPort "${singBoxVLESSWSPort}" 1 "${portKeep}")
        echoContent green "\n ---> VLESS_WS端口：${result[-1]}"

        checkDNSIP "${domain}"
        removeNginxDefaultConf
        handleSingBox stop
        local vlessWSPath=${singBoxVLESSWSPath#/}
        randomPathFunction "" "${vlessWSPath%ws}"
        checkPortOpen "${result[-1]}" "${domain}"
        cat <<EOF >${SINGBOX_FRAGMENT_DIR}/03_VLESS_WS_inbounds.json
{
    "inbounds":[
        {
          "type": "vless",
          "listen":"::",
          "listen_port":${result[-1]},
          "tag":"VLESSWS",
          "users":$(initSingBoxClients 1),
          "tls":{
            "server_name": "${sslDomain}",
            "enabled": true,
            "certificate_path": "${TLS_DIR}/${sslDomain}.crt",
            "key_path": "${TLS_DIR}/${sslDomain}.key"
          },
          "transport": {
            "type": "ws",
            "path": "/${currentPath}ws",
            "max_early_data": 2048,
            "early_data_header_name": "Sec-WebSocket-Protocol"
          }
        }
    ]
}
EOF
    elif [[ -z "${3:-}" ]]; then
        rm ${SINGBOX_FRAGMENT_DIR}/03_VLESS_WS_inbounds.json >/dev/null 2>&1
    fi

    if echo "${selectCustomInstallType}" | grep -q ",3," || [[ "$1" == "all" ]]; then
        echoContent yellow "\n===================== 配置VMess+ws =====================\n"
        echoContent skyBlue "\n开始配置VMess+ws协议端口"
        echo
        mapfile -t result < <(initSingBoxPort "${singBoxVMessWSPort}" 3 "${portKeep}")
        echoContent green "\n ---> VMess_ws端口：${result[-1]}"

        checkDNSIP "${domain}"
        removeNginxDefaultConf
        handleSingBox stop
        randomPathFunction "" "${singBoxVMessWSPath#/}"
        checkPortOpen "${result[-1]}" "${domain}"
        cat <<EOF >${SINGBOX_FRAGMENT_DIR}/05_VMess_WS_inbounds.json
{
    "inbounds":[
        {
          "type": "vmess",
          "listen":"::",
          "listen_port":${result[-1]},
          "tag":"VMessWS",
          "users":$(initSingBoxClients 3),
          "tls":{
            "server_name": "${sslDomain}",
            "enabled": true,
            "certificate_path": "${TLS_DIR}/${sslDomain}.crt",
            "key_path": "${TLS_DIR}/${sslDomain}.key"
          },
          "transport": {
            "type": "ws",
            "path": "/${currentPath}",
            "max_early_data": 2048,
            "early_data_header_name": "Sec-WebSocket-Protocol"
          }
        }
    ]
}
EOF
    elif [[ -z "${3:-}" ]]; then
        rm ${SINGBOX_FRAGMENT_DIR}/05_VMess_WS_inbounds.json >/dev/null 2>&1
    fi

    # VLESS_Reality_Vision
    if echo "${selectCustomInstallType}" | grep -q ",7," || [[ "$1" == "all" ]]; then
        echoContent yellow "\n================= 配置VLESS+Reality+Vision =================\n"
        initRealityClientServersName
        initRealityKey
        initRealityShortIds
        echoContent skyBlue "\n开始配置VLESS+Reality+Vision协议端口"
        echo
        mapfile -t result < <(initSingBoxPort "${singBoxVLESSRealityVisionPort}" 7 "${portKeep}")
        echoContent green "\n ---> VLESS_Reality_Vision端口：${result[-1]}"
        cat <<EOF >${SINGBOX_FRAGMENT_DIR}/07_VLESS_vision_reality_inbounds.json
{
  "inbounds": [
    {
      "type": "vless",
      "listen":"::",
      "listen_port":${result[-1]},
      "tag": "VLESSReality",
      "users":$(initSingBoxClients 7),
      "tls": {
        "enabled": true,
        "server_name": "${realityServerName}",
        "reality": {
            "enabled": true,
            "handshake":{
                "server": "${realityDestHost:-${realityServerName}}",
                "server_port":${realityDomainPort}
            },
            "private_key": "${realityPrivateKey}",
            "short_id": [
                "${realityShortId1}",
                "${realityShortId2}"
            ]
        }
      }
    }
  ]
}
EOF
    elif [[ -z "${3:-}" ]]; then
        rm ${SINGBOX_FRAGMENT_DIR}/07_VLESS_vision_reality_inbounds.json >/dev/null 2>&1
    fi

    # VLESS+Reality+gRPC - 已移除，推荐使用XHTTP
    # 清理旧配置文件
    if [[ -z "${3:-}" ]]; then
        rm ${SINGBOX_FRAGMENT_DIR}/08_VLESS_vision_gRPC_inbounds.json >/dev/null 2>&1
    fi

    if echo "${selectCustomInstallType}" | grep -q ",6," || [[ "$1" == "all" ]]; then
        echoContent yellow "\n================== 配置 Hysteria2 ==================\n"
        echoContent skyBlue "\n开始配置Hysteria2协议端口"
        echo
        local hysteria2OldPort=${hysteria2InboundPort}
        mapfile -t result < <(initSingBoxPort "${hysteria2InboundPort}" 6 "${portKeep}")
        echoContent green "\n ---> Hysteria2端口：${result[-1]}"
        initHysteria2Network

        # masquerade 用伪装站的静态文件，sing-box 内核没装过就先装一个
        local hysteria2SiteDir= hysteria2Json=
        if ! blogSiteTemplate >/dev/null; then
            nginxBlog
        fi
        if blogSiteTemplate >/dev/null; then
            hysteria2SiteDir=${nginxStaticPath%/}
        fi
        if [[ -z "${hysteria2SiteDir}" ]]; then
            echoContent yellow " ---> $(t HY2_MASQUERADE_NONE)"
        fi
        if ! hysteria2Json=$(hysteria2InboundJson "${result[-1]}" "$(initSingBoxClients 6)" "${sslDomain}" \
            "${hysteria2ClientDownloadSpeed}" "${hysteria2ClientUploadSpeed}" \
            "${hysteria2ObfsType}" "${hysteria2ObfsPassword}" "${hysteria2SiteDir}") ||
            ! jsonWriteFile "${SINGBOX_FRAGMENT_DIR}/06_hysteria2_inbounds.json" "${hysteria2Json}" false; then
            echoContent red " ---> $(t HY2_WRITE_FAILED)"
            exit 1
        fi
        hysteria2HoppingFollow "${hysteria2OldPort}" "${result[-1]}"
    elif [[ -z "${3:-}" && -f "${SINGBOX_FRAGMENT_DIR}/06_hysteria2_inbounds.json" ]]; then
        removeProtocolPortHopping hysteria2 "${SINGBOX_FRAGMENT_DIR}/06_hysteria2_inbounds.json"
        rm -f "${SINGBOX_FRAGMENT_DIR}/06_hysteria2_inbounds.json"
    fi

    if echo "${selectCustomInstallType}" | grep -q ",4," || [[ "$1" == "all" ]]; then
        echoContent yellow "\n================== 配置 Trojan ==================\n"
        echoContent skyBlue "\n开始配置Trojan协议端口"
        echo
        mapfile -t result < <(initSingBoxPort "${singBoxTrojanPort}" 4 "${portKeep}")
        echoContent green "\n ---> Trojan端口：${result[-1]}"
        cat <<EOF >${SINGBOX_FRAGMENT_DIR}/04_trojan_TCP_inbounds.json
{
    "inbounds": [
        {
            "type": "trojan",
            "tag": "trojanTCP",
            "listen": "::",
            "listen_port": ${result[-1]},
            "users": $(initSingBoxClients 4),
            "tls": {
                "enabled": true,
                "server_name":"${sslDomain}",
                "certificate_path": "${TLS_DIR}/${sslDomain}.crt",
                "key_path": "${TLS_DIR}/${sslDomain}.key"
            }
        }
    ]
}
EOF
    elif [[ -z "${3:-}" ]]; then
        rm ${SINGBOX_FRAGMENT_DIR}/04_trojan_TCP_inbounds.json >/dev/null 2>&1
    fi

    if echo "${selectCustomInstallType}" | grep -q ",9," || [[ "$1" == "all" ]]; then
        echoContent yellow "\n==================== 配置 Tuic =====================\n"
        echoContent skyBlue "\n开始配置Tuic协议端口"
        echo
        # 旁挂到 Xray 机上时 Xray 接着跑，17 的 UDP 端口它绑不了
        local xrayUdpPorts=()
        [[ "${coreKind}" == "1" && -n "${3:-}" ]] && mapfile -t xrayUdpPorts < <(configuredPorts "${XRAY_CONF_DIR}" udp)
        mapfile -t result < <(initSingBoxPort "${singBoxTuicPort}" 9 "${portKeep}" "${xrayUdpPorts[@]}")
        echoContent green "\n ---> Tuic端口：${result[-1]}"
        initTuicProtocol
        cat <<EOF >${SINGBOX_FRAGMENT_DIR}/09_tuic_inbounds.json
{
     "inbounds": [
        {
            "type": "tuic",
            "listen": "::",
            "tag": "singbox-tuic-in",
            "listen_port": ${result[-1]},
            "users": $(initSingBoxClients 9),
            "congestion_control": "${tuicAlgorithm}",
            "auth_timeout": "3s",
            "zero_rtt_handshake": false,
            "heartbeat": "10s",
            "tls": {
                "enabled": true,
                "server_name":"${sslDomain}",
                "alpn": [
                    "h3"
                ],
                "certificate_path": "${TLS_DIR}/${sslDomain}.crt",
                "key_path": "${TLS_DIR}/${sslDomain}.key"
            }
        }
    ]
}
EOF
    elif [[ -z "${3:-}" ]]; then
        rm ${SINGBOX_FRAGMENT_DIR}/09_tuic_inbounds.json >/dev/null 2>&1
    fi

    if echo "${selectCustomInstallType}" | grep -q ",10," || [[ "$1" == "all" ]]; then
        echoContent yellow "\n==================== 配置 Naive =====================\n"
        echoContent skyBlue "\n开始配置Naive协议端口"
        echo
        mapfile -t result < <(initSingBoxPort "${singBoxNaivePort}" 10 "${portKeep}")
        echoContent green "\n ---> Naive端口：${result[-1]}"
        cat <<EOF >${SINGBOX_FRAGMENT_DIR}/10_naive_inbounds.json
{
     "inbounds": [
        {
            "type": "naive",
            "listen": "::",
            "tag": "singbox-naive-in",
            "listen_port": ${result[-1]},
            "users": $(initSingBoxClients 10),
            "tls": {
                "enabled": true,
                "server_name":"${sslDomain}",
                "certificate_path": "${TLS_DIR}/${sslDomain}.crt",
                "key_path": "${TLS_DIR}/${sslDomain}.key"
            }
        }
    ]
}
EOF
    elif [[ -z "${3:-}" ]]; then
        rm ${SINGBOX_FRAGMENT_DIR}/10_naive_inbounds.json >/dev/null 2>&1
    fi
    if echo "${selectCustomInstallType}" | grep -q ",11," || [[ "$1" == "all" ]]; then
        echoContent yellow "\n===================== 配置VMess+HTTPUpgrade =====================\n"
        echoContent skyBlue "\n开始配置VMess+HTTPUpgrade协议端口"
        echo
        mapfile -t result < <(initSingBoxPort "${singBoxVMessHTTPUpgradePort}" 11 "${portKeep}")
        echoContent green "\n ---> VMess_HTTPUpgrade端口：${result[-1]}"

        checkDNSIP "${domain}"
        removeNginxDefaultConf
        handleSingBox stop
        randomPathFunction "" "${singBoxVMessHTTPUpgradePath#/}"
        rm -rf "${nginxConfigPath}sing_box_VMess_HTTPUpgrade.conf" >/dev/null 2>&1
        checkPortOpen "${result[-1]}" "${domain}"
        singBoxNginxConfig "$1" "${result[-1]}"
        bootStartup nginx
        cat <<EOF >${SINGBOX_FRAGMENT_DIR}/11_VMess_HTTPUpgrade_inbounds.json
{
    "inbounds":[
        {
          "type": "vmess",
          "listen":"127.0.0.1",
          "listen_port":31306,
          "tag":"VMessHTTPUpgrade",
          "users":$(initSingBoxClients 11),
          "transport": {
            "type": "httpupgrade",
            "path": "/${currentPath}"
          }
        }
    ]
}
EOF
    fi

    if echo "${selectCustomInstallType}" | grep -q ",13," || [[ "$1" == "all" ]]; then
        echoContent yellow "\n================== 配置 AnyTLS ==================\n"
        echoContent skyBlue "\n开始配置AnyTLS协议端口"
        echo
        mapfile -t result < <(initSingBoxPort "${singBoxAnyTLSPort}" 13 "${portKeep}")
        echoContent green "\n ---> AnyTLS端口：${result[-1]}"
        cat <<EOF >${SINGBOX_FRAGMENT_DIR}/13_anytls_inbounds.json
{
    "inbounds": [
        {
            "type": "anytls",
            "listen": "::",
            "tag":"anytls",
            "listen_port": ${result[-1]},
            "users": $(initSingBoxClients 13),
            "tls": {
                "enabled": true,
                "server_name":"${sslDomain}",
                "certificate_path": "${TLS_DIR}/${sslDomain}.crt",
                "key_path": "${TLS_DIR}/${sslDomain}.key"
            }
        }
    ]
}
EOF
    elif [[ -z "${3:-}" ]]; then
        rm ${SINGBOX_FRAGMENT_DIR}/13_anytls_inbounds.json >/dev/null 2>&1
    fi

    # Shadowsocks 2022
    if echo "${selectCustomInstallType}" | grep -q ",14," || [[ "$1" == "all" ]]; then
        echoContent yellow "\n================== 配置 Shadowsocks 2022 ==================\n"
        echoContent skyBlue "\n开始配置Shadowsocks 2022协议"
        echo
        initSS2022Config "${portKeep}"
        # 先算 users 再写文件：沿用存量 uPSK 要读的就是这份旧文件
        local ss2022Users
        ss2022Users=$(initSingBoxClients 14)
        cat <<EOF >${SINGBOX_FRAGMENT_DIR}/14_ss2022_inbounds.json
{
    "inbounds": [
        {
            "type": "shadowsocks",
            "listen": "::",
            "tag": "ss2022-in",
            "listen_port": ${ss2022Port},
            "method": "${ss2022Method}",
            "password": "${ss2022ServerKey}",
            "users": ${ss2022Users},
            "multiplex": {
                "enabled": true
            }
        }
    ]
}
EOF
        echoContent green " ---> Shadowsocks 2022配置完成"
    elif [[ -z "${3:-}" ]]; then
        rm ${SINGBOX_FRAGMENT_DIR}/14_ss2022_inbounds.json >/dev/null 2>&1
    fi

    # ShadowTLS v3 + SS2022
    if echo "${selectCustomInstallType}" | grep -q ",16," || [[ "$1" == "all" ]]; then
        echoContent yellow "\n================== $(t CONFIG_PROTOCOL_TITLE "ShadowTLS+SS2022") ==================\n"
        mapfile -t result < <(initSingBoxPort "${singBoxShadowTlsPort}" 16 "${portKeep}")
        echoContent green "\n ---> ShadowTLS端口：${result[-1]}"
        initShadowTlsConfig
        jsonWriteFile "${SINGBOX_FRAGMENT_DIR}/16_shadowtls_inbounds.json" \
            "$(shadowTlsWithInnerUsers "$(shadowTlsInbound "${result[-1]}" "${shadowTlsTarget}" "${shadowTlsServerKey}" "$(initSingBoxClients 16)")")" false
    elif [[ -z "${3:-}" ]]; then
        rm ${SINGBOX_FRAGMENT_DIR}/16_shadowtls_inbounds.json >/dev/null 2>&1
    fi

    if [[ -z "${3:-}" ]]; then
        removeSingBoxConfig wireguard_endpoints_IPv4_route
        removeSingBoxConfig wireguard_endpoints_IPv6_route
        removeSingBoxConfig wireguard_endpoints_IPv4
        removeSingBoxConfig wireguard_endpoints_IPv6

        removeSingBoxConfig IPv4_out
        removeSingBoxConfig IPv6_out
        removeSingBoxConfig IPv6_route
        removeSingBoxConfig block
        removeSingBoxConfig cn_block_outbound
        removeSingBoxConfig cn_block_route
        removeSingBoxConfig 01_direct_outbound
        removeSingBoxConfig socks5_outbound.json
        removeSingBoxConfig block_domain_outbound
        removeSingBoxConfig dns

        # 确保基础 direct 出站存在，sing-box 需要至少一个默认出站
        cat <<EOF >${SINGBOX_FRAGMENT_DIR}/01_direct_outbound.json
{
    "outbounds": [
        {
            "type": "direct",
            "tag": "direct"
        }
    ]
}
EOF
    fi
}
# 每次查看账号都整份重写：各协议按人往文件里追加，不清的话端口改过之后旧链接一直留着
initSubscribeLocalConfig() {
    rm -rf "${SUBSCRIBE_LOCAL_DIR}"/default/* "${SUBSCRIBE_LOCAL_DIR}"/clashMeta/* "${SUBSCRIBE_LOCAL_DIR}"/sing-box/*
}
# shareQrCode TITLE LINK → 在终端里画分享链接的二维码。只在本机生成：链接含 UUID，交给第三方网站就是把凭据发出去。
# stdout 不是终端（订阅重建把账号输出丢进 /dev/null，每个成员每个协议画一遍是白耗）或没有 qrencode 时什么都不打
shareQrCode() {
    [[ -t 1 ]] && command -v qrencode >/dev/null 2>&1 || return 0
    [[ -n "$1" ]] && echoContent yellow "$1"
    printf '%s' "$2" | qrencode -m 1 -t UTF8
}

# 通用
defaultBase64Code() {
    local type=$1
    local port=$2
    local email=$3
    local id=$4
    local add=$5
    local path=$6
    local user=
    user=$(echo "${email}" | awk -F "[-]" '{print $1}')
    if [[ ! -f "${SUBSCRIBE_LOCAL_DIR}/sing-box/${user}" ]]; then
        echo [] >"${SUBSCRIBE_LOCAL_DIR}/sing-box/${user}"
    fi
    local singBoxSubscribeLocalConfig= link vmessJson
    if [[ "${type}" == "vlesstcp" ]]; then

        echoContent yellow " ---> 通用格式(VLESS+TCP+TLS_Vision)"
        link="vless://${id}@${currentHost}:${port}?encryption=none&security=tls&type=tcp&host=${currentHost}&fp=chrome&headerType=none&sni=${currentHost}&flow=xtls-rprx-vision#${email}"
        echoContent green "    ${link}\n"

        echoContent yellow " ---> 格式化明文(VLESS+TCP+TLS_Vision)"
        echoContent green "协议类型:VLESS，地址:${currentHost}，端口:${port}，用户ID:${id}，安全:tls，client-fingerprint: chrome，传输方式:tcp，flow:xtls-rprx-vision，账户名:${email}\n"
        printf '%s\n' "${link}" >>"${SUBSCRIBE_LOCAL_DIR}/default/${user}"
        cat <<EOF >>"${SUBSCRIBE_LOCAL_DIR}/clashMeta/${user}"
  - name: "${email}"
    type: vless
    server: ${currentHost}
    port: ${port}
    uuid: ${id}
    network: tcp
    tls: true
    udp: true
    flow: xtls-rprx-vision
    client-fingerprint: chrome
EOF
        singBoxSubscribeLocalConfig=$(jq -r ". += [{\"tag\":\"${email}\",\"type\":\"vless\",\"server\":\"${currentHost}\",\"server_port\":${port},\"uuid\":\"${id}\",\"flow\":\"xtls-rprx-vision\",\"tls\":{\"enabled\":true,\"server_name\":\"${currentHost}\",\"utls\":{\"enabled\":true,\"fingerprint\":\"chrome\"}},\"packet_encoding\":\"xudp\"}]" "${SUBSCRIBE_LOCAL_DIR}/sing-box/${user}")
        echo "${singBoxSubscribeLocalConfig}" | jq . >"${SUBSCRIBE_LOCAL_DIR}/sing-box/${user}"

        shareQrCode " ---> 二维码 VLESS(VLESS+TCP+TLS_Vision)" "$(tail -n 1 "${SUBSCRIBE_LOCAL_DIR}/default/${user}")"

    elif [[ "${type}" == "vmessws" ]]; then
        vmessJson="{\"port\":${port},\"ps\":\"${email}\",\"tls\":\"tls\",\"id\":\"${id}\",\"aid\":0,\"v\":2,\"host\":\"${currentHost}\",\"type\":\"none\",\"path\":\"${path}\",\"net\":\"ws\",\"add\":\"${add}\",\"scy\":\"aes-128-gcm\",\"peer\":\"${currentHost}\",\"sni\":\"${currentHost}\"}"
        qrCodeBase64Default=$(echo -n "${vmessJson}" | base64 | tr -d '\n')
        qrCodeBase64Default="${qrCodeBase64Default// /}"

        echoContent yellow " ---> 通用json(VMess+WS+TLS)"
        echoContent green "    ${vmessJson}\n"
        echoContent yellow " ---> 通用vmess(VMess+WS+TLS)链接"
        echoContent green "    vmess://${qrCodeBase64Default}\n"

        cat <<EOF >>"${SUBSCRIBE_LOCAL_DIR}/default/${user}"
vmess://${qrCodeBase64Default}
EOF
        cat <<EOF >>"${SUBSCRIBE_LOCAL_DIR}/clashMeta/${user}"
  - name: "${email}"
    type: vmess
    server: ${add}
    port: ${port}
    uuid: ${id}
    alterId: 0
    cipher: auto
    udp: true
    tls: true
    client-fingerprint: chrome
    servername: ${currentHost}
    network: ws
    ws-opts:
      path: ${path}
      headers:
        Host: ${currentHost}
EOF
        # xudp 两种服务端都认；packetaddr 只有 sing-box 认，Xray 上 UDP 全丢。security 不能留给 auto：
        # sing-box 在 TLS 上把它换成 zero，Xray 26.7.11 起的服务端拒收（unknown security type）
        singBoxSubscribeLocalConfig=$(jq -r ". += [{\"tag\":\"${email}\",\"type\":\"vmess\",\"server\":\"${add}\",\"server_port\":${port},\"uuid\":\"${id}\",\"alter_id\":0,\"security\":\"aes-128-gcm\",\"tls\":{\"enabled\":true,\"server_name\":\"${currentHost}\",\"utls\":{\"enabled\":true,\"fingerprint\":\"chrome\"}},\"packet_encoding\":\"xudp\",\"transport\":{\"type\":\"ws\",\"path\":\"${path}\",\"max_early_data\":2048,\"early_data_header_name\":\"Sec-WebSocket-Protocol\"}}]" "${SUBSCRIBE_LOCAL_DIR}/sing-box/${user}")

        echo "${singBoxSubscribeLocalConfig}" | jq . >"${SUBSCRIBE_LOCAL_DIR}/sing-box/${user}"

        shareQrCode " ---> 二维码 vmess(VMess+WS+TLS)" "$(tail -n 1 "${SUBSCRIBE_LOCAL_DIR}/default/${user}")"

    elif [[ "${type}" == "vlessws" ]]; then

        echoContent yellow " ---> 通用格式(VLESS+WS+TLS)"
        link="vless://${id}@${add}:${port}?encryption=none&security=tls&type=ws&host=${currentHost}&sni=${currentHost}&fp=chrome&path=${path}#${email}"
        echoContent green "    ${link}\n"

        echoContent yellow " ---> 格式化明文(VLESS+WS+TLS)"
        echoContent green "    协议类型:VLESS，地址:${add}，伪装域名/SNI:${currentHost}，端口:${port}，client-fingerprint: chrome,用户ID:${id}，安全:tls，传输方式:ws，路径:${path}，账户名:${email}\n"

        printf '%s\n' "${link}" >>"${SUBSCRIBE_LOCAL_DIR}/default/${user}"
        cat <<EOF >>"${SUBSCRIBE_LOCAL_DIR}/clashMeta/${user}"
  - name: "${email}"
    type: vless
    server: ${add}
    port: ${port}
    uuid: ${id}
    udp: true
    tls: true
    network: ws
    client-fingerprint: chrome
    servername: ${currentHost}
    ws-opts:
      path: ${path}
      headers:
        Host: ${currentHost}
EOF

        singBoxSubscribeLocalConfig=$(jq -r ". += [{\"tag\":\"${email}\",\"type\":\"vless\",\"server\":\"${add}\",\"server_port\":${port},\"uuid\":\"${id}\",\"tls\":{\"enabled\":true,\"server_name\":\"${currentHost}\",\"utls\":{\"enabled\":true,\"fingerprint\":\"chrome\"}},\"multiplex\":{\"enabled\":false,\"protocol\":\"smux\",\"max_streams\":32},\"packet_encoding\":\"xudp\",\"transport\":{\"type\":\"ws\",\"path\":\"${path}\",\"headers\":{\"Host\":\"${currentHost}\"}}}]" "${SUBSCRIBE_LOCAL_DIR}/sing-box/${user}")
        echo "${singBoxSubscribeLocalConfig}" | jq . >"${SUBSCRIBE_LOCAL_DIR}/sing-box/${user}"

        shareQrCode " ---> 二维码 VLESS(VLESS+WS+TLS)" "$(tail -n 1 "${SUBSCRIBE_LOCAL_DIR}/default/${user}")"

    elif [[ "${type}" == "vlessXHTTP" ]]; then
        local pqvParam
        pqvParam=$(realityPqvParam "${currentRealityMldsa65Verify}")

        echoContent yellow " ---> 通用格式(VLESS+reality+XHTTP)"
        link="vless://${id}@$(uriHost "$(getPublicIP)"):${port}?encryption=none&security=reality${pqvParam}&type=xhttp&sni=${xrayVLESSRealityXHTTPServerName}&fp=chrome&path=${path}&pbk=${currentRealityXHTTPPublicKey}&sid=${currentRealityXHTTPShortId}&support-x25519mlkem768=true#${email}"
        echoContent green "    ${link}\n"

        echoContent yellow " ---> 格式化明文(VLESS+reality+XHTTP)"
        echoContent green "协议类型:VLESS reality，地址:$(getPublicIP)，publicKey:${currentRealityXHTTPPublicKey}，shortId: ${currentRealityXHTTPShortId}${currentRealityMldsa65Verify:+，pqv=${currentRealityMldsa65Verify}}，serverNames：${xrayVLESSRealityXHTTPServerName}，端口:${port}，路径：${path}，SNI:${xrayVLESSRealityXHTTPServerName}，伪装域名:${xrayVLESSRealityXHTTPServerName}，用户ID:${id}，传输方式:xhttp，账户名:${email}\n"
        printf '%s\n' "${link}" >>"${SUBSCRIBE_LOCAL_DIR}/default/${user}"

        # clashMeta（mihomo）订阅：reality-opts 必须含 publicKey + shortId，否则 clashMeta 客户端连不上 Reality；
        # support-x25519mlkem768 不写时 mihomo 会剥掉 ML-KEM 份额，Xray ≥ 26.9.9 的 Reality 按认证失败处理。
        cat <<EOF >>"${SUBSCRIBE_LOCAL_DIR}/clashMeta/${user}"
  - name: "${email}"
    type: vless
    server: $(getPublicIP)
    port: ${port}
    uuid: ${id}
    udp: true
    tls: true
    network: xhttp
    client-fingerprint: chrome
    alpn:
      - h2
    servername: ${xrayVLESSRealityXHTTPServerName}
    reality-opts:
      public-key: ${currentRealityXHTTPPublicKey}
      short-id: ${currentRealityXHTTPShortId}
      support-x25519mlkem768: true
    xhttp-opts:
      path: ${path}
      host: ${xrayVLESSRealityXHTTPServerName}
${CLASH_XHTTP_REUSE_SETTINGS}
EOF

        shareQrCode " ---> 二维码 VLESS(VLESS+reality+XHTTP)" "$(tail -n 1 "${SUBSCRIBE_LOCAL_DIR}/default/${user}")"

    elif [[ "${type}" == "vlessXHTTPTLS" ]]; then
        # $7 是 xhttpTlsClientEncryption 的结果：开了加密就连同 Vision 一起写进链接与 Clash 条目
        local xhttpTlsEnc=${7:-none} xhttpTlsFlow= xhttpTlsClashEnc=
        if [[ "${xhttpTlsEnc}" != "none" ]]; then
            xhttpTlsFlow="&flow=xtls-rprx-vision"
            xhttpTlsClashEnc=$'\n'"    encryption: ${xhttpTlsEnc}"$'\n'"    flow: xtls-rprx-vision"
        fi
        local xhttpTlsLink="vless://${id}@${add}:${port}?encryption=${xhttpTlsEnc}${xhttpTlsFlow}&security=tls&type=xhttp&mode=auto&host=${currentHost}&sni=${currentHost}&fp=chrome&alpn=h2&path=${path}#${email}"
        echoContent yellow " ---> $(t ACCOUNT_LINK_XHTTP_TLS)"
        echoContent green "    ${xhttpTlsLink}\n"

        cat <<EOF >>"${SUBSCRIBE_LOCAL_DIR}/default/${user}"
${xhttpTlsLink}
EOF
        # 不进 sing-box 订阅：官方 sing-box 没有 XHTTP
        cat <<EOF >>"${SUBSCRIBE_LOCAL_DIR}/clashMeta/${user}"
  - name: "${email}"
    type: vless
    server: ${add}
    port: ${port}
    uuid: ${id}${xhttpTlsClashEnc}
    udp: true
    tls: true
    network: xhttp
    client-fingerprint: chrome
    alpn:
      - h2
    servername: ${currentHost}
    xhttp-opts:
      path: ${path}
      host: ${currentHost}
${CLASH_XHTTP_REUSE_SETTINGS}
EOF

        shareQrCode " ---> $(t ACCOUNT_QR_XHTTP_TLS)" "$(tail -n 1 "${SUBSCRIBE_LOCAL_DIR}/default/${user}")"

    elif [[ "${type}" == "trojan" ]]; then
        echoContent yellow " ---> Trojan(TLS)"
        link="trojan://${id}@${currentHost}:${port}?peer=${currentHost}&fp=chrome&sni=${currentHost}&alpn=http/1.1#${email}_Trojan"
        echoContent green "    ${link}\n"

        printf '%s\n' "${link}" >>"${SUBSCRIBE_LOCAL_DIR}/default/${user}"

        # Xray 的 443 把 ALPN 为 h2 的连接回落给 nginx，mihomo 带 TLS 指纹时不理会 alpn、总报 h2：进了 Clash 订阅也连不上，
        # 所以只在 sing-box 内核（Trojan 自带 TLS、没有回落）上进订阅，Xray 上打印一段去掉指纹的配置供测试
        if [[ "${coreKind}" == "1" ]]; then
            echoContent yellow " ---> $(t ACCOUNT_TROJAN_CLASH_TEST_ONLY)"
            echoContent green "  - name: \"${email}\"\n    type: trojan\n    server: ${currentHost}\n    port: ${port}\n    password: ${id}\n    udp: true\n    sni: ${currentHost}\n    alpn:\n      - http/1.1\n"
        else
            cat <<EOF >>"${SUBSCRIBE_LOCAL_DIR}/clashMeta/${user}"
  - name: "${email}"
    type: trojan
    server: ${currentHost}
    port: ${port}
    password: ${id}
    client-fingerprint: chrome
    udp: true
    sni: ${currentHost}
EOF
        fi
        singBoxSubscribeLocalConfig=$(jq -r ". += [{\"tag\":\"${email}\",\"type\":\"trojan\",\"server\":\"${currentHost}\",\"server_port\":${port},\"password\":\"${id}\",\"tls\":{\"alpn\":[\"http/1.1\"],\"enabled\":true,\"server_name\":\"${currentHost}\",\"utls\":{\"enabled\":true,\"fingerprint\":\"chrome\"}}}]" "${SUBSCRIBE_LOCAL_DIR}/sing-box/${user}")
        echo "${singBoxSubscribeLocalConfig}" | jq . >"${SUBSCRIBE_LOCAL_DIR}/sing-box/${user}"

        shareQrCode " ---> 二维码 Trojan(TLS)" "$(tail -n 1 "${SUBSCRIBE_LOCAL_DIR}/default/${user}")"

    elif [[ "${type}" == "hysteria" ]]; then
        echoContent yellow " ---> Hysteria(TLS)"
        local clashMetaPortContent="port: ${port}"
        local multiPort=
        local singBoxPorts=
        if echo "${port}" | grep -q "-"; then
            clashMetaPortContent="ports: ${port}"
            multiPort="mport=${port}&"
            # sing-box 的区间写 a:b；不写 server_ports 的话 sing-box 系客户端只连固定端口，开了跳跃也不跳
            singBoxPorts=",\"server_ports\":[\"${port/-/:}\"]"
        fi

        # 构建obfs参数（密码按上下文做编码，避免特殊字符破坏 URL/JSON）
        local obfsUrlParam=""
        local clashMetaObfs=""
        local singBoxObfs=""
        if [[ -n "${hysteria2ObfsPassword}" ]]; then
            local _obfsPwUriEnc _obfsPwJson
            # URI 中的 &、=、# 必须按查询参数编码，订阅 JSON 里的密码按字符串转义。
            _obfsPwUriEnc=$(printf '%s' "${hysteria2ObfsPassword}" | jq -sRr @uri)
            _obfsPwJson=$(printf '%s' "${hysteria2ObfsPassword}" | jq -Rs '.')

            local obfsType=${hysteria2ObfsType:-salamander}
            obfsUrlParam="obfs=${obfsType}&obfs-password=${_obfsPwUriEnc}&"
            # 加引号：裸写时 true / null / 纯数字这类合法密码会被 YAML 读成布尔、空或整数（字符集已排除引号与反斜杠）
            clashMetaObfs="    obfs: ${obfsType}
    obfs-password: \"${hysteria2ObfsPassword}\""
            singBoxObfs=',"obfs":{"type":"'"${obfsType}"'","password":'"${_obfsPwJson}"'}'
        fi

        # 只有 Brutal 才把带宽发给客户端；BBR 的配置不写带宽，客户端没有带宽就走 BBR
        local clashMetaBandwidth= singBoxBandwidth=
        if [[ -n "${hysteria2ClientDownloadSpeed}" ]]; then
            clashMetaBandwidth="    up: \"${hysteria2ClientUploadSpeed} Mbps\"
    down: \"${hysteria2ClientDownloadSpeed} Mbps\""
            singBoxBandwidth=",\"up_mbps\":${hysteria2ClientUploadSpeed},\"down_mbps\":${hysteria2ClientDownloadSpeed}"
        fi

        link="hysteria2://${id}@${currentHost}:${hysteria2InboundPort}?${multiPort}${obfsUrlParam}peer=${currentHost}&insecure=0&sni=${currentHost}&alpn=h3#${email}"
        echoContent green "    ${link}\n"
        printf '%s\n' "${link}" >>"${SUBSCRIBE_LOCAL_DIR}/default/${user}"
        echoContent yellow " ---> v2rayN(hysteria+TLS)"
        # 官方客户端格式：混淆按类型再嵌一层；少了它，开着混淆的服务端一个包都不认
        jq -n --arg server "${currentHost}:${port}" --arg auth "${id}" --arg sni "${currentHost}" \
            --arg obfsType "${hysteria2ObfsPassword:+${hysteria2ObfsType:-salamander}}" --arg obfsPw "${hysteria2ObfsPassword}" \
            --arg up "${hysteria2ClientUploadSpeed}" --arg down "${hysteria2ClientDownloadSpeed}" \
            '{server: $server, socks5: {listen: "127.0.0.1:7798", timeout: 300}, auth: $auth, tls: {sni: $sni}}
            + (if $obfsType == "" then {} else {obfs: {type: $obfsType, ($obfsType): {password: $obfsPw}}} end)
            + (if $down == "" then {} else {bandwidth: {up: "\($up) mbps", down: "\($down) mbps"}} end)'

        cat <<EOF >>"${SUBSCRIBE_LOCAL_DIR}/clashMeta/${user}"
  - name: "${email}"
    type: hysteria2
    server: ${currentHost}
    ${clashMetaPortContent}
    password: ${id}
    alpn:
        - h3
    sni: ${currentHost}
${clashMetaBandwidth}
${clashMetaObfs}
EOF

        singBoxSubscribeLocalConfig=$(jq -r ". += [{\"tag\":\"${email}\",\"type\":\"hysteria2\",\"server\":\"${currentHost}\",\"server_port\":${hysteria2InboundPort}${singBoxPorts}${singBoxBandwidth},\"password\":\"${id}\",\"tls\":{\"enabled\":true,\"server_name\":\"${currentHost}\",\"alpn\":[\"h3\"]}${singBoxObfs}}]" "${SUBSCRIBE_LOCAL_DIR}/sing-box/${user}")
        echo "${singBoxSubscribeLocalConfig}" | jq . >"${SUBSCRIBE_LOCAL_DIR}/sing-box/${user}"

        shareQrCode " ---> 二维码 Hysteria2(TLS)" "$(tail -n 1 "${SUBSCRIBE_LOCAL_DIR}/default/${user}")"

    elif [[ "${type}" == "vlessReality" ]]; then
        local realityServerName=${xrayVLESSRealityServerName}
        local publicKey=${currentRealityPublicKey}
        local pqvParam
        pqvParam=$(realityPqvParam "${currentRealityMldsa65Verify}")

        if [[ "${coreKind}" == "2" ]]; then
            realityServerName=${singBoxVLESSRealityVisionServerName}
            publicKey=${singBoxVLESSRealityPublicKey}
        fi
        echoContent yellow " ---> 通用格式(VLESS+reality+uTLS+Vision)"
        link="vless://${id}@$(uriHost "$(getPublicIP)"):${port}?encryption=none&security=reality${pqvParam}&type=tcp&sni=${realityServerName}&fp=chrome&pbk=${publicKey}&sid=${currentRealityShortId}&flow=xtls-rprx-vision&support-x25519mlkem768=true#${email}"
        echoContent green "    ${link}\n"

        echoContent yellow " ---> 格式化明文(VLESS+reality+uTLS+Vision)"
        echoContent green "协议类型:VLESS reality，地址:$(getPublicIP)，publicKey:${publicKey}，shortId: ${currentRealityShortId}${currentRealityMldsa65Verify:+，pqv=${currentRealityMldsa65Verify}}，serverNames：${realityServerName}，端口:${port}，用户ID:${id}，传输方式:tcp，账户名:${email}\n"
        printf '%s\n' "${link}" >>"${SUBSCRIBE_LOCAL_DIR}/default/${user}"
        # support-x25519mlkem768 不写时 mihomo 会剥掉 ML-KEM 份额，Xray ≥ 26.9.9 的 Reality 按认证失败处理
        cat <<EOF >>"${SUBSCRIBE_LOCAL_DIR}/clashMeta/${user}"
  - name: "${email}"
    type: vless
    server: $(getPublicIP)
    port: ${port}
    uuid: ${id}
    network: tcp
    tls: true
    udp: true
    flow: xtls-rprx-vision
    servername: ${realityServerName}
    reality-opts:
      public-key: ${publicKey}
      short-id: ${currentRealityShortId}
      support-x25519mlkem768: true
    client-fingerprint: chrome
EOF

        singBoxSubscribeLocalConfig=$(jq -r ". += [{\"tag\":\"${email}\",\"type\":\"vless\",\"server\":\"$(getPublicIP)\",\"server_port\":${port},\"uuid\":\"${id}\",\"flow\":\"xtls-rprx-vision\",\"tls\":{\"enabled\":true,\"server_name\":\"${realityServerName}\",\"utls\":{\"enabled\":true,\"fingerprint\":\"chrome\"},\"reality\":{\"enabled\":true,\"public_key\":\"${publicKey}\",\"short_id\":\"${currentRealityShortId}\"}},\"packet_encoding\":\"xudp\"}]" "${SUBSCRIBE_LOCAL_DIR}/sing-box/${user}")
        echo "${singBoxSubscribeLocalConfig}" | jq . >"${SUBSCRIBE_LOCAL_DIR}/sing-box/${user}"

        shareQrCode " ---> 二维码 VLESS(VLESS+reality+uTLS+Vision)" "$(tail -n 1 "${SUBSCRIBE_LOCAL_DIR}/default/${user}")"

    elif [[ "${type}" == "tuic" ]]; then
        local tuicUUID=
        tuicUUID=$(echo "${id}" | awk -F "[_]" '{print $1}')

        local tuicPassword=
        tuicPassword=$(echo "${id}" | awk -F "[_]" '{print $2}')

        if [[ -z "${email}" ]]; then
            echoContent red " ---> 读取配置失败，请重新安装"
            exit 1
        fi

        echoContent yellow " ---> 格式化明文(Tuic+TLS)"
        echoContent green "    协议类型:Tuic，地址:${currentHost}，端口：${port}，uuid：${tuicUUID}，password：${tuicPassword}，congestion-controller:${tuicAlgorithm}，alpn: h3，账户名:${email}\n"

        cat <<EOF >>"${SUBSCRIBE_LOCAL_DIR}/default/${user}"
tuic://${tuicUUID}:${tuicPassword}@${currentHost}:${port}?congestion_control=${tuicAlgorithm}&alpn=h3&sni=${currentHost}&udp_relay_mode=quic&allow_insecure=0#${email}
EOF
        echoContent yellow " ---> v2rayN(Tuic+TLS)"
        echo "{\"relay\": {\"server\": \"${currentHost}:${port}\",\"uuid\": \"${tuicUUID}\",\"password\": \"${tuicPassword}\",\"ip\": \"${currentHost}\",\"congestion_control\": \"${tuicAlgorithm}\",\"alpn\": [\"h3\"]},\"local\": {\"server\": \"127.0.0.1:7798\"},\"log_level\": \"warn\"}" | jq

        cat <<EOF >>"${SUBSCRIBE_LOCAL_DIR}/clashMeta/${user}"
  - name: "${email}"
    server: ${currentHost}
    type: tuic
    port: ${port}
    uuid: ${tuicUUID}
    password: ${tuicPassword}
    alpn:
     - h3
    congestion-controller: ${tuicAlgorithm}
    reduce-rtt: true
    sni: ${currentHost}
EOF

        singBoxSubscribeLocalConfig=$(jq -r ". += [{\"tag\":\"${email}\",\"type\": \"tuic\",\"server\": \"${currentHost}\",\"server_port\": ${port},\"uuid\": \"${tuicUUID}\",\"password\": \"${tuicPassword}\",\"congestion_control\": \"${tuicAlgorithm}\",\"tls\": {\"enabled\": true,\"server_name\": \"${currentHost}\",\"alpn\": [\"h3\"]}}]" "${SUBSCRIBE_LOCAL_DIR}/sing-box/${user}")
        echo "${singBoxSubscribeLocalConfig}" | jq . >"${SUBSCRIBE_LOCAL_DIR}/sing-box/${user}"

        shareQrCode "\n ---> 二维码 Tuic" "$(tail -n 1 "${SUBSCRIBE_LOCAL_DIR}/default/${user}")"
    elif [[ "${type}" == "naive" ]]; then
        echoContent yellow " ---> Naive(TLS)"

        link="naive+https://${email}:${id}@${currentHost}:${port}?padding=true#${email}"
        echoContent green "    ${link}\n"
        printf '%s\n' "${link}" >>"${SUBSCRIBE_LOCAL_DIR}/default/${user}"
        # udp_over_tcp 不能省：naive 出站默认不带 UDP，TUN 下选中这个节点时 UDP 全断。sing-box 1.13 以下不认 naive 类型，整份订阅加载失败，用户指南写明
        singBoxSubscribeLocalConfig=$(jq --arg tag "${email}" --arg host "${currentHost}" --argjson port "${port}" --arg pw "${id}" \
            '. + [{tag: $tag, type: "naive", server: $host, server_port: $port, username: $tag, password: $pw, udp_over_tcp: true, tls: {enabled: true, server_name: $host}}]' "${SUBSCRIBE_LOCAL_DIR}/sing-box/${user}")
        echo "${singBoxSubscribeLocalConfig}" | jq . >"${SUBSCRIBE_LOCAL_DIR}/sing-box/${user}"
        shareQrCode " ---> 二维码 Naive(TLS)" "$(tail -n 1 "${SUBSCRIBE_LOCAL_DIR}/default/${user}")"
    elif [[ "${type}" == "vmessHTTPUpgrade" ]]; then
        vmessJson="{\"port\":${port},\"ps\":\"${email}\",\"tls\":\"tls\",\"id\":\"${id}\",\"aid\":0,\"v\":2,\"host\":\"${currentHost}\",\"type\":\"none\",\"path\":\"${path}\",\"net\":\"httpupgrade\",\"add\":\"${add}\",\"scy\":\"auto\",\"peer\":\"${currentHost}\",\"sni\":\"${currentHost}\"}"
        qrCodeBase64Default=$(echo -n "${vmessJson}" | base64 | tr -d '\n')
        qrCodeBase64Default="${qrCodeBase64Default// /}"

        echoContent yellow " ---> 通用json(VMess+HTTPUpgrade+TLS)"
        echoContent green "    ${vmessJson}\n"
        echoContent yellow " ---> 通用vmess(VMess+HTTPUpgrade+TLS)链接"
        echoContent green "    vmess://${qrCodeBase64Default}\n"

        cat <<EOF >>"${SUBSCRIBE_LOCAL_DIR}/default/${user}"
vmess://${qrCodeBase64Default}
EOF
        cat <<EOF >>"${SUBSCRIBE_LOCAL_DIR}/clashMeta/${user}"
  - name: "${email}"
    type: vmess
    server: ${add}
    port: ${port}
    uuid: ${id}
    alterId: 0
    cipher: auto
    udp: true
    tls: true
    client-fingerprint: chrome
    servername: ${currentHost}
    network: ws
    ws-opts:
     path: ${path}
     headers:
       Host: ${currentHost}
     v2ray-http-upgrade: true
EOF
        singBoxSubscribeLocalConfig=$(jq -r ". += [{\"tag\":\"${email}\",\"type\":\"vmess\",\"server\":\"${add}\",\"server_port\":${port},\"uuid\":\"${id}\",\"security\":\"auto\",\"alter_id\":0,\"tls\":{\"enabled\":true,\"server_name\":\"${currentHost}\",\"utls\":{\"enabled\":true,\"fingerprint\":\"chrome\"}},\"packet_encoding\":\"packetaddr\",\"transport\":{\"type\":\"httpupgrade\",\"path\":\"${path}\"}}]" "${SUBSCRIBE_LOCAL_DIR}/sing-box/${user}")

        echo "${singBoxSubscribeLocalConfig}" | jq . >"${SUBSCRIBE_LOCAL_DIR}/sing-box/${user}"

        shareQrCode " ---> 二维码 vmess(VMess+HTTPUpgrade+TLS)" "$(tail -n 1 "${SUBSCRIBE_LOCAL_DIR}/default/${user}")"

    elif [[ "${type}" == "anytls" ]]; then
        echoContent yellow " ---> AnyTLS"

        echoContent yellow " ---> 格式化明文(AnyTLS)"
        echoContent green "协议类型:anytls，地址:${currentHost}，端口:${singBoxAnyTLSPort}，用户ID:${id}，传输方式:tcp，账户名:${email}\n"

        link="anytls://${id}@${currentHost}:${singBoxAnyTLSPort}?peer=${currentHost}&insecure=0&sni=${currentHost}#${email}"
        echoContent green "    ${link}\n"
        printf '%s\n' "${link}" >>"${SUBSCRIBE_LOCAL_DIR}/default/${user}"
        cat <<EOF >>"${SUBSCRIBE_LOCAL_DIR}/clashMeta/${user}"
  - name: "${email}"
    type: anytls
    port: ${singBoxAnyTLSPort}
    server: ${currentHost}
    password: ${id}
    client-fingerprint: chrome
    udp: true
    sni: ${currentHost}
    alpn:
      - h2
      - http/1.1
EOF

        singBoxSubscribeLocalConfig=$(jq -r ". += [{\"tag\":\"${email}\",\"type\":\"anytls\",\"server\":\"${currentHost}\",\"server_port\":${singBoxAnyTLSPort},\"password\":\"${id}\",\"tls\":{\"enabled\":true,\"server_name\":\"${currentHost}\"}}]" "${SUBSCRIBE_LOCAL_DIR}/sing-box/${user}")
        echo "${singBoxSubscribeLocalConfig}" | jq . >"${SUBSCRIBE_LOCAL_DIR}/sing-box/${user}"

        shareQrCode " ---> 二维码 AnyTLS" "$(tail -n 1 "${SUBSCRIBE_LOCAL_DIR}/default/${user}")"

    elif [[ "${type}" == "ss2022" ]]; then
        local ss2022ServerKey=$5
        local ss2022Method=$6
        # SS2022 无域名，服务器地址取公网 IP（取一次复用，避免 getPublicIP 多次外网探测）
        local ss2022ServerAddr; ss2022ServerAddr=$(getPublicIP)
        # SS2022 密码格式: serverKey:userKey
        local ss2022Password="${ss2022ServerKey}:${id}"

        echoContent yellow " ---> Shadowsocks 2022"

        echoContent yellow " ---> 格式化明文(SS2022)"
        echoContent green "协议类型:ss2022，地址:${ss2022ServerAddr}，端口:${port}，加密方式:${ss2022Method}，密码:${ss2022Password}，账户名:${email}\n"

        # SIP002 URL格式: ss://BASE64(method:password)@host:port#name
        local ss2022UrlPassword
        ss2022UrlPassword=$(echo -n "${ss2022Method}:${ss2022Password}" | base64 | tr -d '\n')
        link="ss://${ss2022UrlPassword}@$(uriHost "${ss2022ServerAddr}"):${port}#${email}"
        echoContent green "    ${link}\n"
        printf '%s\n' "${link}" >>"${SUBSCRIBE_LOCAL_DIR}/default/${user}"
        cat <<EOF >>"${SUBSCRIBE_LOCAL_DIR}/clashMeta/${user}"
  - name: "${email}"
    type: ss
    server: ${ss2022ServerAddr}
    port: ${port}
    cipher: ${ss2022Method}
    password: "${ss2022Password}"
    udp: true
EOF

        singBoxSubscribeLocalConfig=$(jq -r ". += [{\"tag\":\"${email}\",\"type\":\"shadowsocks\",\"server\":\"${ss2022ServerAddr}\",\"server_port\":${port},\"method\":\"${ss2022Method}\",\"password\":\"${ss2022Password}\",\"multiplex\":{\"enabled\":true}}]" "${SUBSCRIBE_LOCAL_DIR}/sing-box/${user}")
        echo "${singBoxSubscribeLocalConfig}" | jq . >"${SUBSCRIBE_LOCAL_DIR}/sing-box/${user}"

        shareQrCode " ---> 二维码 SS2022" "$(tail -n 1 "${SUBSCRIBE_LOCAL_DIR}/default/${user}")"

    elif [[ "${type}" == "shadowtls" ]]; then
        # 4=外层密码 5=内层 uPSK 6=内层服务端密钥 7=握手目标（也是客户端 SNI）
        local stUserKey=$5 stServerKey=$6 stSni=$7 stAddr stMethod="2022-blake3-aes-128-gcm"
        stAddr=$(getPublicIP)
        # 通用订阅不收 16，但 subscribe 按 default/ 列账号：只装 16 时没有这个空文件，Clash 与 sing-box 订阅一份都不生成
        : >>"${SUBSCRIBE_LOCAL_DIR}/default/${user}"
        local stPassword="${stServerKey}:${stUserKey}"
        echoContent yellow " ---> $(t ACCOUNT_SHADOWTLS_PLAIN_TITLE)"
        echoContent green "    $(t ACCOUNT_SHADOWTLS_PLAIN "${stAddr}" "${port}" "${stMethod}" "${stPassword}" "${id}" "${stSni}" "${email}")\n"
        # 不写通用订阅、不画二维码：v2rayN、mihomo 的链接解析器不认 shadow-tls，会静默丢掉 plugin，把全加密的裸 SS2022 发到这个端口
        echoContent yellow " ---> $(t ACCOUNT_SHADOWTLS_LINK_WARN)"
        echoContent green "    ss://$(echo -n "${stMethod}:${stPassword}" | base64 | tr -d '\n')@$(uriHost "${stAddr}"):${port}/?plugin=shadow-tls%3Bhost%3D${stSni}%3Bpassword%3D${id}%3Bversion%3D3#${email}\n"
        cat <<EOF >>"${SUBSCRIBE_LOCAL_DIR}/clashMeta/${user}"
  - name: "${email}"
    type: ss
    server: ${stAddr}
    port: ${port}
    cipher: ${stMethod}
    password: "${stPassword}"
    udp: true
    client-fingerprint: chrome
    plugin: shadow-tls
    plugin-opts:
      host: ${stSni}
      password: "${id}"
      version: 3
    smux:
      enabled: true
      protocol: h2mux
EOF
        singBoxSubscribeLocalConfig=$(jq --arg tag "${email}" --arg addr "${stAddr}" --argjson port "${port}" --arg method "${stMethod}" --arg pw "${stPassword}" \
            --arg stPw "${id}" --arg sni "${stSni}" '. + [{tag: $tag, type: "shadowsocks", method: $method, password: $pw, detour: ("st-" + $tag), multiplex: {enabled: true}},
                {tag: ("st-" + $tag), type: "shadowtls", server: $addr, server_port: $port, version: 3, password: $stPw,
                 tls: {enabled: true, server_name: $sni, utls: {enabled: true, fingerprint: "chrome"}}}]' "${SUBSCRIBE_LOCAL_DIR}/sing-box/${user}")
        echo "${singBoxSubscribeLocalConfig}" | jq . >"${SUBSCRIBE_LOCAL_DIR}/sing-box/${user}"
    fi

}

# Reality 订阅端口按内核取：两个端口变量各自只在自己内核的读取路径里赋值，同一会话
# 切换内核后旧值残留，拼接在一起就成了 443443
getRealitySubscriptionPort() {
    if [[ "${coreKind}" == "2" ]]; then
        printf '%s\n' "${singBoxVLESSRealityVisionPort}"
    else
        printf '%s\n' "${xrayVLESSRealityVisionPort}"
    fi
}

# accountViewSelect NAME → 调用方的 accountViewOnly 非空且不等于 NAME 时，把当前 shell 的 stdout 换成 /dev/null，等于时换回原来的。
# 只能在每个账号一轮的管道子 shell 里调（`… | while read`）：它换的是整个 shell 的 stdout，在主 shell 里调后面的输出全丢。
# 调用方要声明 `local accountViewOut=`，第一次调用在子 shell 里存下原来的 stdout
accountViewSelect() {
    [[ -n "${accountViewOnly}" ]] || return 0
    [[ -n "${accountViewOut}" ]] || exec {accountViewOut}>&1
    if [[ "$1" == "${accountViewOnly}" ]]; then
        exec >&"${accountViewOut}"
    else
        exec >/dev/null
    fi
}

# showProtocolAccounts ID DIR FORMAT PORT → 按入站用户的原顺序显示账号，为每人写一个单凭据节点。
showProtocolAccounts() {
    local protocol=$1 dir=$2 format=$3 port=$4 usersPath nameField idField email credential
    usersPath=$(getProtocolUsersPath "${coreKind}" "${protocol}")
    nameField=$(getProtocolNameField "${coreKind}" "${protocol}")
    idField=$(getProtocolIdField "${coreKind}" "${protocol}")
    jq -r --arg name "${nameField}" --arg id "${idField}" \
        "${usersPath}[] | [.[\$name], .[\$id]] | @tsv" "$(getProtocolConfigPath "${protocol}" "${dir}")" |
        while IFS=$'\t' read -r email credential; do
            accountViewSelect "${email%-*}"
            echoContent skyBlue "\n ---> 账号:${email}"
            echo
            defaultBase64Code "${format}" "${port}" "${email}" "${credential}"
        done
}

# showAccounts PROGRESS [NAME] → 打印各协议的账号，并整份重写 subscribe_local。给了 NAME 只打印这个账号，
# 别的账号照样生成、输出丢掉：subscribe 与删用户都读 subscribe_local，少一个人他的订阅就没了
showAccounts() {
    local accountViewOnly=$2 accountViewOut=
    readInstallType
    readInstallProtocolType
    readConfigHostPathUUID
    readSingBoxConfig
    # 下面的 $(getPublicIP) 都在子 shell 里，缓存写不回来；在本 shell 先取一次，它们才都命中缓存，不再各打一轮外网
    getPublicIP >/dev/null 2>&1

    echo
    echoContent skyBlue "\n进度 $1/${totalProgress} : 账号"

    initSubscribeLocalConfig
    # VLESS TCP
    if echo ${currentInstallProtocolType} | grep -q ",0,"; then

        echoContent skyBlue "============================= VLESS TCP TLS_Vision [推荐] ==============================\n"
        showProtocolAccounts 0 "${configPath}" vlesstcp "${currentDefaultPort}${singBoxVLESSVisionPort}"
    fi

    # VLESS WS
    if echo ${currentInstallProtocolType} | grep -q ",1,"; then
        echoContent skyBlue "\n================================ VLESS WS TLS [仅CDN推荐] ================================\n"

        jq .inbounds[0].settings.clients//.inbounds[0].users ${configPath}03_VLESS_WS_inbounds.json | jq -c '.[]' | while read -r user; do
            local email=
            email=$(echo "${user}" | jq -r .email//.name)
            accountViewSelect "${email%-*}"

            local vlessWSPort=${currentDefaultPort}
            if [[ "${coreKind}" == "2" ]]; then
                vlessWSPort="${singBoxVLESSWSPort}"
            fi
            echo
            local path="${currentPath}ws"

            if [[ ${coreKind} == "1" ]]; then
                path="/${currentPath}ws"
            elif [[ "${coreKind}" == "2" ]]; then
                path="${singBoxVLESSWSPath}"
            fi

            local count=
            while read -r line; do
                echoContent skyBlue "\n ---> 账号:${email}${count}"
                if [[ -n "${line}" ]]; then
                    defaultBase64Code vlessws "${vlessWSPort}" "${email}${count}" "$(echo "${user}" | jq -r .id//.uuid)" "${line}" "${path}"
                    count=$((count + 1))
                    echo
                fi
            done < <(echo "${currentCDNAddress}" | tr ',' '\n')
        done
    fi
    # trojan grpc - 已移除

    # VMess WS
    if echo ${currentInstallProtocolType} | grep -q ",3,"; then
        echoContent skyBlue "\n================================ $(t ACCOUNT_TITLE_VMESS_WS) ================================\n"
        local path="${currentPath}vws"
        if [[ ${coreKind} == "1" ]]; then
            path="/${currentPath}vws"
        elif [[ "${coreKind}" == "2" ]]; then
            path="${singBoxVMessWSPath}"
        fi
        jq .inbounds[0].settings.clients//.inbounds[0].users ${configPath}05_VMess_WS_inbounds.json | jq -c '.[]' | while read -r user; do
            local email=
            email=$(echo "${user}" | jq -r .email//.name)
            accountViewSelect "${email%-*}"

            local vmessPort=${currentDefaultPort}
            if [[ "${coreKind}" == "2" ]]; then
                vmessPort="${singBoxVMessWSPort}"
            fi

            local count=
            while read -r line; do
                echoContent skyBlue "\n ---> 账号:${email}${count}"
                echo
                if [[ -n "${line}" ]]; then
                    defaultBase64Code vmessws "${vmessPort}" "${email}${count}" "$(echo "${user}" | jq -r .id//.uuid)" "${line}" "${path}"
                    count=$((count + 1))
                fi
            done < <(echo "${currentCDNAddress}" | tr ',' '\n')
        done
    fi

    # trojan tcp
    if echo ${currentInstallProtocolType} | grep -q ",4,"; then
        echoContent skyBlue "\n================================== $(t ACCOUNT_TITLE_TROJAN) ==================================\n"
        jq .inbounds[0].settings.clients//.inbounds[0].users ${configPath}04_trojan_TCP_inbounds.json | jq -c '.[]' | while read -r user; do
            local email=
            email=$(echo "${user}" | jq -r .email//.name)
            accountViewSelect "${email%-*}"
            echoContent skyBlue "\n ---> 账号:${email}"

            defaultBase64Code trojan "${currentDefaultPort}${singBoxTrojanPort}" "${email}" "$(echo "${user}" | jq -r .password)"
        done
    fi
    # VLESS grpc - 已移除

    # hysteria2：6（sing-box）与 17（Xray）发的节点一样，一台机器上只有其中一个
    if echo ${currentInstallProtocolType} | grep -qE ",(6|17)," || [[ -n "${hysteriaPort}" ]]; then
        readPortHopping "hysteria2" "${hysteria2InboundPort}"
        echoContent skyBlue "\n================================  Hysteria2 TLS [推荐] ================================\n"
        local hysteria2DefaultPort=${hysteria2InboundPort}
        if [[ -n "${hysteria2PortHoppingStart}" && -n "${hysteria2PortHoppingEnd}" ]]; then
            hysteria2DefaultPort="${hysteria2PortHopping}"
        fi
        if echo ${currentInstallProtocolType} | grep -q ",17,"; then
            showProtocolAccounts 17 "${configPath}" hysteria "${hysteria2DefaultPort}"
        else
            showProtocolAccounts 6 "${singBoxConfigPath}" hysteria "${hysteria2DefaultPort}"
        fi
    fi

    # VLESS reality vision
    if echo ${currentInstallProtocolType} | grep -q ",7,"; then
        echoContent skyBlue "============================= VLESS reality_vision [推荐]  ==============================\n"
        showProtocolAccounts 7 "${configPath}" vlessReality "$(getRealitySubscriptionPort)"
    fi
    # VLESS reality gRPC - 已移除

    # tuic
    if echo ${currentInstallProtocolType} | grep -q ",9," || [[ -n "${tuicPort}" ]]; then
        echoContent skyBlue "\n================================  Tuic TLS [推荐]  ================================\n"
        local path="${configPath}"
        if [[ "${coreKind}" == "1" ]]; then
            path="${singBoxConfigPath}"
        fi
        jq -r -c '.inbounds[].users[]' "${path}09_tuic_inbounds.json" | while read -r user; do
            accountViewSelect "$(jq -r '.name | sub("-[^-]*$"; "")' <<<"${user}")"
            echoContent skyBlue "\n ---> 账号:$(echo "${user}" | jq -r .name)"
            echo
            defaultBase64Code tuic "${singBoxTuicPort}" "$(echo "${user}" | jq -r .name)" "$(echo "${user}" | jq -r .uuid)_$(echo "${user}" | jq -r .password)"
        done

    fi
    # naive
    if echo ${currentInstallProtocolType} | grep -q ",10," || [[ -n "${singBoxNaivePort}" ]]; then
        echoContent skyBlue "\n================================  naive TLS [推荐，不支持ClashMeta]  ================================\n"
        showProtocolAccounts 10 "${singBoxConfigPath}" naive "${singBoxNaivePort}"
    fi
    # VMess HTTPUpgrade
    if echo ${currentInstallProtocolType} | grep -q ",11,"; then
        echoContent skyBlue "\n================================ $(t ACCOUNT_TITLE_VMESS_HTTPUPGRADE) ================================\n"
        local path="${currentPath}vws"
        if [[ ${coreKind} == "1" ]]; then
            path="/${currentPath}vws"
        elif [[ "${coreKind}" == "2" ]]; then
            path="${singBoxVMessHTTPUpgradePath}"
        fi
        jq .inbounds[0].settings.clients//.inbounds[0].users ${configPath}11_VMess_HTTPUpgrade_inbounds.json | jq -c '.[]' | while read -r user; do
            local email=
            email=$(echo "${user}" | jq -r .email//.name)
            accountViewSelect "${email%-*}"

            local vmessHTTPUpgradePort=${currentDefaultPort}
            if [[ "${coreKind}" == "2" ]]; then
                vmessHTTPUpgradePort="${singBoxVMessHTTPUpgradePort}"
            fi

            local count=
            while read -r line; do
                echoContent skyBlue "\n ---> 账号:${email}${count}"
                echo
                if [[ -n "${line}" ]]; then
                    defaultBase64Code vmessHTTPUpgrade "${vmessHTTPUpgradePort}" "${email}${count}" "$(echo "${user}" | jq -r .id//.uuid)" "${line}" "${path}"
                    count=$((count + 1))
                fi
            done < <(echo "${currentCDNAddress}" | tr ',' '\n')
        done
    fi
    # VLESS Reality XHTTP
    if echo ${currentInstallProtocolType} | grep -q ",12,"; then
        echoContent skyBlue "\n================================ VLESS Reality XHTTP ================================\n"

        jq .inbounds[0].settings.clients//.inbounds[0].users ${configPath}12_VLESS_XHTTP_inbounds.json | jq -c '.[]' | while read -r user; do
            local email=
            email=$(echo "${user}" | jq -r .email//.name)
            accountViewSelect "${email%-*}"
            echo
            local path="${currentPath}xHTTP"

            local count=
            while read -r line; do
                echoContent skyBlue "\n ---> 账号:${email}${count}"
                if [[ -n "${line}" ]]; then
                    defaultBase64Code vlessXHTTP "${xrayVLESSRealityXHTTPort}" "${email}${count}" "$(echo "${user}" | jq -r .id//.uuid)" "${line}" "${path}"
                    count=$((count + 1))
                    echo
                fi
            # 链接里的地址是公网 IP，这一列只决定出几条；没装 0 时它是空的，也要出一条
            done < <(echo "${currentCDNAddress:-direct}" | tr ',' '\n')
        done
    fi
    # VLESS XHTTP TLS
    local xhttpTlsEnc=
    if echo ${currentInstallProtocolType} | grep -q ",15," && ! xhttpTlsEnc=$(xhttpTlsClientEncryption); then
        echoContent red " ---> $(t XHTTP_TLS_ENC_UNREADABLE)"
    elif echo ${currentInstallProtocolType} | grep -q ",15,"; then
        echoContent skyBlue "\n================================ $(t ACCOUNT_TITLE_XHTTP_TLS) ================================\n"
        jq -c '.inbounds[0].settings.clients[]' "${configPath}15_VLESS_XHTTP_TLS_inbounds.json" | while read -r user; do
            local email=
            email=$(echo "${user}" | jq -r .email)
            accountViewSelect "${email%-*}"

            local count=
            while read -r line; do
                echoContent skyBlue "\n ---> 账号:${email}${count}"
                if [[ -n "${line}" ]]; then
                    defaultBase64Code vlessXHTTPTLS "${currentDefaultPort}" "${email}${count}" "$(echo "${user}" | jq -r .id)" "${line}" "/${currentPath}xhttp" "${xhttpTlsEnc}"
                    count=$((count + 1))
                    echo
                fi
            done < <(echo "${currentCDNAddress}" | tr ',' '\n')
        done
    fi
    # AnyTLS
    if echo ${currentInstallProtocolType} | grep -q ",13,"; then
        echoContent skyBlue "\n================================  AnyTLS ================================\n"
        showProtocolAccounts 13 "${configPath}" anytls "${singBoxAnyTLSPort}"
    fi

    # Shadowsocks 2022
    if echo ${currentInstallProtocolType} | grep -q ",14," || [[ -n "${ss2022Port}" ]]; then
        echoContent skyBlue "\n================================  Shadowsocks 2022 ================================\n"
        local path="${singBoxConfigPath}"
        if [[ -f "${path}14_ss2022_inbounds.json" ]]; then
            local serverKey
            local method
            serverKey=$(jq -r '.inbounds[0].password' "${path}14_ss2022_inbounds.json")
            method=$(jq -r '.inbounds[0].method' "${path}14_ss2022_inbounds.json")
            local port
            port=$(jq -r '.inbounds[0].listen_port' "${path}14_ss2022_inbounds.json")

            jq -r -c '.inbounds[]|.users[]' "${path}14_ss2022_inbounds.json" | while read -r user; do
                accountViewSelect "$(jq -r '.name | sub("-[^-]*$"; "")' <<<"${user}")"
                echoContent skyBlue "\n ---> 账号:$(echo "${user}" | jq -r .name)"
                echo
                defaultBase64Code ss2022 "${port}" "$(echo "${user}" | jq -r .name)" "$(echo "${user}" | jq -r .password)" "${serverKey}" "${method}"
            done
        fi
    fi
    # ShadowTLS v3 + SS2022
    if echo ${currentInstallProtocolType} | grep -q ",16,"; then
        echoContent skyBlue "\n================================ $(t ACCOUNT_TITLE_SHADOWTLS) ================================\n"
        local stFile="${configPath}16_shadowtls_inbounds.json" stName stPw stKey
        jq -r '(.inbounds[1].users | map({(.name): .password}) | add) as $inner | .inbounds[0].users[] | [.name, .password, $inner[.name]] | @tsv' "${stFile}" |
            while IFS=$'\t' read -r stName stPw stKey; do
                accountViewSelect "${stName%-*}"
                echoContent skyBlue "\n ---> 账号:${stName}"
                echo
                defaultBase64Code shadowtls "$(jq -r '.inbounds[0].listen_port' "${stFile}")" "${stName}" "${stPw}" "${stKey}" \
                    "$(jq -r '.inbounds[1].password' "${stFile}")" "$(jq -r '.inbounds[0].handshake.server' "${stFile}")"
            done
    fi
}
# 移除nginx302配置
removeNginx302() {
    local count=
    grep -n "return 302" <"${nginxConfigPath}alone.conf" | while read -r line; do

        if ! echo "${line}" | grep -q "request_uri"; then
            local removeIndex=
            removeIndex=$(echo "${line}" | awk -F "[:]" '{print $1}')
            removeIndex=$((removeIndex + count))
            sed -i "${removeIndex}d" ${nginxConfigPath}alone.conf
            count=$((count - 1))
        fi
    done
}

# 检查302是否成功
checkNginx302() {
    local domain302Status=
    domain302Status=$(curl -s "https://${currentHost}:${currentPort}")
    if echo "${domain302Status}" | grep -q "302"; then
        echoContent green " ---> 302重定向设置完毕"
        return 0
    fi
    echoContent red " ---> 302重定向设置失败，请仔细检查是否和示例相同"
    backupNginxConfig restoreBackup
    return 1
}

# 备份恢复nginx文件
backupNginxConfig() {
    if [[ "$1" == "backup" ]]; then
        cp ${nginxConfigPath}alone.conf ${PROXY_AGENT_DIR}/alone_backup.conf
        echoContent green " ---> nginx配置文件备份成功"
    fi

    if [[ "$1" == "restoreBackup" ]] && [[ -f "${PROXY_AGENT_DIR}/alone_backup.conf" ]]; then
        cp ${PROXY_AGENT_DIR}/alone_backup.conf ${nginxConfigPath}alone.conf
        echoContent green " ---> nginx配置文件恢复备份成功"
        rm ${PROXY_AGENT_DIR}/alone_backup.conf
    fi

}
# 添加302配置
addNginx302() {

    local count=1
    grep -n "location / {" <"${nginxConfigPath}alone.conf" | while read -r line; do
        if [[ -n "${line}" ]]; then
            local insertIndex=
            insertIndex="$(echo "${line}" | awk -F "[:]" '{print $1}')"
            insertIndex=$((insertIndex + count))
            sed "${insertIndex}i return 302 '$1';" ${nginxConfigPath}alone.conf >${nginxConfigPath}tmpfile && mv ${nginxConfigPath}tmpfile ${nginxConfigPath}alone.conf
            count=$((count + 1))
        else
            echoContent red " ---> 302添加失败"
            backupNginxConfig restoreBackup
        fi

    done
}

# 更新伪装站
updateNginxBlog() {
    if [[ "${coreKind}" == "2" ]]; then
        echoContent red "\n ---> 此功能仅支持Xray-core内核"
        exit 1
    fi

    echoContent skyBlue "\n进度 $1/${totalProgress} : 更换伪装站点"

    if ! echo "${currentInstallProtocolType}" | grep -q ",0," || [[ -z "${coreKind}" ]]; then
        echoContent red "\n ---> 由于环境依赖，请先安装Xray-core的VLESS_TCP_TLS_Vision"
        exit 1
    fi

    # 顺序与 BLOG_TEMPLATES 一一对应
    local templates=()
    read -r -a templates <<<"${BLOG_TEMPLATES}"
    local templateNames=("云存储网站" "游戏平台" "网盘系统" "游戏中心" "流媒体平台" "视频门户" "音乐平台" "播客平台" "AI平台")

    # 显示当前模板
    local currentTemplate=""
    currentTemplate=$(blogSiteTemplate)

    echoContent red "=============================================================="
    echoContent yellow "# 模板来源: https://github.com/Lynthar/website-examples"
    echoContent yellow "# 如需自定义，请手动复制模版文件到 ${nginxStaticPath} \n"
    if [[ -n "${currentTemplate}" ]]; then
        echoContent green "# 当前模板: ${currentTemplate}\n"
    fi

    local i=1
    for name in "${templateNames[@]}"; do
        local marker=""
        if [[ "${templates[$((i-1))]}" == "${currentTemplate#en/}" ]]; then
            marker=" [当前]"
        fi
        echoContent yellow "${i}.${name}${marker}"
        ((i++))
    done
    echoContent yellow "10.302重定向网站"
    echoContent red "=============================================================="
    read -r -p "请选择:" selectInstallNginxBlogType

    if [[ "${selectInstallNginxBlogType}" == "10" ]]; then
        if [[ "${coreKind}" == "2" ]]; then
            echoContent red "\n ---> 此功能仅支持Xray-core内核，请等待后续更新"
            exit 1
        fi
        echoContent red "\n=============================================================="
        echoContent yellow "重定向的优先级更高，配置302之后如果更改伪装站点，根路由下伪装站点将不起作用"
        echoContent yellow "如想要伪装站点实现作用需删除302重定向配置\n"
        echoContent yellow "1.添加"
        echoContent yellow "2.删除"
        echoContent red "=============================================================="
        read -r -p "请选择:" redirectStatus

        if [[ "${redirectStatus}" == "1" ]]; then
            backupNginxConfig backup
            read -r -p "请输入要重定向的域名,例如 https://www.baidu.com:" redirectDomain
            if ! isValidRedirectUrl "${redirectDomain}"; then
                echoContent red " ---> URL格式无效，必须以 http:// 或 https:// 开头且不含特殊字符"
                exit 1
            fi
            removeNginx302
            addNginx302 "${redirectDomain}"
            handleNginx stop
            # 子 shell 接住 handleNginx 的退出，回滚才走得到
            if ! (handleNginx start); then
                backupNginxConfig restoreBackup
                handleNginx start
                echoContent red " ---> $(t NGINX_302_ROLLED_BACK)"
                exit 1
            fi
            checkNginx302
            exit $?
        fi
        if [[ "${redirectStatus}" == "2" ]]; then
            removeNginx302
            # 只改文件不重载的话线上照旧 302，直到下次重启 nginx
            handleNginx stop
            handleNginx start
            echoContent green " ---> 移除302重定向成功"
            exit 0
        fi
    fi

    if [[ "${selectInstallNginxBlogType}" =~ ^[1-9]$ ]]; then
        local selectedTemplate="${templates[$((selectInstallNginxBlogType - 1))]}"
        local selectedName="${templateNames[$((selectInstallNginxBlogType - 1))]}"

        local blogLang=en
        read -r -p "$(t BLOG_LANG_PROMPT)" selectBlogLang
        [[ "${selectBlogLang}" == "2" ]] && blogLang=zh
        echoContent yellow " ---> 正在下载模板 [${selectedName}]..."
        blogSiteLay "${selectedTemplate}" "${blogLang}" || exit 1
        echoContent green " ---> 更换伪站成功 [${selectedName}]"
    elif [[ "${selectInstallNginxBlogType}" != "7" ]]; then
        echoContent red " ---> 选择错误，请重新选择"
        updateNginxBlog
    fi
}

# corePortTarget → 菜单 12 的附加端口该转去的本机端口：装了 0 是它的前置端口（1 / 3 / 4 都从它回落），只装 Reality 是 Reality 对外那一端；都没有返回 1
corePortTarget() {
    local file port
    for file in "${XRAY_CONF_DIR}/02_VLESS_TCP_inbounds.json" "${XRAY_CONF_DIR}/07_VLESS_vision_reality_inbounds.json"; do
        # 按 jq 的输出判：jq 1.6 的 -e 对空文件也返回 0
        port=$(jq -r '.inbounds[0].port | numbers' "${file}" 2>/dev/null)
        if [[ -n "${port}" ]]; then
            echo "${port}"
            return 0
        fi
    done
    return 1
}

# ensureCorePortTargets → Xray 启动前把附加端口改指当前的主端口（Hysteria2 那份指 Hysteria2 的端口），内容相同不写：
# 它们记的是添加那一刻的端口，菜单 5 或重装换了主端口后就静默转进没人听的端口。自己就是目标端口的不动，免得转回自己
ensureCorePortTargets() {
    local file target hy want out
    target=$(corePortTarget) || return 0
    hy=$(jq -er '.inbounds[0].port | numbers' "${XRAY_CONF_DIR}/17_hysteria_inbounds.json" 2>/dev/null) ||
        hy=$(jq -er '.inbounds[0].listen_port | numbers' "${SINGBOX_FRAGMENT_DIR}/06_hysteria2_inbounds.json" 2>/dev/null)
    for file in "${XRAY_CONF_DIR}"/02_dokodemodoor_inbounds_*.json; do
        [[ -f "${file}" ]] || continue
        want=${target}
        if [[ "${file##*/}" == 02_dokodemodoor_inbounds_hysteria_* ]]; then
            [[ -n "${hy}" ]] || continue
            want=${hy}
        fi
        jq -e --argjson p "${want}" '.inbounds[0].settings.port == $p or .inbounds[0].port == $p' "${file}" >/dev/null 2>&1 && continue
        out=$(jq --argjson p "${want}" '.inbounds[0].settings.port = $p' "${file}") || return 1
        jsonWriteFile "${file}" "${out}" false || return 1
    done
}

# addCorePort → 菜单 12：看、加、删附加端口。加与删都在一个 jsonTx 事务里动片段，加的那批 Xray 认了才提交、放行、重载；
# 默认身份（_default 的文件名）只有一个，填的新默认自己没写成时原默认不动
addCorePort() {
    if [[ "${coreKind}" == "2" ]]; then
        echoContent red "\n ---> 此功能仅支持Xray-core内核"
        exit 1
    fi

    echoContent skyBlue "\n功能 1/${totalProgress} : 添加新端口"
    echoContent red "\n=============================================================="
    echoContent yellow "# 注意事项\n"
    echoContent yellow "支持批量添加"
    echoContent yellow "不影响默认端口的使用"
    echoContent yellow "查看账号时，只会展示默认端口的账号"
    echoContent yellow "不允许有特殊字符，注意逗号的格式"
    echoContent yellow "如已安装hysteria，会同时安装hysteria新端口"
    echoContent yellow "录入示例:2053,2083,2087\n"

    echoContent yellow "1.查看已添加端口"
    echoContent yellow "2.添加端口"
    echoContent yellow "3.删除端口"
    echoContent red "=============================================================="
    read -r -p "请选择:" selectNewPortType
    local portList port file portIndex newPort defaultPort= prefix="${XRAY_CONF_DIR}/02_dokodemodoor_inbounds_"
    local ports=() files=() oldDefaults=()
    if [[ "${selectNewPortType}" == 2 || "${selectNewPortType}" == 3 ]]; then
        sidecarReloadGuard || exit 1
    fi
    if [[ "${selectNewPortType}" == 1 || "${selectNewPortType}" == 3 ]]; then
        portList=$(corePortList) || exit 1
        jq -r 'to_entries[] | ["\(.key + 1):\(.value.port)", .value.files[]] | @tsv' <<<"${portList}" || exit 1
    fi
    case "${selectNewPortType}" in
    1) exit 0 ;;
    2)
        read -r -p "请输入端口号:" newPort
        read -r -p "请输入默认的端口号，同时会更改订阅端口以及节点端口，[回车]不改原来的默认端口:" defaultPort
        if [[ -n "${defaultPort}" ]] && ! isValidPort "${defaultPort}"; then
            echoContent red " ---> 默认端口非法: ${defaultPort}（必须 1-65535 整数）"
            exit 1
        fi
        local ownPorts portNetwork=tcp settingsPort
        [[ -n "${hysteriaPort}" ]] && portNetwork=both
        ownPorts=$(corePortEntries | jq -r '.port // empty') || exit 1
        if [[ -n "${newPort}" ]]; then
            while read -r port; do
                if ! isValidPort "${port}"; then
                    echoContent yellow " ---> 跳过非法端口: ${port}"
                elif portAvailable "${port}" "${portNetwork}" "${ownPorts}"; then
                    ports+=("${port}")
                fi
            done <<<"${newPort//,/$'\n'}"
        fi
        if [[ -n "${defaultPort}" ]] && ! portListed "${defaultPort}" "${ports[*]}"; then
            echoContent yellow " ---> $(t CORE_PORT_DEFAULT_KEPT "${defaultPort}")"
            defaultPort=
        fi
        [[ -n "${newPort}" ]] || return 0

        for port in "${ports[@]}"; do
            file="${prefix}${port}_default.json"
            files+=("${prefix}${port}.json" "${file}" "${prefix}hysteria_${port}.json")
            if [[ -z "${defaultPort}" && -f "${file}" ]]; then defaultPort=${port}; fi
        done
        settingsPort=$(corePortTarget) || settingsPort=443
        ;;
    3)
        read -r -p "请输入要删除的端口编号:" portIndex
        if [[ ! "${portIndex}" =~ ^[1-9][0-9]*$ ]]; then
            echoContent red "\n ---> 编号必须为正整数"
        else
            while IFS= read -r -d '' file; do files+=("${file}"); done < <(
                jq -j --argjson n "${portIndex}" '.[$n - 1].files[]? | ., "\u0000"' <<<"${portList}"
            )
            if ((${#files[@]} == 0)); then echoContent yellow "\n ---> 编号输入错误，请重新选择"; fi
        fi
        ;;
    *) return 0 ;;
    esac
    if ((${#files[@]} == 0)); then addCorePort; return; fi

    jsonTxBegin || exit 1
    for file in "${files[@]}"; do jsonTxTrack "${file}" || exit 1; done
    if [[ -n "${defaultPort}" ]]; then
        for file in "${prefix}"*_default.json; do
            [[ -f "${file}" && "${file}" != "${prefix}${defaultPort}_default.json" ]] || continue
            jsonTxTrack "${file}" && jsonTxTrack "${file%_default.json}.json" || exit 1
            oldDefaults+=("${file}")
        done
    fi
    rm -f "${SUBSCRIBE_BUILT_VERSION_FILE}" || exit 1
    for file in "${oldDefaults[@]}"; do mv -f "${file}" "${file%_default.json}.json" || exit 1; done
    rm -f -- "${files[@]}" || exit 1
    for port in "${ports[@]}"; do
        if [[ -n "${hysteriaPort}" ]]; then
            corePortWrite "${prefix}hysteria_${port}.json" "${port}" "${hysteriaPort}" udp "dokodemo-door-newPort-hysteria-${port}" || exit 1
        fi
        file="${prefix}${port}"
        if [[ "${port}" == "${defaultPort}" ]]; then file+=_default; fi
        corePortWrite "${file}.json" "${port}" "${settingsPort}" tcp "dokodemo-door-newPort-${port}" || exit 1
    done
    if ((${#ports[@]})) && ! xrayConfigTest; then
        jsonTxRollback || exit 1
        echoContent red " ---> $(t CORE_PORT_XRAY_REJECTED)"
        exit 1
    fi
    jsonTxCommit || exit 1
    for port in "${ports[@]}"; do
        allowPort "${port}"
        if [[ -n "${hysteriaPort}" ]]; then allowPort "${port}" "udp"; fi
    done
    if ((${#ports[@]})); then echoContent green " ---> 添加完毕"; fi
    reloadCore
    carpoolRefreshSubscribe
    settlePortRules
    addCorePort
}

# sshListenPorts → 一行一个 sshd 在用的端口：此刻这条连接的、在听的（Ubuntu 的 ssh.socket 下监听者可能只有 systemd，所以再问 sshd -T）
sshListenPorts() {
    [[ -n "${SSH_CONNECTION:-}" ]] && echo "${SSH_CONNECTION##* }"
    ss -ltnp 2>/dev/null | awk '/"sshd"/ {n = split($4, a, ":"); print a[n]}'
    sshd -T 2>/dev/null | awk '$1 == "port" {print $2}'
}

# isOwnRuleOnSshPort RULE_LINE SSH_PORTS → 0 = 这条带标记的放行正是 sshd 的端口，要留着：默认拒绝的机器上收了它，SSH 就再也连不上
isOwnRuleOnSshPort() {
    local port
    port=$(sed -nE 's/.*allow ([0-9]+)\/tcp\(Proxy-agent\).*/\1/p' <<<"$1")
    [[ -n "${port}" ]] && grep -qxF "${port}" <<<"$2"
}

# removeOwnFirewallRules [PORT/PROTO] → 收回 allowPort 留下的放行，只认带 (Proxy-agent) 注释的（iptables、nft），sshd 在用的端口除外；
# 给了 PORT/PROTO 只收这一个，删到了返回 0。ufw、firewalld 的放行没有标记，这里不动：整机卸载列出来让用户处理，单个端口另走 revokePort
removeOwnFirewallRules() {
    local line changed= removed=1 sshPorts tool mark="(Proxy-agent)"
    [[ -n "${1:-}" ]] && mark="allow $1(Proxy-agent)"
    sshPorts=$(sshListenPorts)
    for tool in iptables ip6tables; do
        command -v "${tool}" >/dev/null 2>&1 || continue
        # 行号降序删：升序删一条，后面的行号就前移一位
        while read -r line; do
            [[ -n "${line}" ]] || continue
            if isOwnRuleOnSshPort "${line}" "${sshPorts}"; then
                echoContent yellow " ---> $(t UNINSTALL_KEEP_SSH_RULE)"
                continue
            fi
            "${tool}" -D INPUT "${line%% *}" && changed=true && removed=0
        done < <("${tool}" -L INPUT -n --line-numbers 2>/dev/null | grep -F "${mark}" | sort -rn)
    done
    if [[ -n "${changed}" ]] && command -v netfilter-persistent >/dev/null 2>&1; then
        netfilter-persistent save >/dev/null 2>&1
    fi
    changed=
    if command -v nft >/dev/null 2>&1 && nft list chain inet filter input >/dev/null 2>&1; then
        while read -r line; do
            [[ -n "${line}" ]] || continue
            if isOwnRuleOnSshPort "${line}" "${sshPorts}"; then
                echoContent yellow " ---> $(t UNINSTALL_KEEP_SSH_RULE)"
                continue
            fi
            nft delete rule inet filter input handle "${line##* }" && changed=true && removed=0
        done < <(nft -a list chain inet filter input | grep -F "${mark}")
        if [[ -n "${changed}" ]] && systemctl is-active --quiet nftables 2>/dev/null; then
            nftSaveOwnRules
        fi
    fi
    return "${removed}"
}

# reportUninstallLeftovers → 列出还留在系统里、脚本不敢删的东西（可能是用户自己的配置），只列确实存在的
reportUninstallLeftovers() {
    local lines=()
    if command -v ufw >/dev/null 2>&1 && LC_ALL=C LANGUAGE=C ufw status 2>/dev/null | grep "Status: active" >/dev/null; then
        lines+=("$(t UNINSTALL_LEFT_UFW)")
    fi
    if systemctl is-active --quiet firewalld 2>/dev/null; then
        lines+=("$(t UNINSTALL_LEFT_FIREWALLD)")
        if firewall-cmd --query-masquerade >/dev/null 2>&1; then
            lines+=("$(t UNINSTALL_LEFT_MASQUERADE)")
        fi
    fi
    if command -v semanage >/dev/null 2>&1 && semanage fcontext -l -C 2>/dev/null | grep -E 'xray|sing-box' >/dev/null; then
        lines+=("$(t UNINSTALL_LEFT_SELINUX)")
    fi
    if command -v getsebool >/dev/null 2>&1 && getsebool httpd_can_network_relay 2>/dev/null | grep -- '--> on' >/dev/null; then
        lines+=("$(t UNINSTALL_LEFT_SELINUX_RELAY)")
    fi
    if [[ -f /etc/apt/sources.list.d/nginx.list || -f /etc/yum.repos.d/nginx.repo ]]; then
        lines+=("$(t UNINSTALL_LEFT_NGINX_REPO)")
    fi
    if command -v rpm >/dev/null 2>&1; then
        local rpmKeys
        rpm -q epel-release >/dev/null 2>&1 && lines+=("$(t UNINSTALL_LEFT_EPEL)")
        rpmKeys=$(rpm -q gpg-pubkey --qf '%{NAME}-%{VERSION}-%{RELEASE} %{SUMMARY}\n' 2>/dev/null | grep -iE 'nginx|epel' | cut -d' ' -f1 | paste -sd' ' -)
        [[ -n "${rpmKeys}" ]] && lines+=("$(t UNINSTALL_LEFT_RPM_KEYS "${rpmKeys}")")
    fi
    if command -v nginx >/dev/null 2>&1; then
        lines+=("$(t UNINSTALL_LEFT_NGINX)")
    fi
    local sysctlFile sysctlFiles=()
    for sysctlFile in /etc/sysctl.d/99-proxy-agent-bbr.conf /etc/sysctl.d/99-proxy-agent-tcp.conf; do
        [[ -f "${sysctlFile}" ]] && sysctlFiles+=("${sysctlFile}")
    done
    [[ ${#sysctlFiles[@]} -gt 0 ]] && lines+=("$(t UNINSTALL_LEFT_SYSCTL "${sysctlFiles[*]}")")
    if [[ -d "${HOME}/.acme.sh" ]]; then
        lines+=("$(t UNINSTALL_LEFT_ACME "${HOME}/.acme.sh" "${HOME}/.acme.sh" "${HOME}/.acme.sh")")
    fi
    [[ ${#lines[@]} -gt 0 ]] || return 0
    echoContent yellow "\n ---> $(t UNINSTALL_LEFTOVERS_TITLE)"
    local line
    for line in "${lines[@]}"; do
        echoContent yellow "     ${line}"
    done
}

# 先撤自启再删单元，systemd 的 wants 链接才能一并移除。
removeUninstallUnit() {
    local unit=$1 name=${1##*/}
    if [[ "${release}" == alpine ]]; then
        rc-update del "${name}" default
    else
        systemctl disable "${name}" >/dev/null 2>&1
    fi
    rm -rf "${unit}"
}

# 卸载脚本
unInstall() {
    if planAction "$(t PLAN_UNINSTALL)"; then return 0; fi
    read -r -p "是否确认卸载安装内容？[y/n]:" unInstallStatus
    if ! isYesInput "${unInstallStatus}"; then
        echoContent green " ---> 放弃卸载"
        menu
        exit 0
    fi
    handleNginx stop
    if [[ -z $(nginxPids) ]]; then
        echoContent green " ---> 停止Nginx成功"
    fi
    carpoolXrayServiceEnv off
    local xrayUnit=/etc/systemd/system/xray.service singBoxUnit=/etc/systemd/system/sing-box.service
    if [[ "${release}" == "alpine" ]]; then
        xrayUnit=/etc/init.d/xray
        singBoxUnit=/etc/init.d/sing-box
    fi
    # 换核留下的单元、链式角色起的 sing-box 都可能不在当前协议清单里。
    if [[ "${coreKind}" == "1" || -f "${xrayUnit}" ]]; then
        handleXray stop
        removeUninstallUnit "${xrayUnit}"
        echoContent green " ---> 删除Xray开机自启完成"
    fi
    if [[ "${coreKind}" == "2" || -n "${singBoxConfigPath}" || -f "${singBoxUnit}" ]]; then
        handleSingBox stop
        removeUninstallUnit "${singBoxUnit}"
        echoContent green " ---> 删除sing-box开机自启完成"
    fi
    if [[ "${release}" != "alpine" ]]; then
        systemctl daemon-reload >/dev/null 2>&1
    fi

    removeOwnCronEntries
    # 跳跃规则要趁片段还在时收：firewalld 的只能按片段里的目标端口认
    removeProtocolPortHopping hysteria2 "${SINGBOX_FRAGMENT_DIR}/06_hysteria2_inbounds.json"
    removeProtocolPortHopping hysteria2 "${XRAY_CONF_DIR}/17_hysteria_inbounds.json"
    removeProtocolPortHopping tuic "${SINGBOX_FRAGMENT_DIR}/09_tuic_inbounds.json"
    removeOwnFirewallRules
    # 伪装站是不是本脚本铺的记在安装根里，趁它还在先看
    local blogSiteOurs=
    if [[ -d "${nginxStaticPath}" ]] && blogSiteTemplate >/dev/null; then
        blogSiteOurs=1
    fi
    rm -rf ${PROXY_AGENT_DIR}
    # 旧版本建过、从没用过的空目录
    rm -rf /tmp/Proxy-agent-tls
    # 脚本写进 nginx 配置目录的文件按 NGINX_SCRIPT_CONFS 收，另加端口自检的临时块：新文件进了常量，卸载就不会漏
    local nginxConf
    for nginxConf in ${NGINX_SCRIPT_CONFS} checkPortOpen.conf; do
        [[ -z "${nginxConfigPath}" ]] || rm -f "${nginxConfigPath}${nginxConf}"
    done

    unInstallSubscribe

    if [[ -n "${blogSiteOurs}" ]]; then
        rm -rf "${nginxStaticPath}"
        echoContent green " ---> 删除伪装网站完成"
    fi

    rm -rf /usr/bin/vasma
    rm -rf /usr/sbin/vasma
    rm -rf /usr/bin/pasly
    rm -rf /usr/sbin/pasly
    echoContent green " ---> 卸载快捷方式完成"
    echoContent green " ---> 卸载 Proxy-agent 脚本完成"
    reportUninstallLeftovers
}

# 自定义uuid
customUUID() {
    read -r -p "请输入合法的UUID，[回车]随机UUID:" currentCustomUUID
    echo
    if [[ -z "${currentCustomUUID}" ]]; then
        if [[ "${selectInstallType}" == "1" || "${coreKind}" == "1" ]]; then
            currentCustomUUID=$(${ctlPath} uuid)
        elif [[ "${selectInstallType}" == "2" || "${coreKind}" == "2" ]]; then
            currentCustomUUID=$(${ctlPath} generate uuid)
        fi

        echoContent yellow "uuid：${currentCustomUUID}\n"

    else
        if ! isValidUuid "${currentCustomUUID}"; then
            echoContent red " ---> UUID 格式非法，需 8-4-4-4-12 位十六进制（例：550e8400-e29b-41d4-a716-446655440000）"
            exit 1
        fi
        # 仅 Reality 安装时 frontingType 为空，回退到 frontingTypeReality
        local dupCheckFile="${frontingType:-${frontingTypeReality}}"
        local checkUUID=
        if [[ "${coreKind}" == "1" ]]; then
            # Xray 客户端字段是 id（trojan 为 password），不是 uuid——查错字段查重永远通过，
            # 而同 inbound 内重复凭据会让 Xray 拒绝启动
            checkUUID=$(jq -r --arg currentUUID "$currentCustomUUID" '(.inbounds[0].settings.clients // .inbounds[1].settings.clients)[]? | select((.id // .password) == $currentUUID) | .email' ${configPath}${dupCheckFile}.json 2>/dev/null)
        elif [[ "${coreKind}" == "2" ]]; then
            checkUUID=$(jq -r --arg currentUUID "$currentCustomUUID" '.inbounds[0].users[]? | select((.uuid // .password) == $currentUUID) | .name // .username' ${configPath}${dupCheckFile}.json 2>/dev/null)
        fi

        if [[ -n "${checkUUID}" ]]; then
            echoContent red " ---> UUID不可重复"
            exit 1
        fi
    fi
}

# 自定义email：不合法、重复或订阅键撞车就重问；重问时读不到输入（不在终端）才退出，不拿随机名顶替明确给过的名字
customUserEmail() {
    local checkEmail emailCheckFile subKeyClash usersFilter retried=
    while true; do
        if ! read -r -p "请输入合法的email，[回车]取UUID第一段:" currentCustomEmail && [[ -n "${retried}" ]]; then
            exit 1
        fi
        echo
        # 回车取 UUID 的第一段，同样过下面的查重：名字会出现在拼车页面与通知里，整个 UUID 就是凭据
        if [[ -z "${currentCustomEmail}" ]]; then
            currentCustomEmail="${currentCustomUUID%%-*}"
            echoContent yellow "email: ${currentCustomEmail}\n"
        fi
        retried=1
        if ! isValidAccountName "${currentCustomEmail}"; then
            echoContent red " ---> email 格式非法，仅允许字母数字及 . _ @ + -，长度 1-64"
            continue
        fi
        # 存量条目形如 "<base>-<协议后缀>"，按 base 精确比对（兼容无后缀的历史条目）。
        # Xray 字段是 email 不是 name；同 inbound 内 email 重复会让 Xray 拒绝启动
        checkEmail=
        emailCheckFile="${frontingType:-${frontingTypeReality}}"
        if [[ "${coreKind}" == "1" ]]; then
            checkEmail=$(jq -r --arg currentEmail "$currentCustomEmail" '(.inbounds[0].settings.clients // .inbounds[1].settings.clients)[]? | (.email // .name) as $e | select($e == $currentEmail or ($e | sub("-[^-]*$"; "")) == $currentEmail) | $e' ${configPath}${emailCheckFile}.json 2>/dev/null)
        elif [[ "${coreKind}" == "2" ]]; then
            checkEmail=$(jq -r --arg currentEmail "$currentCustomEmail" '.inbounds[0].users[]? | (.name // .username) as $e | select($e == $currentEmail or ($e | sub("-[^-]*$"; "")) == $currentEmail) | $e' ${configPath}${emailCheckFile}.json 2>/dev/null)
        fi
        if [[ -n "${checkEmail}" ]]; then
            echoContent red " ---> email不可重复"
            continue
        fi
        # 订阅文件按名字的第一个 - 段分（与拼车同一规则）：第一段相同的两个账号共用一份订阅、互相看得到对方的凭据
        usersFilter='(.inbounds[0].settings.clients // .inbounds[1].settings.clients)[]? | (.email // .name)'
        [[ "${coreKind}" == "2" ]] && usersFilter='.inbounds[0].users[]? | (.name // .username)'
        subKeyClash=$(jq -r --arg k "${currentCustomEmail%%-*}" "[${usersFilter} | sub(\"-[^-]*\$\"; \"\") | select(split(\"-\")[0] == \$k)] | first // empty" \
            "${configPath}${emailCheckFile}.json" 2>/dev/null)
        if [[ -n "${subKeyClash}" ]]; then
            echoContent red " ---> $(t ACCOUNT_SUB_KEY_TAKEN "${currentCustomEmail}" "${subKeyClash}")"
            continue
        fi
        return 0
    done
}

# xrayConfigTest → 用 `xray run -test` 校验整个 confdir（无副作用），不过时打出前 20 行原因并返回 1；没装 Xray 或它不认 -test 时放行
xrayConfigTest() {
    local out
    [[ -f "${XRAY_BIN}" ]] && ${XRAY_BIN} help run 2>/dev/null | grep -- "-test" >/dev/null || return 0
    out=$(${XRAY_BIN} run -test -confdir "${XRAY_CONF_DIR}" 2>&1) && return 0
    head -20 <<<"${out}"
    return 1
}

# 把一次账户变更（add UUID EMAIL / delName KEY / set FILE）按协议注册表应用到全部已装协议；KEY 是去掉协议后缀的
# 账户名，按名删是因为各协议文件的用户顺序不保证一致；set 的 FILE 是 {"<协议ID>": [clients…]}，只写里面有的协议，
# 空数组合法（能否启动由内核校验兜底）。全程 jsonTx 事务：任一文件写失败即整体回滚；落盘后、reload 前过内核级校验。
applyAccountChangeAllProtocols() {
    local action=$1
    local arg1=$2
    local arg2=$3

    if [[ "${action}" != "add" && "${action}" != "delName" && "${action}" != "set" ]]; then
        echoContent red " ---> $(t ACCOUNT_TX_BAD_ACTION "${action}")"
        return 1
    fi
    if [[ "${action}" == "set" ]] && ! jq -e 'type == "object"' "${arg1}" >/dev/null 2>&1; then
        echoContent red " ---> $(t ACCOUNT_TX_BAD_SET_FILE)"
        return 1
    fi

    # 快照建在安装根下（与 xray/ 和 sing-box/ 两个目标目录同文件系统，恢复用 cp 才可靠）
    if ! jsonTxBegin "${PROXY_AGENT_DIR}"; then
        echoContent red " ---> $(t ACCOUNT_TX_BEGIN_FAILED)"
        return 1
    fi

    local protocolId targetDir targetFile usersPath nameField delFilter clients newContent
    local touchedXray= touchedSingBox=
    for protocolId in ${currentInstallProtocolType//,/ }; do
        # 两个内核可装清单的并集：2/5/8 已废弃冻结，20 是内部 inbound；12 仅 Xray
        protocolInstallableOn 1 "${protocolId}" || protocolInstallableOn 2 "${protocolId}" || continue
        if [[ "${protocolId}" == "12" && "${coreKind}" != "1" ]]; then
            continue
        fi

        # hy2/tuic 恒在 sing-box 树（Xray 内核下是 sidecar），其余跟随当前内核目录
        targetDir="${configPath}"
        if [[ "${protocolId}" == "6" || "${protocolId}" == "9" ]]; then
            targetDir="${singBoxConfigPath}"
        fi
        targetFile=$(getProtocolConfigPath "${protocolId}" "${targetDir}")
        usersPath=$(getProtocolUsersPath "${coreKind}" "${protocolId}")
        # set 只碰 FILE 里列出的协议，不在里面的连快照都不做
        if [[ "${action}" == "set" ]]; then
            clients=$(jq -c --arg k "${protocolId}" '.[$k] // empty' "${arg1}" 2>/dev/null)
            [[ -z "${clients}" ]] && continue
        fi
        if [[ -z "${targetFile}" || -z "${usersPath}" || ! -f "${targetFile}" ]]; then
            echoContent red " ---> $(t ACCOUNT_TX_FILE_MISSING) [$(getProtocolDisplayName "${protocolId}")]"
            jsonTxRollback
            return 1
        fi

        if ! jsonTxTrack "${targetFile}"; then
            echoContent red " ---> $(t ACCOUNT_TX_BEGIN_FAILED)"
            jsonTxRollback
            return 1
        fi

        if [[ "${action}" == "add" ]]; then
            if [[ "${coreKind}" == "1" ]]; then
                clients=$(initXrayClients "${protocolId}" "${arg1}" "${arg2}")
            else
                clients=$(initSingBoxClients "${protocolId}" "${arg1}" "${arg2}")
            fi
            # 生成器若给出空数组，写进去就是把这个协议的用户整个清空还报成功
            if [[ "$(jq 'length' <<<"${clients}" 2>/dev/null)" -lt 1 ]]; then
                echoContent red " ---> $(t ACCOUNT_TX_EMPTY_CLIENTS) [$(getProtocolDisplayName "${protocolId}")]"
                jsonTxRollback
                return 1
            fi
            newContent=$(jq --argjson newClients "${clients}" "${usersPath} = \$newClients" "${targetFile}" 2>/dev/null)
        elif [[ "${action}" == "set" ]]; then
            newContent=$(jq --argjson newClients "${clients}" "${usersPath} = \$newClients" "${targetFile}" 2>/dev/null)
        else
            nameField=$(getProtocolNameField "${coreKind}" "${protocolId}")
            if [[ -z "${nameField}" ]]; then
                echoContent red " ---> $(t ACCOUNT_TX_NAME_FIELD_MISSING) [$(getProtocolDisplayName "${protocolId}")]"
                jsonTxRollback
                return 1
            fi
            delFilter="${usersPath}"' |= map(select(((.[$f] // "") | sub("-[^-]*$"; "")) != $key))'
            newContent=$(jq --arg f "${nameField}" --arg key "${arg1}" "${delFilter}" "${targetFile}" 2>/dev/null)
        fi
        # 16 有两层用户，registry 只认外层，内层每次跟着重写，不然删掉的人内层还在
        if [[ "${protocolId}" == "16" && -n "${newContent}" ]]; then
            newContent=$(shadowTlsWithInnerUsers "${newContent}")
        fi
        if [[ -z "${newContent}" ]] || ! jsonWriteFile "${targetFile}" "${newContent}" false; then
            echoContent red " ---> $(t ACCOUNT_TX_WRITE_FAILED) [$(getProtocolDisplayName "${protocolId}")]"
            jsonTxRollback
            return 1
        fi

        if [[ "${targetDir}" == "${singBoxConfigPath}" && -n "${singBoxConfigPath}" ]]; then
            touchedSingBox=true
        else
            touchedXray=true
        fi
    done

    # add / delName 一个协议都没碰到就是什么都没写（只剩 20 或协议都卸了），报成功菜单会打「添加完成」；
    # set 不查：拼车对账给的载荷里可以只有没装的协议
    if [[ "${action}" != "set" && -z "${touchedXray}${touchedSingBox}" ]]; then
        echoContent red " ---> $(t ACCOUNT_TX_NO_PROTOCOL)"
        jsonTxRollback
        return 1
    fi

    # 先验 Xray，再合并 sing-box 的账号片段。服务直接读 config.json，合并前要把它和片段一起纳入回滚。
    if [[ -n "${touchedXray}" && "${coreKind}" == "1" ]] && ! xrayConfigTest; then
        echoContent red " ---> $(t ACCOUNT_TX_VALIDATE_FAILED)"
        jsonTxRollback
        return 1
    fi
    if [[ -n "${touchedSingBox}" && -f "${SINGBOX_BIN}" ]]; then
        if ! jsonTxTrack "${SINGBOX_MERGED_CONFIG}"; then
            echoContent red " ---> $(t ACCOUNT_TX_BEGIN_FAILED)"
            jsonTxRollback
            return 1
        fi
        if ! singBoxMergeConfig; then
            echoContent red " ---> $(t ACCOUNT_TX_VALIDATE_FAILED)"
            jsonTxRollback
            return 1
        fi
    elif sidecarBlocksReload; then
        echoContent red " ---> $(t ACCOUNT_TX_VALIDATE_FAILED)"
        jsonTxRollback
        return 1
    fi

    jsonTxCommit
}

# addUser → 用户管理 → 添加用户。拼车开着时按成员加（额度、到期、协议）；关着时问个数，逐个问 UUID 与名字，
# 加进所有协议，重建订阅后打印各人的订阅地址
addUser() {
    local userNum uuid email names=() name
    if carpoolEnabled; then
        echoContent yellow " ---> $(t CARPOOL_ACCOUNTS_MANAGED)"
        carpoolMemberAdd
        return
    fi
    echoContent yellow "# 添加单个用户时可自定义email和uuid"
    echoContent yellow "# 如安装了Hysteria或者Tuic，账号会同时添加到相应的类型下面\n"
    read -r -p "请输入要添加的用户数量:" userNum
    echo
    if [[ ! "${userNum}" =~ ^[1-9][0-9]{0,2}$ ]]; then
        echoContent red " ---> 输入有误，请重新输入"
        return 1
    fi
    while ((userNum > 0)); do
        readConfigHostPathUUID
        ((userNum--)) || true

        customUUID
        customUserEmail

        uuid=${currentCustomUUID}
        email=${currentCustomEmail}

        applyAccountChangeAllProtocols add "${uuid}" "${email}" || return 1
        names+=("${email}")
    done
    reloadCore
    echoContent green " ---> 添加完成"
    carpoolRefreshSubscribe
    for name in "${names[@]}"; do
        carpoolShowMemberLinks "${name}"
    done
}

# removeAccount NAME → 拼车关着时删一个用户：确认后从所有协议里删掉，连同按账号选的出口与他的订阅文件。拼车开着时走 carpoolMemberEdit remove
removeAccount() {
    local name=$1 confirmDelete
    read -r -p "$(t REMOVE_USER_CONFIRM "${name}")" confirmDelete
    if ! isYesInput "${confirmDelete}"; then
        echoContent yellow " ---> $(t CANCELLED)"
        return 0
    fi
    applyAccountChangeAllProtocols delName "${name}" || return 1
    if ! chainAccountForget "${name}"; then
        echoContent red " ---> $(t CHAIN_ACCOUNT_FORGET_FAILED "${name}")"
    fi
    reloadCore
    carpoolRefreshSubscribe
    # 订阅文件按名字第一段命名，剩下的账号还有同一段时那份文件是它的，不能删
    if [[ ! -e "${SUBSCRIBE_LOCAL_DIR}/default/$(carpoolSubscribeKey "${name}")" ]]; then
        removeSubscriptionFiles "${name}"
    fi
}

# ======================= 拼车 =======================

# carpoolLock → 0=拿到 state 读-改-写锁（fd 9，最多等 10 秒）；flock 缺失或超时返回 1。锁只包 state 的读写，不包 reload
# BusyBox 的 flock 没有 -w，等待用 -n 轮询
carpoolLock() {
    local i
    if ! command -v flock >/dev/null 2>&1; then
        echoContent red " ---> $(t CARPOOL_FLOCK_MISSING)"
        return 1
    fi
    mkdir -p "${CARPOOL_DIR}"
    exec 9>>"${CARPOOL_LOCK_FILE}" || return 1
    for i in $(seq 1 20); do
        flock -n 9 && return 0
        sleep 0.5
    done
    exec 9>&-
    return 1
}

carpoolUnlock() {
    flock -u 9 2>/dev/null
    exec 9>&-
}

# carpoolEnabled → 0=state.json 存在且 enabled
carpoolEnabled() {
    local state
    state=$(carpoolReadState) || return 1
    [[ "$(jq -r '.enabled' <<<"${state}")" == "true" ]]
}

# carpoolCurrentClientsMap → {"<ID>": [clients…]}，每个已装拼车协议文件当前的用户数组（按目录扫，不信全局变量）
carpoolCurrentClientsMap() {
    local id file usersPath current map="{}"
    for id in $(carpoolInstalledProtocolsJson "$(scanInstalledProtocols "${XRAY_CONF_DIR}")" | jq -r '.[]'); do
        file=$(getProtocolConfigPath "${id}" "${XRAY_CONF_DIR}/")
        usersPath=$(getProtocolUsersPath 1 "${id}")
        [[ -f "${file}" && -n "${usersPath}" ]] || continue
        current=$(jq -c "${usersPath} // []" "${file}" 2>/dev/null) || return 1
        map=$(jq -c --arg k "${id}" --argjson v "${current}" '.[$k] = $v' <<<"${map}") || return 1
    done
    printf '%s\n' "${map}"
}

# ensureCarpoolCron → crontab 里确保有一条 CarpoolTick；按 "install.sh CarpoolTick" 子串判重，车主改过间隔的行不会被再加一条
ensureCarpoolCron() {
    crontabHas "${PROXY_AGENT_DIR}/install.sh CarpoolTick" && return 0
    crontabReplace "*/5 * * * * PROXY_AGENT_DIR=${PROXY_AGENT_DIR} /bin/bash ${PROXY_AGENT_DIR}/install.sh CarpoolTick >> ${CARPOOL_LOG_FILE} 2>&1" \
        "${PROXY_AGENT_DIR}/install.sh CarpoolTick" || echoContent yellow " ---> $(t CARPOOL_CRON_FAILED)"
}

# carpoolXrayServiceEnv on|off → Xray 服务带不带 XRAY_BUF_SPLICE=disable 与停止钩子；systemd 写 drop-in（有改动才 daemon-reload），OpenRC 写 conf.d。
# 拼车开着必须带：Vision 下行走 splice 时要到连接关闭才计入用户统计，重载时在途的整段丢；
# 关机、重启不经 handleXray，停止钩子不挂上，上次 tick 之后的计数随进程丢。须在 Xray 启动前调
carpoolXrayServiceEnv() {
    local dropIn=/etc/systemd/system/xray.service.d/carpool.conf confD=/etc/conf.d/xray
    local hook="PROXY_AGENT_DIR=${PROXY_AGENT_DIR} /bin/bash ${PROXY_AGENT_DIR}/install.sh CarpoolCollect"
    local unit=$'[Service]\nEnvironment=XRAY_BUF_SPLICE=disable\nExecStop=-/usr/bin/env '"${hook}"
    local line='export XRAY_BUF_SPLICE=disable' stopPre="stop_pre() { ${hook}; }" kept want
    if [[ -f /etc/systemd/system/xray.service ]]; then
        if [[ "$1" == "on" && "$(cat "${dropIn}" 2>/dev/null)" != "${unit}" ]]; then
            if ! { mkdir -p "${dropIn%/*}" && printf '%s\n' "${unit}" >"${dropIn}"; }; then
                echoContent red " ---> $(t CARPOOL_ENSURE_WRITE_FAILED "${dropIn}")"
                return 1
            fi
        elif [[ "$1" == "off" && -e "${dropIn}" ]]; then
            rm -f "${dropIn}"
            rmdir "${dropIn%/*}" 2>/dev/null
        else
            return 0
        fi
        systemctl daemon-reload
    elif [[ -f /etc/init.d/xray ]]; then
        # 车主自己写在 conf.d 里的行原样留着；init 脚本不定义 stop_pre，openrc-run 先读 conf.d，这里定义的就是停止前钩子
        kept=$(grep -vxF -e "${line}" -e "${stopPre}" "${confD}" 2>/dev/null)
        want=${kept}
        [[ "$1" == "on" ]] && want=${kept:+${kept}$'\n'}${line}$'\n'${stopPre}
        [[ "${want}" == "$(cat "${confD}" 2>/dev/null)" ]] && return 0
        if [[ -z "${want}" ]]; then
            rm -f "${confD}"
        elif ! printf '%s\n' "${want}" >"${confD}"; then
            echoContent red " ---> $(t CARPOOL_ENSURE_WRITE_FAILED "${confD}")"
            return 1
        fi
    fi
}

# ensureCarpoolXray → 拼车开着：补齐 Xray 服务环境、policy 统计字段与 12_stats_api.json、确保 cron 行、对账 clients；
# 关着：撤掉前三样。挂在 handleXray start，绝不 exit：对账失败只打一行，事务已回滚，下个 tick 重试
ensureCarpoolXray() {
    local statsFile="${XRAY_CONF_DIR}/12_stats_api.json" policyFile="${XRAY_CONF_DIR}/12_policy.json"
    local state want
    # 从没开过拼车（没有 state）就什么都不碰：车主自己开的 policy 统计字段不是拼车加的
    [[ -f "${CARPOOL_STATE_FILE}" ]] || return 0
    if ! state=$(carpoolReadState) || [[ "$(jq -r '.enabled' <<<"${state}")" != "true" ]]; then
        carpoolXrayServiceEnv off
        [[ -f "${statsFile}" ]] && rm -f "${statsFile}"
        if [[ -f "${policyFile}" ]] && jq -e '.policy.levels."0" | has("statsUserUplink") or has("statsUserDownlink")' "${policyFile}" >/dev/null 2>&1; then
            jsonModifyFile "${policyFile}" 'del(.policy.levels."0".statsUserUplink, .policy.levels."0".statsUserDownlink)' false
        fi
        return 0
    fi
    carpoolXrayServiceEnv on || return 1
    if [[ ! -f "${policyFile}" ]]; then
        echoContent red " ---> $(t CARPOOL_POLICY_MISSING "${policyFile}")"
        return 1
    fi
    if ! jq -e '.policy.levels."0".statsUserUplink == true and .policy.levels."0".statsUserDownlink == true' "${policyFile}" >/dev/null 2>&1; then
        if ! jsonModifyFile "${policyFile}" '.policy.levels."0".statsUserUplink = true | .policy.levels."0".statsUserDownlink = true' false; then
            echoContent red " ---> $(t CARPOOL_ENSURE_WRITE_FAILED "${policyFile}")"
            return 1
        fi
    fi
    want=$(jq -cn --arg listen "127.0.0.1:$(jq -r '.apiPort' <<<"${state}")" '{stats: {}, api: {tag: "api", listen: $listen, services: ["StatsService"]}}')
    if [[ "$(jq -Sc . "${statsFile}" 2>/dev/null)" != "$(jq -Sc . <<<"${want}")" ]]; then
        if ! jsonWriteFile "${statsFile}" "${want}" false; then
            echoContent red " ---> $(t CARPOOL_ENSURE_WRITE_FAILED "${statsFile}")"
            return 1
        fi
    fi
    ensureCarpoolCron
    carpoolReconcile "${state}" >/dev/null || echoContent yellow " ---> $(t CARPOOL_RECONCILE_FAILED)"
}

# carpoolReconcile STATE → 各协议文件的 clients 对齐到期望值：有差异走账户事务 set；输出 changed / unchanged
carpoolReconcile() {
    local map payload tmp
    map=$(carpoolCurrentClientsMap) || return 1
    payload=$(carpoolReconcilePayload "$1" "${map}") || return 1
    if [[ -z "${payload}" ]]; then
        echo unchanged
        return 0
    fi
    tmp=$(mktemp "${CARPOOL_DIR}/.set.XXXXXX") || return 1
    printf '%s\n' "${payload}" >"${tmp}"
    readInstallProtocolType
    if ! applyAccountChangeAllProtocols set "${tmp}" >&2; then
        rm -f "${tmp}"
        return 1
    fi
    rm -f "${tmp}"
    echo changed
}

# carpoolCollect STATE → 向 StatsService 取一次增量（-reset）累加进 state 并输出；Xray 没在跑原样输出；查询失败返回 1。
# 调用方持锁，STATE 是刚从盘上读出的：-reset 之前先原样写回一次，写不进就返回 1、不读，
# 计数留在 Xray 里等下一次；读清之后才发现账写不进，这一轮各人的用量就再也补不回来
carpoolCollect() {
    local apiPort raw sums
    if ! xrayDaemonRunning; then
        printf '%s\n' "$1"
        return 0
    fi
    carpoolWriteState "$1" || return 1
    apiPort=$(jq -r '.apiPort' <<<"$1")
    if ! raw=$(${XRAY_BIN} api statsquery -s "127.0.0.1:${apiPort}" -t 3 -pattern 'user>>>' -reset 2>/dev/null); then
        return 1
    fi
    sums=$(carpoolSumStats "${raw}") || return 1
    carpoolAddUsage "$1" "${sums}"
}

# carpoolMachineSample [IFACE] → {"bootId", "counters": {网卡: {rx, tx}}}：IFACE 为空就取默认路由所在的网卡（v4 / v6 各一）；
# 一块都读不到返回 1。bootId 用来认出重启：重启后内核计数从 0 起
carpoolMachineSample() {
    local ifaces counters
    if [[ -n "$1" ]]; then
        ifaces=$(jq -cn --arg i "$1" '[$i]')
    else
        ifaces=$(carpoolDefaultRouteIfaces "$(cat /proc/net/route 2>/dev/null)" "$(cat /proc/net/ipv6_route 2>/dev/null)") || return 1
    fi
    counters=$(carpoolNetDevCounters "$(cat /proc/net/dev 2>/dev/null)" "${ifaces}") || return 1
    [[ "$(jq 'length' <<<"${counters}")" -gt 0 ]] || return 1
    jq -cn --arg b "$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)" --argjson c "${counters}" '{bootId: $b, counters: $c}'
}

# carpoolMachineStep STATE → 按 plan.interface（空就取默认路由的网卡）读一次网卡计数、累加进 .machine，输出新 state；读不到网卡返回 1
carpoolMachineStep() {
    local sample machine
    sample=$(carpoolMachineSample "$(jq -r '.plan.interface // ""' <<<"$1")") || return 1
    machine=$(carpoolMachineAdvance "$(jq -c '.machine // {}' <<<"$1")" "${sample}") || return 1
    jq -c --argjson m "${machine}" '.machine = $m' <<<"$1"
}

# carpoolCollectBeforeStop → 停 Xray 前的钩子（handleXray stop，与服务单元的停止钩子 CarpoolCollect）：拼车开着且 Xray 在跑就把内存里的计数
# 收进 state，整机网卡也记一次（重启后从 0 起），否则上次 tick 之后的都丢。只写 state 不判定：判定可能要重载，停机途中不能重载
carpoolCollectBeforeStop() {
    local state newState
    state=$(carpoolReadState) || return 0
    [[ "$(jq -r '.enabled' <<<"${state}")" == "true" ]] || return 0
    xrayDaemonRunning || return 0
    carpoolLock || return 0
    state=$(carpoolReadState)
    newState=$(carpoolCollect "${state}") && state=${newState}
    newState=$(carpoolMachineStep "${state}") && state=${newState}
    if ! carpoolWriteState "${state}"; then
        echoContent red " ---> $(t CARPOOL_TICK_STATE_WRITE_FAILED)"
    fi
    carpoolUnlock
}

# carpoolSubscribeMd5 NAME → 该成员订阅文件的文件名 = md5(订阅键 + salt)，与 subscribe 同一算法；无 salt 返回 1
carpoolSubscribeMd5() {
    local salt md5
    [[ -s "${SUBSCRIBE_LOCAL_DIR}/subscribeSalt" ]] || return 1
    salt=$(cat "${SUBSCRIBE_LOCAL_DIR}/subscribeSalt")
    md5=$(echo -n "$(carpoolSubscribeKey "$1")${salt}"$'\n' | md5sum | awk '{print $1}')
    [[ "${md5}" =~ ^[0-9a-f]{32}$ ]] || return 1
    printf '%s\n' "${md5}"
}

# carpoolMemberPageKey TOKEN NAME → 成员页文件名 = md5(车主页令牌:成员名)。不能用订阅 md5：转发成员页链接就等于转发订阅；
# 车主重生成令牌时成员页链接一起换
carpoolMemberPageKey() {
    local key
    key=$(printf '%s:%s' "$1" "$2" | md5sum | awk '{print $1}')
    [[ "${key}" =~ ^[0-9a-f]{32}$ ]] || return 1
    printf '%s\n' "${key}"
}

# carpoolWritePlaceholders STATE → 给每个 disabled 且已不在 inbound 里的成员覆盖写四个占位订阅文件；没有 salt 或订阅目录就跳过
carpoolWritePlaceholders() {
    local name reason label md5 present
    [[ -s "${SUBSCRIBE_LOCAL_DIR}/subscribeSalt" && -d "${SUBSCRIBE_DIR}/default" ]] || return 0
    present=$(carpoolCurrentClientsMap | jq -c '[.[] | .[]? | (.email // "") | sub("-[^-]*$"; "")]')
    while IFS=$'\t' read -r name reason; do
        [[ -z "${name}" ]] && continue
        jq -e --arg n "${name}" 'index($n) != null' <<<"${present}" >/dev/null 2>&1 && continue
        md5=$(carpoolSubscribeMd5 "${name}") || continue
        label=$(carpoolReasonText "${reason}")
        carpoolPlaceholderDefault "${label}" >"${SUBSCRIBE_DIR}/default/${md5}"
        carpoolPlaceholderClash "${label}" >"${SUBSCRIBE_DIR}/clashMeta/${md5}"
        carpoolPlaceholderSingBoxProfile "${label}" >"${SUBSCRIBE_DIR}/sing-box_profiles/${md5}"
        carpoolPlaceholderSingBoxConfig "${label}" >"${SUBSCRIBE_DIR}/sing-box/${md5}"
    done < <(jq -r '.members | to_entries[] | select(.value.status == "disabled") | "\(.key)\t\(.value.reason)"' <<<"$1")
}

# carpoolRefreshSubscribe → 改了会进订阅的东西之后按原 salt 静默重建订阅文件；只在订阅已装且 salt 已存在时建，否则 subscribe 在 cron 下会交互。
# 没建全（取不到本机地址、sing-box 模板拉不到）返回 1 并说一声；自己另有交代的调用方把这句输出丢掉
carpoolRefreshSubscribe() {
    readNginxSubscribe
    [[ -n "${subscribePort}" && -s "${SUBSCRIBE_LOCAL_DIR}/subscribeSalt" ]] || return 0
    if ! subscribe false true >/dev/null 2>&1; then
        echoContent yellow " ---> $(t SUBSCRIBE_REBUILD_INCOMPLETE)"
        return 1
    fi
}

# carpoolJudgeAndWrite STATE TODAY NOW [EXTRA_EVENTS] → 判定、记事件（EXTRA 在前）、写 state，输出 events；调用方持锁
carpoolJudgeAndWrite() {
    local state=$1 verdict events period
    period=$(carpoolPeriodStart "$2" "$(jq -r '.resetDay' <<<"${state}")")
    verdict=$(carpoolJudge "${state}" "$(jq -c '.notify' <<<"${state}")" "$2" "${period}")
    events=$(jq -c --argjson extra "${4:-[]}" '$extra + .events' <<<"${verdict}")
    state=$(carpoolAppendEvents "$(jq -c --arg now "$3" '.state | .lastTick = $now' <<<"${verdict}")" "${events}" "$3")
    carpoolWriteState "${state}" || return 1
    printf '%s\n' "${events}"
}

# carpoolSetNotified KEY true|false → 持锁改 state.notified[KEY]；只有值真的翻转了才返回 0，调用方据此只发一次通知
carpoolSetNotified() {
    local state rc
    carpoolLock || return 1
    if ! state=$(carpoolReadState) || [[ "$(jq -r --arg k "$1" '.notified[$k] // false' <<<"${state}")" == "$2" ]]; then
        carpoolUnlock
        return 1
    fi
    carpoolWriteState "$(jq -c --arg k "$1" --argjson v "$2" 'if $v then .notified[$k] = true else del(.notified[$k]) end' <<<"${state}")"
    rc=$?
    carpoolUnlock
    return "${rc}"
}

# carpoolSubscribeSettled SEEN → 订阅重建完之后持锁清掉 state.subscribeStale。值已经不是 SEEN（重建期间又有人恢复或应用了改动）
# 就留着，下次结算再建
carpoolSubscribeSettled() {
    local state rc=1
    carpoolLock || return 1
    if state=$(carpoolReadState); then
        carpoolWriteState "$(jq -c --argjson seen "$1" 'if (.subscribeStale // 0) == $seen then del(.subscribeStale) else . end' <<<"${state}")"
        rc=$?
    fi
    carpoolUnlock
    return "${rc}"
}

# carpoolSettle EVENTS → 放锁之后：对账 clients → 占位 → 有变更就重载 → state.subscribeStale 不是 0 就重建订阅、建完清掉。
# 重建跟着 state 走、不跟着这次的事件：对账或重载没过的那次建不了，标记留着，下次结算补上。
# state 从磁盘重读，不用调用方的副本：reload 里的 stop 钩子还会再写一笔
carpoolSettle() {
    local events=$1 state result now ev rc=1 stale
    now=$(date '+%F %H:%M')
    while read -r ev; do
        [[ -n "${ev}" ]] && echoContent yellow " ---> ${now} $(carpoolEventText "${ev}")"
    done < <(jq -c '.[]' <<<"${events}")
    # 读 state 和对账在同一把锁里：锁外读到的旧 state 晚写进协议文件，会盖掉关闭拼车时放回的用户；只放开 reload
    if carpoolLock; then
        state=$(carpoolReadState) && result=$(carpoolReconcile "${state}")
        rc=$?
        carpoolUnlock
    fi
    # 对账失败时每个 tick 都会重试：txFailed 只在第一次失败时发，成功一次后清掉去重键
    if [[ ${rc} -ne 0 ]]; then
        echoContent red " ---> ${now} $(t CARPOOL_RECONCILE_FAILED)"
        carpoolSetNotified "tx:failed" true && events=$(jq -c '. + [{type: "txFailed"}]' <<<"${events}")
        carpoolNotifyEvents "${events}"
        return 1
    fi
    if [[ "$(jq -r '.notified["tx:failed"] // false' <<<"${state}")" == "true" ]]; then
        carpoolSetNotified "tx:failed" false
    fi
    carpoolWritePlaceholders "${state}"
    if [[ "${result}" == "changed" ]]; then
        reloadCore
    fi
    stale=$(jq -r '.subscribeStale // 0' <<<"${state}")
    # 没建全就留着标记、下个 tick 再建：清掉的话恢复的人订阅一直停在占位。子 shell 是因为 subscribe 里
    # nginx 起不来是 exit 1，直接调的话这个 tick 到不了下面的页面、用量头与通知
    if [[ "${stale}" != "0" ]] && (carpoolRefreshSubscribe >/dev/null); then
        carpoolSubscribeSettled "${stale}"
    fi
    carpoolRenderPages
    carpoolSyncUserinfo
    carpoolNotifyEvents "${events}"
    return 0
}

# carpoolTelegramSend TEXT → 有合法的 telegram.conf 就发一条纯文本（curl 带超时，正文截到 4000 字符：Bot API 上限 4096）；
# 没配置静默返回 0，发失败打一行返回 1。失败文案里不放 curl 的原话：它可能带上含 token 的 URL
carpoolTelegramSend() {
    local conf token chat resp
    conf=$(carpoolReadTelegramConf "${CARPOOL_TELEGRAM_FILE}") || return 0
    token=$(sed -n 1p <<<"${conf}")
    chat=$(sed -n 2p <<<"${conf}")
    if ! resp=$(curl -s --connect-timeout 5 -m 15 -X POST "https://api.telegram.org/bot${token}/sendMessage" \
        --data-urlencode "chat_id=${chat}" --data-urlencode "text=${1:0:4000}" 2>/dev/null); then
        echoContent yellow " ---> $(t CARPOOL_TG_SEND_FAILED "curl")"
        return 1
    fi
    if ! jq -e '.ok == true' <<<"${resp}" >/dev/null 2>&1; then
        echoContent yellow " ---> $(t CARPOOL_TG_SEND_FAILED "$(jq -r '.description // "bad response"' <<<"${resp}" 2>/dev/null | head -c 120)")"
        return 1
    fi
    return 0
}

# carpoolNotifyEvents EVENTS → 事件合成一条消息发出去，每日摘要另发一条；没有 telegram.conf 就什么都不做，失败不影响退出码
carpoolNotifyEvents() {
    local state label text today
    [[ -f "${CARPOOL_TELEGRAM_FILE}" ]] || return 0
    state=$(carpoolReadState) || return 0
    label=$(jq -r '.notify.label' <<<"${state}")
    text=$(carpoolNotifyText "${label}" "$(jq -c 'map(select(.type != "digest"))' <<<"$1")")
    [[ -n "${text}" ]] && carpoolTelegramSend "${text}"
    if jq -e 'any(.type == "digest")' <<<"$1" >/dev/null 2>&1; then
        today=$(jq -r 'map(select(.type == "digest"))[0].date' <<<"$1")
        carpoolTelegramSend "[${label}]"$'\n'"$(carpoolDigestText "${state}" "${today}")"
    fi
    return 0
}

# carpoolTickExitTrap RC → cron 入口的退出守卫：tick 没走完就退出（多半是内核重载失败 exit 1）时发一条
carpoolTickExitTrap() {
    [[ "$1" -ne 0 ]] || return 0
    local label
    label=$(carpoolReadState 2>/dev/null | jq -r '.notify.label // "carpool"' 2>/dev/null)
    carpoolTelegramSend "[${label:-carpool}]"$'\n'"$(t CARPOOL_EVENT_TICK_ABORTED "$1")" || true
}

# carpoolTick → cron 入口 CarpoolTick（手动跑也行）：采集 → 同步 members.json 即时字段 → 判定写 state（持锁恰好一次）→ settle
carpoolTick() {
    local state newState today now installed errors normalized events
    state=$(carpoolReadState) || return 0
    [[ "$(jq -r '.enabled' <<<"${state}")" == "true" ]] || return 0
    today=$(date +%F)
    now=$(date '+%F %H:%M')
    if [[ "${coreKind}" != "1" ]]; then
        echoContent yellow " ---> ${now} $(t CARPOOL_TICK_NOT_XRAY)"
        carpoolLock || return 0
        state=$(carpoolReadState)
        local firstTime=
        if [[ "$(jq -r '.notified["inactive:core"] // false' <<<"${state}")" != "true" ]]; then
            carpoolWriteState "$(jq -c '.notified["inactive:core"] = true' <<<"${state}")" && firstTime=1
        fi
        carpoolUnlock
        [[ -n "${firstTime}" ]] && carpoolNotifyEvents '[{"type": "inactive"}]'
        return 0
    fi
    if ! carpoolLock; then
        echoContent red " ---> ${now} $(t CARPOOL_TICK_LOCK_FAILED)"
        return 1
    fi
    state=$(carpoolReadState)
    # 等锁时拼车可能刚被关掉：再判定会把关闭时恢复的人又停掉，之后也没有 tick 能纠正
    if [[ "$(jq -r '.enabled' <<<"${state}")" != "true" ]]; then
        carpoolUnlock
        return 0
    fi
    if newState=$(carpoolCollect "${state}"); then
        state=$(jq -c '.collectFailures = 0' <<<"${newState}")
    else
        state=$(jq -c '.collectFailures += 1' <<<"${state}")
        echoContent yellow " ---> ${now} $(t CARPOOL_TICK_COLLECT_FAILED "$(jq -r '.collectFailures' <<<"${state}")")"
    fi
    local membersOk=true fileId notices extra iface map
    installed=$(scanInstalledProtocols "${XRAY_CONF_DIR}")
    if map=$(carpoolCurrentClientsMap); then
        state=$(carpoolPruneRemoved "${state}" "${map}")
    fi
    if errors=$(carpoolValidateMembers "${CARPOOL_MEMBERS_FILE}" "${installed}" "$(carpoolForeignAccounts "${state}" "${map:-"{}"}")" "$(carpoolRetiredNames "${state}")" "$(carpoolMemberUuids "${state}")"); then
        normalized=$(carpoolNormalizeMembers "${CARPOOL_MEMBERS_FILE}")
        state=$(carpoolSyncLimits "${state}" "${normalized}")
    else
        membersOk=false
        echoContent yellow " ---> ${now} $(t CARPOOL_TICK_MEMBERS_INVALID "${CARPOOL_MEMBERS_FILE}")"
        echo "${errors}"
    fi
    # 整机读网卡，不看 Xray 在不在跑；网卡按刚同步的 plan.interface 取
    iface=$(jq -r '.plan.interface // ""' <<<"${state}")
    if newState=$(carpoolMachineStep "${state}"); then
        state=${newState}
    elif [[ -n "${iface}" ]]; then
        echoContent yellow " ---> ${now} $(t CARPOOL_TICK_NO_IFACE "${iface}")"
    else
        echoContent yellow " ---> ${now} $(t CARPOOL_TICK_NO_ROUTE)"
    fi
    # 文件无效按内容摘要只提醒一次；采集失败满 3 次 / 恢复各一次；每日摘要到点一次
    fileId=$(md5sum "${CARPOOL_MEMBERS_FILE}" 2>/dev/null | awk '{print $1}')
    notices=$(carpoolTickNotices "${state}" "${today}" "$((10#$(date +%H)))" "${membersOk}" "${fileId:-missing}")
    state=$(jq -c '.state' <<<"${notices}")
    extra=$(jq -c --arg r "$(tr '\n' ';' <<<"${errors}")" '.events | map(if .type == "invalid" then .reasons = $r else . end)' <<<"${notices}")
    if ! events=$(carpoolJudgeAndWrite "${state}" "${today}" "${now}" "${extra}"); then
        carpoolUnlock
        echoContent red " ---> ${now} $(t CARPOOL_TICK_STATE_WRITE_FAILED)"
        return 1
    fi
    carpoolUnlock
    carpoolSettle "${events}"
}

# carpoolRefuseIfEnabled → 拼车开着时拒绝切内核与装 6 / 9（它们让计量失真），红字并退出
carpoolRefuseIfEnabled() {
    carpoolEnabled || return 0
    echoContent red " ---> $(t CARPOOL_REFUSE_ENABLED)"
    exit 1
}

# carpoolCheckPrerequisites → 开启前的五项检查，逐条打印不满足的原因，任一不满足返回 1
carpoolCheckPrerequisites() {
    local ok=1 ver
    if [[ "${coreKind}" != "1" ]]; then
        echoContent red " ---> $(t CARPOOL_REQ_XRAY)"
        ok=
    else
        ver=$(xrayInstalledVersion)
        if [[ -z "${ver}" ]] || ! versionGreaterOrEqual "${ver}" "${CARPOOL_XRAY_MIN_VERSION}"; then
            echoContent red " ---> $(t CARPOOL_REQ_XRAY_VERSION "${ver:-?}" "${CARPOOL_XRAY_MIN_VERSION}")"
            ok=
        fi
    fi
    # 17 不算：它是 Xray 的入站，与别的协议一起计量
    if [[ "${currentInstallProtocolType}" == *",6,"* || "${currentInstallProtocolType}" == *",9,"* ]]; then
        echoContent red " ---> $(t CARPOOL_REQ_NO_SIDECAR)"
        ok=
    fi
    local id
    for id in $(carpoolUnmanagedProtocols "$(scanInstalledProtocols "${XRAY_CONF_DIR}")"); do
        echoContent red " ---> $(t CARPOOL_REQ_UNMANAGED_PROTOCOL "$(getProtocolDisplayName "${id}")" "$(getProtocolConfigPath "${id}" "${XRAY_CONF_DIR}/")")"
        ok=
    done
    if ! command -v flock >/dev/null 2>&1; then
        echoContent red " ---> $(t CARPOOL_FLOCK_MISSING)"
        ok=
    fi
    if ! ensureCronService >/dev/null 2>&1; then
        echoContent red " ---> $(t CARPOOL_REQ_CROND)"
        ok=
    fi
    [[ -n "${ok}" ]]
}

# carpoolPickApiPort → CARPOOL_API_PORT_FIRST–LAST 里第一个没被监听的端口给统计 API
carpoolPickApiPort() {
    # shellcheck disable=SC2046
    firstFreePort "$(listeningPorts tcp)" $(seq "${CARPOOL_API_PORT_FIRST}" "${CARPOOL_API_PORT_LAST}")
}

# carpoolAllAccounts CURRENT_MAP → {name: uuid}，inbound 里全部账号
carpoolAllAccounts() {
    carpoolForeignAccounts '{"members": {}}' "$1"
}

# carpoolFillUuids STATE → uuid 为空的成员各生成一个（xray uuid）
carpoolFillUuids() {
    local state=$1 name u
    for name in $(jq -r '.members | to_entries[] | select(.value.uuid == "") | .key' <<<"${state}"); do
        u=$(${XRAY_BIN} uuid 2>/dev/null)
        if ! isValidUuid "${u}"; then
            echoContent red " ---> $(t CARPOOL_UUID_GEN_FAILED)"
            return 1
        fi
        state=$(jq -c --arg n "${name}" --arg u "${u}" '.members[$n].uuid = $u' <<<"${state}")
    done
    printf '%s\n' "${state}"
}

# carpoolRemoveCron → 删掉 CarpoolTick 的 cron 行
carpoolRemoveCron() {
    crontabReplace "" "${PROXY_AGENT_DIR}/install.sh CarpoolTick" || echoContent yellow " ---> $(t CRON_REMOVE_FAILED)"
}

# removeSubscriptionFiles NAME → 删掉这个账号的五个订阅文件（含拼车占位）；拼车成员页由 carpoolRenderPages 按期望集合清掉。
# 按原 salt 算出文件名，五份都要撤掉，否则老地址仍能下载配置
removeSubscriptionFiles() {
    local md5 dir
    md5=$(carpoolSubscribeMd5 "$1") || return 0
    for dir in default clashMeta clashMetaProfiles sing-box sing-box_profiles; do
        rm -f "${SUBSCRIBE_DIR}/${dir}/${md5}"
    done
}

# carpoolFixRequiredProtocols STATE → 成员的协议数组缺了本机装着的 0 / 7、文件别处都没问题时，在终端上列出谁缺哪个、问一次，答 y 补进 members.json。
# 0=补上了；没缺、不在终端、还有别的错、车主不补都返回 1 且文件不动，调用方之后照常校验、报错。
# STATE 给校验用（已删的名字、成员凭据），没有旧 state 传 {}
carpoolFixRequiredProtocols() {
    local installed missing map foreign fixed check name id answer
    installed=$(scanInstalledProtocols "${XRAY_CONF_DIR}")
    missing=$(carpoolMissingRequired "${CARPOOL_MEMBERS_FILE}" "${installed}")
    if [[ -z "${missing}" || "${missing}" == "{}" ]] || ! stdinIsTty; then
        return 1
    fi
    map=$(carpoolCurrentClientsMap) || return 1
    foreign=$(carpoolForeignAccounts "$(jq -c '{members: (.members // {})}' "${CARPOOL_MEMBERS_FILE}")" "${map}") || return 1
    fixed=$(jq --argjson add "${missing}" '.members |= with_entries(if $add[.key] then .value.protocols = ((.value.protocols + $add[.key]) | unique) else . end)' "${CARPOOL_MEMBERS_FILE}") || return 1
    check=$(mktemp "${CARPOOL_DIR}/.members.check.XXXXXX") || return 1
    if ! jsonWriteFile "${check}" "${fixed}" false \
        || ! carpoolValidateMembers "${check}" "${installed}" "${foreign}" "$(carpoolRetiredNames "$1")" "$(carpoolMemberUuids "$1")" >/dev/null; then
        rm -f "${check}"
        return 1
    fi
    rm -f "${check}"
    while IFS=$'\t' read -r name id; do
        [[ -n "${name}" ]] && echoContent yellow " ---> $(t CARPOOL_ERR_PROTOCOL_REQUIRED "${name}" "${id}")"
    done < <(jq -r 'to_entries[] | .key as $n | .value[] | "\($n)\t\(.)"' <<<"${missing}")
    read -r -p "$(t CARPOOL_REQUIRED_FIX_CONFIRM)" answer
    isYesInput "${answer}" || return 1
    if ! jsonWriteFile "${CARPOOL_MEMBERS_FILE}" "${fixed}" false; then
        echoContent red " ---> $(t CARPOOL_ENSURE_WRITE_FAILED "${CARPOOL_MEMBERS_FILE}")"
        return 1
    fi
    echoContent green " ---> $(t CARPOOL_REQUIRED_FIXED "${CARPOOL_MEMBERS_FILE}")"
}

# carpoolEnable → 检查 → 没有 members.json 就按现有账号播种 → 写 state → reloadCore（start 钩子写片段、cron 行、对账）→ 第一次 tick
# carpoolConfirmReenable MERGED_STATE ACCOUNTS → 重开前把客户端看得见的改动列出来、逐项确认：0=照常开启，1=不在 tty 上（已报错），2=车主取消
# 关闭期间在菜单里删掉、改过的账号，state 还记着旧凭据；不问就开，删掉的人会带着旧 UUID 回来
carpoolConfirmReenable() {
    local changes name from to answer
    changes=$(carpoolReenableChanges "$1" "$2") || return 1
    jq -e '(.restore + .uuid) | length == 0' <<<"${changes}" >/dev/null && return 0
    echoContent skyBlue "\n$(t CARPOOL_REENABLE_TITLE)"
    for name in $(jq -r '.restore[]' <<<"${changes}"); do
        echoContent yellow " ---> $(t CARPOOL_REENABLE_RESTORE "${name}")"
    done
    while IFS=$'\t' read -r name from to; do
        [[ -n "${name}" ]] && echoContent yellow " ---> $(t CARPOOL_REENABLE_UUID "${name}" "${from}" "${to}")"
    done < <(jq -r '.uuid[] | "\(.name)\t\(.from)\t\(.to)"' <<<"${changes}")
    if ! stdinIsTty; then
        echoContent red " ---> $(t CARPOOL_REENABLE_NEEDS_TTY)"
        return 1
    fi
    for name in $(jq -r '.restore[], .uuid[].name' <<<"${changes}"); do
        read -r -p "$(t CARPOOL_REENABLE_CONFIRM "${name}")" answer
        isYesInput "${answer}" || return 2
    done
}

# carpoolApiReady PORT → 0=统计 API 片段写着这个端口、且本机已在监听。start 钩子失败时 Xray 照样起来，
# 不核对就会报「已开启」而一笔流量都采不到
carpoolApiReady() {
    local i
    [[ "$(jq -r '.api.listen // empty' "${XRAY_CONF_DIR}/12_stats_api.json" 2>/dev/null)" == "127.0.0.1:$1" ]] || return 1
    for i in 1 2 3; do
        portListed "$1" "$(listeningPorts tcp)" && return 0
        sleep 1
    done
    return 1
}

carpoolEnable() {
    local installed map accounts seed fileMembers errors normalized state oldState= retired='[]' memberUuids='{}' today apiPort rc
    if carpoolEnabled; then
        echoContent yellow " ---> $(t CARPOOL_ALREADY_ENABLED)"
        return 0
    fi
    carpoolCheckPrerequisites || return 1
    sidecarReloadGuard || return 1
    mkdir -p "${CARPOOL_DIR}" && chmod 700 "${CARPOOL_DIR}"
    installed=$(scanInstalledProtocols "${XRAY_CONF_DIR}")
    map=$(carpoolCurrentClientsMap) || return 1
    accounts=$(carpoolAllAccounts "${map}")
    if [[ ! -f "${CARPOOL_MEMBERS_FILE}" ]]; then
        seed=$(carpoolSeedMembers "$(jq -c 'to_entries | map({name: .key, uuid: .value})' <<<"${accounts}")")
        if ! jsonWriteFile "${CARPOOL_MEMBERS_FILE}" "${seed}" false; then
            echoContent red " ---> $(t CARPOOL_ENSURE_WRITE_FAILED "${CARPOOL_MEMBERS_FILE}")"
            return 1
        fi
        echoContent green " ---> $(t CARPOOL_SEEDED "${CARPOOL_MEMBERS_FILE}" "$(jq 'length' <<<"${accounts}")")"
    fi
    fileMembers=$(jq -c '{members: (.members // {})}' "${CARPOOL_MEMBERS_FILE}" 2>/dev/null) || fileMembers='{"members": {}}'
    if oldState=$(carpoolReadState); then
        retired=$(carpoolRetiredNames "${oldState}")
        memberUuids=$(carpoolMemberUuids "${oldState}")
    fi
    carpoolFixRequiredProtocols "${oldState:-"{}"}"
    if ! errors=$(carpoolValidateMembers "${CARPOOL_MEMBERS_FILE}" "${installed}" "$(carpoolForeignAccounts "${fileMembers}" "${map}")" "${retired}" "${memberUuids}"); then
        echoContent red " ---> $(t CARPOOL_MEMBERS_INVALID "${CARPOOL_MEMBERS_FILE}")"
        echo "${errors}"
        return 1
    fi
    normalized=$(carpoolNormalizeMembers "${CARPOOL_MEMBERS_FILE}")
    today=$(date +%F)
    if [[ -n "${oldState}" ]]; then
        # 关着时改过重置日的，开启就是应用它：后果与应用时一样先说出来
        carpoolDiffText "$(carpoolDiffMembers "${oldState}" "${normalized}" "${accounts}" | jq -c '{added: [], removed: [], protocols: [], uuid: [], quota: [], expire: [], resetDay, memberResetDay, unmanaged: []}')"
        carpoolConfirmReenable "$(carpoolMergeState "${oldState}" "${normalized}" "${accounts}" "${today}")" "${accounts}"
        rc=$?
        if [[ ${rc} -eq 2 ]]; then
            echoContent yellow " ---> $(t CARPOOL_CANCELLED)"
            return 0
        fi
        [[ ${rc} -eq 0 ]] || return 1
        # 之前关过：成员的用量从零重新记。关着的那段没有计量，沿用的话跨过重置日又改了日子时上个周期的用量带进新周期，
        # 超额的人一开就被停。旧的 apiPort 被别人占了就换一个
        state=$(carpoolResetUsageState "$(jq -c '.enabled = true' <<<"${oldState}")")
        if portListed "$(jq -r '.apiPort' <<<"${state}")" "$(listeningPorts tcp)"; then
            apiPort=$(carpoolPickApiPort) || { echoContent red " ---> $(t CARPOOL_API_PORT_FAILED)"; return 1; }
            state=$(jq -c --argjson p "${apiPort}" '.apiPort = $p' <<<"${state}")
        fi
    else
        apiPort=$(carpoolPickApiPort) || { echoContent red " ---> $(t CARPOOL_API_PORT_FAILED)"; return 1; }
        state=$(carpoolInitialState "${apiPort}" "$(carpoolPeriodStart "${today}" "$(jq -r '.resetDay' <<<"${normalized}")")")
    fi
    # 订阅记成待重建，首开与重开都要：对账放进入站的人（文件里预置的新成员、放回的人、改回的 UUID）不重建就没有订阅或还是旧的
    state=$(carpoolSubscribeStaleMark "${state}")
    carpoolLock || return 1
    state=$(carpoolMergeState "${state}" "${normalized}" "${accounts}" "${today}")
    if ! state=$(carpoolFillUuids "${state}"); then
        carpoolUnlock
        return 1
    fi
    if ! carpoolWriteState "${state}"; then
        carpoolUnlock
        echoContent red " ---> $(t CARPOOL_TICK_STATE_WRITE_FAILED)"
        return 1
    fi
    carpoolUnlock
    reloadCore
    apiPort=$(jq -r '.apiPort' <<<"${state}")
    if ! carpoolApiReady "${apiPort}"; then
        carpoolLock || return 1
        if ! carpoolWriteState "${oldState:-$(carpoolReadState | jq -c '.enabled = false')}"; then
            carpoolUnlock
            echoContent red " ---> $(t CARPOOL_TICK_STATE_WRITE_FAILED)"
            return 1
        fi
        carpoolUnlock
        carpoolRemoveCron
        reloadCore
        echoContent red " ---> $(t CARPOOL_API_NOT_READY "${XRAY_CONF_DIR}/12_stats_api.json" "${apiPort}")"
        return 1
    fi
    carpoolTick
    echoContent green " ---> $(t CARPOOL_ENABLED)"
    if [[ -n "${oldState}" ]]; then
        echoContent yellow " ---> $(t CARPOOL_REENABLE_USAGE_RESET)"
    fi
    echoContent yellow " ---> $(t CARPOOL_ENABLED_HINT "${CARPOOL_MEMBERS_FILE}")"
    mainlandBlockOffer
}

# carpoolDisable → 关闭 = 不再计量：Xray 在跑就先采一次，超额停用者恢复、到期与手动停用者保持（可选一并恢复）；
# 确认之后从重读 state 到翻 enabled=false 整段持锁（对账事务不 reload），事务失败整体不关闭
carpoolDisable() {
    local state newState groups today answer restoreAll=false kept subscribeIncomplete=
    if ! carpoolEnabled; then
        echoContent yellow " ---> $(t CARPOOL_NOT_ENABLED)"
        return 0
    fi
    carpoolCollectBeforeStop
    state=$(carpoolReadState) || return 1
    today=$(date +%F)
    groups=$(carpoolCloseGroups "${state}" "${today}")
    kept=$(jq -r '(.expiredNow + .keepExpired + .keepManual) | join(", ")' <<<"${groups}")
    echoContent skyBlue "\n$(t CARPOOL_CLOSE_TITLE)"
    echoContent yellow " ---> $(t CARPOOL_CLOSE_WILL_RESTORE): $(jq -r '.restore | join(", ") | if . == "" then "-" else . end' <<<"${groups}")"
    echoContent yellow " ---> $(t CARPOOL_CLOSE_KEEP_DISABLED): ${kept:--}"
    echoContent yellow " ---> $(t CARPOOL_CLOSE_UNTOUCHED): $(jq -r '[.members | to_entries[] | select(.value.status == "active") | .key] | join(", ") | if . == "" then "-" else . end' <<<"${state}")"
    read -r -p "$(t CARPOOL_CLOSE_CONFIRM)" answer
    if ! isYesInput "${answer}"; then
        echoContent yellow " ---> $(t CARPOOL_CANCELLED)"
        return 0
    fi
    if [[ -n "${kept}" ]]; then
        read -r -p "$(t CARPOOL_CLOSE_RESTORE_ALL)" answer
        isYesInput "${answer}" && restoreAll=true
    fi
    carpoolLock || return 1
    state=$(carpoolReadState)
    # 停在提示上的这段流量只能在这里收：enabled 翻掉后停止钩子直接返回，重载一清就没了
    newState=$(carpoolCollect "${state}") && state=${newState}
    newState=$(carpoolMachineStep "${state}") && state=${newState}
    groups=$(carpoolCloseGroups "${state}" "${today}")
    state=$(carpoolApplyClose "${state}" "${groups}" "${restoreAll}")
    if ! carpoolWriteState "${state}" || ! carpoolReconcile "${state}" >/dev/null; then
        carpoolUnlock
        echoContent red " ---> $(t CARPOOL_CLOSE_TX_FAILED)"
        return 1
    fi
    state=$(jq -c '.enabled = false | .pageEnabled = false | .pageToken = "" | del(.removing)' <<<"${state}")
    if ! carpoolWriteState "${state}"; then
        carpoolUnlock
        echoContent red " ---> $(t CARPOOL_TICK_STATE_WRITE_FAILED)"
        return 1
    fi
    carpoolUnlock
    carpoolRemoveCron
    carpoolRemovePages
    carpoolEnsureNginxLocation off
    carpoolSyncUserinfo
    reloadCore
    # 关掉之后没有 tick 再补建：没建全要当场说，恢复的人订阅还停在占位上。subscribe 里 nginx 起不来是 exit 1，所以走子 shell
    (carpoolRefreshSubscribe >/dev/null) || subscribeIncomplete=1
    carpoolWritePlaceholders "$(carpoolReadState)"
    local restoredList keptList
    restoredList=$(jq -r --argjson all "${restoreAll}" '(.restore + (if $all then .keepExpired + .keepManual else [] end)) | join(", ") | if . == "" then "-" else . end' <<<"${groups}")
    keptList=$(jq -r --argjson all "${restoreAll}" '(.expiredNow + (if $all then [] else .keepExpired + .keepManual end)) | join(", ") | if . == "" then "-" else . end' <<<"${groups}")
    echoContent green " ---> $(t CARPOOL_DISABLED)"
    echoContent yellow " ---> $(t CARPOOL_CLOSE_WILL_RESTORE): ${restoredList}"
    echoContent yellow " ---> $(t CARPOOL_CLOSE_KEEP_DISABLED): ${keptList}"
    echoContent yellow " ---> $(t CARPOOL_DISABLED_HINT)"
    [[ -n "${subscribeIncomplete}" ]] && echoContent yellow " ---> $(t CARPOOL_CLOSE_SUBSCRIBE_INCOMPLETE)"
    carpoolNotifyEvents "$(jq -cn --arg r "${restoredList}" --arg k "${keptList}" '[{type: "closed", restored: $r, kept: $k}]')"
}

# carpoolApply → 应用 members.json：校验 → 显示差异 → 删除 / 换 UUID 逐项确认（非 tty 拒绝）→ 持锁重建成员表并判定 → settle
carpoolApply() {
    local installed map fileMembers errors normalized state accounts diff answer events name protocolId today force=
    if ! carpoolEnabled; then
        echoContent yellow " ---> $(t CARPOOL_NOT_ENABLED)"
        return 1
    fi
    installed=$(scanInstalledProtocols "${XRAY_CONF_DIR}")
    map=$(carpoolCurrentClientsMap) || return 1
    fileMembers=$(jq -c '{members: (.members // {})}' "${CARPOOL_MEMBERS_FILE}" 2>/dev/null) || fileMembers='{"members": {}}'
    state=$(carpoolReadState) || return 1
    carpoolFixRequiredProtocols "${state}"
    if ! errors=$(carpoolValidateMembers "${CARPOOL_MEMBERS_FILE}" "${installed}" "$(carpoolForeignAccounts "${fileMembers}" "${map}")" "$(carpoolRetiredNames "${state}")" "$(carpoolMemberUuids "${state}")"); then
        echoContent red " ---> $(t CARPOOL_MEMBERS_INVALID "${CARPOOL_MEMBERS_FILE}")"
        echo "${errors}"
        return 1
    fi
    while IFS=$'\t' read -r name protocolId; do
        [[ -n "${name}" ]] && echoContent yellow " ---> $(t CARPOOL_PROTOCOL_PENDING "${name}" "${protocolId}")"
    done < <(carpoolPendingProtocols "${CARPOOL_MEMBERS_FILE}" "${installed}")
    normalized=$(carpoolNormalizeMembers "${CARPOOL_MEMBERS_FILE}")
    accounts=$(carpoolAllAccounts "${map}")
    diff=$(carpoolDiffMembers "${state}" "${normalized}" "${accounts}")
    if carpoolDiffIsEmpty "${diff}"; then
        echoContent green " ---> $(t CARPOOL_APPLY_NO_CHANGES)"
        return 0
    fi
    echoContent skyBlue "\n$(t CARPOOL_APPLY_TITLE)"
    carpoolDiffText "${diff}"
    if carpoolDiffNeedsConfirm "${diff}"; then
        if ! stdinIsTty; then
            echoContent red " ---> $(t CARPOOL_APPLY_NEEDS_TTY)"
            return 1
        fi
        for name in $(jq -r '.removed[]' <<<"${diff}"); do
            read -r -p "$(t CARPOOL_APPLY_CONFIRM_REMOVE "${name}")" answer
            if ! isYesInput "${answer}"; then
                echoContent yellow " ---> $(t CARPOOL_CANCELLED)"
                return 0
            fi
        done
        for name in $(jq -r '.uuid[]' <<<"${diff}"); do
            read -r -p "$(t CARPOOL_APPLY_CONFIRM_UUID "${name}")" answer
            if ! isYesInput "${answer}"; then
                echoContent yellow " ---> $(t CARPOOL_CANCELLED)"
                return 0
            fi
        done
        force=1
    fi
    jq -e '(.added + .protocols | length) > 0' <<<"${diff}" >/dev/null 2>&1 && force=1
    carpoolLock || return 1
    today=$(date +%F)
    state=$(carpoolMergeState "$(carpoolReadState)" "${normalized}" "${accounts}" "${today}")
    state=$(carpoolMarkRemoved "${state}" "$(jq -c '.removed' <<<"${diff}")")
    if ! state=$(carpoolFillUuids "${state}"); then
        carpoolUnlock
        return 1
    fi
    [[ -n "${force}" ]] && state=$(carpoolSubscribeStaleMark "${state}")
    local summary applied
    summary=$(carpoolDiffText "$(jq -c '.unmanaged = []' <<<"${diff}")" | paste -sd ';' - | sed 's/;/ · /g')
    applied=$(jq -cn --arg s "${summary}" '[{type: "applied", summary: $s}]')
    if ! events=$(carpoolJudgeAndWrite "${state}" "${today}" "$(date '+%F %H:%M')" "${applied}"); then
        carpoolUnlock
        echoContent red " ---> $(t CARPOOL_TICK_STATE_WRITE_FAILED)"
        return 1
    fi
    carpoolUnlock
    for name in $(jq -r '.removed[]' <<<"${diff}"); do
        removeSubscriptionFiles "${name}"
        if ! chainAccountForget "${name}"; then
            echoContent red " ---> $(t CHAIN_ACCOUNT_FORGET_FAILED "${name}")"
        fi
    done
    carpoolSettle "${events}" || return 1
    echoContent green " ---> $(t CARPOOL_APPLIED)"
}

# carpoolResetUsage [NAME] → 清零这个成员本周期的已用流量，不给名字就是全员；先确认，随后判定一次（因超额停用的随之恢复）
carpoolResetUsage() {
    local name=${1:-} confirm state newState events
    if ! carpoolEnabled; then
        echoContent yellow " ---> $(t CARPOOL_NOT_ENABLED)"
        return 1
    fi
    if [[ -n "${name}" ]] && ! jq -e --arg n "${name}" '.members | has($n)' <<<"$(carpoolReadState)" >/dev/null 2>&1; then
        echoContent red " ---> $(t CARPOOL_RESET_NOT_MEMBER "${name}")"
        return 1
    fi
    if [[ -n "${name}" ]]; then
        read -r -p "$(t CARPOOL_RESET_ONE_CONFIRM "${name}")" confirm
    else
        read -r -p "$(t CARPOOL_RESET_ALL_CONFIRM)" confirm
    fi
    if ! isYesInput "${confirm}"; then
        echoContent yellow " ---> $(t CARPOOL_CANCELLED)"
        return 0
    fi
    carpoolLock || return 1
    state=$(carpoolReadState)
    # Xray 里上次 tick 之后的计数先收进旧账再清：不收的话下一个 tick 把它加进清零后的新账
    if newState=$(carpoolCollect "${state}"); then
        state=${newState}
    else
        echoContent yellow " ---> $(t CARPOOL_RESET_COLLECT_FAILED)"
    fi
    state=$(carpoolResetUsageState "${state}" "${name}")
    if ! events=$(carpoolJudgeAndWrite "${state}" "$(date +%F)" "$(date '+%F %H:%M')"); then
        carpoolUnlock
        echoContent red " ---> $(t CARPOOL_TICK_STATE_WRITE_FAILED)"
        return 1
    fi
    carpoolUnlock
    carpoolSettle "${events}" || return 1
    echoContent green " ---> $(t CARPOOL_RESET_DONE)"
}

# carpoolUsageHeader STATE → 用户列表上方的拼车概况：全局周期、下次重置、上次统计、整机用量与网卡、单位说明
carpoolUsageHeader() {
    echoContent skyBlue "\n$(jq -r '.notify.label' <<<"$1") · $(if [[ "$(jq -r '.enabled' <<<"$1")" == "true" ]]; then t CARPOOL_USAGE_STATE_ON; else t CARPOOL_USAGE_STATE_OFF; fi)"
    echoContent yellow " ---> $(t CARPOOL_PAGE_SHARED_PERIOD) $(jq -r '.period' <<<"$1") · $(t CARPOOL_PAGE_NEXT_RESET) $(carpoolNextPeriodStart "$(date +%F)" "$(jq -r '.resetDay' <<<"$1")") · $(t CARPOOL_USAGE_LAST_TICK) $(jq -r '.lastTick | if . == "" then "-" else . end' <<<"$1")"
    echoContent yellow " ---> $(carpoolMachineSummary "$1") · $(t CARPOOL_USAGE_IFACES "$(jq -r '(.machine.ifaces // []) | if length == 0 then "-" else join(", ") end' <<<"$1")")"
    echoContent yellow " ---> $(t CARPOOL_UNIT_NOTE)\n"
}

# carpoolWritePage FILE HTML → mktemp + mv 原子落盘，644（nginx 要读）
carpoolWritePage() {
    local tmp
    tmp=$(mktemp "${CARPOOL_PAGE_DIR}/.page.XXXXXX") || return 1
    if ! printf '%s\n' "$2" >"${tmp}"; then
        rm -f "${tmp}"
        return 1
    fi
    chmod 644 "${tmp}"
    mv -f "${tmp}" "$1"
}

# carpoolRemovePages → 清空页面目录（只放页面，所以整目录清）
carpoolRemovePages() {
    [[ -d "${CARPOOL_PAGE_DIR}" ]] || return 0
    find "${CARPOOL_PAGE_DIR}" -maxdepth 1 -type f -delete
}

# carpoolReloadNginx → 配置已过 nginx -t 之后让它生效：在跑就 reload，没在跑就 start。
# 起不来只返回非零、不退出：关拼车要接着把账号放回去，菜单启动时升级订阅配置也不能把菜单挡在外面
carpoolReloadNginx() {
    if [[ -n $(nginxPids) ]]; then
        nginx -s reload >/dev/null 2>&1
    else
        (handleNginx start)
    fi
}

# carpoolInsertPageBlock SRC DEST → SRC 加上页面的 location 块（插在 location / 之前）写进 DEST。
# 块经临时文件喂给 awk：BSD awk 的 -v 不吃多行串
carpoolInsertPageBlock() {
    local blockFile rc=0
    blockFile=$(mktemp "${CARPOOL_DIR}/.nginx.XXXXXX") || return 1
    carpoolNginxLocationBlock "${CARPOOL_PAGE_DIR}" >"${blockFile}"
    awk -v f="${blockFile}" 'function put() { while ((getline line < f) > 0) print line; close(f); done = 1 }
        /^    location \/ \{/ && !done { put() } { print } END { if (!done) put() }' "$1" >"$2" || rc=1
    rm -f "${blockFile}"
    return "${rc}"
}

# carpoolUserinfoUsageDropped BODY MAP_FILE → 0 = 有人的用量比 map 里的少（清零、新一期）。两边按行对齐比，调用方先确认只差 download
carpoolUserinfoUsageDropped() {
    local now before
    while IFS=$'\t' read -r now before; do
        ((${now:-0} < ${before:-0})) && return 0
    done < <(paste <(grep -oE 'download=[0-9]+' <<<"$1" | cut -d= -f2) <(grep -oE 'download=[0-9]+' "$2" 2>/dev/null | cut -d= -f2))
    return 1
}

# carpoolSyncUserinfo → 成员用量写进 map，订阅响应才带 subscription-userinfo。用量上涨每个 tick 都有，重载限成每小时至多一次；
# 用量变少（清零、新一期）与成员、配额、到期变了立刻生效。只读 state，不拿锁。
# 不用 carpoolReloadNginx：它会拉起没在跑的 nginx，tick 撞上安装流程停服的窗口会抢走 80 端口
carpoolSyncUserinfo() {
    local conf="${nginxConfigPath}subscribe.conf" state name value md5 body= tmp
    [[ -f "${conf}" ]] && grep -q 'paSubUserinfo' "${conf}" || return 0
    state=$(carpoolReadState) || return 0
    while IFS=$'\t' read -r name value; do
        [[ -n "${name}" ]] || continue
        md5=$(carpoolSubscribeMd5 "${name}") || continue
        body+="~/${md5}\$ \"${value}\";"$'\n'
    done < <(carpoolUserinfoTable "${state}")
    [[ "${body%$'\n'}" == "$(cat "${SUBSCRIBE_USERINFO_MAP}" 2>/dev/null)" ]] && return 0
    if [[ "$(sed -E 's/download=[0-9]+//' <<<"${body%$'\n'}")" == "$(sed -E 's/download=[0-9]+//' "${SUBSCRIBE_USERINFO_MAP}" 2>/dev/null)" ]] \
        && [[ -z "$(find "${SUBSCRIBE_USERINFO_MAP}" -mmin +59 2>/dev/null)" ]] \
        && ! carpoolUserinfoUsageDropped "${body}" "${SUBSCRIBE_USERINFO_MAP}"; then
        return 0
    fi
    # map 里有订阅地址的 md5，mktemp 的 0600 正好；nginx 的 master 是 root，读得到
    tmp=$(mktemp "${SUBSCRIBE_USERINFO_MAP}.XXXXXX") || return 0
    printf '%s' "${body}" >"${tmp}" && mv -f "${tmp}" "${SUBSCRIBE_USERINFO_MAP}"
    if [[ -n $(nginxPids) ]] && nginx -t >/dev/null 2>&1; then
        nginx -s reload >/dev/null 2>&1
    fi
    return 0
}

# carpoolEnsureNginxLocation on|off → subscribe.conf 里加 / 删页面的 location 块（按标记判重）；
# 改完过 nginx -t，不过就还原，不动订阅现有 location 的形状
carpoolEnsureNginxLocation() {
    local conf has=
    conf=$(subscribeLocationsFile)
    [[ -f "${conf}" ]] || return 0
    grep -q '# carpool-page-begin' "${conf}" && has=1
    if [[ "$1" == "on" && -z "${has}" ]]; then
        cp -f "${conf}" "${conf}.carpool.bak"
        carpoolInsertPageBlock "${conf}.carpool.bak" "${conf}" || { mv -f "${conf}.carpool.bak" "${conf}"; return 1; }
    elif [[ "$1" == "off" && -n "${has}" ]]; then
        cp -f "${conf}" "${conf}.carpool.bak"
        sed '/# carpool-page-begin/,/# carpool-page-end/d' "${conf}.carpool.bak" >"${conf}" || { mv -f "${conf}.carpool.bak" "${conf}"; return 1; }
    else
        return 0
    fi
    if nginx -t >/dev/null 2>&1; then
        rm -f "${conf}.carpool.bak"
        carpoolReloadNginx
    else
        mv -f "${conf}.carpool.bak" "${conf}"
        echoContent red " ---> $(t CARPOOL_PAGE_NGINX_FAILED)"
        return 1
    fi
}

# carpoolPendingText STATE → 页面顶部的提示：members.json 与 state 有差异就列出来，文件无效就说明；都没有输出空
carpoolPendingText() {
    local installed map fileMembers normalized diff
    installed=$(scanInstalledProtocols "${XRAY_CONF_DIR}")
    map=$(carpoolCurrentClientsMap) || return 0
    fileMembers=$(jq -c '{members: (.members // {})}' "${CARPOOL_MEMBERS_FILE}" 2>/dev/null) || fileMembers='{"members": {}}'
    if ! carpoolValidateMembers "${CARPOOL_MEMBERS_FILE}" "${installed}" "$(carpoolForeignAccounts "${fileMembers}" "${map}")" "$(carpoolRetiredNames "$1")" "$(carpoolMemberUuids "$1")" >/dev/null; then
        t CARPOOL_PAGE_FILE_INVALID
        echo
        return 0
    fi
    normalized=$(carpoolNormalizeMembers "${CARPOOL_MEMBERS_FILE}")
    diff=$(carpoolDiffMembers "$1" "${normalized}" "$(carpoolAllAccounts "${map}")")
    carpoolDiffIsEmpty "${diff}" && return 0
    t CARPOOL_PAGE_PENDING "$(carpoolDiffText "$(jq -c '.unmanaged = []' <<<"${diff}")" | paste -sd ';' - | sed 's/;/ · /g')"
    echo
}

# carpoolRenderPages → 页面开着就重生成车主页与成员页（期望集合之外的文件删掉），并确保 nginx location 在；关着就清空目录
carpoolRenderPages() {
    local state token today now meta others pending name key html keep=() file base
    state=$(carpoolReadState) || return 0
    if [[ "$(jq -r '.enabled and .pageEnabled' <<<"${state}")" != "true" ]]; then
        carpoolRemovePages
        return 0
    fi
    token=$(jq -r '.pageToken' <<<"${state}")
    [[ "${token}" =~ ^[0-9a-f]{32,64}$ ]] || return 1
    mkdir -p "${CARPOOL_PAGE_DIR}" && chmod 755 "${CARPOOL_PAGE_DIR}"
    today=$(date +%F)
    now=$(date '+%F %H:%M')
    meta=$(jq -c '{resetDay, notify}' <<<"${state}")
    others=$(carpoolForeignAccounts "${state}" "$(carpoolCurrentClientsMap)" | jq -c 'keys')
    pending=$(carpoolPendingText "${state}")
    html=$(carpoolRenderOwnerPage "${state}" "${meta}" "${today}" "${now}" "${others}" "${pending}") || return 1
    if ! carpoolWritePage "${CARPOOL_PAGE_DIR}/${token}" "${html}"; then
        echoContent red " ---> $(t CARPOOL_PAGE_WRITE_FAILED "${CARPOOL_PAGE_DIR}/${token}")"
        return 1
    fi
    keep+=("${token}")
    for name in $(jq -r '.members | keys_unsorted[]' <<<"${state}"); do
        key=$(carpoolMemberPageKey "${token}" "${name}") || continue
        html=$(carpoolRenderMemberPage "${state}" "${meta}" "${name}" "${today}" "${now}") || continue
        carpoolWritePage "${CARPOOL_PAGE_DIR}/${key}" "${html}" && keep+=("${key}")
    done
    while IFS= read -r file; do
        base=${file##*/}
        [[ " ${keep[*]} " == *" ${base} "* ]] || find "${CARPOOL_PAGE_DIR}" -maxdepth 1 -type f -name "${base}" -delete
    done < <(find "${CARPOOL_PAGE_DIR}" -maxdepth 1 -type f)
    carpoolEnsureNginxLocation on
}

# carpoolPageUrlBase → 页面链接前缀，与订阅同一域名 / 端口 / 协议；订阅没装返回 1
carpoolPageUrlBase() {
    local domain
    readNginxSubscribe
    [[ -n "${subscribePort}" ]] || return 1
    if [[ "${subscribeType}" == "http" ]]; then
        domain="$(uriHost "$(getPublicIP)"):${subscribePort}"
    else
        domain=$(subscribeAuthority "${currentHost:-${subscribeDomain}}")
    fi
    printf '%s://%s/s/carpool/\n' "${subscribeType}" "${domain}"
}

# carpoolShowPageLinks → 打印车主页与各成员页链接
carpoolShowPageLinks() {
    local state base name key token
    state=$(carpoolReadState) || return 1
    if [[ "$(jq -r '.pageEnabled' <<<"${state}")" != "true" ]]; then
        echoContent yellow " ---> $(t CARPOOL_PAGE_STATUS_OFF)"
        return 0
    fi
    if ! base=$(carpoolPageUrlBase); then
        echoContent red " ---> $(t CARPOOL_PAGE_NEEDS_SUBSCRIBE)"
        return 1
    fi
    token=$(jq -r '.pageToken' <<<"${state}")
    echoContent green " ---> $(t CARPOOL_PAGE_OWNER_LINK): ${base}${token}"
    for name in $(jq -r '.members | keys_unsorted[]' <<<"${state}"); do
        key=$(carpoolMemberPageKey "${token}" "${name}") || continue
        echoContent yellow " ---> $(t CARPOOL_PAGE_MEMBER_LINK) ${name}: ${base}${key}"
    done
}

# carpoolPageSetToken TOKEN|"" → 持锁改 state 的 pageEnabled / pageToken（空串即关闭）
carpoolPageSetToken() {
    local state
    carpoolLock || return 1
    state=$(jq -c --arg tk "$1" '.pageToken = $tk | .pageEnabled = ($tk != "")' <<<"$(carpoolReadState)")
    if ! carpoolWriteState "${state}"; then
        carpoolUnlock
        echoContent red " ---> $(t CARPOOL_TICK_STATE_WRITE_FAILED)"
        return 1
    fi
    carpoolUnlock
}

# carpoolPageEnable → 开启页面：要订阅已装；HTTP 订阅提示一次；生成 32 位十六进制令牌，渲染并发布
carpoolPageEnable() {
    local token
    if ! carpoolEnabled; then
        echoContent yellow " ---> $(t CARPOOL_NOT_ENABLED)"
        return 1
    fi
    readNginxSubscribe
    if [[ -z "${subscribePort}" ]]; then
        echoContent red " ---> $(t CARPOOL_PAGE_NEEDS_SUBSCRIBE)"
        return 1
    fi
    [[ "${subscribeType}" == "http" ]] && echoContent yellow " ---> $(t CARPOOL_PAGE_HTTP_WARNING)"
    token=$(openssl rand -hex 16 2>/dev/null)
    [[ "${token}" =~ ^[0-9a-f]{32}$ ]] || return 1
    carpoolPageSetToken "${token}" || return 1
    carpoolRenderPages || return 1
    echoContent green " ---> $(t CARPOOL_PAGE_STATUS_ON)"
    carpoolShowPageLinks
}

# carpoolPageDisable → 关闭页面：删文件、撤 location、清 state 里的令牌
carpoolPageDisable() {
    carpoolPageSetToken "" || return 1
    carpoolRemovePages
    carpoolEnsureNginxLocation off
    echoContent green " ---> $(t CARPOOL_PAGE_DISABLED)"
}

# carpoolTelegramMask → 配置状态一行（只露 token 的数字段，不露密钥）
carpoolTelegramMask() {
    local conf
    if conf=$(carpoolReadTelegramConf "${CARPOOL_TELEGRAM_FILE}"); then
        printf '%s (%s:*** → %s)\n' "$(t CARPOOL_TG_STATUS_ON)" "$(sed -n 1p <<<"${conf}" | cut -d: -f1)" "$(sed -n 2p <<<"${conf}")"
    else
        t CARPOOL_TG_STATUS_OFF
        echo
    fi
}

# carpoolTelegramConfigure → 读 token（不回显）与 chat id，格式校验后写 telegram.conf（0600），再发一条测试消息
carpoolTelegramConfigure() {
    local token chat
    read -r -s -p "$(t CARPOOL_TG_TOKEN_PROMPT)" token
    echo
    if ! [[ "${token}" =~ ^[0-9]{6,12}:[A-Za-z0-9_-]{30,}$ ]]; then
        echoContent red " ---> $(t CARPOOL_TG_BAD_TOKEN)"
        return 1
    fi
    read -r -p "$(t CARPOOL_TG_CHAT_PROMPT)" chat
    if ! [[ "${chat}" =~ ^-?[0-9]{1,20}$ ]]; then
        echoContent red " ---> $(t CARPOOL_TG_BAD_CHAT)"
        return 1
    fi
    mkdir -p "${CARPOOL_DIR}" && chmod 700 "${CARPOOL_DIR}"
    (umask 077 && printf 'TG_BOT_TOKEN=%s\nTG_CHAT_ID=%s\n' "${token}" "${chat}" >"${CARPOOL_TELEGRAM_FILE}") || return 1
    chmod 600 "${CARPOOL_TELEGRAM_FILE}"
    echoContent green " ---> $(t CARPOOL_TG_SAVED "${CARPOOL_TELEGRAM_FILE}")"
    carpoolTelegramTest
}

# carpoolTelegramTest → 发一条测试消息
carpoolTelegramTest() {
    local label
    if ! carpoolReadTelegramConf "${CARPOOL_TELEGRAM_FILE}" >/dev/null; then
        echoContent yellow " ---> $(t CARPOOL_TG_STATUS_OFF)"
        return 1
    fi
    label=$(carpoolReadState 2>/dev/null | jq -r '.notify.label // empty' 2>/dev/null)
    if carpoolTelegramSend "[${label:-$(t CARPOOL_DEFAULT_LABEL)}]"$'\n'"$(t CARPOOL_TG_TEST_TEXT)"; then
        echoContent green " ---> $(t CARPOOL_TG_SENT)"
    fi
}

# carpoolTelegramDisable → 删掉 telegram.conf
carpoolTelegramDisable() {
    rm -f "${CARPOOL_TELEGRAM_FILE}"
    echoContent green " ---> $(t CARPOOL_TG_DISABLED "${CARPOOL_TELEGRAM_FILE}")"
}

# carpoolPageMenu → 用户管理 → 拼车 → 页面与通知。做完一项回到这里，0 或回车回拼车；输入读完就带着上一项的返回码退出
carpoolPageMenu() {
    local choice pageOn rc=0
    while true; do
        pageOn=
        [[ "$(carpoolReadState 2>/dev/null | jq -r '.pageEnabled' 2>/dev/null)" == "true" ]] && pageOn=1
        echoContent skyBlue "\n$(t CARPOOL_PAGE_TITLE)"
        echoContent yellow " ---> $(if [[ -n "${pageOn}" ]]; then t CARPOOL_PAGE_STATUS_ON; else t CARPOOL_PAGE_STATUS_OFF; fi) · $(carpoolTelegramMask)"
        echoContent skyBlue "=============================================================="
        if [[ -n "${pageOn}" ]]; then
            echoContent yellow "1.$(t CARPOOL_PAGE_OFF)"
        else
            echoContent yellow "1.$(t CARPOOL_PAGE_ON)"
        fi
        echoContent yellow "2.$(t CARPOOL_PAGE_LINKS)"
        echoContent yellow "3.$(t CARPOOL_PAGE_REGEN)"
        echoContent yellow "4.$(t CARPOOL_TG_CONFIGURE)"
        echoContent yellow "5.$(t CARPOOL_TG_TEST)"
        echoContent yellow "6.$(t CARPOOL_TG_DISABLE)"
        echoContent yellow "0.$(t BACK)"
        echoContent skyBlue "=============================================================="
        read -r -p "$(t CARPOOL_MENU_PROMPT)" choice || [[ -n "${choice}" ]] || return "${rc}"
        case "${choice}" in
            0 | "") return 0 ;;
            1) if [[ -n "${pageOn}" ]]; then carpoolPageDisable; else carpoolPageEnable; fi ;;
            2) carpoolShowPageLinks ;;
            3)
                if [[ -z "${pageOn}" ]]; then
                    echoContent yellow " ---> $(t CARPOOL_PAGE_STATUS_OFF)"
                elif carpoolPageEnable; then
                    echoContent yellow " ---> $(t CARPOOL_PAGE_TOKEN_REGENERATED)"
                fi
                ;;
            4) carpoolTelegramConfigure ;;
            5) carpoolTelegramTest ;;
            6) carpoolTelegramDisable ;;
            *) echoContent red " ---> $(t CARPOOL_MENU_BAD_CHOICE)" ;;
        esac
        rc=$?
    done
}

# carpoolMembersClean → 0=members.json 过得了校验、也没有没应用的改动。成员管理只在这时动文件：
# 否则车主手改了一半的东西会跟着菜单这一项一起应用
carpoolMembersClean() {
    local state pending
    state=$(carpoolReadState) || return 1
    carpoolFixRequiredProtocols "${state}"
    pending=$(carpoolPendingText "${state}")
    [[ -z "${pending}" ]] && return 0
    echoContent yellow " ---> ${pending}"
    echoContent yellow " ---> $(t CARPOOL_MEMBER_PENDING_HINT)"
    return 1
}

# carpoolMembersEditApply FILTER [JQ_ARGS...] → 用 jq 改 members.json 再走 carpoolApply，0 = 已应用。没入账的（校验不过、车主取消）
# 把文件逐字改回；已入账而入站没对上的留着，由下一个 tick 重试
carpoolMembersEditApply() {
    local filter=$1 backup="${CARPOOL_DIR}/.members.menu.bak" new rc=0
    shift
    cp -f "${CARPOOL_MEMBERS_FILE}" "${backup}" || return 1
    if ! new=$(jq "$@" "${filter}" "${CARPOOL_MEMBERS_FILE}") || ! jsonWriteFile "${CARPOOL_MEMBERS_FILE}" "${new}" false; then
        rm -f "${backup}"
        return 1
    fi
    carpoolApply || rc=$?
    if [[ -n "$(carpoolPendingText "$(carpoolReadState)")" ]]; then
        cp -f "${backup}" "${CARPOOL_MEMBERS_FILE}" || return 1
        echoContent yellow " ---> $(t CARPOOL_MEMBER_REVERTED)"
        rc=1
    fi
    rm -f "${backup}" || return 1
    return "${rc}"
}

# carpoolAsk quota|expire|protocols|resetday PROMPT [CURRENT_EXPIRE] → 读一项成员设置，输错就重问，结果放在 carpoolAnswer：
# quota 是整数 GiB，expire 是日期，protocols 是 JSON（"all" 或编号数组），resetday 是 0–31（0 跟全局）。直接回车返回 2（取消还是取默认由调用方定），读不到输入返回 1
carpoolAsk() {
    local input
    while true; do
        read -r -p "$2" input || return 1
        [[ -z "${input}" ]] && return 2
        case "$1" in
            quota)
                if [[ "${input}" =~ ^[0-9]{1,9}$ ]]; then
                    carpoolAnswer=$((10#${input}))
                    return 0
                fi
                echoContent red " ---> $(t CARPOOL_MEMBER_QUOTA_BAD)"
                ;;
            expire)
                if carpoolAnswer=$(carpoolExpireFromInput "${input}" "${3:-}" "$(date +%F)") && [[ -n "${carpoolAnswer}" ]]; then
                    return 0
                fi
                echoContent red " ---> $(t CARPOOL_MEMBER_EXPIRE_BAD)"
                ;;
            protocols)
                if [[ "${input,,}" == "all" ]]; then
                    carpoolAnswer='"all"'
                    return 0
                fi
                if [[ "${input}" =~ ^[0-9]{1,2}([[:space:],]+[0-9]{1,2})*$ ]]; then
                    carpoolAnswer=$(jq -cn --arg s "${input}" '[$s | splits("[\\s,]+") | select(. != "") | tonumber] | unique')
                    return 0
                fi
                echoContent red " ---> $(t CARPOOL_MEMBER_PROTOCOLS_BAD)"
                ;;
            resetday)
                if [[ "${input}" =~ ^[0-9]{1,2}$ ]] && ((10#${input} <= 31)); then
                    carpoolAnswer=$((10#${input}))
                    return 0
                fi
                echoContent red " ---> $(t CARPOOL_MEMBER_RESET_DAY_BAD)"
                ;;
        esac
    done
}

# carpoolShowProtocolChoices → 列出成员可选的协议（本机装了、拼车能计量的）
carpoolShowProtocolChoices() {
    local id
    echoContent yellow "$(t CARPOOL_MEMBER_PROTOCOLS_LIST)"
    for id in $(carpoolInstalledProtocolsJson "$(scanInstalledProtocols "${XRAY_CONF_DIR}")" | jq -r '.[]'); do
        echoContent yellow "  ${id}: $(getProtocolDisplayName "${id}")"
    done
}

# carpoolShowMemberLinks NAME [full] → 打印这个账号的通用订阅地址，full 时再加二维码与另外三种格式的地址；拼车页面开着、
# 他又是成员时再打印成员页。只打印不重建（加人、改人、删人时已经重建过）；没装订阅就指到「订阅设置」
carpoolShowMemberLinks() {
    local base md5 state key sub
    if ! base=$(carpoolPageUrlBase) || ! md5=$(carpoolSubscribeMd5 "$1"); then
        echoContent yellow " ---> $(t CARPOOL_MEMBER_NO_SUB "$1")"
        return 0
    fi
    sub=${base%carpool/}
    echoContent green " ---> $(t CARPOOL_MEMBER_SUB_LINK "$1" "${sub}${md5}")"
    if [[ "${2:-}" == "full" ]]; then
        shareQrCode "" "${sub}${md5}"
        echoContent yellow " ---> $(t SUBSCRIBE_UNIVERSAL_HINT)"
        printf '      %s\n' "${sub}default/${md5}" "${sub}clashMetaProfiles/${md5}" "${sub}sing-box/${md5}"
    fi
    state=$(carpoolReadState) || return 0
    if [[ "$(jq -r --arg n "$1" '.pageEnabled == true and (.members | has($n))' <<<"${state}")" == "true" ]] \
        && key=$(carpoolMemberPageKey "$(jq -r '.pageToken' <<<"${state}")" "$1"); then
        echoContent green " ---> $(t CARPOOL_MEMBER_PAGE_LINK "$1" "${base}${key}")"
    fi
}

# carpoolMemberAdd → 加成员：名字、每周期额度、重置日（回车取今天的日子，0 跟全局）、到期、协议；UUID 留给应用时生成，应用成功后打印他的订阅与成员页地址
carpoolMemberAdd() {
    local name quota resetDay expire protocols rc today shared
    carpoolMembersClean || return 1
    while true; do
        read -r -p "$(t CARPOOL_MEMBER_NAME_PROMPT)" name || return 1
        if [[ -z "${name}" ]]; then
            echoContent yellow " ---> $(t CARPOOL_CANCELLED)"
            return 0
        fi
        if ! isValidAccountName "${name}"; then
            echoContent red " ---> $(t CARPOOL_MEMBER_NAME_BAD)"
        elif jq -e --arg n "${name}" '.members | has($n)' "${CARPOOL_MEMBERS_FILE}" >/dev/null 2>&1; then
            echoContent red " ---> $(t CARPOOL_MEMBER_NAME_EXISTS "${name}")"
        else
            break
        fi
    done
    carpoolAsk quota "$(t CARPOOL_MEMBER_QUOTA_PROMPT)"
    rc=$?
    case ${rc} in 0) quota=${carpoolAnswer} ;; 2) quota=0 ;; *) return 1 ;; esac
    today=$((10#$(date +%d)))
    shared=$(jq -r '.resetDay // 1' "${CARPOOL_MEMBERS_FILE}")
    carpoolAsk resetday "$(t CARPOOL_MEMBER_RESET_DAY_ADD_PROMPT "${shared}" "${today}")"
    rc=$?
    case ${rc} in 0) resetDay=${carpoolAnswer} ;; 2) resetDay=${today} ;; *) return 1 ;; esac
    carpoolAsk expire "$(t CARPOOL_MEMBER_EXPIRE_PROMPT)"
    rc=$?
    case ${rc} in 0) expire=${carpoolAnswer} ;; 2) expire= ;; *) return 1 ;; esac
    carpoolShowProtocolChoices
    carpoolAsk protocols "$(t CARPOOL_MEMBER_PROTOCOLS_ADD_PROMPT)"
    rc=$?
    case ${rc} in 0) protocols=${carpoolAnswer} ;; 2) protocols='"all"' ;; *) return 1 ;; esac
    carpoolMembersEditApply '.members[$n] = ({quotaGiB: $q, expire: $e, protocols: $p} + (if $r > 0 then {resetDay: $r} else {} end))' \
        --arg n "${name}" --argjson q "${quota}" --arg e "${expire}" --argjson p "${protocols}" --argjson r "${resetDay}" || return 1
    carpoolShowMemberLinks "${name}"
}

# carpoolMemberEdit renew|quota|resetday|protocols|uuid|remove NAME → 给这个成员改一项，删人与换 UUID 的逐项确认在 carpoolApply 里
carpoolMemberEdit() {
    local name=$2 current rc u
    carpoolMembersClean || return 1
    if ! jq -e --arg n "${name}" '.members | has($n)' "${CARPOOL_MEMBERS_FILE}" >/dev/null 2>&1; then
        echoContent red " ---> $(t CARPOOL_RESET_NOT_MEMBER "${name}")"
        return 1
    fi
    case "$1" in
        renew)
            current=$(jq -r --arg n "${name}" '.members[$n].expire // ""' "${CARPOOL_MEMBERS_FILE}")
            carpoolAsk expire "$(t CARPOOL_MEMBER_RENEW_PROMPT "${current:-$(t CARPOOL_UNLIMITED)}")" "${current}"
            rc=$?
            ;;
        quota)
            current=$(jq -r --arg n "${name}" '.members[$n].quotaGiB // 0' "${CARPOOL_MEMBERS_FILE}")
            carpoolAsk quota "$(t CARPOOL_MEMBER_QUOTA_EDIT_PROMPT "${current}")"
            rc=$?
            ;;
        resetday)
            current=$(jq -r --arg n "${name}" '.members[$n].resetDay // 0' "${CARPOOL_MEMBERS_FILE}")
            carpoolAsk resetday "$(t CARPOOL_MEMBER_RESET_DAY_EDIT_PROMPT \
                "$(carpoolResetDayText "${current}" "$(jq -r '.resetDay // 1' "${CARPOOL_MEMBERS_FILE}")")")"
            rc=$?
            ;;
        protocols)
            carpoolShowProtocolChoices
            carpoolAsk protocols "$(t CARPOOL_MEMBER_PROTOCOLS_EDIT_PROMPT)"
            rc=$?
            ;;
        *) rc=0 ;;
    esac
    if ((rc == 2)); then
        echoContent yellow " ---> $(t CARPOOL_CANCELLED)"
        return 0
    fi
    ((rc == 0)) || return 1
    case "$1" in
        renew) carpoolMembersEditApply '.members[$n].expire = $e' --arg n "${name}" --arg e "${carpoolAnswer}" ;;
        quota) carpoolMembersEditApply '.members[$n].quotaGiB = $q' --arg n "${name}" --argjson q "${carpoolAnswer}" ;;
        resetday) carpoolMembersEditApply 'if $r > 0 then .members[$n].resetDay = $r else .members[$n] |= del(.resetDay) end' \
            --arg n "${name}" --argjson r "${carpoolAnswer}" ;;
        protocols) carpoolMembersEditApply '.members[$n].protocols = $p' --arg n "${name}" --argjson p "${carpoolAnswer}" ;;
        remove) carpoolMembersEditApply 'del(.members[$n])' --arg n "${name}" ;;
        uuid)
            u=$(${XRAY_BIN} uuid 2>/dev/null)
            if ! isValidUuid "${u}"; then
                echoContent red " ---> $(t CARPOOL_UUID_GEN_FAILED)"
                return 1
            fi
            carpoolMembersEditApply '.members[$n].uuid = $u' --arg n "${name}" --arg u "${u}" || return 1
            # 新凭据已在 state 里，文件里不留（与开启时播种的文件一样）；文件里没有 uuid 时应用沿用 state 的
            jsonWriteFile "${CARPOOL_MEMBERS_FILE}" "$(jq --arg n "${name}" 'del(.members[$n].uuid)' "${CARPOOL_MEMBERS_FILE}")" false
            echoContent green " ---> $(t CARPOOL_MEMBER_UUID_DONE "${name}")"
            ;;
    esac
}

# carpoolMenu → 用户管理 → 拼车：全局的开关、应用配置文件、全员清零、页面与通知；按人的操作在用户列表里。
# 做完一项回到这里，0 或回车回用户管理；输入读完（管道喂的）就带着上一项的返回码退出
carpoolMenu() {
    local choice on rc=0
    while true; do
        on=
        carpoolEnabled && on=1
        echoContent skyBlue "\n$(t CARPOOL_MENU_TITLE)"
        echoContent skyBlue "=============================================================="
        if [[ -n "${on}" ]]; then
            echoContent yellow "1.$(t CARPOOL_MENU_DISABLE)"
            echoContent yellow "2.$(t CARPOOL_MENU_APPLY)"
            echoContent yellow "3.$(t CARPOOL_RESET_ALL)"
            echoContent yellow "4.$(t CARPOOL_MENU_PAGE)"
        else
            echoContent yellow "1.$(t CARPOOL_MENU_ENABLE)"
        fi
        echoContent yellow "0.$(t BACK)"
        echoContent skyBlue "=============================================================="
        read -r -p "$(t CARPOOL_MENU_PROMPT)" choice || [[ -n "${choice}" ]] || return "${rc}"
        # 关着时只认 1：其余几项都要拼车开着才有意义，编号不变是因为文档与脚本按编号引用
        if [[ -z "${on}" && "${choice}" =~ ^[234]$ ]]; then
            echoContent red " ---> $(t CARPOOL_MENU_BAD_CHOICE)"
            rc=1
            continue
        fi
        case "${choice}" in
            0 | "") return 0 ;;
            1) if [[ -n "${on}" ]]; then carpoolDisable; else carpoolEnable; fi ;;
            2) carpoolApply ;;
            3) carpoolResetUsage ;;
            4) carpoolPageMenu ;;
            *) echoContent red " ---> $(t CARPOOL_MENU_BAD_CHOICE)" ;;
        esac
        rc=$?
    done
}

# ======================= 脚本版本管理 =======================

# backupConfigSnapshot DEST_DIR → 把 CONFIG_SNAPSHOT_ITEMS 与受管 nginx 文件里现有的抄进尚不存在的 DEST_DIR。
# 0 = 现有的每一样都抄成了；一样都没有、或有一样没抄成，删掉 DEST_DIR 并返回 1：残缺的快照恢复出来是新旧混搭。
# nginx/ 总是建：恢复时靠它认出这份快照带着 nginx 那一套，里面没有的文件就是当时没有
backupConfigSnapshot() {
    local destDir="$1" installDir="${PROXY_AGENT_DIR}" item target ok=1 copied=
    [[ -n "${destDir}" && ! -e "${destDir}" && -n "${CONFIG_SNAPSHOT_ITEMS:-}" ]] || return 1
    for item in ${CONFIG_SNAPSHOT_ITEMS}; do
        [[ -e "${installDir}/${item}" ]] || continue
        target="${destDir}/${item}"
        if ! mkdir -p "${target%/*}" || ! cp -rf "${installDir}/${item}" "${target}"; then
            ok=
            break
        fi
        copied=1
    done
    if [[ -n "${ok}" && -n "${nginxConfigPath:-}" ]]; then
        mkdir -p "${destDir}/nginx" || ok=
        for item in ${NGINX_SCRIPT_CONFS}; do
            [[ -n "${ok}" && -f "${nginxConfigPath}${item}" ]] || continue
            if cp -f "${nginxConfigPath}${item}" "${destDir}/nginx/"; then
                copied=1
            else
                ok=
            fi
        done
    fi
    if [[ -z "${ok}" || -z "${copied}" ]]; then
        rm -rf "${destDir}"
        return 1
    fi
}

# restoreConfigSnapshot SRC_DIR → 快照里有的配置项只换有差异的。快照带 nginx/ 时，NGINX_SCRIPT_CONFS 里当时没有的从现场拿掉。
# 改动项先抄齐再换上；原先能过的 nginx 检查或重读失败就整套换回。内核的停启、sing-box 的合并归调用方。
restoreConfigSnapshot() {
    local sourceDir="$1" installDir="${PROXY_AGENT_DIR}" item i ok=1 haveSource= nginxWasOk= nginxOut=
    local -a srcs=() dsts=() moved=() placed=()
    [[ -n "${sourceDir}" && -d "${sourceDir}" ]] || return 1
    for item in ${CONFIG_SNAPSHOT_ITEMS:?}; do
        [[ -e "${sourceDir}/${item}" ]] || continue
        srcs+=("${sourceDir}/${item}")
        dsts+=("${installDir}/${item}")
    done
    if [[ -d "${sourceDir}/nginx" && -n "${nginxConfigPath:-}" ]]; then
        for item in ${NGINX_SCRIPT_CONFS}; do
            srcs+=("${sourceDir}/nginx/${item}")
            dsts+=("${nginxConfigPath}${item}")
        done
    fi
    # 上一次被打断留下的 .restore.new / .restore.old 先清掉：留着的话 mv 会挪进旧的 .restore.old 目录里，换回时拿到的就不是原件
    for i in "${!dsts[@]}"; do
        rm -rf "${dsts[i]}.restore.new" "${dsts[i]}.restore.old"
        [[ -n "${ok}" && -e "${srcs[i]}" ]] || continue
        haveSource=1
        # 相同的项保留原 inode。逐层比对链接、权限和内容，四个运行时文件只在各自的配置根目录跳过。
        if (
            shopt -s dotglob nullglob
            snapshotEntryMatches() {
                local src="$1" dst="$2" child name from to
                case "${src}" in
                    "${sourceDir}/sing-box/conf/box.log"|"${sourceDir}/sing-box/conf/cache.db"|\
                    "${sourceDir}/carpool/state.json"|"${sourceDir}/carpool/.lock") return 0 ;;
                esac
                from=$(LC_ALL=C ls -ld -- "${src}") && to=$(LC_ALL=C ls -ld -- "${dst}") || return 1
                if [[ -n "${installAbortHadSnapshot:-}" && "${sourceDir}" == "${INSTALL_GUARD_DIR}" ]]; then
                    from=${installAbortModes[${dst}]:-${from}}
                fi
                [[ "${from:0:10}" == "${to:0:10}" ]] || return 1
                if [[ -L "${src}" ]]; then
                    from=$(readlink "${src}") && to=$(readlink "${dst}") && [[ "${from}" == "${to}" ]]
                elif [[ -d "${src}" ]]; then
                    local -A names=()
                    for child in "${src}"/* "${dst}"/*; do names["${child##*/}"]=1; done
                    for name in "${!names[@]}"; do
                        snapshotEntryMatches "${src}/${name}" "${dst}/${name}" || return 1
                    done
                    return 0
                else
                    [[ -f "${src}" ]] && cmp -s "${src}" "${dst}"
                fi
            }
            snapshotEntryMatches "${srcs[i]}" "${dsts[i]}"
        ) >/dev/null 2>&1; then
            unset 'dsts[i]'
            continue
        fi
        if ! mkdir -p "${dsts[i]%/*}" || ! cp -rf "${srcs[i]}" "${dsts[i]}.restore.new"; then
            ok=
        fi
    done
    # 现场的 state.json 留着，现场没有就也不从快照拿：它是计量数据，换成快照里的就把用量倒回快照那天。
    # 放在最后抄，离换上最近
    if [[ -n "${ok}" && -d "${installDir}/carpool.restore.new" ]]; then
        rm -f "${installDir}/carpool.restore.new/state.json"
        if [[ -f "${installDir}/carpool/state.json" ]] && ! cp -pf "${installDir}/carpool/state.json" "${installDir}/carpool.restore.new/state.json"; then
            ok=
        fi
    fi
    if [[ -z "${ok}" || -z "${haveSource}" ]]; then
        for item in "${dsts[@]}"; do rm -rf "${item}.restore.new"; done
        return 1
    fi
    # 换之前 nginx -t 就不过的（放 pid 的目录不在、机主自己的站点配置有错），换完不过算不到这次恢复头上
    if command -v nginx >/dev/null 2>&1 && nginx -t >/dev/null 2>&1; then
        nginxWasOk=1
    fi
    for i in "${!dsts[@]}"; do
        if [[ -e "${dsts[i]}" ]]; then
            if ! mv "${dsts[i]}" "${dsts[i]}.restore.old"; then
                ok=
                break
            fi
            moved[i]=1
        fi
        if [[ -e "${dsts[i]}.restore.new" ]]; then
            if ! mv "${dsts[i]}.restore.new" "${dsts[i]}"; then
                ok=
                break
            fi
            placed[i]=1
        fi
    done
    # nginx 在跑就重读，不然它出示的还是换之前那张证书。换之前 -t 能过的，检查与重读有一步不成就算恢复失败
    if [[ -n "${ok}" ]] && command -v nginx >/dev/null 2>&1; then
        if ! nginxOut=$(nginx -t 2>&1 && { [[ -z $(nginxPids) ]] || nginx -s reload 2>&1; }) && [[ -n "${nginxWasOk}" ]]; then
            ok=
        fi
    fi
    if [[ -z "${ok}" ]]; then
        for i in "${!dsts[@]}"; do
            [[ -z "${placed[i]:-}" ]] || rm -rf "${dsts[i]}"
            [[ -z "${moved[i]:-}" ]] || mv "${dsts[i]}.restore.old" "${dsts[i]}"
            rm -rf "${dsts[i]}.restore.new"
        done
        if [[ -n "${nginxOut}" ]]; then
            echoContent red " ---> $(t SCRIPT_ROLLBACK_CONFIG_NGINX_FAILED)"
            grep -m 3 -E '\[(emerg|alert|error)\]' <<<"${nginxOut}"
        fi
        return 1
    fi
    for item in "${dsts[@]}"; do rm -rf "${item}.restore.old"; done
    return 0
}

# backupScript [REASON=manual] [KEEP] → 备份当前脚本与配置，打印备份目录；只留最近 5 份。
# KEEP 是这次轮转不能删的那份：回退时选中的可能正是最老的
backupScript() {
    local reason="${1:-manual}" keep="${2:-}"
    local installDir="${PROXY_AGENT_DIR}"
    local backupDir="${installDir}/backup"
    local maxBackups=5

    # 确保备份目录存在
    mkdir -p "${backupDir}"

    # 获取当前版本号
    local currentVersion=""
    if [[ -f "${installDir}/VERSION" ]]; then
        currentVersion=$(cat "${installDir}/VERSION" 2>/dev/null | tr -d '[:space:]')
    else
        currentVersion="unknown"
    fi

    # 生成备份文件名 (版本_日期时间)
    local timestamp
    timestamp=$(date +%Y%m%d_%H%M%S)
    local backupName="v${currentVersion}_${timestamp}"
    local backupPath="${backupDir}/${backupName}"

    mkdir -p "${backupPath}"

    # 备份核心文件
    if [[ -f "${installDir}/install.sh" ]]; then
        cp -f "${installDir}/install.sh" "${backupPath}/"
    fi
    if [[ -f "${installDir}/VERSION" ]]; then
        cp -f "${installDir}/VERSION" "${backupPath}/"
    fi
    if [[ -d "${installDir}/lib" ]]; then
        cp -rf "${installDir}/lib" "${backupPath}/"
    fi
    if [[ -d "${installDir}/shell/lang" ]]; then
        mkdir -p "${backupPath}/shell"
        cp -rf "${installDir}/shell/lang" "${backupPath}/shell/"
    fi

    # 配置快照。stderr 走 /dev/null
    # 失败不阻断脚本备份本身——首装、未配置等场景全源缺失是正常的
    local hasConfig="false"
    if backupConfigSnapshot "${backupPath}/config" 2>/dev/null; then
        hasConfig="true"
    fi

    # 记录备份信息
    cat > "${backupPath}/backup_info.json" << EOF
{
    "version": "${currentVersion}",
    "timestamp": "${timestamp}",
    "reason": "${reason}",
    "date": "$(date '+%Y-%m-%d %H:%M:%S')",
    "has_config": ${hasConfig}
}
EOF

    # 清理旧备份，保留最近 N 个
    local backupCount
    backupCount=$(ls -1d "${backupDir}"/v* 2>/dev/null | wc -l)
    if [[ ${backupCount} -gt ${maxBackups} ]]; then
        ls -1td "${backupDir}"/v* 2>/dev/null | tail -n +$((maxBackups + 1)) | grep -vxF "${keep}" | xargs rm -rf 2>/dev/null
    fi

    echo "${backupPath}"
}

# 列出可用的脚本版本（本地备份 + GitHub 历史版本）
listScriptVersions() {
    local installDir="${PROXY_AGENT_DIR}"
    local backupDir="${installDir}/backup"

    echoContent skyBlue "\n$(t SCRIPT_VERSION_ROLLBACK)"
    echoContent red "\n=============================================================="
    echoContent yellow "# $(t NOTE)"
    echoContent yellow "# 1. $(t SCRIPT_ROLLBACK_NOTE1)"
    echoContent yellow "# 2. $(t SCRIPT_ROLLBACK_NOTE2)"
    echoContent yellow "# 3. $(t SCRIPT_ROLLBACK_NOTE3)\n"

    # 显示当前版本
    local currentVersion=""
    if [[ -f "${installDir}/VERSION" ]]; then
        currentVersion=$(cat "${installDir}/VERSION" 2>/dev/null | tr -d '[:space:]')
    fi
    echoContent green "$(t SCRIPT_VERSION_CURRENT): v${currentVersion:-unknown}\n"

    # 列出本地备份
    echoContent skyBlue "------------------------$(t SCRIPT_ROLLBACK_LOCAL)-------------------------------"
    local index=1
    local backupList=()

    if [[ -d "${backupDir}" ]]; then
        while IFS= read -r backup; do
            if [[ -n "${backup}" && -d "${backup}" ]]; then
                local backupName
                backupName=$(basename "${backup}")
                local backupInfo=""
                if [[ -f "${backup}/backup_info.json" ]]; then
                    local backupDate
                    backupDate=$(jq -r '.date // "unknown"' "${backup}/backup_info.json" 2>/dev/null)
                    local backupReason
                    backupReason=$(jq -r '.reason // "unknown"' "${backup}/backup_info.json" 2>/dev/null)
                    backupInfo=" [${backupDate}] (${backupReason})"
                fi
                # 标记是否包含配置快照（旧版备份没有 config/，回退时不会触发配置恢复提示）
                local configMark=""
                if [[ -d "${backup}/config" ]]; then
                    configMark=" [+config]"
                fi
                echoContent yellow "${index}. ${backupName}${backupInfo}${configMark}"
                backupList+=("local:${backup}")
                ((index++))
            fi
        done < <(ls -1td "${backupDir}"/v* 2>/dev/null)
    fi

    if [[ ${#backupList[@]} -eq 0 ]]; then
        echoContent yellow "  ($(t SCRIPT_NO_BACKUPS))"
    fi

    # 列出 GitHub 历史版本
    echoContent skyBlue "------------------------$(t SCRIPT_ROLLBACK_GITHUB)----------------------------"
    local githubVersions
    githubVersions=$(curl -s "https://api.github.com/repos/Lynthar/Proxy-agent/releases?per_page=5" 2>/dev/null | jq -r '.[].tag_name' 2>/dev/null)

    if [[ -n "${githubVersions}" && "${githubVersions}" != "null" ]]; then
        while IFS= read -r version; do
            if [[ -n "${version}" ]]; then
                local mark=""
                if [[ "${version}" == "v${currentVersion}" ]]; then
                    mark=" [$(t CURRENT)]"
                fi
                echoContent yellow "${index}. ${version}${mark} (GitHub)"
                backupList+=("github:${version}")
                ((index++))
            fi
        done <<< "${githubVersions}"
    else
        echoContent yellow "  ($(t SCRIPT_GITHUB_UNAVAILABLE))"
    fi

    echoContent skyBlue "--------------------------------------------------------------"
    echoContent yellow "0. $(t BACK)"

    # 把可选版本交给调用方：写入全局数组，而不是 echo 到 stdout。
    # 旧实现 echo 数据后被命令替换连同上面的彩色菜单一起捕获，read 只读到第一行
    # （ANSI 转义码）——回退菜单因此永远拿不到真正的版本数组。
    scriptVersionList=("${backupList[@]}")
}

# restorePriorConfig SNAPSHOT XRAY_PID SINGBOX_PID NGINX_PIDS CLEANUP [ARG...] → 把配置放回 SNAPSHOT（起步时没有快照才传空）、调 CLEANUP SNAPSHOT [ARG...]、
# 让服务回到起步时的样子。进程号没变的内核不停不起：它跑的还是起步时读进去的配置，盘上的片段已经合并不出来的话停了就起不回来。
# 快照不在、停不掉这次起的进程返回 1，文件不动；还文件失败返回 2，不清理也不起服务；清理失败仍把原服务拉回，返回 1
restorePriorConfig() {
    local saved=$1 xrayPid=$2 singBoxPid=$3 nginxWasUp=$4 cleanup=$5 pid status=0
    shift 5
    [[ -z "${saved}" || -d "${saved}" ]] || return 1
    pid=$(xrayDaemonPid)
    if [[ -n "${pid}" && "${pid}" != "${xrayPid}" ]]; then (handleXray stop) || return 1; fi
    pid=$(singBoxDaemonPid)
    if [[ -n "${pid}" && "${pid}" != "${singBoxPid}" ]]; then (handleSingBox stop) || return 1; fi
    if [[ -z "${nginxWasUp}" && -n $(nginxPids) ]]; then
        if ! (handleNginx stop) || [[ -n $(nginxPids) ]]; then
            echoContent red " ---> $(t CONFIG_RESTORE_NGINX_STOP_FAILED)"
            return 1
        fi
    fi
    if [[ -n "${saved}" ]]; then restoreConfigSnapshot "${saved}" || return 2; fi
    "${cleanup}" "${saved}" "$@" || status=1
    if [[ -n "${xrayPid}" ]] && ! xrayDaemonRunning; then (handleXray start) || status=1; fi
    if [[ -n "${singBoxPid}" ]] && ! singBoxDaemonRunning; then (handleSingBox start) || status=1; fi
    if [[ -n "${nginxWasUp}" && -z $(nginxPids) ]]; then (handleNginx start force) || status=1; fi
    return "${status}"
}

# removeRollbackAdditions SAVED SELECTED → 回滚撤销时的清理：删掉回滚前没有、所选快照带进来的配置项
removeRollbackAdditions() {
    local saved=$1 selected=$2 item status=0
    for item in ${CONFIG_SNAPSHOT_ITEMS:?}; do
        if [[ ! -e "${saved}/${item}" && -e "${selected}/${item}" ]]; then
            rm -rf -- "${PROXY_AGENT_DIR:?}/${item}" || status=1
        fi
    done
    return "${status}"
}

# undoScriptConfig SAVED XRAY_PID SINGBOX_PID NGINX_PIDS SELECTED → 配置回滚的退出守卫：放回回滚前的那份 SAVED，并说明回滚没成
undoScriptConfig() {
    if restorePriorConfig "$1" "$2" "$3" "$4" removeRollbackAdditions "$5"; then
        echoContent red " ---> $(t SCRIPT_ROLLBACK_CONFIG_FAILED)"
    else
        echoContent red " ---> $(t SCRIPT_ROLLBACK_CONFIG_UNDO_FAILED "$1")"
    fi
}

# 回退脚本版本
rollbackScript() {
    local installDir="${PROXY_AGENT_DIR}"
    local backupDir="${installDir}/backup"

    # 获取版本列表：listScriptVersions 直接把彩色菜单打印到终端，并通过全局数组
    # scriptVersionList 回传可选项（不能用命令替换，否则会把菜单文本一起吞进来）。
    scriptVersionList=()
    listScriptVersions
    local versionList=("${scriptVersionList[@]}")

    if [[ ${#versionList[@]} -eq 0 ]]; then
        echoContent red "\n ---> $(t SCRIPT_ROLLBACK_NO_VERSIONS)"
        return 1
    fi

    read -r -p "$(t SCRIPT_ROLLBACK_SELECT): " selectVersion
    if [[ "${selectVersion}" == "0" || -z "${selectVersion}" ]]; then
        return 0
    fi

    # 验证选择
    local selectedIndex=$((selectVersion - 1))
    if [[ ${selectedIndex} -lt 0 || ${selectedIndex} -ge ${#versionList[@]} ]]; then
        echoContent red " ---> 选择无效"
        return 1
    fi

    local selected="${versionList[${selectedIndex}]}"
    local sourceType="${selected%%:*}"
    local sourcePath="${selected#*:}"

    echoContent yellow "\n选择: ${sourcePath}"
    # 残缺的本地快照不回：换进去的只有它有的那几样，安装根成了新旧混搭
    if [[ "${sourceType}" == "local" ]] && [[ ! -f "${sourcePath}/install.sh" || ! -d "${sourcePath}/lib" ]]; then
        echoContent red " ---> $(t SCRIPT_ROLLBACK_INCOMPLETE "${sourcePath}")"
        return 1
    fi

    # 确认回退
    read -r -p "$(t SCRIPT_ROLLBACK_CONFIRM) [y/n]: " confirmRollback
    if ! isYesInput "${confirmRollback}"; then
        echoContent green " ---> $(t CANCEL)"
        return 0
    fi

    # GitHub 的版本先整套下到暂存目录校验，过了才备份、才动安装根；本地备份本身就是一份现成的
    local stageDir="" srcDir="${sourcePath}"
    if [[ "${sourceType}" == "github" ]]; then
        echoContent yellow " ---> 从 GitHub 下载版本 ${sourcePath}..."
        if ! stageDir=$(releaseTreeStage "${sourcePath}" script); then
            echoContent red " ---> $(t ROLLBACK_STAGING_FAIL)"
            return 1
        fi
        srcDir="${stageDir}"
    fi

    # 备份当前版本
    echoContent yellow " ---> $(t SCRIPT_BACKUP_BEFORE_UPDATE)"
    local backupPath
    backupPath=$(backupScript "rollback" "${sourcePath}")
    echoContent green " ---> $(t SCRIPT_BACKUP_COMPLETE): ${backupPath}"

    if ! scriptTreeCommit "${srcDir}"; then
        [[ -z "${stageDir}" ]] || rm -rf "${stageDir}"
        echoContent red " ---> $(t INSTALL_STAGE_FAIL "${sourcePath}")"
        return 1
    fi
    [[ -z "${stageDir}" ]] || rm -rf "${stageDir}"
    # 回退到的版本未必认订阅的版本标记（重建订阅不写它）：留着的话，再升回本版时会当成订阅已是本版建的而不重建
    rm -f "${SUBSCRIBE_BUILT_VERSION_FILE}"
    echoContent green "\n ---> $(t SCRIPT_ROLLBACK_SUCCESS)!"

    local snapshot="${sourcePath}/config" restoreConfig=
    if [[ "${sourceType}" == local && -d "${snapshot}" ]]; then
        echoContent yellow "\n$(t SCRIPT_ROLLBACK_CONFIG_PROMPT)"
        read -r -p "[y/n]: " restoreConfig
    fi
    if isYesInput "${restoreConfig}"; then
        local xconf="${snapshot}/xray/conf" fragments="${snapshot}/sing-box/conf/config" snapshotCore= needsSingBox=
        if compgen -G "${fragments}/*.json" >/dev/null && \
            ! jq -se 'all(.[]; (.inbounds | length) == 0)' "${fragments}"/*.json >/dev/null 2>&1; then
            needsSingBox=1
            snapshotCore=2
        fi
        if [[ -f "${xconf}/02_VLESS_TCP_inbounds.json" || -f "${xconf}/04_trojan_TCP_inbounds.json" || -f "${xconf}/07_VLESS_vision_reality_inbounds.json" ]]; then
            snapshotCore=1
        fi
        readInstallType
        local missing=
        if [[ "${snapshotCore}" == 1 && ! -f "${XRAY_BIN}" ]]; then missing=Xray; fi
        if [[ -n "${needsSingBox}" && ! -f "${SINGBOX_BIN}" ]]; then missing=sing-box; fi
        if [[ -n "${missing}" ]]; then
            echoContent red " ---> $(t SCRIPT_ROLLBACK_CORE_MISSING "${missing}")"
            return 1
        elif [[ "${snapshotCore}" != "${coreKind}" ]]; then
            echoContent red " ---> $(t SCRIPT_ROLLBACK_CORE_MISMATCH)"
            return 1
        fi

        local before="${backupPath}/config"
        if [[ ! -d "${before}" ]] || ! jq -e '.has_config == true' "${backupPath}/backup_info.json" >/dev/null 2>&1; then
            echoContent red " ---> $(t SCRIPT_ROLLBACK_NO_UNDO)"
            return 1
        fi
        echoContent green " ---> $(t SCRIPT_ROLLBACK_CONFIG_SAVED "${before}")"
        local portsAtStart portEntry
        portsAtStart=$(proxyPortsInUse) || return 1
        local -a undo=("${before}" "$(xrayDaemonPid)" "$(singBoxDaemonPid)" "$(nginxPids)" "${snapshot}")
        exitGuardPush undoScriptConfig "${undo[@]}"
        if ! restoreConfigSnapshot "${snapshot}"; then
            exitGuardPop undoScriptConfig "${undo[@]}"
            echoContent red " ---> $(t SCRIPT_ROLLBACK_CONFIG_FAILED)"
            return 1
        fi
        if [[ -f "${SINGBOX_BIN}" ]]; then
            if [[ "${snapshotCore}" == 1 ]] && ! compgen -G "${SINGBOX_FRAGMENT_DIR}/*.json" >/dev/null; then
                echoContent yellow " ---> $(t SCRIPT_ROLLBACK_SINGBOX_EMPTY)"
            else
                singBoxMergeConfig || exit 1
            fi
        fi
        # 旁挂的旧端口可能分给了 Xray，先让出来。reloadCore 按新配置重启主核和仍有入站的旁挂。
        if [[ "${snapshotCore}" == 1 ]] && singBoxDaemonRunning; then handleSingBox stop || exit 1; fi
        reloadCore || exit 1
        if nginxConfigRequired && [[ -z $(nginxPids) ]]; then handleNginx start force || exit 1; fi
        exitGuardPop undoScriptConfig "${undo[@]}"
        while IFS= read -r portEntry; do
            [[ -n "${portEntry}" ]] || continue
            portListed "${portEntry}" "${portsAtStart}" || allowPort "${portEntry%/*}" "${portEntry#*/}" || return 1
        done < <(proxyPortsInUse | sort -u)
        settlePortRules
        echoContent green " ---> $(t SCRIPT_ROLLBACK_CONFIG_RESTORED)"
        if [[ -d "${installDir}/tls" ]]; then
            echoContent yellow " ---> $(t SCRIPT_ROLLBACK_TLS_NOTICE)"
        fi
    fi

    # 显示回退后版本
    local newVersion=""
    if [[ -f "${installDir}/VERSION" ]]; then
        newVersion=$(cat "${installDir}/VERSION" 2>/dev/null | tr -d '[:space:]')
    fi
    echoContent green " ---> $(t SCRIPT_VERSION_CURRENT): v${newVersion:-unknown}"
    echoContent yellow " ---> $(t SCRIPT_ROLLBACK_RESTART)\n"

    exit 0
}

# 脚本版本管理菜单
scriptVersionMenu() {
    echoContent skyBlue "\n$(t SCRIPT_VERSION_TITLE)"
    echoContent red "\n=============================================================="

    local currentVersion=""
    if [[ -f "${PROXY_AGENT_DIR}/VERSION" ]]; then
        currentVersion=$(cat "${PROXY_AGENT_DIR}/VERSION" 2>/dev/null | tr -d '[:space:]')
    fi
    echoContent green "$(t SCRIPT_VERSION_CURRENT): v${currentVersion:-unknown}\n"

    echoContent yellow "1.$(t SCRIPT_VERSION_UPDATE)"
    echoContent yellow "2.$(t SCRIPT_VERSION_ROLLBACK)"
    echoContent yellow "3.$(t SCRIPT_VERSION_BACKUP)"
    echoContent yellow "4.$(t SCRIPT_VERSION_LIST)"
    echoContent yellow "0.$(t SCRIPT_VERSION_BACK)"

    read -r -p "$(t PROMPT_SELECT): " selectType
    case ${selectType} in
    1)
        updateV2RayAgent 1
        ;;
    2)
        rollbackScript
        ;;
    3)
        echoContent yellow "\n ---> $(t PROCESSING)..."
        local backupPath
        backupPath=$(backupScript "manual")
        echoContent green " ---> $(t SCRIPT_BACKUP_SUCCESS): ${backupPath}"
        ;;
    4)
        local backupDir="${PROXY_AGENT_DIR}/backup"
        echoContent skyBlue "\n$(t SCRIPT_VERSION_LIST)"
        echoContent skyBlue "=============================================================="
        if [[ -d "${backupDir}" ]]; then
            ls -1td "${backupDir}"/v* 2>/dev/null | while read -r backup; do
                local backupName
                backupName=$(basename "${backup}")
                local backupInfo=""
                if [[ -f "${backup}/backup_info.json" ]]; then
                    local backupDate
                    backupDate=$(jq -r '.date // "unknown"' "${backup}/backup_info.json" 2>/dev/null)
                    backupInfo=" [${backupDate}]"
                fi
                echoContent yellow "  ${backupName}${backupInfo}"
            done
        else
            echoContent yellow "  ($(t SCRIPT_NO_BACKUPS))"
        fi
        echoContent skyBlue "=============================================================="
        ;;
    *)
        menu
        ;;
    esac
}

# 更新脚本：install.sh、lib/、shell/lang/、VERSION 整套从 release 下到暂存目录，SHA256 与语法都过了才备份、换上
updateV2RayAgent() {
    echoContent skyBlue "\n进度  $1/${totalProgress} : 更新 Proxy-agent 脚本"

    local installDir="${PROXY_AGENT_DIR}"
    local latestVersion stageDir backupPath
    local manualCmd="wget -P /root -N https://github.com/Lynthar/Proxy-agent/releases/latest/download/install.sh && chmod 700 /root/install.sh && /root/install.sh"

    echoContent yellow " ---> 检查最新版本..."
    latestVersion=$(getLatestReleaseVersion 2>/dev/null)
    if [[ "${latestVersion}" =~ ^v[0-9][0-9.]*$ ]]; then
        echoContent green " ---> 发现最新 Release: ${latestVersion}"
        if ! compareVersions "${SCRIPT_VERSION}" "${latestVersion}"; then
            echoContent green " ---> 当前已是最新版本 (${SCRIPT_VERSION})"
            read -r -p "是否继续更新? [y/N]: " forceUpdate
            if ! isYesInput "${forceUpdate}"; then
                menu
                return
            fi
        fi
    else
        # API 不通或被限流时版本号查不到，release 的下载地址照样能用
        latestVersion=
        echoContent yellow " ---> $(t UPDATE_VERSION_UNKNOWN)"
    fi

    echoContent yellow " ---> $(t UPDATE_STAGING)"
    if ! stageDir=$(releaseTreeStage "${latestVersion}" script); then
        echoContent red " ---> $(t ROLLBACK_STAGING_FAIL)"
        echoContent yellow "\n${manualCmd}\n"
        exit 1
    fi

    echoContent yellow " ---> 备份当前版本..."
    backupPath=$(backupScript "update")
    echoContent green " ---> 备份完成: ${backupPath}"

    if ! scriptTreeCommit "${stageDir}"; then
        rm -rf "${stageDir}"
        echoContent red " ---> $(t INSTALL_STAGE_FAIL "install.sh, lib/, shell/lang/")"
        exit 1
    fi
    rm -rf "${stageDir}"

    echoContent green "\n ---> 更新完毕"
    echoContent green " ---> 当前版本: v$(tr -d '[:space:]' <"${installDir}/VERSION" 2>/dev/null)"
    echoContent yellow "\n如更新不成功，请手动执行下面命令\n"
    echoContent skyBlue "${manualCmd}"
    echo
    # 终端上直接进新版菜单，新版入口当场问要不要重启内核；本进程跑的是旧代码，重启了也只用上旧版的启动前修正
    if stdinIsTty; then
        exec env PROXY_AGENT_DIR="${PROXY_AGENT_DIR}" /bin/bash "${installDir}/install.sh"
    fi
    echoContent yellow " ---> 请手动执行[pasly]打开脚本"
    exit 0
}

# bbrInstall → 主菜单 18：开 BBR、TCP 缓冲区优化。先报现状：拥塞控制、默认队列、缓冲区优化用没用过
bbrInstall() {
    local cc qdisc tuneFile="/etc/sysctl.d/99-proxy-agent-tcp.conf"
    cc=$(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null)
    qdisc=$(sysctl -n net.core.default_qdisc 2>/dev/null)
    echoContent skyBlue "\n=============================================================="
    echoContent yellow "# $(t BBR_MENU_STATUS "${cc:--}" "${qdisc:--}")"
    if [[ -f "${tuneFile}" ]]; then
        echoContent yellow "# $(t TCP_TUNE_STATUS_ON "$(grep -c '^net\.' "${tuneFile}")" "${tuneFile}")\n"
    else
        echoContent yellow "# $(t TCP_TUNE_STATUS_OFF)\n"
    fi
    echoContent yellow "1.$(t BBR_MENU_ENABLE)"
    echoContent yellow "2.$(t BBR_MENU_BUFFERS)"
    echoContent yellow "3.$(t SCRIPT_VERSION_BACK)"
    echoContent skyBlue "=============================================================="
    read -r -p "$(t PROMPT_SELECT):" installBBRStatus
    if [[ "${installBBRStatus}" == "1" ]]; then
        enableBBR
    elif [[ "${installBBRStatus}" == "2" ]]; then
        optimizeTCPBuffers
    else
        menu
    fi
}

# sysctlOtherFiles SELF KEY... → 别的 sysctl 配置文件里也设了这些键的，空格分隔，SELF 不算。
# 开机时按文件名顺序应用，排在后面的盖掉前面的
sysctlOtherFiles() {
    local self=$1 pattern
    shift
    pattern=$(printf '%s|' "$@")
    pattern=${pattern%|}
    grep -lE "^[[:space:]]*(${pattern//./\\.})[[:space:]]*=" /etc/sysctl.conf /etc/sysctl.d/*.conf 2>/dev/null | grep -vxF "${self}" | paste -sd' ' -
}

# enableBBR → 写 sysctl.d 开 BBR + fq 并立即应用；读回不是 bbr 就删掉文件、两项还原成原值，返回 1。
# 新连接马上用上，内核不用重启；fq 只用于新建的队列，已有网卡重启后才换上，BBR 不依赖它（内核 4.13 起自己控速）。
# 读不到 default_qdisc（容器不在初始网络命名空间，队列归宿主机管）就只写拥塞控制，不然 sysctl -p 失败、能开的也开不成
enableBBR() {
    local file="/etc/sysctl.d/99-proxy-agent-bbr.conf" oldCC oldQdisc others lines
    oldCC=$(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null)
    oldQdisc=$(sysctl -n net.core.default_qdisc 2>/dev/null)
    if [[ "${oldCC}" == "bbr" && "${oldQdisc:-fq}" == "fq" ]]; then
        echoContent green " ---> $(t BBR_ALREADY_ON)"
        return 0
    fi
    lines=("net.ipv4.tcp_congestion_control = bbr")
    [[ -n "${oldQdisc}" ]] && lines=("net.core.default_qdisc = fq" "${lines[@]}")
    if ! printf '%s\n' "${lines[@]}" >"${file}"; then
        rm -f "${file}"
        echoContent red " ---> $(t BBR_WRITE_FAILED "${file}")"
        return 1
    fi
    if ! sysctl -p "${file}" >/dev/null 2>&1 \
        || [[ "$(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null)" != "bbr" ]]; then
        rm -f "${file}"
        [[ -n "${oldQdisc}" ]] && sysctl -w "net.core.default_qdisc=${oldQdisc}" >/dev/null 2>&1
        [[ -n "${oldCC}" ]] && sysctl -w "net.ipv4.tcp_congestion_control=${oldCC}" >/dev/null 2>&1
        echoContent red " ---> $(t BBR_ENABLE_FAILED)"
        return 1
    fi
    echoContent green " ---> $(t BBR_ENABLED "${file}")"
    [[ -n "${oldQdisc}" ]] && echoContent yellow " ---> $(t BBR_FQ_LATER)"
    others=$(sysctlOtherFiles "${file}" net.ipv4.tcp_congestion_control net.core.default_qdisc)
    [[ -n "${others}" ]] && echoContent yellow " ---> $(t SYSCTL_OTHER_FILES "${others}")"
    return 0
}

# bbrInstallHint → 装完时拥塞控制不是 bbr 就提示一句去菜单 18 开；装机不替用户改整台机器的 TCP 参数
bbrInstallHint() {
    local cc
    cc=$(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null)
    if [[ -n "${cc}" && "${cc}" != "bbr" ]]; then
        echoContent yellow " ---> $(t BBR_INSTALL_HINT "${cc}")"
    fi
    return 0
}

# optimizeTCPBuffers → 主菜单 18 的 2：按内存取一组 TCP 参数，逐个键应用并读回，生效的才写进 sysctl.d 的文件。
# 容器不在初始网络命名空间时有几个键归宿主机管，整份 sysctl -p 会因为它们报失败，开机时也一样，其实别的键已经生效。
# 一个都没生效返回 1，原文件不动
optimizeTCPBuffers() {
    local file="/etc/sysctl.d/99-proxy-agent-tcp.conf" cc memKB memMB capMB somaxconn backlog cap pages entry key value others
    local -a wanted=() applied=() skipped=() got=()
    cc=$(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null)
    if [[ "${cc}" != "bbr" ]]; then
        echoContent yellow " ---> $(t TCP_TUNE_NO_BBR "${cc:--}")"
        read -r -p "$(t TCP_TUNE_CONTINUE_PROMPT)" confirmOptimize
        if ! isYesInput "${confirmOptimize}"; then
            return 0
        fi
    fi
    memKB=$(awk '/^MemTotal:/ {print $2}' /proc/meminfo 2>/dev/null)
    if [[ ! "${memKB}" =~ ^[1-9][0-9]*$ ]]; then
        echoContent red " ---> $(t TCP_TUNE_NO_MEM)"
        return 1
    fi
    memMB=$((memKB / 1024))
    if [[ ${memMB} -le 512 ]]; then
        capMB=8 somaxconn=32768 backlog=16384
    elif [[ ${memMB} -le 1024 ]]; then
        capMB=16 somaxconn=49152 backlog=32768
    elif [[ ${memMB} -le 2048 ]]; then
        capMB=32 somaxconn=65535 backlog=32768
    else
        capMB=64 somaxconn=65535 backlog=65536
    fi
    cap=$((capMB * 1048576))
    # tcp_rmem 的中间值是新连接的初始接收缓冲，不低于内核 4.20 起的默认 131072，否则起步更慢；
    # tcp_notsent_lowat 限住发送缓冲里还没发出去的数据，配 BBR 减少排队
    wanted=(
        "net.core.rmem_max = ${cap}"
        "net.core.wmem_max = ${cap}"
        "net.ipv4.tcp_rmem = 4096 131072 ${cap}"
        "net.ipv4.tcp_wmem = 4096 65536 ${cap}"
        "net.core.somaxconn = ${somaxconn}"
        "net.ipv4.tcp_max_syn_backlog = ${somaxconn}"
        "net.core.netdev_max_backlog = ${backlog}"
        "net.ipv4.tcp_fin_timeout = 15"
        "net.ipv4.tcp_slow_start_after_idle = 0"
        "net.ipv4.tcp_mtu_probing = 1"
        "net.ipv4.tcp_notsent_lowat = 16384"
    )
    # 单连接上限放到了内核默认的两倍，全机 TCP 内存的三道线（单位是页）跟着放到两倍：不放的话几条大流量连接就顶到压力线，
    # 内核开始丢接收队列、重传变多。别处已经设得更高的不动
    pages=$((memKB / ($(getconf PAGESIZE 2>/dev/null || echo 4096) / 1024)))
    read -r -a got <<<"$(sysctl -n net.ipv4.tcp_mem 2>/dev/null)"
    if [[ "${got[1]:-0}" -le $((pages / 8)) ]]; then
        wanted+=("net.ipv4.tcp_mem = $((pages * 3 / 32)) $((pages / 8)) $((pages * 3 / 16))")
    fi
    # 只看 sysctl -w 的返回码不够：BusyBox 的写不进也可能返回 0，读回对得上才算生效
    for entry in "${wanted[@]}"; do
        key=${entry%% = *}
        value=${entry#* = }
        got=()
        if sysctl -w "${key}=${value}" >/dev/null 2>&1; then
            read -r -a got <<<"$(sysctl -n "${key}" 2>/dev/null)"
        fi
        if [[ "${got[*]}" == "${value}" ]]; then
            applied+=("${entry}")
        else
            skipped+=("${key}")
        fi
    done
    if [[ ${#applied[@]} -eq 0 ]]; then
        echoContent red " ---> $(t TCP_TUNE_FAILED)"
        return 1
    fi
    if ! printf '%s\n' "# Proxy-agent TCP tuning (${memMB} MB of memory)" "${applied[@]}" >"${file}"; then
        echoContent red " ---> $(t TCP_TUNE_WRITE_FAILED "${file}")"
        return 1
    fi
    # 旧版每跑一次留一个 .bak.<时间>
    rm -f "${file}".bak.*
    echoContent green " ---> $(t TCP_TUNE_APPLIED "${#applied[@]}" "${file}" "${memMB}" "${capMB}")"
    if [[ ${#skipped[@]} -gt 0 ]]; then
        echoContent yellow " ---> $(t TCP_TUNE_SKIPPED "${skipped[*]}")"
    fi
    others=$(sysctlOtherFiles "${file}" "${applied[@]%% = *}")
    [[ -n "${others}" ]] && echoContent yellow " ---> $(t SYSCTL_OTHER_FILES "${others}")"
    return 0
}

# 查看、检查日志
# setRealityLogShow true|false：改 Xray 每个 Reality 入站的 realitySettings.show（07 的 Reality 在 inbounds[1]，[0] 是 dokodemo）
setRealityLogShow() {
    if [[ "${1}" != "true" && "${1}" != "false" ]]; then
        echoContent red " ---> setRealityLogShow: invalid arg '${1}'"
        return 1
    fi
    local file
    for file in "${configPath}07_VLESS_vision_reality_inbounds.json" "${configPath}12_VLESS_XHTTP_inbounds.json"; do
        [[ -f "${file}" ]] || continue
        if ! jsonModifyFile "${file}" ".inbounds |= map(if (.streamSettings.realitySettings | type) == \"object\" then .streamSettings.realitySettings.show = ${1} else . end)" false; then
            echoContent red " ---> setRealityLogShow: 写入失败 ${file}"
            return 1
        fi
    done
}

checkLog() {
    if [[ "${coreKind}" == "2" ]]; then
        echoContent red "\n ---> 此功能仅支持Xray-core内核"
        exit 1
    fi
    if [[ -z "${configPath}" && -z "${realityStatus}" ]]; then
        echoContent red " ---> 没有检测到安装目录，请执行脚本安装内容"
        exit 1
    fi
    local realityLogShow=
    local logStatus=false
    local currentLogLevel="warning"
    local accessLogPath=
    local errorLogPath=
    if [[ -f "${configPath}00_log.json" ]]; then
        currentLogLevel=$(jq -r '.log.loglevel // "warning"' ${configPath}00_log.json)
        # 开着 = access 是个文件路径；"none" 和没写都算关（没写的在 Xray 启动前由 ensureXrayAccessLog 补成 none）
        accessLogPath=$(jq -r '.log.access // empty | select(. != "none")' ${configPath}00_log.json)
        errorLogPath=$(jq -r '.log.error // empty' ${configPath}00_log.json)
        if [[ -n "${accessLogPath}" ]]; then
            logStatus=true
        fi
    fi

    # writeLogConfig ACCESS_PATH ERROR_PATH LEVEL → ACCESS_PATH 空就是关，写成 "none"：不写这一项 Xray 会把访问日志打到标准输出
    writeLogConfig() {
        local content
        content=$(jq -n --arg accessPath "${1:-none}" --arg errorPath "$2" --arg logLevel "$3" \
            '{log: {access: $accessPath, error: $errorPath, loglevel: $logLevel, dnsLog: false}}') || return 1
        jsonWriteFile "${configPath}00_log.json" "${content}" false
    }

    echoContent skyBlue "\n功能 $1/${totalProgress} : 查看日志"
    echoContent red "\n=============================================================="
    echoContent yellow "# 建议仅调试时打开access日志\n"

    if [[ "${logStatus}" == "false" ]]; then
        echoContent yellow "1.打开access日志"
    else
        echoContent yellow "1.关闭access日志"
    fi

    echoContent yellow "2.监听access日志"
    echoContent yellow "3.监听error日志"
    echoContent yellow "4.查看证书定时任务日志"
    echoContent yellow "5.查看证书安装日志"
    echoContent yellow "6.清空日志"
    echoContent yellow "7.日志级别(当前:${currentLogLevel})"
    echoContent red "=============================================================="

    read -r -p "请选择:" selectAccessLogType
    local configPathLog=${configPath//conf\//}
    local defaultAccessPath=${accessLogPath:-${configPathLog}access.log}
    local defaultErrorPath=${errorLogPath:-${configPathLog}error.log}

    case ${selectAccessLogType} in
    1)
        if [[ "${logStatus}" == "false" ]]; then
            realityLogShow=true
            writeLogConfig "${defaultAccessPath}" "${defaultErrorPath}" "${currentLogLevel}"
        elif [[ "${logStatus}" == "true" ]]; then
            realityLogShow=false
            writeLogConfig "" "${defaultErrorPath}" "${currentLogLevel}"
        fi

        setRealityLogShow "${realityLogShow}"
        reloadCore
        checkLog 1
        ;;
    2)
        tail -f ${defaultAccessPath}
        ;;
    3)
        tail -f ${defaultErrorPath}
        ;;
    4)
        if [[ ! -f "${PROXY_AGENT_DIR}/crontab_tls.log" ]]; then
            touch ${PROXY_AGENT_DIR}/crontab_tls.log
        fi
        tail -n 100 ${PROXY_AGENT_DIR}/crontab_tls.log
        ;;
    5)
        tail -n 100 ${TLS_DIR}/acme.log
        ;;
    6)
        echo >${defaultAccessPath}
        echo >${defaultErrorPath}
        ;;
    7)
        echoContent yellow "\n日志级别切换(当前:${currentLogLevel})"
        echoContent yellow "1.warning(默认)"
        echoContent yellow "2.info"
        echoContent yellow "3.debug"
        echoContent yellow "4.$(t LOG_MINIMAL_ITEM)"
        read -r -p "请选择:" selectLogLevel
        local targetAccessPath=""
        case ${selectLogLevel} in
        1)
            currentLogLevel="warning"
            ;;
        2)
            currentLogLevel="info"
            ;;
        3)
            currentLogLevel="debug"
            ;;
        4)
            # 不放 /tmp，理由见 ensureXrayLogPaths
            currentLogLevel="warning"
            writeLogConfig "" "${XRAY_DIR}/error.log" "${currentLogLevel}"
            setRealityLogShow "false"
            reloadCore
            echoContent green "\n ---> 已切换为最小日志模式"
            echoContent yellow " ---> $(t LOG_MINIMAL_WHERE "${XRAY_DIR}/")"
            checkLog 1
            return
            ;;
        esac
        if [[ "${logStatus}" == "true" ]]; then
            targetAccessPath=${defaultAccessPath}
            realityLogShow=true
        else
            realityLogShow=false
        fi
        writeLogConfig "${targetAccessPath}" "${defaultErrorPath}" "${currentLogLevel}"
        setRealityLogShow "${realityLogShow}"
        reloadCore
        checkLog 1
        ;;
    esac
}

# 脚本快捷方式
aliasInstall() {
    # 从哪儿跑的就从哪儿装（curl 下到 $HOME、git clone 的目录都算）：漏装的话没有 pasly、安装根里没有脚本，
    # cron 的 RenewTLS 却照样指向安装根，证书到期前静默续不上。从安装根自己跑（pasly）时什么都不做
    local src="${_SCRIPT_DIR}/install.sh"
    [[ -f "${src}" && -d "${PROXY_AGENT_DIR}" ]] || return 0
    [[ "$(cd "${_SCRIPT_DIR}" && pwd -P)" == "$(cd "${PROXY_AGENT_DIR}" && pwd -P)" ]] && return 0
    # 这次用的是安装根里上次装的 lib（见 _SCRIPT_STALE_LIB）：那里的旧脚本和它配套，留着；下次拉得到时整套换
    [[ -n "${_SCRIPT_STALE_LIB}" && -f "${PROXY_AGENT_DIR}/install.sh" ]] && return 0
    if grep -Eq "作者[:：]Lynthar|Proxy-agent" "${src}"; then
        # 和更新、回滚走同一条落地的路（抄成 .new 再改名）：原地覆盖会改到定时任务正在读的那份脚本，抄到一半失败留下半新半旧的一套。
        # 同级的 lib/ 是这次加载的那份（clone 的目录）才整套换；不是的话只换脚本，那个目录未必是本项目的，整个换进去模块就没了
        local stage="${_SCRIPT_DIR}" landed=
        if [[ -z "${_SCRIPT_OWN_LIB}" ]]; then
            stage=$(mktemp -d -t proxy-agent-stage-XXXXXX 2>/dev/null) || stage=
            [[ -z "${stage}" ]] || cp "${src}" "${stage}/install.sh" 2>/dev/null || rm -f "${stage}/install.sh"
        fi
        if [[ -n "${stage}" ]] && scriptTreeCommit "${stage}"; then
            landed=1
        fi
        [[ -z "${stage}" || "${stage}" == "${_SCRIPT_DIR}" ]] || rm -rf "${stage}"
        if [[ -z "${landed}" ]]; then
            echoContent red " ---> $(t INSTALL_STAGE_FAIL "install.sh")"
            exit 1
        fi

        local paslyType=
        if [[ -d "/usr/bin/" ]]; then
            rm -f "/usr/bin/vasma"
            if [[ ! -f "/usr/bin/pasly" ]]; then
                ln -s ${PROXY_AGENT_DIR}/install.sh /usr/bin/pasly
                chmod 700 /usr/bin/pasly
                paslyType=true
            fi
        elif [[ -d "/usr/sbin" ]]; then
            rm -f "/usr/sbin/vasma"
            if [[ ! -f "/usr/sbin/pasly" ]]; then
                ln -s ${PROXY_AGENT_DIR}/install.sh /usr/sbin/pasly
                chmod 700 /usr/sbin/pasly
                paslyType=true
            fi
        fi
        # curl 一行命令下到 $HOME 的那份装完就删（原先的行为）；clone 下来的仓库里的文件不动
        if [[ "$(cd "${_SCRIPT_DIR}" && pwd -P)" == "$(cd "${HOME}" && pwd -P)" ]]; then
            rm -f "${src}"
        fi
        if [[ "${paslyType}" == "true" ]]; then
            echoContent green "快捷方式创建成功，可执行[pasly]重新打开脚本"
        fi
    fi
}


# 安装嗅探
installSniffing() {
    readInstallType
    if [[ "${coreKind}" == "1" ]]; then
        if [[ -f "${configPath}02_VLESS_TCP_inbounds.json" ]]; then
            if ! grep -q "destOverride" <"${configPath}02_VLESS_TCP_inbounds.json"; then
                jsonModifyFile "${configPath}02_VLESS_TCP_inbounds.json" '.inbounds[0].sniffing = {"enabled":true,"destOverride":["http","tls","quic"]}' false
            fi
        fi
    fi
}

# 读取第三方warp配置
readConfigWarpReg() {
    if [[ ! -f "${WARP_DIR}/config" ]]; then
        ${WARP_DIR}/warp-reg >${WARP_DIR}/config
    fi

    secretKeyWarpReg=$(grep <"${WARP_DIR}/config" private_key | awk '{print $2}')

    addressWarpReg=$(grep <"${WARP_DIR}/config" v6 | awk '{print $2}')

    publicKeyWarpReg=$(grep <"${WARP_DIR}/config" public_key | awk '{print $2}')

    reservedWarpReg=$(grep <"${WARP_DIR}/config" reserved | awk -F "[:]" '{print $2}')

}
# 安装warp-reg工具
installWarpReg() {
    if [[ ! -f "${WARP_DIR}/warp-reg" ]]; then
        echo
        echoContent yellow "# 注意事项"
        echoContent yellow "# 依赖第三方程序，请熟知其中风险"
        echoContent yellow "# 项目地址：https://github.com/badafans/warp-reg \n"

        read -r -p "warp-reg未安装，是否安装 ？[y/n]:" installWarpRegStatus

        if isYesInput "${installWarpRegStatus}"; then

            # v1.0 资产 SHA256（2026-08-23 实测钉定）。上游 release 资产可被替换，
            # root 直接执行的第三方二进制必须校验；不匹配即拒装
            local warpRegExpectedHash=
            case "${warpRegCoreCPUVendor}" in
            main-linux-amd64) warpRegExpectedHash="95e97d92bda8f343e0ba0b7a7402c5947fb4204fdb0d368fd53dbddb664de895" ;;
            main-linux-arm64) warpRegExpectedHash="eb7a29853466f805755caddcebeedfbfb36cccd73a4eb950a1eb82915fa17f9b" ;;
            main-linux-arm) warpRegExpectedHash="7def80f34b206bbb44df24b7bd04edfc03e5507d0ae17ac379d15ef81a2ca33f" ;;
            esac

            local warpRegTmp="${WARP_DIR}/warp-reg.download"
            curl -sLo "${warpRegTmp}" "https://github.com/badafans/warp-reg/releases/download/v1.0/${warpRegCoreCPUVendor}"
            if [[ ! -s "${warpRegTmp}" ]] || { [[ -n "${warpRegExpectedHash}" ]] && ! verifySHA256 "${warpRegTmp}" "${warpRegExpectedHash}"; }; then
                rm -f "${warpRegTmp}"
                echoContent red " ---> $(t WARP_REG_VERIFY_FAIL)"
                exit 1
            fi
            mv -f "${warpRegTmp}" ${WARP_DIR}/warp-reg
            chmod 755 ${WARP_DIR}/warp-reg

        else
            echoContent yellow " ---> 放弃安装"
            exit 0
        fi
    fi
}

# ======================= 链式代理功能 =======================

# 链式代理主菜单
chainProxyMenu() {
    echoContent skyBlue "\n$(t CHAIN_MENU_TITLE)"
    echoContent red "\n=============================================================="
    echoContent yellow "$(t CHAIN_MENU_INTRO)\n"
    echoContent yellow "1.$(t CHAIN_MENU_WIZARD) [$(t RECOMMENDED)]"
    echoContent yellow "2.$(t CHAIN_MENU_STATUS)"
    echoContent yellow "3.$(t CHAIN_MENU_TEST)"
    echoContent yellow "4.$(t CHAIN_MENU_ADVANCED)"
    echoContent yellow "5.$(t CHAIN_MENU_UNINSTALL)"
    echoContent yellow "6.$(t EXT_MENU_TITLE)"
    echoContent yellow "7.$(t CHAIN_MENU_ACCOUNT_EXIT)"
    echoContent yellow "8.$(t MAINLAND_BLOCK_TITLE) [$(if [[ -f "${MAINLAND_BLOCK_FILE}" ]]; then t MAINLAND_BLOCK_ON_MARK; else t MAINLAND_BLOCK_OFF_MARK; fi)]"

    read -r -p "$(t PROMPT_SELECT):" selectType

    case ${selectType} in
    1)
        chainProxyWizard
        ;;
    2)
        showChainStatus
        ;;
    3)
        testChainConnection
        ;;
    4)
        chainProxyAdvanced
        ;;
    5)
        removeChainProxy
        ;;
    6)
        externalNodeMenu
        ;;
    7)
        chainAccountExitMenu
        ;;
    8)
        mainlandBlockMenu
        ;;
    esac
}

# 链式代理配置向导
chainProxyWizard() {
    echoContent skyBlue "\n$(t CHAIN_WIZARD_TITLE)"
    echoContent red "\n=============================================================="
    echoContent yellow "$(t CHAIN_WIZARD_PICK):\n"
    echoContent yellow "1.$(t CHAIN_ROLE_EXIT) - $(t CHAIN_WIZARD_EXIT)"
    echoContent yellow "  └─ $(t CHAIN_WIZARD_EXIT_1)"
    echoContent yellow ""
    echoContent yellow "2.$(t CHAIN_ROLE_RELAY) - $(t CHAIN_WIZARD_RELAY)"
    echoContent yellow "  └─ $(t CHAIN_WIZARD_RELAY_1)"
    echoContent yellow "  └─ $(t CHAIN_WIZARD_RELAY_2)"
    echoContent yellow ""
    echoContent yellow "3.$(t CHAIN_WIZARD_ENTRY)"
    echoContent yellow "  └─ $(t CHAIN_WIZARD_ENTRY_1)"
    echoContent yellow "  └─ $(t CHAIN_WIZARD_ENTRY_2)"
    echoContent yellow "\n$(t CHAIN_WIZARD_ORDER)"

    read -r -p "$(t PROMPT_SELECT):" selectType

    case ${selectType} in
    1)
        setupChainExit
        ;;
    2)
        setupChainRelay
        ;;
    3)
        setupMultiChainEntry
        ;;
    esac
}

# 确保 sing-box 已安装
ensureSingBoxInstalled() {
    if [[ ! -f "${SINGBOX_BIN}" ]]; then
        echoContent yellow "\n$(t CHAIN_SINGBOX_INSTALLING)"
        installBaseTools
        installSingBox
        if [[ ! -f "${SINGBOX_BIN}" ]]; then
            echoContent red " ---> $(t CHAIN_SINGBOX_INSTALL_FAILED)"
            return 1
        fi
    fi

    # 确保配置目录存在
    mkdir -p ${SINGBOX_FRAGMENT_DIR}/

    # 确保基础配置存在
    if [[ ! -f "${SINGBOX_FRAGMENT_DIR}/00_log.json" ]]; then
        cat <<EOF >${SINGBOX_FRAGMENT_DIR}/00_log.json
{
    "log": {
        "disabled": false,
        "level": "warn",
        "timestamp": true
    }
}
EOF
    fi

    # 确保 DNS 配置存在，并把 legacy 的 {tag,address} 迁到 1.12+ 的 {type,server}。
    # 不迁的话 merge 会以 ENABLE_DEPRECATED_LEGACY_DNS_SERVERS 为由 FATAL。
    local _dnsConf="${SINGBOX_FRAGMENT_DIR}/01_dns.json"
    if [[ ! -f "${_dnsConf}" ]] || \
       { grep -q '"address"' "${_dnsConf}" 2>/dev/null && ! grep -q '"type"' "${_dnsConf}" 2>/dev/null; }; then
        if [[ -f "${_dnsConf}" ]]; then
            echoContent yellow " ---> $(t CHAIN_SINGBOX_DNS_MIGRATED)"
        fi
        cat <<EOF >"${_dnsConf}"
{
    "dns": {
        "servers": [
            {
                "type": "udp",
                "tag": "google",
                "server": "8.8.8.8"
            },
            {
                "type": "udp",
                "tag": "cloudflare",
                "server": "1.1.1.1"
            }
        ]
    }
}
EOF
    fi

    # 确保直连出站存在。outbound 不带 domain_strategy（sing-box 1.12 弃用 / 1.14 删除）：
    # 链式流量的解析在 chain_route.json 的路由级 resolve 里（出口按所选策略，入口只在按 IP 的规则前）。
    if [[ ! -f "${SINGBOX_FRAGMENT_DIR}/01_direct_outbound.json" ]]; then
        cat <<EOF >${SINGBOX_FRAGMENT_DIR}/01_direct_outbound.json
{
    "outbounds": [
        {
            "type": "direct",
            "tag": "direct"
        }
    ]
}
EOF
    fi

    # 已有 01_direct_outbound.json 含 domain_strategy 时自动剥离（in-place migration）。
    # 1.12 起仅打 deprecation 警告，1.14 移除后会 FATAL；现在剥掉避免后续踩坑 +
    # 让 sing-box 启动日志干净。
    local _directOut="${SINGBOX_FRAGMENT_DIR}/01_direct_outbound.json"
    if [[ -f "${_directOut}" ]] && jq -e . "${_directOut}" >/dev/null 2>&1; then
        if jq -e '[.outbounds[]? | has("domain_strategy")] | any' "${_directOut}" >/dev/null 2>&1; then
            echoContent yellow " ---> $(t CHAIN_SINGBOX_DIRECT_STRIPPED)"
            jsonModifyFile "${_directOut}" '.outbounds |= map(del(.domain_strategy))' false
        fi
    fi

    # 已有 chain_route.json 缺 default_domain_resolver 时 in-place 补全——1.13 起缺它直接 FATAL。
    # 后续 chain* 流程会重写该文件，但用户只"重启 sing-box"不重跑配置就会卡住。
    local _chainRoute="${SINGBOX_FRAGMENT_DIR}/chain_route.json"
    if [[ -f "${_chainRoute}" ]] && jq -e . "${_chainRoute}" >/dev/null 2>&1; then
        if ! jq -e '.route | has("default_domain_resolver")' "${_chainRoute}" >/dev/null 2>&1; then
            echoContent yellow " ---> $(t CHAIN_SINGBOX_RESOLVER_ADDED)"
            jsonModifyFile "${_chainRoute}" '.route.default_domain_resolver = "google"' false
        fi
    fi

    # 确保 systemd 服务已安装且路径正确（修复：链式代理需要服务才能启动）
    # 检查服务文件是否存在，以及是否指向正确的路径
    local needUpdateService=false
    if [[ ! -f "/etc/systemd/system/sing-box.service" ]] && [[ ! -f "/etc/init.d/sing-box" ]]; then
        needUpdateService=true
        echoContent yellow "\n$(t CHAIN_SINGBOX_SERVICE_SETUP)"
    elif [[ -f "/etc/systemd/system/sing-box.service" ]]; then
        # 检查服务文件是否指向正确路径（修复从 v2ray-agent 迁移的问题）
        if grep -q "v2ray-agent" /etc/systemd/system/sing-box.service; then
            needUpdateService=true
            echoContent yellow "\n$(t CHAIN_SINGBOX_SERVICE_PATH)"
        fi
    fi

    if [[ "${needUpdateService}" == "true" ]]; then
        if [[ -n $(find /bin /usr/bin -name "systemctl") ]] && [[ "${release}" != "alpine" ]]; then
            writeSingBoxSystemdUnit
            systemctl daemon-reload
            echoContent green " ---> $(t CHAIN_SINGBOX_SERVICE_DONE)"
        elif [[ "${release}" == "alpine" ]]; then
            cat <<EOF >/etc/init.d/sing-box
#!/sbin/openrc-run

name="sing-box"
description="Sing-Box Service"
command="${SINGBOX_BIN}"
command_args="run -c ${SINGBOX_MERGED_CONFIG}"
command_background=true
pidfile="/run/\${RC_SVCNAME}.pid"
${OPENRC_NOFILE_LINE}

depend() {
    need net
    after firewall
}
EOF
            chmod +x /etc/init.d/sing-box
            echoContent green " ---> $(t CHAIN_SINGBOX_SERVICE_DONE) (Alpine)"
        fi
    fi

    return 0
}

# 生成链式代理密钥 (Shadowsocks 2022 需要 Base64 编码)
generateChainKey() {
    # AES-128-GCM 需要 16 字节密钥
    openssl rand -base64 16
}

# 配置出口节点 (Exit)
setupChainExit() {
    if planAction "$(t PLAN_CHAIN_EXIT)"; then return 0; fi
    echoContent skyBlue "\n$(t CHAIN_EXIT_SETUP_TITLE)"
    echoContent red "\n=============================================================="
    # 已有通往别的机器的出口时不能当出口：经链路进来的流量会被再转一跳，绕回入口就成环
    local remoteExits=""
    if [[ -f "${CHAIN_MULTI_INFO}" ]]; then
        remoteExits=$(jq -r '[.chains[]? | select((.source // "") as $s | ["warp", "local", "dns", "sni"] | index($s) | not) | .name] | join(", ")' "${CHAIN_MULTI_INFO}") || return 1
    fi
    if [[ -n "${remoteExits}" ]]; then
        echoContent red " ---> $(t CHAIN_EXIT_REFUSED_HAS_REMOTE "${remoteExits}")"
        return 1
    fi

    # 确保 sing-box 已安装
    if ! ensureSingBoxInstalled; then
        return 1
    fi

    # 检查是否已存在链式代理入站
    if [[ -f "${SINGBOX_FRAGMENT_DIR}/chain_inbound.json" ]]; then
        echoContent yellow "\n$(t CHAIN_EXISTING_FOUND)"
        read -r -p "$(t CHAIN_OVERWRITE_CONFIRM)" confirmOverwrite
        if ! isYesInput "${confirmOverwrite}"; then
            # 显示现有配置码
            showExistingChainCode
            return 0
        fi
    fi

    # 监听端口：回车用随机的 (10000-60000)
    local chainPort chainKey publicIP chainMethod="2022-blake3-aes-128-gcm"
    chainPort=$(randomNum 10000 60000)
    echoContent yellow "\n$(t CHAIN_PORT_PROMPT "${chainPort}")"
    readValidPort "$(t CHAIN_PORT):" chainPort "${chainPort}" || return 1
    # 入站是不写 network 的 SS，TCP、UDP 都听；重配时填回自己现在的端口照收
    portAvailable "${chainPort}" both "$(jq -r '.inbounds[0].listen_port // empty' "${SINGBOX_FRAGMENT_DIR}/chain_inbound.json" 2>/dev/null)" || return 1

    chainKey=$(generateChainKey)
    echoContent green "\n ---> $(t CHAIN_KEY_GENERATED)"

    chainReadPublicIP || return 1
    local allowedIP
    chainReadAllowedIP || return 1

    # 询问网络策略（IPv4/IPv6）
    echoContent yellow "\n$(t CHAIN_EXIT_STRATEGY_ASK)"
    echoContent yellow "1.$(t CHAIN_EXIT_STRATEGY_1)"
    echoContent yellow "2.$(t CHAIN_EXIT_STRATEGY_2)"
    echoContent yellow "3.$(t CHAIN_EXIT_STRATEGY_3)"
    read -r -p "$(t PROMPT_SELECT):" networkStrategyChoice

    local domainStrategy="prefer_ipv4"
    local strategyDesc=""
    case "${networkStrategyChoice}" in
        2)
            domainStrategy="prefer_ipv6"
            strategyDesc="$(t CHAIN_STRATEGY_V6)"
            ;;
        3)
            domainStrategy=""
            strategyDesc="$(t CHAIN_STRATEGY_DUAL)"
            ;;
        *)
            domainStrategy="prefer_ipv4"
            strategyDesc="$(t CHAIN_STRATEGY_V4)"
            ;;
    esac
    echoContent green " ---> $(t CHAIN_EXIT_STRATEGY_SET "${strategyDesc}")"

    local oldPort oldSource
    oldPort=$(jq -r '.inbounds[0].listen_port // empty' "${SINGBOX_FRAGMENT_DIR}/chain_inbound.json" 2>/dev/null)
    oldSource=$(chainInboundAllowedIP)
    chainSetupBegin || return 1
    chainSetupTrack || return 1
    writeChainInbound "${chainPort}" "${chainMethod}" "${chainKey}" || { chainSetupUndo; return 1; }
    # direct 出站不带 domain_strategy（1.14 起启动即失败），用户选的策略由 chain_route.json 里的 resolve 落地
    singBoxConfigPath="${SINGBOX_FRAGMENT_DIR}/" ensureDirectOutbound || { chainSetupUndo; return 1; }

    # 出口状态：配置码、来源限制与网络策略都从这里读
    local __chainExitInfo
    __chainExitInfo=$(jq -n --arg ip "${publicIP}" --argjson port "${chainPort}" --arg method "${chainMethod}" --arg key "${chainKey}" \
        --arg allowed "${allowedIP}" --arg strategy "${domainStrategy}" \
        '{schema_version: 1, role: "exit", ip: $ip, port: $port, method: $method, password: $key, allowed_ip: $allowed, domain_strategy: $strategy}') || { chainSetupUndo; return 1; }
    writeChainInfoAtomic "${CHAIN_EXIT_INFO}" "${__chainExitInfo}" || { chainSetupUndo; return 1; }
    # 中继状态留着的话两份都在，来源限制就不注入（chainRoleInfoFile）
    rm -f "${CHAIN_RELAY_INFO}" "${SINGBOX_FRAGMENT_DIR}/chain_outbound.json" || { chainSetupUndo; return 1; }
    # 路由由统一的生成器写：经链路进来的流量走本机的出口表与规则，没有就全部直连。要在出口状态写好之后调
    if ! generateMultiChainRouteConfig; then
        echoContent red " ---> $(t CHAIN_RELAY_ROUTE_FAILED)"
        chainSetupUndo
        return 1
    fi
    chainSetupStart "${oldPort}" "${oldSource}" "${chainPort}" "${allowedIP}" || return 1
    chainReportPortOpened "${chainPort}" "${allowedIP}"

    echoContent green "\n=============================================================="
    echoContent green "$(t CHAIN_EXIT_SETUP_DONE)"
    echoContent green "=============================================================="
    echoContent yellow "\n$(t CHAIN_EXIT_CODE_TITLE)\n"
    echoContent skyBlue "$(chainExitCode)"

    echoContent yellow "\n$(t CHAIN_MANUAL_TITLE)"
    echoContent green "  $(t CHAIN_IP_ADDRESS): ${publicIP}"
    echoContent green "  $(t CHAIN_PORT): ${chainPort}"
    echoContent green "  $(t CHAIN_KEY): ${chainKey}"
    echoContent green "  $(t CHAIN_METHOD): ${chainMethod}"

    echoContent yellow "\n$(t CHAIN_CODE_KEEP_SECRET)"
}

# chainReadPublicIP → 本机公网地址放进 publicIP：先自动取，取不到就问。没填或填的不是 IP 返回 1
chainReadPublicIP() {
    if ! publicIP=$(getPublicIP 4); then
        echoContent yellow "\n$(t CHAIN_PUBLIC_IP_MANUAL)"
        read -r -p "$(t CHAIN_PUBLIC_IP):" publicIP
        if [[ -z "${publicIP}" ]]; then
            echoContent red " ---> $(t CHAIN_IP_EMPTY)"
            return 1
        fi
        if ! isValidIP "${publicIP}"; then
            echoContent red " ---> $(t ERR_IP_INVALID)"
            return 1
        fi
    fi
    echoContent green " ---> $(t CHAIN_LOCAL_PUBLIC_IP): ${publicIP}"
}

# chainReadAllowedIP → 问链路入站只收哪个上游 IP，放进 allowedIP（不限是空串）。选了限制却没填或填的不是 IP 返回 1
chainReadAllowedIP() {
    local limitChoice
    allowedIP=""
    echoContent yellow "\n$(t CHAIN_LIMIT_ASK)"
    echoContent yellow "1.$(t CHAIN_LIMIT_NONE)"
    echoContent yellow "2.$(t CHAIN_LIMIT_IP)"
    read -r -p "$(t PROMPT_SELECT):" limitChoice
    [[ "${limitChoice}" == "2" ]] || return 0
    read -r -p "$(t CHAIN_LIMIT_PROMPT)" allowedIP
    if [[ -z "${allowedIP}" ]]; then
        echoContent red " ---> $(t CHAIN_IP_EMPTY)"
        return 1
    fi
    if ! isValidIP "${allowedIP}"; then
        echoContent red " ---> $(t ERR_IP_INVALID)"
        return 1
    fi
}

# chainReportPortOpened PORT SOURCE → 向导收尾报链路端口的放行；限了来源而防火墙不拦入站时，提示端口仍对外可见
chainReportPortOpened() {
    if [[ -z "$2" ]]; then
        echoContent green " ---> $(t CHAIN_PORT_OPENED "$1")"
        return 0
    fi
    echoContent green " ---> $(t CHAIN_SOURCE_LIMITED "$1" "$2")"
    if ! firewallDefaultDenies; then
        echoContent yellow " ---> $(t CHAIN_PORT_VISIBLE "$1")"
    fi
}

# writeChainInbound PORT METHOD KEY → sing-box 片段 chain_inbound.json：出口与中继收链路流量的 SS2022 入站。入站不带 sniff：
# 嗅探在 chain_route.json 里按路由动作做。只写文件：旧端口的放行由调用方在新配置合并通过之后收（chainSetupTrack 的说明）。
writeChainInbound() {
    local content
    content=$(jq -n --argjson port "$1" --arg method "$2" --arg key "$3" '{inbounds: [{type: "shadowsocks", tag: "chain_inbound",
        listen: "::", listen_port: $port, method: $method, password: $key, multiplex: {enabled: true}}]}') || return 1
    writeChainInfoAtomic "${SINGBOX_FRAGMENT_DIR}/chain_inbound.json" "${content}"
}

# 先登记服务与端口的恢复动作，后登记的 JSON 守卫会先把文件放回。
chainSetupBegin() {
    [[ -z "${_JSON_TX_DIR:-}" ]] || return 1
    chainSetupRecovery=()
    chainSetupCommitting=
    exitGuardPush chainSetupRecover
    if ! jsonTxBegin; then
        exitGuardPop chainSetupRecover
        return 1
    fi
}

# chainSetupTrack [FILE...] → 文件与服务单元读取的 config.json 一起回滚。省略文件时保护出口和中继向导的整组文件。
chainSetupTrack() {
    if [[ $# -eq 0 ]]; then
        set -- "${SINGBOX_FRAGMENT_DIR}/chain_inbound.json" "${SINGBOX_FRAGMENT_DIR}/chain_outbound.json" \
            "${SINGBOX_FRAGMENT_DIR}/chain_route.json" "${SINGBOX_FRAGMENT_DIR}/01_direct_outbound.json" "${CHAIN_EXIT_INFO}" "${CHAIN_RELAY_INFO}"
    fi
    local file
    for file in "$@" "${SINGBOX_MERGED_CONFIG}"; do
        if ! jsonTxTrack "${file}"; then
            chainSetupUndo
            return 1
        fi
    done
}

chainSetupUndo() {
    jsonTxRollback || return 1
    chainSetupRecover
    exitGuardPop chainSetupRecover
    echoContent red " ---> $(t CHAIN_SETUP_ROLLED_BACK)"
}

chainSetupCommit() {
    chainSetupCommitting=1
    exitGuardPop jsonTxRollback
    exitGuardPop chainSetupRecover
    jsonTxCommit
}

chainSetupRecover() {
    # 提交时若在撤两个守卫之间掉线，完整快照仍在，先恢复文件。JSON 守卫若已回滚，快照已经删掉。
    if [[ -n "${chainSetupCommitting}" && -d "${_JSON_TX_DIR:-}" ]]; then
        jsonTxRollback || return 1
    fi
    set -- "${chainSetupRecovery[@]}"
    [[ $# -ge 4 ]] || return 0
    local oldPort=$1 oldSource=$2 newPort=$3 newSource=$4
    shift 4
    if [[ "${newPort}" != "${oldPort}" || "${newSource}" != "${oldSource}" ]]; then
        chainReleasePort "${newPort}" "${newSource}"
        if [[ "${newPort}" == "${oldPort}" ]] && ! (allowPort "${oldPort}" tcp "${oldSource}"); then
            echoContent red " ---> $(t CHAIN_PORT_RULE_RESTORE_FAILED "${oldPort}")"
        fi
    fi
    if [[ $# -gt 0 ]]; then
        ("$@") || echoContent red " ---> $(t CHAIN_SETUP_RECOVERY_FAILED)"
    fi
}

# 先记下两组端口和来源再放行，放行到一半失败或掉线时也能撤回。服务开始切换时再追加恢复命令。
chainSetupAllow() {
    chainSetupRecovery=("$@")
    (allowPort "$3" tcp "$4")
}

# chainSetupStart OLD_PORT OLD_SOURCE PORT SOURCE → 新进程起来才收旧放行。
chainSetupStart() {
    if ! singBoxMergeConfig || ! chainSetupAllow "$@"; then
        chainSetupUndo
        return 1
    fi
    if singBoxDaemonRunning; then
        chainSetupRecovery+=(handleSingBox start)
    else
        chainSetupRecovery+=(handleSingBox stop)
    fi
    if ! (chainRestartSingBox); then
        chainSetupUndo
        return 1
    fi
    # 同端口收旧来源会把按端口标记的新规则也删掉，补回新来源后才能提交。
    if [[ "$1" == "$3" && "$2" != "$4" ]]; then
        if ! chainReleasePort "$1" "$2" "$3" || ! (allowPort "$3" tcp "$4"); then
            chainSetupUndo
            return 1
        fi
    fi
    chainSetupCommit || return 1
    if [[ -n "$1" && "$1" != "$3" ]]; then
        chainReleasePort "$1" "$2" "$3"
    fi
}

# chainRoleInfoFile → 本机出口或中继的状态文件。两份都在时（旧版重配留下的）分不清哪份是现在的，什么都不打印
chainRoleInfoFile() {
    if [[ -f "${CHAIN_EXIT_INFO}" && ! -f "${CHAIN_RELAY_INFO}" ]]; then
        printf '%s\n' "${CHAIN_EXIT_INFO}"
    elif [[ -f "${CHAIN_RELAY_INFO}" && ! -f "${CHAIN_EXIT_INFO}" ]]; then
        printf '%s\n' "${CHAIN_RELAY_INFO}"
    fi
}

# chainInboundAllowedIP → chain_inbound 限定的来源：出口或中继状态里的 allowed_ip，不限就什么都不打印；状态读不懂返回 1
chainInboundAllowedIP() {
    local info
    info=$(chainRoleInfoFile)
    [[ -n "${info}" ]] || return 0
    jq -r '.allowed_ip // "" | strings' "${info}" 2>/dev/null
}

# chainReleasePort PORT SOURCE_IP [NEW_PORT] → 收回出口 / 中继入站在 PORT 上的放行：带标记的（removeOwnFirewallRules），
# 和 ufw / firewalld 上 allowPort PORT tcp SOURCE_IP 加的那一条（revokePort）。PORT 不再用（没给 NEW_PORT 或两者不同）、
# ufw 或 firewalld 开着却没删到那一条时，提示用户自己查（那一条可能被改过、删过，或来源限制和状态里的对不上）
chainReleasePort() {
    removeOwnFirewallRules "$1/tcp"
    revokePort "$1" tcp "$2" && return 0
    [[ "$1" == "${3:-}" ]] && return 0
    if { command -v ufw >/dev/null 2>&1 && LC_ALL=C LANGUAGE=C ufw status 2>/dev/null | grep "Status: active" >/dev/null; } ||
        systemctl is-active --quiet firewalld 2>/dev/null; then
        echoContent yellow " ---> $(t CHAIN_PORT_RULE_NOT_FOUND "$1")"
    fi
    return 0
}

# chainRestartSingBox → 合并配置、重启 sing-box 并确认它起来了，没起来返回 1。链式向导只改 sing-box，必须显式重启它：
# Xray 内核上 sing-box 是旁挂，reloadCore 只在装了 6 / 9 时才碰，不重启的话出口根本没起来
chainRestartSingBox() {
    if ! singBoxMergeConfig; then
        return 1
    fi
    handleSingBox start
    sleep 1
    if ! singBoxDaemonRunning; then
        echoContent red " ---> $(t CHAIN_SINGBOX_START_FAILED)"
        echoContent yellow "$(t CHAIN_SINGBOX_DEBUG) ${SINGBOX_BIN} run -c ${SINGBOX_MERGED_CONFIG}"
        return 1
    fi
}

# chainExitCode → 按出口状态拼出口的配置码。IPv6 字面地址包成 [host]:port：入口按最后一个冒号拆主机与端口，不包会切错
chainExitCode() {
    jq -r '(if (.ip | test(":")) then "[" + .ip + "]" else .ip end) as $host
        | "chain://ss2022@\($host):\(.port)?key=\(.password | @base64)&method=\(.method)"' "${CHAIN_EXIT_INFO}"
}

# chainRelayCode → 按中继状态拼中继的配置码：本机这一跳在前，后面接下游各跳
chainRelayCode() {
    jq -r '([{ip, port, key: .password, method}] + .downstream_hops) | tojson | @base64 | "chain://v2@" + .' "${CHAIN_RELAY_INFO}"
}

# chainPrintHops HOPS COLOR INDENT → 逐行打印一串下游节点：最后一个是出口，前面的是第几个中继
chainPrintHops() {
    local hops=$1 count i=0 addr
    count=$(jq 'length' <<<"${hops}")
    while ((i < count)); do
        addr=$(jq -r --argjson i "${i}" '.[$i] | "\(.ip):\(.port)"' <<<"${hops}")
        if ((i == count - 1)); then
            echoContent "$2" "$3$(t CHAIN_PATH_EXIT "${addr}")"
        else
            echoContent "$2" "$3$(t CHAIN_PATH_RELAY "$((i + 1))" "${addr}")"
        fi
        ((i++))
    done
}

# 显示现有配置码
showExistingChainCode() {
    if [[ ! -f "${CHAIN_EXIT_INFO}" ]]; then
        echoContent red " ---> $(t CHAIN_EXIT_INFO_MISSING)"
        return 1
    fi

    local publicIP port method password
    publicIP=$(jq -r '.ip' ${CHAIN_EXIT_INFO})
    port=$(jq -r '.port' ${CHAIN_EXIT_INFO})
    method=$(jq -r '.method' ${CHAIN_EXIT_INFO})
    password=$(jq -r '.password' ${CHAIN_EXIT_INFO})

    echoContent green "\n=============================================================="
    echoContent green "$(t CHAIN_EXIT_EXISTING_TITLE)"
    echoContent green "=============================================================="

    echoContent yellow "\n$(t CHAIN_CODE):\n"
    echoContent skyBlue "$(chainExitCode)"

    echoContent yellow "\n$(t CHAIN_MANUAL_INFO)"
    echoContent green "  $(t CHAIN_IP_ADDRESS): ${publicIP}"
    echoContent green "  $(t CHAIN_PORT): ${port}"
    echoContent green "  $(t CHAIN_KEY): ${password}"
    echoContent green "  $(t CHAIN_METHOD): ${method}"
}

# SS2022 method 白名单与对应 base64 key 长度：16B → 24 chars，32B → 44 chars。
# 校验的是 sing-box password 字段那一层（URL 层 base64 -d 一次拿到的就是它）。
_chainSS2022PasswordOK() {
    local method="$1" key="$2"
    case "${method}" in
        2022-blake3-aes-128-gcm)
            [[ "${key}" =~ ^[A-Za-z0-9+/]{22}==$ ]]
            ;;
        2022-blake3-aes-256-gcm|2022-blake3-chacha20-poly1305)
            [[ "${key}" =~ ^[A-Za-z0-9+/]{43}=$ ]]
            ;;
        *)
            return 1
            ;;
    esac
}

# 把 URL-safe base64（"_-" 替换 "+/"，可能缺 padding）规范化成标准 base64
# 容忍 IM/链接预览常见的 URL 转码（%2B、%2F 已经被 cut 解析、_/- 字符替换、丢 padding）
_chainNormalizeBase64() {
    local s="$1"
    # URL-safe → standard
    s="${s//-/+}"
    s="${s//_//}"
    # 补齐 padding
    local mod=$(( ${#s} % 4 ))
    if [[ ${mod} -eq 2 ]]; then
        s="${s}=="
    elif [[ ${mod} -eq 3 ]]; then
        s="${s}="
    elif [[ ${mod} -eq 1 ]]; then
        # base64 解码后 1-mod 不合法，直接返回让上游识别错误
        echo "${s}"
        return 1
    fi
    echo "${s}"
}

# 从 host:port 字符串拆出 host/port，处理 IPv6 [host]:port 与 IPv4 host:port
# 输出到全局变量 _chainParsedHost / _chainParsedPort（caller 取用）
_chainSplitHostPort() {
    local s="$1"
    _chainParsedHost=""
    _chainParsedPort=""
    if [[ "${s}" == \[* ]]; then
        # IPv6: [2001:db8::1]:443
        _chainParsedHost="${s#[}"
        _chainParsedHost="${_chainParsedHost%%]:*}"
        _chainParsedPort="${s##*]:}"
    else
        # IPv4 / 域名: 1.2.3.4:443
        _chainParsedHost="${s%:*}"
        _chainParsedPort="${s##*:}"
    fi
    [[ -n "${_chainParsedHost}" && -n "${_chainParsedPort}" ]]
}

# 从 query string 中按 key 取 value（POSIX 工具，跨 grep 实现兼容）
# 例：_chainQueryGet "key=A&method=B" "method" → "B"
# Alpine BusyBox grep 没有 -P，旧版 parseChainCode 用 grep -oP 在 Alpine 上失效。
_chainQueryGet() {
    local query="$1" wantKey="$2"
    awk -F= -v k="${wantKey}" 'BEGIN{RS="&"} $1==k {print substr($0, length(k)+2); exit}' <<< "${query}"
}

# _chainTCPProbe HOST PORT [TIMEOUT] → 0=连得上。优先 nc -z，缺 nc 回退 bash /dev/tcp。
# Debian/Ubuntu 最小化镜像不带 netcat，只用 nc 会因 exit 127 把通的链路报成 ❌。
_chainTCPProbe() {
    local host=$1 port=$2 timeoutSec=${3:-5}
    if command -v nc >/dev/null 2>&1; then
        nc -z -w "${timeoutSec}" "${host}" "${port}" >/dev/null 2>&1
        return $?
    fi
    if command -v timeout >/dev/null 2>&1; then
        timeout "${timeoutSec}" bash -c 'exec 3<>"/dev/tcp/$1/$2" && exec 3<&-' _ "${host}" "${port}" >/dev/null 2>&1
        return $?
    fi
    (exec 3<>/dev/tcp/"${host}"/"${port}" && exec 3<&-) >/dev/null 2>&1
}

# 解析配置码 → chainHops (JSON 数组) + chainHopCount。
# V1: chain://ss2022@IP:PORT?key=&method=（IPv4 / [IPv6] / 域名）  V2: chain://v2@BASE64_JSON_ARRAY
# method 严格白名单不接受 silent fallback；base64 上限 64 KiB，跳数上限 8。
parseChainCode() {
    local code=$1

    # 初始化全局变量
    chainHops=""
    chainHopCount=0
    chainExitIP=""
    chainExitPort=""
    chainExitKey=""
    chainExitMethod=""

    # V2 多跳格式
    if [[ "${code}" =~ ^chain://v2@ ]]; then
        local base64Data
        base64Data="${code#chain://v2@}"

        # 体积上限：8 跳 * 200 字节字段 + JSON 包装 远小于 64 KiB
        if [[ ${#base64Data} -gt 65536 ]]; then
            echoContent red " ---> $(t CHAIN_CODE_V2_TOO_BIG)"
            return 1
        fi

        # URL-safe → standard，再补 padding
        local normalized
        if ! normalized=$(_chainNormalizeBase64 "${base64Data}"); then
            echoContent red " ---> $(t CHAIN_CODE_V2_BAD_BASE64)"
            return 1
        fi

        # 解码 Base64
        chainHops=$(echo "${normalized}" | base64 -d 2>/dev/null)
        if [[ -z "${chainHops}" ]] || ! echo "${chainHops}" | jq empty 2>/dev/null; then
            echoContent red " ---> $(t CHAIN_CODE_V2_BAD_JSON)"
            return 1
        fi

        chainHopCount=$(echo "${chainHops}" | jq 'length')
        if [[ "${chainHopCount}" -lt 1 ]]; then
            echoContent red " ---> $(t CHAIN_CODE_NO_HOPS)"
            return 1
        fi
        if [[ "${chainHopCount}" -gt "${CHAIN_MAX_HOPS}" ]]; then
            echoContent red " ---> $(t CHAIN_CODE_TOO_MANY_HOPS "${chainHopCount}" "${CHAIN_MAX_HOPS}")"
            return 1
        fi

        # 逐跳校验：ip/port/method/key 都必须合规，否则拒绝整个配置码
        local i=1
        while [[ $i -le ${chainHopCount} ]]; do
            local hopIP hopPort hopKey hopMethod
            hopIP=$(echo "${chainHops}" | jq -r ".[$((i-1))].ip // empty")
            hopPort=$(echo "${chainHops}" | jq -r ".[$((i-1))].port // empty")
            hopKey=$(echo "${chainHops}" | jq -r ".[$((i-1))].key // empty")
            hopMethod=$(echo "${chainHops}" | jq -r ".[$((i-1))].method // empty")

            if [[ -z "${hopIP}" || -z "${hopPort}" || -z "${hopKey}" || -z "${hopMethod}" ]]; then
                echoContent red " ---> $(t CHAIN_CODE_HOP_MISSING "${i}")"
                return 1
            fi
            # IP/host 校验：允许 IPv4/IPv6 或域名（带 . 的非空字符串）
            if ! isValidIP "${hopIP}" && [[ ! "${hopIP}" =~ ^[A-Za-z0-9.-]+$ ]]; then
                echoContent red " ---> $(t CHAIN_CODE_HOP_BAD_HOST "${i}" "${hopIP}")"
                return 1
            fi
            if ! isValidPort "${hopPort}"; then
                echoContent red " ---> $(t CHAIN_CODE_HOP_BAD_PORT "${i}" "${hopPort}")"
                return 1
            fi
            # method/key 严格白名单 + 长度匹配
            if ! _chainSS2022PasswordOK "${hopMethod}" "${hopKey}"; then
                echoContent red " ---> $(t CHAIN_CODE_HOP_BAD_KEY "${i}")"
                return 1
            fi
            ((i++))
        done
        # 端口写成字符串的码也收，存成数字：出站片段里是字符串的话 sing-box 不认
        chainHops=$(jq -c 'map(.port |= tonumber)' <<<"${chainHops}")

        echoContent green " ---> $(t CHAIN_CODE_V2_OK)"
        echoContent green "  $(t CHAIN_CODE_TOTAL_HOPS "${chainHopCount}")"

        # 显示链路
        i=1
        while [[ $i -le ${chainHopCount} ]]; do
            local hopIP hopPort
            hopIP=$(echo "${chainHops}" | jq -r ".[$((i-1))].ip")
            hopPort=$(echo "${chainHops}" | jq -r ".[$((i-1))].port")
            if [[ $i -eq ${chainHopCount} ]]; then
                echoContent green "  $(t CHAIN_CODE_HOP_EXIT "${i}" "${hopIP}:${hopPort}")"
            else
                echoContent green "  $(t CHAIN_CODE_HOP_RELAY "${i}" "${hopIP}:${hopPort}")"
            fi
            ((i++))
        done

        # 兼容性：设置最后一跳为出口
        chainExitIP=$(echo "${chainHops}" | jq -r '.[-1].ip')
        chainExitPort=$(echo "${chainHops}" | jq -r '.[-1].port')
        chainExitKey=$(echo "${chainHops}" | jq -r '.[-1].key')
        chainExitMethod=$(echo "${chainHops}" | jq -r '.[-1].method')

        return 0
    fi

    # V1 单跳格式
    if [[ "${code}" =~ ^chain://ss2022@ ]]; then
        # 拆 host:port?params
        local hostPart paramPart
        hostPart="${code#chain://ss2022@}"
        if [[ "${hostPart}" == *\?* ]]; then
            paramPart="${hostPart#*\?}"
            hostPart="${hostPart%%\?*}"
        else
            paramPart=""
        fi

        # 处理 IPv4/IPv6 host:port 拆分（IPv6 用 [host]:port）
        if ! _chainSplitHostPort "${hostPart}"; then
            echoContent red " ---> $(t CHAIN_CODE_BAD_HOSTPORT "${hostPart}")"
            return 1
        fi
        chainExitIP="${_chainParsedHost}"
        chainExitPort="${_chainParsedPort}"
        unset _chainParsedHost _chainParsedPort

        # 校验 host
        if ! isValidIP "${chainExitIP}" && [[ ! "${chainExitIP}" =~ ^[A-Za-z0-9.-]+$ ]]; then
            echoContent red " ---> $(t CHAIN_CODE_BAD_HOST "${chainExitIP}")"
            return 1
        fi
        if ! isValidPort "${chainExitPort}"; then
            echoContent red " ---> $(t CHAIN_CODE_BAD_PORT "${chainExitPort}")"
            return 1
        fi

        # 提取 key（POSIX awk 抽取，避免 grep -oP 在 Alpine BusyBox grep 上失效）
        local keyBase64
        keyBase64=$(_chainQueryGet "${paramPart}" "key")
        if [[ -z "${keyBase64}" ]]; then
            echoContent red " ---> $(t CHAIN_CODE_NO_KEY)"
            return 1
        fi

        # URL-safe → standard，再 base64 -d；解码失败拒绝（不再 fallback）
        local normalizedKey
        if ! normalizedKey=$(_chainNormalizeBase64 "${keyBase64}"); then
            echoContent red " ---> $(t CHAIN_CODE_BAD_KEY_ENCODING)"
            return 1
        fi
        chainExitKey=$(echo "${normalizedKey}" | base64 -d 2>/dev/null)
        if [[ -z "${chainExitKey}" ]]; then
            echoContent red " ---> $(t CHAIN_CODE_KEY_DECODE_FAILED)"
            return 1
        fi

        # 提取 method（必填，不再 silent fallback）
        chainExitMethod=$(_chainQueryGet "${paramPart}" "method")
        if [[ -z "${chainExitMethod}" ]]; then
            echoContent red " ---> $(t CHAIN_CODE_NO_METHOD)"
            return 1
        fi

        # method/key 长度联合校验
        if ! _chainSS2022PasswordOK "${chainExitMethod}" "${chainExitKey}"; then
            echoContent red " ---> $(t CHAIN_CODE_BAD_KEY)"
            echoContent red "      $(t CHAIN_CODE_KEY_DETAIL "${chainExitMethod}" "${#chainExitKey}")"
            return 1
        fi

        # 转换为 V2 格式的单跳数组
        chainHops=$(jq -n --arg ip "${chainExitIP}" --argjson port "${chainExitPort}" \
            --arg key "${chainExitKey}" --arg method "${chainExitMethod}" \
            '[{ip: $ip, port: $port, key: $key, method: $method}]')
        chainHopCount=1

        echoContent green " ---> $(t CHAIN_CODE_V1_OK)"
        echoContent green "  $(t CHAIN_CODE_EXIT_IP): ${chainExitIP}"
        echoContent green "  $(t CHAIN_CODE_EXIT_PORT): ${chainExitPort}"
        echoContent green "  $(t CHAIN_METHOD): ${chainExitMethod}"

        return 0
    fi

    echoContent red " ---> $(t CHAIN_CODE_UNSUPPORTED)"
    return 1
}

# chainHopOutbounds HOPS [TAG HOP_PREFIX] → 多跳出站片段：第 i 跳经第 i-1 跳拨出，最后一跳叫 TAG（默认 chain_outbound），
# 前面的叫 HOP_PREFIX+i（默认 chain_hop_）；HOPS 为空时失败。不能用 direct 出站加 detour 当别名：
# sing-box 1.12 起拒绝（`detour` is not supported in direct context），整份配置合并失败
chainHopOutbounds() {
    # 不开 multiplex：复用连接是这台入口上所有人共用的，下一跳是 sing-box 1.14.7 起每条连接有 16 条卡住的上传就占满它的窗口，
    # 所有人的链路都不通。udp_over_tcp 不能省：出口的链式端口只放行 TCP，原生的 SS UDP 过不去
    jq -n --argjson hops "$1" --arg last "${2:-chain_outbound}" --arg prefix "${3:-chain_hop_}" '
        ($hops | length) as $n
        | if $n == 0 then error("no hops") else
            {outbounds: [$hops | to_entries[] | .key as $i | .value as $h
                | {
                    type: "shadowsocks",
                    tag: (if $i == $n - 1 then $last else $prefix + (($i + 1) | tostring) end),
                    server: $h.ip,
                    server_port: $h.port,
                    method: $h.method,
                    password: $h.key,
                    udp_over_tcp: true
                } + (if $i > 0 then {detour: ($prefix + ($i | tostring))} else {} end)]}
        end'
}

# chainRelayRouteJson DOWNSTREAM_HOPS → 中继的 chain_route.json。入口把后面各跳嵌套着拨，发往下一跳本身的连接是入口包好的内层：
# 原样直连给下一跳；再套进下游链会多一层封装，下一跳还得回连自己的公网口（只放行中继或云上不支持回环时链路就断）
chainRelayRouteJson() {
    jq -n --argjson hops "$1" '
        $hops[0] as $next
        | (if ($next.ip | test("^[0-9.]+$") or test(":")) then {ip_cidr: [$next.ip]} else {domain: [$next.ip]} end) as $dest
        | {route: {
            rules: [
                ({inbound: ["chain_inbound"]} + $dest + {port: [$next.port], outbound: "direct"}),
                {inbound: "chain_inbound", action: "sniff", timeout: "1s"},
                {inbound: ["chain_inbound"], outbound: "chain_outbound"}
            ],
            final: "direct",
            default_domain_resolver: "google"
        }}'
}

# 配置中继节点 (Relay)
# 中继节点同时作为上游的"出口"（接收流量）和下游的"入口"（转发流量）
setupChainRelay() {
    if planAction "$(t PLAN_CHAIN_RELAY)"; then return 0; fi
    echoContent skyBlue "\n$(t CHAIN_RELAY_SETUP_TITLE)"
    echoContent red "\n=============================================================="
    # 中继的路由是它自己的一份，入口的出口表与规则会被它整个盖掉
    if [[ -f "${CHAIN_MULTI_INFO}" ]]; then
        echoContent red " ---> $(t CHAIN_RELAY_REFUSED_HAS_ENTRY)"
        return 1
    fi
    echoContent yellow "$(t CHAIN_RELAY_HOW)"
    echoContent yellow "  $(t CHAIN_RELAY_HOW_1)"
    echoContent yellow "  $(t CHAIN_RELAY_HOW_2)\n"

    # 确保 sing-box 已安装
    if ! ensureSingBoxInstalled; then
        return 1
    fi

    # 检查是否已存在链式代理配置
    if [[ -f "${SINGBOX_FRAGMENT_DIR}/chain_inbound.json" ]] || \
       [[ -f "${SINGBOX_FRAGMENT_DIR}/chain_outbound.json" ]]; then
        echoContent yellow "\n$(t CHAIN_EXISTING_FOUND)"
        read -r -p "$(t CHAIN_OVERWRITE_CONFIRM)" confirmOverwrite
        if ! isYesInput "${confirmOverwrite}"; then
            return 0
        fi
    fi

    # 步骤1: 导入下游配置码
    echoContent yellow "$(t CHAIN_RELAY_STEP_1)"
    echoContent yellow "$(t CHAIN_RELAY_PASTE_HINT)"
    echoContent yellow "$(t CHAIN_RELAY_PASTE)"
    read -r -p "$(t CHAIN_CODE):" downstreamCode

    if [[ -z "${downstreamCode}" ]]; then
        echoContent red " ---> $(t CHAIN_CODE_EMPTY)"
        return 1
    fi

    # 解析下游配置码
    if ! parseChainCode "${downstreamCode}"; then
        return 1
    fi
    # 本机这一跳加在下游前面：下游已经满上限，生成的码上游不收
    if (( chainHopCount >= CHAIN_MAX_HOPS )); then
        echoContent red " ---> $(t CHAIN_RELAY_TOO_MANY_HOPS "${chainHopCount}" "${CHAIN_MAX_HOPS}")"
        return 1
    fi

    # chainHops 现在包含下游所有节点

    # 步骤2: 配置本机监听
    echoContent yellow "\n$(t CHAIN_RELAY_STEP_2)"

    local chainPort chainKey publicIP chainMethod="2022-blake3-aes-128-gcm"
    chainPort=$(randomNum 10000 60000)
    echoContent yellow "$(t CHAIN_PORT_PROMPT "${chainPort}")"
    readValidPort "$(t CHAIN_PORT):" chainPort "${chainPort}" || return 1
    portAvailable "${chainPort}" both "$(jq -r '.inbounds[0].listen_port // empty' "${SINGBOX_FRAGMENT_DIR}/chain_inbound.json" 2>/dev/null)" || return 1
    chainKey=$(generateChainKey)
    chainReadPublicIP || return 1
    local allowedIP
    chainReadAllowedIP || return 1

    # 步骤3: 生成配置。下游出站与路由都算出来了才动入站：先换入站的话，后面失败时上游手里的旧密钥已经失效
    echoContent yellow "\n$(t CHAIN_RELAY_STEP_3)"
    local chainOutboundJson relayRouteJson
    if ! chainOutboundJson=$(chainHopOutbounds "${chainHops}") || [[ -z "${chainOutboundJson}" ]]; then
        echoContent red " ---> $(t CHAIN_RELAY_OUTBOUND_FAILED)"
        return 1
    fi
    if ! relayRouteJson=$(chainRelayRouteJson "${chainHops}") || [[ -z "${relayRouteJson}" ]]; then
        echoContent red " ---> $(t CHAIN_RELAY_ROUTE_FAILED)"
        return 1
    fi
    local oldPort oldSource
    oldPort=$(jq -r '.inbounds[0].listen_port // empty' "${SINGBOX_FRAGMENT_DIR}/chain_inbound.json" 2>/dev/null)
    oldSource=$(chainInboundAllowedIP)
    chainSetupBegin || return 1
    chainSetupTrack || return 1
    writeChainInbound "${chainPort}" "${chainMethod}" "${chainKey}" || { chainSetupUndo; return 1; }
    if ! jsonWriteFile "${SINGBOX_FRAGMENT_DIR}/chain_outbound.json" "${chainOutboundJson}" false; then
        echoContent red " ---> $(t CHAIN_RELAY_OUTBOUND_FAILED)"
        chainSetupUndo
        return 1
    fi
    if ! jsonWriteFile "${SINGBOX_FRAGMENT_DIR}/chain_route.json" "${relayRouteJson}" false; then
        echoContent red " ---> $(t CHAIN_RELAY_ROUTE_FAILED)"
        chainSetupUndo
        return 1
    fi

    # 中继状态：配置码按它拼（本机这一跳加下游各跳）
    local __chainRelayInfo
    __chainRelayInfo=$(jq -n --arg ip "${publicIP}" --argjson port "${chainPort}" --arg method "${chainMethod}" --arg key "${chainKey}" \
        --argjson hops "${chainHops}" --argjson total "$((chainHopCount + 1))" --arg allowed "${allowedIP}" \
        '{schema_version: 1, role: "relay", ip: $ip, port: $port, method: $method, password: $key, allowed_ip: $allowed,
          downstream_hops: $hops, total_hops: $total}') || { chainSetupUndo; return 1; }
    writeChainInfoAtomic "${CHAIN_RELAY_INFO}" "${__chainRelayInfo}" || { chainSetupUndo; return 1; }
    rm -f "${CHAIN_EXIT_INFO}" || { chainSetupUndo; return 1; }
    chainSetupStart "${oldPort}" "${oldSource}" "${chainPort}" "${allowedIP}" || return 1
    chainReportPortOpened "${chainPort}" "${allowedIP}"

    echoContent green "\n=============================================================="
    echoContent green "$(t CHAIN_RELAY_SETUP_DONE)"
    echoContent green "=============================================================="
    echoContent yellow "\n$(t CHAIN_RELAY_PATH "${chainHopCount}" "$((chainHopCount + 1))")"
    echoContent green "  $(t CHAIN_RELAY_PATH_SELF "${publicIP}:${chainPort}")"
    chainPrintHops "${chainHops}" green "        "

    showRelayChainCode

    echoContent yellow "\n$(t CHAIN_CODE_KEEP_SECRET)"
}

# chainXrayWired → 0 = Xray 接进了链式。只认出口表的 has_xray（表不在就是没接）：两份片段是它的派生物，
# 读「接没接」的地方都问这里，不看片段在不在；按 jq 的输出判，1.6 对空文件也返回 0
chainXrayWired() {
    [[ -f "${CHAIN_MULTI_INFO}" && "$(jq -r '.has_xray == true' "${CHAIN_MULTI_INFO}")" == true ]]
}

# chainBridgeSync → sing-box 片段 chain_bridge_inbound.json 跟着出口表走：接了就有（Xray 经本机回环 socks 进 sing-box 的桥），没接就删。
# 内容没变不写（jq 那一步没变时不出东西）：每次合并前都调，重写会让没动过的配置看起来比在跑的进程新
chainBridgeSync() {
    local file="${SINGBOX_FRAGMENT_DIR}/chain_bridge_inbound.json" current=/dev/null inbound
    if chainXrayWired; then
        [[ -f "${file}" ]] && current=${file}
        inbound=$(jq -cn --slurpfile old "${current}" --argjson port "${CHAIN_BRIDGE_PORT}" '
            {inbounds: [{type: "socks", tag: "chain_bridge_in", listen: "127.0.0.1", listen_port: $port}]} | select(. != $old[0])') || return 1
        [[ -z "${inbound}" ]] || jsonWriteFile "${file}" "${inbound}" false
    else
        rm -f "${file}"
    fi
}

# ======================= 按账号选出口 =======================
# 映射 accounts {账号名: 出口} 存在入口的状态文件 chain_multi_info.json 里，出口写 sing-box 出站 tag：direct 或出口名；
# 没写的账号走 default_chain。被指定的账号以映射为终态，域名分流只管没指定的

# chainAccountReadState → 打印入口的状态（一行 JSON），这台机器不是入口时打印 {}
# 状态读不懂或映射不合法返回 1：调用方必须中止，跳过映射等于让指定了出口的人静默走默认出口
chainAccountReadState() {
    local file="${CHAIN_MULTI_INFO}" state invalid
    if [[ ! -f "${file}" ]]; then
        echo '{}'
        return 0
    fi
    if ! state=$(jq -ce 'select(type == "object")' "${file}" 2>/dev/null) || [[ -z "${state}" ]]; then
        echoContent red " ---> $(t CHAIN_ACCOUNT_STATE_BAD "${file}")" >&2
        return 1
    fi
    invalid=$(jq -r --argjson base "${CHAIN_BRIDGE_PORT}" --argjson last "${CHAIN_BRIDGE_PORT_LAST}" '
        ([.chains[]? | select(.source != "sni") | .name] + ["direct"]) as $exits
        | ([(.accounts // {})[] | select(. != "direct")] | unique) as $refs
        | ( (.accounts // {}) | to_entries[]
            | select((.key | test("\\A[A-Za-z0-9][A-Za-z0-9._@+-]{0,63}\\z") | not) or ((.value as $v | $exits | index($v)) == null))
            | "\(.key)=\(.value)" ),
          ( .chains[]? | select(.name as $n | $refs | index($n))
            | select((.bridge_port | type) != "number" or .bridge_port <= $base or .bridge_port > $last) | "bridge_port(\(.name))=\(.bridge_port)" ),
          ( [.chains[]?.bridge_port | select(. != null)] | select(length != (unique | length))
            | "bridge_port=\(.)" )' <<<"${state}" 2>&1) || invalid="${invalid:-accounts}"
    if [[ -n "${invalid}" ]]; then
        echoContent red " ---> $(t CHAIN_ACCOUNT_STATE_INVALID "${file}" "$(paste -sd ' ' - <<<"${invalid}")")" >&2
        return 1
    fi
    printf '%s\n' "${state}"
}

# chainAccountBridges STATE → 被映射引用的出口 [{name, port}]（按名字排序）
# 端口是出口自己的 bridge_port，Xray 出站与 sing-box 入站都从这里取
chainAccountBridges() {
    jq -c '([(.accounts // {})[] | select(. != "direct")] | unique) as $refs
        | [.chains[]? | select(.name as $n | $refs | index($n)) | {name, port: .bridge_port}] | sort_by(.name)' <<<"$1"
}

# chainAccountAssignPorts STATE → 给新被引用、还没有 bridge_port 的出口分一个空着的桥端口；分过的出口在就一直留着。
# 端口跟着链路不跟着排序：重载时两个内核先后重启，旧 sing-box 与新 Xray 端口对不上时只会连不上，不会进到别的出口。
# 本机已有进程在听的端口也跳过：sing-box 绑不上是 exit 1，chainAccountSave 的回滚到不了
chainAccountAssignPorts() {
    jq -c --argjson base "${CHAIN_BRIDGE_PORT}" --argjson last "$((TOPO_PAGE_PORT - 1))" \
        --argjson busy "$(listeningPorts tcp | jq -sc .)" '
        if (.chains | type) != "array" then . else
            ([(.accounts // {})[] | select(. != "direct")] | unique) as $refs
            | reduce (.chains | to_entries[] | select((.value.name as $n | $refs | index($n)) and .value.bridge_port == null) | .key) as $i (.;
                (([range($base + 1; $last + 1)] - [.chains[].bridge_port | select(. != null)] - $busy) | first) as $p
                | if $p == null then error("no free bridge port") else .chains[$i].bridge_port = $p end)
        end' <<<"$1"
}

# xrayChainSync → Xray 一侧跟着出口表走：接了就写 chain_proxy 系列出站（指向本机的桥，没变不写），没接就删，再整份生成路由。
# 每次启动前调；出口表一变也要当场调：Xray 被 systemd 自己拉起时没有启动前那一步，盘上的出站与路由必须一直成对。
# 没装 Xray 的机器（只装了 sing-box，或卸掉了而出口表留着）什么都不做
xrayChainSync() {
    local file="${XRAY_CONF_DIR}/chain_outbound.json" current=/dev/null state bridges outbounds
    [[ -f "${XRAY_BIN}" ]] || return 0
    if chainXrayWired; then
        state=$(chainAccountReadState) || return 1
        bridges=$(chainAccountBridges "${state}") || return 1
        [[ -f "${file}" ]] && current=${file}
        # 直连走链式自己的 chain_direct，不跟 z_direct_outbound 的解析策略。它不能排第一，Xray 把第一个出站当默认
        outbounds=$(jq -cn --slurpfile old "${current}" --argjson port "${CHAIN_BRIDGE_PORT}" --argjson bridges "${bridges}" --argjson r "${XRAY_DIRECT_FINAL_RULES}" '
            def socksOut($tag; $p): {tag: $tag, protocol: "socks", settings: {servers: [{address: "127.0.0.1", port: $p}]}};
            {outbounds: ([socksOut("chain_proxy"; $port)] + [$bridges[] | socksOut("chain_proxy_" + .name; .port)]
                + [{tag: "chain_direct", protocol: "freedom", settings: {finalRules: $r}}])} | select(. != $old[0])') || return 1
        if [[ -n "${outbounds}" ]]; then
            jsonWriteFile "${file}" "${outbounds}" false || return 1
        fi
    else
        rm -f "${file}"
    fi
    writeXrayRouting
}

# chainWiringSync → 出口表的 has_xray 变了、表撤了或改回去了之后调：两份片段当场按表落一遍
chainWiringSync() {
    chainBridgeSync || return 1
    xrayChainSync
}

# chainAccountInject MERGED → 把映射写进合并后的 sing-box 配置，规则插在最前：被引用的出口各一条桥（有 Xray 的桥时），
# 再按 users[].name 全名匹配 sing-box 承载的用户（auth_user 只认全名，所以合并时现生成）。返回 1 时合并必须随之失败
chainAccountInject() {
    local merged=$1 state bridges out
    state=$(chainAccountReadState) || return 1
    [[ "${state}" == "{}" ]] && return 0
    bridges=$(chainAccountBridges "${state}") || return 1
    out=$(jq --argjson s "${state}" --argjson bridges "${bridges}" "$(chainExitDefs)"'
        ($s.accounts // {}) as $acc
        | ([$s.chains[]? | {key: .name, value: exitResolver}] | from_entries) as $res
        | def pre($m; $o): (if $res[$o] then [$m + {action: "resolve"} + $res[$o]] else [] end) + [$m + {outbound: $o}];
          .
        | (if ([.inbounds[]? | select(.tag == "chain_bridge_in")] | length) > 0
           then [$bridges[] | {type: "socks", tag: ("chain_acct_in_" + .name), listen: "127.0.0.1", listen_port: .port}]
           else [] end) as $inb
        | ($inb | map(.tag)) as $tags
        | ([.inbounds[]? | .users[]? | (.name // .username // .Username) | select(type == "string" and test("-"))] | unique
           | map(. as $n | {name: $n, out: $acc[$n | sub("-[^-]*$"; "")]}) | map(select(.out != null))) as $hits
        | ((if ($tags | length) > 0
              then [{inbound: $tags, action: "sniff", timeout: "1s"}]
              else [] end)
           + [$inb[] | pre({inbound: [.tag]}; (.tag | ltrimstr("chain_acct_in_")))[]]
           + ($hits | group_by(.out) | map(pre({auth_user: map(.name)}; .[0].out)[]))) as $pre
        | .inbounds = ((.inbounds // []) + $inb)
        | .route.rules = ($pre + (.route.rules // []))
    ' "${merged}") || return 1
    jsonWriteFile "${merged}" "${out}" false
}

# chainAccountApply → 映射或默认出口改过之后：Xray 侧（有的话）重写并过 -test，sing-box 重新合并（注入在合并里，合并自带 check），
# 两边都过了才重载内核。重载里起不来是 exit 1，到不了调用方的回滚，所以配置错误必须在重载之前返回 1
chainAccountApply() {
    if [[ ! -f "${SINGBOX_FRAGMENT_DIR}/01_direct_outbound.json" ]]; then
        singBoxConfigPath="${SINGBOX_FRAGMENT_DIR}/" ensureDirectOutbound || return 1
    fi
    if chainXrayWired; then
        xrayChainSync || return 1
        xrayConfigTest || return 1
    fi
    singBoxMergeConfig || return 1
    reloadCore
}

# chainAccountSave FILE NEW OLD → 写入新状态并生效；没能生效就写回旧状态再生效一次，不留一半新一半旧的路由
chainAccountSave() {
    local file=$1 new=$2 old=$3
    writeChainInfoAtomic "${file}" "${new}" || return 1
    chainAccountApply && return 0
    writeChainInfoAtomic "${file}" "${old}" && chainAccountApply
    echoContent red " ---> $(t CHAIN_ACCOUNT_APPLY_FAILED)"
}

# chainAccountForget NAME → 账号删掉时连映射一起删，否则以后同名新建的账号会继承旧出口；调用方随后要 reloadCore
chainAccountForget() {
    local file="${CHAIN_MULTI_INFO}" state
    [[ -f "${file}" ]] || return 0
    state=$(chainAccountReadState) || return 1
    jq -e --arg n "$1" '(.accounts // {}) | has($n)' <<<"${state}" >/dev/null 2>&1 || return 0
    writeChainInfoAtomic "${file}" "$(jq -c --arg n "$1" 'del(.accounts[$n])' <<<"${state}")" || return 1
    xrayChainSync
}

# accountAllNames → 本机全部账号名（去掉协议后缀，升序去重）：Xray 与 sing-box 两边按注册表找到的入站文件
accountAllNames() {
    local dir id file files=()
    for dir in "${XRAY_CONF_DIR}/" "${SINGBOX_FRAGMENT_DIR}/"; do
        [[ -d "${dir}" ]] || continue
        for id in $(scanInstalledProtocols "${dir}" | tr ',' ' '); do
            file=$(getProtocolConfigPath "${id}" "${dir}")
            [[ -f "${file}" ]] && files+=("${file}")
        done
    done
    ((${#files[@]})) || return 0
    jq -rn '[inputs | .inbounds[]? | (.settings.clients[]?.email, (.users[]? | .name // .username))
        | select(type == "string" and test("-")) | sub("-[^-]*$"; "")] | unique | .[]' "${files[@]}"
}

# chainAccountExitLabel VALUE → 出口的显示名
chainAccountExitLabel() {
    case "$1" in
        direct) t CHAIN_ACCOUNT_DIRECT ;;
        *) printf '%s\n' "$1" ;;
    esac
}

# chainAccountExitMenu → 菜单：给账号指定出口（直连或某个出口），或改回跟随默认
chainAccountExitMenu() {
    local file="${CHAIN_MULTI_INFO}" state names name dflt i pick exitPick target new
    local -a nameList exitList
    if [[ ! -f "${file}" ]]; then
        echoContent red " ---> $(t CHAIN_ACCOUNT_NOT_ENTRY)"
        return 1
    fi
    state=$(chainAccountReadState) || return 1
    # 配链路时还没装 Xray 协议的话，Xray 一侧根本没接进链路，映射对 Xray 账号不起作用
    if xrayChainUnwired; then
        echoContent red " ---> $(t CHAIN_ACCOUNT_XRAY_UNWIRED)"
        return 1
    fi
    if ! names=$(accountAllNames); then
        echoContent red " ---> $(t CHAIN_ACCOUNT_LIST_FAILED)"
        return 1
    fi
    # 拼车停用中的成员不在入站里、accountAllNames 看不到，恢复后照样按映射走，所以从拼车状态里补上
    mapfile -t nameList < <({ printf '%s\n' "${names}"; jq -r '(.accounts // {}) | keys[]' <<<"${state}"
        carpoolReadState 2>/dev/null | jq -r 'select(.enabled == true) | .members | keys[]'; } | grep -v '^$' | sort -u)
    dflt=$(jq -r '.default_chain // "direct"' <<<"${state}")

    echoContent skyBlue "\n$(t CHAIN_ACCOUNT_TITLE)"
    echoContent red "=============================================================="
    echoContent yellow "$(t CHAIN_ACCOUNT_DEFAULT_LINE_MULTI "$(chainAccountExitLabel "${dflt}")")"
    echoContent yellow "$(t CHAIN_ACCOUNT_STRICT_HINT)\n"
    for i in "${!nameList[@]}"; do
        target=$(jq -r --arg n "${nameList[$i]}" '.accounts[$n]? // empty' <<<"${state}")
        echoContent yellow "  $((i + 1)). ${nameList[$i]} → $(if [[ -n "${target}" ]]; then chainAccountExitLabel "${target}"; else t CHAIN_ACCOUNT_FOLLOW_DEFAULT; fi)"
    done
    echoContent yellow "  0. $(t CHAIN_ACCOUNT_SET_DEFAULT)"
    read -r -p "$(t PROMPT_SELECT):" pick

    if [[ "${pick}" == "0" ]]; then
        setDefaultChain
        return $?
    fi

    if [[ ! "${pick}" =~ ^[1-9][0-9]*$ ]] || ((pick > ${#nameList[@]})); then
        echoContent red " ---> $(t INVALID_SELECTION)"
        return 1
    fi
    name=${nameList[$((pick - 1))]}
    exitList=("" direct)
    mapfile -t -O 2 exitList < <(jq -r '.chains[]? | select(.source != "sni") | .name' <<<"${state}")
    echoContent yellow "\n$(t CHAIN_ACCOUNT_PICK_EXIT "${name}")"
    echoContent yellow "  1. $(t CHAIN_ACCOUNT_FOLLOW_DEFAULT)"
    for i in "${!exitList[@]}"; do
        ((i == 0)) && continue
        echoContent yellow "  $((i + 1)). $(chainAccountExitLabel "${exitList[$i]}")"
    done
    read -r -p "$(t PROMPT_SELECT):" exitPick
    if [[ ! "${exitPick}" =~ ^[1-9][0-9]*$ ]] || ((exitPick > ${#exitList[@]})); then
        echoContent red " ---> $(t INVALID_SELECTION)"
        return 1
    fi
    target=${exitList[$((exitPick - 1))]}
    if [[ -z "${target}" ]]; then
        new=$(jq -c --arg n "${name}" 'del(.accounts[$n])' <<<"${state}") || return 1
    else
        new=$(jq -c --arg n "${name}" --arg v "${target}" '.accounts[$n] = $v' <<<"${state}") || return 1
    fi
    if ! new=$(chainAccountAssignPorts "${new}"); then
        echoContent red " ---> $(t CHAIN_ACCOUNT_NO_BRIDGE_PORT "${CHAIN_BRIDGE_PORT}" "${CHAIN_BRIDGE_PORT_LAST}")"
        return 1
    fi
    chainAccountSave "${file}" "${new}" "${state}" || return 1
    echoContent green " ---> $(t CHAIN_ACCOUNT_SAVED "${name}" "$(if [[ -n "${target}" ]]; then chainAccountExitLabel "${target}"; else t CHAIN_ACCOUNT_FOLLOW_DEFAULT; fi)")"
}

# 查看链路状态
showChainStatus() {
    echoContent skyBlue "\n$(t CHAIN_STATUS_TITLE)"
    echoContent red "\n=============================================================="

    # 有出口表先显示它；本机同时是出口节点时接着显示出口节点自己的端口、来源限制与配置码
    if [[ -f "${CHAIN_MULTI_INFO}" ]]; then
        showMultiChainStatus
        chainIsExitMachine || return 0
    fi

    # 出口与中继的框只差末尾一段：中继写总跳数并列出下游
    local infoFile role allowed status
    if [[ -f "${CHAIN_EXIT_INFO}" ]]; then
        infoFile="${CHAIN_EXIT_INFO}"
        role="$(t CHAIN_ROLE_EXIT)"
    elif [[ -f "${CHAIN_RELAY_INFO}" ]]; then
        infoFile="${CHAIN_RELAY_INFO}"
        role="$(t CHAIN_ROLE_RELAY)"
    else
        echoContent yellow "$(t CHAIN_NOTHING_CONFIGURED)"
        echoContent yellow "$(t CHAIN_USE_WIZARD "$(t CHAIN_MENU_WIZARD)")"
        return 0
    fi
    allowed=$(chainInboundAllowedIP)
    status="❌ $(t CHAIN_STATUS_STOPPED)"
    if singBoxDaemonRunning; then
        status="✅ $(t CHAIN_STATUS_RUNNING)"
    fi

    echoContent green "╔══════════════════════════════════════════════════════════════╗"
    echoContent green "║  $(t CHAIN_STATUS_BOX_CHAIN)"
    echoContent green "╠══════════════════════════════════════════════════════════════╣"
    echoContent yellow "  $(t CHAIN_STATUS_ROLE): ${role}"
    echoContent yellow "  $(t CHAIN_STATUS_LISTEN_PORT): $(jq -r '.port' "${infoFile}")"
    echoContent yellow "  $(t CHAIN_STATUS_LOCAL_IP): $(jq -r '.ip' "${infoFile}")"
    echoContent yellow "  $(t CHAIN_STATUS_ALLOWED): ${allowed:-$(t CHAIN_STATUS_ALLOW_ALL)}"
    echoContent yellow "  $(t CHAIN_STATUS_RUN): ${status}"
    if [[ "${infoFile}" == "${CHAIN_RELAY_INFO}" ]]; then
        echoContent green "╠══════════════════════════════════════════════════════════════╣"
        echoContent yellow "  $(t CHAIN_STATUS_TOTAL_HOPS): $(jq -r '.total_hops' "${infoFile}")"
        echoContent yellow "  $(t CHAIN_STATUS_DOWNSTREAM):"
        chainPrintHops "$(jq -c '.downstream_hops' "${infoFile}")" yellow "    "
    fi
    echoContent green "╚══════════════════════════════════════════════════════════════╝"

    if [[ "${infoFile}" == "${CHAIN_EXIT_INFO}" ]]; then
        showExistingChainCode
    else
        showRelayChainCode
    fi
}

# 显示中继节点配置码
showRelayChainCode() {
    if [[ ! -f "${CHAIN_RELAY_INFO}" ]]; then
        echoContent red " ---> $(t CHAIN_RELAY_INFO_MISSING)"
        return 1
    fi

    echoContent yellow "\n$(t CHAIN_RELAY_CODE_TITLE)\n"
    echoContent skyBlue "$(chainRelayCode)"
}

# singBoxProbeExitIP OUTBOUNDS_JSON TAG → 经 TAG 这个出站真取一次出口 IP，打到 stdout；取不到返回 1。
# 端口通不等于链路通（密钥错、出口限源照样连得上），所以要真走一趟。只起一次性的 tools fetch，不碰在跑的 sing-box；
# TAG 的 detour 要在 OUTBOUNDS_JSON 里。带凭据的临时配置用完即删
singBoxProbeExitIP() {
    local probeConf outIP rc
    probeConf=$(mktemp) || return 1
    chmod 600 "${probeConf}"
    if ! jq -n --argjson obs "$1" '($obs | if type == "array" then {outbounds: .} else . end) as $f
            | {log: {level: "error"}, dns: {servers: [{type: "local", tag: "local"}]}, outbounds: [$f.outbounds[]? | del(.domain_resolver)],
               endpoints: ($f.endpoints // []), route: {default_domain_resolver: "local"}}' >"${probeConf}" 2>/dev/null; then
        rm -f "${probeConf}"
        return 1
    fi
    if jq -e '(.endpoints | length) > 0' "${probeConf}" >/dev/null 2>&1; then
        outIP=$(singBoxProbeEndpointIP "${probeConf}" "$2")
        rc=$?
    else
        # tools fetch 只要拿到响应就退出 0（不看状态码），握手或认证失败才非零；没有超时，靠 timeout 兜住
        outIP=$(timeout 15 "${SINGBOX_BIN}" tools fetch -c "${probeConf}" -o "$2" https://api.ipify.org 2>/dev/null)
        rc=$?
    fi
    rm -f "${probeConf}"
    [[ ${rc} -eq 0 && "${outIP}" =~ ^[0-9a-fA-F.:]+$ ]] || return 1
    printf '%s\n' "${outIP}"
}

# singBoxProbeEndpointIP CONF TAG → 出口是 endpoint（WARP 的 WireGuard）时的取法：握手完成前 tools fetch 直接报未就绪，
# 所以起一个只听本机的临时实例，经它取，隔 2 秒试一次、最多 8 次（握手包丢了要等 5 秒重发）。临时配置带私钥，只让 root 读
singBoxProbeEndpointIP() {
    local conf=$1 port pid outIP="" i
    port=$(randomNum 20000 60000)
    if ! (umask 077 && jq --argjson p "${port}" --arg tag "$2" '.inbounds = [{type: "mixed", tag: "probe", listen: "127.0.0.1", listen_port: $p}]
            | .route.final = $tag' "${conf}" >"${conf}.run"); then
        rm -f "${conf}.run"
        return 1
    fi
    "${SINGBOX_BIN}" run -c "${conf}.run" >/dev/null 2>&1 &
    pid=$!
    for i in 1 2 3 4 5 6 7 8; do
        sleep 2
        outIP=$(curl -s --max-time 5 -x "socks5h://127.0.0.1:${port}" https://api.ipify.org 2>/dev/null)
        [[ -n "${outIP}" ]] && break
    done
    kill "${pid}" 2>/dev/null
    wait "${pid}" 2>/dev/null
    rm -f "${conf}.run"
    printf '%s\n' "${outIP}"
}

# 测试链路连通性
testChainConnection() {
    # 检测多链路模式，使用专用测试函数
    if [[ -f "${CHAIN_MULTI_INFO}" ]]; then
        testMultiChainConnection
        return $?
    fi

    echoContent skyBlue "\n$(t CHAIN_MENU_TEST)"
    echoContent red "\n=============================================================="

    # 确定节点角色并获取首跳信息
    local firstHopIP=""
    local firstHopPort=""
    local role=""

    if [[ -f "${CHAIN_RELAY_INFO}" ]]; then
        role="relay"
        # 中继节点获取下游第一跳
        firstHopIP=$(jq -r '.downstream_hops[0].ip' ${CHAIN_RELAY_INFO})
        firstHopPort=$(jq -r '.downstream_hops[0].port' ${CHAIN_RELAY_INFO})

    elif [[ -f "${CHAIN_EXIT_INFO}" ]]; then
        role="exit"
        echoContent yellow "$(t CHAIN_TEST_ON_EXIT)"
        echoContent yellow "$(t CHAIN_TEST_ON_EXIT_HINT)"

        # 测试出口节点自身网络
        echoContent yellow "\n$(t CHAIN_TEST_EXIT_NET)"
        local testIP
        testIP=$(curl -s --connect-timeout 5 https://api.ipify.org 2>/dev/null)
        if [[ -n "${testIP}" ]]; then
            echoContent green "✅ $(t CHAIN_TEST_EXIT_NET_OK)"
            echoContent green "   $(t CHAIN_CODE_EXIT_IP): ${testIP}"
        else
            echoContent red "❌ $(t CHAIN_TEST_EXIT_NET_FAIL)"
        fi
        return 0
    else
        echoContent red " ---> $(t CHAIN_NOTHING_CONFIGURED)"
        return 1
    fi

    echoContent yellow "$(t CHAIN_TEST_FIRST_HOP "${firstHopIP}:${firstHopPort}")\n"

    # 测试1: TCP端口连通性 (到第一跳)
    echoContent yellow "$(t CHAIN_TEST_STEP_TCP)"
    if _chainTCPProbe "${firstHopIP}" "${firstHopPort}" 5; then
        echoContent green "  ✅ $(t CHAIN_TEST_TCP_OK "${firstHopIP}:${firstHopPort}")"
    else
        echoContent red "  ❌ $(t CHAIN_TEST_TCP_FAIL)"
        echoContent red "  $(t CHAIN_TEST_CHECK)"
        echoContent red "  $(t CHAIN_TEST_TCP_CHECK_1 "${firstHopPort}")"
        echoContent red "  $(t CHAIN_TEST_TCP_CHECK_2)"
        echoContent red "  $(t CHAIN_TEST_TCP_CHECK_3)"
        return 1
    fi

    # 测试2 走链路访问外网：必须经 chain_outbound.json 里的出站取，直 curl 量到的是本机直连出口，会假阳性
    echoContent yellow "$(t CHAIN_TEST_STEP_FORWARD)"

    # 检查 sing-box 是否运行
    if ! singBoxDaemonRunning; then
        echoContent red "  ❌ $(t CHAIN_TEST_SINGBOX_DOWN)"
        return 1
    fi

    local outIP startTime took
    startTime=$(date +%s%N)
    if outIP=$(singBoxProbeExitIP "$(jq -c '.outbounds' "${SINGBOX_FRAGMENT_DIR}/chain_outbound.json" 2>/dev/null)" chain_outbound); then
        took=$(( ($(date +%s%N) - startTime) / 1000000 ))
        echoContent green "  ✅ $(t CHAIN_TEST_FORWARD_OK)"
        echoContent green "  $(t CHAIN_TEST_PROBE_OK "${outIP}" "${took}")"
    else
        echoContent red "  ❌ $(t CHAIN_TEST_FORWARD_FAIL)"
        echoContent red "  $(t CHAIN_TEST_FORWARD_CHECK)"
        return 1
    fi

    echoContent green "\n=============================================================="
    echoContent green "$(t CHAIN_TEST_PASSED)"
    echoContent green "=============================================================="
}

# 高级设置
chainProxyAdvanced() {
    # 有出口表时进它的菜单；传 role 是从那个菜单回来看出口节点自己的设置
    if [[ -f "${CHAIN_MULTI_INFO}" && "${1:-}" != "role" ]]; then
        multiChainAdvancedMenu
        return $?
    fi

    echoContent skyBlue "\n$(t CHAIN_ROLE_ADV_TITLE)"
    echoContent red "\n=============================================================="

    echoContent yellow "1.$(t CHAIN_ROLE_ADV_CODE)"
    echoContent yellow "2.$(t CHAIN_ROLE_ADV_KEY)"
    echoContent yellow "3.$(t CHAIN_ROLE_ADV_PORT)"
    echoContent yellow "4.$(t CHAIN_ADV_DETAIL)"

    read -r -p "$(t PROMPT_SELECT):" selectType

    case ${selectType} in
    1)
        if [[ -f "${CHAIN_EXIT_INFO}" ]]; then
            showExistingChainCode
        elif [[ -f "${CHAIN_RELAY_INFO}" ]]; then
            showRelayChainCode
        else
            echoContent red " ---> $(t CHAIN_NOT_EXIT_OR_RELAY)"
        fi
        ;;
    2)
        updateChainKey
        ;;
    3)
        updateChainPort
        ;;
    4)
        showChainDetailConfig
        ;;
    esac
}

# 更新密钥
updateChainKey() {
    echoContent yellow "\n$(t CHAIN_KEY_UPDATE_TITLE)"

    if [[ -f "${CHAIN_EXIT_INFO}" ]]; then
        # 出口节点：旧密钥一换就失效，接在上面的入口立刻断，先问
        local answer
        echoContent yellow " ---> $(t CHAIN_KEY_UPDATE_WARN)"
        read -r -p "$(t CHAIN_KEY_UPDATE_CONFIRM)" answer
        if ! isYesInput "${answer}"; then
            echoContent yellow " ---> $(t CANCELLED)"
            return 0
        fi
        local newKey port source inbound="${SINGBOX_FRAGMENT_DIR}/chain_inbound.json"
        newKey=$(generateChainKey) || return 1
        port=$(jq -er '.port' "${CHAIN_EXIT_INFO}") || return 1
        source=$(chainInboundAllowedIP) || return 1
        chainSetupBegin || return 1
        chainSetupTrack "${inbound}" "${CHAIN_EXIT_INFO}" || return 1
        if ! chainFileModify "${inbound}" '.inbounds[0].password = $key' --arg key "${newKey}" \
            || ! chainFileModify "${CHAIN_EXIT_INFO}" '.password = $key' --arg key "${newKey}"; then
            chainSetupUndo
            return 1
        fi
        if ! chainSetupStart "${port}" "${source}" "${port}" "${source}"; then
            echoContent red " ---> $(t CHAIN_KEY_UPDATE_FAILED)"
            return 1
        fi

        echoContent green " ---> $(t CHAIN_KEY_UPDATED)"
        echoContent yellow "\n$(t CHAIN_NEW_CODE):\n"
        echoContent skyBlue "$(chainExitCode)"
        echoContent yellow "\n$(t CHAIN_UPDATE_ENTRY_HINT)"

    elif [[ -f "${CHAIN_RELAY_INFO}" ]]; then
        echoContent yellow " ---> $(t CHAIN_KEY_UPDATE_RELAY)"
    else
        echoContent red " ---> $(t CHAIN_NOT_CONFIGURED)"
    fi
}

# 更新端口
updateChainPort() {
    echoContent yellow "\n$(t CHAIN_PORT_UPDATE_TITLE)"

    local infoFile=""
    if [[ -f "${CHAIN_EXIT_INFO}" ]]; then
        infoFile="${CHAIN_EXIT_INFO}"
    elif [[ -f "${CHAIN_RELAY_INFO}" ]]; then
        infoFile="${CHAIN_RELAY_INFO}"
    else
        echoContent red " ---> $(t CHAIN_PORT_UPDATE_ROLE_ONLY)"
        return 1
    fi

    local oldPort newPort allowedIP
    oldPort=$(jq -r '.port' "${infoFile}")
    # 来源限制跟着端口走
    allowedIP=$(chainInboundAllowedIP) || return 1

    readValidPort "$(t CHAIN_PORT_NEW_PROMPT "${oldPort}")" newPort "${oldPort}" || return 1
    portAvailable "${newPort}" both "${oldPort}" || return 1
    # 端口没变、sing-box 也在听它才不用动：上次改到这个端口没起来时状态里已是它，照常合并、重载
    if [[ "${newPort}" == "${oldPort}" ]] && singBoxDaemonRunning && portListed "${newPort}" "$(listeningPorts tcp)"; then
        (allowPort "${newPort}" tcp "${allowedIP}")
        return $?
    fi

    local inbound="${SINGBOX_FRAGMENT_DIR}/chain_inbound.json"
    chainSetupBegin || return 1
    if ! chainSetupAllow "${oldPort}" "${allowedIP}" "${newPort}" "${allowedIP}"; then
        chainSetupUndo
        return 1
    fi
    chainSetupTrack "${inbound}" "${infoFile}" || return 1
    if ! chainFileModify "${inbound}" '.inbounds[0].listen_port = $port' --argjson port "${newPort}" \
        || ! chainFileModify "${infoFile}" '.port = $port' --argjson port "${newPort}" || ! singBoxMergeConfig; then
        chainSetupUndo
        return 1
    fi
    chainSetupRecovery+=(reloadCore)
    if ! (reloadCore); then
        chainSetupUndo
        echoContent yellow " ---> $(t CHAIN_PORT_UPDATE_REVERTED "${newPort}" "${oldPort}")"
        return 1
    fi
    chainSetupCommit || return 1
    [[ "${newPort}" == "${oldPort}" ]] || chainReleasePort "${oldPort}" "${allowedIP}" "${newPort}"

    echoContent green " ---> $(t CHAIN_PORT_UPDATED "${newPort}")"

    # 显示相应的配置码
    if [[ "${infoFile}" == *"exit"* ]]; then
        showExistingChainCode
    else
        showRelayChainCode
    fi
    echoContent yellow "\n$(t CHAIN_UPDATE_UPSTREAM_HINT)"
}

# 显示详细配置
showChainDetailConfig() {
    echoContent skyBlue "\n$(t CHAIN_DETAIL_TITLE)"
    echoContent red "\n=============================================================="

    if [[ -f "${SINGBOX_FRAGMENT_DIR}/chain_inbound.json" ]]; then
        echoContent yellow "\n$(t CHAIN_DETAIL_INBOUND chain_inbound.json)"
        jq . ${SINGBOX_FRAGMENT_DIR}/chain_inbound.json
    fi

    if [[ -f "${SINGBOX_FRAGMENT_DIR}/chain_outbound.json" ]]; then
        echoContent yellow "\n$(t CHAIN_DETAIL_OUTBOUND chain_outbound.json)"
        jq . ${SINGBOX_FRAGMENT_DIR}/chain_outbound.json
    fi

    if [[ -f "${SINGBOX_FRAGMENT_DIR}/chain_route.json" ]]; then
        echoContent yellow "\n$(t CHAIN_DETAIL_ROUTE chain_route.json)"
        jq . ${SINGBOX_FRAGMENT_DIR}/chain_route.json
    fi
}

# xrayChainUnwire → 出口表撤掉之后调：两份片段按表落一遍，Xray 原来接着（盘上还有它的出站）才重启
xrayChainUnwire() {
    local restart=
    [[ -f "${XRAY_CONF_DIR}/chain_outbound.json" ]] && restart=1
    chainWiringSync || return 1
    [[ -n "${restart}" ]] || return 0
    echoContent yellow " ---> $(t CHAIN_REMOVE_XRAY_DONE)"
    restartXray
}

# 卸载链式与分流
removeChainProxy() {
    echoContent skyBlue "\n$(t CHAIN_MENU_UNINSTALL)"
    echoContent red "\n=============================================================="

    local isMultiChain=false

    if [[ -f "${CHAIN_MULTI_INFO}" ]]; then
        isMultiChain=true
        local chainCount
        chainCount=$(jq -r '.chains | length' ${CHAIN_MULTI_INFO} 2>/dev/null || echo "0")
        echoContent yellow "\n$(t CHAIN_REMOVE_ROLE_ENTRY "${chainCount}")"
    elif [[ -f "${CHAIN_RELAY_INFO}" ]]; then
        echoContent yellow "\n$(t CHAIN_REMOVE_ROLE_RELAY)"
    elif [[ -f "${CHAIN_EXIT_INFO}" ]]; then
        echoContent yellow "\n$(t CHAIN_REMOVE_ROLE_EXIT)"
    elif [[ -f "${CHAIN_ENTRY_INFO}" ]]; then
        echoContent yellow "\n$(t CHAIN_REMOVE_ROLE_OLD_ENTRY)"
    elif [[ -f "${XRAY_CONF_DIR}/chain_outbound.json" ]]; then
        # 出口表不在了、Xray 还接着桥（配到一半放弃留下的）：照样能卸，拆线在下面
        echoContent yellow "\n$(t CHAIN_REMOVE_ROLE_ENTRY 0)"
    else
        echoContent yellow "\n$(t CHAIN_NOTHING_CONFIGURED)"
        return 0
    fi

    read -r -p "$(t CHAIN_REMOVE_CONFIRM)" confirmRemove
    if ! isYesInput "${confirmRemove}"; then
        return 0
    fi

    # 出口 / 中继入站的端口与来源限制先记下，片段与状态删掉、内核重载之后收回它的放行
    local chainPort chainSource
    chainPort=$(jq -r '.inbounds[0].listen_port // empty' "${SINGBOX_FRAGMENT_DIR}/chain_inbound.json" 2>/dev/null)
    chainSource=$(chainInboundAllowedIP)

    # 出口 / 中继的片段、各角色的状态文件（含旧版入口留下的 chain_entry_info.json）
    rm -f ${SINGBOX_FRAGMENT_DIR}/chain_inbound.json
    rm -f ${SINGBOX_FRAGMENT_DIR}/chain_outbound.json
    rm -f ${SINGBOX_FRAGMENT_DIR}/chain_route.json
    rm -f ${CHAIN_EXIT_INFO}
    rm -f ${CHAIN_ENTRY_INFO}
    rm -f ${CHAIN_RELAY_INFO}

    # 删除外部节点单链路配置（兼容旧配置）
    rm -f ${SINGBOX_FRAGMENT_DIR}/external_outbound.json
    rm -f ${SINGBOX_FRAGMENT_DIR}/external_route.json
    rm -f ${SINGBOX_CONF_DIR}/external_entry_info.json

    # 01_direct_outbound.json 不能删（共享基础出站），但旧 chain 装的 domain_strategy 会让
    # 1.14 启动 FATAL——调 ensureDirectOutbound 重写为最小形态，剥掉 legacy 字段。
    if [[ -f "${SINGBOX_FRAGMENT_DIR}/01_direct_outbound.json" ]] && declare -F ensureDirectOutbound >/dev/null 2>&1; then
        ensureDirectOutbound
    fi

    # 01_dns.json 是 chain 路由的 default_domain_resolver 依赖（grep 全文只有 chain 代码引用），
    # 非 chain 配置不需要。删除避免残留；下次安装 chain 时 ensureSingBoxInstalled 会重建。
    rm -f ${SINGBOX_FRAGMENT_DIR}/01_dns.json

    # 删除 sing-box 配置文件 - 多链路模式
    if [[ "${isMultiChain}" == "true" ]]; then
        # 删除所有链路出站配置文件
        rm -f ${SINGBOX_FRAGMENT_DIR}/chain_outbound_*.json 2>/dev/null
        # 删除多链路路由配置
        rm -f ${SINGBOX_FRAGMENT_DIR}/chain_multi_route.json 2>/dev/null
        # 删除多链路信息文件
        rm -f "${CHAIN_MULTI_INFO}"
        echoContent yellow " ---> $(t CHAIN_REMOVE_TABLE_DONE)"
    fi

    xrayChainUnwire

    # 重新合并 sing-box 配置
    # 卸载语义：清理动作已完成（链式相关片段都已 rm），merge 失败说明还有别的片段问题，
    # 但用户的主目标"移除链式代理"已经达到，只警告不 return 1。
    if ! singBoxMergeConfig; then
        echoContent yellow " ---> $(t CHAIN_REMOVE_MERGE_WARN)"
    fi
    reloadCore
    if [[ -n "${chainPort}" ]]; then
        chainReleasePort "${chainPort}" "${chainSource}"
    fi

    echoContent green " ---> $(t CHAIN_REMOVE_DONE)"
}

# migrateChainEntryState → 旧版的单链路 / 多跳 / 外部节点唯一出口入口（chain_entry_info.json）转成只有一条出口 chain_1 的入口状态，
# 默认出口与账号映射照搬；按协议分流已下线，开着它的改成全部走这条出口。真转了就置 chainEntryMigrated=true，调用方要让两个内核
# 一起重启：只重启一个时另一个还按旧路由送流量，指定走链路的账号会落到默认出口（可能是本机直连）
migrateChainEntryState() {
    local old mode name=chain_1 hops entry="" fragment="" state nodeId
    [[ -f "${CHAIN_ENTRY_INFO}" ]] || return 0
    # 新状态里有出口是上次转到一半：路由重新生成、收掉旧文件。一个出口都没有的是迁移失败后进向导、没配成留下的空表，
    # 当它不在、照常转换：不然旧入口连同钉住的账号被一起删掉
    if [[ -f "${CHAIN_MULTI_INFO}" ]] && ! jq -e '.chains | length == 0' "${CHAIN_MULTI_INFO}" >/dev/null 2>&1; then
        generateMultiChainRouteConfig || return 1
        rm -f "${CHAIN_ENTRY_INFO}" "${SINGBOX_FRAGMENT_DIR}/chain_outbound.json"
        chainEntryMigrated=true
        return 0
    fi
    if ! old=$(jq -ce 'select(type == "object")' "${CHAIN_ENTRY_INFO}" 2>/dev/null) || [[ -z "${old}" ]]; then
        echoContent red " ---> $(t CHAIN_ACCOUNT_STATE_BAD "${CHAIN_ENTRY_INFO}")"
        return 1
    fi
    mode=$(jq -r '.mode // "single_hop"' <<<"${old}")
    if [[ "${mode}" == "external_single" ]]; then
        nodeId=$(jq -r '.external_node_id // ""' <<<"${old}")
        if fragment=$(generateExternalOutboundConfig "${nodeId}" "${name}") && [[ -n "${fragment}" ]]; then
            fragment=$(jq -cn --argjson ob "${fragment}" '{outbounds: [$ob]}')
            entry=$(jq -c --arg name "${name}" --arg id "${nodeId}" \
                '{name: $name, ip: .server, port: .server_port, source: "external", external_node_id: $id, external_type: .type}' <<<"$(getExternalNodeById "${nodeId}")")
        fi
    else
        hops=$(jq -c 'if .mode == "multi_hop" then .hops else [{ip: .exit_ip, port: .exit_port, key: .password, method}] end' <<<"${old}")
        fragment=$(chainHopOutbounds "${hops}" "${name}" "${name}-hop-" 2>/dev/null)
        entry=$(jq -c --arg name "${name}" '.[-1] | {name: $name, ip, port, method, password: .key}' <<<"${hops}" 2>/dev/null)
    fi
    if [[ -z "${fragment}" || -z "${entry}" ]]; then
        echoContent red " ---> $(t CHAIN_ENTRY_MIGRATE_FAILED "${CHAIN_ENTRY_INFO}")"
        return 1
    fi
    # 旧状态里没有 has_xray 的（外部节点单出口）当时接没接只有 Xray 侧的文件记着，转换时照它定
    state=$(jq -c --argjson e "${entry}" --argjson bridge "${CHAIN_BRIDGE_PORT}" \
        --argjson xray "$([[ -f "${XRAY_CONF_DIR}/chain_outbound.json" ]] && echo true || echo false)" '
        (if .default_chain == "direct" and .protocol_routing.enabled != true then "direct" else $e.name end) as $dflt
        | {schema_version: 1, role: "entry", mode: "multi_chain", chains: [$e], rules: [], default_chain: $dflt,
           bridge_port: $bridge, has_xray: (.has_xray // $xray), accounts: ((.accounts // {}) | map_values(if . == "direct" then . else $e.name end))}' <<<"${old}") || return 1
    if ! state=$(chainAccountAssignPorts "${state}"); then
        echoContent red " ---> $(t CHAIN_ACCOUNT_NO_BRIDGE_PORT "${CHAIN_BRIDGE_PORT}" "${CHAIN_BRIDGE_PORT_LAST}")"
        return 1
    fi
    jsonWriteFile "${SINGBOX_FRAGMENT_DIR}/chain_outbound_${name}.json" "${fragment}" false || return 1
    if ! writeChainInfoAtomic "${CHAIN_MULTI_INFO}" "${state}"; then
        rm -f "${SINGBOX_FRAGMENT_DIR}/chain_outbound_${name}.json"
        return 1
    fi
    # 路由生成不出来就留着旧状态返回 1：下次启动走上面「转到一半」那支接着做
    generateMultiChainRouteConfig || return 1
    rm -f "${CHAIN_ENTRY_INFO}" "${SINGBOX_FRAGMENT_DIR}/chain_outbound.json"
    chainEntryMigrated=true
    echoContent yellow " ---> $(t CHAIN_ENTRY_MIGRATED "${name}")"
    if jq -e '.protocol_routing.enabled == true' <<<"${old}" >/dev/null 2>&1; then
        echoContent yellow " ---> $(t CHAIN_ENTRY_MIGRATED_PROTOCOL_ROUTING "${name}")"
    fi
}

# ======================= 多链路分流功能 =======================

# multiChainRuleSetUrl TAG → geosite-* / geoip-* 规则集在 MetaCubeX/meta-rules-dat 的下载地址，写配置与预检都从这里取同一个地址
multiChainRuleSetUrl() {
    case "$1" in
        geosite-*) echo "https://raw.githubusercontent.com/MetaCubeX/meta-rules-dat/sing/geo/geosite/${1#geosite-}.srs" ;;
        geoip-*) echo "https://raw.githubusercontent.com/MetaCubeX/meta-rules-dat/sing/geo/geoip/${1#geoip-}.srs" ;;
        *) return 1 ;;
    esac
}

# multiChainRuleSetDef TAG → 这个远程规则集的定义（一行 JSON），链式路由与屏蔽大陆网站都用它
multiChainRuleSetDef() {
    local url
    url=$(multiChainRuleSetUrl "$1") || return 1
    jq -cn --arg tag "$1" --arg url "${url}" '{tag: $tag, type: "remote", format: "binary", url: $url, http_client: "rule_set_http", update_interval: "1d"}'
}

# multiChainRuleSetsAvailable TAG... → 逐个 HEAD 一遍，404 或连不上都打红返回 1：sing-box 起步时有一个远程规则集下载不到就整个退出
multiChainRuleSetsAvailable() {
    local tag code
    for tag in "$@"; do
        code=$(multiChainRuleSetStatus "${tag}") || return 1
        case "${code}" in
            200) ;;
            404)
                echoContent red " ---> $(t CHAIN_RULESET_MISSING "${tag}")"
                return 1
                ;;
            *)
                echoContent red " ---> $(t CHAIN_RULESET_UNREACHABLE "${tag}" "${code}")"
                return 1
                ;;
        esac
    done
}

# multiChainRuleSetStatus TAG → HEAD 一次规则集的下载地址，打印 HTTP 状态码，连不上是 000
multiChainRuleSetStatus() {
    local url code
    url=$(multiChainRuleSetUrl "$1") || return 1
    code=$(curl -sI -o /dev/null -w '%{http_code}' --max-time 10 "${url}" 2>/dev/null)
    echo "${code:-000}"
}

# 预设规则集定义
# 返回预设规则对应的 geosite 规则集名称
getPresetRulesets() {
    local preset=$1
    case "${preset}" in
        streaming)
            echo "geosite-netflix,geosite-disney,geosite-youtube,geosite-hbo,geosite-hulu,geosite-primevideo"
            ;;
        ai)
            echo "geosite-openai,geosite-bing"
            ;;
        social)
            echo "geosite-telegram,geosite-twitter,geosite-instagram,geosite-facebook"
            ;;
        developer)
            echo "geosite-github,geosite-gitlab,geosite-stackexchange"
            ;;
        gaming)
            echo "geosite-steam,geosite-epicgames"
            ;;
        google)
            echo "geosite-google"
            ;;
        microsoft)
            echo "geosite-microsoft"
            ;;
        apple)
            echo "geosite-apple"
            ;;
        *)
            echo ""
            ;;
    esac
}

# 获取预设规则显示名称
getPresetDisplayName() {
    local preset=$1
    case "${preset}" in
        streaming) t CHAIN_PRESET_STREAMING ;;
        ai) t CHAIN_PRESET_AI ;;
        social) t CHAIN_PRESET_SOCIAL ;;
        developer) t CHAIN_PRESET_DEV ;;
        gaming) t CHAIN_PRESET_GAMING ;;
        google) t CHAIN_PRESET_GOOGLE ;;
        microsoft) t CHAIN_PRESET_MICROSOFT ;;
        apple) t CHAIN_PRESET_APPLE ;;
        *) echo "${preset}" ;;
    esac
}

# 验证链路名称格式（仅允许英文字母、数字、下划线）
validateChainName() {
    local name=$1
    if [[ -z "${name}" ]]; then
        return 1
    fi
    if [[ ! "${name}" =~ ^[a-zA-Z0-9_]+$ ]]; then
        return 1
    fi
    # direct 是直连出站的 tag，也是按账号选出口里「直连」的写法，用作链路名两处都分不清
    if [[ "${name}" == "direct" ]]; then
        return 1
    fi
    # 名称长度限制
    if [[ ${#name} -gt 32 ]]; then
        return 1
    fi
    return 0
}

# 验证 IP CIDR 格式
validateIpCidrs() {
    local input=$1
    IFS=',' read -ra cidrArray <<< "${input}"

    for cidr in "${cidrArray[@]}"; do
        cidr=$(echo "${cidr}" | xargs)  # trim whitespace

        # IPv4 CIDR 格式: x.x.x.x/prefix。前缀不许前导零（单独的 0 除外）：sing-box 不认，bash 还会把 08 当成坏的八进制
        if [[ "${cidr}" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}/(0|[1-9][0-9]?)$ ]]; then
            # 验证 IP 部分
            local ip="${cidr%/*}"
            local prefix="${cidr#*/}"

            IFS='.' read -ra octets <<< "${ip}"
            for octet in "${octets[@]}"; do
                # 前导零 sing-box 不认，bash 还会把它当八进制
                if [[ "${octet}" =~ ^0[0-9] ]] || ((octet > 255)); then
                    return 1
                fi
            done

            # 验证前缀长度
            if [[ ${prefix} -gt 32 ]]; then
                return 1
            fi
        # IPv6 CIDR 格式: xxxx:xxxx::/prefix。每段 1–4 位十六进制，至多一个 ::；有 :: 时其余至多 7 段，没有时正好 8 段
        elif [[ "${cidr}" =~ ^[0-9a-fA-F:]+/(0|[1-9][0-9]{0,2})$ ]]; then
            local addr="${cidr%/*}" prefix="${cidr#*/}" part='([0-9a-fA-F]{1,4}(:[0-9a-fA-F]{1,4})*)?' left right
            if [[ "${addr}" == *::* ]]; then
                # :: 两边各是若干完整的段：右边再出现 :: 或单个冒号打头 / 结尾都对不上
                IFS=':' read -ra left <<<"${addr%%::*}"
                IFS=':' read -ra right <<<"${addr#*::}"
                if [[ ! "${addr%%::*}" =~ ^${part}$ || ! "${addr#*::}" =~ ^${part}$ ]] || ((${#left[@]} + ${#right[@]} > 7)); then
                    return 1
                fi
            elif [[ ! "${addr}" =~ ^[0-9a-fA-F]{1,4}(:[0-9a-fA-F]{1,4}){7}$ ]]; then
                return 1
            fi
            if [[ ${prefix} -gt 128 ]]; then
                return 1
            fi
        else
            return 1
        fi
    done

    return 0
}

# 生成下一个可用的链路名称
generateNextChainName() {
    local infoFile="${CHAIN_MULTI_INFO}"
    local index=1

    if [[ -f "${infoFile}" ]]; then
        # 找出已有的最大编号
        local existingNames
        existingNames=$(jq -r '.chains[].name' "${infoFile}" 2>/dev/null | grep -E '^chain_[0-9]+$' | sed 's/chain_//' | sort -n | tail -1)
        if [[ -n "${existingNames}" ]]; then
            index=$((existingNames + 1))
        fi
    fi

    echo "chain_${index}"
}

# 检查链路名称是否已存在
isChainNameExists() {
    local name=$1
    local infoFile="${CHAIN_MULTI_INFO}"

    if [[ ! -f "${infoFile}" ]]; then
        return 1
    fi

    if jq -e ".chains[] | select(.name == \"${name}\")" "${infoFile}" >/dev/null 2>&1; then
        return 0
    fi
    return 1
}

# 多链路入口配置向导
setupMultiChainEntry() {
    local multiChainCarriedAccounts= reconfigure= rc=0
    if planAction "$(t PLAN_CHAIN_ENTRY_MULTI)"; then return 0; fi
    echoContent skyBlue "\n$(t CHAIN_MULTI_TITLE)"
    echoContent red "\n=============================================================="
    echoContent yellow "$(t CHAIN_MULTI_DESC)"
    echoContent yellow "$(t CHAIN_MULTI_EXAMPLE)\n"
    # 中继只转发：它的路由是自己的一份，在它上面配出口与规则会把转发那条路盖掉
    if [[ -f "${CHAIN_RELAY_INFO}" ]]; then
        echoContent red " ---> $(t CHAIN_ENTRY_REFUSED_ON_RELAY)"
        return 1
    fi

    # 检查是否已存在多链路配置
    if [[ -f "${CHAIN_MULTI_INFO}" ]]; then
        echoContent yellow "$(t CHAIN_MULTI_EXISTS)"
        echoContent yellow "1.$(t CHAIN_CONTINUE_ADD_NEW)"
        echoContent yellow "2.$(t CHAIN_RECONFIGURE)"
        echoContent yellow "3.$(t CANCEL)"
        read -r -p "$(t PROMPT_SELECT):" existingChoice

        case "${existingChoice}" in
            1)
                multiChainAddChain
                return $?
                ;;
            2)
                echoContent yellow "$(t CHAIN_CONFIRM_CLEAR)[y/n]"
                read -r -p "$(t CONFIRM):" confirmClear
                if ! isYesInput "${confirmClear}"; then
                    return 0
                fi
                # 账号的出口映射留到新链路都定下来再带回去，见 multiChainRestoreAccounts
                multiChainCarriedAccounts=$(jq -c '.accounts // {}' "${CHAIN_MULTI_INFO}" 2>/dev/null) || multiChainCarriedAccounts=
                reconfigure=1
                ;;
            *)
                return 0
                ;;
        esac
    fi

    # 确保 sing-box 已安装
    if ! ensureSingBoxInstalled; then
        return 1
    fi

    echoContent yellow "$(t CHAIN_SELECT_CONFIG_MODE):\n"
    echoContent yellow "1.$(t CHAIN_ADD_INTERACTIVE) [$(t RECOMMENDED)]"
    echoContent yellow "2.$(t CHAIN_BATCH_IMPORT)"
    read -r -p "$(t PROMPT_SELECT):" configMode

    # 选定了怎么配才清旧的：在这之前回车或取消，原来的出口表原样留着
    if [[ "${configMode}" != "1" && "${configMode}" != "2" ]]; then
        echoContent yellow " ---> $(t CHAIN_SETUP_CANCELLED)"
        return 0
    fi
    # 出口机不收配置码，要在清旧表之前拒：清了的话它收进来的链路流量连同 chain_route.json 一起没了
    if [[ "${configMode}" == "2" ]] && ! chainRefuseRemoteOnExit; then
        return 1
    fi
    # Xray 那一跳跟旧表一起拆、路由当场重新生成：向导被 Ctrl-C 或掉线打断时到不了下面的收尾，
    # 线留着的话下次重载 Xray 把所有人交给一条已经删掉的桥。新表配成时由 finalizeMultiChainConfig 重新接上
    local xrayWasWired=
    if [[ -n "${reconfigure}" ]]; then
        chainXrayWired && xrayWasWired=1
        rm -f "${CHAIN_MULTI_INFO}"
        chainWiringSync
        rm -f ${SINGBOX_FRAGMENT_DIR}/chain_outbound_*.json
        rm -f ${SINGBOX_FRAGMENT_DIR}/chain_route.json
        rm -f ${SINGBOX_FRAGMENT_DIR}/chain_ruleset.json
        if chainIsExitMachine && ! generateMultiChainRouteConfig; then
            echoContent yellow " ---> $(t CHAIN_EXIT_ROUTE_REBUILD_WARN)"
        elif ! singBoxMergeConfig; then
            echoContent yellow " ---> $(t CHAIN_ENTRY_CLEAR_MERGE_WARN)"
        fi
    fi
    if [[ "${configMode}" == "1" ]]; then
        setupMultiChainInteractive || rc=$?
    else
        setupMultiChainBatch || rc=$?
    fi
    # 新出口一条都没配成：重载清表后的配置，让还在跑的内核也放下旧出口。
    if [[ ${rc} -ne 0 && -n "${reconfigure}" && ! -f "${CHAIN_MULTI_INFO}" ]]; then
        if [[ -n "${xrayWasWired}" ]]; then
            echoContent yellow " ---> $(t CHAIN_REMOVE_XRAY_DONE)"
        fi
        reloadCore
    fi
    return "${rc}"
}

# chainInitEntryState → 写一份空的入口状态：没有出口、没有规则、默认直连
chainInitEntryState() {
    local state
    state=$(jq -n --argjson bridge "${CHAIN_BRIDGE_PORT}" '{schema_version: 1, role: "entry", mode: "multi_chain", chains: [], rules: [],
        default_chain: "direct", bridge_port: $bridge, has_xray: false}') || return 1
    writeChainInfoAtomic "${CHAIN_MULTI_INFO}" "${state}"
}

# 交互式逐个添加链路
setupMultiChainInteractive() {
    local chainCount=0
    local continueAdding="y"

    chainInitEntryState || return 1

    while isYesInput "${continueAdding}"; do
        ((chainCount++))
        echoContent skyBlue "\n$(t CHAIN_ADD_NUMBER) #${chainCount}"
        echoContent red "=============================================================="

        multiChainAddOne
        case $? in
            0) ;;
            2) ((chainCount--)) ;;
            *)
                ((chainCount--))
                echoContent yellow "\n$(t CHAIN_ADD_FAILED)"
                ;;
        esac

        echoContent yellow "\n$(t CHAIN_CONTINUE_ADD)? [y/n]"
        read -r -p "$(t CONTINUE):" continueAdding
    done

    # 检查是否至少添加了一条链路
    local totalChains
    totalChains=$(jq '.chains | length' ${CHAIN_MULTI_INFO})

    if [[ "${totalChains}" -lt 1 ]]; then
        echoContent red "\n ---> $(t CHAIN_NO_CHAINS_ADDED)"
        rm -f ${CHAIN_MULTI_INFO}
        return 1
    fi

    # 完成配置
    finalizeMultiChainConfig
}

# 批量导入配置码。出口机只收本机出口：调用方先过 chainRefuseRemoteOnExit 再调
setupMultiChainBatch() {
    echoContent skyBlue "\n$(t CHAIN_BATCH_TITLE)"
    echoContent red "=============================================================="
    echoContent yellow "$(t CHAIN_BATCH_HINT)"
    echoContent yellow "$(t CHAIN_BATCH_END_HINT)\n"

    chainInitEntryState || return 1

    local chainIndex=0
    local line

    while true; do
        read -r -p "$(t CHAIN_CODE_PROMPT) #$((chainIndex + 1)): " line

        # 空行结束输入
        if [[ -z "${line}" ]]; then
            break
        fi

        # 解析配置码
        if ! parseChainCode "${line}"; then
            echoContent red " ---> $(t CHAIN_CODE_PARSE_FAILED)"
            continue
        fi

        # 生成链路名称
        local chainName
        chainName=$(generateNextChainName)

        # 添加链路
        if addChainToConfig "${chainName}" "${chainExitIP}" "${chainExitPort}" "${chainExitKey}" "${chainExitMethod}" false "${chainHops}"; then
            echoContent green " ---> $(t CHAIN_ADDED): [${chainName}] (${chainExitIP}:${chainExitPort})"
            ((chainIndex++))
        fi
    done

    if [[ ${chainIndex} -lt 1 ]]; then
        echoContent red "\n ---> $(t CHAIN_IMPORT_NONE)"
        rm -f ${CHAIN_MULTI_INFO}
        return 1
    fi

    echoContent green "\n ---> $(t CHAIN_IMPORT_SUCCESS "${chainIndex}")"

    # 配置分流规则
    echoContent yellow "\n$(t CHAIN_CONFIG_RULES_NOW)[y/n]"
    read -r -p "$(t CONFIRM):" configRules

    if isYesInput "${configRules}"; then
        configureMultiChainRules
    fi

    # 完成配置
    finalizeMultiChainConfig
}

# 添加外部节点作为链路
addExternalNodeAsChain() {
    initExternalNodeFile

    local nodeCount
    nodeCount=$(getExternalNodeCount)

    if [[ "${nodeCount}" == "0" ]]; then
        echoContent red "\n ---> $(t EXT_NO_NODES)"
        echoContent yellow "$(t EXT_ADD_NODE_HINT)"
        return 1
    fi

    echoContent yellow "\n$(t EXT_SELECT_FOR_CHAIN):"
    echoContent red "=============================================================="

    # 列出可用的外部节点
    local index=1
    local nodeIds=()
    while IFS= read -r node; do
        local id name type server port
        id=$(echo "${node}" | jq -r '.id')
        name=$(echo "${node}" | jq -r '.name')
        type=$(echo "${node}" | jq -r '.type')
        server=$(echo "${node}" | jq -r '.server')
        port=$(echo "${node}" | jq -r '.server_port')

        local typeLabel=""
        case "${type}" in
            "shadowsocks") typeLabel="SS" ;;
            "socks") typeLabel="SOCKS5" ;;
            "trojan") typeLabel="Trojan" ;;
            "vless") typeLabel="VLESS" ;;
            "vmess") typeLabel="VMess" ;;
            *) typeLabel="${type}" ;;
        esac

        echoContent yellow "  ${index}. [${typeLabel}] ${name} (${server}:${port})"
        nodeIds+=("${id}")
        ((index++))
    done < <(jq -c '.nodes[]' "${EXTERNAL_NODE_FILE}" 2>/dev/null)

    echoContent yellow "  0. $(t CANCEL)"

    read -r -p "$(t PROMPT_SELECT): " selectIndex

    if [[ -z "${selectIndex}" || "${selectIndex}" == "0" ]]; then
        return 1
    fi

    # 获取选择的节点
    local selectedIndex=$((selectIndex - 1))
    if [[ ${selectedIndex} -lt 0 || ${selectedIndex} -ge ${#nodeIds[@]} ]]; then
        echoContent red " ---> $(t EXT_INVALID_SELECTION)"
        return 1
    fi

    local selectedNodeId="${nodeIds[${selectedIndex}]}"
    local selectedNode
    selectedNode=$(getExternalNodeById "${selectedNodeId}")

    if [[ -z "${selectedNode}" ]]; then
        echoContent red " ---> $(t EXT_NODE_NOT_FOUND)"
        return 1
    fi

    local nodeName nodeType
    nodeName=$(echo "${selectedNode}" | jq -r '.name')
    nodeType=$(echo "${selectedNode}" | jq -r '.type')

    echoContent green "\n ---> $(t EXT_SELECTED): ${nodeName}"

    local chainName
    chainReadName || return 1
    chainReadFirstRule || return 1

    # generateExternalOutboundConfig 给的是单个出站对象，包成片段
    local outboundConfig fragment entry
    outboundConfig=$(generateExternalOutboundConfig "${selectedNodeId}" "${chainName}")
    if [[ -z "${outboundConfig}" ]] || ! fragment=$(jq -n --argjson ob "${outboundConfig}" '{outbounds: [$ob]}') || [[ -z "${fragment}" ]]; then
        echoContent red " ---> $(t EXT_CONFIG_FAILED)"
        return 1
    fi
    entry=$(jq -c --arg name "${chainName}" '{name: $name, ip: .server, port: .server_port, source: "external", external_node_id: .id, external_type: .type}' \
        <<<"${selectedNode}") || return 1
    chainFinishAdd "${entry}" "${fragment}" "$(t EXT_NODE): ${nodeName} (${nodeType})"
}

# chainExitDefs → 出口条目的 jq 定义，拼在用到它的过滤器前面。exitResolver：出口自带的解析器（WARP、本机 IPv4 / IPv6、解锁 DNS），没有为 null。
# 指向这类出口的规则前要按它再 resolve 一次：过了惰性解析点的流量带着 IPv4 结果，不重解析就绕过了出口的地址族与解锁 DNS
chainExitDefs() {
    printf '%s\n' 'def exitResolver: if .source == "warp" or .source == "local"
            then {server: "google", strategy: (if .family == "ipv6" then "ipv6_only" else "ipv4_only" end)}
        elif .source == "dns" then {server: ("dns-" + .name)} else null end;'
}

# chainExitTarget ENTRY → 出口条目的显示目标：链路与外部节点是 ip:port，本机类出口是类型加地址族或服务器
chainExitTarget() {
    jq -r --arg local "$(t CHAIN_EXIT_LOCAL)" --arg dns "$(t CHAIN_EXIT_DNS)" --arg sni "$(t CHAIN_EXIT_SNI)" '
        (if .family == "ipv6" then "IPv6" else "IPv4" end) as $fam
        | if .source == "warp" then "WARP " + $fam elif .source == "local" then $local + " " + $fam
          elif .source == "dns" then $dns + " " + .server elif .source == "sni" then $sni + " " + .server
          else "\(.ip):\(.port)" end' <<<"$1"
}

# chainExitIsSni NAME → 0=这个出口是解锁 SNI。它靠规则上的 override_address 落地，只能配域名规则：做默认出口或指给账号都带不上那个地址
chainExitIsSni() {
    jq -e --arg n "$1" 'any(.chains[]?; .name == $n and .source == "sni")' "${CHAIN_MULTI_INFO}" >/dev/null 2>&1
}

# chainWarpEnsureRegistered → WARP 出口要的注册工具与注册信息（warp/config，只注册一次）。用户不装或注册失败返回 1
chainWarpEnsureRegistered() {
    (installWarpReg)
    if [[ ! -f "${WARP_DIR}/warp-reg" && ! -s "${WARP_DIR}/config" ]]; then
        return 1
    fi
    readConfigWarpReg
    if [[ -z "${secretKeyWarpReg}" || -z "${publicKeyWarpReg}" || -z "${addressWarpReg}" || -z "${reservedWarpReg}" ]]; then
        # 注册没成功时留下的空文件要删，不然下次不再注册
        [[ -s "${WARP_DIR}/config" ]] || rm -f "${WARP_DIR}/config"
        echoContent red " ---> $(t CHAIN_EXIT_WARP_FAILED)"
        return 1
    fi
}

# chainWarpFragment NAME → WARP 出口的 endpoint 片段（先调 chainWarpEnsureRegistered）。两族地址都带上，走哪一族由规则前的 resolve 定：
# 只带一族的话，没过 resolve 的连接（客户端直接发 IP）碰到另一族就断
chainWarpFragment() {
    jq -n --arg tag "$1" --arg key "${secretKeyWarpReg}" --arg pub "${publicKeyWarpReg}" --arg v6 "${addressWarpReg}" --argjson reserved "${reservedWarpReg}" '
        {endpoints: [{type: "wireguard", tag: $tag, address: ["172.16.0.2/32", $v6 + "/128"], private_key: $key,
            peers: [{address: "162.159.192.1", port: 2408, public_key: $pub, reserved: $reserved, allowed_ips: ["0.0.0.0/0", "::/0"]}]}]}'
}

# chainLocalExitFragment ENTRY → 本机 IPv4 / IPv6、解锁 DNS、解锁 SNI 的出站片段：都是 direct，解析器与规则前的 resolve 同出 exitResolver
chainLocalExitFragment() {
    jq "$(chainExitDefs)"' exitResolver as $r
        | {outbounds: [{type: "direct", tag: .name} + (if $r then {domain_resolver: $r} else {} end)]}
          + (if .source == "dns" then {dns: {servers: [{type: "udp", tag: $r.server, server: .server}]}} else {} end)' <<<"$1"
}

# addLocalExitAsChain KIND → 向导：加一个不经别的机器的出口（warp / local / dns / sni），写出站片段与状态；路由由调用方随后重建
addLocalExitAsChain() {
    local kind=$1 family="" server="" pick probe entry fragment chainName
    case "${kind}" in
        warp | local)
            echoContent yellow "\n$(t CHAIN_EXIT_FAMILY_SELECT):"
            echoContent yellow "1.IPv4"
            echoContent yellow "2.IPv6"
            read -r -p "$(t PROMPT_SELECT): " pick
            case "${pick}" in
                1) family=ipv4 probe=192.33.4.12 ;;
                2) family=ipv6 probe=2001:500:2::c ;;
                *)
                    echoContent red " ---> $(t INVALID_SELECTION)"
                    return 1
                    ;;
            esac
            # 本机没有这一族的路由时出口是个黑洞，规则命中的流量全断
            if [[ "${kind}" == "local" ]] && ! hostHasRouteTo "${probe}"; then
                echoContent red " ---> $(t CHAIN_EXIT_NO_ROUTE "IPv${family#ipv}")"
                return 1
            fi
            ;;
        dns | sni)
            if [[ "${kind}" == "dns" ]]; then
                echoContent yellow "\n$(t CHAIN_EXIT_DNS_NOTICE)"
                read -r -p "$(t CHAIN_EXIT_DNS_PROMPT): " server
            else
                echoContent yellow "\n$(t CHAIN_EXIT_SNI_NOTICE)"
                read -r -p "$(t CHAIN_EXIT_SNI_PROMPT): " server
            fi
            if ! isValidIP "${server}"; then
                echoContent red " ---> $(t ERR_IP_INVALID)"
                return 1
            fi
            if [[ "${kind}" == "sni" ]] && isLocalBlockedIP "${server}"; then
                echoContent red " ---> $(t SNI_IP_LOCAL_BLOCKED)"
                return 1
            fi
            ;;
        *) return 1 ;;
    esac
    if [[ "${kind}" == "warp" ]]; then
        chainWarpEnsureRegistered || return 1
    fi

    chainReadName || return 1
    chainReadFirstRule || return 1
    if [[ "${kind}" == "sni" && "${chainRuleType}" != "none" && "${chainRuleType}" != "preset" && "${chainRuleType}" != "custom" && "${chainRuleType}" != "geosite" ]]; then
        echoContent red " ---> $(t CHAIN_EXIT_SNI_NEEDS_DOMAIN)"
        return 1
    fi

    entry=$(jq -cn --arg name "${chainName}" --arg source "${kind}" --arg family "${family}" --arg server "${server}" '
        {name: $name, source: $source}
        + (if $family != "" then {family: $family} else {} end) + (if $server != "" then {server: $server} else {} end)') || return 1
    if [[ "${kind}" == "warp" ]]; then
        fragment=$(chainWarpFragment "${chainName}")
    else
        fragment=$(chainLocalExitFragment "${entry}")
    fi
    if [[ -z "${fragment}" ]]; then
        echoContent red " ---> $(t EXT_CONFIG_FAILED)"
        return 1
    fi
    chainFinishAdd "${entry}" "${fragment}" "$(t CHAIN_TARGET): $(chainExitTarget "${entry}")"
}

# chainRefuseRemoteOnExit → 本机是链式出口时拒绝添加通往别的机器的出口（配置码、外部节点、手动输入）并说明，返回 1
chainRefuseRemoteOnExit() {
    chainIsExitMachine || return 0
    echoContent red " ---> $(t CHAIN_EXIT_NO_REMOTE)"
    return 1
}

# multiChainAddOne → 问添加哪种出口并走对应向导。0=加上了，1=失败，2=取消
multiChainAddOne() {
    local addType
    echoContent yellow "$(t CHAIN_ADD_TYPE_SELECT):\n"
    echoContent yellow "1.$(t CHAIN_ADD_BY_CODE)"
    echoContent yellow "2.$(t CHAIN_ADD_BY_EXTERNAL)"
    echoContent yellow "3.$(t CHAIN_ADD_BY_WARP)"
    echoContent yellow "4.$(t CHAIN_ADD_BY_LOCAL)"
    echoContent yellow "5.$(t CHAIN_ADD_BY_DNS)"
    echoContent yellow "6.$(t CHAIN_ADD_BY_SNI)"
    echoContent yellow "7.$(t CHAIN_ADD_BY_MANUAL)"
    echoContent yellow "0.$(t CANCEL)"
    read -r -p "$(t PROMPT_SELECT): " addType
    case "${addType}" in
        1) chainRefuseRemoteOnExit && addSingleChainOutbound || return 1 ;;
        2) chainRefuseRemoteOnExit && addExternalNodeAsChain || return 1 ;;
        3) addLocalExitAsChain warp || return 1 ;;
        4) addLocalExitAsChain local || return 1 ;;
        5) addLocalExitAsChain dns || return 1 ;;
        6) addLocalExitAsChain sni || return 1 ;;
        7) chainRefuseRemoteOnExit && addSingleChainOutbound manual || return 1 ;;
        0 | "") return 2 ;;
        *)
            echoContent red " ---> $(t INVALID_SELECTION)"
            return 1
            ;;
    esac
}

# chainReadManualExit → 手动输入一个出口（单跳）的地址、端口、密钥与加密方式，放进 chainExit* 与空的 chainHops。任何一项不合法返回 1
chainReadManualExit() {
    chainHops=""
    read -r -p "$(t CHAIN_MANUAL_IP):" chainExitIP
    if ! isValidIP "${chainExitIP}"; then
        echoContent red " ---> $(t ERR_IP_INVALID)"
        return 1
    fi
    read -r -p "$(t CHAIN_MANUAL_PORT):" chainExitPort
    if ! isValidPort "${chainExitPort}"; then
        echoContent red " ---> $(t ERR_PORT_RANGE 1 65535)"
        return 1
    fi
    read -r -p "$(t CHAIN_KEY):" chainExitKey
    if [[ -z "${chainExitKey}" ]]; then
        echoContent red " ---> $(t CHAIN_KEY_EMPTY)"
        return 1
    fi
    echoContent yellow "\n$(t CHAIN_MANUAL_METHOD_HINT 2022-blake3-aes-128-gcm)"
    read -r -p "$(t CHAIN_METHOD):" chainExitMethod
    chainExitMethod=${chainExitMethod:-2022-blake3-aes-128-gcm}
}

# addSingleChainOutbound [manual] → 向导：加一条链路。出口信息来自配置码，传 manual 时手动输入
addSingleChainOutbound() {
    if [[ "${1:-}" == "manual" ]]; then
        chainReadManualExit || return 1
    else
        echoContent yellow "\n$(t CHAIN_STEP_IMPORT)"
        echoContent yellow "$(t CHAIN_PASTE_CODE):"
        read -r -p "$(t CHAIN_CODE):" inputCode

        if [[ -z "${inputCode}" ]]; then
            echoContent red " ---> $(t CHAIN_CODE_EMPTY)"
            return 1
        fi

        # 解析配置码
        if ! parseChainCode "${inputCode}"; then
            return 1
        fi
    fi

    echoContent green "\n ---> $(t CHAIN_PARSE_SUCCESS):"
    echoContent green "   $(t CHAIN_NODE_IP): ${chainExitIP}"
    echoContent green "   $(t CHAIN_PORT): ${chainExitPort}"
    echoContent green "   $(t CHAIN_PROTOCOL): Shadowsocks 2022"

    local chainName
    chainReadName || return 1
    chainReadFirstRule || return 1
    chainLinkBuild "${chainName}" "${chainExitIP}" "${chainExitPort}" "${chainExitKey}" "${chainExitMethod}" "${chainHops}" || return 1
    local chainTarget="${chainExitIP}:${chainExitPort}"
    [[ -n "${chainHops}" ]] && chainTarget=$(jq -r '[.[] | "\(.ip):\(.port)"] | join(" → ")' <<<"${chainHops}")
    chainFinishAdd "${chainNewEntry}" "${chainNewFragment}" "$(t CHAIN_TARGET): ${chainTarget}"
}

# chainReadName → 向导的命名一步：读出口名放进 chainName，回车用下一个默认名。格式不对或已有同名返回 1
chainReadName() {
    local defaultName inputName
    echoContent yellow "\n$(t CHAIN_STEP_NAME)"
    echoContent yellow "$(t CHAIN_NAME_HINT)"
    defaultName=$(generateNextChainName)
    read -r -p "$(t CHAIN_NAME_PROMPT) [${defaultName}]: " inputName
    chainName="${inputName:-${defaultName}}"
    if ! validateChainName "${chainName}"; then
        echoContent red " ---> $(t CHAIN_NAME_INVALID)"
        return 1
    fi
    if isChainNameExists "${chainName}"; then
        echoContent red " ---> $(t CHAIN_NAME_EXISTS)"
        return 1
    fi
}

# chainReadFirstRule → 向导的规则一步：比规则菜单多一项「稍后统一配置」，结果同 chainReadRule
chainReadFirstRule() {
    echoContent yellow "\n$(t CHAIN_STEP_RULES)"
    echoContent yellow "$(t CHAIN_RULES_SELECT):\n"
    echoContent skyBlue "$(t CHAIN_DEFAULT_HINT)\n"
    chainReadRule later
}

# chainLinkBuild NAME IP PORT KEY METHOD [HOPS] → 一条链路的出口表条目与出站片段，放进 chainNewEntry / chainNewFragment。
# 中继给的多跳码要经中继嵌套着拨（中继把发往下一跳的连接直连过去），只拨出口会静默绕过中继。
# 前面各跳的 tag 带 -，出口名不许有 -，撞不上别的出口
chainLinkBuild() {
    local name=$1 hops=${6:-}
    if [[ -z "${hops}" ]]; then
        hops=$(jq -n --arg ip "$2" --argjson port "$3" --arg key "$4" --arg method "$5" \
            '[{ip: $ip, port: $port, key: $key, method: $method}]') || return 1
    fi
    if ! chainNewFragment=$(chainHopOutbounds "${hops}" "${name}" "${name}-hop-") || [[ -z "${chainNewFragment}" ]]; then
        echoContent red " ---> $(t CHAIN_OUTBOUND_WRITE_FAILED "${name}")"
        return 1
    fi
    chainNewEntry=$(jq -cn --arg name "${name}" --arg ip "$2" --argjson port "$3" --arg key "$4" --arg method "$5" \
        '{name: $name, ip: $ip, port: $port, method: $method, password: $key}')
}

# chainStoreExit ENTRY FRAGMENT [IS_DEFAULT=false] [RULE_TYPE RULE_VALUE] → 出口落盘：出站片段 chain_outbound_<名字>.json 加出口表里的条目，
# IS_DEFAULT 为 true 时设成默认出口，给了 RULE_TYPE 就同一次写入里记下它的第一条规则。出口表没写成就把片段收回：留着的话合并时多出一个没人认的出站
chainStoreExit() {
    local entry=$1 file
    file="${SINGBOX_FRAGMENT_DIR}/chain_outbound_$(jq -r '.name' <<<"${entry}").json"
    if ! jsonWriteFile "${file}" "$2" false; then
        echoContent red " ---> $(t EXT_CONFIG_FAILED)"
        return 1
    fi
    if ! chainFileModify "${CHAIN_MULTI_INFO}" '.chains += [$e] | if $d then .default_chain = $e.name else . end
        | if $type == "" then . else .rules += [{type: $type, value: $value, chain: $e.name}] end' \
        --argjson e "${entry}" --argjson d "${3:-false}" --arg type "${4:-}" --arg value "${5:-}"; then
        rm -f "${file}"
        return 1
    fi
}

# chainFinishAdd ENTRY FRAGMENT DETAIL → 添加向导的收尾：出口落盘（chainRuleType 是 default 就设成默认出口）、记下第一条规则、
# 打印结果。DETAIL 是结果里说明这个出口通向哪的那一行
chainFinishAdd() {
    local entry=$1 name isDefault=false ruleType=""
    name=$(jq -r '.name' <<<"${entry}")
    case "${chainRuleType}" in
        default) isDefault=true ;;
        preset | custom | ip_cidr | geoip | geosite) ruleType=${chainRuleType} ;;
    esac
    chainStoreExit "${entry}" "$2" "${isDefault}" "${ruleType}" "${chainRuleValue}" || return 1
    echoContent green "\n ---> $(t CHAIN_ADDED): [${name}]$([[ "${isDefault}" == "true" ]] && echo " ($(t DEFAULT_CHAIN))")"
    echoContent green "   $3"
    echoContent green "   $(t RULES): $(chainRuleLabel "${chainRuleType}" "${chainRuleValue}")"
}

# addChainToConfig NAME IP PORT KEY METHOD [IS_DEFAULT] [HOPS] → 不问名字和规则，直接把一条链路记进出口表（批量导入用）
addChainToConfig() {
    chainLinkBuild "$1" "$2" "$3" "$4" "$5" "${7:-}" && chainStoreExit "${chainNewEntry}" "${chainNewFragment}" "${6:-false}"
}

# chainRevertTable OLD_STATE → 出口表改了、sing-box 却不认：写回 OLD_STATE，收掉它里面没有的出口片段，路由按它重新生成。
# 留着没生效的改动，之后每次重启内核都会撞上同一个错。两份片段也当场按写回的表落一遍：这条路后面没有第二次合并
chainRevertTable() {
    local old=$1 added name
    [[ -n "${old}" ]] || return 0
    added=$(jq -r --argjson old "${old}" '[.chains[].name] - [$old.chains[].name] | .[]' "${CHAIN_MULTI_INFO}" 2>/dev/null)
    # 表写回了才收片段：先收的话，写回失败就剩一张指着不存在出站的表
    writeChainInfoAtomic "${CHAIN_MULTI_INFO}" "${old}" || return 1
    for name in ${added}; do
        rm -f "${SINGBOX_FRAGMENT_DIR}/chain_outbound_${name}.json"
    done
    chainWiringSync || return 1
    generateMultiChainRouteConfig
}

# chainCommitTable OLD_STATE FAIL_MESSAGE → 出口表改完之后让它生效：没接的 Xray 接上、生成路由、sing-box 合并，都过了才重载内核。
# 任一步不过就按 OLD_STATE 恢复出口表和接线，打印 FAIL_MESSAGE 并返回 1，内核继续跑旧配置
chainCommitTable() {
    if ! multiChainEnsureXrayWired || ! generateMultiChainRouteConfig || ! singBoxMergeConfig; then
        chainRevertTable "$1"
        echoContent red " ---> $2"
        return 1
    fi
    reloadCore
}

# 添加规则到配置
addRuleToConfig() {
    local ruleType=$1
    local ruleValue=$2
    local chainName=$3

    chainFileModify "${CHAIN_MULTI_INFO}" '.rules += [{type: $type, value: $value, chain: $chain}]' \
        --arg type "${ruleType}" --arg value "${ruleValue}" --arg chain "${chainName}"
}

# chainCleanDomains LIST → 逗号分隔的域名去掉两头空白与空项、转成小写后打印；有一项不是域名返回 1（中间带空格的也算：那是拿空格当了分隔）。
# 空项写进规则，sing-box 整份配置都不认；sing-box 的域名规则区分大小写、请求的域名是小写，带大写的规则永远不命中
chainCleanDomains() {
    local item list out=()
    IFS=',' read -ra list <<<"$1"
    for item in "${list[@]}"; do
        read -r item <<<"${item}"
        [[ -n "${item}" ]] || continue
        isValidDomain "${item#.}" || return 1
        out+=("${item,,}")
    done
    ((${#out[@]} > 0)) || return 1
    (IFS=,; echo "${out[*]}")
}

# chainReadRule [later] → 交互选一条分流规则，结果放在 chainRuleType（none / preset / custom / ip_cidr / geoip / default / geosite）与 chainRuleValue。
# 传 later 时多一项 0「稍后统一配置」，1–6 与不传时相同：向导与规则菜单共用这份编号，错一位就会选成别的。
# 输错或留空就重问，不静默落成没有规则——那样流量全走默认出口、看不出配错了。读不到输入返回 1
chainReadRule() {
    local later=$1 choice sub value sets
    chainRuleType=
    chainRuleValue=
    while true; do
        [[ -n "${later}" ]] && echoContent yellow "0.$(t CHAIN_RULE_LATER)"
        echoContent yellow "1.$(t CHAIN_RULE_PRESET)"
        echoContent yellow "2.$(t CHAIN_RULE_CUSTOM_DOMAIN)"
        echoContent yellow "3.$(t CHAIN_RULE_IP_CIDR)"
        echoContent yellow "4.$(t CHAIN_RULE_GEOIP)"
        echoContent yellow "5.$(t CHAIN_RULE_DEFAULT)"
        echoContent yellow "6.$(t CHAIN_RULE_GEOSITE)"
        read -r -p "$(t PROMPT_SELECT): " choice || return 1
        if [[ "${choice}" =~ ^[0-9]{1,3}$ ]]; then
            choice=$((10#${choice}))
        else
            choice=-1
        fi
        value=
        case ${choice} in
            0)
                if [[ -n "${later}" ]]; then
                    chainRuleType=none
                    return 0
                fi
                ;;
            1)
                echoContent yellow "\n$(t CHAIN_RULE_PRESET):\n"
                echoContent yellow "1.$(t CHAIN_PRESET_STREAMING)"
                echoContent yellow "2.$(t CHAIN_PRESET_AI)"
                echoContent yellow "3.$(t CHAIN_PRESET_SOCIAL)"
                echoContent yellow "4.$(t CHAIN_PRESET_DEV)"
                echoContent yellow "5.$(t CHAIN_PRESET_GAMING)"
                echoContent yellow "6.$(t CHAIN_PRESET_GOOGLE)"
                echoContent yellow "7.$(t CHAIN_PRESET_MICROSOFT)"
                echoContent yellow "8.$(t CHAIN_PRESET_APPLE)"
                read -r -p "$(t PROMPT_SELECT): " sub || return 1
                case "${sub}" in
                    1) value=streaming ;;
                    2) value=ai ;;
                    3) value=social ;;
                    4) value=developer ;;
                    5) value=gaming ;;
                    6) value=google ;;
                    7) value=microsoft ;;
                    8) value=apple ;;
                esac
                if [[ -n "${value}" ]]; then
                    IFS=',' read -ra sets <<<"$(getPresetRulesets "${value}")"
                    multiChainRuleSetsAvailable "${sets[@]}" || continue
                    chainRuleType=preset
                    chainRuleValue=${value}
                    return 0
                fi
                ;;
            2)
                echoContent yellow "$(t CHAIN_DOMAIN_HINT):"
                read -r -p "$(t CHAIN_DOMAIN): " value || return 1
                if [[ -z "${value//[[:space:],]/}" ]]; then
                    echoContent red " ---> $(t CHAIN_DOMAIN_EMPTY)"
                    continue
                fi
                if ! value=$(chainCleanDomains "${value}"); then
                    echoContent red " ---> $(t CHAIN_DOMAIN_INVALID)"
                    continue
                fi
                chainRuleType=custom
                chainRuleValue=${value}
                return 0
                ;;
            3)
                echoContent yellow "$(t CHAIN_IP_CIDR_HINT):"
                echoContent yellow "$(t CHAIN_IP_CIDR_EXAMPLE)"
                read -r -p "$(t IP_CIDR): " value || return 1
                if [[ -z "${value}" ]]; then
                    echoContent red " ---> $(t IP_CIDR_EMPTY)"
                    continue
                fi
                if ! validateIpCidrs "${value}"; then
                    echoContent red " ---> $(t CHAIN_IP_CIDR_INVALID)"
                    continue
                fi
                chainRuleType=ip_cidr
                chainRuleValue=${value}
                return 0
                ;;
            4)
                echoContent yellow "\n$(t CHAIN_GEOIP_SELECT):\n"
                echoContent yellow "1.$(t CHAIN_GEOIP_CN) (geoip-cn)"
                echoContent yellow "2.$(t CHAIN_GEOIP_US) (geoip-us)"
                echoContent yellow "3.$(t CHAIN_GEOIP_JP) (geoip-jp)"
                echoContent yellow "4.$(t CHAIN_GEOIP_HK) (geoip-hk)"
                echoContent yellow "5.$(t CHAIN_GEOIP_TW) (geoip-tw)"
                echoContent yellow "6.$(t CHAIN_GEOIP_SG) (geoip-sg)"
                echoContent yellow "7.$(t CHAIN_GEOIP_PRIVATE) (geoip-private)"
                echoContent yellow "8.$(t CHAIN_GEOIP_CUSTOM)"
                read -r -p "$(t PROMPT_SELECT): " sub || return 1
                case "${sub}" in
                    1) value=cn ;;
                    2) value=us ;;
                    3) value=jp ;;
                    4) value=hk ;;
                    5) value=tw ;;
                    6) value=sg ;;
                    7) value=private ;;
                    8)
                        echoContent yellow "$(t CHAIN_GEOIP_CUSTOM_HINT):"
                        read -r -p "GeoIP: " value || return 1
                        value=$(tr '[:upper:]' '[:lower:]' <<<"${value}")
                        ;;
                esac
                # 代码拼进规则集的 tag 与下载地址，只收字母数字和 - _
                if [[ "${value}" =~ ^[a-z0-9_-]{1,32}$ ]]; then
                    multiChainRuleSetsAvailable "geoip-${value}" || continue
                    chainRuleType=geoip
                    chainRuleValue=${value}
                    return 0
                fi
                ;;
            5)
                chainRuleType=default
                return 0
                ;;
            6)
                echoContent yellow "$(t CHAIN_GEOSITE_HINT):"
                read -r -p "geosite: " value || return 1
                value=$(tr '[:upper:]' '[:lower:]' <<<"${value// /}")
                # 分类名拼进规则集的 tag 与下载地址
                if [[ ! "${value}" =~ ^[a-z0-9!@_-]{1,64}(,[a-z0-9!@_-]{1,64})*$ ]]; then
                    echoContent red " ---> $(t CHAIN_GEOSITE_INVALID)"
                    continue
                fi
                IFS=',' read -ra sets <<<"geosite-${value//,/,geosite-}"
                multiChainRuleSetsAvailable "${sets[@]}" || continue
                chainRuleType=geosite
                chainRuleValue=${value}
                return 0
                ;;
        esac
        echoContent red " ---> $(t INVALID_SELECTION)"
    done
}

# chainRuleLabel TYPE VALUE → 一条分流规则的显示名（TYPE 同 chainRuleType）
chainRuleLabel() {
    case "$1" in
        preset) getPresetDisplayName "$2" ;;
        custom) t CUSTOM_DOMAIN ;;
        ip_cidr) echo "IP CIDR" ;;
        geoip) echo "geoip-$2" ;;
        geosite) echo "geosite: $2" ;;
        default) t ALL_UNMATCHED ;;
        *) t PENDING_CONFIG ;;
    esac
}

# chainPickExit PROMPT [default] → 列出出口表（名字、目标、默认标记）让用户按序号选一个，名字放进 chainPicked；序号不对返回 1。
# default 是选默认出口：不列解锁 SNI（它只能靠域名规则落地），末尾加直连（得 direct），回车保留当前默认
chainPickExit() {
    local infoFile="${CHAIN_MULTI_INFO}" forDefault=false exits defaultChain index=1 current="" entry name pick
    [[ "$2" == "default" ]] && forDefault=true
    exits=$(jq -c --argjson d "${forDefault}" '[.chains[]? | select(($d and .source == "sni") | not)]' "${infoFile}") || return 1
    defaultChain=$(jq -r '.default_chain' "${infoFile}")
    while IFS= read -r entry; do
        name=$(jq -r '.name' <<<"${entry}")
        [[ "${forDefault}" == "true" && "${name}" == "${defaultChain}" ]] && current=${index}
        echoContent yellow "  ${index}. ${name} ($(chainExitTarget "${entry}"))$([[ "${name}" == "${defaultChain}" ]] && echo " $(t CHAIN_STATUS_DEFAULT_MARK)")"
        ((index++))
    done < <(jq -c '.[]' <<<"${exits}")
    if [[ "${forDefault}" == "true" ]]; then
        [[ "${defaultChain}" == "direct" ]] && current=${index}
        echoContent yellow "  ${index}. $(t CHAIN_DEFAULT_DIRECT_OPTION)$([[ "${defaultChain}" == "direct" ]] && echo " $(t CHAIN_STATUS_DEFAULT_MARK)")"
    fi
    read -r -p "$1${current:+ [${current}]}: " pick
    pick=${pick:-${current}}
    chainPicked=""
    if [[ "${pick}" =~ ^[1-9][0-9]{0,3}$ ]]; then
        chainPicked=$(jq -r --argjson i "${pick}" '.[$i - 1].name // empty' <<<"${exits}")
        [[ "${forDefault}" == "true" && "${pick}" == "${index}" ]] && chainPicked=direct
    fi
    if [[ -z "${chainPicked}" ]]; then
        echoContent red " ---> $(t CHAIN_INVALID_CHAIN)"
        return 1
    fi
}

# chainDeleteRule COUNT → 列出规则、按序号从出口表里删一条；序号不对或没选返回 1。生效由调用方做
chainDeleteRule() {
    local i=0 type value chain pick
    while IFS=$'\t' read -r type chain value; do
        i=$((i + 1))
        echoContent yellow "${i}.$(chainRuleLabel "${type}" "${value}")$([[ "${type}" == custom || "${type}" == ip_cidr ]] && echo " ${value}") → ${chain}"
    done < <(jq -r '.rules[] | [.type, .chain, .value] | @tsv' "${CHAIN_MULTI_INFO}")
    read -r -p "$(t CHAIN_RULE_DELETE_PROMPT): " pick
    if [[ ! "${pick}" =~ ^[1-9][0-9]{0,3}$ ]] || ((pick > $1)); then
        echoContent red " ---> $(t INVALID_SELECTION)"
        return 1
    fi
    chainFileModify "${CHAIN_MULTI_INFO}" 'del(.rules[$i])' --argjson i "$((pick - 1))" || return 1
    echoContent green " ---> $(t CHAIN_RULE_DELETED)"
}

# 配置多链路分流规则
configureMultiChainRules() {
    local infoFile="${CHAIN_MULTI_INFO}"

    if [[ ! -f "${infoFile}" ]]; then
        echoContent red " ---> $(t CHAIN_NO_CONFIG)"
        return 1
    fi

    # 获取所有链路
    local chains
    chains=$(jq -r '.chains[].name' "${infoFile}")

    if [[ -z "${chains}" ]]; then
        echoContent red " ---> $(t CHAIN_NO_CHAINS)"
        return 1
    fi

    echoContent skyBlue "\n$(t CHAIN_RULES_TITLE)"
    echoContent red "=============================================================="
    local ruleCount action
    ruleCount=$(jq -r '.rules | length' "${infoFile}")
    if ((ruleCount > 0)); then
        echoContent yellow "1.$(t CHAIN_RULE_ADD_ITEM)"
        echoContent yellow "2.$(t CHAIN_RULE_DELETE_ITEM)"
        read -r -p "$(t PROMPT_SELECT): " action
        if [[ "${action}" == "2" ]]; then
            chainDeleteRule "${ruleCount}"
            return $?
        fi
    fi
    echoContent yellow "$(t CHAIN_CURRENT_CHAINS):\n"

    local chainPicked
    chainPickExit "$(t CHAIN_SELECT_CHAIN)" || return 1
    local selectedChain="${chainPicked}"

    echoContent yellow "\n$(t CHAIN_RULE_FOR) [${selectedChain}] $(t CHAIN_RULE_TYPE_SELECT):\n"
    chainReadRule || return 1
    if chainExitIsSni "${selectedChain}" && [[ "${chainRuleType}" != "preset" && "${chainRuleType}" != "custom" && "${chainRuleType}" != "geosite" ]]; then
        echoContent red " ---> $(t CHAIN_EXIT_SNI_NEEDS_DOMAIN)"
        return 1
    fi

    case "${chainRuleType}" in
        preset | custom | ip_cidr | geoip | geosite)
            addRuleToConfig "${chainRuleType}" "${chainRuleValue}" "${selectedChain}" || return 1
            echoContent green " ---> $(t CHAIN_RULE_ADDED): $(chainRuleLabel "${chainRuleType}" "${chainRuleValue}") → ${selectedChain}"
            ;;
        default)
            chainFileModify "${infoFile}" '.default_chain = $name' --arg name "${selectedChain}" || return 1
            echoContent green " ---> $(t CHAIN_SET_DEFAULT_SUCCESS "${selectedChain}")"
            ;;
    esac

    return 0
}

# multiChainRestoreAccounts INFO → 重新配置多链路时带回账号的出口映射：指向还在的链路或直连的留下，其余当场列出、回到跟随默认。
# 指向不存在的链路、指向解锁 SNI 出口（只能当分流规则的目标）、被引用的链路没有 bridge_port，都算非法映射，sing-box 整个合并失败，
# 所以先按 chainAccountReadState 的口径过滤，端口走 chainAccountAssignPorts
multiChainRestoreAccounts() {
    local infoFile=$1 state kept dropped
    [[ -n "${multiChainCarriedAccounts:-}" && "${multiChainCarriedAccounts}" != "{}" ]] || return 0
    state=$(cat "${infoFile}") || return 1
    kept=$(jq -c --argjson old "${multiChainCarriedAccounts}" '([.chains[]? | select(.source != "sni") | .name] + ["direct"]) as $exits
        | $old | with_entries(select(.value as $v | $exits | index($v)))' <<<"${state}") || return 1
    dropped=$(jq -r --argjson kept "${kept}" '[to_entries[] | select(.key as $k | $kept | has($k) | not) | "\(.key)→\(.value)"] | join(", ")' \
        <<<"${multiChainCarriedAccounts}") || return 1
    state=$(jq -c --argjson kept "${kept}" '.accounts = $kept' <<<"${state}") || return 1
    if ! state=$(chainAccountAssignPorts "${state}"); then
        echoContent red " ---> $(t CHAIN_ACCOUNT_NO_BRIDGE_PORT "${CHAIN_BRIDGE_PORT}" "${CHAIN_BRIDGE_PORT_LAST}")"
        return 1
    fi
    writeChainInfoAtomic "${infoFile}" "${state}" || return 1
    [[ "${kept}" != "{}" ]] && echoContent green " ---> $(t CHAIN_ACCOUNT_CARRY_KEPT "$(jq 'length' <<<"${kept}")")"
    [[ -n "${dropped}" ]] && echoContent yellow " ---> $(t CHAIN_ACCOUNT_CARRY_DROPPED "${dropped}")"
    return 0
}

# 完成多链路配置
finalizeMultiChainConfig() {
    local infoFile="${CHAIN_MULTI_INFO}"

    echoContent yellow "\n$(t CHAIN_GENERATING)"

    # 还没有默认出口就问一次，回车或选错都留着直连
    if [[ "$(jq -r '.default_chain' "${infoFile}")" == "direct" ]]; then
        echoContent yellow "\n$(t CHAIN_NO_DEFAULT_SET)"
        echoContent yellow "$(t CHAIN_SET_DEFAULT_NOW)\n"
        local chainPicked
        if chainPickExit "$(t PROMPT_SELECT)" default && [[ "${chainPicked}" != "direct" ]]; then
            chainFileModify "${infoFile}" '.default_chain = $name' --arg name "${chainPicked}" || return 1
            echoContent green " ---> $(t CHAIN_SET_DEFAULT_SUCCESS "${chainPicked}")"
        fi
    fi

    # 检测是否有 Xray 代理协议在运行
    local hasXrayProtocols=false
    # 扫描 xray/conf 下所有已注册代理协议(含 WS/XHTTP/HTTPUpgrade 等，见 lib/protocol-registry.sh)；
    # 仅查 02/07/04 会漏掉 XHTTP 等 → hasXrayProtocols=false → 不建桥接/不改路由 → 链路静默失效
    local _xrayProtos; _xrayProtos=$(scanInstalledProtocols "${XRAY_CONF_DIR}/")
    if [[ -n "${_xrayProtos//,/}" ]]; then
        hasXrayProtocols=true
        echoContent green " ---> $(t CHAIN_XRAY_DETECTED)"
    fi

    multiChainRestoreAccounts "${infoFile}" || return 1
    chainFileModify "${infoFile}" '.has_xray = $hasXray' --argjson hasXray "${hasXrayProtocols}" || return 1
    chainWiringSync || return 1

    if ! generateMultiChainRouteConfig; then
        echoContent red " ---> $(t CHAIN_RELAY_ROUTE_FAILED)"
        return 1
    fi

    # Xray 先用上桥，sing-box 起不来时账号留在链路上，避免静默直连。sniff/resolve 由 sing-box 路由提供。
    if [[ "${hasXrayProtocols}" == "true" ]]; then
        configureXrayForMultiChain || return 1
    fi

    echoContent yellow "$(t CHAIN_MERGING_SINGBOX)"
    echoContent yellow "$(t CHAIN_STARTING_SINGBOX)"
    chainRestartSingBox || return 1
    echoContent green " ---> $(t CHAIN_SINGBOX_START_SUCCESS)"

    # 显示配置摘要
    showMultiChainSummary

    # 测试连通性
    echoContent yellow "\n$(t CHAIN_TESTING_CONNECTIVITY)"
    sleep 2
    testMultiChainConnection
}

# chainIsExitMachine → 0=本机是链式出口（有出口状态、没有中继状态；中继覆盖出口时旧的出口状态可能还留着）
chainIsExitMachine() {
    [[ -f "${CHAIN_EXIT_INFO}" && ! -f "${CHAIN_RELAY_INFO}" ]]
}

# generateMultiChainRouteConfig → 写 chain_route.json：入口的出口表与分流规则，加上本机当链式出口时收进来的那一路。
# 出口机没有入口状态时当成「没有出口、没有规则、默认直连」；经链路进来的流量和本机自己的流量走同一张规则表。
# 状态读不懂或路由没生成出来返回 1，原来的 chain_route.json 不动：调用方必须查，不查的话旧路由照样合并得过、改动却没生效
generateMultiChainRouteConfig() {
    local state='{"chains":[],"rules":[],"default_chain":"direct","has_xray":false}' isEntry=false exitStrategy=""
    if [[ -f "${CHAIN_MULTI_INFO}" ]]; then
        state=$(jq -ce 'select(type == "object")' "${CHAIN_MULTI_INFO}" 2>/dev/null) || return 1
        isEntry=true
    fi

    # 获取默认链路
    local defaultChain
    defaultChain=$(jq -r '.default_chain' <<<"${state}")

    # 获取是否有 Xray
    local hasXray
    hasXray=$(jq -r '.has_xray' <<<"${state}")

    local routeRules="[]"
    # 规则前的 resolve 与 SNI 的 override_address 要看出口条目；只取这几项，密钥不进命令行
    local match exits
    exits=$(jq -c '{chains: [.chains[]? | {name, source, family, server}], default_chain}' <<<"${state}")
    local ruleSetDefs="[]"
    local usedRuleSets=""

    # 有 SOCKS5 桥（Xray 来的流量）时只 prepend sniff：解析留到第一条按 IP 的规则前（chainRouteLazyResolve）。
    # 不要在这里 prepend 终态规则（如 inbound→outbound:defaultChain），那会让预设分流永远不命中。
    if [[ "${hasXray}" == "true" ]]; then
        routeRules=$(echo "${routeRules}" | jq '. + [{"inbound":"chain_bridge_in","action":"sniff","timeout":"1s"}]')
    fi
    if chainIsExitMachine; then
        exitStrategy=$(jq -r '.domain_strategy // ""' "${CHAIN_EXIT_INFO}")
        routeRules=$(echo "${routeRules}" | jq '. + [{"inbound":"chain_inbound","action":"sniff","timeout":"1s"}]')
    fi

    # 处理预设规则
    local rules
    rules=$(jq -c '.rules[]' <<<"${state}" 2>/dev/null)

    while IFS= read -r rule; do
        [[ -z "${rule}" ]] && continue

        local ruleType ruleValue ruleChain
        ruleType=$(echo "${rule}" | jq -r '.type')
        ruleValue=$(echo "${rule}" | jq -r '.value')
        ruleChain=$(echo "${rule}" | jq -r '.chain')
        match=""

        if [[ "${ruleType}" == "preset" || "${ruleType}" == "geosite" ]]; then
            # 预设是固定的一组 geosite 规则集，geosite 规则的值就是逗号分隔的分类名
            local rulesets
            if [[ "${ruleType}" == "preset" ]]; then
                rulesets=$(getPresetRulesets "${ruleValue}")
            else
                rulesets="geosite-${ruleValue//,/,geosite-}"
            fi

            IFS=',' read -ra rulesetArray <<< "${rulesets}"
            local rulesetNames="[]"

            for ruleset in "${rulesetArray[@]}"; do
                rulesetNames=$(echo "${rulesetNames}" | jq --arg rs "${ruleset}" '. + [$rs]')

                # 规则集只定义一次，按整名比：google 与 google-play 这类互为前缀
                if [[ "${usedRuleSets}," != *",${ruleset},"* ]]; then
                    usedRuleSets="${usedRuleSets},${ruleset}"
                    ruleSetDefs=$(jq -c --argjson set "$(multiChainRuleSetDef "${ruleset}")" '. + [$set]' <<<"${ruleSetDefs}") || return 1
                fi
            done

            # 添加路由规则
            match=$(jq -cn --argjson rs "${rulesetNames}" '{rule_set: $rs}')

        elif [[ "${ruleType}" == "custom" ]]; then
            # 自定义域名规则：存量状态里的大写也转小写，sing-box 按大写写的规则永远不命中
            local domains="[]"
            IFS=',' read -ra domainArray <<< "${ruleValue}"
            for domain in "${domainArray[@]}"; do
                domain=$(echo "${domain}" | xargs)  # trim
                [[ -n "${domain}" ]] || continue
                domains=$(echo "${domains}" | jq --arg d "${domain}" '. + [$d | ascii_downcase]')
            done

            # 一项都不剩的规则不写：没有条件的规则会把所有流量都收走
            [[ "$(jq 'length' <<<"${domains}")" == "0" ]] || match=$(jq -cn --argjson ds "${domains}" '{domain_suffix: $ds}')

        elif [[ "${ruleType}" == "ip_cidr" ]]; then
            # IP CIDR 规则
            local ipCidrs="[]"
            IFS=',' read -ra cidrArray <<< "${ruleValue}"
            for cidr in "${cidrArray[@]}"; do
                cidr=$(echo "${cidr}" | xargs)  # trim
                [[ -n "${cidr}" ]] || continue
                ipCidrs=$(echo "${ipCidrs}" | jq --arg c "${cidr}" '. + [$c]')
            done

            [[ "$(jq 'length' <<<"${ipCidrs}")" == "0" ]] || match=$(jq -cn --argjson ips "${ipCidrs}" '{ip_cidr: $ips}')

        elif [[ "${ruleType}" == "geoip" ]]; then
            # GeoIP 规则
            local geoipTag="geoip-${ruleValue}"

            # 如果规则集未添加，添加定义
            if [[ "${usedRuleSets}," != *",${geoipTag},"* ]]; then
                usedRuleSets="${usedRuleSets},${geoipTag}"
                ruleSetDefs=$(jq -c --argjson set "$(multiChainRuleSetDef "${geoipTag}")" '. + [$set]' <<<"${ruleSetDefs}") || return 1
            fi

            # 添加路由规则
            match=$(jq -cn --arg rs "${geoipTag}" '{rule_set: [$rs]}')
        fi
        [[ -n "${match}" ]] || continue
        routeRules=$(jq -c --argjson m "${match}" --arg chain "${ruleChain}" --argjson exits "${exits}" "$(chainExitDefs)"'
            (first($exits.chains[] | select(.name == $chain)) // {}) as $e | ($e | exitResolver) as $r
            | . + [(if $r then $m + {action: "resolve"} + $r else empty end),
                   $m + {outbound: $chain} + (if $e.source == "sni" then {override_address: $e.server} else {} end)]' <<<"${routeRules}")
    done <<< "${rules}"
    # 出口机：落到直连的链路流量按建出口时选的地址族策略解析（覆盖掉惰性解析的结果）；最后一条把链路流量交给默认出口，
    # 别的片段排在后面的规则管不到它
    if chainIsExitMachine && [[ -n "${exitStrategy}" && "${defaultChain}" == "direct" ]]; then
        routeRules=$(jq -c --arg s "${exitStrategy}" '. + [{inbound: "chain_inbound", action: "resolve", strategy: $s}]' <<<"${routeRules}")
    fi
    routeRules=$(jq -c --argjson exits "${exits}" "$(chainExitDefs)"'
        (first($exits.chains[] | select(.name == $exits.default_chain)) // {} | exitResolver) as $r
        | if $r then . + [{action: "resolve"} + $r] else . end' <<<"${routeRules}")
    if chainIsExitMachine; then
        routeRules=$(jq -c --arg d "${defaultChain}" '. + [{inbound: ["chain_inbound"], outbound: $d}]' <<<"${routeRules}")
    fi

    # 确保 direct 出站存在（不写 domain_strategy，详见 ensureSingBoxInstalled 注释）
    if [[ ! -f "${SINGBOX_FRAGMENT_DIR}/01_direct_outbound.json" ]]; then
        singBoxConfigPath="${SINGBOX_FRAGMENT_DIR}/" ensureDirectOutbound || return 1
    fi

    # 生成最终路由配置
    local finalOutbound="${defaultChain}"

    # 构建完整的路由配置 JSON；default_domain_resolver 见 chainExit 注释，1.13 起必填
    # 有远程规则集就开 cache_file：sing-box 起步时下载不到任何一个规则集就整个退出，有缓存的机器断了 GitHub 也能起；
    # 路径写死在 sing-box 目录下，不然按服务的 WorkingDirectory 落到 /root
    local routeConfig
    routeConfig=$(jq -n \
        --argjson rules "${routeRules}" \
        --argjson ruleSets "${ruleSetDefs}" \
        --arg final "${finalOutbound}" \
        --arg cache "${SINGBOX_CONF_DIR}/cache.db" \
        --argjson entry "${isEntry}" \
        '{
            "route": ((if $entry then {"rule_set": $ruleSets} else {} end) + {
                "rules": $rules,
                "final": $final
            } + (if $entry then {"auto_detect_interface": true} else {} end) + {
                "default_domain_resolver": "google"
            })
        } + (if ($ruleSets | length) > 0 then {experimental: {cache_file: {enabled: true, path: $cache}}} else {} end)' | chainRouteLazyResolve)

    jsonWriteFile "${SINGBOX_FRAGMENT_DIR}/chain_route.json" "${routeConfig}" false
}

# 配置 Xray 链式转发
configureXrayForMultiChain() {
    echoContent yellow "$(t CHAIN_CONFIGURING_XRAY)"
    echoContent yellow "$(t CHAIN_RESTARTING_XRAY)"
    restartXray

    sleep 1
    if xrayDaemonRunning; then
        echoContent green " ---> $(t CHAIN_XRAY_RESTART_SUCCESS)"
    else
        echoContent red " ---> $(t CHAIN_XRAY_RESTART_FAILED)"
        echoContent yellow "$(t CHAIN_XRAY_CHECK_CONFIG) ${XRAY_BIN} run -confdir ${XRAY_CONF_DIR}"
    fi
}

# xrayChainUnwired → 有出口表、装了 Xray 协议、表里却没接：链路对 Xray 账号不起作用，它们的流量从本机直连出去
xrayChainUnwired() {
    [[ -f "${CHAIN_MULTI_INFO}" ]] && ! chainXrayWired && [[ -n "$(scanInstalledProtocols "${XRAY_CONF_DIR}/" 2>/dev/null | tr -d ',')" ]]
}

# multiChainEnsureXrayWired → 多链路改动前把没接上的 Xray 接进来（链路配好后才装的 Xray）：表里置 has_xray、两份片段当场落，
# 重启交给随后的 reloadCore。要在生成路由与合并之前调，桥的 sniff 规则跟着 has_xray 走
multiChainEnsureXrayWired() {
    xrayChainUnwired || return 0
    echoContent yellow "$(t CHAIN_CONFIGURING_XRAY)"
    chainFileModify "${CHAIN_MULTI_INFO}" '.has_xray = true' || return 1
    chainWiringSync
}

# 显示多链路配置摘要
showMultiChainSummary() {
    local infoFile="${CHAIN_MULTI_INFO}"

    echoContent green "\n=============================================================="
    echoContent green "$(t CHAIN_CONFIG_COMPLETE)"
    echoContent green "=============================================================="

    local chainCount
    chainCount=$(jq '.chains | length' "${infoFile}")

    echoContent yellow "\n$(t CHAIN_CONFIGURED_COUNT "${chainCount}"):\n"

    # 表头
    printf "  %-15s %-20s %-20s\n" "$(t CHAIN_SUMMARY_NAME)" "$(t CHAIN_SUMMARY_TARGET)" "$(t CHAIN_SUMMARY_RULES)"
    printf "  %-15s %-20s %-20s\n" "---------------" "--------------------" "--------------------"

    # 遍历链路
    local chains defaultChain
    chains=$(jq -c '.chains[]' "${infoFile}")
    defaultChain=$(jq -r '.default_chain' "${infoFile}")

    while IFS= read -r chain; do
        local name
        name=$(echo "${chain}" | jq -r '.name')

        # 获取此链路的规则
        local ruleDesc
        ruleDesc="$(t CHAIN_RULE_PENDING)"
        local rules
        rules=$(jq -r ".rules[] | select(.chain == \"${name}\") | .type + \":\" + .value" "${infoFile}" 2>/dev/null)

        if [[ -n "${rules}" ]]; then
            local firstRule
            firstRule=$(echo "${rules}" | head -1)
            local ruleType ruleValue
            ruleType=$(echo "${firstRule}" | cut -d: -f1)
            ruleValue=$(echo "${firstRule}" | cut -d: -f2-)

            ruleDesc=$(chainRuleLabel "${ruleType}" "${ruleValue}")
        fi

        if [[ "${name}" == "${defaultChain}" ]]; then
            ruleDesc="$(t CHAIN_DEFAULT_ALL_TRAFFIC)"
        fi

        printf "  %-15s %-20s %-20s\n" "${name}" "$(chainExitTarget "${chain}")" "${ruleDesc}"
    done <<< "${chains}"

    if [[ "${defaultChain}" == "direct" ]]; then
        echoContent yellow "\n$(t CHAIN_DEFAULT_OUTBOUND_DIRECT)"
    else
        echoContent yellow "\n$(t CHAIN_DEFAULT_OUTBOUND): ${defaultChain}"
    fi
}

# 并行测试多链路连通性
testMultiChainConnection() {
    local infoFile="${CHAIN_MULTI_INFO}"

    if [[ ! -f "${infoFile}" ]]; then
        # 如果不是多链路模式，使用原有测试函数
        testChainConnection
        return $?
    fi

    echoContent skyBlue "\n$(t CHAIN_TEST_MULTI_TITLE)"
    echoContent red "=============================================================="

    local chains
    chains=$(jq -c '.chains[]' "${infoFile}")
    local chainCount
    chainCount=$(jq '.chains | length' "${infoFile}")
    if [[ "${chainCount}" == "0" ]]; then
        echoContent yellow " ---> $(t CHAIN_NO_CHAINS)"
        return 0
    fi

    echoContent yellow "$(t CHAIN_TESTING_PARALLEL "${chainCount}")\n"

    # 创建临时目录存放测试结果
    local tmpDir
    tmpDir=$(mktemp -d)

    # 并行测试每条链路
    local pids=""
    local index=0

    while IFS= read -r chain; do
        local name target
        name=$(echo "${chain}" | jq -r '.name')
        target=$(chainExitTarget "${chain}")
        # 本机 IPv4 / IPv6、解锁 DNS / SNI 从这台机器自己的地址出去，没有可比的出口 IP，不测
        if jq -e '.source == "local" or .source == "dns" or .source == "sni"' <<<"${chain}" >/dev/null; then
            echo "${name}|${target}|skip||" >"${tmpDir}/result_${index}"
            ((index++))
            continue
        fi

        # 按链路自己的出站真取一次出口 IP（只看出口端口的话，密钥不对、经中继的链路照样报通）
        (
            local result="fail" took="" outIP="" startTime
            startTime=$(date +%s%N)
            if outIP=$(singBoxProbeExitIP "$(jq -c '{outbounds: (.outbounds // []), endpoints: (.endpoints // [])}' "${SINGBOX_FRAGMENT_DIR}/chain_outbound_${name}.json" 2>/dev/null)" "${name}"); then
                result="pass"
                took=$(( ($(date +%s%N) - startTime) / 1000000 ))
            fi
            echo "${name}|${target}|${result}|${took}|${outIP}" > "${tmpDir}/result_${index}"
        ) &

        pids="${pids} $!"
        ((index++))
    done <<< "${chains}"

    # 等待所有测试完成
    for pid in ${pids}; do
        wait "${pid}" 2>/dev/null
    done

    # 读取并显示结果
    local passCount=0
    local failCount=0

    for resultFile in "${tmpDir}"/result_*; do
        if [[ -f "${resultFile}" ]]; then
            local name target status took outIP
            IFS='|' read -r name target status took outIP <"${resultFile}"

            if [[ "${status}" == "skip" ]]; then
                echoContent yellow "  • ${name} (${target}) - $(t CHAIN_TEST_LOCAL_SKIPPED)"
            elif [[ "${status}" == "pass" ]]; then
                echoContent green "  ✅ ${name} (${target}) - $(t CHAIN_TEST_PROBE_OK "${outIP}" "${took}")"
                ((passCount++))
            else
                echoContent red "  ❌ ${name} (${target}) - $(t CHAIN_TEST_CONN_FAIL)"
                ((failCount++))
            fi
        fi
    done

    # 清理临时文件
    rm -rf "${tmpDir}"

    # 显示汇总
    echoContent yellow "\n$(t CHAIN_TEST_COMPLETE "${passCount}" "${failCount}")"

    if [[ ${failCount} -gt 0 ]]; then
        echoContent yellow "\n$(t CHAIN_TEST_CHECK_HINT)"
        echoContent yellow "  $(t CHAIN_TEST_CHECK_1)"
        echoContent yellow "  $(t CHAIN_TEST_CHECK_2)"
        echoContent yellow "  $(t CHAIN_TEST_CHECK_3)"
    fi
}

# 显示多链路状态
showMultiChainStatus() {
    local infoFile="${CHAIN_MULTI_INFO}"

    if [[ ! -f "${infoFile}" ]]; then
        return 1
    fi

    local status="❌ $(t CHAIN_STATUS_STOPPED)"
    if singBoxDaemonRunning; then
        status="✅ $(t CHAIN_STATUS_RUNNING)"
    fi

    local chainCount
    chainCount=$(jq '.chains | length' "${infoFile}")
    local defaultChain
    defaultChain=$(jq -r '.default_chain' "${infoFile}")

    echoContent green "╔══════════════════════════════════════════════════════════════╗"
    echoContent green "║  $(t MENU_CHAIN_PROXY)"
    echoContent green "╠══════════════════════════════════════════════════════════════╣"
    echoContent yellow "  $(t CHAIN_STATUS_ROLE): $(t CHAIN_STATUS_ROLE_ENTRY)"
    echoContent yellow "  $(t CHAIN_STATUS_RUN): ${status}"
    xrayChainUnwired && echoContent yellow "  ⚠ $(t CHAIN_STATUS_XRAY_UNWIRED)"
    echoContent yellow "  $(t CHAIN_STATUS_COUNT): ${chainCount}"
    echoContent yellow "  $(t CHAIN_DEFAULT_OUTBOUND): ${defaultChain}"
    echoContent green "╠══════════════════════════════════════════════════════════════╣"
    echoContent yellow "  $(t CHAIN_STATUS_DETAILS):"
    [[ "${chainCount}" == "0" ]] && echoContent yellow "    $(t CHAIN_NO_CHAINS)"

    # 出口表可以是空的（入口删光了出口表照留）：用进程替换读，空列表一轮都不跑，`<<<` 会多跑一轮空行
    while IFS= read -r chain; do
        local name
        name=$(echo "${chain}" | jq -r '.name')

        local defaultMark=""
        if [[ "${name}" == "${defaultChain}" ]]; then
            defaultMark=" $(t CHAIN_STATUS_DEFAULT_MARK)"
        fi

        echoContent yellow "    • ${name}: $(chainExitTarget "${chain}")${defaultMark}"
    done < <(jq -c '.chains[]' "${infoFile}")

    echoContent green "╚══════════════════════════════════════════════════════════════╝"

    return 0
}

# multiChainAddChain → 往已有多链路里加一条：加完出站要重建路由、合并、重载，只加出站的话新链路的分流规则一直不生效
multiChainAddChain() {
    local tableBefore
    tableBefore=$(cat "${CHAIN_MULTI_INFO}" 2>/dev/null)
    multiChainAddOne
    case $? in
        0) ;;
        2) return 0 ;;
        *) return 1 ;;
    esac
    chainCommitTable "${tableBefore}" "$(t CHAIN_MERGE_FAILED_ADD)" || return 1
    echoContent green " ---> $(t CHAIN_CONFIG_UPDATED)"
}

# 多链路高级管理菜单
multiChainAdvancedMenu() {
    local tableBefore
    echoContent skyBlue "\n$(t CHAIN_ADV_TITLE)"
    echoContent red "=============================================================="

    echoContent yellow "1.$(t CHAIN_ADV_ADD)"
    echoContent yellow "2.$(t CHAIN_ADV_REMOVE)"
    echoContent yellow "3.$(t CHAIN_RULES_TITLE)"
    echoContent yellow "4.$(t CHAIN_ADV_DEFAULT)"
    echoContent yellow "5.$(t CHAIN_ADV_DETAIL)"
    chainIsExitMachine && echoContent yellow "6.$(t CHAIN_ADVANCED_EXIT_ITEM)"

    read -r -p "$(t PROMPT_SELECT):" selectType

    case ${selectType} in
    1)
        multiChainAddChain
        ;;
    2)
        removeMultiChainOutbound
        ;;
    3)
        tableBefore=$(cat "${CHAIN_MULTI_INFO}" 2>/dev/null)
        configureMultiChainRules || return 1
        chainCommitTable "${tableBefore}" "$(t CHAIN_MERGE_FAILED_RULES)" || return 1
        echoContent green " ---> $(t CHAIN_CONFIG_UPDATED)"
        ;;
    4)
        setDefaultChain
        ;;
    5)
        showMultiChainDetailConfig
        ;;
    6)
        if chainIsExitMachine; then
            chainProxyAdvanced role
        fi
        ;;
    esac
}

# 删除链路
removeMultiChainOutbound() {
    local infoFile="${CHAIN_MULTI_INFO}"

    if [[ ! -f "${infoFile}" ]]; then
        echoContent red " ---> $(t CHAIN_NO_CONFIG)"
        return 1
    fi

    echoContent yellow "\n$(t CHAIN_CURRENT_CHAINS):\n"

    local chainCount
    chainCount=$(jq '.chains | length' "${infoFile}")

    if [[ ${chainCount} -lt 1 ]]; then
        echoContent red " ---> $(t CHAIN_REMOVE_NONE)"
        return 1
    fi

    local chainPicked
    chainPickExit "$(t CHAIN_REMOVE_PICK)" || return 1
    local selectedChain="${chainPicked}"

    # 还有账号指定它为出口就不删：删了它们只能改走别的出口或直连，那是车主没选过的去向
    local mappedAccounts
    mappedAccounts=$(jq -r --arg n "${selectedChain}" '[(.accounts // {}) | to_entries[] | select(.value == $n) | .key] | join(", ")' "${infoFile}") || return 1
    if [[ -n "${mappedAccounts}" ]]; then
        echoContent red " ---> $(t CHAIN_ACCOUNT_EXIT_IN_USE "${selectedChain}" "${mappedAccounts}")"
        return 1
    fi

    echoContent yellow "\n$(t CHAIN_REMOVE_ONE_CONFIRM "${selectedChain}")"
    read -r -p "$(t CONFIRM): " confirmDelete

    if ! isYesInput "${confirmDelete}"; then
        return 0
    fi

    # 先改状态再删片段：状态没写成就什么都不动。删的是默认出口时默认回到直连
    local wasDefault
    wasDefault=$(jq -r ".default_chain" "${infoFile}")
    chainFileModify "${infoFile}" '.chains = [.chains[] | select(.name != $name)] | .rules = [.rules[] | select(.chain != $name)]
        | if .default_chain == $name then .default_chain = "direct" else . end' --arg name "${selectedChain}" || return 1
    rm -f "${SINGBOX_FRAGMENT_DIR}/chain_outbound_${selectedChain}.json"
    if [[ "${wasDefault}" == "${selectedChain}" ]]; then
        echoContent yellow " ---> $(t CHAIN_DEFAULT_RESET_DIRECT)"
    fi

    # 出口机删光自己加的出口就撤掉出口表与 Xray 那一跳，回到没加之前：留着空表，状态页与 3 → 4 仍按「有出口表」走
    if chainIsExitMachine && [[ "$(jq '.chains | length' "${infoFile}")" == "0" ]]; then
        rm -f "${infoFile}"
        xrayChainUnwire
        echoContent yellow " ---> $(t CHAIN_EXIT_TABLE_REMOVED)"
    else
        multiChainEnsureXrayWired
    fi
    # 不改回：删除后还合并不过，原因在剩下的配置里，改回的话坏出口就没法一个个删掉来修
    if ! generateMultiChainRouteConfig || ! singBoxMergeConfig; then
        echoContent yellow " ---> $(t CHAIN_REMOVE_ONE_MERGE_WARN)"
    fi
    reloadCore

    echoContent green " ---> $(t CHAIN_REMOVE_ONE_DONE "${selectedChain}")"
}

# 设置默认链路
setDefaultChain() {
    local infoFile="${CHAIN_MULTI_INFO}" chainPicked newDefault

    if [[ ! -f "${infoFile}" ]]; then
        echoContent red " ---> $(t CHAIN_NO_CONFIG)"
        return 1
    fi

    echoContent yellow "\n$(t CHAIN_DEFAULT_PICK):\n"
    chainPickExit "$(t PROMPT_SELECT)" default || return 1
    newDefault=${chainPicked}
    # 没换就不重启内核：重启会断开所有在用的连接
    if [[ "${newDefault}" == "$(jq -r '.default_chain' "${infoFile}")" ]]; then
        echoContent green " ---> $(t CHAIN_DEFAULT_SET_DONE "${newDefault}")"
        return 0
    fi

    local tableBefore
    tableBefore=$(cat "${infoFile}")
    chainFileModify "${infoFile}" '.default_chain = $name' --arg name "${newDefault}" || return 1
    chainCommitTable "${tableBefore}" "$(t CHAIN_MERGE_FAILED_DEFAULT)" || return 1

    echoContent green " ---> $(t CHAIN_DEFAULT_SET_DONE "${newDefault}")"
}

# 显示多链路详细配置
showMultiChainDetailConfig() {
    echoContent skyBlue "\n$(t CHAIN_ADV_DETAIL_TITLE)"
    echoContent red "=============================================================="

    if [[ -f "${CHAIN_MULTI_INFO}" ]]; then
        echoContent yellow "\n$(t CHAIN_DETAIL_STATE chain_multi_info.json)"
        jq . ${CHAIN_MULTI_INFO}
    fi

    echoContent yellow "\n$(t CHAIN_DETAIL_EXITS)"
    for f in ${SINGBOX_FRAGMENT_DIR}/chain_outbound_*.json; do
        if [[ -f "${f}" ]]; then
            echoContent yellow "\n$(basename "${f}"):"
            jq . "${f}"
        fi
    done

    if [[ -f "${SINGBOX_FRAGMENT_DIR}/chain_route.json" ]]; then
        echoContent yellow "\n$(t CHAIN_DETAIL_ROUTE chain_route.json)"
        jq . ${SINGBOX_FRAGMENT_DIR}/chain_route.json
    fi
}

# ======================= 多链路分流功能结束 =======================

# ======================= 链式代理功能结束 =======================

# ======================= 外部节点功能开始 =======================

# 初始化外部节点配置文件
initExternalNodeFile() {
    local confDir="${SINGBOX_CONF_DIR}"
    mkdir -p "${confDir}"

    if [[ ! -f "${EXTERNAL_NODE_FILE}" ]]; then
        # 原子写入，避免中断导致半写文件被下游 jq 读到
        writeChainInfoAtomic "${EXTERNAL_NODE_FILE}" '{"nodes": []}' || return 1
        chmod 600 "${EXTERNAL_NODE_FILE}"
    fi
}

# 生成唯一节点ID
generateNodeId() {
    echo "ext_$(date +%s)_${RANDOM}"
}

# 获取外部节点数量
getExternalNodeCount() {
    initExternalNodeFile
    jq -r '.nodes | length' "${EXTERNAL_NODE_FILE}" 2>/dev/null || echo "0"
}

# addExternalNodeToFile NODE_JSON → 往外部节点库加一个节点；写不成返回 1，原文件不动
addExternalNodeToFile() {
    initExternalNodeFile || return 1
    chainFileModify "${EXTERNAL_NODE_FILE}" '.nodes += [$node]' --argjson node "$1" || return 1
    chmod 600 "${EXTERNAL_NODE_FILE}"
}

# removeExternalNodeFromFile ID → 从外部节点库删掉这个节点；写不成返回 1，原文件不动
removeExternalNodeFromFile() {
    initExternalNodeFile || return 1
    chainFileModify "${EXTERNAL_NODE_FILE}" '.nodes = [.nodes[] | select(.id != $id)]' --arg id "$1" || return 1
    chmod 600 "${EXTERNAL_NODE_FILE}"
}

# 获取单个节点信息
getExternalNodeById() {
    local nodeId="$1"
    initExternalNodeFile
    jq -r --arg id "${nodeId}" '.nodes[] | select(.id == $id)' "${EXTERNAL_NODE_FILE}" 2>/dev/null
}

# Shadowsocks 加密方式列表
SS_METHODS=(
    "aes-128-gcm"
    "aes-256-gcm"
    "chacha20-ietf-poly1305"
    "xchacha20-ietf-poly1305"
    "2022-blake3-aes-128-gcm"
    "2022-blake3-aes-256-gcm"
    "2022-blake3-chacha20-poly1305"
)

# 显示加密方式选择菜单。调用方用 $() 接结果，菜单必须走 stderr，否则菜单文字一起存进节点，sing-box 合并必败
selectSSMethod() {
    echoContent yellow "\n$(t EXT_SELECT_METHOD):" >&2
    local i=1
    for method in "${SS_METHODS[@]}"; do
        echoContent yellow "  ${i}. ${method}" >&2
        ((i++))
    done

    read -r -p "$(t PROMPT_SELECT): " methodIndex
    if [[ "${methodIndex}" -ge 1 && "${methodIndex}" -le ${#SS_METHODS[@]} ]]; then
        echo "${SS_METHODS[$((methodIndex-1))]}"
    else
        echo "aes-256-gcm"
    fi
}

# 手动添加 Shadowsocks 节点
addExternalNodeSS() {
    echoContent skyBlue "\n$(t EXT_ADD_SS)"
    echoContent red "=============================================================="

    # 服务器地址
    read -r -p "$(t EXT_INPUT_SERVER): " server
    if [[ -z "${server}" ]]; then
        echoContent red " ---> $(t EXT_SERVER_REQUIRED)"
        return 1
    fi

    # 端口
    read -r -p "$(t EXT_INPUT_PORT): " port
    if [[ -z "${port}" || ! "${port}" =~ ^[0-9]+$ ]]; then
        echoContent red " ---> $(t EXT_PORT_INVALID)"
        return 1
    fi
    _linkCheckEndpoint "${server}" "${port}" || return 1

    # 加密方式
    local method
    method=$(selectSSMethod)

    # 密码
    read -r -p "$(t EXT_INPUT_PASSWORD): " password
    if [[ -z "${password}" ]]; then
        echoContent red " ---> $(t EXT_PASSWORD_REQUIRED)"
        return 1
    fi

    # 节点名称
    read -r -p "$(t EXT_INPUT_NAME) [SS-${server}]: " nodeName
    if [[ -z "${nodeName}" ]]; then
        nodeName="SS-${server}"
    fi

    # 生成节点JSON
    local nodeId
    nodeId=$(generateNodeId)
    local nodeJson
    nodeJson=$(jq -n \
        --arg id "${nodeId}" \
        --arg name "${nodeName}" \
        --arg server "${server}" \
        --argjson server_port "${port}" \
        --arg method "${method}" \
        --arg password "${password}" \
        --arg created_at "$(date -Iseconds)" \
        '{id: $id, name: $name, type: "shadowsocks", server: $server, server_port: $server_port, method: $method, password: $password, enabled: true, created_at: $created_at}')

    # 添加到配置文件
    addExternalNodeToFile "${nodeJson}" || return 1

    echoContent green "\n ---> $(t EXT_NODE_ADDED): ${nodeName}"
    echoContent yellow " ---> ID: ${nodeId}"
}

# 手动添加 SOCKS5 节点
addExternalNodeSOCKS() {
    echoContent skyBlue "\n$(t EXT_ADD_SOCKS)"
    echoContent red "=============================================================="

    # 服务器地址
    read -r -p "$(t EXT_INPUT_SERVER): " server
    if [[ -z "${server}" ]]; then
        echoContent red " ---> $(t EXT_SERVER_REQUIRED)"
        return 1
    fi

    # 端口
    read -r -p "$(t EXT_INPUT_PORT): " port
    if [[ -z "${port}" || ! "${port}" =~ ^[0-9]+$ ]]; then
        echoContent red " ---> $(t EXT_PORT_INVALID)"
        return 1
    fi
    _linkCheckEndpoint "${server}" "${port}" || return 1

    # 用户名 (可选)
    read -r -p "$(t EXT_INPUT_USERNAME) ($(t OPTIONAL)): " username

    # 密码 (可选)
    local password=""
    if [[ -n "${username}" ]]; then
        read -r -p "$(t EXT_INPUT_PASSWORD): " password
    fi

    # 节点名称
    read -r -p "$(t EXT_INPUT_NAME) [SOCKS5-${server}]: " nodeName
    if [[ -z "${nodeName}" ]]; then
        nodeName="SOCKS5-${server}"
    fi

    # 生成节点JSON
    local nodeId
    nodeId=$(generateNodeId)
    local nodeJson

    if [[ -n "${username}" ]]; then
        nodeJson=$(jq -n \
            --arg id "${nodeId}" \
            --arg name "${nodeName}" \
            --arg server "${server}" \
            --argjson server_port "${port}" \
            --arg username "${username}" \
            --arg password "${password}" \
            --arg created_at "$(date -Iseconds)" \
            '{id: $id, name: $name, type: "socks", server: $server, server_port: $server_port, version: "5", username: $username, password: $password, enabled: true, created_at: $created_at}')
    else
        nodeJson=$(jq -n \
            --arg id "${nodeId}" \
            --arg name "${nodeName}" \
            --arg server "${server}" \
            --argjson server_port "${port}" \
            --arg created_at "$(date -Iseconds)" \
            '{id: $id, name: $name, type: "socks", server: $server, server_port: $server_port, version: "5", enabled: true, created_at: $created_at}')
    fi

    # 添加到配置文件
    addExternalNodeToFile "${nodeJson}" || return 1

    echoContent green "\n ---> $(t EXT_NODE_ADDED): ${nodeName}"
    echoContent yellow " ---> ID: ${nodeId}"
}

# 手动添加 Trojan 节点
addExternalNodeTrojan() {
    echoContent skyBlue "\n$(t EXT_ADD_TROJAN)"
    echoContent red "=============================================================="

    # 服务器地址
    read -r -p "$(t EXT_INPUT_SERVER): " server
    if [[ -z "${server}" ]]; then
        echoContent red " ---> $(t EXT_SERVER_REQUIRED)"
        return 1
    fi

    # 端口
    read -r -p "$(t EXT_INPUT_PORT) [443]: " port
    if [[ -z "${port}" ]]; then
        port=443
    fi
    if [[ ! "${port}" =~ ^[0-9]+$ ]]; then
        echoContent red " ---> $(t EXT_PORT_INVALID)"
        return 1
    fi
    _linkCheckEndpoint "${server}" "${port}" || return 1

    # 密码
    read -r -p "$(t EXT_INPUT_PASSWORD): " password
    if [[ -z "${password}" ]]; then
        echoContent red " ---> $(t EXT_PASSWORD_REQUIRED)"
        return 1
    fi

    # SNI (可选)
    read -r -p "$(t EXT_INPUT_SNI) [${server}]: " sni
    if [[ -z "${sni}" ]]; then
        sni="${server}"
    fi

    # 是否跳过证书验证
    echoContent yellow "\n$(t EXT_SKIP_CERT_VERIFY)?"
    echoContent yellow "  1. $(t NO) ($(t RECOMMENDED))"
    echoContent yellow "  2. $(t YES)"
    read -r -p "$(t PROMPT_SELECT) [1]: " insecureChoice
    local insecure="false"
    if [[ "${insecureChoice}" == "2" ]]; then
        insecure="true"
    fi

    # 节点名称
    read -r -p "$(t EXT_INPUT_NAME) [Trojan-${server}]: " nodeName
    if [[ -z "${nodeName}" ]]; then
        nodeName="Trojan-${server}"
    fi

    # 生成节点JSON
    local nodeId
    nodeId=$(generateNodeId)
    local nodeJson
    nodeJson=$(jq -n \
        --arg id "${nodeId}" \
        --arg name "${nodeName}" \
        --arg server "${server}" \
        --argjson server_port "${port}" \
        --arg password "${password}" \
        --arg sni "${sni}" \
        --argjson insecure "${insecure}" \
        --arg created_at "$(date -Iseconds)" \
        '{id: $id, name: $name, type: "trojan", server: $server, server_port: $server_port, password: $password, tls: {enabled: true, server_name: $sni, insecure: $insecure, alpn: ["h2", "http/1.1"]}, enabled: true, created_at: $created_at}')

    # 添加到配置文件
    addExternalNodeToFile "${nodeJson}" || return 1

    echoContent green "\n ---> $(t EXT_NODE_ADDED): ${nodeName}"
    echoContent yellow " ---> ID: ${nodeId}"
}

# 兼容 url-safe (RFC 4648 §5) 与 standard (§4) 两种 base64 字母表 + 自动补 padding。
# 多数 SS 客户端导出链接采用 url-safe 编码（用 -_ 替代 +/，且常省略 =）；
# GNU coreutils base64 默认只接受 standard 字母表 + 严格 padding，url-safe 输入会失败。
_linkBase64Decode() {
    local s="$1"
    # url-safe → standard
    s="${s//-/+}"
    s="${s//_//}"
    # 补齐 padding 到 4 的倍数
    local pad=$(( (4 - ${#s} % 4) % 4 ))
    while ((pad > 0)); do
        s="${s}="
        ((pad--))
    done
    printf '%s' "${s}" | base64 -d 2>/dev/null
}

# _linkPercentDecode S → 百分号解码，只换 %HH。带反斜杠的原样返回：%b 会把它当转义，链接内容不可信
_linkPercentDecode() {
    if [[ "$1" != *\\* ]]; then
        printf '%b' "$(printf '%s' "$1" | sed 's/%\([0-9A-Fa-f][0-9A-Fa-f]\)/\\x\1/g')"
    else
        printf '%s' "$1"
    fi
}

# _linkSplit REST → 去掉协议头的链接拆进 linkName（已解码）、linkQuery、linkUser、linkHost、linkPort，调用方先把这五个声明成 local。
# userinfo 按最后一个 @ 切：密码里可以有 @，地址里不会有。IPv6 认方括号；不带括号的按最后一个冒号切出端口。
# 名字去掉控制字符与反斜杠：它会被 echo -e 打到屏幕上，带光标控制序列的名字能盖掉上面显示的服务器地址
_linkSplit() {
    local rest=$1 hostPort
    linkName=
    linkQuery=
    linkUser=
    if [[ "${rest}" == *"#"* ]]; then
        linkName=$(_linkPercentDecode "${rest#*#}" | tr -d '[:cntrl:]\\')
        rest=${rest%%#*}
    fi
    if [[ "${rest}" == *"?"* ]]; then
        linkQuery=${rest#*\?}
        rest=${rest%%\?*}
    fi
    hostPort=${rest}
    if [[ "${rest}" == *"@"* ]]; then
        linkUser=${rest%@*}
        hostPort=${rest##*@}
    fi
    hostPort=${hostPort%%/*}
    linkPort=${hostPort##*:}
    if [[ "${hostPort}" == \[*\]:* ]]; then
        linkHost=${hostPort%%]*}
        linkHost=${linkHost#\[}
    else
        linkHost=${hostPort%:*}
    fi
}

# parseSSLink LINK → 节点 JSON。认三种写法：SIP002（base64 的 method:password）、SIP022（百分号编码的明文）、旧式整段 base64。
# 带 plugin 的拒绝：丢掉插件存下来的节点连不上
parseSSLink() {
    local rest=${1#ss://} head decoded user="" method password plugin
    local linkName linkQuery linkUser linkHost linkPort
    head=${rest%%[#?]*}
    if [[ "${head}" != *"@"* ]]; then
        decoded=$(_linkBase64Decode "${head}" | tr -d '\0')
        [[ "${decoded}" == *"@"* ]] || return 1
        user=${decoded%@*}
        rest="@${decoded##*@}${rest#"${head}"}"
    fi
    _linkSplit "${rest}"
    if [[ -z "${user}" ]]; then
        # base64 字母表里没有 : 和 %，带这两个字符的是 SIP022 的明文；当 base64 解会得到乱码，或把 %2F 原样留在密码里
        if [[ "${linkUser}" == *":"* || "${linkUser}" == *"%"* ]]; then
            user=$(_linkPercentDecode "${linkUser}")
        else
            user=$(_linkBase64Decode "${linkUser}" | tr -d '\0')
        fi
    fi
    [[ "${user}" == *":"* && -n "${user%%:*}" ]] || return 1
    method=${user%%:*}
    password=${user#*:}
    _linkCheckEndpoint "${linkHost}" "${linkPort}" || return 1
    plugin=$(_linkQueryGet "${linkQuery}" plugin)
    if [[ -n "${plugin}" ]]; then
        _linkRefuse plugin "${plugin%%;*}"
        return 1
    fi
    jq -n --arg name "${linkName:-SS-${linkHost}}" --arg server "${linkHost}" --argjson server_port "${linkPort}" \
        --arg method "${method}" --arg password "${password}" \
        '{name: $name, type: "shadowsocks", server: $server, server_port: $server_port, method: $method, password: $password}'
}

# parseTrojanLink LINK → 节点 JSON，同 parseVlessLink。裸 TCP 没写 alpn 时用 h2,http/1.1；
# 带传输层的不补：ws 与 httpupgrade 协商成 h2 就连不上
parseTrojanLink() {
    local linkName linkQuery linkUser linkHost linkPort
    local password security headerType hostHeader insecure=false sni alpn type tls transport value
    _linkSplit "${1#trojan://}"
    password=$(_linkPercentDecode "${linkUser}")
    [[ -n "${password}" ]] || return 1
    _linkCheckEndpoint "${linkHost}" "${linkPort}" || return 1
    security=$(_linkQueryGet "${linkQuery}" security)
    if [[ "${security}" == "none" ]]; then
        _linkRefuse security "${security}"
        return 1
    fi
    headerType=$(_linkQueryGet "${linkQuery}" headerType)
    if [[ -n "${headerType}" && "${headerType}" != "none" ]]; then
        _linkRefuse headerType "${headerType}"
        return 1
    fi
    hostHeader=$(_linkQueryGet "${linkQuery}" host)
    for value in "$(_linkQueryGet "${linkQuery}" allowInsecure)" "$(_linkQueryGet "${linkQuery}" insecure)"; do
        [[ "${value}" == "1" || "${value}" == "true" ]] && insecure=true
    done
    sni=$(_linkQueryGet "${linkQuery}" sni)
    sni=${sni:-$(_linkQueryGet "${linkQuery}" peer)}
    type=$(_linkQueryGet "${linkQuery}" type)
    alpn=$(_linkQueryGet "${linkQuery}" alpn)
    case "${type}" in
    "" | tcp | raw) alpn=${alpn:-h2,http/1.1} ;;
    esac
    tls=$(_linkTlsJson "${security:-tls}" "${sni:-${hostHeader:-${linkHost}}}" "$(_linkQueryGet "${linkQuery}" fp)" "${alpn}" "${insecure}" \
        "$(_linkQueryGet "${linkQuery}" pbk)" "$(_linkQueryGet "${linkQuery}" sid)") || return 1
    transport=$(_linkTransportJson "${type}" "$(_linkQueryGet "${linkQuery}" path)" "${hostHeader}" "$(_linkQueryGet "${linkQuery}" serviceName)") || return 1

    jq -n --arg name "${linkName:-Trojan-${linkHost}}" --arg server "${linkHost}" --argjson port "${linkPort}" --arg password "${password}" \
        --argjson tls "${tls}" --argjson transport "${transport}" '
        {name: $name, type: "trojan", server: $server, server_port: $port, password: $password, tls: $tls}
        + (if $transport == null then {} else {transport: $transport} end)'
}

# parseSOCKS5Link LINK → 节点 JSON。认证写成 user:pass，或整段 base64 的 user:pass；只有用户名的按空密码存
parseSOCKS5Link() {
    local rest=${1#socks5://} username="" password="" decoded
    local linkName linkQuery linkUser linkHost linkPort
    _linkSplit "${rest#socks://}"
    _linkCheckEndpoint "${linkHost}" "${linkPort}" || return 1
    if [[ "${linkUser}" == *":"* ]]; then
        username=$(_linkPercentDecode "${linkUser%%:*}")
        password=$(_linkPercentDecode "${linkUser#*:}")
    elif [[ -n "${linkUser}" ]]; then
        decoded=$(_linkBase64Decode "${linkUser}" | tr -d '\0')
        if [[ "${decoded}" == *":"* && "${decoded}" != *[![:print:]]* ]]; then
            username=${decoded%%:*}
            password=${decoded#*:}
        else
            username=$(_linkPercentDecode "${linkUser}")
        fi
    fi
    jq -n --arg name "${linkName:-SOCKS5-${linkHost}}" --arg server "${linkHost}" --argjson server_port "${linkPort}" \
        --arg username "${username}" --arg password "${password}" '
        {name: $name, type: "socks", server: $server, server_port: $server_port, version: "5"}
        + (if $username == "" then {} else {username: $username, password: $password} end)'
}

# _linkQueryGet QUERY KEY → 按整个键名取查询参数并解码，没有就打印空串
_linkQueryGet() {
    local pair
    while IFS= read -r -d '&' pair; do
        if [[ "${pair%%=*}" == "$2" ]]; then
            _linkPercentDecode "${pair#*=}"
            return 0
        fi
    done <<<"$1&"
}

# _linkRefuse FIELD VALUE → 说明这个节点用不了，返回 1。走 stderr：调用方用 $() 只收节点 JSON。
# VALUE 来自链接，去掉控制字符与反斜杠再打印：echo -e 会把 \033 当控制序列、遇到 \c 截掉后半句
_linkRefuse() {
    echoContent red " ---> $(t EXT_LINK_REFUSED "$1" "$(printf '%s' "$2" | tr -d '[:cntrl:]\\')")" >&2
    return 1
}

# _linkCheckEndpoint HOST PORT → 地址与端口都合法返回 0。端口不收前导零：后面 --argjson 按 JSON 数字解析
_linkCheckEndpoint() {
    if ! isValidDomain "$1" && ! isValidIP "$1"; then
        _linkRefuse server "$1"
        return 1
    fi
    if ! isValidPort "$2"; then
        _linkRefuse port "$2"
        return 1
    fi
}

# _linkTlsJson SECURITY SNI FP ALPN INSECURE PBK SID → sing-box 的 tls 对象，不加密打印 null。INSECURE 是 true / false。
# 指纹不在 sing-box 的列表里就拒：写进片段后合并失败，整个 sing-box 起不来；Reality 要 uTLS，没给指纹用 chrome
_linkTlsJson() {
    local fp=$3
    case "$1" in
    "" | none)
        echo null
        return 0
        ;;
    tls | reality) ;;
    *)
        _linkRefuse security "$1"
        return 1
        ;;
    esac
    case "${fp}" in
    "" | chrome | firefox | edge | safari | 360 | qq | ios | android | random | randomized) ;;
    *)
        _linkRefuse fp "${fp}"
        return 1
        ;;
    esac
    if [[ "$1" == "reality" ]]; then
        if [[ -z "$6" ]]; then
            _linkRefuse pbk ""
            return 1
        fi
        fp=${fp:-chrome}
    fi
    jq -cn --arg security "$1" --arg sni "$2" --arg fp "${fp}" --arg alpn "$4" --argjson insecure "$5" --arg pbk "$6" --arg sid "$7" '
        {enabled: true, server_name: $sni}
        + (if $insecure and $security == "tls" then {insecure: true} else {} end)
        + (if $alpn == "" then {} else {alpn: ($alpn | split(","))} end)
        + (if $fp == "" then {} else {utls: {enabled: true, fingerprint: $fp}} end)
        + (if $security == "reality" then {reality: {enabled: true, public_key: $pbk, short_id: $sid}} else {} end)'
}

# _linkTransportJson NET PATH HOST SERVICE → sing-box 的 transport 对象，裸 TCP 打印 null；sing-box 没有的传输（XHTTP、mKCP 等）拒绝
_linkTransportJson() {
    case "$1" in
    "" | tcp | raw) echo null ;;
    ws) jq -cn --arg p "${2:-/}" --arg h "$3" '{type: "ws", path: $p} + (if $h == "" then {} else {headers: {Host: $h}} end)' ;;
    httpupgrade) jq -cn --arg p "${2:-/}" --arg h "$3" '{type: "httpupgrade", path: $p} + (if $h == "" then {} else {host: $h} end)' ;;
    grpc) jq -cn --arg s "$4" '{type: "grpc", service_name: $s}' ;;
    *) _linkRefuse type "$1" ;;
    esac
}

# parseVlessLink LINK → 节点 JSON，字段形状就是 sing-box 出站。sing-box 连不了的节点在这里拒，留到合并时整个 sing-box 都起不来
parseVlessLink() {
    local linkName linkQuery linkUser linkHost linkPort
    _linkSplit "${1#vless://}"
    local name=${linkName} query=${linkQuery} uuid=${linkUser} host=${linkHost} port=${linkPort}
    if ! isValidUuid "${uuid}"; then
        _linkRefuse uuid "${uuid}"
        return 1
    fi
    _linkCheckEndpoint "${host}" "${port}" || return 1

    local encryption flow headerType hostHeader insecure=false tls transport value
    encryption=$(_linkQueryGet "${query}" encryption)
    if [[ -n "${encryption}" && "${encryption}" != "none" ]]; then
        _linkRefuse encryption "${encryption}"
        return 1
    fi
    flow=$(_linkQueryGet "${query}" flow)
    if [[ -n "${flow}" && "${flow}" != "xtls-rprx-vision" ]]; then
        _linkRefuse flow "${flow}"
        return 1
    fi
    headerType=$(_linkQueryGet "${query}" headerType)
    if [[ -n "${headerType}" && "${headerType}" != "none" ]]; then
        _linkRefuse headerType "${headerType}"
        return 1
    fi
    hostHeader=$(_linkQueryGet "${query}" host)
    for value in "$(_linkQueryGet "${query}" allowInsecure)" "$(_linkQueryGet "${query}" insecure)"; do
        [[ "${value}" == "1" || "${value}" == "true" ]] && insecure=true
    done
    value=$(_linkQueryGet "${query}" sni)
    tls=$(_linkTlsJson "$(_linkQueryGet "${query}" security)" "${value:-${hostHeader:-${host}}}" "$(_linkQueryGet "${query}" fp)" \
        "$(_linkQueryGet "${query}" alpn)" "${insecure}" "$(_linkQueryGet "${query}" pbk)" "$(_linkQueryGet "${query}" sid)") || return 1
    transport=$(_linkTransportJson "$(_linkQueryGet "${query}" type)" "$(_linkQueryGet "${query}" path)" "${hostHeader}" "$(_linkQueryGet "${query}" serviceName)") || return 1

    jq -n --arg name "${name:-VLESS-${host}}" --arg server "${host}" --argjson port "${port}" --arg uuid "${uuid}" --arg flow "${flow}" \
        --argjson tls "${tls}" --argjson transport "${transport}" '
        {name: $name, type: "vless", server: $server, server_port: $port, uuid: $uuid}
        + (if $flow == "" then {} else {flow: $flow} end)
        + (if $tls == null then {} else {tls: $tls} end)
        + (if $transport == null then {} else {transport: $transport} end)'
}

# _vmessField JSON KEY → 取 vmess 链接里的字段：各家把端口、aid 写成数字或字符串都有，一律转成字符串，没有打印空串
_vmessField() {
    jq -r --arg k "$2" '(.[$k] // "") | tostring' <<<"$1"
}

# parseVmessLink LINK → 节点 JSON，同 parseVlessLink。UDP 用 xudp：packetaddr 只有 sing-box 服务端认，Xray 上 UDP 全丢
parseVmessLink() {
    local json
    json=$(_linkBase64Decode "${1#vmess://}")
    if ! jq -e 'type == "object"' >/dev/null 2>&1 <<<"${json}"; then
        return 1
    fi

    local name host port uuid alterId security headerType hostHeader insecure=false tls transport value
    name=$(_vmessField "${json}" ps | tr -d '[:cntrl:]\\')
    host=$(_vmessField "${json}" add)
    port=$(_vmessField "${json}" port)
    uuid=$(_vmessField "${json}" id)
    if ! isValidUuid "${uuid}"; then
        _linkRefuse id "${uuid}"
        return 1
    fi
    _linkCheckEndpoint "${host}" "${port}" || return 1
    alterId=$(_vmessField "${json}" aid)
    if [[ ! "${alterId:-0}" =~ ^[0-9]{1,5}$ ]]; then
        _linkRefuse aid "${alterId}"
        return 1
    fi
    security=$(_vmessField "${json}" scy)
    case "${security}" in
    "" | auto | none | zero | aes-128-gcm | chacha20-poly1305 | aes-128-ctr) ;;
    *)
        _linkRefuse scy "${security}"
        return 1
        ;;
    esac
    headerType=$(_vmessField "${json}" type)
    if [[ -n "${headerType}" && "${headerType}" != "none" ]]; then
        _linkRefuse type "${headerType}"
        return 1
    fi
    hostHeader=$(_vmessField "${json}" host)
    value=$(_vmessField "${json}" allowInsecure)
    [[ "${value}" == "1" || "${value}" == "true" ]] && insecure=true
    value=$(_vmessField "${json}" sni)
    tls=$(_linkTlsJson "$(_vmessField "${json}" tls)" "${value:-${hostHeader:-${host}}}" "$(_vmessField "${json}" fp)" "$(_vmessField "${json}" alpn)" "${insecure}" "" "") || return 1
    transport=$(_linkTransportJson "$(_vmessField "${json}" net)" "$(_vmessField "${json}" path)" "${hostHeader}" "$(_vmessField "${json}" path)") || return 1

    jq -n --arg name "${name:-VMess-${host}}" --arg server "${host}" --argjson port "${port}" --arg uuid "${uuid}" --argjson alterId "$((10#${alterId:-0}))" \
        --arg security "${security}" --argjson tls "${tls}" --argjson transport "${transport}" '
        {name: $name, type: "vmess", server: $server, server_port: $port, uuid: $uuid, packet_encoding: "xudp"}
        + (if $alterId == 0 then {} else {alter_id: $alterId} end)
        + (if $security == "" then {} else {security: $security} end)
        + (if $tls == null then {} else {tls: $tls} end)
        + (if $transport == null then {} else {transport: $transport} end)'
}

# 通过链接添加外部节点
addExternalNodeByLink() {
    echoContent skyBlue "\n$(t EXT_ADD_BY_LINK)"
    echoContent red "=============================================================="
    echoContent yellow "$(t EXT_SUPPORTED_LINKS):"
    echoContent yellow "  - ss://..."
    echoContent yellow "  - trojan://..."
    echoContent yellow "  - socks5://..."
    echoContent yellow "  - vless://..."
    echoContent yellow "  - vmess://...\n"

    read -r -p "$(t EXT_PASTE_LINK): " link

    if [[ -z "${link}" ]]; then
        echoContent red " ---> $(t EXT_LINK_EMPTY)"
        return 1
    fi

    local nodeJson=""
    local nodeType=""

    if [[ "${link}" == ss://* ]]; then
        nodeType="Shadowsocks"
        nodeJson=$(parseSSLink "${link}")
    elif [[ "${link}" == trojan://* ]]; then
        nodeType="Trojan"
        nodeJson=$(parseTrojanLink "${link}")
    elif [[ "${link}" == socks5://* || "${link}" == socks://* ]]; then
        nodeType="SOCKS5"
        nodeJson=$(parseSOCKS5Link "${link}")
    elif [[ "${link}" == vless://* ]]; then
        nodeType="VLESS"
        nodeJson=$(parseVlessLink "${link}")
    elif [[ "${link}" == vmess://* ]]; then
        nodeType="VMess"
        nodeJson=$(parseVmessLink "${link}")
    else
        echoContent red " ---> $(t EXT_LINK_UNSUPPORTED)"
        return 1
    fi

    if [[ -z "${nodeJson}" ]]; then
        echoContent red " ---> $(t EXT_LINK_PARSE_FAILED)"
        return 1
    fi

    # 显示解析结果
    echoContent green "\n$(t EXT_PARSE_RESULT):"
    echoContent yellow "  $(t EXT_PROTOCOL): ${nodeType}"
    echoContent yellow "  $(t EXT_SERVER): $(echo "${nodeJson}" | jq -r '.server')"
    echoContent yellow "  $(t EXT_PORT): $(echo "${nodeJson}" | jq -r '.server_port')"
    echoContent yellow "  $(t EXT_NAME): $(echo "${nodeJson}" | jq -r '.name')"
    if jq -e '.tls.reality.enabled == true' >/dev/null 2>&1 <<<"${nodeJson}"; then
        echoContent yellow "  $(t EXT_REALITY_NOTE)"
    fi

    echo
    read -r -p "$(t EXT_CONFIRM_ADD)? [y/n]: " confirmAdd
    if ! isYesInput "${confirmAdd}"; then
        echoContent yellow " ---> $(t CANCEL)"
        return 0
    fi

    # 添加节点ID和时间戳
    local nodeId
    nodeId=$(generateNodeId)
    nodeJson=$(echo "${nodeJson}" | jq --arg id "${nodeId}" --arg time "$(date -Iseconds)" '. + {id: $id, enabled: true, created_at: $time}')

    addExternalNodeToFile "${nodeJson}" || return 1

    local nodeName
    nodeName=$(echo "${nodeJson}" | jq -r '.name')
    echoContent green "\n ---> $(t EXT_NODE_ADDED): ${nodeName}"
}

# 显示外部节点列表
listExternalNodes() {
    initExternalNodeFile

    echoContent skyBlue "\n$(t EXT_NODE_LIST)"
    echoContent red "=============================================================="

    local nodeCount
    nodeCount=$(getExternalNodeCount)

    if [[ "${nodeCount}" == "0" ]]; then
        echoContent yellow "  ($(t EXT_NO_NODES))"
        return
    fi

    local index=1
    while IFS= read -r node; do
        local name type server port enabled
        name=$(echo "${node}" | jq -r '.name')
        type=$(echo "${node}" | jq -r '.type')
        server=$(echo "${node}" | jq -r '.server')
        port=$(echo "${node}" | jq -r '.server_port')
        enabled=$(echo "${node}" | jq -r '.enabled')

        local typeLabel=""
        case "${type}" in
            "shadowsocks") typeLabel="SS" ;;
            "socks") typeLabel="SOCKS5" ;;
            "trojan") typeLabel="Trojan" ;;
            "vless") typeLabel="VLESS" ;;
            "vmess") typeLabel="VMess" ;;
            *) typeLabel="${type}" ;;
        esac

        local status=""
        if [[ "${enabled}" == "false" ]]; then
            status=" [$(t DISABLED)]"
        fi

        echoContent yellow "  ${index}. [${typeLabel}] ${name} (${server}:${port})${status}"
        ((index++))
    done < <(jq -c '.nodes[]' "${EXTERNAL_NODE_FILE}" 2>/dev/null)
}

# 删除外部节点
# externalNodeUsers ID → 引用这个外部节点的出口名，逗号分隔
externalNodeUsers() {
    local names=""
    if [[ -f "${CHAIN_MULTI_INFO}" ]]; then
        names=$(jq -r --arg id "$1" '[.chains[]? | select(.external_node_id == $id) | .name] | join(", ")' "${CHAIN_MULTI_INFO}") || return 1
    fi
    printf '%s' "${names}"
}

deleteExternalNode() {
    listExternalNodes

    local nodeCount
    nodeCount=$(getExternalNodeCount)

    if [[ "${nodeCount}" == "0" ]]; then
        return
    fi

    echoContent red "=============================================================="
    read -r -p "$(t EXT_SELECT_DELETE): " selectIndex

    if [[ -z "${selectIndex}" || "${selectIndex}" == "0" ]]; then
        return
    fi
    if [[ ! "${selectIndex}" =~ ^[1-9][0-9]*$ ]]; then
        echoContent red " ---> $(t EXT_INVALID_SELECTION)"
        return 1
    fi

    # 获取节点ID
    local nodeId
    nodeId=$(jq -r --argjson idx "$((selectIndex-1))" '.nodes[$idx].id' "${EXTERNAL_NODE_FILE}" 2>/dev/null)

    if [[ -z "${nodeId}" || "${nodeId}" == "null" ]]; then
        echoContent red " ---> $(t EXT_INVALID_SELECTION)"
        return 1
    fi

    local nodeName
    nodeName=$(jq -r --argjson idx "$((selectIndex-1))" '.nodes[$idx].name' "${EXTERNAL_NODE_FILE}" 2>/dev/null)

    # 还有链路在用它就不删：链路的出站里抄着它的凭据，删了节点那条链路照样走，只是再也看不见、改不动
    local users
    users=$(externalNodeUsers "${nodeId}") || return 1
    if [[ -n "${users}" ]]; then
        echoContent red " ---> $(t EXT_NODE_IN_USE "${nodeName}" "${users}")"
        return 1
    fi

    read -r -p "$(t EXT_CONFIRM_DELETE) [${nodeName}]? [y/n]: " confirmDelete
    if ! isYesInput "${confirmDelete}"; then
        return
    fi

    removeExternalNodeFromFile "${nodeId}" || return 1
    echoContent green " ---> $(t EXT_NODE_DELETED): ${nodeName}"
}

# 生成外部节点的 sing-box 出站配置
generateExternalOutboundConfig() {
    local nodeId="$1"
    local tag="$2"

    local node
    node=$(getExternalNodeById "${nodeId}")

    if [[ -z "${node}" ]]; then
        return 1
    fi

    local type
    type=$(echo "${node}" | jq -r '.type')

    # 全部走 jq -n 构造，避免 server / password / username 等用户输入字段含 " 或 \
    # 时破坏 JSON。tag 已被上游 validateChainName 限制字符集，但保持一致性也走 --arg。
    case "${type}" in
        "shadowsocks")
            local server port method password
            server=$(echo "${node}" | jq -r '.server')
            port=$(echo "${node}" | jq -r '.server_port')
            method=$(echo "${node}" | jq -r '.method')
            password=$(echo "${node}" | jq -r '.password')
            # 旧版手动添加的节点 method 里是整段菜单：写进片段后每次合并都失败，sing-box 一重启就起不来，在这里拦下
            if [[ "${method}" =~ [[:space:]] ]]; then
                echoContent red " ---> $(t EXT_NODE_METHOD_INVALID "$(echo "${node}" | jq -r '.name')")" >&2
                return 1
            fi

            jq -n \
                --arg tag "${tag}" \
                --arg server "${server}" \
                --argjson port "${port}" \
                --arg method "${method}" \
                --arg password "${password}" \
                '{
                    type: "shadowsocks",
                    tag: $tag,
                    server: $server,
                    server_port: $port,
                    method: $method,
                    password: $password
                }'
            ;;
        "socks")
            local server port username password
            server=$(echo "${node}" | jq -r '.server')
            port=$(echo "${node}" | jq -r '.server_port')
            username=$(echo "${node}" | jq -r '.username // empty')
            password=$(echo "${node}" | jq -r '.password // empty')

            if [[ -n "${username}" ]]; then
                jq -n \
                    --arg tag "${tag}" \
                    --arg server "${server}" \
                    --argjson port "${port}" \
                    --arg username "${username}" \
                    --arg password "${password}" \
                    '{
                        type: "socks",
                        tag: $tag,
                        server: $server,
                        server_port: $port,
                        version: "5",
                        username: $username,
                        password: $password
                    }'
            else
                jq -n \
                    --arg tag "${tag}" \
                    --arg server "${server}" \
                    --argjson port "${port}" \
                    '{
                        type: "socks",
                        tag: $tag,
                        server: $server,
                        server_port: $port,
                        version: "5"
                    }'
            fi
            ;;
        "trojan")
            local server port password tlsConfig
            server=$(echo "${node}" | jq -r '.server')
            port=$(echo "${node}" | jq -r '.server_port')
            password=$(echo "${node}" | jq -r '.password')
            # 默认 tls 对象通过 --arg sn 注入 server，避免老写法 '.tls // {"server_name":"'${server}'"}'
            # 在 server 含 " 时把 jq 过滤器自身打成无效语法。
            tlsConfig=$(echo "${node}" | jq -c --arg sn "${server}" '.tls // {enabled: true, server_name: $sn, insecure: false}')

            jq -n \
                --arg tag "${tag}" \
                --arg server "${server}" \
                --argjson port "${port}" \
                --arg password "${password}" \
                --argjson tls "${tlsConfig}" \
                --argjson transport "$(jq -c '.transport // null' <<<"${node}")" \
                '{
                    type: "trojan",
                    tag: $tag,
                    server: $server,
                    server_port: $port,
                    password: $password,
                    tls: $tls
                } + (if $transport == null then {} else {transport: $transport} end)'
            ;;
        "vless" | "vmess")
            # 节点是按 sing-box 出站的形状存的，这里只挑出站字段：id、name、enabled 这些 sing-box 不认，合并会失败。
            # VMess 带 TLS 时 sing-box 把 auto（或不写）换成 zero，Xray 26.7.11 起的服务端拒收：换成 Xray 客户端的 auto 会选的那种
            jq --arg tag "${tag}" '{type, tag: $tag, server, server_port, uuid}
                + with_entries(select(.key as $k | ["flow", "security", "alter_id", "packet_encoding", "tls", "transport"] | index($k)))
                + (if .type == "vmess" and .tls != null and ((.security // "") as $s | $s == "" or $s == "auto")
                   then {security: "aes-128-gcm"} else {} end)' <<<"${node}"
            ;;
    esac
}

# 测试外部节点连通性
testExternalNodeConnection() {
    listExternalNodes

    local nodeCount
    nodeCount=$(getExternalNodeCount)

    if [[ "${nodeCount}" == "0" ]]; then
        return
    fi

    echoContent red "=============================================================="
    read -r -p "$(t EXT_SELECT_TEST): " selectIndex

    if [[ -z "${selectIndex}" || "${selectIndex}" == "0" ]]; then
        return
    fi
    if [[ ! "${selectIndex}" =~ ^[1-9][0-9]*$ ]]; then
        echoContent red " ---> $(t EXT_INVALID_SELECTION)"
        return 1
    fi

    local node
    node=$(jq -c --argjson idx "$((selectIndex-1))" '.nodes[$idx]' "${EXTERNAL_NODE_FILE}" 2>/dev/null)

    if [[ -z "${node}" || "${node}" == "null" ]]; then
        echoContent red " ---> $(t EXT_INVALID_SELECTION)"
        return 1
    fi

    local server port nodeName
    server=$(echo "${node}" | jq -r '.server')
    port=$(echo "${node}" | jq -r '.server_port')
    nodeName=$(echo "${node}" | jq -r '.name')

    echoContent yellow "\n$(t EXT_TESTING): ${nodeName} (${server}:${port})"

    # 库里可能有旧版本存进去的没校验过的地址，用之前再查一次
    _linkCheckEndpoint "${server}" "${port}" || return 1
    if ! _chainTCPProbe "${server}" "${port}"; then
        echoContent red " ---> $(t EXT_TCP_FAILED)"
        return 1
    fi
    echoContent green " ---> $(t EXT_TCP_SUCCESS)"

    # 端口通不等于能用：密码或加密方式错了照样通。经这个节点真取一次出口 IP，不起常驻进程、不占端口
    if [[ ! -x "${SINGBOX_BIN}" ]]; then
        echoContent yellow " ---> $(t EXT_PROBE_NO_SINGBOX)"
        return 0
    fi
    local outbound outIP
    if ! outbound=$(generateExternalOutboundConfig "$(jq -r '.id' <<<"${node}")" probe) || [[ -z "${outbound}" ]]; then
        echoContent red " ---> $(t EXT_CONFIG_FAILED)"
        return 1
    fi
    if outIP=$(singBoxProbeExitIP "$(jq -cn --argjson ob "${outbound}" '[$ob]')" probe); then
        echoContent green " ---> $(t EXT_PROBE_OK "${outIP}")"
    else
        echoContent red " ---> $(t EXT_PROBE_FAILED)"
    fi
}

# 外部节点管理菜单
externalNodeMenu() {
    echoContent skyBlue "\n$(t EXT_MENU_TITLE)"
    echoContent red "\n=============================================================="

    listExternalNodes

    echoContent red "=============================================================="
    echoContent yellow "\n$(t EXT_MENU_OPTIONS):"
    echoContent yellow "  1. $(t EXT_ADD_BY_LINK)"
    echoContent yellow "  2. $(t EXT_ADD_MANUAL)"
    echoContent yellow "  3. $(t EXT_DELETE_NODE)"
    echoContent yellow "  4. $(t EXT_TEST_NODE)"
    echoContent yellow "  0. $(t BACK)"

    read -r -p "$(t PROMPT_SELECT): " menuChoice

    case "${menuChoice}" in
        1)
            addExternalNodeByLink
            externalNodeMenu
            ;;
        2)
            echoContent yellow "\n$(t EXT_SELECT_PROTOCOL):"
            echoContent yellow "  1. Shadowsocks"
            echoContent yellow "  2. SOCKS5"
            echoContent yellow "  3. Trojan"
            read -r -p "$(t PROMPT_SELECT): " protocolChoice
            case "${protocolChoice}" in
                1) addExternalNodeSS ;;
                2) addExternalNodeSOCKS ;;
                3) addExternalNodeTrojan ;;
            esac
            externalNodeMenu
            ;;
        3)
            deleteExternalNode
            externalNodeMenu
            ;;
        4)
            testExternalNodeConnection
            externalNodeMenu
            ;;
        0|"")
            chainProxyMenu
            ;;
        *)
            externalNodeMenu
            ;;
    esac
}

# ======================= 外部节点功能结束 =======================

# ======================= 旧分流工具（原菜单 11）留下的文件 =======================

# legacyRoutingClear → 旧分流工具（原菜单 11）留下的文件启动前删掉，Xray 的 DNS 回到默认、路由重新生成，补回旧的全局模式删掉的
# 直连出站：少了它，排第一的出站就成了默认出站。删了东西就置 legacyRoutingCleared=true，调用方要让两个内核一起重启
legacyRoutingClear() {
    local xr="${XRAY_CONF_DIR}" sb="${SINGBOX_FRAGMENT_DIR}" file found=false
    for file in "${xr}"/{IPv4_out,IPv6_out,wireguard_out_IPv4,wireguard_out_IPv6}.json \
        "${sb}"/{IPv4_out,IPv6_out,IPv6_route,wireguard_endpoints_IPv4,wireguard_endpoints_IPv4_route,wireguard_endpoints_IPv6,wireguard_endpoints_IPv6_route}.json; do
        [[ -f "${file}" ]] || continue
        rm -f "${file}"
        found=true
    done
    if jq -e 'any(.dns.servers[]?; .tag == "dnsRouting" or .tag == "hosts") or . == {dns: {servers: [{type: "local"}]}}' "${sb}/dns.json" >/dev/null 2>&1; then
        rm -f "${sb}/dns.json"
        found=true
    fi
    if jq -e 'any(.dns.servers[]? | objects; ((.domains // []) | length) > 0) or ((.dns.hosts // {}) | length) > 0' "${xr}/11_dns.json" >/dev/null 2>&1; then
        jsonWriteFile "${xr}/11_dns.json" '{"dns":{"servers":["localhost"]}}' false || return 1
        found=true
    fi
    [[ "${found}" == "true" ]] || return 0
    if [[ -n "$(scanInstalledProtocols "${xr}/" 2>/dev/null | tr -d ',')" && ! -f "${xr}/z_direct_outbound.json" ]]; then
        addXrayOutbound z_direct_outbound || return 1
    fi
    if compgen -G "${sb}/*.json" >/dev/null && [[ ! -f "${sb}/01_direct_outbound.json" ]]; then
        singBoxConfigPath="${sb}/" ensureDirectOutbound || return 1
    fi
    writeXrayRouting || return 1
    legacyRoutingCleared=true
    echoContent yellow " ---> $(t LEGACY_ROUTING_CLEARED)"
}

# 重启核心
# singBoxFragmentsHaveInbounds → 0=sing-box 片段目录里还有入站（链式的出口与桥、6 / 9）；没装 sing-box 或一个入站都没有返回 1。
# 片段读不懂也返回 0：交给 handleSingBox start 的合并去报错，不能当成「没东西」把它停掉
singBoxFragmentsHaveInbounds() {
    local count
    [[ -f "${SINGBOX_BIN}" ]] && compgen -G "${SINGBOX_FRAGMENT_DIR}/*.json" >/dev/null || return 1
    count=$(jq -s '[.[].inbounds[]?] | length' "${SINGBOX_FRAGMENT_DIR}"/*.json 2>/dev/null) || return 0
    [[ "${count}" -gt 0 ]]
}

# singBoxAutostart on|off → sing-box 开机自启跟着它该不该跑：旁挂停了还自启，重启后会起一个空 sing-box；
# 再配链式时 ensureSingBoxInstalled 见服务文件已在就不再 enable，所以开的那头也在这里补
singBoxAutostart() {
    if [[ -f "/etc/systemd/system/sing-box.service" ]]; then
        if [[ "$1" == "on" ]]; then
            systemctl is-enabled --quiet sing-box.service 2>/dev/null || systemctl enable sing-box.service >/dev/null 2>&1
        else
            # --now：单元可能卡在崩溃重启循环里（老版本删了二进制、留着单元），这时没有进程，handleSingBox stop 看不到它
            systemctl disable --now sing-box.service >/dev/null 2>&1
        fi
    elif [[ -f "/etc/init.d/sing-box" ]]; then
        if [[ "$1" == "on" ]]; then
            rc-update add sing-box default >/dev/null 2>&1
        else
            rc-update del sing-box default >/dev/null 2>&1
        fi
    fi
    return 0
}

# singBoxWanted → 0 = sing-box 有东西要跑：本机是 sing-box 内核，或 Xray 机上它的片段里还有入站（6 / 9、链式的桥与出口）
singBoxWanted() {
    [[ "${currentInstallProtocolType}" == *",20,"* || "${coreKind}" == "2" || -n "${singBoxConfigPath}" ]] || singBoxFragmentsHaveInbounds
}

# sidecarBlocksReload → 0 = Xray 与旁挂的 sing-box 都在跑，sing-box 的片段却合并不出来（原因由合并打出）。两个内核的配置要成对换，
# 这时 reloadCore 一个都不动；写 Xray 配置的事务提交前也要问它，不然改动落了盘却重载不进去，之后的对账看盘上已是新的就不再重载。
# Xray 没在跑时不拦：没有「按原配置继续跑」可言，拦了就是把调用方停掉的 Xray 留在停着
sidecarBlocksReload() {
    [[ "${coreKind}" == "1" ]] && xrayDaemonRunning && singBoxDaemonRunning && singBoxWanted && ! singBoxMergeConfig
}

# sidecarReloadGuard → 只改 Xray 配置、随后 reloadCore 的入口在落盘之前调，返回 1 就别改：旁挂的片段合并不出来时 reloadCore 一个内核都不动，
# 改动留在盘上、在跑的还是旧的，下次 Xray 重启才单边生效（15 换了加密、Reality 换了密钥的话，手里的客户端全断）
sidecarReloadGuard() {
    sidecarBlocksReload || return 0
    echoContent red " ---> $(t SIDECAR_MERGE_BLOCKS_CHANGE)"
    return 1
}

reloadCore() {
    readInstallType
    # Xray 内核上 sing-box 是旁挂：片段里还有入站就跟着重启，一个都不剩就停掉并关掉自启——链式拆掉后不能留一条通到出口的桥
    local withSingBox=
    if singBoxWanted; then
        withSingBox=1
    fi
    if sidecarBlocksReload; then
        echoContent red " ---> $(t SINGBOX_MERGE_FAILED_KEPT)"
        exit 1
    fi

    if [[ "${coreKind}" == "1" ]]; then
        restartXray
    fi
    if [[ -n "${withSingBox}" ]]; then
        handleSingBox start
    elif [[ "${coreKind}" == "1" ]]; then
        if singBoxDaemonRunning; then
            handleSingBox stop
        fi
        singBoxAutostart off
    fi
}



# validateCustomInstallTokens SELECTION CORE → 0=每一项都在该内核的可装清单里；非法时打印红字并返回 1
# 旧的字符级正则（^[0-9]+$ / ^[0-7]+$）会放过 999、70 之类未知项，下游 grep 静默忽略——
# 用户以为装了 A 实际装了 B，甚至带着空协议集把安装流程跑完、破坏现有配置
validateCustomInstallTokens() {
    local selection="$1" core="$2" token bad=
    if ! [[ "${selection}" =~ ^[0-9,]+$ && -n "${selection//,/}" ]]; then
        echoContent red " ---> 输入不合法"
        return 1
    fi
    for token in ${selection//,/ }; do
        protocolInstallableOn "${core}" "${token}" || bad="${bad} ${token}"
    done
    if [[ -n "${bad}" ]]; then
        echoContent red " ---> $(t CUSTOM_INSTALL_INVALID_TOKENS "${bad}")"
        return 1
    fi
    return 0
}

# syncSidecarTlsDomain → Xray 带域名重装后，旁挂 sing-box 的 6 / 9 换成这次域名的证书：它们的片段不在 Xray 重装的重写范围里，
# 换了域名还留着旧证书，客户端按订阅里的新域名校验必失败
syncSidecarTlsDomain() {
    local f content
    [[ -n "${domain}" && -f "${TLS_DIR}/${domain}.crt" && -f "${TLS_DIR}/${domain}.key" ]] || return 0
    for f in "${SINGBOX_FRAGMENT_DIR}/06_hysteria2_inbounds.json" "${SINGBOX_FRAGMENT_DIR}/09_tuic_inbounds.json"; do
        [[ -f "${f}" ]] || continue
        content=$(jq --arg d "${domain}" --arg crt "${TLS_DIR}/${domain}.crt" --arg key "${TLS_DIR}/${domain}.key" \
            '.inbounds |= map(if .tls then .tls.server_name = $d | .tls.certificate_path = $crt | .tls.key_path = $key else . end)' "${f}") &&
            jsonWriteFile "${f}" "${content}" false
    done
}

# installAbortCoreFiles remember|remove ETC_DIR → 按装机起点的路径清单收掉新增文件。同名单元可能属于机主，只有新单元才撤自启。
# 两个 conf 目录各有快照，单独恢复。
installAbortCoreFiles() {
    local action="$1" etcDir="$2" dir path unit
    local -a paths=("${etcDir}"/systemd/system/{xray,sing-box}.service "${etcDir}"/init.d/{xray,sing-box})
    for dir in "${XRAY_DIR:?}" "${SINGBOX_DIR:?}"; do
        paths+=("${dir}"/* "${dir}"/.[!.]* "${dir}"/..?*)
    done
    for path in "${paths[@]}"; do
        [[ -e "${path}" || -L "${path}" ]] || continue
        [[ "${path}" != "${XRAY_CONF_DIR}" && "${path}" != "${SINGBOX_CONF_DIR}" ]] || continue
        if [[ "${action}" == remember ]]; then
            installAbortExisting["${path}"]=1
            continue
        fi
        [[ -z "${installAbortExisting[${path}]:-}" ]] || continue
        unit=${path##*/}
        case "${path%/*}" in
            "${etcDir}/systemd/system")
                # --now 与 reset-failed：这次才建的单元可能卡在启动失败的重启循环里，只删文件它还以 failed 留在 systemd 里
                systemctl disable --now "${unit}" >/dev/null 2>&1
                rm -f -- "${path}" && systemctl daemon-reload || return 1
                systemctl reset-failed "${unit}" >/dev/null 2>&1
                ;;
            "${etcDir}/init.d")
                if [[ -L "${etcDir}/runlevels/default/${unit}" ]]; then
                    rc-update del "${unit}" default >/dev/null || return 1
                fi
                rm -f -- "${path}" || return 1
                ;;
            *) rm -rf -- "${path}" || return 1 ;;
        esac
    done
    return 0
}

# 装机开始时登记配置快照、服务 PID 和现有路径。删旧内核等不可恢复的操作要等 installSettle 撤掉守卫。
installAbortArm() {
    local item path mode
    local -a sources=()
    installAbortXrayPid=$(xrayDaemonPid)
    installAbortSingBoxPid=$(singBoxDaemonPid)
    installAbortNginxPids=$(nginxPids)
    declare -gA installAbortExisting=()
    installAbortCoreFiles remember /etc || exit 1
    installAbortAbsent=()
    for item in ${CONFIG_SNAPSHOT_ITEMS:?}; do
        if [[ -e "${PROXY_AGENT_DIR}/${item}" ]]; then
            sources+=("${PROXY_AGENT_DIR}/${item}")
        else
            installAbortAbsent+=("${item}")
        fi
    done
    for item in ${NGINX_SCRIPT_CONFS}; do
        [[ -n "${nginxConfigPath:-}" && -f "${nginxConfigPath}${item}" ]] && sources+=("${nginxConfigPath}${item}")
    done
    rm -rf "${INSTALL_GUARD_DIR}" || exit 1
    installAbortHadSnapshot=
    if (( ${#sources[@]} )); then
        # 快照的 cp 受装机 umask 022 约束，另记原有的组写和其他人写权限，避免把没动过的文件判成改过。
        declare -gA installAbortModes=()
        while IFS= read -r -d '' path; do
            if [[ -z "${path}" ]] || ! mode=$(LC_ALL=C ls -ld -- "${path}"); then
                echoContent red " ---> $(t INSTALL_GUARD_SNAPSHOT_FAILED "${INSTALL_GUARD_DIR}")"
                exit 1
            fi
            installAbortModes["${path}"]=${mode:0:10}
        done < <(find "${sources[@]}" ! -type l \( -perm -020 -o -perm -002 \) -print0 || printf '\0')
        if ! backupConfigSnapshot "${INSTALL_GUARD_DIR}"; then
            echoContent red " ---> $(t INSTALL_GUARD_SNAPSHOT_FAILED "${INSTALL_GUARD_DIR}")"
            exit 1
        fi
        installAbortHadSnapshot=1
    fi
    exitGuardPush installAbortRestore
}

# installAbortDisarm → 新内核与 nginx 都起来之后调：撤守卫、删本次快照
installAbortDisarm() {
    exitGuardPop installAbortRestore
    if [[ -n "${installAbortHadSnapshot}" ]]; then
        rm -rf "${INSTALL_GUARD_DIR}"
    fi
}

# installAbortCleanup SNAPSHOT → 装机中止时的清理：只删这次新出现的东西（全新机器上的受管 nginx 文件、起步缺的配置项、新的内核文件与单元），最后删守卫快照
installAbortCleanup() {
    local saved=$1 item
    if [[ -z "${saved}" && -n "${nginxConfigPath:-}" ]]; then
        for item in ${NGINX_SCRIPT_CONFS}; do rm -f "${nginxConfigPath}${item}" || return 1; done
    fi
    for item in "${installAbortAbsent[@]}"; do rm -rf "${PROXY_AGENT_DIR:?}/${item}" || return 1; done
    installAbortCoreFiles remove /etc || return 1
    if [[ -n "${saved}" ]]; then rm -rf "${saved}"; fi
}

# installAbortRestore → 装机守卫：新内核与 nginx 都起来之前退出时放回起步时的配置与服务。快照取过却不见了就什么都不动
installAbortRestore() {
    local saved=${installAbortHadSnapshot:+${INSTALL_GUARD_DIR}}
    if [[ -n "${saved}" && ! -d "${saved}" ]]; then
        echoContent red " ---> $(t INSTALL_ABORT_SNAPSHOT_MISSING "${saved}")"
        return 1
    fi
    echoContent yellow " ---> $(t INSTALL_ABORT_RESTORING)"
    restorePriorConfig "${saved}" "${installAbortXrayPid}" "${installAbortSingBoxPid}" "${installAbortNginxPids}" installAbortCleanup
    case $? in
        0) return 0 ;;
        2) echoContent red " ---> $(t INSTALL_ABORT_RESTORE_FAILED "${saved}")" ;;
    esac
    return 1
}

# singBoxTakeOver → 装 sing-box 内核的流程写完新配置后调：本机有 Xray（从它换过来）就先停它，两个内核听同一批端口，必须先停后起。
# Xray 这时只停不删：sing-box 合并不过或起不来就退出，装机守卫把配置换回去、把 Xray 拉回来；删它在守卫撤掉之后（installSettle）
singBoxTakeOver() {
    if [[ -f "${XRAY_BIN}" ]]; then
        handleXray stop
    fi
    # 80 跳转是 Xray 那套的，nginx 再起来之前拿掉
    rm -f "${nginxConfigPath}http_redirect.conf"
    handleSingBox start
}

# installSettle xray|singbox STEP → 新内核和需要的 nginx 都能服务后才撤守卫。旧内核一删就无法从配置快照恢复。
installSettle() {
    rm -f "${SUBSCRIBE_BUILT_VERSION_FILE}" || exit 1
    if [[ "$1" == "singbox" ]]; then
        singBoxTakeOver
    else
        reloadCore
    fi
    refreshSubscribeAfterInstall "$1" || exit 1
    if nginxConfigRequired "$1"; then
        handleNginx stop || exit 1
        handleNginx start force || exit 1
        nginx -t || exit 1
    elif [[ -n "${installAbortNginxPids:-}" ]]; then
        handleNginx start force || exit 1
    else
        handleNginx stop
    fi
    installAbortDisarm
    if [[ "$1" == "singbox" ]]; then
        cleanUp xrayDel
    elif [[ -n "${hysteriaSidecarSwapped:-}" ]] && ! singBoxFragmentsHaveInbounds; then
        singBoxKeepOrRemove
    fi
    if [[ -f "${nginxConfigPath}subscribe.conf" ]]; then carpoolRefreshSubscribe; fi
    settlePortRules
    checkGFWStatue "$2"
    showAccounts "$(($2 + 1))"
}

# sing-box 个性化安装
customSingBoxInstall() {
    echoContent skyBlue "\n========================个性化安装============================"
    echoContent yellow "0.VLESS+TLS_Vision+TCP"
    echoContent yellow "1.VLESS+TLS+WS[仅CDN推荐]"
    echoContent yellow "$(t INSTALL_ITEM_VMESS_WS)"
    echoContent yellow "$(t INSTALL_ITEM_TROJAN)"
    echoContent yellow "6.Hysteria2"
    echoContent yellow "7.VLESS+Reality+Vision"
    echoContent yellow "9.Tuic"
    echoContent yellow "10.Naive"
    echoContent yellow "$(t INSTALL_ITEM_VMESS_HTTPUPGRADE)"
    echoContent yellow "13.AnyTLS"
    echoContent yellow "14.Shadowsocks 2022[无需TLS证书]"
    echoContent yellow "$(t INSTALL_ITEM_SHADOWTLS)"

    read -r -p "请选择[多选]，[例如:1,2,3]:" selectCustomInstallType
    echoContent skyBlue "--------------------------------------------------------------"
    if echo "${selectCustomInstallType}" | grep -q "，"; then
        echoContent red " ---> 请使用英文逗号分隔"
        exit 1
    fi
    if ! protocolInstallableOn 2 "${selectCustomInstallType}" && ((${#selectCustomInstallType} >= 2)) && ! echo "${selectCustomInstallType}" | grep -q ","; then
        echoContent red " ---> 多选请使用英文逗号分隔"
        exit 1
    fi
    if [[ "${selectCustomInstallType: -1}" != "," ]]; then
        selectCustomInstallType="${selectCustomInstallType},"
    fi
    if [[ "${selectCustomInstallType:0:1}" != "," ]]; then
        selectCustomInstallType=",${selectCustomInstallType},"
    fi

    if validateCustomInstallTokens "${selectCustomInstallType}" 2; then
        # 走 CDN 的协议提示：sing-box 下每个协议单独监听，随机端口 CDN 不转发
        if echo "${selectCustomInstallType}" | grep -q -E ",1,|,3,|,11,"; then
            echoContent yellow "\n ---> 提示: WS / HTTPUpgrade 只在走 CDN 时才值得用；不走 CDN 选 7（Reality）抗检测更好，但 Reality 不能挂在 CDN 后面"
            echoContent yellow " ---> 走 CDN 时端口要选 CDN 会转发的，Cloudflare 的 HTTPS 只转发 443、2053、2083、2087、2096、8443\n"
        fi

        chainRefuseCoreSwitch 2
        readLastInstallationConfig
        totalProgress=9
        installAbortArm
        installTools 1
        # 申请tls
        if anyProtocolRequiresTLS "${selectCustomInstallType}"; then
            initTLSNginxConfig 2
            installTLS 3
            handleNginx stop
        fi

        installSingBox 4 || { echoContent red "\n ---> sing-box 安装失败，已中止安装流程"; exit 1; }
        installSingBoxService 5
        initSingBoxConfig custom 6
        installCronTLS 7
        installSettle singbox 8
    else
        customSingBoxInstall
    fi
}

# Xray-core个性化安装
customXrayInstall() {
    echoContent skyBlue "\n========================个性化安装============================"
    echoContent yellow "VLESS前置：选了 1 / 3 / 4 / 15 / 17 会自动带上 0；无域名只装 Reality 选 7 或 7,12"
    echoContent yellow "0.VLESS+TLS_Vision+TCP[推荐]"
    echoContent yellow "1.VLESS+TLS+WS[仅CDN推荐]"
    echoContent yellow "$(t INSTALL_ITEM_VMESS_WS)"
    echoContent yellow "$(t INSTALL_ITEM_TROJAN)"
    echoContent yellow "7.VLESS+Reality+uTLS+Vision[推荐]"
    echoContent yellow "12.VLESS+Reality+XHTTP"
    echoContent yellow "$(t INSTALL_ITEM_XHTTP_TLS)"
    echoContent yellow "$(t INSTALL_ITEM_HYSTERIA2_XRAY)"
    read -r -p "请选择[多选]，[例如:1,2,3]:" selectCustomInstallType
    echoContent skyBlue "--------------------------------------------------------------"
    if echo "${selectCustomInstallType}" | grep -q "，"; then
        echoContent red " ---> 请使用英文逗号分隔"
        exit 1
    fi
    if ! protocolInstallableOn 1 "${selectCustomInstallType}" && ((${#selectCustomInstallType} >= 2)) && ! echo "${selectCustomInstallType}" | grep -q ","; then
        echoContent red " ---> 多选请使用英文逗号分隔"
        exit 1
    fi

    selectCustomInstallType=",${selectCustomInstallType},"
    # 1 / 3 / 4 / 15 是 0 的 TLS 回落、17 的证书与订阅地址取自 0，没选 0 就补上；12 也要 0 或 7 当前置（readInstallType 与账号管理只认它们）。
    # 7、7,12 不补：补了 0 就要域名和证书，无域名的机器装不上
    if [[ ("${selectCustomInstallType}" =~ ,(1|3|4|15|17), || ("${selectCustomInstallType}" == *",12,"* && "${selectCustomInstallType}" != *",7,"*)) \
        && "${selectCustomInstallType}" != *",0,"* ]]; then
        selectCustomInstallType=",0${selectCustomInstallType}"
    fi

    if [[ "${selectCustomInstallType:0:1}" != "," ]]; then
        selectCustomInstallType=",${selectCustomInstallType},"
    fi
    if validateCustomInstallTokens "${selectCustomInstallType}" 1; then
        # 走 CDN 的协议提示：Reality 的 TLS 必须直连本机，挂在 CDN 后面连不上
        if echo "${selectCustomInstallType}" | grep -q -E ",1,|,3,"; then
            echoContent yellow "\n ---> 提示: WS 只在走 CDN 时才值得用；不走 CDN 选 7 或 12（Reality）抗检测更好，但 Reality 不能挂在 CDN 后面"
        fi
        if echo "${selectCustomInstallType}" | grep -q -E ",1,|,3,|,15,"; then
            echoContent yellow " ---> 走 CDN 时端口要选 CDN 会转发的，Cloudflare 的 HTTPS 只转发 443、2053、2083、2087、2096、8443\n"
        fi

        chainRefuseCoreSwitch 1
        local previousCoreKind=${coreKind}
        readLastInstallationConfig
        totalProgress=12
        installAbortArm
        installTools 1
        # 申请tls
        if anyProtocolRequiresTLS "${selectCustomInstallType}"; then
            initTLSNginxConfig 2
            handleXray stop
            installTLS 3
        else
            echoContent skyBlue "\n进度  2/${totalProgress} : 检测到仅安装Reality，跳过TLS证书步骤"
        fi

        handleNginx stop
        # 随机path
        if echo "${selectCustomInstallType}" | grep -qE ",1,|,2,|,3,|,5,|,12,|,15,"; then
            randomPathFunction 4
        fi
        nginxBlog 6
        if anyProtocolRequiresTLS "${selectCustomInstallType}"; then
            updateRedirectNginxConf
        fi

        # 安装Xray
        installXray 7 false || { echoContent red "\n ---> Xray-core 安装失败，已中止安装流程"; exit 1; }
        installXrayService 8
        initXrayConfig custom 9
        cleanUp singBoxProtocolsDel "${previousCoreKind}"
        syncSidecarTlsDomain
        if anyProtocolRequiresTLS "${selectCustomInstallType}"; then
            installCronTLS 10
        fi
        installSettle xray 11
    else
        customXrayInstall
    fi
}

# 选择核心安装sing-box、xray-core
selectCoreInstall() {
    if planAction "$(t PLAN_INSTALL)"; then return 0; fi
    echoContent skyBlue "\n功能 1/${totalProgress} : 选择核心安装"
    echoContent red "\n=============================================================="
    echoContent yellow "1.Xray-core"
    echoContent yellow "2.sing-box"
    echoContent red "=============================================================="
    read -r -p "请选择:" selectCoreType
    case ${selectCoreType} in
    1)
        if [[ "${selectInstallType}" == "2" ]]; then
            customXrayInstall
        else
            xrayCoreInstall
        fi
        ;;
    2)
        carpoolRefuseIfEnabled
        if [[ "${selectInstallType}" == "2" ]]; then
            customSingBoxInstall
        else
            singBoxInstall
        fi
        ;;
    *)
        echoContent red ' ---> 选择错误，重新选择'
        selectCoreInstall
        ;;
    esac
}

# realityQuickDropped TARGET_CORE → 一键 Reality 装完会删掉的已装协议 ID，每行一个：它按「只装 7」重配目标内核，
# 换内核时另一个内核的协议入站整份删；Xray 机旁挂的 6 / 9 在 Xray 这条路上留着。7 原地重配，不算删
realityQuickDropped() {
    local xray sing
    xray=$(scanInstalledProtocols "${XRAY_CONF_DIR}/" 2>/dev/null)
    sing=$(scanInstalledProtocols "${SINGBOX_FRAGMENT_DIR}/" 2>/dev/null)
    if [[ "$1" == "1" ]]; then
        [[ "${coreKind}" == "2" ]] || sing=
    fi
    tr ',' '\n' <<<"${xray}${sing}" | grep -vx -e '' -e 7 | sort -nu
}

# realityQuickConfirm TARGET_CORE → 会删掉别的协议时先列出来、要 y 才继续，答别的就退出：
# 在已有全套协议的机器上跑一键 Reality，其余协议连同订阅里的节点一起没了，以前不打招呼
realityQuickConfirm() {
    local dropped names= id answer
    dropped=$(realityQuickDropped "$1")
    [[ -n "${dropped}" ]] || return 0
    while IFS= read -r id; do
        names+="${names:+, }$(getProtocolDisplayName "${id}")"
    done <<<"${dropped}"
    echoContent yellow " ---> $(t REALITY_QUICK_DROPS "${names}")"
    read -r -p "$(t REALITY_QUICK_CONFIRM)" answer
    if ! isYesInput "${answer}"; then
        echoContent green " ---> $(t REALITY_QUICK_ABORTED)"
        exit 0
    fi
}

# 一键无域名 Reality 安装：仅安装 VLESS+Reality+Vision (协议 7)，跳过域名/TLS 申请
installXrayRealityOnly() {
    chainRefuseCoreSwitch 1
    realityQuickConfirm 1
    local previousCoreKind=${coreKind}
    selectCoreType=1
    selectCustomInstallType=",7,"
    readLastInstallationConfig
    totalProgress=6
    installAbortArm
    installTools 1
    handleNginx stop
    installXray 2 false || { echoContent red "\n ---> Xray-core 安装失败，已中止安装流程"; exit 1; }
    installXrayService 3
    initXrayConfig custom 4
    cleanUp singBoxProtocolsDel "${previousCoreKind}"
    installSettle xray 5
}

installSingBoxRealityOnly() {
    carpoolRefuseIfEnabled
    chainRefuseCoreSwitch 2
    realityQuickConfirm 2
    selectCoreType=2
    selectCustomInstallType=",7,"
    readLastInstallationConfig
    totalProgress=6
    installAbortArm
    installTools 1
    installSingBox 2 || { echoContent red "\n ---> sing-box 安装失败，已中止安装流程"; exit 1; }
    installSingBoxService 3
    initSingBoxConfig custom 4
    installSettle singbox 5
}

# 一键无域名 Reality 核心选择
selectRealityCoreInstall() {
    if planAction "$(t PLAN_REALITY_QUICK)"; then return 0; fi
    echoContent skyBlue "\n$(t REALITY_QUICK_TITLE)"
    echoContent red "=============================================================="
    echoContent yellow "$(t REALITY_QUICK_CORE_SELECT)"
    read -r -p "$(t PROMPT_SELECT):" realityCoreType
    case ${realityCoreType} in
        1) installXrayRealityOnly ;;
        2) installSingBoxRealityOnly ;;
        *)
            echoContent red ' ---> 选择错误，重新选择'
            selectRealityCoreInstall
            ;;
    esac
}

# xray-core 安装
xrayCoreInstall() {
    chainRefuseCoreSwitch 1
    local previousCoreKind=${coreKind}
    readLastInstallationConfig
    selectCustomInstallType=
    totalProgress=12
    installAbortArm
    installTools 2
    # 申请tls
    initTLSNginxConfig 3
    handleXray stop
    installTLS 4

    handleNginx stop
    randomPathFunction 5

    # 安装Xray
    installXray 6 false || { echoContent red "\n ---> Xray-core 安装失败，已中止安装流程"; exit 1; }
    installXrayService 7
    initXrayConfig all 8
    cleanUp singBoxProtocolsDel "${previousCoreKind}"
    syncSidecarTlsDomain
    installCronTLS 9
    nginxBlog 10
    updateRedirectNginxConf all
    installSettle xray 11
}

# sing-box 全部安装
singBoxInstall() {
    chainRefuseCoreSwitch 2
    readLastInstallationConfig
    selectCustomInstallType=
    totalProgress=10
    installAbortArm
    installTools 2

    # 申请tls
    initTLSNginxConfig 3
    handleXray stop
    installTLS 4

    handleNginx stop

    installSingBox 5 || { echoContent red "\n ---> sing-box 安装失败，已中止安装流程"; exit 1; }
    installSingBoxService 6
    initSingBoxConfig all 7
    installCronTLS 8
    installSettle singbox 9
}

# 核心管理
coreVersionManageMenu() {

    if [[ -z "${coreKind}" ]]; then
        echoContent red "\n ---> 没有检测到安装目录，请执行脚本安装内容"
        menu
        exit 1
    fi
    echoContent skyBlue "\n功能 1/1 : 请选择核心"
    echoContent red "\n=============================================================="
    echoContent yellow "1.Xray-core"
    echoContent yellow "2.sing-box"
    echoContent red "=============================================================="
    read -r -p "请输入:" selectCore

    if [[ "${selectCore}" == "1" ]]; then
        xrayVersionManageMenu 1
    elif [[ "${selectCore}" == "2" ]]; then
        singBoxVersionManageMenu 1
    fi
}
# 定时任务检查
cronFunction() {
    if [[ "${cronName}" == "RenewTLS" ]]; then
        renewalTLS
        exit $?
    elif [[ "${cronName}" == "UpdateGeo" ]]; then
        if [[ "${coreKind}" == "2" ]]; then
            if ! crontabReplace "" " ${PROXY_AGENT_DIR}/install.sh UpdateGeo"; then
                echoContent red " ---> $(t GEO_CRON_REMOVE_FAILED)"
                exit 1
            fi
            exit 0
        fi
        local geoLog="${PROXY_AGENT_DIR}/crontab_updateGeoSite.log"
        if updateGeoSite >>"${geoLog}"; then
            echoContent green " ---> geo更新日期:$(date "+%F %H:%M:%S")" >>"${geoLog}"
            exit 0
        fi
        exit 1
    elif [[ "${cronName}" == "UpdateMainland" ]]; then
        # 开关已经关了（关的时候这行没撤成）：撤掉自己，不再取
        if [[ ! -f "${MAINLAND_BLOCK_FILE}" ]]; then
            mainlandCronSet off
            exit $?
        fi
        if mainlandListFetch; then
            echoContent green " ---> $(t MAINLAND_LIST_UPDATED "$(date "+%F %H:%M:%S")")"
            exit 0
        fi
        exit 1
    elif [[ "${cronName}" == "CarpoolTick" ]]; then
        exitGuardPush carpoolTickExitTrap
        carpoolTick
        local tickRc=$?
        exitGuardPop carpoolTickExitTrap
        exit "${tickRc}"
    elif [[ "${cronName}" == "CarpoolApply" ]]; then
        carpoolApply
        exit $?
    fi
}
# manageAccount → 主菜单 7「用户管理」：用户列表（按人看链接、续期、删除）、添加用户、拼车、订阅设置。
# 做完一项回到这里，0 或回车回主菜单；输入读完（管道喂的）就带着上一项的返回码退出
manageAccount() {
    local choice rc=0
    if [[ -z "${configPath}" ]]; then
        echoContent red " ---> 未安装"
        exit 1
    fi
    while true; do
        echoContent skyBlue "\n$(t MENU_USER)"
        echoContent red "=============================================================="
        echoContent yellow "1.$(t ACCOUNT_MENU_LIST)"
        echoContent yellow "2.$(t ACCOUNT_MENU_ADD)"
        echoContent yellow "3.$(t CARPOOL_MENU_ENTRY)"
        echoContent yellow "4.$(t ACCOUNT_MENU_SUBSCRIBE)"
        echoContent yellow "0.$(t BACK)"
        echoContent red "=============================================================="
        read -r -p "$(t PROMPT_SELECT):" choice || [[ -n "${choice}" ]] || return "${rc}"
        case "${choice}" in
            0 | "")
                menu
                return
                ;;
            1) accountListMenu ;;
            2) addUser ;;
            3) carpoolMenu ;;
            4) subscribeSettingsMenu ;;
            *) echoContent red " ---> $(t INVALID_SELECTION)" ;;
        esac
        rc=$?
    done
}

# accountListMenu → 用户管理 → 用户列表。拼车开着时上面是拼车概况，每行带已用、额度、到期、状态（与页面同一份数据），
# 没纳入拼车的账号也列出来；按名字排。选一个人进 accountMenu，只有一个人时直接进。0 或回车回用户管理；输入读完就退出
accountListMenu() {
    local state rows choice i rc=0
    local -a names lines
    while true; do
        state=
        if carpoolEnabled; then
            state=$(carpoolReadState) || state=
        fi
        if [[ -n "${state}" ]]; then
            rows=$({
                carpoolUsageTable "${state}" "$(date +%F)"
                carpoolForeignAccounts "${state}" "$(carpoolCurrentClientsMap)" | jq -r --arg s "$(t ACCOUNT_FOREIGN)" 'keys[] | "\(.)\t-\t-\t-\t\($s)\t-"'
            } | sort -f -t $'\t' -k1,1)
        else
            rows=$(accountAllNames | sort -f)
        fi
        mapfile -t names < <(cut -f1 <<<"${rows}" | grep -v '^$')
        if ((${#names[@]} == 0)); then
            echoContent yellow " ---> $(t ACCOUNT_LIST_EMPTY)"
            return 0
        fi
        if ((${#names[@]} == 1)); then
            accountMenu "${names[0]}"
            return
        fi
        echoContent skyBlue "\n$(t ACCOUNT_MENU_LIST)"
        lines=("${names[@]}")
        if [[ -n "${state}" ]]; then
            carpoolUsageHeader "${state}"
            mapfile -t lines < <({
                printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$(t CARPOOL_PAGE_NAME)" "$(t CARPOOL_PAGE_USED)" "$(t CARPOOL_PAGE_QUOTA)" \
                    "$(t CARPOOL_PAGE_EXPIRE)" "$(t CARPOOL_PAGE_NEXT_RESET)" "$(t CARPOOL_PAGE_STATUS)"
                awk -F'\t' -v OFS='\t' '$1 != "" { print $1, $2, $3, $4, $6, $5 }' <<<"${rows}"
            } | alignColumns)
            printf '     %s\n' "${lines[0]}"
            lines=("${lines[@]:1}")
        fi
        for i in "${!lines[@]}"; do
            printf '%3d. %s\n' "$((i + 1))" "${lines[i]}"
        done
        printf '%3d. %s\n' 0 "$(t BACK)"
        read -r -p "$(t ACCOUNT_LIST_PICK)" choice || [[ -n "${choice}" ]] || return "${rc}"
        if [[ -z "${choice}" || "${choice}" == "0" ]]; then
            return 0
        fi
        if [[ "${choice}" =~ ^[1-9][0-9]{0,3}$ ]] && ((choice <= ${#names[@]})); then
            accountMenu "${names[choice - 1]}"
            rc=$?
        else
            echoContent red " ---> $(t INVALID_SELECTION)"
            rc=1
        fi
    done
}

# accountMenu NAME → 用户列表里选中的一个人：分享链接、订阅地址、删除；拼车开着且他是成员时还有续期、改额度、改协议、换 UUID、清零、改重置日，
# 删除走成员移除（没纳入拼车的不在这里删）。编号不随这些变。做完一项回到这里，人删掉了或 0、回车回列表；输入读完就退出
accountMenu() {
    local name=$1 choice state member row u q e st nr header rc=0
    while true; do
        state=
        member=
        if carpoolEnabled; then
            state=$(carpoolReadState) || state=
        fi
        if [[ -n "${state}" ]] && jq -e --arg n "${name}" '.members | has($n)' <<<"${state}" >/dev/null 2>&1; then
            member=1
        elif ! accountAllNames | grep -Fx -- "${name}" >/dev/null; then
            return 0
        fi
        header=${name}
        if [[ -n "${member}" ]]; then
            row=$(carpoolUsageTable "${state}" "$(date +%F)" | awk -F'\t' -v n="${name}" '$1 == n')
            IFS=$'\t' read -r _ u q e st nr <<<"${row}"
            header="${name} · ${u} / ${q} · $(t CARPOOL_PAGE_EXPIRE) ${e} · $(t CARPOOL_PAGE_NEXT_RESET) ${nr} · ${st}"
        elif [[ -n "${state}" ]]; then
            header="${name} · $(t ACCOUNT_FOREIGN)"
        fi
        echoContent skyBlue "\n${header}"
        echoContent skyBlue "=============================================================="
        echoContent yellow "1.$(t ACCOUNT_LINKS)"
        echoContent yellow "2.$(t ACCOUNT_SUBSCRIBE)"
        if [[ -n "${member}" ]]; then
            echoContent yellow "3.$(t CARPOOL_MEMBER_RENEW)"
            echoContent yellow "4.$(t CARPOOL_MEMBER_QUOTA)"
            echoContent yellow "5.$(t CARPOOL_MEMBER_PROTOCOLS)"
            echoContent yellow "6.$(t CARPOOL_MEMBER_UUID)"
            echoContent yellow "7.$(t ACCOUNT_RESET_USAGE)"
        fi
        if [[ -n "${member}" || -z "${state}" ]]; then
            echoContent yellow "8.$(t ACCOUNT_DELETE)"
        fi
        if [[ -n "${member}" ]]; then
            echoContent yellow "9.$(t CARPOOL_MEMBER_RESET_DAY)"
        fi
        echoContent yellow "0.$(t BACK)"
        echoContent skyBlue "=============================================================="
        read -r -p "$(t PROMPT_SELECT):" choice || [[ -n "${choice}" ]] || return "${rc}"
        if [[ -z "${member}" && "${choice}" =~ ^[345679]$ ]] || [[ "${choice}" == "8" && -z "${member}" && -n "${state}" ]]; then
            echoContent red " ---> $(t INVALID_SELECTION)"
            rc=1
            continue
        fi
        case "${choice}" in
            0 | "") return 0 ;;
            1) accountShowLinks "${name}" ;;
            2) carpoolShowMemberLinks "${name}" full ;;
            3) carpoolMemberEdit renew "${name}" ;;
            4) carpoolMemberEdit quota "${name}" ;;
            5) carpoolMemberEdit protocols "${name}" ;;
            6) carpoolMemberEdit uuid "${name}" ;;
            7) carpoolResetUsage "${name}" ;;
            8) if [[ -n "${member}" ]]; then carpoolMemberEdit remove "${name}"; else removeAccount "${name}"; fi ;;
            9) carpoolMemberEdit resetday "${name}" ;;
            *) echoContent red " ---> $(t INVALID_SELECTION)" ;;
        esac
        rc=$?
    done
}

# accountShowLinks NAME → 这个人在各协议上的分享链接与二维码；不在任何入站里（拼车停用中）就说明
accountShowLinks() {
    if ! accountAllNames | grep -Fx -- "$1" >/dev/null; then
        echoContent yellow " ---> $(t ACCOUNT_NOT_IN_INBOUNDS "$1")"
        return 0
    fi
    showAccounts 1 "$1"
}

# subscribeSettingsMenu → 用户管理 → 订阅设置：重建全部订阅（第一次在这里开通，换 salt 也在这里）、管理其他机器的订阅、
# 把独立端口的订阅并到节点端口（能并时才列）。做完一项回到这里，0 或回车回用户管理；输入读完就退出
subscribeSettingsMenu() {
    local choice canMerge rc=0
    while true; do
        canMerge=
        if ! subscribeIsMerged && [[ -n "$(subscribeConfPort)" ]] && subscribeMergedHost any >/dev/null; then
            canMerge=1
        fi
        echoContent skyBlue "\n$(t ACCOUNT_MENU_SUBSCRIBE)"
        echoContent red "=============================================================="
        echoContent yellow "1.$(t SUBSCRIBE_MENU_REBUILD)"
        echoContent yellow "2.$(t SUBSCRIBE_MENU_REMOTE)"
        if [[ -n "${canMerge}" ]]; then
            echoContent yellow "3.$(t SUBSCRIBE_MERGE_MENU)"
        fi
        echoContent yellow "0.$(t BACK)"
        echoContent red "=============================================================="
        read -r -p "$(t PROMPT_SELECT):" choice || [[ -n "${choice}" ]] || return "${rc}"
        case "${choice}" in
            0 | "") return 0 ;;
            1) subscribe "" true ;;
            2) addSubscribeMenu ;;
            3) if [[ -n "${canMerge}" ]]; then subscribeMergeExisting; else echoContent red " ---> $(t INVALID_SELECTION)"; fi ;;
            *) echoContent red " ---> $(t INVALID_SELECTION)" ;;
        esac
        rc=$?
    done
}

# 安装订阅
installSubscribe() {
    readNginxSubscribe
    if [[ -z "${subscribePort}" ]]; then

        nginxVersion=$(nginx -v 2>&1)

        if echo "${nginxVersion}" | grep -q "not found" || [[ -z "${nginxVersion}" ]]; then
            echoContent yellow "未检测到nginx，无法使用订阅服务\n"
            read -r -p "是否安装[y/n]？" installNginxStatus
            if isYesInput "${installNginxStatus}"; then
                installNginxTools || exit 1
                nginxVersion=$(nginx -v 2>&1)
            else
                echoContent red " ---> 放弃安装nginx\n"
                exit 1
            fi
        fi
        if subscribeTryMerge; then
            bootStartup nginx
            if ! subscribeMergeRestart; then
                echoContent red " ---> $(t SUBSCRIBE_MERGE_FAILED)"
                exit 1
            fi
            return 0
        fi
        rm -f "${nginxConfigPath}subscribe_locations.inc"
        echoContent yellow "开始配置订阅，请输入订阅的端口\n"

        mapfile -t result < <(initSingBoxPort "${subscribePort}")
        echo
        echoContent yellow " ---> 开始配置订阅的伪装站点\n"
        nginxBlog
        echo
        local subscribeServerName="${currentHost:-${domain}}"
        if [[ -z "${subscribeServerName}" || ! -f "${TLS_DIR}/${subscribeServerName}.crt" || ! -f "${TLS_DIR}/${subscribeServerName}.key" ]]; then
            echoContent yellow "未发现tls证书，使用无加密订阅，可能被运营商拦截，请注意风险。"
            echo
            read -r -p "是否使用http订阅[y/n]？" addNginxSubscribeStatus
            echo
            if ! isYesInput "${addNginxSubscribeStatus}"; then
                echoContent yellow " ---> 退出安装"
                exit
            fi
        fi
        renderSubscribeConf "${result[-1]}" "${subscribeServerName}"
        bootStartup nginx
        handleNginx stop
        handleNginx start
    fi
    if [[ -z $(nginxPids) ]]; then
        handleNginx start
    fi
}

# subscribeConfMaps / subscribeConfLocations → 订阅的 http 级 map 与两个 location，独立端口与并口两种形态共用同一份文本。
# 文件名一律是 32 位十六进制 md5，location 只收这种名字；正则带花括号必须加引号；map 求值会冲掉 $1，文件名用命名捕获。
# 没有这个键时转给 /s/-（不匹配这两个正则），由本站对不存在的路径的那套处理来答：状态码与响应头和别的 404 分不出来
subscribeConfMaps() {
    cat <<EOF
map \$http_user_agent \$paSubFormat {
    default                            default;
    "~*^karing/"                       sing-box;
    "~*^hiddifynext"                   sing-box;
    "~*^(?:nekobox|throne)/"           default;
    "~^SF[AIMT]\b"                     sing-box;
    "~*^clash\.meta/"                  clashMeta;
    "~*^(?:clash|mihomo|flclash|stash)" clashMetaProfiles;
    "~*sing-?box"                      sing-box;
}
map \$uri \$paSubUserinfo {
    default "";
    include ${PROXY_AGENT_DIR}/subscribe_userinfo*.map;
}
EOF
}
subscribeConfLocations() {
    cat <<EOF
    location ~ "^/s/(?<paSubKey>[0-9a-f]{32})\$" {
        default_type 'text/plain; charset=utf-8';
        add_header Profile-Update-Interval 12;
        add_header Subscription-Userinfo \$paSubUserinfo;
        add_header Vary User-Agent;
        root ${SUBSCRIBE_DIR};
        try_files /\$paSubFormat/\$paSubKey /default/\$paSubKey /s/-;
    }
    location ~ "^/s/(?<paSubDir>clashMeta|default|clashMetaProfiles|sing-box|sing-box_profiles)/(?<paSubFile>[0-9a-f]{32})\$" {
        default_type 'text/plain; charset=utf-8';
        add_header Profile-Update-Interval 12;
        add_header Subscription-Userinfo \$paSubUserinfo;
        root ${SUBSCRIBE_DIR};
        try_files /\$paSubDir/\$paSubFile /s/-;
    }
EOF
}

# subscribeIsMerged → 0 = 订阅没有自己的端口：subscribe.conf 只剩 map，location 在 subscribe_locations.inc 里，
# 由 0 的两个回落站点（alone.conf）与 Reality 的本机目标站点（reality_dest.conf）include
subscribeIsMerged() {
    [[ -n "${nginxConfigPath}" && -f "${nginxConfigPath}subscribe.conf" ]] && grep -q '^# merged' "${nginxConfigPath}subscribe.conf"
}

# subscribeLocationsFile → 订阅的 location 所在的文件：并口时是片段，独立端口时是 subscribe.conf；拼车页面块也插在这里
subscribeLocationsFile() {
    if subscribeIsMerged; then
        echo "${nginxConfigPath}subscribe_locations.inc"
    else
        echo "${nginxConfigPath}subscribe.conf"
    fi
}

# subscribeMergedHost [any] → 输出「端口 域名」：并口的订阅此刻从哪个对外端口取得到；没有能带它的站点返回 1。
# 先看 Xray 的 0（alone.conf），再看目标是本机的 7（reality_dest.conf）。默认要求站点已 include 片段，any 不看（判断能不能并时用）
subscribeMergedHost() {
    local any=${1:-} conf file port= name=
    conf="${nginxConfigPath}alone.conf"
    file="${XRAY_CONF_DIR}/02_VLESS_TCP_inbounds.json"
    if [[ "${coreKind:-1}" != "2" && -f "${conf}" && -f "${file}" ]] && { [[ -n "${any}" ]] || grep -q 'subscribe_locations' "${conf}"; }; then
        port=$(jq -r '.inbounds[0].port // empty' "${file}" 2>/dev/null)
        name=$(awk '$1 == "server_name" && $2 != "_;" { sub(/;$/, "", $2); print $2; exit }' "${conf}")
    fi
    conf="${nginxConfigPath}reality_dest.conf"
    if [[ -z "${port}" || -z "${name}" ]] && [[ -f "${conf}" ]] && { [[ -n "${any}" ]] || grep -q 'subscribe_locations' "${conf}"; }; then
        port=
        file="${XRAY_CONF_DIR}/07_VLESS_vision_reality_inbounds.json"
        if [[ "${coreKind:-1}" != "2" && -f "${file}" ]]; then
            port=$(jq -r 'select((.inbounds[1].streamSettings.realitySettings.target // "") | startswith("127.0.0.1:")) | .inbounds[0].port // empty' "${file}" 2>/dev/null)
        fi
        file="${SINGBOX_FRAGMENT_DIR}/07_VLESS_vision_reality_inbounds.json"
        if [[ -z "${port}" && "${coreKind:-2}" != "1" && -f "${file}" ]]; then
            port=$(jq -r 'select(.inbounds[0].tls.reality.handshake.server == "127.0.0.1") | .inbounds[0].listen_port // empty' "${file}" 2>/dev/null)
        fi
        name=$(awk '$1 == "server_name" { sub(/;$/, "", $2); print $2; exit }' "${conf}")
    fi
    [[ "${port}" =~ ^[0-9]+$ && -n "${name}" ]] || return 1
    echo "${port} ${name}"
}

# subscribePortIsRealityTarget PORT → 0 = 有 Reality 入站的目标指着这个端口。旧版脚本的「用本机域名当目标」写的是
# `域名:<订阅端口>`，这时订阅端口一撤 Reality 的每次握手都没处转，所以这种机器先重选一次目标才能并
subscribePortIsRealityTarget() {
    local port=$1 files=()
    [[ "${port}" =~ ^[0-9]+$ ]] || return 1
    mapfile -t files < <(ls "${XRAY_CONF_DIR}"/*_inbounds.json "${SINGBOX_FRAGMENT_DIR}"/*_inbounds.json 2>/dev/null)
    ((${#files[@]})) || return 1
    jq --arg p "${port}" '[.inbounds[]? | (.streamSettings.realitySettings.target? // "" | tostring | endswith(":" + $p)),
        ((.tls.reality.handshake.server_port? // "" | tostring) == $p)] | any' "${files[@]}" 2>/dev/null | grep -x true >/dev/null
}

# subscribeAuthority HOST → 订阅地址里的「主机[:端口]」，https 的 443 不写端口。先调 readNginxSubscribe
subscribeAuthority() {
    if [[ "${subscribeType}" == "https" && "${subscribePort}" == "443" ]]; then
        echo "$1"
    else
        echo "$1:${subscribePort}"
    fi
}

# subscribeEnsureIncludes → 给 alone.conf 的两个回落站点和 reality_dest.conf 补上片段的 include（旧版脚本写的没有）。
# 通配写法：片段不在时 nginx -t 照过。只在 `location / {` 前插，已有就不动
subscribeEnsureIncludes() {
    local conf line="include ${nginxConfigPath}subscribe_locations*.inc;"
    for conf in "${nginxConfigPath}alone.conf" "${nginxConfigPath}reality_dest.conf"; do
        [[ -f "${conf}" ]] || continue
        grep -q 'subscribe_locations' "${conf}" && continue
        awk -v inc="${line}" '/^[[:space:]]*location \/ \{/ { match($0, /^[[:space:]]*/); print substr($0, 1, RLENGTH) inc } { print }' "${conf}" >"${conf}.inc.tmp" \
            && cat "${conf}.inc.tmp" >"${conf}"
        rm -f "${conf}.inc.tmp"
    done
}

# renderSubscribeMerged DOMAIN → 写并口形态：subscribe.conf 只有 map 与标记行（记着域名，退回独立端口时要用），location 进片段。
# 片段里原有的拼车页面块由调用方补回
renderSubscribeMerged() {
    {
        printf '# proxy-agent subscribe.conf r%s\n# merged %s\n' "${SUBSCRIBE_CONF_REVISION}" "$1"
        subscribeConfMaps
    } >"${nginxConfigPath}subscribe.conf"
    subscribeConfLocations >"${nginxConfigPath}subscribe_locations.inc"
}

# subscribeRewriteMerged DOMAIN → 按当前模板重写并口的两个文件，片段里原有的拼车页面块补回
subscribeRewriteMerged() {
    local inc="${nginxConfigPath}subscribe_locations.inc" hadPage=
    grep -qs '# carpool-page-begin' "${inc}" && hadPage=1
    renderSubscribeMerged "$1"
    if [[ -n "${hadPage}" ]] && carpoolInsertPageBlock "${inc}" "${inc}.new"; then
        cat "${inc}.new" >"${inc}"
    fi
    rm -f "${inc}.new"
}

# subscribeSettleMerged → 装机收尾或换了 Reality 目标之后给并口的订阅对一次账：还有站点带着就按它的域名重写，
# 没有了就退回独立端口。调用方随后要让 nginx 重读
subscribeSettleMerged() {
    local host
    subscribeEnsureIncludes
    if host=$(subscribeMergedHost); then
        subscribeRewriteMerged "${host#* }"
    else
        subscribeUnmerge
    fi
}

# subscribeMergeBackups save|drop|restore → 并口要动的四个文件的 .merge.bak。save：清掉旧的再逐个复制，有一个复制不成就
# 全删并返回 1；drop：删掉；restore：删掉并口写出的两个文件，把备份放回原名
subscribeMergeBackups() {
    local mode=$1 f conf
    if [[ "${mode}" == "save" ]]; then
        subscribeMergeBackups drop
    elif [[ "${mode}" == "restore" ]]; then
        rm -f "${nginxConfigPath}subscribe.conf" "${nginxConfigPath}subscribe_locations.inc"
    fi
    for f in subscribe.conf subscribe_locations.inc alone.conf reality_dest.conf; do
        conf="${nginxConfigPath}${f}"
        if [[ "${mode}" == "drop" ]]; then
            rm -f "${conf}.merge.bak"
        elif [[ "${mode}" == "restore" && -f "${conf}.merge.bak" ]]; then
            mv -f "${conf}.merge.bak" "${conf}"
        elif [[ "${mode}" == "save" && -f "${conf}" ]] && ! cp -f "${conf}" "${conf}.merge.bak"; then
            subscribeMergeBackups drop
            return 1
        fi
    done
    return 0
}

# subscribeTryMerge → 有能带订阅的站点就写成并口并返回 0；没有、备份不齐、或写完 nginx -t 不过，就把动过的文件还原并返回 1。
# 只在订阅还没装（或并口的宿主没了）时调：不问端口、不装伪装站，宿主那边都有了。
# 返回 0 时备份还留着，调用方接着调 subscribeMergeRestart：nginx 带着新配置起来了才算数
subscribeTryMerge() {
    local host hadPage= inc="${nginxConfigPath}subscribe_locations.inc"
    host=$(subscribeMergedHost any) || return 1
    subscribePortIsRealityTarget "$(subscribeConfPort)" && return 1
    subscribeMergeBackups save || return 1
    grep -qs '# carpool-page-begin' "$(subscribeLocationsFile)" && hadPage=1
    subscribeEnsureIncludes
    renderSubscribeMerged "${host#* }"
    if [[ -n "${hadPage}" ]] && carpoolInsertPageBlock "${inc}" "${inc}.new"; then
        cat "${inc}.new" >"${inc}"
    fi
    rm -f "${inc}.new"
    if subscribeMergedHost >/dev/null && nginx -t >/dev/null 2>&1; then
        echoContent green " ---> $(t SUBSCRIBE_MERGED "${host%% *}")"
        return 0
    fi
    subscribeMergeBackups restore
    return 1
}

# subscribeMergeRestart → subscribeTryMerge 成功后重起 nginx：起来了删备份并返回 0；起不来就把并口前的文件放回去、
# 照原配置再起一次并返回 1（nginx -t 过了不等于起得来，备份要留到这一步）
subscribeMergeRestart() {
    handleNginx stop
    if (handleNginx start force); then
        subscribeMergeBackups drop
        return 0
    fi
    subscribeMergeBackups restore
    (handleNginx start force)
    return 1
}

# subscribeUnmerge → 并口的订阅没有站点能带了（这次没装 0、7 的目标也不是本机域名）：退回独立端口，端口自动挑、放行，
# 域名用并口时记下的。订阅链接跟着变，提示里写明新端口
subscribeUnmerge() {
    local conf="${nginxConfigPath}subscribe.conf" name port hadPage=
    name=$(sed -n 's/^# merged \(.*\)$/\1/p' "${conf}")
    grep -qs '# carpool-page-begin' "${nginxConfigPath}subscribe_locations.inc" && hadPage=1
    port=$(randomFreePort 10000 30000)
    rm -f "${nginxConfigPath}subscribe_locations.inc"
    allowPort "${port}"
    renderSubscribeConf "${port}" "${name}"
    [[ -n "${hadPage}" ]] && carpoolEnsureNginxLocation on
    echoContent yellow " ---> $(t SUBSCRIBE_UNMERGED "${port}")"
}

# subscribeMergeExisting → 账号管理里的入口：把已有的独立端口订阅并到 0 或 7 的端口。订阅链接会变，先确认；失败原样还原
subscribeMergeExisting() {
    local host answer conf="${nginxConfigPath}subscribe.conf"
    if subscribeIsMerged || [[ -z "$(subscribeConfPort)" ]] || ! host=$(subscribeMergedHost any); then
        echoContent yellow " ---> $(t SUBSCRIBE_MERGE_UNAVAILABLE)"
        return 0
    fi
    if subscribePortIsRealityTarget "$(subscribeConfPort)"; then
        echoContent yellow " ---> $(t SUBSCRIBE_MERGE_REALITY_TARGET "$(subscribeConfPort)")"
        return 0
    fi
    read -r -p "$(t SUBSCRIBE_MERGE_CONFIRM "${host%% *}")" answer
    isYesInput "${answer}" || return 0
    if ! subscribeTryMerge || ! subscribeMergeRestart; then
        echoContent red " ---> $(t SUBSCRIBE_MERGE_FAILED)"
        return 1
    fi
    carpoolRefreshSubscribe
    if carpoolEnabled; then
        carpoolRenderPages
    fi
    settlePortRules
}

# nginxAtLeast MIN → 0 = nginx -v 报出的版本不低于 MIN；读不出版本算不够
nginxAtLeast() {
    [[ "$(nginx -v 2>&1)" =~ nginx/([0-9]+(\.[0-9]+)+) ]] && versionGreaterOrEqual "${BASH_REMATCH[1]}" "$1"
}

# renderSubscribeConf PORT SERVER_NAME → 不交互地写 subscribe.conf：有 SERVER_NAME 的证书就是 https，没有就是 http。
# 端口与 http / https 是只问一次的设置，这份文件从设置渲染：安装流程收尾按原端口重写，域名换了跟着换
# 用量头的 map 用通配 include：文件不在时 nginx -t 照过；写成精确路径的话，文件一丢整个 nginx 都起不来
renderSubscribeConf() {
    local port=$1 subscribeServerName=$2 SSLType= serverName= nginxSubscribeSSL= listenIPv6= nginxSubscribeListen
    if [[ -n "${subscribeServerName}" && -f "${TLS_DIR}/${subscribeServerName}.crt" && -f "${TLS_DIR}/${subscribeServerName}.key" ]]; then
        SSLType="ssl"
        serverName="server_name ${subscribeServerName};"
        nginxSubscribeSSL="ssl_certificate ${TLS_DIR}/${subscribeServerName}.crt;ssl_certificate_key ${TLS_DIR}/${subscribeServerName}.key;"
    fi
    if [[ -n "$(curl --connect-timeout 2 -s -6 https://www.cloudflare.com/cdn-cgi/trace | grep "ip" | cut -d "=" -f 2)" ]]; then
        listenIPv6="listen [::]:${port} ${SSLType};"
    fi
    # 不带 SNI 或 SNI 不对的握手直接拒，按 IP 扫的拿不到域名证书（与 0 的 rejectUnknownSni 一致）；
    # ssl_reject_handshake 从 nginx 1.19.4 起才有，旧版写进去 nginx -t 不过、整个 nginx 起不来。
    # 同端口别的配置已有 default_server 时不加：两个 default_server 让 nginx 拒载
    local rejectUnknownSniBlock= rejectListen="listen ${port} ssl default_server;" otherDefault=
    if [[ "${SSLType}" == "ssl" ]] && nginxAtLeast 1.19.4; then
        otherDefault=$(nginxDefaultServerFile "${port}" "${nginxConfigPath}subscribe.conf")
        if [[ -n "${otherDefault}" ]]; then
            echoContent yellow " ---> $(t SUBSCRIBE_DEFAULT_SERVER_TAKEN "${port}" "${otherDefault}")"
        else
            if [[ -n "${listenIPv6}" ]]; then
                rejectListen+="listen [::]:${port} ssl default_server;"
            fi
            # 明文 HTTP 打到这个端口、Host 又对不上时是这个块回的 400，不关 server_tokens 就把 nginx 版本号交出去了
            rejectUnknownSniBlock=$(printf 'server {\n    %s\n    server_tokens off;\n    ssl_reject_handshake on;\n}' "${rejectListen}")
        fi
    fi
    if nginxAtLeast 1.25.1; then
        nginxSubscribeListen="listen ${port} ${SSLType} so_keepalive=on;http2 on;${listenIPv6}"
    else
        nginxSubscribeListen="listen ${port} ${SSLType} so_keepalive=on;${listenIPv6}"
    fi

    # 订阅文件名一律是 32 位十六进制 md5，location 只收这种名字：捕获里没有 / 和 .，拼不出目录外的路径。正则带花括号，
    # 必须加引号，否则 nginx 当成块的开头；readNginxSubscribe 取第一行 listen、靠 sing-box 这个词认文件，主 server 块要排在最前
    # 通用地址按 UA 给格式：规则锚定开头（Hiddify / NekoBox / Karing 的 UA 带着别家的名字），map 求值会冲掉 $1，文件名用命名捕获
    cat <<EOF >${nginxConfigPath}subscribe.conf
# proxy-agent subscribe.conf r${SUBSCRIBE_CONF_REVISION}
$(subscribeConfMaps)
server {
    ${nginxSubscribeListen}
    ${serverName}
    ${nginxSubscribeSSL}
    ssl_protocols              TLSv1.2 TLSv1.3;
    ssl_ciphers                TLS13_AES_128_GCM_SHA256:TLS13_AES_256_GCM_SHA384:TLS13_CHACHA20_POLY1305_SHA256:ECDHE-ECDSA-AES128-GCM-SHA256:ECDHE-ECDSA-AES256-GCM-SHA384:ECDHE-ECDSA-CHACHA20-POLY1305;
    ssl_prefer_server_ciphers  on;

    resolver                   1.1.1.1 valid=60s;
    resolver_timeout           2s;
    client_max_body_size 100m;
    server_tokens off;
    root ${nginxStaticPath};
$(subscribeConfLocations)
    location / {
    }
}
${rejectUnknownSniBlock}
EOF
}

# nginxDefaultServerFile PORT SELF → 别的 nginx 配置在 PORT 的通配地址上声明了 default_server 就输出那个文件，没有输出空。
# 读 nginx -T 的全量配置，SELF 这份不算；nginx -T 失败时输出空
nginxDefaultServerFile() {
    nginx -T 2>/dev/null | awk -v port="$1" -v self="$2" '
        /^# configuration file / { file = $4; sub(/:$/, "", file); next }
        file == self { next }
        {
            sub(/#.*/, "")
            n = split($0, parts, ";")
            for (i = 1; i <= n; i++) {
                if (split(parts[i], w, " ") < 2 || w[1] != "listen" || parts[i] !~ /[ \t]default_server([ \t]|$)/) continue
                if (w[2] == port || w[2] == "*:" port || w[2] == "0.0.0.0:" port || w[2] == "[::]:" port) { print file; exit }
            }
        }'
}

# nginxListenPorts → nginx 现有配置里 listen 的端口，一行一个；nginx -T 失败时输出空
nginxListenPorts() {
    nginx -T 2>/dev/null | awk '
        {
            sub(/#.*/, "")
            n = split($0, parts, ";")
            for (i = 1; i <= n; i++) {
                if (split(parts[i], w, " ") < 2 || w[1] != "listen") continue
                sub(/.*:/, "", w[2])
                if (w[2] ~ /^[0-9]+$/) print w[2]
            }
        }'
}

# ensureSubscribeConfCurrent → subscribe.conf 第一行不是当前模板修订号（旧版脚本写的）就按原端口、原域名重写，
# 拼车页面块补回；nginx -t 不过就逐字还原。原来是 https、证书已不在的不动（重写会降成 http）
ensureSubscribeConfCurrent() {
    local conf="${nginxConfigPath}subscribe.conf" port serverNameValue hadPage=
    [[ -n "${nginxConfigPath}" && -f "${conf}" ]] && command -v nginx >/dev/null 2>&1 || return 0
    [[ "$(head -1 "${conf}")" == "# proxy-agent subscribe.conf r${SUBSCRIBE_CONF_REVISION}" ]] && return 0
    if subscribeIsMerged; then
        cp -f "${conf}" "${conf}.upgrade.bak" && cp -f "${nginxConfigPath}subscribe_locations.inc" "${nginxConfigPath}subscribe_locations.inc.upgrade.bak" || return 0
        subscribeRewriteMerged "$(sed -n 's/^# merged \(.*\)$/\1/p' "${conf}")"
        if nginx -t >/dev/null 2>&1; then
            rm -f "${conf}.upgrade.bak" "${nginxConfigPath}subscribe_locations.inc.upgrade.bak"
            carpoolReloadNginx
        else
            mv -f "${conf}.upgrade.bak" "${conf}"
            mv -f "${nginxConfigPath}subscribe_locations.inc.upgrade.bak" "${nginxConfigPath}subscribe_locations.inc"
        fi
        return 0
    fi
    port=$(subscribeConfPort)
    [[ -n "${port}" ]] || return 0
    serverNameValue=$(grep -m1 'server_name' "${conf}" | awk '{print $2}' | tr -d ';')
    if grep -m1 "listen" "${conf}" | grep " ssl" >/dev/null && [[ ! -f "${TLS_DIR}/${serverNameValue}.crt" || ! -f "${TLS_DIR}/${serverNameValue}.key" ]]; then
        return 0
    fi
    grep -q '# carpool-page-begin' "${conf}" && hadPage=1
    cp -f "${conf}" "${conf}.upgrade.bak" || return 0
    renderSubscribeConf "${port}" "${serverNameValue}"
    if [[ -n "${hadPage}" ]] && carpoolInsertPageBlock "${conf}" "${conf}.new"; then
        mv -f "${conf}.new" "${conf}"
    fi
    rm -f "${conf}.new"
    if nginx -t >/dev/null 2>&1; then
        rm -f "${conf}.upgrade.bak"
        carpoolReloadNginx
        echoContent green " ---> $(t SUBSCRIBE_CONF_UPGRADED)"
    else
        mv -f "${conf}.upgrade.bak" "${conf}"
        echoContent yellow " ---> $(t SUBSCRIBE_CONF_UPGRADE_FAILED "${conf}")"
    fi
}

# subscribeRebuildAfterUpgrade → 订阅文件不是本版脚本建全的（版本标记对不上或不在：升级过，或上次重建没建全），就沿用 salt 静默重建（其他机器的订阅照拉），
# 一次运行只试一次，没建完下次运行再试。
# 没有 salt、订阅没装或域名对不上时 subscribe 会提问，nginx 没跑它会替机主起，所以这几种和 dry-run 一样跳过；没装内核它什么都不建
subscribeRebuildAfterUpgrade() {
    [[ -z "${subscribeRebuildTried}" && -n "${coreKind}" ]] || return 0
    [[ "$(cat "${SUBSCRIBE_BUILT_VERSION_FILE}" 2>/dev/null)" != "${SCRIPT_VERSION}" ]] || return 0
    [[ -s "${SUBSCRIBE_LOCAL_DIR}/subscribeSalt" && -n $(nginxPids) ]] && ! isDryRun || return 0
    readNginxSubscribe
    [[ -n "${subscribePort}" ]] || return 0
    subscribeRebuildTried=1
    echoContent skyBlue " ---> $(t SUBSCRIBE_UPGRADE_REBUILDING)"
    subscribe false true >/dev/null 2>&1
    if [[ "$(cat "${SUBSCRIBE_BUILT_VERSION_FILE}" 2>/dev/null)" == "${SCRIPT_VERSION}" ]]; then
        echoContent green " ---> $(t SUBSCRIBE_UPGRADE_REBUILT)"
    else
        echoContent yellow " ---> $(t SUBSCRIBE_UPGRADE_REBUILD_FAILED)"
    fi
}

# renderRealityLocalDest DOMAIN → reality_dest.conf：Reality 目标选本机域名时转交来的连接由它应答（该域名证书 + 伪装站），
# 只听回环、要能 TLS 1.3 与 h2。没有这个域名的证书就不写，返回 1
renderRealityLocalDest() {
    local domainName=$1 h2Listen= h2Line=
    [[ -n "${nginxConfigPath}" && -f "${TLS_DIR}/${domainName}.crt" && -f "${TLS_DIR}/${domainName}.key" ]] || return 1
    if nginxAtLeast 1.25.1; then
        h2Line="http2 on;"
    else
        h2Listen=" http2"
    fi
    cat <<EOF >"${nginxConfigPath}reality_dest.conf"
server {
    listen 127.0.0.1:${REALITY_LOCAL_DEST_PORT} ssl${h2Listen};
    ${h2Line}
    server_name ${domainName};
    ssl_certificate ${TLS_DIR}/${domainName}.crt;
    ssl_certificate_key ${TLS_DIR}/${domainName}.key;
    ssl_protocols TLSv1.2 TLSv1.3;
    server_tokens off;
    root ${nginxStaticPath};
    include ${nginxConfigPath}subscribe_locations*.inc;
    location / {
    }
}
EOF
}

# subscribeConfPort → 已装订阅的端口（subscribe.conf 第一行 listen），没装输出空
subscribeConfPort() {
    [[ -n "${nginxConfigPath}" && -f "${nginxConfigPath}subscribe.conf" ]] || return 0
    grep -m1 "listen" "${nginxConfigPath}subscribe.conf" | awk '{print $2}' | grep -E '^[0-9]+$'
}

# refreshSubscribeAfterInstall [xray|singbox] → 装机守卫内只准备订阅站点，服务由 installSettle 接管。
# 其他入口沿用现有端口和 salt，重启 nginx 后重建订阅。原来用 HTTPS 的订阅要有新域名的证书才能换域名。
refreshSubscribeAfterInstall() {
    local port serverNameValue hadPage= merged= writeFailed=
    subscribeIsMerged && merged=1
    port=$(subscribeConfPort)
    if [[ -n "${port}${merged}" ]] && command -v nginx >/dev/null 2>&1; then
        if [[ "${1:-}" == singbox ]]; then
            readInstallType singbox
        else
            readInstallType
        fi
        readInstallProtocolType
        readConfigHostPathUUID
        serverNameValue=${domain:-${currentHost}}
        if [[ -n "${merged}" ]]; then
            subscribeSettleMerged || writeFailed=1
        elif ! grep -m1 "listen" "${nginxConfigPath}subscribe.conf" | grep " ssl" >/dev/null \
            || [[ -n "${serverNameValue}" && -f "${TLS_DIR}/${serverNameValue}.crt" && -f "${TLS_DIR}/${serverNameValue}.key" ]]; then
            grep -q '# carpool-page-begin' "${nginxConfigPath}subscribe.conf" && hadPage=1
            renderSubscribeConf "${port}" "${serverNameValue}" || writeFailed=1
            if [[ -n "${hadPage}" ]]; then carpoolEnsureNginxLocation on || writeFailed=1; fi
        fi
        [[ -z "${1:-}" || -z "${writeFailed}" ]] || return 1
        bootStartup nginx
        if [[ -z "${1:-}" ]]; then
            handleNginx stop
            handleNginx start force
            carpoolRefreshSubscribe
        fi
    elif [[ -z "${1:-}" ]] && command -v nginx >/dev/null 2>&1 && realityLocalDestInUse; then
        handleNginx start force
    fi
    [[ -n "${1:-}" ]] || settlePortRules
}
# 卸载订阅
unInstallSubscribe() {
    rm -rf "${nginxConfigPath}subscribe.conf" >/dev/null 2>&1
    rm -f "${nginxConfigPath}subscribe_locations.inc"
}

# addSubscribeMenu → 订阅设置 → 管理其他订阅：添加或移除并进本机订阅的其他机器，改完重建订阅（沿用 salt，一人一行）
addSubscribeMenu() {
    echoContent skyBlue "\n===================== 添加其他机器订阅 ======================="
    echoContent yellow "1.添加"
    echoContent yellow "2.移除"
    echoContent red "=============================================================="
    read -r -p "请选择:" addSubscribeStatus
    if [[ "${addSubscribeStatus}" == "1" ]]; then
        addOtherSubscribe
    elif [[ "${addSubscribeStatus}" == "2" ]]; then
        local file="${SUBSCRIBE_REMOTE_DIR}/remoteSubscribeUrl"
        if [[ ! -f "${file}" ]]; then
            echoContent green " ---> 未安装其他订阅"
            return 0
        fi
        grep -v '^$' "${file}" | awk '{print NR""":"$0}'
        read -r -p "请选择要删除的订阅编号[仅支持单个删除]:" delSubscribeIndex
        # 只认清单里有的编号：这个值要进 sed 的地址，越界时 sed 什么都不删也返回 0
        if [[ ! "${delSubscribeIndex}" =~ ^[1-9][0-9]{0,3}$ ]] || ((delSubscribeIndex > $(grep -c . "${file}"))); then
            echoContent red " ---> 输入有误"
            return 1
        fi

        sed -i "${delSubscribeIndex}d" "${file}" || return 1

        echoContent green " ---> 其他机器订阅删除成功"
        subscribe false true
    fi
}
# 添加其他机器clashMeta订阅
addOtherSubscribe() {
    echoContent yellow "#注意事项:"
    echoContent yellow "请输入目标站点信息，确保与 Reality 配置相匹配。"
    echoContent yellow "$(t REMOTE_SUBSCRIBE_ACCOUNT_MATCH)"
    echoContent skyBlue "录入示例：www.example.com:443:vps1\n"
    read -r -p "请输入域名 端口 机器别名:" remoteSubscribeUrl
    if [[ -z "${remoteSubscribeUrl}" ]]; then
        echoContent red " ---> 不可为空"
        return 1
    elif ! echo "${remoteSubscribeUrl}" | grep -q ":"; then
        echoContent red " ---> 规则不合法"
    else

        # 别名拼进并入节点的 tag：两台机器同名时 tag 重复，sing-box 整份配置都不认
        local file="${SUBSCRIBE_REMOTE_DIR}/remoteSubscribeUrl" alias
        IFS=: read -r _ _ alias _ <<<"${remoteSubscribeUrl}"
        if [[ -f "${file}" ]] && awk -F: -v a="${alias}" '$3 == a { found = 1 } END { exit !found }' "${file}"; then
            echoContent red " ---> $(t REMOTE_SUBSCRIBE_ALIAS_EXISTS "${alias}")"
            return 1
        fi
        echo
        read -r -p "是否是HTTP订阅？[y/n]" httpSubscribeStatus
        if isYesInput "${httpSubscribeStatus}"; then
            remoteSubscribeUrl="${remoteSubscribeUrl}:http"
        fi
        echo "${remoteSubscribeUrl}" >>"${file}" || return 1
        subscribe false true
    fi
}
# clashMetaConfig URL MD5 → 写 Clash 配置；provider 名与缓存路径用订阅地址的 md5，不能用 salt：
# 配置发给每个 Clash 用户，有了 salt 再知道别人的用户名，就能算出别人的订阅地址
clashMetaConfig() {
    local url=$1
    local id=$2
    cat <<EOF >"${SUBSCRIBE_DIR}/clashMetaProfiles/${id}"
log-level: info
mode: rule
ipv6: true
mixed-port: 7890
# 默认不向局域网开放本地代理端口（公共 Wi-Fi 下 7890 无认证对全网段可见）。
# 需要给局域网设备共享时把 allow-lan 改为 true——下面两项已按共享场景配好。
allow-lan: false
bind-address: "*"
lan-allowed-ips:
  - 0.0.0.0/0
  - ::/0
find-process-mode: strict
# external-controller 仅绑 loopback：避免共享 LAN（公司/学校/酒店 Wi-Fi）上其他设备
# 直连 Yacd / Clash Verge API 偷节点信息或切换出口。Yacd/Verge 在本机运行，loopback 够用。
external-controller: 127.0.0.1:9090

geox-url:
  geoip: "https://fastly.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@release/geoip.dat"
  geosite: "https://fastly.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@release/geosite.dat"
  mmdb: "https://fastly.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@release/geoip.metadb"
geo-auto-update: true
geo-update-interval: 24

external-controller-cors:
  allow-private-network: true

# global-client-fingerprint 已被 mihomo 弃用；每个 proxy 内部已显式声明 client-fingerprint。

profile:
  store-selected: true
  store-fake-ip: true

sniffer:
  enable: true
  override-destination: false
  sniff:
    QUIC:
      ports: [ 443 ]
    TLS:
      ports: [ 443 ]
    HTTP:
      ports: [80]


dns:
  enable: true
  prefer-h3: false
  # 与 allow-lan: false 配套仅监听回环；开共享时改 0.0.0.0:1053
  listen: 127.0.0.1:1053
  ipv6: true
  enhanced-mode: fake-ip
  fake-ip-range: 198.18.0.1/16
  fake-ip-filter:
    - '*.lan'
    - '*.local'
    - 'dns.google'
    - "localhost.ptlogin2.qq.com"
  use-hosts: true
  nameserver:
    - https://1.1.1.1/dns-query
    - https://8.8.8.8/dns-query
    - 1.1.1.1
    - 8.8.8.8
  proxy-server-nameserver:
    - https://223.5.5.5/dns-query
    - https://1.12.12.12/dns-query
  nameserver-policy:
    "geosite:cn,private":
      - https://doh.pub/dns-query
      - https://dns.alidns.com/dns-query

proxy-providers:
  ${id}_provider:
    type: http
    path: ./${id}_provider.yaml
    url: ${url}
    interval: 3600
    proxy: DIRECT
    health-check:
      enable: true
      url: https://cp.cloudflare.com/generate_204
      interval: 300

proxy-groups:
  - name: 手动切换
    type: select
    use:
      - ${id}_provider
    proxies: null
  - name: 自动选择
    type: url-test
    url: https://www.gstatic.com/generate_204
    interval: 36000
    tolerance: 50
    use:
      - ${id}_provider
    proxies: null

  - name: 全球代理
    type: select
    use:
      - ${id}_provider
    proxies:
      - 手动切换
      - 自动选择

  - name: 流媒体
    type: select
    use:
      - ${id}_provider
    proxies:
      - 手动切换
      - 自动选择
      - DIRECT
  - name: DNS_Proxy
    type: select
    use:
      - ${id}_provider
    proxies:
      - 自动选择
      - 手动切换
      - DIRECT

  - name: Telegram
    type: select
    use:
      - ${id}_provider
    proxies:
      - 手动切换
      - 自动选择
  - name: Google
    type: select
    use:
      - ${id}_provider
    proxies:
      - 手动切换
      - 自动选择
      - DIRECT
  - name: YouTube
    type: select
    use:
      - ${id}_provider
    proxies:
      - 手动切换
      - 自动选择
  - name: Netflix
    type: select
    use:
      - ${id}_provider
    proxies:
      - 流媒体
      - 手动切换
      - 自动选择
  - name: Spotify
    type: select
    use:
      - ${id}_provider
    proxies:
      - 流媒体
      - 手动切换
      - 自动选择
      - DIRECT
  - name: HBO
    type: select
    use:
      - ${id}_provider
    proxies:
      - 流媒体
      - 手动切换
      - 自动选择
  - name: Bing
    type: select
    use:
      - ${id}_provider
    proxies:
      - 手动切换
      - 自动选择


  - name: OpenAI
    type: select
    use:
      - ${id}_provider
    proxies:
      - 手动切换
      - 自动选择

  - name: ClaudeAI
    type: select
    use:
      - ${id}_provider
    proxies:
      - 手动切换
      - 自动选择

  - name: Disney
    type: select
    use:
      - ${id}_provider
    proxies:
      - 流媒体
      - 手动切换
      - 自动选择
  - name: GitHub
    type: select
    use:
      - ${id}_provider
    proxies:
      - 手动切换
      - 自动选择
      - DIRECT

  - name: 国内媒体
    type: select
    use:
      - ${id}_provider
    proxies:
      - DIRECT
  - name: 本地直连
    type: select
    use:
      - ${id}_provider
    proxies:
      - DIRECT
      - 自动选择
  - name: 漏网之鱼
    type: select
    use:
      - ${id}_provider
    proxies:
      - DIRECT
      - 手动切换
      - 自动选择
rule-providers:
  lan:
    type: http
    behavior: classical
    interval: 86400
    url: https://gh-proxy.com/https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/Lan/Lan.yaml
    path: ./Rules/lan.yaml
  reject:
    type: http
    behavior: domain
    url: https://gh-proxy.com/https://raw.githubusercontent.com/Loyalsoldier/clash-rules/release/reject.txt
    path: ./ruleset/reject.yaml
    interval: 86400
  proxy:
    type: http
    behavior: domain
    url: https://gh-proxy.com/https://raw.githubusercontent.com/Loyalsoldier/clash-rules/release/proxy.txt
    path: ./ruleset/proxy.yaml
    interval: 86400
  direct:
    type: http
    behavior: domain
    url: https://gh-proxy.com/https://raw.githubusercontent.com/Loyalsoldier/clash-rules/release/direct.txt
    path: ./ruleset/direct.yaml
    interval: 86400
  private:
    type: http
    behavior: domain
    url: https://gh-proxy.com/https://raw.githubusercontent.com/Loyalsoldier/clash-rules/release/private.txt
    path: ./ruleset/private.yaml
    interval: 86400
  gfw:
    type: http
    behavior: domain
    url: https://gh-proxy.com/https://raw.githubusercontent.com/Loyalsoldier/clash-rules/release/gfw.txt
    path: ./ruleset/gfw.yaml
    interval: 86400
  greatfire:
    type: http
    behavior: domain
    url: https://gh-proxy.com/https://raw.githubusercontent.com/Loyalsoldier/clash-rules/release/greatfire.txt
    path: ./ruleset/greatfire.yaml
    interval: 86400
  tld-not-cn:
    type: http
    behavior: domain
    url: https://gh-proxy.com/https://raw.githubusercontent.com/Loyalsoldier/clash-rules/release/tld-not-cn.txt
    path: ./ruleset/tld-not-cn.yaml
    interval: 86400
  telegramcidr:
    type: http
    behavior: ipcidr
    url: https://gh-proxy.com/https://raw.githubusercontent.com/Loyalsoldier/clash-rules/release/telegramcidr.txt
    path: ./ruleset/telegramcidr.yaml
    interval: 86400
  applications:
    type: http
    behavior: classical
    url: https://gh-proxy.com/https://raw.githubusercontent.com/Loyalsoldier/clash-rules/release/applications.txt
    path: ./ruleset/applications.yaml
    interval: 86400
  Disney:
    type: http
    behavior: classical
    url: https://gh-proxy.com/https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/Disney/Disney.yaml
    path: ./ruleset/disney.yaml
    interval: 86400
  Netflix:
    type: http
    behavior: classical
    url: https://gh-proxy.com/https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/Netflix/Netflix.yaml
    path: ./ruleset/netflix.yaml
    interval: 86400
  YouTube:
    type: http
    behavior: classical
    url: https://gh-proxy.com/https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/YouTube/YouTube.yaml
    path: ./ruleset/youtube.yaml
    interval: 86400
  HBO:
    type: http
    behavior: classical
    url: https://gh-proxy.com/https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/HBO/HBO.yaml
    path: ./ruleset/hbo.yaml
    interval: 86400
  OpenAI:
    type: http
    behavior: classical
    url: https://gh-proxy.com/https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/OpenAI/OpenAI.yaml
    path: ./ruleset/openai.yaml
    interval: 86400
  ClaudeAI:
    type: http
    behavior: classical
    url: https://gh-proxy.com/https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/Claude/Claude.yaml
    path: ./ruleset/claudeai.yaml
    interval: 86400
  Bing:
    type: http
    behavior: classical
    url: https://gh-proxy.com/https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/Bing/Bing.yaml
    path: ./ruleset/bing.yaml
    interval: 86400
  Google:
    type: http
    behavior: classical
    url: https://gh-proxy.com/https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/Google/Google.yaml
    path: ./ruleset/google.yaml
    interval: 86400
  GitHub:
    type: http
    behavior: classical
    url: https://gh-proxy.com/https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/GitHub/GitHub.yaml
    path: ./ruleset/github.yaml
    interval: 86400
  Spotify:
    type: http
    behavior: classical
    url: https://gh-proxy.com/https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/Spotify/Spotify.yaml
    path: ./ruleset/spotify.yaml
    interval: 86400
  ChinaMaxDomain:
    type: http
    behavior: domain
    interval: 86400
    url: https://gh-proxy.com/https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/ChinaMax/ChinaMax_Domain.yaml
    path: ./Rules/ChinaMaxDomain.yaml
  ChinaMaxIPNoIPv6:
    type: http
    behavior: ipcidr
    interval: 86400
    url: https://gh-proxy.com/https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/ChinaMax/ChinaMax_IP_No_IPv6.yaml
    path: ./Rules/ChinaMaxIPNoIPv6.yaml
rules:
  - RULE-SET,YouTube,YouTube,no-resolve
  - RULE-SET,Google,Google,no-resolve
  - RULE-SET,GitHub,GitHub
  - RULE-SET,telegramcidr,Telegram,no-resolve
  - RULE-SET,Spotify,Spotify,no-resolve
  - RULE-SET,Netflix,Netflix
  - RULE-SET,HBO,HBO
  - RULE-SET,Bing,Bing
  - RULE-SET,OpenAI,OpenAI
  - RULE-SET,ClaudeAI,ClaudeAI
  - RULE-SET,Disney,Disney
  - RULE-SET,proxy,全球代理
  - RULE-SET,gfw,全球代理
  - RULE-SET,applications,本地直连
  - RULE-SET,ChinaMaxDomain,本地直连
  - RULE-SET,ChinaMaxIPNoIPv6,本地直连,no-resolve
  - RULE-SET,lan,本地直连,no-resolve
  - GEOIP,CN,本地直连
  - MATCH,漏网之鱼
EOF

}
# initRandomSalt → 32 位十六进制（128 bit）。拿到自己订阅地址的人能离线穷举 salt（md5 很快），短了就能算出别人的地址
initRandomSalt() {
    od -An -N16 -tx1 /dev/urandom | tr -d ' \n'
}
# 读取自定义 salt：回车走随机，<8 位拒绝重询。
# 订阅 URL 由 md5(email+salt) 派生且 nginx 侧无鉴权，弱 salt 会让 URL 可枚举、泄漏完整节点配置。
readSubscribeSalt() {
    subscribeSalt=
    while true; do
        read -r -p "$(t SUBSCRIBE_SALT_PROMPT)" subscribeSalt
        if [[ -z "${subscribeSalt}" ]]; then
            subscribeSalt=$(initRandomSalt)
            break
        elif [[ ${#subscribeSalt} -lt 8 ]]; then
            echoContent red " ---> $(t SUBSCRIBE_SALT_TOO_SHORT)"
        else
            break
        fi
    done
}

# subscribeLocalHasEmptyHost → 0=本地生成的节点里有空地址：取不到公网 IP 时通用链接写成 @:端口，
# Clash 的 server 与 sing-box 的 "server" 是空的
subscribeLocalHasEmptyHost() {
    grep -qsE '@:[0-9]' "${SUBSCRIBE_LOCAL_DIR}"/default/* \
        || grep -qsE '^[[:space:]]*server:[[:space:]]*$' "${SUBSCRIBE_LOCAL_DIR}"/clashMeta/* \
        || grep -qsE '"server":[[:space:]]*""' "${SUBSCRIBE_LOCAL_DIR}"/sing-box/*
}

# subscribePruneOrphans → default/ 每轮整份重建（含停用成员的占位），里面有谁就是这一轮的名单；另外三个目录按人覆盖、不整清
# （模板拉不到时在册的人还要用旧配置），所以名单外的要在这里撤掉：重装换了账号之后，旧账号的地址不该还取得到配置
subscribePruneOrphans() {
    local file
    for file in "${SUBSCRIBE_DIR}"/{sing-box,sing-box_profiles,clashMetaProfiles}/*; do
        [[ -e "${SUBSCRIBE_DIR}/default/${file##*/}" ]] || rm -f "${file}"
    done
}

# subscribe [NOPROMPT] [QUIET] → 重建全部账号的订阅文件。NOPROMPT 非空：沿用 salt、不问；QUIET 非空：每人只打一行
subscribe() {
    readInstallProtocolType
    installSubscribe

    readNginxSubscribe
    local renewSalt=$1
    local showStatus=$2
    local singBoxSkipped= publishFailed= email
    if [[ "${coreKind}" == "1" || "${coreKind}" == "2" ]]; then

        echoContent skyBlue "-------------------------备注---------------------------------"
        echoContent yellow "# 查看订阅会重新生成本地账号的订阅"
        echoContent yellow "# 首次生成或更换 salt 时才要输入 md5 加密的 salt 值，如果不了解使用随机即可"
        echoContent yellow "# 不影响已添加的远程订阅的内容\n"

        if [[ -f "${SUBSCRIBE_LOCAL_DIR}/subscribeSalt" && -n $(cat "${SUBSCRIBE_LOCAL_DIR}/subscribeSalt") ]]; then
            if [[ -z "${renewSalt}" ]]; then
                # 只有明确答 n 才换：换 salt 等于换掉所有人的订阅地址，查看一次不该有这种后果
                read -r -p "$(t SUBSCRIBE_SALT_REUSE_PROMPT)" historySaltStatus
                case "${historySaltStatus,,}" in
                    n | no) readSubscribeSalt ;;
                    *) subscribeSalt=$(cat ${SUBSCRIBE_LOCAL_DIR}/subscribeSalt) ;;
                esac
            else
                subscribeSalt=$(cat ${SUBSCRIBE_LOCAL_DIR}/subscribeSalt)
            fi
        else
            readSubscribeSalt
            showStatus=
        fi
        echoContent yellow "\n ---> Salt: ${subscribeSalt}"

        # 版本标记从动手重建起撤掉、建全了才写回：中途返回或退出都留不下「已建好」，下次进菜单 subscribeRebuildAfterUpgrade 再建
        rm -f "${SUBSCRIBE_BUILT_VERSION_FILE}"
        showAccounts >/dev/null
        # 先在本地生成、查过再动已发布的：取不到公网 IP 时节点地址是空的，发出去客户端一更新就全坏，留着旧的至少还能用
        if subscribeLocalHasEmptyHost; then
            echoContent red " ---> $(t SUBSCRIBE_EMPTY_HOST)"
            return 1
        fi
        # 换了 salt 旧地址整个作废；平时这三个目录按人覆盖、不整清（模板拉不到时留着能用的旧配置）
        if [[ "$(cat "${SUBSCRIBE_LOCAL_DIR}/subscribeSalt" 2>/dev/null)" != "${subscribeSalt}" ]]; then
            rm -rf "${SUBSCRIBE_DIR}"/sing-box/* "${SUBSCRIBE_DIR}"/sing-box_profiles/* "${SUBSCRIBE_DIR}"/clashMetaProfiles/*
        fi
        # salt 到这里才落盘：上面没发布就返回时若已写了新 salt，下次比对以为没换过，旧地址的文件永远留着
        echo "${subscribeSalt}" >"${SUBSCRIBE_LOCAL_DIR}/subscribeSalt"
        rm -rf ${SUBSCRIBE_DIR}/default/*
        rm -rf ${SUBSCRIBE_DIR}/clashMeta/*
        if [[ -n $(ls ${SUBSCRIBE_LOCAL_DIR}/default/) ]]; then
            # remoteMode：空 = 没并其他机器；fetch = 去拉；cached = 答了不更新，只用上次拉到的
            local remoteMode= updateOtherSubscribeStatus=
            if [[ -f "${SUBSCRIBE_REMOTE_DIR}/remoteSubscribeUrl" && -n $(cat "${SUBSCRIBE_REMOTE_DIR}/remoteSubscribeUrl") ]]; then
                remoteMode=fetch
                if [[ -z "${renewSalt}" ]]; then
                    read -r -p "读取到其他订阅，是否更新？[y/n]" updateOtherSubscribeStatus
                    if ! isYesInput "${updateOtherSubscribeStatus}"; then
                        remoteMode=cached
                        echoContent yellow " ---> $(t REMOTE_SUBSCRIBE_NOT_UPDATED)"
                    fi
                fi
            fi
            local subscribePortLocal="${subscribePort}"
            # sing-box 通用配置的模板从本仓库 docs/sing-box.json 拉，一轮只拉一次（cron 下逐人拉太慢）；
            # 拉不到或不是合法 JSON 就不动已有的 sing-box 配置文件：一次瞬时失败不该让能用的配置变成 404
            local _singboxTplUrl="https://raw.githubusercontent.com/Lynthar/Proxy-agent/master/docs/sing-box.json"
            local _singboxTpl= _singboxTplExit=0
            if [[ -n $(ls "${SUBSCRIBE_LOCAL_DIR}/sing-box/" 2>/dev/null) ]] && _singboxTpl=$(mktemp); then
                echoContent skyBlue " ---> 下载 sing-box 通用配置文件"
                if [[ "${release}" == "alpine" ]]; then
                    wget -O "${_singboxTpl}" -q --timeout=15 --tries=2 "${_singboxTplUrl}" || _singboxTplExit=$?
                else
                    wget -O "${_singboxTpl}" -q --timeout=15 --tries=2 ${wgetShowProgressStatus} "${_singboxTplUrl}" || _singboxTplExit=$?
                fi
                if [[ ${_singboxTplExit} -ne 0 ]] || [[ ! -s "${_singboxTpl}" ]] || ! jq -e . "${_singboxTpl}" >/dev/null 2>&1; then
                    echoContent red " ---> sing-box 订阅模板下载或解析失败，跳过本次 sing-box 订阅 (URL: ${_singboxTplUrl})"
                    rm -f "${_singboxTpl}"
                    _singboxTpl=
                fi
            fi
            if [[ -z "${_singboxTpl}" && -n $(ls "${SUBSCRIBE_LOCAL_DIR}/sing-box/" 2>/dev/null) ]]; then
                singBoxSkipped=1
            fi
            remoteSubscribeCachePrune
            # 循环在当前 shell 里跑，任何账号发布不全都要留到最后判断是否记版本。
            while read -r email; do
                email=${email##*/}

                local emailMd5= accountFailed=
                emailMd5=$(carpoolSubscribeMd5 "${email}") || return 1

                cat "${SUBSCRIBE_LOCAL_DIR}/default/${email}" >>"${SUBSCRIBE_DIR}/default/${emailMd5}" || accountFailed=1
                # 本机的 Clash 节点先落盘，其他机器的往后追加：反过来写会把刚拉到的远端节点整份盖掉
                if [[ -f "${SUBSCRIBE_LOCAL_DIR}/clashMeta/${email}" ]]; then
                    { echo "proxies:" && cat "${SUBSCRIBE_LOCAL_DIR}/clashMeta/${email}"; } >"${SUBSCRIBE_DIR}/clashMeta/${emailMd5}" || accountFailed=1
                fi
                if [[ -n "${remoteMode}" ]]; then
                    updateRemoteSubscribe "${emailMd5}" "${email}" "${remoteMode}"
                fi
                local base64Result
                if ! base64Result=$(base64 <"${SUBSCRIBE_DIR}/default/${emailMd5}" | tr -d '\n') ||
                    ! printf '%s\n' "${base64Result}" >"${SUBSCRIBE_DIR}/default/${emailMd5}"; then
                    accountFailed=1
                fi
                echoContent yellow "--------------------------------------------------------------"
                local currentDomain=${currentHost}

                if [[ -n "${currentDefaultPort}" && "${currentDefaultPort}" != "443" ]]; then
                    currentDomain="${currentHost}:${currentDefaultPort}"
                fi
                if [[ -n "${subscribePortLocal}" ]]; then
                    if [[ "${subscribeType}" == "http" ]]; then
                        currentDomain="$(uriHost "$(getPublicIP)"):${subscribePort}"
                    else
                        # 只剩 14 / 16 时入站里没有域名，用订阅自己的 server_name，否则链接成了 https://:端口
                        currentDomain=$(subscribeAuthority "${currentHost:-${subscribeDomain}}")
                    fi
                fi
                # 三种格式的文件不管打不打印都要重建：上面已经删光了 clashMeta，只建 default 会让所有人的 Clash 订阅 404
                if [[ -z "${showStatus}" ]]; then
                    echoContent skyBlue "\n----------$(t SUBSCRIBE_UNIVERSAL_TITLE)----------\n"
                    echoContent green "email:${email}\n"
                    echoContent yellow "url:${subscribeType}://${currentDomain}/s/${emailMd5}\n"
                    echoContent yellow "$(t SUBSCRIBE_UNIVERSAL_HINT)\n"
                    shareQrCode "" "${subscribeType}://${currentDomain}/s/${emailMd5}"
                    echoContent skyBlue "\n----------默认订阅----------\n"
                    echoContent yellow "url:${subscribeType}://${currentDomain}/s/default/${emailMd5}\n"
                    shareQrCode "" "${subscribeType}://${currentDomain}/s/default/${emailMd5}"
                fi

                # clashMeta
                if [[ -f "${SUBSCRIBE_LOCAL_DIR}/clashMeta/${email}" ]]; then
                    local clashProxyUrl="${subscribeType}://${currentDomain}/s/clashMeta/${emailMd5}"
                    clashMetaConfig "${clashProxyUrl}" "${emailMd5}" || accountFailed=1
                    if [[ -z "${showStatus}" ]]; then
                        echoContent skyBlue "\n----------clashMeta订阅----------\n"
                        echoContent yellow "url:${subscribeType}://${currentDomain}/s/clashMetaProfiles/${emailMd5}\n"
                        shareQrCode "" "${subscribeType}://${currentDomain}/s/clashMetaProfiles/${emailMd5}"
                    fi
                fi
                if [[ -n "${accountFailed}" ]]; then
                    echoContent red " ---> $(t SUBSCRIBE_ACCOUNT_PUBLISH_FAILED "${email}")"
                fi
                # sing-box：模板拉到了才合成；这个人哪一步没成，这一轮就不算建完
                if [[ -f "${SUBSCRIBE_LOCAL_DIR}/sing-box/${email}" ]]; then
                    local _singboxFile="${SUBSCRIBE_DIR}/sing-box/${emailMd5}"
                    if ! cp "${SUBSCRIBE_LOCAL_DIR}/sing-box/${email}" "${SUBSCRIBE_DIR}/sing-box_profiles/${emailMd5}" ||
                        { [[ -n "${_singboxTpl}" ]] && ! { jq --slurpfile p "${SUBSCRIBE_LOCAL_DIR}/sing-box/${email}" \
                            '($p[0] | map(select(.type != "shadowtls") | .tag)) as $tags | .outbounds |= map(if has("outbounds") then .outbounds += $tags else . end) | .outbounds += $p[0]' \
                            "${_singboxTpl}" >"${_singboxFile}.tmp" && mv "${_singboxFile}.tmp" "${_singboxFile}"; }; }; then
                        accountFailed=1
                        echoContent red " ---> $(t SUBSCRIBE_SINGBOX_ACCOUNT_FAILED "${email}")"
                    elif [[ -n "${_singboxTpl}" && -z "${showStatus}" ]]; then
                        echoContent skyBlue "\n----------sing-box订阅----------\n"
                        echoContent yellow "url:${subscribeType}://${currentDomain}/s/sing-box/${emailMd5}\n"
                        shareQrCode "" "${subscribeType}://${currentDomain}/s/sing-box/${emailMd5}"
                    fi
                    rm -f "${_singboxFile}.tmp"
                fi

                if [[ -n "${accountFailed}" ]]; then
                    publishFailed=1
                elif [[ -z "${showStatus}" ]]; then
                    echoContent skyBlue "--------------------------------------------------------------"
                else
                    echoContent green " ---> email:${email}，订阅已更新，请使用客户端重新拉取"
                fi

            done < <(find ${SUBSCRIBE_LOCAL_DIR}/default/*)
            if [[ -n "${_singboxTpl}" ]]; then
                rm -f "${_singboxTpl}"
            fi
        fi
        # 停用的拼车成员不在 inbound 里、上面没给他们生成文件，补上占位（关闭后保持停用的也算）
        if [[ -f "${CARPOOL_STATE_FILE}" ]]; then
            carpoolWritePlaceholders "$(carpoolReadState)"
        fi
        subscribePruneOrphans
        # 有一份没建成就不记版本，下次进菜单或拼车结算时再建。
        if [[ -n "${singBoxSkipped}${publishFailed}" ]]; then
            return 1
        fi
        echo "${SCRIPT_VERSION}" >"${SUBSCRIBE_BUILT_VERSION_FILE}"
    else
        echoContent red " ---> 未安装伪装站点，无法使用订阅服务"
    fi
}

# remoteSubscribeCacheDir LINE → 其他机器列表里这一行（域名:端口:别名[:http]）的节点缓存目录，按整行的 md5 区分
remoteSubscribeCacheDir() {
    printf '%s/cache/%s\n' "${SUBSCRIBE_REMOTE_DIR}" "$(printf '%s' "$1" | md5sum | awk '{print $1}')"
}

# remoteSubscribeCachePrune → 节点缓存只留列表里还有的机器：移除的那台存着的是别人机器上的凭据
remoteSubscribeCachePrune() {
    local dir line keep=
    while read -r line; do
        keep+="$(remoteSubscribeCacheDir "${line}")"$'\n'
    done < <(grep -v '^$' "${SUBSCRIBE_REMOTE_DIR}/remoteSubscribeUrl" 2>/dev/null)
    for dir in "${SUBSCRIBE_REMOTE_DIR}"/cache/*; do
        [[ -d "${dir}" ]] || continue
        grep -qxF "${dir}" <<<"${keep}" || rm -rf "${dir}"
    done
}

# remoteSubscribeTake FORMAT BASEURL MD5 NAME ALIAS CACHE → 打印其他机器上这个人该并进来的节点（FORMAT 是 clashMeta / default / sing-box，已按别名改名）。
# 返回 0：拉到了，存进 CACHE；1：对方答了但没有可用的（404 即那台没有这个人，或 2xx 但空、不是订阅），删掉 CACHE、不打印；
# 2：没拉到（没连上，或 2xx、404 以外的状态码，如 5xx、CDN / WAF / 限速给的 403、429），打印 CACHE 里上次拉到的；3：同 2，但没有 CACHE
remoteSubscribeTake() {
    local format=$1 baseUrl=$2 emailMD5=$3 email=$4 alias=$5 cache=$6 path=$1 body code nodes=
    [[ "${format}" != "sing-box" ]] || path=sing-box_profiles
    body=$(mktemp) || return 3
    code=$(curl -s --connect-timeout 5 -m 20 -o "${body}" -w '%{http_code}' "${baseUrl}/s/${path}/${emailMD5}") || code=
    if [[ "${code}" != 2?? && "${code}" != 404 ]]; then
        rm -f "${body}"
        [[ -f "${cache}" ]] || return 3
        cat "${cache}"
        return 2
    fi
    if [[ "${code}" == 2?? && -s "${body}" ]] && ! grep -q nginx "${body}"; then
        case "${format}" in
            # 只改节点的 name：账号名是 UUID 时，16 的 plugin-opts.password 也以它开头，改了就连不上
            clashMeta) nodes=$(sed -e '/proxies:/d' -e "s/^\(  - name: \"\)${email}/\1${email}_${alias}/" "${body}") ;;
            # vmess:// 是 base64 的 JSON，名字在 ps 里、没有 #：解开改 ps 再编码回去，其余字段不动；解不开的行原样
            default)
                nodes=$(base64 -d <"${body}" | sed "s/#${email}/#${email}_${alias}/g" | jq -Rr --arg e "${email}" --arg a "${alias}" '
                    . as $line
                    | (if startswith("vmess://") then try (.[8:] | . + "==="[0:((4 - length % 4) % 4)] | @base64d | fromjson) catch null else null end) as $node
                    | if ($node | type) == "object" and ($node.ps | type) == "string" and ($node.ps | startswith($e))
                        then "vmess://" + ($node | .ps = $e + "_" + $a + .ps[($e | length):] | tojson | @base64)
                        else $line end') || nodes=
                ;;
            sing-box)
                # 每个标签都带上别名、detour 跟着改：只改账号名开头的话，16 的 st-<标签> 与停用成员的占位标签原样并进来，
                # 和本机或另一台的重名，sing-box 整份配置拒收（改了名的 16 节点还会经本机那条 st- 出站去连）
                nodes=$(jq -c --arg e "${email}" --arg a "${alias}" '
                    def renamed: if startswith($e) then $e + "_" + $a + .[($e | length):]
                        elif startswith("st-" + $e) then "st-" + $e + "_" + $a + .[(($e | length) + 3):]
                        else . + "_" + $a end;
                    if type != "array" then error("not a node list") else . end
                    | ([.[] | objects | .tag | strings] | map({key: ., value: renamed}) | from_entries) as $names
                    | map(if type != "object" then . else
                        (if (.tag | type) == "string" then .tag = $names[.tag] else . end)
                        | .detour as $d | if ($d | type) == "string" and ($names | has($d)) then .detour = $names[$d] else . end end)' \
                    "${body}" 2>/dev/null) || nodes=
                ;;
        esac
    fi
    rm -f "${body}"
    if [[ -z "${nodes}" ]]; then
        rm -f "${cache}"
        return 1
    fi
    (umask 077 && mkdir -p "${cache%/*}" && printf '%s\n' "${nodes}" >"${cache}")
    printf '%s\n' "${nodes}"
}

# updateRemoteSubscribe MD5 NAME [MODE] → 把列表里每台其他机器上这个人的节点并进本机订阅：clashMeta、default 追加到发布的文件，
# sing-box 并进本地那份（随后由 subscribe 合成）。这次没连上的机器沿用上次拉到的，订阅里不掉它的节点；
# MODE 是 cached 时不去拉，每台都只用上次拉到的
updateRemoteSubscribe() {
    local emailMD5=$1 email=$2 mode=$3 line serverAlias remoteUrl subscribeType cacheDir format nodes rc
    local singBoxLocal="${SUBSCRIBE_LOCAL_DIR}/sing-box/${email}"
    while read -r line; do
        serverAlias=$(echo "${line}" | awk -F "[:]" '{print $3}')
        remoteUrl=$(echo "${line}" | awk -F "[:]" '{print $1":"$2}')
        subscribeType=$(echo "${line}" | awk -F "[:]" '{print $4}')
        cacheDir=$(remoteSubscribeCacheDir "${line}")
        for format in clashMeta default sing-box; do
            if [[ "${mode}" == cached ]]; then
                nodes=$(cat "${cacheDir}/${format}/${email}" 2>/dev/null) || nodes=
            else
                rc=0
                nodes=$(remoteSubscribeTake "${format}" "${subscribeType:-https}://${remoteUrl}" "${emailMD5}" "${email}" "${serverAlias}" \
                    "${cacheDir}/${format}/${email}") || rc=$?
                case ${rc} in
                    0) echoContent green " ---> $(t REMOTE_SUBSCRIBE_MERGED "${remoteUrl}" "${email}" "${format}")" ;;
                    1) echoContent yellow " ---> $(t REMOTE_SUBSCRIBE_MISSING "${remoteUrl}" "${email}" "${format}")" ;;
                    2) echoContent yellow " ---> $(t REMOTE_SUBSCRIBE_CACHED "${remoteUrl}" "${email}" "${format}")" ;;
                    *) echoContent yellow " ---> $(t REMOTE_SUBSCRIBE_UNREACHABLE "${remoteUrl}" "${email}" "${format}")" ;;
                esac
            fi
            [[ -n "${nodes}" ]] || continue
            case "${format}" in
                clashMeta) printf '%s\n' "${nodes}" >>"${SUBSCRIBE_DIR}/clashMeta/${emailMD5}" ;;
                default) printf '%s\n' "${nodes}" >>"${SUBSCRIBE_DIR}/default/${emailMD5}" ;;
                sing-box)
                    if [[ -f "${singBoxLocal}" ]]; then
                        nodes=$(jq --argjson remote "${nodes}" '. + $remote' "${singBoxLocal}") || continue
                    fi
                    # 这份随后原样 cp 进 nginx 发布的目录：jsonWriteFile 落成 600，新建的发布文件 nginx 就读不了
                    jsonWriteFile "${singBoxLocal}" "${nodes}" false && chmod 644 "${singBoxLocal}"
                    ;;
            esac
        done
    done < <(grep -v '^$' <"${SUBSCRIBE_REMOTE_DIR}/remoteSubscribeUrl")
}

# 初始化realityKey
initRealityKey() {
    echoContent skyBlue "\n生成Reality key\n"
    if [[ -n "${currentRealityPublicKey}" && -z "${lastInstallationConfig}" ]]; then
        read -r -p "读取到上次安装记录，是否使用上次安装时的PublicKey/PrivateKey ？[y/n]:" historyKeyStatus
        if isYesInput "${historyKeyStatus}"; then
            realityPrivateKey=${currentRealityPrivateKey}
            realityPublicKey=${currentRealityPublicKey}
        fi
    elif [[ -n "${currentRealityPublicKey}" && -n "${lastInstallationConfig}" ]]; then
        realityPrivateKey=${currentRealityPrivateKey}
        realityPublicKey=${currentRealityPublicKey}
    fi
    if [[ -z "${realityPrivateKey}" ]]; then
        if [[ "${selectCoreType}" == "2" || "${coreKind}" == "2" ]]; then
            # 二进制预检：缺失会导致 reality-keypair 输出为空 → 后续 JSON 拼接出无效配置
            if [[ ! -f "${SINGBOX_BIN}" ]]; then
                echoContent red "\n ---> sing-box 二进制不存在，无法生成 Reality 密钥"
                echoContent yellow "     预期路径: ${SINGBOX_BIN}"
                exit 1
            fi
            realityX25519Key=$(${SINGBOX_BIN} generate reality-keypair)
            realityPrivateKey=$(echo "${realityX25519Key}" | head -1 | awk '{print $2}')
            realityPublicKey=$(echo "${realityX25519Key}" | tail -n 1 | awk '{print $2}')
        else
            # 二进制预检：缺失会让下方 x25519 输出为空，私钥为空又会触发本函数自递归 → 死循环
            if [[ ! -f "${XRAY_BIN}" ]]; then
                echoContent red "\n ---> Xray-core 二进制不存在，无法生成 Reality 密钥"
                echoContent yellow "     预期路径: ${XRAY_BIN}"
                exit 1
            fi
            read -r -p "请输入Private Key[回车自动生成]:" historyPrivateKey
            if [[ -n "${historyPrivateKey}" ]]; then
                realityX25519Key=$(${XRAY_BIN} x25519 -i "${historyPrivateKey}")
            else
                realityX25519Key=$(${XRAY_BIN} x25519)
            fi
            # 兼容新旧版本 Xray x25519 输出格式
            # 旧版: "Private key: xxx" / "Public key: xxx"
            # 新版: "PrivateKey: xxx" / "Password: xxx"
            realityPrivateKey=$(echo "${realityX25519Key}" | grep -E "Private|PrivateKey" | awk '{print $NF}')
            realityPublicKey=$(echo "${realityX25519Key}" | grep -E "Public|Password" | awk '{print $NF}')
            if [[ -z "${realityPrivateKey}" ]]; then
                echoContent red "输入的Private Key不合法"
                initRealityKey
            else
                echoContent green "\n privateKey:${realityPrivateKey}"
                echoContent green "\n publicKey:${realityPublicKey}"
            fi
        fi
    fi
    # sing-box 入站只存私钥，订阅读的公钥在这个文件里：沿用旧密钥（含从 Xray 切过来）也得写，不然发出去的 public_key 是空的
    if [[ "${selectCoreType}" == "2" || "${coreKind}" == "2" ]]; then
        echo "publicKey:${realityPublicKey}" >"${SINGBOX_FRAGMENT_DIR}/reality_key"
    fi
}

# 生成随机 Reality shortIds
# 密钥沿用上次的就连 shortId 一起沿用：重新随机后客户端手里的旧链接 sid 对不上，握手全被 reset
initRealityShortIds() {
    if [[ -z "${realityShortId1}" && -n "${currentRealityShortId}" && "${currentRealityShortId}" != "null" \
        && -n "${realityPublicKey}" && "${realityPublicKey}" == "${currentRealityPublicKey}" ]]; then
        realityShortId1=${currentRealityShortId}
        realityShortId2=${currentRealityShortId2:-$(openssl rand -hex 8)}
    fi
    if [[ -z "${realityShortId1}" ]]; then
        realityShortId1=$(openssl rand -hex 8)
        realityShortId2=$(openssl rand -hex 8)
    fi
}

# 初始化 mldsa65Seed
initRealityMldsa65() {
    echoContent skyBlue "\n生成Reality mldsa65\n"
    # 二进制预检：缺失会让 tls ping 报 No such file，下面的 -gt 比较还会因 length 为空报数值错误
    if [[ ! -f "${XRAY_BIN}" ]]; then
        echoContent red "\n ---> Xray-core 二进制不存在，无法检测目标域名能力，跳过 ML-DSA-65"
        echoContent yellow "     预期路径: ${XRAY_BIN}"
        exit 1
    fi
    if ${XRAY_BIN} tls ping "${realityServerName}:${realityDomainPort}" 2>/dev/null | grep "X25519MLKEM768" >/dev/null; then
        length=$(${XRAY_BIN} tls ping "${realityServerName}:${realityDomainPort}" | grep "Certificate chain's total length:" | awk '{print $5}' | head -1)

        if [ "$length" -gt 3500 ]; then
            if [[ -n "${currentRealityMldsa65Seed}" && -z "${lastInstallationConfig}" ]]; then
                read -r -p "读取到上次安装记录，是否使用上次安装时的Seed/Verify ？[y/n]:" historyMldsa65Status
                if isYesInput "${historyMldsa65Status}"; then
                    realityMldsa65Seed=${currentRealityMldsa65Seed}
                    realityMldsa65Verify=${currentRealityMldsa65Verify}
                fi
            elif [[ -n "${currentRealityMldsa65Seed}" && -n "${lastInstallationConfig}" ]]; then
                realityMldsa65Seed=${currentRealityMldsa65Seed}
                realityMldsa65Verify=${currentRealityMldsa65Verify}
            fi
            if [[ -z "${realityMldsa65Seed}" ]]; then
                realityMldsa65=$(${XRAY_BIN} mldsa65)
                realityMldsa65Seed=$(echo "${realityMldsa65}" | head -1 | awk '{print $2}')
                realityMldsa65Verify=$(echo "${realityMldsa65}" | tail -n 1 | awk '{print $2}')
            fi
        else
            echoContent green " 目标域名支持X25519MLKEM768，但是证书的长度不足，忽略ML-DSA-65。"
        fi
    else
        echoContent green " 目标域名不支持X25519MLKEM768，忽略ML-DSA-65。"
    fi
}
# destProbe HOST [PORT] → 打印「握手毫秒 Cloudflare」：两次请求里 TCP 连接加 TLS 握手快的那次（不含 DNS），挂在 Cloudflare 代理后面是 1
# （拿它当目标，VPS 就成了别人的免费中转）。两次都没握上手返回 1、不打印
destProbe() {
    local out sample ms= cf=0
    for sample in 1 2; do
        out=$(curl -sk --connect-timeout 3 --max-time 5 -w '\n%{time_namelookup} %{time_appconnect}' "https://$1:${2:-443}/cdn-cgi/trace" 2>/dev/null)
        [[ "${out}" == *visit_scheme=https* ]] && cf=1
        ms=$(LC_ALL=C awk -v best="${ms}" '{ dns = $1; tls = $2 } END {
            if (tls > 0) { v = int((tls - dns) * 1000 + 0.5); if (best == "" || v < best + 0) best = v }
            print best }' <<<"${out}")
    done
    [[ -n "${ms}" ]] || return 1
    printf '%s %s\n' "${ms}" "${cf}"
}

# noteDestLatency HOST PORT MS → 报目标的握手耗时，超过 DEST_SLOW_MS 黄字提醒，MS 空就是本机连不上它。只提醒、不拦
noteDestLatency() {
    if [[ -z "$3" ]]; then
        echoContent yellow " ---> $(t DEST_UNREACHABLE "$1:$2")"
    elif (($3 > DEST_SLOW_MS)); then
        echoContent yellow " ---> $(t DEST_SLOW "$1:$2" "$3")"
    else
        echoContent green " ---> $(t DEST_LATENCY "$1:$2" "$3")"
    fi
}

# checkRealityDest DOMAIN [PORT] → 自己输的或沿用的目标挂在 Cloudflare 代理后面要二次确认，答否返回 1（由调用方重问）。
# 给了 PORT 再报握手耗时；本机域名当目标时不给，那时真正拨的是回环
checkRealityDest() {
    local probe
    probe=$(destProbe "$1" "${2:-443}")
    if [[ "${probe}" == *" 1" ]]; then
        echoContent red "\n ---> $(t REALITY_CF_WARNING)\n"
        read -r -p "$(t PROMPT_CONTINUE):" setRealityDestStatus
        if ! isYesInput "${setRealityDestStatus}"; then
            return 1
        fi
        echoContent yellow "\n ---> $(t REALITY_IGNORE_RISK)"
    fi
    [[ -z "${2:-}" ]] || noteDestLatency "$1" "$2" "${probe%% *}"
}

# realityDestList → Reality 与 ShadowTLS 握手目标的默认候选，逗号分隔。不含 Apple/MS 系：TLS 握手行为变化、Reality 伪装失败率高；
# 不含挂在 Cloudflare 代理后面的站（见 checkRealityDest）；不含 AWS CloudFront 与 Akamai 托管的站（按服务器上解析到的 IP 归属判）：
# 已有工具能比对它们的 TLS 栈，认出拿它们当目标的 Reality；不含 GFW 规则表上单独列出的域名：SNI 被封时节点连不上，也没有提示
realityDestList() {
    local realityDestDomainList="download-installer.cdn.mozilla.net,dl.google.com,www.google-analytics.com,www.python.org,vuejs-jp.org,vuejs.org,zh-hk.vuejs.org,react.dev,cname.vercel-dns.com,vercel-dns.com,www.fom-international.com,go.dev,pkg.go.dev,nextjs.org,svelte.dev,nuxt.com,vite.dev,pypi.org,rubygems.org,www.kernel.org,www.mozilla.org,www.firefox.com,www.php.net"
    printf '%s\n' "${realityDestDomainList}"
}

# pickRandomDest → 并行测各候选，在握手最快的 DEST_PICK_TOP 个里、比最快的慢不过 DEST_PICK_SPREAD_MS 的随机挑，挂在 Cloudflare 后面的不算；
# 挑中的耗时打在 stderr。一个都没测到（断网）就随机取一个；测到的全挂在 Cloudflare 后面也随机取一个并返回 1。
# 不问用户：问了而用户回车，安装会在服务已停时退出
pickRandomDest() {
    local candidate probe results all=() pool=() pick
    results=$(while read -r candidate; do
        { probe=$(destProbe "${candidate}") && printf '%s %s\n' "${probe}" "${candidate}"; } &
    done < <(realityDestList | tr ',' '\n'); wait)
    mapfile -t pool < <(awk '$2 == 0' <<<"${results}" | sort -n | awk -v top="${DEST_PICK_TOP}" -v spread="${DEST_PICK_SPREAD_MS}" \
        'NR == 1 { best = $1 } NR <= top && $1 <= best + spread { print $1 " " $3 }')
    if ((${#pool[@]} > 0)); then
        pick=${pool[RANDOM % ${#pool[@]}]}
        echoContent green " ---> $(t DEST_PICKED "${pick#* }" "${pick%% *}")" >&2
        printf '%s\n' "${pick#* }"
        return 0
    fi
    mapfile -t all < <(realityDestList | tr ',' '\n')
    pick=${all[RANDOM % ${#all[@]}]}
    printf '%s\n' "${pick}"
    if [[ -z "${results}" ]]; then
        echoContent yellow " ---> $(t DEST_PROBE_FAILED "${pick}")" >&2
        return 0
    fi
    return 1
}

initRealityClientServersName() {
    local realityDestRandom=
    if [[ -n "${realityServerName}" && -z "${lastInstallationConfig}" ]]; then
        # 上次是本机域名（目标在回环上）不问沿用，下面按当前域名重问：换了域名再沿用，目标就指向没有证书的旧域名
        if [[ -n "${realityDestHost}" ]]; then
            realityServerName=
            realityDomainPort=
        else
            if ! tr ',' '\n' <<<"$(realityDestList)" | grep -xF "${realityServerName}" >/dev/null; then
                echoContent yellow " ---> $(t REALITY_DEST_NOT_IN_LIST "${realityServerName}")"
            fi
            read -r -p "读取到上次安装设置的Reality域名，是否使用？[y/n]:" realityServerNameStatus
            if ! isYesInput "${realityServerNameStatus}"; then
                realityServerName=
                realityDomainPort=
            fi
        fi
    fi

    if [[ -z "${realityServerName}" ]]; then
        realityDestHost=
        if [[ -n "${domain}" ]]; then
            echo
            read -r -p "是否使用 ${domain} 此域名作为Reality目标域名 ？[y/n]:" realityServerNameCurrentDomainStatus
            if isYesInput "${realityServerNameCurrentDomainStatus}"; then
                if renderRealityLocalDest "${domain}"; then
                    realityServerName="${domain}"
                    realityDestHost=127.0.0.1
                    realityDomainPort=${REALITY_LOCAL_DEST_PORT}
                else
                    echoContent yellow " ---> $(t REALITY_LOCAL_DEST_NO_CERT "${domain}")"
                fi
            fi
        fi
        if [[ -z "${realityServerName}" ]]; then
            realityDomainPort=443
            echoContent skyBlue "\n================ 配置客户端可用的serverNames ===============\n"
            echoContent yellow "#注意事项"
            echoContent green "请确保所选 Reality 目标域名支持 TLS，且为可直连的常见站点。\n"
            echoContent yellow "录入示例:www.python.org:443\n"
            read -r -p "请输入目标域名，[回车]随机域名，默认端口443:" realityServerName
            if [[ -z "${realityServerName}" ]]; then
                realityServerName=$(pickRandomDest) && realityDestRandom=1
            else
                # 验证用户输入的域名（可能包含端口，先提取域名部分验证）
                local realityDomainCheck="${realityServerName%%:*}"
                if ! isValidDomain "${realityDomainCheck}"; then
                    echoContent red " ---> 域名格式无效或包含不安全字符"
                    # 重问不退出：安装走到这里时服务已停，退出会把整机留在断线状态
                    realityServerName=
                    initRealityClientServersName
                    return
                fi
            fi
            if echo "${realityServerName}" | grep -q ":"; then
                realityDomainPort=$(echo "${realityServerName}" | awk -F "[:]" '{print $2}')
                realityServerName=$(echo "${realityServerName}" | awk -F "[:]" '{print $1}')
            fi
        fi
    fi

    # 本机域名当目标时不报耗时：真正拨的是回环
    local destPort=${realityDomainPort}
    [[ -n "${realityDestHost}" ]] && destPort=
    if [[ -z "${realityDestRandom}" ]] && ! checkRealityDest "${realityServerName}" "${destPort}"; then
        realityServerName=
        initRealityClientServersName
        return
    fi
    echoContent yellow "\n ---> 客户端可用域名: ${realityServerName}:${realityDomainPort}\n"
}
# initXrayRealityPort KEEP SKIP [EXTRA...] → 选 7 的对外端口写进 realityPort，参数同 portsTakenFor
# 选出的端口若还被旧的 Xray 占着，handleXray start 重启时随新配置接管，这里不用先停
initXrayRealityPort() {
    realityPort=$(pickInboundPort 7 "${xrayVLESSRealityPort}" "${XRAY_CONF_DIR}" "$@")
    allowPort "${realityPort}"
    echoContent yellow "\n ---> $(getProtocolDisplayName 7) 端口: ${realityPort}"
}
# initXrayXHTTPort KEEP SKIP [EXTRA...] → 选 12 的对外端口写进 xHTTPort，同上
initXrayXHTTPort() {
    xHTTPort=$(pickInboundPort 12 "${xrayVLESSRealityXHTTPort}" "${XRAY_CONF_DIR}" "$@")
    allowPort "${xHTTPort}"
    echoContent yellow "\n ---> $(getProtocolDisplayName 12) 端口: ${xHTTPort}"
}

# initXrayHysteriaPort KEEP SKIP → 17 的 UDP 端口写进 hysteria17Port 并放行，回车默认沿用 17 或旁挂 6 的端口。
# Xray 机上旁挂 sing-box 留着的 UDP 入站（9）也算占用，两个内核绑不了同一个端口；6 不算，装 17 就是换掉它
initXrayHysteriaPort() {
    local sidecar=()
    [[ "${coreKind}" == "1" ]] && mapfile -t sidecar < <(configuredPorts "${SINGBOX_FRAGMENT_DIR}" udp "" ",6,")
    hysteria17Port=$(pickInboundPort 17 "${hysteria2InboundPort}" "${XRAY_CONF_DIR}" "$1" "$2" "${sidecar[@]}")
    allowPort "${hysteria17Port}" udp
    echoContent yellow "\n ---> $(getProtocolDisplayName 17) 端口: ${hysteria17Port}"
}

# reality管理
manageReality() {
    readInstallProtocolType
    readConfigHostPathUUID
    readCustomPort
    readSingBoxConfig

    if ! echo "${currentInstallProtocolType}" | grep -q -E ",7,|,8," || [[ -z "${coreKind}" ]]; then
        echoContent red "\n ---> 请先安装Reality协议，并确认已配置可用的 serverName/公钥。"
        exit 1
    fi
    sidecarReloadGuard || exit 1
    # 本机有域名（TLS 入站的证书，或上次自偷的目标）就和安装流程一样问要不要拿它当目标；不问的话，自偷的机器走一次菜单 5 就回不去了
    domain=${currentHost}
    if [[ -z "${domain}" && -n "${realityDestHost}" ]]; then
        domain=${realityServerName}
    fi
    local file merged= nginxTouched= nginxBefore realityPort= xHTTPort=
    local -a result=() files=("${nginxConfigPath}reality_dest.conf")
    if subscribeIsMerged; then
        merged=1
        files+=("${nginxConfigPath}subscribe.conf" "${nginxConfigPath}subscribe_locations.inc" "${nginxConfigPath}alone.conf")
    fi
    if [[ "${coreKind}" == 1 ]]; then
        files+=("${XRAY_CONF_DIR}"/{07_VLESS_vision_reality_inbounds,12_VLESS_XHTTP_inbounds,02_VLESS_TCP_inbounds,00_log,12_policy,11_dns,z_direct_outbound}.json)
    else
        files+=("${SINGBOX_FRAGMENT_DIR}"/{07_VLESS_vision_reality_inbounds.json,08_VLESS_vision_gRPC_inbounds.json,reality_key})
    fi
    nginxBefore=$(nginxPids)
    # 先读待撤的端口，再放回文件。恢复后的配置仍在用的端口由 releaseDroppedPorts 留着。
    undoRealityChange() {
        [[ -d "${_JSON_TX_DIR:-}" ]] || return 0
        local attempted pending
        attempted=$(proxyPortsInUse)
        for pending in "${realityPort}" "${xHTTPort}" "${result[@]: -1}"; do
            [[ "${pending}" =~ ^[0-9]+$ ]] && attempted+=$'\n'"${pending}/tcp"
        done
        jsonTxRollback || return 1
        if [[ -n "${nginxTouched}" ]]; then
            if [[ -n "${nginxBefore}" ]]; then
                nginx -t && nginx -s reload
            elif [[ -n $(nginxPids) ]]; then
                (handleNginx stop)
            fi
        fi
        releaseDroppedPorts "${attempted}"
    }
    exitGuardPush undoRealityChange
    if ! jsonTxBegin; then
        exitGuardPop undoRealityChange
        echoContent red " ---> $(t REALITY_SNAPSHOT_FAILED)"
        exit 1
    fi
    exitGuardPop jsonTxRollback
    for file in "${files[@]}"; do
        jsonTxTrack "${file}" || { echoContent red " ---> $(t REALITY_SNAPSHOT_FAILED)"; exit 1; }
    done

    if [[ "${coreKind}" == "1" ]]; then
        # 12 也有一份 Reality 目标，只重配 7 的话两者共用的目标被封时 12 只能重装。
        # 要拼成 ,7,,12,：handleNginx 用 grep -w 认 ,7,，写成 ,7,12, 就认不出只有 Reality、会去拉起 nginx
        selectCustomInstallType=",7,"
        if echo "${currentInstallProtocolType}" | grep -q ",12,"; then
            selectCustomInstallType="${selectCustomInstallType},12,"
            # 12 的 path 按 customPath 写、链接按 currentPath 拼，这里不问 path：不带上就写成 /xHTTP，手里的链接全断
            customPath=${currentPath}
        fi
        initXrayConfig custom 1 true || exit 1
    elif [[ "${coreKind}" == "2" ]]; then
        if echo "${currentInstallProtocolType}" | grep -q ",7,"; then
            selectCustomInstallType=",7,"
        fi
        if echo "${currentInstallProtocolType}" | grep -q ",8,"; then
            selectCustomInstallType="${selectCustomInstallType},8,"
        fi
        initSingBoxConfig custom 1 true || exit 1
    fi
    if [[ -n "${merged}" ]]; then
        nginxTouched=1
        subscribeSettleMerged || exit 1
    fi
    if nginxConfigRequired; then
        nginx -t && {
            if [[ -n $(nginxPids) ]]; then
                carpoolReloadNginx && [[ -n $(nginxPids) ]]
            else
                (handleNginx start force)
            fi
        } || {
            echoContent red " ---> $(t REALITY_LOCAL_DEST_RELOAD_FAILED)"
            exit 1
        }
        nginxTouched=1
    fi
    exitGuardPop undoRealityChange
    jsonTxCommit || exit 1
    reloadCore
    # 换了端口的话旧端口这时已经没人听，收回它的放行
    settlePortRules
    # 没配过订阅的（菜单 19 装的 Reality）不拖进订阅初始化：那里答 n 就退出，开好的端口和下载的站点文件都留着
    readNginxSubscribe
    if [[ -n "${subscribePort}" ]]; then
        subscribe false
    else
        totalProgress=1
        showAccounts 1
    fi
}

# hysteria管理：Xray 机上装、重装都给 17（Xray 原生），旁挂的 6 照旧能卸、能管跳跃，重装就换成 17；sing-box 机照旧是 6
manageHysteria() {
    echoContent skyBlue "\n进度  1/1 : Hysteria2 管理"
    echoContent red "\n=============================================================="
    local installed=
    if [[ "${coreKind}" == "1" && -f "${XRAY_CONF_DIR}/17_hysteria_inbounds.json" ]]; then
        echoContent yellow "$(t HY2_XRAY_NATIVE)\n"
        echoContent yellow "1.重新安装"
        installed=17
    elif [[ -n "${singBoxConfigPath}" ]] && [[ -f "${SINGBOX_FRAGMENT_DIR}/06_hysteria2_inbounds.json" ]]; then
        echoContent yellow "依赖sing-box内核\n"
        if [[ "${coreKind}" == "1" ]]; then
            echoContent yellow "1.$(t HY2_REINSTALL_AS_XRAY)"
        else
            echoContent yellow "1.重新安装"
        fi
        installed=6
    elif [[ "${coreKind}" == "1" ]]; then
        echoContent yellow "$(t HY2_XRAY_NATIVE)\n"
        echoContent yellow "1.安装"
    else
        echoContent yellow "依赖sing-box内核\n"
        echoContent yellow "1.安装"
    fi
    if [[ -n "${installed}" ]]; then
        echoContent yellow "2.卸载"
        echoContent yellow "3.端口跳跃管理"
    fi

    echoContent red "=============================================================="
    read -r -p "请选择:" installHysteria2Status
    if [[ "${installHysteria2Status}" == "1" && "${coreKind}" == "1" ]]; then
        xrayHysteriaInstall
    elif [[ "${installHysteria2Status}" == "1" ]]; then
        singBoxHysteria2Install
    elif [[ "${installHysteria2Status}" == "2" && "${installed}" == "17" ]]; then
        unInstallXrayHysteria
    elif [[ "${installHysteria2Status}" == "2" && "${installed}" == "6" ]]; then
        unInstallSingBox hysteria2
    elif [[ "${installHysteria2Status}" == "3" && -n "${installed}" ]]; then
        portHoppingMenu hysteria2
    fi
}

# hysteriaSidecarAccountDiff → 旁挂的 6 换成 17 时名单会变的地方，一类一行（lost / gained / changed 加空格分隔的账号名），一致就什么都不打印。
# 17 的账号取自 0 / 7；旧版允许 6 另用一份账号，不说一声就换，只在 6 上的人会连不上、别人多出 Hysteria2
hysteriaSidecarAccountDiff() {
    local file="${SINGBOX_FRAGMENT_DIR}/06_hysteria2_inbounds.json"
    [[ -f "${file}" ]] || return 0
    jq -rn --slurpfile old "${file}" --argjson cur "${currentClients:-[]}" '
        def key: sub("-[^-]*$"; "");
        ([$old[0].inbounds[0].users[]? | {((.name // "") | key): .password}] | add // {}) as $a
        | ([$cur[]? | {((.email // "") | key): .id}] | add // {}) as $b
        | (["lost"] + [$a | keys_unsorted[] | select($b[.] == null)]),
          (["gained"] + [$b | keys_unsorted[] | select($a[.] == null)]),
          (["changed"] + [$a | keys_unsorted[] | select($b[.] != null and $b[.] != $a[.])])
        | select(length > 1) | join(" ")'
}

# hysteriaSidecarConfirm → 旁挂的 6 换成 17 之前：名单有出入（hysteriaSidecarAccountDiff）就一类一行列出来、问一次。
# 没有出入或答了 y 返回 0，否则返回 1；每个会换掉 6 的入口都先过它，不说一声就换，只在 6 上的人直接连不上
hysteriaSidecarConfirm() {
    local accountDiff kind names answer
    accountDiff=$(hysteriaSidecarAccountDiff)
    [[ -n "${accountDiff}" ]] || return 0
    echoContent yellow "\n$(t HY2_MIGRATE_ACCOUNTS_DIFFER)"
    while read -r kind names; do
        case "${kind}" in
        lost) echoContent yellow "  - $(t HY2_MIGRATE_LOST "${names}")" ;;
        gained) echoContent yellow "  - $(t HY2_MIGRATE_GAINED "${names}")" ;;
        changed) echoContent yellow "  - $(t HY2_MIGRATE_CHANGED "${names}")" ;;
        esac
    done <<<"${accountDiff}"
    read -r -p "$(t HY2_MIGRATE_CONFIRM)" answer
    isYesInput "${answer}"
}

# xrayHysteriaInstall → Xray 机上装或重装 17：证书与订阅地址取自 0，账号从 0 / 7 映射，旁挂的 6 随之换掉。拼车开着也能装，成员由对账放进去
xrayHysteriaInstall() {
    if [[ "${currentInstallProtocolType}" != *",0,"* ]]; then
        echoContent red "\n ---> 由于需要依赖证书，如安装Hysteria2，请先安装带有TLS标识协议"
        exit 1
    fi
    if ! xrayHysteriaSupported; then
        echoContent red " ---> $(t HY2_XRAY_TOO_OLD "$(xrayInstalledVersion)" "${HYSTERIA_XRAY_MIN_VERSION}")"
        exit 1
    fi
    if ! hysteriaSidecarConfirm; then
        echoContent yellow " ---> $(t HY2_MIGRATE_CANCELLED)"
        exit 0
    fi
    totalProgress=2
    domain=${currentHost}
    selectCustomInstallType=",17,"
    local hy17File="${XRAY_CONF_DIR}/17_hysteria_inbounds.json" hy17Old= hy17OldPort=${hysteria2InboundPort}
    [[ -f "${hy17File}" ]] && hy17Old=$(cat "${hy17File}")
    initXrayConfig custom 1 true
    # 下一步要删旁挂的 6：先让内核认一遍新配置，不认就把 17 退回去，在跑的 Xray 与 6 都没动过
    if ! xrayConfigTest; then
        if [[ -n "${hy17Old}" ]]; then
            jsonWriteFile "${hy17File}" "${hy17Old}" false
        else
            rm -f "${hy17File}"
        fi
        # 新端口这次已放行：退回后配置里没人用、也没人在听才收。17 回车沿用的是 6 的端口，6 还在用就留着
        [[ -z "${hysteria17Port}" ]] || releaseDroppedPorts "${hysteria17Port}/udp"
        echoContent red " ---> $(t HY2_VALIDATE_FAILED)"
        exit 1
    fi
    hysteria2HoppingFollow "${hy17OldPort}" "${hysteria17Port}"
    cleanUp singBoxProtocolsDel 1
    reloadCore || return 1
    if [[ -n "${hysteriaSidecarSwapped:-}" ]] && ! singBoxFragmentsHaveInbounds; then
        singBoxKeepOrRemove
    fi
    # 订阅装过就按原 salt 重建：不然新装的协议进不了用户手里的订阅
    refreshSubscribeAfterInstall
    showAccounts 2
}

# unInstallXrayHysteria → 卸掉 17，连同它的跳跃规则；0 还在，本机不会因此没有协议
unInstallXrayHysteria() {
    local file="${XRAY_CONF_DIR}/17_hysteria_inbounds.json"
    removeProtocolInbounds hysteria2 "${file}" "${XRAY_CONF_DIR}"/02_dokodemodoor_inbounds_hysteria_*.json || exit 1
    echoContent green " ---> $(t HY2_REMOVED)"
    reloadCore
    refreshSubscribeAfterInstall
}

# tuic管理
manageTuic() {
    echoContent skyBlue "\n进度  1/1 : Tuic管理"
    echoContent red "\n=============================================================="
    local tuicStatus=
    if [[ -n "${singBoxConfigPath}" ]] && [[ -f "${SINGBOX_FRAGMENT_DIR}/09_tuic_inbounds.json" ]]; then
        echoContent yellow "依赖sing-box内核\n"
        echoContent yellow "1.重新安装"
        echoContent yellow "2.卸载"
        tuicStatus=true
    else
        echoContent yellow "依赖sing-box内核\n"
        echoContent yellow "1.安装"
    fi

    echoContent red "=============================================================="
    read -r -p "请选择:" installTuicStatus
    if [[ "${installTuicStatus}" == "1" ]]; then
        singBoxTuicInstall
    elif [[ "${installTuicStatus}" == "2" && "${tuicStatus}" == "true" ]]; then
        unInstallSingBox tuic
    fi
}
# xhttpTlsKeptSettings → 15 的入站开着加密时打出它的 {decryption, flow}；没开或没装输出空
xhttpTlsKeptSettings() {
    jq -c '.inbounds[0].settings | select((.decryption // "none") != "none") | {decryption, flow}' \
        "${XRAY_CONF_DIR}/15_VLESS_XHTTP_TLS_inbounds.json" 2>/dev/null
}

# xhttpTlsSettingsLines → 重写 15 的入站时 settings 里 clients 之后的字段：开着加密是原来的 decryption 与 flow，
# 没开或没装是 none。重写的人把它和入站一次写下去，不许先写 none 再补
xhttpTlsSettingsLines() {
    local kept
    kept=$(xhttpTlsKeptSettings)
    [[ -n "${kept}" ]] || kept='{"decryption": "none"}'
    jq -r 'to_entries | map(select(.value != null) | "\(.key | tojson): \(.value | tojson)") | join(", ")' <<<"${kept}"
}

# xhttpTlsWriteSettings SETTINGS → 把 {decryption, flow} 并进 15 入站的 settings，flow 为 null 就删掉
xhttpTlsWriteSettings() {
    local file="${XRAY_CONF_DIR}/15_VLESS_XHTTP_TLS_inbounds.json" content
    content=$(jq --argjson s "$1" '.inbounds[0].settings |= (. + $s | if .flow == null then del(.flow) else . end)' "${file}" 2>/dev/null) || return 1
    jsonWriteFile "${file}" "${content}" false
}

# xhttpTlsClientEncryption → 15 客户端的 encryption 串：没开是 none，开了由入站里的私钥现推；
# decryption 不是脚本写的格式、或推不出 Password 时返回 1，调用方不能拿 none 顶上（客户端会连不上）
xhttpTlsClientEncryption() {
    local decryption key password
    decryption=$(jq -r '.inbounds[0].settings.decryption // "none"' "${XRAY_CONF_DIR}/15_VLESS_XHTTP_TLS_inbounds.json" 2>/dev/null)
    if [[ -z "${decryption}" || "${decryption}" == "none" ]]; then
        echo none
        return 0
    fi
    key=${decryption#"${XHTTP_TLS_DECRYPTION_PREFIX}"}
    [[ "${key}" != "${decryption}" && "${key}" =~ ^[A-Za-z0-9_-]{43}$ ]] || return 1
    password=$(${XRAY_BIN} x25519 -i "${key}" 2>/dev/null | grep 'Password' | awk '{print $NF}')
    [[ "${password}" =~ ^[A-Za-z0-9_-]{43}$ ]] || return 1
    printf '%s\n' "${XHTTP_TLS_ENCRYPTION_PREFIX}${password}"
}

# xhttpTlsSetEncryption on|off → 改 15 的入站（on 时新生成 X25519 密钥，连同入站级 Vision），过内核校验才重载，
# 之后静默重建订阅；写入或校验不过就整份还原
xhttpTlsSetEncryption() {
    local file="${XRAY_CONF_DIR}/15_VLESS_XHTTP_TLS_inbounds.json" settings key
    sidecarReloadGuard || return 1
    if [[ "$1" == "on" ]]; then
        key=$(${XRAY_BIN} x25519 2>/dev/null | grep 'Private' | awk '{print $NF}')
        if [[ ! "${key}" =~ ^[A-Za-z0-9_-]{43}$ ]]; then
            echoContent red " ---> $(t XHTTP_TLS_KEYGEN_FAILED)"
            return 1
        fi
        settings=$(jq -nc --arg d "${XHTTP_TLS_DECRYPTION_PREFIX}${key}" '{decryption: $d, flow: "xtls-rprx-vision"}')
    else
        settings='{"decryption": "none", "flow": null}'
    fi
    jsonTxBegin || return 1
    if ! jsonTxTrack "${file}" || ! xhttpTlsWriteSettings "${settings}" || ! xrayConfigTest; then
        jsonTxRollback
        echoContent red " ---> $(t XHTTP_TLS_APPLY_FAILED)"
        return 1
    fi
    jsonTxCommit
    reloadCore
    carpoolRefreshSubscribe
    if [[ "$1" == "on" ]]; then
        echoContent green " ---> $(t XHTTP_TLS_ENC_ON_DONE)"
    else
        echoContent green " ---> $(t XHTTP_TLS_ENC_OFF_DONE)"
    fi
    echoContent yellow " ---> $(t XHTTP_TLS_REFRESH_HINT)"
}

# manageXhttpTls → 主菜单 10：15 的 VLESS Encryption（连同 Vision）开关。decryption 是入站级的，
# 开、关的那一刻没更新订阅的 15 客户端都连不上，所以确认前先把这点和客户端门槛说清
manageXhttpTls() {
    local on= choice confirm
    echoContent skyBlue "\n$(t XHTTP_TLS_MENU_TITLE)"
    echoContent red "=============================================================="
    if [[ "${coreKind}" != "1" || ! -f "${XRAY_CONF_DIR}/15_VLESS_XHTTP_TLS_inbounds.json" ]]; then
        echoContent yellow " ---> $(t XHTTP_TLS_NOT_INSTALLED)"
        return 0
    fi
    [[ -n "$(xhttpTlsKeptSettings)" ]] && on=1
    if [[ -n "${on}" ]]; then
        echoContent green "$(t XHTTP_TLS_ENC_STATE_ON)\n"
    else
        echoContent yellow "$(t XHTTP_TLS_ENC_STATE_OFF)\n"
    fi
    echoContent yellow "$(t XHTTP_TLS_ENC_ABOUT)"
    echoContent yellow "$(t XHTTP_TLS_ENC_CLIENTS)"
    echoContent yellow "$(t XHTTP_TLS_ENC_SWITCH_WARN)\n"
    if [[ -n "${on}" ]]; then
        echoContent yellow "1.$(t XHTTP_TLS_ENC_TURN_OFF)"
    else
        echoContent yellow "1.$(t XHTTP_TLS_ENC_TURN_ON)"
    fi
    echoContent yellow "0.$(t BACK)"
    echoContent red "=============================================================="
    read -r -p "$(t PROMPT_SELECT):" choice
    [[ "${choice}" == "1" ]] || return 0
    read -r -p "$(t XHTTP_TLS_ENC_CONFIRM)" confirm
    if ! isYesInput "${confirm}"; then
        echoContent yellow " ---> $(t XHTTP_TLS_ENC_UNCHANGED)"
        return 0
    fi
    if [[ -n "${on}" ]]; then
        xhttpTlsSetEncryption off
    else
        xhttpTlsSetEncryption on
    fi
}
# sing-box log日志
singBoxLog() {
    cat <<EOF >${SINGBOX_FRAGMENT_DIR}/log.json
{
  "log": {
    "disabled": $1,
    "level": "warn",
    "output": "${SINGBOX_CONF_DIR}/box.log",
    "timestamp": true
  }
}
EOF

    handleSingBox start
}

# sing-box 版本管理
singBoxVersionManageMenu() {
    echoContent skyBlue "\n进度  $1/${totalProgress} : sing-box 版本管理"
    # Xray 机上只为链式与分流跑的 sing-box 没有 6 / 9，singBoxConfigPath 是空的：看片段里有没有入站
    if [[ -z "${singBoxConfigPath}" ]] && ! singBoxFragmentsHaveInbounds; then
        echoContent red " ---> 没有检测到安装程序，请执行脚本安装内容"
        menu
        exit 1
    fi
    echoContent red "\n=============================================================="
    echoContent yellow "1.升级 sing-box"
    echoContent yellow "2.关闭 sing-box"
    echoContent yellow "3.打开 sing-box"
    echoContent yellow "4.重启 sing-box"
    echoContent yellow "=============================================================="
    local logStatus=
    if [[ -f "${SINGBOX_FRAGMENT_DIR}/log.json" && "$(jq -r .log.disabled "${SINGBOX_FRAGMENT_DIR}/log.json")" == "false" ]]; then
        echoContent yellow "5.关闭日志"
        logStatus=true
    else
        echoContent yellow "5.启用日志"
        logStatus=false
    fi

    echoContent yellow "6.查看日志"
    echoContent red "=============================================================="

    read -r -p "请选择:" selectSingBoxType
    if [[ ! -f "${SINGBOX_CONF_DIR}/box.log" ]]; then
        touch "${SINGBOX_CONF_DIR}/box.log" >/dev/null 2>&1
    fi
    if [[ "${selectSingBoxType}" == "1" ]]; then
        # 升级了的话 installSingBox 已在新版本上起过，没升级就不动
        installSingBox 1 || { echoContent red "\n ---> sing-box 安装失败"; exit 1; }
    elif [[ "${selectSingBoxType}" == "2" ]]; then
        handleSingBox stop
    elif [[ "${selectSingBoxType}" == "3" ]]; then
        handleSingBox start
    elif [[ "${selectSingBoxType}" == "4" ]]; then
        handleSingBox start
    elif [[ "${selectSingBoxType}" == "5" ]]; then
        singBoxLog ${logStatus}
        if [[ "${logStatus}" == "false" ]]; then
            tail -f "${SINGBOX_CONF_DIR}/box.log"
        fi
    elif [[ "${selectSingBoxType}" == "6" ]]; then
        tail -f "${SINGBOX_CONF_DIR}/box.log"
    fi
}

# ============================================================================
# 切换语言 / Switch Language
# ============================================================================
switchLanguage() {
    local langFile="${PROXY_AGENT_DIR}/lang_pref"
    local currentLang="${CURRENT_LANG:-zh_CN}"
    local scriptPath="${PROXY_AGENT_DIR}/install.sh"

    # 如果安装目录的脚本不存在，使用当前脚本路径
    if [[ ! -f "${scriptPath}" ]]; then
        scriptPath="${_SCRIPT_DIR}/install.sh"
    fi

    echoContent red "\n=============================================================="
    echoContent skyBlue "当前语言 / Current Language: ${currentLang}"
    echoContent red "=============================================================="
    echoContent yellow "1. 中文 (Chinese)"
    echoContent yellow "2. English"
    echoContent yellow "0. 返回 / Back"
    echoContent red "=============================================================="

    read -r -p "请选择 / Select: " langChoice

    case "${langChoice}" in
        1)
            echo "zh_CN" > "${langFile}"
            export V2RAY_LANG="zh_CN"
            echoContent green "语言已设置为中文，重新加载菜单..."
            sleep 1
            exec bash "${scriptPath}"
            ;;
        2)
            echo "en_US" > "${langFile}"
            export V2RAY_LANG="en_US"
            echoContent green "Language set to English, reloading menu..."
            sleep 1
            exec bash "${scriptPath}"
            ;;
        0|*)
            menu
            ;;
    esac
}

# ============================================================================
# doctor —— 只读诊断（不写配置 / 防火墙 / 证书 / 服务）。任意 FAIL 返回非零。
# ============================================================================

_doctor_pass=0
_doctor_warn=0
_doctor_fail=0
_doctor_skip=0

_doctorSection() {
    echoContent skyBlue "\n--- $1 ---"
}

# 用法: _doctorRow LABEL pass|warn|fail|skip [DETAIL]
_doctorRow() {
    local label="$1"
    local status="$2"
    local detail="${3:-}"
    local statusText
    case "${status}" in
        pass)
            ((_doctor_pass++)) || true
            statusText="$(echoContent green "[$(t DOCTOR_STATUS_PASS)]")"
            ;;
        warn)
            ((_doctor_warn++)) || true
            statusText="$(echoContent yellow "[$(t DOCTOR_STATUS_WARN)]")"
            ;;
        fail)
            ((_doctor_fail++)) || true
            statusText="$(echoContent red "[$(t DOCTOR_STATUS_FAIL)]")"
            ;;
        skip|*)
            ((_doctor_skip++)) || true
            statusText="$(echoContent yellow "[$(t DOCTOR_STATUS_SKIP)]")"
            ;;
    esac
    if [[ -n "${detail}" ]]; then
        printf '  %s %s — %s\n' "${statusText}" "${label}" "${detail}"
    else
        printf '  %s %s\n' "${statusText}" "${label}"
    fi
}

_doctorCheckSystem() {
    _doctorSection "$(t DOCTOR_SECTION_SYSTEM)"

    if [[ "$(id -u)" == "0" ]]; then
        _doctorRow "$(t DOCTOR_CHECK_ROOT)" pass "uid=0"
    else
        _doctorRow "$(t DOCTOR_CHECK_ROOT)" fail "uid=$(id -u)"
    fi

    if [[ -r /etc/os-release ]]; then
        local osID osVer
        osID=$(. /etc/os-release && echo "${ID:-unknown}")
        osVer=$(. /etc/os-release && echo "${VERSION_ID:-?}")
        _doctorRow "$(t DOCTOR_CHECK_OS)" pass "${osID} ${osVer}"
    else
        _doctorRow "$(t DOCTOR_CHECK_OS)" warn "/etc/os-release not found"
    fi

    _doctorRow "$(t DOCTOR_CHECK_CPU)" pass "$(uname -m)"

    local cmd missing=""
    for cmd in jq openssl curl wget; do
        command -v "${cmd}" >/dev/null 2>&1 || missing="${missing}${missing:+, }${cmd}"
    done
    if [[ -z "${missing}" ]]; then
        _doctorRow "$(t DOCTOR_CHECK_COMMANDS)" pass "jq openssl curl wget"
    else
        _doctorRow "$(t DOCTOR_CHECK_COMMANDS)" fail "missing: ${missing}"
    fi

    if command -v getenforce >/dev/null 2>&1; then
        local sel
        sel=$(getenforce 2>/dev/null || echo unknown)
        case "${sel}" in
            Disabled|Permissive)
                _doctorRow "$(t DOCTOR_CHECK_SELINUX)" pass "${sel}"
                ;;
            Enforcing)
                # 二进制登记成 bin_t 后代理与定时任务在 Enforcing 下照常跑，只有菜单要先 setenforce 0；没登记上的才是问题
                local bin unlabeled=""
                for bin in "${XRAY_BIN}" "${SINGBOX_BIN}"; do
                    [[ -f "${bin}" ]] || continue
                    [[ "$(stat -c %C "${bin}" 2>/dev/null)" == *:bin_t:* ]] || unlabeled+=" ${bin##*/}"
                done
                if [[ -z "${unlabeled}" ]]; then
                    _doctorRow "$(t DOCTOR_CHECK_SELINUX)" pass "${sel} (core binaries labeled bin_t; the pasly menu needs setenforce 0 first, see docs/selinux.md)"
                else
                    _doctorRow "$(t DOCTOR_CHECK_SELINUX)" warn "${sel}, not labeled bin_t:${unlabeled} (restart the core once to label it)"
                fi
                ;;
            *)
                _doctorRow "$(t DOCTOR_CHECK_SELINUX)" warn "${sel}"
                ;;
        esac
    else
        _doctorRow "$(t DOCTOR_CHECK_SELINUX)" skip "$(t DOCTOR_DETAIL_NOT_CENTOS)"
    fi
}

_doctorCheckInstall() {
    _doctorSection "$(t DOCTOR_SECTION_INSTALL)"

    if [[ -d ${PROXY_AGENT_DIR} ]]; then
        _doctorRow "$(t DOCTOR_CHECK_INSTALLED)" pass "${PROXY_AGENT_DIR}"
    else
        _doctorRow "$(t DOCTOR_CHECK_INSTALLED)" fail "missing ${PROXY_AGENT_DIR}"
    fi

    if [[ -r ${PROXY_AGENT_DIR}/VERSION ]]; then
        local ver
        ver=$(tr -d '[:space:]' <${PROXY_AGENT_DIR}/VERSION 2>/dev/null)
        _doctorRow "$(t DOCTOR_CHECK_VERSION)" pass "${ver:-?}"
    elif [[ -n "${SCRIPT_VERSION:-}" ]]; then
        _doctorRow "$(t DOCTOR_CHECK_VERSION)" pass "${SCRIPT_VERSION} (from running script)"
    else
        _doctorRow "$(t DOCTOR_CHECK_VERSION)" warn "VERSION file not found"
    fi

    local libDir mod libMissing=""
    libDir="${_LIB_DIR:-${PROXY_AGENT_DIR}/lib}"
    for mod in "${_LIB_MODULES[@]}"; do
        [[ -f "${libDir}/${mod}.sh" ]] || libMissing="${libMissing}${libMissing:+, }${mod}.sh"
    done
    if [[ -z "${libMissing}" ]]; then
        _doctorRow "$(t DOCTOR_CHECK_LIB)" pass "${libDir}"
    else
        _doctorRow "$(t DOCTOR_CHECK_LIB)" fail "missing: ${libMissing}"
    fi

    local langDir f langMissing=""
    if [[ -d "${_SCRIPT_DIR}/shell/lang" ]]; then
        langDir="${_SCRIPT_DIR}/shell/lang"
    else
        langDir="${_LANG_FALLBACK_DIR:-${PROXY_AGENT_DIR}/shell/lang}"
    fi
    for f in zh_CN.sh en_US.sh; do
        [[ -f "${langDir}/${f}" ]] || langMissing="${langMissing}${langMissing:+, }${f}"
    done
    if [[ -z "${langMissing}" ]]; then
        _doctorRow "$(t DOCTOR_CHECK_LANG)" pass "${langDir}"
    else
        _doctorRow "$(t DOCTOR_CHECK_LANG)" fail "missing: ${langMissing}"
    fi
}

_doctorCheckCore() {
    _doctorSection "$(t DOCTOR_SECTION_CORE)"

    if [[ -z "${coreKind}" ]]; then
        _doctorRow "$(t DOCTOR_CHECK_CORE_KIND)" skip "$(t DOCTOR_DETAIL_NO_CORE)"
        return
    fi

    # 判活与 handle* 同一口径：Xray 用 xrayDaemonRunning，sing-box 用 singBoxDaemonRunning
    local coreName binaryPath serviceName running=
    if [[ "${coreKind}" == "1" ]]; then
        coreName="Xray-core"
        binaryPath="${XRAY_BIN}"
        serviceName="xray"
    else
        coreName="sing-box"
        binaryPath="${SINGBOX_BIN}"
        serviceName="sing-box"
    fi
    _doctorRow "$(t DOCTOR_CHECK_CORE_KIND)" pass "${coreName}"

    if [[ -x "${binaryPath}" ]]; then
        _doctorRow "$(t DOCTOR_CHECK_CORE_BINARY)" pass "${binaryPath}"
        local ver
        if [[ "${coreKind}" == "1" ]]; then
            ver=$("${binaryPath}" --version 2>/dev/null | awk '{print $2}' | head -1)
        else
            ver=$("${binaryPath}" version 2>/dev/null | head -1 | awk '{print $3}')
        fi
        if [[ -n "${ver}" ]]; then
            _doctorRow "$(t DOCTOR_CHECK_CORE_VERSION)" pass "${ver}"
        else
            _doctorRow "$(t DOCTOR_CHECK_CORE_VERSION)" warn "could not parse version output"
        fi
    else
        _doctorRow "$(t DOCTOR_CHECK_CORE_BINARY)" fail "missing or not executable: ${binaryPath}"
        _doctorRow "$(t DOCTOR_CHECK_CORE_VERSION)" skip "binary missing"
    fi

    if command -v systemctl >/dev/null 2>&1 && systemctl list-unit-files "${serviceName}.service" 2>/dev/null | grep "^${serviceName}\.service" >/dev/null; then
        if systemctl is-active --quiet "${serviceName}.service" 2>/dev/null; then
            _doctorRow "$(t DOCTOR_CHECK_SERVICE)" pass "systemd: ${serviceName}.service active"
        else
            _doctorRow "$(t DOCTOR_CHECK_SERVICE)" warn "systemd: ${serviceName}.service inactive"
        fi
    elif [[ -f "/etc/init.d/${serviceName}" ]]; then
        if rc-service "${serviceName}" status >/dev/null 2>&1; then
            _doctorRow "$(t DOCTOR_CHECK_SERVICE)" pass "OpenRC: ${serviceName} started"
        else
            _doctorRow "$(t DOCTOR_CHECK_SERVICE)" warn "OpenRC: ${serviceName} stopped"
        fi
    else
        _doctorRow "$(t DOCTOR_CHECK_SERVICE)" warn "service unit not found"
    fi

    if [[ "${coreKind}" == "1" ]]; then
        xrayDaemonRunning && running=1
    elif singBoxDaemonRunning; then
        running=1
    fi
    if [[ -n "${running}" ]]; then
        _doctorRow "$(t DOCTOR_CHECK_PROCESS)" pass "running"
    else
        _doctorRow "$(t DOCTOR_CHECK_PROCESS)" fail "not running"
    fi
    # Xray 机上片段里还有入站的 sing-box 是旁挂（6 / 9、链式的桥与出口）：它停了这几样全断，上面几行却都是绿的
    if [[ "${coreKind}" == "1" ]] && singBoxFragmentsHaveInbounds; then
        if singBoxDaemonRunning; then
            _doctorRow "$(t DOCTOR_CHECK_SIDECAR)" pass "sing-box running"
        else
            _doctorRow "$(t DOCTOR_CHECK_SIDECAR)" fail "sing-box not running"
        fi
    fi

    local stale
    stale=$(coresStartedByOtherVersion)
    if [[ -n "${stale}" ]]; then
        _doctorRow "$(t DOCTOR_CHECK_CORE_STARTED_BY)" warn "$(t DOCTOR_DETAIL_CORE_STALE "${stale//$'\n'/ \/ }")"
    elif [[ -n "${running}" ]]; then
        _doctorRow "$(t DOCTOR_CHECK_CORE_STARTED_BY)" pass "${SCRIPT_VERSION}"
    fi
}

_doctorCheckConfig() {
    _doctorSection "$(t DOCTOR_SECTION_CONFIG)"

    if [[ -z "${coreKind}" ]]; then
        _doctorRow "$(t DOCTOR_CHECK_CONFIG)" skip "$(t DOCTOR_DETAIL_NO_CORE)"
        _doctorRow "$(t DOCTOR_CHECK_PROTOCOLS)" skip "$(t DOCTOR_DETAIL_NO_CORE)"
        return
    fi

    if [[ "${coreKind}" == "1" ]]; then
        local confDir="${XRAY_CONF_DIR}"
        local f base total=0 bad=0 badList=""
        if [[ -d "${confDir}" ]]; then
            shopt -s nullglob
            for f in "${confDir}"/*.json; do
                ((total++)) || true
                if ! jsonIsSingleValue <"${f}"; then
                    ((bad++)) || true
                    base=$(basename "${f}")
                    badList="${badList}${badList:+, }${base}"
                fi
            done
            shopt -u nullglob
        fi
        # JSON 都读得懂之后再让内核整份校验一遍：字段写错、片段之间对不上，语法检查看不出来，Xray 却起不来
        local testOut
        if [[ "${total}" -eq 0 ]]; then
            _doctorRow "$(t DOCTOR_CHECK_CONFIG)" warn "no JSON files in ${confDir}"
        elif [[ "${bad}" -gt 0 ]]; then
            _doctorRow "$(t DOCTOR_CHECK_CONFIG)" fail "${bad}/${total} invalid: ${badList}"
        elif testOut=$(xrayConfigTest); then
            _doctorRow "$(t DOCTOR_CHECK_CONFIG)" pass "${total} files OK"
        else
            _doctorRow "$(t DOCTOR_CHECK_CONFIG)" fail "xray run -test: $(grep -v '^$' <<<"${testOut}" | tail -n 1)"
        fi
        if singBoxFragmentsHaveInbounds; then
            if [[ -f "${SINGBOX_MERGED_CONFIG}" ]] && "${SINGBOX_BIN}" check -c "${SINGBOX_MERGED_CONFIG}" >/dev/null 2>&1; then
                _doctorRow "$(t DOCTOR_CHECK_SIDECAR_CONFIG)" pass "sing-box check OK"
            else
                _doctorRow "$(t DOCTOR_CHECK_SIDECAR_CONFIG)" fail "sing-box check failed: ${SINGBOX_MERGED_CONFIG}"
            fi
        fi
    else
        local mergedConfig="${SINGBOX_MERGED_CONFIG}"
        local binary="${SINGBOX_BIN}"
        if [[ -x "${binary}" && -f "${mergedConfig}" ]]; then
            if "${binary}" check -c "${mergedConfig}" >/dev/null 2>&1; then
                _doctorRow "$(t DOCTOR_CHECK_CONFIG)" pass "sing-box check OK"
            else
                _doctorRow "$(t DOCTOR_CHECK_CONFIG)" fail "sing-box check failed: ${mergedConfig}"
            fi
        else
            _doctorRow "$(t DOCTOR_CHECK_CONFIG)" warn "merged config or binary not found"
        fi
    fi

    local count=0 trimmed
    if [[ -n "${currentInstallProtocolType}" ]]; then
        trimmed="${currentInstallProtocolType#,}"
        trimmed="${trimmed%,}"
        if [[ -n "${trimmed}" ]]; then
            count=$(echo "${trimmed}" | tr ',' '\n' | grep -c .)
        fi
    fi
    _doctorRow "$(t DOCTOR_CHECK_PROTOCOLS)" pass "${count}"
    _doctorCheckRealityLocalDest
    _doctorCheckChainWiring
}

# _doctorCheckChainWiring → 有出口表又装了 Xray 协议的机器上，Xray 得接进出口表：没接时 Xray 账号从本机直连，菜单里却照样列着出口。
# 没有出口表或没装 Xray 协议不出这一行
_doctorCheckChainWiring() {
    [[ -f "${CHAIN_MULTI_INFO}" && -n "$(scanInstalledProtocols "${XRAY_CONF_DIR}/" 2>/dev/null | tr -d ',')" ]] || return 0
    if chainXrayWired; then
        _doctorRow "$(t DOCTOR_CHECK_CHAIN_WIRING)" pass "chain_outbound.json"
    else
        _doctorRow "$(t DOCTOR_CHECK_CHAIN_WIRING)" fail "$(t DOCTOR_DETAIL_CHAIN_UNWIRED)"
    fi
}

# _doctorCheckRealityLocalDest → 目标是本机域名（在 127.0.0.1 上）的 Reality 入站，那个端口得有人听：
# 没人听时每次握手都断，安装、内核日志、客户端都看不出原因。没有这类入站不出这一行
_doctorCheckRealityLocalDest() {
    local files=() ports port listening down=
    mapfile -t files < <(_doctorConfigFiles)
    ports=$(_doctorJqFiles '.inbounds[]?
        | (.streamSettings.realitySettings.target // empty | strings | select(startswith("127.0.0.1:")) | ltrimstr("127.0.0.1:")),
          (.tls.reality.handshake // empty | select(.server == "127.0.0.1") | .server_port | tostring)' "${files[@]}" | sort -u)
    [[ -n "${ports}" ]] || return 0
    listening=$(listeningPorts tcp)
    while IFS= read -r port; do
        portListed "${port}" "${listening}" || down+="${down:+, }127.0.0.1:${port}"
    done <<<"${ports}"
    if [[ -n "${down}" ]]; then
        _doctorRow "$(t DOCTOR_CHECK_REALITY_DEST)" fail "$(t DOCTOR_DETAIL_REALITY_DEST_DOWN "${down}")"
    else
        _doctorRow "$(t DOCTOR_CHECK_REALITY_DEST)" pass "127.0.0.1:${ports//$'\n'/, 127.0.0.1:}"
    fi
}

_doctorCheckNetwork() {
    _doctorSection "$(t DOCTOR_SECTION_NETWORK)"

    local pubIP
    pubIP=$(curl --max-time 5 -fsSL https://api.ipify.org 2>/dev/null)
    if [[ -n "${pubIP}" ]]; then
        _doctorRow "$(t DOCTOR_CHECK_PUBLICIP)" pass "${pubIP}"
    else
        _doctorRow "$(t DOCTOR_CHECK_PUBLICIP)" warn "unreachable / timeout"
    fi

    if curl --max-time 5 -fsS -o /dev/null https://api.github.com/zen 2>/dev/null; then
        _doctorRow "$(t DOCTOR_CHECK_GITHUB)" pass "reachable"
    else
        _doctorRow "$(t DOCTOR_CHECK_GITHUB)" warn "unreachable / timeout"
    fi

    _doctorCheckClock
    _doctorCheckDestLatency
}

# _doctorCheckDestLatency → 每个 Reality / ShadowTLS 外部目标一行握手耗时：服务端每条新连接都先拨目标，超过 DEST_SLOW_MS 告警。
# 本机域名当目标的（127.0.0.1）归 _doctorCheckRealityLocalDest；没有这类入站不出这一行
_doctorCheckDestLatency() {
    local files=() dests dest probe
    mapfile -t files < <(_doctorConfigFiles)
    dests=$(_doctorJqFiles '[.inbounds[]?
        | (.streamSettings.realitySettings | objects | (.target // .dest) | strings),
          (.tls.reality.handshake // empty | "\(.server):\(.server_port // 443)"),
          (select(.type == "shadowtls") | .handshake // empty | "\(.server):\(.server_port // 443)")]
        | .[] | select(contains(":") and (startswith("127.0.0.1:") | not))' "${files[@]}" | sort -u)
    [[ -n "${dests}" ]] || return 0
    while IFS= read -r dest; do
        probe=$(destProbe "${dest%:*}" "${dest##*:}")
        if [[ -z "${probe}" ]]; then
            _doctorRow "$(t DOCTOR_CHECK_DEST_LATENCY)" warn "$(t DOCTOR_DETAIL_DEST_UNREACHABLE "${dest}")"
        elif ((${probe%% *} > DEST_SLOW_MS)); then
            _doctorRow "$(t DOCTOR_CHECK_DEST_LATENCY)" warn "$(t DOCTOR_DETAIL_DEST_SLOW "${dest}" "${probe%% *}")"
        else
            _doctorRow "$(t DOCTOR_CHECK_DEST_LATENCY)" pass "${dest} ${probe%% *} ms"
        fi
    done <<<"${dests}"
}

# _doctorCheckClock → 本机时钟与 Cloudflare 的差。容差最小的是 SS2022 的 30 秒（链式桥也用它），两台机器各偏一半就到头，所以 15 秒起告警。
# 只告警不动系统：校时服务是用户自己的，容器里也校不了
_doctorCheckClock() {
    local remoteTs drift
    remoteTs=$(curl --max-time 5 -fsS https://www.cloudflare.com/cdn-cgi/trace 2>/dev/null | sed -n 's/^ts=\([0-9]*\).*/\1/p')
    if [[ -z "${remoteTs}" ]]; then
        _doctorRow "$(t DOCTOR_CHECK_CLOCK)" skip "unreachable / timeout"
        return 0
    fi
    drift=$(($(date +%s) - remoteTs))
    if ((drift < 0)); then
        drift=$((-drift))
    fi
    if ((drift < 15)); then
        _doctorRow "$(t DOCTOR_CHECK_CLOCK)" pass "$(t DOCTOR_DETAIL_CLOCK_OK "${drift}")"
    elif systemd-detect-virt -cq 2>/dev/null; then
        _doctorRow "$(t DOCTOR_CHECK_CLOCK)" warn "$(t DOCTOR_DETAIL_CLOCK_DRIFT_CONTAINER "${drift}")"
    else
        _doctorRow "$(t DOCTOR_CHECK_CLOCK)" warn "$(t DOCTOR_DETAIL_CLOCK_DRIFT "${drift}")"
    fi
}

_doctorCheckCert() {
    _doctorSection "$(t DOCTOR_SECTION_CERT)"

    local tlsDir="${TLS_DIR}"
    if [[ ! -d "${tlsDir}" ]]; then
        _doctorRow "$(t DOCTOR_CHECK_CERT_DIR)" skip "$(t DOCTOR_DETAIL_NO_TLS)"
        return
    fi
    _doctorRow "$(t DOCTOR_CHECK_CERT_DIR)" pass "${tlsDir}"

    local needsCert=0 trimmed pid
    if [[ -n "${currentInstallProtocolType}" ]]; then
        trimmed="${currentInstallProtocolType#,}"
        trimmed="${trimmed%,}"
        for pid in ${trimmed//,/ }; do
            if protocolRequiresTLS "${pid}" 2>/dev/null; then
                needsCert=1
                break
            fi
        done
    fi

    if [[ "${needsCert}" == "0" ]]; then
        if [[ -z "${currentInstallProtocolType//,/}" ]]; then
            # 只跑链式角色的 sing-box 机器没有协议入站，但核心是装着的
            local why
            if [[ -n "${coreKind}" ]] || { [[ -f "${SINGBOX_BIN}" ]] && compgen -G "${SINGBOX_FRAGMENT_DIR}/*.json" >/dev/null; }; then
                why=$(t DOCTOR_DETAIL_NO_TLS_PROTOCOL)
            else
                why=$(t DOCTOR_DETAIL_NO_CORE)
            fi
            _doctorRow "$(t DOCTOR_CHECK_CERT_EXPIRY)" skip "${why}"
            _doctorRow "$(t DOCTOR_CHECK_CERT_MATCH)" skip "${why}"
        else
            _doctorRow "$(t DOCTOR_CHECK_CERT_EXPIRY)" skip "$(t DOCTOR_DETAIL_REALITY_ONLY)"
            _doctorRow "$(t DOCTOR_CHECK_CERT_MATCH)" skip "$(t DOCTOR_DETAIL_REALITY_ONLY)"
        fi
        return
    fi

    local crt key pairs
    pairs=$(_doctorCertsInUse)
    if [[ -z "${pairs}" ]]; then
        _doctorRow "$(t DOCTOR_CHECK_CERT_EXPIRY)" warn "$(t DOCTOR_DETAIL_NO_CERT_IN_USE)"
        _doctorRow "$(t DOCTOR_CHECK_CERT_MATCH)" skip "$(t DOCTOR_DETAIL_NO_CERT_IN_USE)"
        return
    fi
    while IFS=$'\t' read -r crt key; do
        _doctorCheckOneCert "${crt}" "${key}"
    done <<<"${pairs}"
}

# _doctorConfigFiles → 这台机器的内核在读的配置片段，一行一个（Xray 机上的旁挂 sing-box 也算）
_doctorConfigFiles() {
    local f
    for f in "${XRAY_CONF_DIR}"/*.json "${SINGBOX_FRAGMENT_DIR}"/*.json; do
        [[ -f "${f}" ]] || continue
        [[ "${f}" == "${XRAY_CONF_DIR}/"* && "${coreKind}" != "1" ]] && continue
        [[ "${f}" == "${SINGBOX_FRAGMENT_DIR}/"* && "${coreKind}" != "2" && ! -f "${SINGBOX_BIN}" ]] && continue
        printf '%s\n' "${f}"
    done
}

# _doctorJqFiles FILTER FILE... → 逐个文件跑 jq -r；读不了的文件跳过，它们由配置那一节报
_doctorJqFiles() {
    local filter=$1 f
    shift
    for f in "$@"; do
        jq -r "${filter}" "${f}" 2>/dev/null
    done
}

# _doctorCertsInUse → 在用的证书「证书路径<TAB>私钥路径」，一行一对：配置里引用的，加当前域名的（11 的证书只写在 nginx 里）。
# 不能按 tls/ 取：换域名后旧证书还留在那里，查到它就是假 FAIL 或假 PASS
_doctorCertsInUse() {
    local files=()
    mapfile -t files < <(_doctorConfigFiles)
    {
        _doctorJqFiles '.. | objects | select(.certificateFile? or .certificate_path?)
            | "\(.certificateFile // .certificate_path)\t\(.keyFile // .key_path // "")"' "${files[@]}"
        if [[ -n "${currentHost}" && -f "${TLS_DIR}/${currentHost}.crt" ]]; then
            printf '%s\t%s\n' "${TLS_DIR}/${currentHost}.crt" "${TLS_DIR}/${currentHost}.key"
        fi
    } | sort -u
}

# _doctorCheckOneCert CRT KEY → 一张在用证书的到期、配对、自签、域名覆盖、证书链
_doctorCheckOneCert() {
    local crt=$1 key=$2 name renewDays=14 blocks out
    name=$(basename "${crt}")
    # 续期窗口 15 天、cron 每天跑一次，少于 14 天还没换说明续期出了问题；设成 15 健康机器会黄一天
    if ! verifyCertExpiry "${crt}" >/dev/null 2>&1; then
        _doctorRow "$(t DOCTOR_CHECK_CERT_EXPIRY)" fail "$(t DOCTOR_DETAIL_CERT_EXPIRED "${name}")"
        return
    elif ! openssl x509 -in "${crt}" -noout -checkend $((renewDays * 86400)) >/dev/null 2>&1; then
        _doctorRow "$(t DOCTOR_CHECK_CERT_EXPIRY)" warn "$(t DOCTOR_DETAIL_CERT_EXPIRING "${name}" "${renewDays}")"
    else
        _doctorRow "$(t DOCTOR_CHECK_CERT_EXPIRY)" pass "${name}"
    fi

    if verifyCertKeyMatch "${crt}" "${key}" >/dev/null 2>&1; then
        _doctorRow "$(t DOCTOR_CHECK_CERT_MATCH)" pass "${name}"
    else
        _doctorRow "$(t DOCTOR_CHECK_CERT_MATCH)" fail "$(t DOCTOR_DETAIL_CERT_MISMATCH "${name}")"
    fi

    local selfSigned=no
    if [[ "$(openssl x509 -in "${crt}" -noout -issuer_hash 2>/dev/null)" == "$(openssl x509 -in "${crt}" -noout -subject_hash 2>/dev/null)" ]]; then
        selfSigned=yes
        _doctorRow "$(t DOCTOR_CHECK_CERT_SELF_SIGNED)" fail "$(t DOCTOR_DETAIL_CERT_SELF_SIGNED "${name}")"
    fi

    # 脚本的证书都叫 tls/<域名>.crt；手改成别的路径时读不出域名，不猜。-checkhost 不匹配时各版本退出码不一，看文字
    if [[ "${crt}" == "${TLS_DIR}/"*.crt ]]; then
        out=$(openssl x509 -in "${crt}" -noout -checkhost "${name%.crt}" 2>/dev/null)
        case "${out}" in
            *"does match"*) _doctorRow "$(t DOCTOR_CHECK_CERT_HOST)" pass "${name%.crt}" ;;
            *"does NOT match"*) _doctorRow "$(t DOCTOR_CHECK_CERT_HOST)" fail "$(t DOCTOR_DETAIL_CERT_HOST "${name%.crt}")" ;;
            *) _doctorRow "$(t DOCTOR_CHECK_CERT_HOST)" skip "${name%.crt}" ;;
        esac
    fi

    blocks=$(grep -c 'BEGIN CERTIFICATE' "${crt}" 2>/dev/null)
    if [[ "${selfSigned}" == "no" && "${blocks:-0}" -lt 2 ]]; then
        _doctorRow "$(t DOCTOR_CHECK_CERT_CHAIN)" warn "$(t DOCTOR_DETAIL_CERT_CHAIN "${name}")"
    elif [[ "${selfSigned}" == "no" ]]; then
        _doctorRow "$(t DOCTOR_CHECK_CERT_CHAIN)" pass "${name}"
    fi
}

# auditUuidWeak UUID → 0=公开的示例值或全同一位，谁都猜得到
auditUuidWeak() {
    local hex=${1//-/}
    hex=${hex,,}
    [[ -z "${hex//${hex:0:1}/}" ]] && return 0
    case "${hex}" in
        550e8400e29b41d4a716446655440000 | 123e4567e89b12d3a456426614174000 | f47ac10b58cc4372a5670e02b2c3d479 | \
            123456781234123412341234567890ab | 12345678123412341234123456789012 | 0123456789abcdef0123456789abcdef)
            return 0
            ;;
    esac
    return 1
}

# _doctorCheckSecurity → 配置里读得出来的安全问题：只读、不联网。只有确定的缺陷才 fail（退出码归它们管）
_doctorCheckSecurity() {
    _doctorSection "$(t DOCTOR_SECTION_SECURITY)"
    local files=()
    mapfile -t files < <(_doctorConfigFiles)
    if [[ ${#files[@]} -eq 0 ]]; then
        _doctorRow "$(t DOCTOR_CHECK_WEAK_UUID)" skip "$(t DOCTOR_DETAIL_NO_CORE)"
        return
    fi

    local u name total=0 weak="" list
    while IFS=$'\t' read -r u name; do
        ((total++)) || true
        auditUuidWeak "${u}" && weak+="${name%-*}"$'\n'
    done < <(_doctorJqFiles '.inbounds[]? | .. | objects | (.id? // .uuid? // .password? // .auth?) as $u
        | select(($u | type) == "string" and ($u | test("^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$")))
        | "\($u)\t\(.email // .name // "-")"' "${files[@]}")
    if [[ -n "${weak}" ]]; then
        list=$(sort -u <<<"${weak}" | grep . | paste -sd, -)
        _doctorRow "$(t DOCTOR_CHECK_WEAK_UUID)" fail "$(t DOCTOR_DETAIL_WEAK_UUID "${list}")"
    else
        _doctorRow "$(t DOCTOR_CHECK_WEAK_UUID)" pass "${total}"
    fi

    list=$(_doctorJqFiles '.outbounds[]? | select(.tls.insecure? == true or .streamSettings.tlsSettings.allowInsecure? == true) | .tag // "-"' "${files[@]}" | sort -u | paste -sd, -)
    if [[ -n "${list}" ]]; then
        _doctorRow "$(t DOCTOR_CHECK_TLS_VERIFY)" warn "$(t DOCTOR_DETAIL_TLS_VERIFY "${list}")"
    else
        _doctorRow "$(t DOCTOR_CHECK_TLS_VERIFY)" pass
    fi

    list=$(_doctorJqFiles '.log.loglevel? // .log.level? // empty' "${files[@]}" | sort -u | paste -sd, -)
    case ",${list}," in
        *,debug,* | *,trace,* | *,info,*) _doctorRow "$(t DOCTOR_CHECK_LOG_LEVEL)" warn "$(t DOCTOR_DETAIL_LOG_LEVEL "${list}")" ;;
        *) _doctorRow "$(t DOCTOR_CHECK_LOG_LEVEL)" pass "${list}" ;;
    esac

    if [[ "${coreKind}" == "1" ]]; then
        local accessLog
        # 只有 "none" 算关：有 log 段而没写 access 时 Xray 把访问日志打到标准输出（记成 -），systemd 下进 journal
        accessLog=$(_doctorJqFiles '.log? | objects | .access // "-"' "${XRAY_CONF_DIR}"/*.json | grep -v -x -F none | head -n 1)
        if [[ "${accessLog}" == "-" ]]; then
            _doctorRow "$(t DOCTOR_CHECK_ACCESS_LOG)" warn "$(t DOCTOR_DETAIL_ACCESS_LOG_STDOUT)"
        elif [[ -n "${accessLog}" ]]; then
            _doctorRow "$(t DOCTOR_CHECK_ACCESS_LOG)" warn "$(t DOCTOR_DETAIL_ACCESS_LOG "${accessLog}" "$(wc -c <"${accessLog}" 2>/dev/null | tr -d ' ')")"
        else
            _doctorRow "$(t DOCTOR_CHECK_ACCESS_LOG)" pass
        fi
    fi
}

_doctorCheckFirewall() {
    _doctorSection "$(t DOCTOR_SECTION_FIREWALL)"

    local detected=""
    if command -v ufw >/dev/null 2>&1; then
        local ufwStatus
        ufwStatus=$(ufw status 2>/dev/null | head -1)
        detected="ufw: ${ufwStatus}"
    elif command -v firewall-cmd >/dev/null 2>&1; then
        if firewall-cmd --state >/dev/null 2>&1; then
            detected="firewalld: running"
        else
            detected="firewalld: not running"
        fi
    elif command -v nft >/dev/null 2>&1 && [[ -n "$(nft list ruleset 2>/dev/null)" ]]; then
        detected="nftables: ruleset present"
    elif command -v iptables >/dev/null 2>&1; then
        local rules
        rules=$(iptables -S 2>/dev/null | wc -l | tr -d '[:space:]')
        detected="iptables: ${rules} rules"
    fi

    if [[ -z "${detected}" ]]; then
        _doctorRow "$(t DOCTOR_CHECK_FIREWALL)" warn "no firewall manager detected"
    elif firewallDefaultDenies || inboundDefaultDenies; then
        _doctorRow "$(t DOCTOR_CHECK_FIREWALL)" pass "${detected}"
    else
        _doctorRow "$(t DOCTOR_CHECK_FIREWALL)" warn "$(t DOCTOR_DETAIL_FIREWALL_DEFAULT_ALLOW "${detected}")"
    fi
    _doctorCheckFirewallPorts
}

# ufwAllowedPorts → ufw 已加的放行（开没开都算），一行一个 PORT/PROTO 或 START:END/PROTO，没写协议的 tcp、udp 各一行。
# 应用名（OpenSSH 之类）、出站、转发的规则不认；ufw 跑不了（不是 root）返回 1
ufwAllowedPorts() {
    local added
    added=$(ufw show added 2>/dev/null) || return 1
    awk '$1 == "ufw" && ($2 == "allow" || $2 == "limit") && $3 != "out" {
        sub(/ comment .*/, "")
        spec = ""; proto = ""
        for (i = 3; i <= NF; i++) {
            if ($i == "port" && i < NF) spec = $(i + 1)
            if ($i == "proto" && i < NF) proto = $(i + 1)
        }
        if (spec == "") {
            spec = $NF
            if (split(spec, a, "/") == 2) { spec = a[1]; proto = a[2] }
        }
        if (spec !~ /^[0-9][0-9,:]*$/) next
        n = split(spec, items, ",")
        for (j = 1; j <= n; j++) {
            if (proto == "tcp" || proto == "udp") print items[j] "/" proto
            else if (proto == "") { print items[j] "/tcp"; print items[j] "/udp" }
        }
    }' <<<"${added}"
}

# firewalldAllowedPorts [services] → firewalld 默认区（allowPort 加规则的那个区）永久配置里直接放行的端口与带端口的 accept 富规则，
# 给了 services 打印的是区里各服务带的端口（ssh、dhcpv6-client 这类系统自带的）。格式同 ufwAllowedPorts（区间的 - 换成 :）
firewalldAllowedPorts() {
    local service
    if [[ "${1:-}" == "services" ]]; then
        for service in $(firewall-cmd --permanent --list-services 2>/dev/null); do
            firewall-cmd --permanent --service="${service}" --get-ports 2>/dev/null
        done
    else
        firewall-cmd --permanent --list-ports 2>/dev/null
    fi | tr ' ' '\n' | sed -nE 's/^([0-9]+)(-([0-9]+))?\/(tcp|udp)$/\1:\3\/\4/p' | sed 's/:\//\//'
    [[ "${1:-}" == "services" ]] && return 0
    firewall-cmd --permanent --list-rich-rules 2>/dev/null |
        sed -nE 's/.* port port="([0-9]+)(-([0-9]+))?" protocol="(tcp|udp)".* accept$/\1:\3\/\4/p' | sed 's/:\//\//'
}

# ownMarkedAllowedPorts → iptables、ip6tables、nft 里带 (Proxy-agent) 注释的放行，格式同 ufwAllowedPorts
ownMarkedAllowedPorts() {
    {
        iptables -S INPUT 2>/dev/null
        ip6tables -S INPUT 2>/dev/null
        nft list chain inet filter input 2>/dev/null
    } | grep -oE 'allow [0-9:]+/(tcp|udp)\(Proxy-agent\)' | sed -E 's/^allow //; s/\(Proxy-agent\)$//' | sort -u
}

# portAllowedIn PORT/PROTO ALLOWED → 0 = ALLOWED（上面几个函数的输出）里有一条盖住它：同协议，单端口相等或落在区间里
portAllowedIn() {
    awk -F/ -v port="${1%/*}" -v proto="${1#*/}" '$2 == proto {
        n = split($1, r, ":"); lo = r[1] + 0; hi = (n > 1 ? r[2] : r[1]) + 0
        if (port + 0 >= lo && port + 0 <= hi) found = 1
    } END {exit !found}' <<<"$2"
}

# _doctorCheckFirewallPorts → 只读对账两件事：本脚本配置里在用的端口在 ufw / firewalld 里有没有放行（ufw 没开也看，开之前查得出漏的），
# 放行了的单个端口有没有程序在听。只认得出 ufwAllowedPorts 等三个函数说的写法；firewalld 服务带的端口只算放行，
# 与 sshd 的端口、给证书用的 80/tcp 一样不算没人听（dhcpv6-client 这类没有常驻的监听）
_doctorCheckFirewallPorts() {
    local allowed= services= tool= inUse entry missing= idle= sshPorts
    if [[ "$(id -u)" != "0" ]]; then
        _doctorRow "$(t DOCTOR_CHECK_PORTS_ALLOWED)" skip "$(t DOCTOR_DETAIL_NEED_ROOT)"
        return
    fi
    if command -v ufw >/dev/null 2>&1; then
        tool=ufw
        allowed=$(ufwAllowedPorts) || tool=
    elif systemctl is-active --quiet firewalld 2>/dev/null; then
        tool=firewalld
        allowed=$(firewalldAllowedPorts)
        services=$(firewalldAllowedPorts services)
    fi
    if [[ -z "${tool}" ]]; then
        _doctorRow "$(t DOCTOR_CHECK_PORTS_ALLOWED)" skip "$(t DOCTOR_DETAIL_PORTS_UNCHECKED)"
    else
        inUse=$(proxyPortsInUse | sort -u)
        while IFS= read -r entry; do
            [[ -n "${entry}" ]] && ! portAllowedIn "${entry}" "${allowed}"$'\n'"${services}" && missing+=" ${entry}"
        done <<<"${inUse}"
        if [[ -n "${missing}" ]]; then
            _doctorRow "$(t DOCTOR_CHECK_PORTS_ALLOWED)" warn "$(t DOCTOR_DETAIL_PORTS_NOT_ALLOWED "${tool}" "${missing# }")"
        else
            _doctorRow "$(t DOCTOR_CHECK_PORTS_ALLOWED)" pass "${tool}"
        fi
    fi
    allowed=$(printf '%s\n%s\n' "${allowed}" "$(ownMarkedAllowedPorts)" | grep -E '^[0-9]+/(tcp|udp)$' | sort -u)
    sshPorts=$(sshListenPorts)
    while IFS= read -r entry; do
        [[ -n "${entry}" && "${entry}" != "80/tcp" ]] || continue
        grep -qxF "${entry%/*}" <<<"${sshPorts}" && continue
        portListed "${entry%/*}" "$(listeningPorts "${entry#*/}")" || idle+=" ${entry}"
    done <<<"${allowed}"
    if [[ -n "${idle}" ]]; then
        _doctorRow "$(t DOCTOR_CHECK_PORTS_IDLE)" warn "$(t DOCTOR_DETAIL_PORTS_IDLE "${idle# }")"
    else
        _doctorRow "$(t DOCTOR_CHECK_PORTS_IDLE)" pass
    fi
}

# _doctorCheckNginxUpdate → nginx.org 源装的 nginx 不在系统自动安全更新的范围里：按本机现有的软件包索引比已装版本与可装的最新版。
# 索引 7 天没刷新或根本没有时「已是最新」不可信，改报看不出来：这个源的 Release 文件每次 apt update 都换 ctime（内容没变也换）
_doctorCheckNginxUpdate() {
    [[ -f /etc/apt/sources.list.d/nginx.list ]] && command -v apt-cache >/dev/null 2>&1 || return 0
    local policy installed candidate stamp ageDays=
    policy=$(LC_ALL=C apt-cache policy nginx 2>/dev/null)
    installed=$(awk '$1 == "Installed:" {print $2}' <<<"${policy}")
    candidate=$(awk '$1 == "Candidate:" {print $2}' <<<"${policy}")
    if [[ -z "${installed}" || "${installed}" == "(none)" ]]; then
        _doctorRow "$(t DOCTOR_CHECK_NGINX_UPDATE)" skip "$(t DOCTOR_DETAIL_NGINX_NOT_INSTALLED)"
    elif [[ -n "${candidate}" && "${candidate}" != "(none)" ]] && dpkg --compare-versions "${candidate}" gt "${installed}"; then
        _doctorRow "$(t DOCTOR_CHECK_NGINX_UPDATE)" warn "$(t DOCTOR_DETAIL_NGINX_OUTDATED "${installed}" "${candidate}")"
    else
        stamp=$(stat -c %Z /var/lib/apt/lists/nginx.org_*Release 2>/dev/null | sort -n | tail -n 1)
        if [[ "${stamp}" =~ ^[0-9]+$ ]]; then
            ageDays=$((($(date +%s) - stamp) / 86400))
        fi
        if [[ -z "${ageDays}" ]]; then
            _doctorRow "$(t DOCTOR_CHECK_NGINX_UPDATE)" warn "$(t DOCTOR_DETAIL_NGINX_INDEX_MISSING "${installed}")"
        elif [[ ${ageDays} -ge 7 ]]; then
            _doctorRow "$(t DOCTOR_CHECK_NGINX_UPDATE)" warn "$(t DOCTOR_DETAIL_NGINX_INDEX_STALE "${installed}" "${ageDays}")"
        else
            _doctorRow "$(t DOCTOR_CHECK_NGINX_UPDATE)" pass "${installed}"
        fi
    fi
}

# 主入口：仅读取，不修改任何东西。返回值：FAIL>0 时非零，方便脚本化调用。
doctor() {
    _doctor_pass=0
    _doctor_warn=0
    _doctor_fail=0
    _doctor_skip=0

    echoContent skyBlue "\n=============================================================="
    echoContent skyBlue "  $(t DOCTOR_HEADER)"
    echoContent skyBlue "=============================================================="

    _doctorCheckSystem
    _doctorCheckInstall
    _doctorCheckCore
    _doctorCheckConfig
    _doctorCheckNetwork
    _doctorCheckCert
    _doctorCheckSecurity
    _doctorCheckNginxUpdate
    _doctorCheckFirewall

    echoContent skyBlue "\n=============================================================="
    echoContent green "  $(t DOCTOR_SUMMARY): $(t DOCTOR_STATUS_PASS)=${_doctor_pass}  $(t DOCTOR_STATUS_WARN)=${_doctor_warn}  $(t DOCTOR_STATUS_FAIL)=${_doctor_fail}  $(t DOCTOR_STATUS_SKIP)=${_doctor_skip}"
    echoContent yellow "  $(t DOCTOR_FOOTER_HINT)"
    echoContent skyBlue "=============================================================="

    if [[ "${_doctor_fail}" -gt 0 ]]; then
        return 1
    fi
    return 0
}

# 主菜单
menu() {
    cd "$HOME" || exit
    if isDryRun; then
        echoContent yellow "\n$(t DRY_RUN_BANNER)"
    else
        ensureSubscribeConfCurrent
        ensureBlogSitePersonalized
    fi
    echoContent red "\n=============================================================="
    echoContent green "$(t MENU_AUTHOR): Lynthar"

    # 显示版本号，并在后台检查更新
    local versionDisplay="${SCRIPT_VERSION}"
    if [[ -n "${LATEST_VERSION}" ]] && compareVersions "${SCRIPT_VERSION}" "${LATEST_VERSION}"; then
        versionDisplay="${SCRIPT_VERSION} -> ${LATEST_VERSION} [有更新/Update Available]"
        echoContent yellow "$(t MENU_VERSION): ${versionDisplay}"
    else
        echoContent green "$(t MENU_VERSION): ${versionDisplay}"
    fi

    echoContent green "$(t MENU_GITHUB): https://github.com/Lynthar/Proxy-agent"
    echoContent green "$(t MENU_DESC): $(t MENU_TITLE)"
    showInstallStatus
    checkWgetShowProgress
    if [[ -n "${coreKind}" ]]; then
        echoContent yellow "1.$(t MENU_REINSTALL)"
    else
        echoContent yellow "1.$(t MENU_INSTALL)"
    fi

    echoContent yellow "2.$(t MENU_COMBO_INSTALL)"
    echoContent yellow "3.$(t MENU_CHAIN_PROXY)"
    echoContent yellow "4.$(t MENU_HYSTERIA2)"
    echoContent yellow "5.$(t MENU_REALITY)"
    echoContent yellow "6.$(t MENU_TUIC)"
    echoContent yellow "10.$(t MENU_XHTTP_TLS)"

    echoContent skyBlue "-------------------------$(t MENU_TOOL_MGMT)-----------------------------"
    echoContent yellow "7.$(t MENU_USER)"
    echoContent yellow "8.$(t MENU_DISGUISE)"
    echoContent yellow "9.$(t MENU_CERT)"
    echoContent yellow "12.$(t MENU_ADD_PORT)"
    echoContent skyBlue "-------------------------$(t MENU_VERSION_MGMT)-----------------------------"
    echoContent yellow "16.$(t MENU_CORE)"
    echoContent yellow "17.$(t MENU_UPDATE_SCRIPT)"
    echoContent yellow "18.$(t MENU_BBR)"
    echoContent yellow "19.$(t MENU_REALITY_QUICK)"
    echoContent skyBlue "-------------------------$(t MENU_SCRIPT_MGMT)-----------------------------"
    echoContent yellow "20.$(t MENU_UNINSTALL)"
    echoContent yellow "21.切换语言 / Switch Language"
    echoContent yellow "22.$(t MENU_SCRIPT_VERSION)"
    echoContent yellow "23.$(t MENU_DOCTOR)"
    echoContent yellow "24.$(t MENU_TOPO)"
    echoContent red "=============================================================="
    # dry-run 下不建目录树、不装 pasly 别名——mkdirTools/aliasInstall 都是真实写盘
    if ! isDryRun; then
        mkdirTools
        aliasInstall
        subscribeRebuildAfterUpgrade
    fi
    read -r -p "$(t PROMPT_SELECT):" selectInstallType
    case ${selectInstallType} in
    1)
        selectCoreInstall
        ;;
    2)
        selectCoreInstall
        ;;
    3)
        chainProxyMenu
        ;;
    4)
        manageHysteria
        ;;
    5)
        manageReality 1
        ;;
    6)
        manageTuic
        ;;
    10)
        manageXhttpTls
        ;;
    7)
        manageAccount 1
        ;;
    8)
        updateNginxBlog 1
        ;;
    9)
        renewalTLS 1
        ;;
    12)
        addCorePort 1
        ;;
    16)
        coreVersionManageMenu 1
        ;;
    17)
        updateV2RayAgent 1
        ;;
    18)
        bbrInstall
        ;;
    19)
        selectRealityCoreInstall
        ;;
    20)
        unInstall 1
        ;;
    21)
        switchLanguage
        ;;
    22)
        scriptVersionMenu
        ;;
    23)
        doctor
        ;;
    24)
        topoCommand
        ;;
    esac
}

# ============================================================================
# 路由总览（pasly topo / 菜单 24）：只读。把生效配置采成模型交给 lib/topo.sh 渲染，不写配置、不重启服务
# ============================================================================

# topoInbounds → [{id, tag, name, sub, users}]：两个目录里带用户的入站。users 只留账号名，协议后缀去掉
topoInbounds() {
    local out='[]' pair dir core id file usersPath nameField network port sub users tag fallbackPort=
    fallbackPort=$(jq -r '.inbounds[0].port // empty' "${XRAY_CONF_DIR}/$(getProtocolConfigFileName 0)" 2>/dev/null)
    for pair in "${XRAY_CONF_DIR}/:1" "${SINGBOX_FRAGMENT_DIR}/:2"; do
        dir=${pair%:*}
        core=${pair##*:}
        [[ -d "${dir}" ]] || continue
        for id in $(scanInstalledProtocols "${dir}" | tr ',' ' '); do
            file=$(getProtocolConfigPath "${id}" "${dir}") || continue
            usersPath=$(getProtocolUsersPath "${core}" "${id}") || continue
            nameField=$(getProtocolNameField "${core}" "${id}") || continue
            network=$(getProtocolListenNetwork "${id}") || network=tcp
            [[ "${network}" == "both" ]] && network="tcp/udp"
            if [[ "${core}" == "2" && "${id}" == "11" ]]; then
                port=$(grep 'listen' <"${nginxConfigPath}sing_box_VMess_HTTPUpgrade.conf" 2>/dev/null | awk 'NR == 1 { gsub(/;/, ""); print $2 }')
            else
                port=$(jq -r '[.inbounds[]? | select((.listen // "") | startswith("127.") | not) | (.port // .listen_port // empty)] | first // empty' "${file}" 2>/dev/null)
            fi
            if [[ -n "${port}" ]]; then
                sub="${network} :${port}"
            else
                sub=$(t TOPO_SUB_FALLBACK "${network}" "${fallbackPort:-?}")
            fi
            [[ "${coreKind}" == "1" && "${core}" == "2" ]] && sub+=" · $(t TOPO_SUB_SIDECAR)"
            users=$(jq -c --arg f "${nameField}" "(${usersPath} // []) | map(.[\$f] // empty | tostring | sub(\"-[^-]*\$\"; \"\")) | unique" "${file}" 2>/dev/null) || users='[]'
            tag=$(jq -r '.inbounds[0].tag // ""' "${file}" 2>/dev/null)
            out=$(jq -c --argjson id "${id}" --arg tag "${tag}" --arg name "$(getProtocolDisplayName "${id}")" --arg sub "${sub}" --argjson users "${users:-[]}" \
                '. + [{id: $id, tag: $tag, name: $name, sub: $sub, users: $users}]' <<<"${out}") || return 1
        done
    done
    printf '%s\n' "${out}"
}

# topoDirectExit → 本机直连的出口节点：本机有路由、直连出站又没限定地址族的公网地址，双栈两个都标。getPublicIP 要带地址族：
# 不带时 Reality 目标是本机域名就返回域名。rawHost / rawHost2 是原始地址，打码在 topoFinalize 统一做
topoDirectExit() {
    local only= v4= v6=
    if [[ "${coreKind}" == "1" ]]; then
        only=$(jq -r 'first(.outbounds[]? | select(.tag == "z_direct_outbound") | .settings.domainStrategy) // ""' "${XRAY_CONF_DIR}/z_direct_outbound.json" 2>/dev/null)
    else
        only=$(jq -r 'first(.outbounds[]? | select(.tag == "direct") | (.domain_resolver.strategy? // .domain_strategy)) // ""' "${SINGBOX_MERGED_CONFIG}" 2>/dev/null)
    fi
    case "${only}" in
        ForceIPv4 | UseIPv4 | ipv4_only) only=4 ;;
        ForceIPv6 | UseIPv6 | ipv6_only) only=6 ;;
        *) only= ;;
    esac
    [[ "${only}" != 6 ]] && hostHasRouteTo 192.33.4.12 && v4=$(getPublicIP 4 2>/dev/null)
    [[ "${only}" != 4 ]] && hostHasRouteTo 2001:500:2::c && v6=$(getPublicIP 6 2>/dev/null)
    jq -cn --arg name "$(t TOPO_EXIT_DIRECT)" --arg kind "$(t TOPO_KIND_LOCAL)" --arg v4 "${v4}" --arg v6 "${v6}" \
        '{key: "direct", name: $name, kind: $kind, rawHost: (if $v4 != "" then $v4 else $v6 end), port: ""}
         + (if $v4 != "" and $v6 != "" then {rawHost2: $v6} else {} end)'
}

# topoRoutingPlain → 没接链式：全部流量本机直连
topoRoutingPlain() {
    jq -cn --argjson d "$(topoDirectExit)" --arg w "$(t TOPO_FLOW_DEFAULT)" '{exits: [$d], flows: [{exit: $d.key, when: $w}], pins: {}, inboundExits: [], issues: []}'
}

# topoRoutingMulti → 多链路。只取画图要的字段：状态文件里 password 和 ip、port 并排，整块转储就把密钥写进页面了
topoRoutingMulti() {
    local state name file hops='{}' missing='[]' rules='[]' type value chain v4="" v6=""
    state=$(jq -c '{chains: [.chains[]? | {name, ip, port, source, external_type, family, server}], rules: [.rules[]? | {type, value, chain}], default_chain, accounts: (.accounts // {})}' "${CHAIN_MULTI_INFO}") || return 1
    if jq -e 'any(.chains[]; .source == "local" and .family != "ipv6")' <<<"${state}" >/dev/null; then
        v4=$(getPublicIP 4 2>/dev/null)
    fi
    if jq -e 'any(.chains[]; .source == "local" and .family == "ipv6")' <<<"${state}" >/dev/null; then
        v6=$(getPublicIP 6 2>/dev/null)
    fi
    while IFS= read -r name; do
        [[ -n "${name}" ]] || continue
        file="${SINGBOX_FRAGMENT_DIR}/chain_outbound_${name}.json"
        if [[ -f "${file}" ]]; then
            hops=$(jq -c --arg n "${name}" --argjson o "$(jq -c '{count: ([.outbounds[]?] | length), server: .outbounds[0].server, port: .outbounds[0].server_port}' "${file}" 2>/dev/null || echo '{}')" '. + {($n): $o}' <<<"${hops}")
        else
            missing=$(jq -c --arg n "${name}" '. + [$n]' <<<"${missing}")
        fi
    done < <(jq -r '.chains[].name' <<<"${state}")
    # 自定义域名规则的 value 是逗号分隔的域名，线上写域名本身（和不接链式的 Xray 分流同一个写法），其余类型写规则名
    while IFS=$'\t' read -r type value chain; do
        [[ -n "${chain}" ]] || continue
        rules=$(jq -c --arg c "${chain}" --arg type "${type}" --arg v "${value}" --arg w "$(chainRuleLabel "${type}" "${value}")" \
            '. + [{exit: $c, items: (if $type == "custom" or $type == "geosite" then ($v | split(",") | map(sub("^\\s+"; "") | sub("\\s+$"; "")) | map(select(. != ""))
                                          | if $type == "geosite" then map("geosite:" + .) else . end) else [] end
                                      | if length > 0 then . else [$w] end)}]' <<<"${rules}")
    done < <(jq -r '.rules[] | [.type, (.value | tostring), .chain] | @tsv' <<<"${state}")
    jq -c --argjson direct "$(topoDirectExit)" --argjson hops "${hops}" --argjson missing "${missing}" --argjson rules "${rules}" --arg v4 "${v4}" --arg v6 "${v6}" \
        --arg localKind "$(t TOPO_KIND_LOCAL)" --arg dnsKind "$(t CHAIN_EXIT_DNS)" --arg sniKind "$(t CHAIN_EXIT_SNI)" \
        --arg chainKind "$(t TOPO_KIND_CHAIN)" --arg relayNote "$(t TOPO_NOTE_RELAYS)" --arg badNote "$(t TOPO_NOTE_NOT_APPLIED)" --arg badIssue "$(t TOPO_ISSUE_MISSING_CHAIN)" \
        --arg badPin "$(t TOPO_ISSUE_PIN_MISSING)" --arg more "$(t TOPO_FLOW_MORE)" --arg w "$(t TOPO_FLOW_DEFAULT)" '
        (.default_chain // "direct") as $dflt
        | ([.chains[].name] + ["direct"]) as $known
        | {
            exits: ([$direct] + [.chains[] | . as $c
                | ($hops[$c.name] // {}) as $h
                | (if .source == "warp" or .source == "local" then (if .family == "ipv6" then " IPv6" else " IPv4" end) else "" end) as $fam
                | {key: .name, kind: (if .source == "external" then (.external_type // "") elif .source == "warp" then "WARP" + $fam
                                      elif .source == "local" then $localKind + $fam elif .source == "dns" then $dnsKind elif .source == "sni" then $sniKind else $chainKind end),
                   port: (if .source == "warp" or .source == "local" then "" else ($h.port // .port // "") end)}
                  + (if .source == "warp" then {host: "Cloudflare"} elif .source == "local" then {rawHost: (if .family == "ipv6" then $v6 else $v4 end)}
                     else {rawHost: ($h.server // .server // .ip // "")} end)
                  + (if .source == "external" then {rawName: .name} else {name: .name} end)
                  + (if ($missing | index($c.name)) != null then {bad: true, note: $badNote}
                     elif ($h.count // 1) > 1 then {note: ($relayNote | sub("%s"; ($h.count | tostring)))} else {} end)]),
            flows: (($rules | map(select(.exit != $dflt)) | group_by(.exit)
                     | map((map(.items) | add) as $it | ($it | length) as $c
                           | {exit: .[0].exit, when: ($it[0] + (if $c > 1 then ($more | sub("%s"; ($c | tostring))) else "" end))}))
                    + [{exit: $dflt, when: $w}]),
            pins: .accounts,
            inboundExits: [],
            issues: (($missing | map(. as $n | $badIssue | sub("%s"; $n)))
                     + ([.accounts | to_entries[] | .key as $k | .value as $v | select(($known | index($v)) == null) | ($badPin | sub("%s"; $k) | sub("%s"; $v))]))
          }' <<<"${state}"
}

# topoRouting → {exits, flows, pins, inboundExits, issues, extraInbounds}。本机当链式出口或中继时，多一个收别的机器流量的入站
topoRouting() {
    local base extra='{"extraInbounds":[],"extraExits":[],"inboundExits":[]}' port chainKind
    if [[ -f "${CHAIN_MULTI_INFO}" ]]; then
        base=$(topoRoutingMulti) || return 1
    else
        base=$(topoRoutingPlain) || return 1
    fi
    chainKind=$(t TOPO_KIND_CHAIN)
    if [[ -f "${CHAIN_RELAY_INFO}" ]]; then
        extra=$(jq -c --arg in "$(t TOPO_CHAIN_INBOUND)" --arg when "$(t TOPO_WHEN_FROM_ENTRY)" --arg name "$(t TOPO_EXIT_NEXT_HOP)" --arg kind "${chainKind}" --arg relayNote "$(t TOPO_NOTE_RELAYS)" '
            ([(.downstream_hops // [])[] | {ip, port}]) as $hops
            | {extraInbounds: [{id: "chain", chain: true, tag: "", name: $in, sub: "tcp :\(.port // "?")", users: []}],
               extraExits: [{key: "next", name: $name, kind: $kind, rawHost: ($hops[0].ip // ""), port: ($hops[0].port // "")}
                            + (if ($hops | length) > 1 then {note: ($relayNote | sub("%s"; ($hops | length | tostring)))} else {} end)],
               inboundExits: [{inbound: "chain", exit: "next", when: $when}]}' "${CHAIN_RELAY_INFO}") || return 1
    elif [[ -f "${CHAIN_EXIT_INFO}" ]]; then
        port=$(jq -r '.port // "?"' "${CHAIN_EXIT_INFO}" 2>/dev/null)
        # 出口机有自己的出口表时，经链路进来的流量走同一张规则表：每条分流一根线，只有默认出口时一根线标「来自入口」
        extra=$(jq -c --arg in "$(t TOPO_CHAIN_INBOUND)" --arg when "$(t TOPO_WHEN_FROM_ENTRY)" --arg sub "tcp :${port}" \
            --argjson multi "$([[ -f "${CHAIN_MULTI_INFO}" ]] && echo true || echo false)" '
            .flows as $f
            | {extraInbounds: [{id: "chain", chain: true, tag: "", name: $in, sub: $sub, users: []}], extraExits: [],
               inboundExits: (if ($multi | not) then [{inbound: "chain", exit: "direct", when: $when}]
                              elif ($f | length) == 1 then [{inbound: "chain", exit: $f[0].exit, when: $when}]
                              else [$f[] | {inbound: "chain", exit, when}] end)}' <<<"${base}") || return 1
    fi
    jq -c --argjson e "${extra}" --argjson d "$(topoDirectExit)" '
        .extraInbounds = $e.extraInbounds
        | .exits = (.exits + $e.extraExits)
        | .inboundExits = (.inboundExits + $e.inboundExits)
        | if ([.inboundExits[].exit] | index("direct")) != null and ([.exits[].key] | index("direct")) == null then .exits = [$d] + .exits else . end' <<<"${base}"
}

# topoCoreStart PID → 进程启动的 epoch 秒。/proc/PID 目录的 mtime 是 inode 建立的时间，不是进程启动时间，所以从 stat 算
topoCoreStart() {
    local ticks btime
    ticks=$(sed 's/^.*) //' "/proc/$1/stat" 2>/dev/null | awk '{ print $20 }')
    btime=$(awk '$1 == "btime" { print $2 }' /proc/stat 2>/dev/null)
    [[ -n "${ticks}" && -n "${btime}" ]] && printf '%s\n' "$((btime + ticks / 100))"
}

# topoIssues → 生效配置和磁盘、状态文件对不上的地方（JSON 字符串数组）：内核没在跑、配置比进程新、members.json 还没应用
topoIssues() {
    local issues='[]' pid start newest state
    if [[ "${coreKind}" == "1" ]]; then
        pid=$(xrayDaemonPid | head -n 1)
        if [[ -z "${pid}" ]]; then
            issues=$(jq -c --arg s "$(t TOPO_ISSUE_NOT_RUNNING Xray)" '. + [$s]' <<<"${issues}")
        else
            start=$(topoCoreStart "${pid}")
            newest=$(stat -c %Y "${XRAY_CONF_DIR}"/*.json 2>/dev/null | sort -n | tail -n 1)
            if [[ -n "${start}" && -n "${newest}" && "${newest}" -gt "$((start + 2))" ]]; then
                issues=$(jq -c --arg s "$(t TOPO_ISSUE_STALE Xray)" '. + [$s]' <<<"${issues}")
            fi
        fi
    fi
    if [[ "${coreKind}" == "2" ]] || singBoxFragmentsHaveInbounds; then
        pid=$(singBoxDaemonPid | head -n 1)
        if [[ -z "${pid}" ]]; then
            issues=$(jq -c --arg s "$(t TOPO_ISSUE_NOT_RUNNING sing-box)" '. + [$s]' <<<"${issues}")
        else
            start=$(topoCoreStart "${pid}")
            newest=$(stat -c %Y "${SINGBOX_MERGED_CONFIG}" 2>/dev/null)
            if [[ -n "${start}" && -n "${newest}" && "${newest}" -gt "$((start + 2))" ]]; then
                issues=$(jq -c --arg s "$(t TOPO_ISSUE_STALE sing-box)" '. + [$s]' <<<"${issues}")
            fi
        fi
    fi
    if carpoolEnabled 2>/dev/null && [[ -f "${CARPOOL_MEMBERS_FILE}" ]]; then
        state=$(carpoolReadState)
        if ! jq -e --argjson s "${state}" '(.members // {} | keys) == ($s.members | keys)' "${CARPOOL_MEMBERS_FILE}" >/dev/null 2>&1; then
            issues=$(jq -c --arg s "$(t TOPO_ISSUE_MEMBERS_PENDING)" '. + [$s]' <<<"${issues}")
        fi
    fi
    printf '%s\n' "${issues}"
}

# topoCoresText → 页头的内核与版本
topoCoresText() {
    local xray sing
    [[ "${coreKind}" == "1" ]] && xray="Xray $("${XRAY_BIN}" version 2>/dev/null | awk 'NR == 1 { print $2 }')"
    if [[ -x "${SINGBOX_BIN}" ]] && { [[ "${coreKind}" == "2" ]] || singBoxFragmentsHaveInbounds; }; then
        sing="sing-box $("${SINGBOX_BIN}" version 2>/dev/null | awk 'NR == 1 { print $NF }')"
    fi
    printf '%s\n' "${xray:-}${xray:+${sing:+ + }}${sing:-}"
}

# topoCollect FULL → 渲染用的模型。FULL 为 true 时出口地址不打码
topoCollect() {
    local full=$1 inbounds routing state='null' labels accounts issues lang=en maskNote hostName= stamp zone
    [[ "${CURRENT_LANG:-}" == "zh_CN" ]] && lang=zh-CN
    inbounds=$(topoInbounds) || return 1
    routing=$(topoRouting) || return 1
    if carpoolEnabled 2>/dev/null; then
        state=$(carpoolReadState) || state='null'
    fi
    labels=$(jq -cn --arg title "$(t TOPO_TITLE)" --arg colInbound "$(t TOPO_COL_INBOUND)" --arg colAccount "$(t TOPO_COL_ACCOUNT)" --arg colExit "$(t TOPO_COL_EXIT)" \
        --arg allProtocols "$(t TOPO_ALL_PROTOCOLS)" --arg followDefault "$(t TOPO_FOLLOW_DEFAULT)" --arg pinned "$(t TOPO_PINNED)" --arg pinnedN "$(t TOPO_PINNED_N)" \
        --arg issuesTitle "$(t TOPO_ISSUES_TITLE)" --arg footnote "$(t TOPO_FOOTNOTE)" --arg foreign "$(t TOPO_ACCOUNT_FOREIGN)" \
        --arg expire "$(t TOPO_ACCOUNT_EXPIRE)" --arg disabled "$(t TOPO_ACCOUNT_DISABLED)" --arg reasonQuota "$(t TOPO_REASON_QUOTA)" --arg reasonExpired "$(t TOPO_REASON_EXPIRED)" --arg reasonManual "$(t TOPO_REASON_MANUAL)" \
        --arg followDefaultPinned "$(t TOPO_FOLLOW_DEFAULT_PINNED)" --arg people "$(t TOPO_PEOPLE)" --arg listSep "$(t TOPO_LIST_SEP)" --arg onlyProtocols "$(t TOPO_ONLY_PROTOCOLS)" \
        --arg externalMasked "$(t TOPO_EXTERNAL_MASKED)" --arg legendBundle "$(t TOPO_LEGEND_BUNDLE)" --arg legendOnly "$(t TOPO_LEGEND_ONLY)" --arg legendRoute "$(t TOPO_LEGEND_ROUTE)" \
        --arg legendInbound "$(t TOPO_LEGEND_INBOUND)" --arg legendHot "$(t TOPO_LEGEND_HOT)" --arg legendBad "$(t TOPO_LEGEND_BAD)" --arg legendOff "$(t TOPO_LEGEND_OFF)" \
        --arg tableTitle "$(t TOPO_TABLE_TITLE)" --arg tableProtocols "$(t TOPO_TABLE_COL_PROTOCOLS)" --arg tableUsage "$(t TOPO_TABLE_COL_USAGE)" --arg tableAll "$(t TOPO_TABLE_ALL_PROTOCOLS)" \
        --arg tablePinned "$(t TOPO_TABLE_PINNED)" --arg tablePinnedDefault "$(t TOPO_TABLE_PINNED_DEFAULT)" --arg tableFollow "$(t TOPO_TABLE_FOLLOW)" \
        --arg tableFollowRules "$(t TOPO_TABLE_FOLLOW_RULES)" --arg tableRules "$(t TOPO_TABLE_RULES)" \
        '$ARGS.named')
    accounts=$(topoAccounts "$(jq -c --argjson r "${routing}" '. + $r.extraInbounds' <<<"${inbounds}")" "${state}" "$(jq -c '.pins' <<<"${routing}")" "${labels}") || return 1
    issues=$(topoIssues)
    # 各机按自己的时区写，比两台机器的页面时要看得出差几个小时
    stamp=$(date '+%F %H:%M %z')
    zone=${stamp##* }
    if [[ "${full}" == "true" ]]; then
        maskNote=""
        hostName=$(hostname 2>/dev/null)
    else
        maskNote=$(t TOPO_MASK_NOTE)
    fi
    topoFinalize "$(jq -cn --argjson in "${inbounds}" --argjson r "${routing}" --argjson acc "${accounts}" --argjson issues "${issues}" --argjson labels "${labels}" \
        --arg lang "${lang}" --arg host "${hostName}" --arg cores "$(topoCoresText)" --arg generated "${stamp% *} UTC${zone:0:3}:${zone:3:2}" --arg maskNote "${maskNote}" --arg all "$(t TOPO_FLOW_ALL)" --arg dfltText "$(t TOPO_FLOW_DEFAULT)" '
        {lang: $lang, host: $host, cores: $cores, generated: $generated, maskNote: $maskNote, labels: $labels,
         inbounds: (($in + $r.extraInbounds) | map(del(.users, .tag))),
         accounts: $acc, exits: $r.exits, inboundExits: $r.inboundExits,
         flows: (if ($r.flows | length) == 1 and $r.flows[0].when == $dfltText then [$r.flows[0] + {when: $all}] else $r.flows end),
         issues: ($r.issues + $issues)}')" "${full}"
}

# topoSshTarget → 隧道命令里的「-p 端口 用户@地址」，照这次登录抄。sudo、su 清掉了 SSH_CONNECTION 就往上找登录 shell 的环境；
# 地址是内网的（1:1 NAT 后面，比如 Azure）换成公网地址，查不到就写 <server>
topoSshTarget() {
    local conn=${SSH_CONNECTION:-} user=${SUDO_USER:-$(id -un)} pid=$$ i env host port
    for ((i = 0; i < 16 && ${#conn} == 0; i++)); do
        pid=$(sed 's/^.*) //' "/proc/${pid}/stat" 2>/dev/null | awk '{ print $2 }')
        [[ "${pid}" =~ ^[0-9]+$ ]] && ((pid > 1)) || break
        env=$(tr '\0' '\n' <"/proc/${pid}/environ" 2>/dev/null)
        conn=$(sed -n 's/^SSH_CONNECTION=//p' <<<"${env}")
        if [[ -n "${conn}" ]]; then
            user=$(sed -n 's/^USER=//p' <<<"${env}")
            user=${user:-${SUDO_USER:-$(id -un)}}
        fi
    done
    if [[ -z "${conn}" ]]; then
        printf '%s@<server>\n' "${user}"
        return 0
    fi
    host=$(awk '{ print $3 }' <<<"${conn}")
    port=$(awk '{ print $4 }' <<<"${conn}")
    if [[ "${host,,}" =~ ^(10\.|127\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.|100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\.|f[cd]|fe[89ab]) ]]; then
        host=$(getPublicIP 4 2>/dev/null)
    fi
    printf -- '-p %s %s@%s\n' "${port}" "${user}" "${host:-<server>}"
}

# topoServe PAGE_FILE → 只在 127.0.0.1 上提供这一个页面，前台跑，回车或 Ctrl+C 就撤。不走 nginx：不用动线上配置和重载。
# 端口在桥端口段里，两边内核早就按端口封了，成员写成解析到 127.0.0.1 的域名也连不到，开页面不用重启内核
topoServe() {
    local page=$1 dir=$2 handler pid sshPart
    if listeningPorts tcp | grep -x "${TOPO_PAGE_PORT}" >/dev/null; then
        echoContent red " ---> $(t TOPO_PORT_BUSY "${TOPO_PAGE_PORT}")"
        return 1
    fi
    handler="${dir}/handler.sh"
    # Host 只认回环：防 DNS 重绑定，不然恶意网页能让车主的浏览器把这一页读走
    cat <<'EOF' >"${handler}"
page=$1
port=$2
IFS= read -r -t 5 request || exit 0
host=
while IFS= read -r -t 5 line; do
    line=${line%$'\r'}
    [[ -z "${line}" ]] && break
    case "${line,,}" in
        host:*) host=${line#*:}; host=${host# } ;;
    esac
done
reply() { printf 'HTTP/1.0 %s\r\nContent-Length: 0\r\nConnection: close\r\n\r\n' "$1"; exit 0; }
[[ "${host}" == "127.0.0.1:${port}" || "${host}" == "localhost:${port}" ]] || reply "403 Forbidden"
[[ "${request}" == "GET / HTTP/"* ]] || reply "404 Not Found"
printf 'HTTP/1.0 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: %s\r\nCache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\nReferrer-Policy: no-referrer\r\nContent-Security-Policy: default-src '"'"'none'"'"'; style-src '"'"'unsafe-inline'"'"'; base-uri '"'"'none'"'"'; form-action '"'"'none'"'"'; frame-ancestors '"'"'none'"'"'\r\nConnection: close\r\n\r\n' "$(wc -c <"${page}")"
cat "${page}"
EOF
    socat "TCP-LISTEN:${TOPO_PAGE_PORT},bind=127.0.0.1,reuseaddr,fork" "EXEC:bash ${handler} ${page} ${TOPO_PAGE_PORT}" 2>/dev/null &
    pid=$!
    trap 'kill "${pid}" 2>/dev/null; rm -rf "${dir}"; trap - INT TERM; echo; exit 0' INT TERM
    sleep 0.5
    if ! kill -0 "${pid}" 2>/dev/null; then
        echoContent red " ---> $(t TOPO_SERVE_FAILED "${TOPO_PAGE_PORT}")"
        trap - INT TERM
        return 1
    fi
    sshPart=$(topoSshTarget)
    echoContent green "\n ---> $(t TOPO_SERVE_READY)"
    echoContent yellow "  1. $(t TOPO_SERVE_STEP_TUNNEL)"
    echoContent skyBlue "     ssh -N -L ${TOPO_PAGE_PORT}:127.0.0.1:${TOPO_PAGE_PORT} ${sshPart}"
    echoContent yellow "  2. $(t TOPO_SERVE_STEP_OPEN)"
    echoContent skyBlue "     http://127.0.0.1:${TOPO_PAGE_PORT}/"
    read -r -p "$(t TOPO_SERVE_WAIT)" _ || true
    kill "${pid}" 2>/dev/null
    wait "${pid}" 2>/dev/null
    trap - INT TERM
    return 0
}

# topoCommand [--full] [--out FILE] → 生成路由总览。给了 FILE 就写文件，否则开一个只听回环的页面等隧道连。页面只读
topoCommand() {
    local full=false out= model html dir
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --full) full=true ;;
            --out)
                out=${2:-}
                [[ -n "${out}" ]] || { echoContent red " ---> $(t TOPO_USAGE)"; return 1; }
                shift
                ;;
            *)
                echoContent red " ---> $(t TOPO_USAGE)"
                return 1
                ;;
        esac
        shift
    done
    readInstallType
    if [[ -z "${coreKind}" ]]; then
        echoContent red " ---> $(t TOPO_NOT_INSTALLED)"
        return 1
    fi
    if ! model=$(topoCollect "${full}") || ! html=$(topoRenderHtml "${model}") || [[ -z "${html}" ]]; then
        echoContent red " ---> $(t TOPO_RENDER_FAILED)"
        return 1
    fi
    if [[ -n "${out}" ]]; then
        # 这些目录都被 nginx 对外提供，写进去就是公网可取
        case "$(cd "$(dirname "${out}")" 2>/dev/null && pwd)/" in
            "${SUBSCRIBE_DIR%/}/"* | "${nginxStaticPath%/}/"*)
                echoContent red " ---> $(t TOPO_OUT_PUBLIC_DIR "${out}")"
                return 1
                ;;
        esac
        if ! (umask 077 && printf '%s\n' "${html}" >"${out}") || ! chmod 600 "${out}"; then
            echoContent red " ---> $(t TOPO_OUT_WRITE_FAILED "${out}")"
            return 1
        fi
        echoContent green " ---> $(t TOPO_OUT_DONE "${out}")"
        return 0
    fi
    dir=$(mktemp -d) || return 1
    printf '%s\n' "${html}" >"${dir}/index.html"
    topoServe "${dir}/index.html" "${dir}"
    local rc=$?
    rm -rf "${dir}"
    return "${rc}"
}

# source 提供函数和布局常量；调用方在独立 Bash 子进程里显式 initVar 并设置生成参数。
[[ "${BASH_SOURCE[0]}" == "$0" ]] || return 0

# 不认识的参数报用法、退出 2：落进菜单的话，cron 里写错的入口名什么都不做也不报错。--dry-run 后面不接别的
case "${1:-}" in
    "" | doctor | topo | RenewTLS | UpdateGeo | UpdateMainland | CarpoolTick | CarpoolApply | CarpoolCollect) ;;
    --dry-run | -n)
        if [[ $# -gt 1 ]]; then
            echoContent red " ---> $(t USAGE_UNKNOWN_COMMAND "$*")"
            exit 2
        fi
        ;;
    *)
        echoContent red " ---> $(t USAGE_UNKNOWN_COMMAND "$1")"
        exit 2
        ;;
esac

_load_version
initVar "${1:-}"
# 只读入口、定时任务和服务停止钩子不能在初始化期就退出：doctor 要报告的正是 SELinux；定时任务退出的话，setenforce 0 装完、
# 重启回到 Enforcing 的机器证书到期也续不上，停止钩子退出则丢用量。root 的 cron 跑在 unconfined_t，这些路径在 Enforcing 下真跑过、没有拒绝
case "${1:-}" in
    doctor | topo | RenewTLS | UpdateGeo | UpdateMainland | CarpoolTick | CarpoolCollect)
        PROXY_AGENT_SELINUX_NONFATAL=1
        ;;
esac
checkSystem
checkCPUVendor

if [[ -z "${1:-}" ]] && ! isDryRun; then
    coreUpgradeRecover
fi
readInstallType
readInstallProtocolType
readConfigHostPathUUID
readCustomPort
readSingBoxConfig

# ============================================================================
# 顶层入口分发（doctor / --dry-run / 菜单）：必须在所有函数定义之后、menu 调用之前
# ============================================================================
case "${1:-}" in
    doctor)
        doctor
        exit $?
        ;;
    # 服务单元的停止钩子：关机途中网络可能已断，不能等下面的更新检查超时
    CarpoolCollect)
        carpoolCollectBeforeStop
        exit 0
        ;;
    # 只读，要读 600 的配置，所以要 root；开着页面时不走菜单，也不查更新
    topo)
        checkRoot
        shift
        topoCommand "$@"
        exit $?
        ;;
    --dry-run|-n)
        export DRY_RUN=1
        shift
        ;;
esac

# root 权限校验：doctor（只读诊断允许非 root）与 CarpoolCollect 上面已 exit，其余路径（含 --dry-run）
# 都会落到这里。脚本随后大量写 /etc、systemd、防火墙，非 root 必然中途失败，这里统一拦截。
checkRoot

# 旧版放在伪装站目录里的标记文件挪进安装根（定时任务进来也挪，升级后不用等人进菜单）
isDryRun || blogSiteTemplate >/dev/null 2>&1
cronFunction
# 定时任务在上一步已经退出：更新检查只给菜单头用，GitHub 不通时每 5 分钟的 tick 不必等它
checkForUpdates 2>/dev/null
isDryRun || mainlandBlockRecover
chainEntryMigrated=false
legacyRoutingCleared=false
if ! isDryRun && migrateChainEntryState && legacyRoutingClear && [[ "${chainEntryMigrated}" == "true" || "${legacyRoutingCleared}" == "true" ]]; then
    reloadCore
fi
offerCoreRestart
portsAtStart=$(proxyPortsInUse)
menu
