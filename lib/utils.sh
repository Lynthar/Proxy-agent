#!/usr/bin/env bash
# ============================================================================
# utils.sh - 纯工具函数（无副作用，不写全局变量；末尾的退出守卫栈除外）
# ============================================================================

# 防止重复加载
[[ -n "${_UTILS_LOADED:-}" ]] && return 0
readonly _UTILS_LOADED=1

# ============================================================================
# 颜色输出函数
# ============================================================================

# 彩色输出。red 是错误通道：打印后返回 1，让「打了错误」等于「失败」，调用方可以
# `echoContent red …` 收尾或 `fn || …` 直接把失败传上去；其余颜色返回 0。
# 用法: echoContent red "错误信息" / echoContent green "成功信息"
echoContent() {
    local color="$1"
    local content="$2"

    case "${color}" in
        red)
            echo -e "\033[31m${content}\033[0m"
            return 1
            ;;
        green)
            echo -e "\033[32m${content}\033[0m"
            ;;
        yellow)
            echo -e "\033[33m${content}\033[0m"
            ;;
        blue)
            echo -e "\033[34m${content}\033[0m"
            ;;
        purple)
            echo -e "\033[35m${content}\033[0m"
            ;;
        skyBlue)
            # 粗体青（[1;36m）与历史 inline 版本一致；视觉上比普通青更突出，
            # 适合标题/分隔符。改这个会让全脚本所有 skyBlue 输出加粗。
            echo -e "\033[1;36m${content}\033[0m"
            ;;
        white)
            echo -e "\033[37m${content}\033[0m"
            ;;
        *)
            echo -e "${content}"
            ;;
    esac
}

# ============================================================================
# 字符串处理函数
# ============================================================================

# stripAnsi TEXT → 去掉 ANSI 控制序列
# 终止符按 [a-zA-Z] 宽匹配（不止 m/J/K），cursor 移动等序列同样要清掉——
# install.sh 用它洗用户粘贴的凭据。
stripAnsi() {
    echo -e "$@" | sed 's/\x1B\[[0-9;]*[a-zA-Z]//g'
}

