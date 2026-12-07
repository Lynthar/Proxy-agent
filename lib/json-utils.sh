#!/usr/bin/env bash
# ============================================================================
# json-utils.sh - JSON 读取、校验、原子写入（封装 jq，统一错误处理）
# ============================================================================

# 防止重复加载
[[ -n "${_JSON_UTILS_LOADED:-}" ]] && return 0
readonly _JSON_UTILS_LOADED=1

# ============================================================================
# 原子文件写入函数
# ============================================================================

# jsonIsSingleValue → 0=stdin 恰好是一个 JSON 值且不是 null / false。
# 单靠 jq -e . 不够：它对空输入也返回 0，上游 jq 出错时就会写出 0 字节文件
jsonIsSingleValue() {
    jq -e -s 'length == 1 and .[0] != null and .[0] != false' >/dev/null 2>&1
}

# jsonWriteFile FILE CONTENT [BACKUP=true] → 0=成功 1=失败
# 验证语法 → 可选备份 → 写 mktemp → 原子 rename；任一步失败原文件不变。
jsonWriteFile() {
    local file="$1"
    local content="$2"
    local backup="${3:-true}"

    # 验证 JSON 语法
    if ! echo "${content}" | jsonIsSingleValue; then
        return 1
    fi

    # 可选备份
    if [[ "${backup}" == "true" && -f "${file}" ]]; then
        cp "${file}" "${file}.bak.$(date +%s)" 2>/dev/null
    fi

    # 临时文件建在目标同目录——/tmp 与目标跨文件系统时 mv 退化为 copy+unlink，不再原子
    local tmpFile
    tmpFile=$(mktemp "${file}.tmp.XXXXXXXX") || return 1
    if ! echo "${content}" | jq . > "${tmpFile}" 2>/dev/null; then
        rm -f "${tmpFile}"
        return 1
    fi

    # 原子移动
    if ! mv "${tmpFile}" "${file}" 2>/dev/null; then
        rm -f "${tmpFile}"
        return 1
    fi

    return 0
}

# jsonModifyFile FILE JQ_FILTER [BACKUP=true] → 0=成功 1=失败
# 验证源文件 → 可选备份 → jq 到 mktemp → 验证结果 → 原子 rename。
jsonModifyFile() {
    local file="$1"
    local filter="$2"
    local backup="${3:-true}"

    if [[ ! -f "${file}" ]]; then
        return 1
    fi

    # 验证源文件
    if ! jsonIsSingleValue <"${file}"; then
        return 1
    fi

    # 可选备份
    if [[ "${backup}" == "true" ]]; then
        cp "${file}" "${file}.bak.$(date +%s)" 2>/dev/null
    fi

    # 临时文件建在目标同目录——/tmp 与目标跨文件系统时 mv 退化为 copy+unlink，不再原子
    local tmpFile
    tmpFile=$(mktemp "${file}.tmp.XXXXXXXX") || return 1
    if ! jq "${filter}" "${file}" > "${tmpFile}" 2>/dev/null; then
        rm -f "${tmpFile}"
        return 1
    fi

    # 验证结果
    if ! jsonIsSingleValue <"${tmpFile}"; then
        rm -f "${tmpFile}"
        return 1
    fi

    # 原子移动
    if ! mv "${tmpFile}" "${file}" 2>/dev/null; then
        rm -f "${tmpFile}"
        return 1
    fi

    return 0
}

# ============================================================================
# 多文件写事务（Begin → Track 逐文件快照 → 修改 → Commit / Rollback）
# ============================================================================

# jsonTxBegin [BASE_DIR=${PROXY_AGENT_DIR}] → 0=事务已开启
# 快照目录建在 BASE_DIR 下（与目标文件同文件系统，恢复用 cp 不依赖 rename 语义）。
# 同时登记退出守卫：没走到 Commit / Rollback 进程就没了（exit、HUP / INT / TERM），退出时回滚，不留下只写了一部分文件的现场
jsonTxBegin() {
    local baseDir="${1:-${PROXY_AGENT_DIR}}"
    # 不嵌套：第二个 Begin 会盖掉第一个的快照清单，外层回滚时什么都放不回
    [[ -z "${_JSON_TX_DIR:-}" && -d "${baseDir}" ]] || return 1
    _JSON_TX_DIR=$(mktemp -d "${baseDir}/.txn.XXXXXX") || return 1
    _JSON_TX_FILES=()
    exitGuardPush jsonTxRollback
    return 0
}

# jsonTxTrack FILE → 把 FILE 纳入事务保护（必须在修改它之前调用）
# 首次 Track 快照当前内容；文件不存在则记为「回滚时删除」；重复 Track 只记第一次。
jsonTxTrack() {
    local file="$1"
    [[ -z "${_JSON_TX_DIR:-}" || -z "${file}" ]] && return 1
    local entry
    for entry in "${_JSON_TX_FILES[@]}"; do
        [[ "${entry}" == "${file}" ]] && return 0
    done
    local idx=${#_JSON_TX_FILES[@]}
    if [[ -f "${file}" ]]; then
        cp -p "${file}" "${_JSON_TX_DIR}/${idx}.snap" || return 1
    fi
    _JSON_TX_FILES+=("${file}")
    return 0
}

# jsonTxRollback → 所有 Track 过的文件恢复到快照（Track 前不存在的删除），关闭事务。
# 守卫要在删快照目录之前撤：删到一半被打断时再回滚一遍，没了快照的文件会被当成「事务里新建的」删掉
jsonTxRollback() {
    [[ -z "${_JSON_TX_DIR:-}" ]] && return 1
    local i file
    for ((i = ${#_JSON_TX_FILES[@]} - 1; i >= 0; i--)); do
        file="${_JSON_TX_FILES[$i]}"
        if [[ -f "${_JSON_TX_DIR}/${i}.snap" ]]; then
            cp -p "${_JSON_TX_DIR}/${i}.snap" "${file}"
        else
            rm -f "${file}"
        fi
    done
    exitGuardPop jsonTxRollback
    rm -rf "${_JSON_TX_DIR}"
    _JSON_TX_DIR=
    _JSON_TX_FILES=()
    return 0
}

# jsonTxCommit → 丢弃快照并关闭事务（写入在修改时已落盘，本调用只做收尾）。
# 守卫要在删快照目录之前撤，理由同 jsonTxRollback
jsonTxCommit() {
    [[ -z "${_JSON_TX_DIR:-}" ]] && return 1
    exitGuardPop jsonTxRollback
    rm -rf "${_JSON_TX_DIR}"
    _JSON_TX_DIR=
    _JSON_TX_FILES=()
    return 0
}