# 去除字符串首尾空格
# 用法: trimmed=$(trim "  hello  ")
trim() {
    local str="$1"
    # 去除开头空格
    str="${str#"${str%%[![:space:]]*}"}"
    # 去除结尾空格
    str="${str%"${str##*[![:space:]]}"}"
    echo "${str}"
}

# alignColumns < TSV → 每列补到该列最宽的显示宽度（东亚宽字符算 2 列），列间空两格，末列不补。
# 宽度在 jq 里按码点算，与 locale 无关；别换成 printf %-Ns：bash 按字节补，中文表头会错位
alignColumns() {
    jq -Rrs '
      def width: explode | map(if (. >= 4352 and . <= 4447) or (. >= 11904 and . <= 42191 and . != 12351) or (. >= 44032 and . <= 55203)
          or (. >= 63744 and . <= 64255) or (. >= 65040 and . <= 65049) or (. >= 65072 and . <= 65135) or (. >= 65280 and . <= 65376)
          or (. >= 65504 and . <= 65510) or (. >= 127744 and . <= 128591) or (. >= 129280 and . <= 129535) or (. >= 131072 and . <= 262141)
          then 2 else 1 end) | add // 0;
      [split("\n")[] | select(. != "") | split("\t")] as $rows
      | [range(0; [$rows[] | length] | max // 0) as $i | [$rows[] | .[$i] // "" | width] | max] as $w
      | $rows[] | . as $r
      | [range(0; length) as $i | ($w[$i] - ($r[$i] | width)) as $pad
          | $r[$i] + (if $i < ($r | length) - 1 and $pad > 0 then " " * $pad else "" end)]
      | join("  ")'
}

# ============================================================================
# 数值处理函数
# ============================================================================

# 生成随机数 - 使用更安全的随机源
# 用法: num=$(randomNum 1000 9999)
# 注意: 对于非敏感场景，使用 /dev/urandom 提供足够的随机性
randomNum() {
    local min="${1:-0}"
    local max="${2:-65535}"
    local range=$((max - min + 1))

    # 优先使用 /dev/urandom（更安全）
    if [[ -r /dev/urandom ]]; then
        local random_bytes
        random_bytes=$(od -An -tu4 -N4 /dev/urandom | tr -d ' ')
        echo $((random_bytes % range + min))
    # 回退到 shuf（如果可用）
    elif command -v shuf &>/dev/null; then
        shuf -i "${min}-${max}" -n 1
    # 最后回退到 $RANDOM（不够安全，但保证兼容性）
    else
        echo $((RANDOM % range + min))
    fi
}

# 生成随机端口 (10000-30000)
# 用法: port=$(randomPort)
randomPort() {
    randomNum 10000 30000
}

# isValidPort VALUE → 0 = 无前导零的 1–65535 十进制端口。先限位数再比较，避免超长数字在 Bash 算术里溢出。
isValidPort() {
    [[ "${1:-}" =~ ^[1-9][0-9]{0,4}$ ]] && (($1 <= 65535))
}

# portListed PORT "LIST" → 0=PORT 在空白分隔（含换行）的 LIST 里
portListed() {
    local list=" ${2//$'\n'/ } "
    [[ -n "$1" && "${list}" == *" $1 "* ]]
}

# firstFreePort "TAKEN" CANDIDATE... → 第一个不在 TAKEN 里的候选；全被占时返回 1
firstFreePort() {
    local taken=$1 candidate
    shift
    for candidate in "$@"; do
        if ! portListed "${candidate}" "${taken}"; then
            printf '%s\n' "${candidate}"
            return 0
        fi
    done
    return 1
}

# ============================================================================
# 版本比较函数
# ============================================================================

# 比较版本号
# 用法: if versionGreaterThan "1.2.3" "1.2.0"; then ...
# 返回: 0 如果 v1 > v2
versionGreaterThan() {
    local v1="$1"
    local v2="$2"
    [[ "$(printf '%s\n' "$v1" "$v2" | sort -V | head -n1)" != "$v1" ]]
}

# 比较版本号 (大于等于)
# 用法: if versionGreaterOrEqual "1.2.3" "1.2.0"; then ...
versionGreaterOrEqual() {
    local v1="$1"
    local v2="$2"
    [[ "$v1" == "$v2" ]] || versionGreaterThan "$v1" "$v2"
}

# xrayRollbackVersions PIN <releases.json → 不高于 PIN 的最近五个正式版 tag，新的在前，一行一个。
# 更新的版本不算回退：它们的 Reality 要 ML-KEM，sing-box 客户端连不上；预发布与认不出的 tag 跳过
xrayRollbackVersions() {
    jq -r --arg pin "$1" 'def ver: ltrimstr("v") | split(".") | map(tonumber? // 0);
        [.[]? | objects | select(.prerelease == false) | .tag_name | select(type == "string" and test("^v[0-9]+([.][0-9]+)*$"))
         | select(ver <= ($pin | ver))] | .[:5][]'
}

# ============================================================================
# 时间相关函数
# ============================================================================

# 获取当前时间戳
# 用法: ts=$(timestamp)
timestamp() {
    date +%s
}

# ============================================================================
# 用户输入解析
# ============================================================================

# isYesInput STR → 0=是。只认 y/yes（大小写不敏感）；yy/yep/yeah/空串一律否。
# 放宽之前先想清楚哪个破坏性操作会因此被误触发。
isYesInput() {
    case "${1,,}" in
        y|yes) return 0 ;;
        *) return 1 ;;
    esac
}

# isValidUuid VALUE → 0 = 8-4-4-4-12 位十六进制
isValidUuid() {
    [[ "$1" =~ ^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$ ]]
}

# isValidAccountName VALUE → 0 = 字母或数字开头，其后只有字母数字与 . _ @ + -，总长 1–64
isValidAccountName() {
    [[ "$1" =~ ^[A-Za-z0-9][A-Za-z0-9._@+-]{0,63}$ ]]
}

# ============================================================================
# 分享链接 / ACME 参数拼装
# ============================================================================

# 空的 VERIFY 省略整个 pqv 参数。
realityPqvParam() {
    [[ -n "$1" ]] || return 0
    printf '&pqv=%s' "$1"
}

# uriHost HOST → 拼进带端口的 URI 时的主机：IPv6 字面地址包成 [地址]，已带方括号的、IPv4、域名原样。
# 只给 scheme://host:port 这种用；JSON / YAML 里分字段的 server 写裸地址，包了客户端反而解析不了
uriHost() {
    if [[ "$1" == *:* && "$1" != \[* ]]; then
        printf '[%s]\n' "$1"
    else
        printf '%s\n' "$1"
    fi
}

# acmeIssueDomainArgs DOMAIN PARENT WILDCARD → acme.sh --issue 的 -d 参数串（值带单引号，供 bash -c 拼装）。
# WILDCARD 为是时签 *.PARENT + PARENT，否则只签 DOMAIN——非通配符再追加 PARENT，
# 公共后缀下的域名（xx.dpdns.org）会因根域不归用户而签发失败
acmeIssueDomainArgs() {
    if isYesInput "$3"; then
        printf -- "-d '*.%s' -d '%s'" "$2" "$2"
    else
        printf -- "-d '%s'" "$1"
    fi
}

# Dry-run 计划模式：DRY_RUN=1 时 mutator 入口回显计划并直接返回，不写配置、不申请证书、
# 不改 firewall、不重启服务。bootstrap 与 doctor 不受影响。

# 是否处于 dry-run 模式
# 用法: if isDryRun; then ... fi
isDryRun() {
    [[ "${DRY_RUN:-0}" == "1" ]]
}

# planAction TEXT → 0=dry-run 已生效（调用方须立即 return 0）；1=非 dry-run，继续真实逻辑
# 用法: if planAction "$(t PLAN_UNINSTALL_ALL)"; then return 0; fi
planAction() {
    if isDryRun; then
        echoContent yellow "[plan] $*"
        return 0
    fi
    return 1
}

# ============================================================================
# 退出守卫栈
# ============================================================================

# 登记着的退出守卫，元素是「登记它的 BASHPID:转义过的命令」。EXIT trap 一个 shell 只有一个，全脚本只许 exitGuardPush 设：
# 别处写 trap … EXIT 会顶掉它，写 trap - EXIT 会让登记着的守卫全都不跑
_EXIT_GUARDS=()

# exitGuardPush FN [ARG...] → 登记一条退出守卫：本进程不论怎么结束（exit、HUP / INT / TERM），都以「FN ARG... 状态」
# 在子 shell 里调一次，后登记的先跑；KILL 与断电不跑。走完的路径要用同样的参数 exitGuardPop 撤掉，不撤就在脚本结束时照跑。
# 状态是 exit 的那个码；被信号打断时是信号之前最后一条命令的状态（多半是 0），守卫不能靠它认「被打断」
exitGuardPush() {
    local cmd
    printf -v cmd '%q ' "$@"
    _EXIT_GUARDS+=("${BASHPID}:${cmd}")
    trap exitGuardRun EXIT
}

# exitGuardPop FN [ARG...] → 撤掉本进程最近一次用同样参数登记的守卫，没有就什么都不做。
# 登记与撤销要在同一个进程里：子 shell、$( ) 里撤不掉父进程登记的
exitGuardPop() {
    local cmd i
    printf -v cmd '%q ' "$@"
    for ((i = ${#_EXIT_GUARDS[@]} - 1; i >= 0; i--)); do
        if [[ "${_EXIT_GUARDS[i]}" == "${BASHPID}:${cmd}" ]]; then
            _EXIT_GUARDS=("${_EXIT_GUARDS[@]:0:i}" "${_EXIT_GUARDS[@]:i+1}")
            break
        fi
    done
    return 0
}

# exitGuardRun → EXIT trap 的处理函数。只跑本进程登记的：子 shell 继承到的父进程条目留给父进程退出时跑。
# 每条各在一个子 shell 里，守卫自己 exit 带不走排在后面的；进程的退出码保持原样
exitGuardRun() {
    local rc=$? i entry
    trap '' PIPE
    for ((i = ${#_EXIT_GUARDS[@]} - 1; i >= 0; i--)); do
        entry=${_EXIT_GUARDS[i]}
        if [[ "${entry%%:*}" == "${BASHPID}" ]]; then
            (eval "${entry#*:} ${rc}")
        fi
    done
    _EXIT_GUARDS=()
    return "${rc}"
}
