#!/usr/bin/env bash
# ============================================================================
# test_integration.sh - 集成测试：建模拟安装树测配置读取。跑法: bash tests/test_integration.sh
# ============================================================================

# 颜色
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# 测试计数器
TESTS_PASSED=0
TESTS_FAILED=0

# 模拟环境根目录
MOCK_ROOT="/tmp/proxy-agent-integration-test"

# 辅助函数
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

assert_contains() {
    local haystack="$1"
    local needle="$2"
    local message="$3"

    if [[ "${haystack}" == *"${needle}"* ]]; then
        echo -e "${GREEN}✓${NC} ${message}"
        ((TESTS_PASSED++))
    else
        echo -e "${RED}✗${NC} ${message}"
        echo -e "  String '${needle}' not found in output"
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

# 切换到项目根目录
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "${SCRIPT_DIR}")"
cd "${PROJECT_ROOT}"

echo "=============================================="
echo -e "${BLUE}Proxy-agent 集成测试${NC}"
echo -e "${YELLOW}模拟 VPS 安装环境${NC}"
echo "=============================================="
echo ""

# ============================================================================
# 清理之前的测试环境
# ============================================================================

cleanup() {
    rm -rf "${MOCK_ROOT}"
}

# 注册清理函数
trap cleanup EXIT

cleanup

# ============================================================================
# 创建模拟安装环境
# ============================================================================

echo -e "${YELLOW}=== 创建模拟 VPS 环境 ===${NC}"

# 创建目录结构
mkdir -p "${MOCK_ROOT}/etc/Proxy-agent/xray/conf"
mkdir -p "${MOCK_ROOT}/etc/Proxy-agent/sing-box/conf/config"
mkdir -p "${MOCK_ROOT}/etc/Proxy-agent/tls"
mkdir -p "${MOCK_ROOT}/etc/Proxy-agent/subscribe"

# 创建模拟的 Xray 二进制文件
touch "${MOCK_ROOT}/etc/Proxy-agent/xray/xray"
chmod +x "${MOCK_ROOT}/etc/Proxy-agent/xray/xray"

# 创建模拟的 sing-box 二进制文件
touch "${MOCK_ROOT}/etc/Proxy-agent/sing-box/sing-box"
chmod +x "${MOCK_ROOT}/etc/Proxy-agent/sing-box/sing-box"

echo -e "${GREEN}✓${NC} 创建目录结构"

# ============================================================================
# 创建 Xray 配置文件
# ============================================================================

# VLESS TCP TLS Vision 配置
cat > "${MOCK_ROOT}/etc/Proxy-agent/xray/conf/02_VLESS_TCP_inbounds.json" << 'EOF'
{
    "inbounds": [
        {
            "port": 443,
            "protocol": "vless",
            "tag": "VLESSTCP",
            "settings": {
                "clients": [
                    {
                        "id": "a0eebc99-9c0b-4ef8-bb6d-6bb9bd380a11",
                        "flow": "xtls-rprx-vision",
                        "email": "user1-VLESS_TCP"
                    },
                    {
                        "id": "b1eebc99-9c0b-4ef8-bb6d-6bb9bd380a22",
                        "flow": "xtls-rprx-vision",
                        "email": "user2-VLESS_TCP"
                    }
                ],
                "decryption": "none",
                "fallbacks": [
                    {"dest": 31300, "xver": 1},
                    {"alpn": "h2", "dest": 31302, "xver": 1}
                ]
            },
            "streamSettings": {
                "network": "tcp",
                "security": "tls",
                "tlsSettings": {
                    "alpn": ["h2", "http/1.1"],
                    "certificates": [
                        {
                            "certificateFile": "/etc/Proxy-agent/tls/test.example.com.crt",
                            "keyFile": "/etc/Proxy-agent/tls/test.example.com.key"
                        }
                    ]
                }
            }
        }
    ]
}
EOF

# VLESS WebSocket 配置
cat > "${MOCK_ROOT}/etc/Proxy-agent/xray/conf/03_VLESS_WS_inbounds.json" << 'EOF'
{
    "inbounds": [
        {
            "port": 31297,
            "listen": "127.0.0.1",
            "protocol": "vless",
            "tag": "VLESSWS",
            "settings": {
                "clients": [
                    {
                        "id": "a0eebc99-9c0b-4ef8-bb6d-6bb9bd380a11",
                        "email": "user1-VLESS_WS"
                    }
                ],
                "decryption": "none"
            },
            "streamSettings": {
                "network": "ws",
                "security": "none",
                "wsSettings": {
                    "acceptProxyProtocol": true,
                    "path": "/testpath123ws"
                }
            }
        }
    ]
}
EOF

# VLESS Reality Vision 配置
cat > "${MOCK_ROOT}/etc/Proxy-agent/xray/conf/07_VLESS_vision_reality_inbounds.json" << 'EOF'
{
    "inbounds": [
        {
            "port": 8443,
            "protocol": "dokodemo-door",
            "tag": "dokodemo-in-VLESSReality",
            "settings": {
                "address": "127.0.0.1",
                "port": 45987,
                "network": "tcp"
            }
        },
        {
            "listen": "127.0.0.1",
            "port": 45987,
            "protocol": "vless",
            "settings": {
                "clients": [
                    {
                        "id": "c2eebc99-9c0b-4ef8-bb6d-6bb9bd380a33",
                        "flow": "xtls-rprx-vision",
                        "email": "user1-Reality"
                    }
                ],
                "decryption": "none"
            },
            "streamSettings": {
                "network": "tcp",
                "security": "reality",
                "realitySettings": {
                    "show": false,
                    "target": "www.microsoft.com:443",
                    "serverNames": ["www.microsoft.com"],
                    "privateKey": "WDrcaQ0SVSc0nh1SVrPmQsBkIjPQgXwZb8_z8L5kGGw",
                    "publicKey": "O3gPFZ1Tc0FBi0VYRzfhkEAhVPZs1_n5hH_Df3eDOT0",
                    "mldsa65Seed": "testSeed12345",
                    "mldsa65Verify": "testVerify67890",
                    "maxTimeDiff": 60000,
                    "shortIds": ["abc123", "def456"]
                }
            }
        }
    ]
}
EOF

echo -e "${GREEN}✓${NC} 创建 Xray 配置文件"

# ============================================================================
# 创建 sing-box 配置文件
# ============================================================================

# Hysteria2 配置
cat > "${MOCK_ROOT}/etc/Proxy-agent/sing-box/conf/config/06_hysteria2_inbounds.json" << 'EOF'
{
    "inbounds": [
        {
            "type": "hysteria2",
            "tag": "hysteria2-in",
            "listen_port": 8844,
            "up_mbps": 100,
            "down_mbps": 50,
            "users": [
                {
                    "password": "testpassword123"
                }
            ],
            "obfs": {
                "type": "salamander",
                "password": "obfspassword456"
            },
            "tls": {
                "enabled": true
            }
        }
    ]
}
EOF

# TUIC 配置
cat > "${MOCK_ROOT}/etc/Proxy-agent/sing-box/conf/config/09_tuic_inbounds.json" << 'EOF'
{
    "inbounds": [
        {
            "type": "tuic",
            "tag": "tuic-in",
            "listen_port": 8845,
            "congestion_control": "bbr",
            "users": [
                {
                    "uuid": "d3eebc99-9c0b-4ef8-bb6d-6bb9bd380a44",
                    "password": "tuicpass789"
                }
            ]
        }
    ]
}
EOF

# sing-box Reality Vision 配置
cat > "${MOCK_ROOT}/etc/Proxy-agent/sing-box/conf/config/07_VLESS_vision_reality_inbounds.json" << 'EOF'
{
    "inbounds": [
        {
            "type": "vless",
            "tag": "vless-reality-in",
            "listen_port": 9443,
            "users": [
                {
                    "uuid": "e4eebc99-9c0b-4ef8-bb6d-6bb9bd380a55",
                    "flow": "xtls-rprx-vision"
                }
            ],
            "tls": {
                "enabled": true,
                "server_name": "www.google.com",
                "reality": {
                    "enabled": true,
                    "private_key": "SingboxPrivateKey123",
                    "handshake": {
                        "server": "www.google.com",
                        "server_port": 443
                    }
                }
            }
        }
    ]
}
EOF

echo -e "${GREEN}✓${NC} 创建 sing-box 配置文件"

# ============================================================================
# 创建 TLS 证书文件（空文件用于测试）
# ============================================================================

touch "${MOCK_ROOT}/etc/Proxy-agent/tls/test.example.com.crt"
touch "${MOCK_ROOT}/etc/Proxy-agent/tls/test.example.com.key"

# 创建 CDN 配置文件
echo "cdn.example.com" > "${MOCK_ROOT}/etc/Proxy-agent/cdn"

echo -e "${GREEN}✓${NC} 创建 TLS 证书和 CDN 配置"

echo ""

# ============================================================================
# 加载模块
# ============================================================================

echo -e "${YELLOW}=== 加载模块 ===${NC}"

source lib/constants.sh
source lib/utils.sh
source lib/json-utils.sh
source lib/protocol-registry.sh
source lib/system-detect.sh

# 定义测试路径变量
_TEST_V2RAY_AGENT_DIR="${MOCK_ROOT}/etc/Proxy-agent"
_TEST_XRAY_CONFIG_DIR="${_TEST_V2RAY_AGENT_DIR}/xray/conf"
_TEST_SINGBOX_CONFIG_DIR="${_TEST_V2RAY_AGENT_DIR}/sing-box/conf/config"
_TEST_TLS_CERT_DIR="${_TEST_V2RAY_AGENT_DIR}/tls"

echo -e "${GREEN}✓${NC} 模块加载完成"
echo ""

# ============================================================================
# 测试 protocol-registry 函数
# ============================================================================

echo -e "${YELLOW}=== 测试 protocol-registry 函数 ===${NC}"

# 测试扫描已安装协议
protocols=$(scanInstalledProtocols "${_TEST_XRAY_CONFIG_DIR}")
assert_contains "${protocols}" ",0," "检测到 VLESS TCP (协议 0)"
assert_contains "${protocols}" ",1," "检测到 VLESS WS (协议 1)"
assert_contains "${protocols}" ",7," "检测到 VLESS Reality (协议 7)"

# 测试 sing-box 协议扫描
singboxProtocols=$(scanInstalledProtocols "${_TEST_SINGBOX_CONFIG_DIR}")
assert_contains "${singboxProtocols}" ",6," "检测到 Hysteria2 (协议 6)"
assert_contains "${singboxProtocols}" ",7," "检测到 sing-box Reality (协议 7)"
assert_contains "${singboxProtocols}" ",9," "检测到 TUIC (协议 9)"

# 测试获取协议配置路径
configPath=$(getProtocolConfigPath 0 "${_TEST_XRAY_CONFIG_DIR}/")
assert_equals "${_TEST_XRAY_CONFIG_DIR}/02_VLESS_TCP_inbounds.json" "${configPath}" "getProtocolConfigPath(0)"

echo ""

# ============================================================================
# 测试 TLS 证书检测
# ============================================================================

echo -e "${YELLOW}=== 测试 TLS 证书检测 ===${NC}"

# 创建测试函数
tlsCertExistsTest() {
    local domain="$1"
    [[ -f "${_TEST_TLS_CERT_DIR}/${domain}.crt" && -f "${_TEST_TLS_CERT_DIR}/${domain}.key" ]]
}

if tlsCertExistsTest "test.example.com"; then
    echo -e "${GREEN}✓${NC} TLS 证书检测: test.example.com 存在"
    ((TESTS_PASSED++))
else
    echo -e "${RED}✗${NC} TLS 证书检测: test.example.com 应该存在"
    ((TESTS_FAILED++))
fi

if ! tlsCertExistsTest "nonexistent.com"; then
    echo -e "${GREEN}✓${NC} TLS 证书检测: nonexistent.com 不存在"
    ((TESTS_PASSED++))
else
    echo -e "${RED}✗${NC} TLS 证书检测: nonexistent.com 不应该存在"
    ((TESTS_FAILED++))
fi

echo ""

# ============================================================================
# 测试 CDN 地址读取
# ============================================================================

echo -e "${YELLOW}=== 测试 CDN 配置读取 ===${NC}"

cdnAddress=$(cat "${_TEST_V2RAY_AGENT_DIR}/cdn" 2>/dev/null)
assert_equals "cdn.example.com" "${cdnAddress}" "读取 CDN 地址"

echo ""

# ============================================================================
# 测试原子写入功能
# ============================================================================

echo -e "${YELLOW}=== 测试 JSON 原子写入功能 ===${NC}"

# 创建测试文件
TEST_WRITE_FILE="${MOCK_ROOT}/test_write.json"
echo '{"test": "original"}' > "${TEST_WRITE_FILE}"

# 测试 jsonWriteFile
if jsonWriteFile "${TEST_WRITE_FILE}" '{"test": "modified", "new": "value"}'; then
    result=$(jq -r ".test" "${TEST_WRITE_FILE}")
    assert_equals "modified" "${result}" "jsonWriteFile() 写入成功"

    newValue=$(jq -r ".new" "${TEST_WRITE_FILE}")
    assert_equals "value" "${newValue}" "jsonWriteFile() 新字段存在"
else
    echo -e "${RED}✗${NC} jsonWriteFile() 失败"
    ((TESTS_FAILED++))
fi

# 测试 jsonModifyFile
if jsonModifyFile "${TEST_WRITE_FILE}" '.test = "final"' false; then
    result=$(jq -r ".test" "${TEST_WRITE_FILE}")
    assert_equals "final" "${result}" "jsonModifyFile() 修改成功"
else
    echo -e "${RED}✗${NC} jsonModifyFile() 失败"
    ((TESTS_FAILED++))
fi

# 上游 jq 出错时内容是空串：写入必须失败、原文件不动，不能落一个 0 字节的配置
assert_equals "1" "$(jsonWriteFile "${TEST_WRITE_FILE}" "" false; echo $?)" "jsonWriteFile() 拒绝空内容"
assert_equals "1" "$(jsonWriteFile "${TEST_WRITE_FILE}" '{"a": 1} {"b": 2}' false; echo $?)" "jsonWriteFile() 拒绝两个 JSON 值"
assert_equals "1" "$(jsonModifyFile "${TEST_WRITE_FILE}" 'empty' false; echo $?)" "jsonModifyFile() 拒绝空结果"
assert_equals "final" "$(jq -r '.test' "${TEST_WRITE_FILE}")" "被拒的写入没有动原文件"
: >"${MOCK_ROOT}/test_empty.json"
assert_equals "1" "$(jsonModifyFile "${MOCK_ROOT}/test_empty.json" '.a = 1' false; echo $?)" "jsonModifyFile() 拒绝 0 字节的源文件"

echo ""

# ============================================================================
# 测试 legacy allowInsecure 清理（镜像 install.sh 的 removeLegacyAllowInsecure 过滤器）
# ============================================================================

echo -e "${YELLOW}=== 测试 legacy allowInsecure 清理 ===${NC}"

STRIP_ALLOWINSECURE_FILTER='del(.outbounds[]?.streamSettings.tlsSettings.allowInsecure)'
LEGACY_SOCKS5_FILE="${MOCK_ROOT}/etc/Proxy-agent/xray/conf/socks5_outbound.json"

cat > "${LEGACY_SOCKS5_FILE}" << 'EOF'
{
    "outbounds": [
        {
            "tag": "socks5_outbound",
            "protocol": "socks",
            "settings": {
                "servers": [
                    {"address": "192.0.2.10", "port": 1080, "users": [{"user": "u1", "pass": "p1"}]}
                ]
            },
            "streamSettings": {
                "network": "tcp",
                "security": "tls",
                "tlsSettings": {
                    "serverName": "upstream.example.com",
                    "alpn": ["h2", "http/1.1"],
                    "allowInsecure": true
                }
            }
        }
    ]
}
EOF

if jsonModifyFile "${LEGACY_SOCKS5_FILE}" "${STRIP_ALLOWINSECURE_FILTER}" false; then
    result=$(jq -r '.outbounds[0].streamSettings.tlsSettings | has("allowInsecure")' "${LEGACY_SOCKS5_FILE}")
    assert_equals "false" "${result}" "allowInsecure 字段已剥离"

    result=$(jq -r '.outbounds[0].streamSettings.tlsSettings.serverName' "${LEGACY_SOCKS5_FILE}")
    assert_equals "upstream.example.com" "${result}" "serverName 字段保留"

    result=$(jq -r '.outbounds[0].settings.servers[0].address' "${LEGACY_SOCKS5_FILE}")
    assert_equals "192.0.2.10" "${result}" "上游 socks5 服务器配置保留"

    result=$(jq -r '.outbounds[0].streamSettings.security' "${LEGACY_SOCKS5_FILE}")
    assert_equals "tls" "${result}" "TLS 传输配置保留"
else
    echo -e "${RED}✗${NC} legacy allowInsecure 清理失败"
    ((TESTS_FAILED++))
fi

# 无 allowInsecure 的旧文件（纯 socks 出站）应原样保留
cat > "${LEGACY_SOCKS5_FILE}" << 'EOF'
{"outbounds": [{"tag": "socks5_outbound", "protocol": "socks", "settings": {"servers": [{"address": "192.0.2.11", "port": 1080}]}}]}
EOF
beforeStrip=$(jq -c -S . "${LEGACY_SOCKS5_FILE}")
if jsonModifyFile "${LEGACY_SOCKS5_FILE}" "${STRIP_ALLOWINSECURE_FILTER}" false; then
    afterStrip=$(jq -c -S . "${LEGACY_SOCKS5_FILE}")
    assert_equals "${beforeStrip}" "${afterStrip}" "无 allowInsecure 的文件保持不变"
else
    echo -e "${RED}✗${NC} 纯 socks 出站文件处理失败"
    ((TESTS_FAILED++))
fi

rm -f "${LEGACY_SOCKS5_FILE}"

echo ""

# ============================================================================
# 测试 Reality minClientVer 补齐（镜像 install.sh ensureRealityMinClientVer 的 jq）
# 缺则补、有则留、非 Reality 入站不动
# ============================================================================

echo -e "${YELLOW}=== 测试 Reality minClientVer 补齐 ===${NC}"

MINVER_FILE="${MOCK_ROOT}/etc/Proxy-agent/xray/conf/07_minver_test.json"
cat > "${MINVER_FILE}" <<'EOF'
{"inbounds":[{"tag":"dokodemo","protocol":"dokodemo-door","settings":{"address":"127.0.0.1"}},{"tag":"reality","protocol":"vless","streamSettings":{"security":"reality","realitySettings":{"maxTimeDiff":60000}}},{"tag":"kept","protocol":"vless","streamSettings":{"security":"reality","realitySettings":{"minClientVer":"26.3.27"}}}]}
EOF
MINVER_DETECT='[.inbounds[]? | (.streamSettings.realitySettings | type) == "object" and (.streamSettings.realitySettings | has("minClientVer") | not)] | any'
MINVER_FILTER='.inbounds |= map(if (.streamSettings.realitySettings | type) == "object" and (.streamSettings.realitySettings | has("minClientVer") | not) then .streamSettings.realitySettings.minClientVer = "1.8.0" else . end)'
assert_equals "true" "$(jq -r "${MINVER_DETECT}" "${MINVER_FILE}")" "minClientVer 检测：缺字段的 Reality 入站命中"
if jsonModifyFile "${MINVER_FILE}" "${MINVER_FILTER}" false; then
    assert_equals "1.8.0" "$(jq -r '.inbounds[1].streamSettings.realitySettings.minClientVer' "${MINVER_FILE}")" "minClientVer 补齐：缺字段的入站补成 1.8.0"
    assert_equals "26.3.27" "$(jq -r '.inbounds[2].streamSettings.realitySettings.minClientVer' "${MINVER_FILE}")" "minClientVer 补齐：已有值不改"
    assert_equals "false" "$(jq -r '.inbounds[0] | has("streamSettings")' "${MINVER_FILE}")" "minClientVer 补齐：非 Reality 入站不动"
    assert_equals "false" "$(jq -r "${MINVER_DETECT}" "${MINVER_FILE}")" "minClientVer 检测：补齐后不再命中"
else
    echo -e "${RED}✗${NC} minClientVer 补齐失败"
    ((TESTS_FAILED++))
fi
rm -f "${MINVER_FILE}"
# 原文执行两个启动前的补写：xray/conf 里不留 .json.bak.*（-confdir 不读它们，只是越堆越多）
MINVER_ROOT="${MOCK_ROOT}/minver.root"
rm -rf "${MINVER_ROOT}" && mkdir -p "${MINVER_ROOT}/xray/conf"
printf '%s\n' '{"inbounds":[{"streamSettings":{"security":"reality","realitySettings":{}}}]}' >"${MINVER_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json"
printf '%s\n' '{"outbounds":[{"streamSettings":{"tlsSettings":{"allowInsecure":true}}}]}' >"${MINVER_ROOT}/xray/conf/socks5_outbound.json"
env PROXY_AGENT_DIR="${MINVER_ROOT}" MINVER_FNS="$(sed -n '/^removeLegacyAllowInsecure() {/,/^}/p;/^ensureRealityMinClientVer() {/,/^}/p' install.sh)" bash -c '
    source lib/i18n.sh; source lib/constants.sh; source lib/utils.sh; source lib/json-utils.sh
    eval "${MINVER_FNS}"
    removeLegacyAllowInsecure; ensureRealityMinClientVer' >/dev/null 2>&1
assert_equals "1.8.0|false" "$(jq -r '.inbounds[0].streamSettings.realitySettings.minClientVer' "${MINVER_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json")|$(jq -r '.outbounds[0].streamSettings.tlsSettings | has("allowInsecure")' "${MINVER_ROOT}/xray/conf/socks5_outbound.json")" \
    "启动前补写（原文）：minClientVer 补上、allowInsecure 剥掉"
assert_equals "" "$(ls "${MINVER_ROOT}/xray/conf" | grep '\.bak')" "启动前补写：xray/conf 里不留 .bak 文件"
rm -rf "${MINVER_ROOT}"

# 直连出站的地址策略：缺一个地址族才改，只改恰好是 UseIP 的（原文执行，路由探测桩掉）
DS_ROOT="${MOCK_ROOT}/direct-strategy.root"
DS_FN=$(sed -n '/^ensureXrayDirectStrategy() {/,/^}/p' install.sh)
assert_not_empty "${DS_FN}" "抽到 ensureXrayDirectStrategy 原文"
# run_ds 有v4 有v6 初始策略 → 跑一次，打印结果策略|退出码|提示行数（初始策略为 none 时不建文件）
run_ds() {
    rm -rf "${DS_ROOT}" && mkdir -p "${DS_ROOT}/xray/conf"
    [[ "$3" == none ]] || jq -n --arg s "$3" '{outbounds: [{protocol: "freedom", settings: {domainStrategy: $s}, tag: "z_direct_outbound"}]}' >"${DS_ROOT}/xray/conf/z_direct_outbound.json"
    env PROXY_AGENT_DIR="${DS_ROOT}" DS_FN="${DS_FN}" DS_V4="$1" DS_V6="$2" V2RAY_LANG=en bash -c '
        source lib/i18n.sh; source lib/constants.sh; source lib/utils.sh; source lib/json-utils.sh
        echoContent() { printf "%s\n" "$2"; }
        hostHasRouteTo() { if [[ "$1" == *:* ]]; then [[ "${DS_V6}" == yes ]]; else [[ "${DS_V4}" == yes ]]; fi; }
        eval "${DS_FN}"
        out=$(ensureXrayDirectStrategy); rc=$?
        s=$(jq -r ".outbounds[0].settings.domainStrategy" "${XRAY_CONF_DIR}/z_direct_outbound.json" 2>/dev/null)
        printf "%s|%s|%s\n" "${s:-none}" "${rc}" "$(grep -c . <<<"${out}")"'
}
assert_equals "UseIPv4v6|0|1" "$(run_ds yes no UseIP)" "直连策略：没有 IPv6 路由改成先 IPv4，并提示一次"
assert_equals "UseIPv6v4|0|1" "$(run_ds no yes UseIP)" "直连策略：没有 IPv4 路由改成先 IPv6（纯 IPv6 + NAT64 不能选到 IPv4）"
assert_equals "UseIP|0|0" "$(run_ds yes yes UseIP)" "直连策略：双栈不动"
assert_equals "UseIP|0|0" "$(run_ds no no UseIP)" "直连策略：两边都探不到（断网或 bash 没有 /dev/udp）不动"
assert_equals "AsIs|0|0" "$(run_ds yes no AsIs)" "直连策略：手改过的值不动"
assert_equals "ForceIPv6|0|0" "$(run_ds yes no ForceIPv6)" "直连策略：没有 IPv6 也不动手改的 ForceIPv6"
assert_equals "UseIPv4v6|0|0" "$(run_ds no yes UseIPv4v6)" "直连策略：改过一次之后不再翻回去，也不再提示"
assert_equals "none|0|0" "$(run_ds yes no none)" "直连策略：WARP / IPv6 全局删掉了直连出站时不新建"
run_ds yes no UseIP >/dev/null
assert_equals "" "$(ls "${DS_ROOT}/xray/conf" | grep -v '^z_direct_outbound.json$')" "直连策略：改写后 xray/conf 里不留备份与临时文件"
assert_equals "freedom|z_direct_outbound" "$(jq -r '.outbounds[0] | "\(.protocol)|\(.tag)"' "${DS_ROOT}/xray/conf/z_direct_outbound.json")" "直连策略：出站的其余字段不动"
assert_contains "$(sed -n '/^handleXray() {/,/^}/p' install.sh)" "ensureXrayDirectStrategy" "handleXray start 前挂了直连策略修正（存量机器靠它补上）"

# 直连出站放行 NAT64 前缀：老安装启动前补上，新写的直连出站就带着，手改过 finalRules 的不动（原文执行）
DF_FN=$(sed -n '/^ensureXrayDirectFinalRules() {/,/^}/p;/^addXrayOutbound() {/,/^}/p' install.sh)
assert_equals "2" "$(grep -cE '^(ensureXrayDirectFinalRules|addXrayOutbound)\(\) \{$' <<<"${DF_FN}")" "抽到直连出站 finalRules 相关的两个函数"
# run_df JSON|none CALL → 先写 z_direct_outbound.json（none 不建），跑 CALL，打印文件里直连出站的 finalRules
run_df() {
    rm -rf "${DS_ROOT}" && mkdir -p "${DS_ROOT}/xray/conf"
    [[ "$1" == none ]] || printf '%s\n' "$1" >"${DS_ROOT}/xray/conf/z_direct_outbound.json"
    env PROXY_AGENT_DIR="${DS_ROOT}" DF_FN="${DF_FN}" bash -c '
        source lib/constants.sh; source lib/utils.sh; source lib/json-utils.sh
        eval "${DF_FN}"
        '"$2"' || echo "rc=$?"
        jq -c ".outbounds[] | select(.tag == \"z_direct_outbound\") | .settings.finalRules" "${XRAY_CONF_DIR}/z_direct_outbound.json" 2>/dev/null'
}
_dfAllow='[{"action":"allow","ip":["64:ff9b::/96","64:ff9b:1::/48"]}]'
assert_equals "${_dfAllow}" "$(run_df '{"outbounds":[{"protocol":"freedom","settings":{"domainStrategy":"UseIP"},"tag":"z_direct_outbound"}]}' ensureXrayDirectFinalRules)" \
    "直连出站：老安装补上放行 NAT64 前缀的 finalRules（26.10.31 起 freedom 把它算私有段，纯 IPv6 + DNS64 的机器经代理几乎全断）"
assert_equals '[{"action":"block","port":"25"}]' \
    "$(run_df '{"outbounds":[{"protocol":"freedom","settings":{"finalRules":[{"action":"block","port":"25"}]},"tag":"z_direct_outbound"}]}' ensureXrayDirectFinalRules)" \
    "直连出站：手改过的 finalRules 不动"
assert_equals "" "$(run_df none ensureXrayDirectFinalRules)" "直连出站：文件不在时不新建（WARP / IPv6 全局删掉过它）"
assert_equals "${_dfAllow}" "$(run_df none 'addXrayOutbound z_direct_outbound')" "直连出站：新写的就带着"
assert_contains "$(sed -n '/^handleXray() {/,/^}/p' install.sh)" "ensureXrayDirectFinalRules" "handleXray start 前挂了 finalRules 补齐（存量机器靠它补上）"
# 脚本以前随机写的 1–4 秒 handshake 删掉、回到 Xray 默认 60 秒；手改的值、别的字段不动（原文执行）
HP_ROOT="${MOCK_ROOT}/handshake-policy.root"
HP_FN=$(sed -n '/^ensureXrayHandshakePolicy() {/,/^}/p' install.sh)
assert_contains "${HP_FN}" "ensureXrayHandshakePolicy() {" "抽到握手超时修正的函数原文"
# run_hp JSON|none → 先写 12_policy.json（none 不建），跑一次，打印 rc 与 levels."0"（文件不在打印 absent）
run_hp() {
    rm -rf "${HP_ROOT}" && mkdir -p "${HP_ROOT}/xray/conf"
    [[ "$1" == none ]] || printf '%s\n' "$1" >"${HP_ROOT}/xray/conf/12_policy.json"
    env PROXY_AGENT_DIR="${HP_ROOT}" HP_FN="${HP_FN}" bash -c '
        source lib/constants.sh; source lib/utils.sh; source lib/json-utils.sh
        t() { printf "%s" "$1"; }
        eval "${HP_FN}"
        ensureXrayHandshakePolicy >/dev/null; echo "rc=$?"
        if [[ -f "${XRAY_CONF_DIR}/12_policy.json" ]]; then jq -Sc ".policy.levels.\"0\"" "${XRAY_CONF_DIR}/12_policy.json"; else echo absent; fi'
}
for _hs in 1 3 4; do
    assert_equals $'rc=0\n{"connIdle":280,"statsUserDownlink":true,"statsUserUplink":true}' \
        "$(run_hp '{"policy":{"levels":{"0":{"handshake":'"${_hs}"',"connIdle":280,"statsUserUplink":true,"statsUserDownlink":true}}}}')" \
        "握手超时：脚本写的 ${_hs} 秒删掉，connIdle 与拼车的统计开关原样"
done
assert_equals $'rc=0\n{"connIdle":280,"handshake":30}' "$(run_hp '{"policy":{"levels":{"0":{"handshake":30,"connIdle":280}}}}')" \
    "握手超时：1–4 之外的值当作手改的，不动"
run_hp '{"policy":{"levels":{"0":{"connIdle":280}}}}' >/dev/null
assert_equals "" "$(ls "${HP_ROOT}/xray/conf" | grep -v '^12_policy.json$')" "握手超时：没有 handshake 时不改写、不留备份与临时文件"
assert_equals $'rc=0\nabsent' "$(run_hp none)" "握手超时：12_policy.json 不在时不新建"
assert_contains "$(sed -n '/^handleXray() {/,/^}/p' install.sh)" "ensureXrayHandshakePolicy" "handleXray start 前挂了握手超时修正（存量机器靠它改掉）"
_hsNew=$(sed -n '/12_policy.json" \]\]; then/,/^EOF/p' install.sh)
assert_contains "${_hsNew}" '"connIdle"' "抽到新装写 12_policy.json 的那段"
assert_equals "0" "$(grep -c handshake <<<"${_hsNew}")" "新装写的 12_policy.json 不带 handshake"

# --- 菜单 18：用内核自带的模块开 BBR、TCP 缓冲区优化（sysctl 是桩，/etc 与 /proc/meminfo 换到临时目录，原文执行）---
BB_ROOT="${MOCK_ROOT}/bbr.root"
BB_FN=$(sed -n '/^bbrInstall() {/,/^}/p;/^sysctlOtherFiles() {/,/^}/p;/^enableBBR() {/,/^}/p;/^bbrInstallHint() {/,/^}/p;/^optimizeTCPBuffers() {/,/^}/p' install.sh \
    | sed "s#/etc/sysctl.d#${BB_ROOT}/sysctl.d#g; s#/etc/sysctl.conf#${BB_ROOT}/sysctl.conf#g; s#/proc/meminfo#${BB_ROOT}/meminfo#g")
assert_equals "5" "$(grep -cE '^(bbrInstall|sysctlOtherFiles|enableBBR|bbrInstallHint|optimizeTCPBuffers)\(\) \{$' <<<"${BB_FN}")" "菜单 18：抽到五个函数原文"
# run_bb CC QDISC AVAIL CALL... → 当前拥塞控制与默认队列是 CC / QDISC，内核只认 AVAIL 里的拥塞控制；跑 CALL，
# 打印输出、rc、之后的 CC|QDISC、sysctl.d 里的文件名。BB_MEM 是内存（MB）。三类写不进的键（空格分隔）：
# BB_MISSING 不存在，BB_RO 写入报错，BB_RO_SILENT 写入返回 0 但值没变（BusyBox 的 sysctl）。BB_KEEP 非空时不清上一轮的目录，
# BB_TCPMEM 是跑之前内核里的 tcp_mem（三个数，页）
run_bb() {
    [[ -n "${BB_KEEP:-}" ]] || rm -rf "${BB_ROOT}"
    mkdir -p "${BB_ROOT}/sysctl.d" "${BB_ROOT}/state"
    printf '%s' "$1" >"${BB_ROOT}/state/net.ipv4.tcp_congestion_control"
    printf '%s' "$2" >"${BB_ROOT}/state/net.core.default_qdisc"
    printf 'MemTotal:       %s kB\nMemFree:        1 kB\n' "$((${BB_MEM:-1500} * 1024))" >"${BB_ROOT}/meminfo"
    [[ -n "${BB_OTHER:-}" ]] && printf '%s\n' "${BB_OTHER}" >"${BB_ROOT}/sysctl.d/99-sysctl.conf"
    [[ -n "${BB_TCPMEM:-}" ]] && printf '%s' "${BB_TCPMEM}" >"${BB_ROOT}/state/net.ipv4.tcp_mem"
    env BB_ROOT="${BB_ROOT}" BB_FN="${BB_FN}" BB_AVAIL="$3" BB_MISSING="${BB_MISSING:-}" BB_RO="${BB_RO:-}" BB_RO_SILENT="${BB_RO_SILENT:-}" bash -c '
        source lib/constants.sh; source lib/utils.sh
        t() { printf "%s" "$1"; [[ $# -gt 1 ]] && printf " %s" "${@:2}"; return 0; }
        menu() { echo MENU; }
        getconf() { echo 4096; }
        sysctl() {
            local k v line rc=0
            case "$1" in
                -n) [[ " ${BB_MISSING} " != *" $2 "* && -f "${BB_ROOT}/state/$2" ]] && cat "${BB_ROOT}/state/$2" && echo ;;
                -w) k=${2%%=*}; v=${2#*=}
                    [[ " ${BB_MISSING} ${BB_RO} " != *" ${k} "* ]] || return 255
                    [[ " ${BB_RO_SILENT} " == *" ${k} "* ]] || printf "%s" "${v// /	}" >"${BB_ROOT}/state/${k}" ;;
                -p) while IFS= read -r line; do
                        [[ "${line}" =~ ^([a-z0-9_.]+)\ =\ (.*)$ ]] || continue
                        k=${BASH_REMATCH[1]}; v=${BASH_REMATCH[2]}
                        if [[ "${k}" == net.ipv4.tcp_congestion_control && " ${BB_AVAIL} " != *" ${v} "* ]]; then rc=255; continue; fi
                        printf "%s" "${v}" >"${BB_ROOT}/state/${k}"
                    done <"$2"; return "${rc}" ;;
            esac
        }
        eval "${BB_FN}"
        shift 3; "$@"; echo "rc=$?"
        echo "$(cat "${BB_ROOT}/state/net.ipv4.tcp_congestion_control")|$(cat "${BB_ROOT}/state/net.core.default_qdisc")"
        ls "${BB_ROOT}/sysctl.d" | paste -sd, -' _ "$@" 2>&1
}
_bb=$(run_bb cubic fq_codel "reno cubic bbr" enableBBR)
assert_contains "${_bb}" "BBR_ENABLED ${BB_ROOT}/sysctl.d/99-proxy-agent-bbr.conf" "开 BBR：报已开启、文件在哪"
assert_contains "${_bb}" "BBR_FQ_LATER" "开 BBR：说明 fq 要重启后才用到已有网卡"
assert_contains "${_bb}" $'rc=0\nbbr|fq\n99-proxy-agent-bbr.conf' "开 BBR：立即生效，只多一个自己的文件"
assert_equals $'net.core.default_qdisc = fq\nnet.ipv4.tcp_congestion_control = bbr' "$(cat "${BB_ROOT}/sysctl.d/99-proxy-agent-bbr.conf")" "开 BBR：文件里只有这两项"
_bb=$(run_bb bbr fq "reno cubic bbr" enableBBR)
assert_contains "${_bb}" "BBR_ALREADY_ON" "开 BBR：已经是 bbr + fq 就说开着"
assert_equals $'rc=0\nbbr|fq' "$(tail -n 2 <<<"${_bb}")" "开 BBR：已经开着时不写文件，返回 0"
assert_equals "" "$(ls "${BB_ROOT}/sysctl.d")" "开 BBR：已经开着时 sysctl.d 里没有新文件"
# 容器不在初始网络命名空间：读不到 default_qdisc（桩里是空串），只写拥塞控制，sysctl -p 不会因为它失败
_bb=$(run_bb cubic "" "reno cubic bbr" enableBBR)
assert_equals $'rc=0\nbbr|' "$(grep -A1 '^rc=' <<<"${_bb}")" "开 BBR（读不到默认队列）：照样开成"
assert_equals "net.ipv4.tcp_congestion_control = bbr|0" \
    "$(cat "${BB_ROOT}/sysctl.d/99-proxy-agent-bbr.conf")|$(grep -c BBR_FQ_LATER <<<"${_bb}")" "开 BBR（读不到默认队列）：只写拥塞控制，不提 fq"
assert_contains "$(run_bb bbr "" "cubic bbr" enableBBR)" "BBR_ALREADY_ON" "开 BBR（读不到默认队列）：已经是 bbr 就说开着"
_bb=$(run_bb cubic fq_codel "reno cubic" enableBBR)
assert_contains "${_bb}" "BBR_ENABLE_FAILED" "开 BBR：内核不认 bbr（容器、没有模块）时报开不了"
assert_equals $'rc=1\ncubic|fq_codel' "$(tail -n 2 <<<"${_bb}")" "开 BBR：失败时返回 1，已经改掉的默认队列也还原"
assert_equals "" "$(ls "${BB_ROOT}/sysctl.d")" "开 BBR：失败时删掉自己写的文件"
_bb=$(run_bb cubic fq_codel "reno cubic bbr" eval 'rmdir "${BB_ROOT}/sysctl.d" && enableBBR')
assert_equals "1|0|rc=1|cubic|fq_codel" \
    "$(grep -c "BBR_WRITE_FAILED ${BB_ROOT}/sysctl.d/99-proxy-agent-bbr.conf" <<<"${_bb}")|$(grep -c BBR_ENABLE_FAILED <<<"${_bb}")|$(grep -A1 '^rc=' <<<"${_bb}" | paste -sd'|' -)" \
    "开 BBR：没有 sysctl.d 目录时报写不进哪个文件（不说多半是容器），返回 1，什么都没改"
_bb=$(BB_OTHER="net.ipv4.tcp_congestion_control = cubic" run_bb cubic fq_codel "reno cubic bbr" enableBBR)
assert_contains "${_bb}" "SYSCTL_OTHER_FILES ${BB_ROOT}/sysctl.d/99-sysctl.conf" "开 BBR：别的文件也设了拥塞控制就列出来（开机时可能盖掉）"
_bb=$(run_bb cubic fq_codel "reno cubic bbr" enableBBR)
assert_equals "0" "$(grep -c SYSCTL_OTHER_FILES <<<"${_bb}")" "开 BBR：只有自己的文件时不提示"
assert_contains "$(run_bb cubic fq_codel "cubic bbr" bbrInstallHint)" "BBR_INSTALL_HINT cubic" "装完提示：拥塞控制不是 bbr 时提示去菜单 18"
assert_equals "0" "$(run_bb bbr fq "cubic bbr" bbrInstallHint | grep -c BBR_INSTALL_HINT)" "装完提示：已经是 bbr 不提示"
assert_contains "$(sed -n '/^checkGFWStatue() {/,/^}/p' install.sh)" "bbrInstallHint" "装完验证服务启动之后挂了 BBR 提示"
assert_equals "0" "$(grep -cE 'ylx2016|tcpx' install.sh)" "菜单 18 不再下载执行第三方的 tcpx.sh"
BB_TUNE="${BB_ROOT}/sysctl.d/99-proxy-agent-tcp.conf"
for _mc in 400:8388608:9600:12800:19200 800:16777216:19200:25600:38400 1500:33554432:36000:48000:72000 4000:67108864:96000:128000:192000; do
    _mem=${_mc%%:*}
    _mc=${_mc#*:}
    _tm=${_mc#*:}
    _mc="${_mem}:${_mc%%:*}"
    _bb=$(BB_MEM=${_mem} run_bb bbr fq "cubic bbr" optimizeTCPBuffers)
    _conf=$(cat "${BB_TUNE}")
    assert_equals "131072|16384|0" \
        "$(awk '/^net.ipv4.tcp_rmem/{print $4}' <<<"${_conf}")|$(awk '/^net.ipv4.tcp_notsent_lowat/{print $3}' <<<"${_conf}")|$(grep -cE '^(fs.file-max|vm.swappiness|net.ipv4.tcp_tw_reuse|net.ipv4.tcp_fastopen)' <<<"${_conf}")" \
        "缓冲区优化（${_mem} MB）：初始接收缓冲不低于内核默认，补 notsent_lowat，不写 file-max / swappiness / tw_reuse / fastopen"
    assert_equals "${_mc#*:}|4096 65536 ${_mc#*:}|12" \
        "$(awk '/^net.core.rmem_max/{print $3}' <<<"${_conf}")|$(sed -n 's/^net.ipv4.tcp_wmem = //p' <<<"${_conf}")|$(grep -c '^net\.' <<<"${_conf}")" \
        "缓冲区优化（${_mem} MB）：单连接上限按内存分档，各档的发送缓冲初值一样，十二项都写进文件"
    assert_equals "net.ipv4.tcp_mem = ${_tm//:/ }" "$(grep '^net.ipv4.tcp_mem' <<<"${_conf}")" \
        "缓冲区优化（${_mem} MB）：全机 TCP 内存的三道线按内存放到内核默认的两倍（内存的 3/32、1/8、3/16，单位是页）"
    assert_contains "${_bb}" "TCP_TUNE_APPLIED 12 ${BB_TUNE} ${_mem} $((${_mc#*:} / 1048576))" "缓冲区优化（${_mem} MB）：报应用了几项、写在哪、按多少内存取的上限"
done
assert_equals "0|rc=0" "$(grep -c 'TCP_TUNE_SKIPPED\|SYSCTL_OTHER_FILES\|TCP_TUNE_NO_BBR' <<<"${_bb}")|$(grep '^rc=' <<<"${_bb}")" "缓冲区优化：全写得进、已经是 bbr、别处没设同样的键时只有一行结果"
# 容器不在初始网络命名空间：netdev_max_backlog 不存在，rmem_max / wmem_max 只读。以前整份 sysctl -p 报「配置应用失败」，其实别的已生效
_bb=$(BB_MISSING="net.core.netdev_max_backlog net.ipv4.tcp_mem" BB_RO="net.core.rmem_max net.core.wmem_max" run_bb bbr "" "cubic bbr" optimizeTCPBuffers)
assert_contains "${_bb}" "TCP_TUNE_APPLIED 8 ${BB_TUNE}" "缓冲区优化（容器）：写得进的八项照样应用，不报失败"
assert_contains "${_bb}" "TCP_TUNE_SKIPPED net.core.rmem_max net.core.wmem_max net.core.netdev_max_backlog net.ipv4.tcp_mem" "缓冲区优化（容器）：写不进的四项列出来"
assert_equals "rc=0|8|0|4096	131072	33554432" \
    "$(grep '^rc=' <<<"${_bb}")|$(grep -c '^net\.' "${BB_TUNE}")|$(grep -cE '^net\.(core\.(rmem_max|wmem_max|netdev_max_backlog)|ipv4\.tcp_mem)' "${BB_TUNE}")|$(cat "${BB_ROOT}/state/net.ipv4.tcp_rmem")" \
    "缓冲区优化（容器）：返回 0，文件里只有生效的八项（开机时 sysctl 不再为那四项报错），生效的值确实写进了内核"
_bb=$(BB_RO_SILENT="net.core.somaxconn" run_bb bbr fq "cubic bbr" optimizeTCPBuffers)
assert_equals "1|0" "$(grep -c 'TCP_TUNE_SKIPPED net.core.somaxconn' <<<"${_bb}")|$(grep -c '^net.core.somaxconn' "${BB_TUNE}")" \
    "缓冲区优化：sysctl -w 返回 0 而值没变（BusyBox）也算没写进，读回对不上就不进文件"
_bbAll="net.ipv4.tcp_mem net.core.rmem_max net.core.wmem_max net.ipv4.tcp_rmem net.ipv4.tcp_wmem net.core.somaxconn net.ipv4.tcp_max_syn_backlog net.core.netdev_max_backlog net.ipv4.tcp_fin_timeout net.ipv4.tcp_slow_start_after_idle net.ipv4.tcp_mtu_probing net.ipv4.tcp_notsent_lowat"
_bb=$(BB_RO="${_bbAll}" run_bb bbr fq "cubic bbr" optimizeTCPBuffers)
assert_equals "TCP_TUNE_FAILED|rc=1|" "$(grep -o 'TCP_TUNE_FAILED' <<<"${_bb}")|$(grep '^rc=' <<<"${_bb}")|$(ls "${BB_ROOT}/sysctl.d")" "缓冲区优化：一项都写不进时报失败、返回 1、不留文件"
_bb=$(run_bb bbr fq "cubic bbr" eval 'rmdir "${BB_ROOT}/sysctl.d" && optimizeTCPBuffers')
assert_equals "1|0|rc=1" "$(grep -c "TCP_TUNE_WRITE_FAILED ${BB_TUNE}" <<<"${_bb}")|$(grep -c 'TCP_TUNE_FAILED' <<<"${_bb}")|$(grep '^rc=' <<<"${_bb}")" \
    "缓冲区优化：没有 sysctl.d 目录时报参数已生效、写不进哪个文件，不说一项都写不进"
# 旧版每跑一次留一个 .bak.<时间>；别的文件也设了同样的键时提醒
run_bb bbr fq "cubic bbr" optimizeTCPBuffers >/dev/null
: >"${BB_TUNE}.bak.20261201010101"; : >"${BB_TUNE}.bak.20261202020202"
_bb=$(BB_KEEP=1 BB_OTHER="net.core.rmem_max = 212992" run_bb bbr fq "cubic bbr" optimizeTCPBuffers)
assert_equals "99-proxy-agent-tcp.conf,99-sysctl.conf" "$(tail -n 1 <<<"${_bb}")" "缓冲区优化：重跑不再留备份，旧版留下的 .bak.* 一并清掉"
assert_contains "${_bb}" "SYSCTL_OTHER_FILES ${BB_ROOT}/sysctl.d/99-sysctl.conf" "缓冲区优化：别的文件也设了其中的键就列出来（开机时排在后面的生效）"
_bb=$(run_bb cubic fq "cubic bbr" optimizeTCPBuffers <<<"n")
assert_equals "1|rc=0|" "$(grep -c 'TCP_TUNE_NO_BBR cubic' <<<"${_bb}")|$(grep '^rc=' <<<"${_bb}")|$(ls "${BB_ROOT}/sysctl.d")" "缓冲区优化：不是 bbr 时先提示，答 n 就什么都不改"
_bb=$(run_bb cubic fq "cubic bbr" optimizeTCPBuffers <<<"y")
assert_contains "${_bb}" "TCP_TUNE_APPLIED 12" "缓冲区优化：不是 bbr 时答 y 照常应用"
_bb=$(BB_TCPMEM="100000	200000	300000" run_bb bbr fq "cubic bbr" optimizeTCPBuffers)
assert_equals "1|0|100000	200000	300000" "$(grep -c 'TCP_TUNE_APPLIED 11 ' <<<"${_bb}")|$(grep -c '^net.ipv4.tcp_mem' "${BB_TUNE}")|$(cat "${BB_ROOT}/state/net.ipv4.tcp_mem")" \
    "缓冲区优化：tcp_mem 已经被别处设得更高时不碰它，也不写进文件"
run_bb bbr fq "cubic bbr" optimizeTCPBuffers >/dev/null
BB_KEEP=1 run_bb bbr fq "cubic bbr" optimizeTCPBuffers >/dev/null
assert_equals "1" "$(grep -c '^net.ipv4.tcp_mem = 36000 48000 72000$' "${BB_TUNE}")" "缓冲区优化：重跑时 tcp_mem 那一行还在（当前值等于目标值不算「别处设得更高」，否则重启后就丢了）"
_bb=$(BB_MEM=0 run_bb bbr fq "cubic bbr" optimizeTCPBuffers)
assert_equals "TCP_TUNE_NO_MEM|rc=1" "$(grep -o 'TCP_TUNE_NO_MEM' <<<"${_bb}")|$(grep '^rc=' <<<"${_bb}")" "缓冲区优化：读不到内存就不改，返回 1"
_bb=$(run_bb bbr fq "cubic bbr" bbrInstall <<<"3")
assert_contains "${_bb}" "BBR_MENU_STATUS bbr fq" "菜单 18：先报当前的拥塞控制与默认队列"
assert_contains "${_bb}" "TCP_TUNE_STATUS_OFF" "菜单 18：缓冲区优化没用过时照实说"
assert_contains "${_bb}" "MENU" "菜单 18：选返回就回主菜单"
run_bb bbr fq "cubic bbr" optimizeTCPBuffers >/dev/null
assert_contains "$(BB_KEEP=1 run_bb bbr fq "cubic bbr" bbrInstall <<<"3")" "TCP_TUNE_STATUS_ON 12 ${BB_TUNE}" "菜单 18：用过缓冲区优化时报写了几项、文件在哪"
assert_contains "$(run_bb cubic "" "cubic bbr" bbrInstall <<<"3")" "BBR_MENU_STATUS cubic -" "菜单 18：读不到默认队列（容器）时显示 -"
# 只有 15 采信 XFF，而且要 nginx 给它发的是 $remote_addr；1 / 3 经回落进来，XFF 只会是客户端写的，脚本写过的信任删掉（原文执行）
XF_FN=$(sed -n '/^nginxConfSed() {/,/^}/p;/^ensureXhttpNginxXff() {/,/^}/p;/^ensureXhttpNginxUpload() {/,/^}/p;/^ensureXrayTrustedXff() {/,/^}/p' install.sh)
assert_equals "4" "$(grep -cE '^(nginxConfSed|ensureXhttpNginxXff|ensureXhttpNginxUpload|ensureXrayTrustedXff)\(\) \{$' <<<"${XF_FN}")" "XFF 与 15 的上传窗口：抽到四个函数原文"
# run_xf NGINX JSON1 JSON3 JSON15 → NGINX 是 alone.conf 里 15 那行的写法（old 旧版、new 现在的、none 没有这个文件），三个 JSON 依次写成
# 1 / 3 / 15 的入站（none 不建）。打印 rc、三个文件、alone.conf 里那一行、nginx 收到的命令、备份删没删，| 分隔。
# XF_RUNNING 让 nginx 在跑，XF_T_RC / XF_RELOAD_RC 是 nginx -t 与 reload 的返回码
run_xf() {
    local f i=0 json=("${@:2}")
    rm -rf "${DS_ROOT}" && mkdir -p "${DS_ROOT}/xray/conf" "${DS_ROOT}/nginx"
    for f in 03_VLESS_WS_inbounds.json 05_VMess_WS_inbounds.json 15_VLESS_XHTTP_TLS_inbounds.json; do
        [[ "${json[i]}" == none ]] || printf '%s\n' "${json[i]}" >"${DS_ROOT}/xray/conf/${f}"
        i=$((i + 1))
    done
    case "$1" in
    old) printf '%s\n' 'location /abcxhttp/ {' '		grpc_set_header X-Forwarded-For $proxy_add_x_forwarded_for;' '		grpc_pass grpc://127.0.0.1:31305;' '	}' >"${DS_ROOT}/nginx/alone.conf" ;;
    new) printf '%s\n' 'location /abcxhttp/ {' '		grpc_set_header X-Forwarded-For $remote_addr;' '		grpc_pass grpc://127.0.0.1:31305;' '	}' >"${DS_ROOT}/nginx/alone.conf" ;;
    esac
    env PROXY_AGENT_DIR="${DS_ROOT}" XF_FN="${XF_FN}" XF_RUNNING="${XF_RUNNING:-}" XF_T_RC="${XF_T_RC:-0}" XF_RELOAD_RC="${XF_RELOAD_RC:-0}" bash -c '
        source lib/constants.sh; source lib/utils.sh; source lib/json-utils.sh; source lib/protocol-registry.sh
        eval "${XF_FN}"
        nginxConfigPath="${PROXY_AGENT_DIR}/nginx/"
        nginx() {
            echo "nginx $*" >>"${PROXY_AGENT_DIR}/nginx.log"
            [[ "$1" != -t ]] || return "${XF_T_RC}"; [[ "$1" != -s ]] || return "${XF_RELOAD_RC}"
        }
        nginxPids() { [[ -z "${XF_RUNNING}" ]] || echo 42; }
        ensureXrayTrustedXff; echo "rc=$?"
        for id in 1 3 15; do jq -c . "${XRAY_CONF_DIR}/$(getProtocolConfigFileName "${id}")" 2>/dev/null || echo none; done
        grep -o "grpc_set_header X-Forwarded-For [^;]*;" "${nginxConfigPath}alone.conf" 2>/dev/null || echo none
        paste -sd, "${PROXY_AGENT_DIR}/nginx.log" 2>/dev/null || echo -
        [[ -e "${nginxConfigPath}alone.conf.fix.bak" ]] && echo bak-left || echo no-bak' | paste -sd'|' -
}
_xfWs='{"inbounds":[{"port":31297,"protocol":"vless","settings":{"clients":[{"id":"a1","email":"alice-VLESS_WS"}],"decryption":"none"},"streamSettings":{"network":"ws","wsSettings":{"acceptProxyProtocol":true,"path":"/abcws"}}}]}'
_xfVm='{"inbounds":[{"port":31299,"protocol":"vmess","settings":{"clients":[{"id":"a1","alterId":0}]},"streamSettings":{"network":"ws","sockopt":{"mark":7},"wsSettings":{"path":"/abcvws"}}}]}'
_xfXt='{"inbounds":[{"settings":{"clients":[],"decryption":"mlkem768x25519plus.native.600s.k","flow":"xtls-rprx-vision"},"streamSettings":{"network":"xhttp"}}]}'
_xfWsTr='{"inbounds":[{"port":31297,"protocol":"vless","settings":{"clients":[{"id":"a1","email":"alice-VLESS_WS"}],"decryption":"none"},"streamSettings":{"network":"ws","wsSettings":{"acceptProxyProtocol":true,"path":"/abcws"},"sockopt":{"trustedXForwardedFor":["X-Forwarded-For"]}}}]}'
_xfVmTr='{"inbounds":[{"port":31299,"protocol":"vmess","settings":{"clients":[{"id":"a1","alterId":0}]},"streamSettings":{"network":"ws","sockopt":{"mark":7,"trustedXForwardedFor":["X-Forwarded-For"]},"wsSettings":{"path":"/abcvws"}}}]}'
_xfXtTr='{"inbounds":[{"settings":{"clients":[],"decryption":"mlkem768x25519plus.native.600s.k","flow":"xtls-rprx-vision"},"streamSettings":{"network":"xhttp","sockopt":{"trustedXForwardedFor":["X-Forwarded-For"]}}}]}'
_xfOld='grpc_set_header X-Forwarded-For $proxy_add_x_forwarded_for;'
_xfNew='grpc_set_header X-Forwarded-For $remote_addr;'
assert_equals "rc=0|${_xfWs}|${_xfVm}|${_xfXtTr}|${_xfNew}|nginx -t,nginx -s reload|no-bak" "$(XF_RUNNING=1 run_xf old "${_xfWs}" "${_xfVm}" "${_xfXt}")" \
    "XFF（1.5.8 装的）：nginx 改发 \$remote_addr 并 reload，之后 15 才补上信任；1 / 3 不补，15 的加密开关与其余内容原样"
assert_equals "rc=0|${_xfWs}|${_xfVm}|${_xfXtTr}|${_xfNew}|nginx -t,nginx -s reload|no-bak" "$(XF_RUNNING=1 run_xf old "${_xfWs}" "${_xfVm}" "${_xfXtTr}")" \
    "XFF（1.5.8 装的 15 经 1.5.9 补过信任、nginx 还是旧写法）：nginx 改过来，15 的信任留着"
assert_equals "rc=0|${_xfWs}|${_xfVm}|${_xfXtTr}|${_xfNew}|-|no-bak" "$(run_xf new "${_xfWsTr}" "${_xfVmTr}" "${_xfXtTr}")" \
    "XFF（1.5.9 装的）：1 / 3 上脚本写的信任删掉，sockopt 空了一起删、还有别的字段（mark）就留着；15 不动，nginx 不碰"
assert_equals "rc=0|${_xfWs}|${_xfVm}|${_xfXt}|${_xfOld}|nginx -t|no-bak" "$(XF_RUNNING=1 XF_T_RC=1 run_xf old "${_xfWs}" "${_xfVm}" "${_xfXtTr}")" \
    "XFF：改完 nginx -t 不过就逐字还原、不 reload；nginx 仍发客户端的 XFF，15 上脚本写的信任删掉"
assert_equals "rc=0|${_xfWs}|${_xfVm}|${_xfXt}|${_xfOld}|nginx -t,nginx -s reload|no-bak" "$(XF_RUNNING=1 XF_RELOAD_RC=1 run_xf old "${_xfWs}" "${_xfVm}" "${_xfXt}")" \
    "XFF：reload 不成也还原（在跑的 nginx 还是旧配置），15 不补信任"
assert_equals "rc=0|${_xfWs}|${_xfVm}|${_xfXtTr}|${_xfNew}|nginx -t|no-bak" "$(run_xf old "${_xfWs}" "${_xfVm}" "${_xfXt}")" \
    "XFF：nginx 没在跑就只改文件、过 nginx -t，不替机主拉起"
assert_equals "rc=0|${_xfWs}|${_xfVm}|${_xfXtTr}|none|-|no-bak" "$(run_xf none "${_xfWsTr}" "${_xfVm}" "${_xfXtTr}")" \
    "XFF：读不到 alone.conf 时 15 不动（分不清 nginx 发的是什么），1 / 3 照删"
assert_equals "rc=0|${_xfWs}|${_xfVm}|${_xfXt}|none|-|no-bak" "$(run_xf none "${_xfWs}" "${_xfVm}" "${_xfXt}")" \
    "XFF：读不到 alone.conf 时也不给 15 补信任"
_xfWsOwn='{"inbounds":[{"streamSettings":{"network":"ws","sockopt":{"trustedXForwardedFor":["CF-Connecting-IP"]}}}]}'
_xfVmOwn='{"inbounds":[{"streamSettings":{"network":"ws","sockopt":{"trustedXForwardedFor":[]}}}]}'
_xfXtOwn='{"inbounds":[{"settings":{},"streamSettings":{"sockopt":{"mark":1,"trustedXForwardedFor":["X-Real-IP"]}}}]}'
assert_equals "rc=0|${_xfWsOwn}|${_xfVmOwn}|${_xfXtOwn}|${_xfOld}|nginx -t|no-bak" "$(XF_T_RC=1 run_xf old "${_xfWsOwn}" "${_xfVmOwn}" "${_xfXtOwn}")" \
    "XFF：机主自己写的别的值、空列表都不动（nginx 没改成也一样）"
assert_equals "rc=0|none|none|none|${_xfNew}|-|no-bak" "$(run_xf new none none none)" "XFF：三个都没装时什么都不建"
assert_contains "$(sed -n '/^handleXray() {/,/^}/p' install.sh)" "ensureXrayTrustedXff" "handleXray start 前挂了 XFF 的修正"
# 15 的上传窗口：旧版写的 alone.conf 没有 http2_body_preread_size 与 client_body_buffer_size，Xray 启动前补上（原文执行，nginx 是桩）。
# run_bf CONF → alone.conf 写成 CONF（none 不建）；打印 rc、改完的文件（换行记成 ~）、nginx 收到的命令、备份留没留，| 分隔
run_bf() {
    rm -rf "${DS_ROOT}" && mkdir -p "${DS_ROOT}/nginx"
    [[ "$1" == none ]] || printf '%s\n' "$1" >"${DS_ROOT}/nginx/alone.conf"
    env PROXY_AGENT_DIR="${DS_ROOT}" XF_FN="${XF_FN}" XF_RUNNING="${XF_RUNNING:-}" XF_T_RC="${XF_T_RC:-0}" XF_RELOAD_RC="${XF_RELOAD_RC:-0}" bash -c '
        source lib/constants.sh; source lib/utils.sh
        eval "${XF_FN}"
        nginxConfigPath="${PROXY_AGENT_DIR}/nginx/"
        nginx() {
            echo "nginx $*" >>"${PROXY_AGENT_DIR}/nginx.log"
            [[ "$1" != -t ]] || return "${XF_T_RC}"; [[ "$1" != -s ]] || return "${XF_RELOAD_RC}"
        }
        nginxPids() { [[ -z "${XF_RUNNING}" ]] || echo 42; }
        ensureXhttpNginxUpload; echo "rc=$?"
        if [[ -f "${nginxConfigPath}alone.conf" ]]; then tr "\n" "~" <"${nginxConfigPath}alone.conf"; echo; else echo none; fi
        paste -sd, "${PROXY_AGENT_DIR}/nginx.log" 2>/dev/null || echo -
        [[ -e "${nginxConfigPath}alone.conf.fix.bak" ]] && echo bak-left || echo no-bak' | paste -sd'|' -
}
_bfPass="grpc_pass grpc://127.0.0.1:${XHTTP_TLS_LOCAL_PORT:-31307};"
_bfOld=$'server {\n\tlocation /abcxhttp/ {\n\t\tclient_max_body_size 0;\n\t\tgrpc_set_header X-Forwarded-For $remote_addr;\n\t\t'"${_bfPass}"$'\n\t}\n}'
_bfNew=$'server {\n\thttp2_body_preread_size 1m;\n\tlocation /abcxhttp/ {\n\t\tclient_max_body_size 0;\n\t\tgrpc_set_header X-Forwarded-For $remote_addr;\n\t\tclient_body_buffer_size 1m;\n\t\t'"${_bfPass}"$'\n\t}\n}'
_bfGrpc=$'server {\n\tlocation /abcgrpc {\n\t\tgrpc_pass grpc://127.0.0.1:31301;\n\t}\n}'
bf_flat() { printf '%s\n' "$1" | tr '\n' '~'; }
assert_equals "rc=0|$(bf_flat "${_bfNew}")|nginx -t,nginx -s reload|no-bak" "$(XF_RUNNING=1 run_bf "${_bfOld}")" \
    "15 的上传窗口（旧版装的）：http2_body_preread_size 补在 location 前一行、client_body_buffer_size 补在 grpc_pass 前一行，缩进一致，别的行不动，nginx 过 -t 后 reload"
assert_equals "rc=0|$(bf_flat "${_bfNew}")|nginx -t|no-bak" "$(run_bf "${_bfOld}")" "15 的上传窗口：nginx 没在跑就只改文件、过 nginx -t，不替机主拉起"
assert_equals "rc=0|$(bf_flat "${_bfOld}")|nginx -t|no-bak" "$(XF_RUNNING=1 XF_T_RC=1 run_bf "${_bfOld}")" "15 的上传窗口：改完 nginx -t 不过就逐字还原、不 reload"
assert_equals "rc=0|$(bf_flat "${_bfOld}")|nginx -t,nginx -s reload|no-bak" "$(XF_RUNNING=1 XF_RELOAD_RC=1 run_bf "${_bfOld}")" "15 的上传窗口：reload 不成也还原（在跑的 nginx 还是旧配置）"
assert_equals "rc=0|$(bf_flat "${_bfNew}")|-|no-bak" "$(XF_RUNNING=1 run_bf "${_bfNew}")" "15 的上传窗口：两项都有的不动，nginx 不碰"
assert_equals "rc=0|$(bf_flat "${_bfNew}")|nginx -t,nginx -s reload|no-bak" "$(XF_RUNNING=1 run_bf "${_bfNew/$'\thttp2_body_preread_size 1m;\n'/}")" "15 的上传窗口：只缺 http2_body_preread_size 的只补它，另一项不重复加"
assert_equals "rc=0|$(bf_flat "${_bfGrpc}")|-|no-bak" "$(XF_RUNNING=1 run_bf "${_bfGrpc}")" "15 的上传窗口：没装 15（只有别的 grpc_pass）时不动"
assert_equals "rc=0|none|-|no-bak" "$(run_bf none)" "15 的上传窗口：没有 alone.conf 时什么都不建"
assert_contains "$(sed -n '/^handleXray() {/,/^}/p' install.sh)" "ensureXhttpNginxUpload" "handleXray start 前挂了 15 上传窗口的修正（存量机器靠它补上）"
rm -rf "${DS_ROOT}"

# 内核由哪一版脚本起：起成功才记版本，入口与 doctor 据此提示自更新后还没用上的启动前修正（原文执行，进程、服务与重启桩掉）
CS_ROOT="${MOCK_ROOT}/core-started.root"
CS_FNS=$(sed -n '/^markCoreStarted() {/,/^}/p;/^coresStartedByOtherVersion() {/,/^}/p;/^stdinIsTty() {/,/^}/p;/^offerCoreRestart() {/,/^}/p;/^handleXray() {/,/^}/p;/^_doctorRow() {/,/^}/p;/^_doctorSection() {/,/^}/p;/^_doctorCheckCore() {/,/^}/p' install.sh)
assert_equals "8" "$(grep -cE '^(markCoreStarted|coresStartedByOtherVersion|stdinIsTty|offerCoreRestart|handleXray|_doctorRow|_doctorSection|_doctorCheckCore)\(\) \{' <<<"${CS_FNS}")" "抽到内核启动版本相关的 8 个函数原文"
CS_FNS+=$'\n'"$(sed -n '/^chainXrayWired() {/,/^}/p;/^xrayChainSync() {/,/^}/p;/^writeXrayRouting() {/,/^}/p;/^chainAccountReadState() {/,/^}/p;/^chainAccountBridges() {/,/^}/p;/^localBlockApiPort() {/,/^}/p;/^localGlobalAddrs() {/,/^}/p' install.sh)"
# run_cs XRAY SB 片段 → XRAY / SB 为 up 时对应内核在跑，记过的版本写在 xray.ver / sb.ver（none 不建），跑片段并打印输出；reloadCore 打 RELOAD
run_cs() {
    rm -rf "${CS_ROOT}" && mkdir -p "${CS_ROOT}/xray/conf" "${CS_ROOT}/sing-box/conf"
    [[ "$1" == up ]] && touch "${CS_ROOT}/xray.up"
    [[ "$2" == up ]] && touch "${CS_ROOT}/sb.up"
    [[ "${CS_XRAY_VER:-none}" == none ]] || printf '%s\n' "${CS_XRAY_VER}" >"${CS_ROOT}/xray/started_version"
    [[ "${CS_SB_VER:-none}" == none ]] || printf '%s\n' "${CS_SB_VER}" >"${CS_ROOT}/sing-box/started_version"
    env PROXY_AGENT_DIR="${CS_ROOT}" CS_FNS="${CS_FNS}" CS_SIDECAR="${CS_SIDECAR:-}" V2RAY_LANG=en bash -c '
        source lib/i18n.sh; source lib/constants.sh; source lib/utils.sh; source lib/json-utils.sh
        SCRIPT_VERSION=v9.9.9
        echoContent() { printf "%s\n" "$2"; }
        isDryRun() { [[ -n "${DRY_RUN:-}" ]]; }
        xrayDaemonRunning() { [[ -f "${PROXY_AGENT_DIR}/xray.up" ]]; }
        singBoxDaemonRunning() { [[ -f "${PROXY_AGENT_DIR}/sb.up" ]]; }
        singBoxFragmentsHaveInbounds() { [[ -n "${CS_SIDECAR:-}" ]]; }
        reloadCore() { echo RELOAD; }
        for f in ownCoreBinary labelCoreBinary ensureOpenrcNofile removeLegacyAllowInsecure ensureXrayLogPaths ensureXrayAccessLog ensureXrayOcspOff ensureRealityMinClientVer ensureXrayDirectStrategy ensureXrayDirectFinalRules ensureXhttpNginxUpload ensureHttpRedirectTarget ensureCorePortTargets \
            migrateChainEntryState legacyRoutingClear ensureCarpoolXray ensureXrayTrustedXff ensureXrayHandshakePolicy carpoolCollectBeforeStop sleep; do eval "$f() { :; }"; done
        find() { echo found; }
        systemctl() { [[ "$1" == start ]] && touch "${PROXY_AGENT_DIR}/xray.up"; return 0; }
        eval "${CS_FNS}"
        '"$3"
}
run_cs down down 'handleXray start' >/dev/null 2>&1
assert_equals "v9.9.9" "$(cat "${CS_ROOT}/xray/started_version" 2>/dev/null)" "handleXray start 把 Xray 起来了：记下本版脚本的版本"
CS_XRAY_VER=v1.0.0 run_cs up down 'handleXray start' >/dev/null 2>&1
assert_equals "v1.0.0" "$(cat "${CS_ROOT}/xray/started_version")" "handleXray start 时 Xray 已经在跑：进程没换、没读到这次的修正，不改记的版本"
run_cs down down ': >"${XRAY_BIN}"; echo "{\"has_xray\":true}" >"${CHAIN_MULTI_INFO}"; handleXray start' >/dev/null
assert_equals "0|127.0.0.1:31111|tcp,udp:chain_proxy" \
    "$?|$(jq -r '.outbounds[] | select(.tag == "chain_proxy") | .settings.servers[0] | "\(.address):\(.port)"' "${CS_ROOT}/xray/conf/chain_outbound.json" 2>/dev/null)|$(jq -r '.routing.rules[-1] | "\(.network):\(.outboundTag)"' "${CS_ROOT}/xray/conf/09_routing.json")" \
    "handleXray start：保留的出口表已接线，重装时恢复桥出站及 TCP/UDP 兜底路由"
run_cs down down ': >"${XRAY_BIN}"; echo "{\"outbounds\":[{\"tag\":\"z_direct_outbound\",\"protocol\":\"freedom\"}]}" >"${XRAY_CONF_DIR}/z_direct_outbound.json"
    handleXray start && cp "${XRAY_CONF_DIR}/09_routing.json" "${PROXY_AGENT_DIR}/before.json" || exit 1
    echo "{\"outbounds\":[{\"tag\":\"chain_proxy\",\"protocol\":\"socks\"}]}" >"${XRAY_CONF_DIR}/chain_outbound.json"
    handleXray start' >/dev/null
assert_equals "0|clean" "$?|$([[ ! -e "${CS_ROOT}/xray/conf/chain_outbound.json" ]] && cmp -s "${CS_ROOT}/before.json" "${CS_ROOT}/xray/conf/09_routing.json" && echo clean)" \
    "handleXray start：出口表已撤，清掉遗留出站并逐字恢复未接线的路由"
assert_contains "$(sed -n '/^handleSingBox() {/,/^}/p' install.sh | grep -A1 'sing-box启动成功')" 'markCoreStarted "${SINGBOX_STARTED_VERSION_FILE}"' \
    "handleSingBox start（总是先停再合并、再起）起成功后记版本"
assert_equals "Xray" "$(run_cs up down 'coresStartedByOtherVersion')" "在跑的 Xray 没记过版本（旧版脚本起的）：列出来"
assert_equals "" "$(CS_XRAY_VER=v9.9.9 run_cs up down 'coresStartedByOtherVersion')" "在跑的 Xray 是本版起的：不列"
assert_equals "sing-box" "$(CS_XRAY_VER=v9.9.9 CS_SB_VER=v1.5.5 run_cs up up 'coresStartedByOtherVersion')" "只有旁挂的 sing-box 是旧版起的：只列它"
assert_equals "" "$(CS_XRAY_VER=v1.5.5 run_cs down down 'coresStartedByOtherVersion')" "内核没在跑：不列（下次脚本起它时就用上本版的修正）"
_out=$(run_cs up up 'offerCoreRestart; echo "rc=$?"' 2>&1 </dev/null)
assert_contains "${_out}" "Xray / sing-box was started by an older version of this script" "入口：两个内核都是旧版起的，一起说明"
assert_contains "${_out}" "Open pasly in a terminal" "入口：不是终端只提示怎么办"
assert_equals "0" "$(grep -c RELOAD <<<"${_out}")" "入口：不是终端不重启，也不读输入（管道喂给菜单的输入不能被吃掉）"
assert_contains "${_out}" "rc=0" "入口：提示后照常进菜单"
assert_contains "$(printf '\n' | run_cs up down 'stdinIsTty() { return 0; }; offerCoreRestart' 2>&1)" "RELOAD" "入口：终端上回车即重启"
assert_contains "$(printf 'y\n' | run_cs up down 'stdinIsTty() { return 0; }; offerCoreRestart' 2>&1)" "RELOAD" "入口：终端上答 y 重启"
assert_equals "0" "$(printf 'n\n' | run_cs up down 'stdinIsTty() { return 0; }; offerCoreRestart' 2>&1 | grep -c RELOAD)" "入口：终端上答 n 不重启"
assert_equals "" "$(CS_XRAY_VER=v9.9.9 run_cs up down 'stdinIsTty() { return 0; }; offerCoreRestart' 2>&1 </dev/null)" "入口：内核是本版起的，什么都不说、不问"
assert_equals "" "$(DRY_RUN=1 run_cs up down 'offerCoreRestart' 2>&1 </dev/null)" "入口：--dry-run 不提示也不重启"
_out=$(run_cs down down 'markCoreStarted "${PROXY_AGENT_DIR}/nope/started_version"; echo "rc=$?"' 2>&1)
assert_contains "${_out}" "the menu will offer the core restart again" "记不下版本：提示下次还会问"
assert_contains "${_out}" "rc=0" "记不下版本：不让内核的启动报失败"
_out=$(run_cs up down 'coreKind=1; _doctorCheckCore' 2>&1)
assert_contains "${_out}" "Core started by this script version — Xray was started by an older script version" "doctor：Xray 是旧版脚本起的，内核段报 WARN 并说怎么办"
assert_contains "$(CS_XRAY_VER=v9.9.9 run_cs up down 'coreKind=1; _doctorCheckCore' 2>&1)" "Core started by this script version — v9.9.9" "doctor：本版起的，这一行通过并写出版本"
# Xray 机上的旁挂 sing-box（6 / 9、链式的桥与出口靠它）：片段里有入站才查，停了要红
assert_contains "$(CS_SIDECAR=1 run_cs up down 'coreKind=1; _doctorCheckCore' 2>&1)" "[FAIL] Sidecar sing-box process — sing-box not running" "doctor：Xray 在跑、旁挂的 sing-box 停了，报 FAIL（以前内核段全绿）"
assert_contains "$(CS_SIDECAR=1 run_cs up up 'coreKind=1; _doctorCheckCore' 2>&1)" "[PASS] Sidecar sing-box process — sing-box running" "doctor：旁挂在跑，这一行通过"
assert_equals "[FAIL] Core process — not running|[FAIL] Core process — not running" \
    "$({ run_cs down down 'coreKind=1; _doctorCheckCore'; run_cs down down 'coreKind=2; _doctorCheckCore'; } 2>&1 | grep -o '\[[A-Z]*\] Core process — .*' | paste -sd'|' -)" \
    "doctor：Xray、sing-box 内核没在跑都报 FAIL"
assert_equals "0|0" "$(run_cs up down 'coreKind=1; _doctorCheckCore' 2>&1 | grep -c Sidecar)|$(CS_SIDECAR=1 run_cs down up 'coreKind=2; _doctorCheckCore' 2>&1 | grep -c Sidecar)" \
    "doctor：片段里没有入站、或本机就是 sing-box 内核时没有旁挂这一行"
assert_equals "cronFunction offerCoreRestart menu" "$(sed -n '/^# 顶层入口分发/,$p' install.sh | grep -oE '^(cronFunction|offerCoreRestart|menu)$' | paste -sd' ' -)" \
    "入口：定时任务分发之后、菜单之前才问重启（cron 入口不提示）"
assert_contains "$(sed -n '/^updateV2RayAgent() {/,/^}/p' install.sh | grep -A1 'if stdinIsTty; then')" 'exec env PROXY_AGENT_DIR="${PROXY_AGENT_DIR}" /bin/bash "${installDir}/install.sh"' \
    "自更新：终端上更新完直接进新版菜单，由新代码问要不要重启"
rm -rf "${CS_ROOT}"

echo ""

# ============================================================================
# 测试账户删除过滤器语义（镜像 applyAccountChangeAllProtocols 的 delName 过滤器）
# 回归背景：按下标删假定所有协议文件的用户顺序一致；按名字删对每个文件独立匹配，
# 名字是去掉最后一段协议后缀的账户名，三种文件形态（.users / .settings.clients / Reality 07）都要真的删掉
# ============================================================================

echo -e "${YELLOW}=== 测试按名字删除用户的过滤器语义 ===${NC}"

# 与 install.sh 同一条过滤器：$f 是 registry 给的名字字段，$key 是去掉协议后缀的账户名
delete_by_name() {
    jq --arg f "$2" --arg key "$3" "$1"' |= map(select(((.[$f] // "") | sub("-[^-]*$"; "")) != $key))' "${REMOVE_USER_TMP}"
}
REMOVE_USER_TMP="${MOCK_ROOT}/remove_user_semantics.json"

# sing-box 形态（.users，名字段 name）
cat > "${REMOVE_USER_TMP}" << 'EOF'
{"inbounds": [{"type": "vless", "users": [{"uuid": "u-aaa", "name": "alice-VLESS_WS"}, {"uuid": "u-bbb", "name": "bob-VLESS_WS"}]}]}
EOF
assert_equals "u-bbb" "$(delete_by_name '.inbounds[0].users' name alice | jq -r '[.inbounds[0].users[].uuid] | join(",")')" "sing-box .users 形态：按名字删掉 alice，只剩 bob"
assert_equals "u-aaa,u-bbb" "$(delete_by_name '.inbounds[0].users' name alic | jq -r '[.inbounds[0].users[].uuid] | join(",")')" "按名字删：名字是整段比较，前缀 alic 删不掉 alice"

# Xray 形态（.settings.clients，名字段 email；后缀里带 / 也只剥最后一个 - 之后）
cat > "${REMOVE_USER_TMP}" << 'EOF'
{"inbounds": [{"protocol": "vless", "settings": {"clients": [{"id": "u-ccc", "email": "carol-VLESS_TCP/TLS_Vision"}, {"id": "u-ddd", "email": "dave-VLESS_TCP/TLS_Vision"}]}}]}
EOF
assert_equals "u-ccc" "$(delete_by_name '.inbounds[0].settings.clients' email dave | jq -r '[.inbounds[0].settings.clients[].id] | join(",")')" "Xray .settings.clients 形态：按名字删掉 dave，保留 carol"

# Xray Reality 07 形态（clients 在 inbounds[1]），inbounds[0] 的 dokodemo 不动
cat > "${REMOVE_USER_TMP}" << 'EOF'
{"inbounds": [{"port": 443, "protocol": "dokodemo-door", "settings": {}}, {"protocol": "vless", "settings": {"clients": [{"id": "u-eee", "email": "erin-vless_reality_vision"}, {"id": "u-fff", "email": "frank-vless_reality_vision"}]}}]}
EOF
assert_equals "u-fff" "$(delete_by_name '.inbounds[1].settings.clients' email erin | jq -r '[.inbounds[1].settings.clients[].id] | join(",")')" "Reality 07 形态：inbounds[1] 里按名字删掉 erin"
assert_equals "dokodemo-door" "$(delete_by_name '.inbounds[1].settings.clients' email erin | jq -r '.inbounds[0].protocol')" "Reality 07 形态：inbounds[0] 的 dokodemo 分发器不受影响"
assert_equals "false" "$(delete_by_name '.inbounds[1].settings.clients' email erin | jq -r '.inbounds[0].settings | has("clients")')" "Reality 07 形态：dokodemo 的 settings 不长出 clients"

# 默认名是 UUID：两侧都只剥最后一段，带后缀的名剥掉后缀得完整 UUID，裸 UUID 名剥掉自己的末段——
# 各自都能匹配自己（用户列表的 accountAllNames 取名时用同一剥法），不带连字符的名字不受波及
cat > "${REMOVE_USER_TMP}" << 'EOF'
{"inbounds": [{"protocol": "vless", "settings": {"clients": [{"id": "u-ggg", "email": "3fa85f64-5717-4562-b3fc-2c963f66afa6-VLESS_WS"}, {"id": "u-hhh", "email": "3fa85f64-5717-4562-b3fc-2c963f66afa6"}, {"id": "u-iii", "email": "noone"}]}}]}
EOF
assert_equals "u-hhh,u-iii" "$(delete_by_name '.inbounds[0].settings.clients' email 3fa85f64-5717-4562-b3fc-2c963f66afa6 | jq -r '[.inbounds[0].settings.clients[].id] | join(",")')" "按名字删：带后缀的 UUID 名，键是完整 UUID，只删它自己"
assert_equals "u-ggg,u-iii" "$(delete_by_name '.inbounds[0].settings.clients' email 3fa85f64-5717-4562-b3fc | jq -r '[.inbounds[0].settings.clients[].id] | join(",")')" "按名字删：裸 UUID 名，键是剥掉末段的 UUID，自己仍匹配自己"

# naive fronting 的名字段是 username
cat > "${REMOVE_USER_TMP}" << 'EOF'
{"inbounds": [{"type": "naive", "users": [{"username": "ivy-singbox_naive", "password": "u-iii"}, {"username": "jon-singbox_naive", "password": "u-jjj"}]}]}
EOF
assert_equals "jon-singbox_naive" "$(delete_by_name '.inbounds[0].users' username ivy | jq -r '.inbounds[0].users[].username')" "注册表列表(2,10)：按 username 删掉 ivy"

# add 侧不变：整组替换落在 registry 给的路径
cat > "${REMOVE_USER_TMP}" << 'EOF'
{"inbounds": [{"port": 443, "protocol": "dokodemo-door", "settings": {}}, {"protocol": "vless", "settings": {"clients": [{"id": "u-eee", "email": "erin-vless_reality_vision"}]}}]}
EOF
result=$(jq --argjson newClients '[{"id":"u-new","email":"new-vless_reality_vision"}]' '.inbounds[1].settings.clients = $newClients' "${REMOVE_USER_TMP}" | jq -r '.inbounds[1].settings.clients[0].id')
assert_equals "u-new" "${result}" "注册表 add(1,7)：整组替换落在 inbounds[1]"
cat > "${REMOVE_USER_TMP}" << 'EOF'
{"inbounds": [{"type": "vless", "users": [{"uuid": "u-ggg", "name": "gina-VLESS_WS"}]}]}
EOF
result=$(jq --argjson newClients '[{"uuid":"u-1","name":"a"},{"uuid":"u-2","name":"b"},{"uuid":"u-3","name":"c"}]' '.inbounds[0].users = $newClients' "${REMOVE_USER_TMP}" | jq -r '.inbounds[0].users | length')
assert_equals "3" "${result}" "注册表 add(2,*)：整组替换落在 .users"

rm -f "${REMOVE_USER_TMP}"

echo ""

# ============================================================================
# addCorePort 的删除匹配（抽 install.sh 原文执行，不抄副本）
# ============================================================================

echo -e "${BLUE}[addCorePort] 端口文件删除与编号选择${NC}"

# 附加端口跟着主端口：Xray 启动前改指当前的主端口（装了 0 是它，只有 Reality 是 Reality 对外那端），Hysteria2 那份指 Hysteria2
CPT_FNS=$(sed -n '/^corePortTarget() {/,/^}/p; /^ensureCorePortTargets() {/,/^}/p' install.sh)
CPT_ROOT="${MOCK_ROOT}/coreporttarget.root"
run_cpt() (
    env PROXY_AGENT_DIR="${CPT_ROOT}" CPT_FNS="${CPT_FNS}" bash -c '
        source lib/i18n.sh; source lib/constants.sh; source lib/utils.sh; source lib/json-utils.sh
        eval "${CPT_FNS}"
        eval "$1"' _ "$1"
)
cpt_doko() { jq -cn --argjson l "$2" --argjson t "$3" '{inbounds: [{listen: "0.0.0.0", port: $l, protocol: "dokodemo-door", settings: {address: "127.0.0.1", port: $t, network: "tcp"}}]}' >"${CPT_ROOT}/xray/conf/$1"; }
cpt_target() { jq -r '.inbounds[0].settings.port' "${CPT_ROOT}/xray/conf/$1"; }
rm -rf "${CPT_ROOT}" && mkdir -p "${CPT_ROOT}/xray/conf" "${CPT_ROOT}/sing-box/conf/config"
printf '%s\n' '{"inbounds":[{"tag":"dokodemo-in-VLESSReality","port":2053,"protocol":"dokodemo-door"},{"port":45987,"protocol":"vless"}]}' >"${CPT_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json"
cpt_doko 02_dokodemodoor_inbounds_2087.json 2087 443
cpt_doko 02_dokodemodoor_inbounds_hysteria_2087.json 2087 30000
run_cpt 'ensureCorePortTargets' >/dev/null 2>&1
assert_equals "2053" "$(cpt_target 02_dokodemodoor_inbounds_2087.json)" "附加端口（只有 Reality）：主端口从 443 换到 2053 后，2087 改指 2053，不再转进没人听的 443"
assert_equals "30000" "$(cpt_target 02_dokodemodoor_inbounds_hysteria_2087.json)" "附加端口：没装 Hysteria2 时 Hysteria2 那份不动"
printf '%s\n' '{"inbounds":[{"port":8443,"protocol":"vless"}]}' >"${CPT_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json"
printf '%s\n' '{"inbounds":[{"type":"hysteria2","listen_port":41000}]}' >"${CPT_ROOT}/sing-box/conf/config/06_hysteria2_inbounds.json"
cpt_doko 02_dokodemodoor_inbounds_2053_default.json 2053 443
run_cpt 'ensureCorePortTargets' >/dev/null 2>&1
assert_equals "8443|8443|41000" "$(cpt_target 02_dokodemodoor_inbounds_2087.json)|$(cpt_target 02_dokodemodoor_inbounds_2053_default.json)|$(cpt_target 02_dokodemodoor_inbounds_hysteria_2087.json)" \
    "附加端口（装了 0）：都改指 0 的前置端口 8443（1 / 3 / 4 从它回落），带 _default 的也一样；Hysteria2 那份指 Hysteria2 的 41000"
cpt_doko 02_dokodemodoor_inbounds_8443.json 8443 443
run_cpt 'ensureCorePortTargets' >/dev/null 2>&1
assert_equals "443" "$(cpt_target 02_dokodemodoor_inbounds_8443.json)" "附加端口：自己就是主端口的不改，免得转回自己"
assert_equals "8443" "$(run_cpt 'corePortTarget')" "corePortTarget：装了 0 取 0 的端口"
rm -f "${CPT_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json" "${CPT_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json"
assert_equals "1" "$(run_cpt 'corePortTarget' >/dev/null 2>&1; echo $?)" "corePortTarget：0 与 7 都没有时返回 1（addCorePort 回落 443，启动前的钩子什么都不改）"
assert_contains "$(sed -n '/^handleXray() {/,/^}/p' install.sh)" "ensureCorePortTargets" "handleXray start 前挂了附加端口改指"

rm -rf "${CPT_ROOT}"

# 一键无域名 Reality（菜单 19）：会删掉别的协议时先列出来要 y；什么都不删就不问
RQ_FNS=$(sed -n '/^realityQuickDropped() {/,/^}/p; /^realityQuickConfirm() {/,/^}/p' install.sh)
RQ_ROOT="${MOCK_ROOT}/realityquick.root"
run_rq() (
    env PROXY_AGENT_DIR="${RQ_ROOT}" RQ_FNS="${RQ_FNS}" V2RAY_LANG=zh_CN bash -c '
        source lib/i18n.sh; source lib/constants.sh; source lib/utils.sh; source lib/protocol-registry.sh
        eval "${RQ_FNS}"
        eval "$1"' _ "$1"
)
rq_files() { local d=$1; shift; for f in "$@"; do : >"${RQ_ROOT}/${d}/${f}_inbounds.json"; done; }
rm -rf "${RQ_ROOT}" && mkdir -p "${RQ_ROOT}/xray/conf" "${RQ_ROOT}/sing-box/conf/config"
rq_files xray/conf 02_VLESS_TCP 03_VLESS_WS 07_VLESS_vision_reality 12_VLESS_XHTTP
rq_files sing-box/conf/config 06_hysteria2
assert_equals "0 1 12" "$(run_rq 'coreKind=1; realityQuickDropped 1' | paste -sd' ' -)" "一键 Reality（Xray 上装 Xray）：删 7 以外的 Xray 协议，旁挂的 6 留着"
assert_equals "0 1 6 12" "$(run_rq 'coreKind=1; realityQuickDropped 2' | paste -sd' ' -)" "一键 Reality（Xray 上装 sing-box）：Xray 整份删，旁挂的 6 也被只装 7 的 sing-box 配置删掉"
_out=$(printf 'n\n' | run_rq 'coreKind=1; realityQuickConfirm 1; echo continued' 2>&1)
assert_contains "${_out}" "VLESS+TCP[TLS_Vision], VLESS+WS[TLS], VLESS+Reality+XHTTP" "一键 Reality：开工前列出会删掉的协议"
assert_equals "0" "$(grep -c continued <<<"${_out}")" "一键 Reality：答 n 就退出，什么都不动"
assert_contains "$(printf 'y\n' | run_rq 'coreKind=1; realityQuickConfirm 1; echo continued' 2>&1)" "continued" "一键 Reality：答 y 才往下装"
rm -f "${RQ_ROOT}"/xray/conf/0[23]_* "${RQ_ROOT}/xray/conf/12_VLESS_XHTTP_inbounds.json"
assert_equals "continued" "$(run_rq 'coreKind=1; realityQuickConfirm 1 </dev/null; echo continued' 2>&1)" "一键 Reality：只有 7（或全新机器）时不问"
rm -rf "${RQ_ROOT}"

# 菜单 12 的夹具用含下划线、default 和 conf/ 的安装根，端口须从片段内容读取。
CPL_ROOT="${MOCK_ROOT}/pa_default.conf"
CPL_DIR="${CPL_ROOT}/xray/conf"
CPL_CALLS="${CPL_ROOT}/calls"
CPL_MARK="${CPL_ROOT}/subscribe_local/built_version"
CPL_FN=$(sed -n '/^corePort[A-Z].*() {/,/^}/p;/^addCorePort() {/,/^}/p;/^portAvailable() {/,/^}/p;/^xrayConfigTest() {/,/^}/p' install.sh)
run_cpl() {
    env PROXY_AGENT_DIR="${CPL_ROOT}" CPL_FN="${CPL_FN}" CPL_HY="${CPL_HY:-}" LIVE_TCP="${LIVE_TCP:-}" V2RAY_LANG=zh_CN bash -c '
        source lib/i18n.sh; source lib/constants.sh; source lib/utils.sh; source lib/json-utils.sh
        eval "${CPL_FN}"
        coreKind=1 configPath="${XRAY_CONF_DIR}/" hysteriaPort="${CPL_HY}" totalProgress=1
        sidecarReloadGuard() { :; }
        listeningPorts() { if [[ "$1" == tcp ]]; then printf "%s\n" ${LIVE_TCP}; fi; }
        allowPort() { echo "allow $*" >>"${PROXY_AGENT_DIR}/calls"; }
        reloadCore() { echo reload >>"${PROXY_AGENT_DIR}/calls"; }
        carpoolRefreshSubscribe() { echo refresh >>"${PROXY_AGENT_DIR}/calls"; }
        settlePortRules() { echo settle >>"${PROXY_AGENT_DIR}/calls"; }
        eval "$1"' _ "$1" 2>&1
}
cpl_ports() { printf '1\n' | run_cpl addCorePort | cut -f1 | sed -n 's/^[0-9]*://p' | paste -sd, -; }
acp_add() { printf '2\n%s\n%s\n' "$1" "$2" | run_cpl "${3:-addCorePort}"; }
acp_state() { printf '%s|default=%s\n' "$(cpl_ports)" "$(run_cpl corePortDefault)"; }

rm -rf "${CPL_ROOT}" && mkdir -p "${CPL_DIR}" "${CPL_MARK%/*}"
_cplBase="${CPL_DIR}/02_dokodemodoor_inbounds_"
: >"${CPL_CALLS}"
acp_add 2087 '' 'sidecarReloadGuard() { return 1; }; addCorePort' >/dev/null
assert_equals "1||" "$?|$(cpl_ports)|$(cat "${CPL_CALLS}")" "附加端口：旁挂预检失败不写片段、不放行、不重载"
printf '%s\n' '{"inbounds":[{"port":2443}]}' >"${CPL_DIR}/07_VLESS_vision_reality_inbounds.json"
acp_add 2087 '' >/dev/null
assert_equals "2443|allow 2087|reload|refresh|settle" \
    "$(jq -r '.inbounds[0].settings.port' "${_cplBase}2087.json")|$(paste -sd'|' "${CPL_CALLS}")" "附加端口：只有 Reality 时转给它的端口，放行 TCP 后重载、重建订阅、收规则"
: >"${CPL_CALLS}"
CPL_HY=41000 acp_add 2087 '' >/dev/null
assert_equals "allow 2087|allow 2087 udp|reload|refresh|settle" "$(paste -sd'|' "${CPL_CALLS}")" "附加端口：装了 Hysteria2 才放 UDP"
rm -f "${CPL_DIR}"/*.json

: >"${_cplBase}hysteria_80.json"
: >"${_cplBase}8080.json"
: >"${CPL_DIR}/02_VLESS_TCP_inbounds.json"
: >"${CPL_DIR}/12_VLESS_XHTTP_inbounds.json"
acp_add 80,2 '' >/dev/null
assert_equals yes "$( [[ ! -e "${_cplBase}hysteria_80.json" && -f "${_cplBase}8080.json" &&
    -f "${CPL_DIR}/02_VLESS_TCP_inbounds.json" && -f "${CPL_DIR}/12_VLESS_XHTTP_inbounds.json" ]] && echo yes)" \
    "附加端口：重录 80、2 只清理对应旧片段，保留 8080 和协议入站"
rm -f "${CPL_DIR}"/*.json

: >"${CPL_DIR}/default_settings.json"
acp_add 2053,2083 2053 >/dev/null
assert_equals "2053,2083|default=2053" "$(acp_state)" "附加端口：第一次添加 2053、2083，2053 是默认"
acp_add 2087 2087 >/dev/null
assert_equals "2053,2083,2087|default=2087" "$(acp_state)" "附加端口：换默认到 2087，原默认 2053 还在监听，只是不再是默认"
assert_equals "present" "$([[ -f "${CPL_DIR}/default_settings.json" ]] && echo present || echo absent)" "附加端口：换默认不碰文件名含 default 的其他文件"
acp_add 2087 "" >/dev/null
assert_equals "2053,2083,2087|default=2087" "$(acp_state)" "附加端口：重录当前默认 2087、默认栏回车，默认身份留着"
acp_add 2096 2099 >/dev/null
assert_equals "2053,2083,2087,2096|default=2087" "$(acp_state)" "附加端口：填的默认端口这次没写成，原默认留着"
_out=$(LIVE_TCP='22 2053' acp_add 22,2053,2097 "")
assert_equals "2053,2083,2087,2096,2097|default=2087" "$(acp_state)" "附加端口：22 有别的程序在听就跳过；2053 是自己已有的附加端口，重录照收"
assert_contains "${_out}" "端口 22 已被本机其他协议或程序占用" "附加端口：跳过被占的端口时说明"

acp_add 2053 2053 >/dev/null
printf '%s\n' '{"inbounds":[{"port":8443}]}' >"${CPL_DIR}/02_VLESS_TCP_inbounds.json"
_out=$(LIVE_TCP=22 acp_add 2053,22 22)
assert_equals "2053|8443" "$(run_cpl corePortDefault)|$(jq -r '.inbounds[0].settings.port' "${_cplBase}2053_default.json")" "附加端口：新默认 22 被占，重录的 2053 仍是默认并转给当前主端口"
assert_contains "${_out}" "默认端口保持原样" "附加端口：说明指定的新默认没有生效"
acp_add 2053 2053 >/dev/null
: >"${CPL_CALLS}"
: >"${CPL_MARK}"
_out=$(LIVE_TCP=22 acp_add 08,22 22)
assert_equals "0|kept||2053" "$?|$([[ -f "${CPL_MARK}" ]] && echo kept)|$(cat "${CPL_CALLS}")|$(run_cpl corePortDefault)" \
    "附加端口：全批跳过时标记、默认与服务原样"
assert_contains "${_out}" "跳过非法端口: 08" "附加端口：批内的非法项照常提示"
: >"${CPL_CALLS}"
acp_add 443 0443 >/dev/null
assert_equals "1|kept|" "$?|$([[ -f "${CPL_MARK}" ]] && echo kept)|$(cat "${CPL_CALLS}")" "附加端口：默认栏带前导零时拒绝整批"

# 默认的两个名字都已存在，重录的另一个端口也有 UDP。失败时整棵片段目录须逐字复原。
printf '%s\n' '{"inbounds":[{"port":2053,"tag":"shadow"}]}' >"${_cplBase}2053.json"
CPL_HY=41000 acp_add 2083 '' >/dev/null
cp -R "${CPL_DIR}" "${CPL_ROOT}/before"
for _cplFault in check write; do
    : >"${CPL_CALLS}"
    : >"${CPL_MARK}"
    if [[ "${_cplFault}" == check ]]; then
        _cplFaultCode='xrayConfigTest() { corePortDefault >"${PROXY_AGENT_DIR}/checked"; return 1; }'
    else
        _cplFaultCode='mv() { [[ "$2" != *2443_default.json || "$1" != *.tmp.* ]] || return 1; command mv "$@"; }'
    fi
    _out=$(CPL_HY=42000 acp_add 2083,2443 2443 "${_cplFaultCode}; addCorePort")
    assert_equals "1|same|stale|" "$?|$(diff -r "${CPL_ROOT}/before" "${CPL_DIR}" >/dev/null && echo same)|$([[ ! -e "${CPL_MARK}" ]] && echo stale)|$(cat "${CPL_CALLS}")" \
        "附加端口：${_cplFault} 失败恢复整批片段，不放行、不重载，订阅下次补建"
    if [[ "${_cplFault}" == check ]]; then
        assert_equals "2443" "$(cat "${CPL_ROOT}/checked" 2>/dev/null)" "附加端口：Xray 检查的是整批写完后的新默认"
        assert_contains "${_out}" "已恢复原来的附加端口配置" "附加端口：Xray 拒绝后说明回滚"
    fi
    # 两次故障分别从相同的安装树出发。
    rm -rf "${CPL_DIR}" && cp -R "${CPL_ROOT}/before" "${CPL_DIR}"
done
# 第一次放行时掉线，已经通过检查的整批配置仍应可供下一次启动读取。
acp_add 2443,2087 2443 'allowPort() { kill -HUP "${BASHPID}"; }; addCorePort' >/dev/null 2>&1
assert_equals "129|2443|both" "$?|$(run_cpl corePortDefault)|$([[ -f "${_cplBase}2443_default.json" && -f "${_cplBase}2087.json" ]] && echo both)" \
    "附加端口：第一次放行时中断，整批已提交"
rm -f "${CPL_DIR}"/*.json

CPL_HY=41000 acp_add 2053 2053 >/dev/null
cp -R "${CPL_DIR}" "${CPL_ROOT}/pair"
: >"${CPL_CALLS}"
: >"${CPL_MARK}"
printf '3\n1\n' | run_cpl 'rm() { local f; for f in "$@"; do
    if [[ "${f}" == *2053_default.json ]]; then command rm -f -- "${f}"; kill -HUP "${BASHPID}"; fi
    done; command rm "$@"; }; addCorePort' >/dev/null 2>&1
assert_equals "129|same|stale|" "$?|$(diff -r "${CPL_ROOT}/pair" "${CPL_DIR}" >/dev/null && echo same)|$([[ ! -e "${CPL_MARK}" ]] && echo stale)|$(cat "${CPL_CALLS}")" \
    "附加端口：删除 TCP 后收到 HUP，成对的 TCP、UDP 原样恢复"
rm -rf "${CPL_DIR}" && cp -R "${CPL_ROOT}/pair" "${CPL_DIR}"
printf '3\n1\n' | run_cpl addCorePort >/dev/null
assert_equals "|reload|refresh|settle" "$(cpl_ports)|$(paste -sd'|' "${CPL_CALLS}")" "附加端口：整行删除后重载、重建订阅、收放行"

: >"${CPL_DIR}/default_settings.json"
run_cpl 'for p in 2011 2001 2002 2003 2004 2005 2006 2007 2008 2009 2010; do corePortWrite "${configPath}02_dokodemodoor_inbounds_${p}.json" "${p}" 443 tcp "t-${p}" || echo FAIL; done' >/dev/null
assert_equals "2001,2002,2003,2004,2005,2006,2007,2008,2009,2010,2011" "$(cpl_ports)" "附加端口清单：从片段内容读端口、按号排序（安装根带下划线、default 与 conf 也读得对）"
assert_equals '{"listen":"0.0.0.0","port":2001,"protocol":"dokodemo-door","settings":{"address":"127.0.0.1","port":443,"network":"tcp","followRedirect":false},"tag":"t-2001"}' \
    "$(jq -c '.inbounds[0]' "${CPL_DIR}/02_dokodemodoor_inbounds_2001.json")" "corePortWrite：写出的片段是 dokodemo-door，听这个端口、转给本机的目标端口"
assert_equals "1:2001|11:2011" "$(printf '1\n' | run_cpl addCorePort | cut -f1 | grep -E '^(1|11):' | paste -sd'|' -)" "菜单 12 → 1：清单带编号，一行一个端口"
printf '3\n1\n' | run_cpl addCorePort >/dev/null
assert_equals "2002,2003,2004,2005,2006,2007,2008,2009,2010,2011" "$(cpl_ports)" "菜单 12 → 3 删编号 1：只删第 1 行的 2001，不连 11 号的 2011 一起删"
printf '3\n99\n' | run_cpl addCorePort >/dev/null
assert_equals "10" "$(cpl_ports | tr ',' '\n' | grep -c .)" "菜单 12 → 3：越界的编号什么都不删"
run_cpl 'corePortWrite "${configPath}02_dokodemodoor_inbounds_2053_default.json" 2053 443 tcp t-2053' >/dev/null
assert_equals "2053|1" "$(run_cpl corePortDefault)|$(cpl_ports | tr ',' '\n' | grep -c '^2053$')" "默认附加端口：从带 _default 的那份片段里读，别的文件名里有 default 不受影响"
printf '3\n%s\n' "$(printf '1\n' | run_cpl addCorePort | cut -f1 | awk -F ':' '$2 == 2053 { print $1 }')" | run_cpl addCorePort >/dev/null
assert_equals "|0|2002" "$(run_cpl corePortDefault)|$(cpl_ports | tr ',' '\n' | grep -c '^2053$')|$(cpl_ports | cut -d, -f1)" "菜单 12 → 3 删掉默认端口那条：清单与默认都不再有它，别的端口不动"
printf '2\n2087\n\n' | CPL_HY=41000 run_cpl addCorePort >/dev/null
assert_equals "tcp 443 dokodemo-door-newPort-2087|udp 41000 dokodemo-door-newPort-hysteria-2087" \
    "$(jq -r '.inbounds[0] | "\(.settings.network) \(.settings.port) \(.tag)"' "${CPL_DIR}/02_dokodemodoor_inbounds_2087.json" "${CPL_DIR}/02_dokodemodoor_inbounds_hysteria_2087.json" | paste -sd'|' -)" \
    "菜单 12 → 2（装了 Hysteria2）：TCP 的那份转给主端口，UDP 的那份转给 Hysteria2"
rm -f "${CPL_DIR}"/02_dokodemodoor_inbounds_*.json
_cplBase="${CPL_DIR}/02_dokodemodoor_inbounds_"
_cplTcp="${_cplBase}9000_default.json" _cplUdp="${_cplBase}hysteria_9000.json" _cplOther="${_cplBase}2053.json"
printf '%s\n' '{"inbounds":[{"port":2053}]}' | tee "${_cplTcp}" >"${_cplUdp}"
printf '%s\n' '{"inbounds":[{"port":8443}]}' >"${_cplOther}"
_cplRow=$(printf '1\n' | run_cpl addCorePort | grep '^1:2053')
assert_equals yes "$( [[ "${_cplRow}" == *"${_cplTcp}"* && "${_cplRow}" == *"${_cplUdp}"* ]] && echo yes)" "菜单 12：清单列出同一附加端口的 TCP 和 UDP 片段路径"
printf '%s\n' '{"inbounds":[{"port":"2053"}]}' >"${_cplUdp}"
assert_equals "2|" "$(run_cpl corePortList | jq '.[0].files | length')|$(run_cpl 'corePortExtras udp')" \
    "附加端口：同端口的数字 TCP、字符串 UDP 在菜单配对，占用表跳过该字符串"
printf '3\n1\n' | run_cpl addCorePort >/dev/null
assert_equals yes "$( [[ ! -e "${_cplTcp}" && ! -e "${_cplUdp}" && -f "${_cplOther}" ]] && echo yes)" "菜单 12：端口与文件名不一致时只删选中行列出的片段"
printf '%s\n' '{"inbounds":[{"port":2443}]} {' >"${_cplBase}partial.json"
_cplRow=$(printf '1\n' | run_cpl addCorePort | grep -F "${_cplBase}partial.json")
assert_equals "1:2443|2443" "${_cplRow%%$'\t'*}|$(run_cpl 'corePortExtras tcp' | grep -x 2443)" \
    "附加端口：首个 JSON 完整、尾部损坏时，清单与占用表都取首个端口"
printf '3\n%s\n' "${_cplRow%%:*}" | run_cpl addCorePort >/dev/null
assert_equals yes "$( [[ ! -e "${_cplBase}partial.json" && -f "${_cplOther}" ]] && echo yes)" "附加端口：尾部损坏的片段仍按所选行的路径删除"
printf '%s\n' '{"inbounds":[{"port":"2083"},{"port":22}]}' '{"inbounds":[{"port":2222}]}' >"${_cplBase}edited.json"
assert_equals "2083,8443|8443" "$(cpl_ports)|$(run_cpl 'corePortExtras tcp')" "附加端口：有多个 JSON 值时只取第一个的首入站，字符串只进清单"
: >"${CPL_CALLS}"
LIVE_TCP='22 2222' acp_add 22,2222 '' >/dev/null
assert_equals "" "$(cat "${CPL_CALLS}")" "附加端口：同片段的后续入站或 JSON 值不豁免本机端口占用检查"
rm -f "${_cplBase}edited.json" "${_cplBase}22.json" "${_cplBase}2222.json"
for _cplPort in '"2443"' '"3000-3010"' broken; do
    _cplEdited="${_cplBase}edited.json"
    printf '{"inbounds":[{"port":%s}]}\n' "${_cplPort}" >"${_cplEdited}"
    _cplRow=$(printf '1\n' | run_cpl addCorePort | grep -F "${_cplEdited}")
    printf '3\n%s\n' "${_cplRow%%:*}" | run_cpl addCorePort >/dev/null
    _cplLabel=${_cplPort//\"/}
    [[ "${_cplPort}" != broken ]] || _cplLabel='?'
    assert_equals yes "$( [[ "${_cplRow#*:}" == "${_cplLabel}"$'\t'* && ! -e "${_cplEdited}" && -f "${_cplOther}" ]] && echo yes)" "菜单 12：按编号清理手改片段（${_cplPort}）"
done
printf '%s\n' '{"inbounds":[{"port":2443}]}' | tee "${_cplBase}2443.json" >"${_cplBase}2443_default.json"
_cplRow=$(printf '1\n' | run_cpl addCorePort | grep -F "${_cplBase}2443_default.json")
printf '3\n%s\n' "${_cplRow%%:*}" | run_cpl addCorePort >/dev/null
assert_equals yes "$( [[ ! -e "${_cplBase}2443_default.json" && -f "${_cplBase}2443.json" ]] && echo yes)" \
    "菜单 12：两个 TCP 片段写着同一端口时可以单独删除一份"
rm -rf "${MOCK_ROOT}/pa_default.conf"

# 存量只许减少、清单不许漂：JSON 直写 heredoc 的个数；脚本写进 nginx 配置目录的文件名都在 NGINX_SCRIPT_CONFS 里；入站文件名注册表都认
assert_equals "yes" "$([[ $(awk '/cat <<-?.?EOF.? *>/ { pending = 1; next } pending { if ($0 ~ /^[[:space:]]*[{\[][[:space:]]*$/) n++; pending = 0 } END { print n + 0 }' install.sh) -le 26 ]] && echo yes || echo no)" \
    "静态守门：直写 JSON 的 heredoc 不超过 26 处（新的 JSON 走 jq 加 jsonWriteFile，这个数只许往下改）"
_nginxConfs=" $(sed -n 's/^readonly NGINX_SCRIPT_CONFS="\(.*\)"$/\1/p' lib/constants.sh) default.conf checkPortOpen.conf "
assert_equals "" "$(for _n in $(grep -oE 'nginxConfigPath\}[A-Za-z_]+\.(conf|inc)' install.sh | sed 's/.*}//' | sort -u); do [[ "${_nginxConfs}" == *" ${_n} "* ]] || echo "${_n}"; done | paste -sd' ' -)" \
    "静态守门：脚本写进 nginx 配置目录的文件名都在 NGINX_SCRIPT_CONFS 里（快照、回滚、卸载都按它；另认 nginx 自带的 default.conf 与端口自检的临时块）"
assert_equals "" "$(for _n in $(grep -oE '[0-9]{2}_[A-Za-z0-9]+(_[A-Za-z0-9]+)*_inbounds' install.sh | sort -u); do [[ "${_n}" == 02_dokodemodoor_inbounds ]] || parseProtocolIdFromFileName "${_n}.json" >/dev/null || echo "${_n}"; done | paste -sd' ' -)" \
    "静态守门：install.sh 里手写的入站文件名注册表都认得（附加端口的 02_dokodemodoor 除外）"
assert_equals "1" "$(sed -n '/^unInstall() {/,/^}/p' install.sh | grep -c 'for nginxConf in ${NGINX_SCRIPT_CONFS} checkPortOpen.conf; do')" "卸载：nginx 配置目录里的文件按 NGINX_SCRIPT_CONFS 收，不再逐个写名字"
rm -rf "${MOCK_ROOT}/addcoreport"

echo ""

# ============================================================================
# sing-box inbound 模板 ↔ registry：tag 列与 certificate_path 列不能各说各话
# ============================================================================

echo -e "${BLUE}[initSingBoxConfig] 模板 tag / 证书引用与 registry 交叉钉${NC}"

# 抽 initSingBoxConfig 里写 NN_xxx_inbounds.json 的 heredoc，一块一行：文件名|tag|有无证书。
# 任何 heredoc（不论重定向写在 << 前后、定界符带不带引号）都跳过到定界符为止，函数只在 heredoc 外的顶格 } 结束
SINGBOX_TEMPLATE_ROWS=$(awk '
    /^initSingBoxConfig\(\)/ { inFn = 1; next }
    !inFn { next }
    delim != "" {
        line = $0; if (dash) sub(/^\t+/, "", line)
        if (line == delim) { if (name != "") print name "|" tag "|" cert; delim = ""; next }
        if (/"tag"/) { t = $0; sub(/.*"tag"[ ]*:[ ]*"/, "", t); sub(/".*/, "", t); tag = t }
        if (/certificate_path/) cert = "yes"
        next
    }
    /^}/ { exit }
    match($0, /<<-?[ ]*["\047]?[A-Za-z_][A-Za-z0-9_]*/) && substr($0, RSTART + 2, 1) != "<" {
        delim = substr($0, RSTART + 2, RLENGTH - 2); dash = sub(/^-/, "", delim)
        sub(/^[ ]*/, "", delim); gsub(/["\047]/, "", delim)
        name = ""; tag = ""; cert = "no"
        if (match($0, /[0-9][0-9]_[A-Za-z0-9_]+_inbounds\.json/)) name = substr($0, RSTART, RLENGTH)
    }
' install.sh)
assert_not_empty "${SINGBOX_TEMPLATE_ROWS}" "initSingBoxConfig：抽到 inbound 模板块"

# 应有的模板全集独立写死（加协议时同步）：抽漏一块就对不上，不能靠「至少抽到一块」放行。
# 6 与 16 不是 heredoc，由 jq -n 生成，下面把它们的输出拼成同样一行参加交叉钉
SINGBOX_TEMPLATE_WANT=$(for _pid in 0 1 3 4 7 9 10 11 13 14; do getProtocolConfigFileName "${_pid}"; done | sort)
assert_equals "${SINGBOX_TEMPLATE_WANT}" "$(cut -d'|' -f1 <<< "${SINGBOX_TEMPLATE_ROWS}" | sort)" \
    "initSingBoxConfig：抽到的 heredoc 模板恰好是除 6、16 以外每个 sing-box 协议各一块"
HY2_FN=$(sed -n '/^hysteria2InboundJson() {/,/^}/p' install.sh)
assert_not_empty "${HY2_FN}" "hysteria2InboundJson：抽到函数原文"
_hy2Row=$(eval "${HY2_FN}"; hysteria2InboundJson 443 '[]' example.com '' '' '' '' '' |
    jq -r '.inbounds[0] | "\(.tag)|\(if .tls.certificate_path then "yes" else "no" end)"')
SINGBOX_TEMPLATE_ROWS+=$'\n'"$(getProtocolConfigFileName 6)|${_hy2Row}"
ST_TPL_FN=$(sed -n '/^shadowTlsInbound() {/,/^}/p' install.sh)
assert_not_empty "${ST_TPL_FN}" "shadowTlsInbound：抽到函数原文"
_stRow=$(eval "${ST_TPL_FN}"; shadowTlsInbound 443 example.com key '[]' |
    jq -r '.inbounds[0] | "\(.tag)|\(if .tls.certificate_path then "yes" else "no" end)"')
SINGBOX_TEMPLATE_ROWS+=$'\n'"$(getProtocolConfigFileName 16)|${_stRow}"

while IFS='|' read -r _tplName _tplTag _tplCert; do
    [[ -z "${_tplName}" ]] && continue
    _tplId=$(parseProtocolIdFromFileName "${_tplName}")
    assert_equals "$(getProtocolInboundTag "${_tplId}")" "${_tplTag}" \
        "模板 ${_tplName} 的 tag 等于 getProtocolInboundTag(${_tplId})"
    if [[ "${_tplCert}" == "yes" ]]; then
        assert_equals "0" "$(protocolRequiresTLS "${_tplId}"; echo $?)" \
            "模板 ${_tplName} 引用 tls/ 证书 ⇒ protocolRequiresTLS(${_tplId})"
    fi
done <<< "${SINGBOX_TEMPLATE_ROWS}"

echo ""

echo -e "${BLUE}[Hysteria2] 入站片段与读回${NC}"

hy2_json() ( eval "${HY2_FN}"; hysteria2InboundJson "$@" )
_hy2Bbr=$(hy2_json 443 '[{"name":"a","password":"p"}]' example.com '' '' '' '' /usr/share/nginx/html)
assert_equals "true" "$(jq '.inbounds[0].ignore_client_bandwidth' <<<"${_hy2Bbr}")" \
    "Hysteria2：不填带宽即 BBR，ignore_client_bandwidth 让客户端也走 BBR"
assert_equals "false" "$(jq '.inbounds[0] | has("up_mbps") or has("down_mbps")' <<<"${_hy2Bbr}")" \
    "Hysteria2：BBR 不写 up_mbps / down_mbps，写了就成了拒绝客户端用 BBR"
assert_equals '{"type":"file","directory":"/usr/share/nginx/html"}' "$(jq -c '.inbounds[0].masquerade' <<<"${_hy2Bbr}")" \
    "Hysteria2：masquerade 拿伪装站目录当文件服务器"
assert_equals "false" "$(jq '.inbounds[0] | has("obfs")' <<<"${_hy2Bbr}")" "Hysteria2：不混淆时不写 obfs"
assert_equals '[{"name":"a","password":"p"}] 443' "$(jq -r '.inbounds[0] | "\(.users | tojson) \(.listen_port)"' <<<"${_hy2Bbr}")" \
    "Hysteria2：用户数组原样进片段，端口是数字"
assert_equals "${TLS_DIR}/example.com.crt ${TLS_DIR}/example.com.key" \
    "$(jq -r '.inbounds[0].tls | "\(.certificate_path) \(.key_path)"' <<<"${_hy2Bbr}")" "Hysteria2：证书按域名取 tls/ 下那一对"
_hy2Brutal=$(hy2_json 8443 '[]' example.com 100 50 gecko 'a"b\c' '')
assert_equals "100 50 false" "$(jq -r '.inbounds[0] | "\(.up_mbps) \(.down_mbps) \(.ignore_client_bandwidth)"' <<<"${_hy2Brutal}")" \
    "Hysteria2：Brutal 写服务端 up / down，并允许客户端按带宽发"
assert_equals '{"type":"gecko","password":"a\"b\\c"}' "$(jq -c '.inbounds[0].obfs' <<<"${_hy2Brutal}")" \
    "Hysteria2：混淆类型与密码只当数据进 jq"
assert_equals "false" "$(jq '.inbounds[0] | has("masquerade")' <<<"${_hy2Brutal}")" "Hysteria2：没有伪装站目录就不写 masquerade"

READ_SB_FN=$(sed -n '/^readSingBoxConfig() {/,/^}/p' install.sh)
assert_not_empty "${READ_SB_FN}" "readSingBoxConfig：抽到函数原文"
HY2_READ_DIR="${MOCK_ROOT}/hy2read/"
mkdir -p "${HY2_READ_DIR}"
# 打印「客户端下行|客户端上行|混淆类型|混淆密码」
hy2_read() (
    singBoxConfigPath="${HY2_READ_DIR}"
    eval "${READ_SB_FN}"
    readSingBoxConfig
    printf '%s|%s|%s|%s\n' "${hysteria2ClientDownloadSpeed}" "${hysteria2ClientUploadSpeed}" "${hysteria2ObfsType}" "${hysteria2ObfsPassword}"
)
printf '%s\n' "${_hy2Bbr}" >"${HY2_READ_DIR}06_hysteria2_inbounds.json"
assert_equals "|||" "$(hy2_read)" "readSingBoxConfig：BBR 片段读回空带宽而不是 null，订阅就不给客户端带宽"
printf '%s\n' "${_hy2Brutal}" >"${HY2_READ_DIR}06_hysteria2_inbounds.json"
assert_equals '100|50|gecko|a"b\c' "$(hy2_read)" "readSingBoxConfig：up_mbps 读作客户端下行、down_mbps 读作上行，混淆类型一并读出"
printf '%s\n' '{"inbounds":[{"type":"hysteria2","listen_port":443,"up_mbps":200,"down_mbps":20,"ignore_client_bandwidth":false,"obfs":{"type":"salamander","password":"pw"}}]}' \
    >"${HY2_READ_DIR}06_hysteria2_inbounds.json"
assert_equals "200|20|salamander|pw" "$(hy2_read)" "readSingBoxConfig：旧版写死 Brutal 的片段照旧读出带宽与混淆"
rm -rf "${HY2_READ_DIR}"

# 17（Xray 原生）：同一组提问写成 Xray 的 hysteria 入站，读回到 6 的那几个变量，订阅照同一套写
HY17_FN=$(sed -n '/^hysteriaXrayInboundJson() {/,/^}/p' install.sh)
assert_not_empty "${HY17_FN}" "hysteriaXrayInboundJson：抽到函数原文"
hy17_json() ( eval "${HY17_FN}"; hysteriaXrayInboundJson "$@" )
_hy17Bbr=$(hy17_json 443 '[{"auth":"p","email":"a-xray_hysteria2"}]' example.com '' '' '' '' /usr/share/nginx/html)
assert_equals "hysteria|hysteria|tls|443|0.0.0.0|$(getProtocolInboundTag 17)" \
    "$(jq -r '.inbounds[0] | "\(.protocol)|\(.streamSettings.network)|\(.streamSettings.security)|\(.port)|\(.listen)|\(.tag)"' <<<"${_hy17Bbr}")" \
    "17：Xray 的 hysteria 入站，端口是数字，tag 与 registry 一致"
assert_equals '[{"auth":"p","email":"a-xray_hysteria2"}]' "$(jq -c "$(getProtocolUsersPath 1 17)" <<<"${_hy17Bbr}")" "17：用户数组原样落在 registry 声明的路径上"
assert_equals '{"quicParams":{"congestion":"bbr"}}' "$(jq -c '.inbounds[0].streamSettings.finalmask' <<<"${_hy17Bbr}")" "17：不填带宽即 BBR，不写混淆"
assert_equals '{"version":2,"udpIdleTimeout":60,"masquerade":{"type":"file","dir":"/usr/share/nginx/html"}}' \
    "$(jq -c '.inbounds[0].streamSettings.hysteriaSettings' <<<"${_hy17Bbr}")" "17：masquerade 拿伪装站目录当文件服务器"
assert_equals "h3|${TLS_DIR}/example.com.crt|${TLS_DIR}/example.com.key" \
    "$(jq -r '.inbounds[0].streamSettings.tlsSettings | "\(.alpn | join(","))|\(.certificates[0].certificateFile)|\(.certificates[0].keyFile)"' <<<"${_hy17Bbr}")" \
    "17：ALPN 只有 h3，证书按域名取 tls/ 下那一对"
_hy17Brutal=$(hy17_json 8443 '[]' example.com 100 50 gecko 'a"b\c' '')
assert_equals '{"udp":[{"type":"salamander","settings":{"password":"a\"b\\c","packetSize":"512-1200"}}],"quicParams":{"congestion":"brutal","brutalUp":"100 mbps","brutalDown":"50 mbps"}}' \
    "$(jq -c '.inbounds[0].streamSettings.finalmask' <<<"${_hy17Brutal}")" \
    "17：Brutal 两个方向都写（服务端上行 = 客户端下行），gecko 是带 packetSize 的 salamander，密码只当数据进 jq"
assert_equals "false" "$(jq '.inbounds[0].streamSettings.hysteriaSettings | has("masquerade")' <<<"${_hy17Brutal}")" "17：没有伪装站目录就不写 masquerade"
_hy17Sal=$(hy17_json 443 '[]' example.com '' '' salamander pw '')
assert_equals '[{"type":"salamander","settings":{"password":"pw"}}]' "$(jq -c '.inbounds[0].streamSettings.finalmask.udp' <<<"${_hy17Sal}")" "17：salamander 不带 packetSize"
HY17_READ_ROOT="${MOCK_ROOT}/hy17read"
HY17_READ_DIR="${HY17_READ_ROOT}/xray/conf"
mkdir -p "${HY17_READ_DIR}"
# 打印「端口|客户端下行|客户端上行|混淆类型|混淆密码」
hy17_read() {
    env PROXY_AGENT_DIR="${HY17_READ_ROOT}" READ_SB_FN="${READ_SB_FN}" bash -c '
        source lib/constants.sh
        coreKind=1 singBoxConfigPath=
        eval "${READ_SB_FN}"
        readSingBoxConfig
        printf "%s|%s|%s|%s|%s\n" "${hysteriaPort}" "${hysteria2ClientDownloadSpeed}" "${hysteria2ClientUploadSpeed}" "${hysteria2ObfsType}" "${hysteria2ObfsPassword}"'
}
printf '%s\n' "${_hy17Bbr}" >"${HY17_READ_DIR}/17_hysteria_inbounds.json"
assert_equals "443||||" "$(hy17_read)" "readSingBoxConfig：17 的 BBR 读回空带宽、空混淆"
printf '%s\n' "${_hy17Brutal}" >"${HY17_READ_DIR}/17_hysteria_inbounds.json"
assert_equals '8443|100|50|gecko|a"b\c' "$(hy17_read)" "readSingBoxConfig：17 的 brutalUp 读作客户端下行、brutalDown 读作上行，带 packetSize 读作 gecko"
printf '%s\n' "${_hy17Sal}" >"${HY17_READ_DIR}/17_hysteria_inbounds.json"
assert_equals "443|||salamander|pw" "$(hy17_read)" "readSingBoxConfig：17 的 salamander 读回类型与密码"
rm -rf "${HY17_READ_ROOT}"

echo ""

# ============================================================================
# sing-box 片段里不得出现「detour 指向 direct」：1.12+ 拒绝 direct 出站带 detour，1.14 上 detour 到空 direct 启动即 FATAL
# ============================================================================

echo -e "${BLUE}[sing-box detour] 多跳出站与 rule_set 下载通道${NC}"

HOPS_FN=$(sed -n '/^chainHopOutbounds() {/,/^}/p' install.sh)
assert_not_empty "${HOPS_FN}" "chainHopOutbounds：抽到函数原文"
hops_json() ( eval "${HOPS_FN}"; chainHopOutbounds "$@" )
_hops2=$(hops_json '[{"ip":"192.0.2.1","port":1001,"key":"k1","method":"m"},{"ip":"192.0.2.2","port":1002,"key":"k2","method":"m"}]')
assert_equals "chain_hop_1|192.0.2.1|- chain_outbound|192.0.2.2|chain_hop_1" \
    "$(jq -r '[.outbounds[] | "\(.tag)|\(.server)|\(.detour // "-")"] | join(" ")' <<<"${_hops2}")" \
    "chainHopOutbounds：两跳时末跳就叫 chain_outbound，经第一跳拨出"
assert_equals "0" "$(jq '[.outbounds[] | select(.type == "direct")] | length' <<<"${_hops2}")" \
    "chainHopOutbounds：不产出 direct 出站（direct 带 detour 被 1.12+ 拒绝）"
assert_equals "chain_outbound|-" "$(hops_json '[{"ip":"192.0.2.1","port":1001,"key":"k1","method":"m"}]' | jq -r '.outbounds[] | "\(.tag)|\(.detour // "-")"')" \
    "chainHopOutbounds：单跳直接就是 chain_outbound"
assert_equals "1" "$(hops_json '[]' >/dev/null 2>&1; [[ $? -ne 0 ]] && echo 1 || echo 0)" "chainHopOutbounds：没有跳时失败"
assert_equals '[[null,true],[null,true]]' "$(jq -c '[.outbounds[] | [.multiplex, .udp_over_tcp]]' <<<"${_hops2}")" \
    "chainHopOutbounds：每一跳都不开 multiplex、带 udp_over_tcp（复用连接是所有人共用的；出口只放行 TCP）"

# 加链路时设为默认：默认出口只记在 default_chain 一处，路由、列表与状态页都从它读
ADD_CHAIN_DIR=$(mktemp -d)
mkdir -p "${ADD_CHAIN_DIR}/sing-box/conf/config"
printf '%s\n' '{"default_chain":"old","chains":[{"name":"old","is_default":true}]}' >"${ADD_CHAIN_DIR}/sing-box/conf/chain_multi_info.json"
env PROXY_AGENT_DIR="${ADD_CHAIN_DIR}" ADD_FN="${HOPS_FN}"$'\n'"$(sed -n '/^addChainToConfig() {/,/^}/p; /^chainLinkBuild() {/,/^}/p; /^chainStoreExit() {/,/^}/p; /^chainFileModify() {/,/^}/p; /^writeChainInfoAtomic() {/,/^}/p' install.sh)" bash -c '
    source lib/constants.sh; source lib/json-utils.sh; eval "${ADD_FN}"
    addChainToConfig new 192.0.2.9 1009 k 2022-blake3-aes-128-gcm true' >/dev/null 2>&1
assert_equals "new|old,new" "$(jq -r '[.default_chain, ([.chains[].name] | join(","))] | join("|")' "${ADD_CHAIN_DIR}/sing-box/conf/chain_multi_info.json")" \
    "addChainToConfig：设为默认时 default_chain 改指新出口，原有出口留着"
rm -rf "${ADD_CHAIN_DIR}"

HTTP_CLIENT_FN=$(sed -n '/^ensureSingBoxHttpClient() {/,/^}/p' install.sh)
assert_not_empty "${HTTP_CLIENT_FN}" "ensureSingBoxHttpClient：抽到函数原文"
HTTP_CLIENT_DIR=$(mktemp -d)/
printf '%s\n' '{"outbounds":[{"type":"direct","tag":"01_direct_outbound"}]}' >"${HTTP_CLIENT_DIR}01_direct_outbound.json"
(eval "${HTTP_CLIENT_FN}"; ensureSingBoxHttpClient "${HTTP_CLIENT_DIR}")
assert_equals '[{"tag":"rule_set_http"}] rule_set_http' \
    "$(jq -c -j '.http_clients, " ", .route.default_http_client' "${HTTP_CLIENT_DIR}02_http_client.json")" \
    "ensureSingBoxHttpClient：http client 不带 detour（有 direct 出站也不指过去）"
rm -rf "${HTTP_CLIENT_DIR}"
# 每次合并都会走这些补写：片段目录里不留 .bak，不然越堆越多
SB_BAK_DIR=$(mktemp -d)/
printf '%s\n' '{"route":{"rule_set":[{"type":"remote","tag":"a","download_detour":"direct"}]}}' >"${SB_BAK_DIR}r.json"
env SB_BAK_DIR="${SB_BAK_DIR}" SB_BAK_FN="$(sed -n '/^ensureSingBoxLocalDns() {/,/^}/p;/^ensureSingBoxHttpClient() {/,/^}/p;/^normalizeSingBoxRuleSetHttpClient() {/,/^}/p' install.sh)" bash -c '
    source lib/i18n.sh; source lib/constants.sh; source lib/utils.sh; source lib/json-utils.sh
    eval "${SB_BAK_FN}"
    singBoxConfigPath="${SB_BAK_DIR}"
    singBoxInstalledVersion() { echo "${SB_VER}"; }
    SB_VER=1.14.4
    ensureSingBoxLocalDns; ensureSingBoxLocalDns
    normalizeSingBoxRuleSetHttpClient "${SB_BAK_DIR}"; normalizeSingBoxRuleSetHttpClient "${SB_BAK_DIR}"
    SB_VER=1.13.0
    normalizeSingBoxRuleSetHttpClient "${SB_BAK_DIR}"' >/dev/null 2>&1
assert_equals "null|null" "$(jq -r '.route.rule_set[0] | "\(.download_detour)|\(.http_client)"' "${SB_BAK_DIR}r.json")" "sing-box 片段的 rule_set 迁移走了一个来回（1.14 迁入、更早的内核去掉）"
assert_equals "" "$(ls "${SB_BAK_DIR}" | grep '\.bak')" "sing-box 片段目录：补写与迁移都不留 .bak 文件"
rm -rf "${SB_BAK_DIR}"
# 旧版「开发者」预设写进片段的 stackoverflow 上游已撤（404），sing-box 拉不到就起不来；合并前换成 stackexchange
RS_DIR=$(mktemp -d)/
RS_BASE=https://raw.githubusercontent.com/MetaCubeX/meta-rules-dat/sing/geo/geosite
jq -n --arg b "${RS_BASE}" '{route: {rule_set: (["github", "gitlab", "stackoverflow"] | map({tag: "geosite-\(.)", type: "remote", format: "binary", url: "\($b)/\(.).srs"})),
    rules: [{action: "sniff"}, {rule_set: ["geosite-github", "geosite-gitlab", "geosite-stackoverflow"], outbound: "chain_a"}, {inbound: ["in"], outbound: "direct"}]}}' >"${RS_DIR}chain_route.json"
jq -n --arg b "${RS_BASE}" '{route: {rule_set: (["stackoverflow", "stackexchange"] | map({tag: "geosite-\(.)", type: "remote", format: "binary", url: "\($b)/\(.).srs"})),
    rules: [{rule_set: ["geosite-stackexchange", "geosite-stackoverflow"], outbound: "chain_b"}, {rule_set: "geosite-stackoverflow", outbound: "chain_c"}]}}' >"${RS_DIR}both.json"
printf '%s\n' '{"outbounds":[{"type":"direct","tag":"direct"}]}' >"${RS_DIR}plain.json"
RS_PLAIN_BEFORE=$(cat "${RS_DIR}plain.json")
RS_FN=$(sed -n '/^migrateRetiredRuleSets() {/,/^}/p' install.sh)
assert_not_empty "${RS_FN}" "migrateRetiredRuleSets：抽到函数原文"
rs_run() {
    env RS_FN="${RS_FN}" RS_DIR="${RS_DIR}" V2RAY_LANG=en bash -c '
        source lib/i18n.sh; source lib/constants.sh; source lib/utils.sh; source lib/json-utils.sh
        echoContent() { printf "%s\n" "$2"; }
        eval "${RS_FN}"; migrateRetiredRuleSets "${RS_DIR}"' 2>&1
}
_out=$(rs_run)
assert_contains "${_out}" "geosite-stackoverflow" "旧规则集迁移：换了就提示一次"
assert_equals "geosite-github geosite-gitlab geosite-stackexchange|${RS_BASE}/stackexchange.srs" \
    "$(jq -r '([.route.rule_set[].tag] | join(" ")) + "|" + (.route.rule_set[] | select(.tag == "geosite-stackexchange") | .url)' "${RS_DIR}chain_route.json")" \
    "旧规则集迁移：定义的名字与地址都换成 stackexchange"
assert_equals '[{"action":"sniff"},{"rule_set":["geosite-github","geosite-gitlab","geosite-stackexchange"],"outbound":"chain_a"},{"inbound":["in"],"outbound":"direct"}]' \
    "$(jq -c '.route.rules' "${RS_DIR}chain_route.json")" "旧规则集迁移：引用它的规则跟着换，其余规则不动"
assert_equals 'geosite-stackexchange|["geosite-stackexchange"]|geosite-stackexchange' \
    "$(jq -r '([.route.rule_set[].tag] | join(" ")) + "|" + (.route.rules[0].rule_set | tojson) + "|" + .route.rules[1].rule_set' "${RS_DIR}both.json")" \
    "旧规则集迁移：新旧都在时合成一个，不留重复的 tag（sing-box 拒绝重复）"
assert_equals "${RS_PLAIN_BEFORE}" "$(cat "${RS_DIR}plain.json")" "旧规则集迁移：没有它的片段原样不动"
assert_equals "" "$(rs_run)" "旧规则集迁移：迁过一次之后不再改、不再提示"
assert_equals "" "$(ls "${RS_DIR}" | grep -v '^\(chain_route\|both\|plain\)\.json$')" "旧规则集迁移：片段目录不留备份与临时文件"
rm -rf "${RS_DIR}"
unset -f rs_run
assert_equals "0" "$(jq '[.http_clients[]? | select(has("detour"))] | length' docs/sing-box.json)" \
    "docs/sing-box.json：客户端模板的 http_clients 不带 detour（指向空 direct 时 1.14 客户端启动即 FATAL）"

echo ""

# ============================================================================
# 真机测试修出来的几处：中继对下一跳直连、出口按来源拒、多链路嵌套、换内核不抹旁挂、重定向白名单、SIP022 链接、订阅与 Reality 回落
# ============================================================================

echo -e "${BLUE}[真机修复] 链式、安装路径、订阅${NC}"

VPS_FN_NAMES="corePortExtras chainHopOutbounds chainRelayRouteJson chainInboundSourceInject chainInboundAllowedIP chainRoleInfoFile isValidRedirectUrl _linkBase64Decode _linkPercentDecode _linkSplit _linkQueryGet _linkRefuse _linkCheckEndpoint _linkTlsJson _linkTransportJson parseVlessLink _vmessField parseVmessLink isValidDomain isValidIP parseSSLink parseTrojanLink parseSOCKS5Link _chainTCPProbe cleanUp chainRefuseCoreSwitch singBoxFragmentsHaveInbounds configuredPorts portsTakenFor customUserEmail initRealityShortIds"
VPS_FNS=$(sed -n "$(for _f in ${VPS_FN_NAMES}; do printf '/^%s() {/,/^}/p\n' "${_f}"; done)" install.sh)
assert_equals "$(wc -w <<<"${VPS_FN_NAMES}" | tr -d ' ')" "$(grep -c '^[a-zA-Z0-9_]*() {$' <<<"${VPS_FNS}")" "真机修复：每个函数都抽到了"
VPS_FNS+=$'\n'"$(sed -n '/^corePortEntries() {/,/^}/p' install.sh)"
# 订阅与 Reality 回落的渲染函数 heredoc 里有顶格的 }，按下一个函数的开头截取（同 installSubscribe 那段）
VPS_FNS+=$'\n'$(awk '/^installSubscribe\(\) \{/{f=1} /^unInstallSubscribe\(\) \{/{f=0} f' install.sh)
assert_contains "${VPS_FNS}" "renderRealityLocalDest() {" "真机修复：订阅与 Reality 回落的渲染函数也抽到了"
VPS_ROOT="${MOCK_ROOT}/vps.root"
VPS_CALLS="${MOCK_ROOT}/vps_calls"
VPS_F="${VPS_ROOT}/sing-box/conf/config"
VPS_NGINX="${MOCK_ROOT}/vps_nginx/"

# run_vps CMD → 以 VPS_ROOT 为安装根跑 CMD；服务启停、nginx、curl 桩掉，启停记进 VPS_CALLS
run_vps() (
    env PROXY_AGENT_DIR="${VPS_ROOT}" VPS_FNS="${VPS_FNS}" VPS_CALLS="${VPS_CALLS}" VPS_NGINX="${VPS_NGINX}" V2RAY_LANG=zh_CN bash -c '
        source lib/i18n.sh; source lib/constants.sh; source lib/utils.sh; source lib/json-utils.sh; source lib/protocol-registry.sh
        eval "${VPS_FNS}"
        handleSingBox() { echo "singbox $1" >>"${VPS_CALLS}"; }
        handleXray() { echo "xray $1" >>"${VPS_CALLS}"; }
        nginx() { echo "${VPS_NGINX_VERSION-nginx version: nginx/1.26.3}" >&2; }
        curl() { return 0; }
        listeningPorts() { :; }
        nginxConfigPath="${VPS_NGINX}"
        nginxStaticPath=/var/www/html
        eval "$1"' _ "$1"
)
vps_reset() {
    rm -rf "${VPS_ROOT}" "${VPS_NGINX}" && mkdir -p "${VPS_F}" "${VPS_ROOT}/sing-box" "${VPS_ROOT}/tls" "${VPS_NGINX}"
    : >"${VPS_ROOT}/sing-box/sing-box"
    : >"${VPS_CALLS}"
}

# --- 中继：发往下一跳的内层连接直连过去 ---
_vpsRoute=$(run_vps "chainRelayRouteJson '[{\"ip\":\"192.0.2.9\",\"port\":5009,\"key\":\"k\",\"method\":\"m\"},{\"ip\":\"192.0.2.10\",\"port\":5010,\"key\":\"k\",\"method\":\"m\"}]'")
assert_equals '{"inbound":["chain_inbound"],"ip_cidr":["192.0.2.9"],"port":[5009],"outbound":"direct"}' "$(jq -c '.route.rules[0]' <<<"${_vpsRoute}")" \
    "中继路由：第一条把目标正是下一跳的连接直连（入口嵌套拨号的内层），不再套进下游链"
assert_equals "chain_outbound" "$(jq -r '.route.rules[-1].outbound' <<<"${_vpsRoute}")" "中继路由：其余流量照旧进下游链"
assert_equals '["exit.example.org"]' "$(run_vps "chainRelayRouteJson '[{\"ip\":\"exit.example.org\",\"port\":5009,\"key\":\"k\",\"method\":\"m\"}]'" | jq -c '.route.rules[0].domain')" \
    "中继路由：下一跳写成域名时按 domain 匹配"
assert_equals '["2001:db8::1"]' "$(run_vps "chainRelayRouteJson '[{\"ip\":\"2001:db8::1\",\"port\":5009,\"key\":\"k\",\"method\":\"m\"}]'" | jq -c '.route.rules[0].ip_cidr')" \
    "中继路由：IPv6 下一跳按 ip_cidr 匹配"

# --- 多链路：中继给的多跳码经中继嵌套着拨，前面各跳的 tag 不会撞链路名 ---
_vpsMulti=$(run_vps "chainHopOutbounds '[{\"ip\":\"192.0.2.1\",\"port\":1,\"key\":\"k\",\"method\":\"m\"},{\"ip\":\"192.0.2.2\",\"port\":2,\"key\":\"k\",\"method\":\"m\"}]' us us-hop-")
assert_equals "us-hop-1|192.0.2.1|- us|192.0.2.2|us-hop-1" "$(jq -r '[.outbounds[] | "\(.tag)|\(.server)|\(.detour // "-")"] | join(" ")' <<<"${_vpsMulti}")" \
    "多链路：多跳码的出口叫链路名、经中继拨出，中继不再被绕过"

# --- 出口：只允许入口 IP 写进 sing-box 路由，不靠防火墙 ---
vps_reset
printf '%s\n' '{"inbounds":[{"type":"shadowsocks","tag":"chain_inbound"}],"route":{"rules":[{"inbound":["chain_inbound"],"outbound":"direct"}]}}' >"${VPS_ROOT}/merged.json"
printf '%s\n' '{"role":"exit","allowed_ip":"198.51.100.4"}' >"${VPS_ROOT}/sing-box/conf/chain_exit_info.json"
run_vps "chainInboundSourceInject ${VPS_ROOT}/merged.json" >/dev/null 2>&1
assert_equals '{"type":"logical","mode":"and","rules":[{"inbound":["chain_inbound"]},{"source_ip_cidr":["198.51.100.4"],"invert":true}],"action":"reject"}' \
    "$(jq -c '.route.rules[0]' "${VPS_ROOT}/merged.json")" "出口限源：别的来源连进 chain_inbound 一律 reject（只管 chain_inbound，旁挂的 6 / 9 不受影响）"
assert_equals "2" "$(jq '.route.rules | length' "${VPS_ROOT}/merged.json")" "出口限源：原有规则留着"
printf '%s\n' '{"inbounds":[{"type":"shadowsocks","tag":"chain_inbound"}],"route":{"rules":[]}}' >"${VPS_ROOT}/merged.json"
: >"${VPS_ROOT}/sing-box/conf/chain_relay_info.json"
run_vps "chainInboundSourceInject ${VPS_ROOT}/merged.json" >/dev/null 2>&1
assert_equals "0" "$(jq '.route.rules | length' "${VPS_ROOT}/merged.json")" "限源：出口、中继两份状态都在（分不清哪份是覆盖前留下的）就不注入"
rm -f "${VPS_ROOT}/sing-box/conf/chain_exit_info.json"
printf '%s\n' '{"role":"relay","allowed_ip":"2001:db8::4"}' >"${VPS_ROOT}/sing-box/conf/chain_relay_info.json"
run_vps "chainInboundSourceInject ${VPS_ROOT}/merged.json" >/dev/null 2>&1
assert_equals '[{"inbound":["chain_inbound"]},{"source_ip_cidr":["2001:db8::4"],"invert":true}]|reject' \
    "$(jq -r '.route.rules[0] | "\(.rules | tojson)|\(.action)"' "${VPS_ROOT}/merged.json")" "中继限源：只有中继状态时按它的 allowed_ip 拒绝别的来源"
printf '%s\n' '{"inbounds":[{"type":"shadowsocks","tag":"chain_inbound"}],"route":{"rules":[]}}' >"${VPS_ROOT}/merged.json"
printf '%s\n' '{"role":"relay"}' >"${VPS_ROOT}/sing-box/conf/chain_relay_info.json"
run_vps "chainInboundSourceInject ${VPS_ROOT}/merged.json" >/dev/null 2>&1
assert_equals "0" "$(jq '.route.rules | length' "${VPS_ROOT}/merged.json")" "中继限源：旧版中继状态没有 allowed_ip，照旧不限"
printf '%s\n' '{not json' >"${VPS_ROOT}/sing-box/conf/chain_relay_info.json"
assert_equals "1" "$(run_vps "chainInboundSourceInject ${VPS_ROOT}/merged.json" >/dev/null 2>&1; echo $?)" "中继限源：中继状态读不懂让合并失败"
rm -f "${VPS_ROOT}/sing-box/conf/chain_relay_info.json"
printf '%s\n' '{"role":"exit","allowed_ip":""}' >"${VPS_ROOT}/sing-box/conf/chain_exit_info.json"
run_vps "chainInboundSourceInject ${VPS_ROOT}/merged.json" >/dev/null 2>&1
assert_equals "0" "$(jq '.route.rules | length' "${VPS_ROOT}/merged.json")" "出口限源：没设只允许入口 IP 就不注入"
printf '%s\n' '{not json' >"${VPS_ROOT}/sing-box/conf/chain_exit_info.json"
assert_equals "1" "$(run_vps "chainInboundSourceInject ${VPS_ROOT}/merged.json" >/dev/null 2>&1; echo $?)" \
    "出口限源：出口状态读不懂让合并失败（跳过等于对所有人放开）"

# --- 换内核：已是 Xray 时不碰 sing-box；从 sing-box 切过来只删协议入站，出口 / 中继留着 ---
vps_reset
for _f in 06_hysteria2_inbounds 07_VLESS_vision_reality_inbounds chain_inbound chain_route 01_direct_outbound; do printf '%s\n' '{"inbounds":[{"tag":"x"}]}' >"${VPS_F}/${_f}.json"; done
_vpsOut=$(run_vps 'cleanUp singBoxProtocolsDel 1' 2>&1)
assert_equals "5" "$(find "${VPS_F}" -name '*.json' | wc -l | tr -d ' ')" "换内核：已是 Xray 内核时 sing-box 片段一个不删（旁挂 6 / 9、链式出口都在）"
assert_contains "${_vpsOut}" "旁挂" "换内核：保留旁挂 6 / 9 时说明账号以它们自己的配置为准"
assert_equals "" "$(cat "${VPS_CALLS}")" "换内核：已是 Xray 内核时不停 sing-box"
run_vps 'cleanUp singBoxProtocolsDel 2' >/dev/null 2>&1
assert_equals "01_direct_outbound.json chain_inbound.json chain_route.json" "$(cd "${VPS_F}" && ls | tr '\n' ' ' | sed 's/ $//')" \
    "换内核：从 sing-box 切到 Xray 只删协议入站，链式出口 / 中继的片段留着"
assert_equals "singbox stop singbox start" "$(tr '\n' ' ' <"${VPS_CALLS}" | sed 's/ $//')" "换内核：删完还有入站（出口）就让 sing-box 接着跑"
vps_reset
printf '%s\n' '{"inbounds":[{"tag":"x"}]}' >"${VPS_F}/07_VLESS_vision_reality_inbounds.json"
run_vps 'cleanUp singBoxProtocolsDel 2' >/dev/null 2>&1
assert_equals "singbox stop" "$(tr '\n' ' ' <"${VPS_CALLS}" | sed 's/ $//')" "换内核：一个入站都不剩就停着"
# 11 的对外那一端是 nginx 里的一份 listen … ssl：入站删了它也得走，留着就接着占那个端口，而端口分配已经不把它算在用
vps_reset
printf '%s\n' '{"inbounds":[{"tag":"x"}]}' >"${VPS_F}/11_VMess_HTTPUpgrade_inbounds.json"
: >"${VPS_NGINX}sing_box_VMess_HTTPUpgrade.conf"; : >"${VPS_NGINX}alone.conf"
run_vps 'cleanUp singBoxProtocolsDel 1' >/dev/null 2>&1
assert_equals "alone.conf sing_box_VMess_HTTPUpgrade.conf" "$(cd "${VPS_NGINX}" && ls | paste -sd' ' -)" "换内核：已是 Xray 内核时不碰 nginx 的片段"
run_vps 'cleanUp singBoxProtocolsDel 2' >/dev/null 2>&1
assert_equals "alone.conf|no" "$(cd "${VPS_NGINX}" && ls | paste -sd' ' -)|$([[ -e "${VPS_F}/11_VMess_HTTPUpgrade_inbounds.json" ]] && echo yes || echo no)" \
    "换内核：从 sing-box 切到 Xray，11 的 nginx 片段随它的入站一起删，别的片段不动"
# 个性化重装没选 11：它的端口从选端口那一刻起就不算占用，入站与 nginx 那份要一起、赶在任何一次端口自检之前拿掉（自检会带着
# nginx 那份起 nginx，同端口一个带 ssl、一个不带，nginx 直接拒绝启动）。run_h11 SELECTION ARGS... → 走到读账号那一步时「入站 nginx片段」各在不在
H11_FN=$(awk 'f && /^[a-zA-Z_][a-zA-Z0-9_]*\(\) \{/ {exit} /^initSingBoxConfig\(\) \{/ {f=1} f' install.sh)
run_h11() {
    local selection=$1
    shift
    vps_reset
    : >"${VPS_NGINX}sing_box_VMess_HTTPUpgrade.conf"
    printf '%s\n' '{"inbounds":[{"tag":"x"}]}' >"${VPS_F}/11_VMess_HTTPUpgrade_inbounds.json"
    env PROXY_AGENT_DIR="${VPS_ROOT}" H11_FN="${H11_FN}" VPS_NGINX="${VPS_NGINX}" SEL="${selection}" bash -c '
        source lib/constants.sh
        eval "${H11_FN}"
        echoContent() { :; }
        there() { [[ -e "$1" ]] && echo present || echo gone; }
        nginxPids() { [[ -n "${H11_PORT}" ]] && echo 123; }
        nginx() { if [[ "$*" == "-s reload" && ! -e "${nginxConfigPath}sing_box_VMess_HTTPUpgrade.conf" ]]; then H11_PORT=free; fi; }
        reuseInstallAccounts() {
            echo "$(there "${SINGBOX_FRAGMENT_DIR}/11_VMess_HTTPUpgrade_inbounds.json") $(there "${nginxConfigPath}sing_box_VMess_HTTPUpgrade.conf")${H11_PORT:+ ${H11_PORT}}"
            exit 0
        }
        nginxConfigPath="${VPS_NGINX}" selectCustomInstallType="${SEL}" totalProgress=9
        initSingBoxConfig "$@"' _ "$@" 2>&1 | tail -n 1
}
assert_equals "gone gone" "$(run_h11 ",0," custom 6)" "个性化重装没选 11：读账号、选端口之前它的入站与 nginx 片段已经一起拿掉"
assert_equals "gone gone" "$(run_h11 ",7," custom 4)" "一键 Reality（sing-box）：同样先拿掉 11 的两样"
assert_equals "gone gone free" "$(H11_PORT=busy run_h11 ",7," custom 4)" "11 换 7：在跑的 nginx 在选端口前释放 11 的旧监听"
assert_equals "present present" "$(run_h11 ",0,11," custom 6)" "个性化重装选了 11：留到 11 自己那一段重写"
assert_equals "present present" "$(run_h11 "" all 7)" "全部安装：11 在里面，不提前删"
assert_equals "present present" "$(run_h11 ",9," custom 2 true)" "追加安装（菜单 6 装 TUIC）：别的协议都留着，11 的两样不动"

# 11 的 nginx server 块里有顶格的 }，用下一段的开头截取。
VPS_FNS+=$'\n'$(sed -n '/^singBoxNginxConfig() {/,/^# 检查ip/p' install.sh)
SB_PATH_FNS="${VPS_FNS}"$'\n'"${H11_FN}"$'\n'"$(sed -n '/^randomPathFunction() {/,/^}/p;/^readInstallAccount() {/,/^}/p;/^reuseInstallAccounts() {/,/^}/p;/^initSingBoxClients() {/,/^}/p;
    /^readInstallType() {/,/^}/p;/^readInstallProtocolType() {/,/^}/p;/^readConfigHostPathUUID() {/,/^}/p;/^readLastInstallationConfig() {/,/^}/p;
    /^removeNginxDefaultConf() {/,/^}/p;/^removeSingBoxConfig() {/,/^}/p' install.sh)"
SB_PATH_FNS+=$'\n''initSingBoxPort() { echo "$((8400 + $2))"; }
    checkDNSIP() { :; }
    checkPortOpen() { :; }
    bootStartup() { :; }'
while IFS='|' read -r _ids _answers _paths; do
    vps_reset
    : >"${VPS_ROOT}/sing-box/conf/config.json"
    _pathFns="${SB_PATH_FNS}"$'\n'"domain=node.example.org selectCustomInstallType=,${_ids},"
    printf '%b\n' "11111111-2222-4333-8444-555555555555\nalice\n${_answers}" |
        VPS_FNS="${_pathFns}" run_vps 'singBoxConfigPath="${SINGBOX_FRAGMENT_DIR}/"; initSingBoxConfig custom 1' >/dev/null
    _got=$(VPS_FNS="${_pathFns}" run_vps '
        readInstallType; readInstallProtocolType; readConfigHostPathUUID
        readLastInstallationConfig <<<y
        initSingBoxConfig custom 1 </dev/null >/dev/null || exit 1
        jq -r ".inbounds[0].transport.path" "${SINGBOX_FRAGMENT_DIR}"/*_inbounds.json' | paste -sd' ' -)
    assert_equals "${_paths}" "${_got}" "sing-box 重装沿用路径（${_ids}）：${_paths}"
done <<'SB_PATH_CASES'
1,3|alpha\nn\nbravo|/alphaws /bravo
1,3,11|alpha\nn\nbravo\nn\ncharlie|/alphaws /bravo /charlie
3|bravo|/bravo
1,3,11|alpha\ny\ny|/alphaws /alpha /alpha
SB_PATH_CASES

# Xray 上装了 17 就换掉旁挂的 6（两个 Hysteria2 抢同一个 UDP 端口，拼车也计不到 6）；9 照留
vps_reset
mkdir -p "${VPS_ROOT}/xray/conf" && printf '%s\n' '{"inbounds":[{"port":443}]}' >"${VPS_ROOT}/xray/conf/17_hysteria_inbounds.json"
for _f in 06_hysteria2_inbounds 09_tuic_inbounds; do printf '%s\n' '{"inbounds":[{"tag":"x"}]}' >"${VPS_F}/${_f}.json"; done
_vpsOut=$(run_vps 'cleanUp singBoxProtocolsDel 1; echo "swapped=${hysteriaSidecarSwapped}" >>"${VPS_CALLS}"' 2>&1)
assert_equals "09_tuic_inbounds.json" "$(cd "${VPS_F}" && ls | paste -sd' ' -)" "装了 17：旁挂的 6 删掉，9 留着"
assert_equals "singbox stop swapped=1" "$(paste -sd' ' - <"${VPS_CALLS}")" "装了 17：删了 6 就先停旁挂的 sing-box、赶在 Xray 起来之前让出端口，并记下换过（留不留它要等装机守卫撤掉才定）"
assert_contains "${_vpsOut}" "换成 Xray 原生" "装了 17：说明旁挂的 Hysteria2 换掉了"
rm -f "${VPS_ROOT}/xray/conf/17_hysteria_inbounds.json"

vps_reset
: >"${VPS_ROOT}/sing-box/conf/chain_multi_info.json"
assert_equals "1" "$(run_vps 'coreKind=2; chainRefuseCoreSwitch 1; echo passed' >/dev/null 2>&1; echo $?)" "换内核：本机是链式入口时拒绝（入口在两种内核下结构不同）"
assert_equals "passed" "$(run_vps 'coreKind=1; chainRefuseCoreSwitch 1; echo passed' 2>/dev/null)" "换内核：不换内核的重装照常"
for _fn in xrayCoreInstall customXrayInstall installXrayRealityOnly; do
    assert_equals "installSettle xray" "$(sed -n "/^${_fn}() {/,/^}/p" install.sh | sed -n '/initXrayConfig/,$p' | grep -oE 'installSettle xray|reloadCore|handleXray start|handleSingBox start' | paste -sd' ' -)" \
        "${_fn}：写完配置交给共同的收尾，自己不起内核"
done
assert_equals "reloadCore" "$(sed -n '/^installSettle() {/,/^}/p' install.sh | grep -oE '^ *(reloadCore|handleXray start)$' | tr -d ' ' | paste -sd' ' -)" \
    "installSettle：Xray 经 reloadCore 重启——端口自检停过旁挂的 sing-box（链式、6 / 9），只起 Xray 它就一直停着"
# 协议卸光、出口表留着：coreKind 是空的，按出口表的 has_xray 认它是给哪个内核建的
echo '{"chains":[{"name":"us"}],"has_xray":false}' >"${VPS_ROOT}/sing-box/conf/chain_multi_info.json"
assert_equals "1" "$(run_vps 'coreKind=; chainRefuseCoreSwitch 1; echo passed' >/dev/null 2>&1; echo $?)" "换内核：sing-box 入口卸光协议留下的出口表，改装 Xray 被拒绝"
assert_equals "passed" "$(run_vps 'coreKind=; chainRefuseCoreSwitch 2; echo passed' 2>/dev/null)" "换内核：留下的出口表是 sing-box 内核建的，再装 sing-box 的协议照常"
echo '{"chains":[{"name":"us"}],"has_xray":true}' >"${VPS_ROOT}/sing-box/conf/chain_multi_info.json"
assert_equals "1" "$(run_vps 'coreKind=; chainRefuseCoreSwitch 2; echo passed' >/dev/null 2>&1; echo $?)" "换内核：留下的出口表接过 Xray，改装 sing-box 被拒绝"
assert_equals "passed" "$(run_vps 'coreKind=; chainRefuseCoreSwitch 1; echo passed' 2>/dev/null)" "换内核：留下的出口表接过 Xray，再装 Xray 照常"
rm -f "${VPS_ROOT}/sing-box/conf/chain_multi_info.json"
assert_equals "passed" "$(run_vps 'coreKind=2; chainRefuseCoreSwitch 1; echo passed' 2>/dev/null)" "换内核：只是出口 / 中继的机器可以换"
assert_equals "passed" "$(run_vps 'coreKind=; chainRefuseCoreSwitch 1; chainRefuseCoreSwitch 2; echo passed' 2>/dev/null)" "换内核：没有协议也没有出口表的机器装哪个内核都行"

# --- 302 重定向：白名单，引号、分号、空白、$、花括号、反斜杠都改得了 nginx 那一行 ---
_vpsUrls=""
for _u in "https://x.com/a?b=1&c=2" "http://1.2.3.4:8080/p" "https://x.com;return 200 pwn" "https://x.com/'" "https://x.com/\$host" "https://x.com/a b" \
          "https://x.com/{a}" "https://x.com/a\\b" 'https://x.com/"' "https://x.com/\`id\`" "https://x.com/a|b" "https://x.com/<a>" "ftp://x.com" ""; do
    _vpsUrls+="$(run_vps "isValidRedirectUrl '${_u//\'/\'\\\'\'}' && echo A || echo r")"
done
assert_equals "AArrrrrrrrrrrr" "${_vpsUrls}" "302 重定向：只收 http(s) 地址里的安全字符，黑名单字符类提前闭合那种全放行不再出现"

# --- SIP022 的 ss:// 链接：userinfo 是百分号编码的明文 method:password ---
assert_equals "2022-blake3-aes-128-gcm|xPU/ab+c==" \
    "$(run_vps "parseSSLink 'ss://2022-blake3-aes-128-gcm:xPU%2Fab%2Bc%3D%3D@192.0.2.5:8388#n'" | jq -r '"\(.method)|\(.password)"')" \
    "SS 链接：SIP022 的 userinfo 按百分号解码，密码里不再留着 %2F"
assert_equals "aes-128-gcm|pass" \
    "$(run_vps "parseSSLink 'ss://$(printf 'aes-128-gcm:pass' | base64 | tr -d '=')@192.0.2.5:8388#n'" | jq -r '"\(.method)|\(.password)"')" \
    "SS 链接：SIP002 的 base64 userinfo 照旧解码"

# --- ss / trojan / socks5 链接的地址也过校验：它会进测试节点的 TCP 探测，带命令替换的地址曾被 bash -c 执行 ---
_vpsBad=""
for _l in 'parseSSLink ss://YWVzLTEyOC1nY206cGFzcw@$(id):443#n' 'parseSSLink ss://YWVzLTEyOC1nY206cGFzcw@x;id;:443#n' 'parseTrojanLink trojan://pw@$(id):443#n' \
    'parseTrojanLink trojan://pw@a b:443#n' 'parseSOCKS5Link socks5://u:p@`id`:1080#n' 'parseSOCKS5Link socks5://[2001:db8::1:1080#n' 'parseTrojanLink trojan://pw@192.0.2.5:70000#n'; do
    _vpsBad+="$(run_vps "${_l%% *} '${_l#* }'" 2>/dev/null | jq -r '.server // empty' 2>/dev/null)|"
done
assert_equals "|||||||" "${_vpsBad}" "旧三种链接：地址带命令替换、分号、空格、方括号没闭合，或端口越界，都不产出节点"
assert_equals "192.0.2.5|443|example.com|1080" \
    "$(run_vps "parseTrojanLink 'trojan://pw@192.0.2.5:443?sni=a.example#n'; parseSOCKS5Link 'socks5://u:p@example.com:1080#n'" | jq -r '.server, .server_port' | paste -sd'|' -)" \
    "旧三种链接：正常的 IP 与域名照旧解析"

EXT_UUID_EARLY=0f3c8a4e-1b2d-4c5e-8f90-123456789abc
# --- 三种链接与 vless 共用一套拆分：IPv6、传输层、编码过的密码、base64 认证；sing-box 连不了的当场拒 ---
assert_equals "2001:db8::1|8388|2001:db8::1|443|2001:db8::1|1080" \
    "$(run_vps "parseSSLink 'ss://YWVzLTEyOC1nY206cGFzcw@[2001:db8::1]:8388#n'; parseTrojanLink 'trojan://pw@[2001:db8::1]:443#n'; parseSOCKS5Link 'socks5://[2001:db8::1]:1080#n'" | jq -r '.server, .server_port' | paste -sd'|' -)" \
    "旧三种链接：方括号里的 IPv6 拆成地址与端口"
assert_equals '{"type":"ws","path":"/ws","headers":{"Host":"cdn.example.com"}}|null|p@ss/w' \
    "$(run_vps "parseTrojanLink 'trojan://p%40ss%2Fw@192.0.2.5:443?type=ws&path=%2Fws&host=cdn.example.com#n'" | jq -r '"\(.transport | tojson)|\(.tls.alpn | tojson)|\(.password)"')" \
    "Trojan 链接：type=ws 带上传输层、不补含 h2 的 alpn，密码按百分号解码"
assert_equals '["h2","http/1.1"]|null|a.example' \
    "$(run_vps "parseTrojanLink 'trojan://pw@192.0.2.5:443/?xsni=evil.example&sni=a.example#n'" | jq -r '"\(.tls.alpn | tojson)|\(.transport | tojson)|\(.tls.server_name)"')" \
    "Trojan 链接：裸 TCP 照旧带 h2,http/1.1；sni 按整个键名取，端口后的斜杠不碍事"
assert_equals "user|pa:ss|u@x|p:w" \
    "$(run_vps "parseSOCKS5Link 'socks://$(printf 'user:pa:ss' | base64 | tr -d '=\n')@192.0.2.5:1080#n'; parseSOCKS5Link 'socks5://u%40x:p%3Aw@192.0.2.5:1080#n'" | jq -r '.username, .password' | paste -sd'|' -)" \
    "SOCKS5 链接：整段 base64 的认证与百分号编码的认证都解出来，不存成无认证"
assert_equals "p@ss|example.com|中文 node" \
    "$(run_vps "python3() { return 127; }; parseSSLink 'ss://$(printf 'aes-256-gcm:p@ss@example.com:443' | base64 | tr -d '\n')#%E4%B8%AD%E6%96%87%20node'" | jq -r '"\(.password)|\(.server)|\(.name)"')" \
    "SS 链接：旧式整段 base64 按最后一个 @ 切；名字不靠 python3 也解得开"
assert_equals "ok[1A[2Kfake|ax1b[2Kb|plain" \
    "$(run_vps "parseVlessLink 'vless://${EXT_UUID_EARLY}@192.0.2.5:443?security=tls#ok%1B%5B1A%1B%5B2Kfake'; parseTrojanLink 'trojan://pw@192.0.2.5:443#a%5Cx1b%5B2Kb'; parseVmessLink 'vmess://$(printf '{"ps":"pl\\u001bain","add":"192.0.2.5","port":443,"id":"%s"}' "${EXT_UUID_EARLY}" | base64 | tr -d '\n')'" | jq -r '.name' | paste -sd'|' -)" \
    "链接里的节点名：ESC 等控制字符与反斜杠去掉，不能拿光标控制序列盖掉屏幕上的服务器地址"
_vpsRefused=""
for _l in 'parseTrojanLink trojan://pw@192.0.2.5:443?type=xhttp#n' 'parseTrojanLink trojan://pw@192.0.2.5:443?security=none#n' \
    'parseSSLink ss://YWVzLTEyOC1nY206cGFzcw@192.0.2.5:8388/?plugin=obfs-local%3Bobfs%3Dhttp#n'; do
    _vpsRefused+="$(run_vps "${_l%% *} '${_l#* }'" 2>&1 | sed 's/\x1b\[[0-9;]*m//g' | grep -o '用不了：[a-zA-Z]* = [a-z-]*\|"server"' | paste -sd',' -)|"
done
assert_equals "用不了：type = xhttp|用不了：security = none|用不了：plugin = obfs-local|" "${_vpsRefused}" \
    "旧三种链接：sing-box 没有的传输、不带 TLS 的 Trojan、带插件的 SS 都拒绝并说出是哪一项，不产出节点"
_out=$(run_vps "parseTrojanLink 'trojan://pw@192.0.2.5:443?type=a%5C033%5B2J%1B%5B2Jb%5Cc#n'" 2>&1 | sed 's/\x1b\[[0-9;]*m//g')
assert_equals "0|1" "$(grep -c $'\x1b' <<<"${_out}")|$(grep -c '用不了：type = .*（格式不对，或 sing-box 不支持）' <<<"${_out}")" \
    "链接被拒的那一项：值里带转义写法与 ESC 也不清屏、不截掉提示，后半句照常打出来"
_vpsMark="${MOCK_ROOT}/vps_probe_mark"
rm -f "${_vpsMark}"
run_vps "command() { [[ \"\$2\" == nc ]] && return 1; builtin command \"\$@\"; }; _chainTCPProbe 'x;touch ${_vpsMark};' 9 1" >/dev/null 2>&1
assert_equals "no" "$([[ -e "${_vpsMark}" ]] && echo yes || echo no)" "TCP 探测：没有 nc 走 /dev/tcp 时，地址不被当成命令执行"

# --- vless / vmess 链接：解析出 sing-box 出站的形状，sing-box 连不了的当场拒绝 ---
EXT_UUID=0f3c8a4e-1b2d-4c5e-8f90-123456789abc
ext_vless() { run_vps "parseVlessLink 'vless://$1'" 2>&1; }
ext_vmess() { run_vps "parseVmessLink 'vmess://$(printf '%s' "$1" | base64 | tr -d '\n')'" 2>&1; }
assert_equals '{"name":"a b","type":"vless","server":"203.0.113.9","server_port":443,"uuid":"'"${EXT_UUID}"'","flow":"xtls-rprx-vision","tls":{"enabled":true,"server_name":"www.python.org","utls":{"enabled":true,"fingerprint":"chrome"},"reality":{"enabled":true,"public_key":"PBK","short_id":"ab12"}}}' \
    "$(ext_vless "${EXT_UUID}@203.0.113.9:443?encryption=none&security=reality&type=tcp&sni=www.python.org&fp=chrome&pbk=PBK&sid=ab12&flow=xtls-rprx-vision#a%20b" | jq -c .)" \
    "VLESS 链接：脚本发的 Reality 链接解析成 sing-box 出站，名字解码"
assert_equals "PBK|ab12" "$(ext_vless "${EXT_UUID}@203.0.113.9:443?encryption=none&security=reality&type=tcp&sni=www.python.org&fp=chrome&pbk=PBK&sid=ab12&flow=xtls-rprx-vision&support-x25519mlkem768=true#a" | jq -r '"\(.tls.reality.public_key)|\(.tls.reality.short_id)"')" \
    "VLESS 链接：带 support-x25519mlkem768 的 Reality 链接照常解析（sing-box 自己带 ML-KEM，这个参数不用管）"
assert_equals '{"name":"VLESS-a.example","type":"vless","server":"a.example","server_port":8443,"uuid":"'"${EXT_UUID}"'","tls":{"enabled":true,"server_name":"h.example","utls":{"enabled":true,"fingerprint":"chrome"}},"transport":{"type":"ws","path":"/p/ws","headers":{"Host":"h.example"}}}' \
    "$(ext_vless "${EXT_UUID}@a.example:8443?encryption=none&security=tls&type=ws&host=h.example&fp=chrome&path=%2Fp%2Fws" | jq -c .)" \
    "VLESS 链接：WS 路径解码，没写 sni 时用 host，没写名字时用地址"
assert_equals '["2001:db8::1",443,"grpc","svc",true,["h2","http/1.1"]]' \
    "$(ext_vless "${EXT_UUID}@[2001:db8::1]:443/?security=tls&type=grpc&serviceName=svc&allowInsecure=1&alpn=h2%2Chttp%2F1.1&sni=x.example" | jq -c '[.server, .server_port, .transport.type, .transport.service_name, .tls.insecure, .tls.alpn]')" \
    "VLESS 链接：IPv6 字面量去方括号，gRPC、跳过校验、多个 ALPN"
assert_equals 'null' "$(ext_vless "${EXT_UUID}@a.example:443?xsni=wrong&security=none" | jq -c '.tls')" "VLESS 链接：不加密时没有 tls；参数按整键匹配，xsni 不算 sni"
assert_equals 'x.example' "$(ext_vless "${EXT_UUID}@a.example:443?xsni=wrong&security=tls&sni=x.example" | jq -r '.tls.server_name')" "VLESS 链接：xsni 不会被当成 sni"
for _extCase in \
    "${EXT_UUID}@a.example:443?security=reality&type=xhttp&pbk=K|type = xhttp|sing-box 没有 XHTTP" \
    "${EXT_UUID}@a.example:443?security=tls&type=kcp|type = kcp|mKCP" \
    "${EXT_UUID}@a.example:443?encryption=mlkem768x25519plus.native.0rtt.x&security=tls|encryption = mlkem768x25519plus|VLESS Encryption" \
    "${EXT_UUID}@a.example:443?security=tls&flow=xtls-rprx-vision-udp443|flow = xtls-rprx-vision-udp443|别的 flow" \
    "${EXT_UUID}@a.example:443?security=tls&headerType=http|headerType = http|TCP 的 HTTP 伪装" \
    "${EXT_UUID}@a.example:443?security=tls&fp=bogus|fp = bogus|未知指纹（写进片段后整个 sing-box 起不来）" \
    "${EXT_UUID}@a.example:443?security=reality|pbk = |Reality 没有公钥" \
    "${EXT_UUID}@a.example:443?security=xtls|security = xtls|未知加密方式" \
    "not-a-uuid@a.example:443?security=tls|uuid = not-a-uuid|UUID 不合法" \
    "${EXT_UUID}@a.example:0443?security=tls|port = 0443|端口前导零（--argjson 会解析失败）" \
    "${EXT_UUID}@a.example:70000?security=tls|port = 70000|端口越界" \
    "${EXT_UUID}@a\"b.example:443?security=tls|server = a\"b.example|地址里有引号"; do
    IFS='|' read -r _extLink _extWant _extWhy <<<"${_extCase}"
    _extOut=$(ext_vless "${_extLink}")
    assert_contains "${_extOut}" "${_extWant}" "VLESS 链接：拒绝${_extWhy}，并说明是哪一项"
    assert_equals "" "$(grep -F '"type"' <<<"${_extOut}")" "VLESS 链接：拒绝${_extWhy}时不输出节点"
done
assert_equals '{"name":"vm","type":"vmess","server":"a.example","server_port":443,"uuid":"'"${EXT_UUID}"'","packet_encoding":"xudp","security":"auto","tls":{"enabled":true,"server_name":"h.example"},"transport":{"type":"ws","path":"/vws","headers":{"Host":"h.example"}}}' \
    "$(ext_vmess '{"port":443,"ps":"vm","tls":"tls","id":"'"${EXT_UUID}"'","aid":0,"v":2,"host":"h.example","type":"none","path":"/vws","net":"ws","add":"a.example","scy":"auto"}' | jq -c .)" \
    "VMess 链接：端口是数字也行，sni 缺省用 host，UDP 用 xudp，加密方式照链接存"
assert_equals '["httpupgrade","/u",7,8443,null]' \
    "$(ext_vmess '{"port":"8443","id":"'"${EXT_UUID}"'","aid":"7","path":"/u","net":"httpupgrade","add":"a.example","tls":""}' | jq -c '[.transport.type, .transport.path, .alter_id, .server_port, .tls]')" \
    "VMess 链接：端口与 aid 是字符串也行，空 tls 不加密"
assert_equals 'svc' "$(ext_vmess '{"port":443,"id":"'"${EXT_UUID}"'","path":"svc","net":"grpc","add":"a.example","tls":"tls"}' | jq -r '.transport.service_name')" "VMess 链接：gRPC 的 service_name 在 path 字段"
assert_contains "$(ext_vmess '{"port":443,"id":"'"${EXT_UUID}"'","net":"xhttp","add":"a.example"}')" "type = xhttp" "VMess 链接：拒绝 sing-box 没有的传输"
assert_contains "$(ext_vmess '{"port":443,"id":"'"${EXT_UUID}"'","net":"tcp","type":"http","add":"a.example"}')" "type = http" "VMess 链接：拒绝 TCP 的 HTTP 伪装"
assert_contains "$(ext_vmess '{"port":443,"id":"'"${EXT_UUID}"'","net":"tcp","scy":"bogus","add":"a.example"}')" "scy = bogus" "VMess 链接：拒绝未知加密"
assert_contains "$(ext_vmess '{"port":443,"id":"'"${EXT_UUID}"'","net":"tcp","aid":"x","add":"a.example"}')" "aid = x" "VMess 链接：拒绝 aid 不是数字"
assert_equals "1" "$(run_vps "parseVmessLink 'vmess://not-base64-json'" >/dev/null 2>&1; echo $?)" "VMess 链接：不是 base64 的 JSON 返回 1"
assert_equals "a\\b" "$(run_vps "_linkPercentDecode 'a\\b'")" "解码：带反斜杠的原样返回，不被 %b 当转义"

# 节点存盘后生成出站：只挑 sing-box 认的字段，id、name、enabled 这些写进片段会让合并失败
EXT_GEN_FN=$(sed -n '/^generateExternalOutboundConfig() {/,/^}/p' install.sh)
assert_equals '{"type":"vless","tag":"chain1","server":"a.example","server_port":443,"uuid":"u","flow":"xtls-rprx-vision","tls":{"enabled":true},"transport":{"type":"ws"}}' \
    "$(env EXT_GEN_FN="${EXT_GEN_FN}" bash -c 'eval "${EXT_GEN_FN}"; getExternalNodeById() { echo "{\"id\":\"i\",\"name\":\"n\",\"enabled\":true,\"created_at\":\"t\",\"type\":\"vless\",\"server\":\"a.example\",\"server_port\":443,\"uuid\":\"u\",\"flow\":\"xtls-rprx-vision\",\"tls\":{\"enabled\":true},\"transport\":{\"type\":\"ws\"}}"; }; generateExternalOutboundConfig i chain1' | jq -c .)" \
    "外部节点：VLESS 节点生成的出站只有 sing-box 认的字段"
assert_equals '["vmess","chain1","xudp",4]' \
    "$(env EXT_GEN_FN="${EXT_GEN_FN}" bash -c 'eval "${EXT_GEN_FN}"; getExternalNodeById() { echo "{\"id\":\"i\",\"name\":\"n\",\"type\":\"vmess\",\"server\":\"a\",\"server_port\":1,\"uuid\":\"u\",\"packet_encoding\":\"xudp\",\"alter_id\":4}"; }; generateExternalOutboundConfig i chain1' | jq -c '[.type, .tag, .packet_encoding, .alter_id]')" \
    "外部节点：VMess 节点的 packet_encoding 与 alter_id 带到出站"
# ext_gen_node NODE_JSON → 节点库里存着 NODE_JSON 时生成的出站
ext_gen_node() { env EXT_GEN_FN="${EXT_GEN_FN}" NODE="$1" bash -c 'eval "${EXT_GEN_FN}"; getExternalNodeById() { printf "%s\n" "${NODE}"; }; generateExternalOutboundConfig i chain1'; }
assert_equals 'aes-128-gcm|aes-128-gcm|none|chacha20-poly1305|auto|-' \
    "$({ for _scy in '' auto none chacha20-poly1305; do ext_gen_node "$(ext_vmess '{"port":443,"id":"'"${EXT_UUID}"'","net":"tcp","tls":"tls","add":"a.example","scy":"'"${_scy}"'"}')"; done; \
      for _scy in auto ''; do ext_gen_node "$(ext_vmess '{"port":443,"id":"'"${EXT_UUID}"'","net":"tcp","tls":"","add":"a.example","scy":"'"${_scy}"'"}')"; done; } | jq -r '.security // "-"' | paste -sd'|' -)" \
    "VMess 链接导入后的出站：带 TLS 时没写或写 auto 都换成 aes-128-gcm（sing-box 会换成 Xray 拒收的 zero），写明的照用；不加密时照链接"
assert_equals 'aes-128-gcm|auto' \
    "$({ ext_gen_node '{"id":"i","type":"vmess","server":"a.example","server_port":443,"uuid":"u","security":"auto","tls":{"enabled":true,"server_name":"a.example"}}'; \
      ext_gen_node '{"id":"i","type":"vmess","server":"a.example","server_port":80,"uuid":"u","security":"auto"}'; } | jq -r '.security' | paste -sd'|' -)" \
    "外部节点（库里早先存下的 VMess）：带 TLS 的 auto 生成出站时换成 aes-128-gcm，不加密的照存的写"

# --- 订阅：配置从端口渲染，安装流程选端口时它算已占 ---
vps_reset
run_vps 'renderSubscribeConf 50188 sub.example.org' >/dev/null 2>&1
assert_contains "$(cat "${VPS_NGINX}subscribe.conf")" "listen 50188  so_keepalive=on" "订阅渲染：没有该域名的证书就是 http"
: >"${VPS_ROOT}/tls/sub.example.org.crt"; : >"${VPS_ROOT}/tls/sub.example.org.key"
run_vps 'renderSubscribeConf 50188 sub.example.org' >/dev/null 2>&1
assert_contains "$(cat "${VPS_NGINX}subscribe.conf")" "server_name sub.example.org;" "订阅渲染：有证书就是 https，server_name 是给的域名"
assert_contains "$(grep -m1 listen "${VPS_NGINX}subscribe.conf")" "listen 50188 ssl" "订阅渲染：主 server 块排最前，第一行 listen 就是订阅端口"
assert_contains "$(cat "${VPS_NGINX}subscribe.conf")" "sing-box" "订阅渲染：readNginxSubscribe 认文件靠的 sing-box 这个词还在"
assert_equals "50188" "$(run_vps 'subscribeConfPort')" "订阅端口：从 subscribe.conf 第一行 listen 读出"
assert_contains "$(run_vps 'portsTakenFor 7 "'"${VPS_ROOT}"'/xray/conf" "" ""')" "50188" "选端口：订阅端口算已占（安装中 nginx 停着，/proc 看不到它）"
assert_equals "" "$(run_vps 'nginxConfigPath=; subscribeConfPort')" "订阅端口：没有 nginx 配置目录（一键 Reality）时为空"

# --- Reality 目标选本机域名：落到只听回环的独立伪装站，不再指订阅端口 ---
assert_equals "1" "$(run_vps 'renderRealityLocalDest nocert.example.org' >/dev/null 2>&1; echo $?)" "Reality 本机回落：没有该域名证书时不写、返回 1"
run_vps 'renderRealityLocalDest sub.example.org' >/dev/null 2>&1
assert_contains "$(cat "${VPS_NGINX}reality_dest.conf")" "listen 127.0.0.1:31305 ssl;" "Reality 本机回落：只听回环上的固定端口"
assert_contains "$(cat "${VPS_NGINX}reality_dest.conf")" "http2 on;" "Reality 本机回落：nginx ≥ 1.25.1 开 h2"

while IFS='|' read -r _version _listenH2 _http2On _reject; do
    : >"${VPS_NGINX}sing_box_VMess_HTTPUpgrade.conf"
    VPS_NGINX_VERSION="${_version}" run_vps 'domain=sub.example.org
        singBoxNginxConfig all 8443
        renderSubscribeConf 50188 "${domain}"
        renderRealityLocalDest "${domain}"'
    assert_equals "listen 8443${_listenH2} so_keepalive=on ssl;${_http2On}" \
        "$(sed -n 's/^[[:space:]]*\(listen 8443 .*\)/\1/p' "${VPS_NGINX}sing_box_VMess_HTTPUpgrade.conf")" "nginx（${_version}）：协议 11 的 HTTP/2"
    assert_equals "listen 50188 ssl so_keepalive=on;${_http2On}|${_reject}" \
        "$(sed -n 's/^    \(listen 50188 ssl so_keepalive=.*\)/\1/p' "${VPS_NGINX}subscribe.conf")|$(grep -c 'ssl_reject_handshake on;' "${VPS_NGINX}subscribe.conf")" \
        "nginx（${_version}）：订阅端口的 HTTP/2 与未知 SNI"
    assert_equals "listen 127.0.0.1:31305 ssl${_listenH2};|${_http2On}" \
        "$(sed -n 's/^    \(listen .*\)/\1/p' "${VPS_NGINX}reality_dest.conf")|$(sed -n 's/^    \(http2 on;\)$/\1/p' "${VPS_NGINX}reality_dest.conf")" \
        "nginx（${_version}）：Reality 本机目标的 HTTP/2"
done <<'VERSIONS'
nginx/1.25.3 (Ubuntu)||http2 on;|1
nginx/1.24.0 (Ubuntu)| http2||1
nginx/1.25.1||http2 on;|1
nginx/1.19.4| http2||1
nginx/1.19.3| http2||0
nginx/1.18.0| http2||0
unknown| http2||0
VERSIONS

# --- 普通加人：名字第一段与已有账号相同就拒（订阅文件按第一段分，两人会共用一份订阅、互见凭据）---
mkdir -p "${VPS_ROOT}/xray/conf"
printf '%s\n' '{"inbounds":[{"settings":{"clients":[{"id":"u1","email":"t-alice-VLESS_TCP/TLS_Vision"}]}}]}' >"${VPS_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json"
_vpsEmail() { run_vps "coreKind=1; configPath=${VPS_ROOT}/xray/conf/; frontingType=02_VLESS_TCP_inbounds; customUserEmail <<<'$1'" >/dev/null 2>&1; echo $?; }
assert_equals "1" "$(_vpsEmail t-bob)" "加人：t-bob 与已有的 t-alice 第一段相同，拒绝"
assert_equals "1" "$(_vpsEmail t)" "加人：名字正好是已有账号的第一段也拒"
assert_equals "0" "$(_vpsEmail bob)" "加人：第一段不撞就照常"
_vpsEmailRetry() { run_vps "coreKind=1; configPath=${VPS_ROOT}/xray/conf/; frontingType=02_VLESS_TCP_inbounds; printf '$1' | { customUserEmail >/dev/null 2>&1; echo \"\${currentCustomEmail}|\$?\"; }" 2>/dev/null; }
assert_equals "bob|0" "$(_vpsEmailRetry 'a b\nbob\n')" "加人：email 格式非法时重问，不退回 shell"
assert_equals "carol|0" "$(_vpsEmailRetry 't-bob\ncarol\n')" "加人：订阅键撞车时重问"
# 用户名回车取 UUID 的第一段：名字会出现在拼车页面与通知里，整个 UUID 就是凭据
_vpsEmailDefault() { run_vps "currentCustomUUID=550e8400-e29b-41d4-a716-446655440000; coreKind=1; configPath=${VPS_ROOT}/xray/conf/; frontingType=02_VLESS_TCP_inbounds; printf '$1' | { customUserEmail >/dev/null 2>&1; echo \"\${currentCustomEmail}|\$?\"; }" 2>/dev/null; }
assert_equals "550e8400|0" "$(_vpsEmailDefault '\n')" "加人：用户名回车取 UUID 的第一段，不含整个 UUID"
printf '%s\n' '{"inbounds":[{"settings":{"clients":[{"id":"u1","email":"t-alice-VLESS_TCP/TLS_Vision"},{"id":"u2","email":"550e8400-VLESS_TCP/TLS_Vision"}]}}]}' >"${VPS_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json"
assert_equals "carol|0" "$(_vpsEmailDefault '\ncarol\n')" "加人：回车得到的第一段与已有账号重名，照样重问"
assert_equals "" "$(_vpsEmailDefault '')" "加人：回车的名字重名、又读不到输入时退出，不空转"
# 管道上的 read -p 不显示提示，先回显参数再照常读输入。
_out=$(run_vps 'read() { printf "%s\n" "$@" >&2; builtin read "$@"; }
    coreKind=1; configPath="${XRAY_CONF_DIR}/"; frontingType=02_VLESS_TCP_inbounds
    currentCustomUUID=abcd1234-2222-3333-4444-555555555555; customUserEmail' <<<"" 2>&1)
assert_contains "${_out}" "[回车]取UUID第一段" "加人：用户名提示说明回车取 UUID 第一段"

# --- Reality：密钥沿用就连 shortId 一起沿用，旧链接的 sid 还对得上 ---
assert_equals "aaaa|bbbb" "$(run_vps 'realityShortId1=; currentRealityShortId=aaaa; currentRealityShortId2=bbbb; currentRealityPublicKey=PK; realityPublicKey=PK; initRealityShortIds; echo "${realityShortId1}|${realityShortId2}"')" \
    "Reality shortId：密钥沿用时 shortId 不再重新随机"
assert_equals "new" "$(run_vps 'realityShortId1=; currentRealityShortId=aaaa; currentRealityPublicKey=PK; realityPublicKey=NEW; initRealityShortIds; [[ "${realityShortId1}" != aaaa && ${#realityShortId1} -eq 16 ]] && echo new')" \
    "Reality shortId：换了密钥就随机新的一对"
rm -rf "${VPS_ROOT}" "${VPS_NGINX}" "${VPS_CALLS}"

echo ""

# ============================================================================
# showInstallStatus 的协议行（抽 install.sh 原文执行，不抄副本）
# ============================================================================

echo -e "${BLUE}[showInstallStatus] 协议显示行${NC}"

SHOW_STATUS_FN=$(sed -n '/^showInstallStatus() {/,/^}/p;/^xrayDaemonPid() {/,/^}/p;/^xrayDaemonRunning() {/,/^}/p;/^singBoxDaemonPid() {/,/^}/p;/^singBoxDaemonRunning() {/,/^}/p' install.sh)
assert_not_empty "${SHOW_STATUS_FN}" "showInstallStatus：抽到函数原文"

# 子 shell 里跑：桩掉进程探测与重扫盘，echoContent 只留文本并去掉行尾 \c，t 只留键名
render_install_status() (
    coreKind="$1"; currentInstallProtocolType="$2"
    pgrep() { :; }
    readInstallProtocolType() { :; }
    echoContent() { local s="$2"; printf '%s\n' "${s% \\c}"; }
    t() { printf '%s' "$1"; }
    eval "${SHOW_STATUS_FN}"
    showInstallStatus
)

assert_equals "$(printf '%s\n' '\nCORE_CURRENT_STOPPED' 'PROTOCOLS_INSTALLED:' \
    'VLESS+TCP[TLS_Vision]' 'VLESS+WS[TLS]' 'Trojan+gRPC[TLS]' 'VMess+WS[TLS]' 'Trojan+TCP[TLS]' \
    'VLESS+gRPC[TLS]' 'Hysteria2' 'VLESS+Reality+Vision' 'VLESS+Reality+gRPC' 'Tuic' 'Naive' \
    'VMess+TLS+HTTPUpgrade' 'VLESS+Reality+XHTTP' 'AnyTLS' 'SS2022' 'VLESS+XHTTP[TLS]' 'ShadowTLS+SS2022' 'Hysteria2' '')" \
    "$(render_install_status 2 ",0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,")" \
    "showInstallStatus：全部 18 个协议按 ID 升序、用菜单文案显示"
assert_equals "$(printf '%s\n' '\nCORE_CURRENT_STOPPED' 'PROTOCOLS_INSTALLED:' 'VLESS+Reality+Vision' 'Tuic' 'Naive' '')" \
    "$(render_install_status 1 ",10,9,7,")" \
    "showInstallStatus：显示顺序按 ID 数值、与状态串顺序无关"
assert_equals "$(printf '%s\n' '\nCORE_CURRENT_STOPPED')" \
    "$(render_install_status 2 "")" \
    "showInstallStatus：没有协议时不打协议行"

echo ""

# ============================================================================
# registry 是协议文件名的唯一真源；安装根只能从 PROXY_AGENT_DIR 派生
# ============================================================================

echo -e "${BLUE}[registry / 布局] install.sh 的协议文件名与安装根${NC}"

UNREGISTERED_NAMES=$(comm -23 \
    <(grep -oE '[0-9]{2}_[A-Za-z0-9]+(_[A-Za-z0-9]+)*_inbounds\.json' install.sh | sort -u) \
    <(grep -oE '[0-9]{2}_[A-Za-z0-9]+(_[A-Za-z0-9]+)*_inbounds\.json' lib/protocol-registry.sh | sort -u))
assert_equals "" "${UNREGISTERED_NAMES}" "install.sh 里出现的每个 *_inbounds.json 文件名都在 registry 里"

HARDCODED_ROOT=$(grep -n '/etc/Proxy-agent' install.sh lib/*.sh | grep -v 'PROXY_AGENT_DIR:-/etc/Proxy-agent')
assert_equals "" "${HARDCODED_ROOT}" "install.sh 与 lib/ 不再写死 /etc/Proxy-agent（只剩默认值惯用法）"

# Debian 12 / Ubuntu 22.04 自带 jq 1.6：关键字当变量名（--arg label → $label）整段 filter 编译失败，1.7 才放开
JQ_KEYWORD_VARS=$(grep -nE -- '--arg(json)? (as|def|module|import|include|if|then|elif|else|end|reduce|foreach|and|or|not|try|catch|label) |as \$(as|def|module|import|include|if|then|elif|else|end|reduce|foreach|and|or|not|try|catch|label)\b' install.sh lib/*.sh)
assert_equals "" "${JQ_KEYWORD_VARS}" "jq 变量名不用关键字（jq 1.6 不认 \$label 这类写法）"

# t() 用 bash 内置 printf 渲染，它不认 %2$s 这种位置参数：整条消息只剩第一个参数之前的字
LANG_POSITIONAL=$(grep -nE '%[0-9]+\\?\$' shell/lang/*.sh)
assert_equals "" "${LANG_POSITIONAL}" "语言文件不用 printf 位置参数"

# nginx 在不在跑一律经 nginxPids：按进程名精确判（-f 会把 "vim nginx.conf" 当成 nginx），且只认同一 PID 命名空间（不认容器里的）。
# 先去掉引号与反斜杠再比，任何拼法的 pgrep … nginx 只许出现这一处
NGINX_PGREP_CALLS=$(awk '
    /^[[:space:]]*#/ { next }
    {
        line = $0; gsub(/["\047\\]/, "", line)
        while (match(line, /pgrep[[:space:]][^|;&)`]*/)) {
            call = substr(line, RSTART, RLENGTH); line = substr(line, RSTART + RLENGTH)
            if (call !~ /nginx/) continue
            gsub(/[[:space:]]+/, " ", call); sub(/ $/, "", call)
            print FILENAME ":" FNR ": " call
        }
    }
' install.sh lib/*.sh)
assert_not_empty "${NGINX_PGREP_CALLS}" "抽到判 nginx 进程的 pgrep 调用"
assert_equals 'pgrep --ns $$ --nslist pid -x nginx' "$(sed 's/^[^ ]* //' <<< "${NGINX_PGREP_CALLS}")" \
    "install.sh 与 lib/ 判 nginx 进程只有 nginxPids 一处，按名字精确、限本 PID 命名空间"

# Xray 在不在跑只认服务那条 run -confdir：拼车统计的 api statsquery、配置检查的 run -test 都不算
XRAY_PGREP_CALLS=$(grep -niE 'pgrep[^|;&]*xray' install.sh lib/*.sh | grep -vE '^[^:]+:[0-9]+: *#' | grep -vF ':    pgrep -f "xray/[x]ray run -confdir"')
assert_equals "" "${XRAY_PGREP_CALLS}" "install.sh 与 lib/ 判 Xray 进程一律经 xrayDaemonPid（XRAY_BIN 这类大写写法也算）"
XRAY_ALIVE_FN=$(sed -n '/^xrayDaemonPid() {/,/^}/p;/^xrayDaemonRunning() {/,/^}/p' install.sh)
XRAY_ALIVE_DIR=$(mktemp -d)
mkdir -p "${XRAY_ALIVE_DIR}/xray"
printf '#!/bin/sh\nwhile :; do sleep 1; done\n' >"${XRAY_ALIVE_DIR}/xray/xray"
chmod +x "${XRAY_ALIVE_DIR}/xray/xray"
xray_alive_with() { # ARGS... → 起一个带这串参数的假 xray，打印 xrayDaemonRunning 的判定
    local pid verdict=no
    "${XRAY_ALIVE_DIR}/xray/xray" "$@" &
    pid=$!
    sleep 0.3
    (eval "${XRAY_ALIVE_FN}"; xrayDaemonRunning) && verdict=yes
    kill "${pid}" 2>/dev/null; wait "${pid}" 2>/dev/null
    echo "${verdict}"
}
assert_equals "no" "$(xray_alive_with api statsquery -s 127.0.0.1:31211 -reset)" "xrayDaemonRunning：拼车统计的 statsquery 不算服务在跑"
assert_equals "no" "$(xray_alive_with run -test -confdir /x/conf)" "xrayDaemonRunning：配置检查的 run -test 不算服务在跑"
assert_equals "yes" "$(xray_alive_with run -confdir /x/conf)" "xrayDaemonRunning：服务那条 run -confdir 算在跑"
# 两个脚本进程同时判（菜单操作撞上定时任务）：两边的 pgrep 不能在对方的命令行里认出模式，否则 Xray 停着也都说在跑
_xrayPeerHits=0
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
    [[ -n "$( (eval "${XRAY_ALIVE_FN}"; xrayDaemonPid & xrayDaemonPid; wait) )" ]] && _xrayPeerHits=$((_xrayPeerHits + 1))
done
assert_equals "0" "${_xrayPeerHits}" "xrayDaemonPid：Xray 没在跑时，两处同时判 20 轮都说没在跑"
rm -rf "${XRAY_ALIVE_DIR}"

# sing-box 在不在跑只认服务那条 run -c <合并配置>：同机另一个叫 sing-box 的进程（客户端、第二个实例）不算
SB_PGREP_CALLS=$(grep -nE 'pgrep[^|;&]*sing' install.sh lib/*.sh | grep -v '^install.sh:[0-9]*: *pgrep -f "^${SINGBOX_BIN} run -c ${SINGBOX_MERGED_CONFIG}"$')
assert_equals "" "${SB_PGREP_CALLS}" "install.sh 与 lib/ 判 sing-box 进程一律经 singBoxDaemonPid"
SB_ALIVE_FN=$(sed -n '/^singBoxDaemonPid() {/,/^}/p;/^singBoxDaemonRunning() {/,/^}/p' install.sh)
SB_ALIVE_DIR=$(mktemp -d)
SB_CONF="${SB_ALIVE_DIR}/sing-box/conf/config.json"
mkdir -p "${SB_ALIVE_DIR}/sing-box/conf" "${SB_ALIVE_DIR}/other"
# 装着的那个用 exec -a 让命令行以二进制路径开头（真服务就是这样）；另一个是进程名也叫 sing-box 的脚本
printf '#!/bin/bash\nexec -a "$0 $*" sleep 300\n' >"${SB_ALIVE_DIR}/sing-box/sing-box"
printf '#!/bin/sh\nwhile :; do sleep 1; done\n' >"${SB_ALIVE_DIR}/other/sing-box"
chmod +x "${SB_ALIVE_DIR}/sing-box/sing-box" "${SB_ALIVE_DIR}/other/sing-box"
# sb_with BIN CODE ARGS... → 起一个带这串参数的假 sing-box，在装在 SB_ALIVE_DIR 的环境里跑 CODE
sb_with() {
    local pid bin=$1 code=$2
    shift 2
    "${bin}" "$@" &
    pid=$!
    sleep 0.3
    env PROXY_AGENT_DIR="${SB_ALIVE_DIR}" SB_FNS="${SB_ALIVE_FN}"$'\n'"$(sed -n '/^handleSingBox() {/,/^}/p' install.sh)" bash -c '
        source lib/constants.sh; eval "${SB_FNS}"
        ensureAlpineProcps() { :; }; ownCoreBinary() { :; }; labelCoreBinary() { :; }; ensureOpenrcNofile() { :; }; sleep() { :; }; echoContent() { echo "$2"; }
        '"${code}" 2>&1
    kill "${pid}" 2>/dev/null; wait "${pid}" 2>/dev/null
}
SB_ALIVE='singBoxDaemonRunning && echo yes || echo no'
assert_equals "no" "$(sb_with "${SB_ALIVE_DIR}/other/sing-box" "${SB_ALIVE}" run -c /root/client.json)" \
    "singBoxDaemonRunning：同机另一个叫 sing-box 的进程不算服务在跑"
assert_equals "no" "$(sb_with "${SB_ALIVE_DIR}/sing-box/sing-box" "${SB_ALIVE}" check -c "${SB_CONF}")" \
    "singBoxDaemonRunning：配置检查不算服务在跑"
assert_equals "yes" "$(sb_with "${SB_ALIVE_DIR}/sing-box/sing-box" "${SB_ALIVE}" run -c "${SB_CONF}")" \
    "singBoxDaemonRunning：服务那条 run -c 合并配置算在跑"
assert_equals "no" "$(sb_with /bin/bash "${SB_ALIVE}" -c "sleep 5; : ${SB_ALIVE_DIR}/sing-box/sing-box run -c ${SB_CONF}")" \
    "singBoxDaemonRunning：命令行里只是含着这串（bash -c、grep）不算"
assert_equals "rc=0" "$(sb_with "${SB_ALIVE_DIR}/other/sing-box" 'handleSingBox stop; echo "rc=$?"' run -c /root/client.json | tail -1)" \
    "handleSingBox stop：同机另有 sing-box 进程时照常报停好，不退出"
rm -rf "${SB_ALIVE_DIR}"

# nginxBlog：目录里有用户自己的东西时先问、默认保留；nginx 包自带的页面不算
NGINX_BLOG_FN=$(sed -n '/^nginxStaticHasForeignContent() {/,/^}/p;/^blogSiteTemplate() {/,/^}/p;/^blogSiteMark() {/,/^}/p;/^blogPick() {/,/^}/p;/^blogSiteLay() {/,/^}/p;/^nginxBlog() {/,/^}/p' install.sh)
BLOG_DIR=$(mktemp -d)
run_blog() { # 在子 shell 里跑 nginxBlog，wget 桩成下载失败并记一笔；打印输出
    (
        export V2RAY_LANG=zh_CN; source lib/i18n.sh; source lib/utils.sh
        nginxStaticPath="${BLOG_DIR}/"; release=debian; lastInstallationConfig=
        handleSingBox() {
            [[ "$1" != start ]] || jq -s "{inbounds: [.[].inbounds[]?]}" "${SINGBOX_FRAGMENT_DIR}"/*.json >"${SINGBOX_MERGED_CONFIG}"
        }
        echoContent() { printf '%s\n' "$2"; }
        wget() { echo "WGET"; return 1; }
        randomNum() { echo 0; }
        eval "${NGINX_BLOG_FN}"
        nginxBlog
    ) 2>&1
}
printf '<title>Welcome to nginx!</title>\n' >"${BLOG_DIR}/index.html"
echo x >"${BLOG_DIR}/50x.html"
_out=$(run_blog </dev/null)
assert_equals "no|yes" "$([[ "${_out}" == *"没有换成伪装站"* ]] && echo yes || echo no)|$([[ "${_out}" == *WGET* ]] && echo yes || echo no)" \
    "nginxBlog：只有 nginx 包自带的页面时不问，照常装伪装站"
echo mine >"${BLOG_DIR}/blog.html"
_out=$(printf 'n\n' | run_blog)
assert_equals "yes|no|mine" "$([[ "${_out}" == *"没有换成伪装站"* ]] && echo yes || echo no)|$([[ "${_out}" == *WGET* ]] && echo yes || echo no)|$(cat "${BLOG_DIR}/blog.html")" \
    "nginxBlog：有用户自己的文件时先问，回答 n 不下载、原样保留"
_out=$(run_blog </dev/null)
assert_equals "no|mine" "$([[ "${_out}" == *WGET* ]] && echo yes || echo no)|$(cat "${BLOG_DIR}/blog.html")" "nginxBlog：没有终端可答时默认保留"
_out=$(printf 'y\n' | run_blog)
assert_contains "${_out}" "WGET" "nginxBlog：回答 y 才去装伪装站"
rm -rf "${BLOG_DIR}"

# doctor 证书段：没有协议入站、核心却装着（只跑链式角色的 sing-box 机器）时不说「未检测到核心」
DOCTOR_CERT_FN=$(sed -n '/^_doctorCheckCert() {/,/^}/p' install.sh)
DOCTOR_TLS=$(mktemp -d)
doctor_cert_rows() { # coreKind → 证书两行的跳过理由（干净 bash：本 shell 的 TLS_DIR 已 readonly）
    env -u TLS_DIR -u SINGBOX_BIN -u SINGBOX_FRAGMENT_DIR V2RAY_LANG=zh_CN DOCTOR_TLS="${DOCTOR_TLS}" DOCTOR_CERT_FN="${DOCTOR_CERT_FN}" CORE="$1" bash -c '
        source lib/i18n.sh
        TLS_DIR="${DOCTOR_TLS}"; SINGBOX_BIN=/nonexistent; SINGBOX_FRAGMENT_DIR=/nonexistent
        currentInstallProtocolType=; coreKind="${CORE}"
        _doctorSection() { :; }; _doctorRow() { [[ "$2" == skip ]] && printf "%s\n" "$3"; }
        eval "${DOCTOR_CERT_FN}"
        _doctorCheckCert' 2>&1 | sort -u
}
assert_equals "没有需要证书的协议" "$(doctor_cert_rows 2)" "doctor 证书：核心装着、没有协议入站时说没有需要证书的协议"
assert_equals "未检测到已安装核心" "$(doctor_cert_rows "")" "doctor 证书：真没有核心时照旧"
rm -rf "${DOCTOR_TLS}"

# --- doctor：在用证书与配置安全。真 openssl 造证书，函数原文执行 ---
DS_FNS=$(sed -n '/^_doctorConfigFiles() {/,/^}/p;/^_doctorJqFiles() {/,/^}/p;/^_doctorCertsInUse() {/,/^}/p;/^_doctorCheckOneCert() {/,/^}/p;/^_doctorCheckCert() {/,/^}/p;/^auditUuidWeak() {/,/^}/p;/^_doctorCheckSecurity() {/,/^}/p;/^_doctorCheckConfig() {/,/^}/p;/^_doctorCheckRealityLocalDest() {/,/^}/p;/^_doctorCheckDestLatency() {/,/^}/p;/^_doctorCheckChainWiring() {/,/^}/p;/^xrayChainUnwired() {/,/^}/p;/^chainXrayWired() {/,/^}/p;/^verifyCertExpiry() {/,/^}/p;/^verifyCertKeyMatch() {/,/^}/p' install.sh)
DC_ROOT="${MOCK_ROOT}/doctor-sec.root"
DS_CA="${MOCK_ROOT}/doctor-sec.ca"
rm -rf "${DS_CA}" && mkdir -p "${DS_CA}"
dc_key() { openssl req -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -keyout "$1" -out "$2" -subj "/CN=$3" 2>/dev/null; }
dc_key "${DS_CA}/ca.key" "${DS_CA}/ca.csr" ds-ca
openssl x509 -req -in "${DS_CA}/ca.csr" -signkey "${DS_CA}/ca.key" -days 365 -out "${DS_CA}/ca.crt" 2>/dev/null
dc_reset() { rm -rf "${DC_ROOT}"; mkdir -p "${DC_ROOT}/tls" "${DC_ROOT}/xray/conf" "${DC_ROOT}/sing-box/conf/config"; : >"${DC_ROOT}/xray/xray"; }
# dc_leaf NAME SAN DAYS [chain] → tls/NAME.crt + .key，测试 CA 签；chain 时把 CA 也写进文件，等于 fullchain
dc_leaf() {
    dc_key "${DC_ROOT}/tls/$1.key" "${DS_CA}/leaf.csr" "$2"
    openssl x509 -req -in "${DS_CA}/leaf.csr" -CA "${DS_CA}/ca.crt" -CAkey "${DS_CA}/ca.key" -CAcreateserial -days "$3" \
        -extfile <(printf 'subjectAltName=DNS:%s\n' "$2") -out "${DC_ROOT}/tls/$1.crt" 2>/dev/null
    [[ -n "${4:-}" ]] && cat "${DS_CA}/ca.crt" >>"${DC_ROOT}/tls/$1.crt"
}
# dc_use NAME → Xray 的入站引用 tls/NAME.crt
dc_use() {
    jq -n --arg c "${DC_ROOT}/tls/$1.crt" --arg k "${DC_ROOT}/tls/$1.key" \
        '{inbounds: [{streamSettings: {tlsSettings: {certificates: [{certificateFile: $c, keyFile: $k}]}}}]}' >"${DC_ROOT}/xray/conf/02.json"
}
# run_dc FUNC → 打印 状态|行名|详情
run_dc() {
    env PROXY_AGENT_DIR="${DC_ROOT}" V2RAY_LANG=en DS_FNS="${DS_FNS}" DS_CORE="${DS_CORE:-1}" DS_HOST="${DS_HOST:-}" DS_LISTEN="${DS_LISTEN:-}" DS_PROBE="${DS_PROBE:-}" DS_XTEST="${DS_XTEST:-}" DS_SIDECAR="${DS_SIDECAR:-}" bash -c '
        source lib/i18n.sh; source lib/constants.sh; source lib/utils.sh; source lib/json-utils.sh; source lib/protocol-registry.sh
        eval "${DS_FNS}"
        _doctorSection() { :; }; _doctorRow() { printf "%s|%s|%s\n" "$2" "$1" "$3"; }
        echoContent() { :; }
        listeningPorts() { printf "%s\n" ${DS_LISTEN}; }
        xrayConfigTest() { [[ -z "${DS_XTEST:-}" ]] || { printf "%s\n" "${DS_XTEST}"; return 1; }; }
        singBoxFragmentsHaveInbounds() { [[ -n "${DS_SIDECAR:-}" ]]; }
        destProbe() { local h ms; while read -r h ms; do [[ "${h}" == "$1:$2" ]] && { echo "${ms} 0"; return 0; }; done <<<"${DS_PROBE:-}"; return 1; }
        coreKind=${DS_CORE} currentHost=${DS_HOST} currentInstallProtocolType=",0,"
        "$1"' _ "$1" 2>&1
}
dc_reset; dc_leaf a.example a.example 60 chain; dc_use a.example
dc_key "${DC_ROOT}/tls/0stale.example.key" "${DS_CA}/x.csr" stale
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -keyout "${DS_CA}/other.key" -out "${DC_ROOT}/tls/0stale.example.crt" -subj /CN=stale -days 1 2>/dev/null
_out=$(run_dc _doctorCheckCert)
assert_equals "" "$(grep -E '^(fail|warn)\|' <<<"${_out}")" "doctor 证书：tls/ 排在前面的旧证书配不上私钥也不算，查的是配置在用的那张"
assert_contains "${_out}" "pass|Certificate covers domain|a.example" "doctor 证书：在用证书覆盖域名"
assert_contains "${_out}" "pass|Certificate chain|a.example.crt" "doctor 证书：fullchain 算完整"

dc_reset; dc_leaf a.example a.example 10 chain; dc_use a.example
assert_contains "$(run_dc _doctorCheckCert)" "warn|Certificate expiry|a.example.crt expires in under 14 days" "doctor 证书：少于 14 天黄（续期窗口 15 天，这时本该换过了）"
dc_reset; dc_leaf a.example a.example 20 chain; dc_use a.example
assert_contains "$(run_dc _doctorCheckCert)" "pass|Certificate expiry|a.example.crt" "doctor 证书：还在续期窗口内不黄"
dc_reset; dc_leaf a.example a.example 60; dc_use a.example
assert_contains "$(run_dc _doctorCheckCert)" "warn|Certificate chain|a.example.crt holds one certificate" "doctor 证书：只有叶子证书黄"
dc_reset; dc_leaf a.example b.example 60 chain; dc_use a.example
assert_contains "$(run_dc _doctorCheckCert)" "fail|Certificate covers domain|the certificate does not cover a.example" "doctor 证书：SAN 不含域名红"
dc_reset; dc_leaf w.a.example '*.a.example' 60 chain; dc_use w.a.example
assert_contains "$(run_dc _doctorCheckCert)" "pass|Certificate covers domain|w.a.example" "doctor 证书：通配符证书算覆盖"
dc_reset; dc_leaf a.example a.example 60 chain; dc_use a.example
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -keyout "${DC_ROOT}/tls/a.example.key" -out "${DC_ROOT}/tls/a.example.crt" -subj /CN=a.example -addext subjectAltName=DNS:a.example -days 60 2>/dev/null
_out=$(run_dc _doctorCheckCert)
assert_contains "${_out}" "fail|Self-signed certificate|a.example.crt is self-signed" "doctor 证书：自签红"
assert_equals "" "$(grep 'Certificate chain' <<<"${_out}")" "doctor 证书：自签时不再报证书链"
dc_reset; dc_leaf a.example a.example 60 chain; dc_use a.example
dc_key "${DC_ROOT}/tls/a.example.key" "${DS_CA}/x.csr" other
assert_contains "$(run_dc _doctorCheckCert)" "fail|Certificate / key match|a.example.crt does not match" "doctor 证书：证书与私钥对不上红"
dc_reset; dc_use gone.example
assert_contains "$(run_dc _doctorCheckCert)" "fail|Certificate expiry|gone.example.crt is expired, unreadable or missing" "doctor 证书：配置引用的证书不在了红"
dc_reset; dc_leaf h.example h.example 60 chain
assert_contains "$(DS_HOST=h.example run_dc _doctorCheckCert)" "pass|Certificate expiry|h.example.crt" "doctor 证书：配置里没引用时（11 的证书在 nginx 里）按当前域名查"
dc_reset
assert_contains "$(run_dc _doctorCheckCert)" "warn|Certificate expiry|no certificate referenced" "doctor 证书：哪张都没有时黄，不红"
# 已过期的证书只能经 openssl ca 指定日期造出来
dc_reset; dc_leaf a.example a.example 60 chain; dc_use a.example
(cd "${DS_CA}" && : >index.txt && echo 01 >serial &&
    printf '[ca]\ndefault_ca=d\n[d]\ndir=.\ndatabase=index.txt\nserial=serial\nnew_certs_dir=.\ndefault_md=sha256\npolicy=p\n[p]\ncommonName=supplied\n' >ca.conf &&
    openssl ca -batch -config ca.conf -cert ca.crt -keyfile ca.key -in leaf.csr -out "${DC_ROOT}/tls/a.example.crt" -startdate 20200101000000Z -enddate 20200102000000Z -notext >/dev/null 2>&1)
assert_contains "$(run_dc _doctorCheckCert)" "fail|Certificate expiry|a.example.crt is expired" "doctor 证书：已过期红"

dc_sec() { printf '%s\n' "$1" >"${DC_ROOT}/xray/conf/$2"; run_dc _doctorCheckSecurity; }
dc_reset
_out=$(dc_sec '{"inbounds":[{"settings":{"clients":[{"id":"00000000-0000-0000-0000-000000000000","email":"alice-VLESS_TCP"},{"id":"550E8400-E29B-41D4-A716-446655440000","email":"carol-VLESS_WS"},{"id":"9b1deb4d-3b7d-4bad-9bdd-2b0d7b3dcb6d","email":"bob-VLESS_TCP"}]}}]}' a.json)
assert_contains "${_out}" "fail|Account UUIDs|these accounts use a public sample or single-digit UUID that anyone can guess, replace them: alice,carol" "doctor 配置安全：全零和文档示例 UUID 红，大小写不论，名字去掉协议后缀"
dc_reset
_out=$(dc_sec '{"inbounds":[{"settings":{"clients":[{"id":"11111111-2222-3333-4444-555555555555","email":"a-x"}]}},{"users":[{"password":"aGVsbG8gd29ybGQgaGVsbG8h","name":"b-y"}]}],"outbounds":[{"settings":{"vnext":[{"users":[{"id":"00000000-0000-0000-0000-000000000000"}]}]}}]}' a.json)
assert_contains "${_out}" "pass|Account UUIDs|1" "doctor 配置安全：普通手填 UUID 不算弱，SS 密码不当 UUID，出站里的不算账号"
dc_reset
assert_contains "$(dc_sec '{"inbounds":[{"users":[{"password":"ffffffff-ffff-ffff-ffff-ffffffffffff","name":"t-trojan"}]}]}' a.json)" "fail|Account UUIDs" "doctor 配置安全：Trojan、Hysteria2 这类把 UUID 当密码的也查"
dc_reset
assert_contains "$(dc_sec '{"inbounds":[{"settings":{"clients":[{"auth":"00000000-0000-0000-0000-000000000000","email":"hy-xray_hysteria2"}]}}]}' a.json)" "replace them: hy" "doctor 配置安全：Xray 原生 Hysteria2 的凭据在 auth 里，也查"
dc_reset
_out=$(dc_sec '{"outbounds":[{"tag":"keep","tls":{"insecure":false}},{"tag":"node1","tls":{"insecure":true}},{"tag":"old","streamSettings":{"tlsSettings":{"allowInsecure":true}}}]}' a.json)
assert_contains "${_out}" "warn|Outbound certificate checks|these outbounds do not verify the peer certificate: node1,old" "doctor 配置安全：不校验证书的出站黄，insecure:false 不算"
assert_equals "" "$(grep '^fail|' <<<"${_out}")" "doctor 配置安全：不校验证书是用户选的，不红"
dc_reset
assert_contains "$(dc_sec '{"log":{"loglevel":"debug","access":"none"}}' a.json)" "warn|Log level|currently debug" "doctor 配置安全：debug 黄"
dc_reset
_out=$(dc_sec '{"log":{"loglevel":"warning","access":"none"}}' a.json)
assert_contains "${_out}" "pass|Log level|warning" "doctor 配置安全：warning 不黄"
assert_contains "${_out}" "pass|Access log|" "doctor 配置安全：access 为 none 算关着"
dc_reset
printf 'x%.0s' 1 2 3 4 5 >"${DC_ROOT}/access.log"
assert_contains "$(dc_sec "{\"log\":{\"access\":\"${DC_ROOT}/access.log\"}}" a.json)" "warn|Access log|on, it records every user's destinations (${DC_ROOT}/access.log, 5 bytes)" "doctor 配置安全：访问日志开着黄，带路径和大小"
dc_reset
_out=$(dc_sec '{"log":{"error":"/x/error.log","loglevel":"info"}}' a.json)
assert_contains "${_out}" "warn|Access log|not off: Xray writes every connection to the system journal" "doctor 配置安全：有 log 段而没写 access 黄（Xray 这时把访问日志打到标准输出），另一条文案"
assert_contains "${_out}" "warn|Log level|currently info" "doctor 配置安全：info 也黄（逐条记连接）"
dc_reset
assert_contains "$(dc_sec '{"inbounds":[]}' a.json)" "pass|Access log|" "doctor 配置安全：哪个文件都没有 log 段时访问日志算关着（Xray 没有 log 配置就不记）"
dc_reset
printf '%s\n' '{"log":{"level":"info"}}' >"${DC_ROOT}/sing-box/conf/config/00_log.json"
assert_contains "$(DS_CORE=2 run_dc _doctorCheckSecurity)" "warn|Log level|currently info" "doctor 配置安全：sing-box 的 info 也黄"
dc_reset
printf '%s\n' '{"log":{"level":"warn"}}' >"${DC_ROOT}/sing-box/conf/config/00_log.json"
assert_contains "$(DS_CORE=2 run_dc _doctorCheckSecurity)" "pass|Log level|warn" "doctor 配置安全：sing-box 的 warn 不黄"
dc_reset
printf '%s\n' '{"log":{"level":"trace"}}' >"${DC_ROOT}/sing-box/conf/config/00_log.json"
_out=$(DS_CORE=2 run_dc _doctorCheckSecurity)
assert_contains "${_out}" "warn|Log level|currently trace" "doctor 配置安全：sing-box 的日志级别也查"
assert_equals "" "$(grep 'Access log' <<<"${_out}")" "doctor 配置安全：sing-box 没有访问日志这一行"
dc_reset
printf '%s\n' '{"log":{"loglevel":"debug"}}' >"${DC_ROOT}/sing-box/conf/config/00_log.json"
assert_contains "$(DS_CORE=2 run_dc _doctorCheckSecurity)" "warn|Log level" "doctor 配置安全：内核是 sing-box 时读它的片段"
printf '%s\n' '{"log":{"loglevel":"debug"}}' >"${DC_ROOT}/xray/conf/a.json"
rm -f "${DC_ROOT}/sing-box/conf/config/00_log.json"
assert_contains "$(DS_CORE=2 run_dc _doctorCheckSecurity)" "skip|Account UUIDs" "doctor 配置安全：换到 sing-box 后 xray/conf 里剩的不算在读的配置"
dc_reset
printf '%s\n' '{}' >"${DC_ROOT}/xray/conf/ok.json"
: >"${DC_ROOT}/xray/conf/empty.json"
assert_contains "$(run_dc _doctorCheckConfig)" "fail|Config file validation|1/2 invalid: empty.json" "doctor 配置：空文件算坏（jq -e . 对空输入返回 0，放过去了）"
# JSON 都读得懂之后交给内核整份校验；Xray 机上片段里有入站的旁挂 sing-box 也查它合并出来的配置
assert_contains "$(DS_XTEST=$'Xray 26.11.9\n\nFailed to start: unknown field' run_dc _doctorCheckConfig)" "fail|Config file validation|1/2 invalid: empty.json" "doctor 配置：有读不懂的文件时先报它，不再往下校验"
rm -f "${DC_ROOT}/xray/conf/empty.json"
assert_contains "$(run_dc _doctorCheckConfig)" "pass|Config file validation|1 files OK" "doctor 配置：JSON 与内核校验都过，通过"
assert_contains "$(DS_XTEST=$'Xray 26.11.9\n\nFailed to start: unknown field' run_dc _doctorCheckConfig)" "fail|Config file validation|xray run -test: Failed to start: unknown field" \
    "doctor 配置：JSON 语法没问题、内核不认（以前只查语法，这里是绿的），报内核给的最后一行原因"
assert_equals "0" "$(run_dc _doctorCheckConfig | grep -c 'Sidecar')" "doctor 配置：没有旁挂时不查 sing-box"
printf '#!/bin/sh\n[ "$1" = check ] && [ -s "$3" ]\n' >"${DC_ROOT}/sing-box/sing-box" && chmod +x "${DC_ROOT}/sing-box/sing-box"
assert_contains "$(DS_SIDECAR=1 run_dc _doctorCheckConfig)" "fail|Sidecar sing-box config validation|sing-box check failed" "doctor 配置：旁挂的合并配置不在或 check 不过，红"
printf '{}\n' >"${DC_ROOT}/sing-box/conf/config.json"
assert_contains "$(DS_SIDECAR=1 run_dc _doctorCheckConfig)" "pass|Sidecar sing-box config validation|sing-box check OK" "doctor 配置：旁挂的合并配置 check 通过，绿"
# doctor 配置：Reality 的目标在回环上（本机域名当目标）时看那个端口有没有人听。Xray 的 7 / 12 写 target，sing-box 的 7 写 handshake
dc_reset
printf '%s\n' '{"inbounds":[{"port":443},{"streamSettings":{"realitySettings":{"target":"127.0.0.1:31305"}}}]}' >"${DC_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json"
printf '%s\n' '{"inbounds":[{"streamSettings":{"realitySettings":{"target":"127.0.0.1:31305"}}}]}' >"${DC_ROOT}/xray/conf/12_VLESS_XHTTP_inbounds.json"
assert_contains "$(DS_LISTEN="22 443 31300" run_dc _doctorCheckConfig)" "fail|Reality local target|nothing listens on 127.0.0.1:31305," \
    "doctor 配置：本机目标的端口没人听红（nginx 没读到 reality_dest.conf，7 与 12 每次握手都断）"
assert_equals "pass|Reality local target|127.0.0.1:31305" "$(DS_LISTEN="22 443 31305" run_dc _doctorCheckConfig | grep 'Reality local target')" \
    "doctor 配置：本机目标有人听，7 与 12 同一个端口只报一行"
printf '%s\n' '{"inbounds":[{"port":443},{"streamSettings":{"realitySettings":{"target":"dl.google.com:443"}}}]}' >"${DC_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json"
rm -f "${DC_ROOT}/xray/conf/12_VLESS_XHTTP_inbounds.json"
assert_equals "" "$(run_dc _doctorCheckConfig | grep 'Reality local target')" "doctor 配置：目标是外站时没有这一行"
printf '%s\n' '{"inbounds":[{"tls":{"reality":{"handshake":{"server":"127.0.0.1","server_port":31305}}}}]}' >"${DC_ROOT}/sing-box/conf/config/07_VLESS_vision_reality_inbounds.json"
assert_contains "$(DS_CORE=2 DS_LISTEN="443" run_dc _doctorCheckConfig)" "fail|Reality local target|nothing listens on 127.0.0.1:31305," \
    "doctor 配置：sing-box 的 7 以本机域名为目标时也查"
# doctor 网络：Reality / ShadowTLS 的外部目标各一行握手耗时，超过 100 ms 告警、连不上告警；本机目标不测，7 与 12 同一个目标只测一次。
# Xray 机上旁挂的 sing-box 片段也算（destProbe 按「目标 毫秒」表打桩，不在表里的算连不上）
dc_reset
: >"${DC_ROOT}/sing-box/sing-box"
printf '%s\n' '{"inbounds":[{"port":443},{"streamSettings":{"realitySettings":{"target":"far.example:443"}}}]}' >"${DC_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json"
printf '%s\n' '{"inbounds":[{"streamSettings":{"realitySettings":{"target":"far.example:443"}}}]}' >"${DC_ROOT}/xray/conf/12_VLESS_XHTTP_inbounds.json"
printf '%s\n' '{"inbounds":[{"tls":{"reality":{"handshake":{"server":"near.example","server_port":8443}}}}]}' >"${DC_ROOT}/sing-box/conf/config/08.json"
printf '%s\n' '{"inbounds":[{"type":"shadowtls","handshake":{"server":"st.example","server_port":443}},{"type":"shadowsocks"}]}' >"${DC_ROOT}/sing-box/conf/config/16.json"
printf '%s\n' '{"inbounds":[{"tls":{"reality":{"handshake":{"server":"127.0.0.1","server_port":31305}}}}]}' >"${DC_ROOT}/sing-box/conf/config/09.json"
assert_equals "warn|Reality / ShadowTLS target handshake|far.example:443 takes 101 ms, and every new connection waits that long: pick the target again and press Enter for a random one close by (Reality in menu 5; for ShadowTLS, reinstall it without reusing the last target). Clients need a subscription update after the target changes
pass|Reality / ShadowTLS target handshake|near.example:8443 100 ms
warn|Reality / ShadowTLS target handshake|st.example:443 is unreachable: every handshake of that protocol fails meanwhile" \
    "$(DS_PROBE=$'far.example:443 101\nnear.example:8443 100' run_dc _doctorCheckDestLatency)" \
    "doctor 网络：外部目标各报一行耗时（超过 100 ms 与连不上告警），本机目标不测，同一个目标只测一次"
rm -f "${DC_ROOT}"/xray/conf/*.json "${DC_ROOT}"/sing-box/conf/config/0[8].json "${DC_ROOT}"/sing-box/conf/config/16.json
assert_equals "" "$(run_dc _doctorCheckDestLatency)" "doctor 网络：只有本机目标时没有这一行"
# doctor 配置：有出口表又装了 Xray 协议时，Xray 没接进出口表要红（Xray 账号从本机直连，菜单里照样列着出口）
dc_reset
printf '%s\n' '{"inbounds":[{"port":443}]}' >"${DC_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json"
assert_equals "" "$(run_dc _doctorCheckConfig | grep 'exit table')" "doctor 配置：没有出口表时没有接线这一行"
printf '%s\n' '{"chains":[],"has_xray":false}' >"${DC_ROOT}/sing-box/conf/chain_multi_info.json"
assert_contains "$(run_dc _doctorCheckConfig)" "fail|Xray wired into exit table|the exit table exists but Xray is not wired in" "doctor 配置：出口表在、Xray 没接线红"
printf '%s\n' '{"chains":[],"has_xray":true}' >"${DC_ROOT}/sing-box/conf/chain_multi_info.json"
assert_contains "$(run_dc _doctorCheckConfig)" "pass|Xray wired into exit table|" "doctor 配置：接了线绿"
rm -f "${DC_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json"
assert_equals "" "$(DS_CORE=2 run_dc _doctorCheckConfig | grep 'exit table')" "doctor 配置：没装 Xray 协议的机器没有接线这一行"
rm -rf "${DC_ROOT}" "${DS_CA}"

OVERRIDE_LAYOUT=$(env PROXY_AGENT_DIR=/tmp/pa-override bash -c \
    'source lib/constants.sh; echo "${XRAY_BIN} ${SINGBOX_FRAGMENT_DIR} ${TLS_DIR} ${CHAIN_MULTI_INFO}"')
assert_equals "/tmp/pa-override/xray/xray /tmp/pa-override/sing-box/conf/config /tmp/pa-override/tls /tmp/pa-override/sing-box/conf/chain_multi_info.json" \
    "${OVERRIDE_LAYOUT}" "PROXY_AGENT_DIR 覆盖后整套布局跟着走"

# 安装根合法性：抽 install.sh 开头那行 [[ … =~ … ]] 原文，在干净的 bash 里执行（本 shell 的 PROXY_AGENT_DIR 已 readonly）
ROOT_CHECK_LINE=$(grep -F 'if [[ ! "${PROXY_AGENT_DIR}" =~' install.sh)
assert_not_empty "${ROOT_CHECK_LINE}" "抽到安装根合法性检查"
root_verdict() {
    env PROXY_AGENT_DIR="$1" bash -c "${ROOT_CHECK_LINE} echo reject; else echo accept; fi"
}
for _root in /etc/Proxy-agent /opt/pa /srv/.hidden/pa; do
    assert_equals "accept" "$(root_verdict "${_root}")" "安装根 ${_root} 合法"
done
for _root in / /opt /etc/.. "/a b/c" relative/x '/opt/pa*' /etc/Proxy-agent/..; do
    assert_equals "reject" "$(root_verdict "${_root}")" "安装根 ${_root} 被拒绝（unInstall 会 rm -rf 它）"
done

# 安装根名含点、也含协议 stem（根校验都收），扫描只能认文件名。
SCAN_FN=$(sed -n '/^readInstallProtocolType() {/,/^}/p' install.sh)
assert_not_empty "${SCAN_FN}" "readInstallProtocolType：抽到函数原文"
SCAN_DIR="${MOCK_ROOT}/pa.tuic_inbounds/xray/conf"
scan_protocols() (
    coreKind=1; configPath="${SCAN_DIR}/"; singBoxConfigPath=${1:-}
    eval "${SCAN_FN}"
    readInstallProtocolType 2>/dev/null
    printf '%s' "${currentInstallProtocolType}"
)
SCAN_MISMATCH=$(for _pid in $(seq 0 30); do
    _file=$(getProtocolConfigFileName "${_pid}") || continue
    _want=",${_pid},"
    [[ "${_pid}" == "20" ]] && _want=","   # 20（socks5）全仓没有生产者，扫描也不认
    rm -rf "${SCAN_DIR}" && mkdir -p "${SCAN_DIR}"
    printf '{"inbounds":[]}\n' >"${SCAN_DIR}/${_file}"
    _got=$(scan_protocols)
    [[ "${_got}" == "${_want}" ]] || echo "${_file}: 扫出 ${_got}，应为 ${_want}"
done)
assert_equals "" "${SCAN_MISMATCH}" "readInstallProtocolType：每个 registry 协议文件单独安装时，扫出且只扫出它自己的 ID"
assert_equals ",0,1,7,6,9," "$(SCAN_DIR="${_TEST_XRAY_CONFIG_DIR}" scan_protocols "${_TEST_SINGBOX_CONFIG_DIR}/")" \
    "readInstallProtocolType：Xray 文件按名排序，旁挂的 6、9 依次排在最后"
rm -rf "${MOCK_ROOT}/pa.tuic_inbounds"
EMPTY_SCAN_ERR=$( (coreKind=; configPath=; singBoxConfigPath=; eval "${SCAN_FN}"; readInstallProtocolType) 2>&1 >/dev/null )
assert_equals "" "${EMPTY_SCAN_ERR}" "readInstallProtocolType：未安装（configPath 为空）时不报错"

# 分享链接与订阅里的 sid 取自 currentRealityShortId；读漏了，服务端的 shortId 白名单不认空串、连不上
REALITY_SCAN_DIR="${MOCK_ROOT}/reality-scan/"
mkdir -p "${REALITY_SCAN_DIR}"
read_reality_sid() (
    coreKind="$1"; configPath="${REALITY_SCAN_DIR}"; singBoxConfigPath=
    eval "${SCAN_FN}"
    readInstallProtocolType 2>/dev/null
    printf '%s' "${currentRealityShortId}"
)
printf '%s\n' '{"inbounds":[{"port":443},{"streamSettings":{"realitySettings":{"shortIds":["aaaa000011112222","bbbb"]}}}]}' \
    >"${REALITY_SCAN_DIR}07_VLESS_vision_reality_inbounds.json"
assert_equals "aaaa000011112222" "$(read_reality_sid 1)" "readInstallProtocolType：Xray Reality 读出第一个 shortId"
printf '%s\n' '{"inbounds":[{"listen_port":443,"tls":{"server_name":"a.example","reality":{"handshake":{"server_port":443},"short_id":["cccc333344445555","dddd"]}}}]}' \
    >"${REALITY_SCAN_DIR}07_VLESS_vision_reality_inbounds.json"
assert_equals "cccc333344445555" "$(read_reality_sid 2)" "readInstallProtocolType：sing-box Reality 读出第一个 short_id"
# 7 与 12 共用一套 Reality 设置：没装 7 时从 12 读（0 + 12 的机器重装沿用配置靠它），装着 7 就只认 7
read_reality_shared() (
    coreKind=1; configPath="${REALITY_SCAN_DIR}"; singBoxConfigPath=
    eval "${SCAN_FN}"
    realityServerName= realityDomainPort=
    readInstallProtocolType 2>/dev/null
    printf '%s|%s|%s|%s|%s|%s|%s' "${realityServerName}" "${realityDomainPort}" "${realityDestHost}" "${currentRealityPublicKey}" \
        "${currentRealityPrivateKey}" "${currentRealityShortId}" "${currentRealityShortId2}"
)
rm -f "${REALITY_SCAN_DIR}"*
printf '%s\n' '{"inbounds":[{"port":8443,"streamSettings":{"realitySettings":{"dest":"legacy.example:80","target":"127.0.0.1:31305","serverNames":["a.example"],"privateKey":"priv12","publicKey":"pub12","shortIds":["1212000011112222","3434"]}}}]}' \
    >"${REALITY_SCAN_DIR}12_VLESS_XHTTP_inbounds.json"
assert_equals "a.example|31305|127.0.0.1|pub12|priv12|1212000011112222|3434" "$(read_reality_shared)" \
    "readInstallProtocolType：只装了 12 时目标（本机域名）、密钥、两个 shortId 从 12 读"
printf '%s\n' '{"inbounds":[{"port":8443,"streamSettings":{"realitySettings":{"target":"www.example.org:443","serverNames":["www.example.org"],"privateKey":"priv12","publicKey":"pub12","shortIds":["1212000011112222"]}}}]}' \
    >"${REALITY_SCAN_DIR}12_VLESS_XHTTP_inbounds.json"
assert_equals "www.example.org|443||pub12|priv12|1212000011112222|" "$(read_reality_shared)" \
    "readInstallProtocolType：只装了 12、外站当目标时不记回环地址，没有第二个 shortId 就留空"
printf '%s\n' '{"inbounds":[{"port":443},{"streamSettings":{"realitySettings":{"dest":"legacy.example:80","target":"dl.example.net:443","serverNames":["dl.example.net"],"privateKey":"priv7","publicKey":"pub7","shortIds":["0707000011112222","0808"]}}}]}' \
    >"${REALITY_SCAN_DIR}07_VLESS_vision_reality_inbounds.json"
assert_equals "dl.example.net|443||pub7|priv7|0707000011112222|0808" "$(read_reality_shared)" "readInstallProtocolType：装着 7 时这几项只认 7 的，12 的不盖"
for _realityFile in 07_VLESS_vision_reality 12_VLESS_XHTTP; do
    _frag="${REALITY_SCAN_DIR}${_realityFile}_inbounds.json"
    jq '(.inbounds[-1].streamSettings.realitySettings) |= (del(.target) | .dest = "127.0.0.1:31306")' "${_frag}" >"${_frag}.tmp" && mv "${_frag}.tmp" "${_frag}"
    assert_equals '31306|127.0.0.1' "$(read_reality_shared | cut -d'|' -f2,3)" "沿用 Reality：${_realityFile} 从旧 dest 读出本机目标与端口"
    rm -f "${_frag}"
done
rm -rf "${REALITY_SCAN_DIR}"

# 含点的安装根走完整链路：探测内核 → 扫协议 → 账户事务，新用户要真的写进去
DOTTED_ROOT="${MOCK_ROOT}/dotted.root"
mkdir -p "${DOTTED_ROOT}/xray/conf" && : >"${DOTTED_ROOT}/xray/xray"
printf '%s\n' '{"inbounds":[{"port":443,"settings":{"clients":[{"id":"a1","email":"alice"}]}}]}' \
    >"${DOTTED_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json"
DOTTED_FNS=$(sed -n '/^readInstallType() {/,/^}/p;/^readInstallProtocolType() {/,/^}/p;/^initXrayClients() {/,/^}/p;/^applyAccountChangeAllProtocols() {/,/^}/p;/^xrayConfigTest() {/,/^}/p;/^xrayDaemonPid() {/,/^}/p;/^xrayDaemonRunning() {/,/^}/p;/^sidecarBlocksReload() {/,/^}/p' install.sh)
env PROXY_AGENT_DIR="${DOTTED_ROOT}" DOTTED_FNS="${DOTTED_FNS}" bash -c '
    source lib/constants.sh; source lib/utils.sh; source lib/json-utils.sh; source lib/protocol-registry.sh
    eval "${DOTTED_FNS}"
    readInstallType; readInstallProtocolType
    currentClients="[{\"uuid\":\"a1\",\"name\":\"alice\"}]"
    applyAccountChangeAllProtocols add b2 bob' >/dev/null 2>&1
assert_equals '["a1","b2"]' "$(jq -c '[.inbounds[0].settings.clients[].id]' "${DOTTED_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json")" \
    "安装根含点：添加用户真的写进已装协议"

# 按名字删：两个协议文件里同一批用户顺序相反，按下标删会删错人，按名字删两边都删对
printf '%s\n' '{"inbounds":[{"port":443,"settings":{"clients":[{"id":"a1","email":"alice-VLESS_TCP/TLS_Vision"},{"id":"b2","email":"bob-VLESS_TCP/TLS_Vision"},{"id":"c3","email":"carol-VLESS_TCP/TLS_Vision"}]}}]}' \
    >"${DOTTED_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json"
printf '%s\n' '{"inbounds":[{"port":31297,"settings":{"clients":[{"id":"c3","email":"carol-VLESS_WS"},{"id":"b2","email":"bob-VLESS_WS"},{"id":"a1","email":"alice-VLESS_WS"}]}}]}' \
    >"${DOTTED_ROOT}/xray/conf/03_VLESS_WS_inbounds.json"
env PROXY_AGENT_DIR="${DOTTED_ROOT}" DOTTED_FNS="${DOTTED_FNS}" bash -c '
    source lib/constants.sh; source lib/utils.sh; source lib/json-utils.sh; source lib/protocol-registry.sh
    eval "${DOTTED_FNS}"
    readInstallType; readInstallProtocolType
    applyAccountChangeAllProtocols delName bob' >/dev/null 2>&1
assert_equals "0" "$?" "账户事务 delName：返回 0"
assert_equals '["a1","c3"]' "$(jq -c '[.inbounds[0].settings.clients[].id]' "${DOTTED_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json")" \
    "账户事务 delName：前置协议文件里 bob 没了、其余顺序不变"
assert_equals '["c3","a1"]' "$(jq -c '[.inbounds[0].settings.clients[].id]' "${DOTTED_ROOT}/xray/conf/03_VLESS_WS_inbounds.json")" \
    "账户事务 delName：顺序相反的第二个文件里删的也是 bob"
env PROXY_AGENT_DIR="${DOTTED_ROOT}" DOTTED_FNS="${DOTTED_FNS}" bash -c '
    source lib/constants.sh; source lib/utils.sh; source lib/json-utils.sh; source lib/protocol-registry.sh
    eval "${DOTTED_FNS}"
    readInstallType; readInstallProtocolType
    applyAccountChangeAllProtocols del 1' >/dev/null 2>&1
assert_equals "1" "$?" "账户事务：旧的按下标 del 动作被拒绝"
assert_equals '["a1","c3"]' "$(jq -c '[.inbounds[0].settings.clients[].id]' "${DOTTED_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json")" \
    "账户事务：被拒绝的动作不碰文件"
# 一个带账号的协议都没装（只剩 20）：加、删都什么都没写，不能报成功，否则菜单打「添加完成」
run_tx_none() {
    env PROXY_AGENT_DIR="${DOTTED_ROOT}" DOTTED_FNS="${DOTTED_FNS}" V2RAY_LANG=zh_CN bash -c '
        source lib/i18n.sh; source lib/constants.sh; source lib/utils.sh; source lib/json-utils.sh; source lib/protocol-registry.sh
        eval "${DOTTED_FNS}"
        readInstallType; readInstallProtocolType; currentInstallProtocolType=",20,"
        applyAccountChangeAllProtocols "$@"; echo "rc=$?"' _ "$@" 2>&1
}
_out=$(run_tx_none add d4 dave)
assert_equals "rc=1|1" "$(grep -o 'rc=[0-9]*' <<<"${_out}")|$(grep -c '已装的协议里没有带账号的' <<<"${_out}")" "账户事务 add：没有带账号的协议时返回 1 并说明"
assert_equals "rc=1" "$(run_tx_none delName alice | grep -o 'rc=[0-9]*')" "账户事务 delName：没有带账号的协议时返回 1"
assert_equals '["a1","c3"]' "$(jq -c '[.inbounds[0].settings.clients[].id]' "${DOTTED_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json")" \
    "账户事务：没有带账号的协议时一个文件都不碰"
# 加人写到一半进程没了（SSH 断开时的 HUP）：第一个协议文件已经换成新的，退出时整笔回滚。
# run_tx_hup [yes] → 非空时 jsonWriteFile 写成第一个文件后把自己所在的进程 HUP 掉
run_tx_hup() {
    env PROXY_AGENT_DIR="${DOTTED_ROOT}" DOTTED_FNS="${DOTTED_FNS}" TX_HUP="${1:-}" bash -c '
        source lib/constants.sh; source lib/utils.sh; source lib/json-utils.sh; source lib/protocol-registry.sh
        eval "${DOTTED_FNS}"
        eval "txRealWrite() $(declare -f jsonWriteFile | sed 1d)"
        jsonWriteFile() { txRealWrite "$@" || return 1; [[ -z "${TX_HUP}" ]] || { kill -HUP "${BASHPID}"; sleep 2; }; }
        readInstallType; readInstallProtocolType
        currentClients="[{\"id\":\"a1\",\"email\":\"alice-x\"},{\"id\":\"c3\",\"email\":\"carol-x\"}]"
        applyAccountChangeAllProtocols add d4 dave' >/dev/null 2>&1
}
tx_dave() { for _f in 02_VLESS_TCP 03_VLESS_WS; do jq '[.inbounds[0].settings.clients[] | select(.id == "d4")] | length' "${DOTTED_ROOT}/xray/conf/${_f}_inbounds.json"; done | paste -sd' ' -; }
run_tx_hup yes 2>/dev/null; assert_equals "129" "$?" "账户事务：写完第一个协议文件后进程被 HUP，死于该信号"
assert_equals "0 0" "$(tx_dave)" "账户事务被 HUP 打断：从另一个进程看，两个协议文件里都没有新加的人（没有只写进一个）"
assert_equals "0" "$(find "${DOTTED_ROOT}" -maxdepth 1 -name '.txn.*' | wc -l | tr -d ' ')" "账户事务被 HUP 打断：不留 .txn 快照目录"
run_tx_hup; assert_equals "0|1 1" "$?|$(tx_dave)" "账户事务被 HUP 打断之后从新进程再加一次：两个协议都加上、各一条"
rm -f "${DOTTED_ROOT}/xray/conf/03_VLESS_WS_inbounds.json"
printf '%s\n' '{"inbounds":[{"port":443,"settings":{"clients":[{"id":"a1","email":"alice"},{"id":"b2","email":"bob"}]}}]}' \
    >"${DOTTED_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json"

# 15 走同一个事务：加人写进它的入站，后缀对得上才删得掉；文件名不能被 12 的探测吞掉
printf '%s\n' '{"inbounds":[{"port":31307,"settings":{"clients":[{"id":"a1","email":"alice-VLESS_XHTTP_TLS"}]}}]}' \
    >"${DOTTED_ROOT}/xray/conf/15_VLESS_XHTTP_TLS_inbounds.json"
run_dotted_15() {
    env PROXY_AGENT_DIR="${DOTTED_ROOT}" DOTTED_FNS="${DOTTED_FNS}" bash -c '
        source lib/constants.sh; source lib/utils.sh; source lib/json-utils.sh; source lib/protocol-registry.sh
        eval "${DOTTED_FNS}"
        readInstallType; readInstallProtocolType
        echo "${currentInstallProtocolType}"
        currentClients="[{\"uuid\":\"a1\",\"name\":\"alice\"}]"
        [[ -z "$1" ]] || applyAccountChangeAllProtocols "$@" >/dev/null 2>&1' _ "$@" 2>/dev/null
}
assert_equals ",0,15," "$(run_dotted_15)" "readInstallProtocolType：认出 15，不当成 12"
run_dotted_15 add c3 carol >/dev/null
assert_equals '["alice-VLESS_XHTTP_TLS","carol-VLESS_XHTTP_TLS"]' "$(jq -c '[.inbounds[0].settings.clients[].email]' "${DOTTED_ROOT}/xray/conf/15_VLESS_XHTTP_TLS_inbounds.json")" \
    "账户事务：加人写进 15，后缀是 VLESS_XHTTP_TLS"
run_dotted_15 delName carol >/dev/null
assert_equals '["alice-VLESS_XHTTP_TLS"]' "$(jq -c '[.inbounds[0].settings.clients[].email]' "${DOTTED_ROOT}/xray/conf/15_VLESS_XHTTP_TLS_inbounds.json")" \
    "账户事务：按名删人，15 里也没了"
rm -f "${DOTTED_ROOT}/xray/conf/15_VLESS_XHTTP_TLS_inbounds.json"
printf '%s\n' '{"inbounds":[{"port":443,"settings":{"clients":[{"id":"a1","email":"alice"},{"id":"b2","email":"bob"}]}}]}' \
    >"${DOTTED_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json"

# 17 也走同一个事务：凭据字段是 auth；文件名不能被 6 的 hysteria2 探测吞掉，它的端口就是订阅与跳跃用的那个
printf '%s\n' '{"inbounds":[{"port":8443,"settings":{"version":2,"clients":[{"auth":"a1","email":"alice-xray_hysteria2"}]}}]}' \
    >"${DOTTED_ROOT}/xray/conf/17_hysteria_inbounds.json"
assert_equals ",0,17,|8443" "$(env PROXY_AGENT_DIR="${DOTTED_ROOT}" DOTTED_FNS="${DOTTED_FNS}" bash -c '
    source lib/constants.sh; source lib/utils.sh; source lib/json-utils.sh; source lib/protocol-registry.sh
    eval "${DOTTED_FNS}"
    readInstallType; readInstallProtocolType
    echo "${currentInstallProtocolType}|${hysteria2InboundPort}"' 2>/dev/null)" "readInstallProtocolType：认出 17、不当成 6，读出它的端口"
run_dotted_15 add c3 carol >/dev/null
assert_equals '[{"auth":"a1","email":"alice-xray_hysteria2"},{"auth":"c3","email":"carol-xray_hysteria2"}]' \
    "$(jq -c '.inbounds[0].settings.clients' "${DOTTED_ROOT}/xray/conf/17_hysteria_inbounds.json")" "账户事务：加人写进 17，凭据在 auth、后缀是 xray_hysteria2"
run_dotted_15 delName carol >/dev/null
assert_equals '["alice-xray_hysteria2"]' "$(jq -c '[.inbounds[0].settings.clients[].email]' "${DOTTED_ROOT}/xray/conf/17_hysteria_inbounds.json")" \
    "账户事务：按名删人，17 里也没了"
rm -f "${DOTTED_ROOT}/xray/conf/17_hysteria_inbounds.json"
printf '%s\n' '{"inbounds":[{"port":443,"settings":{"clients":[{"id":"a1","email":"alice"},{"id":"b2","email":"bob"}]}}]}' \
    >"${DOTTED_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json"

# 16 有两层用户：事务只写外层，内层跟着重写，uPSK 由外层密码派生；只删一层的话被删的人还能走另一层的密钥
ST_ROOT="${MOCK_ROOT}/shadowtls.root"
rm -rf "${ST_ROOT}" && mkdir -p "${ST_ROOT}/sing-box/conf/config" && : >"${ST_ROOT}/sing-box/sing-box" && : >"${ST_ROOT}/sing-box/conf/config.json"
printf '%s\n' '{"inbounds":[{"type":"shadowtls","listen_port":443,"users":[{"name":"alice-ShadowTLS","password":"a1"}]},{"type":"shadowsocks","password":"k","users":[]}]}' \
    >"${ST_ROOT}/sing-box/conf/config/16_shadowtls_inbounds.json"
ST_FNS="${DOTTED_FNS}"$'\n'"$(sed -n '/^initSingBoxClients() {/,/^}/p;/^ssUserKey() {/,/^}/p;/^shadowTlsWithInnerUsers() {/,/^}/p' install.sh)"
run_st() {
    env PROXY_AGENT_DIR="${ST_ROOT}" ST_FNS="${ST_FNS}" bash -c '
        source lib/constants.sh; source lib/utils.sh; source lib/json-utils.sh; source lib/protocol-registry.sh
        eval "${ST_FNS}"
        singBoxMergeConfig() { cp "${SINGBOX_FRAGMENT_DIR}/16_shadowtls_inbounds.json" "${SINGBOX_MERGED_CONFIG}"; }
        readInstallType; readInstallProtocolType
        echo "${currentInstallProtocolType} ${frontingType}"
        currentClients="$(jq -c .inbounds[0].users "${singBoxConfigPath}16_shadowtls_inbounds.json")"
        [[ -z "$1" ]] || applyAccountChangeAllProtocols "$@" >/dev/null 2>&1' _ "$@" 2>/dev/null
}
ST_FILE="${ST_ROOT}/sing-box/conf/config/16_shadowtls_inbounds.json"
assert_equals ",16, 16_shadowtls_inbounds" "$(run_st)" "readInstallProtocolType：认出 16，身份源是外层（密码就是 UUID）"
run_st add c3 carol >/dev/null
assert_equals '["alice-ShadowTLS","carol-ShadowTLS"]' "$(jq -c '[.inbounds[0].users[].name]' "${ST_FILE}")" "账户事务：加人写进 16 的外层"
assert_equals '["alice-ShadowTLS","carol-ShadowTLS"]' "$(jq -c '[.inbounds[1].users[].name]' "${ST_FILE}")" "账户事务：内层名字跟外层一样（auth_user 只认内层）"
assert_equals "$(printf '%s' c3 | openssl dgst -sha256 -binary | head -c 16 | base64)" "$(jq -r '.inbounds[1].users[1].password' "${ST_FILE}")" "账户事务：内层 uPSK 是 16 字节，由外层密码哈希派生"
run_st delName carol >/dev/null
assert_equals '["alice-ShadowTLS"]|["alice-ShadowTLS"]' "$(jq -c '[.inbounds[0].users[].name]' "${ST_FILE}")|$(jq -c '[.inbounds[1].users[].name]' "${ST_FILE}")" "账户事务：删人两层都没了"
ST_FNS="${ST_FNS}"$'\n''jsonTxCommit() { kill -HUP "${BASHPID}"; }' run_st delName alice >/dev/null 2>&1
assert_equals '129|[["alice-ShadowTLS"],["alice-ShadowTLS"]]' \
    "$?|$(jq -sc 'map([.inbounds[0].users[].name])' "${ST_FILE}" "${ST_ROOT}/sing-box/conf/config.json")" \
    "账户事务（合并后 HUP）：撤回删人，入站片段和服务读取的 config.json 都恢复原账号"
# 14 + 16 都在时身份源要是 16：14 的 password 是派生 uPSK，拿它当 UUID 会把所有人的密码换掉
printf '%s\n' '{"inbounds":[{"listen_port":1,"users":[{"name":"alice-SS2022","password":"derived"}]}]}' >"${ST_ROOT}/sing-box/conf/config/14_ss2022_inbounds.json"
assert_equals ",14,16, 16_shadowtls_inbounds" "$(run_st)" "readInstallProtocolType：14 与 16 同在时身份源是 16"

# 14 的 uPSK：文件里还是旧派生（UUID 截断，约 52 比特）的存量用户沿用，新账号用 UUID 的哈希，长度跟方法走
SS_ROOT="${MOCK_ROOT}/ss2022.root"
SS_FNS=$(sed -n '/^initSingBoxClients() {/,/^}/p;/^ssUserKey() {/,/^}/p' install.sh)
SS_FILE="${SS_ROOT}/sing-box/conf/config/14_ss2022_inbounds.json"
SS_U1=11111111-1111-4111-8111-111111111111
SS_U2=22222222-2222-4222-8222-222222222222
# run_ss METHOD CLIENTS [NEW_UUID NEW_NAME] → initSingBoxClients 14 给出的 14 用户密码，用 | 连起来
run_ss() {
    env PROXY_AGENT_DIR="${SS_ROOT}" SS_FNS="${SS_FNS}" bash -c '
        source lib/constants.sh
        eval "${SS_FNS}"
        ss2022Method=$1 currentClients=$2
        initSingBoxClients 14 "${3:-}" "${4:-}"' _ "$@" 2>/dev/null | jq -r '[.[] | select(.name | endswith("-SS2022")) | .password] | join("|")'
}
ss_old() { printf '%s' "$1" | head -c "$2" | base64; }
ss_new() { printf '%s' "$1" | openssl dgst -sha256 -binary | head -c "$2" | base64; }
rm -rf "${SS_ROOT}" && mkdir -p "${SS_ROOT}/sing-box/conf/config"
jq -n --arg p "$(ss_old "${SS_U1}" 16)" '{inbounds: [{users: [{name: "alice-SS2022", password: $p}]}]}' >"${SS_FILE}"
assert_equals "$(ss_old "${SS_U1}" 16)|$(ss_new "${SS_U2}" 16)" "$(run_ss 2022-blake3-aes-128-gcm "[{\"uuid\":\"${SS_U1}\",\"name\":\"alice-VLESS\"}]" "${SS_U2}" bob)" \
    "14 的 uPSK：存量用户沿用旧密钥（不用重新导入），新账号用 UUID 的哈希"
assert_equals "$(ss_old "${SS_U1}" 16)" "$(run_ss 2022-blake3-aes-128-gcm "[{\"password\":\"$(ss_old "${SS_U1}" 16)\",\"name\":\"alice-SS2022\"}]")" \
    "14 的 uPSK：身份源是 14 自己时，读到的已是密钥，原样沿用"
assert_equals "$(ss_new "${SS_U1}" 32)" "$(run_ss 2022-blake3-aes-256-gcm "[{\"password\":\"$(ss_new "${SS_U1}" 32)\",\"name\":\"alice-SS2022\"}]")" \
    "14 的 uPSK：32 字节的密钥同样原样沿用"
assert_equals "$(ss_new "${SS_U2}" 32)" "$(run_ss 2022-blake3-aes-256-gcm '[]' "${SS_U2}" bob)" "14 的 uPSK：256 位方法的新账号是 32 字节的哈希"
rm -f "${SS_FILE}"
assert_equals "$(ss_new "${SS_U1}" 16)" "$(run_ss 2022-blake3-aes-128-gcm "[{\"uuid\":\"${SS_U1}\",\"name\":\"alice-VLESS\"}]")" \
    "14 的 uPSK：新装（没有旧文件）一律用哈希"
# 无域名机器的身份源没有 tls 块：currentHost 读成字面 null 时，http 订阅的端口读不回来，每次查看订阅都重配、换端口
ST_HOST_FN=$(sed -n '/^readConfigHostPathUUID() {/,/^}/p;/^readNginxSubscribe() {/,/^}/p' install.sh)
mkdir -p "${ST_ROOT}/nginx"
printf '%s\n' 'server {' '    listen 27900 so_keepalive=on;' '    location ~ "^/s/(default|clashMeta|sing-box)/" {' >"${ST_ROOT}/nginx/subscribe.conf"
run_st_host() {
    env PROXY_AGENT_DIR="${ST_ROOT}" ST_FNS="${ST_FNS}"$'\n'"${ST_HOST_FN}" bash -c '
        source lib/constants.sh; source lib/utils.sh; source lib/json-utils.sh; source lib/protocol-registry.sh
        eval "${ST_FNS}"
        nginxConfigPath="${PROXY_AGENT_DIR}/nginx/"
        readInstallType; readInstallProtocolType; readConfigHostPathUUID; readNginxSubscribe
        printf "%s|%s|%s\n" "${currentHost}" "${subscribePort}" "${subscribeType}"' 2>/dev/null
}
assert_equals "|27900|http" "$(run_st_host)" "无域名（身份源是 16）：currentHost 为空，http 订阅端口照常读回"
# 身份源的凭据在 password 里（4 / 6 / 10 / 13 / 16）：只读 uuid 得到字面 null，非空，会被当成有现成账号沿用下去
assert_equals "$(jq -r '.inbounds[0].users[0].password' "${ST_FILE}")" \
    "$(env PROXY_AGENT_DIR="${ST_ROOT}" ST_FNS="${ST_FNS}"$'\n'"${ST_HOST_FN}" bash -c '
        source lib/constants.sh; source lib/utils.sh; source lib/json-utils.sh; source lib/protocol-registry.sh
        eval "${ST_FNS}"
        nginxConfigPath="${PROXY_AGENT_DIR}/nginx/"
        readInstallType; readInstallProtocolType; readConfigHostPathUUID; printf "%s" "${currentUUID}"' 2>/dev/null)" \
    "身份源是 16（凭据在 password）：currentUUID 读到的是密码，不是字面 null"
printf '%s\n' '{"inbounds":[{"listen_port":31300,"users":[{"name":"alice-VMess_HTTPUpgrade","uuid":"a1"}],"transport":{"type":"httpupgrade","path":"/p"}}]}' \
    >"${ST_ROOT}/sing-box/conf/config/11_VMess_HTTPUpgrade_inbounds.json"
printf '%s\n' 'server {' '    listen 31301;' '    server_name example.com;' >"${ST_ROOT}/nginx/sing_box_VMess_HTTPUpgrade.conf"
assert_equals "example.com" "$(run_st_host | cut -d'|' -f1)" "身份源是 11（inbound 没有 tls）：域名照旧从 nginx 配置取"

XR_PATH_FN=$(sed -n '/^readConfigHostPathUUID() {/,/^}/p;/^corePortDefault() {/,/^}/p' install.sh)
while read -r _id _host _base _suffix _dest; do
    _pathRoot="${MOCK_ROOT}/xray-path-${_base}"
    _conf="${_pathRoot}/xray/conf"
    mkdir -p "${_conf}"
    jq --arg cert "${_pathRoot}/tls/${_host}.crt" --arg path "/${_base}${_suffix}" --argjson dest "${_dest}" '
        .inbounds[0].streamSettings.tlsSettings.certificates[0].certificateFile = $cert
        | .inbounds[0].settings.fallbacks = [{path:$path, dest:$dest} | select(.dest)]' \
        "${_TEST_XRAY_CONFIG_DIR}/02_VLESS_TCP_inbounds.json" >"${_conf}/02_VLESS_TCP_inbounds.json"
    if [[ "${_dest}" == null ]]; then
        jq -n --arg path "/${_base}${_suffix}" '{inbounds:[{streamSettings:{xhttpSettings:{path:$path}}}]}' \
            >"${_conf}/$(getProtocolConfigFileName "${_id}")"
    fi
    _got=$(VPS_ROOT="${_pathRoot}" VPS_FNS="${XR_PATH_FN}" run_vps '
        coreKind=1 frontingType=02_VLESS_TCP_inbounds configPath="${XRAY_CONF_DIR}/"
        readConfigHostPathUUID
        printf "%s|%s" "${currentHost}" "${currentPath}"')
    assert_equals "${_host}|${_base}" "${_got}" "Xray 读回域名和路径（${_id}）：${_host} /${_base}"
done <<'XR_PATH_CASES'
1 node.crt.example.org newsroom ws 31297
1 node.example.org awsome1 ws 31297
3 node.example.org vwsstart vws 31299
3 node.example.org ordinary vws 31299
12 node.example.org xHTTPstart xHTTP null
15 node.example.org xhttpstart xhttp null
XR_PATH_CASES

# 只装 7、12 的 Xray 机器：没有带证书的入站，12 的 path 也要读得回来，账号里要有它的链接（原来两样都没有）
X12_ROOT="${MOCK_ROOT}/only712"
mkdir -p "${X12_ROOT}/xray/conf" "${X12_ROOT}/nginx" && : >"${X12_ROOT}/xray/xray"
printf '%s\n' '{"inbounds":[{"port":8443,"protocol":"dokodemo-door"},{"listen":"127.0.0.1","settings":{"clients":[{"id":"u1","email":"alice-vless_reality_vision"}]},"streamSettings":{"realitySettings":{"target":"dl.google.com:443","serverNames":["dl.google.com"]}}}]}' \
    >"${X12_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json"
printf '%s\n' '{"inbounds":[{"port":2053,"settings":{"clients":[{"id":"u1","email":"alice-VLESS_Reality_XHTTP"}]},"streamSettings":{"xhttpSettings":{"path":"/abcdxHTTP"},"realitySettings":{"target":"dl.google.com:443","serverNames":["dl.google.com"]}}}]}' \
    >"${X12_ROOT}/xray/conf/12_VLESS_XHTTP_inbounds.json"
X12_FN=$(sed -n '/^readInstallType() {/,/^}/p;/^readInstallProtocolType() {/,/^}/p;/^readConfigHostPathUUID() {/,/^}/p;/^showProtocolAccounts() {/,/^}/p;/^showAccounts() {/,/^}/p' install.sh)
assert_equals "abcd||alice-VLESS_Reality_XHTTP abcdxHTTP" "$(env PROXY_AGENT_DIR="${X12_ROOT}" X12_FN="${X12_FN}" bash -c '
    source lib/constants.sh; source lib/utils.sh; source lib/json-utils.sh; source lib/protocol-registry.sh
    eval "${X12_FN}"
    echoContent() { :; }; t() { :; }; getRealitySubscriptionPort() { echo 8443; }
    defaultBase64Code() { [[ "$1" == vlessXHTTP ]] && echo "$3 $6"; return 0; }
    nginxConfigPath="${PROXY_AGENT_DIR}/nginx/"
    readInstallType; readInstallProtocolType; readConfigHostPathUUID
    printf "%s|%s|" "${currentPath}" "${currentCDNAddress}"
    showAccounts 2>/dev/null | grep . | paste -sd"|" -' 2>/dev/null)" "只装 7、12：12 的 path 读得回来，账号里有它的链接"
rm -rf "${X12_ROOT:?}"
# 菜单 12 的默认附加端口：附加端口转给 0，没装 0 时转给 7。只装 7 时三种格式里 7 的节点都发默认附加端口；装了 0 时 7 照旧发自己的端口
DP_ROOT="${MOCK_ROOT}/realityextraport"
DP_FN=$(sed -n '/^corePortDefault() {/,/^}/p;/^readInstallType() {/,/^}/p;/^readInstallProtocolType() {/,/^}/p;/^readConfigHostPathUUID() {/,/^}/p;/^initSubscribeLocalConfig() {/,/^}/p;/^accountViewSelect() {/,/^}/p;/^showProtocolAccounts() {/,/^}/p;/^showAccounts() {/,/^}/p;/^getRealitySubscriptionPort() {/,/^}/p;/^defaultBase64Code() {/,/^}/p' install.sh)
# run_dport WITH0 DEFAULTPORT → 装着 7（端口 8443），WITH0 非空时还装着 0（端口 443），DEFAULTPORT 非空时设了这个默认附加端口；
# 跑一遍查看账号，打印 alice 的 Reality 节点在通用链接、Clash、sing-box 里的端口
run_dport() {
    rm -rf "${DP_ROOT}" && mkdir -p "${DP_ROOT}/xray/conf" "${DP_ROOT}/nginx" "${DP_ROOT}/subscribe_local/default" "${DP_ROOT}/subscribe_local/clashMeta" "${DP_ROOT}/subscribe_local/sing-box"
    : >"${DP_ROOT}/xray/xray"
    printf '%s\n' '{"inbounds":[{"port":8443,"protocol":"dokodemo-door"},{"listen":"127.0.0.1","settings":{"clients":[{"id":"u1","email":"alice-vless_reality_vision"}]},"streamSettings":{"realitySettings":{"target":"dl.google.com:443","serverNames":["dl.google.com"]}}}]}' \
        >"${DP_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json"
    [[ -z "$1" ]] || printf '%s\n' '{"inbounds":[{"port":443,"settings":{"clients":[{"id":"u1","email":"alice-VLESS_TCP/TLS_Vision"}],"fallbacks":[]},"streamSettings":{"tlsSettings":{"certificates":[{"certificateFile":"/x/tls/ex.org.crt"}]}}}]}' \
        >"${DP_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json"
    [[ -z "$2" ]] || jq -n --argjson p "$2" '{inbounds: [{listen: "0.0.0.0", port: $p, protocol: "dokodemo-door", settings: {address: "127.0.0.1", port: 8443, network: "tcp"}}]}' \
        >"${DP_ROOT}/xray/conf/02_dokodemodoor_inbounds_$2_default.json"
    env PROXY_AGENT_DIR="${DP_ROOT}" DP_FN="${DP_FN}" bash -c '
        source lib/constants.sh; source lib/utils.sh; source lib/json-utils.sh; source lib/protocol-registry.sh
        eval "${DP_FN}"
        echoContent() { :; }; t() { :; }; shareQrCode() { :; }; readSingBoxConfig() { :; }; getPublicIP() { echo 203.0.113.9; }
        nginxConfigPath="${PROXY_AGENT_DIR}/nginx/"
        showAccounts 1' >/dev/null 2>&1
    printf '%s|%s|%s\n' "$(grep 'security=reality' "${DP_ROOT}/subscribe_local/default/alice" | grep -oE '@203\.0\.113\.9:[0-9]+' | cut -d: -f2)" \
        "$(awk '/^  - name: / {p = ""} /^    port: / {p = $2} /reality-opts:/ {print p; exit}' "${DP_ROOT}/subscribe_local/clashMeta/alice")" \
        "$(jq -r '.[] | select(.tls.reality.enabled) | .server_port' "${DP_ROOT}/subscribe_local/sing-box/alice")"
}
assert_equals "2053|2053|2053" "$(run_dport "" 2053)" "只装 7、设了默认附加端口：通用链接、Clash、sing-box 里 Reality 节点的端口都是默认附加端口"
assert_equals "8443|8443|8443" "$(run_dport "" "")" "只装 7、没设默认附加端口：三种格式照旧发 7 自己的端口"
assert_equals "8443|8443|8443" "$(run_dport 1 2053)" "装了 0、设了默认附加端口：附加端口转给 0，Reality 节点照旧发 7 自己的端口"
rm -rf "${DP_ROOT:?}"
# 查看账号只看一个人：别人的那份照样写进 subscribe_local（订阅与删用户都读它）；藏到最后一个人之后，下一个协议的标题照常打印
AV_ROOT="${MOCK_ROOT}/accountview"
mkdir -p "${AV_ROOT}/xray/conf" "${AV_ROOT}/nginx" "${AV_ROOT}/subscribe_local/default" && : >"${AV_ROOT}/xray/xray"
printf '%s\n' '{"inbounds":[{"port":8443,"protocol":"dokodemo-door"},{"listen":"127.0.0.1","settings":{"clients":[{"id":"u1","email":"alice-vless_reality_vision"},{"id":"u2","email":"bob-vless_reality_vision"},{"id":"u3","email":"carol-vless_reality_vision"}]},"streamSettings":{"realitySettings":{"target":"dl.google.com:443","serverNames":["dl.google.com"]}}}]}' \
    >"${AV_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json"
printf '%s\n' '{"inbounds":[{"port":2053,"settings":{"clients":[{"id":"u2","email":"bob-VLESS_Reality_XHTTP"},{"id":"u1","email":"alice-VLESS_Reality_XHTTP"}]},"streamSettings":{"xhttpSettings":{"path":"/abcdxHTTP"},"realitySettings":{"target":"dl.google.com:443","serverNames":["dl.google.com"]}}}]}' \
    >"${AV_ROOT}/xray/conf/12_VLESS_XHTTP_inbounds.json"
echo stale >"${AV_ROOT}/subscribe_local/default/zed"
AV_FN=$(sed -n '/^readInstallType() {/,/^}/p;/^readInstallProtocolType() {/,/^}/p;/^readConfigHostPathUUID() {/,/^}/p;/^initSubscribeLocalConfig() {/,/^}/p;/^accountViewSelect() {/,/^}/p;/^showProtocolAccounts() {/,/^}/p;/^showAccounts() {/,/^}/p' install.sh)
run_av() {
    env PROXY_AGENT_DIR="${AV_ROOT}" AV_FN="${AV_FN}" bash -c '
        source lib/constants.sh; source lib/utils.sh; source lib/json-utils.sh; source lib/protocol-registry.sh
        eval "${AV_FN}"
        handleSingBox() {
            [[ "$1" != start ]] || jq -s "{inbounds: [.[].inbounds[]?]}" "${SINGBOX_FRAGMENT_DIR}"/*.json >"${SINGBOX_MERGED_CONFIG}"
        }
        echoContent() { printf "%s\n" "$2"; }; t() { :; }; getRealitySubscriptionPort() { echo 8443; }
        readSingBoxConfig() { :; }; getPublicIP() { :; }
        defaultBase64Code() { echo "LINK $1 $3 $4"; echo "$3" >>"${SUBSCRIBE_LOCAL_DIR}/default/${3%%-*}"; }
        nginxConfigPath="${PROXY_AGENT_DIR}/nginx/"
        showAccounts 1 "$1"' _ "$1" 2>/dev/null
}
av_links() { grep -oE '^LINK [A-Za-z]+ [a-z]+' <<<"$1" | paste -sd'|' -; }
_out=$(run_av bob)
assert_equals "LINK vlessReality bob|LINK vlessXHTTP bob" "$(av_links "${_out}")" "查看账号只看 bob：两个协议里都只打印他的链接"
assert_equals "账号:bob-vless_reality_vision|账号:bob-VLESS_Reality_XHTTP" "$(grep -oE '账号:[A-Za-z_-]+' <<<"${_out}" | paste -sd'|' -)" "查看账号只看 bob：账号标题也只有他的"
assert_contains "${_out}" "VLESS Reality XHTTP" "查看账号只看 bob：07 里最后一个人被藏，12 的标题照常打印"
assert_equals "alice bob carol" "$(ls "${AV_ROOT}/subscribe_local/default" | paste -sd' ' -)" "查看账号只看 bob：所有人的链接照样写进 subscribe_local，旧的整份清掉"
_out=$(run_av "")
assert_equals "LINK vlessReality alice|LINK vlessReality bob|LINK vlessReality carol|LINK vlessXHTTP bob|LINK vlessXHTTP alice" "$(av_links "${_out}")" "查看账号不挑人：照旧全打印"
assert_equals "" "$(av_links "$(run_av nobody)")" "查看账号挑了不存在的名字：一个链接都不打印"
rm -f "${AV_ROOT}/xray/xray"
_avDir="${AV_ROOT}/sing-box/conf/config"
mkdir -p "${_avDir}" && touch "${AV_ROOT}/sing-box/sing-box" "${AV_ROOT}/sing-box/conf/config.json"
printf '%s\n' '{"inbounds":[{"listen_port":8443,"users":[{"username":"bob-home-singbox_naive","password":"naive-pw"}]}]}' >"${_avDir}/10_naive_inbounds.json"
printf '%s\n' '{"inbounds":[{"listen_port":9443,"users":[{"name":"bob-home-singbox_anytls","password":"any-pw"}]}]}' >"${_avDir}/13_anytls_inbounds.json"
assert_equals "LINK naive bob-home-singbox_naive naive-pw|LINK anytls bob-home-singbox_anytls any-pw" \
    "$(run_av bob-home | grep '^LINK ' | paste -sd'|' -)" "账号页：sing-box 的 Naive 与 AnyTLS 按原序显示带连字符的账号和各自凭据"
rm -rf "${AV_ROOT:?}"
# Xray 机上的 17：账号页照 6 那一块打印，用户名取 email、凭据取 auth，端口有跳跃时是区间
HV_ROOT="${MOCK_ROOT}/hy17view"
mkdir -p "${HV_ROOT}/xray/conf" "${HV_ROOT}/nginx" "${HV_ROOT}/subscribe_local/default" && : >"${HV_ROOT}/xray/xray"
printf '%s\n' '{"inbounds":[{"port":443,"settings":{"clients":[{"id":"u1","email":"alice-VLESS_TCP/TLS_Vision"}]},"streamSettings":{"tlsSettings":{"certificates":[{"certificateFile":"/x/tls/ex.org.crt"}]}}}]}' \
    >"${HV_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json"
printf '%s\n' '{"inbounds":[{"port":8443,"settings":{"version":2,"clients":[{"auth":"u1","email":"alice-xray_hysteria2"},{"auth":"u2","email":"bob-xray_hysteria2"}]}}]}' \
    >"${HV_ROOT}/xray/conf/17_hysteria_inbounds.json"
run_hv() {
    env PROXY_AGENT_DIR="${HV_ROOT}" AV_FN="${AV_FN}" HV_HOP="${1:-}" bash -c '
        source lib/constants.sh; source lib/utils.sh; source lib/json-utils.sh; source lib/protocol-registry.sh
        eval "${AV_FN}"
        echoContent() { :; }; t() { :; }; getPublicIP() { :; }
        readSingBoxConfig() { hysteriaPort=8443; }
        readPortHopping() { [[ -z "${HV_HOP}" ]] || { hysteria2PortHoppingStart=${HV_HOP%-*} hysteria2PortHoppingEnd=${HV_HOP#*-} hysteria2PortHopping=${HV_HOP}; }; }
        defaultBase64Code() { [[ "$1" == hysteria ]] && echo "$1 $2 $3 $4"; return 0; }
        nginxConfigPath="${PROXY_AGENT_DIR}/nginx/"
        showAccounts 1' 2>/dev/null | grep '^hysteria ' | paste -sd'|' -
}
assert_equals "hysteria 8443 alice-xray_hysteria2 u1|hysteria 8443 bob-xray_hysteria2 u2" "$(run_hv)" "17 的账号页：每人一条 Hysteria2 节点，凭据是 auth"
assert_equals "hysteria 30000-30010 alice-xray_hysteria2 u1|hysteria 30000-30010 bob-xray_hysteria2 u2" "$(run_hv 30000-30010)" "17 的账号页：有端口跳跃时发区间，和 6 一样"
rm -f "${HV_ROOT}/xray/conf/17_hysteria_inbounds.json"
mkdir -p "${HV_ROOT}/sing-box/conf/config" && touch "${HV_ROOT}/sing-box/sing-box"
printf '%s\n' '{"inbounds":[{"listen_port":2053,"users":[{"name":"bob-home-singbox_hysteria2","password":"sidecar-pw"}]}]}' \
    >"${HV_ROOT}/sing-box/conf/config/06_hysteria2_inbounds.json"
assert_equals "hysteria 2053 bob-home-singbox_hysteria2 sidecar-pw" "$(run_hv)" "6 的账号页：Xray 旁挂从 sing-box 目录读端口与密码"
rm -rf "${HV_ROOT:?}"

rm -rf "${ST_ROOT}"

# 生成器回归成空数组时，事务必须拒绝提交，而不是把该协议的用户清空再报成功
env PROXY_AGENT_DIR="${DOTTED_ROOT}" DOTTED_FNS="${DOTTED_FNS}" bash -c '
    source lib/constants.sh; source lib/utils.sh; source lib/json-utils.sh; source lib/protocol-registry.sh
    eval "${DOTTED_FNS}"
    initXrayClients() { echo "[]"; }
    readInstallType; readInstallProtocolType
    applyAccountChangeAllProtocols add c3 carol' >/dev/null 2>&1
assert_equals "1" "$?" "账户事务：生成器给出空用户列表时返回 1"
assert_equals '["a1","b2"]' "$(jq -c '[.inbounds[0].settings.clients[].id]' "${DOTTED_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json")" \
    "账户事务：生成器给出空用户列表时原有用户原样保留"
rm -rf "${DOTTED_ROOT}"

# registry 自己的两张表（ID → 文件名、文件名 → ID）必须互为逆映射：错一格，账户操作就静默写错文件
REGISTRY_ROUNDTRIP=$(for _pid in $(sed -n '/^getProtocolConfigFileName() {/,/^}/p' lib/protocol-registry.sh |
    sed -n -E 's/^ *([0-9]+)\) *echo "[^"]+".*/\1/p'); do
    _back=$(parseProtocolIdFromFileName "$(getProtocolConfigFileName "${_pid}")") || _back="unknown"
    [[ "${_back}" == "${_pid}" ]] || echo "${_pid} -> $(getProtocolConfigFileName "${_pid}") -> ${_back}"
done)
assert_equals "" "${REGISTRY_ROUNDTRIP}" "registry：getProtocolConfigFileName 与 parseProtocolIdFromFileName 互为逆映射"

echo ""

# ============================================================================
# 写侧：initXrayClients / initSingBoxClients 产出的用户对象带 registry 声明的身份与显示名字段
# ============================================================================

echo -e "${BLUE}[clients] 写侧用户字段 ↔ registry 账户列${NC}"

CLIENTS_FNS=$(sed -n '/^initXrayClients() {/,/^}/p;/^initSingBoxClients() {/,/^}/p' install.sh)
assert_not_empty "${CLIENTS_FNS}" "抽到 initXrayClients / initSingBoxClients 原文"

render_clients() (
    currentClients='[{"uuid":"11111111-2222-3333-4444-555555555555","name":"alice-VLESS_TCP/TLS_Vision"}]'
    eval "${CLIENTS_FNS}"
    if [[ "$1" == "1" ]]; then initXrayClients "$2"; else initSingBoxClients "$2"; fi
)

# 每个内核上该产出用户的协议独立写死（加协议时同步）：删掉一个活分支，产出集合就对不上
CLIENTS_LIVE_1="0 1 3 4 6 7 9 12 15 17"
CLIENTS_LIVE_2="0 1 3 4 6 7 9 10 11 13 14 16 20"
REGISTRY_IDS=$(for _pid in $(seq 0 30); do getProtocolConfigFileName "${_pid}" >/dev/null && echo "${_pid}"; done)
for _core in 1 2; do
    _produced=""
    for _pid in ${REGISTRY_IDS}; do
        _keys=$(render_clients "${_core}" "${_pid}" 2>/dev/null | jq -r '.[0] // empty | keys[]' 2>/dev/null | tr '\n' ' ')
        [[ -z "${_keys}" ]] && continue
        _produced="${_produced} ${_pid}"
        _idField=$(getProtocolIdField "${_core}" "${_pid}") || _idField="(registry 无身份列)"
        _nameField=$(getProtocolNameField "${_core}" "${_pid}")
        assert_contains " ${_keys}" " ${_idField} " "core ${_core} id ${_pid}: 写侧带 registry 身份字段 ${_idField}"
        if [[ -n "${_nameField}" ]]; then
            assert_contains " ${_keys}" " ${_nameField} " "core ${_core} id ${_pid}: 写侧带 registry 显示名字段 ${_nameField}"
        fi
    done
    _live="CLIENTS_LIVE_${_core}"
    assert_equals "${!_live}" "${_produced# }" "core ${_core}：生成器产出用户的协议恰好是活组合"
done

# 写侧 email/name 的协议后缀 ↔ registry getProtocolEmailSuffix：拼车按 registry 拼账户名，两边漂移就永远对不上账
for _core in 1 2; do
    for _pid in ${REGISTRY_IDS}; do
        getProtocolNameField "${_core}" "${_pid}" >/dev/null 2>&1 || continue
        _name=$(render_clients "${_core}" "${_pid}" 2>/dev/null | jq -r '.[0] // empty | .email // .name // .username // empty' 2>/dev/null)
        [[ -z "${_name}" ]] && continue
        assert_equals "alice-$(getProtocolEmailSuffix "${_core}" "${_pid}")" "${_name}" "core ${_core} id ${_pid}: 写侧后缀 == registry getProtocolEmailSuffix"
    done
done

# 从 sing-box 内核换到 Xray 并沿用账号：名单是 sing-box 那边的形状，凭据在 password（4 / 6 / 13 / 16）、naive 的名字在 username，
# 只认 id / uuid 与 email / name 的话每个人的 UUID 都写成字面 null，Xray 照收，成了一份谁都猜得到的共用凭据
render_xray_from() (
    currentClients=$1
    eval "${CLIENTS_FNS}"
    initXrayClients "$2" | jq -c "$3"
)
assert_equals '[["u-1","alice-VLESS_TCP/TLS_Vision"],["u-2","bob-VLESS_TCP/TLS_Vision"]]' \
    "$(render_xray_from '[{"name":"alice-anytls","password":"u-1"},{"name":"bob-anytls","password":"u-2"}]' 0 'map([.id, .email])')" \
    "换内核沿用账号（身份源的凭据在 password）：Xray 的 id 是各人原来的密码"
assert_equals '["u-3","carol-xray_hysteria2"]' "$(render_xray_from '[{"username":"carol-singbox_naive","password":"u-3"}]' 17 '.[0] | [.auth, .email]')" \
    "换内核沿用账号（身份源是 naive）：名字从 username 取"

echo ""

# 可装清单是 registry 的一张表，两个安装菜单的校验、拼车计量、账户事务白名单都从它派生：
# Xray 能装却不计量，那个入站里停用与删人都无效；计量的协议不进事务，对账的 set 会静默跳过它
echo -e "${BLUE}[registry] 可装清单 ↔ 安装菜单校验 ↔ 拼车计量 ↔ 账户事务${NC}"
VCT_FN=$(sed -n '/^validateCustomInstallTokens() {/,/^}/p' install.sh)
assert_not_empty "${VCT_FN}" "抽到 validateCustomInstallTokens 原文"
for _core in 1 2; do
    _accepted=$(for _pid in $(seq 0 30); do
        (eval "${VCT_FN}"; echoContent() { :; }; t() { :; }; validateCustomInstallTokens ",${_pid}," "${_core}") && echo "${_pid}"
    done | tr '\n' ' ')
    assert_equals "$(installableProtocols "${_core}") " "${_accepted}" "core ${_core}：个性化安装逐个只放行可装清单里的协议"
done
assert_equals "1" "$( (eval "${VCT_FN}"; echoContent() { :; }; t() { :; }; validateCustomInstallTokens ",0,7,2," 1); echo $?)" "个性化安装：清单里混一个已废弃的 2 整体拒绝"

CP_IDS=$(installableProtocols 1)
TXS_ROOT="${MOCK_ROOT}/txset.root"
rm -rf "${TXS_ROOT}" && mkdir -p "${TXS_ROOT}/xray/conf" && : >"${TXS_ROOT}/xray/xray"
for _pid in ${CP_IDS}; do
    jq -n "$(getProtocolUsersPath 1 "${_pid}") = [{id: \"a1\", email: \"alice-x\"}]" >"$(getProtocolConfigPath "${_pid}" "${TXS_ROOT}/xray/conf/")"
done
jq -n --arg ids "${CP_IDS}" '[$ids | split(" ")[] | {key: ., value: [{id: "z9", email: "zed-x"}]}] | from_entries' >"${TXS_ROOT}/set.json"
env PROXY_AGENT_DIR="${TXS_ROOT}" DOTTED_FNS="${DOTTED_FNS}" bash -c '
    source lib/constants.sh; source lib/utils.sh; source lib/json-utils.sh; source lib/protocol-registry.sh
    eval "${DOTTED_FNS}"
    readInstallType; readInstallProtocolType
    applyAccountChangeAllProtocols set "${PROXY_AGENT_DIR}/set.json"' >/dev/null 2>&1
assert_equals "0" "$?" "账户事务 set：拼车计量的协议全装着时返回 0"
for _pid in ${CP_IDS}; do
    assert_equals '["z9"]' "$(jq -c "[$(getProtocolUsersPath 1 "${_pid}")[].id]" "$(getProtocolConfigPath "${_pid}" "${TXS_ROOT}/xray/conf/")" 2>/dev/null)" \
        "拼车计量的 ${_pid}：对账的 set 真写进它的入站，没被事务白名单跳过"
done
rm -rf "${TXS_ROOT}"

# 客户端对象写了两份（initXrayClients 与对账期望）：字段一漂移，对账次次判有变化，每个 tick 都重载、断所有人的连接
CP_SHAPE_STATE='{"members":{"alice":{"status":"active","protocols":"all","uuid":"11111111-2222-3333-4444-555555555555"}}}'
for _pid in ${CP_IDS}; do
    _written=$(render_clients 1 "${_pid}" 2>/dev/null)
    assert_equals "1" "$(jq 'length' <<<"${_written}" 2>/dev/null)" "id ${_pid}: initXrayClients 写出一个 client"
    _map=$(jq -nc --arg k "${_pid}" --argjson v "${_written:-null}" '{($k): $v}')
    assert_equals "rc=0" "$(source lib/carpool.sh; carpoolReconcilePayload "${CP_SHAPE_STATE}" "${_map}"; echo "rc=$?")" \
        "id ${_pid}: initXrayClients 写出的 client 对账判无变化"
done

echo ""

# ============================================================================
# lib 模块清单：install.sh 里只有 _LIB_MODULES 一处（自举健康检查、source 顺序、doctor 都读它），必须与 ls lib/ 一致。
# 更新与回滚整个目录换，不认清单
# ============================================================================

echo -e "${BLUE}[lib] 模块清单 ↔ ls lib/${NC}"

LIB_ON_DISK=$(ls lib/*.sh | sed 's#^lib/##; s/\.sh$//' | sort | tr '\n' ' ')
assert_equals "1" "$(grep -c 'i18n constants' install.sh)" "install.sh 里手写的模块清单只有 _LIB_MODULES 一处"
assert_equals "${LIB_ON_DISK}" "$(sed -n 's/^_LIB_MODULES=(\(.*\))$/\1/p' install.sh | tr ' ' '\n' | sort | tr '\n' ' ')" "_LIB_MODULES 与 lib/ 一致"
assert_equals "# $(sed -n 's/^_LIB_MODULES=(\(.*\))$/\1/p' install.sh | sed 's/[^ ][^ ]*/&.sh/g')" "$(grep -E '^# i18n\.sh ' install.sh)" \
    "每个模块的 <模块>.sh 字样都在 install.sh 里（v1.5.x 的回滚靠它判断目标版本有没有这个模块，没写到的会被删）"
assert_contains "$(sed -n '/^_required_lib_fns=(/,/^)/p' install.sh)" "carpoolJudge" "_required_lib_fns 含拼车入口函数，lib/carpool.sh 没加载会在启动时报出"

echo ""

# ============================================================================
# 拼车：ensure 钩子、set 事务、tick、占位、cron 分支、快照（抽 install.sh 原文；服务、crontab、xray 二进制都桩掉）
# ============================================================================

echo -e "${YELLOW}=== 测试拼车钩子与 tick ===${NC}"

CP_FN_NAMES="subscribeIsMerged subscribeLocationsFile subscribeAuthority applyAccountChangeAllProtocols carpoolUserinfoUsageDropped carpoolSyncUserinfo nginxPids xrayConfigTest readInstallType readInstallProtocolType carpoolLock carpoolUnlock carpoolEnabled xrayDaemonPid xrayDaemonRunning singBoxDaemonPid singBoxDaemonRunning singBoxFragmentsHaveInbounds singBoxWanted sidecarBlocksReload sidecarReloadGuard carpoolCurrentClientsMap crontabHas crontabReplace ensureCarpoolCron ensureCarpoolXray carpoolReconcile carpoolCollect carpoolMachineStep carpoolCollectBeforeStop carpoolSubscribeMd5 carpoolMemberPageKey carpoolWritePlaceholders carpoolRefreshSubscribe carpoolJudgeAndWrite carpoolSetNotified carpoolSubscribeSettled carpoolSettle carpoolTick carpoolRefuseIfEnabled carpoolCheckPrerequisites xrayInstalledVersion carpoolPickApiPort carpoolApiReady carpoolAllAccounts carpoolFillUuids carpoolRemoveCron removeSubscriptionFiles carpoolFixRequiredProtocols carpoolConfirmReenable carpoolEnable carpoolDisable stdinIsTty carpoolApply carpoolResetUsage carpoolUsageHeader carpoolWritePage carpoolRemovePages carpoolReloadNginx carpoolInsertPageBlock carpoolEnsureNginxLocation carpoolPendingText carpoolRenderPages carpoolPageUrlBase carpoolShowPageLinks carpoolPageSetToken carpoolPageEnable carpoolPageDisable carpoolTelegramSend carpoolNotifyEvents carpoolTickExitTrap carpoolTelegramMask mainlandBlockOffer carpoolTelegramConfigure carpoolTelegramTest carpoolTelegramDisable carpoolPageMenu carpoolMembersClean carpoolMembersEditApply carpoolAsk carpoolShowProtocolChoices carpoolShowMemberLinks carpoolMemberAdd carpoolMemberEdit carpoolMenu addUser removeAccount cronFunction backupConfigSnapshot restoreConfigSnapshot installCronTLS removeOwnCronEntries chainAccountReadState chainAccountBridges chainXrayWired xrayChainSync writeXrayRouting localBlockApiPort localGlobalAddrs chainAccountForget accountAllNames accountListMenu accountMenu accountShowLinks subscribeSettingsMenu shareQrCode"
CP_FNS=$(sed -n "$(for _f in ${CP_FN_NAMES}; do printf '/^%s() {/,/^}/p\n' "${_f}"; done)" install.sh)
assert_not_empty "${CP_FNS}" "拼车：抽到 install.sh 原文"
assert_equals "$(wc -w <<<"${CP_FN_NAMES}" | tr -d ' ')" "$(grep -c '^[a-zA-Z0-9]*() {$' <<<"${CP_FNS}")" "拼车：每个函数都抽到了（抽不到说明函数体里出现了顶格的 }）"

CP_ROOT="${MOCK_ROOT}/carpool.root"
CP_TABLE="${MOCK_ROOT}/carpool_crontab"
CP_CALLS="${MOCK_ROOT}/carpool_calls"
CP_STATS="${MOCK_ROOT}/carpool_stats.json"
CP_NET="${MOCK_ROOT}/carpool_net.json"
CP_U1="11111111-1111-1111-1111-111111111111"
CP_U2="22222222-2222-2222-2222-222222222222"
GiB=1073741824
CP_PERIOD="$(date +%Y-%m)-01"
cp_md5() { if command -v md5sum >/dev/null 2>&1; then md5sum | awk '{print $1}'; else md5 -q; fi; }
CP_ALICE_MD5=$(printf 'alicetestsalt\n' | cp_md5)

# 模拟树：两个协议文件里 zed 是不归拼车管的账号，alice / bob 是成员；对象形状与 initXrayClients 一致，所以初始无漂移
cp_reset_tree() {
    rm -rf "${CP_ROOT}"
    mkdir -p "${CP_ROOT}/xray/conf" "${CP_ROOT}/carpool" "${CP_ROOT}/subscribe/default" "${CP_ROOT}/subscribe/clashMeta" \
        "${CP_ROOT}/subscribe/sing-box" "${CP_ROOT}/subscribe/sing-box_profiles" "${CP_ROOT}/subscribe_local"
    cat >"${CP_ROOT}/xray/xray" <<'EOF'
#!/usr/bin/env bash
case "$1 $2" in
    "help run") echo "  -test" ;;
    "run -test") exit "${XRAY_TEST_RC:-0}" ;;
    "api statsquery") echo "statsquery $*" >>"${CP_CALLS}"; if [[ -s "${CP_STATS}" ]]; then cat "${CP_STATS}"; else exit 1; fi ;;
    "version ") echo "Xray ${CP_XRAY_VERSION:-26.3.27} (Xray, Penetrates Everything.) stub" ;;
    "uuid ") echo "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa" ;;
esac
EOF
    chmod +x "${CP_ROOT}/xray/xray"
    jq -n --arg u1 "${CP_U1}" --arg u2 "${CP_U2}" '{inbounds: [{port: 443, protocol: "vless", settings: {clients: [
        {id: "zz", flow: "xtls-rprx-vision", email: "zed-VLESS_TCP/TLS_Vision"},
        {id: $u1, flow: "xtls-rprx-vision", email: "alice-VLESS_TCP/TLS_Vision"},
        {id: $u2, flow: "xtls-rprx-vision", email: "bob-VLESS_TCP/TLS_Vision"}], decryption: "none"}}]}' >"${CP_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json"
    jq -n --arg u1 "${CP_U1}" --arg u2 "${CP_U2}" '{inbounds: [{port: 443, protocol: "dokodemo-door", settings: {}}, {protocol: "vless", settings: {clients: [
        {id: "zz", email: "zed-vless_reality_vision", flow: "xtls-rprx-vision"},
        {id: $u1, email: "alice-vless_reality_vision", flow: "xtls-rprx-vision"},
        {id: $u2, email: "bob-vless_reality_vision", flow: "xtls-rprx-vision"}], decryption: "none"}}]}' >"${CP_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json"
    printf '%s\n' '{"policy":{"levels":{"0":{"handshake":2,"connIdle":280}}}}' >"${CP_ROOT}/xray/conf/12_policy.json"
    printf '%s\n' '{"notify": {"label": "车", "digestHour": null}, "members": {"alice": {"quotaGiB": 5}, "bob": {}}}' >"${CP_ROOT}/carpool/members.json"
    jq -n --arg u1 "${CP_U1}" --arg u2 "${CP_U2}" --arg period "${CP_PERIOD}" --argjson q $((5 * GiB)) '{
        enabled: true, apiPort: 23456, period: $period, lastTick: "", resetDay: 1,
        notify: {label: "车", warnPercent: 80, digestHour: null, expireNoticeDays: 3},
        billing: "both", plan: {sizeGB: 0, warnPercent: 85, interface: ""}, machine: {},
        pageEnabled: false, pageToken: "", collectFailures: 0, notified: {}, events: [],
        members: {
          alice: {uuid: $u1, quotaBytes: $q, expire: "", protocols: "all", upBytes: 0, downBytes: 0, status: "active", reason: ""},
          bob: {uuid: $u2, quotaBytes: 0, expire: "", protocols: "all", upBytes: 0, downBytes: 0, status: "active", reason: ""}}}' >"${CP_ROOT}/carpool/state.json"
    echo testsalt >"${CP_ROOT}/subscribe_local/subscribeSalt"
    mkdir -p "${CP_ROOT}/nginx"
    cat >"${CP_ROOT}/nginx/subscribe.conf" <<'EOF'
server {
    listen 12345 ssl;
    server_name example.com;
    server_tokens off;
    root /usr/share/nginx/html;
    location ~ "^/s/(clashMeta|default|clashMetaProfiles|sing-box|sing-box_profiles)/([0-9a-f]{32})$" {
        default_type 'text/plain; charset=utf-8';
        alias /etc/Proxy-agent/subscribe/$1/$2;
    }
    location / {
    }
}
EOF
    : >"${CP_TABLE}"
    : >"${CP_CALLS}"
    rm -f "${CP_STATS}" "${CP_NET}"
}

# run_cp CMD → 在干净 bash 里以模拟树为安装根执行 CMD；可用环境变量：CP_CORE（内核）、CP_SUBPORT（订阅端口）、
# XRAY_TEST_RC（桩 xray 的 -test 退出码）、CP_RELOAD_INJECT（reloadCore 桩往 state 里塞一笔用量）。
# 整机读数取自 CP_NET 文件（carpoolMachineSample 的输出形状），文件不存在就当读不到网卡：不读宿主机的 /proc
run_cp() (
    env PROXY_AGENT_DIR="${CP_ROOT}" CP_FNS="${CP_FNS}" CP_TABLE="${CP_TABLE}" CP_CALLS="${CP_CALLS}" CP_STATS="${CP_STATS}" CP_NET="${CP_NET}" \
        V2RAY_LANG=zh_CN XRAY_TEST_RC="${XRAY_TEST_RC:-0}" CP_CORE="${CP_CORE:-1}" CP_SUBPORT="${CP_SUBPORT:-}" CP_RELOAD_INJECT="${CP_RELOAD_INJECT:-}" \
        CP_XRAY_VERSION="${CP_XRAY_VERSION:-26.3.27}" CP_CROND_RC="${CP_CROND_RC:-0}" CP_PROTOS="${CP_PROTOS:-}" \
        CP_SUBTYPE="${CP_SUBTYPE:-https}" CP_NGINX_T_RC="${CP_NGINX_T_RC:-0}" CP_CURL_FAIL="${CP_CURL_FAIL:-}" CP_ENV_RC="${CP_ENV_RC:-0}" \
        CP_MERGE_RC="${CP_MERGE_RC:-0}" bash -c '
        source lib/i18n.sh; source lib/constants.sh; source lib/utils.sh; source lib/json-utils.sh; source lib/protocol-registry.sh; source lib/carpool.sh
        eval "${CP_FNS}"
        export CP_CALLS CP_STATS XRAY_TEST_RC CP_XRAY_VERSION
        crontab() { case "$1" in -l) cat "${CP_TABLE}" 2>/dev/null ;; -) cat >"${CP_TABLE}" ;; *) cat "$1" >"${CP_TABLE}" ;; esac; }
        pgrep() { echo 4242; }
        command -v flock >/dev/null 2>&1 || flock() { :; }
        command -v md5sum >/dev/null 2>&1 || md5sum() { md5 -q "$@"; }
        listeningPorts() { jq -r ".api.listen // empty | sub(\".*:\"; \"\")" "${XRAY_CONF_DIR}/12_stats_api.json" 2>/dev/null; }
        curl() { printf "curl %s\n" "$*" >>"${CP_CALLS}"; if [[ -n "${CP_CURL_FAIL}" ]]; then return 7; fi; echo "{\"ok\":true}"; }
        ensureCronService() { return "${CP_CROND_RC}"; }
        manageAccount() { echo "MENU $*"; }
        reloadCore() {
            echo reloadCore >>"${CP_CALLS}"
            if [[ -n "${CP_RELOAD_INJECT}" ]]; then
                jq ".members.bob.upBytes += 100" "${CARPOOL_STATE_FILE}" >"${CARPOOL_STATE_FILE}.inj" && mv "${CARPOOL_STATE_FILE}.inj" "${CARPOOL_STATE_FILE}"
            fi
            ensureCarpoolXray >/dev/null 2>&1
        }
        readNginxSubscribe() { subscribePort="${CP_SUBPORT}"; subscribeType="${CP_SUBTYPE}"; }
        subscribe() { echo "subscribe $*" >>"${CP_CALLS}"; }
        singBoxMergeConfig() { return "${CP_MERGE_RC}"; }
        nginx() { echo "nginx $*" >>"${CP_CALLS}"; if [[ "$1" == "-t" ]]; then return "${CP_NGINX_T_RC}"; fi; }
        handleNginx() { echo "handleNginx $*" >>"${CP_CALLS}"; }
        carpoolXrayServiceEnv() { echo "serviceEnv $1" >>"${CP_CALLS}"; return "${CP_ENV_RC}"; }
        carpoolMachineSample() { echo "machineSample $1" >>"${CP_CALLS}"; [[ -s "${CP_NET}" ]] && cat "${CP_NET}"; }
        getPublicIP() { echo 203.0.113.9; }
        nginxConfigPath="${PROXY_AGENT_DIR}/nginx/"
        currentHost=example.com
        totalProgress=1
        readInstallType; readInstallProtocolType
        coreKind="${CP_CORE}"
        [[ -n "${CP_PROTOS}" ]] && currentInstallProtocolType="${CP_PROTOS}"
        eval "$1"' _ "$1"
)
cp_state() { jq -r "$1" "${CP_ROOT}/carpool/state.json"; }
cp_emails() { jq -c "$2 | [.[].email | sub(\"-[^-]*\$\"; \"\")]" "${CP_ROOT}/xray/conf/$1"; }
cp_inode() { ls -i "$1" | awk '{print $1}'; }

# --- ensureCarpoolXray：开着就补齐 ---
cp_reset_tree
_i02=$(cp_inode "${CP_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json")
run_cp 'ensureCarpoolXray' >/dev/null 2>&1
assert_equals "true|true|2|280" "$(jq -r '.policy.levels."0" | "\(.statsUserUplink)|\(.statsUserDownlink)|\(.handshake)|\(.connIdle)"' "${CP_ROOT}/xray/conf/12_policy.json")" \
    "ensure：policy 补上两个统计开关，原有 handshake / connIdle 不动"
assert_equals '{"api":{"listen":"127.0.0.1:23456","services":["StatsService"],"tag":"api"},"stats":{}}' "$(jq -Sc . "${CP_ROOT}/xray/conf/12_stats_api.json")" \
    "ensure：12_stats_api.json 只监听 127.0.0.1 的 apiPort、只开 StatsService"
assert_equals "*/5 * * * * PROXY_AGENT_DIR=${CP_ROOT} /bin/bash ${CP_ROOT}/install.sh CarpoolTick >> ${CP_ROOT}/crontab_carpool.log 2>&1" "$(cat "${CP_TABLE}")" \
    "ensure：cron 行带安装根前缀、每 5 分钟一次"
assert_equals "${_i02}" "$(cp_inode "${CP_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json")" "ensure：无漂移时协议文件零写入（inode 不变）"
assert_contains "$(cat "${CP_CALLS}")" "serviceEnv on" "ensure：开着时给 Xray 服务带上关 splice 的环境"
_sig=$(cat "${CP_ROOT}/xray/conf/12_policy.json" "${CP_ROOT}/xray/conf/12_stats_api.json" "${CP_TABLE}" | cp_md5)
run_cp 'ensureCarpoolXray' >/dev/null 2>&1
assert_equals "${_sig}" "$(cat "${CP_ROOT}/xray/conf/12_policy.json" "${CP_ROOT}/xray/conf/12_stats_api.json" "${CP_TABLE}" | cp_md5)" "ensure：幂等，第二次不改任何东西"
sed -i.bak 's#^\*/5 #*/1 #' "${CP_TABLE}" && rm -f "${CP_TABLE}.bak"
run_cp 'ensureCarpoolXray' >/dev/null 2>&1
assert_equals "1" "$(grep -c 'install.sh CarpoolTick' "${CP_TABLE}")" "ensure：车主改过间隔的 CarpoolTick 行不会被再加一条"
assert_equals "1" "$(grep -c '^\*/1 ' "${CP_TABLE}")" "ensure：改过的间隔保留"
run_cp 'installCronTLS 1' >/dev/null 2>&1
assert_equals "1" "$(grep -c 'install.sh CarpoolTick' "${CP_TABLE}")" "installCronTLS 之后 CarpoolTick 行仍在"
assert_equals "1" "$(grep -c 'install.sh RenewTLS' "${CP_TABLE}")" "installCronTLS 自己的行照常加上"
run_cp 'removeOwnCronEntries' >/dev/null 2>&1
assert_equals "0" "$(grep -c 'install.sh' "${CP_TABLE}")" "removeOwnCronEntries 连 CarpoolTick 一起清掉"

# --- ensureCarpoolXray：关着就撤 ---
jq '.enabled = false' "${CP_ROOT}/carpool/state.json" >"${CP_ROOT}/carpool/s.tmp" && mv "${CP_ROOT}/carpool/s.tmp" "${CP_ROOT}/carpool/state.json"
: >"${CP_CALLS}"
run_cp 'ensureCarpoolXray' >/dev/null 2>&1
assert_contains "$(cat "${CP_CALLS}")" "serviceEnv off" "ensure（关）：Xray 服务的关 splice 环境撤掉"
assert_equals "no" "$([[ -f "${CP_ROOT}/xray/conf/12_stats_api.json" ]] && echo yes || echo no)" "ensure（关）：12_stats_api.json 撤掉"
assert_equals '{"connIdle":280,"handshake":2}' "$(jq -Sc '.policy.levels."0"' "${CP_ROOT}/xray/conf/12_policy.json")" "ensure（关）：统计开关撤掉，其余字段原样"
rm -f "${CP_ROOT}/carpool/state.json"
printf '%s\n' '{"policy":{"levels":{"0":{"handshake":2,"statsUserUplink":true,"statsUserDownlink":true}}}}' >"${CP_ROOT}/xray/conf/12_policy.json"
: >"${CP_CALLS}"
run_cp 'ensureCarpoolXray' >/dev/null 2>&1
assert_equals "no" "$([[ -f "${CP_ROOT}/xray/conf/12_stats_api.json" ]] && echo yes || echo no)" "ensure（没开过）：什么都不生成"
assert_equals "true|true" "$(jq -r '.policy.levels."0" | "\(.statsUserUplink)|\(.statsUserDownlink)"' "${CP_ROOT}/xray/conf/12_policy.json")" "ensure（没开过）：车主自己开的统计开关不动"
assert_equals "" "$(cat "${CP_CALLS}")" "ensure（没开过）：服务环境也不碰"
cp_reset_tree
rm -f "${CP_ROOT}/xray/conf/12_policy.json"
_out=$(run_cp 'ensureCarpoolXray; echo "rc=$?"' 2>&1)
assert_contains "${_out}" "rc=1" "ensure：12_policy.json 缺失时返回 1、不自己造一份"
assert_contains "${_out}" "不存在，无法开启按用户统计" "ensure：缺 policy 时红字说清"
assert_equals "no" "$([[ -f "${CP_ROOT}/xray/conf/12_policy.json" ]] && echo yes || echo no)" "ensure：缺 policy 时不凭空创建"
cp_reset_tree
_out=$(CP_ENV_RC=1 run_cp 'ensureCarpoolXray; echo "rc=$?"' 2>&1)
assert_contains "${_out}" "rc=1" "ensure：服务环境写不上时返回 1"
assert_equals "no" "$([[ -f "${CP_ROOT}/xray/conf/12_stats_api.json" ]] && echo yes || echo no)" "ensure：服务环境写不上时不开统计 API（计数不准就不计）"

# --- 账户事务 set ---
cp_reset_tree
_payload="${CP_ROOT}/payload.json"
jq -n --arg u1 "${CP_U1}" '{"7": [{id: $u1, email: "alice-vless_reality_vision", flow: "xtls-rprx-vision"}]}' >"${_payload}"
_before02=$(cat "${CP_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json")
assert_equals "0" "$(run_cp "applyAccountChangeAllProtocols set ${_payload}" >/dev/null 2>&1; echo $?)" "set：返回 0"
assert_equals '["alice"]' "$(cp_emails 07_VLESS_vision_reality_inbounds.json '.inbounds[1].settings.clients')" "set：07 的 clients 整组换成载荷"
assert_equals "${_before02}" "$(cat "${CP_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json")" "set：载荷里没有的 02 一个字节不动"
assert_equals "0" "$(ls "${CP_ROOT}/xray/conf/"*.bak.* 2>/dev/null | wc -l | tr -d ' ')" "set：不留 .bak"
printf '%s\n' '{"12": []}' >"${_payload}"
assert_equals "0" "$(run_cp "applyAccountChangeAllProtocols set ${_payload}" >/dev/null 2>&1; echo $?)" "set：载荷里是没装的协议时直接返回 0"
printf '%s\n' '[1,2]' >"${_payload}"
assert_equals "1" "$(run_cp "applyAccountChangeAllProtocols set ${_payload}" >/dev/null 2>&1; echo $?)" "set：载荷不是对象返回 1"
printf '%s\n' '{"0": []}' >"${_payload}"
assert_equals "0" "$(run_cp "applyAccountChangeAllProtocols set ${_payload}" >/dev/null 2>&1; echo $?)" "set：空数组合法（能不能起由 -test 兜底）"
assert_equals "0" "$(jq '.inbounds[0].settings.clients | length' "${CP_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json")" "set：02 的 clients 清空"
cp_reset_tree
printf '%s\n' '{"0": [{"id": "x", "email": "x-VLESS_TCP/TLS_Vision"}]}' >"${_payload}"
_before02=$(cat "${CP_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json")
assert_equals "1" "$(XRAY_TEST_RC=1 run_cp "applyAccountChangeAllProtocols set ${_payload}" >/dev/null 2>&1; echo $?)" "set：内核校验不过返回 1"
assert_equals "${_before02}" "$(cat "${CP_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json")" "set：内核校验不过整体回滚"

# --- tick：alice 超额 ---
cp_reset_tree
jq -n --argjson six $((6 * GiB)) '{stat: [
    {name: "user>>>alice-VLESS_TCP/TLS_Vision>>>traffic>>>uplink", value: $six},
    {name: "user>>>alice-vless_reality_vision>>>traffic>>>downlink", value: "1"},
    {name: "user>>>bob-VLESS_TCP/TLS_Vision>>>traffic>>>uplink"},
    {name: "user>>>zed-VLESS_TCP/TLS_Vision>>>traffic>>>uplink", value: 5},
    {name: "inbound>>>VLESSTCP>>>traffic>>>uplink", value: 99}]}' >"${CP_STATS}"
_out=$(run_cp 'carpoolTick; echo "rc=$?"' 2>&1)
assert_contains "${_out}" "rc=0" "tick：正常返回 0"
assert_contains "${_out}" "alice 已停用（流量已用尽）" "tick：日志里有停用事件"
assert_equals "disabled|quota|$((6 * GiB))|1" "$(cp_state '.members.alice | "\(.status)|\(.reason)|\(.upBytes)|\(.downBytes)"')" "tick：alice 用量累加并因超额停用"
assert_equals "active|0|0" "$(cp_state '.members.bob | "\(.status)|\(.upBytes)|\(.downBytes)"')" "tick：bob 不动"
assert_equals "0" "$(cp_state '.collectFailures')" "tick：采集成功，失败计数归零"
assert_not_empty "$(cp_state '.lastTick')" "tick：lastTick 写上"
assert_equals "disabled|alice|quota" "$(cp_state '.events[-1] | "\(.type)|\(.name)|\(.reason)"')" "tick：事件记进 state.events"
assert_equals '["zed","bob"]' "$(cp_emails 02_VLESS_TCP_inbounds.json '.inbounds[0].settings.clients')" "tick：02 里 alice 被摘掉，外部账号 zed 与 bob 保留且顺序不变"
assert_equals '["zed","bob"]' "$(cp_emails 07_VLESS_vision_reality_inbounds.json '.inbounds[1].settings.clients')" "tick：07 同样摘掉 alice"
assert_equals "1" "$(grep -c '^statsquery .*-s 127.0.0.1:23456 .*-pattern user>>> -reset' "${CP_CALLS}")" "tick：按 apiPort 查 user>>> 并 -reset"
assert_equals "1" "$(grep -c '^reloadCore$' "${CP_CALLS}")" "tick：有变更时重载一次"
assert_equals "0" "$(grep -c '^subscribe' "${CP_CALLS}")" "tick：只有停用、没有恢复，不重建订阅"
for _d in default clashMeta sing-box sing-box_profiles; do
    assert_equals "yes" "$([[ -s "${CP_ROOT}/subscribe/${_d}/${CP_ALICE_MD5}" ]] && echo yes || echo no)" "tick：占位 ${_d}/<md5(订阅键+salt)> 已写"
done
assert_contains "$(base64 -d <"${CP_ROOT}/subscribe/default/${CP_ALICE_MD5}")" "vless://00000000-0000-0000-0000-000000000000@127.0.0.1:1" "tick：default 占位是指向 127.0.0.1:1 的 vless"
assert_equals "0" "$(ls "${CP_ROOT}/carpool/".set.* 2>/dev/null | wc -l | tr -d ' ')" "tick：set 载荷的临时文件已清掉"

# 第二次 tick：没有增量、没有漂移 → 协议文件零写入、不重载
: >"${CP_CALLS}"; printf '%s\n' '{}' >"${CP_STATS}"
_i02=$(cp_inode "${CP_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json"); _i07=$(cp_inode "${CP_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json")
assert_equals "0" "$(run_cp 'carpoolTick' >/dev/null 2>&1; echo $?)" "tick（无变化）：返回 0"
assert_equals "${_i02}|${_i07}" "$(cp_inode "${CP_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json")|$(cp_inode "${CP_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json")" "tick（无变化）：协议文件 inode 不变，零写入"
assert_equals "0" "$(grep -c '^reloadCore$' "${CP_CALLS}")" "tick（无变化）：不重载"
assert_equals "disabled|quota" "$(cp_state '.members.alice | "\(.status)|\(.reason)"')" "tick（无变化）：alice 仍停用"

# reload 期间 stop 钩子又写了一笔 state：tick 之后那笔不能被旧副本盖掉
cp_reset_tree
jq -n --argjson six $((6 * GiB)) '{stat: [{name: "user>>>alice-VLESS_TCP/TLS_Vision>>>traffic>>>uplink", value: $six}]}' >"${CP_STATS}"
CP_RELOAD_INJECT=1 run_cp 'carpoolTick' >/dev/null 2>&1
assert_equals "100" "$(cp_state '.members.bob.upBytes')" "tick：reload 之后不再用旧副本写 state（stop 钩子写入的用量保留）"

# 链式入口（Xray 与旁挂的 sing-box 都在跑）而 sing-box 的片段合并不出来：这时 reloadCore 不动内核，对账的事务要跟着失败、把 clients 改回去。
# 留着新的，下一个 tick 看盘上已经一致就不再重载，超额的人一直连得上
cp_reset_tree
mkdir -p "${CP_ROOT}/sing-box/conf/config" && : >"${CP_ROOT}/sing-box/sing-box"
printf '%s\n' '{"inbounds":[{"type":"socks","tag":"chain_bridge_in"}]}' >"${CP_ROOT}/sing-box/conf/config/chain_bridge_inbound.json"
jq -n --argjson six $((6 * GiB)) '{stat: [{name: "user>>>alice-VLESS_TCP/TLS_Vision>>>traffic>>>uplink", value: $six}]}' >"${CP_STATS}"
_before02=$(cat "${CP_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json")
_out=$(CP_MERGE_RC=1 run_cp 'carpoolTick; echo "rc=$?"' 2>&1)
assert_contains "${_out}" "拼车对账失败" "tick（旁挂合并不过）：对账报失败"
assert_equals "disabled|quota" "$(cp_state '.members.alice | "\(.status)|\(.reason)"')" "tick（旁挂合并不过）：判定照常写进 state"
assert_equals "${_before02}" "$(cat "${CP_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json")" "tick（旁挂合并不过）：clients 整体改回，盘上与 state 仍不一致，下个 tick 会再对"
assert_equals "0" "$(grep -c '^reloadCore$' "${CP_CALLS}")" "tick（旁挂合并不过）：不去重载"
: >"${CP_CALLS}"; printf '%s\n' '{}' >"${CP_STATS}"
assert_equals "0" "$(run_cp 'carpoolTick' >/dev/null 2>&1; echo $?)" "tick（片段修好之后）：返回 0"
assert_equals '["zed","bob"]' "$(cp_emails 02_VLESS_TCP_inbounds.json '.inbounds[0].settings.clients')" "tick（片段修好之后）：上次没生效的停用补上了"
assert_equals "1" "$(grep -c '^reloadCore$' "${CP_CALLS}")" "tick（片段修好之后）：重载一次"
# 同一种状态下开拼车：state 写成开着、reloadCore 却不动内核，统计接口没起来，菜单显示开着而一笔都没在计。落盘之前就拒绝
jq '.enabled = false' "${CP_ROOT}/carpool/state.json" >"${CP_ROOT}/carpool/s.tmp" && mv "${CP_ROOT}/carpool/s.tmp" "${CP_ROOT}/carpool/state.json"
: >"${CP_CALLS}"
_out=$(CP_MERGE_RC=1 run_cp 'carpoolEnable; echo "rc=$?"' 2>&1)
assert_equals "rc=1|false|0" "$(tail -n 1 <<<"${_out}")|$(cp_state '.enabled')|$(grep -c '^reloadCore$' "${CP_CALLS}")" "开启（旁挂的片段合并不过）：返回 1，state 仍是关着，不去重载"
assert_contains "${_out}" "先修好它再来改" "开启（旁挂的片段合并不过）：说明原因"
# 旁挂没在跑时合并不过不拦事务：reloadCore 这时照常重启 Xray，限额生效
cp_reset_tree
mkdir -p "${CP_ROOT}/sing-box/conf/config" && : >"${CP_ROOT}/sing-box/sing-box"
printf '%s\n' '{"inbounds":[{"type":"socks","tag":"chain_bridge_in"}]}' >"${CP_ROOT}/sing-box/conf/config/chain_bridge_inbound.json"
jq -n --argjson six $((6 * GiB)) '{stat: [{name: "user>>>alice-VLESS_TCP/TLS_Vision>>>traffic>>>uplink", value: $six}]}' >"${CP_STATS}"
CP_MERGE_RC=1 run_cp 'pgrep() { [[ "$*" == *"ray run -confdir"* ]] && echo 4242; }; carpoolTick' >/dev/null 2>&1
assert_equals '["zed","bob"]|1' "$(cp_emails 02_VLESS_TCP_inbounds.json '.inbounds[0].settings.clients')|$(grep -c '^reloadCore$' "${CP_CALLS}")" \
    "tick（旁挂没在跑）：合并不过也不拦，clients 写下并重载"

cp_reset_tree
mkdir -p "${CP_ROOT}/sing-box/conf/config" && : >"${CP_ROOT}/sing-box/sing-box"
printf '%s\n' '{"inbounds":[{"type":"socks","tag":"chain_bridge_in"}]}' >"${CP_ROOT}/sing-box/conf/config/chain_bridge_inbound.json"
printf '%s\n' '{"log":{"level":"info"}}' >"${CP_ROOT}/sing-box/conf/config/00_log.json"
jq '.members.alice.status = "disabled"' "${CP_ROOT}/carpool/state.json" >"${CP_ROOT}/s.tmp" && mv "${CP_ROOT}/s.tmp" "${CP_ROOT}/carpool/state.json"
_cpMigrate=$(sed -n '/^ensureSingBoxLogLevel() {/,/^}/p' install.sh)
run_cp "${_cpMigrate}"'; singBoxMergeConfig() { ensureSingBoxLogLevel "${SINGBOX_FRAGMENT_DIR}/"; }; carpoolSettle "[]"; carpoolSettle "[]"' \
    >/dev/null 2>"${CP_ROOT}/settle.err"
assert_contains "$(cat "${CP_ROOT}/settle.err")" "已改成 warn" "拼车对账：旁挂迁移提示写到 stderr"
assert_equals '["zed","bob"]|1' "$(cp_emails 02_VLESS_TCP_inbounds.json '.inbounds[0].settings.clients')|$(grep -c '^reloadCore$' "${CP_CALLS}")" \
    "拼车对账：带迁移提示的变更重载一次，再次结算不重复重载"

# Xray 没在跑：不算采集失败、不去查
cp_reset_tree
jq -n '{stat: [{name: "user>>>bob-VLESS_TCP/TLS_Vision>>>traffic>>>uplink", value: 9}]}' >"${CP_STATS}"
assert_equals "0" "$(run_cp 'pgrep() { :; }; carpoolTick' >/dev/null 2>&1; echo $?)" "tick（Xray 停着）：返回 0"
assert_equals "0|0" "$(cp_state '"\(.collectFailures)|\(.members.bob.upBytes)"')" "tick（Xray 停着）：不算采集失败、也不记用量"
assert_equals "0" "$(grep -c statsquery "${CP_CALLS}")" "tick（Xray 停着）：不去查 StatsService"

# 采集失败只计数，照常判定；members.json 坏了只告警、沿用上次限额
cp_reset_tree
rm -f "${CP_STATS}"
_out=$(run_cp 'carpoolTick; echo "rc=$?"' 2>&1)
assert_contains "${_out}" "rc=0" "tick（采集失败）：返回 0"
assert_equals "1" "$(cp_state '.collectFailures')" "tick（采集失败）：失败计数 +1"
assert_contains "${_out}" "统计采集失败（连续 1 次）" "tick（采集失败）：日志一行"
cp_reset_tree
printf '%s\n' '{"members": {"alice": {"quotaGiB": "oops"}}}' >"${CP_ROOT}/carpool/members.json"
printf '%s\n' '{}' >"${CP_STATS}"
_out=$(run_cp 'carpoolTick; echo "rc=$?"' 2>&1)
assert_contains "${_out}" "rc=0" "tick（文件无效）：返回 0"
assert_contains "${_out}" "校验未通过，本次沿用上次已应用的限额" "tick（文件无效）：告警一行"
assert_contains "${_out}" "quotaGiB 必须是非负整数" "tick（文件无效）：附上原因"
assert_equals "$((5 * GiB))" "$(cp_state '.members.alice.quotaBytes')" "tick（文件无效）：限额沿用 state 里的"
cp_reset_tree
printf '%s\n' '{"resetDay": 20, "notify": {"warnPercent": 10}, "members": {"alice": {"quotaGiB": 50, "expire": "2099-01-01"}, "bob": {}}}' >"${CP_ROOT}/carpool/members.json"
printf '%s\n' '{}' >"${CP_STATS}"
run_cp 'carpoolTick' >/dev/null 2>&1
assert_equals "$((50 * GiB))|2099-01-01|1|10" "$(cp_state '"\(.members.alice.quotaBytes)|\(.members.alice.expire)|\(.resetDay)|\(.notify.warnPercent)"')" "tick：即时类字段（配额、到期、notify）从文件同步进 state；resetDay 要应用才生效，tick 不动它"

# 没开 / 不是 Xray：静默退出，不碰 state
cp_reset_tree
jq '.enabled = false' "${CP_ROOT}/carpool/state.json" >"${CP_ROOT}/carpool/s.tmp" && mv "${CP_ROOT}/carpool/s.tmp" "${CP_ROOT}/carpool/state.json"
_iState=$(cp_inode "${CP_ROOT}/carpool/state.json")
assert_equals "0|" "$(run_cp 'carpoolTick' 2>&1; echo "$?|")" "tick（关着）：静默返回 0"
assert_equals "${_iState}" "$(cp_inode "${CP_ROOT}/carpool/state.json")" "tick（关着）：state 不写"
# 开头看到还开着，等锁时被关掉：关闭时恢复的人（配额已超、到期已过）不能又被判停用
cp_reset_tree
jq -n '{stat: [{name: "user>>>alice-VLESS_TCP/TLS_Vision>>>traffic>>>uplink", value: 1}]}' >"${CP_STATS}"
jq '.members.alice.expire = "2000-01-01" | .members.alice.upBytes = 53687091200' "${CP_ROOT}/carpool/state.json" >"${CP_ROOT}/carpool/s.tmp" && mv "${CP_ROOT}/carpool/s.tmp" "${CP_ROOT}/carpool/state.json"
: >"${CP_CALLS}"
run_cp 'carpoolLock() { jq ".enabled = false" "${CARPOOL_DIR}/state.json" >"${CARPOOL_DIR}/s.tmp" && mv "${CARPOOL_DIR}/s.tmp" "${CARPOOL_DIR}/state.json"; }; carpoolTick' >/dev/null 2>&1
assert_equals "false|active" "$(cp_state '"\(.enabled)|\(.members.alice.status)"')" "tick（等锁时被关掉）：关闭时恢复的人不再被判停用"
assert_equals "" "$(cp_state '.lastTick')" "tick（等锁时被关掉）：不判定、不写 state"
assert_equals '["zed","alice","bob"]' "$(cp_emails 02_VLESS_TCP_inbounds.json '.inbounds[0].settings.clients')" "tick（等锁时被关掉）：入站里还有他"
assert_equals "0" "$(grep -c 'statsquery\|^reloadCore$' "${CP_CALLS}")" "tick（等锁时被关掉）：不采集、不重载"
# 结算读 state 和对账都在锁里：对账时另开一个描述符抢锁应当抢不到，重载时已经放开（停止钩子还要拿这把锁）
if command -v flock >/dev/null 2>&1; then
    cp_reset_tree
    printf '%s\n' '{}' >"${CP_STATS}"
    run_cp 'carpoolHeld() { if flock -n "${CARPOOL_LOCK_FILE}" true; then echo "$1 free"; else echo "$1 held"; fi >>"${CP_CALLS}"; }
        carpoolReconcile() { carpoolHeld reconcile; echo changed; }
        reloadCore() { carpoolHeld reload; }
        carpoolSettle "[]"' >/dev/null 2>&1
    assert_equals "reconcile held|reload free" "$(grep -E '^(reconcile|reload) ' "${CP_CALLS}" | paste -sd'|' -)" "结算：对账在锁里，重载在锁外"
fi
cp_reset_tree
_out=$(CP_CORE=2 run_cp 'carpoolTick; echo "rc=$?"' 2>&1)
assert_contains "${_out}" "rc=0" "tick（内核不是 Xray）：返回 0"
assert_contains "${_out}" "拼车已失效" "tick（内核不是 Xray）：说明原因"

# 恢复路径：配额调高 → 放回协议文件、重建订阅（只在订阅已装时）
cp_reset_tree
jq --argjson six $((6 * GiB)) '.members.alice.status = "disabled" | .members.alice.reason = "quota" | .members.alice.upBytes = $six' "${CP_ROOT}/carpool/state.json" >"${CP_ROOT}/carpool/s.tmp" && mv "${CP_ROOT}/carpool/s.tmp" "${CP_ROOT}/carpool/state.json"
jq 'del(.inbounds[0].settings.clients[1])' "${CP_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json" >"${CP_ROOT}/t.json" && mv "${CP_ROOT}/t.json" "${CP_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json"
jq 'del(.inbounds[1].settings.clients[1])' "${CP_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json" >"${CP_ROOT}/t.json" && mv "${CP_ROOT}/t.json" "${CP_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json"
printf '%s\n' '{"billing": "out", "members": {"alice": {"quotaGiB": 10}, "bob": {}}}' >"${CP_ROOT}/carpool/members.json"
printf '%s\n' '{}' >"${CP_STATS}"
_out=$(CP_SUBPORT=12345 run_cp 'carpoolTick; echo "rc=$?"' 2>&1)
assert_contains "${_out}" "alice 已恢复" "tick（恢复）：日志里有恢复事件"
assert_equals "active|" "$(cp_state '.members.alice | "\(.status)|\(.reason)"')" "tick（恢复）：配额调高后 alice 恢复"
assert_equals '["zed","alice","bob"]' "$(cp_emails 02_VLESS_TCP_inbounds.json '.inbounds[0].settings.clients')" "tick（恢复）：alice 按 members 顺序放回 02"
assert_equals "${CP_U1}" "$(jq -r '.inbounds[1].settings.clients[1].id' "${CP_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json")" "tick（恢复）：07 里放回的是 state 里的 uuid"
assert_equals "1" "$(grep -c '^subscribe false true$' "${CP_CALLS}")" "tick（恢复）：订阅已装时以 subscribe false true 重建"
# 恢复那次对账没过：订阅建不了，待重建的标记留在 state 里；下一个 tick 对账过了补建一次，之后不再建
cp_restore_setup() {
    cp_reset_tree
    jq --argjson six $((6 * GiB)) '.members.alice.status = "disabled" | .members.alice.reason = "quota" | .members.alice.upBytes = $six' "${CP_ROOT}/carpool/state.json" >"${CP_ROOT}/carpool/s.tmp" && mv "${CP_ROOT}/carpool/s.tmp" "${CP_ROOT}/carpool/state.json"
    jq 'del(.inbounds[0].settings.clients[1])' "${CP_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json" >"${CP_ROOT}/t.json" && mv "${CP_ROOT}/t.json" "${CP_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json"
    jq 'del(.inbounds[1].settings.clients[1])' "${CP_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json" >"${CP_ROOT}/t.json" && mv "${CP_ROOT}/t.json" "${CP_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json"
    printf '%s\n' '{"billing": "out", "members": {"alice": {"quotaGiB": 10}, "bob": {}}}' >"${CP_ROOT}/carpool/members.json"
    printf '%s\n' '{}' >"${CP_STATS}"
}
cp_sub_calls() { grep -c '^subscribe false true$' "${CP_CALLS}"; }
cp_restore_setup
XRAY_TEST_RC=1 CP_SUBPORT=12345 run_cp 'carpoolTick' >/dev/null 2>&1
assert_equals "active|0|1" "$(cp_state '.members.alice.status')|$(cp_sub_calls)|$(cp_state '.subscribeStale')" "tick（恢复那次对账失败）：订阅没重建，state 记着待重建"
CP_SUBPORT=12345 run_cp 'carpoolTick' >/dev/null 2>&1
assert_equals "1|null" "$(cp_sub_calls)|$(cp_state '.subscribeStale')" "tick（对账失败之后的下一次）：补建一次订阅，标记清掉；不然恢复的人订阅一直是占位"
CP_SUBPORT=12345 run_cp 'carpoolTick' >/dev/null 2>&1
assert_equals "1" "$(cp_sub_calls)" "tick（订阅已补建）：之后的 tick 不再重建"
# 恢复那次内核重载把进程带走：同样留着标记，下一个 tick 补建
cp_restore_setup
CP_SUBPORT=12345 run_cp 'reloadCore() { echo reloadCore >>"${CP_CALLS}"; exit 1; }; carpoolTick' >/dev/null 2>&1
assert_equals "0|1" "$(cp_sub_calls)|$(cp_state '.subscribeStale')" "tick（恢复那次重载失败退出）：订阅没重建，state 记着待重建"
CP_SUBPORT=12345 run_cp 'carpoolTick' >/dev/null 2>&1
assert_equals "1|null" "$(cp_sub_calls)|$(cp_state '.subscribeStale')" "tick（重载失败之后的下一次）：补建一次订阅"
# 重建没建全（取不到本机地址、sing-box 模板拉不到时 subscribe 返回 1）：标记留着，下一个 tick 再建，建成了才清
cp_restore_setup
CP_SUBPORT=12345 run_cp 'subscribe() { echo "subscribe $*" >>"${CP_CALLS}"; return 1; }; carpoolTick' >/dev/null 2>&1
assert_equals "1|1" "$(cp_sub_calls)|$(cp_state '.subscribeStale')" "tick（恢复那次订阅没建全）：标记留着，不然恢复的人订阅一直停在占位"
CP_SUBPORT=12345 run_cp 'carpoolTick' >/dev/null 2>&1
assert_equals "2|null" "$(cp_sub_calls)|$(cp_state '.subscribeStale')" "tick（订阅没建全之后的下一次）：再建一次，建成了才清标记"
cp_restore_setup
_out=$(CP_SUBPORT=12345 run_cp 'subscribe() { return 1; }; carpoolTick' 2>&1)
assert_equals "0" "$(grep -c '订阅没能重建完' <<<"${_out}")" "tick（订阅没建全）：静默重建的那句提示不进 tick 的日志（标记留着、下个 tick 自己再建）"
# subscribe 里 nginx 起不来是 exit 1：这个 tick 照样走到页面与通知，标记留着
cp_restore_setup
CP_SUBPORT=12345 run_cp 'subscribe() { exit 1; }; carpoolRenderPages() { echo renderPages >>"${CP_CALLS}"; }; carpoolTick' >/dev/null 2>&1
assert_equals "1|1" "$(grep -c '^renderPages$' "${CP_CALLS}")|$(cp_state '.subscribeStale')" "tick（重建时 subscribe 把进程带走）：只带走子 shell，页面照常渲染，标记留着"
# 重建期间又被置过位（另一个入口刚让别人恢复）：这次不清，留给下次结算
cp_restore_setup
jq '.subscribeStale = 2' "${CP_ROOT}/carpool/state.json" >"${CP_ROOT}/carpool/s.tmp" && mv "${CP_ROOT}/carpool/s.tmp" "${CP_ROOT}/carpool/state.json"
run_cp 'carpoolSubscribeSettled 1' >/dev/null 2>&1
assert_equals "2" "$(cp_state '.subscribeStale')" "订阅重建收尾：标记已不是开建时看到的值就留着"
run_cp 'carpoolSubscribeSettled 2' >/dev/null 2>&1
assert_equals "null" "$(cp_state '.subscribeStale')" "订阅重建收尾：值没变才清掉"
cp_reset_tree
jq --argjson six $((6 * GiB)) '.members.alice.status = "disabled" | .members.alice.reason = "quota" | .members.alice.upBytes = $six' "${CP_ROOT}/carpool/state.json" >"${CP_ROOT}/carpool/s.tmp" && mv "${CP_ROOT}/carpool/s.tmp" "${CP_ROOT}/carpool/state.json"
printf '%s\n' '{"billing": "out", "members": {"alice": {"quotaGiB": 10}, "bob": {}}}' >"${CP_ROOT}/carpool/members.json"
printf '%s\n' '{}' >"${CP_STATS}"
run_cp 'carpoolTick' >/dev/null 2>&1
assert_equals "0" "$(grep -c '^subscribe' "${CP_CALLS}")" "tick（恢复）：没装订阅就不调 subscribe（它会在 cron 下交互）"

# stop 钩子：把内存里的计数收进 state
cp_reset_tree
jq -n '{stat: [{name: "user>>>bob-VLESS_TCP/TLS_Vision>>>traffic>>>downlink", value: 77}]}' >"${CP_STATS}"
run_cp 'carpoolCollectBeforeStop' >/dev/null 2>&1
assert_equals "77" "$(cp_state '.members.bob.downBytes')" "carpoolCollectBeforeStop：停 Xray 前采一次进 state"
jq '.enabled = false' "${CP_ROOT}/carpool/state.json" >"${CP_ROOT}/carpool/s.tmp" && mv "${CP_ROOT}/carpool/s.tmp" "${CP_ROOT}/carpool/state.json"
: >"${CP_CALLS}"
run_cp 'carpoolCollectBeforeStop' >/dev/null 2>&1
assert_equals "0" "$(grep -c statsquery "${CP_CALLS}")" "carpoolCollectBeforeStop：关着就不查"

# 账写不进时不读清：计数留在 Xray 里，盘恢复后的下一次采集一并收进来。
# cp_counter_stub 换上按 -reset 清零的 xray 桩，cp_traffic 往它的计数里加字节；CP_STATE_RO 让 state.json 写不进
cp_counter_stub() {
    cat >"${CP_ROOT}/xray/xray" <<'EOF'
#!/usr/bin/env bash
case "$1 $2" in
    "help run") echo "  -test" ;;
    "run -test") exit "${XRAY_TEST_RC:-0}" ;;
    "api statsquery")
        echo "statsquery $*" >>"${CP_CALLS}"
        [[ -s "${CP_STATS}" ]] || exit 1
        cat "${CP_STATS}"
        if [[ " $* " == *" -reset "* ]]; then printf '%s\n' '{"stat": []}' >"${CP_STATS}"; fi ;;
    "version ") echo "Xray ${CP_XRAY_VERSION:-26.3.27} (Xray, Penetrates Everything.) stub" ;;
    "uuid ") echo "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa" ;;
esac
EOF
    printf '%s\n' '{"stat": []}' >"${CP_STATS}"
}
cp_traffic() {
    jq --arg n "user>>>$1-VLESS_TCP/TLS_Vision>>>traffic>>>uplink" --argjson v "$2" \
        '.stat = ([.stat[] | select(.name != $n)] + [{name: $n, value: (([.stat[] | select(.name == $n) | .value][0] // 0) + $v)}])' \
        "${CP_STATS}" >"${CP_STATS}.t" && mv "${CP_STATS}.t" "${CP_STATS}"
}
CP_STATE_RO='mktemp() { if [[ "$1" == "${CARPOOL_STATE_FILE}.tmp."* ]]; then return 1; fi; command mktemp "$@"; }; '
cp_reset_tree
cp_counter_stub
cp_traffic bob 40
_out=$(run_cp "${CP_STATE_RO}"'carpoolCollect "$(carpoolReadState)" >/dev/null; echo "rc=$?"' 2>&1)
assert_equals "rc=1|0" "$(grep -o 'rc=[0-9]' <<<"${_out}")|$(grep -c statsquery "${CP_CALLS}")" "采集（state 写不进）：返回 1，不去读清 Xray 的计数"
_out=$(run_cp "${CP_STATE_RO}"'carpoolTick; echo "rc=$?"' 2>&1)
assert_equals "rc=1|0|0" "$(grep -o 'rc=[0-9]' <<<"${_out}")|$(grep -c statsquery "${CP_CALLS}")|$(cp_state '.members.bob.upBytes')" "tick（state 写不进）：返回 1，计数留在 Xray 里"
_out=$(run_cp "${CP_STATE_RO}"'carpoolCollectBeforeStop; echo "rc=$?"' 2>&1)
assert_contains "${_out}" "写入拼车状态失败" "停 Xray 前的钩子（state 写不进）：说出来"
assert_equals "rc=0|0" "$(grep -o 'rc=[0-9]' <<<"${_out}")|$(grep -c statsquery "${CP_CALLS}")" "停 Xray 前的钩子（state 写不进）：不读清，返回 0、不挡停服务"
cp_traffic bob 70
run_cp 'carpoolTick' >/dev/null 2>&1
assert_equals "110|1" "$(cp_state '.members.bob.upBytes')|$(grep -c statsquery "${CP_CALLS}")" "tick（盘恢复之后）：写不进那几次的用量一并收进来"
cp_traffic bob 5
run_cp 'carpoolTick' >/dev/null 2>&1
assert_equals "115" "$(cp_state '.members.bob.upBytes')" "tick（之后照常）：只收新增的那段"

# 计费口径：文件里的 billing 每个 tick 同步进 state，判定按它乘；state 里存的仍是原始字节
cp_reset_tree
jq -n --argjson three $((3 * GiB)) '{stat: [{name: "user>>>alice-VLESS_TCP/TLS_Vision>>>traffic>>>uplink", value: $three}]}' >"${CP_STATS}"
run_cp 'carpoolTick' >/dev/null 2>&1
assert_equals "both|disabled|quota|$((3 * GiB))" "$(cp_state '"\(.billing)|\(.members.alice.status)|\(.members.alice.reason)|\(.members.alice.upBytes)"')" \
    "口径（不写即 both）：3 GiB 按 6 GiB 计，超过 5 GiB 配额即停用，state 存原始字节"
cp_reset_tree
printf '%s\n' '{"billing": "out", "notify": {"label": "车", "digestHour": null}, "members": {"alice": {"quotaGiB": 5}, "bob": {}}}' >"${CP_ROOT}/carpool/members.json"
jq -n --argjson three $((3 * GiB)) '{stat: [{name: "user>>>alice-VLESS_TCP/TLS_Vision>>>traffic>>>uplink", value: $three}]}' >"${CP_STATS}"
run_cp 'carpoolTick' >/dev/null 2>&1
assert_equals "out|active" "$(cp_state '"\(.billing)|\(.members.alice.status)"')" "口径 out：同样的 3 GiB 按原值计，不停用"

# 整机：第一次读数只记基线；之后按增量累加；到套餐的 warnPercent 预警一次；重启按 bootId 认出
cp_net() { jq -n --arg b "$1" --argjson rx "$2" --argjson tx "$3" '{bootId: $b, counters: {eth0: {rx: $rx, tx: $tx}}}' >"${CP_NET}"; }
cp_reset_tree
printf '%s\n' '{"plan": {"sizeGB": 1}, "notify": {"label": "车", "digestHour": null}, "members": {"alice": {"quotaGiB": 5}, "bob": {}}}' >"${CP_ROOT}/carpool/members.json"
printf '%s\n' '{}' >"${CP_STATS}"
cp_net b1 5000000000 6000000000
run_cp 'carpoolTick' >/dev/null 2>&1
assert_equals '["eth0"]|0|0|6000000000' "$(cp_state '"\(.machine.ifaces | tojson)|\(.machine.rx)|\(.machine.tx)|\(.machine.last.eth0.tx)"')" "整机：第一次读数只记基线，不加"
assert_equals "1" "$(grep -c '^machineSample $' "${CP_CALLS}")" "整机：plan 没写 interface 时按默认路由取"
cp_net b1 5400000000 6500000000
_out=$(run_cp 'carpoolTick' 2>&1)
assert_equals "400000000|500000000" "$(cp_state '"\(.machine.rx)|\(.machine.tx)"')" "整机：同一次开机按增量累加"
assert_contains "${_out}" "整机本周期已用套餐的 90%（900 MB / 1 GB）" "整机：both 下收发合计 900 MB 是 1 GB 套餐的 90%，过 85% 预警"
assert_equals "true" "$(cp_state '.notified["plan:warn"]')" "整机：预警的去重键记下"
cp_net b1 5450000000 6550000000
_out=$(run_cp 'pgrep() { :; }; carpoolTick' 2>&1)
assert_equals "450000000|550000000" "$(cp_state '"\(.machine.rx)|\(.machine.tx)"')" "整机：Xray 没在跑也照样读网卡"
assert_equals "0" "$(grep -c '整机本周期已用套餐' <<<"${_out}")" "整机：同一周期不再重复预警"
cp_net b2 100000000 0
run_cp 'carpoolTick' >/dev/null 2>&1
assert_equals "550000000|550000000|b2" "$(cp_state '"\(.machine.rx)|\(.machine.tx)|\(.machine.bootId)"')" "整机：重启后（bootId 变了）本次读数整段算增量"
cp_net b2 100000500 600
run_cp 'carpoolCollectBeforeStop' >/dev/null 2>&1
assert_equals "550000500|550000600" "$(cp_state '"\(.machine.rx)|\(.machine.tx)"')" "整机：停 Xray 前的钩子也记一次网卡（重启后从 0 起，上次 tick 之后的收发不丢）"
_out=$(run_cp 'carpoolUsageHeader "$(carpoolReadState)"' 2>&1)
assert_contains "${_out}" "整机本周期 1.1 GB / 套餐 1 GB（110%）· 成员合计 0 B · 计费口径：双向（进 + 出） · 网卡 eth0" "用户列表上方的拼车概况：整机一行带套餐、成员合计、口径与网卡"
rm -f "${CP_NET}"
_out=$(run_cp 'carpoolTick' 2>&1)
assert_contains "${_out}" "找不到默认路由所在的网卡" "整机：读不到网卡时记一行"
assert_equals "550000500" "$(cp_state '.machine.rx')" "整机：读不到网卡时累计不动"
printf '%s\n' '{"plan": {"sizeGB": 1, "interface": "eth9"}, "notify": {"label": "车", "digestHour": null}, "members": {"alice": {"quotaGiB": 5}, "bob": {}}}' >"${CP_ROOT}/carpool/members.json"
: >"${CP_CALLS}"
_out=$(run_cp 'carpoolTick' 2>&1)
assert_equals "1" "$(grep -c '^machineSample eth9$' "${CP_CALLS}")" "整机：plan.interface 当次 tick 就按它取读数"
assert_contains "${_out}" "读不到网卡 eth9 的计数" "整机：指定的网卡读不到时点名"

# 换周期：整机累计随成员一起清零，读数基线保留；周期事件带上期整机用量
cp_reset_tree
printf '%s\n' '{"plan": {"sizeGB": 1}, "notify": {"label": "车", "digestHour": null}, "members": {"alice": {"quotaGiB": 5}, "bob": {}}}' >"${CP_ROOT}/carpool/members.json"
printf '%s\n' '{}' >"${CP_STATS}"
cp_net b1 1000 2000
run_cp 'carpoolTick' >/dev/null 2>&1
jq '.period = "2000-01-01" | .notified = {"plan:warn": true}' "${CP_ROOT}/carpool/state.json" >"${CP_ROOT}/carpool/s.tmp" && mv "${CP_ROOT}/carpool/s.tmp" "${CP_ROOT}/carpool/state.json"
cp_net b1 300001000 200002000
_out=$(run_cp 'carpoolTick' 2>&1)
assert_contains "${_out}" "  整机: 500 MB" "换周期：周期事件附上期整机用量（both：收发合计）"
assert_equals "0|0|300001000|{}" "$(cp_state '"\(.machine.rx)|\(.machine.tx)|\(.machine.last.eth0.rx)|\(.notified | tojson)"')" "换周期：整机累计清零、读数基线保留、预警键清空"

# 成员各自的重置日：tick 越过他的日子只清他，跟全局的与全局起点不动
cp_reset_tree
_cpDay=$((10#$(date +%d)))
printf '%s\n' "{\"notify\": {\"label\": \"车\", \"digestHour\": null}, \"members\": {\"alice\": {\"quotaGiB\": 5, \"resetDay\": ${_cpDay}}, \"bob\": {}}}" >"${CP_ROOT}/carpool/members.json"
jq --argjson d "${_cpDay}" '.members.alice += {resetDay: $d, period: "2000-01-01", upBytes: 100, downBytes: 200} | .members.bob += {upBytes: 300, downBytes: 400}' \
    "${CP_ROOT}/carpool/state.json" >"${CP_ROOT}/carpool/s.tmp" && mv "${CP_ROOT}/carpool/s.tmp" "${CP_ROOT}/carpool/state.json"
printf '%s\n' '{}' >"${CP_STATS}"
_out=$(run_cp 'carpoolTick' 2>&1)
assert_contains "${_out}" "  alice: 600 B" "成员重置日（tick）：他的周期事件带他上期的用量（both 口径）"
assert_equals "0|$(date +%F)|700|${CP_PERIOD}" "$(cp_state '"\(.members.alice.upBytes + .members.alice.downBytes)|\(.members.alice.period)|\(.members.bob.upBytes + .members.bob.downBytes)|\(.period)"')" \
    "成员重置日（tick）：只清他、起点记成今天，跟全局的 bob 与全局起点不动"
assert_equals "0" "$(grep -c '  bob:' <<<"${_out}")" "成员重置日（tick）：不发全局周期事件"

# cron 分支与快照
assert_equals "3" "$(run_cp 'carpoolTick() { return 3; }; cronName=CarpoolTick; cronFunction' >/dev/null 2>&1; echo $?)" "cronFunction CarpoolTick：退出码原样带出"
cp_reset_tree
_snap="${MOCK_ROOT}/carpool.snap"
rm -rf "${_snap}"
printf 'TG_BOT_TOKEN=123456789:AAHxxxxxxxxxxxxxxxxxxxxxxxxxxxx-abc_DEF\nTG_CHAT_ID=42\n' >"${CP_ROOT}/carpool/telegram.conf" && chmod 600 "${CP_ROOT}/carpool/telegram.conf"
run_cp "backupConfigSnapshot ${_snap}" >/dev/null 2>&1
assert_equals "yes" "$([[ -f "${_snap}/carpool/members.json" && -f "${_snap}/carpool/state.json" ]] && echo yes || echo no)" "backupConfigSnapshot：快照含 carpool/"
assert_equals "-rw-------" "$(ls -l "${_snap}/carpool/telegram.conf" | awk '{print $1}' | cut -c1-10)" "backupConfigSnapshot：快照里的 telegram.conf 仍是 600"
printf '%s\n' '{"members": {}}' >"${CP_ROOT}/carpool/members.json"
jq '.members.alice.upBytes = 777' "${CP_ROOT}/carpool/state.json" >"${CP_ROOT}/carpool/s.tmp" && mv "${CP_ROOT}/carpool/s.tmp" "${CP_ROOT}/carpool/state.json"
run_cp "restoreConfigSnapshot ${_snap}" >/dev/null 2>&1
assert_equals '{"notify":{"label":"车","digestHour":null},"members":{"alice":{"quotaGiB":5},"bob":{}}}' "$(jq -c . "${CP_ROOT}/carpool/members.json")" "restoreConfigSnapshot：快照里的 carpool/ 覆盖回来"
assert_equals "777" "$(cp_state '.members.alice.upBytes')" "restoreConfigSnapshot：现场的 state.json 留着，用量不倒回快照那天"
assert_equals "0" "$(find "${CP_ROOT}" -name '*.restore.*' | wc -l | tr -d ' ')" "restoreConfigSnapshot：抄在旁边的副本与换下来的原件不留在安装根"
rm -f "${CP_ROOT}/carpool/state.json"
run_cp "restoreConfigSnapshot ${_snap}" >/dev/null 2>&1
assert_equals "no" "$([[ -f "${CP_ROOT}/carpool/state.json" ]] && echo yes || echo no)" "restoreConfigSnapshot：现场没有 state 时也不从快照拿（不然拼车带着旧用量复活）"
rm -rf "${_snap}/carpool"
printf '%s\n' '{"members": {"keep": {}}}' >"${CP_ROOT}/carpool/members.json"
run_cp "restoreConfigSnapshot ${_snap}" >/dev/null 2>&1
assert_equals '{"members":{"keep":{}}}' "$(jq -c . "${CP_ROOT}/carpool/members.json")" "restoreConfigSnapshot：快照里没有 carpool/ 就不动车主的文件"

# --- 开启：播种、采用 uuid、写 state、reload（start 钩子补片段与 cron）、第一次 tick ---
cp_reset_tree
rm -f "${CP_ROOT}/carpool/members.json" "${CP_ROOT}/carpool/state.json"
printf '%s\n' '{}' >"${CP_STATS}"
_out=$(run_cp 'carpoolEnable; echo "rc=$?"' 2>&1)
assert_contains "${_out}" "rc=0" "开启：返回 0"
assert_contains "${_out}" "已按现有账号生成" "开启：没有 members.json 时播种"
assert_contains "${_out}" "拼车已开启" "开启：成功提示"
assert_contains "${_out}" "成员名取自现有账号名，改名等于换订阅链接" "开启：提示成员名的来历"
assert_equals '{"zed":{"quotaGiB":0,"expire":"","protocols":"all"},"alice":{"quotaGiB":0,"expire":"","protocols":"all"},"bob":{"quotaGiB":0,"expire":"","protocols":"all"}}' "$(jq -c '.members' "${CP_ROOT}/carpool/members.json")" "开启：播种的成员 = 现有账号，全员不限额不限期全协议"
assert_equals "true|${CP_PERIOD}|1" "$(cp_state '"\(.enabled)|\(.period)|\(.resetDay)"')" "开启：state 开着、周期按 resetDay 算"
assert_equals "31211" "$(cp_state '.apiPort')" "开启：apiPort 取紧挨桥端口段那一段里第一个空闲的（本机封锁按端口封，被封的都落在 31111-31299）"
assert_equals "31213" "$(run_cp 'listeningPorts() { printf "31211\n31212\n"; }; carpoolPickApiPort' 2>/dev/null)" "carpoolPickApiPort：跳过本机已在监听的端口（按 /proc/net，不靠 lsof）"
assert_equals "zz|${CP_U1}|${CP_U2}" "$(cp_state '[.members[].uuid] | join("|")')" "开启：uuid 从 inbound 采用"
assert_equals "active|active|active" "$(cp_state '[.members[].status] | join("|")')" "开启：全员 active"
assert_equals "1" "$(grep -c '^reloadCore$' "${CP_CALLS}")" "开启：重载一次"
assert_equals "yes" "$([[ -f "${CP_ROOT}/xray/conf/12_stats_api.json" ]] && echo yes || echo no)" "开启：start 钩子写了 12_stats_api.json"
assert_equals "1" "$(grep -c 'install.sh CarpoolTick' "${CP_TABLE}")" "开启：cron 行加上"
assert_not_empty "$(cp_state '.lastTick')" "开启：第一次 tick 跑过"
assert_equals "drwx------" "$(ls -ld "${CP_ROOT}/carpool" | awk '{print $1}' | cut -c1-10)" "开启：carpool/ 目录 700"
_out=$(run_cp 'carpoolEnable; echo "rc=$?"' 2>&1)
assert_contains "${_out}" "拼车已经开着" "开启：已开着时提示"
# start 钩子没写出统计 API 片段：不报开启，state 翻回关着、cron 行撤掉
cp_reset_tree
rm -f "${CP_ROOT}/carpool/state.json" "${CP_TABLE}"
_out=$(CP_ENV_RC=1 run_cp 'carpoolEnable; echo "rc=$?"' 2>&1)
assert_contains "${_out}" "rc=1" "开启（统计 API 没起来）：返回 1"
assert_contains "${_out}" "统计 API 没有就绪" "开启（统计 API 没起来）：说明原因"
assert_equals "no" "$([[ "${_out}" == *"拼车已开启"* ]] && echo yes || echo no)" "开启（统计 API 没起来）：不报已开启"
assert_equals "false|0" "$(cp_state '.enabled')|$(cat "${CP_TABLE}" 2>/dev/null | grep -c 'install.sh CarpoolTick')" "开启（统计 API 没起来）：state 关着、没有 cron 行"
# 文件里 bob 的协议数组缺了装着的 0：终端上问一次，答 n 不开、文件不动，答 y 补上再开
cp_reset_tree
rm -f "${CP_ROOT}/carpool/state.json"
printf '%s\n' '{"members": {"alice": {"quotaGiB": 5}, "bob": {"protocols": [7]}}}' >"${CP_ROOT}/carpool/members.json"
_cpBefore=$(cat "${CP_ROOT}/carpool/members.json")
printf '%s\n' '{}' >"${CP_STATS}"
_out=$(printf 'n\n' | run_cp 'stdinIsTty() { return 0; }; carpoolEnable; echo "rc=$?"' 2>&1)
assert_equals "rc=1|no|${_cpBefore}" "$(grep -o 'rc=[0-9]' <<<"${_out}")|$([[ -f "${CP_ROOT}/carpool/state.json" ]] && echo yes || echo no)|$(cat "${CP_ROOT}/carpool/members.json")" \
    "开启（bob 缺了装着的 0，答 n）：不开启，文件不动"
_out=$(printf 'y\n' | run_cp 'stdinIsTty() { return 0; }; carpoolEnable; echo "rc=$?"' 2>&1)
assert_equals "rc=0|[0,7]|true|[0,7]" "$(grep -o 'rc=[0-9]' <<<"${_out}")|$(jq -c '.members.bob.protocols' "${CP_ROOT}/carpool/members.json")|$(cp_state '"\(.enabled)|\(.members.bob.protocols | tojson)"')" \
    "开启（bob 缺了装着的 0，答 y）：补进文件，照常开启"

# 开启被拒的六种情形都不写 state
cp_reset_tree
rm -f "${CP_ROOT}/carpool/state.json"
_out=$(CP_CORE=2 run_cp 'carpoolEnable; echo "rc=$?"' 2>&1)
assert_contains "${_out}" "rc=1" "开启（内核不是 Xray）：返回 1"
assert_contains "${_out}" "拼车只支持 Xray 内核" "开启（内核不是 Xray）：说明原因"
assert_equals "no" "$([[ -f "${CP_ROOT}/carpool/state.json" ]] && echo yes || echo no)" "开启（被拒）：不写 state"
_out=$(CP_XRAY_VERSION=1.8.11 run_cp 'carpoolEnable; echo "rc=$?"' 2>&1)
assert_contains "${_out}" "Xray 1.8.11 太旧，拼车需要 1.8.12 以上" "开启（Xray 太旧）：说明版本与下限"
_out=$(CP_PROTOS=",0,6,7," run_cp 'carpoolEnable; echo "rc=$?"' 2>&1)
assert_contains "${_out}" "跑在 sing-box 里的 Hysteria2 或 TUIC" "开启（装了 6/9）：拒绝，说明它们跑在 sing-box 里"
_out=$(CP_CROND_RC=1 run_cp 'carpoolEnable; echo "rc=$?"' 2>&1)
assert_contains "${_out}" "cron 守护进程没在跑" "开启（crond 起不来）：拒绝"
_out=$(run_cp 'flock() { :; }; command() { if [[ "$2" == "flock" ]]; then return 1; fi; builtin command "$@"; }; carpoolEnable; echo "rc=$?"' 2>&1)
assert_contains "${_out}" "缺少 flock 命令" "开启（没有 flock）：拒绝"
jq -n '{inbounds: [{listen: "127.0.0.1", port: 31305, protocol: "vless", settings: {clients: [{id: "zz", email: "zed-VLESS_Reality_gRPC"}], decryption: "none"}}]}' \
    >"${CP_ROOT}/xray/conf/08_VLESS_vision_gRPC_inbounds.json"
_out=$(run_cp 'carpoolEnable; echo "rc=$?"' 2>&1)
assert_contains "${_out}" "rc=1" "开启（v1.0.x 留下的 gRPC 入站）：返回 1"
assert_contains "${_out}" "08_VLESS_vision_gRPC_inbounds.json" "开启（v1.0.x 留下的 gRPC 入站）：点名对账管不到的文件"
rm -f "${CP_ROOT}/xray/conf/08_VLESS_vision_gRPC_inbounds.json"
assert_equals "no" "$([[ -f "${CP_ROOT}/carpool/state.json" ]] && echo yes || echo no)" "开启（被拒 ×6）：仍没有 state"

# 再次开启：沿用上次的 members.json 与 apiPort，成员的用量从零重新记
cp_reset_tree
jq '.enabled = false | .members.alice.upBytes = 12345' "${CP_ROOT}/carpool/state.json" >"${CP_ROOT}/carpool/s.tmp" && mv "${CP_ROOT}/carpool/s.tmp" "${CP_ROOT}/carpool/state.json"
printf '%s\n' '{}' >"${CP_STATS}"
_out=$(run_cp 'carpoolEnable; echo "rc=$?"' 2>&1)
assert_contains "${_out}" "rc=0" "重开：返回 0"
assert_equals "true|0|23456" "$(cp_state '"\(.enabled)|\(.members.alice.upBytes)|\(.apiPort)"')" "重开：apiPort 沿用，成员的用量清零"
assert_contains "${_out}" "已用流量从零重新记" "重开：说一声用量从零重新记"
cp_reset_tree
jq '.enabled = false | .members.alice.upBytes = 12345 | .members.bob.downBytes = 6789 | .subscribeStale = 4' \
    "${CP_ROOT}/carpool/state.json" >"${CP_ROOT}/s.tmp" && mv "${CP_ROOT}/s.tmp" "${CP_ROOT}/carpool/state.json"
_cpLedger=$(jq -Sc . "${CP_ROOT}/carpool/state.json")
CP_ENV_RC=1 run_cp 'carpoolEnable' >/dev/null 2>&1
assert_equals "1|${_cpLedger}" "$?|$(jq -Sc . "${CP_ROOT}/carpool/state.json")" "重开：统计 API 没就绪时退回开启前的整份账本"
# 关之前已经超额停用的人：关着的那段没有计量，沿用旧用量的话跨过重置日又改了日子时一开就被停
cp_reset_tree
jq --argjson six $((6 * GiB)) '.enabled = false | .members.alice.status = "disabled" | .members.alice.reason = "quota" | .members.alice.upBytes = $six | .notified["warn:alice"] = true' \
    "${CP_ROOT}/carpool/state.json" >"${CP_ROOT}/carpool/s.tmp" && mv "${CP_ROOT}/carpool/s.tmp" "${CP_ROOT}/carpool/state.json"
printf '%s\n' '{}' >"${CP_STATS}"
run_cp 'carpoolEnable' >/dev/null 2>&1
assert_equals "true|active||0|null" "$(cp_state '"\(.enabled)|\(.members.alice.status)|\(.members.alice.reason)|\(.members.alice.upBytes)|\(.notified["warn:alice"])"')" \
    "重开（关之前 alice 超额停用）：用量清零、恢复使用，预警的去重键一起清掉"
assert_equals "no" "$([[ "${_out}" == *"已按现有账号生成"* ]] && echo yes || echo no)" "重开：已有 members.json 不再播种"
# 关着时在菜单里删了 bob（只改协议文件，state 还记着他的 UUID）：重开要列出来、在终端里逐项确认，不确认就不开
cp_reset_tree
jq '.enabled = false' "${CP_ROOT}/carpool/state.json" >"${CP_ROOT}/carpool/s.tmp" && mv "${CP_ROOT}/carpool/s.tmp" "${CP_ROOT}/carpool/state.json"
jq 'del(.inbounds[0].settings.clients[2])' "${CP_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json" >"${CP_ROOT}/t.json" && mv "${CP_ROOT}/t.json" "${CP_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json"
jq 'del(.inbounds[1].settings.clients[2])' "${CP_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json" >"${CP_ROOT}/t.json" && mv "${CP_ROOT}/t.json" "${CP_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json"
printf '%s\n' '{}' >"${CP_STATS}"
_out=$(run_cp 'stdinIsTty() { return 1; }; carpoolEnable; echo "rc=$?"' 2>&1 </dev/null)
assert_contains "${_out}" "rc=1" "重开（关着时删了 bob，非 tty）：返回 1"
assert_contains "${_out}" "bob 现在不在任何协议里" "重开（关着时删了 bob）：说出谁会被放回"
assert_contains "${_out}" "需要在终端里逐项确认" "重开（非 tty）：说明要交互"
assert_equals 'false|["zed","alice"]' "$(cp_state '.enabled')|$(cp_emails 02_VLESS_TCP_inbounds.json '.inbounds[0].settings.clients')" "重开（非 tty）：不开启，bob 不回来"
_out=$(printf 'n\n' | run_cp 'stdinIsTty() { return 0; }; carpoolEnable; echo "rc=$?"' 2>&1)
assert_contains "${_out}" "已取消" "重开（回答 n）：取消"
assert_equals 'false|["zed","alice"]' "$(cp_state '.enabled')|$(cp_emails 02_VLESS_TCP_inbounds.json '.inbounds[0].settings.clients')" "重开（回答 n）：不开启，bob 不回来"
_out=$(printf 'y\n' | run_cp 'stdinIsTty() { return 0; }; carpoolEnable; echo "rc=$?"' 2>&1)
assert_contains "${_out}" "rc=0" "重开（回答 y）：返回 0"
assert_equals "true|${CP_U2}" "$(cp_state '.enabled')|$(jq -r '.inbounds[0].settings.clients[] | select(.email | startswith("bob-")) | .id' "${CP_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json")" "重开（回答 y）：开启，bob 按原 UUID 放回"
# 放回 bob 之后订阅要跟着重建：关着时建的订阅里没有他
cp_reset_tree
jq '.enabled = false' "${CP_ROOT}/carpool/state.json" >"${CP_ROOT}/carpool/s.tmp" && mv "${CP_ROOT}/carpool/s.tmp" "${CP_ROOT}/carpool/state.json"
jq 'del(.inbounds[0].settings.clients[2])' "${CP_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json" >"${CP_ROOT}/t.json" && mv "${CP_ROOT}/t.json" "${CP_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json"
jq 'del(.inbounds[1].settings.clients[2])' "${CP_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json" >"${CP_ROOT}/t.json" && mv "${CP_ROOT}/t.json" "${CP_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json"
printf '%s\n' '{}' >"${CP_STATS}"
printf 'y\n' | CP_SUBPORT=12345 run_cp 'stdinIsTty() { return 0; }; carpoolEnable' >/dev/null 2>&1
assert_equals "true|1|null" "$(cp_state '.enabled')|$(cp_sub_calls)|$(cp_state '.subscribeStale')" "重开（放回 bob）：开启后的结算重建一次订阅，建完清掉标记"
# 首次开启、members.json 里预置了现有账号以外的 carol：对账把她放进入站，开启后的结算要给她建订阅
cp_reset_tree
rm -f "${CP_ROOT}/carpool/state.json"
printf '%s\n' '{"members": {"alice": {"quotaGiB": 5}, "bob": {}, "carol": {}}}' >"${CP_ROOT}/carpool/members.json"
printf '%s\n' '{}' >"${CP_STATS}"
_out=$(CP_SUBPORT=12345 run_cp 'carpoolEnable; echo "rc=$?"' 2>&1 </dev/null)
assert_equals 'rc=0|["zed","alice","bob","carol"]|1|null' "$(grep -o 'rc=[0-9]' <<<"${_out}")|$(cp_emails 02_VLESS_TCP_inbounds.json '.inbounds[0].settings.clients')|$(cp_sub_calls)|$(cp_state '.subscribeStale')" \
    "首次开启（文件里预置了新成员 carol）：carol 进入站，开启后的结算重建一次订阅、清掉标记"
# 待重建标记首开与重开都只加一次：订阅没建全时它留着，值是 1
cp_reset_tree
rm -f "${CP_ROOT}/carpool/state.json"
printf '%s\n' '{}' >"${CP_STATS}"
CP_SUBPORT=12345 run_cp 'subscribe() { echo "subscribe $*" >>"${CP_CALLS}"; return 1; }; carpoolEnable' >/dev/null 2>&1 </dev/null
assert_equals "1|1" "$(cp_sub_calls)|$(cp_state '.subscribeStale')" "首次开启（订阅没建全）：重建过一次，标记留着、只加了一次"
cp_reset_tree
jq '.enabled = false' "${CP_ROOT}/carpool/state.json" >"${CP_ROOT}/carpool/s.tmp" && mv "${CP_ROOT}/carpool/s.tmp" "${CP_ROOT}/carpool/state.json"
printf '%s\n' '{}' >"${CP_STATS}"
CP_SUBPORT=12345 run_cp 'subscribe() { echo "subscribe $*" >>"${CP_CALLS}"; return 1; }; carpoolEnable' >/dev/null 2>&1 </dev/null
assert_equals "true|1|1" "$(cp_state '.enabled')|$(cp_sub_calls)|$(cp_state '.subscribeStale')" "重开（订阅没建全）：标记留着、只加了一次"
# 关着时给 bob 换了新 UUID：重开会改回 state 里的，同样要先说出来
cp_reset_tree
jq '.enabled = false' "${CP_ROOT}/carpool/state.json" >"${CP_ROOT}/carpool/s.tmp" && mv "${CP_ROOT}/carpool/s.tmp" "${CP_ROOT}/carpool/state.json"
jq '.inbounds[0].settings.clients[2].id = "99999999-9999-9999-9999-999999999999"' "${CP_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json" >"${CP_ROOT}/t.json" && mv "${CP_ROOT}/t.json" "${CP_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json"
jq '.inbounds[1].settings.clients[2].id = "99999999-9999-9999-9999-999999999999"' "${CP_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json" >"${CP_ROOT}/t.json" && mv "${CP_ROOT}/t.json" "${CP_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json"
_out=$(run_cp 'stdinIsTty() { return 1; }; carpoolEnable; echo "rc=$?"' 2>&1 </dev/null)
assert_contains "${_out}" "bob 现在的 UUID 是 99999999-9999-9999-9999-999999999999，开启会改回拼车记着的 ${CP_U2}" "重开（关着时换了 UUID）：说出新旧两个 UUID"
assert_equals "false" "$(cp_state '.enabled')" "重开（关着时换了 UUID，非 tty）：不开启"
# 关着时把 bob 从文件和协议里都删了：开启一次之后，第一段撞他的新成员照样要拒，否则他手里的旧订阅链接拉到新成员的凭据
cp_reset_tree
jq '.enabled = false' "${CP_ROOT}/carpool/state.json" >"${CP_ROOT}/carpool/s.tmp" && mv "${CP_ROOT}/carpool/s.tmp" "${CP_ROOT}/carpool/state.json"
jq 'del(.members.bob)' "${CP_ROOT}/carpool/members.json" >"${CP_ROOT}/t.json" && mv "${CP_ROOT}/t.json" "${CP_ROOT}/carpool/members.json"
jq 'del(.inbounds[0].settings.clients[2])' "${CP_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json" >"${CP_ROOT}/t.json" && mv "${CP_ROOT}/t.json" "${CP_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json"
jq 'del(.inbounds[1].settings.clients[2])' "${CP_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json" >"${CP_ROOT}/t.json" && mv "${CP_ROOT}/t.json" "${CP_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json"
printf '%s\n' '{}' >"${CP_STATS}"
_out=$(run_cp 'stdinIsTty() { return 1; }; carpoolEnable; echo "rc=$?"' 2>&1 </dev/null)
assert_contains "${_out}" "rc=0" "重开（关着时从文件和协议都删了 bob）：返回 0"
assert_equals '["bob"]' "$(cp_state '.retiredNames | tojson')" "重开（关着时删了 bob）：bob 记进 retiredNames"
jq '.members["bob-2"] = {}' "${CP_ROOT}/carpool/members.json" >"${CP_ROOT}/t.json" && mv "${CP_ROOT}/t.json" "${CP_ROOT}/carpool/members.json"
_out=$(run_cp 'stdinIsTty() { return 1; }; carpoolApply; echo "rc=$?"' 2>&1 </dev/null)
assert_contains "${_out}" "与已删除的成员 bob 名字的第一段相同" "重开之后再加 bob-2：拒绝，说明撞了已删成员"
assert_equals "null" "$(cp_state '.members["bob-2"] | tojson')" "重开之后再加 bob-2：没有写进 state"

# --- 关闭：只恢复超额停用者；事务失败不关闭 ---
cp_reset_tree
jq --argjson six $((6 * GiB)) '.members.alice.status = "disabled" | .members.alice.reason = "quota" | .members.alice.upBytes = $six' "${CP_ROOT}/carpool/state.json" >"${CP_ROOT}/carpool/s.tmp" && mv "${CP_ROOT}/carpool/s.tmp" "${CP_ROOT}/carpool/state.json"
jq 'del(.inbounds[0].settings.clients[1])' "${CP_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json" >"${CP_ROOT}/t.json" && mv "${CP_ROOT}/t.json" "${CP_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json"
jq 'del(.inbounds[1].settings.clients[1])' "${CP_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json" >"${CP_ROOT}/t.json" && mv "${CP_ROOT}/t.json" "${CP_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json"
printf '%s\n' '{}' >"${CP_STATS}"
run_cp 'ensureCarpoolXray' >/dev/null 2>&1
# 停在确认提示上的这段流量也要入账：答 y 之前换一份计数，等于开头那次采集之后又跑了 7 字节
_upBefore=$(cp_state '.members.bob.upBytes')
jq -n '{stat: [{name: "user>>>bob-VLESS_TCP/TLS_Vision>>>traffic>>>uplink", value: 100}]}' >"${CP_STATS}"
_savedState=$(cat "${CP_ROOT}/carpool/state.json")
printf 'y\n' | run_cp 'isYesInput() { jq -n "{stat: [{name: \"user>>>bob-VLESS_TCP/TLS_Vision>>>traffic>>>uplink\", value: 7}]}" >"${CP_STATS}"; [[ "$1" == y ]]; }; carpoolDisable' >/dev/null 2>&1
assert_equals "$((_upBefore + 107))" "$(cp_state '.members.bob.upBytes')" "关闭：停在提示上的流量也入账（翻 enabled 之前再采一次）"
printf '%s\n' "${_savedState}" >"${CP_ROOT}/carpool/state.json"
printf '%s\n' '{}' >"${CP_STATS}"
run_cp 'ensureCarpoolXray' >/dev/null 2>&1
_out=$(printf 'n\n' | run_cp 'carpoolDisable; echo "rc=$?"' 2>&1)
assert_contains "${_out}" "将恢复（因超额停用）: alice" "关闭：先列出将恢复的人"
assert_contains "${_out}" "已取消" "关闭：回答 n 取消"
assert_equals "true" "$(cp_state '.enabled')" "关闭（取消）：仍开着"
_out=$(printf 'y\n' | run_cp 'carpoolDisable; echo "rc=$?"' 2>&1)
assert_contains "${_out}" "rc=0" "关闭：返回 0"
assert_contains "${_out}" "拼车已关闭" "关闭：成功提示"
assert_equals "false|active|" "$(cp_state '"\(.enabled)|\(.members.alice.status)|\(.members.alice.reason)"')" "关闭：enabled=false，超额停用的 alice 恢复"
assert_equals '["zed","alice","bob"]' "$(cp_emails 02_VLESS_TCP_inbounds.json '.inbounds[0].settings.clients')" "关闭：alice 放回 02"
assert_equals "no" "$([[ -f "${CP_ROOT}/xray/conf/12_stats_api.json" ]] && echo yes || echo no)" "关闭：reload 的 start 钩子撤掉 12_stats_api.json"
assert_equals "0" "$(grep -c 'install.sh CarpoolTick' "${CP_TABLE}")" "关闭：cron 行删掉"
# CarpoolTick 是 crontab 唯一一行时（一键 Reality 没有 RenewTLS），grep -v 空输出返回 1，在 install.sh 的 pipefail 下不能报成清理失败
printf '%s\n' "*/5 * * * * PROXY_AGENT_DIR=${CP_ROOT} /bin/bash ${CP_ROOT}/install.sh CarpoolTick >> /dev/null 2>&1" >"${CP_TABLE}"
_out=$(run_cp 'set -o pipefail; carpoolRemoveCron; echo "rc=$?"' 2>&1)
assert_equals "no|0" "$([[ "${_out}" == *"清理 crontab 失败"* ]] && echo yes || echo no)|$(grep -c 'CarpoolTick' "${CP_TABLE}")" "关闭（cron 里只有 CarpoolTick）：删掉且不报失败"
assert_equals "$((6 * GiB))" "$(cp_state '.members.alice.upBytes')" "关闭：计数不清零"
# 到期停用者默认保持，回答第二问 y 才一并恢复
cp_reset_tree
jq '.members.alice.status = "disabled" | .members.alice.reason = "expired" | .members.alice.expire = "2020-01-01"' "${CP_ROOT}/carpool/state.json" >"${CP_ROOT}/carpool/s.tmp" && mv "${CP_ROOT}/carpool/s.tmp" "${CP_ROOT}/carpool/state.json"
jq 'del(.inbounds[0].settings.clients[1])' "${CP_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json" >"${CP_ROOT}/t.json" && mv "${CP_ROOT}/t.json" "${CP_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json"
jq 'del(.inbounds[1].settings.clients[1])' "${CP_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json" >"${CP_ROOT}/t.json" && mv "${CP_ROOT}/t.json" "${CP_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json"
printf '%s\n' '{}' >"${CP_STATS}"
_out=$(printf 'y\nn\n' | run_cp 'carpoolDisable; echo "rc=$?"' 2>&1)
assert_contains "${_out}" "保持停用（已到期 / 车主停用）: alice" "关闭（到期者）：列在保持停用组"
assert_equals "false|disabled|expired" "$(cp_state '"\(.enabled)|\(.members.alice.status)|\(.members.alice.reason)"')" "关闭（到期者）：默认保持停用"
assert_equals '["zed","bob"]' "$(cp_emails 02_VLESS_TCP_inbounds.json '.inbounds[0].settings.clients')" "关闭（到期者）：不放回"
assert_equals "yes" "$([[ -s "${CP_ROOT}/subscribe/default/${CP_ALICE_MD5}" ]] && echo yes || echo no)" "关闭（到期者）：占位保留"
cp_reset_tree
jq '.members.alice.status = "disabled" | .members.alice.reason = "expired" | .members.alice.expire = "2020-01-01"' "${CP_ROOT}/carpool/state.json" >"${CP_ROOT}/carpool/s.tmp" && mv "${CP_ROOT}/carpool/s.tmp" "${CP_ROOT}/carpool/state.json"
jq 'del(.inbounds[0].settings.clients[1])' "${CP_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json" >"${CP_ROOT}/t.json" && mv "${CP_ROOT}/t.json" "${CP_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json"
jq 'del(.inbounds[1].settings.clients[1])' "${CP_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json" >"${CP_ROOT}/t.json" && mv "${CP_ROOT}/t.json" "${CP_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json"
_out=$(printf 'y\ny\n' | run_cp 'carpoolDisable; echo "rc=$?"' 2>&1)
assert_equals "false|active" "$(cp_state '"\(.enabled)|\(.members.alice.status)"')" "关闭（一并恢复）：到期者也放回"
assert_equals '["zed","alice","bob"]' "$(cp_emails 02_VLESS_TCP_inbounds.json '.inbounds[0].settings.clients')" "关闭（一并恢复）：alice 回到 02"
# 事务失败整体不关闭
cp_reset_tree
jq --argjson six $((6 * GiB)) '.members.alice.status = "disabled" | .members.alice.reason = "quota" | .members.alice.upBytes = $six' "${CP_ROOT}/carpool/state.json" >"${CP_ROOT}/carpool/s.tmp" && mv "${CP_ROOT}/carpool/s.tmp" "${CP_ROOT}/carpool/state.json"
jq 'del(.inbounds[0].settings.clients[1])' "${CP_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json" >"${CP_ROOT}/t.json" && mv "${CP_ROOT}/t.json" "${CP_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json"
jq 'del(.inbounds[1].settings.clients[1])' "${CP_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json" >"${CP_ROOT}/t.json" && mv "${CP_ROOT}/t.json" "${CP_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json"
_out=$(printf 'y\n' | XRAY_TEST_RC=1 run_cp 'carpoolDisable; echo "rc=$?"' 2>&1)
assert_contains "${_out}" "rc=1" "关闭（事务失败）：返回 1"
assert_contains "${_out}" "拼车保持开启" "关闭（事务失败）：说明仍在运行"
assert_equals "true" "$(cp_state '.enabled')" "关闭（事务失败）：仍开着"
assert_equals '["zed","bob"]' "$(cp_emails 02_VLESS_TCP_inbounds.json '.inbounds[0].settings.clients')" "关闭（事务失败）：协议文件回滚"
# 关闭时订阅没建全：关掉之后没有 tick 再补，关闭照样做完，当场说出来并指到手动重建的入口
cp_restore_setup
_out=$(printf 'y\n' | CP_SUBPORT=12345 run_cp 'subscribe() { echo "subscribe $*" >>"${CP_CALLS}"; return 1; }; carpoolDisable; echo "rc=$?"' 2>&1)
assert_equals "rc=0|false|active|1|1" "$(grep -o 'rc=[0-9]' <<<"${_out}")|$(cp_state '"\(.enabled)|\(.members.alice.status)"')|$(cp_sub_calls)|$(grep -c '拼车已关闭' <<<"${_out}")" \
    "关闭（订阅没建全）：关闭照样做完"
assert_contains "${_out}" "订阅没能重建完，恢复的人拿到的可能还是停用时的占位节点；走 7 → 4 → 1 手动重建一次" "关闭（订阅没建全）：黄字说出来，指到手动重建的入口"
assert_equals "1" "$(grep -c '订阅没能重建完' <<<"${_out}")" "关闭（订阅没建全）：只说这一句，静默重建自己的那句提示不再重复"
cp_restore_setup
_out=$(printf 'y\n' | CP_SUBPORT=12345 run_cp 'subscribe() { exit 1; }; carpoolDisable; echo "rc=$?"' 2>&1)
assert_equals "rc=0|false|1" "$(grep -o 'rc=[0-9]' <<<"${_out}")|$(cp_state '.enabled')|$(grep -c '订阅没能重建完' <<<"${_out}")" \
    "关闭（重建时 subscribe 把进程带走）：只带走子 shell，关闭做完并提示"
cp_restore_setup
_out=$(printf 'y\n' | CP_SUBPORT=12345 run_cp 'carpoolDisable; echo "rc=$?"' 2>&1)
assert_equals "rc=0|1|0" "$(grep -o 'rc=[0-9]' <<<"${_out}")|$(cp_sub_calls)|$(grep -c '订阅没能重建完' <<<"${_out}")" "关闭（订阅建成）：重建一次，不提示"
_out=$(run_cp 'carpoolDisable; echo "rc=$?"' 2>&1 </dev/null)
cp_reset_tree
jq '.enabled = false' "${CP_ROOT}/carpool/state.json" >"${CP_ROOT}/carpool/s.tmp" && mv "${CP_ROOT}/carpool/s.tmp" "${CP_ROOT}/carpool/state.json"
_out=$(run_cp 'carpoolDisable; echo "rc=$?"' 2>&1 </dev/null)
assert_contains "${_out}" "拼车未开启" "关闭（没开）：提示"

# --- 应用配置文件 ---
cp_reset_tree
printf '%s\n' '{"members": {"alice": {"quotaGiB": 5}, "bob": {}, "carol": {"quotaGiB": 1, "protocols": [0, 7]}}}' >"${CP_ROOT}/carpool/members.json"
printf '%s\n' '{}' >"${CP_STATS}"
_out=$(CP_SUBPORT=12345 run_cp 'carpoolApply; echo "rc=$?"' 2>&1 </dev/null)
assert_contains "${_out}" "rc=0" "应用（新增）：返回 0"
assert_contains "${_out}" "新增成员 carol" "应用（新增）：显示差异"
assert_contains "${_out}" "配置已应用" "应用（新增）：成功提示"
assert_equals "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa|active|${GiB}" "$(cp_state '.members.carol | "\(.uuid)|\(.status)|\(.quotaBytes)"')" "应用（新增）：新成员生成 uuid、active、限额按文件"
assert_equals '["zed","alice","bob","carol"]' "$(cp_emails 02_VLESS_TCP_inbounds.json '.inbounds[0].settings.clients')" "应用（新增）：carol 进 02"
assert_equals "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa" "$(jq -r '.inbounds[1].settings.clients[3].id' "${CP_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json")" "应用（新增）：07 里的 carol 用的是生成的 uuid"
assert_equals "1" "$(grep -c '^subscribe false true$' "${CP_CALLS}")" "应用（新增）：重建订阅"
_out=$(run_cp 'carpoolApply; echo "rc=$?"' 2>&1 </dev/null)
assert_contains "${_out}" "配置文件没有改动" "应用（无改动）：提示"
_cpFile=$(cat "${CP_ROOT}/carpool/members.json")
jq '.notify.warnPercent = 60' <<<"${_cpFile}" >"${CP_ROOT}/carpool/members.json"
_out=$(run_cp 'carpoolApply; echo "rc=$?"' 2>&1 </dev/null)
assert_contains "${_out}" "设置 notify.warnPercent：80 → 60" "应用（只改通知设置）：列进差异，不再说没有改动"
assert_equals "60" "$(cp_state '.notify.warnPercent')" "应用（只改通知设置）：当场写进 state，不等 tick"
printf '%s\n' "${_cpFile}" >"${CP_ROOT}/carpool/members.json"
run_cp 'carpoolApply' >/dev/null 2>&1 </dev/null
# 子集里点了本机没装的协议（装着的是 0 和 7）：不算错，照常应用并提示一句；之后的 tick 也不把整份文件判成无效
jq '.members.carol.protocols = [0, 7, 12]' <<<"${_cpFile}" >"${CP_ROOT}/carpool/members.json"
_out=$(run_cp 'carpoolApply; echo "rc=$?"' 2>&1 </dev/null)
assert_contains "${_out}" "rc=0" "应用（子集里有没装的协议）：返回 0"
assert_contains "${_out}" "成员 carol 的协议 12 本机还没装，装上之后才对他生效" "应用（子集里有没装的协议）：提示一句"
assert_equals "[0,7,12]" "$(cp_state '.members.carol.protocols | tojson')" "应用（子集里有没装的协议）：子集原样记进 state，装上之后对账就把他放进去"
_out=$(run_cp 'carpoolTick; echo "rc=$?"' 2>&1)
assert_equals "rc=0|0" "$(grep -o 'rc=[0-9]*' <<<"${_out}")|$(grep -c '校验未通过' <<<"${_out}")" "tick（子集里有没装的协议）：文件照样有效"
printf '%s\n' "${_cpFile}" >"${CP_ROOT}/carpool/members.json"
run_cp 'carpoolApply' >/dev/null 2>&1 </dev/null
# 删除成员在非 tty 下拒绝，文件不动
printf '%s\n' '{"members": {"alice": {"quotaGiB": 5}, "carol": {"quotaGiB": 1, "protocols": [0, 7]}}}' >"${CP_ROOT}/carpool/members.json"
_before02=$(cat "${CP_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json")
_out=$(run_cp 'carpoolApply; echo "rc=$?"' 2>&1 </dev/null)
assert_contains "${_out}" "rc=1" "应用（非 tty 删人）：返回 1"
assert_contains "${_out}" "删除成员 bob" "应用（非 tty 删人）：先显示差异"
assert_contains "${_out}" "需要在终端里逐项确认" "应用（非 tty 删人）：说明要交互"
assert_equals "${_before02}" "$(cat "${CP_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json")" "应用（非 tty 删人）：协议文件不动"
assert_equals "true" "$(cp_state '.members | has("bob")')" "应用（非 tty 删人）：state 不动"
# 在终端里确认删人：账号从每个协议文件删掉（不是变成「不归拼车管的账号」留下），state 忘掉他
: >"${CP_CALLS}"
_out=$(printf 'y\n' | CP_SUBPORT=12345 run_cp 'stdinIsTty() { return 0; }; carpoolApply; echo "rc=$?"' 2>&1)
assert_contains "${_out}" "rc=0" "应用（确认删人）：返回 0"
assert_equals '["zed","alice","carol"]' "$(cp_emails 02_VLESS_TCP_inbounds.json '.inbounds[0].settings.clients')" "应用（确认删人）：bob 从 02 删掉，zed 不动"
assert_equals '["zed","alice","carol"]' "$(cp_emails 07_VLESS_vision_reality_inbounds.json '.inbounds[1].settings.clients')" "应用（确认删人）：bob 从 07 删掉"
assert_equals "false|[\"bob\"]" "$(cp_state '"\(.members | has("bob"))|\(.removing | tojson)"')" "应用（确认删人）：成员表里没有 bob，待删记到 removing"
assert_equals "1" "$(grep -c '^reloadCore$' "${CP_CALLS}")" "应用（确认删人）：重载一次"
printf '%s\n' '{}' >"${CP_STATS}"
run_cp 'carpoolTick' >/dev/null 2>&1
assert_equals "null" "$(cp_state '.removing')" "应用（确认删人）：inbound 里已经没有他，下个 tick 清掉 removing"
assert_equals '["bob"]' "$(cp_state '.retiredNames | tojson')" "应用（确认删人）：bob 记进 retiredNames，清掉 removing 后也留着"
# 之后另一次应用加 bob-2：订阅文件按第一段定位，bob 手里的旧链接会拉到 bob-2 的凭据，要拒绝
jq '.members["bob-2"] = {}' "${CP_ROOT}/carpool/members.json" >"${CP_ROOT}/m.tmp" && mv "${CP_ROOT}/m.tmp" "${CP_ROOT}/carpool/members.json"
_out=$(run_cp 'carpoolApply; echo "rc=$?"' 2>&1 </dev/null)
assert_contains "${_out}" "rc=1" "应用（复用已删成员的第一段）：返回 1"
assert_contains "${_out}" "成员 bob-2 与已删除的成员 bob 名字的第一段相同" "应用（复用已删成员的第一段）：说明撞上了谁"
assert_equals "false" "$(cp_state '.members | has("bob-2")')" "应用（复用已删成员的第一段）：state 不动"
# 新成员 dave 的协议数组缺了装着的 0：终端上问一次，答 y 补进文件、照常应用；答 n、不在终端、文件还有别的错，都照旧报错、文件不动
cp_reset_tree
jq '.members.dave = {protocols: [7]}' "${CP_ROOT}/carpool/members.json" >"${CP_ROOT}/m.tmp" && mv "${CP_ROOT}/m.tmp" "${CP_ROOT}/carpool/members.json"
_cpBefore=$(cat "${CP_ROOT}/carpool/members.json")
printf '%s\n' '{}' >"${CP_STATS}"
_out=$(printf 'n\n' | run_cp 'stdinIsTty() { return 0; }; carpoolApply; echo "rc=$?"' 2>&1)
assert_equals "rc=1|1|${_cpBefore}" "$(grep -o 'rc=[0-9]' <<<"${_out}")|$(grep -c '校验未通过' <<<"${_out}")|$(cat "${CP_ROOT}/carpool/members.json")" \
    "应用（dave 缺了装着的 0，答 n）：文件不动，照旧报校验未通过"
_out=$(printf 'y\n' | run_cp 'stdinIsTty() { return 1; }; carpoolApply; echo "rc=$?"' 2>&1)
assert_equals "rc=1|1|${_cpBefore}" "$(grep -o 'rc=[0-9]' <<<"${_out}")|$(grep -c '校验未通过' <<<"${_out}")|$(cat "${CP_ROOT}/carpool/members.json")" \
    "应用（dave 缺了装着的 0，不在终端）：不问，照旧报错"
jq '.members.alice.quotaGiB = -1' <<<"${_cpBefore}" >"${CP_ROOT}/carpool/members.json"
_cpBad=$(cat "${CP_ROOT}/carpool/members.json")
_out=$(printf 'y\n' | run_cp 'stdinIsTty() { return 0; }; carpoolApply; echo "rc=$?"' 2>&1)
assert_equals "rc=1|0|${_cpBad}" "$(grep -o 'rc=[0-9]' <<<"${_out}")|$(grep -c -- '---> 成员 dave 的 protocols 必须包含' <<<"${_out}")|$(cat "${CP_ROOT}/carpool/members.json")" \
    "应用（dave 缺了 0，alice 的额度也写错了）：不问不补，照旧报错"
printf '%s\n' "${_cpBefore}" >"${CP_ROOT}/carpool/members.json"
_out=$(printf 'y\n' | run_cp 'stdinIsTty() { return 0; }; carpoolApply; echo "rc=$?"' 2>&1)
assert_equals "1" "$(grep -c -- '---> 成员 dave 的 protocols 必须包含已安装的协议 0' <<<"${_out}")" "应用（dave 缺了装着的 0）：问之前先列出谁缺哪个"
assert_equals "rc=0|[0,7]|[0,7]|[\"zed\",\"alice\",\"bob\",\"dave\"]" \
    "$(grep -o 'rc=[0-9]' <<<"${_out}")|$(jq -c '.members.dave.protocols' "${CP_ROOT}/carpool/members.json")|$(cp_state '.members.dave.protocols | tojson')|$(cp_emails 02_VLESS_TCP_inbounds.json '.inbounds[0].settings.clients')" \
    "应用（dave 缺了装着的 0，答 y）：补进文件，照常应用，dave 进了 0 的入站"

# 删人时对账失败：removing 留着，下个 tick 重试删掉
cp_reset_tree
printf '%s\n' '{"members": {"alice": {"quotaGiB": 5}}}' >"${CP_ROOT}/carpool/members.json"
printf 'y\n' | XRAY_TEST_RC=1 run_cp 'stdinIsTty() { return 0; }; carpoolApply' >/dev/null 2>&1
assert_equals '["zed","alice","bob"]|["bob"]' "$(cp_emails 02_VLESS_TCP_inbounds.json '.inbounds[0].settings.clients')|$(cp_state '.removing | tojson')" "应用（删人时事务失败）：协议文件不动，removing 留着"
printf '%s\n' '{}' >"${CP_STATS}"
run_cp 'carpoolTick' >/dev/null 2>&1
assert_equals '["zed","alice"]' "$(cp_emails 02_VLESS_TCP_inbounds.json '.inbounds[0].settings.clients')" "应用（删人时事务失败）：下个 tick 补删"
run_cp 'carpoolTick' >/dev/null 2>&1
assert_equals "null" "$(cp_state '.removing')" "应用（删人时事务失败）：删干净后 removing 清掉"
printf '%s\n' '{"members": {"alice": {"quotaGiB": 5}, "bob": {}}}' >"${CP_ROOT}/carpool/members.json"
_out=$(CP_SUBPORT=12345 run_cp 'carpoolApply; echo "rc=$?"' 2>&1 </dev/null)
assert_equals '["zed","alice","bob"]' "$(cp_emails 02_VLESS_TCP_inbounds.json '.inbounds[0].settings.clients')" "应用（删了再加回）：bob 作为新成员回来"
cp_reset_tree
printf '%s\n' '{"members": {"alice": {"quotaGiB": 5}, "bob": {}, "carol": {"quotaGiB": 1, "protocols": [0, 7]}}}' >"${CP_ROOT}/carpool/members.json"
run_cp 'carpoolApply' >/dev/null 2>&1 </dev/null
# 文件无效
printf '%s\n' '{"members": {"alice": {"quotaGiB": -1}}}' >"${CP_ROOT}/carpool/members.json"
_out=$(run_cp 'carpoolApply; echo "rc=$?"' 2>&1 </dev/null)
assert_contains "${_out}" "rc=1" "应用（文件无效）：返回 1"
assert_contains "${_out}" "quotaGiB 必须是非负整数" "应用（文件无效）：列出原因"
# 即时字段改动：无需确认
printf '%s\n' '{"resetDay": 20, "members": {"alice": {"quotaGiB": 50, "expire": "2099-12-31"}, "bob": {}, "carol": {"quotaGiB": 1, "protocols": [0, 7]}}}' >"${CP_ROOT}/carpool/members.json"
_out=$(run_cp 'carpoolApply; echo "rc=$?"' 2>&1 </dev/null)
assert_contains "${_out}" "rc=0" "应用（改配额）：返回 0"
assert_contains "${_out}" "alice 的配额 5 GiB → 50 GiB" "应用（改配额）：差异文案"
assert_equals "$((50 * GiB))|2099-12-31|20" "$(cp_state '"\(.members.alice.quotaBytes)|\(.members.alice.expire)|\(.resetDay)"')" "应用（改配额）：state 同步"
_out=$(run_cp 'jq ".enabled = false" "${CARPOOL_STATE_FILE}" > "${CARPOOL_STATE_FILE}.t" && mv "${CARPOOL_STATE_FILE}.t" "${CARPOOL_STATE_FILE}"; carpoolApply; echo "rc=$?"' 2>&1 </dev/null)
assert_contains "${_out}" "拼车未开启" "应用（没开）：提示"
cp_reset_tree
for _d in default clashMeta clashMetaProfiles sing-box sing-box_profiles carpool; do mkdir -p "${CP_ROOT}/subscribe/${_d}"; echo x >"${CP_ROOT}/subscribe/${_d}/${CP_ALICE_MD5}"; done
run_cp 'removeSubscriptionFiles alice' >/dev/null 2>&1
assert_equals "${CP_ROOT}/subscribe/carpool/${CP_ALICE_MD5}" "$(ls "${CP_ROOT}"/subscribe/*/"${CP_ALICE_MD5}" 2>/dev/null)" "removeSubscriptionFiles：五个订阅目录都删，页面目录不归它管"

# --- 清零 ---
cp_reset_tree
jq --argjson six $((6 * GiB)) '.members.alice.status = "disabled" | .members.alice.reason = "quota" | .members.alice.upBytes = $six | .notified = {"warn:alice": true}' "${CP_ROOT}/carpool/state.json" >"${CP_ROOT}/carpool/s.tmp" && mv "${CP_ROOT}/carpool/s.tmp" "${CP_ROOT}/carpool/state.json"
jq 'del(.inbounds[0].settings.clients[1])' "${CP_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json" >"${CP_ROOT}/t.json" && mv "${CP_ROOT}/t.json" "${CP_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json"
jq 'del(.inbounds[1].settings.clients[1])' "${CP_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json" >"${CP_ROOT}/t.json" && mv "${CP_ROOT}/t.json" "${CP_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json"
printf '%s\n' '{}' >"${CP_STATS}"
_out=$(run_cp 'carpoolResetUsage nobody; echo "rc=$?"' 2>&1 </dev/null)
assert_contains "${_out}" "nobody 不是拼车成员" "清零：不是成员时拒绝"
_out=$(printf 'n\n' | run_cp 'carpoolResetUsage alice; echo "rc=$?"' 2>&1)
assert_equals "rc=0|$((6 * GiB))|disabled" "$(grep -o 'rc=[0-9]' <<<"${_out}")|$(cp_state '"\(.members.alice.upBytes)|\(.members.alice.status)"')" "清零（单人，答 n）：先确认，不清"
_out=$(printf 'y\n' | run_cp 'carpoolResetUsage alice; echo "rc=$?"' 2>&1)
assert_contains "${_out}" "rc=0" "清零（单人）：返回 0"
assert_equals "0|active||{}" "$(cp_state '"\(.members.alice.upBytes)|\(.members.alice.status)|\(.members.alice.reason)|\(.notified | tojson)"')" "清零（单人）：用量归零、恢复、预警键清掉"
assert_equals '["zed","alice","bob"]' "$(cp_emails 02_VLESS_TCP_inbounds.json '.inbounds[0].settings.clients')" "清零（单人）：alice 放回协议文件"
# Xray 里还有上次 tick 之后没采的计数：先收进旧账再清，下一个 tick 不把它算进清零后的新账，别人的那段照常入账
cp_reset_tree
cp_counter_stub
jq '.members.alice.upBytes = 1000 | .members.bob.upBytes = 500' "${CP_ROOT}/carpool/state.json" >"${CP_ROOT}/carpool/s.tmp" && mv "${CP_ROOT}/carpool/s.tmp" "${CP_ROOT}/carpool/state.json"
cp_traffic alice 300
cp_traffic bob 200
_out=$(printf 'y\n' | run_cp 'carpoolResetUsage alice; echo "rc=$?"' 2>&1)
assert_equals "rc=0|0|700" "$(grep -o 'rc=[0-9]' <<<"${_out}")|$(cp_state '"\(.members.alice.upBytes)|\(.members.bob.upBytes)"')" "清零（Xray 里有没采的计数）：alice 归零，bob 的那段照常入账"
run_cp 'carpoolTick' >/dev/null 2>&1
assert_equals "0|700" "$(cp_state '"\(.members.alice.upBytes)|\(.members.bob.upBytes)"')" "清零之后的下一个 tick：清零前那段不算进 alice 的新账"
cp_traffic alice 30
run_cp 'carpoolTick' >/dev/null 2>&1
assert_equals "30" "$(cp_state '.members.alice.upBytes')" "清零之后的新流量照常记"
# 采不到（Xray 在跑、统计接口不通）照样清零，但要说出来；Xray 没在跑就不用采，也不提示
rm -f "${CP_STATS}"
_out=$(printf 'y\n' | run_cp 'carpoolResetUsage alice; echo "rc=$?"' 2>&1)
assert_contains "${_out}" "清零前没能采到 Xray 里还没统计的流量，这一段可能会算进清零后的用量" "清零（统计接口不通）：黄字说明"
assert_equals "rc=0|0" "$(grep -o 'rc=[0-9]' <<<"${_out}")|$(cp_state '.members.alice.upBytes')" "清零（统计接口不通）：照样清零"
_out=$(printf 'y\n' | run_cp 'pgrep() { :; }; carpoolResetUsage alice; echo "rc=$?"' 2>&1)
assert_equals "rc=0|0" "$(grep -o 'rc=[0-9]' <<<"${_out}")|$(grep -c '清零前没能采到' <<<"${_out}")" "清零（Xray 没在跑）：不采、不提示"

# --- 添加用户：拼车开着时按成员加 ---
cp_reset_tree
_out=$(run_cp 'carpoolMemberAdd() { echo MEMBER-ADD; }; read() { echo READ-CALLED; }; addUser' 2>&1 </dev/null)
assert_equals "1|1|0|0" "$(grep -c '新用户按拼车成员加' <<<"${_out}")|$(grep -c '^MEMBER-ADD$' <<<"${_out}")|$(grep -c 'READ-CALLED' <<<"${_out}")|$(grep -c '^MENU' <<<"${_out}")" \
    "添加用户：拼车开着时说明一句、转到加成员，不走手动加的交互，也不再自己回账号菜单"
jq '.enabled = false' "${CP_ROOT}/carpool/state.json" >"${CP_ROOT}/carpool/s.tmp" && mv "${CP_ROOT}/carpool/s.tmp" "${CP_ROOT}/carpool/state.json"
_out=$(run_cp 'read() { echo READ-CALLED; userNum=0; }; addUser; echo "rc=$?"' 2>&1 </dev/null)
assert_equals "1|rc=1" "$(grep -c 'READ-CALLED' <<<"${_out}")|$(grep -o 'rc=[0-9]' <<<"${_out}")" "添加用户：拼车关着时照常问个数，个数不对返回 1、不退出脚本"
# --- 成员管理菜单：未入账的编辑撤回，已经入账的由 tick 对账 ---
cp_members() { jq -c "$1" "${CP_ROOT}/carpool/members.json"; }
cp_days_later() { jq -rn --arg d "$(date +%F)" --argjson n "$1" '($d + "T00:00:00Z" | fromdateiso8601) + $n * 86400 | strftime("%Y-%m-%d")'; }
cp_reset_tree
_out=$(printf 'carol\n10\n\n+30\n\n' | CP_SUBPORT=12345 run_cp 'carpoolMemberAdd; echo "rc=$?"' 2>&1)
assert_contains "${_out}" "rc=0" "成员管理（加成员）：返回 0"
assert_equals "{\"quotaGiB\":10,\"expire\":\"$(cp_days_later 30)\",\"protocols\":\"all\",\"resetDay\":$((10#$(date +%d)))}" "$(cp_members '.members.carol')" \
    "成员管理（加成员）：写进 members.json，重置日回车取今天，+30 从今天算，回车是全部协议"
assert_equals "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa|active|$((10 * GiB))|$(date +%F)" "$(cp_state '"\(.members.carol.uuid)|\(.members.carol.status)|\(.members.carol.quotaBytes)|\(.members.carol.period)"')" \
    "成员管理（加成员）：应用后 state 里有他，UUID 当场生成，他的周期从今天起"
assert_equals '["zed","alice","bob","carol"]' "$(cp_emails 02_VLESS_TCP_inbounds.json '.inbounds[0].settings.clients')" "成员管理（加成员）：进了协议文件"
assert_equals "1" "$(grep -cE 'carol 的订阅地址：https://example\.com:12345/s/[0-9a-f]{32}' <<<"${_out}")" "成员管理（加成员）：打印他的通用订阅地址"
assert_equals "null" "$(cp_members '.members.carol.uuid')" "成员管理（加成员）：文件里不留 UUID"
cp_ask_stub='carpoolAsk() { echo "ASK[$1] $2"; return 2; }; '
assert_contains "$(printf 'dora\n' | run_cp "${cp_ask_stub}"'carpoolMemberAdd' 2>&1)" "ASK[resetday] 每月几号重置流量，1–31，没有那一天的月份在月末（0 = 跟全局的 1 号，回车 = 今天 $((10#$(date +%d))) 号）" \
    "成员管理（加成员）：重置日的提示写明全局是几号、回车取今天（read -p 不在终端上不打提示，桩掉 carpoolAsk 看它）"

cp_reset_tree
_cpBefore=$(cat "${CP_ROOT}/carpool/members.json")
_out=$(printf 'bad name\nalice\n\n' | run_cp 'carpoolMemberAdd; echo "rc=$?"' 2>&1)
assert_equals "1|1|1" "$(grep -c '名字要以字母或数字开头' <<<"${_out}")|$(grep -c '已经有成员 alice' <<<"${_out}")|$(grep -c '已取消' <<<"${_out}")" \
    "成员管理（加成员）：名字不合法、已存在都重问，回车取消"
assert_equals "${_cpBefore}" "$(cat "${CP_ROOT}/carpool/members.json")" "成员管理（加成员，取消）：文件不动"

_out=$(printf 'erin\n\n32\n0\n\n\n' | run_cp 'carpoolMemberAdd; echo "rc=$?"' 2>&1)
assert_equals "rc=0|1|{\"quotaGiB\":0,\"expire\":\"\",\"protocols\":\"all\"}|null|null" \
    "$(grep -o 'rc=[0-9]' <<<"${_out}")|$(grep -c '重置日要填 0–31 的整数' <<<"${_out}")|$(cp_members '.members.erin')|$(cp_state '"\(.members.erin.resetDay)"')|$(cp_state '"\(.members.erin.period)"')" \
    "成员管理（加成员）：重置日 32 重问，0 跟全局，文件与 state 都不写 resetDay"
cp_reset_tree
_cpBefore=$(cat "${CP_ROOT}/carpool/members.json")
jq '.retiredNames = ["dave"]' "${CP_ROOT}/carpool/state.json" >"${CP_ROOT}/carpool/s.tmp" && mv "${CP_ROOT}/carpool/s.tmp" "${CP_ROOT}/carpool/state.json"
_out=$(printf 'dave-x\n\n\n\n\n' | run_cp 'carpoolMemberAdd; echo "rc=$?"' 2>&1)
assert_contains "${_out}" "rc=1" "成员管理（加成员，撞上已删成员的订阅键）：返回 1"
assert_contains "${_out}" "已改回原样" "成员管理（加成员，校验不过）：说明文件已改回"
assert_equals "${_cpBefore}" "$(cat "${CP_ROOT}/carpool/members.json")" "成员管理（加成员，校验不过）：members.json 逐字改回"

cp_reset_tree
_out=$(printf 'carol\n10\n\n\n\n' | XRAY_TEST_RC=1 CP_SUBPORT=12345 run_cp 'carpoolMemberAdd; echo "rc=$?"' 2>&1)
assert_equals "rc=1|0" "$(grep -o 'rc=[0-9]' <<<"${_out}")|$(grep -c 'carol 的订阅地址' <<<"${_out}")" "成员管理（Xray 拒绝入站）：返回 1，不发订阅地址"
assert_contains "${_out}" "定时任务会按已保存的账本重试" "成员管理（Xray 拒绝入站）：说明定时重试"
assert_equals 'true|true|["zed","alice","bob"]' \
    "$(cp_members '.members | has("carol")')|$(cp_state '.members | has("carol")')|$(cp_emails 02_VLESS_TCP_inbounds.json '.inbounds[0].settings.clients')" \
    "成员管理（Xray 拒绝入站）：保留成员文件和账本，入站保留原账号"
run_cp 'carpoolTick' >/dev/null 2>&1
assert_equals '["zed","alice","bob","carol"]' "$(cp_emails 02_VLESS_TCP_inbounds.json '.inbounds[0].settings.clients')" \
    "成员管理（Xray 恢复）：下一次 tick 将已入账的成员加进入站"

cp_reset_tree
_out=$(run_cp 'carpoolMemberEdit renew nobody; echo "rc=$?"' 2>&1 </dev/null)
assert_equals "1|rc=1" "$(grep -c 'nobody 不是拼车成员' <<<"${_out}")|$(grep -o 'rc=[0-9]' <<<"${_out}")" "成员管理：不是成员的名字直接拒绝"
printf '+30\n' | run_cp 'carpoolMemberEdit renew alice' >/dev/null 2>&1
assert_equals "$(cp_days_later 30)|$(cp_days_later 30)" "$(cp_members '.members.alice.expire' | tr -d '"')|$(cp_state '.members.alice.expire')" "成员管理（续期）：不限期的从今天算，文件与 state 都改"
printf '+5\n' | run_cp 'carpoolMemberEdit renew alice' >/dev/null 2>&1
assert_equals "$(cp_days_later 35)" "$(cp_state '.members.alice.expire')" "成员管理（续期）：没过期的从原到期日往后加"
printf '20\n' | run_cp 'carpoolMemberEdit quota bob' >/dev/null 2>&1
assert_equals "20|$((20 * GiB))" "$(cp_members '.members.bob.quotaGiB')|$(cp_state '.members.bob.quotaBytes')" "成员管理（改额度）：文件与 state 都改"
: >"${CP_CALLS}"
printf '0, 7\n' | CP_SUBPORT=12345 run_cp 'carpoolMemberEdit protocols alice' >/dev/null 2>&1
assert_equals "1" "$(grep -c '^subscribe false true$' "${CP_CALLS}")" "成员管理（改协议）：订阅跟着重建，不然里面留着已移出入站的节点"
assert_equals '[0,7]|[0,7]' "$(cp_members '.members.alice.protocols')|$(cp_state '.members.alice.protocols | tojson')" "成员管理（改协议）：逗号或空格分隔都认"
_cpBefore=$(cat "${CP_ROOT}/carpool/members.json")
_out=$(printf '7\n' | run_cp 'carpoolMemberEdit protocols alice; echo "rc=$?"' 2>&1)
assert_equals "rc=1|${_cpBefore}" "$(grep -o 'rc=[0-9]' <<<"${_out}")|$(cat "${CP_ROOT}/carpool/members.json")" "成员管理（改协议）：漏了必选的 0 时应用被拒，文件改回"
_out=$(printf '\n' | run_cp 'carpoolMemberEdit quota alice; echo "rc=$?"' 2>&1)
assert_equals "rc=0|${_cpBefore}" "$(grep -o 'rc=[0-9]' <<<"${_out}")|$(cat "${CP_ROOT}/carpool/members.json")" "成员管理（改额度）：回车取消，什么都不改"
_out=$(printf '\n' | run_cp 'carpoolMemberEdit resetday bob; echo "rc=$?"' 2>&1)
assert_equals "rc=0|${_cpBefore}" "$(grep -o 'rc=[0-9]' <<<"${_out}")|$(cat "${CP_ROOT}/carpool/members.json")" "成员管理（改重置日）：回车取消，什么都不改"
assert_contains "$(run_cp "${cp_ask_stub}"'carpoolMemberEdit resetday bob' 2>&1 </dev/null)" "ASK[resetday] 当前重置日：跟全局（1 号）。" "成员管理（改重置日）：提示写明他现在跟全局、全局是几号"
jq '.members.bob.upBytes = 1000' "${CP_ROOT}/carpool/state.json" >"${CP_ROOT}/carpool/s.tmp" && mv "${CP_ROOT}/carpool/s.tmp" "${CP_ROOT}/carpool/state.json"
_out=$(printf '31\n' | run_cp 'carpoolMemberEdit resetday bob; echo "rc=$?"' 2>&1)
assert_equals "rc=0|31|31|$(run_cp 'carpoolPeriodStart "$(date +%F)" 31')" "$(grep -o 'rc=[0-9]' <<<"${_out}")|$(cp_members '.members.bob.resetDay')|$(cp_state '"\(.members.bob.resetDay)|\(.members.bob.period)"')" \
    "成员管理（改重置日）：经应用写进文件与 state，判定记下他的周期起点"
assert_equals "1000" "$(cp_state '.members.bob.upBytes')" "成员管理（改重置日）：已用流量不清零"
assert_contains "${_out}" "bob 的重置日 跟全局（1 号） → 31 号" "成员管理（改重置日）：应用前的差异写出前后"
assert_contains "$(run_cp "${cp_ask_stub}"'carpoolMemberEdit resetday bob' 2>&1 </dev/null)" "ASK[resetday] 当前重置日：31 号。" "成员管理（改重置日）：有自己日子的提示他的日子"
_out=$(printf '0\n' | run_cp 'carpoolMemberEdit resetday bob; echo "rc=$?"' 2>&1)
assert_equals "rc=0|null|null|null" "$(grep -o 'rc=[0-9]' <<<"${_out}")|$(cp_members '.members.bob.resetDay')|$(cp_state '"\(.members.bob.resetDay)|\(.members.bob.period)"')" \
    "成员管理（改重置日）：填 0 删掉字段、改回跟全局，state 里他的起点也去掉"
assert_equals "1000" "$(cp_state '.members.bob.upBytes')" "成员管理（改重置日）：改回跟全局也不清零"

_cpOldUuid=$(cp_state '.members.alice.uuid')
_out=$(printf 'n\n' | run_cp 'stdinIsTty() { return 0; }; carpoolMemberEdit uuid alice; echo "rc=$?"' 2>&1)
assert_equals "rc=1|${_cpOldUuid}|null" "$(grep -o 'rc=[0-9]' <<<"${_out}")|$(cp_state '.members.alice.uuid')|$(cp_members '.members.alice.uuid')" \
    "成员管理（换 UUID，答 n）：返回 1，凭据不变，文件改回"
_out=$(printf 'y\n' | run_cp 'stdinIsTty() { return 0; }; carpoolMemberEdit uuid alice; echo "rc=$?"' 2>&1)
assert_equals "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa|null" "$(cp_state '.members.alice.uuid')|$(cp_members '.members.alice.uuid')" \
    "成员管理（换 UUID）：确认后 state 换成新凭据，文件里不留"
assert_contains "${_out}" "订阅地址不变" "成员管理（换 UUID）：告诉车主订阅地址不变"
_out=$(run_cp 'carpoolApply; echo "rc=$?"' 2>&1 </dev/null)
assert_contains "${_out}" "没有" "成员管理（换 UUID）：之后文件与 state 没有差异"

_out=$(printf 'n\n' | run_cp 'stdinIsTty() { return 0; }; carpoolMemberEdit remove bob' 2>&1)
assert_equals "true|true" "$(cp_members '.members | has("bob")')|$(cp_state '.members | has("bob")')" "成员管理（移除，答 n）：人还在、文件改回"
printf 'y\n' | run_cp 'stdinIsTty() { return 0; }; carpoolMemberEdit remove bob' >/dev/null 2>&1
assert_equals "false|false|[\"zed\",\"alice\"]" "$(cp_members '.members | has("bob")')|$(cp_state '.members | has("bob")')|$(cp_emails 02_VLESS_TCP_inbounds.json '.inbounds[0].settings.clients')" \
    "成员管理（移除）：确认后文件、state、协议文件里都没了"

cp_reset_tree
jq '.members.alice.quotaGiB = 7' "${CP_ROOT}/carpool/members.json" >"${CP_ROOT}/carpool/m.tmp" && mv "${CP_ROOT}/carpool/m.tmp" "${CP_ROOT}/carpool/members.json"
_cpBefore=$(cat "${CP_ROOT}/carpool/members.json")
_out=$(printf 'carol\n\n\n\n' | run_cp 'carpoolMemberAdd; echo "rc=$?"' 2>&1)
assert_contains "${_out}" "还没应用的改动" "成员管理：文件里有没应用的改动时先让车主处理"
assert_equals "rc=1|${_cpBefore}" "$(grep -o 'rc=[0-9]' <<<"${_out}")|$(cat "${CP_ROOT}/carpool/members.json")" "成员管理：这时不动文件"
# 文件里 bob 的协议数组缺了装着的 0：改成员之前问一次，答 y 补上，再照常检查有没有没应用的改动
cp_reset_tree
jq '.members.bob.protocols = [0, 7]' "${CP_ROOT}/carpool/state.json" >"${CP_ROOT}/carpool/s.tmp" && mv "${CP_ROOT}/carpool/s.tmp" "${CP_ROOT}/carpool/state.json"
jq '.members.bob.protocols = [7]' "${CP_ROOT}/carpool/members.json" >"${CP_ROOT}/carpool/m.tmp" && mv "${CP_ROOT}/carpool/m.tmp" "${CP_ROOT}/carpool/members.json"
_out=$(printf 'y\n20\n' | run_cp 'stdinIsTty() { return 0; }; carpoolMemberEdit quota alice; echo "rc=$?"' 2>&1)
assert_equals "rc=0|[0,7]|20|$((20 * GiB))" "$(grep -o 'rc=[0-9]' <<<"${_out}")|$(cp_members '.members.bob.protocols')|$(cp_members '.members.alice.quotaGiB')|$(cp_state '.members.alice.quotaBytes')" \
    "成员管理（bob 缺了装着的 0，补上后与已应用的一致，答 y）：补进文件，接着改 alice 的额度"
jq '.members.bob.protocols = [7]' "${CP_ROOT}/carpool/state.json" >"${CP_ROOT}/carpool/s.tmp" && mv "${CP_ROOT}/carpool/s.tmp" "${CP_ROOT}/carpool/state.json"
jq '.members.bob.protocols = [7]' "${CP_ROOT}/carpool/members.json" >"${CP_ROOT}/carpool/m.tmp" && mv "${CP_ROOT}/carpool/m.tmp" "${CP_ROOT}/carpool/members.json"
_out=$(printf 'y\n30\n' | run_cp 'stdinIsTty() { return 0; }; carpoolMemberEdit quota alice; echo "rc=$?"' 2>&1)
assert_equals "rc=1|[0,7]|20|1" "$(grep -o 'rc=[0-9]' <<<"${_out}")|$(cp_members '.members.bob.protocols')|$(cp_members '.members.alice.quotaGiB')|$(grep -c '还没应用的改动' <<<"${_out}")" \
    "成员管理（bob 缺了装着的 0，已应用的还是 [7]，答 y）：补进文件，补的这一项要先应用，这次不改额度"

cp_reset_tree
assert_equals "1.关闭拼车|2.应用配置文件|3.全员清零|4.页面与通知|0.返回" "$(printf '0\n' | run_cp 'carpoolMenu' 2>&1 | sed 's/\x1b\[[0-9;]*m//g' | grep -oE '^[0-9]\.[^ ]+' | paste -sd'|' -)" \
    "拼车菜单：开着时只有全局的几项，按人的操作在用户列表里"
jq '.enabled = false' "${CP_ROOT}/carpool/state.json" >"${CP_ROOT}/carpool/s.tmp" && mv "${CP_ROOT}/carpool/s.tmp" "${CP_ROOT}/carpool/state.json"
assert_equals "1.开启拼车|0.返回" "$(printf '0\n' | run_cp 'carpoolMenu' 2>&1 | sed 's/\x1b\[[0-9;]*m//g' | grep -oE '^[0-9]\.[^ ]+' | paste -sd'|' -)" "拼车菜单：关着时只有开启"

cp_reset_tree
_out=$(run_cp 'carpoolRefuseIfEnabled; echo "rc=$?"' 2>&1)
assert_contains "${_out}" "拼车开着时不能切换到 sing-box 或往 sing-box 里装协议" "拦截：开着时拒绝"
assert_equals "no" "$([[ "${_out}" == *"rc="* ]] && echo yes || echo no)" "拦截：开着时 exit 1，不往下走"
jq '.enabled = false' "${CP_ROOT}/carpool/state.json" >"${CP_ROOT}/carpool/s.tmp" && mv "${CP_ROOT}/carpool/s.tmp" "${CP_ROOT}/carpool/state.json"
assert_equals "rc=0" "$(run_cp 'carpoolRefuseIfEnabled; echo "rc=$?"' 2>&1)" "拦截：关着时放行"
for _fn in singBoxHysteria2Install singBoxTuicInstall installSingBoxRealityOnly selectCoreInstall; do
    assert_equals "1" "$(sed -n "/^${_fn}() {/,/^}/p" install.sh | grep -c 'carpoolRefuseIfEnabled')" "拦截：${_fn} 入口调了 carpoolRefuseIfEnabled"
done
assert_equals "1" "$(sed -n '/^manageAccount() {/,/^}/p' install.sh | grep -c 'carpoolMenu')" "菜单：用户管理挂了拼车管理"

# --- 只读页面 ---
cp_reset_tree
printf '%s\n' '{}' >"${CP_STATS}"
_out=$(CP_SUBPORT=12345 run_cp 'carpoolPageEnable; echo "rc=$?"' 2>&1)
assert_contains "${_out}" "rc=0" "页面开启：返回 0"
_token=$(cp_state '.pageToken')
assert_equals "true|yes" "$(cp_state '.pageEnabled')|$([[ "${_token}" =~ ^[0-9a-f]{32}$ ]] && echo yes || echo no)" "页面开启：state 记下 32 位十六进制令牌"
assert_equals "yes" "$([[ -f "${CP_ROOT}/subscribe/carpool/${_token}" ]] && echo yes || echo no)" "页面开启：车主页文件 = 令牌"
_alicePage=$(printf '%s:alice' "${_token}" | cp_md5)
assert_equals "yes" "$([[ -f "${CP_ROOT}/subscribe/carpool/${_alicePage}" ]] && echo yes || echo no)" "页面开启：成员页文件 = md5(车主页令牌:成员名)"
assert_equals "no" "$([[ -f "${CP_ROOT}/subscribe/carpool/${CP_ALICE_MD5}" ]] && echo yes || echo no)" "页面开启：成员页不用订阅 md5（转发成员页不等于转发订阅）"
assert_equals "3" "$(find "${CP_ROOT}/subscribe/carpool" -type f | wc -l | tr -d ' ')" "页面开启：车主页 + 两个成员页，没有别的文件"
assert_equals "-rw-r--r--" "$(ls -l "${CP_ROOT}/subscribe/carpool/${_token}" | awk '{print $1}' | cut -c1-10)" "页面开启：文件 644（nginx 要读）"
_page=$(cat "${CP_ROOT}/subscribe/carpool/${_token}")
assert_contains "${_page}" "<td>alice</td>" "车主页：有成员行"
assert_contains "${_page}" "未纳入拼车的账号: zed" "车主页：列出未纳入的账号"
assert_equals "no" "$([[ "${_page}" == *"${CP_U1}"* ]] && echo yes || echo no)" "车主页：不含 UUID"
_member=$(cat "${CP_ROOT}/subscribe/carpool/${_alicePage}")
assert_contains "${_member}" "· alice</h1>" "成员页：本人"
assert_equals "no" "$([[ "${_member}" == *"bob"* ]] && echo yes || echo no)" "成员页：看不到别人"
assert_equals "1" "$(grep -c 'location ~ "^/s/carpool/' "${CP_ROOT}/nginx/subscribe.conf")" "页面开启：subscribe.conf 多一个 location"
assert_equals "1" "$(grep -c '^    location ~ "^/s/(clashMeta' "${CP_ROOT}/nginx/subscribe.conf")" "页面开启：订阅原有 location 原样"
assert_equals "yes" "$(awk '/carpool-page-end/{e=NR} /^    location \/ \{/{l=NR} END{print (e && l && e < l) ? "yes" : "no"}' "${CP_ROOT}/nginx/subscribe.conf")" "页面开启：块插在 location / 之前"
assert_equals "1|1" "$(grep -c '^nginx -t$' "${CP_CALLS}")|$(grep -c '^nginx -s reload$' "${CP_CALLS}")" "页面开启：nginx -t 过了才 reload"
assert_contains "${_out}" "车主页: https://example.com:12345/s/carpool/${_token}" "页面开启：车主链接走订阅的域名与端口"
assert_contains "${_out}" "成员页 alice: https://example.com:12345/s/carpool/${_alicePage}" "页面开启：成员链接"
echo junk >"${CP_ROOT}/subscribe/carpool/0123456789abcdef0123456789abcdef"
: >"${CP_CALLS}"
run_cp 'carpoolRenderPages' >/dev/null 2>&1
assert_equals "1" "$(grep -c '# carpool-page-begin' "${CP_ROOT}/nginx/subscribe.conf")" "重渲染：location 块不重复"
assert_equals "0" "$(grep -c '^nginx' "${CP_CALLS}")" "重渲染：块已在就不碰 nginx"
assert_equals "no" "$([[ -f "${CP_ROOT}/subscribe/carpool/0123456789abcdef0123456789abcdef" ]] && echo yes || echo no)" "重渲染：期望集合之外的文件删掉"
assert_equals "3" "$(find "${CP_ROOT}/subscribe/carpool" -type f | wc -l | tr -d ' ')" "重渲染：仍是三个文件"
# tick 之后页面跟着更新
jq -n --argjson six $((6 * GiB)) '{stat: [{name: "user>>>alice-VLESS_TCP/TLS_Vision>>>traffic>>>uplink", value: $six}]}' >"${CP_STATS}"
run_cp 'carpoolTick' >/dev/null 2>&1
assert_contains "$(cat "${CP_ROOT}/subscribe/carpool/${_token}")" "已停用 · 流量已用尽" "tick 后：车主页显示停用"
assert_contains "$(cat "${CP_ROOT}/subscribe/carpool/${_token}")" "<p>整机本周期 - · 成员合计 12.88 GB · 计费口径：双向（进 + 出）</p>" "tick 后：车主页有整机一行（还没有读数时整机写 -），成员合计按口径"
assert_contains "$(cat "${CP_ROOT}/subscribe/carpool/${_alicePage}")" "已停用 · 流量已用尽" "tick 后：成员页同步"
# 配置文件待应用 / 无效 的提示
printf '%s\n' '{"members": {"alice": {"quotaGiB": 50}, "bob": {}}}' >"${CP_ROOT}/carpool/members.json"
run_cp 'carpoolRenderPages' >/dev/null 2>&1
assert_contains "$(cat "${CP_ROOT}/subscribe/carpool/${_token}")" "配置文件有改动未应用：alice 的配额 5 GiB → 50 GiB" "车主页：待应用的改动"
printf '%s\n' '{"members": {"alice": {"quotaGiB": "x"}}}' >"${CP_ROOT}/carpool/members.json"
run_cp 'carpoolRenderPages' >/dev/null 2>&1
assert_contains "$(cat "${CP_ROOT}/subscribe/carpool/${_token}")" "配置文件校验未通过" "车主页：文件无效的提示"
# 重生成令牌
_out=$(printf '3\n' | CP_SUBPORT=12345 run_cp 'carpoolPageMenu' 2>&1)
_token2=$(cp_state '.pageToken')
assert_contains "${_out}" "车主令牌已重生成" "重生成令牌：提示"
assert_equals "no|yes|no" "$([[ "${_token2}" == "${_token}" ]] && echo yes || echo no)|$([[ -f "${CP_ROOT}/subscribe/carpool/${_token2}" ]] && echo yes || echo no)|$([[ -f "${CP_ROOT}/subscribe/carpool/${_token}" ]] && echo yes || echo no)" "重生成令牌：新文件在、旧文件删"
# 关闭页面
_out=$(printf '1\n' | run_cp 'carpoolPageMenu' 2>&1)
assert_contains "${_out}" "页面已关闭，文件已删除" "页面关闭：提示"
assert_equals "false|" "$(cp_state '"\(.pageEnabled)|\(.pageToken)"')" "页面关闭：state 清掉"
assert_equals "0" "$(find "${CP_ROOT}/subscribe/carpool" -type f | wc -l | tr -d ' ')" "页面关闭：文件删光"
assert_equals "0" "$(grep -c 'carpool' "${CP_ROOT}/nginx/subscribe.conf")" "页面关闭：location 块撤掉"
assert_equals "1" "$(grep -c '^    location / {' "${CP_ROOT}/nginx/subscribe.conf")" "页面关闭：其余配置原样"
_out=$(printf '2\n' | run_cp 'carpoolPageMenu' 2>&1)
assert_contains "${_out}" "页面未开启" "页面链接：关着时提示"
# HTTP 订阅：提示一次，链接用公网 IP
_out=$(CP_SUBPORT=12345 CP_SUBTYPE=http run_cp 'carpoolPageEnable' 2>&1)
assert_contains "${_out}" "页面也会走 HTTP" "页面开启（HTTP 订阅）：提示"
assert_contains "${_out}" "车主页: http://203.0.113.9:12345/s/carpool/" "页面开启（HTTP 订阅）：链接用公网 IP"
# uri_host_port URI → 照 RFC 3986 读回 authority 的「主机 端口」：IPv6 只认方括号里的，没包时主机到第一个冒号为止，端口不是数字打 INVALID
uri_host_port() {
    local rest=${1#*://} host port
    rest=${rest##*@}
    rest=${rest%%[/?#]*}
    if [[ "${rest}" == \[*\]:* ]]; then
        host=${rest%%]*} port=${rest##*]:}
        host=${host#\[}
    else
        host=${rest%%:*} port=${rest#*:}
    fi
    if [[ "${port}" =~ ^[0-9]+$ ]]; then echo "${host} ${port}"; else echo INVALID; fi
}
for _addr in 203.0.113.9 2001:db8::9; do
    _out=$(CP_SUBPORT=12345 CP_SUBTYPE=http run_cp "getPublicIP() { echo ${_addr}; }; carpoolPageUrlBase" 2>/dev/null)
    assert_equals "${_addr} 12345|/s/carpool/" "$(uri_host_port "${_out}")|${_out##*12345}" "页面链接（HTTP 订阅，公网地址 ${_addr}）：读回的主机与端口是本机地址与订阅端口"
done
# 没装订阅拒绝；nginx -t 不过就还原
cp_reset_tree
_out=$(run_cp 'carpoolPageEnable; echo "rc=$?"' 2>&1)
assert_contains "${_out}" "rc=1" "页面开启（没装订阅）：返回 1"
assert_contains "${_out}" "请先在 用户管理 → 订阅设置 里开通订阅" "页面开启（没装订阅）：说明"
assert_equals "false" "$(cp_state '.pageEnabled')" "页面开启（没装订阅）：state 不动"
_before=$(cat "${CP_ROOT}/nginx/subscribe.conf")
_out=$(CP_SUBPORT=12345 CP_NGINX_T_RC=1 run_cp 'carpoolPageEnable; echo "rc=$?"' 2>&1)
assert_contains "${_out}" "rc=1" "页面开启（nginx -t 不过）：返回 1"
assert_contains "${_out}" "已还原 subscribe.conf" "页面开启（nginx -t 不过）：说明"
assert_equals "${_before}" "$(cat "${CP_ROOT}/nginx/subscribe.conf")" "页面开启（nginx -t 不过）：配置逐字还原"
assert_equals "0" "$(grep -c 'nginx -s reload' "${CP_CALLS}")" "页面开启（nginx -t 不过）：不 reload"
# 关闭拼车连页面一起撤
cp_reset_tree
printf '%s\n' '{}' >"${CP_STATS}"
CP_SUBPORT=12345 run_cp 'carpoolPageEnable' >/dev/null 2>&1
assert_equals "true" "$(cp_state '.pageEnabled')" "关闭拼车前：页面开着"
printf 'y\n' | run_cp 'carpoolDisable' >/dev/null 2>&1
assert_equals "false|false|" "$(cp_state '"\(.enabled)|\(.pageEnabled)|\(.pageToken)"')" "关闭拼车：页面标志一起清"
assert_equals "0" "$(find "${CP_ROOT}/subscribe/carpool" -type f 2>/dev/null | wc -l | tr -d ' ')" "关闭拼车：页面文件删光"
assert_equals "0" "$(grep -c 'carpool' "${CP_ROOT}/nginx/subscribe.conf")" "关闭拼车：location 块撤掉"
cp_reset_tree
_out=$(printf '4\n9\n' | run_cp 'carpoolMenu' 2>&1)
assert_contains "${_out}" "拼车页面与通知" "菜单 4：进入页面与通知子菜单"
assert_contains "${_out}" "页面未开启 · Telegram 通知未配置" "菜单 4：状态行"

# --- Telegram 通知 ---
CP_TG_TOKEN="123456789:AAHxxxxxxxxxxxxxxxxxxxxxxxxxxxx-abc_DEF"
cp_tg_conf() { printf 'TG_BOT_TOKEN=%s\nTG_CHAT_ID=-1001234567890\n' "${CP_TG_TOKEN}" >"${CP_ROOT}/carpool/telegram.conf"; chmod 600 "${CP_ROOT}/carpool/telegram.conf"; }
cp_curl_count() { grep -c '^curl ' "${CP_CALLS}" 2>/dev/null || true; }
cp_reset_tree
_out=$(printf '%s\n-1001234567890\n' "${CP_TG_TOKEN}" | run_cp 'carpoolTelegramConfigure; echo "rc=$?"' 2>&1)
assert_contains "${_out}" "rc=0" "Telegram 配置：返回 0"
assert_equals $'TG_BOT_TOKEN='"${CP_TG_TOKEN}"$'\nTG_CHAT_ID=-1001234567890' "$(cat "${CP_ROOT}/carpool/telegram.conf")" "Telegram 配置：两行写进 telegram.conf"
assert_equals "-rw-------" "$(ls -l "${CP_ROOT}/carpool/telegram.conf" | awk '{print $1}' | cut -c1-10)" "Telegram 配置：文件 600"
assert_contains "${_out}" "已写入" "Telegram 配置：提示"
assert_contains "${_out}" "已发送" "Telegram 配置：顺手发了测试消息"
assert_equals "no" "$([[ "${_out}" == *"AAHxxxx"* ]] && echo yes || echo no)" "Telegram 配置：终端输出不回显 token"
assert_equals "1" "$(cp_curl_count)" "Telegram 配置：一次 curl"
assert_contains "$(cat "${CP_CALLS}")" "--connect-timeout 5 -m 15" "Telegram 发送：curl 带超时"
assert_contains "$(cat "${CP_CALLS}")" "chat_id=-1001234567890" "Telegram 发送：chat id 走 --data-urlencode"
assert_contains "$(cat "${CP_CALLS}")" $'text=[车]\n测试消息：拼车通知已接通' "Telegram 发送：标签一行 + 正文"
_out=$(printf 'badtoken\n' | run_cp 'carpoolTelegramConfigure; echo "rc=$?"' 2>&1)
assert_contains "${_out}" "token 格式不对" "Telegram 配置：token 不合法拒绝"
assert_equals "123456789" "$(sed -n 's/^TG_BOT_TOKEN=\([0-9]*\):.*/\1/p' "${CP_ROOT}/carpool/telegram.conf")" "Telegram 配置：拒绝时原文件不动"
_out=$(run_cp 'carpoolTelegramMask' 2>&1)
assert_equals "Telegram 通知已配置 (123456789:*** → -1001234567890)" "${_out}" "Telegram 状态行：只露数字段"
# tick 事件 → 一条消息；不含 UUID
cp_reset_tree; cp_tg_conf
jq -n --argjson six $((6 * GiB)) '{stat: [{name: "user>>>alice-VLESS_TCP/TLS_Vision>>>traffic>>>uplink", value: $six}]}' >"${CP_STATS}"
assert_equals "0" "$(run_cp 'carpoolTick' >/dev/null 2>&1; echo $?)" "通知（停用）：tick 返回 0"
assert_equals "1" "$(cp_curl_count)" "通知（停用）：一条消息"
assert_contains "$(cat "${CP_CALLS}")" $'text=[车]\nalice 已停用（流量已用尽）' "通知（停用）：内容"
assert_equals "0" "$(grep -c "${CP_U1}" "${CP_CALLS}")" "通知：消息里没有 UUID"
: >"${CP_CALLS}"; printf '%s\n' '{}' >"${CP_STATS}"
run_cp 'carpoolTick' >/dev/null 2>&1
assert_equals "0" "$(cp_curl_count)" "通知：没有事件就不发"
# 没有 telegram.conf → 不发
cp_reset_tree
jq -n --argjson six $((6 * GiB)) '{stat: [{name: "user>>>alice-VLESS_TCP/TLS_Vision>>>traffic>>>uplink", value: $six}]}' >"${CP_STATS}"
run_cp 'carpoolTick' >/dev/null 2>&1
assert_equals "0" "$(cp_curl_count)" "通知：未配置 Telegram 时一条也不发"
# curl 失败只记日志
cp_reset_tree; cp_tg_conf
jq -n --argjson six $((6 * GiB)) '{stat: [{name: "user>>>alice-VLESS_TCP/TLS_Vision>>>traffic>>>uplink", value: $six}]}' >"${CP_STATS}"
_out=$(CP_CURL_FAIL=1 run_cp 'carpoolTick; echo "rc=$?"' 2>&1)
assert_contains "${_out}" "rc=0" "通知（curl 失败）：tick 仍返回 0"
assert_contains "${_out}" "发送失败（curl）" "通知（curl 失败）：日志一行"
assert_equals "disabled" "$(cp_state '.members.alice.status')" "通知（curl 失败）：判定照常落地"
# 每日摘要：到点一次，第二次不发
cp_reset_tree; cp_tg_conf
printf '%s\n' '{"notify": {"label": "车", "digestHour": 0}, "members": {"alice": {"quotaGiB": 5}, "bob": {}}}' >"${CP_ROOT}/carpool/members.json"
printf '%s\n' '{}' >"${CP_STATS}"
run_cp 'carpoolTick' >/dev/null 2>&1
assert_equals "1" "$(cp_curl_count)" "摘要：到点发一条"
assert_contains "$(cat "${CP_CALLS}")" $'text=[车]\n每日摘要 '"$(date +%F)"$'\nalice: 0 B / 5 GiB · 正常\nbob: 0 B / 不限 · 正常' "摘要：内容是每人一行"
assert_equals "0" "$(cp_state '.events | length')" "摘要：不进页面事件"
: >"${CP_CALLS}"
run_cp 'carpoolTick' >/dev/null 2>&1
assert_equals "0" "$(cp_curl_count)" "摘要：同一天不再发"
# 文件无效一次；采集失败三次一次、恢复一次
cp_reset_tree; cp_tg_conf
printf '%s\n' '{"members": {"alice": {"quotaGiB": -1}}}' >"${CP_ROOT}/carpool/members.json"
printf '%s\n' '{}' >"${CP_STATS}"
run_cp 'carpoolTick' >/dev/null 2>&1
assert_equals "1" "$(cp_curl_count)" "通知（文件无效）：发一条"
assert_contains "$(cat "${CP_CALLS}")" "配置文件校验未通过，沿用上次已应用的限额：成员 alice 的 quotaGiB 必须是非负整数" "通知（文件无效）：附原因"
: >"${CP_CALLS}"
run_cp 'carpoolTick' >/dev/null 2>&1
assert_equals "0" "$(cp_curl_count)" "通知（文件无效）：内容没变不重复"
printf '%s\n' '{"members": {"alice": {"quotaGiB": "x"}}}' >"${CP_ROOT}/carpool/members.json"
run_cp 'carpoolTick' >/dev/null 2>&1
assert_equals "1" "$(cp_curl_count)" "通知（文件无效）：内容变了再发一次"
cp_reset_tree; cp_tg_conf
rm -f "${CP_STATS}"
run_cp 'carpoolTick' >/dev/null 2>&1; run_cp 'carpoolTick' >/dev/null 2>&1
assert_equals "0" "$(cp_curl_count)" "通知（采集失败）：两次还不报"
run_cp 'carpoolTick' >/dev/null 2>&1
assert_equals "1" "$(cp_curl_count)" "通知（采集失败）：第三次报一次"
assert_contains "$(cat "${CP_CALLS}")" "统计采集已连续失败 3 次" "通知（采集失败）：内容"
: >"${CP_CALLS}"; run_cp 'carpoolTick' >/dev/null 2>&1
assert_equals "0" "$(cp_curl_count)" "通知（采集失败）：第四次不重复"
printf '%s\n' '{}' >"${CP_STATS}"; run_cp 'carpoolTick' >/dev/null 2>&1
assert_equals "1" "$(cp_curl_count)" "通知（采集恢复）：恢复报一次"
assert_contains "$(cat "${CP_CALLS}")" "统计采集已恢复" "通知（采集恢复）：内容"
# 应用 / 关闭 / 失效 / 事务失败
cp_reset_tree; cp_tg_conf
printf '%s\n' '{"notify": {"label": "车", "digestHour": null}, "members": {"alice": {"quotaGiB": 5}, "bob": {}, "carol": {}}}' >"${CP_ROOT}/carpool/members.json"
printf '%s\n' '{}' >"${CP_STATS}"
run_cp 'carpoolApply' >/dev/null 2>&1 </dev/null
assert_contains "$(cat "${CP_CALLS}")" $'text=[车]\n配置已应用：新增成员 carol' "通知（应用）：变更摘要"
assert_equals "applied" "$(cp_state '.events[-1].type')" "通知（应用）：进页面事件"
cp_reset_tree; cp_tg_conf
jq --argjson six $((6 * GiB)) '.members.alice.status = "disabled" | .members.alice.reason = "quota" | .members.alice.upBytes = $six' "${CP_ROOT}/carpool/state.json" >"${CP_ROOT}/carpool/s.tmp" && mv "${CP_ROOT}/carpool/s.tmp" "${CP_ROOT}/carpool/state.json"
jq 'del(.inbounds[0].settings.clients[1])' "${CP_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json" >"${CP_ROOT}/t.json" && mv "${CP_ROOT}/t.json" "${CP_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json"
jq 'del(.inbounds[1].settings.clients[1])' "${CP_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json" >"${CP_ROOT}/t.json" && mv "${CP_ROOT}/t.json" "${CP_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json"
printf '%s\n' '{}' >"${CP_STATS}"
printf 'y\n' | run_cp 'carpoolDisable' >/dev/null 2>&1
assert_contains "$(cat "${CP_CALLS}")" $'text=[车]\n拼车已关闭。恢复：alice；仍停用：-' "通知（关闭）：恢复了谁、谁还停着"
cp_reset_tree; cp_tg_conf
CP_CORE=2 run_cp 'carpoolTick' >/dev/null 2>&1
assert_equals "1" "$(cp_curl_count)" "通知（失效）：内核不是 Xray 发一条"
assert_contains "$(cat "${CP_CALLS}")" "拼车已失效" "通知（失效）：内容"
CP_CORE=2 run_cp 'carpoolTick' >/dev/null 2>&1
assert_equals "1" "$(cp_curl_count)" "通知（失效）：只发一次"
cp_reset_tree; cp_tg_conf
jq -n --argjson six $((6 * GiB)) '{stat: [{name: "user>>>alice-VLESS_TCP/TLS_Vision>>>traffic>>>uplink", value: $six}]}' >"${CP_STATS}"
XRAY_TEST_RC=1 run_cp 'carpoolTick' >/dev/null 2>&1
assert_contains "$(cat "${CP_CALLS}")" "账户事务失败，协议文件未改动" "通知（事务失败）：发一条"
XRAY_TEST_RC=1 run_cp 'carpoolTick' >/dev/null 2>&1
assert_equals "1" "$(grep -c '账户事务失败' "${CP_CALLS}")" "通知（事务失败）：每个 tick 都失败也只发一次"
run_cp 'carpoolTick' >/dev/null 2>&1
assert_equals "null" "$(cp_state '.notified["tx:failed"]')" "通知（事务失败）：对账成功一次后去重键清掉"
XRAY_TEST_RC=1 run_cp 'jq ".members.alice.status = \"active\"" "${CARPOOL_STATE_FILE}" > "${CARPOOL_STATE_FILE}.t" && mv "${CARPOOL_STATE_FILE}.t" "${CARPOOL_STATE_FILE}"; carpoolSettle "[]"' >/dev/null 2>&1
assert_equals "2" "$(grep -c '账户事务失败' "${CP_CALLS}")" "通知（事务失败）：恢复之后再失败，重新发一次"
# cron 入口的 EXIT 陷阱：reload 把进程带走时补一条；正常结束不发
cp_reset_tree; cp_tg_conf
jq -n --argjson six $((6 * GiB)) '{stat: [{name: "user>>>alice-VLESS_TCP/TLS_Vision>>>traffic>>>uplink", value: $six}]}' >"${CP_STATS}"
_rc=$(run_cp 'reloadCore() { exit 1; }; cronName=CarpoolTick; cronFunction' >/dev/null 2>&1; echo $?)
assert_equals "1" "${_rc}" "EXIT 陷阱：reload 失败时进程退出码 1"
assert_contains "$(cat "${CP_CALLS}")" "tick 异常退出（退出码 1）" "EXIT 陷阱：补发一条异常退出"
cp_reset_tree; cp_tg_conf
printf '%s\n' '{}' >"${CP_STATS}"
run_cp 'cronName=CarpoolTick; cronFunction' >/dev/null 2>&1
assert_equals "0" "$(cp_curl_count)" "EXIT 陷阱：正常结束不发"
cp_reset_tree; cp_tg_conf
run_cp 'carpoolTick() { return 3; }; cronName=CarpoolTick; cronFunction' >/dev/null 2>&1
assert_equals "0" "$(cp_curl_count)" "EXIT 陷阱：tick 走完了、只是返回非零时不发（不是中途退出）"
# 测试消息与关闭通知
cp_reset_tree; cp_tg_conf
_out=$(printf '5\n' | run_cp 'carpoolPageMenu' 2>&1)
assert_contains "${_out}" "Telegram 通知已配置 (123456789:*** → -1001234567890)" "页面与通知菜单：状态行"
assert_contains "${_out}" "已发送" "菜单 5：测试消息发出"
_out=$(printf '6\n' | run_cp 'carpoolPageMenu' 2>&1)
assert_contains "${_out}" "不再发送通知" "菜单 6：关闭通知"
assert_equals "no" "$([[ -f "${CP_ROOT}/carpool/telegram.conf" ]] && echo yes || echo no)" "菜单 6：telegram.conf 删掉"
_out=$(printf '5\n' | run_cp 'carpoolPageMenu' 2>&1)
assert_contains "${_out}" "Telegram 通知未配置" "菜单 5：未配置时提示"

# --- 菜单与 cron 分支 ---
cp_reset_tree
_out=$(printf '9\n' | run_cp 'carpoolMenu' 2>&1)
assert_contains "${_out}" "选择错误" "菜单：非法选项"
jq '.enabled = false' "${CP_ROOT}/carpool/state.json" >"${CP_ROOT}/carpool/s.tmp" && mv "${CP_ROOT}/carpool/s.tmp" "${CP_ROOT}/carpool/state.json"
for _n in 2 3 4; do
    assert_contains "$(printf '%s\n' "${_n}" | run_cp 'carpoolMenu' 2>&1)" "选择错误" "菜单：关着时选 ${_n} 算选择错误"
done
assert_equals "3" "$(run_cp 'carpoolApply() { return 3; }; cronName=CarpoolApply; cronFunction' >/dev/null 2>&1; echo $?)" "cronFunction CarpoolApply：退出码原样带出"

# 看完一项回到本层菜单，0 或回车回上一级；输入读完就退出，不在菜单里打转（打转的话输出被 head 截断，计数对不上）
cp_reset_tree
cp_menu() { printf '%b' "$1" | run_cp "$2"'; echo "rc=$?"' 2>&1 | head -c 200000 | sed 's/\x1b\[[0-9;]*m//g'; }
_out=$(cp_menu '3\nn\n3\nn\n0\n' 'carpoolMenu')
assert_equals "3|2|rc=0" "$(grep -c '^拼车管理$' <<<"${_out}")|$(grep -c '已取消' <<<"${_out}")|$(grep -o 'rc=[0-9]*' <<<"${_out}")" \
    "拼车菜单：做完一项（全员清零答 n）回到拼车菜单，0 回用户管理"
_out=$(cp_menu '3\nn\n' 'carpoolMenu')
assert_equals "2|rc=0" "$(grep -c '^拼车管理$' <<<"${_out}")|$(grep -o 'rc=[0-9]*' <<<"${_out}")" "拼车菜单：输入读完就退出"
_out=$(cp_menu '9\n' 'carpoolMenu')
assert_equals "选择错误|rc=1" "$(grep -o '选择错误' <<<"${_out}" | head -1)|$(grep -o 'rc=[0-9]*' <<<"${_out}")" "拼车菜单：选错了回到菜单，输入读完时退出码带着这次的 1"
_out=$(cp_menu '4\n2\n\n0\n' 'carpoolMenu')
assert_equals "2|2|rc=0" "$(grep -c '^拼车管理$' <<<"${_out}")|$(grep -c '^拼车页面与通知$' <<<"${_out}")|$(grep -o 'rc=[0-9]*' <<<"${_out}")" \
    "拼车菜单：页面与通知看完链接回到本层，回车回拼车管理"

# --- 用户管理：用户列表 → 选一个人 → 他的操作 ---
cp_reset_tree
cp_menu_rows() { grep -oE '^ +[0-9]+\. [A-Za-z]+.*' <<<"$1" | sed -E 's/ +/ /g; s/^ //'; }
_out=$(cp_menu '0\n' 'accountListMenu')
assert_equals "1. alice|2. bob|3. zed" "$(cp_menu_rows "${_out}" | grep -oE '^[0-9]+\. [^ ]+' | paste -sd'|' -)" "用户列表：拼车开着时成员与没纳入的账号按名字排"
assert_contains "$(cp_menu_rows "${_out}" | grep '^3\.')" "未纳入拼车" "用户列表：没纳入拼车的账号标出来"
assert_contains "${_out}" "整机本周期" "用户列表：上方是拼车概况"
_cpNext=$(run_cp 'carpoolNextPeriodStart "$(date +%F)" 1')
assert_equals "1. alice 0 B 5 GiB - ${_cpNext} 正常" "$(cp_menu_rows "${_out}" | grep '^1\.')" "用户列表：成员一行带下次重置（跟全局的是全局下一个重置日）"
_out=$(cp_menu '2\n0\n0\n' 'accountListMenu')
assert_equals "2|1|1.分享链接与二维码|2.订阅地址|3.续期|4.改额度|5.改协议|6.换 UUID|7.清零已用流量|8.删除|9.改重置日|0.返回|rc=0" \
    "$(grep -c '^用户列表$' <<<"${_out}")|$(grep -c '^bob · ' <<<"${_out}")|$(grep -oE '^[0-9]\.[^0-9]+$' <<<"${_out}" | grep -v '^[0-9]\. ' | paste -sd'|' -)|$(grep -o 'rc=[0-9]*' <<<"${_out}")" \
    "用户列表：选 bob 进他的菜单，成员有全部十项，0 回列表、再 0 回用户管理"
assert_equals "1" "$(grep -c "^bob · .* · 下次重置 ${_cpNext} · 正常$" <<<"${_out}")" "用户菜单：成员的抬头带下次重置"
_out=$(cp_menu '3\n3\n8\n9\n0\n0\n' 'accountListMenu')
assert_equals "zed · 未纳入拼车|1.分享链接与二维码|2.订阅地址|0.返回|3|rc=0" \
    "$(grep -m1 '^zed · ' <<<"${_out}")|$(sed -n '/^zed · /,/^0\./p' <<<"${_out}" | grep -oE '^[0-9]\..+' | head -3 | paste -sd'|' -)|$(grep -c '选择无效' <<<"${_out}")|$(grep -o 'rc=[0-9]*' <<<"${_out}")" \
    "用户列表：没纳入拼车的只有链接与订阅，续期、删除、改重置日都不认"
_out=$(cp_menu '1\n2\n3\n4\n5\n6\n7\n8\n9\n0\n' 'accountShowLinks() { echo "LINKS $*"; }; carpoolShowMemberLinks() { echo "SUB $*"; }; carpoolMemberEdit() { echo "EDIT $*"; }; carpoolResetUsage() { echo "RESET $*"; }; accountMenu alice')
assert_equals "LINKS alice|SUB alice full|EDIT renew alice|EDIT quota alice|EDIT protocols alice|EDIT uuid alice|RESET alice|EDIT remove alice|EDIT resetday alice|rc=0" \
    "$(grep -E '^(LINKS|SUB|EDIT|RESET) ' <<<"${_out}" | paste -sd'|' -)|$(grep -o 'rc=[0-9]*' <<<"${_out}")" "用户菜单：每项都带着这个人的名字转过去，做完回到他的菜单"
assert_equals "0|rc=0" "$(cp_menu '1\n' 'accountMenu nobody' | grep -c '分享链接')|$(cp_menu '1\n' 'accountMenu nobody' | grep -o 'rc=[0-9]*')" "用户菜单：人已经不在了（刚删掉）就直接回列表"
jq '.members.alice.status = "disabled" | .members.alice.reason = "quota"' "${CP_ROOT}/carpool/state.json" >"${CP_ROOT}/carpool/s.tmp" && mv "${CP_ROOT}/carpool/s.tmp" "${CP_ROOT}/carpool/state.json"
jq 'del(.inbounds[0].settings.clients[] | select(.email | startswith("alice-")))' "${CP_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json" >"${CP_ROOT}/t.json" && mv "${CP_ROOT}/t.json" "${CP_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json"
jq 'del(.inbounds[1].settings.clients[] | select(.email | startswith("alice-")))' "${CP_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json" >"${CP_ROOT}/t.json" && mv "${CP_ROOT}/t.json" "${CP_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json"
_out=$(cp_menu '1\n0\n' 'showAccounts() { echo SHOW; }; accountMenu alice')
assert_equals "2|0|1" "$(grep -c '^alice · .*流量已用尽' <<<"${_out}")|$(grep -c '^SHOW$' <<<"${_out}")|$(grep -c 'alice 现在不在任何协议里' <<<"${_out}")" "用户菜单：停用中的成员照样能进（好续期，抬头写停用原因），分享链接说明恢复后才有"
jq '.enabled = false' "${CP_ROOT}/carpool/state.json" >"${CP_ROOT}/carpool/s.tmp" && mv "${CP_ROOT}/carpool/s.tmp" "${CP_ROOT}/carpool/state.json"
_out=$(cp_menu '0\n' 'accountListMenu')
assert_equals "1. bob|2. zed" "$(cp_menu_rows "${_out}" | paste -sd'|' -)" "用户列表：拼车关着时只列入站里的账号名"
_out=$(cp_menu '1\n3\n8\n0\n0\n' 'removeAccount() { echo "REMOVE $*"; }; accountListMenu')
assert_equals "bob|1.分享链接与二维码|2.订阅地址|8.删除|0.返回|1|REMOVE bob" \
    "$(grep -m1 -x 'bob' <<<"${_out}")|$(sed -n '/^bob$/,/^0\./p' <<<"${_out}" | grep -oE '^[0-9]\..+' | head -4 | paste -sd'|' -)|$(grep -c '选择无效' <<<"${_out}")|$(grep '^REMOVE ' <<<"${_out}")" \
    "用户菜单：拼车关着时只有链接、订阅与删除，删除走 removeAccount"
jq '.inbounds[0].settings.clients |= map(select(.email | startswith("bob-")))' "${CP_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json" >"${CP_ROOT}/t.json" && mv "${CP_ROOT}/t.json" "${CP_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json"
jq '.inbounds[1].settings.clients |= map(select(.email | startswith("bob-")))' "${CP_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json" >"${CP_ROOT}/t.json" && mv "${CP_ROOT}/t.json" "${CP_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json"
_out=$(cp_menu '0\n' 'accountListMenu')
assert_equals "0|1|rc=0" "$(grep -c '^用户列表$' <<<"${_out}")|$(grep -cx 'bob' <<<"${_out}")|$(grep -o 'rc=[0-9]*' <<<"${_out}")" "用户列表：只有一个人时直接进他的菜单，0 回用户管理"
unset -f cp_menu_rows

# 订阅地址：通用地址加二维码与另外三种格式，只打印不重建；成员页只给成员打
cp_reset_tree
jq '.pageEnabled = true | .pageToken = "tok"' "${CP_ROOT}/carpool/state.json" >"${CP_ROOT}/carpool/s.tmp" && mv "${CP_ROOT}/carpool/s.tmp" "${CP_ROOT}/carpool/state.json"
_out=$(CP_SUBPORT=12345 run_cp 'subscribe() { echo REBUILT; }; carpoolShowMemberLinks alice full' 2>&1)
assert_equals "1|1|1|1|1|0" "$(grep -c "alice 的订阅地址：https://example.com:12345/s/${CP_ALICE_MD5}" <<<"${_out}")|$(grep -c "/s/default/${CP_ALICE_MD5}" <<<"${_out}")|$(grep -c "/s/clashMetaProfiles/${CP_ALICE_MD5}" <<<"${_out}")|$(grep -c "/s/sing-box/${CP_ALICE_MD5}" <<<"${_out}")|$(grep -c 'alice 的成员页' <<<"${_out}")|$(grep -c REBUILT <<<"${_out}")" \
    "订阅地址：通用地址、三种格式、成员页都在，不重建"
assert_equals "0|1" "$(CP_SUBPORT=12345 run_cp 'carpoolShowMemberLinks zed full' 2>&1 | grep -c '成员页')|$(CP_SUBPORT=12345 run_cp 'carpoolShowMemberLinks zed full' 2>&1 | grep -c 'zed 的订阅地址')" \
    "订阅地址：没纳入拼车的账号也有订阅地址，但没有成员页（给了也是 404）"
assert_contains "$(run_cp 'carpoolShowMemberLinks alice full' 2>&1)" "还没开通订阅" "订阅地址：没开通订阅时指到订阅设置"

# 用户管理与订阅设置：做完一项回到本层，0 或回车回上一级
MA_FN=$(sed -n '/^manageAccount() {/,/^}/p' install.sh)
_out=$(cp_menu '1\n2\n3\n4\n9\n0\n' "${MA_FN}; accountListMenu() { echo LIST; }; addUser() { echo ADD; }; carpoolMenu() { echo CARPOOL; }; subscribeSettingsMenu() { echo SUBSET; }; menu() { echo MAIN; }; configPath=x; manageAccount")
assert_equals "6|LIST|ADD|CARPOOL|SUBSET|1|MAIN|rc=0" "$(grep -c '^用户管理$' <<<"${_out}")|$(grep -E '^(LIST|ADD|CARPOOL|SUBSET)$' <<<"${_out}" | paste -sd'|' -)|$(grep -c '选择无效' <<<"${_out}")|$(grep -x MAIN <<<"${_out}")|$(grep -o 'rc=[0-9]*' <<<"${_out}")" \
    "用户管理：四项各转一次、每次回到本层，选错提示，0 回主菜单"
_out=$(cp_menu '1\n' "${MA_FN}; accountListMenu() { echo LIST; }; menu() { echo MAIN; }; configPath=x; manageAccount")
assert_equals "0|rc=0" "$(grep -cx MAIN <<<"${_out}")|$(grep -o 'rc=[0-9]*' <<<"${_out}")" "用户管理：输入读完就退出，不回主菜单"
_out=$(cp_menu '1\n2\n3\n0\n' 'subscribe() { echo "SUB [$1] [$2]"; }; addSubscribeMenu() { echo REMOTE; }; subscribeMergeExisting() { echo MERGE; }; subscribeIsMerged() { return 0; }; subscribeSettingsMenu')
assert_equals "SUB [] [true]|REMOTE|1|0|rc=0" "$(grep -E '^(SUB|REMOTE|MERGE)' <<<"${_out}" | paste -sd'|' -)|$(grep -c '选择无效' <<<"${_out}")|$(grep -c '^3\.' <<<"${_out}")|$(grep -o 'rc=[0-9]*' <<<"${_out}")" \
    "订阅设置：重建全部订阅问 salt、一人一行；已经并好时不列也不认第 3 项"
_out=$(cp_menu '3\n0\n' 'subscribeMergeExisting() { echo MERGE; }; subscribeIsMerged() { return 1; }; subscribeConfPort() { echo 12345; }; subscribeMergedHost() { echo 443; }; subscribeSettingsMenu')
assert_equals "2|MERGE" "$(grep -c '^3\.' <<<"${_out}")|$(grep -x MERGE <<<"${_out}")" "订阅设置：能并到节点端口时才列第 3 项"

# 静态钉住挂钩位置
HANDLE_XRAY_FN=$(sed -n '/^handleXray() {/,/^}/p' install.sh)
assert_equals "1" "$(grep -c 'ensureCarpoolXray' <<<"${HANDLE_XRAY_FN}")" "handleXray start 里挂了 ensureCarpoolXray"
assert_equals "1" "$(grep -c 'carpoolCollectBeforeStop' <<<"${HANDLE_XRAY_FN}")" "handleXray stop 里挂了采集钩子"
assert_equals "CarpoolCollect) carpoolCollectBeforeStop cronFunction checkForUpdates" \
    "$(sed -n '/^# 顶层入口分发/,$p' install.sh | grep -oE 'CarpoolCollect\)|carpoolCollectBeforeStop|cronFunction|checkForUpdates' | paste -sd' ' -)" \
    "入口：服务停止钩子 CarpoolCollect 与定时任务（在 cronFunction 里退出）都在更新检查之前分发：关机途中网络可能已断，GitHub 不通时 tick 不必等"
run_cs up up 'for f in ensureCarpoolXray legacyRoutingClear handleSingBox xrayChainSync; do
        eval "$f() { echo $f >>\"${PROXY_AGENT_DIR}/steps\"; }"
    done
    migrateChainEntryState() { echo migrateChainEntryState >>"${PROXY_AGENT_DIR}/steps"; chainEntryMigrated=true; }
    handleXray start' >/dev/null
assert_equals "ensureCarpoolXray migrateChainEntryState legacyRoutingClear handleSingBox xrayChainSync" "$(paste -sd' ' "${CS_ROOT}/steps")" \
    "handleXray start：拼车之后先转旧入口状态、清旧分流工具的文件（改了连 sing-box 一起重启），再整份生成路由（接了链式的连桥的出站一起）"
SUBSCRIBE_FN=$(sed -n '/^initSubscribeLocalConfig() {/,/^}/p;/^subscribePruneOrphans() {/,/^}/p;/^subscribeLocalHasEmptyHost() {/,/^}/p;/^remoteSubscribeCacheDir() {/,/^}/p;/^remoteSubscribeCachePrune() {/,/^}/p;/^subscribe() {/,/^}/p' install.sh)
assert_equals "1" "$(grep -c 'carpoolWritePlaceholders' <<<"${SUBSCRIBE_FN}")" "subscribe 末尾给停用成员补占位"
assert_equals "2" "$(grep -c 'wget -O "${_singboxTpl}" -q --timeout=15' <<<"${SUBSCRIBE_FN}")" "subscribe：sing-box 模板的两处 wget 带超时（cron 下不能挂死）"

# subscribe false true（carpoolRefreshSubscribe 走的静默重建）：三种格式都重建；模板拉不到时已有的 sing-box 配置不动
CP_ZED_MD5=$(printf 'zedtestsalt\n' | cp_md5)
CP_SUB_STUBS='readInstallProtocolType() { :; }; installSubscribe() { :; }
    showAccounts() {
        initSubscribeLocalConfig
        local n
        mkdir -p "${SUBSCRIBE_LOCAL_DIR}/default" "${SUBSCRIBE_LOCAL_DIR}/clashMeta" "${SUBSCRIBE_LOCAL_DIR}/sing-box"
        for n in alice zed; do
            echo "vless://${n}" >"${SUBSCRIBE_LOCAL_DIR}/default/${n}"
            echo "  - {name: ${n}}" >"${SUBSCRIBE_LOCAL_DIR}/clashMeta/${n}"
            echo "[{\"tag\": \"${n}-out\", \"type\": \"vless\"}]" >"${SUBSCRIBE_LOCAL_DIR}/sing-box/${n}"
        done
    }
    clashMetaConfig() { echo "$1" >"${SUBSCRIBE_DIR}/clashMetaProfiles/$2"; }'
CP_WGET_OK='wget() { local out; while [[ $# -gt 0 ]]; do [[ "$1" == -O ]] && out=$2; shift; done; echo "{\"outbounds\": [{\"tag\": \"select\", \"outbounds\": []}]}" >"${out}"; }'
cp_reset_tree
mkdir -p "${CP_ROOT}/subscribe/clashMetaProfiles"
echo stale >"${CP_ROOT}/subscribe/clashMeta/${CP_ALICE_MD5}"
echo placeholder >"${CP_ROOT}/subscribe/sing-box/${CP_ALICE_MD5}"
run_cp "${SUBSCRIBE_FN}; ${CP_SUB_STUBS}; ${CP_WGET_OK}; subscribe false true" >/dev/null 2>&1
assert_equals "proxies:|  - {name: zed}" "$(paste -sd'|' "${CP_ROOT}/subscribe/clashMeta/${CP_ZED_MD5}")" "subscribe 静默：别人的 clashMeta 文件也重建，不是删光了事"
assert_contains "$(cat "${CP_ROOT}/subscribe/clashMetaProfiles/${CP_ALICE_MD5}" 2>/dev/null)" "/s/clashMeta/${CP_ALICE_MD5}" "subscribe 静默：clashMetaProfiles 照常生成、指向重建的 clashMeta"
assert_equals '["select","alice-out"]|["alice-out"]' "$(jq -c '[.outbounds[].tag]' "${CP_ROOT}/subscribe/sing-box/${CP_ALICE_MD5}" 2>/dev/null)|$(jq -c '.outbounds[0].outbounds' "${CP_ROOT}/subscribe/sing-box/${CP_ALICE_MD5}" 2>/dev/null)" \
    "subscribe 静默：恢复的人的 sing-box 配置从占位换回真配置"
assert_equals "yes" "$([[ -s "${CP_ROOT}/subscribe/sing-box_profiles/${CP_ZED_MD5}" ]] && echo yes || echo no)" "subscribe 静默：sing-box_profiles 照常生成"
echo placeholder >"${CP_ROOT}/subscribe/sing-box/${CP_ALICE_MD5}"
run_cp "${SUBSCRIBE_FN}; ${CP_SUB_STUBS}; wget() { return 4; }; subscribe false true" >/dev/null 2>&1
assert_equals "placeholder" "$(cat "${CP_ROOT}/subscribe/sing-box/${CP_ALICE_MD5}")" "subscribe：模板拉不到时不动已有的 sing-box 配置"
assert_equals "proxies:" "$(head -1 "${CP_ROOT}/subscribe/clashMeta/${CP_ALICE_MD5}")" "subscribe：模板拉不到不影响 clashMeta 重建"
assert_equals "rc=1|rc=0" \
    "$(run_cp "${SUBSCRIBE_FN}; ${CP_SUB_STUBS}; wget() { return 4; }; subscribe false true >/dev/null 2>&1; echo rc=\$?" | tail -n 1)|$(run_cp "${SUBSCRIBE_FN}; ${CP_SUB_STUBS}; ${CP_WGET_OK}; subscribe false true >/dev/null 2>&1; echo rc=\$?" | tail -n 1)" \
    "subscribe：sing-box 那份没建成返回 1（拼车结算凭它留着待重建的标记），三种都建全了返回 0"
# 聚合其他机器的订阅：远端的 Clash 节点追加在本机的后面，不被本机那份盖掉
mkdir -p "${CP_ROOT}/subscribe_remote" && echo 'b.example:443:hk' >"${CP_ROOT}/subscribe_remote/remoteSubscribeUrl"
run_cp "${SUBSCRIBE_FN}; ${CP_SUB_STUBS}; ${CP_WGET_OK}"'; updateRemoteSubscribe() { echo "  - {name: $2_hk}" >>"${SUBSCRIBE_DIR}/clashMeta/$1"; }; subscribe false true' >/dev/null 2>&1
assert_equals "proxies:|  - {name: zed}|  - {name: zed_hk}" "$(paste -sd'|' "${CP_ROOT}/subscribe/clashMeta/${CP_ZED_MD5}")" \
    "subscribe（聚合了其他机器）：Clash 节点文件里本机与远端的节点都在"
# cp_sub_remote INPUT ARGS → 喂 INPUT 跑 subscribe ARGS，打印「说没说这次不更新|每个人交给 updateRemoteSubscribe 的模式」
cp_sub_remote() {
    local out
    rm -f "${CP_ROOT}/remote.calls"
    out=$(printf '%b' "$1" | run_cp "${SUBSCRIBE_FN}; ${CP_SUB_STUBS}; ${CP_WGET_OK}"'; updateRemoteSubscribe() { echo "$2:$3" >>"${PROXY_AGENT_DIR}/remote.calls"; }; subscribe '"$2" 2>&1)
    echo "$(grep -c '这次不更新' <<<"${out}")|$(sort -u "${CP_ROOT}/remote.calls" 2>/dev/null | paste -sd, -)"
}
assert_equals "0|alice:fetch,zed:fetch" "$(cp_sub_remote '\ny\n' '"" true')" "subscribe 手动重建：对「是否更新」答 y，去拉其他机器的"
assert_equals "1|alice:cached,zed:cached" "$(cp_sub_remote '\nn\n' '"" true')" "subscribe 手动重建：答 n 不去拉，只用上次拉到的，并说一声"
assert_equals "1|alice:cached,zed:cached" "$(cp_sub_remote '\n\n' '"" true')" "subscribe 手动重建：直接回车同答 n"
assert_equals "0|alice:fetch,zed:fetch" "$(cp_sub_remote '' 'false true')" "subscribe 静默：不问，照常去拉其他机器的"
rm -rf "${CP_ROOT}/subscribe_remote"
assert_equals "0|" "$(cp_sub_remote '\n' '"" true')" "subscribe 手动重建：没并其他机器时不问也不调"
unset -f cp_sub_remote

# 只装 16：通用订阅不收它，Clash 与 sing-box 订阅照常生成；入站里没有域名，链接用订阅自己的 server_name
DEFAULT_B64_FN=$(sed -n '/^defaultBase64Code() {/,/^}/p' install.sh)
CP_ST_ONLY='showAccounts() {
        initSubscribeLocalConfig
        mkdir -p "${SUBSCRIBE_LOCAL_DIR}/default" "${SUBSCRIBE_LOCAL_DIR}/clashMeta" "${SUBSCRIBE_LOCAL_DIR}/sing-box"
        defaultBase64Code shadowtls 8443 alice outerpw upsk serverkey www.example.org
    }
    readNginxSubscribe() { subscribePort=12345; subscribeType=https; subscribeDomain=sub.example.com; }
    currentHost='
cp_reset_tree
mkdir -p "${CP_ROOT}/subscribe/clashMetaProfiles"
run_cp "${SUBSCRIBE_FN}; ${DEFAULT_B64_FN}; ${CP_SUB_STUBS}; ${CP_ST_ONLY}; ${CP_WGET_OK}; subscribe false true" >/dev/null 2>&1
assert_equals "yes|0" "$([[ -f "${CP_ROOT}/subscribe/default/${CP_ALICE_MD5}" ]] && echo yes || echo no)|$(base64 -d <"${CP_ROOT}/subscribe/default/${CP_ALICE_MD5}" 2>/dev/null | grep -c .)" \
    "只装 16：通用订阅有这个地址、内容为空（解析器不认 shadow-tls）"
assert_equals '["shadowsocks","shadowtls"]' "$(jq -c '[.outbounds[] | select(.type == "shadowsocks" or .type == "shadowtls") | .type]' "${CP_ROOT}/subscribe/sing-box/${CP_ALICE_MD5}" 2>/dev/null)" \
    "只装 16：sing-box 订阅照常生成，节点带 detour"
assert_contains "$(cat "${CP_ROOT}/subscribe/clashMeta/${CP_ALICE_MD5}" 2>/dev/null)" "plugin: shadow-tls" "只装 16：Clash 节点文件照常生成"
assert_equals "https://sub.example.com:12345/s/clashMeta/${CP_ALICE_MD5}" "$(cat "${CP_ROOT}/subscribe/clashMetaProfiles/${CP_ALICE_MD5}" 2>/dev/null)" \
    "只装 16：Clash 配置引用的地址用订阅的域名，不是 https://:端口"
# HTTP 订阅（没有域名）：终端里的订阅地址与 Clash 配置引用的地址都是公网地址加订阅端口
for _addr in 203.0.113.9 2001:db8::9; do
    cp_reset_tree
    mkdir -p "${CP_ROOT}/subscribe/clashMetaProfiles"
    _out=$(CP_SUBPORT=12345 CP_SUBTYPE=http run_cp "${SUBSCRIBE_FN}; ${CP_SUB_STUBS}; ${CP_WGET_OK}; currentHost=; getPublicIP() { echo ${_addr}; }; subscribe true" 2>/dev/null)
    assert_equals "${_addr} 12345|${_addr} 12345" \
        "$(uri_host_port "$(grep -m1 -oE "url:http://[^[:space:]]*/s/${CP_ALICE_MD5}" <<<"${_out}")")|$(uri_host_port "$(cat "${CP_ROOT}/subscribe/clashMetaProfiles/${CP_ALICE_MD5}" 2>/dev/null)")" \
        "HTTP 订阅（公网地址 ${_addr}）：终端打印的订阅地址与 Clash 配置引用的地址，读回的主机与端口是本机地址与订阅端口"
done

# 取不到公网 IP 时节点地址是空的：这次不发布，已发布的原样留着（客户端一更新就全坏，旧的至少还能用）
cp_eh() {
    rm -rf "${CP_ROOT}/subscribe_local"; mkdir -p "${CP_ROOT}/subscribe_local/default" "${CP_ROOT}/subscribe_local/clashMeta" "${CP_ROOT}/subscribe_local/sing-box"
    printf '%s\n' "$2" >"${CP_ROOT}/subscribe_local/$1/alice"
    run_cp "${SUBSCRIBE_FN}; subscribeLocalHasEmptyHost && echo empty || echo ok" 2>/dev/null
}
assert_equals "ok" "$(cp_eh default 'vless://id@1.2.3.4:443?security=reality#a')" "空地址检查：正常的 IPv4 地址不算"
assert_equals "ok" "$(cp_eh default 'vless://id@[2001:db8::1]:443?security=reality#a')" "空地址检查：IPv6 地址不算"
assert_equals "empty" "$(cp_eh default 'vless://id@:443?security=reality#a')" "空地址检查：通用链接 @:端口"
assert_equals "empty" "$(cp_eh default 'ss://bWV0aG9k@:8443#a')" "空地址检查：SS 链接 @:端口"
assert_equals "empty" "$(cp_eh clashMeta '    server: ')" "空地址检查：Clash 的 server 为空"
assert_equals "ok" "$(cp_eh clashMeta '    server: 1.2.3.4')" "空地址检查：Clash 的 server 有值不算"
assert_equals "empty" "$(cp_eh sing-box '[{"tag":"a","server": "","server_port":443}]')" "空地址检查：sing-box 的 server 为空"
cp_reset_tree
mkdir -p "${CP_ROOT}/subscribe/clashMetaProfiles"
echo good-old >"${CP_ROOT}/subscribe/default/${CP_ALICE_MD5}"
echo good-old-clash >"${CP_ROOT}/subscribe/clashMeta/${CP_ALICE_MD5}"
CP_SUB_EMPTY='showAccounts() { initSubscribeLocalConfig; mkdir -p "${SUBSCRIBE_LOCAL_DIR}/default"; echo "vless://id@:443?security=reality#alice" >"${SUBSCRIBE_LOCAL_DIR}/default/alice"; }'
_out=$(run_cp "${SUBSCRIBE_FN}; ${CP_SUB_STUBS}; ${CP_SUB_EMPTY}; ${CP_WGET_OK}; subscribe false true; echo rc=\$?" 2>&1)
assert_equals "rc=1|good-old|good-old-clash" "$(grep -o 'rc=[0-9]*' <<<"${_out}")|$(cat "${CP_ROOT}/subscribe/default/${CP_ALICE_MD5}")|$(cat "${CP_ROOT}/subscribe/clashMeta/${CP_ALICE_MD5}")" \
    "subscribe：节点地址为空时不发布，已发布的原样留着"
assert_contains "${_out}" "取不到本机公网 IP" "subscribe：节点地址为空时说明原因"

# 订阅的版本标记：三种格式都重建了才记本版版本号；sing-box 模板拉不到、节点地址为空都不记，下次进菜单再建
CP_BUILT="${CP_ROOT}/subscribe_local/built_version"
cp_built() { if [[ -e "${CP_BUILT}" ]]; then cat "${CP_BUILT}"; else echo none; fi; }
cp_reset_tree
mkdir -p "${CP_ROOT}/subscribe/clashMetaProfiles"
run_cp "${SUBSCRIBE_FN}; ${CP_SUB_STUBS}; ${CP_WGET_OK}; SCRIPT_VERSION=v9.9.9; subscribe false true" >/dev/null 2>&1
assert_equals "v9.9.9" "$(cp_built)" "版本标记：完整重建后记下本版版本号"
rm -f "${CP_BUILT}"
run_cp "${SUBSCRIBE_FN}; ${CP_SUB_STUBS}; wget() { return 4; }; SCRIPT_VERSION=v9.9.9; subscribe false true" >/dev/null 2>&1
assert_equals "none" "$(cp_built)" "版本标记：sing-box 模板拉不到不记（旧的 sing-box 文件还在发）"
rm -f "${CP_BUILT}"
run_cp "${SUBSCRIBE_FN}; ${CP_SUB_STUBS}; ${CP_SUB_EMPTY}; ${CP_WGET_OK}; SCRIPT_VERSION=v9.9.9; subscribe false true" >/dev/null 2>&1
assert_equals "none" "$(cp_built)" "版本标记：节点地址为空、这次没发布不记"
cp_reset_tree
mkdir -p "${CP_ROOT}/subscribe/clashMetaProfiles"
echo good-old >"${CP_ROOT}/subscribe/sing-box/${CP_ALICE_MD5}"
CP_SUB_BADSB='showAccounts() {
        initSubscribeLocalConfig
        local n
        mkdir -p "${SUBSCRIBE_LOCAL_DIR}/default" "${SUBSCRIBE_LOCAL_DIR}/sing-box"
        for n in alice zed; do echo "vless://${n}" >"${SUBSCRIBE_LOCAL_DIR}/default/${n}"; done
        echo "[{\"tag\": \"zed-out\"}]" >"${SUBSCRIBE_LOCAL_DIR}/sing-box/zed"
        echo "{" >"${SUBSCRIBE_LOCAL_DIR}/sing-box/alice"
    }'
_out=$(run_cp "${SUBSCRIBE_FN}; ${CP_SUB_STUBS}; ${CP_SUB_BADSB}; ${CP_WGET_OK}; SCRIPT_VERSION=v9.9.9; subscribe false true" 2>&1)
assert_equals "none|good-old|zed-out" "$(cp_built)|$(cat "${CP_ROOT}/subscribe/sing-box/${CP_ALICE_MD5}")|$(jq -r '.outbounds[-1].tag' "${CP_ROOT}/subscribe/sing-box/${CP_ZED_MD5}" 2>/dev/null)" \
    "版本标记：个别人的 sing-box 订阅没合成也不记（他的留着上次的，别人照常建），下次再建"
assert_contains "${_out}" "alice 的 sing-box 订阅没生成成功" "subscribe：哪个人的 sing-box 订阅没合成，点名说出来"

# 标记从动手重建起就撤掉：原来已是本版的，这次没建全也不能留着，否则下次进菜单不补建
cp_reset_tree
mkdir -p "${CP_ROOT}/subscribe/clashMetaProfiles"
echo v9.9.9 >"${CP_BUILT}"
run_cp "${SUBSCRIBE_FN}; ${CP_SUB_STUBS}; wget() { return 4; }; SCRIPT_VERSION=v9.9.9; subscribe false true" >/dev/null 2>&1
assert_equals "none" "$(cp_built)" "版本标记：原来是本版、这次模板拉不到没建全，标记撤掉"
echo v9.9.9 >"${CP_BUILT}"
run_cp "${SUBSCRIBE_FN}; ${CP_SUB_STUBS}; ${CP_SUB_EMPTY}; ${CP_WGET_OK}; SCRIPT_VERSION=v9.9.9; subscribe false true" >/dev/null 2>&1
assert_equals "none" "$(cp_built)" "版本标记：原来是本版、这次节点地址为空没发布，标记撤掉"
run_cp "${SUBSCRIBE_FN}; ${CP_SUB_STUBS}; ${CP_WGET_OK}; SCRIPT_VERSION=v9.9.9; subscribe false true" >/dev/null 2>&1
assert_equals "v9.9.9" "$(cp_built)" "版本标记：再建一次建全了，记回本版"

_clashWriter=$(sed -n '/^clashMetaConfig() {/,/^}/p' install.sh)
for _publishDir in default clashMeta clashMetaProfiles; do
    cp_reset_tree
    mkdir -p "${CP_ROOT}/subscribe/clashMetaProfiles"
    rmdir "${CP_ROOT}/subscribe/${_publishDir}"
    echo v9.9.9 >"${CP_BUILT}"
    run_cp "${SUBSCRIBE_FN}; ${CP_SUB_STUBS}; ${CP_WGET_OK}; ${_clashWriter}; SCRIPT_VERSION=v9.9.9; subscribe false true" >/dev/null 2>&1
    assert_equals "1|none" "$?|$(cp_built)" "订阅发布：${_publishDir} 目录缺失时返回失败、撤掉建全标记"
done
cp_reset_tree
mkdir -p "${CP_ROOT}/subscribe/clashMetaProfiles"
for _publishStep in encode writeback; do
    echo v9.9.9 >"${CP_BUILT}"
    PUBLISH_STEP="${_publishStep}" run_cp "${SUBSCRIBE_FN}; ${CP_SUB_STUBS}; ${CP_WGET_OK}"'; set -o pipefail
        base64() {
            local nodes file
            nodes=$(cat)
            if [[ "${nodes}" == vless://alice ]]; then
                [[ "${PUBLISH_STEP}" != encode ]] || return 1
                file="${SUBSCRIBE_DIR}/default/$(carpoolSubscribeMd5 alice)"
                rm -f "${file}" && mkdir "${file}" || return 1
            fi
            printf "%s\n" "${nodes}" | command base64
        }
        SCRIPT_VERSION=v9.9.9; subscribe false true' >/dev/null 2>&1
    assert_equals "1|none|vless://zed" "$?|$(cp_built)|$(base64 -d <"${CP_ROOT}/subscribe/default/${CP_ZED_MD5}")" \
        "订阅发布：单人 default ${_publishStep} 失败要重建，其他账号照常发布"
done
_out=$(
    CP_ROOT="${MOCK_ROOT}/pa_default"; cp_reset_tree
    mkdir -p "${CP_ROOT}/subscribe/clashMetaProfiles"
    run_cp "${SUBSCRIBE_FN}; ${CP_SUB_STUBS}; ${CP_WGET_OK}; SCRIPT_VERSION=v9.9.9; subscribe false true" >/dev/null 2>&1
    printf '%s|%s' "$?" "$(cat "${CP_ROOT}/subscribe_local/built_version" 2>/dev/null)"
    for _id in "${CP_ALICE_MD5}" "${CP_ZED_MD5}"; do
        printf '|%s|%s|%s' "$(base64 -d 2>/dev/null <"${CP_ROOT}/subscribe/default/${_id}")" \
            "$(tail -1 "${CP_ROOT}/subscribe/clashMeta/${_id}")" "$(jq -r '.outbounds[-1].tag' "${CP_ROOT}/subscribe/sing-box/${_id}")"
    done
) 2>/dev/null
assert_equals '0|v9.9.9|vless://alice|  - {name: alice}|alice-out|vless://zed|  - {name: zed}|zed-out' "${_out}" \
    "订阅发布：安装根以 default 结尾时两个账号各自拿到三种格式"

# carpoolRefreshSubscribe：没建全返回 1 并说一声（调它的入口大多不看返回值）；建全了不出声；订阅没装就不建
cp_reset_tree
_out=$(CP_SUBPORT=12345 run_cp 'subscribe() { return 1; }; carpoolRefreshSubscribe; echo "rc=$?"' 2>&1)
assert_equals "rc=1|1" "$(tail -n 1 <<<"${_out}")|$(grep -c '订阅没能重建完，客户端拿到的可能还是这次改动之前的内容；下次运行 pasly 会再试' <<<"${_out}")" \
    "静默重建：没建全返回 1，黄字说出来并说明下次运行会再试"
assert_equals "rc=0" "$(CP_SUBPORT=12345 run_cp 'carpoolRefreshSubscribe; echo "rc=$?"' 2>&1)" "静默重建：建全了返回 0，不出声"
: >"${CP_CALLS}"
assert_equals "rc=0|0" "$(run_cp 'subscribe() { echo "subscribe $*" >>"${CP_CALLS}"; return 1; }; carpoolRefreshSubscribe; echo "rc=$?"' 2>&1)|$(cp_sub_calls)" \
    "静默重建：订阅没装（端口读不出）就不建、不提示"

# subscribeRebuildAfterUpgrade：标记不是本版才静默重建一次；没 salt、订阅没装、nginx 没跑、dry-run 跳过；没建完不记、下次再试
UPG_REBUILD_FN=$(sed -n '/^subscribeRebuildAfterUpgrade() {/,/^}/p' install.sh)
CP_RB_OK='subscribe() { echo "subscribe $*" >>"${CP_CALLS}"; echo "${SCRIPT_VERSION}" >"${SUBSCRIBE_BUILT_VERSION_FILE}"; }'
# cp_rb CMD → 订阅端口 12345、本版 v9.9.9，先跑 CMD 再调钩子；打印钩子的输出，subscribe 的调用记进 CP_CALLS
cp_rb() {
    : >"${CP_CALLS}"
    CP_SUBPORT=${CP_RB_PORT-12345} run_cp "${UPG_REBUILD_FN}; SCRIPT_VERSION=v9.9.9; $1; subscribeRebuildAfterUpgrade" 2>&1
}
cp_reset_tree
echo v1.0.0 >"${CP_BUILT}"
_out=$(cp_rb "${CP_RB_OK}")
assert_equals "subscribe false true|v9.9.9" "$(paste -sd'|' "${CP_CALLS}")|$(cp_built)" "升级重建：标记是旧版时沿用 salt 静默重建一次，记下本版"
assert_contains "${_out}" "订阅已按新版重建" "升级重建：告诉机主建好了"
_out=$(cp_rb "${CP_RB_OK}")
assert_equals "|" "$(paste -sd'|' "${CP_CALLS}")|${_out}" "升级重建：标记已是本版就什么都不做、不打印"
rm -f "${CP_BUILT}"
cp_rb "${CP_RB_OK}" >/dev/null
assert_equals "subscribe false true" "$(paste -sd'|' "${CP_CALLS}")" "升级重建：没有标记（这一版之前装的）也重建"
for _case in "salt|rm -f \"\${SUBSCRIBE_LOCAL_DIR}/subscribeSalt\"" "nginx|pgrep() { return 1; }" "dryrun|DRY_RUN=1" "nocore|coreKind="; do
    rm -f "${CP_BUILT}"
    cp_reset_tree
    _out=$(cp_rb "${CP_RB_OK}; ${_case#*|}")
    assert_equals "|none|" "$(paste -sd'|' "${CP_CALLS}")|$(cp_built)|${_out}" "升级重建：${_case%%|*} 那种情况跳过，不重建、不打印"
done
cp_reset_tree
_out=$(CP_RB_PORT= cp_rb "${CP_RB_OK}")
assert_equals "|none|" "$(paste -sd'|' "${CP_CALLS}")|$(cp_built)|${_out}" "升级重建：订阅没装或域名对不上（端口读不出）跳过"
cp_reset_tree
echo v1.0.0 >"${CP_BUILT}"
_out=$(cp_rb 'subscribe() { echo "subscribe $*" >>"${CP_CALLS}"; }')
assert_equals "subscribe false true|v1.0.0" "$(paste -sd'|' "${CP_CALLS}")|$(cp_built)" "升级重建：没建完不改标记"
assert_contains "${_out}" "下次运行 pasly 会再试" "升级重建：没建完说明下次运行再试"
cp_rb "${CP_RB_OK}" >/dev/null
assert_equals "subscribe false true|v9.9.9" "$(paste -sd'|' "${CP_CALLS}")|$(cp_built)" "升级重建：上次没建完，下次进来再建"
cp_reset_tree
echo v1.0.0 >"${CP_BUILT}"
cp_rb 'subscribe() { echo "subscribe $*" >>"${CP_CALLS}"; }; subscribeRebuildAfterUpgrade >/dev/null' >/dev/null
assert_equals "subscribe false true|v1.0.0" "$(paste -sd'|' "${CP_CALLS}")|$(cp_built)" "升级重建：同一次运行里没建完也只试一次，回主菜单不再整套重跑"
_menuFn=$(sed -n '/^menu() {/,/^}/p' install.sh)
assert_equals "mkdirTools aliasInstall subscribeRebuildAfterUpgrade" \
    "$(sed -n '/if ! isDryRun; then/,/fi/p' <<<"${_menuFn}" | grep -oE 'mkdirTools|aliasInstall|subscribeRebuildAfterUpgrade' | paste -sd' ' -)" \
    "菜单入口：建好目录之后、dry-run 以外跑升级重建"
# 纯 Xray 机换内核：新的在暂存目录里取齐才换上，全程读得到安装态；起内核与补建时 coreKind 要是 1（原文执行，下载、校验、起停与补建是桩）
UX_ROOT="${MOCK_ROOT}/update-xray.root"
XRAY_RESTART_FN=$(sed -n '/^restartXray() {/,/^}/p;/^xrayRestartAbort() {/,/^}/p' install.sh)
UX_FN=$(sed -n '/^readInstallType() {/,/^}/p;/^coreUpgradeAbort() {/,/^}/p;/^coreStageNew() {/,/^}/p;/^xrayFetch() {/,/^}/p;/^xrayReplaceWith() {/,/^}/p;/^updateXray() {/,/^}/p' install.sh)
UX_FN+=$'\n'"${XRAY_RESTART_FN}"
rm -rf "${UX_ROOT}" && mkdir -p "${UX_ROOT}/xray/conf"
echo '{"inbounds":[]}' >"${UX_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json"
printf '#!/bin/sh\necho "Xray 26.3.27 (Xray, Penetrates Everything.)"\n' >"${UX_ROOT}/xray/xray"
chmod +x "${UX_ROOT}/xray/xray"
printf managed >"${UX_ROOT}/xray/geosite.dat"
_out=$(env PROXY_AGENT_DIR="${UX_ROOT}" UX_FN="${UX_FN}" V2RAY_LANG=zh_CN bash -c '
    source lib/i18n.sh; source lib/constants.sh; source lib/utils.sh; source lib/json-utils.sh
    eval "${UX_FN}"
    resolveXrayVersion() { echo v26.11.9; }
    wget() { local d= a=; while [[ $# -gt 0 ]]; do [[ "$1" != -P ]] || d=$2; a=$1; shift; done; echo x >"${d}${a##*/}"; }
    extractXrayHash() { echo deadbeef; }
    verifySHA256() { return 0; }
    unzip() { printf "#!/bin/sh\necho Xray 26.11.9\n" >"${*: -1}/xray"; printf bundled >"${*: -1}/geosite.dat"; printf bundled >"${*: -1}/geoip.dat"; }
    handleXray() { echo "handleXray $1 coreKind=${coreKind}"; }
    subscribeRebuildAfterUpgrade() { echo "rebuild coreKind=${coreKind}"; }
    xrayCoreCPUVendor=Xray-linux-64 release=debian
    readInstallType
    updateXray <<<y' 2>&1)
assert_equals "handleXray start coreKind=1|rebuild coreKind=1" "$(grep -E '^(handleXray start|rebuild) ' <<<"${_out}" | paste -sd'|' -)" \
    "updateXray：纯 Xray 机换内核后重读安装态，起内核与订阅补建时 coreKind 是 1"
assert_equals "Xray 26.11.9|absent" "$("${UX_ROOT}/xray/xray")|$([[ -e "${UX_ROOT}/xray/xray.update-bak" ]] && echo present || echo absent)" \
    "updateXray：换上的是新二进制，备份删掉"
assert_equals "managed|bundled" "$(cat "${UX_ROOT}/xray/geosite.dat")|$(cat "${UX_ROOT}/xray/geoip.dat" 2>/dev/null)" \
    "updateXray：包里带的 geo 文件不盖掉机器上已有的（屏蔽大陆网站靠它与 sing-box 同源），机器上没有的才留下"
# 新内核起不来：换回备份再起旧的（刚崩过的服务状态由 handleXray 清），返回 1、不补建订阅。run_ux_fail [fail] → fail 时旧内核也起不来
run_ux_fail() {
    rm -rf "${UX_ROOT}" && mkdir -p "${UX_ROOT}/xray/conf"
    echo '{"inbounds":[]}' >"${UX_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json"
    printf '#!/bin/sh\necho "Xray 26.3.27 (Xray, Penetrates Everything.)"\n' >"${UX_ROOT}/xray/xray"
    chmod +x "${UX_ROOT}/xray/xray"
    env PROXY_AGENT_DIR="${UX_ROOT}" UX_FN="${UX_FN}" UX_OLD="${1:-}" V2RAY_LANG=zh_CN bash -c '
        source lib/i18n.sh; source lib/constants.sh; source lib/utils.sh; source lib/json-utils.sh
        eval "${UX_FN}"
        resolveXrayVersion() { echo v26.11.9; }
        wget() { local d= a=; while [[ $# -gt 0 ]]; do [[ "$1" != -P ]] || d=$2; a=$1; shift; done; echo x >"${d}${a##*/}"; }
        extractXrayHash() { echo deadbeef; }
        verifySHA256() { return 0; }
        unzip() { printf "#!/bin/sh\necho Xray 26.11.9\n" >"${*: -1}/xray"; }
        log() { echo "$*" >>"${PROXY_AGENT_DIR}/calls"; }
        xrayDaemonRunning() { return 1; }
        handleXray() {
            [[ "$1" == start ]] || { log "handleXray $1"; return 0; }
            log "start $("${XRAY_BIN}" | cut -d" " -f2)"
            [[ "$("${XRAY_BIN}")" == *26.3.27* && "${UX_OLD}" != fail ]] || exit 1
        }
        subscribeRebuildAfterUpgrade() { log rebuild; }
        echoContent() { log "$2"; }
        xrayCoreCPUVendor=Xray-linux-64 release=debian
        readInstallType
        updateXray <<<y; log "rc=$?"' >/dev/null 2>&1
    grep -E '^(handleXray|start|rebuild|rc=)| ---> 更新失败' "${UX_ROOT}/calls" | paste -sd'|' -
    echo "|$("${UX_ROOT}/xray/xray" | cut -d' ' -f2)|$([[ -e "${UX_ROOT}/xray/xray.update-bak" ]] && echo bak || echo nobak)"
}
assert_equals "handleXray stop|start 26.11.9| ---> 更新失败，在用的仍是更新前的二进制|start 26.3.27|rc=1 |26.3.27|nobak" \
    "$(run_ux_fail | paste -sd' ' -)" "updateXray（新内核起不来）：换回原来的二进制再起，返回 1、不补建订阅"
assert_equals "handleXray stop|start 26.11.9| ---> 更新失败，在用的仍是更新前的二进制|start 26.3.27|start 26.3.27 |26.3.27|nobak" \
    "$(run_ux_fail fail | paste -sd' ' -)" "updateXray（换回去的旧内核也起不来）：退出守卫只再试一次，盘上留的是旧二进制"
# 升级途中进程没了：下载、解包都在暂存目录里，这时在用的二进制没动过；换上之后、新内核起来之前掉线，退出守卫当场把旧二进制放回。
# run_ux_cut STAGE SIG → 在 STAGE（dl 下载 · unzip 解包写了一半 · swapped 换上之后、重启内核之前 · none 不打断）收到 SIG；打印盘上的版本与备份在不在，输出留在 ${UX_ROOT}/out
run_ux_cut() {
    rm -rf "${UX_ROOT}" && mkdir -p "${UX_ROOT}/xray/conf"
    echo '{"inbounds":[]}' >"${UX_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json"
    printf '#!/bin/sh\necho "Xray 26.3.27 (Xray, Penetrates Everything.)"\n' >"${UX_ROOT}/xray/xray"
    chmod +x "${UX_ROOT}/xray/xray"
    env PROXY_AGENT_DIR="${UX_ROOT}" UX_FN="${UX_FN}" UX_STAGE="$1" UX_SIG="$2" UX_NO_OUTPUT="${3:-}" V2RAY_LANG=zh_CN bash -c '
        source lib/i18n.sh; source lib/constants.sh; source lib/utils.sh; source lib/json-utils.sh
        eval "${UX_FN}"
        cutAt() { [[ "${UX_STAGE}" != "$1" ]] || { kill "-${UX_SIG}" "${BASHPID}"; sleep 2; }; }
        resolveXrayVersion() { echo v26.11.9; }
        wget() { cutAt dl; local d= a=; while [[ $# -gt 0 ]]; do [[ "$1" != -P ]] || d=$2; a=$1; shift; done; echo x >"${d}${a##*/}"; }
        extractXrayHash() { echo deadbeef; }
        verifySHA256() { return 0; }
        unzip() { printf "#!/bin/sh\necho Xray half\n" >"${*: -1}/xray"; cutAt unzip; printf "#!/bin/sh\necho Xray 26.11.9\n" >"${*: -1}/xray"; }
        xrayDaemonRunning() { [[ -s "${PROXY_AGENT_DIR}/running" ]]; }
        handleXray() {
            if [[ "$1" == stop ]]; then
                : >"${PROXY_AGENT_DIR}/running"
                [[ -z "${UX_NO_OUTPUT}" ]] || exec 1>&-
                cutAt swapped
            else
                "${XRAY_BIN}" >"${PROXY_AGENT_DIR}/running"
                if [[ "${UX_STAGE}" == started && "$("${XRAY_BIN}")" == *26.11.9* ]]; then kill "-${UX_SIG}" "${upgradePid}"; fi
            fi
        }
        subscribeRebuildAfterUpgrade() { :; }
        xrayCoreCPUVendor=Xray-linux-64 release=debian
        readInstallType
        (upgradePid=${BASHPID}; updateXray <<<y)' >"${UX_ROOT}/out" 2>&1
    echo "$?" >"${UX_ROOT}/rc"
    echo "$("${UX_ROOT}/xray/xray" 2>/dev/null | cut -d' ' -f2)|$([[ -e "${UX_ROOT}/xray/xray.update-bak" ]] && echo bak || echo nobak)"
}
ux_put_back_said() { grep -c "升级内核没做完，已把更新前的二进制放回：${UX_ROOT}/xray/xray" "${UX_ROOT}/out"; }
assert_equals "26.3.27|nobak|0" "$(run_ux_cut dl HUP)|$(ux_put_back_said)" "updateXray（下载时掉线）：在用的二进制一直在原处，没有东西要放回"
assert_equals "26.3.27|nobak" "$(run_ux_cut unzip TERM)" "updateXray（解到一半被停）：半截的新二进制只在暂存目录里，在用的还是旧的"
assert_equals "26.3.27|nobak|1" "$(run_ux_cut swapped HUP)|$(ux_put_back_said)" "updateXray（换上之后、重启内核之前掉线）：旧二进制当场放回并说一声"
assert_equals "26.11.9|nobak|0" "$(run_ux_cut none HUP)|$(ux_put_back_said)" "updateXray（没被打断）：换上新二进制，退出时不放回"
run_ux_cut swapped TERM >/dev/null
assert_equals "143|26.3.27|26.3.27" \
    "$(cat "${UX_ROOT}/rc")|$(awk '{print $2}' "${UX_ROOT}/running")|$("${UX_ROOT}/xray/xray" | cut -d' ' -f2)" \
    "Xray 升级停后中断：恢复旧二进制，用旧版本起服务，保留信号退出码"
run_ux_cut started TERM >/dev/null
assert_equals "143|26.3.27|26.3.27" \
    "$(cat "${UX_ROOT}/rc")|$(awk '{print $2}' "${UX_ROOT}/running")|$("${UX_ROOT}/xray/xray" | cut -d' ' -f2)" \
    "Xray 升级启动检查中断：在跑的版本与恢复后的二进制一致"
run_ux_cut swapped TERM closed >/dev/null
assert_equals "143|26.3.27" "$(cat "${UX_ROOT}/rc")|$(awk '{print $2}' "${UX_ROOT}/running")" \
    "Xray 升级中断且输出已关：写不出提示也用旧版起回服务"
rm -rf "${UX_ROOT}"

# sing-box 升级（菜单 16 → 2 → 1 与安装流程里的「是否更新」）：新版本起过一次才删备份，起不来换回旧版（原文执行，下载、解包、起停是桩）。
# run_su [MODE] → 打印起停与提示、返回码，再打印盘上版本、备份在不在、进程在不在。MODE：merge 新版合并不过（旧进程没停）、
# start 新版起不来、oldfail 新旧都起不来、dl 下载失败、cut 下载时掉线
SU_ROOT="${MOCK_ROOT}/update-singbox.root"
SU_FN=$(sed -n '/^readInstallType() {/,/^}/p;/^singBoxFragmentsHaveInbounds() {/,/^}/p;/^singBoxWanted() {/,/^}/p;/^singBoxInstalledVersion() {/,/^}/p;/^coreUpgradeAbort() {/,/^}/p;/^coreStageNew() {/,/^}/p;/^releaseAssetSHA256() {/,/^}/p;/^singBoxFetch() {/,/^}/p;/^installSingBox() {/,/^}/p' install.sh)
run_su() {
    rm -rf "${SU_ROOT}" && mkdir -p "${SU_ROOT}/sing-box/conf/config"
    echo '{}' >"${SU_ROOT}/sing-box/conf/config.json"
    echo '{"inbounds":[{"type":"vless"}]}' >"${SU_ROOT}/sing-box/conf/config/07_VLESS_vision_reality_inbounds.json"
    printf '#!/bin/sh\necho "sing-box version 1.13.0"\n' >"${SU_ROOT}/sing-box/sing-box"
    chmod +x "${SU_ROOT}/sing-box/sing-box"
    : >"${SU_ROOT}/daemon"
    env PROXY_AGENT_DIR="${SU_ROOT}" SU_FN="${SU_FN}" SU_MODE="${1:-}" V2RAY_LANG=zh_CN bash -c '
        source lib/i18n.sh; source lib/constants.sh; source lib/utils.sh; source lib/json-utils.sh
        eval "${SU_FN}"
        log() { echo "$*" >>"${PROXY_AGENT_DIR}/calls"; }
        curl() {
            local tag=1.14.6
            if [[ ( "${SU_MODE}" == drift || "${SU_MODE}" == retry ) && -f "${PROXY_AGENT_DIR}/queries" ]]; then tag=1.15.0; fi
            echo "${tag}" >>"${PROXY_AGENT_DIR}/queries"
            printf "[{\"tag_name\":\"v%s\",\"prerelease\":false,\"assets\":[{\"name\":\"sing-box-%s-linux-amd64.tar.gz\",\"digest\":\"sha256:%s\"}]}]\n" "${tag}" "${tag}" "${tag}"
        }
        wget() {
            local a d=
            [[ "${SU_MODE}" != dl ]] || return 1
            [[ "${SU_MODE}" != cut ]] || { kill -HUP "${BASHPID}"; sleep 2; }
            if [[ "${SU_MODE}" == retry && ! -f "${PROXY_AGENT_DIR}/tried" ]]; then touch "${PROXY_AGENT_DIR}/tried"; return 1; fi
            while [[ $# -gt 0 ]]; do [[ "$1" != -P ]] || d=$2; a=$1; shift; done
            echo x >"${d}${a##*/}"
        }
        verifySHA256() { [[ "${1##*/}" == "sing-box-$2-linux-amd64.tar.gz" ]]; }
        tar() {
            local d="${*: -1}" pkg="${3##*/}" ver
            pkg="${pkg%.tar.gz}"; ver="${pkg#sing-box-}"; ver="${ver%-linux-amd64}"
            mkdir -p "${d}${pkg}" && printf "#!/bin/sh\necho \"sing-box version %s\"\n" "${ver}" >"${d}${pkg}/sing-box"
        }
        singBoxDaemonRunning() { [[ -f "${PROXY_AGENT_DIR}/daemon" ]]; }
        handleSingBox() {
            local v; v=$(singBoxInstalledVersion)
            log "start ${v} coreKind=${coreKind}"
            case "${SU_MODE}:${v}" in
                merge:1.14.6) exit 1 ;;
                start:1.14.6 | oldfail:*) rm -f "${PROXY_AGENT_DIR}/daemon"; exit 1 ;;
            esac
            : >"${PROXY_AGENT_DIR}/daemon"
        }
        echoContent() { log "$2"; }
        singBoxCoreCPUVendor=-linux-amd64 release=debian prereleaseStatus=false
        if [[ "${SU_MODE}" == fresh ]]; then
            rm -f "${SINGBOX_BIN}"
            version=v26.11.9
        fi
        if [[ "${SU_MODE}" == retry ]]; then installSingBox 1 < <(printf "y\ny\n"); else installSingBox 1 <<<y; fi
        log "rc=$?"' >/dev/null 2>&1
    grep -E '^(start|rc=)| ---> 更新失败' "${SU_ROOT}/calls" | paste -sd'|' -
    echo "|$(singBoxVersionAt "${SU_ROOT}")|$([[ -e "${SU_ROOT}/sing-box/sing-box.update-bak" ]] && echo bak || echo nobak)|$([[ -e "${SU_ROOT}/daemon" ]] && echo running || echo stopped)"
}
singBoxVersionAt() { "$1/sing-box/sing-box" version | awk '{print $3}'; }
assert_equals "start 1.14.6 coreKind=2|rc=0 |1.14.6|nobak|running" "$(run_su | paste -sd' ' -)" \
    "sing-box 升级：取齐、换上之后在新版本上起一次，起来了才删备份"
assert_equals "start 1.14.6 coreKind=2| ---> 更新失败，在用的仍是更新前的二进制|rc=1 |1.13.0|nobak|running" "$(run_su merge | paste -sd' ' -)" \
    "sing-box 升级（新版合并不过）：换回旧二进制，旧进程照跑、不再重起，返回 1"
assert_equals "start 1.14.6 coreKind=2| ---> 更新失败，在用的仍是更新前的二进制|start 1.13.0 coreKind=2|rc=1 |1.13.0|nobak|running" \
    "$(run_su start | paste -sd' ' -)" "sing-box 升级（新版起不来）：换回旧二进制再起，返回 1"
assert_equals "start 1.14.6 coreKind=2| ---> 更新失败，在用的仍是更新前的二进制|start 1.13.0 coreKind=2|rc=1 |1.13.0|nobak|stopped" \
    "$(run_su oldfail | paste -sd' ' -)" "sing-box 升级（换回去的旧版也起不来）：返回 1，盘上留的是旧二进制"
assert_equals " ---> 更新失败，在用的仍是更新前的二进制|rc=1 |1.13.0|nobak|running" "$(run_su dl | paste -sd' ' -)" \
    "sing-box 升级（下载失败）：不起不停，在用的二进制没动过"
(run_su cut >/dev/null) 2>/dev/null
assert_equals "1.13.0|nobak|running|0" "$(singBoxVersionAt "${SU_ROOT}" 2>/dev/null)|$([[ -e "${SU_ROOT}/sing-box/sing-box.update-bak" ]] && echo bak || echo nobak)|$([[ -e "${SU_ROOT}/daemon" ]] && echo running || echo stopped)|$(grep -c '升级内核没做完，已把更新前的二进制放回' "${SU_ROOT}/calls")" \
    "sing-box 升级（下载时掉线）：在用的二进制一直在原处，没有东西要放回，旧进程照跑"
run_su drift >/dev/null
assert_equals "1.14.6|1.14.6|rc=0" \
    "$(paste -sd' ' "${SU_ROOT}/queries")|$(singBoxVersionAt "${SU_ROOT}")|$(tail -1 "${SU_ROOT}/calls")" \
    "sing-box 确认版本：确认期间发新版仍装屏幕上的版本，版本列表只取一次"
run_su retry >/dev/null
assert_equals "1.14.6|1.14.6|rc=0" \
    "$(paste -sd' ' "${SU_ROOT}/queries")|$(singBoxVersionAt "${SU_ROOT}")|$(tail -1 "${SU_ROOT}/calls")" \
    "sing-box 下载重试：沿用确认时的 tag 和资产摘要"
run_su fresh >/dev/null
assert_equals "1.14.6|1.14.6|rc=0" \
    "$(paste -sd' ' "${SU_ROOT}/queries")|$(singBoxVersionAt "${SU_ROOT}")|$(tail -1 "${SU_ROOT}/calls")" \
    "sing-box 新装版本：同一会话已有 Xray 的 tag 时仍取 sing-box 的版本"
rm -rf "${SU_ROOT}"

# 三个换核入口共用同一故障：旧二进制不能改成备份时，运行文件、旧备份和服务都要留在原处。
BACKUP_FNS=$(sed -n '/^installSingBox() {/,/^}/p;/^installXray() {/,/^}/p;/^xrayReplaceWith() {/,/^}/p;/^coreStageNew() {/,/^}/p;/^coreUpgradeAbort() {/,/^}/p' install.sh)
run_backup_denied() {
    env dir="${MOCK_ROOT}/backup-denied" entry="$1" BACKUP_FNS="${BACKUP_FNS}" XRAY_RESTART_FN="${XRAY_RESTART_FN}" bash <<'BACKUP_TEST'
    source lib/utils.sh
    rm -rf "${dir}" && mkdir -p "${dir}"
    XRAY_DIR="${dir}" SINGBOX_DIR="${dir}" XRAY_BIN="${dir}/xray" SINGBOX_BIN="${dir}/sing-box"
    bin="${XRAY_BIN}"; [[ "${entry}" != installSingBox ]] || bin="${SINGBOX_BIN}"
    printf '#!/bin/sh\necho old\n' >"${bin}" && chmod +x "${bin}"
    echo prior >"${bin}.update-bak"
    eval "${BACKUP_FNS}"$'\n'"${XRAY_RESTART_FN}"
    readInstallType() { :; }; singBoxInstalledVersion() { echo 1.13.0; }
    curl() { echo '[{"tag_name":"v1.14.6","prerelease":false}]'; }
    resolveXrayVersion() { echo v26.11.9; }
    xrayFetch() { echo new >"$2/xray"; }
    singBoxFetch() { printf '#!/bin/sh\necho sing-box version 1.14.6\n' >"$3/sing-box"; chmod +x "$3/sing-box"; }
    singBoxWanted() { return 0; }; fetchGeoFiles() { :; }; subscribeRebuildAfterUpgrade() { :; }
    handleXray() { echo "$1" >>"${dir}/service"; }; handleSingBox() { echo "$1" >>"${dir}/service"; }
    mv() { [[ "${*: -1}" != "${bin}.update-bak" ]] && command mv "$@"; }
    echoContent() { [[ "$1" != red ]] || echo "$2" >>"${dir}/error"; }; t() { echo "$1"; }
    prereleaseStatus=false lastInstallationConfig= SINGBOX_MIN_VERSION=1.12.0
    "${entry}" 1 <<<y >/dev/null 2>&1
    printf '%s %s %s %s %s\n' "$?" "$(tail -1 "${bin}")" "$(cat "${bin}.update-bak" 2>/dev/null)" \
        "$([[ -s "${dir}/error" ]] && echo error)" "$([[ ! -e "${dir}/service" ]] && echo untouched)"
BACKUP_TEST
}
for _entry in installXray xrayReplaceWith installSingBox; do
    assert_equals "1 echo old prior error untouched" "$(run_backup_denied "${_entry}")" \
        "${_entry} 备份改名失败：报错，保留在用的二进制和原有备份，不碰服务"
done

# 菜单 16 → 2：Xray 机上 sing-box 只跑链式与分流（没有 6 / 9）也进得去
SBM_ROOT="${MOCK_ROOT}/singbox-menu.root"
SBM_FN=$(sed -n '/^readInstallType() {/,/^}/p;/^singBoxFragmentsHaveInbounds() {/,/^}/p;/^singBoxVersionManageMenu() {/,/^}/p' install.sh)
# run_sbm FRAGMENT CHOICE → Xray 机（有 07）、sing-box 二进制在、片段只有 FRAGMENT 一个（SBM_LOG 非空时再加 log.json），菜单里选 CHOICE；
# 打印走到的桩与返回码，用 | 连起来
run_sbm() {
    rm -rf "${SBM_ROOT}" && mkdir -p "${SBM_ROOT}/xray/conf" "${SBM_ROOT}/sing-box/conf/config"
    touch "${SBM_ROOT}/xray/xray" "${SBM_ROOT}/sing-box/sing-box"
    echo '{"inbounds":[{"tag":"VLESSReality"}]}' >"${SBM_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json"
    echo "$1" >"${SBM_ROOT}/sing-box/conf/config/chain.json"
    [[ -z "${SBM_LOG:-}" ]] || echo "${SBM_LOG}" >"${SBM_ROOT}/sing-box/conf/config/log.json"
    printf '%s\n' "$2" | env PROXY_AGENT_DIR="${SBM_ROOT}" SBM_FN="${SBM_FN}" bash -c '
        source lib/i18n.sh; source lib/constants.sh; source lib/utils.sh
        eval "${SBM_FN}"
        echoContent() { :; }
        menu() { echo MAIN; }; installSingBox() { echo "INSTALL $1"; }; handleSingBox() { echo "SB $1"; }
        singBoxLog() { echo "LOG $1"; }; tail() { echo "TAIL $*"; }
        readInstallType
        singBoxVersionManageMenu 1; echo "rc=$?"' 2>&1 | paste -sd'|' -
}
SBM_CHAIN='{"inbounds":[{"type":"vless","tag":"chain_inbound","listen_port":40000}]}'
assert_equals "INSTALL 1|rc=0" "$(run_sbm "${SBM_CHAIN}" 1)" "sing-box 版本管理：Xray 机上只跑链式的 sing-box 进得去，选 1 升级"
assert_equals "SB start|rc=0" "$(run_sbm "${SBM_CHAIN}" 4)" "sing-box 版本管理：只跑链式时选 4 重启"
assert_equals "TAIL -f ${SBM_ROOT}/sing-box/conf/box.log|rc=0|yes" "$(run_sbm "${SBM_CHAIN}" 6)|$([[ -f "${SBM_ROOT}/sing-box/conf/box.log" ]] && echo yes)" \
    "sing-box 版本管理：只跑链式时日志在 sing-box/conf/box.log"
assert_equals "LOG true|rc=0" "$(SBM_LOG='{"log":{"disabled":false}}' run_sbm "${SBM_CHAIN}" 5)" "sing-box 版本管理：只跑链式时认得片段目录里开着的日志，选 5 是关"
assert_equals "MAIN" "$(run_sbm '{"outbounds":[{"type":"direct","tag":"direct"}]}' 1)" "sing-box 版本管理：片段里没有入站（sing-box 不用跑）时照旧说没装、回主菜单"
rm -rf "${SBM_ROOT}"

# --- 用量头：成员的用量写进 subscribe.conf include 的 map；用量变化每小时至多重载一次，成员、配额、到期变了立刻生效 ---
cp_reset_tree
printf '%s\n' '# proxy-agent subscribe.conf r3' 'map $uri $paSubUserinfo {' '}' 'server {' '    listen 12345 ssl;' '}' >"${CP_ROOT}/nginx/subscribe.conf"
CP_UI_FILE="${CP_ROOT}/subscribe_userinfo.map"
CP_ALICE_LINE() { printf '~/%s$ "upload=0; download=%s; total=%s; expire=%s";' "${CP_ALICE_MD5}" "$1" "$2" "$3"; }
cp_alice_total=$(cp_state '.members.alice.quotaBytes')
: >"${CP_CALLS}"
run_cp 'carpoolSyncUserinfo' >/dev/null 2>&1
assert_contains "$(cat "${CP_UI_FILE}")" "$(CP_ALICE_LINE 0 "${cp_alice_total}" 0)" "用量头：map 里有成员的 md5 与四个键"
assert_equals "2" "$(grep -c . "${CP_UI_FILE}")" "用量头：每个成员一行"
assert_equals "600" "$(stat -c %a "${CP_UI_FILE}" 2>/dev/null || stat -f %Lp "${CP_UI_FILE}")" "用量头：map 含订阅地址的 md5，只给 root 读"
assert_equals "nginx -t|nginx -s reload" "$(grep -E '^(nginx|handleNginx)' "${CP_CALLS}" | paste -sd'|' -)" "用量头：写完过 nginx -t 再 reload"
cp_ui_before=$(cat "${CP_UI_FILE}")
: >"${CP_CALLS}"
run_cp 'carpoolSyncUserinfo' >/dev/null 2>&1
assert_equals "" "$(cat "${CP_CALLS}")" "用量头：没变化就不写不重载"
jq '.members.alice.downBytes += 500' "${CP_ROOT}/carpool/state.json" >"${CP_ROOT}/carpool/state.json.t" && cat "${CP_ROOT}/carpool/state.json.t" >"${CP_ROOT}/carpool/state.json"
run_cp 'carpoolSyncUserinfo' >/dev/null 2>&1
assert_equals "${cp_ui_before}" "$(cat "${CP_UI_FILE}")" "用量头：一小时内只有用量变了，不动文件"
assert_equals "" "$(cat "${CP_CALLS}")" "用量头：一小时内只有用量变了，不重载"
touch -t 202001010000 "${CP_UI_FILE}"
run_cp 'carpoolSyncUserinfo' >/dev/null 2>&1
assert_contains "$(cat "${CP_UI_FILE}")" "$(CP_ALICE_LINE 1000 "${cp_alice_total}" 0)" "用量头：过了一小时写进新用量（billing=both 算 2 倍，全记在 download）"
assert_equals "nginx -t|nginx -s reload" "$(grep -E '^nginx' "${CP_CALLS}" | paste -sd'|' -)" "用量头：过了一小时才重载"
# 用量变少（清零、新一期）不等一小时：车主清完、成员刷新订阅看到的还是旧数字，会以为没清
cp_ui_set() { jq "$1" "${CP_ROOT}/carpool/state.json" >"${CP_ROOT}/carpool/state.json.t" && cat "${CP_ROOT}/carpool/state.json.t" >"${CP_ROOT}/carpool/state.json"; }
: >"${CP_CALLS}"
cp_ui_set '.members.alice.downBytes = 0'
run_cp 'carpoolSyncUserinfo' >/dev/null 2>&1
assert_contains "$(cat "${CP_UI_FILE}")" "$(CP_ALICE_LINE 0 "${cp_alice_total}" 0)" "用量头：用量变少一小时内也写进去"
assert_equals "nginx -t|nginx -s reload" "$(grep -E '^nginx' "${CP_CALLS}" | paste -sd'|' -)" "用量头：用量变少立刻重载"
cp_ui_set '.members.alice.downBytes = 500'
: >"${CP_CALLS}"
run_cp 'carpoolSyncUserinfo' >/dev/null 2>&1
assert_equals "$(CP_ALICE_LINE 0 "${cp_alice_total}" 0)|" "$(grep -F "${CP_ALICE_MD5}" "${CP_UI_FILE}")|$(cat "${CP_CALLS}")" "用量头：清零之后再涨，照样限成一小时一次"
touch -t 202001010000 "${CP_UI_FILE}" && run_cp 'carpoolSyncUserinfo' >/dev/null 2>&1
# map 内容没变时同步不重写，时间戳还留在 2020 年；摸成刚写过，才是「一小时内」
touch "${CP_UI_FILE}"
printf 'y\n' | run_cp 'carpoolResetUsage' >/dev/null 2>&1
assert_equals "0|$(CP_ALICE_LINE 0 "${cp_alice_total}" 0)" "$(cp_state '.members.alice.downBytes')|$(grep -F "${CP_ALICE_MD5}" "${CP_UI_FILE}")" "用量头：菜单里全员清零，map 跟着归零"
cp_ui_set '.members.alice.downBytes = 500'
touch -t 202001010000 "${CP_UI_FILE}" && run_cp 'carpoolSyncUserinfo' >/dev/null 2>&1
touch "${CP_UI_FILE}"
echo '{"stat": []}' >"${CP_STATS}"
cp_ui_set '.period = "2000-01-01"'
run_cp 'carpoolTick' >/dev/null 2>&1
assert_equals "0|$(CP_ALICE_LINE 0 "${cp_alice_total}" 0)" "$(cp_state '.members.alice.downBytes')|$(grep -F "${CP_ALICE_MD5}" "${CP_UI_FILE}")" "用量头：tick 换了新一期，map 跟着归零"
cp_ui_set '.members.alice.downBytes = 500'
: >"${CP_CALLS}"
jq '.members.alice.quotaBytes = 2048 | .members.alice.expire = "2026-11-04"' "${CP_ROOT}/carpool/state.json" >"${CP_ROOT}/carpool/state.json.t" && cat "${CP_ROOT}/carpool/state.json.t" >"${CP_ROOT}/carpool/state.json"
run_cp 'carpoolSyncUserinfo' >/dev/null 2>&1
assert_contains "$(cat "${CP_UI_FILE}")" "$(CP_ALICE_LINE 1000 2048 1793836799)" "用量头：配额、到期变了不等一小时"
assert_equals "nginx -t|nginx -s reload" "$(grep -E '^nginx' "${CP_CALLS}" | paste -sd'|' -)" "用量头：配额、到期变了立刻重载"
: >"${CP_CALLS}"
jq '.enabled = false' "${CP_ROOT}/carpool/state.json" >"${CP_ROOT}/carpool/state.json.t" && cat "${CP_ROOT}/carpool/state.json.t" >"${CP_ROOT}/carpool/state.json"
run_cp 'carpoolSyncUserinfo' >/dev/null 2>&1
assert_equals "" "$(cat "${CP_UI_FILE}")" "用量头：关了拼车 map 清空，头就不发了"
assert_equals "nginx -t|nginx -s reload" "$(grep -E '^nginx' "${CP_CALLS}" | paste -sd'|' -)" "用量头：关了拼车立刻重载"
# nginx 没在跑：只写文件，下次起来读新的；不能拉起它（tick 撞上安装流程停服的窗口会抢走 80 端口）
cp_reset_tree
printf '%s\n' 'map $uri $paSubUserinfo {' '}' 'server {' '    listen 12345 ssl;' '}' >"${CP_ROOT}/nginx/subscribe.conf"
: >"${CP_CALLS}"
run_cp 'pgrep() { return 1; }; carpoolSyncUserinfo' >/dev/null 2>&1
assert_contains "$(cat "${CP_UI_FILE}")" "${CP_ALICE_MD5}" "用量头：nginx 没在跑也写文件"
assert_equals "" "$(grep -E '^(nginx|handleNginx)' "${CP_CALLS}" || true)" "用量头：nginx 没在跑就不碰它"
# nginx -t 不过（用户自己的配置坏了）：不 reload
cp_reset_tree
printf '%s\n' 'map $uri $paSubUserinfo {' '}' 'server {' '    listen 12345 ssl;' '}' >"${CP_ROOT}/nginx/subscribe.conf"
: >"${CP_CALLS}"
CP_NGINX_T_RC=1 run_cp 'carpoolSyncUserinfo' >/dev/null 2>&1
assert_equals "nginx -t" "$(grep -E '^nginx' "${CP_CALLS}" | paste -sd'|' -)" "用量头：nginx -t 不过就不 reload"
# 旧模板不读这个文件：不白写、不白重载
cp_reset_tree
: >"${CP_CALLS}"
run_cp 'carpoolSyncUserinfo' >/dev/null 2>&1
assert_equals "no|" "$([[ -e "${CP_UI_FILE}" ]] && echo yes || echo no)|$(grep -E '^nginx' "${CP_CALLS}" || true)" "用量头：旧模板的机器不写也不重载"
RSC_FN=$(awk '/^subscribeConfMaps\(\) \{/{f=1} /^subscribeIsMerged\(\) \{/{f=0} f' install.sh)
assert_contains "${RSC_FN}" 'include ${PROXY_AGENT_DIR}/subscribe_userinfo*.map;' "用量头：模板用通配 include，文件缺失时 nginx -t 照过"
assert_equals "2" "$(grep -c 'add_header Subscription-Userinfo \\$paSubUserinfo;' <<<"${RSC_FN}")" "用量头：通用地址与定格式地址都带这个头"
assert_equals "${CP_ROOT}/subscribe_userinfo.map" "$(env PROXY_AGENT_DIR="${CP_ROOT}" bash -c 'source lib/constants.sh; printf %s "${SUBSCRIBE_USERINFO_MAP}"')" "用量头：常量里的路径与模板通配的文件名对得上"

# 「查看订阅」：回车沿用 salt，只有明确答 n 才换（换 salt 等于换掉所有人的订阅地址）
run_salt() {
    cp_reset_tree
    mkdir -p "${CP_ROOT}/subscribe/clashMetaProfiles"
    printf "$1" | run_cp "${SUBSCRIBE_FN}; ${CP_SUB_STUBS}; ${CP_WGET_OK}; readSubscribeSalt() { subscribeSalt=newsaltvalue; }; subscribe" >/dev/null 2>&1
    cat "${CP_ROOT}/subscribe_local/subscribeSalt"
}
assert_equals "testsalt" "$(run_salt '\n')" "查看订阅：回车沿用 salt"
assert_equals "testsalt" "$(run_salt 'y\n')" "查看订阅：答 y 沿用 salt"
assert_equals "newsaltvalue" "$(run_salt 'n\n')" "查看订阅：答 n 才换 salt"
assert_equals "newsaltvalue" "$(run_salt 'N\n')" "查看订阅：大写 N 也算"

# run_salt_stale INPUT KEY WGET → 预放三份旧配置，重建后检查每一份是否撤下、保留或重写。
run_salt_stale() {
    local d file key=$2 result=()
    cp_reset_tree
    mkdir -p "${CP_ROOT}/subscribe/clashMetaProfiles"
    for d in sing-box sing-box_profiles clashMetaProfiles; do echo old >"${CP_ROOT}/subscribe/${d}/${key}"; done
    printf '%b' "$1" | run_cp "${SUBSCRIBE_FN}; ${CP_SUB_STUBS}; $3; readSubscribeSalt() { subscribeSalt=newsaltvalue; }; subscribe" >/dev/null 2>&1
    for d in sing-box sing-box_profiles clashMetaProfiles; do
        file="${CP_ROOT}/subscribe/${d}/${key}"
        if [[ ! -f "${file}" ]]; then result+=(gone)
        elif [[ $(cat "${file}") == old ]]; then result+=(old)
        else result+=(rebuilt); fi
    done
    echo "${result[*]}"
}
assert_equals "gone gone gone" "$(run_salt_stale 'n\n' "${CP_ALICE_MD5}" "${CP_WGET_OK}")" "换 salt：旧地址的 sing-box、sing-box_profiles、clashMetaProfiles 一起删掉"
assert_equals "gone gone gone" "$(run_salt_stale '\n' "$(printf 'retiredtestsalt\n' | cp_md5)" "${CP_WGET_OK}")" \
    "沿用 salt：已消失账号的三份配置都撤下"
assert_equals "old rebuilt rebuilt" "$(run_salt_stale '\n' "${CP_ALICE_MD5}" 'wget() { return 4; }')" \
    "沿用 salt：模板下载失败，在册账号沿用旧 sing-box 配置，出站和 Clash 仍更新"
cp_reset_tree
_out=$(printf 'n\n' | run_cp "${SUBSCRIBE_FN}; ${CP_SUB_STUBS}; ${CP_SUB_EMPTY}; readSubscribeSalt() { subscribeSalt=newsaltvalue; }; subscribe; echo rc=\$?" 2>&1)
assert_equals "rc=1|testsalt" "$(grep -o 'rc=[0-9]*' <<<"${_out}")|$(cat "${CP_ROOT}/subscribe_local/subscribeSalt")" \
    "换 salt 但这次没发布：新 salt 不落盘，下次还认得出换过"

# Clash 配置发给每个用户：里面不能有 salt，有了它和别人的用户名就能算出别人的订阅地址
CMC_FN=$(sed -n '/^clashMetaConfig() {/,/^}/p' install.sh)
cp_reset_tree
mkdir -p "${CP_ROOT}/subscribe/clashMetaProfiles"
run_cp "${CMC_FN}; subscribeSalt=secretsalt42; clashMetaConfig https://sub.example.com:12345/s/clashMeta/${CP_ALICE_MD5} ${CP_ALICE_MD5}" >/dev/null 2>&1
_cmc=$(cat "${CP_ROOT}/subscribe/clashMetaProfiles/${CP_ALICE_MD5}" 2>/dev/null)
assert_equals "0|${CP_ALICE_MD5}_provider|./${CP_ALICE_MD5}_provider.yaml" \
    "$(grep -c secretsalt42 <<<"${_cmc}")|$(sed -n '/^proxy-providers:/{n;s/[ :]//g;p;}' <<<"${_cmc}")|$(awk '/^proxy-providers:/{f=1} f && $1 == "path:" {print $2; exit}' <<<"${_cmc}")" \
    "Clash 配置：provider 名与缓存路径用订阅地址的 md5，不带 salt"
assert_equals "$(grep -c '^    use:' <<<"${_cmc}")" "$(grep -A1 '^    use:' <<<"${_cmc}" | grep -c "^      - ${CP_ALICE_MD5}_provider$")" "Clash 配置：每个分组引用的都是这个 provider"

IRS_FN=$(sed -n '/^initRandomSalt() {/,/^}/p' install.sh)
_salt1=$(bash -c "${IRS_FN}; initRandomSalt")
_salt2=$(bash -c "${IRS_FN}; initRandomSalt")
assert_equals "yes" "$([[ "${_salt1}" =~ ^[0-9a-f]{32}$ && "${_salt1}" != "${_salt2}" ]] && echo yes || echo no)" \
    "随机 salt：32 位十六进制（128 bit），拿到自己地址的人离线穷举不出来"

rm -rf "${CP_ROOT}" "${_snap}" "${CP_TABLE}" "${CP_CALLS}" "${CP_STATS}"
echo ""

# ============================================================================
# resolveXrayVersion：默认钉版不联网；latest / prerelease 才查 GitHub
# ============================================================================

echo -e "${YELLOW}=== 测试 resolveXrayVersion ===${NC}"

RESOLVE_XRAY_FN=$(sed -n '/^resolveXrayVersion() {/,/^}/p' install.sh)
assert_not_empty "${RESOLVE_XRAY_FN}" "resolveXrayVersion：抽到函数原文"
assert_equals "yes" "$([[ "${XRAY_PINNED_VERSION}" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] && echo yes || echo no)" \
    "XRAY_PINNED_VERSION 是一个完整的 release 标签（${XRAY_PINNED_VERSION}）"

# 桩 curl：第一个参数是 fail 时模拟断网并记录被调用，否则回一份含稳定版与预览版的 release 列表
run_resolve_xray() (
    eval "${RESOLVE_XRAY_FN}"
    XRAY_RELEASES_STUB='[{"tag_name":"v26.10.29","prerelease":false},{"tag_name":"v26.9.30","prerelease":true},{"tag_name":"v26.3.27","prerelease":false}]'
    curl() { if [[ "${XRAY_CURL_MODE}" == "fail" ]]; then echo "CURL_CALLED" >&2; return 1; fi; printf '%s' "${XRAY_RELEASES_STUB}"; }
    XRAY_CURL_MODE="$2"
    resolveXrayVersion "$1" 2>&1
)
assert_equals "${XRAY_PINNED_VERSION}" "$(run_resolve_xray pinned fail)" "pinned：回钉住的标签且不联网（断网桩未被调用）"
assert_equals "${XRAY_PINNED_VERSION}" "$(run_resolve_xray "" ok)" "无参默认即 pinned"
assert_equals "v26.10.29" "$(run_resolve_xray latest ok)" "latest：取列表里第一个非预览版"
assert_equals "v26.9.30" "$(run_resolve_xray prerelease ok)" "prerelease：取列表里第一个预览版"
assert_equals "CURL_CALLED" "$(run_resolve_xray latest fail)" "latest：断网时真的去查了且不回任何标签，由调用方报错"

# 两个装核入口都只经 resolveXrayVersion 取版本：直接拼 API 的旧写法回潮就会绕过钉版
INSTALL_XRAY_FN=$(sed -n '/^installXray() {/,/^}/p;/^updateXray() {/,/^}/p' install.sh)
assert_equals "0" "$(grep -c 'api.github.com/repos/XTLS' <<<"${INSTALL_XRAY_FN}")" "installXray / updateXray 不再直接查 GitHub release 列表"
assert_equals "2" "$(grep -c 'resolveXrayVersion' <<<"${INSTALL_XRAY_FN}")" "installXray、updateXray 各一处经 resolveXrayVersion 取版本"

echo ""

# handleSingBox start 也用来重启：先合并、过了才停旧进程；合并不出来时在跑的那个不动（原文执行，systemctl 与进程桩掉）
HS_FN=$(sed -n '/^handleSingBox() {/,/^}/p;/^singBoxAutostart() {/,/^}/p;/^chainRestartSingBox() {/,/^}/p;/^installAbortRestore() {/,/^}/p' install.sh)
IG_RECOVERY_FNS=$(sed -n '/^restorePriorConfig() {/,/^}/p;/^installAbortCleanup() {/,/^}/p' install.sh)
HS_FN+=$'\n'"${IG_RECOVERY_FNS}"$'\n'"$(sed -n '/^bootStartup() {/,/^}/p;/^installSingBoxService() {/,/^}/p;/^writeSingBoxSystemdUnit() {/,/^}/p' install.sh)"
# ensureSingBoxInstalled 的配置模板里有顶格的 }，取到下一个函数为止。
HS_FN+=$'\n'"$(sed -n '/^ensureSingBoxInstalled() {/,/^generateChainKey() {/ { /^generateChainKey() {/!p; }' install.sh)"
HS_DIR="${MOCK_ROOT}/hs"
# run_hs RUNNING MERGE_RC → 打印 systemctl 的调用序列与退出码
run_hs() {
    rm -rf "${HS_DIR}" && mkdir -p "${HS_DIR}/systemd" "${HS_DIR}/init.d"
    [[ -z "$1" ]] || : >"${HS_DIR}/running"
    env HS_FN="${HS_FN}" HS_DIR="${HS_DIR}" HS_MERGE_RC="$2" HS_ACTION="${3:-start}" release="${4:-debian}" HS_UNIT="$5" bash -c '
        eval "$(sed -e "s|/etc/systemd/system/|${HS_DIR}/systemd/|g" -e "s|/etc/init.d/|${HS_DIR}/init.d/|g" <<<"${HS_FN}")"
        PROXY_AGENT_DIR="${HS_DIR}" SINGBOX_DIR="${HS_DIR}/sing-box" SINGBOX_CONF_DIR="${HS_DIR}/conf"
        SINGBOX_BIN="${HS_DIR}/binary" SINGBOX_FRAGMENT_DIR="${HS_DIR}/conf/config" SINGBOX_MERGED_CONFIG="${HS_DIR}/conf/config.json"
        XRAY_CONF_DIR="${HS_DIR}/xconf" INSTALL_GUARD_DIR="${HS_DIR}/guard" nginxConfigPath=
        installAbortXrayPid= installAbortSingBoxPid=1 installAbortNginxPids= installAbortHadSnapshot= installAbortAbsent=()
        installAbortCoreFiles() { :; }; xrayDaemonPid() { :; }; singBoxDaemonPid() { :; }
        touch "${SINGBOX_BIN}"
        if [[ -n "${HS_UNIT}" ]]; then
            echo "${HS_UNIT}" >"${HS_DIR}/systemd/sing-box.service"
        elif [[ "${HS_ACTION}" != prepare ]]; then
            if [[ "${release}" == alpine ]]; then touch "${HS_DIR}/init.d/sing-box"; else touch "${HS_DIR}/systemd/sing-box.service"; fi
        fi
        for f in ensureAlpineProcps ownCoreBinary labelCoreBinary ensureOpenrcNofile markCoreStarted echoContent t; do eval "$f() { :; }"; done
        sleep() { :; }
        find() { echo systemctl; }; nginxPids() { :; }; xrayDaemonRunning() { return 1; }
        singBoxDaemonRunning() { [[ -e "${HS_DIR}/running" ]]; }
        singBoxMergeConfig() { echo merge >>"${HS_DIR}/calls"; return "${HS_MERGE_RC}"; }
        systemctl() {
            case "$1" in
                is-enabled) [[ -f "${HS_DIR}/enabled" ]]; return ;;
                enable) touch "${HS_DIR}/enabled"; return ;;
            esac
            echo "$1" >>"${HS_DIR}/calls"
            case "$1" in start) : >"${HS_DIR}/running" ;; stop) rm -f "${HS_DIR}/running" ;; esac
        }
        rc-update() { [[ "$1" == add ]] && touch "${HS_DIR}/enabled"; }
        rc-service() { [[ "$2" != start ]] || touch "${HS_DIR}/running"; }
        case "${HS_ACTION}" in
            start) (handleSingBox start) ;;
            prepare) ensureSingBoxInstalled ;;
            install) installSingBoxService 1 ;;
            wizard) chainRestartSingBox ;;
            restore) installAbortRestore ;;
        esac >/dev/null 2>&1; echo "rc=$?" >>"${HS_DIR}/calls"'
    paste -sd' ' "${HS_DIR}/calls"
    [[ -e "${HS_DIR}/running" ]] && echo up || echo down
}
assert_equals "merge stop start rc=0|up" "$(run_hs yes 0 | paste -sd'|' -)" "handleSingBox start（在跑）：先合并，再停旧的、起新的"
assert_equals "merge rc=1|up" "$(run_hs yes 1 | paste -sd'|' -)" "handleSingBox start（在跑、合并失败）：不停旧进程，它按原配置继续服务"
assert_equals "merge start rc=0|up" "$(run_hs "" 0 | paste -sd'|' -)" "handleSingBox start（没在跑）：合并后启动"
assert_equals "merge rc=1|down" "$(run_hs "" 1 | paste -sd'|' -)" "handleSingBox start（没在跑、合并失败）：不启动，退出 1"
assert_equals "off" "$([[ -e "${HS_DIR}/enabled" ]] && echo on || echo off)" "sing-box 合并失败：未开自启"
for _init in debian alpine; do
    run_hs "" 0 prepare "${_init}" >/dev/null
    assert_equals "ready off" \
        "$([[ -f "${HS_DIR}/systemd/sing-box.service" || -x "${HS_DIR}/init.d/sing-box" ]] && echo ready) $([[ ! -e "${HS_DIR}/enabled" ]] && echo off)" \
        "sing-box 向导只建服务（${_init}）：放弃配置时自启仍关着"
    for _action in wizard restore; do
        run_hs "" 0 "${_action}" "${_init}" >/dev/null
        assert_equals "up on" \
            "$([[ -f "${HS_DIR}/running" ]] && echo up) $([[ -f "${HS_DIR}/enabled" ]] && echo on)" \
            "sing-box 旁挂 ${_action}（${_init}）：起回进程也恢复开机自启"
    done
done
_unitFile="${MOCK_ROOT}/installed-sing-box.service"
_out=$(run_hs "" 0 install debian "owner unit" | paste -sd'|' -)
cp "${HS_DIR}/systemd/sing-box.service" "${_unitFile}"
assert_equals "daemon-reload rc=0|down|enabled|ExecStart=${HS_DIR}/binary run -c ${HS_DIR}/conf/config.json|ExecReload=/bin/kill -HUP \$MAINPID" \
    "${_out}|$([[ -f "${HS_DIR}/enabled" ]] && echo enabled)|$(grep '^ExecStart=' "${_unitFile}")|$(grep '^ExecReload=' "${_unitFile}")" \
    "sing-box systemd 主安装：重写已有单元，配置启动和重载命令，启用自启"
for _seed in "" "ExecStart=/opt/v2ray-agent/sing-box"; do
    _out=$(run_hs "" 0 prepare debian "${_seed}" | paste -sd'|' -)
    assert_equals "daemon-reload rc=0|down|same" \
        "${_out}|$([[ ! -e "${HS_DIR}/enabled" ]] && cmp -s "${_unitFile}" "${HS_DIR}/systemd/sing-box.service" && echo same)" \
        "sing-box systemd 链式安装（${_seed:-缺单元}）：写出与主安装逐字相同的单元，只重读"
done
_out=$(run_hs "" 0 prepare debian "owner unit" | paste -sd'|' -)
assert_equals "rc=0|down|owner unit" "${_out}|$(cat "${HS_DIR}/systemd/sing-box.service")" \
    "sing-box systemd 链式安装：保留已有单元和自启状态"
rm -rf "${HS_DIR}"

# 内核崩过之后再起：服务管理器还记着那次崩溃（OpenRC 停在 crashed，start 只说已经起了；systemd 连崩撞上启动上限，start 被拒）。
# 原文执行，两种服务管理器按这个行为桩掉。run_crashed CORE INIT → CORE 是 xray / singbox，INIT 是 openrc / systemd，打印 rc 与进程起没起来
CRASHED_FNS=$(sed -n '/^handleXray() {/,/^}/p;/^handleSingBox() {/,/^}/p' install.sh)
CRASHED_DIR="${MOCK_ROOT}/crashed"
run_crashed() {
    rm -rf "${CRASHED_DIR}" && mkdir -p "${CRASHED_DIR}/systemd" "${CRASHED_DIR}/init.d"
    if [[ "$2" == systemd ]]; then
        : >"${CRASHED_DIR}/systemd/xray.service"; : >"${CRASHED_DIR}/systemd/sing-box.service"; echo limit >"${CRASHED_DIR}/svc"
    else
        : >"${CRASHED_DIR}/init.d/xray"; : >"${CRASHED_DIR}/init.d/sing-box"; echo crashed >"${CRASHED_DIR}/svc"
    fi
    env CRASHED_FNS="${CRASHED_FNS}" CRASHED_DIR="${CRASHED_DIR}" CRASHED_INIT="$2" CRASHED_CORE="$1" bash -c '
        eval "$(sed -e "s|/etc/systemd/system/|${CRASHED_DIR}/systemd/|g" -e "s|/etc/init.d/|${CRASHED_DIR}/init.d/|g" <<<"${CRASHED_FNS}")"
        for f in ownCoreBinary labelCoreBinary ensureOpenrcNofile removeLegacyAllowInsecure ensureXrayLogPaths ensureXrayAccessLog ensureXrayOcspOff ensureRealityMinClientVer ensureXrayHandshakePolicy ensureXhttpNginxUpload ensureHttpRedirectTarget \
            ensureXrayDirectStrategy ensureXrayDirectFinalRules ensureXrayTrustedXff ensureCorePortTargets ensureCarpoolXray migrateChainEntryState \
            legacyRoutingClear xrayChainSync singBoxMergeConfig ensureAlpineProcps markCoreStarted singBoxAutostart echoContent journalctl sleep; do eval "$f() { :; }"; done
        find() { [[ "${CRASHED_INIT}" == systemd ]] && echo found; }
        xrayDaemonRunning() { [[ -e "${CRASHED_DIR}/up" ]]; }
        singBoxDaemonRunning() { [[ -e "${CRASHED_DIR}/up" ]]; }
        svcStart() {
            case "$(cat "${CRASHED_DIR}/svc")" in
                crashed) echo "already started" ;;
                limit) return 1 ;;
                *) echo started >"${CRASHED_DIR}/svc"; : >"${CRASHED_DIR}/up" ;;
            esac
        }
        rc-service() { case "$2" in start) svcStart ;; zap) echo stopped >"${CRASHED_DIR}/svc" ;; esac; }
        systemctl() { case "$1" in start) svcStart ;; reset-failed) echo stopped >"${CRASHED_DIR}/svc" ;; esac; }
        if [[ "${CRASHED_CORE}" == xray ]]; then (handleXray start); else (handleSingBox start); fi >/dev/null 2>&1
        echo "rc=$?"'
    [[ -e "${CRASHED_DIR}/up" ]] && echo up || echo down
}
assert_equals "rc=0 up" "$(run_crashed xray openrc | paste -sd' ' -)" "handleXray start（OpenRC 上崩过、停在 crashed）：照样把 Xray 起来"
assert_equals "rc=0 up" "$(run_crashed xray systemd | paste -sd' ' -)" "handleXray start（systemd 上连崩撞了启动上限）：照样把 Xray 起来"
assert_equals "rc=0 up" "$(run_crashed singbox openrc | paste -sd' ' -)" "handleSingBox start（OpenRC 上崩过、停在 crashed）：照样把 sing-box 起来"
rm -rf "${CRASHED_DIR}"

# ============================================================================
# reloadCore：Xray 内核上旁挂的 sing-box 片段里有入站就跟着重启，一个不剩就停掉
# ============================================================================

echo -e "${YELLOW}=== 测试 reloadCore 的分派 ===${NC}"

RELOAD_FN=$(sed -n '/^singBoxFragmentsHaveInbounds() {/,/^}/p;/^singBoxWanted() {/,/^}/p;/^sidecarBlocksReload() {/,/^}/p;/^reloadCore() {/,/^}/p;/^singBoxDaemonPid() {/,/^}/p;/^singBoxDaemonRunning() {/,/^}/p;/^xrayDaemonPid() {/,/^}/p;/^xrayDaemonRunning() {/,/^}/p' install.sh)
assert_equals "8" "$(grep -c '^[a-zA-Z]*() {$' <<<"${RELOAD_FN}")" "reloadCore：抽到八个函数原文"
RELOAD_DIR="${MOCK_ROOT}/reload"
RELOAD_CALLS="${MOCK_ROOT}/reload_calls"

# run_reload CORE SIDECAR6_9 RUNNING → 在干净 bash 里以 RELOAD_DIR 为安装根跑 reloadCore，打印启停调用序列（空格分隔）；
# 调用记在文件里，reloadCore 中途 exit 也留得下，退出码非零时最后加一项 rc=N。
# RUNNING 非空是 sing-box 在跑；Xray 默认在跑，R_XRAY_DOWN 非空时没在跑（调用方先把它停了）
run_reload() {
    : >"${RELOAD_CALLS}"
    env PROXY_AGENT_DIR="${RELOAD_DIR}" RELOAD_FN="${RELOAD_FN}"$'\n'"${XRAY_RESTART_FN}" R_CALLS="${RELOAD_CALLS}" R_CORE="$1" R_SIDECAR="$2" RUNNING="$3" \
        R_MERGE_RC="${R_MERGE_RC:-0}" R_XRAY_DOWN="${R_XRAY_DOWN:-}" bash -c '
        source lib/constants.sh; source lib/utils.sh
        eval "${RELOAD_FN}"
        readInstallType() { coreKind="${R_CORE}"; singBoxConfigPath="${R_SIDECAR}"; currentInstallProtocolType=",7,"; }
        handleXray() { echo "xray-$1" >>"${R_CALLS}"; }
        handleSingBox() { echo "singbox-$1" >>"${R_CALLS}"; }
        singBoxAutostart() { [[ "$1" != off ]] || echo autostart-off >>"${R_CALLS}"; }
        singBoxMergeConfig() { echo merge >>"${R_CALLS}"; return "${R_MERGE_RC}"; }
        echoContent() { :; }; t() { :; }
        pgrep() { if [[ "$*" == *"ray run -confdir"* ]]; then [[ -z "${R_XRAY_DOWN}" ]]; else [[ -n "${RUNNING}" ]]; fi && echo 4242; }
        (reloadCore) >/dev/null' || echo "rc=$?" >>"${RELOAD_CALLS}"
    paste -sd' ' - <"${RELOAD_CALLS}"
}
reload_tree() { # FRAGMENT_JSON... → 重建安装根下的 sing-box 二进制与片段目录
    local dir="${RELOAD_DIR}/sing-box/conf/config" i=0 f
    rm -rf "${RELOAD_DIR}" && mkdir -p "${dir}" && touch "${RELOAD_DIR}/sing-box/sing-box"
    for f in "$@"; do printf '%s\n' "${f}" >"${dir}/$((i++))_frag.json"; done
}
rm -rf "${RELOAD_DIR}"
assert_equals "xray-stop xray-start autostart-off" "$(run_reload 1 "" "")" "Xray 内核、没装 sing-box：只重启 Xray（关自启在没有服务文件时什么都不做）"
reload_tree '{"log":{"level":"info"}}' '{"inbounds":[{"type":"socks","tag":"chain_bridge_in"}]}' '{"outbounds":[{"type":"direct"}]}'
assert_equals "xray-stop xray-start singbox-start" "$(run_reload 1 "" "")" "Xray 内核、片段里有链式的桥：连旁挂的 sing-box 一起重启"
reload_tree '{"log":{"level":"info"}}' '{"inbounds":[]}' '{"outbounds":[{"type":"direct"}]}'
assert_equals "xray-stop xray-start singbox-stop autostart-off" "$(run_reload 1 "" yes)" "Xray 内核、片段里一个入站都不剩、sing-box 还在跑：停掉它，并关掉开机自启（否则重启后起一个空 sing-box）"
assert_equals "xray-stop xray-start autostart-off" "$(run_reload 1 "" "")" "Xray 内核、没有入站、sing-box 也没在跑：不启停它，只确保自启关着"
reload_tree '{"inbounds":[' '{"outbounds":[]}'
assert_equals "merge xray-stop xray-start singbox-start" "$(run_reload 1 "" yes)" "片段读不懂：照常重启，让合并去报错，不当成没东西停掉"
reload_tree '{"inbounds":[{"type":"socks","tag":"chain_bridge_in"}]}'
_reloadOut=$(R_MERGE_RC=1 run_reload 1 "" yes)
assert_equals "rc=1|merge|" "$(grep -o 'rc=[0-9]*' <<<"${_reloadOut}")|$(grep -o merge <<<"${_reloadOut}")|$(grep -oE '(xray|singbox)-[a-z]+' <<<"${_reloadOut}" | paste -sd' ' -)" \
    "Xray 内核、旁挂的 sing-box 在跑、新配置合并不出来：返回 1，先做了合并预检，Xray 与 sing-box 都没被停、没被启（Xray 换了而 sing-box 没换，按账号走的出口会对不上）"
assert_equals "xray-stop xray-start singbox-start" "$(R_MERGE_RC=1 R_XRAY_DOWN=1 run_reload 1 "" yes)" \
    "同上、但 Xray 没在跑（调用方停了它）：不拦，照常把 Xray 拉起来，合并不过留给 sing-box 那一步去报（拦了就是把 Xray 留在停着）"
reload_tree '{"outbounds":[]}'
assert_equals "xray-stop xray-start singbox-start" "$(run_reload 1 "${RELOAD_DIR}/sing-box/conf/config/" "")" "Xray 内核装了 6 / 9（singBoxConfigPath 非空）：照旧重启"
assert_equals "singbox-start" "$(run_reload 2 "${RELOAD_DIR}/sing-box/conf/config/" "")" "sing-box 内核：只重启 sing-box"

RESTART_CALLERS=$(sed -n '/^singBoxMergeConfig() {/,/^}/p;/^configureXrayForMultiChain() {/,/^}/p;/^xrayChainUnwire() {/,/^}/p' install.sh)
run_restart_cut() (
    local dir="${MOCK_ROOT}/restart-cut" rc
    mkdir -p "${dir}"
    printf 'up\n' >"${dir}/state"; : >"${dir}/attempts"; : >"${dir}/chain_outbound.json"
    { env CUT_DIR="${dir}" CUT_FNS="${RELOAD_FN}"$'\n'"${XRAY_RESTART_FN}"$'\n'"${RESTART_CALLERS}" bash -c '
        source lib/utils.sh; eval "${CUT_FNS}"
        XRAY_CONF_DIR="${CUT_DIR}" SINGBOX_CONF_DIR="${CUT_DIR}" SINGBOX_FRAGMENT_DIR="${CUT_DIR}"
        SINGBOX_MERGED_CONFIG="${CUT_DIR}/merged.json" SINGBOX_BIN="${CUT_DIR}/sing-box" coreKind=1
        readInstallType() { :; }; sidecarBlocksReload() { return 1; }; singBoxWanted() { return 1; }
        singBoxDaemonRunning() { return 1; }; singBoxAutostart() { :; }
        migrateChainEntryState() { :; }; legacyRoutingClear() { legacyRoutingCleared=true; }
        chainWiringSync() { :; }; echoContent() { :; }; t() { :; }
        xrayDaemonRunning() { [[ "$(cat "${CUT_DIR}/state")" == up ]]; }
        handleXray() {
            if [[ "$1" == stop ]]; then
                echo down >"${CUT_DIR}/state"
                [[ "${mode}" == fail ]] || kill "-${sig}" "${BASHPID}"
            else
                if [[ "${mode}" == fail && ! -s "${CUT_DIR}/attempts" ]]; then
                    echo 1 >>"${CUT_DIR}/attempts"; echo diagnostic; exit 1
                fi
                echo up >"${CUT_DIR}/state"; echo diagnostic
            fi
        }
        mode=$2 sig=$3
        if [[ "$1" == renewal ]]; then
            (reloadCore)
            rc=$?
            cat "${CUT_DIR}/state" >"${CUT_DIR}/after-child"
            exit "${rc}"
        fi
        "$1"' _ "$1" "$2" "${3:-TERM}" >"${dir}/out" 2>&1
    rc=$?; } 2>>"${dir}/out"
    printf '%s %s %s\n' "${rc}" "$(cat "${dir}/state")" "$(grep -c '^diagnostic$' "${dir}/out")"
)
for _entry in reloadCore xrayChainUnwire configureXrayForMultiChain; do
    assert_equals "143 up 0" "$(run_restart_cut "${_entry}" signal)" "${_entry} 停后中断：Xray 拉回，保留信号退出码"
done
assert_equals "1 up 0" "$(run_restart_cut singBoxMergeConfig signal)" "sing-box 迁移停后中断：Xray 拉回，合并返回失败"
assert_equals "143 up 0|up" "$(run_restart_cut renewal signal)|$(cat "${MOCK_ROOT}/restart-cut/after-child")" \
    "续期重载子 shell：子 shell 退出时已拉回 Xray，父进程收到失败"
assert_equals "1 up 1" "$(run_restart_cut reloadCore fail)" "Xray 启动失败：退出守卫静默再起一次，保留失败码与首次诊断"

echo ""

# ============================================================================
# 按账号选出口：映射 → Xray 路由与桥、合并期注入 sing-box、坏状态必须失败、换配置码带映射、删账号连映射一起删、菜单
# ============================================================================

echo -e "${YELLOW}=== 测试按账号选出口 ===${NC}"

CA_FN_NAMES="singBoxProbeExitIP localBlockApiPort singBoxDaemonPid singBoxDaemonRunning localGlobalAddrs writeXrayRouting localBlockInject mainlandListFetch mainlandListReady mainlandBlockSync mainlandBlockInject mainlandBlockApply mainlandBlockWrite mainlandBlockSave mainlandBlockMenu mainlandBlockOffer mainlandCronSet mainlandBlockRecover verifySHA256 crontabHas crontabReplace multiChainRuleSetDef chainAccountReadState chainAccountBridges chainAccountAssignPorts chainXrayWired xrayChainSync chainBridgeSync chainWiringSync configureXrayForMultiChain chainAccountInject chainAccountApply xrayConfigTest chainAccountSave chainAccountForget accountAllNames chainAccountExitLabel chainAccountExitMenu writeChainInfoAtomic chainFileModify chainReadName chainReadFirstRule chainLinkBuild chainStoreExit chainFinishAdd addExternalNodeAsChain addChainToConfig chainPickExit chainRestartSingBox chainSetupBegin chainSetupTrack chainSetupUndo chainSetupRecover chainSetupStart chainSetupAllow chainSetupCommit chainReadPublicIP chainReadAllowedIP chainReportPortOpened chainRoleInfoFile writeChainInbound chainInboundAllowedIP chainExitCode chainRelayCode chainPrintHops chainInitEntryState validateChainName removeMultiChainOutbound xrayChainUnwire chainReadRule chainRuleLabel getPresetDisplayName validateIpCidrs updateChainKey showMultiChainSummary multiChainAddChain testMultiChainConnection testExternalNodeConnection selectSSMethod generateExternalOutboundConfig getExternalNodeById initExternalNodeFile getPresetRulesets multiChainRuleSetUrl multiChainRuleSetsAvailable multiChainRuleSetStatus legacyRoutingClear addXrayOutbound isValidIP isLocalBlockedIP ipv6Hex xrayChainUnwired multiChainEnsureXrayWired externalNodeUsers deleteExternalNode getExternalNodeCount removeExternalNodeFromFile finalizeMultiChainConfig chainRouteLazyResolve migrateChainRouteResolve migrateChainHopMultiplex chainExitDefs chainExitTarget chainExitIsSni chainWarpEnsureRegistered chainWarpFragment chainLocalExitFragment addLocalExitAsChain multiChainAddOne singBoxProbeEndpointIP migrateChainEntryState chainHopOutbounds chainReadManualExit addSingleChainOutbound chainIsExitMachine chainRefuseRemoteOnExit _linkCheckEndpoint _linkRefuse isValidDomain _chainTCPProbe chainCleanDomains chainRevertTable chainCommitTable chainDeleteRule"
CA_FNS=$(sed -n "$(for _f in ${CA_FN_NAMES}; do printf '/^%s() {/,/^}/p\n' "${_f}"; done)" install.sh)
assert_equals "$(wc -w <<<"${CA_FN_NAMES}" | tr -d ' ')" "$(grep -c '^[a-zA-Z0-9_]*() {$' <<<"${CA_FNS}")" "按账号选出口：每个函数都抽到了"
CA_FNS+=$'\n'"${XRAY_RESTART_FN}"
CA_ROOT="${MOCK_ROOT}/chainacct.root"
CA_CALLS="${MOCK_ROOT}/chainacct_calls"
CA_X="${CA_ROOT}/xray/conf"
CA_F="${CA_ROOT}/sing-box/conf/config"
CA_ENTRY="${CA_ROOT}/sing-box/conf/chain_entry_info.json"
CA_MULTI="${CA_ROOT}/sing-box/conf/chain_multi_info.json"
CA_MERGED="${MOCK_ROOT}/chainacct_merged.json"

# run_ca CMD → 以 CA_ROOT 为安装根跑 CMD；合并与重载桩掉（调用记进 CA_CALLS，CA_MERGE_RC 让合并失败，
# XRAY_TEST_FAIL=once 让装了的 xray 桩第一次 -test 不过，CA_LISTEN 是本机正在听的 TCP 端口）
run_ca() (
    env PROXY_AGENT_DIR="${CA_ROOT}" CA_FNS="${CA_FNS}" CA_ADDRS="${CA_ADDRS:-}" CA_CALLS="${CA_CALLS}" CA_MERGE_RC="${CA_MERGE_RC:-0}" XRAY_TEST_FAIL="${XRAY_TEST_FAIL:-}" CA_LISTEN="${CA_LISTEN:-}" V2RAY_LANG=zh_CN bash -c '
        source lib/i18n.sh; source lib/constants.sh; source lib/utils.sh; source lib/json-utils.sh; source lib/protocol-registry.sh
        eval "${CA_FNS}"
        ip() { [[ -n "${CA_ADDRS}" ]] && printf "%s\n" "${CA_ADDRS}"; }
        singBoxMergeConfig() { echo merge >>"${CA_CALLS}"; return "${CA_MERGE_RC}"; }
        reloadCore() { echo reloadCore >>"${CA_CALLS}"; }
        listeningPorts() { [[ "$1" == tcp ]] && printf "%s\n" ${CA_LISTEN}; }
        setDefaultChain() { echo setDefaultChain >>"${CA_CALLS}"; }
        generateMultiChainRouteConfig() { echo routeConfig >>"${CA_CALLS}"; }
        curl() { echo "curl $*" >>"${CA_CALLS}"; printf "%s" "${CA_HTTP:-200}"; }
        ensureDirectOutbound() { echo "{\"outbounds\":[{\"type\":\"direct\",\"tag\":\"direct\"}]}" >"${singBoxConfigPath}01_direct_outbound.json"; }
        eval "$1"' _ "$1"
)
ca_reset() {
    rm -rf "${CA_ROOT}" && mkdir -p "${CA_X}" "${CA_F}"
    : >"${CA_ROOT}/xray/xray"
    : >"${CA_CALLS}"
}
# ca_single EXTRA → 只有一条出口 chain_1 的入口（旧版单链路转过来就是这个形状），默认出口是它
ca_single() {
    rm -f "${CA_ENTRY}"
    jq -cn --argjson extra "$1" '{schema_version: 1, role: "entry", mode: "multi_chain", default_chain: "chain_1", bridge_port: 31111, has_xray: true, rules: [],
        chains: [{name: "chain_1", ip: "198.51.100.7", port: 5000, bridge_port: 31112, is_default: true}]} + $extra' >"${CA_MULTI}"
}
# 三条链路：us、hk 已经分过桥端口（故意与名字顺序相反），jp 还没有
ca_multi() {
    jq -cn --argjson extra "$1" '{schema_version: 1, role: "entry", mode: "multi_chain", default_chain: "direct", bridge_port: 31111, has_xray: true, rules: [],
        chains: [{name: "us", ip: "198.51.100.1", port: 5001, bridge_port: 31112}, {name: "hk", ip: "198.51.100.2", port: 5002, bridge_port: 31115},
                 {name: "jp", ip: "198.51.100.3", port: 5003}]} + $extra' >"${CA_MULTI}"
}
ca_rules() { jq -c "$1" "${CA_X}/09_routing.json"; }
# ca_chain_rules 只看链式自己的规则：xrayChainSync 写完就补上的 local-block 组单独断言
ca_chain_rules() { jq -c '.routing.rules |= map(select((.ruleTag // "") | startswith("local-block") | not))' "${CA_X}/09_routing.json" | jq -c "$1"; }
ca_outs() { jq -c '[.outbounds[] | "\(.tag):\(.settings.servers[0].port // .protocol)"]' "${CA_X}/chain_outbound.json"; }
ca_re_hits() { jq -r --arg s "$1" '[.routing.rules[] | select(.user) | .user[] | ltrimstr("regexp:") as $re | $s | test($re)] | any' "${CA_X}/09_routing.json"; }

# --- Xray 侧：只有一条出口 ---
ca_reset
printf '%s\n' '{"routing":{"rules":[{"type":"field","domain":["example.org"],"outboundTag":"IPv6_out"}]}}' >"${CA_X}/09_routing.json"
ca_single '{"accounts": {"alice": "direct", "a.b+c": "chain_1"}}'
run_ca 'xrayChainSync' >/dev/null 2>&1
assert_equals "0" "$?" "Xray 侧（一条出口）：写入返回 0"
assert_equals '["chain_proxy:31111","chain_proxy_chain_1:31112","chain_direct:freedom"]' "$(ca_outs)" "Xray 侧（一条出口）：默认桥的 chain_proxy 打头（第一个出站是默认），链式自己的直连排在最后"
assert_equals '[{"action":"allow","ip":["64:ff9b::/96","64:ff9b:1::/48"]}]' "$(jq -c '.outbounds[] | select(.tag == "chain_direct") | .settings.finalRules' "${CA_X}/chain_outbound.json")" \
    "Xray 侧：chain_direct 也放行 NAT64 前缀（经账号指定直连的流量同样走 freedom 的默认封锁）"
assert_equals '["chain_direct","chain_proxy_chain_1","chain_proxy"]' "$(ca_chain_rules '[.routing.rules[].outboundTag]')" \
    "Xray 侧（一条出口）：按账号 → 兜底进默认桥；直连指向 chain_direct，不靠旧分流工具的全局模式删过的 z_direct_outbound"
assert_equals '["local-block-port","local-block-ip"]' "$(jq -c '[.routing.rules[0:2][].ruleTag]' "${CA_X}/09_routing.json")" \
    "Xray 侧：写完当场把封本机的规则补在最前，不等下一次启动"
assert_equals 'regexp:^a\.b\+c-[^-]*$' "$(ca_chain_rules '.routing.rules[] | select(.outboundTag == "chain_proxy_chain_1" and .user) | .user[0]' | jq -r .)" "Xray 侧：账号名里的 . 与 + 转义"
assert_equals "true" "$(ca_re_hits 'a.b+c-VLESS_WS')" "Xray 侧：正则命中这个账号带协议后缀的 email"
assert_equals "false" "$(ca_re_hits 'axb+c-VLESS_WS')" "Xray 侧：. 不当通配（axb+c 不命中）"
assert_equals "false" "$(ca_re_hits 'alice-x-VLESS_WS')" "Xray 侧：alice-x 这个别的账号不命中 alice 的规则"
assert_equals "absent" "$([[ -e "${CA_X}/09_routing.json.bak.chain" ]] && echo present || echo absent)" "Xray 侧：路由整份生成，原来的规则不留、也不存备份"
printf '%s\n' '{"routing":{"rules":[{"type":"field","domain":["domain:gstatic.com"],"outboundTag":"z_direct_outbound"}]}}' >"${CA_X}/09_routing.json"
run_ca 'xrayChainSync' >/dev/null 2>&1
assert_equals '["chain_direct","chain_proxy_chain_1","chain_proxy"]' "$(ca_chain_rules '[.routing.rules[].outboundTag]')" \
    "Xray 侧：重装把 09_routing.json 换回模板后，下一次写入（每次启动前都有）把链式路由写回来"
rm -f "${CA_X}/09_routing.json"
run_ca 'xrayChainSync' >/dev/null 2>&1
assert_equals '["chain_direct","chain_proxy_chain_1","chain_proxy"]' "$(ca_chain_rules '[.routing.rules[].outboundTag]')" \
    "Xray 侧：09_routing.json 被删掉后同样写回"
ca_single '{"default_chain": "direct"}'
run_ca 'xrayChainSync' >/dev/null 2>&1
assert_equals '["chain_proxy"]' "$(ca_chain_rules '[.routing.rules[].outboundTag]')" "Xray 侧（默认直连）：照样全进默认桥，直连由 sing-box 的默认出口定"
printf '%s\n' '{broken' >"${CA_X}/zz_hand_written.json"
assert_contains "$(run_ca 'xrayChainSync; echo rc=$?' 2>&1)" "rc=1" "Xray 侧：有 jq 读不了的片段时补不上封锁，返回 1 报出来，不静默跳过"
rm -f "${CA_X}/zz_hand_written.json"

# --- Xray 侧：多链路 ---
ca_reset
ca_multi '{"accounts": {"alice": "hk", "bob": "us", "carol": "direct"}}'
run_ca 'xrayChainSync' >/dev/null 2>&1
assert_equals '["chain_proxy:31111","chain_proxy_hk:31115","chain_proxy_us:31112","chain_direct:freedom"]' "$(ca_outs)" \
    "Xray 侧（多链路）：被引用的链路各开一条桥，端口是链路自己的 bridge_port；jp 没人用不开"
assert_equals '["chain_direct","chain_proxy_hk","chain_proxy_us","chain_proxy"]' "$(ca_chain_rules '[.routing.rules[].outboundTag]')" \
    "Xray 侧（多链路）：指定的人各走各的桥，其余进默认桥由 sing-box 按域名分"
assert_equals 'regexp:^alice-[^-]*$' "$(ca_chain_rules '.routing.rules[] | select(.outboundTag == "chain_proxy_hk") | .user[0]' | jq -r .)" "Xray 侧（多链路）：alice 的规则指向 hk 的桥"
ca_multi '{"accounts": {"alice": "hk"}}'
run_ca 'xrayChainSync' >/dev/null 2>&1
assert_equals '["chain_proxy:31111","chain_proxy_hk:31115","chain_direct:freedom"]' "$(ca_outs)" \
    "Xray 侧（多链路）：bob 不再指定 us 之后 hk 的端口不变（按位置排的话会挪，重启间隙里新旧两个内核会把人送进别的出口）"

# --- 分配桥端口 ---
assert_equals '["us=31112","hk=31113","jp=null"]' \
    "$(run_ca "chainAccountAssignPorts '$(jq -cn '{mode: "multi_chain", accounts: {alice: "hk", bob: "us"}, chains: [{name: "us", bridge_port: 31112}, {name: "hk"}, {name: "jp"}]}')'" 2>/dev/null | jq -c '[.chains[] | "\(.name)=\(.bridge_port)"]')" \
    "分配：新被引用的 hk 拿最小的空端口，已有的 us 不动，没人用的 jp 不分"
assert_equals '["us=31112","hk=31115","jp=null"]' \
    "$(CA_LISTEN="22 31113 31114" run_ca "chainAccountAssignPorts '$(jq -cn '{mode: "multi_chain", accounts: {alice: "hk", bob: "us"}, chains: [{name: "us", bridge_port: 31112}, {name: "hk"}, {name: "jp"}]}')'" 2>/dev/null | jq -c '[.chains[] | "\(.name)=\(.bridge_port)"]')" \
    "分配：本机已有进程在听的 31113、31114 跳过（sing-box 绑不上会直接退出，回滚到不了）"
_caFull=$(jq -cn '{mode: "multi_chain", accounts: {alice: "new"}, chains: ([range(31112; 31211)] | to_entries | map({name: "c\(.key)", bridge_port: .value}) + [{name: "new"}])}')
assert_contains "$(run_ca "chainAccountAssignPorts '${_caFull}'; echo rc=\$?" 2>&1)" "rc=5" "分配：31112-31210 全占满时报错，不越界"
assert_equals '{"accounts":{"a":"chain_outbound"}}' "$(run_ca "chainAccountAssignPorts '{\"accounts\":{\"a\":\"chain_outbound\"}}'" 2>/dev/null)" "分配：没有出口表的状态原样返回"

# --- sing-box 侧：合并期注入（多链路，Xray 机上有桥与旁挂 6） ---
ca_multi '{"accounts": {"alice": "hk", "bob": "us", "carol": "direct"}}'
run_ca 'xrayChainSync' >/dev/null 2>&1
jq -n '{inbounds: [
        {type: "socks", tag: "chain_bridge_in", listen: "127.0.0.1", listen_port: 31111},
        {type: "hysteria2", tag: "singbox-hysteria2-in", users: [{name: "alice-singbox_hysteria2", password: "p"}, {name: "dave-singbox_hysteria2", password: "p"}]},
        {type: "shadowsocks", tag: "relay-in", users: [{name: "alice", password: "p"}]}],
    route: {rules: [{inbound: "chain_bridge_in", action: "sniff", timeout: "1s"}, {rule_set: ["geosite-netflix"], outbound: "us"}], final: "direct"}}' >"${CA_MERGED}"
run_ca "chainAccountInject ${CA_MERGED}" >/dev/null 2>&1
assert_equals "0" "$?" "注入（多链路）：返回 0"
assert_equals '["chain_acct_in_hk:31115","chain_acct_in_us:31112"]' "$(jq -c '[.inbounds[] | select(.tag | startswith("chain_acct_in_")) | "\(.tag):\(.listen_port)"]' "${CA_MERGED}")" \
    "注入（多链路）：被引用的链路各开一条桥，听它自己的 bridge_port"
assert_equals "$(jq -c '[.outbounds[] | select(.tag | startswith("chain_proxy_")) | {(.tag | ltrimstr("chain_proxy_")): .settings.servers[0].port}] | add' "${CA_X}/chain_outbound.json")" \
    "$(jq -c '[.inbounds[] | select(.tag | startswith("chain_acct_in_")) | {(.tag | ltrimstr("chain_acct_in_")): .listen_port}] | add' "${CA_MERGED}")" \
    "注入（多链路）：每条链路的 Xray 出站端口 = sing-box 入站端口"
assert_equals '[["chain_acct_in_hk","chain_acct_in_us"],"sniff"]' "$(jq -c '[.route.rules[0].inbound, .route.rules[0].action]' "${CA_MERGED}")" "注入：新桥先 sniff"
assert_equals "0" "$(jq -c '[.route.rules[] | select(.action == "resolve")] | length' "${CA_MERGED}")" "注入：账号桥不解析，域名原样交给出口"
assert_equals '[{"inbound":["chain_acct_in_hk"],"outbound":"hk"},{"inbound":["chain_acct_in_us"],"outbound":"us"},{"auth_user":["alice-singbox_hysteria2"],"outbound":"hk"}]' \
    "$(jq -c '.route.rules[1:4]' "${CA_MERGED}")" "注入：桥各进各的链路；旁挂 6 的 alice 按全名进 hk；没后缀的 alice 与没指定的 dave 不在里面"
assert_equals '[{"inbound":"chain_bridge_in","action":"sniff","timeout":"1s"},{"rule_set":["geosite-netflix"],"outbound":"us"}]' "$(jq -c '.route.rules[4:]' "${CA_MERGED}")" \
    "注入：原有的域名分流排在账号规则之后（被指定的人以映射为终态）"
assert_equals "direct" "$(jq -r '.route.final' "${CA_MERGED}")" "注入（多链路）：final 不动"

# --- sing-box 侧：sing-box 内核、一条出口，默认直连 ---
ca_reset
ca_single '{"accounts": {"bob": "chain_1"}, "default_chain": "direct", "has_xray": false}'
jq -n '{inbounds: [
        {type: "vless", tag: "VLESSReality", users: [{name: "bob-VLESS_Reality_Vision", uuid: "u"}, {name: "eve-VLESS_Reality_Vision", uuid: "u"}]},
        {type: "naive", tag: "naive-in", users: [{username: "bob-singbox_naive", password: "p"}]}],
    route: {final: "direct"}}' >"${CA_MERGED}"
cp "${CA_MERGED}" "${CA_MERGED}.orig"
run_ca "chainAccountInject ${CA_MERGED}" >/dev/null 2>&1
assert_equals '[{"auth_user":["bob-VLESS_Reality_Vision","bob-singbox_naive"],"outbound":"chain_1"}]' "$(jq -c '.route.rules' "${CA_MERGED}")" \
    "注入（sing-box 内核）：bob 在两个协议里的全名都进规则（naive 用 username）"
assert_equals "0" "$(jq '[.inbounds[] | select(.tag | startswith("chain_acct_in_"))] | length' "${CA_MERGED}")" "注入（sing-box 内核）：没有 Xray 的桥就不开新桥"
jq -cn '{chains: [{name: "chain_1", bridge_port: 31112}], accounts: {bob: "chain_1"}}' >"${CA_MULTI}"
cp "${CA_MERGED}.orig" "${CA_MERGED}"
run_ca "chainAccountInject ${CA_MERGED}" >/dev/null 2>&1
assert_equals '["bob-VLESS_Reality_Vision","bob-singbox_naive"]' "$(jq -c '.route.rules[0].auth_user' "${CA_MERGED}")" "注入（状态缺 role 与 mode）：照常读映射，不当成「不是入口」跳过"
# sing-box 1.12.0–1.14.3 的 merge 把 naive 的用户写成 Go 字段名 Username / Password，1.14.4 起才是小写
jq '.inbounds[1].users = [{Username: "bob-singbox_naive", Password: "p"}]' "${CA_MERGED}.orig" >"${CA_MERGED}"
run_ca "chainAccountInject ${CA_MERGED}" >/dev/null 2>&1
assert_equals '["bob-VLESS_Reality_Vision","bob-singbox_naive"]' "$(jq -c '.route.rules[0].auth_user' "${CA_MERGED}")" "注入（旧版 merge 的大写 Username）：naive 账号照样进规则，不落到默认出口"

# --- 没有入口状态、坏状态 ---
ca_reset
printf '%s\n' '{"route":{"final":"direct"}}' >"${CA_MERGED}"
_caBefore=$(cat "${CA_MERGED}")
run_ca "chainAccountInject ${CA_MERGED}" >/dev/null 2>&1
assert_equals "0|${_caBefore}" "$?|$(cat "${CA_MERGED}")" "注入（没有链式）：返回 0、合并结果原样"
for _caBad in '{"role":' 'null' '{"role":"entry","accounts":{"a*b":"direct"}}' '{"role":"entry","accounts":{"alice\n":"direct"}}' '{"role":"entry","accounts":{"bob":"nope"}}'; do
    printf '%s\n' "${_caBad}" >"${CA_MULTI}"
    _out=$(run_ca "chainAccountInject ${CA_MERGED}; echo rc=\$?" 2>&1)
    assert_contains "${_out}" "rc=1" "注入（坏状态 ${_caBad}）：返回 1，合并随之失败而不是跳过映射"
done
assert_contains "${_out}" "bob=nope" "注入（坏状态）：说出哪一项不合法"
ca_multi '{"accounts": {"alice": "zz"}}'
assert_contains "$(run_ca "chainAccountInject ${CA_MERGED}; echo rc=\$?" 2>&1)" "alice=zz" "注入（多链路指向不存在的链路）：返回 1 并列出"
ca_multi '{"accounts": {"alice": "jp"}}'
assert_contains "$(run_ca "chainAccountInject ${CA_MERGED}; echo rc=\$?" 2>&1)" "bridge_port(jp)=null" "注入（被引用的链路没有桥端口）：返回 1"
jq '.chains[1].bridge_port = 31112 | .accounts = {alice: "hk"}' "${CA_MULTI}" >"${CA_MULTI}.t" && mv "${CA_MULTI}.t" "${CA_MULTI}"
assert_contains "$(run_ca "chainAccountInject ${CA_MERGED}; echo rc=\$?" 2>&1)" "rc=1" "注入（两条链路同一个桥端口）：返回 1"

# --- 删账号连映射一起删 ---
ca_reset
ca_single '{"accounts": {"alice": "direct", "bob": "chain_1"}}'
printf '%s\n' '{"outbounds":[]}' >"${CA_X}/chain_outbound.json"
run_ca 'chainAccountForget alice' >/dev/null 2>&1
assert_equals '{"bob":"chain_1"}' "$(jq -c '.accounts' "${CA_MULTI}")" "删账号：映射里的 alice 删掉（否则同名新账号会继承旧出口）"
assert_equals "false" "$(ca_re_hits 'alice-VLESS_WS')" "删账号：Xray 路由随之重写，alice 不再有规则"
_caBefore=$(cat "${CA_MULTI}")
run_ca 'chainAccountForget zed' >/dev/null 2>&1
assert_equals "0|${_caBefore}" "$?|$(cat "${CA_MULTI}")" "删账号：没映射的账号不碰状态"

# --- 链路名保留 direct、删链路前查映射 ---
assert_equals "1 0" "$(run_ca 'validateChainName direct; a=$?; validateChainName us_west; echo "${a} $?"')" "链路名：direct 保留（它是直连的 tag，也是映射里「直连」的写法）"
ca_reset
ca_multi '{"accounts": {"alice": "hk", "bob": "hk"}}'
touch "${CA_F}/chain_outbound_hk.json" "${CA_F}/chain_outbound_jp.json"
_out=$(printf '2\n' | run_ca 'removeMultiChainOutbound; echo rc=$?' 2>&1)
assert_contains "${_out}" "还是这些账号指定的出口：alice, bob" "删链路（有人指定）：拒绝并列出账号"
assert_equals "rc=1|yes" "$(grep -o 'rc=[0-9]' <<<"${_out}")|$([[ -f "${CA_F}/chain_outbound_hk.json" ]] && echo yes)" "删链路（有人指定）：返回 1，出站文件还在"
printf '3\ny\n' | run_ca 'removeMultiChainOutbound' >/dev/null 2>&1
assert_equals "no|us,hk" "$([[ -f "${CA_F}/chain_outbound_jp.json" ]] && echo yes || echo no)|$(jq -r '[.chains[].name] | join(",")' "${CA_MULTI}")" "删链路（没人指定）：照常删"

# --- 分流规则的选择：两个向导与规则菜单共用，输错重问，不静默落成没有规则 ---
_caRule() { printf "$2" | run_ca "chainReadRule $1; echo \"rc=\$?|\${chainRuleType}|\${chainRuleValue}|\$(chainRuleLabel \"\${chainRuleType}\" \"\${chainRuleValue}\")\"" 2>/dev/null | grep -o 'rc=.*'; }
assert_equals "rc=0|none||待配置" "$(_caRule later '0\n')" "选规则（向导）：0 是稍后统一配置"
assert_equals "rc=0|preset|ai|AI服务 (OpenAI/Bing/...)" "$(_caRule later '1\n2\n')" "选规则（向导）：1 进预设的二级菜单，再选 2 是 AI"
assert_equals "rc=0|preset|streaming|流媒体 (Netflix/Disney+/YouTube/...)" "$(_caRule later '1b\n1\n9\n1\n1\n')" \
    "选规则：1b 这种带字母的写法与二级菜单里越界的 9 都重问，不落成没有规则"
assert_equals "rc=0|ip_cidr|10.0.0.0/8|IP CIDR" "$(_caRule later '3\n\n3\n10.0.0.0/33\n3\n10.0.0.0/8\n')" "选规则：IP CIDR 留空或不合法都重问"
assert_equals "rc=0|geoip|kr|geoip-kr" "$(_caRule later '4\n8\nKR\n')" "选规则：自定义 GeoIP 转小写"
assert_equals "rc=0|default||所有未匹配流量" "$(_caRule later '4\n8\nk r\n5\n')" "选规则：GeoIP 代码带空格之类的字符重问；5 是设为默认链路"
assert_equals "rc=0|custom|a.com,b.org|自定义域名" "$(_caRule '' '2\n\n2\na.com,b.org\n')" "选规则（规则菜单，没有稍后配置）：2 是自定义域名，留空重问"
_caSame=
for _k in '1\n1\n|preset' '2\na.com\n|custom' '3\n10.0.0.0/8\n|ip_cidr' '4\n1\n|geoip' '5\n|default'; do
    [[ "$(_caRule later "${_k%|*}" | cut -d'|' -f2)|$(_caRule '' "${_k%|*}" | cut -d'|' -f2)" == "${_k#*|}|${_k#*|}" ]] || _caSame+=" ${_k#*|}"
done
assert_equals "" "${_caSame}" "选规则：向导与规则菜单的 1–5 是同一组选项，按一处的记忆输到另一处不会选错"
assert_equals "rc=0|default|" "$(_caRule '' '0\n5\n' | cut -d'|' -f1-3)" "选规则（规则菜单）：没有稍后配置，0 算选错、重问"
assert_equals "rc=1||" "$(_caRule later '' | cut -d'|' -f1-3)" "选规则：读不到输入就返回 1，不空转"

# --- 多链路汇总：每种规则都有名字，IP CIDR 的链路不显示成待配置 ---
ca_reset
ca_multi '{"rules": [{"type": "ip_cidr", "value": "10.0.0.0/8", "chain": "us"}, {"type": "geoip", "value": "jp", "chain": "jp"}]}'
_out=$(run_ca 'showMultiChainSummary' 2>&1)
assert_contains "$(grep '^  us ' <<<"${_out}")" "IP CIDR" "多链路汇总：按 IP CIDR 分流的链路显示 IP CIDR，不是待配置"
assert_contains "$(grep '^  jp ' <<<"${_out}")" "geoip-jp" "多链路汇总：GeoIP 链路显示 geoip-jp"
assert_contains "$(grep '^  hk ' <<<"${_out}")" "待配置" "多链路汇总：没规则的链路才是待配置"

# --- 已有多链路时继续添加：也能选外部节点，加完重建路由并生效 ---
ca_reset
_caAdd='addSingleChainOutbound() { echo code >>"${CA_CALLS}"; }; addExternalNodeAsChain() { echo external >>"${CA_CALLS}"; }; multiChainAddChain'
printf '2\n' | run_ca "${_caAdd}" >/dev/null 2>&1
assert_equals "external routeConfig merge reloadCore" "$(paste -sd ' ' - <"${CA_CALLS}")" "继续添加（多链路）：选 2 通过外部节点添加，随后重建路由、合并、重载"
: >"${CA_CALLS}"
printf '0\n' | run_ca "${_caAdd}" >/dev/null 2>&1
assert_equals "" "$(cat "${CA_CALLS}")" "继续添加（多链路）：选 0 取消，什么都不动"

# --- 继续添加时 Xray 侧没接上（向导在起 sing-box 处失败过）：补 has_xray、桥入站、Xray 出站，再重建路由 ---
ca_reset
ca_multi '{"has_xray": false}'
echo '{"inbounds":[]}' >"${CA_X}/07_VLESS_vision_reality_inbounds.json"
_caAddX='generateMultiChainRouteConfig() { echo "bridge $(jq -r ".inbounds[0].listen_port" "${SINGBOX_FRAGMENT_DIR}/chain_bridge_inbound.json") routeConfig" >>"${CA_CALLS}"; }; '"${_caAdd}"
printf '2\n' | run_ca "${_caAddX}" >/dev/null 2>&1
assert_equals "external bridge 31111 routeConfig merge reloadCore" "$(paste -sd ' ' - <"${CA_CALLS}")" "继续添加（Xray 没接上）：先补桥入站，再重建路由、合并、重载"
assert_equals "true|yes" "$(jq -r .has_xray "${CA_MULTI}")|$([[ -f "${CA_X}/chain_outbound.json" ]] && echo yes)" "继续添加（Xray 没接上）：has_xray 置真，Xray 的 chain_outbound.json 写出来了"
: >"${CA_CALLS}"
_caWireInodes="$(cp_inode "${CA_F}/chain_bridge_inbound.json") $(cp_inode "${CA_X}/chain_outbound.json")"
printf '2\n' | run_ca "${_caAdd}" >/dev/null 2>&1
assert_equals "${_caWireInodes}|external routeConfig merge reloadCore" "$(cp_inode "${CA_F}/chain_bridge_inbound.json") $(cp_inode "${CA_X}/chain_outbound.json")|$(paste -sd ' ' - <"${CA_CALLS}")" "继续添加（Xray 已接上）：不再碰桥与 Xray 出站，重启交给 reloadCore"

# --- 向导收尾：Xray 在 sing-box 启动之前接好，sing-box 起不来时 Xray 用户是断网，不是静默直连 ---
ca_reset
ca_multi '{"default_chain": "us"}'
echo '{"inbounds":[]}' >"${CA_X}/07_VLESS_vision_reality_inbounds.json"
_caFin='multiChainRestoreAccounts() { :; }; xrayDaemonRunning() { return 0; }
    restartXray() { echo "bridge $(jq -r ".inbounds[0].listen_port" "${SINGBOX_FRAGMENT_DIR}/chain_bridge_inbound.json") xray $(jq -r ".outbounds[0].settings.servers[0].port" "${XRAY_CONF_DIR}/chain_outbound.json")" >>"${CA_CALLS}"; }
    handleSingBox() { echo "singbox $1" >>"${CA_CALLS}"; }; pgrep() { [[ -z "${CA_SB_DOWN:-}" ]] && echo 4242; }; showMultiChainSummary() { echo summary >>"${CA_CALLS}"; }
    testMultiChainConnection() { echo test >>"${CA_CALLS}"; }; sleep() { :; }; finalizeMultiChainConfig; echo rc=$?'
_out=$(run_ca "${_caFin}" 2>&1)
assert_equals "rc=0|routeConfig bridge 31111 xray 31111 merge singbox start summary test" "$(grep -o 'rc=[0-9]' <<<"${_out}")|$(paste -sd ' ' - <"${CA_CALLS}")" "向导收尾：Xray 接线在 sing-box 启动之前"
: >"${CA_CALLS}"
_out=$(CA_SB_DOWN=1 run_ca "${_caFin}" 2>&1)
assert_equals "rc=1|routeConfig bridge 31111 xray 31111 merge singbox start" "$(grep -o 'rc=[0-9]' <<<"${_out}")|$(paste -sd ' ' - <"${CA_CALLS}")" "向导收尾：sing-box 起不来返回 1，Xray 已经接好"

# --- 规则集预检：预设与 GeoIP 选中时就 HEAD 一遍，上游没有的（404）或连不上的重问，不写进配置 ---
ca_reset
assert_equals "rc=0|preset|developer|开发者 (GitHub/GitLab/...)" "$(_caRule later '1\n4\n')" "选规则：开发者预设的规则集上游都在"
assert_contains "$(cat "${CA_CALLS}")" "geo/geosite/stackexchange.srs" "选规则：预检 HEAD 的是写进配置的那个地址，开发者预设用 stackexchange"
assert_equals "0" "$(grep -c stackoverflow "${CA_CALLS}")" "选规则：不再引用上游没有的 stackoverflow"
assert_equals "rc=0|default||所有未匹配流量" "$(CA_HTTP=404 _caRule later '1\n4\n5\n')" "选规则：规则集 404 时重问，没有落成预设规则"
_out=$(printf '1\n4\n5\n' | CA_HTTP=404 run_ca 'chainReadRule later' 2>&1)
assert_contains "${_out}" "规则集 geosite-github 在上游不存在" "选规则：404 的报文点名规则集"
_out=$(printf '4\n8\nkr\n5\n' | CA_HTTP=000 run_ca 'chainReadRule later; echo "rc=$?|${chainRuleType}"' 2>&1)
assert_contains "${_out}" "规则集 geoip-kr 现在下载不到（HTTP 000）" "选规则：连不上也拒，报文带 HTTP 码"
assert_contains "${_out}" "rc=0|default" "选规则：连不上时重问，之后选默认照常"

# --- 多链路路由片段：有远程规则集就开 cache_file（起过一次的机器断了 GitHub 也能起），没有就不写 experimental ---
ca_reset
ca_multi '{"default_chain": "us", "rules": [{"type": "preset", "value": "developer", "chain": "us"}, {"type": "geoip", "value": "jp", "chain": "jp"}]}'
_caRoute='eval "$(sed -n "/^generateMultiChainRouteConfig() {/,/^}/p" install.sh)"; generateMultiChainRouteConfig'
run_ca "${_caRoute}" >/dev/null 2>&1
assert_equals "true|${CA_ROOT}/sing-box/conf/cache.db" "$(jq -r '"\(.experimental.cache_file.enabled)|\(.experimental.cache_file.path)"' "${CA_F}/chain_route.json")" "多链路路由：有远程规则集时开 cache_file，路径在 sing-box 目录下"
assert_equals "geosite-github geosite-gitlab geosite-stackexchange geoip-jp" "$(jq -r '[.route.rule_set[].tag] | join(" ")' "${CA_F}/chain_route.json")" "多链路路由：开发者预设写的是 stackexchange"
assert_equals "https://raw.githubusercontent.com/MetaCubeX/meta-rules-dat/sing/geo/geoip/jp.srs" "$(jq -r '.route.rule_set[] | select(.tag == "geoip-jp") | .url' "${CA_F}/chain_route.json")" "多链路路由：GeoIP 规则集地址与预检用的是同一个"
assert_equals "us|direct" "$(jq -r .route.final "${CA_F}/chain_route.json")|$(jq -r '.outbounds[0].tag' "${CA_F}/01_direct_outbound.json")" "多链路路由：兜底是默认链路，direct 出站补上"
ca_multi '{"default_chain": "us", "rules": [{"type": "custom", "value": "a.com", "chain": "us"}]}'
run_ca "${_caRoute}" >/dev/null 2>&1
assert_equals "null" "$(jq -r '.experimental' "${CA_F}/chain_route.json")" "多链路路由：没有远程规则集就不写 experimental"
# 生成不出来（状态读不懂）：返回 1，原来的路由片段一个字节都不动；写成空文件的话调用方看不出、合并才报
_caRouteBefore=$(cat "${CA_F}/chain_route.json")
_caMultiBak=$(cat "${CA_MULTI}")
printf '%s\n' 'not json' >"${CA_MULTI}"
_out=$(run_ca "${_caRoute}; echo rc=\$?" 2>&1)
assert_equals "rc=1|same" "$(tail -n 1 <<<"${_out}")|$([[ "$(cat "${CA_F}/chain_route.json")" == "${_caRouteBefore}" ]] && echo same || echo changed)" \
    "多链路路由（出口表读不懂）：返回 1，原来的 chain_route.json 不动"
printf '%s\n' "${_caMultiBak}" >"${CA_MULTI}"

# --- 惰性解析：桥上不解析，第一条按 IP 的规则前才 resolve；旧文件合并前迁移 ---
CA_LAZY='{"action":"resolve","strategy":"prefer_ipv4"}'
CA_SNIFF='{"inbound":"chain_bridge_in","action":"sniff","timeout":"1s"}'
assert_equals "[${CA_SNIFF},{\"domain_suffix\":[\"a.com\"],\"outbound\":\"us\"}]" "$(jq -c '.route.rules' "${CA_F}/chain_route.json")" \
    "惰性解析（多链路）：只有域名规则时一条 resolve 都不插，域名原样交给出口"
# 存量状态里带空项的规则（旧版只判非空）：空项丢掉；一项都不剩的整条不写，不能变成没有条件、收走全部流量的规则
ca_multi '{"default_chain": "us", "rules": [{"type": "custom", "value": "a.com, ", "chain": "us"}, {"type": "custom", "value": " , ", "chain": "hk"}, {"type": "ip_cidr", "value": ",", "chain": "hk"}]}'
run_ca "${_caRoute}" >/dev/null 2>&1
assert_equals "[${CA_SNIFF},{\"domain_suffix\":[\"a.com\"],\"outbound\":\"us\"}]" "$(jq -c '.route.rules' "${CA_F}/chain_route.json")" \
    "多链路路由（存量的坏规则）：空项不进 domain_suffix，全空的规则不生成"
ca_multi '{"default_chain": "us", "rules": [{"type": "custom", "value": "Example.COM, .Sub.Example.org", "chain": "us"}]}'
run_ca "${_caRoute}" >/dev/null 2>&1
assert_equals "[${CA_SNIFF},{\"domain_suffix\":[\"example.com\",\".sub.example.org\"],\"outbound\":\"us\"}]" "$(jq -c '.route.rules' "${CA_F}/chain_route.json")" \
    "多链路路由（存量状态里的域名带大写）：生成时转小写，不然 sing-box 永远不命中、流量静默走默认出口"
ca_multi '{"default_chain": "us", "rules": [{"type": "custom", "value": "a.com", "chain": "us"}, {"type": "ip_cidr", "value": "203.0.113.0/24", "chain": "hk"},
    {"type": "preset", "value": "developer", "chain": "us"}, {"type": "geoip", "value": "jp", "chain": "jp"}]}'
run_ca "${_caRoute}" >/dev/null 2>&1
assert_equals "[${CA_SNIFF},{\"domain_suffix\":[\"a.com\"],\"outbound\":\"us\"},${CA_LAZY},{\"ip_cidr\":[\"203.0.113.0/24\"],\"outbound\":\"hk\"}]" \
    "$(jq -c '.route.rules[:4]' "${CA_F}/chain_route.json")" "惰性解析（多链路）：resolve 正好插在第一条 IP 段规则前，前面的域名规则不动"
assert_equals '1|{"rule_set":["geoip-jp"],"outbound":"jp"}' "$(jq -c '[.route.rules[] | select(.action == "resolve")] | length' "${CA_F}/chain_route.json")|$(jq -c '.route.rules[-1]' "${CA_F}/chain_route.json")" \
    "惰性解析（多链路）：后面的 geoip 规则前不再插第二条，规则先后不变"
ca_multi '{"default_chain": "us", "has_xray": false, "rules": [{"type": "preset", "value": "developer", "chain": "us"}, {"type": "geoip", "value": "jp", "chain": "jp"}]}'
run_ca "${_caRoute}" >/dev/null 2>&1
assert_equals "[{\"rule_set\":[\"geosite-github\",\"geosite-gitlab\",\"geosite-stackexchange\"],\"outbound\":\"us\"},${CA_LAZY},{\"rule_set\":[\"geoip-jp\"],\"outbound\":\"jp\"}]" \
    "$(jq -c '.route.rules' "${CA_F}/chain_route.json")" "惰性解析（sing-box 内核的多链路）：geoip 规则前也解析，本机入站的域名请求碰得上；geosite 规则集不算按 IP"
# ca_migrate JSON → 把 JSON 当旧版 chain_route.json 迁移两次，打印「结果|第一次提示条数|第二次提示条数|第二次是否逐字不变」
ca_migrate() {
    local first second kept
    printf '%s\n' "$1" >"${CA_F}/chain_route.json"
    first=$(run_ca "migrateChainRouteResolve ${CA_F}/" 2>&1 | grep -c '按规则顺序解析')
    kept=$(cat "${CA_F}/chain_route.json")
    second=$(run_ca "migrateChainRouteResolve ${CA_F}/" 2>&1 | grep -c '按规则顺序解析')
    echo "$(jq -c '.route.rules' "${CA_F}/chain_route.json")|${first}|${second}|$([[ "${kept}" == "$(cat "${CA_F}/chain_route.json")" ]] && echo same || echo changed)"
}
CA_OLD_RESOLVE='{"inbound":"chain_bridge_in","action":"resolve","strategy":"prefer_ipv4"}'
assert_equals "[${CA_SNIFF},{\"inbound\":[\"chain_bridge_in\"],\"outbound\":\"chain_outbound\"}]|1|0|same" \
    "$(ca_migrate "{\"route\":{\"rules\":[${CA_SNIFF},${CA_OLD_RESOLVE},{\"inbound\":[\"chain_bridge_in\"],\"outbound\":\"chain_outbound\"}],\"final\":\"chain_outbound\"}}")" \
    "迁移（单链路）：桥上的 resolve 去掉，只在真改了的那次提示，再跑一次不变"
assert_equals "[${CA_SNIFF},{\"rule_set\":[\"geosite-netflix\"],\"outbound\":\"us\"},${CA_LAZY},{\"rule_set\":[\"geoip-jp\"],\"outbound\":\"jp\"},{\"ip_cidr\":[\"203.0.113.0/24\"],\"outbound\":\"hk\"}]|1|0|same" \
    "$(ca_migrate "{\"route\":{\"rules\":[${CA_SNIFF},${CA_OLD_RESOLVE},{\"rule_set\":[\"geosite-netflix\"],\"outbound\":\"us\"},{\"rule_set\":[\"geoip-jp\"],\"outbound\":\"jp\"},{\"ip_cidr\":[\"203.0.113.0/24\"],\"outbound\":\"hk\"}],\"final\":\"us\"}}")" \
    "迁移（多链路）：resolve 从桥上挪到第一条按 IP 的规则前"
assert_equals "[{\"domain_suffix\":[\"a.com\"],\"outbound\":\"us\"},${CA_LAZY},{\"ip_cidr\":[\"203.0.113.0/24\"],\"outbound\":\"hk\"}]|1|0|same" \
    "$(ca_migrate '{"route":{"rules":[{"domain_suffix":["a.com"],"outbound":"us"},{"ip_cidr":["203.0.113.0/24"],"outbound":"hk"}],"final":"us"}}')" \
    "迁移（sing-box 内核的多链路）：原来没有 resolve 的，IP 段规则前补上"
CA_EXIT_RULES='[{"inbound":"chain_inbound","action":"sniff","timeout":"1s"},{"inbound":"chain_inbound","action":"resolve","strategy":"prefer_ipv4"},{"inbound":["chain_inbound"],"outbound":"direct"}]'
assert_equals "${CA_EXIT_RULES}|0|0|same" "$(ca_migrate "{\"route\":{\"rules\":${CA_EXIT_RULES},\"final\":\"direct\"}}")" "迁移（出口）：出口按自己策略做的 resolve 不动"
CA_RELAY_RULES='[{"inbound":["chain_inbound"],"ip_cidr":["198.51.100.9"],"port":[5000],"outbound":"direct"},{"inbound":"chain_inbound","action":"sniff","timeout":"1s"},{"inbound":["chain_inbound"],"outbound":"chain_outbound"}]'
assert_equals "${CA_RELAY_RULES}|0|0|same" "$(ca_migrate "{\"route\":{\"rules\":${CA_RELAY_RULES},\"final\":\"direct\"}}")" "迁移（中继）：认下一跳的那条带 inbound 的 IP 规则不算，不插 resolve"
printf 'not json\n' >"${CA_F}/chain_route.json"
run_ca "migrateChainRouteResolve ${CA_F}/" >/dev/null 2>&1
assert_equals "0|not json" "$?|$(cat "${CA_F}/chain_route.json")" "迁移：读不懂的文件不动、不拦合并（合并自己会报）"
# 真的 singBoxMergeConfig 配一个 merge 必败的 sing-box 桩：迁移排在 merge 之前，文件已经改好说明合并路径上接了它
_caMergeFns=$(sed -n '/^singBoxMergeConfig() {/,/^}/p;/^ensureSingBoxLogLevel() {/,/^}/p;/^migrateRetiredRuleSets() {/,/^}/p;/^normalizeSingBoxRuleSetHttpClient() {/,/^}/p' install.sh)
printf '#!/bin/sh\nexit 1\n' >"${CA_ROOT}/sing-box/sing-box" && chmod +x "${CA_ROOT}/sing-box/sing-box"
printf '%s\n' "{\"route\":{\"rules\":[${CA_SNIFF},${CA_OLD_RESOLVE},{\"inbound\":[\"chain_bridge_in\"],\"outbound\":\"chain_outbound\"}],\"final\":\"chain_outbound\"}}" >"${CA_F}/chain_route.json"
CA_MERGE_FNS="${_caMergeFns}" run_ca 'eval "${CA_MERGE_FNS}"; singBoxMergeConfig' >/dev/null 2>&1
assert_equals "1|0" "$?|$(jq -c '[.route.rules[] | select(.action == "resolve")] | length' "${CA_F}/chain_route.json")" "迁移：接在合并路径上（merge 之前），合并失败照常返回 1"
# --- 旧版链式出站的 multiplex 换成 udp_over_tcp：只认和旧默认一字不差的，只动 chain_outbound*.json ---
CA_OLD_MUX='{"enabled":true,"protocol":"h2mux","max_connections":4,"min_streams":4}'
# ca_hop TAG MULTIPLEX|null [DETOUR] → 一个链式那样的 SS 出站
ca_hop() {
    jq -cn --arg tag "$1" --argjson mux "$2" --arg detour "${3:-}" '{type: "shadowsocks", tag: $tag, server: "198.51.100.7", server_port: 5000, method: "m", password: "k"}
        + (if $mux == null then {} else {multiplex: $mux} end) + (if $detour == "" then {} else {detour: $detour} end)'
}
ca_mux_files() {
    printf '{"outbounds":[%s,%s]}\n' "$(ca_hop us-hop-1 "${CA_OLD_MUX}")" "$(ca_hop us "${CA_OLD_MUX}" us-hop-1)" >"${CA_F}/chain_outbound_us.json"
    printf '{"outbounds":[%s]}\n' "$(ca_hop chain_outbound '{"min_streams":4,"max_connections":4,"protocol":"h2mux","enabled":true}')" >"${CA_F}/chain_outbound.json"
    printf '{"outbounds":[%s]}\n' "$(ca_hop hand '{"enabled":true,"protocol":"h2mux","max_connections":8,"min_streams":4}')" >"${CA_F}/chain_outbound_hand.json"
    printf '{"outbounds":[%s]}\n' "$(ca_hop ext null)" >"${CA_F}/chain_outbound_ext.json"
    printf '{"outbounds":[%s]}\n' "$(ca_hop other "${CA_OLD_MUX}")" >"${CA_F}/06_other_outbounds.json"
    printf 'not json\n' >"${CA_F}/chain_outbound_bad.json"
}
ca_mux_kept() { cat "${CA_F}/chain_outbound_hand.json" "${CA_F}/chain_outbound_ext.json" "${CA_F}/06_other_outbounds.json" "${CA_F}/chain_outbound_bad.json"; }
ca_mux_files
_caKept=$(ca_mux_kept)
_out=$(run_ca "migrateChainHopMultiplex ${CA_F}/; echo rc=\$?" 2>&1)
assert_equals "rc=0|1" "$(tail -n 1 <<<"${_out}")|$(grep -c '不再多路复用' <<<"${_out}")" "复用迁移：改了就提示一次，返回 0"
assert_equals "{\"outbounds\":[$(ca_hop us-hop-1 null | jq -c '. + {udp_over_tcp: true}'),$(ca_hop us null us-hop-1 | jq -c '{type, tag, server, server_port, method, password, detour, udp_over_tcp: true}')]}" \
    "$(jq -c . "${CA_F}/chain_outbound_us.json")" "复用迁移（入口的多跳出口）：每一跳去掉 multiplex、加 udp_over_tcp，别的字段与 detour 原样"
assert_equals '[null,true]' "$(jq -c '.outbounds[0] | [.multiplex, .udp_over_tcp]' "${CA_F}/chain_outbound.json")" "复用迁移（中继的 chain_outbound.json）：键的顺序不同也认"
assert_equals "${_caKept}" "$(ca_mux_kept)" "复用迁移：手改过参数的、本来就没开复用的外部节点、别的片段、读不懂的文件都逐字不动"
_caAfter=$(cat "${CA_F}/chain_outbound_us.json" "${CA_F}/chain_outbound.json")
_out=$(run_ca "migrateChainHopMultiplex ${CA_F}/; echo rc=\$?" 2>&1)
assert_equals "rc=0|0|same" "$(tail -n 1 <<<"${_out}")|$(grep -c '不再多路复用' <<<"${_out}")|$([[ "${_caAfter}" == "$(cat "${CA_F}/chain_outbound_us.json" "${CA_F}/chain_outbound.json")" ]] && echo same || echo changed)" \
    "复用迁移：再跑一次不提示、不改"
ca_mux_files
CA_MERGE_FNS="${_caMergeFns}" run_ca 'eval "${CA_MERGE_FNS}"; singBoxMergeConfig' >/dev/null 2>&1
assert_equals "1|[null,true]" "$?|$(jq -c '.outbounds[1] | [.multiplex, .udp_over_tcp]' "${CA_F}/chain_outbound_us.json")" "复用迁移：接在合并路径上（merge 之前）"
rm -f "${CA_F}"/chain_outbound_us.json "${CA_F}"/chain_outbound.json "${CA_F}"/chain_outbound_hand.json "${CA_F}"/chain_outbound_ext.json "${CA_F}"/06_other_outbounds.json "${CA_F}"/chain_outbound_bad.json
rm -f "${CA_F}/chain_route.json" "${CA_ROOT}/sing-box/sing-box"

ca_reset
printf '%s\n' '#!/bin/sh' '[ "$1" = merge ] || exit 1' 'bridge="$4/chain_bridge_inbound.json"' \
    'if [ -f "$bridge" ]; then jq -c ".inbounds[0]" "$bridge"; else echo absent; fi >>"${CA_CALLS}"' 'exit 1' >"${CA_ROOT}/sing-box/sing-box"
chmod +x "${CA_ROOT}/sing-box/sing-box"
for _wired in true false; do
    ca_multi "{\"has_xray\":${_wired}}"
    CA_MERGE_FNS="${_caMergeFns}" run_ca 'eval "${CA_MERGE_FNS}"; singBoxMergeConfig' >/dev/null 2>&1
done
assert_equals '{"type":"socks","tag":"chain_bridge_in","listen":"127.0.0.1","listen_port":31111}|absent' "$(paste -sd '|' "${CA_CALLS}")" \
    "singBoxMergeConfig：merge 读取片段时，桥入站随出口表接入和撤掉"

# --- 四类本机出口（WARP、本机 IPv4 / IPv6、解锁 DNS、解锁 SNI）：片段、规则前按出口的解析器再解析、SNI 规则带目标地址 ---
ca_reset
CA_EXITS='[{"name": "us", "ip": "198.51.100.1", "port": 5001, "bridge_port": 31112}, {"name": "v6", "source": "local", "family": "ipv6", "bridge_port": 31113},
    {"name": "w4", "source": "warp", "family": "ipv4"}, {"name": "nf", "source": "dns", "server": "203.0.113.53"}, {"name": "sn", "source": "sni", "server": "203.0.113.80"}]'
ca_norm() { jq -cS . <<<"$1"; }
assert_equals '{"outbounds":[{"type":"direct","tag":"v6","domain_resolver":{"server":"google","strategy":"ipv6_only"}}]}' \
    "$(run_ca "chainLocalExitFragment '$(jq -c '.[1]' <<<"${CA_EXITS}")' | jq -c ." 2>&1)" "本机出口片段（本机 IPv6）：direct 出站自带 ipv6_only 的解析器"
assert_equals '{"outbounds":[{"type":"direct","tag":"nf","domain_resolver":{"server":"dns-nf"}}],"dns":{"servers":[{"type":"udp","tag":"dns-nf","server":"203.0.113.53"}]}}' \
    "$(run_ca "chainLocalExitFragment '$(jq -c '.[3]' <<<"${CA_EXITS}")' | jq -c ." 2>&1)" "本机出口片段（解锁 DNS）：DNS 服务器与指向它的 direct 出站在同一个片段里"
assert_equals '{"outbounds":[{"type":"direct","tag":"sn"}]}' "$(run_ca "chainLocalExitFragment '$(jq -c '.[4]' <<<"${CA_EXITS}")' | jq -c ." 2>&1)" \
    "本机出口片段（解锁 SNI）：普通 direct，目标地址挂在规则上"
assert_equals '{"endpoints":[{"type":"wireguard","tag":"w4","address":["172.16.0.2/32","fd01::2/128"],"private_key":"K","peers":[{"address":"162.159.192.1","port":2408,"public_key":"P","reserved":[1,2,3],"allowed_ips":["0.0.0.0/0","::/0"]}]}]}' \
    "$(run_ca 'secretKeyWarpReg=K publicKeyWarpReg=P addressWarpReg=fd01::2 reservedWarpReg=" [1, 2, 3]"; chainWarpFragment w4 | jq -c .' 2>&1)" "本机出口片段（WARP）：endpoint 两族地址都带"
mkdir -p "${CA_ROOT}/warp" && : >"${CA_ROOT}/warp/config" && printf '#!/bin/sh\nexit 1\n' >"${CA_ROOT}/warp/warp-reg" && chmod +x "${CA_ROOT}/warp/warp-reg"
_caWarp=$(sed -n '/^readConfigWarpReg() {/,/^}/p' install.sh)
_out=$(CA_WARP_FNS="${_caWarp}" run_ca 'eval "${CA_WARP_FNS}"; installWarpReg() { :; }; chainWarpEnsureRegistered; echo rc=$?' 2>&1)
assert_equals "rc=1|gone" "$(tail -n 1 <<<"${_out}")|$([[ -e "${CA_ROOT}/warp/config" ]] && echo kept || echo gone)" "WARP 注册：注册信息是空的就失败，空文件删掉（留着的话下次不再注册）"
printf 'private_key: K\npublic_key: P\nreserved: [1, 2, 3]\nv4: 172.16.0.2\nv6: fd01::2\n' >"${CA_ROOT}/warp/config"
_out=$(CA_WARP_FNS="${_caWarp}" run_ca 'eval "${CA_WARP_FNS}"; installWarpReg() { :; }; chainWarpEnsureRegistered; echo "rc=$?|${secretKeyWarpReg}|${addressWarpReg}"' 2>&1)
assert_equals "rc=0|K|fd01::2" "$(tail -n 1 <<<"${_out}")" "WARP 注册：已有注册信息直接用"
rm -rf "${CA_ROOT}/warp"

ca_multi "{\"default_chain\": \"w4\", \"chains\": ${CA_EXITS}, \"rules\": [{\"type\": \"custom\", \"value\": \"a.com\", \"chain\": \"sn\"}, {\"type\": \"ip_cidr\", \"value\": \"203.0.113.0/24\", \"chain\": \"us\"},
    {\"type\": \"custom\", \"value\": \"b.com\", \"chain\": \"v6\"}, {\"type\": \"custom\", \"value\": \"c.com\", \"chain\": \"nf\"}, {\"type\": \"custom\", \"value\": \"d.com\", \"chain\": \"us\"}]}"
run_ca "${_caRoute}" >/dev/null 2>&1
assert_equals "$(ca_norm "[${CA_SNIFF},{\"domain_suffix\":[\"a.com\"],\"outbound\":\"sn\",\"override_address\":\"203.0.113.80\"},${CA_LAZY},{\"ip_cidr\":[\"203.0.113.0/24\"],\"outbound\":\"us\"},
    {\"domain_suffix\":[\"b.com\"],\"action\":\"resolve\",\"server\":\"google\",\"strategy\":\"ipv6_only\"},{\"domain_suffix\":[\"b.com\"],\"outbound\":\"v6\"},
    {\"domain_suffix\":[\"c.com\"],\"action\":\"resolve\",\"server\":\"dns-nf\"},{\"domain_suffix\":[\"c.com\"],\"outbound\":\"nf\"},{\"domain_suffix\":[\"d.com\"],\"outbound\":\"us\"},
    {\"action\":\"resolve\",\"server\":\"google\",\"strategy\":\"ipv4_only\"}]")" "$(jq -cS '.route.rules' "${CA_F}/chain_route.json")" \
    "本机出口路由：SNI 规则带 override_address；指向本机 IPv6 / 解锁 DNS 的规则前各按它的解析器 resolve；默认出口是 WARP 时末尾再 resolve；链路规则不加"
ca_multi "{\"default_chain\": \"us\", \"chains\": ${CA_EXITS}, \"rules\": [{\"type\": \"ip_cidr\", \"value\": \"203.0.113.0/24\", \"chain\": \"v6\"}]}"
run_ca "${_caRoute}" >/dev/null 2>&1
assert_equals "$(ca_norm "[${CA_SNIFF},${CA_LAZY},{\"ip_cidr\":[\"203.0.113.0/24\"],\"action\":\"resolve\",\"server\":\"google\",\"strategy\":\"ipv6_only\"},{\"ip_cidr\":[\"203.0.113.0/24\"],\"outbound\":\"v6\"}]")" \
    "$(jq -cS '.route.rules' "${CA_F}/chain_route.json")" "本机出口路由：IP 段规则指向本机 IPv6 时惰性解析排在最前，默认出口是链路时末尾不加 resolve"

# 按账号指到自带解析器的出口：账号规则排在所有分流规则之前，同样要先按出口的解析器 resolve
ca_multi "{\"chains\": ${CA_EXITS}, \"accounts\": {\"alice\": \"v6\", \"bob\": \"us\"}}"
jq -n '{inbounds: [{type: "socks", tag: "chain_bridge_in"}, {type: "hysteria2", tag: "hy2", users: [{name: "alice-singbox_hysteria2"}, {name: "bob-singbox_hysteria2"}]}], route: {rules: [], final: "direct"}}' >"${CA_MERGED}"
run_ca "chainAccountInject ${CA_MERGED}" >/dev/null 2>&1
assert_equals "$(ca_norm '[{"inbound":["chain_acct_in_us","chain_acct_in_v6"],"action":"sniff","timeout":"1s"},{"inbound":["chain_acct_in_us"],"outbound":"us"},
    {"inbound":["chain_acct_in_v6"],"action":"resolve","server":"google","strategy":"ipv6_only"},{"inbound":["chain_acct_in_v6"],"outbound":"v6"},{"auth_user":["bob-singbox_hysteria2"],"outbound":"us"},
    {"auth_user":["alice-singbox_hysteria2"],"action":"resolve","server":"google","strategy":"ipv6_only"},{"auth_user":["alice-singbox_hysteria2"],"outbound":"v6"}]')" \
    "$(jq -cS '.route.rules' "${CA_MERGED}")" "注入（本机出口）：指到本机 IPv6 的账号，桥与 auth_user 两条规则前都先 resolve；指到链路的不加"
ca_multi "{\"chains\": ${CA_EXITS}, \"accounts\": {\"alice\": \"sn\"}}"
_out=$(run_ca 'chainAccountReadState; echo rc=$?' 2>&1)
assert_contains "${_out}" "alice=sn" "按账号选出口：指到解锁 SNI 的映射不合法（账号规则带不上目标地址），点名"
assert_equals "rc=1" "$(tail -n 1 <<<"${_out}")" "按账号选出口：指到解锁 SNI 时读状态返回 1，合并随之失败"

# 向导：本机没有那一族网络、SNI 填内网地址、SNI 想当默认出口都拒；通过的写片段、状态与规则
ca_multi '{"chains": []}'
_caAdd='generateNextChainName() { echo chain_1; }; isChainNameExists() { false; }; isValidIP() { [[ "$1" != bad ]]; }; isLocalBlockedIP() { [[ "$1" == 10.* ]]; }
    hostHasRouteTo() { [[ "$1" == "${CA_ROUTE:-none}" ]]; }'
_out=$(printf '2\n' | run_ca "${_caAdd}; addLocalExitAsChain local; echo rc=\$?" 2>&1)
assert_contains "${_out}" "这台机器没有 IPv6 网络" "加本机 IPv6 出口：本机没有 IPv6 路由时拒绝（不然规则命中的流量进黑洞）"
assert_equals "rc=1|0" "$(tail -n 1 <<<"${_out}")|$(jq '.chains | length' "${CA_MULTI}")" "加本机 IPv6 出口：拒绝时状态不动"
_out=$(printf '2\nv6out\n2\nb.com\n' | CA_ROUTE=2001:500:2::c run_ca "${_caAdd}; addLocalExitAsChain local; echo rc=\$?" 2>&1)
assert_equals 'rc=0|{"name":"v6out","source":"local","family":"ipv6"}|ipv6_only|[{"type":"custom","value":"b.com","chain":"v6out"}]' \
    "$(tail -n 1 <<<"${_out}")|$(jq -c '.chains[0]' "${CA_MULTI}")|$(jq -r '.outbounds[0].domain_resolver.strategy' "${CA_F}/chain_outbound_v6out.json")|$(jq -c '.rules' "${CA_MULTI}")" \
    "加本机 IPv6 出口：状态、出站片段、规则都写上"
_out=$(printf '10.0.0.5\nsnbad\n2\na.com\n' | run_ca "${_caAdd}; addLocalExitAsChain sni; echo rc=\$?" 2>&1)
assert_equals "rc=1|1" "$(tail -n 1 <<<"${_out}")|$(jq '.chains | length' "${CA_MULTI}")" "加解锁 SNI 出口：内网地址在输入处拒"
_out=$(printf '203.0.113.80\nsn\n5\n' | run_ca "${_caAdd}; addLocalExitAsChain sni; echo rc=\$?" 2>&1)
assert_contains "${_out}" "不能做默认出口" "加解锁 SNI 出口：选「默认」时说明原因"
assert_equals "rc=1|1|no" "$(tail -n 1 <<<"${_out}")|$(jq '.chains | length' "${CA_MULTI}")|$([[ -e "${CA_F}/chain_outbound_sn.json" ]] && echo yes || echo no)" "加解锁 SNI 出口：选「默认」时不写状态也不留片段"
_out=$(printf '203.0.113.53\nnf\n5\n' | run_ca "${_caAdd}; addLocalExitAsChain dns; echo rc=\$?" 2>&1)
assert_equals "rc=0|nf|dns-nf" "$(tail -n 1 <<<"${_out}")|$(jq -r '.default_chain' "${CA_MULTI}")|$(jq -r '.dns.servers[0].tag' "${CA_F}/chain_outbound_nf.json")" \
    "加解锁 DNS 出口：可以做默认出口"
_out=$(printf 'bad\n' | run_ca "${_caAdd}; addLocalExitAsChain dns; echo rc=\$?" 2>&1)
assert_equals "rc=1" "$(tail -n 1 <<<"${_out}")" "加解锁 DNS 出口：不是 IP 的在输入处拒"
# 配置码 / 手动、外部节点、本机类三种向导共用命名、选规则与落盘那几步
ca_multi '{"chains": []}'
: >"${CA_CALLS}"
jq -cn '{nodes: [{id: "n1", name: "used", type: "trojan", server: "192.0.2.30", server_port: 443, password: "p"}, {id: "n2", name: "free", type: "socks", server: "192.0.2.31", server_port: 1080}]}' \
    >"${CA_ROOT}/sing-box/conf/external_node_info.json"
_out=$(printf '2\nextout\n2\nc.com\n' | run_ca "${_caAdd}; addExternalNodeAsChain; echo rc=\$?" 2>&1)
assert_equals 'rc=0|{"name":"extout","ip":"192.0.2.31","port":1080,"source":"external","external_node_id":"n2","external_type":"socks"}|extout|[{"type":"custom","value":"c.com","chain":"extout"}]' \
    "$(tail -n 1 <<<"${_out}")|$(jq -c '.chains[0]' "${CA_MULTI}")|$(jq -r '.outbounds[0].tag' "${CA_F}/chain_outbound_extout.json")|$(jq -c '.rules' "${CA_MULTI}")" \
    "加外部节点出口：出口表条目、出站片段、规则都写上"
assert_contains "${_out}" "外部节点: free (socks)" "加外部节点出口：结果里写明用的是哪个节点"
_out=$(printf '203.0.113.9\n0443\n' | run_ca 'chainReadManualExit; echo rc=$?')
assert_equals "rc=1" "$(tail -n 1 <<<"${_out}")" "手动加链路：带前导零的出口端口在输入处拒绝"
_out=$(printf '203.0.113.9\n4000\nkey1\n\n\n5\n' | run_ca "${_caAdd}; addSingleChainOutbound manual; echo rc=\$?" 2>&1)
assert_equals 'rc=0|chain_1|{"name":"chain_1","ip":"203.0.113.9","port":4000,"method":"2022-blake3-aes-128-gcm","password":"key1"}|203.0.113.9' \
    "$(tail -n 1 <<<"${_out}")|$(jq -r '.default_chain' "${CA_MULTI}")|$(jq -c '.chains[1]' "${CA_MULTI}")|$(jq -r '.outbounds[0].server' "${CA_F}/chain_outbound_chain_1.json")" \
    "手动加链路并设为默认：出口表条目、默认出口、出站片段都写上"
assert_contains "${_out}" "目标: 203.0.113.9:4000" "手动加链路：结果里的目标是填的地址和端口"
rm -f "${CA_MULTI}"
_out=$(run_ca 'chainStoreExit "{\"name\":\"lost\"}" "{\"outbounds\":[]}" >/dev/null 2>&1; echo rc=$?' 2>&1)
assert_equals "rc=1|no" "$(tail -n 1 <<<"${_out}")|$([[ -e "${CA_F}/chain_outbound_lost.json" ]] && echo yes || echo no)" "出口落盘：出口表没写成时不留出站片段"
ca_multi "{\"chains\": ${CA_EXITS}}"
_caSetDefault=$(sed -n '/^setDefaultChain() {/,/^}/p' install.sh)
# ca_set_default INPUT → 跑一遍 setDefaultChain，打印去色的屏幕，最后一行 rc=…
ca_set_default() {
    : >"${CA_CALLS}"
    printf "$1" | CA_SD="${_caSetDefault}" run_ca 'eval "${CA_SD}"; setDefaultChain; echo rc=$?' 2>&1 | sed 's/\x1b\[[0-9;]*m//g'
}
_out=$(ca_set_default '6\n')
assert_equals "0|1|rc=1|direct|" "$(grep -c 'sn (' <<<"${_out}")|$(grep -cE '^ *5\. 直连.*\[默认\]' <<<"${_out}")|$(tail -n 1 <<<"${_out}")|$(jq -r '.default_chain' "${CA_MULTI}")|$(cat "${CA_CALLS}")" \
    "设默认出口：解锁 SNI 不列出来，直连排最后并标着当前默认；超出范围的序号不改状态"
_out=$(ca_set_default '1,2\n')
assert_equals "rc=1|direct" "$(tail -n 1 <<<"${_out}")|$(jq -r '.default_chain' "${CA_MULTI}")" "设默认出口：「1,2」这类输入算无效，不把两个名字写进 default_chain"
_out=$(ca_set_default '3\n')
assert_equals "rc=0|w4|routeConfig merge reloadCore" "$(tail -n 1 <<<"${_out}")|$(jq -r '.default_chain' "${CA_MULTI}")|$(paste -sd ' ' - <"${CA_CALLS}")" "设默认出口：选中的出口写进状态并重新生成路由"
_out=$(ca_set_default '\n')
assert_equals "rc=0|w4|" "$(tail -n 1 <<<"${_out}")|$(jq -r '.default_chain' "${CA_MULTI}")|$(cat "${CA_CALLS}")" "设默认出口：回车保留当前默认，不重启内核"
_out=$(ca_set_default '5\n')
assert_equals "rc=0|direct" "$(tail -n 1 <<<"${_out}")|$(jq -r '.default_chain' "${CA_MULTI}")" "设默认出口：选最后一项改回直连"
# sing-box 不认新配置：默认出口写回原来的；留着新的话，重试会因为「没换」直接报成功、其实没生效
_out=$(CA_MERGE_RC=1 ca_set_default '3\n')
assert_equals "rc=1|direct|routeConfig merge routeConfig" "$(tail -n 1 <<<"${_out}")|$(jq -r '.default_chain' "${CA_MULTI}")|$(paste -sd ' ' - <"${CA_CALLS}")" \
    "设默认出口（合并失败）：状态改回原来的默认，路由按它重新生成，不重启内核"
_out=$(ca_set_default '3\n')
assert_equals "rc=0|w4|routeConfig merge reloadCore" "$(tail -n 1 <<<"${_out}")|$(jq -r '.default_chain' "${CA_MULTI}")|$(paste -sd ' ' - <"${CA_CALLS}")" \
    "设默认出口（排除故障后重试）：真的去合并并重启，不是假成功"
# 路由生成不出来和合并不过一样处理：改回、不合并、不重启
_out=$(printf '1\n' | CA_SD="${_caSetDefault}" run_ca 'eval "${CA_SD}"; generateMultiChainRouteConfig() { echo routeConfig >>"${CA_CALLS}"; return 1; }; : >"${CA_CALLS}"; setDefaultChain; echo rc=$?' 2>&1)
assert_equals "rc=1|w4|routeConfig routeConfig" "$(tail -n 1 <<<"${_out}")|$(jq -r '.default_chain' "${CA_MULTI}")|$(paste -sd ' ' - <"${CA_CALLS}")" \
    "设默认出口（路由生成失败）：状态改回原来的默认，不去合并、不重启内核"
# 装了 Xray 协议、Xray 侧却没接线：换默认出口时接上，不然报已设置而 Xray 账号照旧从本机直连；状态页在接上之前标出来
ca_multi "{\"chains\": ${CA_EXITS}, \"has_xray\": false}"
echo '{"inbounds":[]}' >"${CA_X}/07_VLESS_vision_reality_inbounds.json"
_out=$(CA_ST="$(sed -n '/^showMultiChainStatus() {/,/^}/p' install.sh)" run_ca 'eval "${CA_ST}"; singBoxDaemonRunning() { return 0; }; showMultiChainStatus' 2>&1)
assert_equals "1" "$(grep -c 'Xray 的协议没接进来' <<<"${_out}")" "出口状态（Xray 没接线）：标出 Xray 账号在直连"
# 接了线之后合并不过：刚接的线一起拆。留着的话 Xray 下次启动把流量交给 sing-box 里还没有的桥，重试成功后 has_xray 也一直是 false
_out=$(CA_MERGE_RC=1 ca_set_default '3\n')
assert_equals "rc=1|direct|false|no|no|0" \
    "$(tail -n 1 <<<"${_out}")|$(jq -r '.default_chain' "${CA_MULTI}")|$(jq -r '.has_xray' "${CA_MULTI}")|$([[ -f "${CA_X}/chain_outbound.json" ]] && echo yes || echo no)|$([[ -f "${CA_F}/chain_bridge_inbound.json" ]] && echo yes || echo no)|$(grep -c chain_proxy "${CA_X}/09_routing.json")" \
    "设默认出口（Xray 没接线、合并失败）：出口表改回，刚接的线（Xray 出站、桥入站、路由）一起拆掉"
_out=$(ca_set_default '3\n')
assert_equals "rc=0|w4|true|yes|31111|routeConfig merge reloadCore" \
    "$(tail -n 1 <<<"${_out}")|$(jq -r '.default_chain' "${CA_MULTI}")|$(jq -r '.has_xray' "${CA_MULTI}")|$([[ -f "${CA_X}/chain_outbound.json" ]] && echo yes || echo no)|$(jq -r '.inbounds[0].listen_port' "${CA_F}/chain_bridge_inbound.json")|$(paste -sd ' ' - <"${CA_CALLS}")" \
    "设默认出口（Xray 没接线）：先接上 Xray（桥入站、has_xray、Xray 出站），再生成路由、合并、重载"
_out=$(CA_ST="$(sed -n '/^showMultiChainStatus() {/,/^}/p' install.sh)" run_ca 'eval "${CA_ST}"; singBoxDaemonRunning() { return 0; }; showMultiChainStatus' 2>&1)
assert_equals "0" "$(grep -c 'Xray 的协议没接进来' <<<"${_out}")" "出口状态（Xray 已接线）：不出这一行"

ca_reset
ca_multi "{\"chains\": ${CA_EXITS}, \"has_xray\": false}"
echo '{"inbounds":[]}' >"${CA_X}/07_VLESS_vision_reality_inbounds.json"
run_ca 'multiChainEnsureXrayWired' >/dev/null
_caWiringFiles=("${CA_MULTI}" "${CA_F}/chain_bridge_inbound.json" "${CA_X}/chain_outbound.json" "${CA_X}/09_routing.json")
_caWiringBefore=$(cksum "${_caWiringFiles[@]}")
rm -f "${CA_X}/chain_outbound.json"
_out=$(CA_MERGE_RC=1 ca_set_default '3\n')
assert_equals "rc=1|${_caWiringBefore}" "$(tail -n 1 <<<"${_out}")|$(cksum "${_caWiringFiles[@]}" 2>/dev/null)" \
    "chainCommitTable：重装后改默认出口失败，旧表、桥入站、Xray 出站与路由全部恢复成原先接线的内容"
rm -f "${CA_X}/07_VLESS_vision_reality_inbounds.json" "${CA_X}/chain_outbound.json" "${CA_X}/09_routing.json" "${CA_X}/local_block_tail_outbound.json"
ca_multi "{\"chains\": ${CA_EXITS}}"
# 规则输入：空项与非域名在输入处拦下；空项进了规则，sing-box 整份配置都不认，之后每次重启都撞上
assert_equals "rc=0|custom|netflix.com|自定义域名" "$(_caRule "" '2\nnetflix.com, \n')" "选规则（自定义域名）：结尾的逗号加空格不留下空项"
assert_equals "rc=0|custom|a.com,.b.org|自定义域名" "$(_caRule "" '2\n a.com,, .b.org\n')" "选规则（自定义域名）：去空白、丢空项，前导点照收"
assert_equals "rc=0|custom|ok.com|自定义域名" "$(_caRule "" '2\nhttp://a.com/x\n2\n , \n2\na.com b.com\n2\nok.com\n')" "选规则（自定义域名）：不是域名、全是空项、拿空格当分隔的都重问（不把两个域名粘成一个）"
assert_equals "a.com,b.example.org" "$(run_ca 'chainCleanDomains "A.COM, b.Example.org"' 2>/dev/null)" "自定义域名：转成小写（sing-box 的域名规则区分大小写，带大写的永远不命中）"
assert_equals "0|1|1|1" "$(run_ca 'for c in "10.0.0.0/8, 2001:db8::/32" "010.0.0.0/8" ":::/0" "10.0.0.256/8"; do validateIpCidrs "$c"; echo $?; done' 2>/dev/null | paste -sd'|' -)" \
    "IP CIDR：前导零、三个冒号、超界的段都拒（sing-box 不认，写进去整份配置起不来）"
# 收的表里每一项 sing-box check 都得认；拒的表除了 IPv4 映射写法与不带前缀（sing-box 认，这里不收）都是它不认的。打印的是判错的项
_caCidrOk=("10.0.0.0/8" "0.0.0.0/0" "192.168.1.0/24, 172.16.0.0/12" "2001:db8::/32" "::/0" "::1/128" "fe80::1/64" "1:2:3:4:5:6:7:8/64" "1:2:3:4:5:6:7::/112" "::2:3:4:5:6:7:8/128" "10.0.0.0/8 , 2001:DB8::/32")
_caCidrBad=("10.0.0.0/08" "10.0.0.0/00" "10.0.0.0/33" "2001:db8::/064" "2001:db8::/129" "::1::/64" "1:2:3/64" "1::2::3/64" "2001:db8:/32" ":1::/64" "1::2:/64" "1:2:3:4:5:6:7:8::/64" "1:2:3:4:5:6:7:8:9/64" "12345::/16" "::ffff:1.2.3.4/128" "2001:db8::")
assert_equals "done" "$(run_ca "for c in $(printf '%q ' "${_caCidrOk[@]}"); do validateIpCidrs \"\$c\" || echo \"\$c\"; done; echo done" 2>/dev/null | paste -sd'|' -)" \
    "IP CIDR：正常写法照收（前缀 0、:: 在头尾或中间、完整 8 段、大写十六进制、带空格的逗号列表）"
assert_equals "done" "$(run_ca "for c in $(printf '%q ' "${_caCidrBad[@]}"); do validateIpCidrs \"\$c\" && echo \"\$c\"; done; echo done" 2>/dev/null | paste -sd'|' -)" \
    "IP CIDR：前缀前导零或越界、两个 ::、段数不对、单个冒号打头结尾、IPv4 映射写法、没有前缀都拒"
# 删一条规则；出口表改了而 sing-box 不认时整份写回
ca_multi '{"rules": [{"type": "custom", "value": "a.com", "chain": "us"}, {"type": "geoip", "value": "jp", "chain": "jp"}]}'
_out=$(printf '9\n' | run_ca 'chainDeleteRule 2; echo rc=$?' 2>&1)
assert_equals "rc=1|2" "$(tail -n 1 <<<"${_out}")|$(jq '.rules | length' "${CA_MULTI}")" "删规则：序号越界不删"
_out=$(printf '1\n' | run_ca 'chainDeleteRule 2; echo rc=$?' 2>&1)
assert_equals 'rc=0|[{"type":"geoip","value":"jp","chain":"jp"}]' "$(tail -n 1 <<<"${_out}")|$(jq -c '.rules' "${CA_MULTI}")" "删规则：按序号删掉那一条，别的不动"
assert_contains "${_out}" "a.com → us" "删规则：列表里看得到每条规则的内容与去向"
_caBefore=$(cat "${CA_MULTI}")
jq '.chains += [{name: "newone", ip: "198.51.100.9", port: 5009}] | .rules += [{type: "custom", value: "x.com", chain: "newone"}]' <<<"${_caBefore}" >"${CA_MULTI}"
echo '{"outbounds":[]}' >"${CA_F}/chain_outbound_newone.json"
echo '{"outbounds":[]}' >"${CA_F}/chain_outbound_us.json"
: >"${CA_CALLS}"
run_ca "chainRevertTable '${_caBefore}'" >/dev/null 2>&1
assert_equals "$(jq -cS . <<<"${_caBefore}")|no|yes|routeConfig" \
    "$(jq -cS . "${CA_MULTI}")|$([[ -e "${CA_F}/chain_outbound_newone.json" ]] && echo yes || echo no)|$([[ -e "${CA_F}/chain_outbound_us.json" ]] && echo yes || echo no)|$(cat "${CA_CALLS}")" \
    "出口表回滚：状态写回原样，新加的出口片段收掉、原有的留着，路由按原样重新生成"
# 表写不回去：新出口的片段不收，不然剩下一张指着不存在出站的表
jq '.chains += [{name: "newone", ip: "198.51.100.9", port: 5009}]' <<<"${_caBefore}" >"${CA_MULTI}"
echo '{"outbounds":[]}' >"${CA_F}/chain_outbound_newone.json"
_out=$(run_ca "writeChainInfoAtomic() { return 1; }; chainRevertTable '${_caBefore}'; echo rc=\$?" 2>&1)
assert_equals "rc=1|yes" "$(tail -n 1 <<<"${_out}")|$([[ -e "${CA_F}/chain_outbound_newone.json" ]] && echo yes || echo no)" "出口表回滚（表写不回去）：返回 1，新出口的片段留着"
rm -f "${CA_F}/chain_outbound_newone.json"
printf '%s\n' "${_caBefore}" >"${CA_MULTI}"
ca_multi '{}'
# 入口删光了出口，表照留：列表里不能冒出空条目，测试不去测一个空出口
ca_multi '{"chains": [], "default_chain": "us"}'
_out=$(printf '1\n' | CA_SD="${_caSetDefault}" run_ca 'eval "${CA_SD}"; setDefaultChain; echo rc=$?' 2>&1 | sed 's/\x1b\[[0-9;]*m//g')
assert_equals "rc=0|direct|0" "$(tail -n 1 <<<"${_out}")|$(jq -r '.default_chain' "${CA_MULTI}")|$(grep -cE '^ *[0-9]+\. *$' <<<"${_out}")" "设默认出口（出口表空着）：不列空条目，1 就是直连"
_caStatus=$(sed -n '/^showMultiChainStatus() {/,/^}/p' install.sh)
_out=$(CA_ST="${_caStatus}" run_ca 'eval "${CA_ST}"; singBoxDaemonRunning() { return 0; }; showMultiChainStatus' 2>&1)
assert_equals "1|0" "$(grep -c '没有可用的出口' <<<"${_out}")|$(grep -c '•' <<<"${_out}")" "出口状态（出口表空着）：写明没有出口，不打空条目"
_out=$(run_ca "testMultiChainConnection; echo rc=\$?" 2>&1)
assert_equals "1|0|rc=0" "$(grep -c '没有可用的出口' <<<"${_out}")|$(grep -c '并行测试' <<<"${_out}")|$(tail -n 1 <<<"${_out}")" "测出口（出口表空着）：直接说没有出口，不去测一个空出口"
# 默认出口只记在 default_chain：向导收尾时选的默认，状态页也要标出来
ca_multi '{"has_xray": false}'
_caFinPick='multiChainRestoreAccounts() { :; }; handleSingBox() { :; }; pgrep() { echo 4242; }; showMultiChainSummary() { :; }; testMultiChainConnection() { :; }; sleep() { :; }
    singBoxDaemonRunning() { return 0; }; finalizeMultiChainConfig >/dev/null 2>&1; showMultiChainStatus'
_out=$(printf '1\n' | CA_ST="${_caStatus}" run_ca "eval \"\${CA_ST}\"; ${_caFinPick}" 2>&1)
assert_equals "us|1" "$(jq -r '.default_chain' "${CA_MULTI}")|$(grep -c 'us: .*\[默认\]' <<<"${_out}")" "向导收尾选了默认出口：状态页把它标成默认"
ca_multi '{"has_xray": false, "chains": [{"name": "sn", "source": "sni", "server": "203.0.113.80"}]}'
_out=$(printf '\n' | run_ca "${_caFinPick%finalizeMultiChainConfig*}finalizeMultiChainConfig" 2>&1 | sed 's/\x1b\[[0-9;]*m//g')
assert_equals "1|0|direct" "$(grep -c '1\. 直连' <<<"${_out}")|$(grep -cE '^ *[0-9]+\. *$' <<<"${_out}")|$(jq -r '.default_chain' "${CA_MULTI}")" \
    "向导收尾（只有解锁 SNI 出口）：只列直连，不列空条目，回车留着直连"
ca_multi '{"has_xray": false}'
_out=$(printf '1,2\n' | run_ca "${_caFinPick%finalizeMultiChainConfig*}finalizeMultiChainConfig; echo rc=\$?" 2>&1)
assert_equals "rc=0|direct" "$(tail -n 1 <<<"${_out}")|$(jq -r '.default_chain' "${CA_MULTI}")" "向导收尾：选默认出口时输入无效就留着直连，向导照常走完"
# 状态改不成时旧文件原样留着：直接重定向再 mv 会在 jq 失败时把出口表写成空文件
ca_multi '{}'
_before=$(cat "${CA_MULTI}")
_out=$(run_ca 'chainFileModify "${CHAIN_MULTI_INFO}" ".chains += [{port: \$p}]" --argjson p notjson; echo rc=$?' 2>&1)
assert_equals "rc=1|same" "$(tail -n 1 <<<"${_out}")|$([[ "$(cat "${CA_MULTI}")" == "${_before}" ]] && echo same || echo changed)" "改链式状态：jq 失败时返回 1，原文件不动"
_out=$(run_ca 'chainFileModify "${CHAIN_MULTI_INFO}" ".default_chain = \$n" --arg n hk; echo rc=$?' 2>&1)
assert_equals "rc=0|hk|3" "$(tail -n 1 <<<"${_out}")|$(jq -r '.default_chain' "${CA_MULTI}")|$(jq '.chains | length' "${CA_MULTI}")" "改链式状态：成功时只动指定的字段"
ca_multi "{\"chains\": ${CA_EXITS}}"
assert_equals "us 198.51.100.1:5001|v6 本机 IPv6|w4 WARP IPv4|nf 解锁 DNS 203.0.113.53|sn 解锁 SNI 203.0.113.80" \
    "$(run_ca "jq -c '.chains[]' '${CA_MULTI}' | while read -r c; do printf '%s %s|' \"\$(jq -r .name <<<\"\$c\")\" \"\$(chainExitTarget \"\$c\")\"; done" 2>&1 | sed 's/|$//')" \
    "出口的显示目标：链路是 ip:port，本机类出口是类型加地址族或服务器"
# 连通测试：本机类出口不测出口 IP；WARP 按它的 endpoint 片段去取
printf '%s\n' '{"outbounds":[{"type":"shadowsocks","tag":"us"}]}' >"${CA_F}/chain_outbound_us.json"
printf '%s\n' '{"endpoints":[{"type":"wireguard","tag":"w4"}]}' >"${CA_F}/chain_outbound_w4.json"
mkdir -p "${CA_ROOT}/tmp"
_out=$(run_ca "export TMPDIR=${CA_ROOT}/tmp; singBoxProbeExitIP() { echo \"probe \$2 \$(jq -c 'keys' <<<\"\$1\")\" >>\"\${CA_CALLS}\"; echo 192.0.2.9; }; date() { echo 1000000000; }; testMultiChainConnection" 2>&1)
assert_equals "3|2" "$(grep -c '不测出口 IP' <<<"${_out}")|$(grep -c '^probe ' "${CA_CALLS}")" "测多链路：本机 IPv6、解锁 DNS、解锁 SNI 三个标成不测，只探链路与 WARP"
assert_contains "$(cat "${CA_CALLS}")" 'probe w4 ["endpoints","outbounds"]' "测多链路：WARP 把 endpoint 片段交给探测"
# 探测 endpoint 出口：不走 tools fetch（握手没完成就报未就绪），起临时实例经本机入站取；临时配置带私钥，不能让别人读。
# sleep 留 1 秒：桩是后台起的，要赶在临时配置被删之前读到它
printf '#!/bin/sh\necho "sb $1 $(stat -c %%a "$3") $(jq -c "[.inbounds[0].type, .route.final, .endpoints[0].tag]" "$3")" >>"%s"\n' "${CA_CALLS}" >"${CA_ROOT}/sing-box/sing-box" && chmod +x "${CA_ROOT}/sing-box/sing-box"
: >"${CA_CALLS}"
_out=$(run_ca "export TMPDIR=${CA_ROOT}/tmp; sleep() { command sleep 1; }; CA_HTTP=192.0.2.44; singBoxProbeExitIP '{\"outbounds\":[],\"endpoints\":[{\"type\":\"wireguard\",\"tag\":\"w4\"}]}' w4; echo rc=\$?" 2>&1)
assert_equals "192.0.2.44|rc=0" "$(paste -sd '|' - <<<"${_out}")" "探测 endpoint 出口：返回经临时实例取到的地址"
assert_contains "$(cat "${CA_CALLS}")" 'sb run 600 ["mixed","w4","w4"]' "探测 endpoint 出口：起的是带本机入站、默认出口指向它的临时实例，配置文件只有 root 能读"
assert_contains "$(cat "${CA_CALLS}")" "-x socks5h://127.0.0.1:" "探测 endpoint 出口：经临时实例的本机入站取，不用 tools fetch"
assert_equals "0" "$(find "${CA_ROOT}/tmp" -type f | wc -l | tr -d ' ')" "探测 endpoint 出口：临时配置用完就删"
rm -f "${CA_ROOT}/sing-box/sing-box"

# --- 出口机的路由并进同一个生成器：经链路进来的流量走本机的出口表与规则；出口机只许加本机类出口 ---
CA_EXIT="${CA_ROOT}/sing-box/conf/chain_exit_info.json"
CA_RELAY="${CA_ROOT}/sing-box/conf/chain_relay_info.json"
CA_EXIT_SNIFF='{"inbound":"chain_inbound","action":"sniff","timeout":"1s"}'
ca_reset
printf '%s\n' '{"role":"exit","port":5000,"domain_strategy":"prefer_ipv4"}' >"${CA_EXIT}"
run_ca "${_caRoute}" >/dev/null 2>&1
assert_equals "{\"route\":{\"rules\":[${CA_EXIT_SNIFF},{\"inbound\":\"chain_inbound\",\"action\":\"resolve\",\"strategy\":\"prefer_ipv4\"},{\"inbound\":[\"chain_inbound\"],\"outbound\":\"direct\"}],\"final\":\"direct\",\"default_domain_resolver\":\"google\"}}" \
    "$(jq -c . "${CA_F}/chain_route.json")" "出口机路由（只当出口）：和以前手写的那份一样，sniff、按所选策略解析、链路流量直连"
printf '%s\n' '{"role":"exit","port":5000,"domain_strategy":""}' >"${CA_EXIT}"
run_ca "${_caRoute}" >/dev/null 2>&1
assert_equals "[${CA_EXIT_SNIFF},{\"inbound\":[\"chain_inbound\"],\"outbound\":\"direct\"}]" "$(jq -c '.route.rules' "${CA_F}/chain_route.json")" "出口机路由（双栈自动）：不加解析"
printf '%s\n' '{"role":"exit","port":5000,"domain_strategy":"prefer_ipv6"}' >"${CA_EXIT}"
CA_LOCAL_EXITS='[{"name": "v6", "source": "local", "family": "ipv6"}, {"name": "nf", "source": "dns", "server": "203.0.113.53"}]'
ca_multi "{\"has_xray\": false, \"chains\": ${CA_LOCAL_EXITS}, \"rules\": [{\"type\": \"custom\", \"value\": \"a.com\", \"chain\": \"nf\"}]}"
run_ca "${_caRoute}" >/dev/null 2>&1
assert_equals "$(ca_norm "[${CA_EXIT_SNIFF},{\"domain_suffix\":[\"a.com\"],\"action\":\"resolve\",\"server\":\"dns-nf\"},{\"domain_suffix\":[\"a.com\"],\"outbound\":\"nf\"},
    {\"inbound\":\"chain_inbound\",\"action\":\"resolve\",\"strategy\":\"prefer_ipv6\"},{\"inbound\":[\"chain_inbound\"],\"outbound\":\"direct\"}]")" "$(jq -cS '.route.rules' "${CA_F}/chain_route.json")" \
    "出口机路由（有自己的规则）：链路流量先过本机的分流规则，没命中的才按出口的策略解析后直连"
ca_multi "{\"has_xray\": false, \"default_chain\": \"v6\", \"chains\": ${CA_LOCAL_EXITS}}"
run_ca "${_caRoute}" >/dev/null 2>&1
assert_equals "$(ca_norm "[${CA_EXIT_SNIFF},{\"action\":\"resolve\",\"server\":\"google\",\"strategy\":\"ipv6_only\"},{\"inbound\":[\"chain_inbound\"],\"outbound\":\"v6\"}]")" "$(jq -cS '.route.rules' "${CA_F}/chain_route.json")" \
    "出口机路由（默认出口是本机 IPv6）：链路流量跟着默认出口走，按它的解析器解析，不再套建出口时的策略"
printf '%s\n' '{"role":"relay"}' >"${CA_RELAY}"
run_ca "${_caRoute}" >/dev/null 2>&1
assert_equals "0" "$(jq '[.route.rules[] | select(tostring | contains("chain_inbound"))] | length' "${CA_F}/chain_route.json")" "出口机路由：中继状态在时（旧出口状态是覆盖前留下的）不当成出口"
rm -f "${CA_RELAY}"
_out=$(run_ca 'chainRefuseRemoteOnExit; echo rc=$?' 2>&1)
assert_contains "${_out}" "只能加 WARP" "出口机加远端出口：拒绝并说明原因"
assert_equals "rc=1" "$(tail -n 1 <<<"${_out}")" "出口机加远端出口：返回 1"
_caKept=$(cat "${CA_MULTI}")
for _caPick in 1 2 7; do
    _out=$(printf '%s\n' "${_caPick}" | run_ca 'multiChainAddOne; echo rc=$?' 2>&1)
    assert_equals "rc=1|same" "$(tail -n 1 <<<"${_out}")|$([[ "${_caKept}" == "$(cat "${CA_MULTI}")" ]] && echo same || echo changed)" "出口机的添加菜单选 ${_caPick}（配置码 / 外部节点 / 手动）：拒绝，状态不动"
done
rm -f "${CA_EXIT}"
assert_equals "rc=0" "$(run_ca 'chainRefuseRemoteOnExit; echo rc=$?' 2>&1 | tail -n 1)" "不是出口机：添加远端出口不受限"
# 出口机删光自己加的出口：出口表、桥入站与 Xray 那一跳一起撤，回到没加之前；还剩出口、或不是出口机时表留着
ca_reset
printf '%s\n' '{"role":"exit","port":5000,"domain_strategy":"prefer_ipv4"}' >"${CA_EXIT}"
ca_multi '{"chains": [{"name": "v6", "source": "local", "family": "ipv6"}, {"name": "nf", "source": "dns", "server": "203.0.113.53"}]}'
touch "${CA_F}/chain_outbound_v6.json" "${CA_F}/chain_outbound_nf.json" "${CA_F}/chain_bridge_inbound.json"
printf '%s\n' '{"outbounds":[]}' >"${CA_X}/chain_outbound.json"
_caRmRun='handleXray() { echo "xray $1" >>"${CA_CALLS}"; }; removeMultiChainOutbound'
_caKeptOrGone() { local f; for f in "$@"; do [[ -e "${f}" ]] && printf 'kept ' || printf 'gone '; done; }
printf '1\ny\n' | run_ca "${_caRmRun}" >/dev/null 2>&1
assert_equals "nf|kept kept |routeConfig merge reloadCore" "$(jq -r '[.chains[].name] | join(",")' "${CA_MULTI}")|$(_caKeptOrGone "${CA_F}/chain_bridge_inbound.json" "${CA_X}/chain_outbound.json")|$(paste -sd' ' "${CA_CALLS}")" \
    "出口机删一个出口（还剩一个）：出口表、桥与 Xray 那一跳都留着"
: >"${CA_CALLS}"
_out=$(printf '1\ny\n' | run_ca "${_caRmRun}" 2>&1)
assert_equals "gone gone gone gone kept |xray stop xray start routeConfig merge reloadCore" \
    "$(_caKeptOrGone "${CA_MULTI}" "${CA_F}/chain_outbound_nf.json" "${CA_F}/chain_bridge_inbound.json" "${CA_X}/chain_outbound.json" "${CA_EXIT}")|$(paste -sd' ' "${CA_CALLS}")" \
    "出口机删掉最后一个出口：出口表、桥入站、Xray 那一跳都撤掉，出口节点自己的状态留着，重启 Xray 后重新生成路由"
assert_contains "${_out}" "出口表一并撤掉" "出口机删掉最后一个出口：说明出口表撤掉了"
rm -f "${CA_EXIT}"
ca_multi '{"chains": [{"name": "v6", "source": "local", "family": "ipv6"}]}'
printf '%s\n' '{"outbounds":[]}' >"${CA_X}/chain_outbound.json"
printf '1\ny\n' | run_ca "${_caRmRun}" >/dev/null 2>&1
assert_equals "0|kept " "$(jq '.chains | length' "${CA_MULTI}")|$(_caKeptOrGone "${CA_X}/chain_outbound.json")" "入口机删掉最后一个出口：出口表留着（入口靠这张表认），Xray 那一跳不拆"
# 已有远端出口的机器不能当出口；只有本机类出口的可以（向导照常往下走）
_caExitSetup=$(awk '/^setupChainExit\(\) \{/{f=1; print; next} f && /^[a-zA-Z_][a-zA-Z0-9_]*\(\) \{/{f=0} f' install.sh)
_caExitRun='planAction() { return 1; }; ensureSingBoxInstalled() { echo ensure >>"${CA_CALLS}"; return 1; }; setupChainExit; echo rc=$?'
ca_reset
ca_multi '{}'
_out=$(run_ca "${_caExitSetup}"$'\n'"${_caExitRun}" 2>&1 </dev/null)
assert_contains "${_out}" "us, hk, jp" "配出口（已有远端出口）：拒绝并点名是哪些出口"
assert_equals "rc=1|" "$(tail -n 1 <<<"${_out}")|$(cat "${CA_CALLS}")" "配出口（已有远端出口）：返回 1，向导没往下走"
ca_multi "{\"chains\": ${CA_LOCAL_EXITS}}"
run_ca "${_caExitSetup}"$'\n'"${_caExitRun}" >/dev/null 2>&1 </dev/null
assert_equals "ensure" "$(cat "${CA_CALLS}")" "配出口（只有本机类出口）：不拦"
# 中继与出口表互斥：中继的路由是它自己的一份
_caRelaySetup=$(awk '/^setupChainRelay\(\) \{/{f=1; print; next} f && /^[a-zA-Z_][a-zA-Z0-9_]*\(\) \{/{f=0} f' install.sh)
_out=$(run_ca "${_caRelaySetup}"$'\n''planAction() { return 1; }; setupChainRelay; echo rc=$?' 2>&1 </dev/null)
assert_contains "${_out}" "不能再当中继" "配中继（本机已有出口与规则）：拒绝并说明"
assert_equals "rc=1" "$(tail -n 1 <<<"${_out}")" "配中继（本机已有出口与规则）：返回 1"
# 出口与中继向导走到底：状态、入站片段、配置码都从同一份状态出来
_caSetupFns=$(for _f in parseChainCode readValidPort portAvailable chainRelayRouteJson _chainNormalizeBase64 _chainSplitHostPort _chainQueryGet _chainSS2022PasswordOK showExistingChainCode showRelayChainCode showChainStatus; do
    sed -n "/^${_f}() {/,/^}/p" install.sh; done)
_caSetupStubs='planAction() { return 1; }; ensureSingBoxInstalled() { :; }; getPublicIP() { echo "${CA_PUBIP}"; }; generateChainKey() { echo AAAAAAAAAAAAAAAAAAAAAA==; }
    randomNum() { echo 23456; }; allowPort() { echo "allow $1 $2${3:+ $3}" >>"${CA_CALLS}"; }; handleSingBox() { echo "singbox $1" >>"${CA_CALLS}"; }; sleep() { :; }
    pgrep() { echo 4242; }; firewallDefaultDenies() { return 0; }'
_caSetupRun() {
    run_ca "${_caExitSetup}"$'\n'"${_caRelaySetup}"$'\n'"${_caSetupFns}"$'\n'"${_caSetupStubs}"$'\n'"$1" 2>&1 | sed 's/\x1b\[[0-9;]*m//g'
    return "${PIPESTATUS[0]}"
}
_caKeyB64=$(printf '%s' 'AAAAAAAAAAAAAAAAAAAAAA==' | base64 | tr -d '\n')
ca_reset
_out=$(printf '\n1\n1\n' | CA_PUBIP=203.0.113.5 _caSetupRun 'setupChainExit; echo rc=$?')
_caExitCode="chain://ss2022@203.0.113.5:23456?key=${_caKeyB64}&method=2022-blake3-aes-128-gcm"
assert_equals 'rc=0|{"role":"exit","ip":"203.0.113.5","port":23456,"method":"2022-blake3-aes-128-gcm","password":"AAAAAAAAAAAAAAAAAAAAAA==","allowed_ip":"","domain_strategy":"prefer_ipv4"}|chain_inbound 23456 AAAAAAAAAAAAAAAAAAAAAA==' \
    "$(tail -n 1 <<<"${_out}")|$(jq -c '{role, ip, port, method, password, allowed_ip, domain_strategy}' "${CA_EXIT}")|$(jq -r '.inbounds[0] | "\(.tag) \(.listen_port) \(.password)"' "${CA_F}/chain_inbound.json")" \
    "配出口（回车用随机端口、不限来源）：出口状态与入站片段对得上"
assert_equals "1|routeConfig merge allow 23456 tcp merge singbox start" "$(grep -cxF "${_caExitCode}" <<<"${_out}")|$(paste -sd ' ' - <"${CA_CALLS}")" \
    "配出口：打出配置码；写完路由先合并，过了才放行端口，再重启 sing-box"
_out=$(CA_PUBIP=203.0.113.5 _caSetupRun 'singBoxDaemonRunning() { return 0; }; showChainStatus')
assert_equals "1|1" "$(grep -c '允许连接: 所有IP' <<<"${_out}")|$(grep -cxF "${_caExitCode}" <<<"${_out}")" "出口的状态页：没限来源写成所有 IP，配置码与向导给的一样"
ca_reset
_out=$(printf '40001\n2\n198.51.100.9\n2\n' | CA_PUBIP=2001:db8::5 _caSetupRun 'setupChainExit; echo rc=$?')
assert_equals 'rc=0|198.51.100.9 prefer_ipv6|1|1' \
    "$(tail -n 1 <<<"${_out}")|$(jq -r '"\(.allowed_ip) \(.domain_strategy)"' "${CA_EXIT}")|$(grep -cF "chain://ss2022@[2001:db8::5]:40001?key=" <<<"${_out}")|$(grep -c 'allow 40001 tcp 198.51.100.9' "${CA_CALLS}")" \
    "配出口（IPv6 公网地址、手填端口、限来源）：配置码里地址带方括号，防火墙只放行那个来源"
ca_reset
_out=$(printf '0\n' | CA_PUBIP=203.0.113.5 _caSetupRun 'setupChainExit; echo rc=$?')
assert_equals "rc=1|no|" "$(tail -n 1 <<<"${_out}")|$([[ -e "${CA_EXIT}" ]] && echo yes || echo no)|$(cat "${CA_CALLS}")" "配出口（端口填 0）：拒绝，什么都没写"
run_ca 'writeChainInbound 40001 m k' >/dev/null 2>&1
_out=$(printf 'y\n\n1\n1\n' | CA_PUBIP=203.0.113.5 _caSetupRun 'chainReleasePort() { echo "release $1 ${2:-any} $3" >>"${CA_CALLS}"; }; setupChainExit; echo rc=$?')
assert_equals "rc=0|allow 23456 tcp release 40001 any 23456" "$(tail -n 1 <<<"${_out}")|$(grep -E '^(release|allow)' "${CA_CALLS}" | paste -sd ' ' -)" \
    "重配出口（换了端口）：先放行新端口，成功后收回旧端口的放行"
_out=$(printf 'y\n23456\n1\n1\n' | CA_LISTEN=23456 CA_PUBIP=203.0.113.5 _caSetupRun 'chainReleasePort() { :; }; setupChainExit; echo rc=$?')
assert_equals "rc=0|23456" "$(tail -n 1 <<<"${_out}")|$(jq -r .port "${CA_EXIT}")" "重配出口时填回自己现在的端口：sing-box 正占着它也照收"
ca_reset
_out=$(printf '40001\n' | CA_LISTEN=40001 CA_PUBIP=203.0.113.5 _caSetupRun 'setupChainExit; echo rc=$?')
assert_equals "rc=1|no||1" "$(tail -n 1 <<<"${_out}")|$([[ -e "${CA_EXIT}" ]] && echo yes || echo no)|$(cat "${CA_CALLS}")|$(grep -c '端口 40001 已被本机其他协议或程序占用' <<<"${_out}")" \
    "配出口（端口有别的程序在听）：说明并返回 1，什么都没写"
ca_reset
_out=$(printf '%s\n\n' "${_caExitCode}" | CA_PUBIP=192.0.2.77 _caSetupRun 'setupChainRelay; echo rc=$?')
_caRelayCode=$(grep -o 'chain://v2@[A-Za-z0-9+/=]*' <<<"${_out}" | head -n 1)
assert_equals 'rc=0|relay 192.0.2.77 23456 2 203.0.113.5:23456|["192.0.2.77:23456","203.0.113.5:23456"]|no' \
    "$(tail -n 1 <<<"${_out}")|$(jq -r '"\(.role) \(.ip) \(.port) \(.total_hops) \(.downstream_hops[0].ip):\(.downstream_hops[0].port)"' "${CA_RELAY}")|$(printf '%s' "${_caRelayCode#chain://v2@}" | base64 -d 2>/dev/null | jq -c 'map("\(.ip):\(.port)")')|$([[ -e "${CA_EXIT}" ]] && echo yes || echo no)" \
    "配中继：中继状态记下游各跳，配置码是本机这一跳加下游"
assert_equals "chain_inbound|chain_outbound|203.0.113.5|merge allow 23456 tcp merge singbox start" \
    "$(jq -r '.inbounds[0].tag' "${CA_F}/chain_inbound.json")|$(jq -r '.outbounds[-1].tag' "${CA_F}/chain_outbound.json")|$(jq -r '.route.rules[0].ip_cidr[0]' "${CA_F}/chain_route.json")|$(paste -sd ' ' - <"${CA_CALLS}")" \
    "配中继：入站、出站、路由三个片段都写了，合并过了才放行端口，再重启 sing-box"
assert_contains "${_out}" "→ 出口(203.0.113.5:23456) → 互联网" "配中继：收尾列出下游路径"
_out=$(_caSetupRun 'singBoxDaemonRunning() { return 0; }; showChainStatus')
assert_equals "1|1|1|1" "$(grep -c '→ 出口(203.0.113.5:23456) → 互联网' <<<"${_out}")|$(grep -cxF "${_caRelayCode}" <<<"${_out}")|$(grep -c '允许连接: 所有IP' <<<"${_out}")|$(grep -c '链路总跳数: 2' <<<"${_out}")" \
    "中继的状态页：列出下游与总跳数，没限来源写成所有 IP，配置码与向导给的一样"
_out=$(printf '%s\n\n' "${_caRelayCode}" | CA_PUBIP=192.0.2.88 _caSetupRun 'rm -f "${CHAIN_RELAY_INFO}" "${SINGBOX_FRAGMENT_DIR}"/chain_*.json; setupChainRelay; echo rc=$?')
assert_equals "rc=0|3|192.0.2.77:23456,203.0.113.5:23456" "$(tail -n 1 <<<"${_out}")|$(jq -r '.total_hops' "${CA_RELAY}")|$(jq -r '[.downstream_hops[] | "\(.ip):\(.port)"] | join(",")' "${CA_RELAY}")" \
    "配中继（下游本身是中继）：新格式的中继码能被再上一级读进去"
# 把错误页交给真正的公网探测函数，断言向导只采用随后手填的地址。
_caIPProbe='source ./install.sh || exit 1
    curl() { echo "<html>502 Bad Gateway</html>"; }
    chainReadPublicIP; printf "rc=%s ip=%s\n" "$?" "${publicIP}"'
_out=$(env PROXY_AGENT_DIR="${CA_ROOT}" V2RAY_LANG=zh_CN bash -c "${_caIPProbe}" <<<'2001:db8::8')
assert_equals "rc=0 ip=2001:db8::8" "$(tail -n 1 <<<"${_out}")" "链式公网 IP（探测返回错误页）：采用手填 IPv6"
_out=$(env PROXY_AGENT_DIR="${CA_ROOT}" V2RAY_LANG=zh_CN bash -c "${_caIPProbe}" </dev/null)
assert_equals "rc=1 ip=" "$(tail -n 1 <<<"${_out}")" "链式公网 IP（探测返回错误页且未填写）：拒绝生成配置码"

# 中继改成出口：中继留下的下游出站片段（带下游密钥）一起收掉
_out=$(printf 'y\n\n1\n1\n' | CA_PUBIP=203.0.113.5 _caSetupRun 'chainReleasePort() { :; }; setupChainExit; echo rc=$?')
assert_equals "rc=0|no|no" "$(tail -n 1 <<<"${_out}")|$([[ -e "${CA_RELAY}" ]] && echo yes || echo no)|$([[ -e "${CA_F}/chain_outbound.json" ]] && echo yes || echo no)" \
    "中继改成出口：中继状态与它的下游出站片段都收掉"
# 中继也能限来源：状态记下 allowed_ip，防火墙只放行它；重配时旧端口按原来的来源收回
ca_reset
_out=$(printf '%s\n40001\n2\n198.51.100.9\n' "${_caExitCode}" | CA_PUBIP=192.0.2.77 _caSetupRun 'setupChainRelay; echo rc=$?')
assert_equals "rc=0|198.51.100.9|allow 40001 tcp 198.51.100.9|1" \
    "$(tail -n 1 <<<"${_out}")|$(jq -r '.allowed_ip' "${CA_RELAY}")|$(grep '^allow' "${CA_CALLS}")|$(grep -c '只接受来自 198.51.100.9 的链路连接' <<<"${_out}")" \
    "配中继（限来源）：中继状态记下来源，防火墙只放行它"
_out=$(_caSetupRun 'singBoxDaemonRunning() { return 0; }; showChainStatus')
assert_equals "1" "$(grep -c '允许连接: 198.51.100.9' <<<"${_out}")" "中继的状态页：写出限定的来源"
: >"${CA_CALLS}"
_out=$(printf 'y\n%s\n\n1\n' "${_caExitCode}" | CA_PUBIP=192.0.2.77 _caSetupRun 'chainReleasePort() { echo "release $1 ${2:-any} $3" >>"${CA_CALLS}"; }; setupChainRelay; echo rc=$?')
assert_equals "rc=0||allow 23456 tcp release 40001 198.51.100.9 23456" \
    "$(tail -n 1 <<<"${_out}")|$(jq -r '.allowed_ip' "${CA_RELAY}")|$(grep -E '^(release|allow)' "${CA_CALLS}" | paste -sd ' ' -)" \
    "重配中继（换端口、不再限来源）：新端口对所有来源放行，旧端口按原来的来源收回"
ca_reset
_out=$(printf '%s\n\n2\n203.0.113.300\n' "${_caExitCode}" | CA_PUBIP=192.0.2.77 _caSetupRun 'setupChainRelay; echo rc=$?')
assert_equals "rc=1|no|" "$(tail -n 1 <<<"${_out}")|$([[ -e "${CA_RELAY}" ]] && echo yes || echo no)|$(cat "${CA_CALLS}")" \
    "配中继（限来源填的不是 IP）：返回 1，什么都没写"
# 路由生成不出来：出口不往下配，不合并、不重启
ca_reset
_out=$(printf '\n1\n1\n' | CA_PUBIP=203.0.113.5 _caSetupRun 'generateMultiChainRouteConfig() { return 1; }; setupChainExit; echo rc=$?')
assert_equals "rc=1|1|" "$(tail -n 1 <<<"${_out}")|$(grep -c '链式路由配置生成失败' <<<"${_out}")|$(cat "${CA_CALLS}")" "配出口（路由生成失败）：报出来并返回 1，没放行端口、没合并"
# 中继重配时下游出站生成不出来：入站还没动，上游手里的旧密钥照常能用
ca_reset
run_ca 'writeChainInbound 40001 m oldkey' >/dev/null 2>&1
: >"${CA_CALLS}"
_out=$(printf 'y\n%s\n\n' "${_caExitCode}" | CA_PUBIP=192.0.2.77 _caSetupRun 'chainHopOutbounds() { return 1; }; setupChainRelay; echo rc=$?')
assert_equals "rc=1|40001 oldkey|no|" \
    "$(tail -n 1 <<<"${_out}")|$(jq -r '.inbounds[0] | "\(.listen_port) \(.password)"' "${CA_F}/chain_inbound.json")|$([[ -e "${CA_RELAY}" ]] && echo yes || echo no)|$(cat "${CA_CALLS}")" \
    "配中继（下游出站生成失败）：入站的端口与密钥没换，没写中继状态、没放行、没重启"
# _caHopsCode N → N 跳的 V2 配置码
_caHopsCode() { printf 'chain://v2@%s\n' "$(jq -rn --argjson n "$1" '[range(1; $n + 1) | {ip: "192.0.2.\(.)", port: 21000, method: "2022-blake3-aes-128-gcm", key: "AAAAAAAAAAAAAAAAAAAAAA=="}] | @base64')"; }
ca_reset
_out=$(printf '%s\n\n' "$(_caHopsCode 7)" | CA_PUBIP=192.0.2.99 _caSetupRun 'setupChainRelay; echo rc=$?')
_caRelayCode=$(grep -o 'chain://v2@[A-Za-z0-9+/=]*' <<<"${_out}" | head -n 1)
assert_equals "rc=0|8|rc=0" "$(tail -n 1 <<<"${_out}")|$(jq -r '.total_hops' "${CA_RELAY}")|$(_caSetupRun "parseChainCode '${_caRelayCode}' >/dev/null; echo rc=\$?" | tail -n 1)" \
    "配中继（下游 7 跳）：生成 8 跳的码，上游导入得了"
ca_reset
_out=$(printf '%s\n\n' "$(_caHopsCode 8)" | CA_PUBIP=192.0.2.99 _caSetupRun 'setupChainRelay; echo rc=$?')
assert_equals "rc=1|no||1" "$(tail -n 1 <<<"${_out}")|$([[ -e "${CA_RELAY}" ]] && echo yes || echo no)|$(cat "${CA_CALLS}")|$(grep -c '下游已有 8 跳，加上本机就超过 8 跳的上限' <<<"${_out}")" \
    "配中继（下游已满 8 跳）：说明加上本机就超了，返回 1，什么都没写"
assert_contains "$(_caSetupRun "parseChainCode '$(_caHopsCode 9)'; echo rc=\$?")" "配置码跳数超限（9 > 8）" "导入 9 跳的码：拒收，说明上限"
# 配置码里的端口和别处一个校验：前导 0、0、越界、溢出回绕的超长数字都拒收
for _p in 08 0443 0 65536 18446744073709552059; do
    assert_equals "rc=1" "$(_caSetupRun "parseChainCode 'chain://ss2022@203.0.113.5:${_p}?key=${_caKeyB64}&method=2022-blake3-aes-128-gcm' >/dev/null 2>&1; echo rc=\$?" | tail -n 1)" \
        "配置码的端口写成 ${_p}：拒收"
done
assert_equals "rc=0" "$(_caSetupRun "parseChainCode 'chain://ss2022@203.0.113.5:443?key=${_caKeyB64}&method=2022-blake3-aes-128-gcm' >/dev/null 2>&1; echo rc=\$?" | tail -n 1)" "配置码的端口是 443：照收"
assert_equals "rc=1" "$(_caSetupRun "parseChainCode 'chain://v2@$(jq -rn '[{ip: "192.0.2.1", port: "0443", method: "2022-blake3-aes-128-gcm", key: "AAAAAAAAAAAAAAAAAAAAAA=="}] | @base64')' >/dev/null 2>&1; echo rc=\$?" | tail -n 1)" \
    "多跳配置码里某一跳的端口写成 0443：拒收"
ca_reset
_out=$(printf '%s\n7000\n' "${_caExitCode}" | CA_LISTEN=7000 CA_PUBIP=192.0.2.77 _caSetupRun 'setupChainRelay; echo rc=$?')
assert_equals "rc=1|no|1" "$(tail -n 1 <<<"${_out}")|$([[ -e "${CA_RELAY}" ]] && echo yes || echo no)|$(grep -c '端口 7000 已被本机其他协议或程序占用' <<<"${_out}")" \
    "配中继（端口有别的程序在听）：说明并返回 1，没写中继状态"
ca_reset
printf '%s\n' '{"role":"relay"}' >"${CA_RELAY}"
_caEntrySetupNew=$(sed -n '/^setupMultiChainEntry() {/,/^}/p' install.sh)
_out=$(run_ca "${_caEntrySetupNew}"$'\n''planAction() { return 1; }; ensureSingBoxInstalled() { echo ensure >>"${CA_CALLS}"; return 1; }; setupMultiChainEntry; echo rc=$?' 2>&1 </dev/null)
assert_contains "${_out}" "本机是中继" "配入口（本机是中继）：拒绝并说明"
assert_equals "rc=1|" "$(tail -n 1 <<<"${_out}")|$(cat "${CA_CALLS}")" "配入口（本机是中继）：返回 1，没去装 sing-box"
# 重新配置：选定怎么配之前回车或取消，旧出口表原样留着；清了旧的却一条没配成，Xray 那头的线一起拆
_caEntryStubs='planAction() { return 1; }; ensureSingBoxInstalled() { :; }; setupMultiChainBatch() { :; }
    setupMultiChainInteractive() { echo interactive >>"${CA_CALLS}"; return 1; }'
_caRelayBak=$(cat "${CA_RELAY}") && rm -f "${CA_RELAY}"
ca_multi '{}'
echo '{"outbounds":[]}' >"${CA_F}/chain_outbound_us.json"
echo '{"outbounds":[]}' >"${CA_X}/chain_outbound.json"
: >"${CA_CALLS}"
_caTable=$(cat "${CA_MULTI}")
_out=$(printf '2\ny\n\n' | run_ca "${_caEntrySetupNew}"$'\n'"${_caEntryStubs}; setupMultiChainEntry; echo rc=\$?" 2>&1)
assert_equals "rc=0|${_caTable}|yes|yes|" \
    "$(tail -n 1 <<<"${_out}")|$(cat "${CA_MULTI}")|$([[ -e "${CA_F}/chain_outbound_us.json" ]] && echo yes || echo no)|$([[ -e "${CA_X}/chain_outbound.json" ]] && echo yes || echo no)|$(paste -sd' ' - <"${CA_CALLS}")" \
    "重新配置（确认后在选方式处回车）：出口表、出站片段、Xray 接线都没动"
assert_contains "${_out}" "已取消，没有改动" "重新配置（在选方式处回车）：明说没有改动"
_out=$(printf '2\ny\n1\n' | run_ca "${_caEntrySetupNew}"$'\n'"${_caEntryStubs}; setupMultiChainInteractive() { rm -f \"\${CHAIN_MULTI_INFO}\"; return 1; }; setupMultiChainEntry; echo rc=\$?" 2>&1)
assert_equals "rc=1|no|no|merge reloadCore" \
    "$(tail -n 1 <<<"${_out}")|$([[ -e "${CA_MULTI}" ]] && echo yes || echo no)|$([[ -e "${CA_X}/chain_outbound.json" ]] && echo yes || echo no)|$(paste -sd' ' - <"${CA_CALLS}")" \
    "重新配置（旧的清了、新的一条没配成）：Xray 的接线一起拆并重载，不留一条通向已删掉的桥的路由"
# sing-box 内核没有 Xray 那一跳、也不是出口机：清了旧表同样要重载，在跑的 sing-box 才不再把流量交给旧出口
ca_multi '{"has_xray": false}'
echo '{"outbounds":[]}' >"${CA_F}/chain_outbound_us.json"
: >"${CA_CALLS}"
_out=$(printf '2\ny\n1\n' | run_ca "${_caEntrySetupNew}"$'\n'"${_caEntryStubs}; setupMultiChainInteractive() { rm -f \"\${CHAIN_MULTI_INFO}\"; return 1; }; setupMultiChainEntry; echo rc=\$?" 2>&1)
assert_equals "rc=1|no|no|merge reloadCore" \
    "$(tail -n 1 <<<"${_out}")|$([[ -e "${CA_MULTI}" ]] && echo yes || echo no)|$([[ -e "${CA_F}/chain_outbound_us.json" ]] && echo yes || echo no)|$(paste -sd' ' - <"${CA_CALLS}")" \
    "重新配置（sing-box 内核，旧的清了、新的一条没配成）：重载，旧出口不再收流量"
# 向导被打断（Ctrl-C、掉线）到不了收尾：Xray 的线要在清旧表的同一步拆掉、路由当场重写，回头「继续添加」能把线接回去
ca_multi '{}'
echo '{"inbounds":[]}' >"${CA_X}/07_VLESS_vision_reality_inbounds.json"
run_ca 'xrayChainSync' >/dev/null 2>&1
_caWiredBefore=$(grep -c chain_proxy "${CA_X}/09_routing.json")
: >"${CA_CALLS}"
_out=$(printf '2\ny\n1\n' | run_ca "${_caEntrySetupNew}"$'\n'"${_caEntryStubs}; setupMultiChainInteractive() { chainInitEntryState; exit 130; }; setupMultiChainEntry; echo rc=\$?" 2>&1)
assert_equals "1|0|no|0|merge|unwired" \
    "${_caWiredBefore}|$(grep -c '^rc=' <<<"${_out}")|$([[ -e "${CA_X}/chain_outbound.json" ]] && echo yes || echo no)|$(grep -c chain_proxy "${CA_X}/09_routing.json")|$(paste -sd' ' - <"${CA_CALLS}")|$(run_ca 'xrayChainUnwired && echo unwired')" \
    "重新配置（向导里被打断）：Xray 的出站与指向桥的路由已经跟旧表一起拆掉，盘上是没接链式的样子"
: >"${CA_CALLS}"
run_ca 'multiChainEnsureXrayWired' >/dev/null 2>&1
assert_equals "true|yes|1|31111" \
    "$(jq -r '.has_xray' "${CA_MULTI}")|$([[ -e "${CA_X}/chain_outbound.json" ]] && echo yes || echo no)|$(grep -c chain_proxy "${CA_X}/09_routing.json")|$(jq -r '.inbounds[0].listen_port' "${CA_F}/chain_bridge_inbound.json")" \
    "重新配置被打断之后「继续添加」：Xray 当成没接线，桥入站、出站、路由都补回来"
rm -f "${CA_MULTI}" "${CA_X}/07_VLESS_vision_reality_inbounds.json" "${CA_X}/chain_outbound.json" "${CA_X}/09_routing.json" "${CA_X}/local_block_tail_outbound.json"
# 出口机不收配置码：重新配置选批量导入要在清表之前拒，chain_route.json 还管着收进来的链路流量
printf '%s\n' '{"role":"exit","port":5000,"domain_strategy":"prefer_ipv4"}' >"${CA_EXIT}"
ca_multi '{"has_xray": false, "chains": [{"name": "v6", "source": "local", "family": "ipv6"}]}'
echo '{"outbounds":[]}' >"${CA_F}/chain_outbound_v6.json"
echo '{"route":{"rules":[]}}' >"${CA_F}/chain_route.json"
: >"${CA_CALLS}"
_caTable=$(cat "${CA_MULTI}")
_caBatchRun="${_caEntrySetupNew}"$'\n'"${_caEntryStubs}; setupMultiChainBatch() { echo batch >>\"\${CA_CALLS}\"; }; setupMultiChainEntry; echo rc=\$?"
_out=$(printf '2\ny\n2\n' | run_ca "${_caBatchRun}" 2>&1)
assert_equals "rc=1|${_caTable}|yes|yes|" \
    "$(tail -n 1 <<<"${_out}")|$(cat "${CA_MULTI}")|$([[ -e "${CA_F}/chain_outbound_v6.json" ]] && echo yes || echo no)|$([[ -e "${CA_F}/chain_route.json" ]] && echo yes || echo no)|$(cat "${CA_CALLS}")" \
    "出口机重新配置选批量导入：返回 1，出口表、出站片段与 chain_route.json 都还在，不进导入向导"
assert_contains "${_out}" "只能加 WARP" "出口机重新配置选批量导入：说明为什么不行"
# 出口机重新配置选逐个添加、一条没配成：旧表连同 chain_route.json 已经清了，收链路流量的那份路由要重新生成并重载
: >"${CA_CALLS}"
_caExitRebuild="${_caEntrySetupNew}"$'\n'"${_caEntryStubs}; setupMultiChainInteractive() { rm -f \"\${CHAIN_MULTI_INFO}\"; return 1; }
    generateMultiChainRouteConfig() { echo \"route:\$([[ -e \"\${CHAIN_MULTI_INFO}\" ]] && echo entry || echo exit-only)\" >>\"\${CA_CALLS}\"; echo regenerated >\"\${SINGBOX_FRAGMENT_DIR}/chain_route.json\"; }
    singBoxMergeConfig() { echo merge >>\"\${CA_CALLS}\"; }; setupMultiChainEntry; echo rc=\$?"
_out=$(printf '2\ny\n1\n' | run_ca "${_caExitRebuild}" 2>&1)
assert_equals "rc=1|no|regenerated|route:exit-only merge reloadCore" \
    "$(tail -n 1 <<<"${_out}")|$([[ -e "${CA_MULTI}" ]] && echo yes || echo no)|$(cat "${CA_F}/chain_route.json" 2>/dev/null)|$(paste -sd' ' "${CA_CALLS}")" \
    "出口机重新配置（旧的清了、新的一条没配成）：按没有出口表重新生成 chain_route.json，合并后重载"
: >"${CA_CALLS}"
_out=$(printf '2\n' | run_ca "${_caBatchRun}" 2>&1)
assert_equals "rc=1|no|" "$(tail -n 1 <<<"${_out}")|$([[ -e "${CA_MULTI}" ]] && echo yes || echo no)|$(cat "${CA_CALLS}")" "出口机（还没有出口表）选批量导入：同样拒绝，不进导入向导"
rm -f "${CA_EXIT}" "${CA_F}/chain_outbound_v6.json" "${CA_F}/chain_route.json"
printf '%s\n' "${_caRelayBak}" >"${CA_RELAY}"
rm -f "${CA_RELAY}"

# 在首个新出口提问时退出，直接读取服务下次启动要用的 config.json。
for _caRole in entry exit; do
    ca_reset
    ca_multi '{"has_xray":false}'
    if [[ "${_caRole}" == exit ]]; then echo '{"role":"exit","domain_strategy":"prefer_ipv4"}' >"${CA_EXIT}"; fi
    echo '{"route":{"final":"us"}}' >"${CA_F}/chain_route.json"
    cp "${CA_F}/chain_route.json" "${CA_ROOT}/sing-box/conf/config.json"
    echo '{"outbounds":[{"type":"direct","tag":"direct"}]}' >"${CA_F}/01_direct_outbound.json"
    printf '2\ny\n1\n' | run_ca "${_caEntrySetupNew}"$'\n'"${_caEntryStubs}"$'\n'"${_caRoute%; generateMultiChainRouteConfig}"$'\n''
        singBoxMergeConfig() { jq -s "reduce .[] as \$f ({}; . * \$f)" "${SINGBOX_FRAGMENT_DIR}"/*.json >"${SINGBOX_MERGED_CONFIG}"; }
        setupMultiChainInteractive() { chainInitEntryState; exit 130; }; setupMultiChainEntry' >/dev/null 2>&1
    _caRc=$?
    _caSniff=false
    [[ "${_caRole}" != exit ]] || _caSniff=true
    assert_equals "130|direct|${_caSniff}|" "${_caRc}|$(jq -r '.route.final // "direct"' "${CA_ROOT}/sing-box/conf/config.json")|$(jq -r 'any(.route.rules[]?; .inbound == "chain_inbound" and .action == "sniff")' "${CA_ROOT}/sing-box/conf/config.json")|$(cat "${CA_CALLS}")" \
        "清表后中断（${_caRole}）：盘上走直连，出口机保留入站嗅探，提问期间没有重载"
done

ca_reset
ca_multi '{}'
_out=$(printf '2\ny\n1\n' | CA_MERGE_RC=1 run_ca "${_caEntrySetupNew}"$'\n'"${_caEntryStubs}"$'\n''
    setupMultiChainInteractive() { echo asked; exit 130; }; setupMultiChainEntry' 2>&1)
assert_equals "130|1|asked|merge" "$?|$(grep -c '旧出口表已清空' <<<"${_out}")|$(tail -n 1 <<<"${_out}")|$(cat "${CA_CALLS}")" \
    "清表合并失败：警告后继续问第一个出口，保留运行中的配置"

# --- 删外部节点：还被链路引用的不删并点名，没人用的照删 ---
ca_reset
ca_multi '{"chains": [{"name": "viaext", "ip": "192.0.2.30", "port": 443, "source": "external", "external_node_id": "n1", "bridge_port": 31112}]}'
jq -cn '{nodes: [{id: "n1", name: "used", type: "trojan", server: "192.0.2.30", server_port: 443, password: "p"}, {id: "n2", name: "free", type: "socks", server: "192.0.2.31", server_port: 1080}]}' \
    >"${CA_ROOT}/sing-box/conf/external_node_info.json"
_caDel='listExternalNodes() { :; }; deleteExternalNode; echo rc=$?'
_out=$(printf '1\ny\n' | run_ca "${_caDel}" 2>&1)
assert_contains "${_out}" "节点 used 还有出口在用：viaext" "删外部节点（还有出口在用）：拒绝并点名出口"
assert_equals "rc=1|n1,n2" "$(grep -o 'rc=[0-9]' <<<"${_out}")|$(jq -r '[.nodes[].id] | join(",")' "${CA_ROOT}/sing-box/conf/external_node_info.json")" "删外部节点（被链路引用）：返回 1，节点还在"
printf '2\ny\n' | run_ca "${_caDel}" >/dev/null 2>&1
assert_equals "n1" "$(jq -r '[.nodes[].id] | join(",")' "${CA_ROOT}/sing-box/conf/external_node_info.json")" "删外部节点（没人用）：照常删"

# --- 外部节点测试：TCP 通之后经节点真取一次出口 IP，认证不对要报失败 ---
ca_reset
jq -cn '{nodes: [{id: "n1", name: "good", type: "shadowsocks", server: "192.0.2.20", server_port: 8388, method: "aes-128-gcm", password: "right"},
                 {id: "n2", name: "bad", type: "shadowsocks", server: "192.0.2.21", server_port: 8388, method: "aes-128-gcm", password: "wrong"}]}' \
    >"${CA_ROOT}/sing-box/conf/external_node_info.json"
# 桩：TCP 一律通；假 sing-box 只在密码对时「取到」出口 IP，并记下收到的参数
mkdir -p "${CA_ROOT}/sing-box"
printf '%s\n' '#!/bin/bash' 'echo "$*" >>"$(dirname "$0")/argv"' \
    'jq -e ".outbounds[0].password == \"right\" and .route.default_domain_resolver == \"local\"" "$4" >/dev/null && echo 203.0.113.9' >"${CA_ROOT}/sing-box/sing-box"
chmod +x "${CA_ROOT}/sing-box/sing-box"
_caExt='listExternalNodes() { :; }; getExternalNodeCount() { echo 2; }; _chainTCPProbe() { return 0; }; testExternalNodeConnection; echo rc=$?'
_out=$(printf '1\n' | run_ca "${_caExt}" 2>&1)
assert_contains "${_out}" "出口 IP：203.0.113.9" "外部节点测试（密码对）：经节点取到出口 IP 才报成功"
assert_contains "$(head -1 "${CA_ROOT}/sing-box/argv")" "tools fetch -c " "外部节点测试：用 sing-box tools fetch 经这个出站发请求，不起常驻进程"
mkdir -p "${CA_ROOT}/tmp"
_out=$(printf '2\n' | run_ca "export TMPDIR=${CA_ROOT}/tmp; ${_caExt}" 2>&1)
assert_contains "${_out}" "访问外网失败" "外部节点测试（密码错）：TCP 通也报失败，不再只看端口"
assert_equals "" "$(ls -A "${CA_ROOT}/tmp")" "外部节点测试：带凭据的临时配置用完即删"
rm -f "${CA_ROOT}/sing-box/sing-box"
assert_contains "$(printf '1\n' | run_ca "${_caExt}" 2>&1)" "只测了 TCP 端口" "外部节点测试（没装 sing-box）：如实说只测了端口"

# 旧版本存进去的地址没校验过：测试时先拦下，不拿去探测
jq --arg s "\$(touch ${CA_ROOT}/ext_mark)" '.nodes[0].server = $s' "${CA_ROOT}/sing-box/conf/external_node_info.json" >"${CA_ROOT}/ext.tmp" \
    && cat "${CA_ROOT}/ext.tmp" >"${CA_ROOT}/sing-box/conf/external_node_info.json"
_out=$(printf '1\n' | run_ca 'listExternalNodes() { :; }; getExternalNodeCount() { echo 2; }; _chainTCPProbe() { echo PROBED; }; testExternalNodeConnection; echo rc=$?' 2>&1)
assert_equals "rc=1||no" "$(grep -o 'rc=[0-9]' <<<"${_out}")|$(grep PROBED <<<"${_out}")|$([[ -e "${CA_ROOT}/ext_mark" ]] && echo yes || echo no)" \
    "外部节点测试（库里的地址不合法）：拒绝，不探测、不执行"

# --- 外部节点：加密方式菜单不进节点；旧版写坏的节点拦下 ---
assert_equals "aes-256-gcm" "$(printf '2\n' | run_ca 'SS_METHODS=(aes-128-gcm aes-256-gcm); selectSSMethod' 2>/dev/null)" \
    "选加密方式：stdout 只有选中的方式，菜单文字不能被 \$() 一起存进节点"
ca_ext_nodes() {
    ca_reset
    jq -cn --arg bad "$(printf 'Select:\n  1. aes-128-gcm\naes-256-gcm')" '{nodes: [
        {id: "n1", name: "good", type: "shadowsocks", server: "192.0.2.20", server_port: 8388, method: "aes-128-gcm", password: "p"},
        {id: "n2", name: "old", type: "shadowsocks", server: "192.0.2.21", server_port: 8388, method: $bad, password: "p"}]}' \
        >"${CA_ROOT}/sing-box/conf/external_node_info.json"
}
ca_ext_nodes
_out=$(run_ca 'generateExternalOutboundConfig n2 x; echo "rc=$?"' 2>&1)
assert_contains "${_out}" "删除后重新添加" "外部节点（旧版写坏的节点）：生成出站时拦下并说清楚怎么办"
jq -cn '{nodes: [{id: "n1", name: "tws", type: "trojan", server: "192.0.2.20", server_port: 443, password: "p",
    tls: {enabled: true, server_name: "a.example"}, transport: {type: "ws", path: "/ws"}}]}' >"${CA_ROOT}/sing-box/conf/external_node_info.json"
assert_equals '{"type":"ws","path":"/ws"}|a.example|x' "$(run_ca 'generateExternalOutboundConfig n1 x' | jq -r '"\(.transport | tojson)|\(.tls.server_name)|\(.tag)"')" \
    "外部节点（Trojan 带传输层）：出站带上 transport，不然握手对不上"

# --- 外部节点库写不进去：不报已添加、不报已删除；删除与测试的序号只收正整数 ---
ca_ext_nodes
_caNodes=$(cat "${CA_ROOT}/sing-box/conf/external_node_info.json")
_caAddFns=$(sed -n '/^addExternalNodeToFile() {/,/^}/p; /^addExternalNodeByLink() {/,/^}/p; /^generateNodeId() {/,/^}/p; /^_linkSplit() {/,/^}/p; /^_linkPercentDecode() {/,/^}/p; /^_linkBase64Decode() {/,/^}/p; /^_linkQueryGet() {/,/^}/p; /^parseSOCKS5Link() {/,/^}/p' install.sh)
_out=$(printf 'socks5://192.0.2.9:1080#new\ny\n' | run_ca "${_caAddFns}"$'\n''addExternalNodeByLink; echo rc=$?' 2>&1)
assert_equals "rc=0|good,old,new" "$(grep -o 'rc=[0-9]' <<<"${_out}")|$(jq -r '[.nodes[].name] | join(",")' "${CA_ROOT}/sing-box/conf/external_node_info.json")" "链接添加外部节点：写进节点库"
: >"${CA_ROOT}/sing-box/conf/external_node_info.json"
_out=$(printf 'socks5://192.0.2.9:1080#new\ny\n' | run_ca "${_caAddFns}"$'\n''addExternalNodeByLink; echo rc=$?' 2>&1)
assert_equals "rc=1||0" "$(grep -o 'rc=[0-9]' <<<"${_out}")|$(grep -o '节点已添加' <<<"${_out}")|$(wc -c <"${CA_ROOT}/sing-box/conf/external_node_info.json" | tr -d ' ')" \
    "链接添加外部节点（节点库读不懂）：返回 1、不报添加成功，也不把空文件当成写好了"
printf '%s\n' "${_caNodes}" >"${CA_ROOT}/sing-box/conf/external_node_info.json"
_out=$(printf -- '-1\ny\n' | run_ca "${_caDel}" 2>&1)
assert_equals "rc=1|good,old" "$(grep -o 'rc=[0-9]' <<<"${_out}")|$(jq -r '[.nodes[].name] | join(",")' "${CA_ROOT}/sing-box/conf/external_node_info.json")" \
    "删外部节点（序号 -1）：拒绝，不去删倒数第一个"
printf '%s\n' "${_caNodes}" >"${CA_ROOT}/sing-box/conf/external_node_info.json"
_out=$(printf -- '-1\n' | run_ca 'listExternalNodes() { :; }; getExternalNodeCount() { echo 2; }; _chainTCPProbe() { echo PROBED; }; testExternalNodeConnection; echo rc=$?' 2>&1)
assert_equals "rc=1|" "$(grep -o 'rc=[0-9]' <<<"${_out}")|$(grep PROBED <<<"${_out}")" "外部节点测试（序号 -1）：拒绝，不去探测倒数第一个"

# --- 旧版入口状态（单链路、多跳、外部节点唯一出口）转成只有一条出口的入口：出口叫 chain_1，默认出口与账号映射照搬 ---
# ca_migrate_entry OLD_STATE [OLD_FRAGMENT] → 以 OLD_STATE 为旧状态跑一次迁移，输出留在 _out，末行是「rc=返回值|是否真转了」
ca_migrate_entry() {
    ca_ext_nodes
    printf '%s\n' "$1" >"${CA_ENTRY}"
    printf '%s\n' "${2:-{\"outbounds\":[{\"type\":\"shadowsocks\",\"tag\":\"chain_outbound\"}]\}}" >"${CA_F}/chain_outbound.json"
    _out=$(run_ca 'chainEntryMigrated=false; migrateChainEntryState; echo "rc=$?|${chainEntryMigrated}"' 2>&1)
}
ca_old_gone() { [[ ! -e "${CA_ENTRY}" && ! -e "${CA_F}/chain_outbound.json" ]] && echo gone || echo left; }
ca_migrate_entry '{"schema_version":1,"role":"entry","exit_ip":"198.51.100.7","exit_port":5000,"method":"2022-blake3-aes-128-gcm","password":"k1","bridge_port":31111,"has_xray":true,"accounts":{"alice":"direct","bob":"chain_outbound"}}'
assert_equals "rc=0|true|gone" "$(tail -n 1 <<<"${_out}")|$(ca_old_gone)" "迁移入口（单链路）：转了，旧状态与旧出站片段收掉"
assert_equals '{"mode":"multi_chain","default_chain":"chain_1","has_xray":true,"accounts":{"alice":"direct","bob":"chain_1"},"chains":[{"name":"chain_1","ip":"198.51.100.7","port":5000,"method":"2022-blake3-aes-128-gcm","password":"k1","bridge_port":31112}]}' \
    "$(jq -c '{mode, default_chain, has_xray, accounts, chains}' "${CA_MULTI}")" "迁移入口（单链路）：出口叫 chain_1、仍是默认出口，指到链路的账号改指它并分到桥端口，直连的不变"
assert_equals 'chain_1|198.51.100.7|5000|k1' "$(jq -r '.outbounds[-1] | "\(.tag)|\(.server)|\(.server_port)|\(.password)"' "${CA_F}/chain_outbound_chain_1.json")" "迁移入口（单链路）：出站片段按新名字重新生成"
assert_equals "routeConfig" "$(cat "${CA_CALLS}")" "迁移入口：路由随之重新生成"
assert_contains "${_out}" "[chain_1]" "迁移入口：告诉用户原来的出口现在叫什么"
assert_equals "0" "$(grep -c '按协议分流' <<<"${_out}")" "迁移入口：没开过按协议分流的不提它"
# 路由生成不出来：返回 1、旧状态留着；下次启动走「转到一半」那支接着做，账号映射还在
ca_ext_nodes
printf '%s\n' '{"schema_version":1,"role":"entry","exit_ip":"198.51.100.7","exit_port":5000,"method":"2022-blake3-aes-128-gcm","password":"k1","bridge_port":31111,"has_xray":true,"accounts":{"bob":"chain_outbound"}}' >"${CA_ENTRY}"
printf '%s\n' '{"outbounds":[{"type":"shadowsocks","tag":"chain_outbound"}]}' >"${CA_F}/chain_outbound.json"
_out=$(run_ca 'generateMultiChainRouteConfig() { return 1; }; chainEntryMigrated=false; migrateChainEntryState; echo "rc=$?|${chainEntryMigrated}"' 2>&1)
assert_equals "rc=1|false|left" "$(tail -n 1 <<<"${_out}")|$(ca_old_gone)" "迁移入口（路由生成失败）：返回 1，旧状态与旧出站片段留着"
_out=$(run_ca 'chainEntryMigrated=false; migrateChainEntryState; echo "rc=$?|${chainEntryMigrated}"' 2>&1)
assert_equals 'rc=0|true|gone|{"bob":"chain_1"}' "$(tail -n 1 <<<"${_out}")|$(ca_old_gone)|$(jq -c '.accounts' "${CA_MULTI}")" "迁移入口（上次停在生成路由）：再启动时接着做完，账号映射没丢"
ca_migrate_entry '{"role":"entry","exit_ip":"198.51.100.7","exit_port":5000,"method":"m","password":"k1","has_xray":false,"default_chain":"direct","accounts":{"bob":"chain_outbound"}}'
assert_equals 'direct|false|{"bob":"chain_1"}' "$(jq -r '"\(.default_chain)|\(.has_xray)|\(.accounts | tojson)"' "${CA_MULTI}")" "迁移入口（默认直连）：默认出口仍是直连"
ca_migrate_entry '{"role":"entry","mode":"multi_hop","hop_count":2,"hops":[{"ip":"192.0.2.1","port":40000,"key":"kr","method":"m"},{"ip":"198.51.100.30","port":44074,"key":"ke","method":"m"}],"has_xray":true}'
assert_equals '["chain_1-hop-1:192.0.2.1:","chain_1:198.51.100.30:chain_1-hop-1"]|198.51.100.30:44074:ke' \
    "$(jq -c '[.outbounds[] | "\(.tag):\(.server):\(.detour // "")"]' "${CA_F}/chain_outbound_chain_1.json")|$(jq -r '.chains[0] | "\(.ip):\(.port):\(.password)"' "${CA_MULTI}")" \
    "迁移入口（多跳）：各跳照旧嵌套着拨（不然静默绕过中继），状态里记最后一跳"
ca_migrate_entry '{"role":"entry","mode":"external_single","external_node_id":"n1","external_node_name":"good"}'
assert_equals 'chain_1|external|n1|shadowsocks|192.0.2.20|chain_1' \
    "$(jq -r '.chains[0] | "\(.name)|\(.source)|\(.external_node_id)|\(.external_type)|\(.ip)"' "${CA_MULTI}")|$(jq -r '.default_chain' "${CA_MULTI}")" "迁移入口（外部节点唯一出口）：转成一条外部节点出口，仍是默认"
assert_equals 'shadowsocks|chain_1' "$(jq -r '.outbounds[0] | "\(.type)|\(.tag)"' "${CA_F}/chain_outbound_chain_1.json")" "迁移入口（外部节点唯一出口）：出站按节点重新生成"
# 这种旧状态里没有 has_xray，当时接没接 Xray 只有 Xray 侧的出站文件记着：转换时照它定，不然升级后 Xray 被拆线、账号静默走本机
for _wired in false true; do
    ca_ext_nodes
    printf '%s\n' '{"role":"entry","mode":"external_single","external_node_id":"n1","external_node_name":"good"}' >"${CA_ENTRY}"
    [[ "${_wired}" == false ]] || printf '%s\n' '{"outbounds":[]}' >"${CA_X}/chain_outbound.json"
    run_ca 'chainEntryMigrated=false; migrateChainEntryState' >/dev/null 2>&1
    assert_equals "${_wired}" "$(jq -r '.has_xray' "${CA_MULTI}")" "迁移入口（外部节点唯一出口，旧状态没有 has_xray）：Xray 侧出站文件在不在 = ${_wired}，has_xray 照它记"
done
ca_migrate_entry '{"role":"entry","exit_ip":"198.51.100.7","exit_port":5000,"method":"m","password":"k1","default_chain":"direct","protocol_routing":{"enabled":true}}'
assert_equals "chain_1" "$(jq -r '.default_chain' "${CA_MULTI}")" "迁移入口（开着按协议分流）：改成全部走这条出口，不是全部直连"
assert_contains "${_out}" "「按协议分流」已下线" "迁移入口（开着按协议分流）：说明行为变了、该用什么"
ca_migrate_entry '{"role":'
assert_equals "rc=1|false|no" "$(tail -n 1 <<<"${_out}")|$([[ -e "${CA_MULTI}" ]] && echo yes || echo no)" "迁移入口（旧状态读不懂）：返回 1，不写新状态"
ca_migrate_entry '{"role":"entry","mode":"external_single","external_node_id":"gone"}'
assert_equals "rc=1|false|no|left" "$(tail -n 1 <<<"${_out}")|$([[ -e "${CA_MULTI}" ]] && echo yes || echo no)|$(ca_old_gone)" "迁移入口（外部节点已经不在）：返回 1，旧文件原样留着"
ca_ext_nodes
ca_single '{}'
printf '%s\n' '{"role":"entry"}' >"${CA_ENTRY}"
printf '%s\n' '{"outbounds":[]}' >"${CA_F}/chain_outbound.json"
_caKept=$(cat "${CA_MULTI}")
_out=$(run_ca 'chainEntryMigrated=false; migrateChainEntryState; echo "rc=$?|${chainEntryMigrated}"' 2>&1)
assert_equals "rc=0|true|gone|same" "$(tail -n 1 <<<"${_out}")|$(ca_old_gone)|$([[ "${_caKept}" == "$(cat "${CA_MULTI}")" ]] && echo same || echo changed)" "迁移入口（上次转到一半）：新状态不动，把旧文件收掉"
# 迁移失败过一次、进向导又没配成，留下 chainInitEntryState 写的空表：不是转到一半，旧入口照常转换，钉住的账号带过去
ca_ext_nodes
printf '%s\n' '{"role":"entry","exit_ip":"198.51.100.7","exit_port":5000,"method":"m","password":"k1","has_xray":true,"default_chain":"direct","accounts":{"alice":"chain_outbound","bob":"direct"}}' >"${CA_ENTRY}"
printf '%s\n' '{"outbounds":[{"type":"shadowsocks","tag":"chain_outbound"}]}' >"${CA_F}/chain_outbound.json"
printf '%s\n' '{"schema_version":1,"role":"entry","mode":"multi_chain","chains":[],"rules":[],"default_chain":"direct","bridge_port":31111,"has_xray":false}' >"${CA_MULTI}"
_out=$(run_ca 'chainEntryMigrated=false; migrateChainEntryState; echo "rc=$?|${chainEntryMigrated}"' 2>&1)
assert_equals 'rc=0|true|gone|chain_1:198.51.100.7:31112|{"alice":"chain_1","bob":"direct"}|true' \
    "$(tail -n 1 <<<"${_out}")|$(ca_old_gone)|$(jq -r '[.chains[] | "\(.name):\(.ip):\(.bridge_port)"] | join(",")' "${CA_MULTI}")|$(jq -cS '.accounts' "${CA_MULTI}")|$(jq '.has_xray' "${CA_MULTI}")" \
    "迁移入口（新状态是向导留下的空表）：照常转换，旧出口与钉住的账号都在"
assert_equals 'chain_1' "$(jq -r '.outbounds[-1].tag' "${CA_F}/chain_outbound_chain_1.json")" "迁移入口（新状态是向导留下的空表）：出站片段生成了"
_out=$(run_ca 'chainEntryMigrated=false; migrateChainEntryState; echo "rc=$?|${chainEntryMigrated}"' 2>&1)
assert_equals "rc=0|false" "$(tail -n 1 <<<"${_out}")" "迁移入口（没有旧状态）：什么都不做"
# 合并路径：转了而 Xray 在跑，就把 Xray 一起重启（它的路由要和新合并出来的成对生效）；没转不碰 Xray
ca_migrate_entry '{"role":"entry","exit_ip":"198.51.100.7","exit_port":5000,"method":"m","password":"k1","has_xray":true}'
printf '%s\n' '{"role":"entry","exit_ip":"198.51.100.7","exit_port":5000,"method":"m","password":"k1","has_xray":true}' >"${CA_ENTRY}"
rm -f "${CA_MULTI}" "${CA_F}/chain_outbound_chain_1.json"
printf '#!/bin/sh\nexit 1\n' >"${CA_ROOT}/sing-box/sing-box" && chmod +x "${CA_ROOT}/sing-box/sing-box"
: >"${CA_CALLS}"
_caMergeEnv='eval "${CA_MERGE_FNS}"; xrayDaemonRunning() { true; }; handleXray() { echo "xray $1" >>"${CA_CALLS}"; }; singBoxMergeConfig; echo rc=$?'
CA_MERGE_FNS="${_caMergeFns}" run_ca "${_caMergeEnv}" >/dev/null 2>&1
assert_equals "routeConfig xray stop xray start|chain_1" "$(paste -sd ' ' - <"${CA_CALLS}")|$(jq -r '.chains[0].name' "${CA_MULTI}")" "迁移入口（合并路径）：转了、Xray 在跑时把 Xray 一起重启"
: >"${CA_CALLS}"
CA_MERGE_FNS="${_caMergeFns}" run_ca "${_caMergeEnv}" >/dev/null 2>&1
assert_equals "" "$(cat "${CA_CALLS}")" "迁移入口（合并路径）：没有要转的就不碰 Xray"
run_ca 'chainFileModify "${CHAIN_MULTI_INFO}" ".has_xray = false"' >/dev/null
printf '%s\n' '{"outbounds":[]}' >"${CA_F}/IPv6_out.json"
CA_MERGE_FNS="${_caMergeFns}" run_ca "${_caMergeEnv}" >/dev/null 2>&1
assert_equals "xray stop xray start|absent" "$(paste -sd ' ' - <"${CA_CALLS}")|$(ls "${CA_F}/IPv6_out.json" 2>/dev/null || echo absent)" \
    "旧分流工具（合并路径）：合并前清掉旧文件，清了、Xray 在跑时把 Xray 一起重启（没接链式也要：它的出站与 DNS 改了）"
rm -f "${CA_ROOT}/sing-box/sing-box"

# --- 多链路测试：按每条链路自己的出站真取出口 IP；密钥错、经中继的链路不再只看出口端口 ---
ca_reset
ca_multi '{}'
for _n in us hk; do
    jq -cn --arg n "${_n}" '{outbounds: [{type: "shadowsocks", tag: $n, server: "198.51.100.1", server_port: 5001,
        password: (if $n == "us" then "right" else "wrong" end), domain_resolver: "google"}]}' >"${CA_F}/chain_outbound_${_n}.json"
done
jq -cn '{outbounds: [{type: "shadowsocks", tag: "jp-hop-1", server: "198.51.100.9", server_port: 6000, password: "right"},
    {type: "shadowsocks", tag: "jp", server: "198.51.100.3", server_port: 5003, password: "right", detour: "jp-hop-1"}]}' >"${CA_F}/chain_outbound_jp.json"
# 假 sing-box（tools fetch -c CONF -o TAG URL）：选中的出站密码对、经中继时那一跳也在、没留下引用别处 DNS 的 domain_resolver，才「取到」出口 IP
mkdir -p "${CA_ROOT}/sing-box" "${CA_ROOT}/tmp"
printf '%s\n' '#!/bin/bash' \
    'jq -e --arg t "$6" "(.outbounds[] | select(.tag == \$t)) as \$o | \$o.password == \"right\" and \$o.domain_resolver == null
        and ((\$o.detour // null) == null or any(.outbounds[]; .tag == \$o.detour)) and .route.default_domain_resolver == \"local\"" "$4" >/dev/null \
        && echo "203.0.113.$(( ${#6} ))"' >"${CA_ROOT}/sing-box/sing-box"
chmod +x "${CA_ROOT}/sing-box/sing-box"
_out=$(run_ca "export TMPDIR=${CA_ROOT}/tmp; timeout() { shift; \"\$@\"; }; date() { echo 1000000000; }; testMultiChainConnection" 2>&1)
assert_contains "${_out}" "✅ us (198.51.100.1:5001) - 取到出口 IP 203.0.113.2" "多链路测试：经链路取到出口 IP 才报 ✅，显示出口 IP"
assert_contains "${_out}" "❌ hk" "多链路测试：密钥不对的链路报 ❌（出口端口照样通，以前报 ✅）"
assert_contains "${_out}" "✅ jp" "多链路测试：经中继的链路带着中继那一跳一起拨"
assert_contains "${_out}" "2 通过, 1 失败" "多链路测试：汇总按真连结果算"
assert_equals "" "$(ls -A "${CA_ROOT}/tmp")" "多链路测试：带密钥的临时配置用完即删"
rm -f "${CA_ROOT}/sing-box/sing-box"

# --- 出口更新密钥：先确认，答 n 什么都不动 ---
ca_reset
jq -cn '{role: "exit", ip: "198.51.100.8", port: 5000, method: "2022-blake3-aes-128-gcm", password: "old"}' >"${CA_ROOT}/sing-box/conf/chain_exit_info.json"
jq -cn '{inbounds: [{type: "shadowsocks", tag: "chain_inbound", password: "old"}]}' >"${CA_F}/chain_inbound.json"
_out=$(printf 'n\n' | run_ca 'updateChainKey; echo rc=$?' 2>&1)
assert_contains "${_out}" "会全部断开" "更新密钥：先说明接在上面的入口会断"
assert_equals "rc=0|old|old|" "$(grep -o 'rc=[0-9]' <<<"${_out}")|$(jq -r '.inbounds[0].password' "${CA_F}/chain_inbound.json")|$(jq -r '.password' "${CA_ROOT}/sing-box/conf/chain_exit_info.json")|$(cat "${CA_CALLS}")" \
    "更新密钥（答 n）：入站与状态里的密钥都不动，不合并不重载"
_out=$(printf 'y\n' | CA_MERGE_RC=1 run_ca 'generateChainKey() { echo newkey; }; updateChainKey; echo rc=$?' 2>&1)
assert_equals "rc=1|old|old|merge|0" "$(grep -o 'rc=[0-9]' <<<"${_out}")|$(jq -r '.inbounds[0].password' "${CA_F}/chain_inbound.json")|$(jq -r '.password' "${CA_ROOT}/sing-box/conf/chain_exit_info.json")|$(paste -sd ' ' - <"${CA_CALLS}")|$(find "${CA_ROOT}" -maxdepth 1 -name '.txn.*' | wc -l | tr -d ' ')" \
    "更新密钥（合并不过）：入站与状态都改回旧密钥，不重载，不留事务目录"
assert_contains "${_out}" "密钥没有换成" "更新密钥（合并不过）：说明没换成、入口不受影响"
: >"${CA_CALLS}"
printf 'y\n' | _caSetupRun 'generateChainKey() { echo newkey; }; updateChainKey' >/dev/null 2>&1
assert_equals "newkey|newkey|merge allow 5000 tcp merge singbox start" "$(jq -r '.inbounds[0].password' "${CA_F}/chain_inbound.json")|$(jq -r '.password' "${CA_ROOT}/sing-box/conf/chain_exit_info.json")|$(paste -sd ' ' - <"${CA_CALLS}")" \
    "更新密钥（答 y）：换掉并生效"

# --- 卸载链式：出口 / 中继机按角色说明，不说成单链路模式 ---
_caRemove=$(sed -n '/^removeChainProxy() {/,/^}/p' install.sh)
ca_reset
printf '%s\n' '{"role":"exit"}' >"${CA_ROOT}/sing-box/conf/chain_exit_info.json"
_out=$(printf 'n\n' | run_ca "${_caRemove}"$'\n''removeChainProxy' 2>&1)
assert_contains "${_out}" "出口节点" "卸载链式（出口机）：说本机是出口"
assert_equals "0" "$(grep -c '单链路' <<<"${_out}")" "卸载链式（出口机）：不说成单链路模式"
printf '%s\n' '{"role":"relay"}' >"${CA_ROOT}/sing-box/conf/chain_relay_info.json"
assert_contains "$(printf 'n\n' | run_ca "${_caRemove}"$'\n''removeChainProxy' 2>&1)" "中继节点" "卸载链式（中继机，留着旧的出口状态）：按中继说"

# --- 出口 / 中继入站的端口：卸载、改端口、重配都收回旧端口的放行，改端口时来源限制跟着走 ---
_caPortStubs='chainReleasePort() { echo "release $1 ${2:-any}${3:+ $3}" >>"${CA_CALLS}"; }; allowPort() { echo "allow $1 $2 ${3:-any}" >>"${CA_CALLS}"; }
    showExistingChainCode() { :; }; showRelayChainCode() { :; }; handleXray() { :; }'
ca_reset
run_ca "${_caPortStubs}; writeChainInbound 5000 m k; writeChainInbound 6000 m k" >/dev/null 2>&1
assert_equals "|6000" "$(paste -sd '|' - <"${CA_CALLS}")|$(jq -r '.inbounds[0].listen_port' "${CA_F}/chain_inbound.json")" \
    "写出口 / 中继入站：只写片段、不碰放行（收旧端口是向导在合并通过之后做的）"
# 重配限了来源的出口：合并过了才收旧端口，收回时带上旧状态里的来源
ca_reset
run_ca 'writeChainInbound 40001 m oldkey' >/dev/null 2>&1
printf '%s\n' '{"role":"exit","port":40001,"password":"oldkey","allowed_ip":"203.0.113.9"}' >"${CA_EXIT}"
: >"${CA_CALLS}"
_out=$(printf 'y\n\n1\n1\n' | CA_PUBIP=203.0.113.5 _caSetupRun 'chainReleasePort() { echo "release $1 ${2:-any} $3" >>"${CA_CALLS}"; }; setupChainExit; echo rc=$?')
assert_equals "rc=0|merge allow 23456 tcp merge singbox start release 40001 203.0.113.9 23456" "$(tail -n 1 <<<"${_out}")|$(grep -E '^(merge|release|allow|singbox)' "${CA_CALLS}" | paste -sd ' ' -)" \
    "重配限来源的出口：新进程启动后才带着旧来源收回旧端口"
# 合并不过：链路文件改回去，在跑的 sing-box 还听着的旧端口放行没动
ca_reset
run_ca 'writeChainInbound 40001 m oldkey' >/dev/null 2>&1
printf '%s\n' '{"role":"exit","port":40001,"password":"oldkey","allowed_ip":""}' >"${CA_EXIT}"
: >"${CA_CALLS}"
_out=$(printf 'y\n\n1\n1\n' | CA_MERGE_RC=1 CA_PUBIP=203.0.113.5 _caSetupRun 'chainReleasePort() { echo release >>"${CA_CALLS}"; }; setupChainExit; echo rc=$?')
assert_equals "rc=1|40001 oldkey|40001|routeConfig merge|0" \
    "$(tail -n 1 <<<"${_out}")|$(jq -r '.inbounds[0] | "\(.listen_port) \(.password)"' "${CA_F}/chain_inbound.json")|$(jq -r .port "${CA_EXIT}")|$(paste -sd ' ' - <"${CA_CALLS}")|$(find "${CA_ROOT}" -maxdepth 1 -name '.txn.*' | wc -l | tr -d ' ')" \
    "重配出口（合并不过）：入站与出口状态改回原样，旧端口的放行没收、新端口没放行、没重启，不留事务目录"
assert_contains "${_out}" "这次的配置没有生效" "重配出口（合并不过）：说明没生效、已改回"
ca_reset
run_ca 'writeChainInbound 40001 m oldkey' >/dev/null 2>&1
: >"${CA_CALLS}"
_out=$(printf 'y\n%s\n\n' "${_caExitCode}" | CA_MERGE_RC=1 CA_PUBIP=192.0.2.77 _caSetupRun 'chainReleasePort() { echo release >>"${CA_CALLS}"; }; setupChainRelay; echo rc=$?')
assert_equals "rc=1|40001 oldkey|no no|merge" \
    "$(tail -n 1 <<<"${_out}")|$(jq -r '.inbounds[0] | "\(.listen_port) \(.password)"' "${CA_F}/chain_inbound.json")|$([[ -e "${CA_RELAY}" ]] && echo yes || echo no) $([[ -e "${CA_F}/chain_outbound.json" ]] && echo yes || echo no)|$(paste -sd ' ' - <"${CA_CALLS}")" \
    "配中继（下游的码 sing-box 不认、合并不过）：入站没换，中继状态与下游出站都没留下，放行没动"
# 文件、监听与放行表各存一份，启动失败时先丢掉监听，以便区分旧配置在盘上和服务已经恢复。
ca_chain_seed() {
    local source=${1-203.0.113.9}
    ca_reset
    run_ca 'writeChainInbound 6000 m old' >/dev/null || return 1
    jq -cn --arg source "${source}" '{role:"exit", port:6000, password:"old", allowed_ip:$source}' >"${CA_EXIT}"
    cp "${CA_F}/chain_inbound.json" "${CA_ROOT}/sing-box/conf/config.json"
    echo '6000 old' >"${CA_ROOT}/live"
    echo "6000 ${source:-any}" >"${CA_ROOT}/rules"
    : >"${CA_ROOT}/firewall-calls"
}
ca_chain_picture() {
    jq -cS . "${CA_EXIT}" 2>/dev/null
    jq -cS . "${CA_RELAY}" 2>/dev/null
    jq -cS . "${CA_F}/chain_inbound.json" "${CA_ROOT}/sing-box/conf/config.json"
    cat "${CA_ROOT}/live"
    sort "${CA_ROOT}/rules"
}
_caFaultFns=$(sed -n '/^updateChainPort() {/,/^}/p' install.sh)
_caFaultStubs='chainReadPublicIP() { publicIP=203.0.113.5; }
    caFirewallRules=${PROXY_AGENT_DIR}/rules; live=${PROXY_AGENT_DIR}/live; inbound=${SINGBOX_FRAGMENT_DIR}/chain_inbound.json
    caFirewallCalls=${PROXY_AGENT_DIR}/firewall-calls
    allowPort() {
        local rule="$1 ${3:-any}" call="allow $1 $2 ${3:-any}" already=
        grep -qxF "${call}" "${caFirewallCalls}" && already=1
        echo "${call}" >>"${caFirewallCalls}"
        [[ "${CA_FAULT}" != reallow || -z "${already}" ]] || exit 1
        grep -qxF "${rule}" "${caFirewallRules}" || echo "${rule}" >>"${caFirewallRules}"
        if [[ "${CA_FAULT}" == allow && ! -e "${PROXY_AGENT_DIR}/rejected" ]]; then
            : >"${PROXY_AGENT_DIR}/rejected"
            exit 1
        fi
    }
    chainReleasePort() {
        echo "release $1 ${2:-any}${3:+ $3}" >>"${caFirewallCalls}"
        awk -v p="$1" '\''$1 != p'\'' "${caFirewallRules}" >"${caFirewallRules}.new" && mv "${caFirewallRules}.new" "${caFirewallRules}" || return 1
        if [[ "${CA_FAULT}" == release-disconnect && $# -eq 3 ]]; then kill -TERM "$$"; fi
    }
    singBoxMergeConfig() {
        [[ -f "${PROXY_AGENT_DIR}/rules-at-merge" ]] || cp "${caFirewallRules}" "${PROXY_AGENT_DIR}/rules-at-merge"
        [[ "${CA_FAULT}" != merge ]] || return 1
        cp "${inbound}" "${SINGBOX_MERGED_CONFIG}" || return 1
        [[ "${CA_FAULT}" != interrupt ]] || exit 129
    }
    singBoxDaemonRunning() { [[ -s "${live}" ]]; }
    handleSingBox() {
        : >"${live}"
        [[ "$1" != stop ]] || return 0
        cp "${caFirewallRules}" "${PROXY_AGENT_DIR}/rules-at-start"
        local cfg
        cfg=$(jq -r '\''.inbounds[0] | "\(.listen_port) \(.password)"'\'' "${SINGBOX_MERGED_CONFIG}") || exit 1
        [[ "${CA_FAULT}" != start || "${cfg}" == "6000 old" ]] || exit 1
        echo "${cfg}" >"${live}"
        if [[ "${CA_FAULT}" == disconnect && "${cfg}" != "6000 old" ]]; then kill -TERM "$$"; fi
    }
    reloadCore() { singBoxMergeConfig && handleSingBox start; }'
# ca_chain_fault FAULT MENU_INPUT CALL → 从隔离的子进程取菜单退出码，exit 1 与 return 1 都算失败。
ca_chain_fault() {
    printf '%s\n' "$2" | CA_FAULT="$1" _caSetupRun "${_caFaultFns}"$'\n'"${_caFaultStubs}"$'\n'"$3"
    return "${PIPESTATUS[1]}"
}
for _caAction in setupChainExit setupChainRelay updateChainKey; do
    case "${_caAction}" in
        setupChainExit) _caInput=$'y\n7000\n1\n1' ;;
        setupChainRelay) _caInput=$(printf 'y\n%s\n7000' "${_caExitCode}") ;;
        updateChainKey) _caInput=y ;;
    esac
    for _caFault in allow start interrupt disconnect; do
        ca_chain_seed
        _before=$(ca_chain_picture)
        ca_chain_fault "${_caFault}" "${_caInput}" "${_caAction}" >/dev/null 2>&1
        _caRc=$?
        _wantRc=1
        [[ "${_caFault}" != interrupt ]] || _wantRc=129
        [[ "${_caFault}" != disconnect ]] || _wantRc=143
        assert_equals "${_wantRc}|${_before}" "${_caRc}|$(ca_chain_picture)" \
            "${_caAction}（${_caFault}）：状态、片段、合并配置、监听与放行都回到原样"
    done
done
ca_chain_seed
rm -f "${CA_ROOT}/sing-box/conf/config.json"
ca_chain_fault interrupt y updateChainKey >/dev/null 2>&1
assert_equals "129|absent" "$?|$([[ -f "${CA_ROOT}/sing-box/conf/config.json" ]] && echo present || echo absent)" \
    "换密钥（首次发布合并配置后中断）：回滚后 config.json 仍不存在"
# 放行归属按保存的端口和来源判断，收回按端口标记的规则时同端口的另一来源也会一起消失。
ca_chain_seed
_before=$(ca_chain_picture)
echo '7000 any' >>"${CA_ROOT}/rules"
ca_chain_fault start $'y\n7000\n1\n1' setupChainExit >/dev/null 2>&1
assert_equals "1|${_before}|allow 7000 tcp any|release 7000 any" "$?|$(ca_chain_picture)|$(paste -sd'|' - <"${CA_ROOT}/firewall-calls")" \
    "重配出口（换端口启动失败）：收回新端口的放行，旧端口照常服务"

for _caFault in '' allow start disconnect reallow release-disconnect; do
    ca_chain_seed
    _before=$(ca_chain_picture)
    ca_chain_fault "${_caFault}" $'y\n6000\n2\n198.51.100.7\n1' setupChainExit >/dev/null 2>&1
    _caRc=$?
    _caSwap='allow 6000 tcp 198.51.100.7|release 6000 203.0.113.9 6000|allow 6000 tcp 198.51.100.7'
    _caUndo='release 6000 198.51.100.7|allow 6000 tcp 203.0.113.9'
    _caCalls=$(paste -sd'|' - <"${CA_ROOT}/firewall-calls")
    if [[ -z "${_caFault}" ]]; then
        assert_equals "0|6000 198.51.100.7|${_caSwap}" "${_caRc}|$(cat "${CA_ROOT}/rules")|${_caCalls}" \
            "同端口换来源：收旧规则后补回新来源"
        assert_equals $'6000 203.0.113.9\n6000 198.51.100.7' "$(cat "${CA_ROOT}/rules-at-start")" \
            "同端口换来源：新进程启动时两个来源都还放行"
    else
        _wantRc=1
        case "${_caFault}" in
            release-disconnect) _wantRc=143; _wantCalls="${_caSwap%|*}|${_caUndo}" ;;
            reallow) _wantCalls="${_caSwap}|${_caUndo}" ;;
            *) _wantCalls="allow 6000 tcp 198.51.100.7|${_caUndo}"; [[ "${_caFault}" != disconnect ]] || _wantRc=143 ;;
        esac
        assert_equals "${_wantRc}|${_before}|${_wantCalls}" "${_caRc}|$(ca_chain_picture)|${_caCalls}" \
            "同端口换来源（${_caFault}）：改回文件和监听，撤新来源后补回旧来源"
    fi
done

ca_chain_seed
ca_chain_fault start y updateChainKey >/dev/null 2>&1
assert_equals '1|6000 203.0.113.9|allow 6000 tcp 203.0.113.9' "$?|$(cat "${CA_ROOT}/rules")|$(cat "${CA_ROOT}/firewall-calls")" \
    "出口换钥（端口和来源相同）：启动失败仍保留原规则，未收回端口"

ca_chain_seed '2001:0db8:0:0:0:0:0:7'
ca_chain_fault '' $'y\n6000\n2\n2001:db8::7\n1' setupChainExit >/dev/null 2>&1
assert_equals '0|6000 2001:db8::7|allow 6000 tcp 2001:db8::7|release 6000 2001:0db8:0:0:0:0:0:7 6000|allow 6000 tcp 2001:db8::7' \
    "$?|$(cat "${CA_ROOT}/rules")|$(paste -sd'|' - <"${CA_ROOT}/firewall-calls")" "同端口换 IPv6 写法：用状态里的旧来源收回，再补放新来源"

ca_chain_seed ''
_before=$(ca_chain_picture)
ca_chain_fault start $'y\n6000\n2\n198.51.100.7\n1' setupChainExit >/dev/null 2>&1
assert_equals "1|${_before}|allow 6000 tcp 198.51.100.7|release 6000 198.51.100.7|allow 6000 tcp any" \
    "$?|$(ca_chain_picture)|$(paste -sd'|' - <"${CA_ROOT}/firewall-calls")" "同端口从不限来源改为限源：启动失败后补回不限来源的放行"
ca_chain_seed
ca_chain_fault '' "$(printf 'y\n%s\n6000' "${_caExitCode}")" setupChainRelay >/dev/null 2>&1
assert_equals '0|6000 any|allow 6000 tcp any|release 6000 203.0.113.9 6000|allow 6000 tcp any' \
    "$?|$(cat "${CA_ROOT}/rules")|$(paste -sd'|' - <"${CA_ROOT}/firewall-calls")" "限源出口改为同端口中继：收回旧来源，补回不限来源的新放行"

ca_chain_seed
: >"${CA_ROOT}/live"
_before=$(ca_chain_picture)
ca_chain_fault disconnect $'y\n7000\n1\n1' setupChainExit >/dev/null 2>&1
assert_equals "143|${_before}" "$?|$(ca_chain_picture)" "重配前服务已停：新进程启动后掉线，恢复原来的停机状态"

for _caFault in allow merge start disconnect; do
    ca_chain_seed
    _before=$(ca_chain_picture)
    ca_chain_fault "${_caFault}" 7000 updateChainPort >/dev/null 2>&1
    _caRc=$?
    _caAllowed=$(grep -cxF '7000 203.0.113.9' "${CA_ROOT}/rules-at-merge" 2>/dev/null)
    _want=1
    [[ "${_caFault}" != allow ]] || _want=
    _wantRc=1
    [[ "${_caFault}" != disconnect ]] || _wantRc=143
    assert_equals "${_wantRc}|${_want}|${_before}" "${_caRc}|${_caAllowed}|$(ca_chain_picture)" \
        "改端口（${_caFault}）：放行通过才合并，失败后仍在旧端口服务，只保留原来的放行"
done
ca_chain_seed
: >"${CA_ROOT}/rules"
ca_chain_fault '' '' 'listeningPorts() { echo 6000; }; updateChainPort' >/dev/null 2>&1
assert_equals '0|6000 203.0.113.9' "$?|$(cat "${CA_ROOT}/rules")" \
    "改端口（回车补放行）：已在监听的端口补回原来的来源限制"

ca_chain_seed
_before=$(ca_chain_picture)
ca_chain_fault '' 7000 'writeChainInfoAtomic() { [[ "$1" != "${CHAIN_EXIT_INFO}" ]] && jsonWriteFile "$1" "$2" false; }; updateChainPort' >/dev/null 2>&1
assert_equals "1|${_before}" "$?|$(ca_chain_picture)" "改端口（第二个文件写失败）：恢复已写入的片段和新增放行"

# 下面改端口的用例从一台限了来源、听 6000 的出口起步
ca_reset
run_ca 'writeChainInbound 6000 m k' >/dev/null 2>&1
printf '%s\n' '{"role":"exit","port":6000,"allowed_ip":"203.0.113.9"}' >"${CA_EXIT}"
: >"${CA_CALLS}"
rm -f "${CA_ROOT}/sing-box/conf/chain_relay_info.json"
_caPortFns=$(sed -n '/^updateChainPort() {/,/^}/p;/^readValidPort() {/,/^}/p;/^portAvailable() {/,/^}/p' install.sh)
# _caPortNow → 「出口状态里的端口 入站片段里的端口」
_caPortNow() { printf '%s %s\n' "$(jq -r .port "${CA_EXIT}")" "$(jq -r '.inbounds[0].listen_port' "${CA_F}/chain_inbound.json")"; }
printf '%s\n' '{"role":"exit","port":6000,"allowed_ip":"203.0.113.9"}' >"${CA_EXIT}"
: >"${CA_CALLS}"
_out=$(printf '\n' | CA_LISTEN=6000 run_ca "${_caPortFns}"$'\n'"${_caPortStubs}; singBoxDaemonRunning() { return 0; }; updateChainPort; echo rc=\$?" 2>&1)
assert_equals "rc=0|allow 6000 tcp 203.0.113.9" "$(tail -n 1 <<<"${_out}")|$(cat "${CA_CALLS}")" "改出口端口（回车，sing-box 正在听这个端口）：核实放行，保留监听"
: >"${CA_CALLS}"
_out=$(printf '7000\n' | CA_LISTEN=7000 run_ca "${_caPortFns}"$'\n'"${_caPortStubs}; updateChainPort; echo rc=\$?" 2>&1)
assert_equals "rc=1||6000 6000|1" "$(tail -n 1 <<<"${_out}")|$(cat "${CA_CALLS}")|$(_caPortNow)|$(grep -c '端口 7000 已被本机其他协议或程序占用' <<<"${_out}")" \
    "改出口端口（新端口有别的程序在听）：说明并返回 1，状态、片段、防火墙都不动"
_out=$(printf '7000\n' | run_ca "${_caPortFns}"$'\n'"${_caPortStubs}; updateChainPort; echo rc=\$?" 2>&1)
assert_equals "rc=0|allow 7000 tcp 203.0.113.9 merge reloadCore release 6000 203.0.113.9 7000|7000 7000" \
    "$(tail -n 1 <<<"${_out}")|$(paste -sd ' ' - <"${CA_CALLS}")|$(_caPortNow)" \
    "改出口端口：照来源限制放行新端口，生效后收回旧端口"
# 重载没起来（检查之后端口被占上）：状态与片段回到旧端口、按旧配置再重载
: >"${CA_CALLS}"
_out=$(printf '7500\n' | run_ca "${_caPortFns}"$'\n'"${_caPortStubs}"'; reloadCore() { echo reloadCore >>"${CA_CALLS}"; [[ $(grep -c reloadCore "${CA_CALLS}") -gt 1 ]] || exit 1; }; updateChainPort; echo rc=$?' 2>&1)
assert_equals "rc=1|allow 7500 tcp 203.0.113.9 merge reloadCore release 7500 203.0.113.9 reloadCore|7000 7000|1" "$(tail -n 1 <<<"${_out}")|$(paste -sd ' ' - <"${CA_CALLS}")|$(_caPortNow)|$(grep -c '端口 7500 没能生效，已改回 7000' <<<"${_out}")" \
    "改出口端口（新端口重载没起来）：改回旧端口再重载、说明并返回 1，旧端口的放行保留"
# 旧版在重载前退出可能留下已写到盘上、尚未监听的新端口。
run_ca 'chainFileModify "${SINGBOX_FRAGMENT_DIR}/chain_inbound.json" ".inbounds[0].listen_port = 7600" && chainFileModify "${CHAIN_EXIT_INFO}" ".port = 7600"' >/dev/null
: >"${CA_CALLS}"
_out=$(printf '\n' | CA_LISTEN=7000 run_ca "${_caPortFns}"$'\n'"${_caPortStubs}; singBoxDaemonRunning() { return 0; }; updateChainPort; echo rc=\$?" 2>&1)
assert_equals "rc=0|allow 7600 tcp 203.0.113.9 merge reloadCore|7600 7600" "$(tail -n 1 <<<"${_out}")|$(paste -sd ' ' - <"${CA_CALLS}")|$(_caPortNow)" \
    "改出口端口（被打断后再进一次、回车用状态里的端口）：sing-box 还在旧端口上，照常重载并放行，不当成没变"
rm -f "${CA_EXIT}"
printf '%s\n' '{"role":"relay","port":7000}' >"${CA_ROOT}/sing-box/conf/chain_relay_info.json"
: >"${CA_CALLS}"
printf '8000\n' | run_ca "${_caPortFns}"$'\n'"${_caPortStubs}; updateChainPort" >/dev/null 2>&1
assert_equals "allow 8000 tcp any merge reloadCore release 7000 any 8000" "$(paste -sd ' ' - <"${CA_CALLS}")" "改中继端口：不限来源放行新端口，生效后收回旧端口"
: >"${CA_CALLS}"
printf 'y\n' | run_ca "${_caRemove}"$'\n'"${_caPortStubs}; removeChainProxy" >/dev/null 2>&1
assert_equals "reloadCore release 8000 any|no" "$(grep -E '^(reloadCore|release)' "${CA_CALLS}" | paste -sd ' ' -)|$([[ -e "${CA_F}/chain_inbound.json" ]] && echo yes || echo no)" \
    "卸载链式（中继机）：入站删掉、内核重载之后收回它的端口"
run_ca 'writeChainInbound 9000 m k' >/dev/null 2>&1
printf '%s\n' '{"role":"exit","port":9000,"allowed_ip":"2001:db8::9"}' >"${CA_EXIT}"
: >"${CA_CALLS}"
printf 'y\n' | run_ca "${_caRemove}"$'\n'"${_caPortStubs}; removeChainProxy" >/dev/null 2>&1
assert_equals "release 9000 2001:db8::9|no" "$(grep '^release' "${CA_CALLS}")|$([[ -e "${CA_EXIT}" ]] && echo yes || echo no)" \
    "卸载链式（限来源的出口机）：来源在删状态之前记下，收回时按它找那一条"
ca_reset
ca_multi '{}'
printf 'y\n' | run_ca "${_caRemove}"$'\n'"${_caPortStubs}; removeChainProxy" >/dev/null 2>&1
assert_equals "0" "$(grep -c '^release' "${CA_CALLS}")" "卸载链式（纯入口）：没有对外的链式端口，不碰防火墙"

# --- 菜单 ---
ca_reset
_out=$(run_ca 'chainAccountExitMenu; echo rc=$?' 2>&1 </dev/null)
assert_contains "${_out}" "rc=1" "菜单（不是入口）：返回 1"
ca_single '{"has_xray":false}'
jq -n '{inbounds: [{tag: "a"}, {settings: {clients: [{email: "bob-vless_reality_vision"}, {email: "alice-vless_reality_vision"}]}}]}' >"${CA_X}/07_VLESS_vision_reality_inbounds.json"
jq -n '{inbounds: [{users: [{name: "carol-singbox_hysteria2"}]}]}' >"${CA_F}/06_hysteria2_inbounds.json"
_out=$(printf '1\n2\n' | run_ca 'chainAccountExitMenu; echo rc=$?' 2>&1)
assert_contains "${_out}" "还没接进链式与分流" "菜单（装了 Xray 协议、Xray 侧没接进链路）：拒绝，说明映射对 Xray 账号不起作用"
assert_equals "rc=1|null" "$(grep -o 'rc=[0-9]' <<<"${_out}")|$(jq -r '.accounts.alice' "${CA_MULTI}")" "菜单（Xray 侧没接上）：不写映射"
ca_single '{}'
assert_equals "alice bob carol" "$(run_ca 'accountAllNames' 2>/dev/null | paste -sd ' ' -)" "菜单：账号列表合并 Xray 与 sing-box 两边、去掉协议后缀"
printf '1\n2\n' | run_ca 'chainAccountExitMenu' >/dev/null 2>&1
assert_equals "direct|merge reloadCore" "$(jq -r '.accounts.alice' "${CA_MULTI}")|$(paste -sd ' ' - <"${CA_CALLS}")" "菜单：alice → 直连，写入后合并并重载"
assert_equals "chain_direct" "$(ca_chain_rules '[.routing.rules[] | select(.user)][0].outboundTag' | jq -r .)" "菜单：Xray 路由随之有了 alice 的直连规则"
assert_equals "yes" "$([[ -f "${CA_F}/01_direct_outbound.json" ]] && echo yes)" "菜单：sing-box 里补上 direct 出站（旁挂的 6 / 9 指定直连要用）"
printf '1\n1\n' | run_ca 'chainAccountExitMenu' >/dev/null 2>&1
assert_equals "false" "$(jq '(.accounts // {}) | has("alice")' "${CA_MULTI}")" "菜单：alice 改回跟随默认"
_caBefore=$(cat "${CA_MULTI}")
_out=$(printf '2\n2\n' | CA_MERGE_RC=1 run_ca 'chainAccountExitMenu; echo rc=$?' 2>&1)
assert_contains "${_out}" "改回原样" "菜单（合并失败）：提示没生效"
assert_equals "${_caBefore}" "$(cat "${CA_MULTI}")" "菜单（合并失败）：状态写回原样"
cat >"${CA_ROOT}/xray/xray" <<'EOF'
#!/usr/bin/env bash
case "$1 $2" in
    "help run") echo "  -test" ;;
    "run -test") echo xraytest >>"${CA_CALLS}"
        if [[ "${XRAY_TEST_FAIL}" == once && "$(grep -c xraytest "${CA_CALLS}")" == 1 ]]; then echo "unknown outbound tag"; exit 1; fi ;;
esac
EOF
chmod +x "${CA_ROOT}/xray/xray"
: >"${CA_CALLS}"
_caRules=$(ca_chain_rules '.')
_out=$(printf '2\n2\n' | XRAY_TEST_FAIL=once run_ca 'chainAccountExitMenu; echo rc=$?' 2>&1)
assert_contains "${_out}" "unknown outbound tag" "菜单（Xray -test 不过）：打出 -test 的原因"
assert_contains "${_out}" "改回原样" "菜单（Xray -test 不过）：提示没生效"
assert_equals "${_caBefore}|${_caRules}" "$(cat "${CA_MULTI}")|$(ca_chain_rules '.')" "菜单（Xray -test 不过）：状态与 Xray 路由都写回原样"
assert_equals "xraytest xraytest merge reloadCore" "$(paste -sd ' ' - <"${CA_CALLS}")" \
    "菜单（Xray -test 不过）：坏配置不合并不重载，写回的旧配置过了 -test 才重载"
: >"${CA_CALLS}"
printf '2\n2\n' | run_ca 'chainAccountExitMenu' >/dev/null 2>&1
assert_equals "direct|xraytest merge reloadCore" "$(jq -r '.accounts.bob' "${CA_MULTI}")|$(paste -sd ' ' - <"${CA_CALLS}")" \
    "菜单（装了 Xray）：先 -test 再合并、重载"
: >"${CA_ROOT}/xray/xray"
assert_contains "$(printf '9\n' | run_ca 'chainAccountExitMenu; echo rc=$?' 2>&1)" "rc=1" "菜单：越界的编号拒绝"
rm -f "${CA_MULTI}"
ca_multi '{}'
printf '1\n4\n' | run_ca 'chainAccountExitMenu' >/dev/null 2>&1
assert_equals "hk" "$(jq -r '.accounts.alice' "${CA_MULTI}")" "菜单（多链路）：出口列表是 跟随默认 / 直连 / 各条链路，第 4 项是 hk"
printf '2\n5\n' | run_ca 'chainAccountExitMenu' >/dev/null 2>&1
assert_equals "jp|31113|chain_proxy_jp:31113" "$(jq -r '.accounts.bob' "${CA_MULTI}")|$(jq -r '.chains[2].bridge_port' "${CA_MULTI}")|$(jq -r '.outbounds[] | select(.tag == "chain_proxy_jp") | "\(.tag):\(.settings.servers[0].port)"' "${CA_X}/chain_outbound.json")" \
    "菜单（多链路）：bob → jp，给 jp 分最小的空桥端口并写进 Xray 出站"
: >"${CA_CALLS}"
printf '0\n' | run_ca 'chainAccountExitMenu' >/dev/null 2>&1
assert_equals "setDefaultChain" "$(cat "${CA_CALLS}")" "菜单（多链路）：改默认出口交给 setDefaultChain"
_out=$(printf '9\n' | run_ca 'chainAccountExitMenu' 2>&1)
assert_contains "${_out}" "先按分流规则走，规则没匹配上的走默认出口" "菜单（多链路）：没指定出口的账号先按分流规则走，不说成直接走默认出口"
mkdir -p "${CA_ROOT}/carpool"
jq -cn '{enabled: true, members: {zoe: {status: "disabled", reason: "expired"}, alice: {status: "active"}}}' >"${CA_ROOT}/carpool/state.json"
assert_contains "$(printf '9\n' | run_ca 'source lib/carpool.sh; chainAccountExitMenu' 2>&1)" "zoe → " "菜单（拼车开着）：停用中的成员不在入站里也列出来，恢复前就能先指定出口"
jq '.enabled = false' "${CA_ROOT}/carpool/state.json" >"${CA_ROOT}/carpool/s.t" && mv "${CA_ROOT}/carpool/s.t" "${CA_ROOT}/carpool/state.json"
assert_equals "0" "$(printf '9\n' | run_ca 'source lib/carpool.sh; chainAccountExitMenu' 2>&1 | grep -c 'zoe')" "菜单（拼车关着）：不列拼车状态里的名字"

# --- 代理用户连不到本机与内网：Xray 启动前补规则、sing-box 合并时注入 ---
ca_reset
run_ca 'writeXrayRouting' >/dev/null 2>&1
assert_equals "0" "$?" "本机封锁（Xray，没有路由文件、没开拼车）：返回 0"
assert_equals '[["local-block-port","31111-31210"],["local-block-ip",true]]' "$(ca_rules '[.routing.rules[] | [.ruleTag, (.port // (.ip | index("127.0.0.0/8") != null))]]')" \
    "本机封锁（Xray）：没有 09_routing.json 时新建，桥端口段按端口封、回环在 IP 清单里"
assert_equals "local_block:blackhole local_pass:freedom" "$(jq -r '[.outbounds[] | "\(.tag):\(.protocol)"] | join(" ")' "${CA_X}/local_block_tail_outbound.json")" \
    "本机封锁（Xray）：黑洞与放行两个出站的文件名带 tail（不带就会被插到最前、z_direct 不在时成了默认出站）"
printf '%s\n' '{"routing":{"rules":[{"type":"field","domain":["hand.example"],"outboundTag":"my_out"},{"type":"field","domain":["example.org"],"outboundTag":"IPv6_out"}]}}' >"${CA_X}/09_routing.json"
printf '%s\n' '{"outbounds":[]}' >"${CA_X}/IPv6_out.json"
printf '%s\n' '{"stats":{},"api":{"tag":"api","listen":"127.0.0.1:23456","services":["StatsService"]}}' >"${CA_X}/12_stats_api.json"
run_ca 'writeXrayRouting' >/dev/null 2>&1
assert_equals '["local-block-port","local-block-ip"]' "$(ca_rules '[.routing.rules[].ruleTag]')" "本机封锁（Xray）：两条封锁排在最前；手改的与旧分流工具的规则都不保留"
assert_equals "31111-31210,23456|AsIs" "$(ca_rules '"\(.routing.rules[0].port)|\(.routing.domainStrategy)"' | jq -r .)" \
    "本机封锁（Xray）：开着拼车时统计 API 端口也按端口封，domainStrategy 是 AsIs"
_caBefore=$(cat "${CA_X}/09_routing.json")
run_ca 'writeXrayRouting' >/dev/null 2>&1
assert_equals "${_caBefore}" "$(cat "${CA_X}/09_routing.json")" "本机封锁（Xray）：再跑一次不重复插、文件不变"
printf '%s\n' '{"stats":{},"api":{"tag":"api","listen":"127.0.0.1:24000","services":["StatsService"]}}' >"${CA_X}/12_stats_api.json"
run_ca 'writeXrayRouting' >/dev/null 2>&1
assert_equals "31111-31210,24000|2" "$(ca_rules '"\(.routing.rules[0].port)|\(.routing.rules | length)"' | jq -r .)" "本机封锁（Xray）：API 换了端口，旧的封锁换成新的，不留两份"
jq -n '{inbounds: [{tag: "dokodemo-in-VLESSReality", port: 443, protocol: "dokodemo-door", settings: {address: "127.0.0.1", port: 45987}}, {port: 45987, listen: "127.0.0.1", protocol: "vless"}]}' \
    >"${CA_X}/07_VLESS_vision_reality_inbounds.json"
run_ca 'writeXrayRouting' >/dev/null 2>&1
assert_equals '["local_pass",["dokodemo-in-VLESSReality"]]|local_block|local_block|3' "$(ca_rules '"\([.routing.rules[0].outboundTag, .routing.rules[0].inboundTag] | tojson)|\(.routing.rules[1].outboundTag)|\(.routing.rules[2].outboundTag)|\(.routing.rules | length)"' | jq -r .)" \
    "本机封锁（Xray）：dokodemo-door 入站转给 127.0.0.1 写死端口的那一跳先放行（Reality 的 443 就是这样转给 45987 的）"
assert_equals "0" "$(ca_rules '[.routing.rules[].ruleTag | select(. != null)] | length - (unique | length)')" \
    "本机封锁（Xray）：三条规则的 ruleTag 互不相同（Xray 26.9.9 起启动时查重，重复就起不来）"
jq '.routing.rules = [{type: "field", ruleTag: "local-block", port: "1-2", outboundTag: "local_block"},
    {type: "field", ruleTag: "local-block", outboundTag: "local_block", ip: ["127.0.0.0/8"]}] + .routing.rules' \
    "${CA_X}/09_routing.json" >"${CA_X}/09_routing.json.tmp" && mv "${CA_X}/09_routing.json.tmp" "${CA_X}/09_routing.json"
run_ca 'writeXrayRouting' >/dev/null 2>&1
assert_equals '["local-block-pass","local-block-port","local-block-ip"]|3' "$(ca_rules '"\([.routing.rules[].ruleTag | select(. != null)] | tojson)|\(.routing.rules | length)"' | jq -r .)" \
    "本机封锁（Xray）：旧版留下的同名 local-block 规则整组换成新的，不残留"
printf '%s\n' '{"routing":' >"${CA_X}/09_routing.json"
_caOut=$(run_ca 'writeXrayRouting; echo rc=$?' 2>&1)
assert_contains "${_caOut}" "rc=1" "本机封锁（Xray）：路由文件读不懂时返回 1（handleXray 随之不启动）"
assert_contains "${_caOut}" "jq 读不了 ${CA_X}/09_routing.json" "本机封锁（Xray）：点名读不懂的文件"
printf '%s\n' '{"routing":{"rules":[]}}' >"${CA_X}/09_routing.json"
printf '%s\n' '// hand-written note' '{"log":{"loglevel":"warning"}}' >"${CA_X}/00_log.json"
_caOut=$(run_ca 'writeXrayRouting; echo rc=$?' 2>&1)
assert_contains "${_caOut}" "jq 读不了 ${CA_X}/00_log.json" "本机封锁（Xray）：别的片段带注释也点名它，不赖路由文件"
assert_equals "0" "$(grep -c "jq 读不了 ${CA_X}/09_routing.json" <<<"${_caOut}")" "本机封锁（Xray）：读得懂的文件不点名"

ca_reset
printf '%s\n' '{"stats":{},"api":{"tag":"api","listen":"127.0.0.1:23456","services":["StatsService"]}}' >"${CA_X}/12_stats_api.json"
printf '%s\n' '{"route":{"rules":[{"inbound":"x","outbound":"direct"}],"final":"direct"}}' >"${CA_MERGED}"
run_ca "localBlockInject ${CA_MERGED}" >/dev/null 2>&1
assert_equals '[{"ip_is_private":true,"action":"reject"},{"ip_cidr":["0.0.0.0/8","100.100.100.200/32","::ffff:0:0/96"],"action":"reject"},{"port_range":["31111:31210"],"action":"reject"},{"port":[23456],"action":"reject"},{"inbound":"x","outbound":"direct"}]' \
    "$(jq -c '.route.rules' "${CA_MERGED}")" "本机封锁（sing-box）：私网、0.0.0.0/8 与 IPv4 映射、桥端口段、统计 API 端口排在最前"
rm -f "${CA_X}/12_stats_api.json"
printf '%s\n' '{"outbounds":[{"type":"direct","tag":"direct"}]}' >"${CA_MERGED}"
run_ca "localBlockInject ${CA_MERGED}" >/dev/null 2>&1
assert_equals "6|null" "$(jq -r '"\(.route.rules | length)|\(.route.final)"' "${CA_MERGED}")" \
    "本机封锁（sing-box）：没开拼车就没有 API 端口那条；没有 route 时默认出站就是 direct，末尾多一组解析后按 IP 拒，不设 final"

# --- 解析到内网的域名：走 direct 类出站的规则与默认出站前「没解析就解析、按 IP 拒」，解析器照抄该出站的；走代理与非路由的规则原样 ---
LB_U='{"ip_cidr":["0.0.0.0/0","::/0"],"invert":true}'
LB_IP='{"ip_is_private":true,"action":"reject"},{"ip_cidr":["0.0.0.0/8","100.100.100.200/32","::ffff:0:0/96"],"action":"reject"}'
# lb_rules MERGED_JSON → 跑 localBlockInject，打印最前三条封锁之后的规则
lb_rules() {
    ca_reset
    printf '%s\n' "$1" >"${CA_MERGED}"
    run_ca "localBlockInject ${CA_MERGED}" >/dev/null 2>&1
    jq -c '.route.rules[3:]' "${CA_MERGED}"
}
LB_SPLIT='{"domain_regex":["netflix"],"action":"resolve","server":"dnsRouting"}'
assert_equals "[${LB_SPLIT},{\"type\":\"logical\",\"mode\":\"and\",\"rules\":[${LB_U},{\"rule_set\":[\"geosite-openai\"]}],\"action\":\"resolve\",\"server\":\"local\",\"strategy\":\"ipv6_only\"},${LB_IP},{\"rule_set\":[\"geosite-openai\"],\"outbound\":\"IPv6_out\"},${LB_U%\}},\"action\":\"resolve\",\"server\":\"local\"},${LB_IP}]" \
    "$(lb_rules "{\"outbounds\":[{\"type\":\"direct\",\"tag\":\"direct\"},{\"type\":\"direct\",\"tag\":\"IPv6_out\",\"domain_resolver\":{\"server\":\"local\",\"strategy\":\"ipv6_only\"}}],
        \"route\":{\"default_domain_resolver\":\"local\",\"rules\":[${LB_SPLIT},{\"rule_set\":[\"geosite-openai\"],\"outbound\":\"IPv6_out\"}]}}")" \
    "解析后封锁：IPv6 分流规则前照抄 IPv6_out 的解析器与地址族，默认出站照抄 default_domain_resolver；DNS 分流规则原样"
LB_SRC='{"type":"logical","mode":"and","rules":[{"inbound":["chain_inbound"]},{"source_ip_cidr":["198.51.100.9"],"invert":true}],"action":"reject"}'
assert_equals "[${LB_SRC},{\"inbound\":[\"chain_acct_in_us\"],\"outbound\":\"us\"},{\"type\":\"logical\",\"mode\":\"and\",\"rules\":[${LB_U},{\"auth_user\":[\"bob-VLESS_TCP\"]}],\"action\":\"resolve\",\"server\":\"google\",\"strategy\":\"prefer_ipv4\"},${LB_IP},{\"auth_user\":[\"bob-VLESS_TCP\"],\"outbound\":\"direct\"}]" \
    "$(lb_rules "{\"outbounds\":[{\"type\":\"direct\",\"tag\":\"direct\"},{\"type\":\"shadowsocks\",\"tag\":\"us\"}],
        \"route\":{\"final\":\"us\",\"default_domain_resolver\":{\"server\":\"google\",\"strategy\":\"prefer_ipv4\"},
        \"rules\":[${LB_SRC},{\"inbound\":[\"chain_acct_in_us\"],\"outbound\":\"us\"},{\"auth_user\":[\"bob-VLESS_TCP\"],\"outbound\":\"direct\"}]}}")" \
    "解析后封锁（入口）：走链路的规则与默认出站不加（解析留给出口）；标了直连的账号前加，解析器取 default_domain_resolver 对象里的 server 与 strategy"
LB_EXIT='{"inbound":"chain_inbound","action":"sniff","timeout":"1s"},{"inbound":"chain_inbound","action":"resolve","strategy":"prefer_ipv4"}'
assert_equals "[${LB_EXIT},{\"type\":\"logical\",\"mode\":\"and\",\"rules\":[${LB_U},{\"inbound\":[\"chain_inbound\"]}],\"action\":\"resolve\",\"server\":\"google\"},${LB_IP},{\"inbound\":[\"chain_inbound\"],\"outbound\":\"direct\"},${LB_U%\}},\"action\":\"resolve\",\"server\":\"google\"},${LB_IP},{\"action\":\"route\",\"outbound\":\"direct\",\"udp_timeout\":\"1m\"}]" \
    "$(lb_rules "{\"outbounds\":[{\"type\":\"direct\",\"tag\":\"direct\"}],\"route\":{\"final\":\"direct\",\"default_domain_resolver\":\"google\",
        \"rules\":[${LB_EXIT},{\"inbound\":[\"chain_inbound\"],\"outbound\":\"direct\"},{\"action\":\"route\",\"outbound\":\"direct\",\"udp_timeout\":\"1m\"}]}}" | jq -c '.[:-3]')" \
    "解析后封锁（出口）：出口自己的 sniff / resolve 原样，直连规则前加；只剩路由选项的规则前直接用「没解析过」当条件"

# --- 本机网卡上的全局地址也封：发往它们的连接经 lo 送达、绕过 INPUT 防火墙。行的形状照 ip -o addr 的原样 ---
ca_reset
CA_ADDRS=$'2: eth0    inet 203.0.113.5/24 brd 203.0.113.255 scope global eth0\\       valid_lft forever preferred_lft forever\n2: eth0    inet6 2001:db8::5/64 scope global \\       valid_lft forever preferred_lft forever'
run_ca 'writeXrayRouting' >/dev/null 2>&1
assert_equals '["2001:db8::5","203.0.113.5"]' "$(ca_rules '.routing.rules[] | select(.ruleTag == "local-block-ip") | .ip[-2:]')" "本机地址（Xray）：v4、v6 去掉前缀长度后并进 IP 清单"
assert_equals "true" "$(ca_rules '.routing.rules[] | select(.ruleTag == "local-block-ip") | .ip | index("127.0.0.0/8") != null')" "本机地址（Xray）：原来的回环与私网照封"
CA_ADDRS='2: eth0    inet 203.0.113.9/24 scope global eth0'
run_ca 'writeXrayRouting' >/dev/null 2>&1
assert_equals "true|false|1" "$(ca_rules '[.routing.rules[] | select(.ruleTag == "local-block-ip")] | "\(.[0].ip | index("203.0.113.9") != null)|\(.[0].ip | index("203.0.113.5") != null)|\(length)"' | jq -r .)" \
    "本机地址（Xray）：地址换了，下次启动整组换成新的，不留旧的"
CA_ADDRS='2: eth0    inet 203.0.113.5/24 scope global eth0'
printf '%s\n' '{"route":{"rules":[]}}' >"${CA_MERGED}"
run_ca "localBlockInject ${CA_MERGED}" >/dev/null 2>&1
assert_equals '["0.0.0.0/8","100.100.100.200/32","::ffff:0:0/96","203.0.113.5"]' "$(jq -c '.route.rules[1].ip_cidr' "${CA_MERGED}")" "本机地址（sing-box）：并进 ip_cidr"
CA_ADDRS=

# --- 屏蔽大陆网站：开关文件在时，两个内核紧跟本机封锁拒绝清单加补充名单里的域名与客户端直接给的大陆 IP；Google 的大陆域名照后面的规则走 ---
CA_MAINLAND="${CA_ROOT}/mainland_block"
CA_LIST="${CA_ROOT}/mainland_block_list.json"
CA_LIST_FIXTURE="${MOCK_ROOT}/mainland_list_fixture.json"
printf '%s\n' '{"version":1,"rules":[{"domain":["full.example.cn"],"domain_suffix":["qq.com","cn"],"domain_keyword":["kw"],"domain_regex":["^r\\.example$"]}]}' >"${CA_LIST_FIXTURE}"
CA_EXTRA_COUNT=$(env PROXY_AGENT_DIR=/x bash -c 'source lib/constants.sh; jq length <<<"${MAINLAND_BLOCK_EXTRA}"')
ca_reset
printf '%s\n' '{"outbounds":[]}' >"${CA_X}/z_direct_outbound.json"
: >"${CA_MAINLAND}"
cp "${CA_LIST_FIXTURE}" "${CA_LIST}"
run_ca 'writeXrayRouting' >/dev/null 2>&1
assert_equals '["local-block-port","local-block-ip",null,"local-block-mainland","local-block-mainland-ip",null]' "$(ca_rules '[.routing.rules[].ruleTag]')" \
    "屏蔽大陆（Xray，没接链式）：紧跟本机封锁，排在默认规则之前"
assert_equals 'true|z_direct_outbound|["geoip:cn"]|local_block|local_block' \
    "$(ca_rules '.routing.rules as $r | "\($r[2].domain | index("domain:googleapis.cn") != null)|\($r[2].outboundTag)|\($r[4].ip | tojson)|\($r[3].outboundTag)|\($r[4].outboundTag)"' | jq -r .)" \
    "屏蔽大陆（Xray）：Google 的 .cn 域名照默认规则走直连，其余大陆域名与 IP 进黑洞"
assert_equals "[\"domain:qq.com\",\"domain:cn\",\"full:full.example.cn\",\"keyword:kw\",\"regexp:^r\\\\.example\$\"]|$((5 + CA_EXTRA_COUNT))|true" \
    "$(ca_rules '.routing.rules[3].domain | "\(.[0:5] | tojson)|\(length)|\(index("domain:steamchina.com") != null)"' | jq -r .)" \
    "屏蔽大陆（Xray）：域名是清单按类型换成 Xray 的写法（后缀、完整、关键字、正则），后面接补充名单"
ca_single '{"accounts": {"bob": "chain_1"}}'
run_ca 'writeXrayRouting' >/dev/null 2>&1
assert_equals '[["chain_proxy_chain_1",true,true],["chain_proxy",false,true],["local_block",false,false],["local_block",false,false],["chain_proxy_chain_1",true,false],["chain_proxy",false,false]]' \
    "$(ca_rules '[.routing.rules[2:][] | [.outboundTag, has("user"), ((.domain // []) | index("domain:google.cn") != null)]]')" \
    "屏蔽大陆（Xray，接了链式）：按账号与兜底的规则各复制一份、只认放行的域名，排在屏蔽之前；原规则照旧跟在后面"
rm -f "${CA_LIST}"
_out=$(run_ca 'writeXrayRouting; echo rc=$?' 2>&1)
assert_equals "rc=0|${CA_EXTRA_COUNT}|domain:steamchina.com" \
    "$(grep -o 'rc=[0-9]' <<<"${_out}")|$(ca_rules '.routing.rules[] | select(.ruleTag == "local-block-mainland") | "\(.domain | length)|\(.domain[0])"' | jq -r .)" \
    "屏蔽大陆（Xray，清单还没取到）：照常生成，只拦补充名单，不让 Xray 起不来"
assert_contains "${_out}" "清单还没取到" "屏蔽大陆（Xray，清单还没取到）：说一声"
rm -f "${CA_MAINLAND}"
run_ca 'writeXrayRouting' >/dev/null 2>&1
assert_equals '["local-block-port","local-block-ip",null,null]' "$(ca_rules '[.routing.rules[].ruleTag]')" "屏蔽大陆（Xray）：关掉后屏蔽与复制的规则都不留"

ca_reset
: >"${CA_MAINLAND}"
cp "${CA_LIST_FIXTURE}" "${CA_LIST}"
run_ca "mainlandBlockSync ${CA_F}/" >/dev/null 2>&1
assert_equals "[\"mainland-site:local\",\"mainland-extra:inline\",\"geoip-cn:remote\"]|source|${CA_LIST}|${CA_EXTRA_COUNT}|rule_set_http|https://raw.githubusercontent.com/MetaCubeX/meta-rules-dat/sing/geo/geoip/cn.srs|true|${CA_ROOT}/sing-box/conf/cache.db" \
    "$(jq -r '.route.rule_set as $s | "\([$s[] | "\(.tag):\(.type)"] | tojson)|\($s[0].format)|\($s[0].path)|\($s[1].rules[0].domain_suffix | length)|\($s[2].http_client)|\($s[2].url)|\(.experimental.cache_file.enabled)|\(.experimental.cache_file.path)"' "${CA_F}/mainland_block.json")" \
    "屏蔽大陆（sing-box）：清单是本地规则集、补充名单内联、大陆 IP 是远程规则集（与链式规则同一形状，带 cache_file）"
_caInode=$(ls -i "${CA_F}/mainland_block.json" | awk '{print $1}')
run_ca "mainlandBlockSync ${CA_F}/" >/dev/null 2>&1
assert_equals "${_caInode}" "$(ls -i "${CA_F}/mainland_block.json" | awk '{print $1}')" "屏蔽大陆（sing-box）：片段没变就不重写"
rm -f "${CA_LIST}"
_out=$(run_ca "mainlandBlockSync ${CA_F}/; echo rc=\$?" 2>&1)
assert_equals 'rc=0|["mainland-extra","geoip-cn"]' "$(grep -o 'rc=[0-9]' <<<"${_out}")|$(jq -c '[.route.rule_set[].tag]' "${CA_F}/mainland_block.json")" \
    "屏蔽大陆（sing-box，清单还没取到）：不写指向不存在文件的本地规则集（sing-box 会整个起不来），只留补充名单与大陆 IP"
assert_contains "${_out}" "清单还没取到" "屏蔽大陆（sing-box，清单还没取到）：说一声"
rm -f "${CA_MAINLAND}"
run_ca "mainlandBlockSync ${CA_F}/" >/dev/null 2>&1
assert_equals "gone" "$([[ -e "${CA_F}/mainland_block.json" ]] && echo kept || echo gone)" "屏蔽大陆（sing-box）：关掉后片段删掉"

CA_MAINLAND_MERGED='{"route":{"rule_set":[{"tag":"geoip-cn","url":"a"},{"tag":"mainland-site","type":"local"},{"tag":"mainland-extra","type":"inline"},{"tag":"geosite-x","url":"b"},{"tag":"geoip-cn","url":"a"}],"rules":[{"inbound":"x","outbound":"direct"}]}}'
printf '%s\n' "${CA_MAINLAND_MERGED}" >"${CA_MERGED}"
run_ca "mainlandBlockInject ${CA_MERGED}" >/dev/null 2>&1
assert_equals "$(jq -c . <<<"${CA_MAINLAND_MERGED}")" "$(jq -c . "${CA_MERGED}")" "屏蔽大陆（sing-box，关着）：合并结果不动"
: >"${CA_MAINLAND}"
run_ca "mainlandBlockInject ${CA_MERGED}; localBlockInject ${CA_MERGED}" >/dev/null 2>&1
assert_equals 'true|["mainland-extra","mainland-site"]|true|true|{"rule_set":["geoip-cn"],"action":"reject"}|{"inbound":"x","outbound":"direct"}|["geoip-cn","geosite-x","mainland-extra","mainland-site"]' \
    "$(jq -c '.route.rules as $r | "\($r[0].ip_is_private)|\($r[3].rules[0].rule_set | tojson)|\($r[3].rules[1].invert)|\($r[3].rules[1].domain_suffix | index("googleapis.cn") != null)|\($r[4] | tojson)|\($r[5] | tojson)|\([.route.rule_set[].tag] | tojson)"' "${CA_MERGED}" | jq -r .)" \
    "屏蔽大陆（sing-box）：本机封锁之后拒绝清单与补充名单里的域名（放行 Google 的 .cn）与字面 IP，原规则跟在后面；两份同名规则集定义只留一份"
printf '%s\n' '{"route":{"rule_set":[{"tag":"mainland-extra","type":"inline"},{"tag":"geoip-cn","url":"a"}],"rules":[]}}' >"${CA_MERGED}"
run_ca "mainlandBlockInject ${CA_MERGED}" >/dev/null 2>&1
assert_equals '["mainland-extra"]' "$(jq -c '.route.rules[0].rules[0].rule_set' "${CA_MERGED}")" "屏蔽大陆（sing-box，清单还没取到）：只引用片段里有的规则集"
_caMerge=$(sed -n '/^singBoxMergeConfig() {/,/^}/p' install.sh)
assert_equals "yes|yes" "$(awk '/mainlandBlockSync/ {s = NR} /normalizeSingBoxRuleSetHttpClient/ {n = NR} /mainlandBlockInject/ {m = NR} /localBlockInject/ {l = NR} END {print (s && s < n ? "yes" : "no") "|" (m && m < l ? "yes" : "no")}' <<<"${_caMerge}")" \
    "屏蔽大陆（合并）：片段在 http_client 改写之前落；规则在本机封锁之前注入（本机封锁插到最前，所以排第一）"

# 取清单：v2fly 发布的纯文本版，只认 cn 那一段，属性去掉、按类型分组；sha256、条数、条目类型有一样不对就不换
CA_WGET_DIR="${MOCK_ROOT}/mainland_wget"
mkdir -p "${CA_WGET_DIR}"
_caWget='wget() { local o u; while [[ $# -gt 0 ]]; do case $1 in -O) o=$2; shift 2 ;; -*) shift ;; *) u=$1; shift ;; esac; done
    [[ -f "${CA_WGET_DIR}/${u##*/}" ]] || return 8; cp "${CA_WGET_DIR}/${u##*/}" "$o"; }'
# ca_yml CN_LENGTH RULE... → 前后各夹一段别的清单（一段名字以 cn 开头）的发布文件，带对得上的 .sha256sum
ca_yml() {
    local len=$1 f="${CA_WGET_DIR}/dlc.dat_plain.yml"
    shift
    {
        printf '%s\n' 'lists:' '  - name: "geolocation-cn"' '    length: 1' '    rules:' '      - "domain:before.example"' '  - name: "cn"' "    length: ${len}" '    rules:'
        printf '      - %s\n' "$@"
        printf '%s\n' '  - name: "cn-later"' '    length: 1' '    rules:' '      - "domain:after.example"'
    } >"${f}"
    printf '%s  dlc.dat_plain.yml\n' "$( (sha256sum "${f}" 2>/dev/null || shasum -a 256 "${f}") | awk '{print $1}')" >"${f}.sha256sum"
}
ca_fetch() { CA_WGET_DIR="${CA_WGET_DIR}" run_ca "${_caWget}"$'\n''mainlandListFetch; echo rc=$?' 2>&1; }
ca_left() { find "${CA_ROOT}" -maxdepth 1 -name 'mainland-list.*' | wc -l | tr -d ' '; }
ca_reset
ca_yml 5 '"domain:qq.com"' '"domain:4008-517-517.cn:@cn"' '"full:ntp.aliyun.com:@ads,@telemetry"' '"keyword:kw"' '"regexp:^.+-mihayo\\.akamaized\\.net$:@cn"'
_out=$(ca_fetch)
assert_equals 'rc=0|{"version":1,"rules":[{"domain":["ntp.aliyun.com"],"domain_suffix":["qq.com","4008-517-517.cn"],"domain_keyword":["kw"],"domain_regex":["^.+-mihayo\\.akamaized\\.net$"]}]}|0' \
    "$(grep -o 'rc=[0-9]' <<<"${_out}")|$(jq -c . "${CA_LIST}")|$(ca_left)" \
    "取清单：只取 cn 那一段，属性去掉，按类型分进 sing-box 的四个字段，正则的转义还原；不留暂存目录"
printf '%s\n' '{"old":true}' >"${CA_LIST}"
ca_yml 6 '"domain:qq.com"' '"domain:a.cn"' '"full:b.example"' '"keyword:kw"' '"regexp:^r$"'
_out=$(ca_fetch)
assert_equals 'rc=1|{"old":true}|0' "$(grep -o 'rc=[0-9]' <<<"${_out}")|$(jq -c . "${CA_LIST}")|$(ca_left)" "取清单（条数与 length 对不上）：不换，不留暂存目录"
assert_contains "${_out}" "格式认不出来" "取清单（条数对不上）：说明原因"
ca_yml 2 '"domain:qq.com"' '"dotless:abc"'
_out=$(ca_fetch)
assert_equals 'rc=1|{"old":true}' "$(grep -o 'rc=[0-9]' <<<"${_out}")|$(jq -c . "${CA_LIST}")" "取清单（有不认识的条目类型）：不换"
ca_yml 1 '"domain:qq.com"'
sed -i.orig 's/name: "cn"$/name: "cn-renamed"/' "${CA_WGET_DIR}/dlc.dat_plain.yml"
printf '%s  dlc.dat_plain.yml\n' "$( (sha256sum "${CA_WGET_DIR}/dlc.dat_plain.yml" 2>/dev/null || shasum -a 256 "${CA_WGET_DIR}/dlc.dat_plain.yml") | awk '{print $1}')" >"${CA_WGET_DIR}/dlc.dat_plain.yml.sha256sum"
_out=$(ca_fetch)
assert_equals 'rc=1|{"old":true}' "$(grep -o 'rc=[0-9]' <<<"${_out}")|$(jq -c . "${CA_LIST}")" "取清单（发布里没有 cn 这一段）：不换"
ca_yml 1 '"domain:qq.com"'
printf '%064d  dlc.dat_plain.yml\n' 0 >"${CA_WGET_DIR}/dlc.dat_plain.yml.sha256sum"
_out=$(ca_fetch)
assert_equals 'rc=1|{"old":true}|0' "$(grep -o 'rc=[0-9]' <<<"${_out}")|$(jq -c . "${CA_LIST}")|$(ca_left)" "取清单（sha256 对不上）：不换，不留暂存目录"
assert_contains "${_out}" "校验不过" "取清单（sha256 对不上）：说明原因"
rm -f "${CA_WGET_DIR}/dlc.dat_plain.yml.sha256sum"
_out=$(ca_fetch)
assert_equals 'rc=1|{"old":true}|0' "$(grep -o 'rc=[0-9]' <<<"${_out}")|$(jq -c . "${CA_LIST}")|$(ca_left)" "取清单（取不到 .sha256sum）：不换，不留暂存目录"
assert_equals "yes|no" "$(grep -q '校验不过' <<<"${_out}" && echo yes || echo no)|$(grep -q '下载大陆清单失败' <<<"${_out}" && echo yes || echo no)" \
    "取清单（取不到 .sha256sum）：按校验不过报，不把下载成了的清单地址报成失败"
rm -f "${CA_WGET_DIR}/dlc.dat_plain.yml"
_out=$(ca_fetch)
assert_equals 'rc=1|{"old":true}|0' "$(grep -o 'rc=[0-9]' <<<"${_out}")|$(jq -c . "${CA_LIST}")|$(ca_left)" "取清单（下载失败）：不换，不留暂存目录"
assert_contains "${_out}" "下载大陆清单失败" "取清单（下载失败）：说明原因"

# 开着屏蔽、清单第一次落地：清掉两个内核的启动版本标记，进菜单时才会问要不要重启；已有清单、或开关正在打开（还没写开关）时不动
ca_reset
mkdir -p "${CA_ROOT}/sing-box"
ca_marks() { printf 1.0 | tee "${CA_ROOT}/xray/started_version" >"${CA_ROOT}/sing-box/started_version"; }
ca_marks_left() { find "${CA_ROOT}/xray" "${CA_ROOT}/sing-box" -maxdepth 1 -name started_version | wc -l | tr -d ' '; }
ca_yml 1 '"domain:qq.com"'
ca_marks
ca_fetch >/dev/null
_caMarks=$(ca_marks_left)
rm -f "${CA_LIST}"
: >"${CA_MAINLAND}"
ca_fetch >/dev/null
_caMarks+="|$(ca_marks_left)"
ca_marks
ca_fetch >/dev/null
assert_equals "2|0|2" "${_caMarks}|$(ca_marks_left)" "取清单：开着屏蔽时第一次落地才清掉两个启动版本标记（正在打开、已有清单都不动）"

# 每天换清单的定时任务：开上加一行、重复加不叠、关掉撤掉，别的行不动
ca_reset
_caCron='crontab() { case "$1" in -l) cat "${PROXY_AGENT_DIR}/table" 2>/dev/null ;; -) cat >"${PROXY_AGENT_DIR}/table" ;; esac; }'
printf '%s\n' "0 0 * * * /usr/local/bin/backup.sh" >"${CA_ROOT}/table"
run_ca "${_caCron}; mainlandCronSet on; mainlandCronSet on" >/dev/null 2>&1
assert_equals "0 0 * * * /usr/local/bin/backup.sh|20 1 * * * PROXY_AGENT_DIR=${CA_ROOT} /bin/bash ${CA_ROOT}/install.sh UpdateMainland >> ${CA_ROOT}/crontab_tls.log 2>&1" \
    "$(paste -sd '|' - <"${CA_ROOT}/table")" "定时任务：每天 01:20，带安装根前缀，加两次只有一行，原有的行保留"
run_ca "${_caCron}; mainlandCronSet off" >/dev/null 2>&1
assert_equals "0 0 * * * /usr/local/bin/backup.sh" "$(cat "${CA_ROOT}/table")" "定时任务：关掉后撤掉自己的行"
_caOther="20 1 * * * PROXY_AGENT_DIR=/mnt${CA_ROOT} /bin/bash /mnt${CA_ROOT}/install.sh UpdateMainland >> /mnt${CA_ROOT}/crontab_tls.log 2>&1"
printf '%s\n' "${_caOther}" >"${CA_ROOT}/table"
: >"${CA_MAINLAND}"
: >"${CA_LIST}"
run_ca "${_caCron}; mainlandBlockRecover" >/dev/null 2>&1
_caOwn=$(grep -c " ${CA_ROOT}/install.sh UpdateMainland" "${CA_ROOT}/table")
run_ca "${_caCron}; mainlandCronSet off" >/dev/null 2>&1
assert_equals "1|${_caOther}" "${_caOwn}|$(cat "${CA_ROOT}/table")" "定时任务：路径以本安装根结尾的另一个根的任务不算自己的，进菜单照样补上自己的，撤的时候不动它"
_caCases=$(sed -n '/^case "\${1:-}" in$/,/^esac$/p' install.sh | grep -E '^    ("" \| )?doctor \|')
for _name in $(grep -oE 'install\.sh [A-Z][A-Za-z]+ >>' install.sh | awk '{print $2}' | sort -u); do
    assert_equals "2" "$(grep -cw "${_name}" <<<"${_caCases}")" "定时任务 ${_name}：在参数白名单与 SELinux 放行两处都列着"
done

# 进菜单时补齐：开着屏蔽时缺定时任务就加，缺清单（开关是只用 geo 规则集的版本开的）就取；取不到照常进菜单
_caRecover='mainlandListFetch() { echo list >>"${CA_CALLS}"; [[ -z "${CA_LIST_FAIL:-}" ]] || return 1; : >"${MAINLAND_BLOCK_LIST}"; }
    mainlandCronSet() { echo "cron $1" >>"${CA_CALLS}"; }; crontabHas() { [[ -n "${CA_HAS_CRON:-}" ]]; }'
ca_reset
: >"${CA_MAINLAND}"
_out=$(CA_LIST_FAIL=1 run_ca "${_caRecover}; mainlandBlockRecover; echo rc=\$?" 2>&1)
assert_equals "rc=0|cron on list" "$(grep -o 'rc=[0-9]' <<<"${_out}")|$(paste -sd ' ' - <"${CA_CALLS}")" "进菜单补齐（取不到清单）：照样加上定时任务，照常进菜单"
: >"${CA_CALLS}"
_out=$(CA_HAS_CRON=1 run_ca "${_caRecover}; mainlandBlockRecover; echo rc=\$?" 2>&1)
assert_equals "rc=0|list" "$(grep -o 'rc=[0-9]' <<<"${_out}")|$(paste -sd ' ' - <"${CA_CALLS}")" "进菜单补齐：定时任务在，只取清单"
assert_contains "${_out}" "重启内核后用上" "进菜单补齐：说明重启内核后用上"
: >"${CA_CALLS}"
CA_HAS_CRON=1 run_ca "${_caRecover}; mainlandBlockRecover" >/dev/null 2>&1
assert_equals "" "$(cat "${CA_CALLS}")" "进菜单补齐：清单与定时任务都在，不动"
_out=$(run_ca "${_caRecover}; mainlandBlockRecover" 2>&1)
assert_equals "cron on|" "$(paste -sd ' ' - <"${CA_CALLS}")|${_out}" "进菜单补齐：有清单没定时任务（手动取过清单），只悄悄补上定时任务"
: >"${CA_CALLS}"
rm -f "${CA_MAINLAND}" "${CA_LIST}"
run_ca "${_caRecover}; mainlandBlockRecover" >/dev/null 2>&1
assert_equals "" "$(cat "${CA_CALLS}")" "进菜单补齐：开关关着不动"

# 开关：取到清单、查得到规则集、两边配置都过了才重载，生效后加上定时任务；没生效就改回原样
ca_reset
_caSave='readInstallType() { coreKind="${CA_CORE-1}"; }; singBoxWanted() { [[ -n "${CA_SB:-}" ]]; }; sidecarReloadGuard() { :; }
    geoFilesRefresh() { echo "geo $1" >>"${CA_CALLS}"; [[ -z "${CA_GEO_FAIL:-}" ]]; }; crontabHas() { [[ -n "${CA_GEO_CRON:-}" ]]; }
    mainlandCronSet() { echo "cron $1" >>"${CA_CALLS}"; }
    mainlandListFetch() { echo list >>"${CA_CALLS}"; [[ -z "${CA_LIST_FAIL:-}" ]] || return 1; cp "'"${CA_LIST_FIXTURE}"'" "${MAINLAND_BLOCK_LIST}"; }'
_out=$(run_ca "${_caSave}; mainlandBlockSave on; echo rc=\$?" 2>&1)
assert_equals "rc=0|on|list geo ${CA_ROOT}/xray/ reloadCore cron on" "$(grep -o 'rc=[0-9]' <<<"${_out}")|$([[ -f "${CA_MAINLAND}" ]] && echo on || echo off)|$(paste -sd ' ' - <"${CA_CALLS}")" \
    "开关（Xray 机）：先取清单、把 geo 文件换成最新版（老机器上是装机时下的旧库），再开上、重载一次，最后加上每天换清单的定时任务"
assert_contains "${_out}" "规则模式" "开关：开上后提醒成员用规则模式"
assert_contains "${_out}" "16 → 1 → 8" "开关（Xray 机、没开 geo 每日更新）：说明 Xray 要等重启才用上新清单、到哪开每日更新"
assert_equals 'true' "$(ca_rules '.routing.rules[] | select(.ruleTag == "local-block-mainland") | .domain | index("domain:qq.com") != null')" "开关：重载前 Xray 路由已按新取的清单重写"
: >"${CA_CALLS}"
_out=$(run_ca "${_caSave}; mainlandBlockSave off; echo rc=\$?" 2>&1)
assert_equals "rc=0|off|reloadCore cron off" "$(grep -o 'rc=[0-9]' <<<"${_out}")|$([[ -f "${CA_MAINLAND}" ]] && echo on || echo off)|$(paste -sd ' ' - <"${CA_CALLS}")" \
    "开关：关掉、重载一次、撤掉定时任务，不重新取清单"
: >"${CA_CALLS}"
_out=$(CA_LIST_FAIL=1 run_ca "${_caSave}; mainlandBlockSave on; echo rc=\$?" 2>&1)
assert_equals "rc=1|off|list" "$(grep -o 'rc=[0-9]' <<<"${_out}")|$([[ -f "${CA_MAINLAND}" ]] && echo on || echo off)|$(paste -sd ' ' - <"${CA_CALLS}")" \
    "开关（清单取不到）：不开、不换 geo、不重载、不加定时任务"
assert_contains "${_out}" "没有开" "开关（清单取不到）：说明没开"
cat >"${CA_ROOT}/xray/xray" <<'EOF'
#!/usr/bin/env bash
case "$1 $2" in
    "help run") echo "  -test" ;;
    "run -test") echo xraytest >>"${CA_CALLS}"
        if [[ "${XRAY_TEST_FAIL}" == once && "$(grep -c xraytest "${CA_CALLS}")" == 1 ]]; then echo "failed to parse regexp in domain rule"; exit 1; fi ;;
esac
EOF
chmod +x "${CA_ROOT}/xray/xray"
: >"${CA_CALLS}"
_out=$(XRAY_TEST_FAIL=once run_ca "${_caSave}; mainlandBlockSave on; echo rc=\$?" 2>&1)
assert_equals "rc=1|off|list geo ${CA_ROOT}/xray/ xraytest xraytest reloadCore|0" "$(grep -o 'rc=[0-9]' <<<"${_out}")|$([[ -f "${CA_MAINLAND}" ]] && echo on || echo off)|$(paste -sd ' ' - <"${CA_CALLS}")|$(ca_rules '[.routing.rules[] | select(.ruleTag == "local-block-mainland")] | length')" \
    "开关（Xray -test 不过）：坏配置不重载，开关与路由改回原样、过了 -test 再重载，不加定时任务"
assert_contains "${_out}" "failed to parse regexp in domain rule" "开关（Xray -test 不过）：打出 -test 的原因"
assert_contains "${_out}" "改回原样" "开关（Xray -test 不过）：说明没生效"
: >"${CA_ROOT}/xray/xray"
: >"${CA_CALLS}"
_out=$(CA_SB=1 CA_HTTP=404 run_ca "${_caSave}; mainlandBlockSave on; echo rc=\$?" 2>&1)
assert_equals "rc=1|off|0|1" "$(grep -o 'rc=[0-9]' <<<"${_out}")|$([[ -f "${CA_MAINLAND}" ]] && echo on || echo off)|$(grep -c -e '^list' -e '^geo ' -e merge -e reloadCore "${CA_CALLS}")|$(grep -c '^curl.*geoip/cn\.srs' "${CA_CALLS}")" \
    "开关（sing-box 要跑、大陆 IP 规则集取不到）：只查 geoip-cn 一个远程规则集，不开、不取清单不下 geo、不合并不重载"
: >"${CA_CALLS}"
_out=$(CA_SB=1 run_ca "${_caSave}; mainlandBlockSave on; echo rc=\$?" 2>&1)
assert_equals "rc=0|on|list geo ${CA_ROOT}/xray/ merge reloadCore cron on" "$(grep -o 'rc=[0-9]' <<<"${_out}")|$([[ -f "${CA_MAINLAND}" ]] && echo on || echo off)|$(grep -v '^curl' "${CA_CALLS}" | paste -sd ' ' -)" \
    "开关（Xray 机、旁挂 sing-box 要跑）：查过 geoip-cn、取过清单、换过 geo、合并过了才重载"
rm -f "${CA_MAINLAND}"
: >"${CA_CALLS}"
_out=$(CA_CORE=2 CA_SB=1 run_ca "${_caSave}; mainlandBlockSave on; echo rc=\$?" 2>&1)
assert_equals "rc=0|on|list merge reloadCore cron on" "$(grep -o 'rc=[0-9]' <<<"${_out}")|$([[ -f "${CA_MAINLAND}" ]] && echo on || echo off)|$(grep -v '^curl' "${CA_CALLS}" | paste -sd ' ' -)" \
    "开关（sing-box 内核）：没有 Xray，不动 geo 文件"
assert_equals "no" "$(grep -q '16 → 1 → 8' <<<"${_out}" && echo yes || echo no)" "开关（sing-box 内核）：不提 geo 每日更新"
rm -f "${CA_MAINLAND}"
_out=$(CA_GEO_CRON=1 run_ca "${_caSave}; mainlandBlockSave on; echo rc=\$?" 2>&1)
assert_equals "rc=0|no" "$(grep -o 'rc=[0-9]' <<<"${_out}")|$(grep -q '16 → 1 → 8' <<<"${_out}" && echo yes || echo no)" "开关（Xray 机、geo 每日更新已开）：不再提"
rm -f "${CA_MAINLAND}"
: >"${CA_CALLS}"
_out=$(CA_GEO_FAIL=1 run_ca "${_caSave}; mainlandBlockSave on; echo rc=\$?" 2>&1)
assert_equals "rc=1|off|list geo ${CA_ROOT}/xray/" "$(grep -o 'rc=[0-9]' <<<"${_out}")|$([[ -f "${CA_MAINLAND}" ]] && echo on || echo off)|$(paste -sd ' ' - <"${CA_CALLS}")" \
    "开关（Xray 机、geo 文件没换成）：不开、不重写路由不重载"
assert_contains "${_out}" "没能换成 MetaCubeX" "开关（geo 文件没换成）：说明没开"
rm -f "${CA_MAINLAND}"
: >"${CA_CALLS}"
_out=$(run_ca "${_caSave}; reloadCore() { echo reloadCore >>\"\${CA_CALLS}\"; [[ ! -f \"\${MAINLAND_BLOCK_FILE}\" ]] || exit 1; }; mainlandBlockSave on; echo rc=\$?" 2>&1)
assert_equals "rc=1|off|list geo ${CA_ROOT}/xray/ reloadCore reloadCore" "$(grep -o 'rc=[0-9]' <<<"${_out}")|$([[ -f "${CA_MAINLAND}" ]] && echo on || echo off)|$(paste -sd ' ' - <"${CA_CALLS}")" \
    "开关（新配置下内核起不来，比如 sing-box 首次下载规则集失败）：重载的 exit 不越过回滚，开关改回原样再重载一次"
rm -f "${CA_MAINLAND}"
_out=$(CA_CORE= run_ca "${_caSave}; mainlandBlockSave on; echo rc=\$?" 2>&1)
assert_equals "rc=1|off" "$(grep -o 'rc=[0-9]' <<<"${_out}")|$([[ -f "${CA_MAINLAND}" ]] && echo on || echo off)" "开关（没装内核）：不开"

# 菜单与开拼车时的询问：回车即开，关要答 y；读不到输入、不在终端上、已经开着都不动
_caAsk='mainlandBlockSave() { echo "save $1" >>"${CA_CALLS}"; }'
: >"${CA_CALLS}"
printf '\n' | run_ca "${_caAsk}; mainlandBlockMenu" >/dev/null 2>&1
run_ca "${_caAsk}; mainlandBlockMenu" >/dev/null 2>&1 </dev/null
: >"${CA_MAINLAND}"
printf '\n' | run_ca "${_caAsk}; mainlandBlockMenu" >/dev/null 2>&1
printf 'y\n' | run_ca "${_caAsk}; mainlandBlockMenu" >/dev/null 2>&1
assert_equals "save on|save off" "$(paste -sd '|' - <"${CA_CALLS}")" "菜单：关着时回车即开、读不到输入不开；开着时回车不关、答 y 才关"
: >"${CA_CALLS}"
printf '\n' | run_ca "${_caAsk}; stdinIsTty() { return 0; }; mainlandBlockOffer" >/dev/null 2>&1
rm -f "${CA_MAINLAND}"
printf '\n' | run_ca "${_caAsk}; stdinIsTty() { return 1; }; mainlandBlockOffer" >/dev/null 2>&1
_out=$(printf '\n' | run_ca "${_caAsk}; stdinIsTty() { return 0; }; mainlandBlockOffer; echo rc=\$?" 2>&1)
assert_equals "save on|rc=0" "$(paste -sd '|' - <"${CA_CALLS}")|$(grep -o 'rc=[0-9]' <<<"${_out}")" "开拼车时的询问：已经开着、不在终端上都不问；终端上回车即开"
assert_contains "${_out}" "实名账号" "开拼车时的询问：说清为什么建议开"

# --- 卸载链式：Xray 重启时按「没接链式」重新生成路由。默认规则只在直连出站还在时才写：规则指向不存在的出站，Xray 会直接断连接 ---
run_remove_nobak() {
    ca_reset
    printf '%s\n' '{"role":"entry","chains":[],"has_xray":true}' >"${CA_MULTI}"
    printf '%s\n' '{"outbounds":[]}' >"${CA_X}/chain_outbound.json"
    [[ "$1" == direct ]] && printf '%s\n' '{"outbounds":[]}' >"${CA_X}/z_direct_outbound.json"
    printf 'y\n' | run_ca "${_caRemove}"$'\n''handleXray() { [[ "$1" != start ]] || writeXrayRouting; }; removeChainProxy' >/dev/null 2>&1
    ca_chain_rules '[.routing.rules[].outboundTag]' 2>&1
}
assert_equals '["z_direct_outbound"]' "$(run_remove_nobak direct)" "卸载链式：链式规则撤掉，直连出站在时默认规则指向它"
assert_equals '[]' "$(run_remove_nobak)" "卸载链式（直连出站被旧的全局模式删了）：不写指向它的规则"

# --- 出口节点给自己加了出口：出口表的菜单里留一项进出口节点自己的设置，状态两样都显示 ---
_caAdv=$(sed -n '/^chainProxyAdvanced() {/,/^}/p;/^multiChainAdvancedMenu() {/,/^}/p;/^showChainStatus() {/,/^}/p' install.sh)
ca_reset
ca_multi '{}'
_out=$(printf '9\n' | run_ca "${_caAdv}"$'\n''chainProxyAdvanced' 2>&1)
assert_equals "0" "$(grep -c '出口节点设置' <<<"${_out}")" "高级设置（只有出口表）：没有出口节点那一项"
printf '%s\n' '{"role":"exit","ip":"198.51.100.8","port":5000}' >"${CA_EXIT}"
_out=$(printf '6\n9\n' | run_ca "${_caAdv}"$'\n''chainProxyAdvanced' 2>&1)
assert_contains "${_out}" "6.出口节点设置" "高级设置（出口节点有自己的出口表）：多一项出口节点设置"
assert_contains "${_out}" "1.显示配置码" "高级设置（出口节点有自己的出口表）：选 6 进得到配置码、密钥、端口那一层"
_out=$(run_ca "${_caAdv}"$'\n''showMultiChainStatus() { echo MULTI-STATUS; }; showExistingChainCode() { echo EXIT-CODE; }; singBoxDaemonRunning() { return 0; }; showChainStatus' 2>&1)
assert_equals "MULTI-STATUS|1|EXIT-CODE" "$(grep -o 'MULTI-STATUS' <<<"${_out}")|$(grep -c '监听端口: 5000' <<<"${_out}")|$(grep -o 'EXIT-CODE' <<<"${_out}")" \
    "查看状态（出口节点有自己的出口表）：出口表之后接着显示出口节点的端口与配置码"
rm -f "${CA_EXIT}"
_out=$(run_ca "${_caAdv}"$'\n''showMultiChainStatus() { echo MULTI-STATUS; }; showExistingChainCode() { echo EXIT-CODE; }; showChainStatus' 2>&1)
assert_equals "MULTI-STATUS|0" "$(grep -o 'MULTI-STATUS' <<<"${_out}")|$(grep -c 'EXIT-CODE' <<<"${_out}")" "查看状态（只有出口表）：只显示出口表"

# --- 旧版入口配置转不过来的机器：只剩 chain_entry_info.json 也能走卸载清掉 ---
ca_reset
printf '%s\n' '{"role":"entry","mode":"external_single","external_node_id":"gone"}' >"${CA_ENTRY}"
printf '%s\n' '{"outbounds":[]}' >"${CA_F}/chain_outbound.json"
_out=$(printf 'y\n' | run_ca "${_caRemove}"$'\n''handleXray() { :; }; removeChainProxy' 2>&1)
assert_contains "${_out}" "旧版本留下的入口配置" "卸载（只剩旧版入口状态）：认得出来"
assert_equals "gone gone" "$([[ -e "${CA_ENTRY}" ]] && echo kept || echo gone) $([[ -e "${CA_F}/chain_outbound.json" ]] && echo kept || echo gone)" "卸载（只剩旧版入口状态）：旧状态与旧出站片段都删掉"

# --- 没接链式的 Xray 路由：只有默认规则，手改的与旧分流工具的规则都不留 ---
ca_reset
printf '%s\n' '{"outbounds":[]}' | tee "${CA_X}/z_direct_outbound.json" "${CA_X}/wireguard_out_IPv4.json" >/dev/null
printf '%s\n' '{"routing":{"rules":[{"type":"field","domain":["hand.example"],"outboundTag":"my_out"},{"type":"field","domain":["geosite:netflix"],"outboundTag":"wireguard_out_IPv4"}]}}' >"${CA_X}/09_routing.json"
: >"${CA_X}/09_routing.json.bak.chain"
run_ca 'writeXrayRouting' >/dev/null 2>&1
assert_equals '["z_direct_outbound"]' "$(ca_chain_rules '[.routing.rules[].outboundTag]')" \
    "路由（没接链式）：只有指向直连出站的默认规则，手改的与旧分流工具的规则都不留（出站文件还在也不留）"
assert_equals "gone" "$([[ -e "${CA_X}/09_routing.json.bak.chain" ]] && echo kept || echo gone)" "路由：旧版留下的 .bak.chain 清掉"
rm -f "${CA_X:?}/z_direct_outbound.json"
run_ca 'writeXrayRouting' >/dev/null 2>&1
assert_equals '[]' "$(ca_chain_rules '[.routing.rules[].outboundTag]')" "路由（直连出站不在）：不写指向它的默认规则（Xray 对指向不存在出站的规则直接断连接）"

# --- 旧分流工具（原菜单 11）留下的文件：启动前删掉，Xray 的 DNS 回默认、路由重新生成，补回全局模式删掉的直连出站 ---
# lg_fixture → Xray 上 IPv6 分流、WARP IPv4 分流、DNS 分流，sing-box 上 IPv6 分流与 SNI 分流，装着一个 Xray 协议；
# 另有现在的出口片段与 DNS 片段，它们不能被当成旧文件删掉
lg_fixture() {
    ca_reset
    printf '%s\n' '{"inbounds":[{"tag":"VLESSTCP","settings":{"clients":[]}}]}' >"${CA_X}/02_VLESS_TCP_inbounds.json"
    printf '%s\n' '{"outbounds":[]}' | tee "${CA_X}/z_direct_outbound.json" "${CA_X}/IPv6_out.json" "${CA_X}/wireguard_out_IPv4.json" \
        "${CA_F}/IPv6_out.json" "${CA_F}/IPv4_out.json" "${CA_F}/01_direct_outbound.json" "${CA_F}/chain_outbound_warp_ipv4.json" >/dev/null
    jq -n '{routing: {rules: [{type: "field", domain: ["geosite:netflix"], outboundTag: "IPv6_out"}, {type: "field", domain: ["domain:openai.com"], outboundTag: "wireguard_out_IPv4"}]}}' >"${CA_X}/09_routing.json"
    jq -n '{dns: {servers: [{address: "9.9.9.9", port: 53, domains: ["geosite:disney"]}, "localhost"]}}' >"${CA_X}/11_dns.json"
    jq -n '{route: {rules: [{rule_set: ["netflix_IPv6_route"], outbound: "IPv6_out"}]}}' >"${CA_F}/IPv6_route.json"
    jq -n '{dns: {servers: [{type: "hosts", tag: "hosts", predefined: {"www.sni.example": "1.2.3.4"}}]}}' >"${CA_F}/dns.json"
    printf '%s\n' '{"dns":{"servers":[{"type":"local","tag":"local"}]}}' >"${CA_F}/02_dns_local.json"
}
lg_tree() { (cd "${CA_ROOT}" && find . -type f | sort | xargs cksum); }
LG_RUN='legacyRoutingCleared=false; legacyRoutingClear; echo "rc=$?|${legacyRoutingCleared}"'
ca_reset
printf '%s\n' '{"inbounds":[{"tag":"VLESSTCP","settings":{"clients":[]}}]}' >"${CA_X}/02_VLESS_TCP_inbounds.json"
printf '%s\n' '{"outbounds":[]}' >"${CA_X}/z_direct_outbound.json"
printf '%s\n' '{"dns":{"servers":["localhost"]}}' >"${CA_X}/11_dns.json"
_lgBefore=$(lg_tree)
assert_equals "rc=0|false|same" "$(run_ca "${LG_RUN}" 2>/dev/null | tail -n 1)|$([[ "${_lgBefore}" == "$(lg_tree)" ]] && echo same || echo changed)" "旧分流工具：干净的机器上什么都不动"
lg_fixture
_out=$(run_ca "${LG_RUN}" 2>&1)
assert_equals "rc=0|true" "$(tail -n 1 <<<"${_out}")" "旧分流工具：删了东西时置 legacyRoutingCleared，调用方据此把两个内核一起重启"
assert_contains "${_out}" "旧分流工具（原菜单 11）的配置这一版起不再生效" "旧分流工具：告诉用户配置已清除、去哪重新设置"
assert_equals "" "$(ls "${CA_X}/IPv6_out.json" "${CA_X}/wireguard_out_IPv4.json" "${CA_F}/IPv6_out.json" "${CA_F}/IPv4_out.json" "${CA_F}/IPv6_route.json" "${CA_F}/dns.json" 2>/dev/null)" \
    "旧分流工具：Xray 与 sing-box 两侧的旧文件都删掉"
assert_equals "5" "$(ls "${CA_X}/02_VLESS_TCP_inbounds.json" "${CA_X}/z_direct_outbound.json" "${CA_F}/01_direct_outbound.json" "${CA_F}/chain_outbound_warp_ipv4.json" "${CA_F}/02_dns_local.json" 2>/dev/null | wc -l | tr -d ' ')" \
    "旧分流工具：入站、直连出站、现在的出口片段与 DNS 片段不碰"
assert_equals '{"dns":{"servers":["localhost"]}}|["z_direct_outbound"]' "$(jq -c . "${CA_X}/11_dns.json")|$(ca_chain_rules '[.routing.rules[].outboundTag]')" \
    "旧分流工具：Xray 的 DNS 回到默认，路由当场重新生成（Xray 被别处拉起时不留指向已删出站的规则）"
_lgBefore=$(lg_tree)
assert_equals "rc=0|false|same" "$(run_ca "${LG_RUN}" 2>/dev/null | tail -n 1)|$([[ "${_lgBefore}" == "$(lg_tree)" ]] && echo same || echo changed)" "旧分流工具：清过一次再跑什么都不动"
# 旧的全局模式删掉了两侧的直连出站
ca_reset
printf '%s\n' '{"inbounds":[{"tag":"VLESSTCP","settings":{"clients":[]}}]}' >"${CA_X}/02_VLESS_TCP_inbounds.json"
printf '%s\n' '{"outbounds":[]}' | tee "${CA_X}/wireguard_out_IPv4.json" "${CA_F}/wireguard_endpoints_IPv4.json" "${CA_F}/00_log.json" >/dev/null
run_ca "${LG_RUN}" >/dev/null 2>&1
assert_equals 'freedom|direct|absent' "$(jq -r '.outbounds[0].protocol' "${CA_X}/z_direct_outbound.json" 2>/dev/null)|$(jq -r '.outbounds[0].tag' "${CA_F}/01_direct_outbound.json" 2>/dev/null)|$(ls "${CA_F}/wireguard_endpoints_IPv4.json" 2>/dev/null || echo absent)" \
    "旧分流工具（全局模式）：两侧的直连出站补回来（少了它，排第一的出站就成了默认出站）"
# sing-box 的 dns.json：旧版卸载留下的单个无 tag local 也删，认不出的形状不动；Xray 的 DNS 里有 hosts 也复位
ca_reset
printf '%s\n' '{"dns":{"servers":[{"type":"local"}]}}' >"${CA_F}/dns.json"
printf '%s\n' '{"dns":{"servers":["localhost"],"hosts":{"www.sni.example":"1.2.3.4"}}}' >"${CA_X}/11_dns.json"
run_ca "${LG_RUN}" >/dev/null 2>&1
assert_equals 'absent|{"dns":{"servers":["localhost"]}}' "$([[ -e "${CA_F}/dns.json" ]] && echo present || echo absent)|$(jq -c . "${CA_X}/11_dns.json")" \
    "旧分流工具：旧版卸载留下的单个无 tag local 删掉；Xray 的 DNS 里的 hosts 复位"
ca_reset
printf '%s\n' '{"dns":{"servers":[{"tag":"x","type":"udp","server":"8.8.8.8"}]}}' >"${CA_F}/dns.json"
assert_equals "rc=0|false|present" "$(run_ca "${LG_RUN}" 2>/dev/null | tail -n 1)|$([[ -e "${CA_F}/dns.json" ]] && echo present || echo absent)" "旧分流工具：认不出的 dns.json 不动"
assert_equals "1" "$(sed -n '/^chainEntryMigrated=false$/,/^fi$/p' install.sh | grep -c 'migrateChainEntryState && legacyRoutingClear && .*legacyRoutingCleared')" \
    "入口：脚本启动时清旧分流工具的文件，清了就重载内核（升级后第一次进菜单）"

# --- geosite 分类规则 ---
ca_reset
_out=$(printf '6\nNetflix, openai\n' | run_ca 'chainReadRule later; echo "rc=$?|${chainRuleType}|${chainRuleValue}"' 2>&1)
assert_contains "${_out}" "rc=0|geosite|netflix,openai" "选规则：6 是 geosite 分类，转小写、去空格"
assert_equals "2" "$(grep -c 'geo/geosite/' "${CA_CALLS}")" "选规则（geosite）：每个分类的规则集都预检"
_out=$(printf '6\nnet flix/x\n6\nnetflix\n' | run_ca 'chainReadRule; echo "rc=$?|${chainRuleType}|${chainRuleValue}"' 2>&1)
assert_equals "rc=0|geosite|netflix" "$(tail -n 1 <<<"${_out}")" "选规则（geosite）：带斜杠的写法重问（它会拼进下载地址），之后照常"
assert_equals "geosite: netflix,openai" "$(run_ca 'chainRuleLabel geosite netflix,openai')" "选规则：geosite 规则的显示名带分类"
ca_multi '{"default_chain": "us", "rules": [{"type": "geosite", "value": "google-play,google", "chain": "us"}, {"type": "geosite", "value": "google", "chain": "hk"}]}'
run_ca "${_caRoute}" >/dev/null 2>&1
assert_equals 'geosite-google-play geosite-google|{"rule_set":["geosite-google-play","geosite-google"],"outbound":"us"}|{"rule_set":["geosite-google"],"outbound":"hk"}' \
    "$(jq -r '[.route.rule_set[].tag] | join(" ")' "${CA_F}/chain_route.json")|$(jq -c '.route.rules[1]' "${CA_F}/chain_route.json")|$(jq -c '.route.rules[2]' "${CA_F}/chain_route.json")" \
    "多链路路由（geosite）：规则集按整名去重，google 不因为是 google-play 的前缀而漏定义"


echo ""

# ============================================================================
# cron 行的卫生：installCronTLS 只换自己的行、unInstall 清掉指向本根的行、crond 真的被拉起
# ============================================================================

echo -e "${YELLOW}=== 测试 umask 严时 nginx 进得了安装根、读得到订阅（mkdirTools） ===${NC}"

MKDIR_FN=$(sed -n '/^mkdirTools() {/,/^}/p' install.sh)
assert_not_empty "${MKDIR_FN}" "mkdirTools：抽到函数原文"
MK_ROOT="${MOCK_ROOT}/mkdir.root"
rm -rf "${MK_ROOT}"
(umask 077 && mkdir -p "${MK_ROOT}/subscribe/default" && echo node >"${MK_ROOT}/subscribe/default/abc")
env PROXY_AGENT_DIR="${MK_ROOT}" MKDIR_FN="${MKDIR_FN}" bash -c 'umask 077; source lib/constants.sh; eval "${MKDIR_FN}"; mkdirTools' >/dev/null 2>&1
assert_equals "711|755|755|644" \
    "$(stat -c %a "${MK_ROOT}")|$(stat -c %a "${MK_ROOT}/subscribe")|$(stat -c %a "${MK_ROOT}/subscribe/sing-box")|$(stat -c %a "${MK_ROOT}/subscribe/default/abc")" \
    "mkdirTools：umask 077 下建的安装根补上进入、订阅目录与文件补上读，旧文件也补"
assert_equals "700|700|700" "$(stat -c %a "${MK_ROOT}/tls")|$(stat -c %a "${MK_ROOT}/subscribe_local")|$(stat -c %a "${MK_ROOT}/xray/conf")" \
    "mkdirTools：证书、本地订阅与核心配置目录仍只有 root 进得去"

echo -e "${YELLOW}=== 测试 cron 行与 cron 守护进程 ===${NC}"

CRON_FNS=$(sed -n '/^crontabHas() {/,/^}/p;/^crontabReplace() {/,/^}/p;/^installCronTLS() {/,/^}/p;/^installCronUpdateGeo() {/,/^}/p;/^removeOwnCronEntries() {/,/^}/p;/^ensureCronService() {/,/^}/p;/^bootStartup() {/,/^}/p' install.sh)
assert_equals "7" "$(grep -c '^[a-zA-Z]*() {$' <<<"${CRON_FNS}")" "cron：七个函数原文都抽到了"
CRON_FAKE_ROOT="${MOCK_ROOT}/cron.root"
mkdir -p "${CRON_FAKE_ROOT}"
CRON_TABLE="${MOCK_ROOT}/fake_crontab"

# 桩 crontab：-l 读假表（表不存在时像没有 crontab 一样失败）、- 从 stdin 写、FILE 从文件写
run_cron_fn() (
    env PROXY_AGENT_DIR="${CRON_FAKE_ROOT}" CRON_FNS="${CRON_FNS}" CRON_TABLE="${CRON_TABLE}" bash -c '
        source lib/constants.sh
        eval "${CRON_FNS}"
        crontab() { case "$1" in -l) cat "${CRON_TABLE}" 2>/dev/null ;; -) cat >"${CRON_TABLE}" ;; *) cat "$1" >"${CRON_TABLE}" ;; esac; }
        echoContent() { :; }; t() { echo "$1"; }
        totalProgress=1
        "$1"' _ "$1" >/dev/null 2>&1
)

printf '%s\n' "0 0 * * * /usr/local/bin/backup.sh" \
    "35 1 * * * PROXY_AGENT_DIR=${CRON_FAKE_ROOT} /bin/bash ${CRON_FAKE_ROOT}/install.sh UpdateGeo >> ${CRON_FAKE_ROOT}/crontab_tls.log 2>&1" \
    "30 1 * * * /bin/bash ${CRON_FAKE_ROOT}/install.sh RenewTLS >> ${CRON_FAKE_ROOT}/crontab_tls.log 2>&1" \
    '0 2 * * * "/root/.acme.sh"/acme.sh --cron --home "/root/.acme.sh" > /dev/null' \
    "0 3 * * * /bin/bash /etc/v2ray-agent/install.sh RenewTLS" >"${CRON_TABLE}"
run_cron_fn installCronTLS
assert_equals "1" "$(grep -c 'backup.sh' "${CRON_TABLE}")" "installCronTLS：无关的用户行原样保留"
assert_equals "1" "$(grep -c 'install.sh UpdateGeo' "${CRON_TABLE}")" "installCronTLS：UpdateGeo 行不再被一起抹掉"
assert_equals "0" "$(grep -c -e 'acme.sh' -e 'v2ray-agent' "${CRON_TABLE}")" "installCronTLS：acme.sh 与 v2ray-agent 的遗留行删掉"
assert_equals "30 1 * * * PROXY_AGENT_DIR=${CRON_FAKE_ROOT} /bin/bash ${CRON_FAKE_ROOT}/install.sh RenewTLS >> ${CRON_FAKE_ROOT}/crontab_tls.log 2>&1" \
    "$(grep 'install.sh RenewTLS' "${CRON_TABLE}")" "installCronTLS：旧格式的 RenewTLS 行换成唯一一条带安装根前缀的新行"
run_cron_fn installCronTLS
assert_equals "1" "$(grep -c 'install.sh RenewTLS' "${CRON_TABLE}")" "installCronTLS：再跑一次仍只有一条 RenewTLS"
assert_equals "3" "$(grep -c . "${CRON_TABLE}")" "installCronTLS：两次之后表里恰好三行"

printf '%s\n' "0 0 * * * /usr/local/bin/backup.sh" \
    "35 1 * * * PROXY_AGENT_DIR=${CRON_FAKE_ROOT} /bin/bash ${CRON_FAKE_ROOT}/install.sh UpdateGeo" \
    "30 1 * * * /bin/bash ${CRON_FAKE_ROOT}/install.sh RenewTLS" \
    "30 1 * * * /bin/bash /opt/other-root/install.sh RenewTLS" >"${CRON_TABLE}"
run_cron_fn removeOwnCronEntries
assert_equals "$(printf '%s\n' '0 0 * * * /usr/local/bin/backup.sh' '30 1 * * * /bin/bash /opt/other-root/install.sh RenewTLS')" \
    "$(cat "${CRON_TABLE}")" "removeOwnCronEntries：只删指向本根 install.sh 的行，用户行与别的根保留"
rm -f "${CRON_TABLE}"
run_cron_fn removeOwnCronEntries
assert_equals "no" "$([[ -e "${CRON_TABLE}" ]] && echo yes || echo no)" "removeOwnCronEntries：本来没有 crontab 时不会凭空建一张"
run_cron_fn installCronTLS
assert_equals "1|30 1" "$(grep -c '' "${CRON_TABLE}")|$(head -c 4 "${CRON_TABLE}")" "installCronTLS：本来没有 crontab 时只写这一行，前面没有空行"

# 同一套桩，但打出提示与退出码；第二个参数非空时写表失败、表不动
run_cron_rc() (
    env PROXY_AGENT_DIR="${CRON_FAKE_ROOT}" CRON_FNS="${CRON_FNS}" CRON_TABLE="${CRON_TABLE}" CRON_WRITE_FAIL="${2:-}" bash -c '
        set -o pipefail
        source lib/constants.sh
        eval "${CRON_FNS}"
        crontab() {
            case "$1" in
                -l) cat "${CRON_TABLE}" 2>/dev/null ;;
                -) if [[ -n "${CRON_WRITE_FAIL}" ]]; then cat >/dev/null; return 1; fi; cat >"${CRON_TABLE}" ;;
            esac
        }
        echoContent() { echo "$2"; }; t() { echo "$1"; }
        totalProgress=1; coreKind=1
        ("$1"); echo "rc=$?"' _ "$1" 2>&1
)
printf '%s\n' "0 0 * * * /usr/local/bin/backup.sh" \
    "35 1 * * * PROXY_AGENT_DIR=/opt/other-root /bin/bash /opt/other-root/install.sh UpdateGeo" >"${CRON_TABLE}"
_out=$(run_cron_rc installCronUpdateGeo)
assert_contains "${_out}" "rc=0" "installCronUpdateGeo：别的安装根的 UpdateGeo 行不算已添加"
assert_equals "35 1 * * * PROXY_AGENT_DIR=${CRON_FAKE_ROOT} /bin/bash ${CRON_FAKE_ROOT}/install.sh UpdateGeo >> ${CRON_FAKE_ROOT}/crontab_tls.log 2>&1" \
    "$(tail -n 1 "${CRON_TABLE}")" "installCronUpdateGeo：自己的行补在末尾"
assert_equals "3" "$(grep -c '' "${CRON_TABLE}")" "installCronUpdateGeo：原有两行保留"
_sig=$(cat "${CRON_TABLE}")
_out=$(run_cron_rc installCronUpdateGeo)
assert_equals "rc=1|${_sig}" "$(tail -n 1 <<<"${_out}")|$(cat "${CRON_TABLE}")" "installCronUpdateGeo：自己的行已在时拒绝重复添加，表不动"
_out=$(run_cron_rc installCronTLS fail)
assert_contains "${_out}" "CRON_ADD_FAILED" "installCronTLS：写表失败时明说没加上"
assert_equals "no|${_sig}" "$([[ "${_out}" == *"添加定时维护证书成功"* ]] && echo yes || echo no)|$(cat "${CRON_TABLE}")" "installCronTLS：写表失败时不报成功，表不动"

# 桩服务管理器：记录每次调用；守护进程是否在跑由 $2 决定，其余子命令一律成功
run_cron_service() (
    env CRON_FNS="${CRON_FNS}" CRON_CALLS="${MOCK_ROOT}/cron.calls" bash -c '
        eval "${CRON_FNS}"
        echoContent() { :; }; t() { echo "$1"; }
        release="$1"; CRON_STATE="$2"
        : >"${CRON_CALLS}"
        systemctl() { echo "systemctl $*" >>"${CRON_CALLS}"; if [[ "$1" == "is-active" ]]; then [[ "${CRON_STATE}" == "running" ]]; fi; }
        rc-service() { echo "rc-service $*" >>"${CRON_CALLS}"; if [[ "$2" == "status" ]]; then [[ "${CRON_STATE}" == "running" ]]; fi; }
        rc-update() { echo "rc-update $*" >>"${CRON_CALLS}"; }
        ensureCronService
        echo "rc=$?"
        cat "${CRON_CALLS}"' _ "$1" "$2"
)
assert_equals "$(printf '%s\n' 'rc=0' 'systemctl is-active --quiet cron')" "$(run_cron_service debian running)" "ensureCronService：Debian 上 cron 已在跑时只探测不动"
assert_contains "$(run_cron_service debian stopped)" "systemctl enable cron" "ensureCronService：Debian 上 cron 没跑时 enable"
assert_contains "$(run_cron_service debian stopped)" "systemctl start cron" "ensureCronService：Debian 上 cron 没跑时 start"
assert_contains "$(run_cron_service centos stopped)" "systemctl start crond" "ensureCronService：RHEL 系的服务名是 crond"
assert_equals "$(printf '%s\n' 'rc=0' 'rc-service crond status' 'rc-update add crond default' 'rc-service crond start')" \
    "$(run_cron_service alpine stopped)" "ensureCronService：Alpine 上 crond 没跑时 rc-update add + rc-service start"
assert_equals "$(printf '%s\n' 'rc=0' 'rc-service crond status')" "$(run_cron_service alpine running)" "ensureCronService：Alpine 上 crond 在跑时不动"

# 装完 crontab 包就得确保守护进程在跑，而不是只在刚装包时
INSTALL_TOOLS_FN=$(sed -n '/^installTools() {/,/^}/p' install.sh)
INSTALL_BASE_TOOLS_FN=$(sed -n '/^installBaseTools() {/,/^}/p' install.sh)
assert_equals "1" "$(grep -c '^    installBaseTools$' <<<"${INSTALL_TOOLS_FN}")" "installTools：无条件先过 installBaseTools"
assert_equals "1" "$(grep -c '^    ensureCronService$' <<<"${INSTALL_BASE_TOOLS_FN}")" "installBaseTools：无条件调用 ensureCronService（Alpine 自带 crontab、不会走装包分支）"
UNINSTALL_FN=$(sed -n '/^unInstall() {/,/^}/p' install.sh)
assert_equals "yes" "$(grep -n -E 'removeOwnCronEntries|rm -rf \$\{PROXY_AGENT_DIR\}$' <<<"${UNINSTALL_FN}" | head -1 | grep -q removeOwnCronEntries && echo yes || echo no)" \
    "unInstall：先清 cron 行再 rm -rf 安装根"
assert_equals "removeProtocolPortHopping removeProtocolPortHopping removeProtocolPortHopping removeOwnFirewallRules rm" "$(grep -oE 'removeProtocolPortHopping|removeOwnFirewallRules|rm -rf \$\{PROXY_AGENT_DIR\}$' <<<"${UNINSTALL_FN}" | cut -d' ' -f1 | paste -sd' ' -)" \
    "unInstall：跳跃规则与放行都在 rm -rf 安装根之前收（firewalld 要读片段里的目标端口）"
assert_contains "${UNINSTALL_FN}" 'removeProtocolPortHopping hysteria2 "${XRAY_CONF_DIR}/17_hysteria_inbounds.json"' "unInstall：17 的跳跃规则按它在 Xray 下的入站收"
UNINSTALL_FN+=$'\n'"$(sed -n '/^removeUninstallUnit() {/,/^}/p' install.sh)"
for _init in alpine debian; do
    _units="${MOCK_ROOT}/uninstall-${_init}"
    mkdir -p "${_units}/systemd/system" "${_units}/init.d"
    touch "${_units}"/systemd/system/{xray,sing-box}.service "${_units}"/init.d/{xray,sing-box}
    env UNINSTALL_FN="${UNINSTALL_FN}" UNITS="${_units}" release="${_init}" bash -c '
        eval "${UNINSTALL_FN//\/etc\//${UNITS}/}"
        coreKind= singBoxConfigPath=
        for f in t echoContent handleNginx nginxPids carpoolXrayServiceEnv; do eval "$f() { :; }"; done
        planAction() { return 1; }; isYesInput() { [[ "$1" == y ]]; }
        handleXray() { echo "xray $*" >>"${UNITS}/calls"; }; handleSingBox() { echo "sing-box $*" >>"${UNITS}/calls"; }
        systemctl() { echo "$*" >>"${UNITS}/calls"; }; rc-update() { echo "$*" >>"${UNITS}/calls"; }
        rm() {
            local path=${*: -1}
            [[ "${path}" == "${UNITS}/"* ]] || exit 1
            echo "rm ${path##*/}" >>"${UNITS}/calls"; command rm "$@"
        }
        removeOwnCronEntries() { exit 0; }
        unInstall <<<y'
    if [[ "${_init}" == alpine ]]; then
        _want='xray stop|del xray default|rm xray|sing-box stop|del sing-box default|rm sing-box'
        _left='sing-box.service xray.service'
    else
        _want='xray stop|disable xray.service|rm xray.service|sing-box stop|disable sing-box.service|rm sing-box.service|daemon-reload'
        _left='sing-box xray'
    fi
    assert_equals "${_want}|${_left}" \
        "$(paste -sd'|' "${_units}/calls")|$(find "${_units}/systemd" "${_units}/init.d" -type f -exec basename {} \; | sort | paste -sd' ' -)" \
        "整机卸载（${_init}）：凭单元找到两个内核，分别停服、关自启、删单元，按服务管理器重读"
done
rm -rf "${CRON_FAKE_ROOT}" "${MOCK_ROOT}/cron.calls"

echo ""

# ============================================================================
# 拉其他机器订阅的 curl 要带超时：它被 cron 里的订阅重建调到，无超时的 curl 会把任务挂死
# ============================================================================

echo -e "${YELLOW}=== 测试其他机器订阅：curl 带超时，拉到就存，没连上沿用上次拉到的 ===${NC}"

REMOTE_SUB_FN=$(sed -n '/^remoteSubscribeTake() {/,/^}/p' install.sh)
assert_not_empty "${REMOTE_SUB_FN}" "remoteSubscribeTake：抽到函数原文"
REMOTE_SUB_CURLS=$(grep -c 'curl ' <<<"${REMOTE_SUB_FN}")
assert_equals "1" "${REMOTE_SUB_CURLS}" "remoteSubscribeTake：一种格式拉一次（三种格式由 updateRemoteSubscribe 各调一次）"
assert_equals "${REMOTE_SUB_CURLS}" "$(grep 'curl ' <<<"${REMOTE_SUB_FN}" | grep -c -e '--connect-timeout [0-9]' )" "remoteSubscribeTake：curl 带 --connect-timeout"
assert_equals "${REMOTE_SUB_CURLS}" "$(grep 'curl ' <<<"${REMOTE_SUB_FN}" | grep -c -E -e '(-m|--max-time) [0-9]+')" "remoteSubscribeTake：curl 带总超时 -m"

RS_ROOT="${MOCK_ROOT}/remote-sub.root"
RS_MD5=0123456789abcdef0123456789abcdef
RS_FN=$(sed -n '/^remoteSubscribeCacheDir() {/,/^}/p;/^remoteSubscribeCachePrune() {/,/^}/p;/^remoteSubscribeTake() {/,/^}/p;/^updateRemoteSubscribe() {/,/^}/p' install.sh)
# rs_reset → alice 本机的三种订阅已写好（发布的 clashMeta、default 还没转 base64，本地 sing-box 那份），列表里一台 b.example:443:hk；缓存不动
rs_reset() {
    rm -rf "${RS_ROOT}/subscribe" "${RS_ROOT}/subscribe_local"
    mkdir -p "${RS_ROOT}/subscribe/clashMeta" "${RS_ROOT}/subscribe/default" "${RS_ROOT}/subscribe_local/sing-box" "${RS_ROOT}/subscribe_remote"
    printf 'proxies:\n  - name: "alice"\n' >"${RS_ROOT}/subscribe/clashMeta/${RS_MD5}"
    echo 'vless://alice' >"${RS_ROOT}/subscribe/default/${RS_MD5}"
    echo '[{"tag": "alice-out", "type": "vless"}]' >"${RS_ROOT}/subscribe_local/sing-box/alice"
    echo 'b.example:443:hk' >"${RS_ROOT}/subscribe_remote/remoteSubscribeUrl"
}
# rs_run MODE [CMD] [ARG] → 原文执行 updateRemoteSubscribe（alice，ARG 是它的第三个参数），curl 是桩：MODE 是 HTTP 状态码（200 回三种格式的真内容），
# html 是 200 回网页，down 是没连上；按格式顺序打印每行提示的「颜色:种类」，逗号隔开
rs_run() {
    env PROXY_AGENT_DIR="${RS_ROOT}" RS_FN="${RS_FN}" RS_MODE="$1" RS_MD5="${RS_MD5}" RS_ARG="${3:-}" V2RAY_LANG=zh_CN bash -c '
        source lib/i18n.sh; source lib/constants.sh; source lib/utils.sh; source lib/json-utils.sh
        eval "${RS_FN}"
        : >"${PROXY_AGENT_DIR}/out"
        echoContent() { echo "$1 $2" >>"${PROXY_AGENT_DIR}/out"; }
        curl() {
            local out= url=
            while [[ $# -gt 0 ]]; do
                case "$1" in -o) out=$2; shift ;; -w | --connect-timeout | -m) shift ;; -*) ;; *) url=$1 ;; esac
                shift
            done
            [[ "${RS_MODE}" != down ]] || return 7
            : >"${out}"
            case "${RS_MODE}:${url}" in
                200:*/s/clashMeta/*) printf "proxies:\n  - name: \"alice-reality\"\n    type: vless\n" >"${out}" ;;
                200:*/s/default/*) printf "vless://x@b.example:443#alice-reality\n" | base64 >"${out}" ;;
                200:*/s/sing-box_profiles/*) printf "[{\"tag\": \"alice-reality\", \"type\": \"vless\"}]\n" >"${out}" ;;
                html:*) echo "<html><center>nginx</center></html>" >"${out}" ;;
            esac
            [[ "${RS_MODE}" == html ]] && printf 200 || printf "%s" "${RS_MODE}"
        }
        '"${2:-}"'
        updateRemoteSubscribe "${RS_MD5}" alice "${RS_ARG}"' >/dev/null 2>&1
    sed -E 's/^([a-z]+) .*(已并入|上没有|沿用|以前也没拉到过).*/\1:\2/; s/已并入/merged/; s/上没有/missing/; s/沿用/cached/; s/以前也没拉到过/unreachable/' "${RS_ROOT}/out" | paste -sd, -
    rm -f "${RS_ROOT}/out"
}
# rs_nodes → 发布的 clashMeta 与 default、本地 sing-box 的标签，竖线隔开
rs_nodes() {
    echo "$(paste -sd, "${RS_ROOT}/subscribe/clashMeta/${RS_MD5}")|$(paste -sd, "${RS_ROOT}/subscribe/default/${RS_MD5}")|$(jq -c '[.[].tag]' "${RS_ROOT}/subscribe_local/sing-box/alice")"
}
RS_MERGED='proxies:,  - name: "alice",  - name: "alice_hk-reality",    type: vless|vless://alice,vless://x@b.example:443#alice_hk-reality|["alice-out","alice_hk-reality"]'
RS_LOCAL='proxies:,  - name: "alice"|vless://alice|["alice-out"]'
rm -rf "${RS_ROOT}"
rs_reset
assert_equals "green:merged,green:merged,green:merged|${RS_MERGED}" "$(rs_run 200)|$(rs_nodes)" "其他机器订阅：拉到了，三种格式改好别名并进来"
# sing-box 那份里不以账号名开头的标签（16 的 st-<标签>、停用成员的占位）也要带上别名，detour 跟着改：原样并进来会和本机或另一台的重名，
# sing-box 整份配置拒收；改了名的 16 节点的 detour 还指着本机那条 st- 出站
_rsTake=$(env RS_FN="${RS_FN}" RS_BODY='[{"tag":"alice-st","type":"shadowsocks","detour":"st-alice-st"},{"tag":"st-alice-st","type":"shadowtls"},{"tag":"已到期","type":"vless"}]' bash -c '
    eval "${RS_FN}"
    curl() { local out=; while [[ $# -gt 0 ]]; do [[ "$1" == -o ]] && out=$2; shift; done; printf "%s\n" "${RS_BODY}" >"${out}"; printf 200; }
    remoteSubscribeTake sing-box https://b.example:443 md5 alice hk "$1"' _ "${RS_ROOT}/take.cache" | jq -c '[.[] | [.tag, .detour // "-"]]')
assert_equals '[["alice_hk-st","st-alice_hk-st"],["st-alice_hk-st","-"],["已到期_hk","-"]]' "${_rsTake}" \
    "其他机器订阅（sing-box）：16 的两条出站与占位标签都按别名改名，detour 指向改名后的那条"
# Clash 只改节点名：账号名是 UUID 时，16 的 plugin-opts.password 与它同前缀，不能跟着改
_rsUuid=0f3c8a4e-1b2d-4c5e-8f90-123456789abc
_rsTake=$(env RS_FN="${RS_FN}" RS_BODY="$(printf 'proxies:\n  - name: "%s-st"\n    type: ss\n    password: "c2VydmVy:dXNlcg=="\n    plugin: shadow-tls\n    plugin-opts:\n      host: www.example.com\n      password: "%s"\n      version: 3\n  - name: "%s-reality"\n    type: vless\n    uuid: %s\n' "${_rsUuid}" "${_rsUuid}" "${_rsUuid}" "${_rsUuid}")" bash -c '
    eval "${RS_FN}"
    curl() { local out=; while [[ $# -gt 0 ]]; do [[ "$1" == -o ]] && out=$2; shift; done; printf "%s\n" "${RS_BODY}" >"${out}"; printf 200; }
    remoteSubscribeTake clashMeta https://b.example:443 md5 "$2" hk "$1"' _ "${RS_ROOT}/take.cache" "${_rsUuid}")
assert_equals "name: \"${_rsUuid}_hk-st\"|password: \"c2VydmVy:dXNlcg==\"|password: \"${_rsUuid}\"|name: \"${_rsUuid}_hk-reality\"|uuid: ${_rsUuid}" \
    "$(grep -oE '(name|password|uuid): .*' <<<"${_rsTake}" | paste -sd'|' -)" \
    "其他机器订阅（Clash）：账号名是 UUID 时 16 节点只改名、shadow-tls 的密码不动；普通节点照旧改名"
# 通用订阅里的 VMess 是 base64 的 JSON，名字在 ps 里：账号名后面插上别名，其余字段不动（第二条去掉了 padding）；
# 不是这个账号的、解不开的 vmess 行原样
_rsVm1='{"v":"2","ps":"alice-VMess_WS","add":"b.example","port":443,"id":"u1","aid":0,"scy":"aes-128-gcm","net":"ws","type":"none","host":"b.example","path":"/p","tls":"tls"}'
_rsVm2='{"port":8443,"ps":"alice-vmess_httpupgrade","id":"u2","aid":0,"v":2,"net":"httpupgrade","add":"b.example"}'
_rsVmKeep="vmess://$(printf '%s' '{"ps":"bob-VMess_WS","port":443}' | base64 | tr -d '\n')|vmess://!!bad"
_rsBody=$(printf 'vless://x@b.example:443#alice-reality\nvmess://%s\nvmess://%s\n%s\n%s\n' "$(printf '%s' "${_rsVm1}" | base64 | tr -d '\n')" \
    "$(printf '%s' "${_rsVm2}" | base64 | tr -d '\n=')" "${_rsVmKeep%|*}" "${_rsVmKeep#*|}" | base64 | tr -d '\n')
# rs_vmess ALIAS → 并进来的通用订阅明文，改了名的 vmess 行解成 JSON
rs_vmess() {
    env RS_FN="${RS_FN}" RS_BODY="${_rsBody}" bash -c '
        eval "${RS_FN}"
        curl() { local out=; while [[ $# -gt 0 ]]; do [[ "$1" == -o ]] && out=$2; shift; done; printf "%s\n" "${RS_BODY}" >"${out}"; printf 200; }
        remoteSubscribeTake default https://b.example:443 md5 alice "$2" "$1"' _ "${RS_ROOT}/take.cache" "$1" | while IFS= read -r _line; do
        if [[ "${_line}" == vmess://eyJ* && "${_line}" != "${_rsVmKeep%|*}" ]]; then printf '%s' "${_line#vmess://}" | base64 -d | jq -c .; else echo "${_line}"; fi
    done
}
_rsHk=$(rs_vmess hk)
_rsJp=$(rs_vmess jp)
assert_equals "alice_hk-VMess_WS|alice_hk-vmess_httpupgrade|alice_jp-VMess_WS|alice_jp-vmess_httpupgrade" \
    "$(printf '%s\n%s\n' "${_rsHk}" "${_rsJp}" | grep '^{' | jq -r .ps | paste -sd'|' -)" \
    "其他机器订阅（通用）：两台上同名的 VMess 节点，ps 各自带上那台的别名"
assert_equals "$(jq -c 'del(.ps)' <<<"${_rsVm1}")|$(jq -c 'del(.ps)' <<<"${_rsVm2}")" "$(grep '^{' <<<"${_rsJp}" | jq -c 'del(.ps)' | paste -sd'|' -)" \
    "其他机器订阅（通用）：改名的 VMess 节点除 ps 外字段与原来相同"
assert_equals "vless://x@b.example:443#alice_jp-reality|${_rsVmKeep}" "$(grep -v '^{' <<<"${_rsJp}" | paste -sd'|' -)" \
    "其他机器订阅（通用）：非 VMess 行照旧在 # 后改名；别的账号的、解不开的 vmess 行原样"
_rsTake=$(env RS_FN="${RS_FN}" bash -c '
    eval "${RS_FN}"
    curl() { local out=; while [[ $# -gt 0 ]]; do [[ "$1" == -o ]] && out=$2; shift; done; echo "{\"tag\": \"alice-x\"}" >"${out}"; printf 200; }
    remoteSubscribeTake sing-box https://b.example:443 md5 alice hk "$1"; echo "rc=$?"' _ "${RS_ROOT}/take.cache")
assert_equals "rc=1|gone" "${_rsTake}|$([[ -e "${RS_ROOT}/take.cache" ]] && echo left || echo gone)" "其他机器订阅（sing-box）：回来的不是节点数组就当没有，缓存删掉"
RS_CACHE=$(find "${RS_ROOT}/subscribe_remote/cache" -type f | sort | sed "s|${RS_ROOT}/subscribe_remote/cache/[0-9a-f]*/||" | paste -sd, -)
assert_equals "clashMeta/alice,default/alice,sing-box/alice|700|600|644" \
    "${RS_CACHE}|$(stat -c %a "${RS_ROOT}/subscribe_remote/cache")|$(stat -c %a "${RS_ROOT}/subscribe_remote/cache/"*/default/alice)|$(stat -c %a "${RS_ROOT}/subscribe_local/sing-box/alice")" \
    "其他机器订阅：每种格式存一份（目录 700、文件 600，存的是别人机器上的凭据）；本地 sing-box 那份照旧能被 nginx 读到的 644"
rs_reset
assert_equals "yellow:cached,yellow:cached,yellow:cached|${RS_MERGED}" "$(rs_run down)|$(rs_nodes)" "其他机器订阅：这次没连上，三种格式都沿用上次拉到的，订阅里不掉节点"
rs_reset
assert_equals "yellow:cached,yellow:cached,yellow:cached|${RS_MERGED}" "$(rs_run 502)|$(rs_nodes)" "其他机器订阅：对方出错（5xx，CDN 连不上源站）也沿用上次的"
rs_reset
assert_equals "yellow:cached,yellow:cached,yellow:cached|${RS_MERGED}" "$(rs_run 403)|$(rs_nodes)" "其他机器订阅：答 403（CDN、WAF 挡下）不算那台没有这个人，沿用上次的"
rs_reset
assert_equals "yellow:cached,yellow:cached,yellow:cached|${RS_MERGED}" "$(rs_run 429)|$(rs_nodes)" "其他机器订阅：答 429（限速）也沿用上次的"
rs_reset
assert_equals "yellow:missing,yellow:missing,yellow:missing|${RS_LOCAL}|none" "$(rs_run 404)|$(rs_nodes)|$(find "${RS_ROOT}/subscribe_remote/cache" -type f | grep -c . | sed 's/^0$/none/')" \
    "其他机器订阅：对方答 404（那台上没有这个人）不并、删掉存的"
rs_reset
assert_equals "yellow:unreachable,yellow:unreachable,yellow:unreachable|${RS_LOCAL}" "$(rs_run down)|$(rs_nodes)" "其他机器订阅：没连上、以前也没拉到过，这次不含那台的节点"
rs_reset
assert_equals "yellow:unreachable,yellow:unreachable,yellow:unreachable|${RS_LOCAL}" "$(rs_run 403)|$(rs_nodes)" "其他机器订阅：答 403、以前也没拉到过，同没连上：这次不含那台的节点"
rs_reset
assert_equals "|${RS_LOCAL}" "$(rs_run 200 '' cached)|$(rs_nodes)" "其他机器订阅：说了不更新就不去拉（那台这时拉得到也不拉），以前没拉到过的不含"
rs_run 200 >/dev/null
rs_reset
assert_equals "|${RS_MERGED}|3" "$(rs_run 404 '' cached)|$(rs_nodes)|$(find "${RS_ROOT}/subscribe_remote/cache" -type f | grep -c .)" \
    "其他机器订阅：说了不更新，三种格式都用上次拉到的，不逐条提示；那台这时答 404 也不删存的"
rs_reset
rs_run 200 >/dev/null
rs_reset
assert_equals "yellow:missing,yellow:missing,yellow:missing|${RS_LOCAL}|none" "$(rs_run html)|$(rs_nodes)|$(find "${RS_ROOT}/subscribe_remote/cache" -type f | grep -c . | sed 's/^0$/none/')" \
    "其他机器订阅：回来的是网页不是订阅，当没有、删掉存的"
rs_reset
rm -f "${RS_ROOT}/subscribe_local/sing-box/alice"
rs_run 200 >/dev/null
assert_equals '["alice_hk-reality"]|644' "$(jq -c '[.[].tag]' "${RS_ROOT}/subscribe_local/sing-box/alice")|$(stat -c %a "${RS_ROOT}/subscribe_local/sing-box/alice")" \
    "其他机器订阅：本机这个人没有 sing-box 节点时，那台的节点单独成一份"
mkdir -p "${RS_ROOT}/subscribe_remote/cache/ffffffffffffffffffffffffffffffff/default"
echo stale >"${RS_ROOT}/subscribe_remote/cache/ffffffffffffffffffffffffffffffff/default/alice"
rs_run 200 'echo "c.example:443:jp" >"${SUBSCRIBE_REMOTE_DIR}/remoteSubscribeUrl"; remoteSubscribeCachePrune' >/dev/null
assert_equals "0" "$(find "${RS_ROOT}/subscribe_remote/cache" -path '*ffffffff*' | grep -c .)" "其他机器订阅：列表里没有的机器，存的那份清掉"
assert_equals "1" "$(find "${RS_ROOT}/subscribe_remote/cache" -mindepth 1 -maxdepth 1 -type d | grep -c .)" "其他机器订阅：清理只留列表里还有的那台"
rm -rf "${RS_ROOT}"

echo ""

# ============================================================================
# 测试：updateGeoSite 的失败语义——下载失败要返回 1，旧 geo 文件不能先被删掉
# ============================================================================

echo -e "${YELLOW}=== 测试 updateGeoSite 失败语义 ===${NC}"

GEO_FN=$(sed -n '/^verifySHA256() {/,/^}/p;/^fetchGeoFiles() {/,/^}/p;/^xrayConfigUsesGeo() {/,/^}/p;/^restoreGeoFiles() {/,/^}/p;/^geoFilesRefresh() {/,/^}/p;/^updateGeoSite() {/,/^}/p' install.sh)
GEO_NEW_SUM=$(printf new | { sha256sum 2>/dev/null || shasum -a 256; } | awk '{print $1}')
assert_not_empty "${GEO_FN}" "updateGeoSite：抽到函数原文"
GEO_DIR="${MOCK_ROOT}/geo/xray/"
mkdir -p "${GEO_DIR}conf"
# 配置里有一条引用 geo 的规则：下面「失败时不重载」的断言才有意义（没有引用时本来就不重载）
printf '%s\n' '{"routing":{"rules":[{"type":"field","domain":["geosite:netflix"],"outboundTag":"x"}]}}' >"${GEO_DIR}conf/zz_custom.json"

# 子 shell 里跑：桩掉 curl、wget 与内核重载。ok = 写 -O 目标（.sha256sum 写对的哈希），empty = 成功但文件是空的，
# badsum / nosum = 文件照下、哈希对不上 / 取不到，别的 = 下载失败；记下 wget 取的地址与 curl 有没有被调
run_update_geo() (
    configPath="${GEO_DIR}conf/"
    release="debian"; wgetShowProgressStatus=""
    GEO_WGET_MODE="$1"
    local publishMode=${2:-}
    mv() {
        [[ "${publishMode}" != mv-fail ]] || return 1
        if [[ "${publishMode}" == partial && $# == 4 ]]; then command mv -f "$2" "${*: -1}"; return 1; fi
        command mv "$@"
    }
    curl() { : >"${GEO_DIR}curl-called"; }
    wget() {
        local out="" url="${*: -1}"
        printf '%s\n' "${url}" >>"${GEO_DIR}wget-urls"
        while [[ $# -gt 0 ]]; do [[ "$1" == "-O" ]] && out="$2"; shift; done
        case "${GEO_WGET_MODE}:${url}" in
            nosum:*.sha256sum) return 8 ;;
            badsum:*.sha256sum) printf '%064d  x\n' 0 >"${out}" ;;
            *:*.sha256sum) printf '%s  %s\n' "${GEO_NEW_SUM}" "${url##*/}" >"${out}" ;;
            ok:* | badsum:* | nosum:*) printf 'new' >"${out}" ;;
            empty:*) : >"${out}" ;;
            *) return 8 ;;
        esac
    }
    xrayConfigTest() {
        geo_files >"${GEO_DIR}tested"
        [[ "${GEO_TEST_RC:-0}" != interrupt ]] || kill -TERM "${BASHPID}"
        [[ "${GEO_TEST_RC:-0}" == 0 ]]
    }
    reloadCore() { : >"${GEO_DIR}reloaded"; }
    echoContent() { printf '%s %s\n' "$1" "$2"; }
    t() { printf '%s' "$1"; }
    eval "${GEO_FN}"
    updateGeoSite >"${GEO_DIR}output" 2>&1
)
geo_files() { printf '%s %s' "$(cat "${GEO_DIR}geosite.dat" 2>/dev/null)" "$(cat "${GEO_DIR}geoip.dat" 2>/dev/null)"; }
geo_staging_left() { find "${GEO_DIR}" -maxdepth 1 -name 'geo-update.*' | wc -l | tr -d ' '; }

printf 'old' >"${GEO_DIR}geosite.dat"; printf 'old' >"${GEO_DIR}geoip.dat"
run_update_geo fail
assert_equals "1" "$?" "updateGeoSite：下载失败返回 1"
assert_equals "old old" "$(geo_files)" "updateGeoSite：下载失败时旧 geo 文件原样保留"
assert_equals "0" "$(geo_staging_left)" "updateGeoSite：下载失败不留暂存目录"

run_update_geo empty
assert_equals "1" "$?" "updateGeoSite：下到空文件算失败"
assert_equals "old old" "$(geo_files)" "updateGeoSite：下到空文件时旧 geo 文件原样保留"

for _mode in badsum nosum; do
    run_update_geo "${_mode}"
    assert_equals "1 old old 0" "$? $(geo_files) $(geo_staging_left)" "updateGeoSite：上游的 .sha256sum ${_mode/badsum/对不上}${_mode/nosum/取不到}时返回 1，旧文件原样、不留暂存目录"
done
# verifySHA256 [PATH]：对上返回 0、对不上返回 1；本机 sha256sum 与 shasum 都没有时算不出哈希，也返回 1，调用方照校验失败拒装
SHA_FN=$(sed -n '/^verifySHA256() {/,/^}/p' install.sh)
printf 'new' >"${MOCK_ROOT}/sha-target"
mkdir -p "${MOCK_ROOT}/sha-no-tools"
run_sha() (
    eval "${SHA_FN}"
    echoContent() { printf '%s\n' "$2"; }
    t() { printf '%s' "$1"; }
    [[ -z "${2:-}" ]] || PATH="$2"
    verifySHA256 "${MOCK_ROOT}/sha-target" "$1" >/dev/null 2>&1
    echo "rc=$?"
)
assert_equals "rc=0|rc=1|rc=1" "$(run_sha "${GEO_NEW_SUM}")|$(run_sha "$(printf '%064d' 0)")|$(run_sha "${GEO_NEW_SUM}" "${MOCK_ROOT}/sha-no-tools")" \
    "verifySHA256：哈希对上返回 0，对不上返回 1，本机没有 sha256sum 与 shasum 时返回 1（不当作通过）"

# 发布失败：mv 整体失败（一个都没换），以及 geoip.dat 被同名目录占着（只换掉 geosite）
rm -f "${GEO_DIR}reloaded"
run_update_geo ok mv-fail
assert_equals "1" "$?" "updateGeoSite：新文件挪不进去时返回 1"
assert_equals "old old" "$(geo_files)" "updateGeoSite：挪不进去时旧 geo 文件原样保留"
assert_equals "0" "$(geo_staging_left)" "updateGeoSite：挪不进去也不留暂存目录"
rm -f "${GEO_DIR}geoip.dat" && mkdir "${GEO_DIR}geoip.dat"
run_update_geo ok
assert_equals "1" "$?" "updateGeoSite：只发布了一部分也返回 1"
assert_equals "no" "$([[ -e "${GEO_DIR}reloaded" ]] && echo yes || echo no)" "updateGeoSite：发布失败不重载内核"
rmdir "${GEO_DIR}geoip.dat"
printf 'old-site' >"${GEO_DIR}geosite.dat"; printf 'old-ip' >"${GEO_DIR}geoip.dat"
run_update_geo ok partial
assert_equals "1|old-site old-ip" "$?|$(geo_files)" "geo 发布半途失败：两份库都恢复原状"

# 重载只在配置引用了 geo 文件时做：脚本生成的配置不引用，每天自动更新的机器不该为此每天断一次所有人的连接
printf '%s\n' '{"routing":{"rules":[{"type":"field","domain":["domain:gstatic.com"],"ip":["10.0.0.0/8"],"outboundTag":"z_direct_outbound"}]}}' >"${GEO_DIR}conf/09_routing.json"
printf '%s\n' '{"inbounds":[{"type":"vless"}],"route":{"rule_set":[{"tag":"geosite-netflix"}],"rules":[{"geosite":["cn"]}]}}' >"${GEO_DIR}conf/x.json"
rm -f "${GEO_DIR}wget-urls" "${GEO_DIR}curl-called" "${GEO_DIR}conf/zz_custom.json" "${GEO_DIR}reloaded"
run_update_geo ok
assert_equals "0 no new new" "$? $([[ -e "${GEO_DIR}reloaded" ]] && echo yes || echo no) $(geo_files)" \
    "updateGeoSite：配置里没有引用 geo 的规则时只换文件、不重载内核，返回 0"
for _ref in '"geosite:netflix"' '"geoip:!cn"' '"!geoip:cn"' '"ext:custom.dat:ads"' '"ext-ip:custom.dat:cn"'; do
    printf 'old' >"${GEO_DIR}geosite.dat"; printf 'old' >"${GEO_DIR}geoip.dat"; rm -f "${GEO_DIR}reloaded"
    printf '{"routing":{"rules":[{"type":"field","domain":[%s],"outboundTag":"x"}]}}\n' "${_ref}" >"${GEO_DIR}conf/zz_custom.json"
    run_update_geo ok
    assert_equals "0 yes new new" "$? $([[ -e "${GEO_DIR}reloaded" ]] && echo yes || echo no) $(geo_files)" \
        "updateGeoSite：配置里有 ${_ref} 这样的规则时换完文件重载内核"
done
for _ip in old-ip absent; do
    printf old-site >"${GEO_DIR}geosite.dat"
    if [[ "${_ip}" == absent ]]; then rm -f "${GEO_DIR}geoip.dat"; else printf '%s' "${_ip}" >"${GEO_DIR}geoip.dat"; fi
    rm -f "${GEO_DIR}reloaded" "${GEO_DIR}tested"
    GEO_TEST_RC=1 run_update_geo ok
    _rc=$?
    assert_equals "1|new new|old-site|${_ip}|kept|1" \
        "${_rc}|$(cat "${GEO_DIR}tested" 2>/dev/null)|$(cat "${GEO_DIR}geosite.dat")|$(cat "${GEO_DIR}geoip.dat" 2>/dev/null || echo absent)|$([[ ! -e "${GEO_DIR}reloaded" ]] && echo kept)|$(grep -c '^red ' "${GEO_DIR}output")" \
        "geo 分类缺失（${_ip}）：用新库验配置，恢复两份库的原状，Xray 不重载"
done
printf old-site >"${GEO_DIR}geosite.dat"; printf old-ip >"${GEO_DIR}geoip.dat"; rm -f "${GEO_DIR}reloaded"
GEO_TEST_RC=interrupt run_update_geo ok 2>/dev/null
assert_equals "143|old-site old-ip|kept" "$?|$(geo_files)|$([[ ! -e "${GEO_DIR}reloaded" ]] && echo kept)" \
    "geo 校验中断：两个旧库已放回，Xray 不重载"
rm -f "${GEO_DIR}wget-urls" "${GEO_DIR}curl-called"
run_update_geo ok
assert_equals "0" "$?" "updateGeoSite：两个文件都下到后返回 0"
assert_equals "new new" "$(geo_files)" "updateGeoSite：两个文件都换成了新的"
assert_equals "no" "$([[ -e "${GEO_DIR}curl-called" ]] && echo yes || echo no)" "updateGeoSite：不查 GitHub API（未认证额度按出口 IP 算，用完就取不到版本号）"
_geoBase=https://github.com/MetaCubeX/meta-rules-dat/releases/latest/download
assert_equals "${_geoBase}/geosite.dat|${_geoBase}/geosite.dat.sha256sum|${_geoBase}/geoip.dat|${_geoBase}/geoip.dat.sha256sum" \
    "$(paste -sd'|' - <"${GEO_DIR}wget-urls")" "updateGeoSite：文件与它的 .sha256sum 都走 releases/latest/download 的固定地址"

# installXray：只有屏蔽大陆网站与手写规则读 geo，下载失败不中止安装（服务这时已停），但要说出来
IX_FN=$(sed -n '/^verifySHA256() {/,/^}/p;/^fetchGeoFiles() {/,/^}/p;/^coreStageNew() {/,/^}/p;/^xrayFetch() {/,/^}/p;/^installXray() {/,/^}/p' install.sh)
IX_DIR="${MOCK_ROOT}/installxray/xray"
# run_ix GEO_MODE [DGST] → 新装 Xray：桩掉版本解析、下载、解压；GEO_MODE 是 ok 或 fail，DGST 是 .dgst 里取到的哈希（给空串就是没取到），
# 下载的 zip 内容是 zip；打印输出与退出码
run_ix() {
    mkdir -p "${IX_DIR}"
    find "${IX_DIR}" -type f -delete
    printf 'old' >"${IX_DIR}/geosite.dat"
    env IX_FN="${IX_FN}" IX_DIR="${IX_DIR}" GEO_MODE="$1" GEO_NEW_SUM="${GEO_NEW_SUM}" \
        IX_DGST="${2-$(printf zip | { sha256sum 2>/dev/null || shasum -a 256; } | awk '{print $1}')}" bash -c '
        source lib/utils.sh
        eval "${IX_FN}"
        XRAY_DIR="${IX_DIR}" XRAY_BIN="${IX_DIR}/xray" release=debian xrayCoreCPUVendor=Xray-linux-64 wgetShowProgressStatus= totalProgress=1
        readInstallType() { :; }
        resolveXrayVersion() { echo v26.3.27; }
        extractXrayHash() { echo "${IX_DGST}"; }
        echoContent() { echo "$2"; }
        t() { echo "$1"; }
        curl() { echo curl-called; }
        unzip() { : >"${*: -1}/xray"; }
        wget() {
            local out= dir= url="${*: -1}"
            while [[ $# -gt 0 ]]; do
                [[ "$1" == "-O" ]] && out="$2"
                [[ "$1" == "-P" ]] && dir="$2"
                shift
            done
            case "${url}" in
                *.dat) [[ "${GEO_MODE}" == ok ]] || return 8; printf new >"${out}" ;;
                *.dat.sha256sum) printf "%s  x\n" "${GEO_NEW_SUM}" >"${out}" ;;
                *.zip) printf zip >"${dir}/${url##*/}" ;;
                *) : >"${dir}/${url##*/}" ;;
            esac
        }
        installXray 1 false
        echo "rc=$?"' 2>&1
}
ixOut=$(run_ix ok)
assert_contains "${ixOut}" "rc=0" "installXray：geo 下到时安装成功"
assert_equals "new new" "$(cat "${IX_DIR}/geosite.dat" "${IX_DIR}/geoip.dat" | fold -w 3 | paste -sd' ' -)" "installXray：两个 geo 文件都就位"
assert_equals "no" "$(grep -q 'GEO_INSTALL_SKIPPED\|curl-called' <<<"${ixOut}" && echo yes || echo no)" "installXray：geo 下到时不告警，也不查 GitHub API"
ixOut=$(run_ix fail)
assert_contains "${ixOut}" "rc=0" "installXray：geo 下载失败不中止安装"
assert_contains "${ixOut}" "GEO_DOWNLOAD_FAILED" "installXray：geo 下载失败报出是哪个文件"
assert_contains "${ixOut}" "GEO_INSTALL_SKIPPED" "installXray：geo 下载失败说明后果与补救"
assert_equals "yes old" "$([[ -f "${IX_DIR}/xray" ]] && echo yes || echo no) $(cat "${IX_DIR}/geosite.dat")" "installXray：geo 下载失败时内核照常就位，已有的 geo 不动"
assert_equals "0" "$(find "${IX_DIR}" -maxdepth 1 -name 'geo-update.*' | wc -l | tr -d ' ')" "installXray：geo 下载失败不留暂存目录"
ixMissingDigest=$(run_ix ok "")
assert_equals "rc=1 XRAY_DIGEST_MISSING no" "$(grep -oE 'rc=[0-9]+|XRAY_DIGEST_MISSING' <<<"${ixMissingDigest}" | sort -r | paste -sd' ' -) $([[ -e "${IX_DIR}/xray" || -e "${IX_DIR}/Xray-linux-64.zip" || -n "$(find "${IX_DIR}" -maxdepth 1 -name '.fetch.*')" ]] && echo yes || echo no)" \
    "installXray：取不到 .dgst 里的哈希就不装（同 sing-box 拿不到 digest），下载的包连同暂存目录删掉"
ixOut=$(run_ix ok "$(printf '%064d' 0)" </dev/null)
assert_contains "${ixOut}" "rc=1" "installXray：哈希对不上不装"
assert_equals "" "$(grep -F 'command not found' <<<"${ixMissingDigest}${ixOut}")" "installXray：哈希缺失或不匹配时没有 command not found"
# 菜单 1 / 2 里答应升级：新的在暂存目录里取齐才换，读安装态时二进制一直在（挪走了的话带旁挂 sing-box 的机器会被读成 sing-box 内核，
# 随后给 17 选端口时不把旁挂 TUIC 的 UDP 端口算占用）
find "${IX_DIR}" -type f -delete
printf '#!/bin/sh\necho "Xray 26.3.27"\n' >"${IX_DIR}/xray" && chmod +x "${IX_DIR}/xray"
ixOut=$(env IX_FN="${IX_FN}" IX_DIR="${IX_DIR}" IX_DGST="$(printf zip | { sha256sum 2>/dev/null || shasum -a 256; } | awk '{print $1}')" bash -c '
    source lib/utils.sh
    eval "${IX_FN}"
    XRAY_DIR="${IX_DIR}" XRAY_BIN="${IX_DIR}/xray" release=debian xrayCoreCPUVendor=Xray-linux-64 wgetShowProgressStatus= totalProgress=1 lastInstallationConfig=
    readInstallType() { echo "read:$([[ -f "${XRAY_BIN}" ]] && echo bin || echo nobin)"; }
    resolveXrayVersion() { echo v26.11.9; }
    extractXrayHash() { echo "${IX_DGST}"; }
    echoContent() { :; }; t() { :; }; fetchGeoFiles() { :; }
    isYesInput() { [[ "$1" == y ]]; }
    unzip() { : >"${*: -1}/xray"; }
    wget() { local dir= url="${*: -1}"; while [[ $# -gt 0 ]]; do [[ "$1" == "-P" ]] && dir="$2"; shift; done; printf zip >"${dir}/${url##*/}"; }
    installXray 1 false <<<y
    echo "rc=$?"' 2>&1 | paste -sd' ' -)
assert_equals "read:bin rc=0|nobak|0" "${ixOut}|$([[ -e "${IX_DIR}/xray.update-bak" ]] && echo bak || echo nobak)|$(find "${IX_DIR}" -maxdepth 1 -name '.fetch.*' | wc -l | tr -d ' ')" \
    "installXray（已装、答应升级）：只读一次安装态、读到的是装着的；换完备份与暂存目录都删掉"
# 装机流程里答应升级、下载时掉线：在用的二进制没动过，轮到装机那条守卫拉回服务时它就在原处
find "${IX_DIR}" -type f -delete
printf '#!/bin/sh\necho "Xray 26.3.27"\n' >"${IX_DIR}/xray" && chmod +x "${IX_DIR}/xray"
env IX_FN="${IX_FN}"$'\n'"$(sed -n '/^coreUpgradeAbort() {/,/^}/p' install.sh)" IX_DIR="${IX_DIR}" bash -c '
    source lib/utils.sh
    eval "${IX_FN}"
    XRAY_DIR="${IX_DIR}" XRAY_BIN="${IX_DIR}/xray" release=debian xrayCoreCPUVendor=Xray-linux-64 wgetShowProgressStatus= totalProgress=1 lastInstallationConfig=
    readInstallType() { :; }; resolveXrayVersion() { echo v26.11.9; }
    echoContent() { :; }; t() { :; }
    isYesInput() { [[ "$1" == y ]]; }
    wget() { kill -HUP "${BASHPID}"; sleep 2; }
    flowRestore() { echo "restore sees $("${XRAY_BIN}" 2>/dev/null || echo nothing)" >"${IX_DIR}/calls"; }
    (exitGuardPush flowRestore; installXray 1 false <<<y)' >/dev/null 2>&1
assert_equals "restore sees Xray 26.3.27|nobak" "$(cat "${IX_DIR}/calls" 2>/dev/null)|$([[ -e "${IX_DIR}/xray.update-bak" ]] && echo bak || echo nobak)" \
    "installXray（装机里答应升级、下载时掉线）：装机流程拉回服务时旧二进制在原处，不留备份"
# 升级内核的下载被 KILL 或断电打断（守卫跑不到）：旧二进制留在 .update-bak 名下没人放回，重启后起不来、菜单读成没装。进菜单时放回去
CUR_FN=$(sed -n '/^coreUpgradeRecover() {/,/^}/p' install.sh)
CUR_ROOT="${MOCK_ROOT}/coreupgraderecover"
rm -rf "${CUR_ROOT}" && mkdir -p "${CUR_ROOT}/xray" "${CUR_ROOT}/sing-box"
echo old-xray >"${CUR_ROOT}/xray/xray.update-bak"
echo new-sb >"${CUR_ROOT}/sing-box/sing-box" && echo old-sb >"${CUR_ROOT}/sing-box/sing-box.update-bak"
_out=$(env PROXY_AGENT_DIR="${CUR_ROOT}" CUR_FN="${CUR_FN}" V2RAY_LANG=zh_CN bash -c '
    source lib/i18n.sh; source lib/constants.sh; source lib/utils.sh
    eval "${CUR_FN}"
    coreUpgradeRecover' 2>&1)
assert_equals "old-xray|gone|1" "$(cat "${CUR_ROOT}/xray/xray" 2>/dev/null)|$([[ -e "${CUR_ROOT}/xray/xray.update-bak" ]] && echo left || echo gone)|$(grep -c "已把更新前的二进制放回：${CUR_ROOT}/xray/xray" <<<"${_out}")" \
    "升级被打断（二进制不在、备份在）：进菜单时把备份放回去并说一声"
assert_equals "new-sb|old-sb" "$(cat "${CUR_ROOT}/sing-box/sing-box")|$(cat "${CUR_ROOT}/sing-box/sing-box.update-bak")" \
    "升级被打断的恢复：二进制在的那个内核不动（新的已经装上，备份留给下次升级覆盖）"
CUR_ENTRY=$(sed -n '/^checkCPUVendor$/,/^readInstallType$/p' install.sh)
run_recover_entry() {
    local dir="${CUR_ROOT}/entry"
    mkdir -p "${dir}"
    rm -f "${dir}/xray"
    echo old >"${dir}/xray.update-bak"
    env XRAY_BIN="${dir}/xray" SINGBOX_BIN="${dir}/sing-box" DRY_RUN="$1" CUR_FN="${CUR_FN}" CUR_ENTRY="${CUR_ENTRY}" bash -c '
        source lib/utils.sh
        checkCPUVendor() { :; }; echoContent() { :; }; t() { :; }
        readInstallType() { if [[ -f "${XRAY_BIN}" ]]; then cat "${XRAY_BIN}"; else echo absent; fi; }
        eval "${CUR_FN}"; eval "${CUR_ENTRY}"
        [[ ! -f "${XRAY_BIN}.update-bak" ]] || echo backup' _ "${@:2}"
}
assert_equals "old" "$(run_recover_entry 0)" "进菜单：第一次读安装态时已放回中断升级留下的二进制"
assert_equals "absent backup" "$(run_recover_entry 1 | paste -sd' ' -)" "DRY_RUN=1 无参数：保留升级备份原位"
for _arg in --dry-run -n UpdateGeo doctor; do
    assert_equals "absent backup" "$(run_recover_entry 0 "${_arg}" | paste -sd' ' -)" "${_arg} 入口：保留升级备份原位"
done
assert_equals "new new" "$(geo_files)" "updateGeoSite：成功后两个 geo 文件都换成新版"
assert_equals "0" "$(geo_staging_left)" "updateGeoSite：成功后不留暂存目录"

echo ""

# ============================================================================
# 测试：releaseAssetSHA256——sing-box 不发校验和文件，安装只靠 releases 响应里资产的 digest
# ============================================================================

echo -e "${YELLOW}=== 测试 readValidPort ===${NC}"

PORT_FN=$(sed -n '/^readValidPort() {/,/^}/p' install.sh)
assert_not_empty "${PORT_FN}" "readValidPort：抽到函数原文"
# 子 shell 里跑：$1 是喂给 read 的输入，其余原样传给 readValidPort；成功打印端口，失败打印 rc=1
run_read_port() (
    echoContent() { :; }
    t() { :; }
    randomNum() { echo "rand:$1-$2"; }
    eval "${PORT_FN}"
    local input="$1" got=
    shift
    if readValidPort "" got "$@" <<<"${input}"; then echo "${got}"; else echo "rc=1"; fi
)
assert_equals "443" "$(run_read_port 443 RANDOM 10000 60000)" "readValidPort：随机区间外的合法端口照收（sing-box Reality 要能选 443）"
assert_equals "rand:10000-60000" "$(run_read_port '' RANDOM 10000 60000)" "readValidPort：回车在给定区间里随机"
assert_equals "443" "$(run_read_port '' 443)" "readValidPort：回车取默认值"
assert_equals "0443" "$(run_read_port '' 0443)" "readValidPort：回车逐字交回调用方传入的默认值"
assert_equals "65535" "$(run_read_port 65535 RANDOM 10000 30000)" "readValidPort：65535 合法"
assert_equals "rc=1" "$(run_read_port 65536 RANDOM 10000 30000)" "readValidPort：超过 65535 拒绝"
assert_equals "rc=1" "$(run_read_port 18446744073709551616 RANDOM 10000 30000)" "readValidPort：超长数字不靠算术溢出混过去"
assert_equals "rc=1" "$(run_read_port 0443 443)" "readValidPort：前导 0 拒绝"
assert_equals "rc=1" "$(run_read_port 44a 443)" "readValidPort：非数字拒绝"
assert_equals "rc=1" "$(run_read_port '')" "readValidPort：空输入且无默认值拒绝"

echo ""

echo -e "${YELLOW}=== 测试 customPortFunction ===${NC}"

CUSTOM_PORT_FN=$(sed -n '/^customPortFunction() {/,/^}/p;/^isYesInput() {/,/^}/p' install.sh lib/utils.sh)
assert_not_empty "${CUSTOM_PORT_FN}" "customPortFunction：抽到函数原文"
PICK_PORT_FNS=$(sed -n '/^configuredPorts() {/,/^}/p;/^corePortEntries() {/,/^}/p;/^corePortExtras() {/,/^}/p;/^portsTakenFor() {/,/^}/p;/^pickInboundPort() {/,/^}/p' install.sh)
# 子 shell 里跑：$1 currentPort，$2 lastInstallationConfig，$3 喂给 read 的输入；打印最终的 port
run_custom_port() (
    echoContent() { :; }
    allowPort() { :; }
    checkDNSIP() { :; }
    removeNginxDefaultConf() { :; }
    checkPortOpen() { :; }
    handleXray() { :; }
    t() { printf '%s' "$1"; }
    eval "${PORT_FN}"
    eval "${PICK_PORT_FNS}"
    listeningPorts() { :; }
    subscribeConfPort() { :; }
    eval "${CUSTOM_PORT_FN}"
    currentPort="$1" lastInstallationConfig="$2" customPort= port=
    customPortFunction <<<"$3" >/dev/null
    echo "${port}"
)
assert_equals "8443" "$(run_custom_port 8443 '' y)" "customPortFunction：答 y 沿用上次端口"
assert_equals "8443" "$(run_custom_port 8443 '' Y)" "customPortFunction：答 Y 也算沿用"
assert_equals "443" "$(run_custom_port 8443 '' $'\n')" "customPortFunction：直接回车不沿用，接着问端口（回车取 443），port 不会留空"
assert_equals "2053" "$(run_custom_port 8443 '' $'n\n2053')" "customPortFunction：答 n 后输入新端口"
assert_equals "8443" "$(run_custom_port 8443 true '')" "customPortFunction：沿用上次配置时不问、直接用上次端口"
assert_equals "443" "$(run_custom_port '' '' $'\n')" "customPortFunction：首装直接问端口"

echo ""

echo -e "${YELLOW}=== 测试 端口池与查重 ===${NC}"

PP_FNS="${PORT_FN}
${PICK_PORT_FNS}
${CUSTOM_PORT_FN}
$(awk 'f && /^[a-zA-Z_][a-zA-Z0-9_]*\(\) \{/ {exit} /^writeHttpRedirectNginxConf\(\) \{/ {f=1} f' install.sh)
$(sed -n '/^realityLocalOn443() {/,/^}/p;/^httpRedirectTarget() {/,/^}/p' install.sh)"
PP_ROOT="${MOCK_ROOT}/portpool"
# pp_run CODE → 在安装根指向 PP_ROOT 的干净 bash 里跑抽出的原文；LIVE_TCP / LIVE_UDP 是桩掉的本机监听
pp_run() {
    env PROXY_AGENT_DIR="${PP_ROOT}" PP_FNS="${PP_FNS}" LIVE_TCP="${LIVE_TCP:-}" LIVE_UDP="${LIVE_UDP:-}" bash -c '
        source lib/constants.sh; source lib/utils.sh; source lib/protocol-registry.sh
        eval "${PP_FNS}"
        listeningPorts() { if [[ "$1" == "tcp" ]]; then printf "%s\n" ${LIVE_TCP}; else printf "%s\n" ${LIVE_UDP}; fi; }
        t() { printf "%s" "$1"; }
        echoContent() { :; }
        allowPort() { :; }
        checkDNSIP() { :; }; removeNginxDefaultConf() { :; }; checkPortOpen() { :; }; handleXray() { :; }
        nginxConfigPath="${PROXY_AGENT_DIR}/nginx/"
        '"$1" 2>/dev/null
}
pp_reset() {
    rm -rf "${PP_ROOT}"
    mkdir -p "${PP_ROOT}/xray/conf" "${PP_ROOT}/sing-box/conf/config" "${PP_ROOT}/nginx"
}
pp_xray() { printf '%s\n' "$2" >"${PP_ROOT}/xray/conf/$1"; }
pp_sb() { printf '%s\n' "$2" >"${PP_ROOT}/sing-box/conf/config/$1"; }
PP_XRAY_PICK='pickInboundPort "${ID}" "${OLD}" "${XRAY_CONF_DIR}" "${KEEP}" "${SKIP}" ${EXTRA} <<<"${IN}"'
PP_SB_PICK='pickInboundPort "${ID}" "${OLD}" "${SINGBOX_FRAGMENT_DIR}" "${KEEP}" "" <<<"${IN}"'
# pp_pick xray|sb ID OLD KEEP SKIP EXTRA INPUT → pickInboundPort 选出的端口
pp_pick() {
    local code=${PP_XRAY_PICK}
    [[ "$1" == "sb" ]] && code=${PP_SB_PICK}
    pp_run "ID='$2' OLD='$3' KEEP='$4' SKIP='$5' EXTRA='$6' IN=\$'$7'; ${code}"
}

pp_reset
assert_equals "443" "$(pp_pick xray 7 '' '' '' '' '')" "端口池：空机器回车取 443"
assert_equals "8443" "$(LIVE_TCP=443 pp_pick xray 7 '' '' '' '' '')" "端口池：443 被别的程序占着，回车取 8443"
assert_equals "2083" "$(LIVE_TCP='443 8443 2053' pp_pick xray 7 '' '' '' '' '')" "端口池：按 443 8443 2053 2083 的顺序取第一个空的"
_ppRandom=$(LIVE_TCP='443 8443 2053 2083 2087 2096' pp_pick xray 7 '' '' '' '' '')
assert_equals "yes" "$([[ ${_ppRandom:-0} -ge 10000 && ${_ppRandom:-0} -le 30000 ]] && echo yes || echo no)" "端口池：六个全被占，回车落回 10000-30000 随机（${_ppRandom}）"
_ppRandom=$(pp_pick sb 1 '' '' '' '' '')
assert_equals "yes" "$([[ ${_ppRandom:-0} -ge 10000 && ${_ppRandom:-0} -le 30000 ]] && echo yes || echo no)" "端口池：VLESS WS 不进池，空机器回车也是随机（${_ppRandom}）"
assert_equals "2053" "$(pp_pick xray 7 '' '' '' '' '2053')" "端口池：手输的空闲端口照收"
assert_equals "443" "$(LIVE_TCP=8443 pp_pick xray 7 '' '' '' '' '8443\n')" "端口池：手输撞上已占端口要重问，再回车取默认"
assert_equals "PROMPT:PORT_PROMPT_DEFAULT VLESS+Reality+Vision 443|443" "$(pp_run 'exec 2>&1; t() { echo "$*"; }; readValidPort() { echo "PROMPT:$1"; port=$3; }; pickInboundPort 7 "" "${XRAY_CONF_DIR}" "" "" </dev/null' | grep -E '^(PROMPT:|[0-9]+$)' | paste -sd'|' -)" "端口提问：写明是哪个协议的端口（7）"
assert_equals "PROMPT:PORT_PROMPT_RANDOM VLESS+WS[TLS]" "$(pp_run 'exec 2>&1; t() { echo "$*"; }; readValidPort() { echo "PROMPT:$1"; port=23456; }; pickInboundPort 1 "" "${SINGBOX_FRAGMENT_DIR}" "" "" </dev/null' | grep -m1 '^PROMPT:')" "端口提问：不进池的协议也写明协议名（1）"

pp_xray 07_VLESS_vision_reality_inbounds.json '{"inbounds":[{"tag":"dokodemo-in-VLESSReality","port":443,"protocol":"dokodemo-door"},{"listen":"127.0.0.1","port":45987,"protocol":"vless"}]}'
pp_xray 04_trojan_TCP_inbounds.json '{"inbounds":[{"listen":"127.0.0.1","port":8443,"protocol":"trojan"}]}'
assert_equals "8443" "$(LIVE_TCP=443 pp_pick xray 12 '' '' '' '' '')" "查重：7 的对外端口算占用，只听回环的回落入站不算"
assert_equals "443" "$(LIVE_TCP=443 pp_pick xray 7 443 '' '' '' 'y')" "查重：自己的旧端口可沿用，旧 Xray 还占着它也不算外来占用"
assert_equals "443" "$(LIVE_TCP=443 pp_pick xray 12 '' ',12,' '' '' '')" "查重：非追加安装里没选的协议随后会被删，旧端口不算占用"
assert_equals "8443" "$(pp_pick xray 12 '' '' '' '' '')" "查重：KEEP 为空时目录里别的协议的旧端口都算占用"

pp_reset
pp_xray 02_VLESS_TCP_inbounds.json '{"inbounds":[{"port":8443,"protocol":"vless"}]}'
assert_equals "8443" "$(pp_pick xray 7 '' '' ',0,' 443 '')" "查重：0 本次选定的端口还没落盘，按 EXTRA 算占用；0 的旧文件不作数"
assert_equals "8443" "$(pp_pick xray 7 443 '' ',0,' 443 '')" "查重：7 的旧端口已被这次的 0 拿走，不再问沿用，回车取下一个"
assert_equals "2053" "$(pp_pick xray 7 2053 '' ',0,' 443 'y')" "查重：旧端口空着，答 y 沿用"
assert_equals "2053" "$(pp_run 'lastInstallationConfig=true; pickInboundPort 7 2053 "${XRAY_CONF_DIR}" "" ",0," 443 <<<""')" "查重：沿用上次配置时不问、直接用旧端口"

pp_reset
pp_sb 13_anytls_inbounds.json '{"inbounds":[{"type":"anytls","listen":"::","listen_port":443}]}'
assert_equals "8443" "$(LIVE_TCP=443 pp_pick sb 0 '' ',0,13,' '' '' '')" "sing-box：会留下的 13 在 443，0 默认取 8443"
assert_equals "443" "$(LIVE_TCP=443 pp_pick sb 0 '' ',0,' '' '' '')" "sing-box：13 这次不装、sing-box 还在跑旧配置占着 443，0 照样默认 443"
assert_equals "443" "$(pp_pick sb 6 '' '' '' '' '')" "sing-box：TCP 的 443 不挡 Hysteria2 的 443/udp"
assert_equals "8443" "$(LIVE_UDP=443 pp_pick sb 6 '' '' '' '' '')" "sing-box：443/udp 被别的程序占着，Hysteria2 默认 8443"
pp_sb 06_hysteria2_inbounds.json '{"inbounds":[{"type":"hysteria2","listen":"::","listen_port":443}]}'
assert_equals "8443" "$(pp_pick sb 9 '' '' '' '' '')" "sing-box：Hysteria2 占了 443/udp，TUIC 默认 8443"
assert_equals "8443" "$(pp_pick sb 10 '' ',6,10,' '' '' '')" "sing-box：naive 同时听 TCP 和 UDP，TCP 443 空着、UDP 443 被占也要避开"
assert_equals "443" "$(LIVE_UDP=443 pp_pick sb 6 443 '' '' '' 'y')" "sing-box：Hysteria2 沿用自己的 443/udp"
pp_sb 11_VMess_HTTPUpgrade_inbounds.json '{"inbounds":[{"type":"vmess","listen":"127.0.0.1","listen_port":31306}]}'
printf 'server {\n\tlisten 8443 so_keepalive=on ssl;http2 on;\n}\n' >"${PP_ROOT}/nginx/sing_box_VMess_HTTPUpgrade.conf"
assert_equals "2053" "$(pp_pick sb 4 '' '' '' '' '')" "sing-box：11 的对外端口在 nginx 配置里，也算占用"
assert_equals "2053" "$(LIVE_TCP=8443 pp_pick sb 4 '' '' '' '' '')" "sing-box：nginx 为 11 占着的端口不当外来占用重复算，结果不变"

# 「添加新端口」的附加端口：文件重装不删，Xray 停着时 /proc 里看不到，按文件算占用；换到 sing-box 时它们随 Xray 删，不算
pp_reset
assert_equals "rc=0" "$(env PROXY_AGENT_DIR="${PP_ROOT}" PP_FNS="${PP_FNS}" bash -c 'source lib/constants.sh; eval "${PP_FNS}"
    jq() { echo "jq: command not found" >&2; return 127; }; corePortExtras tcp; corePortExtras udp; echo "rc=$?"' 2>&1 | paste -sd'|' -)" \
    "corePortExtras：一个附加端口片段都没有时不调 jq（全新机器上记放行起点时 jq 还没装）"
pp_xray 02_VLESS_TCP_inbounds.json '{"inbounds":[{"port":443,"protocol":"vless"}]}'
pp_xray 02_dokodemodoor_inbounds_8443.json '{"inbounds":[{"port":8443,"protocol":"dokodemo-door"}]}'
pp_xray 02_dokodemodoor_inbounds_2053_default.json '{"inbounds":[{"port":2053,"protocol":"dokodemo-door"}]}'
pp_xray 02_dokodemodoor_inbounds_hysteria_8443.json '{"inbounds":[{"port":8443,"protocol":"dokodemo-door"}]}'
pp_xray 02_dokodemodoor_inbounds_2096.json '{'
assert_equals "2053,8443|8443|rc=0" "$(pp_run 'corePortExtras tcp | paste -sd, -; corePortExtras udp | paste -sd, -; corePortExtras tcp >/dev/null; echo "rc=$?"' | paste -sd'|' -)" \
    "corePortExtras：TCP 的附加端口与转给 Hysteria2 的 UDP 那份分开列，读不出端口的文件跳过"
pp_xray 02_dokodemodoor_inbounds_alias.json '{"inbounds":[{"port":8443}]}'
pp_xray 02_dokodemodoor_inbounds_string.json '{"inbounds":[{"port":"8443"}]}'
assert_equals "2053,8443,8443|8443" "$(pp_run 'corePortExtras tcp | paste -sd, -; corePortExtras udp | paste -sd, -' | paste -sd'|' -)" \
    "corePortExtras：重复数字逐片段输出，字符串只进菜单"
rm -f "${PP_ROOT}/xray/conf/02_dokodemodoor_inbounds_"{alias,string}.json
PP_INUSE_FN=$(sed -n '/^proxyPortsInUse() {/,/^}/p' install.sh)
assert_equals "443/tcp 2053/tcp 8443/tcp 8443/udp" "$(pp_run "${PP_INUSE_FN}"$'\n''subscribeConfPort() { :; }; proxyPortsInUse | paste -sd" " -')" \
    "proxyPortsInUse：附加端口也在表里（删掉后收回放行、回滚后补放行、doctor 的对账都按这张表）"
assert_equals "2083" "$(pp_pick xray 7 '' '' '' '' '')" "附加端口：Xray 停着时也算占用，7 回车取的默认跳过 8443 与 2053"
assert_equals "2083" "$(pp_pick xray 7 '' '' '' '' '2053\n')" "附加端口：手输附加端口的号要重问"
assert_equals "443" "$(pp_pick xray 17 '' '' '' '' '8443\n')" "附加端口：转给 Hysteria2 的那份占着 8443/udp，17 手输它要重问"
assert_equals "2053" "$(pp_pick xray 17 '' '' '' '' '2053')" "附加端口：只听 TCP 的 2053 不挡 17 的 UDP"
assert_equals "8443" "$(pp_pick sb 7 '' '' '' '' '8443')" "附加端口：换到 sing-box 时它们随 Xray 一起删，不算占用"

# SS2022 自己问端口：这次安装里别的协议刚选走的端口还没人听，也要按配置拦下，不然两个入站同端口、sing-box 起不来
PP_SS_FN=$(sed -n '/^initSS2022Config() {/,/^}/p;/^portAvailable() {/,/^}/p' install.sh)
PP_SS_CODE='t() { echo "$*"; }; echoContent() { [[ "$2" != *PORT_TAKEN* ]] || echo "${2# ---> }"; }
    randomFreePort() { local n; n=$(($(cat "${PROXY_AGENT_DIR}/free" 2>/dev/null || echo 20000) + 1)); echo "${n}" | tee "${PROXY_AGENT_DIR}/free"; }
    singBoxConfigPath="${SINGBOX_FRAGMENT_DIR}/" ss2022Method=2022-blake3-aes-128-gcm ss2022ServerKey=k
    initSS2022Config "${KEEP}" <<<"${IN}"; echo "port=${ss2022Port}"'
# pp_ss INPUT [KEEP] → initSS2022Config 选出的端口，前面带上「已被占用」的提示；回车的默认值依次是 20001、20002……
pp_ss() {
    rm -f "${PP_ROOT}/free"
    pp_run "${PP_SS_FN}"$'\n'"IN=\$'$1' KEEP='${2:-}'; ${PP_SS_CODE}" | paste -sd'|' -
}
pp_reset
pp_sb 07_VLESS_vision_reality_inbounds.json '{"inbounds":[{"type":"vless","listen":"::","listen_port":443}]}'
pp_sb 09_tuic_inbounds.json '{"inbounds":[{"type":"tuic","listen":"::","listen_port":20001}]}'
assert_equals "PORT_TAKEN 443|port=23456" "$(pp_ss '443\n23456')" "SS2022：手输 7 刚选走的 443（内核停着、没人听）要重问"
assert_equals "PORT_TAKEN 20001|port=20002" "$(pp_ss '')" "SS2022：回车的默认值撞上配置里的端口就换一个再问，stdin 关着也不空转"
assert_equals "port=443" "$(pp_ss '443' ',14,')" "SS2022：这次不留的协议随后会删，它的旧端口不算占用"
pp_sb 14_ss2022_inbounds.json '{"inbounds":[{"listen_port":31000,"password":"k","method":"2022-blake3-aes-128-gcm"}]}'
assert_equals "port=31000" "$(pp_ss 'y')" "SS2022：答 y 沿用上次的端口，不再问"
assert_equals "1" "$(grep -c '^ *initSS2022Config "${portKeep}"$' install.sh)" "SS2022：装机流程把这次留下的协议传给它"

pp_reset
pp_xray 07_VLESS_vision_reality_inbounds.json '{"inbounds":[{"port":443,"protocol":"dokodemo-door"}]}'
pp_cpf() { pp_run "currentPort= customPort= lastInstallationConfig= port= selectCustomInstallType='$1'; customPortFunction <<<\$'$2' >/dev/null; echo \"\${port}\""; }
assert_equals "443" "$(LIVE_TCP=443 pp_cpf ',0,7,' '')" "customPortFunction：7 已在 443、旧 Xray 还占着它，带域名重装时 0 照样默认 443"
assert_equals "443" "$(pp_cpf '' '')" "customPortFunction：全装同样 0 优先"
assert_equals "443" "$(pp_cpf ',0,7,' '443')" "customPortFunction：手填 443 也收，7 的旧端口不挡 0"
rm -f "${PP_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json"
assert_equals "8443" "$(LIVE_TCP=443 pp_cpf ',0,' '')" "customPortFunction：443 被别的程序占着才让到 8443"

pp_redirect() { pp_run "domain=example.com port='$1'; writeHttpRedirectNginxConf; cat \"\${nginxConfigPath}http_redirect.conf\" 2>/dev/null || echo absent"; }
pp_reset
assert_contains "$(pp_redirect 443)" 'return 301 https://example.com$request_uri;' "80 跳转：0 在 443 时跳到不带端口的 https"
assert_contains "$(pp_redirect 443)" 'listen 80;' "80 跳转：监听 80"
assert_contains "$(pp_redirect 8443)" 'return 301 https://example.com:8443$request_uri;' "80 跳转：0 不在 443 时带上端口"
# 这个块常是 :80 唯一的 server：别的 Host（含不带 Host 的 HTTP/1.0）也会落进来，要先断开再谈跳转
assert_contains "$(pp_redirect 443)" $'\tif ($http_host !~* "^example\\.com(:80)?$") {\n\t\treturn 444;\n\t}\n\treturn 301' "80 跳转：只有 Host 是本域名才跳，其余 444 断开（看 \$http_host，点号转义）"
assert_equals "absent" "$(LIVE_TCP=80 pp_redirect 443)" "80 跳转：80 被别的程序占着就不写，上一条写下的旧文件也删掉"
assert_equals "absent" "$(pp_redirect 80)" "80 跳转：0 自己就在 80 上时不写"
# 0 不在 443、443 上是目标为本机域名的 Reality：浏览器开 https://域名 看到的就是这个站，80 跳过去才和普通网站一样
pp_dest() { printf 'server {\n    listen 127.0.0.1:31305 ssl;\n    server_name %s;\n}\n' "$1" >"${PP_ROOT}/nginx/reality_dest.conf"; }
_ppLocal='{"inbounds":[{"port":443,"protocol":"dokodemo-door"},{"port":45987,"streamSettings":{"realitySettings":{"target":"127.0.0.1:31305"}}}]}'
_ppWith='return 301 https://example.com:8443$request_uri;'
_ppBare='return 301 https://example.com$request_uri;'
pp_reset; pp_dest example.com; pp_xray 07_VLESS_vision_reality_inbounds.json "${_ppLocal}"
assert_contains "$(pp_redirect 8443)" "${_ppBare}" "80 跳转：0 在 8443、443 上是目标为本机域名的 Reality 时跳 443（不带端口）"
pp_dest other.example.com
assert_contains "$(pp_redirect 8443)" "${_ppWith}" "80 跳转：本机目标站应答的是别的域名时照旧带端口"
pp_dest example.com; pp_xray 07_VLESS_vision_reality_inbounds.json "${_ppLocal/443/2053}"
assert_contains "$(pp_redirect 8443)" "${_ppWith}" "80 跳转：Reality 不在 443 时照旧带端口"
pp_xray 07_VLESS_vision_reality_inbounds.json "${_ppLocal/127.0.0.1:31305/www.example.org:443}"
assert_contains "$(pp_redirect 8443)" "${_ppWith}" "80 跳转：Reality 的目标是别人的站时照旧带端口（443 上出的不是这个域名的证书）"
rm -f "${PP_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json"
pp_xray 12_VLESS_XHTTP_inbounds.json '{"inbounds":[{"port":443,"streamSettings":{"realitySettings":{"target":"127.0.0.1:31305"}}}]}'
assert_contains "$(pp_redirect 8443)" "${_ppBare}" "80 跳转：443 上是 12 的 Reality、目标是本机域名时也跳 443"
rm -f "${PP_ROOT}/nginx/reality_dest.conf"
assert_contains "$(pp_redirect 8443)" "${_ppWith}" "80 跳转：没有本机目标站（reality_dest.conf）时照旧带端口"
# 跳转目标的对账：Reality 的目标或端口、0 的端口变了之后，Xray 启动前把 http_redirect.conf 改过来（原文执行，nginx 是桩）。
# run_hr TARGET PORT0 → 现在跳 TARGET（none 不建文件）、0 的端口是 PORT0（none 不建入站）；打印提示、rc、444 的行数、跳转行、nginx 收到的命令
HR_FN=$(sed -n '/^nginxConfSed() {/,/^}/p;/^realityLocalOn443() {/,/^}/p;/^httpRedirectTarget() {/,/^}/p;/^ensureHttpRedirectTarget() {/,/^}/p' install.sh)
assert_equals "4" "$(grep -cE '^(nginxConfSed|realityLocalOn443|httpRedirectTarget|ensureHttpRedirectTarget)\(\) \{$' <<<"${HR_FN}")" "80 跳转的对账：抽到四个函数原文"
run_hr() {
    rm -f "${PP_ROOT}/nginx.log" "${PP_ROOT}/nginx/http_redirect.conf" "${PP_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json"
    [[ "$1" == none ]] || printf 'server {\n\tlisten 80;\n\tserver_name example.com;\n\tif ($http_host !~* "^example\\.com(:80)?$") {\n\t\treturn 444;\n\t}\n\treturn 301 %s$request_uri;\n}\n' "$1" >"${PP_ROOT}/nginx/http_redirect.conf"
    [[ "$2" == none ]] || pp_xray 02_VLESS_TCP_inbounds.json "{\"inbounds\":[{\"port\":$2}]}"
    env PROXY_AGENT_DIR="${PP_ROOT}" HR_FN="${HR_FN}" XF_RUNNING="${XF_RUNNING:-}" XF_T_RC="${XF_T_RC:-0}" bash -c '
        source lib/constants.sh; source lib/utils.sh
        eval "${HR_FN}"
        nginxConfigPath="${PROXY_AGENT_DIR}/nginx/"
        t() { printf "%s" "$1"; [[ $# -gt 1 ]] && printf " %s" "${@:2}"; return 0; }
        echoContent() { echo "$2"; }
        nginx() { echo "nginx $*" >>"${PROXY_AGENT_DIR}/nginx.log"; [[ "$1" != -t ]] || return "${XF_T_RC}"; }
        nginxPids() { [[ -z "${XF_RUNNING}" ]] || echo 42; }
        ensureHttpRedirectTarget; echo "rc=$?"
        grep -c "return 444;" "${nginxConfigPath}http_redirect.conf" 2>/dev/null
        sed -n "s/^[[:space:]]*return 301 //p" "${nginxConfigPath}http_redirect.conf" 2>/dev/null
        paste -sd, "${PROXY_AGENT_DIR}/nginx.log" 2>/dev/null || echo -
        ls "${nginxConfigPath}" | grep -c "fix.bak"' 2>&1 | paste -sd'|' -
}
pp_reset; pp_dest example.com; pp_xray 07_VLESS_vision_reality_inbounds.json "${_ppLocal}"
assert_equals ' ---> NGINX_HTTP_REDIRECT_TARGET https://example.com|rc=0|1|https://example.com$request_uri;|nginx -t,nginx -s reload|0' "$(XF_RUNNING=1 run_hr https://example.com:8443 8443)" \
    "80 跳转的对账（旧版装的）：443 上是目标为本机域名的 Reality，跳转从带端口改成 443，别的行不动，nginx 过 -t 后 reload"
assert_equals 'rc=0|1|https://example.com$request_uri;|-|0' "$(XF_RUNNING=1 run_hr https://example.com 8443)" "80 跳转的对账：已经对得上就不动，nginx 不碰"
pp_xray 07_VLESS_vision_reality_inbounds.json "${_ppLocal/127.0.0.1:31305/www.example.org:443}"
assert_equals ' ---> NGINX_HTTP_REDIRECT_TARGET https://example.com:8443|rc=0|1|https://example.com:8443$request_uri;|nginx -t|0' "$(run_hr https://example.com 8443)" \
    "80 跳转的对账：Reality 的目标换成了别人的站，跳转改回带 0 的端口（不改的话浏览器跟到 443 是证书错误）；nginx 没在跑就只改文件"
assert_equals ' ---> NGINX_HTTP_REDIRECT_TARGET https://example.com:2096|rc=0|1|https://example.com:2096$request_uri;|nginx -t|0' "$(run_hr https://example.com:8443 2096)" \
    "80 跳转的对账：0 换了端口，跳转跟着换"
assert_equals 'rc=0|1|https://example.com$request_uri;|nginx -t|0' "$(XF_RUNNING=1 XF_T_RC=1 run_hr https://example.com 8443)" "80 跳转的对账：改完 nginx -t 不过就逐字还原、不 reload、不留备份"
assert_equals 'rc=0|-|0' "$(run_hr none 8443)" "80 跳转的对账：没有 http_redirect.conf（80 被占、面板场景）时什么都不建"
assert_equals 'rc=0|1|https://example.com$request_uri;|-|0' "$(run_hr https://example.com none)" "80 跳转的对账：读不到 0 的端口时不动"
assert_contains "$(sed -n '/^handleXray() {/,/^}/p' install.sh)" "ensureHttpRedirectTarget" "handleXray start 前挂了 80 跳转的对账（Reality 换目标、换端口后重启核心就改过来）"
rm -rf "${PP_ROOT}"

echo ""

echo -e "${YELLOW}=== 测试 sing-box 合并后补默认域名解析器与本机封锁地址 ===${NC}"

DNS_FN=""
for _f in defaultDomainResolverInject isValidIP isValidDomain isLocalBlockedIP ipv6Hex; do
    _body=$(awk -v n="${_f}() {" 'f && /^[a-zA-Z_][a-zA-Z0-9_]*\(\) \{/ {exit} index($0, n) == 1 {f=1} f' install.sh)
    assert_not_empty "${_body}" "分流：抽到 ${_f} 原文"
    DNS_FN+="${_body}"$'\n'
done
DNS_DIR="${MOCK_ROOT}/sbdns/"
# 子 shell 里跑：$1 是要执行的命令
run_dns() (
    echoContent() { echo "$2" >>"${DNS_DIR}.log"; }
    t() { echo "$1"; }
    reloadCore() { echo reload >>"${DNS_DIR}.log"; }
    localGlobalAddrs() { echo '["203.0.113.9","2001:db8::9"]'; }
    singBoxConfigPath="${DNS_DIR}"
    eval "${DNS_FN}"
    eval "$1"
)
dns_reset() { rm -rf "${DNS_DIR}" "${DNS_DIR}.log"; mkdir -p "${DNS_DIR}"; }

# 合并后注入：两个以上 server 又没定 default_domain_resolver 才补 local；已有的值不碰
dns_inject() { dns_reset; echo "$1" >"${DNS_DIR}m.json"; run_dns "defaultDomainResolverInject '${DNS_DIR}m.json'" >/dev/null 2>&1; jq -c '{s: [.dns.servers[]? | .tag // "-"], r: .route.default_domain_resolver}' "${DNS_DIR}m.json"; }
assert_equals '{"s":["local","dnsRouting"],"r":"local"}' "$(dns_inject '{"dns":{"servers":[{"tag":"local","type":"local"},{"tag":"dnsRouting","type":"udp","server":"1.1.1.1"}]}}')" "注入：两个 server 缺解析器时指向 local"
assert_equals '{"s":["google","local"],"r":"google"}' "$(dns_inject '{"dns":{"servers":[{"tag":"google","type":"udp","server":"8.8.8.8"},{"tag":"local","type":"local"}]},"route":{"default_domain_resolver":"google"}}')" "注入：链式写的 google 不碰"
assert_equals '{"s":["local"],"r":null}' "$(dns_inject '{"dns":{"servers":[{"tag":"local","type":"local"}]}}')" "注入：单个 server 不补"
assert_equals '{"s":["a","b","local"],"r":"local"}' "$(dns_inject '{"dns":{"servers":[{"tag":"a","type":"udp","server":"8.8.8.8"},{"tag":"b","type":"udp","server":"1.1.1.1"}]}}')" "注入：没有 local 时补一个再指向它"

# sing-box 本机封锁按 IP 拒的地址：输入检查与 localBlockInject 的 ip_is_private + 0.0.0.0/8 + IPv4-mapped + 本机网卡地址一致
for _ip in 0.1.2.3 10.0.0.1 010.0.0.1 127.0.0.1 100.100.100.200 169.254.169.254 172.16.0.1 172.31.255.255 192.168.1.1 224.0.0.1 239.255.255.255 \
           :: ::1 fd00::1 FC00::1 fe80::1 febf::1 ff02::1 ::ffff:7f00:1 ::ffff:808:808 203.0.113.9 2001:DB8:0:0:0:0:0:9; do
    assert_equals 'blocked' "$(run_dns "isLocalBlockedIP '${_ip}'" >/dev/null 2>&1 && echo blocked || echo open)" "本机封锁地址：${_ip} 算封锁"
done
for _ip in 1.1.1.1 172.15.255.255 172.32.0.1 192.169.0.1 169.255.0.1 100.64.0.1 2606:4700::1111 fec0::1 64:ff9b::808:808 2001:db8::8; do
    assert_equals 'open' "$(run_dns "isLocalBlockedIP '${_ip}'" >/dev/null 2>&1 && echo blocked || echo open)" "本机封锁地址：${_ip} 不算"
done

rm -rf "${DNS_DIR}" "${DNS_DIR}.log"

echo ""

echo -e "${YELLOW}=== 测试 Xray 回退菜单 ===${NC}"

# GitHub 一页的前几条常是高于钉版的新版与预发布：回退只列不高于钉版的，选了哪个就装哪个
XV_FN=$(sed -n '/^xrayVersionManageMenu() {/,/^}/p;/^updateXray() {/,/^}/p;/^resolveXrayVersion() {/,/^}/p' install.sh)
assert_not_empty "${XV_FN}" "回退菜单：抽到函数原文"
XV_RELEASES='[{"tag_name":"v26.10.31","prerelease":false},{"tag_name":"v26.10.21","prerelease":false},{"tag_name":"v26.9.30","prerelease":true},{"tag_name":"v26.3.27","prerelease":false},{"tag_name":"v26.2.6","prerelease":false}]'
run_xv() {
    printf '%s\n' "$@" | env XV_FN="${XV_FN}" XV_RELEASES="${XV_RELEASES}" XV_CONF="${XV_CONF:-}" bash -c '
        source lib/utils.sh
        handleSingBox() {
            [[ "$1" != start ]] || jq -s "{inbounds: [.[].inbounds[]?]}" "${SINGBOX_FRAGMENT_DIR}"/*.json >"${SINGBOX_MERGED_CONFIG}"
        }
        echoContent() { printf "%s\n" "$2"; }
        t() { printf "%s\n" "$1"; }
        coreKind=1; totalProgress=1; XRAY_PINNED_VERSION=v26.3.27
        XRAY_CONF_DIR="${XV_CONF:-/nonexistent}"; HYSTERIA_XRAY_MIN_VERSION=26.11.9
        curl() { printf "%s" "${XV_RELEASES}"; }
        XRAY_BIN=/bin/echo
        readInstallType() { :; }; xrayReplaceWith() { echo "replace $1"; }
        eval "${XV_FN}"
        xrayVersionManageMenu 1' 2>&1
}
_out=$(run_xv 3 1 y)
assert_contains "${_out}" "replace v26.3.27" "回退菜单：第 1 个就是钉住的版本"
assert_equals "1:v26.3.27|2:v26.2.6" "$(grep -E '^[0-9]+:v' <<<"${_out}" | paste -sd'|' -)" "回退菜单：高于钉版的新版与预发布不在列表里"
assert_equals "" "$(grep '^replace ' <<<"$(run_xv 3 9)")" "回退菜单：序号越界不装"
assert_equals "" "$(grep '^replace ' <<<"$(run_xv 3 '1;x')")" "回退菜单：序号不是数字不装"
mkdir -p "${MOCK_ROOT}/xv_conf" && : >"${MOCK_ROOT}/xv_conf/17_hysteria_inbounds.json"
_out=$(XV_CONF="${MOCK_ROOT}/xv_conf" run_xv 3 1 y)
assert_equals "HY2_ROLLBACK_REFUSED|" "$(grep -o 'HY2_ROLLBACK_REFUSED' <<<"${_out}")|$(grep '^replace ' <<<"${_out}")" \
    "回退菜单：装着 17 时不回退到低于它最低要求的内核（配置检查照过，带 gecko 的客户端握手不上）"
for _choice in 2 10; do
    _out=$(XV_CONF="${MOCK_ROOT}/xv_conf" run_xv "${_choice}" n); _rc=$?
    assert_equals "1|HY2_ROLLBACK_REFUSED|" "${_rc}|$(grep -o HY2_ROLLBACK_REFUSED <<<"${_out}")|$(grep '^replace ' <<<"${_out}")" \
        "Xray 菜单 ${_choice} 装着 17：目标低于最低版本时在确认前报错"
done
rm -f "${MOCK_ROOT}/xv_conf/17_hysteria_inbounds.json"
_out=$(XV_CONF="${MOCK_ROOT}/xv_conf" run_xv 3 1 y)
assert_contains "${_out}" "replace v26.3.27" "回退菜单：没有原生的 17 时可直接回退 Xray（旁挂的 Hysteria2 不挡）"
rm -rf "${MOCK_ROOT}/xv_conf"

echo ""

echo -e "${YELLOW}=== 测试 ensureAlpineProcps ===${NC}"

PROCPS_FN=$(sed -n '/^ensureAlpineProcps() {/,/^}/p' install.sh)
assert_not_empty "${PROCPS_FN}" "ensureAlpineProcps：抽到函数原文"
# 子 shell 里跑：$1 release，$2 pgrep -V 的输出；调两次，打印实际调了几次包管理器
run_procps() (
    echoContent() { :; }
    pgrep() { echo "$PGREP_OUT"; }
    PGREP_OUT="$2"
    release="$1"
    installType="record_install"
    record_install() { echo "install $*" >>"${MOCK_ROOT}/procps.calls"; }
    rm -f "${MOCK_ROOT}/procps.calls"
    eval "${PROCPS_FN}"
    ensureAlpineProcps
    ensureAlpineProcps
    grep -c . "${MOCK_ROOT}/procps.calls" 2>/dev/null || echo 0
)
assert_equals "1" "$(run_procps alpine 'pgrep: unrecognized option')" "ensureAlpineProcps：Alpine 上是 BusyBox pgrep 时装 procps，同一次运行只装一次"
assert_equals "0" "$(run_procps alpine 'pgrep from procps-ng 4.0.4')" "ensureAlpineProcps：已有 procps 时不装"
assert_equals "0" "$(run_procps debian 'pgrep: unrecognized option')" "ensureAlpineProcps：非 Alpine 不装"

echo ""

echo -e "${YELLOW}=== 测试 releaseAssetSHA256 ===${NC}"

ASSET_FN=$(sed -n '/^releaseAssetSHA256() {/,/^}/p' install.sh)
assert_not_empty "${ASSET_FN}" "releaseAssetSHA256：抽到函数原文"
eval "${ASSET_FN}"
ASSET_JSON='[
 {"tag_name":"v1.15.0-alpha.1","assets":[{"name":"sing-box-1.15.0-alpha.1-linux-arm64.tar.gz","digest":"sha256:aaaa"}]},
 {"tag_name":"v1.14.2","assets":[
   {"name":"sing-box-1.14.2-linux-arm64.tar.gz","digest":"sha256:b43a"},
   {"name":"sing-box-1.14.2-linux-arm64-musl.tar.gz","digest":"sha256:6752"},
   {"name":"sing-box-1.14.2-linux-amd64.tar.gz","digest":null},
   {"name":"sing-box-1.14.2-linux-armv7.tar.gz","digest":"sha512:ffff"}]}]'
assert_equals "6752" "$(releaseAssetSHA256 "${ASSET_JSON}" v1.14.2 sing-box-1.14.2-linux-arm64-musl.tar.gz)" "releaseAssetSHA256：按 tag 与资产名取到去掉前缀的摘要"
assert_equals "b43a" "$(releaseAssetSHA256 "${ASSET_JSON}" v1.14.2 sing-box-1.14.2-linux-arm64.tar.gz)" "releaseAssetSHA256：-musl 与无后缀是两个资产，不串"
assert_equals "" "$(releaseAssetSHA256 "${ASSET_JSON}" v1.14.2 sing-box-1.14.2-linux-amd64.tar.gz)" "releaseAssetSHA256：digest 为 null 时为空"
assert_equals "" "$(releaseAssetSHA256 "${ASSET_JSON}" v1.14.2 sing-box-1.14.2-linux-armv7.tar.gz)" "releaseAssetSHA256：非 sha256 摘要视为没有"
assert_equals "" "$(releaseAssetSHA256 "${ASSET_JSON}" v1.14.1 sing-box-1.14.2-linux-arm64.tar.gz)" "releaseAssetSHA256：tag 不符时为空"
assert_equals "" "$(releaseAssetSHA256 '' v1.14.2 sing-box-1.14.2-linux-arm64.tar.gz)" "releaseAssetSHA256：响应为空时为空"

echo ""

# ============================================================================
# 测试：出错路径的退出码——报错与失败要绑在一起（这些函数自己 exit，全部在子 shell 里跑）
# ============================================================================

echo -e "${YELLOW}=== 测试出错路径的退出码 ===${NC}"

CRON_FN=$(sed -n '/^cronFunction() {/,/^}/p;/^crontabReplace() {/,/^}/p' install.sh)
assert_not_empty "${CRON_FN}" "cronFunction：抽到函数原文"
CRON_ROOT="${MOCK_ROOT}/cron"; mkdir -p "${CRON_ROOT}"
# PROXY_AGENT_DIR 是 readonly，改根只能另起 bash。$1 cron 任务名，$2 桩函数的返回码；
# cronFunction 必须 exit，落到 fell-through 就是没退出
run_cron() {
    rm -f "${CRON_ROOT}/crontab_updateGeoSite.log"
    env PROXY_AGENT_DIR="${CRON_ROOT}" CRON_FN="${CRON_FN}" bash -c '
        cronName="$1"; stubRc="$2"; coreKind="$3"
        renewalTLS() { return "${stubRc}"; }
        updateGeoSite() { return "${stubRc}"; }
        MAINLAND_BLOCK_FILE="${PROXY_AGENT_DIR}/mainland_block"
        mainlandListFetch() { echo list >>"${PROXY_AGENT_DIR}/calls"; return "${stubRc}"; }
        mainlandCronSet() { echo "cron $1" >>"${PROXY_AGENT_DIR}/calls"; }
        crontab() { case "$1" in -l) cat "${PROXY_AGENT_DIR}/table" ;; -) cat >"${PROXY_AGENT_DIR}/table" ;; esac; }
        t() { echo "$1"; }
        handleSingBox() {
            [[ "$1" != start ]] || jq -s "{inbounds: [.[].inbounds[]?]}" "${SINGBOX_FRAGMENT_DIR}"/*.json >"${SINGBOX_MERGED_CONFIG}"
        }
        echoContent() { printf "%s\n" "$2"; }
        eval "${CRON_FN}"
        cronFunction
        echo fell-through' _ "$1" "$2" "${3:-}"
}
run_cron RenewTLS 1 >/dev/null; assert_equals "1" "$?" "cronFunction RenewTLS：续期失败时退出码 1"
run_cron RenewTLS 0 >/dev/null; assert_equals "0" "$?" "cronFunction RenewTLS：续期成功时退出码 0"
run_cron UpdateGeo 1 >/dev/null; assert_equals "1" "$?" "cronFunction UpdateGeo：更新失败时退出码 1"
assert_equals "0" "$(grep -c 'geo更新日期' "${CRON_ROOT}/crontab_updateGeoSite.log")" \
    "cronFunction UpdateGeo：更新失败时日志里不写「更新日期」"
run_cron UpdateGeo 0 >/dev/null; assert_equals "0" "$?" "cronFunction UpdateGeo：更新成功时退出码 0"
assert_equals "1" "$(grep -c 'geo更新日期' "${CRON_ROOT}/crontab_updateGeoSite.log")" \
    "cronFunction UpdateGeo：更新成功时日志里写一行「更新日期」"
assert_equals "0" "$(run_cron RenewTLS 0 | grep -c fell-through)" "cronFunction：认出 cron 任务名后进程一定退出"
rm -f "${CRON_ROOT}/calls" "${CRON_ROOT}/mainland_block"
_out=$(run_cron UpdateMainland 0)
assert_equals "0|cron off" "$?|$(paste -sd ' ' - <"${CRON_ROOT}/calls")" "cronFunction UpdateMainland：开关已经关了，撤掉自己、不取清单"
: >"${CRON_ROOT}/mainland_block"
rm -f "${CRON_ROOT}/calls"
_out=$(run_cron UpdateMainland 0)
assert_equals "0|list|1" "$?|$(paste -sd ' ' - <"${CRON_ROOT}/calls")|$(grep -c MAINLAND_LIST_UPDATED <<<"${_out}")" "cronFunction UpdateMainland：开着就取一次清单，成功退出码 0 并记一行"
_out=$(run_cron UpdateMainland 1)
assert_equals "1|0|0" "$?|$(grep -c MAINLAND_LIST_UPDATED <<<"${_out}")|$(grep -c fell-through <<<"${_out}")" "cronFunction UpdateMainland：取不到退出码 1，不记更新"
rm -f "${CRON_ROOT}/calls" "${CRON_ROOT}/mainland_block"
_keepCron=$(printf '%s\n' "/bin/bash ${CRON_ROOT}/install.sh RenewTLS" "/bin/bash /another${CRON_ROOT}/install.sh UpdateGeo")
_geoCron="/bin/bash ${CRON_ROOT}/install.sh UpdateGeo"
printf '%s\n' "${_keepCron}" "${_geoCron}" >"${CRON_ROOT}/table"
run_cron UpdateGeo 1 2
assert_equals "0|${_keepCron}|skipped" \
    "$?|$(cat "${CRON_ROOT}/table")|$([[ ! -e "${CRON_ROOT}/crontab_updateGeoSite.log" ]] && echo skipped)" \
    "UpdateGeo 换成 sing-box：只移除本安装根的 geo 任务，跳过下载并成功退出"
for _kind in "" 1; do
    printf '%s\n' "${_geoCron}" >"${CRON_ROOT}/table"
    run_cron UpdateGeo 1 "${_kind}"
    assert_equals "1|${_geoCron}" "$?|$(cat "${CRON_ROOT}/table")" \
        "UpdateGeo 内核 ${_kind:-未识别}：保留任务，传回更新结果"
done
# Debian / RHEL 的 cron 只给任务 PATH=/usr/bin:/bin（2026-10-31 实测）；定时任务要找 sbin 下的 nginx、rc-service，doctor 要找 iptables、getenforce
CRON_JOB_PATH=$(env -i PATH=/usr/bin:/bin PROXY_AGENT_DIR="${CRON_ROOT}" "${BASH}" -c 'source ./install.sh >/dev/null 2>&1 || exit 1; printf "%s\n" "${PATH}"')
assert_contains ":${CRON_JOB_PATH}:" ":/usr/sbin:" "install.sh 在 PATH=/usr/bin:/bin 下启动，分发到任何入口（定时任务、doctor）之前 PATH 已含 /usr/sbin"
assert_contains ":${CRON_JOB_PATH}:" ":/sbin:" "install.sh 在 PATH=/usr/bin:/bin 下启动，分发到任何入口之前 PATH 已含 /sbin"

DNS_FN=$(sed -n '/^checkDNSIP() {/,/^}/p' install.sh)
assert_not_empty "${DNS_FN}" "checkDNSIP：抽到函数原文"
# $1 是本机公网 IP 桩值；dig 固定解析到 203.0.113.10
run_check_dns() (
    publicIpStub="$1"
    dig() { echo "203.0.113.10"; }
    getPublicIP() { echo "${publicIpStub}"; }
    echoContent() { :; }
    eval "${DNS_FN}"
    checkDNSIP example.com
)
run_check_dns 203.0.113.10; assert_equals "0" "$?" "checkDNSIP：解析 IP 与本机一致时返回 0"
run_check_dns 203.0.113.20; assert_equals "1" "$?" "checkDNSIP：解析 IP 与本机不一致时退出码 1"

DNSAPI_FN=$(sed -n '/^initDNSAPIConfig() {/,/^}/p' install.sh)
assert_not_empty "${DNSAPI_FN}" "initDNSAPIConfig：抽到函数原文"
# 域名没有点就申请不了通配符证书；凭据从 stdin 喂
run_dns_api() (
    dnsTLSDomain="localhost"
    echoContent() { :; }
    eval "${DNSAPI_FN}"
    initDNSAPIConfig "$1"
)
run_dns_api cloudflare <<<'token' >/dev/null; assert_equals "1" "$?" "initDNSAPIConfig cloudflare：域名不支持通配符时退出码 1"
run_dns_api aliyun <<<$'key\nsecret' >/dev/null; assert_equals "1" "$?" "initDNSAPIConfig aliyun：域名不支持通配符时退出码 1"

SUB_MENU_FN=$(sed -n '/^addSubscribeMenu() {/,/^}/p' install.sh)
assert_not_empty "${SUB_MENU_FN}" "addSubscribeMenu：抽到函数原文"
_addRemote=$(sed -n '/^addOtherSubscribe() {/,/^}/p' install.sh)
# run_sub_menu RECORDS INPUT → 打印菜单的结果提示、重建调用、退出码与剩余记录。
run_sub_menu() {
    env PROXY_AGENT_DIR="${CRON_ROOT}" V2RAY_LANG=zh bash -c '
        source lib/constants.sh; source lib/i18n.sh; source lib/utils.sh
        eval "$1"; eval "$2"
        file="${SUBSCRIBE_REMOTE_DIR}/remoteSubscribeUrl"
        mkdir -p "${SUBSCRIBE_REMOTE_DIR}"
        printf "%s\n" "$3" >"${file}"
        if [[ ${OSTYPE} == darwin* ]]; then
            sed() { if [[ $1 == -i ]]; then shift; command sed -i "" "$@"; else command sed "$@"; fi; }
        fi
        echoContent() { if [[ $2 == " ---> "* ]]; then printf "%s|" "${2# ---> }" >&3; fi; }
        subscribe() { printf "重建|" >&3; }
        addSubscribeMenu 3>&1 >/dev/null
        printf "%s|%s\n" "$?" "$(paste -sd, "${file}")"' _ "${SUB_MENU_FN}" "${_addRemote}" "$1" <<<"$2"
}
_remoteA=one.example:443:west
_remoteB=two.example:8443:east:http
_remotes="${_remoteA}"$'\n'"${_remoteB}"
assert_equals "输入有误|1|${_remoteA}" "$(run_sub_menu "${_remoteA}" $'2\n')" "addSubscribeMenu：删除时编号为空退出码 1，订阅清单没被动"
assert_equals "其他机器订阅删除成功|重建|0|${_remoteB}" "$(run_sub_menu "${_remotes}" $'2\n1')" "移除远端订阅：删首项，只重建一次"
assert_equals "其他机器订阅删除成功|重建|0|${_remoteA}" "$(run_sub_menu "${_remotes}" $'2\n2')" "移除远端订阅：删末项，只重建一次"
assert_equals "输入有误|1|${_remoteA}" "$(run_sub_menu "${_remoteA}" $'2\n2')" "移除远端订阅：编号越界报错，清单不动、不重建"
assert_equals "机器别名 east 已被使用，请换一个别名。|1|${_remoteB}" "$(run_sub_menu "${_remoteB}" $'1\none.example:443:east\nn')" \
    "添加远端订阅：另一台机器同别名，提示后不写入、不重建"
assert_equals "重建|0|${_remoteA}-2,${_remoteA}" "$(run_sub_menu "${_remoteA}-2" $'1\n'"${_remoteA}"$'\nn')" \
    "添加远端订阅：别名只是已有别名的前缀，允许添加"
for _lang in zh en; do
    _out=$(V2RAY_LANG="${_lang}" bash -c 'source lib/i18n.sh; eval "$1"; eval "$2"
        echoContent() { [[ "$1" != yellow ]] || echo "$2"; }
        addSubscribeMenu' _ "${SUB_MENU_FN}" "${_addRemote}" <<<$'1\n' | grep 'salt')
    case "${_lang}" in
        zh) _meaning='*第一个 - *节点*凭据*' ;;
        en) _meaning='*first hyphen*nodes*credentials*' ;;
    esac
    assert_equals yes "$( [[ "${_out}" == ${_meaning} ]] && echo yes)" "添加其他机器：录入前用黄字说明同 salt、同首段会并入节点和凭据（${_lang}）"
done

NGINX302_FN=$(sed -n '/^checkNginx302() {/,/^}/p' install.sh)
assert_not_empty "${NGINX302_FN}" "checkNginx302：抽到函数原文"
# $1 是 curl 回包桩值
run_check_302() (
    currentHost="example.com"; currentPort="443"; responseStub="$1"
    curl() { printf '%s' "${responseStub}"; }
    backupNginxConfig() { :; }
    echoContent() { :; }
    eval "${NGINX302_FN}"
    checkNginx302
)
run_check_302 "HTTP/1.1 302 Found"; assert_equals "0" "$?" "checkNginx302：看到 302 返回 0"
run_check_302 "HTTP/1.1 200 OK"; assert_equals "1" "$?" "checkNginx302：没看到 302 返回 1"

echo ""

# ============================================================================
# 测试：verifyCertKeyMatch——证书与私钥是不是一对，读不出来的不算
# ============================================================================

echo -e "${YELLOW}=== 测试 verifyCertKeyMatch ===${NC}"

VCKM_FN=$(sed -n '/^verifyCertKeyMatch() {/,/^}/p' install.sh)
VCKM_DIR="${MOCK_ROOT}/vckm"
mkdir -p "${VCKM_DIR}"
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -days 30 -subj "/CN=a" \
    -keyout "${VCKM_DIR}/ec1.key" -out "${VCKM_DIR}/ec1.crt" >/dev/null 2>&1
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -days 30 -subj "/CN=b" \
    -keyout "${VCKM_DIR}/ec2.key" -out "${VCKM_DIR}/ec2.crt" >/dev/null 2>&1
openssl req -x509 -newkey rsa:2048 -nodes -days 30 -subj "/CN=c" \
    -keyout "${VCKM_DIR}/rsa.key" -out "${VCKM_DIR}/rsa.crt" >/dev/null 2>&1
printf 'not a certificate\n' >"${VCKM_DIR}/junk.crt"
printf 'not a key\n' >"${VCKM_DIR}/junk.key"
run_vckm() (
    echoContent() { :; }
    eval "${VCKM_FN}"
    verifyCertKeyMatch "${VCKM_DIR}/$1" "${VCKM_DIR}/$2"
)
run_vckm ec1.crt ec1.key; assert_equals "0" "$?" "verifyCertKeyMatch：EC 证书配自己的私钥是一对"
run_vckm rsa.crt rsa.key; assert_equals "0" "$?" "verifyCertKeyMatch：RSA 证书配自己的私钥是一对"
run_vckm ec1.crt ec2.key; assert_equals "1" "$?" "verifyCertKeyMatch：配了别的私钥不是一对"
run_vckm rsa.crt ec1.key; assert_equals "1" "$?" "verifyCertKeyMatch：RSA 证书配 EC 私钥不是一对"
run_vckm junk.crt ec1.key; assert_equals "1" "$?" "verifyCertKeyMatch：读不出来的证书配 EC 私钥不算一对"
run_vckm junk.crt junk.key; assert_equals "1" "$?" "verifyCertKeyMatch：证书和私钥都读不出来不算一对"
run_vckm ec1.crt junk.key; assert_equals "1" "$?" "verifyCertKeyMatch：读不出来的私钥不算一对"

echo ""

# ============================================================================
# 测试：证书续期——按真实到期时间判窗口，按 acme.sh 证书名续与装
# ============================================================================

echo -e "${YELLOW}=== 测试 renewalTLS ===${NC}"

RENEW_FN=$(sed -n '/^renewalTLS() {/,/^}/p; /^renewalRestoreBackup() {/,/^}/p; /^renewalAbort() {/,/^}/p; /^verifyCertKeyMatch() {/,/^}/p' install.sh)
assert_equals "4" "$(grep -c '^[a-zA-Z]*() {$' <<<"${RENEW_FN}")" "renewalTLS：抽到四个函数原文"
RENEW_ROOT="${MOCK_ROOT}/renew"
RENEW_HOME="${RENEW_ROOT}/home"
RENEW_LOG="${RENEW_HOME}/acme-calls.log"
RENEW_CRT="${RENEW_ROOT}/tls/www.example.test.crt"
RENEW_WINDOW=$((15 * 86400))
RENEW_SVC="${RENEW_ROOT}/svc-calls.log"
RENEW_UP="${RENEW_ROOT}/nginx.up"
mkdir -p "${RENEW_HOME}/.acme.sh"

# $1 目录，$2 文件名（不含扩展名），$3 有效天数：写一对 .cer / .key
renew_cert() {
    mkdir -p "$1"
    openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -days "$3" \
        -subj "/CN=renew-test" -keyout "$1/$2.key" -out "$1/$2.cer" >/dev/null 2>&1
}

# acme.sh 桩：记下参数。--renew 按 FAKE_RENEW 重签 90 天（noop 不动、fail 失败），
# --installcert 像真 acme.sh 一样只认证书名，找不到 <名>_ecc 目录就报错；FAKE_INSTALL 是信号名时装完就把调它的进程打断
cat >"${RENEW_HOME}/.acme.sh/acme.sh" <<'EOF'
#!/usr/bin/env bash
echo "$*" >>"${HOME}/acme-calls.log"
action="" name="" full="" key=""
while [[ $# -gt 0 ]]; do
    case "$1" in
        --renew) action=renew ;;
        --installcert) action=install ;;
        -d) name=$2; shift ;;
        --fullchainpath) full=$2; shift ;;
        --keypath) key=$2; shift ;;
    esac
    shift
done
dir="${HOME}/.acme.sh/${name}_ecc"
if [[ "${action}" == "renew" ]]; then
    [[ "${FAKE_RENEW}" == "fail" ]] && exit 1
    [[ "${FAKE_RENEW}" == "noop" ]] && exit 0
    openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -days 90 \
        -subj "/CN=renew-test" -keyout "${dir}/${name}.key" -out "${dir}/${name}.cer" >/dev/null 2>&1
elif [[ "${action}" == "install" ]]; then
    [[ -d "${dir}" ]] || { echo "'${name}' is not a cert name" >&2; exit 1; }
    cp "${dir}/${name}.cer" "${full}" && cp "${dir}/${name}.key" "${key}" || exit 1
    if [[ -n "${FAKE_INSTALL}" ]]; then kill -"${FAKE_INSTALL}" "${PPID}"; sleep 1; fi
fi
EOF
chmod +x "${RENEW_HOME}/.acme.sh/acme.sh"

# $1 acme.sh 里的证书名，$2 它的有效天数，$3 已装进 tls/ 那张的有效天数
renew_setup() {
    rm -rf "${RENEW_HOME}/.acme.sh/"*_ecc "${RENEW_ROOT}/tls" "${RENEW_LOG}"
    renew_cert "${RENEW_HOME}/.acme.sh/$1_ecc" "$1" "$2"
    renew_cert "${RENEW_ROOT}/tls" www.example.test "$3"
    mv "${RENEW_ROOT}/tls/www.example.test.cer" "${RENEW_CRT}"
}
# TLS_DIR 在本进程是 readonly，另起 bash；$1 是 FAKE_RENEW，$2 非空时 reloadCore 像真的那样 exit 1，$3 是要跑的命令（默认 renewalTLS）。
# 服务启停把调用记进 RENEW_SVC（子 shell 里的也记得到），nginx 在不在跑看 RENEW_UP 这个文件，t 只回显键名；
# 环境变量 NGINX_FAILS 非空时 handleNginx start 像真的那样 exit 1，FAKE_INSTALL 交给 acme.sh 桩
run_renew() {
    : >"${RENEW_SVC}"
    env HOME="${RENEW_HOME}" TLS_DIR="${RENEW_ROOT}/tls" FAKE_RENEW="${1:-}" RELOAD_FAILS="${2:-}" RENEW_SVC="${RENEW_SVC}" RENEW_FN="${RENEW_FN}" \
        FAKE_INSTALL="${FAKE_INSTALL:-}" NGINX_FAILS="${NGINX_FAILS:-}" RENEW_UP="${RENEW_UP}" bash -c '
        source lib/utils.sh
        currentHost=www.example.test; coreKind=1
        handleSingBox() {
            [[ "$1" != start ]] || jq -s "{inbounds: [.[].inbounds[]?]}" "${SINGBOX_FRAGMENT_DIR}"/*.json >"${SINGBOX_MERGED_CONFIG}"
        }
        echoContent() { printf "%s\n" "$2"; [[ "$1" != red ]]; }
        t() { printf "%s\n" "$1"; }
        handleNginx() {
            echo "nginx-$1" >>"${RENEW_SVC}"
            if [[ "$1" == stop ]]; then rm -f "${RENEW_UP}"; return 0; fi
            [[ -z "${NGINX_FAILS}" ]] || exit 1
            : >"${RENEW_UP}"
        }
        handleXray() { echo "xray-$1" >>"${RENEW_SVC}"; }
        handleSingBox() { echo "singbox-$1" >>"${RENEW_SVC}"; }
        reloadCore() { echo "reload" >>"${RENEW_SVC}"; [[ -z "${RELOAD_FAILS}" ]] || exit 1; }
        eval "${RENEW_FN}"
        '"${3:-renewalTLS}"
}
renew_calls() { cat "${RENEW_LOG}" 2>/dev/null; }
renew_svc() { tr '\n' ' ' <"${RENEW_SVC}" | sed 's/ $//'; }
renew_fresh() { openssl x509 -in "${RENEW_CRT}" -noout -checkend "${RENEW_WINDOW}" >/dev/null 2>&1; }
renew_baks() { find "${RENEW_ROOT}/tls" -name '*.renew-bak' | wc -l | tr -d ' '; }
renew_up() { if [[ -f "${RENEW_UP}" ]]; then echo up; else echo down; fi; }

renew_setup www.example.test 90 90
run_renew >/dev/null; assert_equals "0" "$?" "renewalTLS：离到期还远时返回 0"
assert_equals "" "$(renew_calls)" "renewalTLS：离到期还远时不调 acme.sh"

# 重装途中 tls/ 下还没有证书：按 acme.sh 那份判，装证书留给 installTLS
renew_setup www.example.test 90 90; rm -f "${RENEW_CRT}"
run_renew >/dev/null; assert_equals "0" "$?" "renewalTLS：tls/ 下没装、acme.sh 那份离到期还远时返回 0"
assert_equals "" "$(renew_calls)" "renewalTLS：tls/ 下没装时不在安装中途续期或重装"

# 刚签的短证书：按文件修改时间加 90 天推算会以为还剩 90 天，要按真实到期时间判
renew_setup www.example.test 3 3
run_renew >/dev/null; assert_equals "0" "$?" "renewalTLS：3 天后到期的证书进窗口、续期成功"
assert_equals "nginx-stop reload nginx-start" "$(renew_svc)" "renewalTLS：续期只停 nginx，内核留着跑、续成了才重载"
assert_contains "$(renew_calls)" "--renew -d www.example.test --ecc --force" "renewalTLS：单域名证书按证书名强制续期"
renew_fresh; assert_equals "0" "$?" "renewalTLS：续完 tls/ 下是新证书"

renew_setup '*.example.test' 3 3
run_renew >/dev/null; assert_equals "0" "$?" "renewalTLS：通配符证书续期成功"
assert_contains "$(renew_calls)" "--renew -d *.example.test" "renewalTLS：通配符证书按 *.父域 续期"
assert_contains "$(renew_calls)" "--installcert -d *.example.test" "renewalTLS：通配符证书按 *.父域 安装，拿主机名装会被 acme.sh 拒"

renew_setup www.example.test 90 3
run_renew >/dev/null; assert_equals "0" "$?" "renewalTLS：acme.sh 里已是新证书时只重装"
assert_equals "0" "$(renew_calls | grep -c -- '--renew')" "renewalTLS：acme.sh 里已是新证书时不再续期"
renew_fresh; assert_equals "0" "$?" "renewalTLS：重装后 tls/ 下是新证书"

renew_setup www.example.test 3 3
RENEW_BEFORE=$(cksum <"${RENEW_CRT}")
RENEW_OUT=$(run_renew noop); assert_equals "1" "$?" "renewalTLS：acme.sh 没换出新证书时返回 1"
assert_contains "${RENEW_OUT}" "TLS_RENEW_NOT_EXTENDED" "renewalTLS：没换出新证书时报「续期后仍在窗口内」"
assert_equals "${RENEW_BEFORE}" "$(cksum <"${RENEW_CRT}")" "renewalTLS：续期失败后 tls/ 下还是原来那张"
assert_equals "0" "$(find "${RENEW_ROOT}/tls" -name '*.renew-bak' | wc -l | tr -d ' ')" "renewalTLS：失败后不留 .renew-bak"

renew_setup www.example.test 3 3
RENEW_OUT=$(run_renew fail); assert_equals "1" "$?" "renewalTLS：acme.sh 续期失败返回 1"
assert_contains "${RENEW_OUT}" "TLS_RENEW_ACME_FAILED" "renewalTLS：acme.sh 续期失败时报续期失败"
assert_equals "nginx-stop nginx-start" "$(renew_svc)" "renewalTLS：续期失败时内核没被动过，nginx 拉回来"

# 内核重载不了新证书（旁挂 sing-box 的片段合并不过时 reloadCore 直接 exit 1）
renew_setup www.example.test 3 3
RENEW_BEFORE=$(cksum <"${RENEW_CRT}")
RENEW_OUT=$(run_renew "" yes); assert_equals "1" "$?" "renewalTLS：内核重载失败时返回 1，不被 reloadCore 的 exit 带走"
assert_contains "${RENEW_OUT}" "TLS_RENEW_RELOAD_FAILED" "renewalTLS：内核重载失败时报出来"
assert_equals "nginx-stop reload nginx-start" "$(renew_svc)" "renewalTLS：内核重载失败后 nginx 照样拉回来，内核没被停过"
assert_equals "${RENEW_BEFORE}" "$(cksum <"${RENEW_CRT}")" "renewalTLS：内核重载失败后 tls/ 下放回原来那张，下次任务还会进窗口重来"
assert_equals "0" "$(find "${RENEW_ROOT}/tls" -name '*.renew-bak' | wc -l | tr -d ' ')" "renewalTLS：内核重载失败后不留 .renew-bak"
rm -f "${RENEW_LOG}"
run_renew >/dev/null; assert_equals "0" "$?" "renewalTLS：排除故障后再跑一次续上"
assert_equals "0" "$(renew_calls | grep -c -- '--renew')" "renewalTLS：再跑时 acme.sh 里已是新证书，只重装、不再找 CA"
renew_fresh; assert_equals "0" "$?" "renewalTLS：再跑之后 tls/ 下是新证书"

# 新证书装上之后任务被 HUP（菜单 9 里断线、定时任务被停）：退出时放回旧证书、拉起 nginx；下一次任务整套续完
renew_setup www.example.test 3 3; : >"${RENEW_UP}"
RENEW_BEFORE=$(cksum <"${RENEW_CRT}")
FAKE_INSTALL=HUP run_renew >/dev/null 2>&1; assert_equals "129" "$?" "renewalTLS：新证书装上后被 HUP，进程死于该信号"
assert_equals "up|nginx-stop nginx-start" "$(renew_up)|$(renew_svc)" "renewalTLS 被 HUP 打断：退出时把 nginx 拉回来"
assert_equals "${RENEW_BEFORE}|0" "$(cksum <"${RENEW_CRT}")|$(renew_baks)" "renewalTLS 被 HUP 打断：tls/ 下放回续期前那张（内核还没重载新的），不留 .renew-bak"
run_renew >/dev/null; assert_equals "0" "$?" "renewalTLS 被 HUP 打断之后的下一次任务：返回 0"
renew_fresh; assert_equals "0|up|nginx-stop reload nginx-start|0" "$?|$(renew_up)|$(renew_svc)|$(renew_baks)" \
    "renewalTLS 被 HUP 打断之后的下一次任务：证书续上、内核重载、nginx 在跑、不留 .renew-bak"

# 同一处被 KILL（退出守卫跑不了）：新证书已在盘上、nginx 停着、.renew-bak 留着。下一次任务不能看证书有效就收工
renew_setup www.example.test 3 3; : >"${RENEW_UP}"
FAKE_INSTALL=KILL run_renew >/dev/null 2>&1
renew_fresh; assert_equals "0|down|2" "$?|$(renew_up)|$(renew_baks)" "renewalTLS 被 KILL（前提）：盘上已是新证书、nginx 停着、两份 .renew-bak 留着"
RENEW_OUT=$(run_renew); assert_equals "0" "$?" "renewalTLS 被 KILL 之后的下一次任务：返回 0"
assert_contains "${RENEW_OUT}" "TLS_RENEW_RESUMED" "renewalTLS 被 KILL 之后的下一次任务：认出上次没走完"
renew_fresh; assert_equals "0|up|nginx-stop reload nginx-start|0" "$?|$(renew_up)|$(renew_svc)|$(renew_baks)" \
    "renewalTLS 被 KILL 之后的下一次任务：整套重来，nginx 拉起、内核重载、.renew-bak 清掉"

# 续完了、收尾时 nginx 起不来（handleNginx 自己 exit 1）：.renew-bak 留作记号，下一次任务整套重来把 nginx 拉起
renew_setup www.example.test 3 3; : >"${RENEW_UP}"
NGINX_FAILS=yes run_renew >/dev/null 2>&1; assert_equals "1" "$?" "renewalTLS：续完后 nginx 起不来，退出码 1"
assert_equals "down|2" "$(renew_up)|$(renew_baks)" "renewalTLS 收尾时 nginx 起不来：.renew-bak 留着，下一次任务靠它知道没走完"
run_renew >/dev/null; assert_equals "0" "$?" "renewalTLS 收尾时 nginx 起不来之后的下一次任务：返回 0"
renew_fresh; assert_equals "0|up|0" "$?|$(renew_up)|$(renew_baks)" "renewalTLS 收尾时 nginx 起不来之后的下一次任务：证书是新的、nginx 拉起、.renew-bak 清掉"

# 备份成对、盘上那张却不在窗口内（上次开始续期时时钟不准）：不看窗口照样整套重来，不然 nginx 一直停着、备份一直留着
renew_setup www.example.test 90 90; rm -f "${RENEW_UP}"
cp "${RENEW_CRT}" "${RENEW_CRT}.renew-bak"; cp "${RENEW_ROOT}/tls/www.example.test.key" "${RENEW_ROOT}/tls/www.example.test.key.renew-bak"
run_renew >/dev/null; assert_equals "0" "$?" "renewalTLS：留着成对的 .renew-bak、证书不在窗口内时返回 0"
assert_equals "up|nginx-stop reload nginx-start|0" "$(renew_up)|$(renew_svc)|$(renew_baks)" \
    "renewalTLS：留着成对的 .renew-bak 时不看窗口也整套重来，nginx 拉起、内核重载、.renew-bak 清掉"

# 装机流程里是嵌套调用，外层已经登记了拉回服务的守卫：续期走完撤的只是自己那条
renew_setup www.example.test 3 3
run_renew "" "" 'outerGuard() { echo outer >>"${RENEW_SVC}"; }; exitGuardPush outerGuard; renewalTLS; exit 1' >/dev/null 2>&1
assert_equals "nginx-stop reload nginx-start outer" "$(renew_svc)" "renewalTLS 嵌套在外层守卫里：走完后外层守卫还在、退出时照跑，自己那条不再跑"

# 残缺的备份（写到一半被打断留下的）不放回：放回去就是把在用的私钥盖成坏的
renew_setup www.example.test 90 90
RENEW_BEFORE=$(cksum <"${RENEW_ROOT}/tls/www.example.test.key")
cp "${RENEW_CRT}" "${RENEW_CRT}.renew-bak"; echo broken >"${RENEW_ROOT}/tls/www.example.test.key.renew-bak"
run_renew >/dev/null; assert_equals "0" "$?" "renewalTLS：留着不成对的 .renew-bak、证书离到期还远时返回 0"
assert_equals "${RENEW_BEFORE}|0|" "$(cksum <"${RENEW_ROOT}/tls/www.example.test.key")|$(renew_baks)|$(renew_svc)" \
    "renewalTLS：不成对的 .renew-bak 不放回（私钥没被动过）、清掉，不启停服务"
RENEW_BEFORE=$(cksum <"${RENEW_CRT}")
echo broken >"${RENEW_CRT}.renew-bak"
cp "${RENEW_ROOT}/tls/www.example.test.key" "${RENEW_ROOT}/tls/www.example.test.key.renew-bak"
run_renew >/dev/null
assert_equals "0|${RENEW_BEFORE}|" "$?|$(cksum <"${RENEW_CRT}")|$(renew_svc)" "续期还原：损坏的证书配 EC 私钥也不会覆盖现用证书"

# 自备证书（acme.sh 里没有这个域名）：定时任务与菜单 9 不经 installTLS 进来，也要认得出
renew_setup www.example.test 90 90; rm -rf "${RENEW_HOME}/.acme.sh/www.example.test_ecc"
RENEW_OUT=$(run_renew); assert_equals "0" "$?" "renewalTLS：自备证书在独立续期（定时任务、菜单 9）里不算失败"
assert_contains "${RENEW_OUT}" "检测到使用自定义证书" "renewalTLS：自备证书在独立续期里报自定义证书，不报未安装"
RENEW_BEFORE=$(cksum <"${RENEW_CRT}")
_out=$(run_renew "" "" "$(sed -n '/^installTLS() {/,/^}/p;/^readAcmeTLS() {/,/^}/p' install.sh)"$'\n''domain=${currentHost}; installTLS 1' </dev/null)
assert_equals "0|${RENEW_BEFORE}|" "$?|$(cksum <"${RENEW_CRT}")|$(renew_calls)" "重装证书：只清 acme.sh 的域名记录会沿用 tls/ 中的证书"
assert_contains "${_out}" "检测到使用自定义证书" "重装证书：保留下来的证书按自备证书处理"
rm -f "${RENEW_CRT}" "${RENEW_ROOT}/tls/www.example.test.key"
RENEW_OUT=$(run_renew); assert_equals "1" "$?" "renewalTLS：acme.sh 里没有、tls/ 下也没有证书时返回 1"
assert_contains "${RENEW_OUT}" "未安装" "renewalTLS：一张证书都没有时报未安装"

# 同一张待续证书分别由主入站、Reality、旁挂或独立订阅使用，核对实际交给 acme.sh 的域名。
RENEW_SUB_FN=$(sed -n '/^readNginxSubscribe() {/,/^}/p;/^subscribeIsMerged() {/,/^}/p;/^subscribeMergedHost() {/,/^}/p' install.sh)
renew_for_sources() {
    renew_setup www.example.test 3 3
    run_renew "" "" "${RENEW_SUB_FN}"$'\n''currentHost=; nginxConfigPath="${TLS_DIR%/*}/nginx/"
        singBoxConfigPath="${TLS_DIR%/*}/sidecar/"; '"$1"'; renewalTLS' >/dev/null
    local rc=$?
    printf '%s|%s\n' "${rc}" "$(renew_calls | awk '$1 == "--renew" {print $3}')"
}
mkdir -p "${RENEW_ROOT}/sidecar" "${RENEW_ROOT}/nginx"
renew6="${RENEW_ROOT}/sidecar/06_hysteria2_inbounds.json"
renew9="${RENEW_ROOT}/sidecar/09_tuic_inbounds.json"
renewSub="${RENEW_ROOT}/nginx/subscribe.conf"
printf '# sing-box\nlisten 8443 ssl;\nserver_name sub.example.test;\n' >"${renewSub}"
echo '{"inbounds":[{"tls":{"server_name":"side.example.test"}}]}' >"${renew6}"
assert_equals '0|www.example.test' "$(renew_for_sources 'currentHost=www.example.test; tlsDomain=other.example.test')" "续期域名：主入站优先于安装域名"
assert_equals '0|www.example.test' "$(renew_for_sources 'tlsDomain=www.example.test; realityDestHost=127.0.0.1; realityServerName=other.example.test')" "续期域名：安装域名优先于本机 Reality"
assert_equals '0|www.example.test' "$(renew_for_sources 'realityDestHost=127.0.0.1; realityServerName=www.example.test')" "续期域名：本机 Reality 优先于旁挂和订阅"
echo '{"inbounds":[{"tls":{"server_name":"www.example.test"}}]}' >"${renew6}"
assert_equals '0|www.example.test' "$(renew_for_sources 'realityServerName=remote.example.test')" "续期域名：旁挂 Hysteria2 优先于独立订阅"
cp "${renew6}" "${renew9}"
echo '{"inbounds":[{}]}' >"${renew6}"
assert_equals '0|www.example.test' "$(renew_for_sources 'realityServerName=remote.example.test')" "续期域名：旁挂 Hysteria2 没有域名时取 TUIC"
rm -f "${renew6}" "${renew9}"
printf '# sing-box\nlisten 8443 ssl;\nserver_name www.example.test;\n' >"${renewSub}"
assert_equals '0|www.example.test' "$(renew_for_sources 'realityServerName=remote.example.test')" "续期域名：外站 Reality 加独立 HTTPS 订阅只续订阅证书"
assert_equals '0|www.example.test' "$(renew_for_sources 'realityDestHost=127.0.0.1; realityServerName=null')" "续期域名：本机 Reality 缺少 SNI 时仍续独立 HTTPS 订阅"
printf '# sing-box\nlisten 8080;\nserver_name www.example.test;\n' >"${renewSub}"
assert_equals '1|' "$(renew_for_sources 'realityServerName=www.example.test')" "续期域名：外站 Reality 和 HTTP 订阅都不选"
printf '# merged\n' >"${renewSub}"
assert_equals '1|' "$(renew_for_sources 'subscribeDomain=www.example.test; subscribePort=8443')" "续期域名：并口订阅不沿用上次独立订阅的域名"

echo ""

echo -e "${YELLOW}=== 测试 installSubscribe ===${NC}"

# installSubscribe 的 heredoc 里有顶格的 }，按下一个函数的开头截取
SUB_FN=$(awk '/^installSubscribe\(\) \{/{f=1} /^unInstallSubscribe\(\) \{/{f=0} f' install.sh; sed -n '/^readNginxSubscribe() {/,/^}/p' install.sh)
assert_not_empty "${SUB_FN}" "installSubscribe：抽到函数原文"
SUB_ROOT="${MOCK_ROOT}/subscribe-conf"
SUB_CONF="${SUB_ROOT}/nginx/subscribe.conf"
SUB_HEX=0123456789abcdef0123456789abcdef

# $1 nginx -v 报的版本（none = 还没装，装上后报 1.27.3），$2 cert|nocert，$3 v6|v4，$4 可选：nginx -T 输出的文件；
# 输出读回的「端口|协议」。nocert 按 IP 装（Reality-only），没有 currentHost
run_sub() {
    rm -rf "${SUB_ROOT}"; mkdir -p "${SUB_ROOT}/nginx" "${SUB_ROOT}/tls"
    local host=
    if [[ "$2" == "cert" ]]; then host=example.com; : >"${SUB_ROOT}/tls/example.com.crt"; : >"${SUB_ROOT}/tls/example.com.key"; fi
    printf 'y\ny\n' | env PROXY_AGENT_DIR="${SUB_ROOT}" V2RAY_LANG=zh_CN SUB_HOST="${host}" SUB_ROOT="${SUB_ROOT}" SUB_FN="${SUB_FN}" SUB_NGINX="$1" SUB_V6="$3" SUB_T="${4:-}" bash -c '
        source lib/i18n.sh; source lib/constants.sh; source lib/utils.sh
        nginxConfigPath="${SUB_ROOT}/nginx/"
        nginxStaticPath=/usr/share/nginx/html; currentHost="${SUB_HOST}"
        echoContent() { :; }
        nginx() {
            if [[ "$1" == "-T" && -n "${SUB_T}" ]]; then cat "${SUB_T}"; return 0; fi
            [[ "$1" == "-v" ]] || return 0
            if [[ "${SUB_NGINX}" != none || -f "${SUB_ROOT}/installed" ]]; then
                echo "nginx version: nginx/${SUB_NGINX/none/1.27.3}" >&2
            else
                echo "bash: nginx: command not found" >&2
            fi
        }
        installNginxTools() { : >"${SUB_ROOT}/installed"; }
        initSingBoxPort() { echo 23456; }
        nginxBlog() { :; }; bootStartup() { :; }; handleNginx() { :; }; pgrep() { echo 1; }
        curl() { [[ "${SUB_V6}" == v6 ]] && echo "ip=2001:db8::1"; return 0; }
        eval "${SUB_FN}"
        installSubscribe >/dev/null 2>&1
        readNginxSubscribe
        printf "%s|%s\n" "${subscribePort}" "${subscribeType}"'
}
# 订阅 location 的正则（去掉 nginx 的引号与命名捕获）对 $1 是否命中，任一 location 命中即算
sub_location_matches() {
    local re
    re=$(sed -n 's/^    location ~ "\(\^\/s\/.*\$\)" {$/\1/p' "${SUB_CONF}" | sed 's/(?<[A-Za-z]*>/(/g')
    [[ -n "${re}" ]] && grep -qE "${re}" <<<"$1"
}

assert_equals "23456|https" "$(run_sub 1.27.3 cert v6)" "installSubscribe：有证书时读回订阅端口与 https（多了拒握手块也只取主块的 listen）"
assert_equals "1" "$(grep -c 'ssl_reject_handshake on;' "${SUB_CONF}")" "installSubscribe：nginx ≥ 1.19.4 时 SNI 不对的握手直接拒"
assert_equals "1" "$(sed -n '/default_server;/,/^}/p' "${SUB_CONF}" | grep -c 'server_tokens off;')" \
    "installSubscribe：拒握手块也关 server_tokens（明文 HTTP 打到这个端口、Host 对不上时由它回 400，不关就带出 nginx 版本号）"
assert_contains "$(cat "${SUB_CONF}")" "listen 23456 ssl default_server;listen [::]:23456 ssl default_server;" "installSubscribe：拒握手块是这个端口 v4 / v6 的默认 server"
assert_contains "$(grep -m1 listen "${SUB_CONF}")" "so_keepalive=on" "installSubscribe：第一行 listen 属于主 server 块"
assert_equals "2" "$(grep -c '^    server_tokens off;' "${SUB_CONF}")" "installSubscribe：响应头不带 nginx 版本号（主块与拒握手块各一条）"
sub_location_matches "/s/default/${SUB_HEX}"; assert_equals "0" "$?" "installSubscribe：32 位十六进制的订阅文件名命中"
sub_location_matches "/s/sing-box_profiles/${SUB_HEX}"; assert_equals "0" "$?" "installSubscribe：sing-box_profiles 命中"
sub_location_matches "/s/default/../../etc/passwd"; assert_equals "1" "$?" "installSubscribe：带 .. 的路径不命中"
sub_location_matches "/s/default/${SUB_HEX}/x"; assert_equals "1" "$?" "installSubscribe：文件名后再带路径不命中"
sub_location_matches "/s/default/${SUB_HEX%?}"; assert_equals "1" "$?" "installSubscribe：31 位不命中"
sub_location_matches "/s/carpool/${SUB_HEX}"; assert_equals "1" "$?" "installSubscribe：不在白名单的目录不命中"

assert_equals "23456|https" "$(run_sub 1.18.0 cert v4)" "installSubscribe：nginx 1.18 有证书时照常读回"
assert_equals "0" "$(grep -c 'ssl_reject_handshake\|default_server' "${SUB_CONF}")" "installSubscribe：nginx < 1.19.4 不写拒握手块"
assert_equals "1" "$(grep -c '^    server_tokens off;' "${SUB_CONF}")" "installSubscribe：nginx 1.18 也不带版本号"

assert_equals "23456|http" "$(run_sub 1.27.3 nocert v4)" "installSubscribe：没证书时走 http"
assert_equals "0" "$(grep -c 'ssl_reject_handshake' "${SUB_CONF}")" "installSubscribe：http 订阅不写拒握手块"

assert_equals "23456|https" "$(run_sub none cert v4)" "installSubscribe：先装 nginx 再配订阅"
assert_equals "1" "$(grep -c 'ssl_reject_handshake on;' "${SUB_CONF}")" "installSubscribe：按装完后的 nginx 版本判，不用装之前的 not found"
assert_contains "$(grep -m1 listen "${SUB_CONF}")" "http2 on;" "installSubscribe：装完后的 nginx ≥ 1.25.1 时开 http2"

# --- 通用订阅地址与更新间隔（G / F）---
run_sub 1.27.3 cert v4 >/dev/null
assert_contains "$(head -1 "${SUB_CONF}")" "# proxy-agent subscribe.conf r" "订阅渲染：第一行是模板修订号（旧号的机器进菜单时按原设置重写）"
sub_location_matches "/s/${SUB_HEX}"; assert_equals "0" "$?" "通用订阅：/s/<32 位十六进制> 命中"
sub_location_matches "/s/${SUB_HEX}x"; assert_equals "1" "$?" "通用订阅：33 位不命中"
assert_equals "2|1" "$(grep -c 'add_header Profile-Update-Interval 12;' "${SUB_CONF}")|$(grep -c 'add_header Vary User-Agent;' "${SUB_CONF}")" \
    "订阅响应：两种地址都带更新间隔（整数小时），通用地址带 Vary: User-Agent"
assert_contains "$(cat "${SUB_CONF}")" 'try_files /$paSubFormat/$paSubKey /default/$paSubKey /s/-;' \
    "通用订阅：文件名用命名捕获（map 求值会冲掉 \$1），选中的格式没有文件时退回默认订阅"
# 没有这个键：两个 location 都转给 /s/-，由本站对不存在路径的处理来答（在 location 里直接回 404 的话，响应头和本站别的 404 对不上）
assert_equals "2|0|0" "$(grep -c 'try_files .* /s/-;$' "${SUB_CONF}")|$(grep -c '=404' "${SUB_CONF}")|$(grep -c 'alias ' "${SUB_CONF}")" \
    "订阅响应：键不存在时两种地址都交回站点自己处理，不在订阅的 location 里出 404"
sub_location_matches "/s/-"; assert_equals "1" "$?" "订阅响应：转过去的 /s/- 不命中订阅的 location（命中就成了内部重定向死循环）"

# sub_ua_format UA → 按 subscribe.conf 里 map 的规则自上而下第一个命中给出的格式
sub_ua_format() {
    perl -e '
        my ($ua, $conf) = @ARGV; my ($in, $dflt) = (0, "");
        open my $fh, "<", $conf or die;
        while (<$fh>) {
            if (/^map \$http_user_agent/) { $in = 1; next }
            last if $in && /^\}/;
            next unless $in;
            if (/^\s*default\s+(\S+);/) { $dflt = $1; next }
            if (/^\s*"~(\*?)(.*)"\s+(\S+);/) { my ($re, $fmt) = ($1 ? qr/$2/i : qr/$2/, $3); if ($ua =~ $re) { print "$fmt\n"; exit } }
        }
        print "$dflt\n";' "$1" "${SUB_CONF}"
}
while IFS='|' read -r _ua _want; do
    assert_equals "${_want}" "$(sub_ua_format "${_ua}")" "通用订阅：${_ua:-空 UA} → ${_want}"
done <<'UAS'
clash-verge/v2.5.10|clashMetaProfiles
mihomo.party/v2.0.4 (clash.meta)|clashMetaProfiles
ClashMetaForAndroid/2.11.18.Meta|clashMetaProfiles
FlClash/v0.8.90 clash-verge Platform/android|clashMetaProfiles
clash.meta/v1.19.15|clashMeta
SFA (sing-box 1.12.0; language zh_CN)|sing-box
SFI/1.8.0 (Build 1; sing-box 1.8.0; language en_US)|sing-box
HiddifyNext/2.5.7 (android) like ClashMeta v2ray sing-box|sing-box
NekoBox/Android/1.3.9 (Prefer ClashMeta Format)|default
Karing/1.2.25 platform/windows mihomo/1.19.28 clash-verge sing-box 1.14.0|sing-box
v2rayN/7.10.5|default
Shadowrocket/2070 CFNetwork/1568 Darwin/24.0.0|default
|default
UAS

# --- 同端口别的配置已有 default_server：不加拒握手块 ---
_subT="${MOCK_ROOT}/subscribe-nginx-T.txt"
printf '# configuration file /etc/nginx/conf.d/site.conf:\nserver {\n    listen 23456 ssl default_server; # site\n}\n' >"${_subT}"
assert_equals "23456|https" "$(run_sub 1.27.3 cert v4 "${_subT}")" "订阅渲染（同端口已有 default_server）：照常装上"
assert_equals "0" "$(grep -c 'default_server\|ssl_reject_handshake' "${SUB_CONF}")" \
    "订阅渲染：同端口别的配置已有 default_server 时不加拒握手块（两个 default_server 让 nginx 拒载）"
printf '# configuration file %s/nginx/subscribe.conf:\nserver {\n    listen 23456 ssl default_server;\n}\n# configuration file /etc/nginx/conf.d/site.conf:\nserver { listen 127.0.0.1:23456 default_server; listen 8443 default_server; }\n' "${SUB_ROOT}" >"${_subT}"
run_sub 1.27.3 cert v4 "${_subT}" >/dev/null
assert_equals "1" "$(grep -c 'ssl_reject_handshake on;' "${SUB_CONF}")" \
    "订阅渲染：自己那份、别的地址或别的端口上的 default_server 不算冲突，拒握手块照加"
rm -f "${_subT}"

# --- 旧模板的 subscribe.conf：进菜单时按原端口、原域名重写 ---
UPG_ROOT="${MOCK_ROOT}/subscribe-upgrade"
UPG_CONF="${UPG_ROOT}/nginx/subscribe.conf"
UPG_FN=$(awk '/^installSubscribe\(\) \{/{f=1} /^unInstallSubscribe\(\) \{/{f=0} f' install.sh; sed -n '/^carpoolReloadNginx() {/,/^}/p;/^carpoolInsertPageBlock() {/,/^}/p;/^nginxPids() {/,/^}/p;/^randomFreePort() {/,/^}/p' install.sh)
# upg_ensure [nginx -t 的返回码] → 以 UPG_ROOT 为安装根跑 ensureSubscribeConfCurrent，nginx 调用记进 calls；输出它打印的内容
upg_ensure() {
    : >"${UPG_ROOT}/calls"
    env PROXY_AGENT_DIR="${UPG_ROOT}" UPG_FN="${UPG_FN}" UPG_T_RC="${1:-0}" V2RAY_LANG=zh_CN bash -c '
        source lib/i18n.sh; source lib/constants.sh; source lib/utils.sh; source lib/carpool.sh
        eval "${UPG_FN}"
        nginx() {
            echo "nginx $*" >>"${PROXY_AGENT_DIR}/calls"
            [[ "$1" == "-v" ]] && echo "nginx version: nginx/1.27.3" >&2
            [[ "$1" == "-t" ]] && return "${UPG_T_RC}"
            return 0
        }
        pgrep() { echo 1; }; curl() { return 0; }
        nginxConfigPath="${PROXY_AGENT_DIR}/nginx/"; nginxStaticPath=/var/www/html
        ensureSubscribeConfCurrent' 2>&1
}
# run_upg 旧 conf 的 listen 后缀（"" 是 http，ssl 是 https） [nginx -t 的返回码] [cert 时放上域名证书] → 从旧模板的 conf 起跑 upg_ensure
run_upg() {
    rm -rf "${UPG_ROOT}"; mkdir -p "${UPG_ROOT}/nginx" "${UPG_ROOT}/tls" "${UPG_ROOT}/carpool"
    [[ "$3" == cert ]] && : >"${UPG_ROOT}/tls/sub.example.org.crt" && : >"${UPG_ROOT}/tls/sub.example.org.key"
    printf 'server {\n    listen 50188 %s so_keepalive=on;\n    %s\n    root /var/www/html;\n    location ~ "^/s/(clashMeta|default|clashMetaProfiles|sing-box|sing-box_profiles)/([0-9a-f]{32})$" {\n        alias /x/$1/$2;\n    }\n    location / {\n    }\n}\n' \
        "$1" "$([[ "$1" == ssl ]] && echo 'server_name sub.example.org;')" >"${UPG_CONF}"
    upg_ensure "$2"
}
_upgOut=$(run_upg "")
assert_contains "$(head -1 "${UPG_CONF}")" "# proxy-agent subscribe.conf r" "订阅升级：旧模板重写成当前修订号"
assert_contains "$(grep -m1 listen "${UPG_CONF}")" "listen 50188 " "订阅升级：端口不变"
assert_equals "0" "$(grep -c 'listen 50188 ssl' "${UPG_CONF}")" "订阅升级：原来是 http 的仍是 http"
assert_equals "1|1" "$(grep -c '^nginx -t$' "${UPG_ROOT}/calls")|$(grep -c '^nginx -s reload$' "${UPG_ROOT}/calls")" "订阅升级：nginx -t 过了才 reload"
assert_contains "${_upgOut}" "订阅地址不变" "订阅升级：告诉车主重写了、地址没变"
_upgBefore=$(cat "${UPG_CONF}")
_upgOut=$(upg_ensure)
assert_equals "|${_upgBefore}" "$(cat "${UPG_ROOT}/calls")${_upgOut}|$(cat "${UPG_CONF}")" "订阅升级：已经是当前模板就什么都不做"

run_upg "" >/dev/null
sed -i.bak '1s/.*/# proxy-agent subscribe.conf r1/' "${UPG_CONF}" && rm -f "${UPG_CONF}.bak"
awk '/^    location \/ \{/ && !d { print "    # carpool-page-begin"; print "    location = /old {}"; print "    # carpool-page-end"; d = 1 } { print }' "${UPG_CONF}" >"${UPG_CONF}.new" && mv "${UPG_CONF}.new" "${UPG_CONF}"
upg_ensure >/dev/null
assert_equals "1" "$(grep -c '# carpool-page-begin' "${UPG_CONF}")" "订阅升级：拼车页面块补回、只有一份"
assert_equals "yes" "$(awk '/carpool-page-end/{e=NR} /^    location \/ \{/{l=NR} END{print (e && l && e < l) ? "yes" : "no"}' "${UPG_CONF}")" "订阅升级：页面块在 location / 之前"

# --- 订阅并口：location 做成片段，由 0 的两个回落站点或 Reality 的本机目标站点 include；没有站点能带时退回独立端口 ---
MG_FN="${UPG_FN}
$(sed -n '/^readNginxSubscribe() {/,/^}/p;/^carpoolEnsureNginxLocation() {/,/^}/p' install.sh)"
MG_ROOT="${MOCK_ROOT}/submerge"
MG_NGX="${MG_ROOT}/nginx"
# mg_run CODE → 在安装根指向 MG_ROOT 的干净 bash 里跑；nginx -t 的返回码取 MG_T_RC，allowPort 与 nginx 的调用记进 calls
mg_run() {
    env PROXY_AGENT_DIR="${MG_ROOT}" MG_FN="${MG_FN}" MG_T_RC="${MG_T_RC:-0}" MG_CORE="${MG_CORE:-1}" V2RAY_LANG=zh_CN bash -c '
        source lib/i18n.sh; source lib/constants.sh; source lib/utils.sh; source lib/carpool.sh
        eval "${MG_FN}"
        nginx() {
            echo "nginx $*" >>"${PROXY_AGENT_DIR}/calls"
            [[ "$1" == "-v" ]] && echo "nginx version: nginx/1.27.3" >&2
            [[ "$1" == "-t" ]] && return "${MG_T_RC}"
            return 0
        }
        pgrep() { echo 1; }; curl() { return 0; }; listeningPorts() { :; }
        allowPort() { echo "allowPort $*" >>"${PROXY_AGENT_DIR}/calls"; }
        nginxConfigPath="${PROXY_AGENT_DIR}/nginx/"; nginxStaticPath=/var/www/html; coreKind=${MG_CORE}
        '"$1" 2>&1
}
# mg_reset [alone] [dest] → 重建目录；alone 放一份旧版脚本写的 alone.conf（没有 include）与 0 的入站，dest 放 reality_dest.conf
mg_reset() {
    rm -rf "${MG_ROOT:?}"
    mkdir -p "${MG_NGX}" "${MG_ROOT}/tls" "${MG_ROOT}/carpool" "${MG_ROOT}/xray/conf" "${MG_ROOT}/sing-box/conf/config"
    : >"${MG_ROOT}/calls"
    if [[ " $* " == *" alone "* ]]; then
        printf '%s\n' 'server {' '    listen 127.0.0.1:31300;' '    server_name _;' '    return 403;' '}' \
            'server {' '    listen 127.0.0.1:31302 http2;' '    server_name a.example.org;' '    root /var/www/html;' '    location / {' '    }' '}' \
            'server {' '    listen 127.0.0.1:31300 proxy_protocol;' '    server_name a.example.org;' '    root /var/www/html;' '    location / {' '    }' '}' >"${MG_NGX}/alone.conf"
        printf '%s\n' '{"inbounds":[{"port":8443,"protocol":"vless"}]}' >"${MG_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json"
    fi
    if [[ " $* " == *" dest "* ]]; then
        printf '%s\n' 'server {' '    listen 127.0.0.1:31305 ssl;' '    server_name r.example.org;' '    root /var/www/html;' '    location / {' '    }' '}' >"${MG_NGX}/reality_dest.conf"
    fi
}
mg_xray7() { printf '{"inbounds":[{"port":443,"protocol":"dokodemo-door"},{"listen":"127.0.0.1","streamSettings":{"realitySettings":{"target":"%s"}}}]}\n' "$1" >"${MG_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json"; }
mg_sb7() { printf '{"inbounds":[{"listen_port":2053,"tls":{"reality":{"handshake":{"server":"%s","server_port":31305}}}}]}\n' "$1" >"${MG_ROOT}/sing-box/conf/config/07_VLESS_vision_reality_inbounds.json"; }
MG_READ='readNginxSubscribe; echo "${subscribeType}|${subscribePort}|${subscribeDomain}"'

assert_equals "2|1" "$(sed -n '/^updateRedirectNginxConf() {/,/^writeHttpRedirectNginxConf() {/p' install.sh | grep -c 'include ${nginxConfigPath}subscribe_locations\*\.inc;')|$(sed -n '/^renderRealityLocalDest() {/,/^EOF$/p' install.sh | grep -c 'include ${nginxConfigPath}subscribe_locations\*\.inc;')" \
    "并口模板：0 的两个回落站点与 Reality 本机目标站点都带通配 include（片段不在时 nginx -t 照过）"
mg_reset alone
assert_equals "rc=1" "$(mg_run 'subscribeMergedHost; echo "rc=$?"')" "并口宿主：alone.conf 还没 include 片段时不算"
assert_equals "8443 a.example.org" "$(mg_run 'subscribeMergedHost any')" "并口宿主：Xray 的 0 在，端口取它的入站、域名取回落站点的 server_name"
assert_equals "rc=1" "$(MG_CORE=2 mg_run 'subscribeMergedHost any; echo "rc=$?"')" "并口宿主：sing-box 内核不认 alone.conf（它的 0 没有回落站点）"
_mgOut=$(mg_run 'subscribeTryMerge; echo "rc=$?"')
assert_contains "${_mgOut}" "rc=0" "并入：有 0 就并成，不问端口"
assert_contains "${_mgOut}" "共用 8443 端口" "并入：说明订阅走哪个端口"
assert_equals "2" "$(grep -c 'include .*subscribe_locations\*\.inc;' "${MG_NGX}/alone.conf")" "并入：两个回落站点都 include 片段（0 按 ALPN 分流，只进一个就有一半客户端 404）"
assert_equals "yes" "$(awk '/subscribe_locations/{i=NR} /location \/ \{/{ if (i != NR - 1) bad = 1 } END{print bad ? "no" : "yes"}' "${MG_NGX}/alone.conf")" "并入：include 紧挨在各自的 location / 之前"
assert_equals "# merged a.example.org|0|2" "$(sed -n 2p "${MG_NGX}/subscribe.conf")|$(grep -c '^server' "${MG_NGX}/subscribe.conf")|$(grep -c '^map ' "${MG_NGX}/subscribe.conf")" \
    "并入：subscribe.conf 只剩标记行与两个 map，没有 server 块"
assert_equals "2" "$(grep -c '^    location ~ "\^/s/' "${MG_NGX}/subscribe_locations.inc")" "并入：两个订阅 location 进片段"
assert_equals "https|8443|a.example.org" "$(mg_run "${MG_READ}")" "并入后读订阅：端口是 0 的端口、域名是站点的域名"
assert_equals "a.example.org:8443|a.example.org" "$(mg_run 'subscribeType=https; subscribePort=8443; subscribeAuthority a.example.org; subscribePort=443; subscribeAuthority a.example.org' | paste -sd'|' -)" \
    "订阅地址：https 的 443 不写端口，其余照写"
_mgBefore=$(cat "${MG_NGX}/alone.conf")
mg_run 'subscribeEnsureIncludes'
assert_equals "${_mgBefore}" "$(cat "${MG_NGX}/alone.conf")" "并入：include 已在就不重复加"
# 拼车页面块进片段；装机收尾重写片段时补回
mg_run 'carpoolEnsureNginxLocation on' >/dev/null
assert_equals "1|0" "$(grep -c '# carpool-page-begin' "${MG_NGX}/subscribe_locations.inc")|$(grep -c 'carpool-page' "${MG_NGX}/subscribe.conf")" "并口下开拼车页面：块进片段，不进 subscribe.conf"
mg_run 'subscribeSettleMerged' >/dev/null
assert_equals "1|2" "$(grep -c '# carpool-page-begin' "${MG_NGX}/subscribe_locations.inc")|$(grep -c 'paSubUserinfo;' "${MG_NGX}/subscribe_locations.inc")" "并口对账（宿主还在）：片段重写，拼车页面块补回、只有一份"
# 0 没了、也没有本机目标的 7：退回独立端口
rm -f "${MG_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json"
assert_equals "||" "$(mg_run "${MG_READ}")" "并口的宿主没了：读订阅当没装（不给出连不上的地址）"
: >"${MG_ROOT}/tls/a.example.org.crt"; : >"${MG_ROOT}/tls/a.example.org.key"
_mgOut=$(mg_run 'randomNum() { echo 20000; }; listeningPorts() { [[ "$1" != tcp ]] || seq 20000 20004; }; subscribeSettleMerged')
_mgPort=$(grep -m1 'listen' "${MG_NGX}/subscribe.conf" | awk '{print $2}')
assert_equals "20005" "${_mgPort}" "并口对账（宿主没了）：退回独立端口，端口自动挑、跳过本机已经有程序在听的"
assert_equals "1|no|1" "$(grep -c "^allowPort ${_mgPort}\$" "${MG_ROOT}/calls")|$([[ -e "${MG_NGX}/subscribe_locations.inc" ]] && echo yes || echo no)|$(grep -c 'server_name a.example.org;' "${MG_NGX}/subscribe.conf")" \
    "退回独立端口：端口放行、片段删掉、域名用并口时记下的"
assert_equals "1" "$(grep -c '# carpool-page-begin' "${MG_NGX}/subscribe.conf")" "退回独立端口：拼车页面块跟过来"
assert_contains "${_mgOut}" "订阅改用独立端口 ${_mgPort}" "退回独立端口：提示里写明新端口与链接变了"
assert_equals "https|${_mgPort}|a.example.org" "$(mg_run "currentHost=a.example.org; ${MG_READ}")" "退回之后读订阅：就是普通的独立端口订阅"

# 没有 0，7 的目标是本机域名：跟 7 的端口；目标是外站或 reality_dest.conf 只是残留就不算
mg_reset dest
mg_xray7 "dl.google.com:443"
assert_equals "rc=1" "$(mg_run 'subscribeMergedHost any; echo "rc=$?"')" "并口宿主：7 的目标是外站，reality_dest.conf 只是残留，不算"
assert_equals "rc=1|no" "$(mg_run 'subscribeTryMerge; echo "rc=$?"')|$([[ -e "${MG_NGX}/subscribe.conf" ]] && echo yes || echo no)" "并入：没有宿主返回 1，不留文件"
mg_xray7 "127.0.0.1:31305"
assert_equals "443 r.example.org" "$(mg_run 'subscribeMergedHost any')" "并口宿主：Xray 的 7 目标是本机，端口取它的对外端口"
mg_run 'subscribeTryMerge' >/dev/null
assert_equals "1|https|443|r.example.org" "$(grep -c 'subscribe_locations' "${MG_NGX}/reality_dest.conf")|$(mg_run "${MG_READ}")" "并入 7：reality_dest.conf include 片段，订阅走 7 的端口"
mg_reset dest
mg_sb7 "127.0.0.1"
assert_equals "2053 r.example.org" "$(MG_CORE=2 mg_run 'subscribeMergedHost any')" "并口宿主：sing-box 内核的 7 握手目标是本机，端口取 listen_port"
mg_sb7 "dl.google.com"
assert_equals "rc=1" "$(MG_CORE=2 mg_run 'subscribeMergedHost any; echo "rc=$?"')" "并口宿主：sing-box 的 7 握手目标是外站，不算"
# 0 与本机目标的 7 都在：按 0 的端口给地址，两个站点都带着片段
mg_reset alone dest
mg_xray7 "127.0.0.1:31305"
mg_run 'subscribeTryMerge' >/dev/null
assert_equals "https|8443|a.example.org|2|1" "$(mg_run "${MG_READ}")|$(grep -c 'subscribe_locations' "${MG_NGX}/alone.conf")|$(grep -c 'subscribe_locations' "${MG_NGX}/reality_dest.conf")" \
    "0 与本机目标的 7 都在：地址按 0 的端口，三个站点都 include"
# nginx -t 不过：动过的文件逐字还原
mg_reset alone
_mgBefore=$(cat "${MG_NGX}/alone.conf")
assert_equals "rc=1" "$(MG_T_RC=1 mg_run 'subscribeTryMerge; echo "rc=$?"')" "并入（nginx -t 不过）：返回 1"
assert_equals "${_mgBefore}|no|no|0" "$(cat "${MG_NGX}/alone.conf")|$([[ -e "${MG_NGX}/subscribe.conf" ]] && echo yes || echo no)|$([[ -e "${MG_NGX}/subscribe_locations.inc" ]] && echo yes || echo no)|$(find "${MG_NGX}" -name '*.bak' | wc -l | tr -d ' ')" \
    "并入（nginx -t 不过）：alone.conf 逐字还原，不留并口文件与备份"
# 备份复制不成：什么都不改；并成之后备份留到 nginx 起来才删
mg_reset alone
assert_equals "rc=1|${_mgBefore}|no|0" "$(mg_run 'cp() { return 1; }; subscribeTryMerge; echo "rc=$?"')|$(cat "${MG_NGX}/alone.conf")|$([[ -e "${MG_NGX}/subscribe.conf" ]] && echo yes || echo no)|$(find "${MG_NGX}" -name '*.bak' | wc -l | tr -d ' ')" \
    "并入（备份复制不成）：返回 1，alone.conf 没动、不写并口文件"
mg_run 'subscribeTryMerge' >/dev/null
assert_equals "${_mgBefore}" "$(cat "${MG_NGX}/alone.conf.merge.bak")" "并入成功：备份还留着（nginx -t 过了不等于起得来）"
mg_run 'handleNginx() { :; }; subscribeMergeRestart; echo "rc=$?"' >/dev/null
assert_equals "0|2" "$(find "${MG_NGX}" -name '*.bak' | wc -l | tr -d ' ')|$(grep -c 'subscribe_locations' "${MG_NGX}/alone.conf")" "并入后 nginx 起来了：备份删掉，并口留着"
# 已有独立端口的订阅不自动并：装机收尾按原端口重写；账号管理里的入口确认后才并
MG_OLD_SUB='server {\n    listen 50188 so_keepalive=on;\n    root /var/www/html;\n    # sing-box\n    location / {\n    }\n}\n'
mg_reset alone
printf "${MG_OLD_SUB}" >"${MG_NGX}/subscribe.conf"
assert_equals "rc=1" "$(mg_run 'subscribeIsMerged; echo "rc=$?"')" "已有独立端口的订阅：不算并口"
_mgBefore=$(cat "${MG_NGX}/subscribe.conf")
mg_run 'handleNginx() { :; }; carpoolRefreshSubscribe() { :; }; carpoolEnabled() { return 1; }; subscribeMergeExisting <<<"n"' >/dev/null
assert_equals "${_mgBefore}" "$(cat "${MG_NGX}/subscribe.conf")" "并到节点端口：答 n 什么都不动"
_mgOut=$(mg_run 'handleNginx() { echo "handleNginx $*"; }; carpoolRefreshSubscribe() { echo refreshed; }; carpoolEnabled() { return 1; }; subscribeMergeExisting <<<"y"')
assert_equals "# merged a.example.org" "$(sed -n 2p "${MG_NGX}/subscribe.conf")" "并到节点端口：答 y 后改成并口"
assert_contains "$(paste -sd'|' - <<<"${_mgOut}")" "handleNginx stop|handleNginx start force|refreshed" "并到节点端口：nginx 重起、订阅文件按新地址重建"
assert_contains "$(mg_run 'subscribeMergeExisting <<<"y"')" "现在并不了" "并到节点端口：已经并口的机器给出说明，不重复并"
# nginx -t 过了、带着并口配置却起不来：独立端口的订阅与 alone.conf 逐字放回去，照原配置再起一次
mg_reset alone
printf "${MG_OLD_SUB}" >"${MG_NGX}/subscribe.conf"
_mgBefore="$(cat "${MG_NGX}/subscribe.conf")|$(cat "${MG_NGX}/alone.conf")"
MG_NGINX_DOWN='handleNginx() { echo "handleNginx $1 $(grep -c "^# merged" "${nginxConfigPath}subscribe.conf")"; [[ "$1" != "start" ]] || ! grep -q "^# merged" "${nginxConfigPath}subscribe.conf" || exit 1; }
    carpoolRefreshSubscribe() { echo refreshed; }; carpoolEnabled() { return 1; }; settlePortRules() { echo settled; }'
_mgOut=$(mg_run "${MG_NGINX_DOWN}; subscribeMergeExisting <<<\"y\"; echo \"rc=\$?\"")
assert_equals "${_mgBefore}|no|0" "$(cat "${MG_NGX}/subscribe.conf")|$(cat "${MG_NGX}/alone.conf")|$([[ -e "${MG_NGX}/subscribe_locations.inc" ]] && echo yes || echo no)|$(find "${MG_NGX}" -name '*.bak' | wc -l | tr -d ' ')" \
    "并到节点端口（nginx 起不来）：订阅与 alone.conf 逐字还原，不留片段与备份"
assert_equals "handleNginx stop 1|handleNginx start 1|handleNginx start 0|rc=1|0" "$(grep -E '^handleNginx|^rc=' <<<"${_mgOut}" | paste -sd'|' -)|$(grep -cE 'refreshed|settled' <<<"${_mgOut}")" \
    "并到节点端口（nginx 起不来）：还原后照原配置再起一次，返回 1，不重建订阅、不收端口"
assert_contains "${_mgOut}" "并入失败，订阅保持原样" "并到节点端口（nginx 起不来）：说明订阅没变"
# 订阅还没装、能并口的机器（菜单里第一次生成订阅）：同样等 nginx 起来才算，起不来就回到没装订阅的样子
mg_reset alone
_mgBefore=$(cat "${MG_NGX}/alone.conf")
_mgOut=$(mg_run "${MG_NGINX_DOWN}; bootStartup() { :; }; (installSubscribe); echo \"rc=\$?\"")
assert_equals "${_mgBefore}|no|no|0|rc=1" "$(cat "${MG_NGX}/alone.conf")|$([[ -e "${MG_NGX}/subscribe.conf" ]] && echo yes || echo no)|$([[ -e "${MG_NGX}/subscribe_locations.inc" ]] && echo yes || echo no)|$(find "${MG_NGX}" -name '*.bak' | wc -l | tr -d ' ')|$(grep -o 'rc=[0-9]*' <<<"${_mgOut}")" \
    "首次生成订阅并口（nginx 起不来）：alone.conf 逐字还原、不留并口文件，退出 1"
# 旧版脚本的自偷把 Reality 目标写成「域名:订阅端口」：这种机器订阅端口不能撤
mg_reset alone
printf "${MG_OLD_SUB}" >"${MG_NGX}/subscribe.conf"
mg_xray7 "a.example.org:50188"
_mgBefore=$(cat "${MG_NGX}/subscribe.conf")
_mgOut=$(mg_run 'subscribeMergeExisting <<<"y"')
assert_equals "${_mgBefore}" "$(cat "${MG_NGX}/subscribe.conf")" "并到节点端口：Reality 目标指着订阅端口时不并（并了那个端口没人听，Reality 全断）"
assert_contains "${_mgOut}" "主菜单 5 重选一次 Reality 目标" "并到节点端口：告诉用户先重选目标"
assert_equals "rc=1" "$(mg_run 'subscribeTryMerge; echo "rc=$?"')" "并入：订阅端口被 Reality 当目标时返回 1，文件不动"
mg_xray7 "127.0.0.1:31305"
assert_equals "rc=1" "$(mg_run 'subscribePortIsRealityTarget 50188; echo "rc=$?"')" "目标换成新写法（127.0.0.1:31305）后不再拦"
mg_sb7 "a.example.org"
assert_equals "rc=0|rc=1" "$(MG_CORE=2 mg_run 'subscribePortIsRealityTarget 31305; echo "rc=$?"')|$(MG_CORE=2 mg_run 'subscribePortIsRealityTarget 50188; echo "rc=$?"')" "sing-box 的握手端口同样认"
assert_equals "0" "$(grep -c 'location = /old' "${UPG_CONF}")" "订阅升级：页面块是按当前模板重新生成的"

run_upg "" 1 >/dev/null
assert_equals "server {|0" "$(head -1 "${UPG_CONF}")|$(grep -c paSubFormat "${UPG_CONF}")" "订阅升级（nginx -t 不过）：还原成旧配置"
assert_equals "0" "$(grep -c 'nginx -s reload' "${UPG_ROOT}/calls")" "订阅升级（nginx -t 不过）：不 reload"

run_upg ssl >/dev/null
assert_contains "$(head -1 "${UPG_CONF}")" "server {" "订阅升级：https 订阅的证书不在了就不动（重写会降成 http）"
run_upg ssl 0 cert >/dev/null
assert_equals "server_name sub.example.org;|yes" "$(grep -m1 -o 'server_name [^ ]*' "${UPG_CONF}")|$(grep -m1 listen "${UPG_CONF}" | grep -q 'listen 50188 ssl' && echo yes)" "订阅升级：https 订阅重写后仍是 https、域名不变"

echo ""

echo -e "${YELLOW}=== 测试进菜单时的更新检查：一天最多查一次，查没查到都记进缓存 ===${NC}"

CFU_ROOT="${MOCK_ROOT}/cfu.root"
CFU_FN=$(sed -n '/^compareVersions() {/,/^}/p;/^checkForUpdates() {/,/^}/p' install.sh)
# cfu [API] [ENV] → 原文执行 checkForUpdates，查 GitHub 是桩（API 为空即查不通），本版 v1.6.0；打印「返回码|查了几次|缓存内容|LATEST_VERSION」
cfu() {
    : >"${CFU_ROOT}.calls"
    env PROXY_AGENT_DIR="${CFU_ROOT}" CFU_FN="${CFU_FN}" CFU_API="${1:-}" CFU_CALLS="${CFU_ROOT}.calls" ${2:-} bash -c '
        source lib/i18n.sh; source lib/constants.sh; source lib/utils.sh
        eval "${CFU_FN}"
        getLatestReleaseVersion() { echo x >>"${CFU_CALLS}"; echo "${CFU_API}"; }
        SCRIPT_VERSION=v1.6.0
        checkForUpdates; rc=$?
        echo "${rc}|$(grep -c . "${CFU_CALLS}")|$(cat "${PROXY_AGENT_DIR}/latest_version_cache" 2>/dev/null || echo none)|${LATEST_VERSION:-}"'
}
# cfu_age → 缓存改成 25 小时前写的
cfu_age() { touch -d "@$(($(date +%s) - 90000))" "${CFU_ROOT}/latest_version_cache"; }
rm -rf "${CFU_ROOT}" && mkdir -p "${CFU_ROOT}"
assert_equals "1|1||" "$(cfu)" "更新检查：GitHub 不通，查一次，记下空缓存"
assert_equals "1|0||" "$(cfu v1.7.0)" "更新检查：上次没查到，一天之内也不再查（GitHub 不通时不再每次进菜单都等超时）"
cfu_age
assert_equals "0|1|v1.7.0|v1.7.0" "$(cfu v1.7.0)" "更新检查：缓存过了一天重新查，查到新版本记下、导出给菜单头"
assert_equals "0|0|v1.7.0|v1.7.0" "$(cfu v9.9.9)" "更新检查：一天之内用缓存里的版本，不查"
cfu_age
assert_equals "1|1|v1.6.0|" "$(cfu v1.6.0)" "更新检查：已是最新，记下、不提示"
cfu_age
assert_equals "1|1||" "$(cfu '<html>rate limited')" "更新检查：查回来的不是版本号，当没查到记空"
touch -d "@$(($(date +%s) + 90000))" "${CFU_ROOT}/latest_version_cache"
assert_equals "0|1|v1.7.0|v1.7.0" "$(cfu v1.7.0)" "更新检查：缓存时间在未来（时钟曾经超前）算过期，重新查"
rm -f "${CFU_ROOT}/latest_version_cache"
assert_equals "0|1|none|v1.7.0" "$(cfu v1.7.0 DRY_RUN=1)" "更新检查：dry-run 照查，不写缓存"
rm -rf "${CFU_ROOT}"
assert_equals "0|1|none|v1.7.0" "$(cfu v1.7.0)" "更新检查：安装根不在时照查，不写缓存"

echo ""

echo -e "${YELLOW}=== 测试脚本更新与回滚：release 整套下到暂存目录，校验过了才换进安装根 ===${NC}"

REL_FNS=$(sed -n '/^releaseFetch() {/,/^}/p;/^releaseTreeStage() {/,/^}/p;/^scriptTreeCommit() {/,/^}/p;/^compareVersions() {/,/^}/p;/^rollbackScript() {/,/^}/p;/^updateV2RayAgent() {/,/^}/p' install.sh)
assert_equals "6" "$(grep -c '^[a-zA-Z0-9]*() {$' <<<"${REL_FNS}")" "更新与回滚：六个函数都抽到原文"
REL_SITE="${MOCK_ROOT}/rel.site"
REL_ROOT="${MOCK_ROOT}/rel.root"
REL_TMP="${MOCK_ROOT}/rel.tmp"
REL_LOG="${MOCK_ROOT}/rel.log"
REL_SRC="${MOCK_ROOT}/rel.src"

# mk_rel WHERE VERSION MODULE… → 在假的 release 站点的 WHERE（download/<tag> 或 latest/download）下摆四个资产；REL_BREAK 点名的模块写成语法不通的
mk_rel() {
    local dir="${REL_SITE}/$1" ver=$2 m work="${MOCK_ROOT}/rel.work"
    shift 2
    rm -rf "${work}" "${dir}" && mkdir -p "${dir}" "${work}/lib" "${work}/shell/lang"
    for m in "$@"; do echo "# ${ver} ${m}" >"${work}/lib/${m}.sh"; done
    [[ -z "${REL_BREAK:-}" ]] || echo 'if then' >"${work}/lib/${REL_BREAK}.sh"
    echo "# ${ver} zh" >"${work}/shell/lang/zh_CN.sh"
    echo "# ${ver} en" >"${work}/shell/lang/en_US.sh"
    echo "${ver}" >"${work}/VERSION"
    echo "# ${ver} install" >"${dir}/install.sh"
    tar -czf "${dir}/lib_bundle.tar.gz" -C "${work}" lib shell VERSION
    (cd "${dir}" && sha256sum install.sh >install.sh.sha256 && sha256sum lib_bundle.tar.gz >lib_bundle.tar.gz.sha256)
    rm -rf "${work}"
}
# mk_root → 一个 1.5.0 的安装根，模块比 1.4.1 多一个 carpool；顺手清掉取过的地址记录与临时目录
mk_root() {
    local m
    rm -rf "${REL_ROOT}" "${REL_TMP}" "${REL_LOG}" && mkdir -p "${REL_ROOT}/lib" "${REL_ROOT}/shell/lang" "${REL_TMP}"
    for m in i18n utils carpool; do echo "# 1.5.0 ${m}" >"${REL_ROOT}/lib/${m}.sh"; done
    echo "# 1.5.0 zh" >"${REL_ROOT}/shell/lang/zh_CN.sh"
    echo 1.5.0 >"${REL_ROOT}/VERSION"
    echo "# 1.5.0 install" >"${REL_ROOT}/install.sh"
}
REL_OLD_STATE="1.5.0|# 1.5.0 install|carpool.sh=# 1.5.0 carpool i18n.sh=# 1.5.0 i18n utils.sh=# 1.5.0 utils "
# rel_state → 安装根现在的样子：版本号|install.sh 的内容|lib 里每个文件与它的第一行
rel_state() {
    echo "$(cat "${REL_ROOT}/VERSION")|$(cat "${REL_ROOT}/install.sh")|$(cd "${REL_ROOT}/lib" && for f in *; do printf '%s=%s ' "${f}" "$(head -1 "${f}")"; done)"
}
rel_inode() { ls -i "${REL_ROOT}/install.sh" | awk '{print $1}'; }
# run_rel CODE → 子 shell 里执行 CODE：curl 是从假站点取文件的桩（取过的地址记进 REL_LOG），临时目录收在 REL_TMP
run_rel() {
    env PROXY_AGENT_DIR="${REL_ROOT}" TMPDIR="${REL_TMP}" REL_SITE="${REL_SITE}" REL_LOG="${REL_LOG}" REL_SRC="${REL_SRC}" REL_FNS="${REL_FNS}" V2RAY_LANG=zh_CN bash -c '
        source lib/i18n.sh; source lib/utils.sh
        eval "${REL_FNS}"
        curl() {
            local out url
            while [[ $# -gt 0 ]]; do case "$1" in -o) out=$2; shift 2 ;; --connect-timeout | -m) shift 2 ;; -*) shift ;; *) url=$1; shift ;; esac; done
            echo "${url#*/releases/}" >>"${REL_LOG}"
            [[ -f "${REL_SITE}/${url#*/releases/}" ]] || return 22
            cp "${REL_SITE}/${url#*/releases/}" "${out}"
        }
        '"$1"
}

mk_rel download/v1.4.1 1.4.1 i18n utils
mk_rel latest/download 1.6.0 i18n utils carpool topo
mk_root
_out=$(run_rel 'd=$(releaseTreeStage v1.4.1 script); echo "rc=$? $(cd "${d}" && find . -type f | LC_ALL=C sort | tr "\n" " ")"; rm -rf "${d}"' 2>&1)
assert_equals "rc=0 ./VERSION ./install.sh ./lib/i18n.sh ./lib/utils.sh ./shell/lang/en_US.sh ./shell/lang/zh_CN.sh " "${_out}" "暂存：给了 tag、要脚本时整套下来，解开后只剩要落地的文件（压缩包与 .sha256 不留）"
assert_equals "download/v1.4.1/lib_bundle.tar.gz download/v1.4.1/lib_bundle.tar.gz.sha256 download/v1.4.1/install.sh download/v1.4.1/install.sh.sha256" "$(paste -sd' ' "${REL_LOG}")" \
    "暂存：四个资产都从那个 tag 的 release 取"
rm -f "${REL_LOG}"
_out=$(run_rel 'd=$(releaseTreeStage ""); echo "rc=$? $(cat "${d}/VERSION") $([[ -e "${d}/install.sh" ]] && echo script || echo noscript)"; rm -rf "${d}"' 2>&1)
assert_equals "rc=0 1.6.0 noscript|latest/download/lib_bundle.tar.gz latest/download/lib_bundle.tar.gz.sha256" "${_out}|$(paste -sd' ' "${REL_LOG}")" \
    "暂存：不给 tag 取最新 release、不要脚本时只下模块包（自举走这条，不经 GitHub API）"

# rel_bad FRAGMENT WHAT [SETUP] → 现在的 v1.4.1 是坏的（或 SETUP 这段代码先把本机改坏）：暂存得返回 1、说出原因、不留临时目录；验完把 v1.4.1 摆回好的
rel_bad() {
    _out=$(run_rel "${3:-}"'d=$(releaseTreeStage v1.4.1 script); echo "rc=$? dir=${d}"' 2>&1)
    assert_equals "rc=1 dir=|0" "$(tail -1 <<<"${_out}")|$(find "${REL_TMP}" -mindepth 1 | wc -l | tr -d ' ')" "暂存（$2）：返回 1，不留临时目录"
    assert_contains "${_out}" "$1" "暂存（$2）：说出原因"
    mk_rel download/v1.4.1 1.4.1 i18n utils
}
# rel_path_without TOOL → 打印一个目录，PATH 上除 TOOL 以外的命令都链接在里面：拿它当 PATH，就是一台没装 TOOL 的机器
rel_path_without() {
    local out="${MOCK_ROOT}/rel.no-$1" dir
    local -a dirs found
    rm -rf "${out}" && mkdir -p "${out}"
    IFS=: read -ra dirs <<<"${PATH}"
    for dir in "${dirs[@]}"; do
        found=("${dir}"/*)
        [[ ! -e "${found[0]}" ]] || ln -s "${found[@]}" "${out}/" 2>/dev/null
    done
    rm -f "${out}/$1"
    echo "${out}"
}
echo tampered >>"${REL_SITE}/download/v1.4.1/lib_bundle.tar.gz"
rel_bad "lib_bundle.tar.gz 的 SHA256 对不上" "模块包被改过"
echo tampered >>"${REL_SITE}/download/v1.4.1/install.sh"
rel_bad "install.sh 的 SHA256 对不上" "脚本被改过"
rm -f "${REL_SITE}/download/v1.4.1/install.sh.sha256"
rel_bad "下载失败" "release 少一个资产"
REL_BREAK=utils mk_rel download/v1.4.1 1.4.1 i18n utils
rel_bad "lib/utils.sh" "包的 SHA256 对、里面有个模块语法不通"
: >"${REL_SITE}/download/v1.4.1/install.sh"
(cd "${REL_SITE}/download/v1.4.1" && sha256sum install.sh >install.sh.sha256)
rel_bad "not a usable script: install.sh" "脚本的 SHA256 对、但是空的"
REL_WORK="${MOCK_ROOT}/rel.work"
mkdir -p "${REL_WORK}" && tar -xzf "${REL_SITE}/download/v1.4.1/lib_bundle.tar.gz" -C "${REL_WORK}" && rm -f "${REL_WORK}/VERSION"
tar -czf "${REL_SITE}/download/v1.4.1/lib_bundle.tar.gz" -C "${REL_WORK}" lib shell && rm -rf "${REL_WORK}"
(cd "${REL_SITE}/download/v1.4.1" && sha256sum lib_bundle.tar.gz >lib_bundle.tar.gz.sha256)
rel_bad "包里没有 VERSION" "包的 SHA256 对、里面没有 VERSION"
: >"${REL_SITE}/download/v1.4.1/lib_bundle.tar.gz.sha256"
: >"${REL_SITE}/download/v1.4.1/install.sh.sha256"
rel_bad "lib_bundle.tar.gz 的 SHA256 对不上" "校验文件是空的、本机又算不出 SHA256" "PATH='$(rel_path_without sha256sum)'; "
rel_bad "没有 tar，装上 tar 再跑" "本机没有 tar" "PATH='$(rel_path_without tar)'; "
rm -f "${REL_LOG}"
_out=$(run_rel 'releaseTreeStage "v1;id" script; echo "rc=$?"' 2>&1)
assert_equals "rc=1|no" "$(tail -1 <<<"${_out}")|$([[ -e "${REL_LOG}" ]] && echo yes || echo no)" "暂存：不像版本号的 tag 直接拒绝，一个请求都不发"

# 落地：先在安装根里抄成 .new，全抄完才改名换上
mk_root
rm -rf "${REL_SRC}" && mkdir -p "${REL_SRC}/lib" "${REL_SRC}/shell/lang"
echo "# new i18n" >"${REL_SRC}/lib/i18n.sh"
echo "# new zh" >"${REL_SRC}/shell/lang/zh_CN.sh"
echo 9.9.9 >"${REL_SRC}/VERSION"
echo "# new install" >"${REL_SRC}/install.sh"
_inode=$(rel_inode)
_out=$(run_rel 'scriptTreeCommit "${REL_SRC}"; echo "rc=$?"')
assert_equals "rc=0|9.9.9|# new install|i18n.sh=# new i18n |# new zh" "${_out}|$(rel_state)|$(cat "${REL_ROOT}/shell/lang/zh_CN.sh")" "落地：四样都换成新的，lib 整个换（新版本没有的 utils、carpool 不留）"
assert_equals "700|replaced|" "$(stat -c %a "${REL_ROOT}/install.sh" 2>/dev/null || stat -f %Lp "${REL_ROOT}/install.sh")|$([[ "$(rel_inode)" != "${_inode}" ]] && echo replaced || echo rewritten)|$(find "${REL_ROOT}" -name '*.new' -o -name '*.old' | head -1)" \
    "落地：install.sh 是改名换上的新文件（正在跑的那份不被原地改写），权限 700，不留 .new / .old"
assert_equals "# new i18n|9.9.9" "$(cat "${REL_SRC}/lib/i18n.sh")|$(cat "${REL_SRC}/VERSION")" "落地：来源目录不动（本地备份回滚完还在）"
mk_root
_out=$(run_rel 'mkdir -p "${TMPDIR}/only" "${TMPDIR}/none" && echo 2.0.0 >"${TMPDIR}/only/VERSION"; scriptTreeCommit "${TMPDIR}/only"; echo "rc=$?"; scriptTreeCommit "${TMPDIR}/none"; echo "rc=$?"' | paste -sd' ' -)
assert_equals "rc=0 rc=1|2.0.0|${REL_OLD_STATE#*|}" "${_out}|$(rel_state)" "落地：来源里有哪样换哪样；一样都没有返回 1（空的备份不能报成回退成功）"
mk_root
_out=$(run_rel 'cp() { [[ "$2" != */VERSION ]] && command cp "$@"; }; scriptTreeCommit "${REL_SRC}"; echo "rc=$?"')
assert_equals "rc=1|${REL_OLD_STATE}|" "${_out}|$(rel_state)|$(find "${REL_ROOT}" -name '*.new' | head -1)" "落地：抄到一半失败（磁盘满）时安装根原样不动，抄了一半的 .new 清掉"
mk_root
_out=$(run_rel 'mv() { [[ "${*: -1}" != */lib.old ]] && command mv "$@"; }; scriptTreeCommit "${REL_SRC}"; echo "rc=$?"')
assert_equals "rc=1" "${_out}" "落地：旧目录挪不开时返回 1，不报成换好了"
mk_root
_out=$(run_rel 'mv() { [[ "${*: -1}" != */install.sh ]] && command mv "$@"; }; scriptTreeCommit "${REL_SRC}"; echo "rc=$?"')
assert_equals "rc=1" "${_out}" "落地：新文件改名换不上时返回 1，不报成换好了"

# aliasInstall：从安装根以外跑的那份脚本进安装根，走的也是这条落地的路（原文执行；建 pasly 链接那步桩掉）
AL_FN=$(sed -n '/^aliasInstall() {/,/^}/p' install.sh)
REL_CLONE="${MOCK_ROOT}/rel.clone"
# run_al OWN_LIB [PRE] → 脚本在 REL_CLONE；OWN_LIB 非空表示加载的就是它同级的 lib（入口在加载完模块时记下的 _SCRIPT_OWN_LIB），
# PRE 是先执行的代码；打印退出码
run_al() {
    AL_FN="${AL_FN}" AL_OWN="$1" AL_STALE="${AL_STALE:-}" AL_CLONE="${REL_CLONE}" run_rel "${2:-}"'
        eval "${AL_FN}"
        _SCRIPT_DIR="${AL_CLONE}" _SCRIPT_OWN_LIB="${AL_OWN}" _SCRIPT_STALE_LIB="${AL_STALE}" HOME=/nonexistent
        ln() { :; }
        (aliasInstall >/dev/null 2>&1); echo "rc=$?"'
}
mk_root
rm -rf "${REL_CLONE}" && mkdir -p "${REL_CLONE}/lib" "${REL_CLONE}/shell/lang"
echo "# clone i18n" >"${REL_CLONE}/lib/i18n.sh"; echo "# clone utils" >"${REL_CLONE}/lib/utils.sh"; echo "# clone zh" >"${REL_CLONE}/shell/lang/zh_CN.sh"
echo 9.9.9 >"${REL_CLONE}/VERSION"; echo "# clone install of Proxy-agent" >"${REL_CLONE}/install.sh"
ln "${REL_ROOT}/install.sh" "${REL_ROOT}/being-read"
assert_equals "rc=0|9.9.9|# clone install of Proxy-agent|i18n.sh=# clone i18n utils.sh=# clone utils " "$(run_al 1)|$(rel_state)" \
    "aliasInstall（clone 的目录）：脚本、lib、语言文件、VERSION 整套换进安装根，这版没有的模块不留"
assert_equals "# 1.5.0 install" "$(cat "${REL_ROOT}/being-read")" "aliasInstall：旧脚本是改名换掉的，定时任务正在读的那份（同一个 inode）内容没被改写"
mk_root
rm -rf "${REL_CLONE}" && mkdir -p "${REL_CLONE}/lib" && echo unrelated >"${REL_CLONE}/lib/notes.txt" && echo "# lone install of Proxy-agent" >"${REL_CLONE}/install.sh"
assert_equals "rc=0|1.5.0|# lone install of Proxy-agent|${REL_OLD_STATE##*|}|0" "$(run_al "")|$(rel_state)|$(find "${REL_TMP}" -mindepth 1 | wc -l | tr -d ' ')" \
    "aliasInstall（单独一份脚本，同级恰好有个不相干的 lib/）：只换脚本，安装根的模块不动，不留临时目录"
mk_root
assert_equals "rc=1|${REL_OLD_STATE}" "$(run_al "" 'cp() { return 1; }; ')|$(rel_state)" "aliasInstall：换不进去时退出 1，安装根原样"
# 过期重新自举没拉到、这次沿用的是安装根里上次装的 lib（AL_STALE）：脚本不落进去，不然安装根从此是新脚本配旧 lib、也不再自举
mk_root
assert_equals "rc=0|${REL_OLD_STATE}" "$(AL_STALE=1 run_al "")|$(rel_state)" "aliasInstall（这次沿用安装根的旧 lib）：脚本不落进安装根，那里留着配套的旧脚本"
rm -f "${REL_ROOT}/install.sh"
assert_equals "rc=0|# lone install of Proxy-agent" "$(AL_STALE=1 run_al "")|$(cat "${REL_ROOT}/install.sh" 2>/dev/null)" \
    "aliasInstall（沿用旧 lib，但安装根里没有脚本）：照样落进去，不然 pasly 与定时任务指着一个不存在的文件"
rm -rf "${REL_CLONE}"

# run_rb PICK [ANSWER] → rollbackScript 选中 PICK（github:<tag> 或 local:<目录>），确认时答 ANSWER（默认 y）；备份函数被调时往 REL_LOG 记一笔。打印退出码
run_rb() {
    printf '1\n%s\n' "${2:-y}" | REL_PICK="$1" run_rel '
        SUBSCRIBE_BUILT_VERSION_FILE="${PROXY_AGENT_DIR}/subscribe_local/built_version"
        listScriptVersions() { scriptVersionList=("${REL_PICK}"); }
        backupScript() { echo backup >>"${REL_LOG}"; echo "${PROXY_AGENT_DIR}/backup/x"; }
        rollbackScript' >/dev/null 2>&1
    echo $?
}
mk_root
assert_equals "0|1.4.1|# 1.4.1 install|i18n.sh=# 1.4.1 i18n utils.sh=# 1.4.1 utils " "$(run_rb github:v1.4.1)|$(rel_state)" \
    "rollbackScript（GitHub）：脚本、模块、版本号都是目标版本的，目标版本没有的模块（carpool）不留"
assert_equals "# 1.4.1 zh|0" "$(cat "${REL_ROOT}/shell/lang/zh_CN.sh")|$(find "${REL_TMP}" -mindepth 1 | wc -l | tr -d ' ')" "rollbackScript（GitHub）：语言文件一并换，暂存目录用完删掉"
mk_root
echo tampered >>"${REL_SITE}/download/v1.4.1/install.sh"
assert_equals "1|${REL_OLD_STATE}|0" "$(run_rb github:v1.4.1)|$(rel_state)|$(grep -c backup "${REL_LOG}")" "rollbackScript（GitHub）：校验不过就中止，一个文件都不动，也不先留一份用不上的备份"
mk_rel download/v1.4.1 1.4.1 i18n utils
mk_root
REL_BAK="${REL_ROOT}/backup/v1.4.0_20260101_000000"
mkdir -p "${REL_BAK}/lib" "${REL_BAK}/shell/lang"
echo "# 1.4.0 i18n" >"${REL_BAK}/lib/i18n.sh"
echo "# 1.4.0 zh" >"${REL_BAK}/shell/lang/zh_CN.sh"
echo 1.4.0 >"${REL_BAK}/VERSION"
echo "# 1.4.0 install" >"${REL_BAK}/install.sh"
_inode=$(rel_inode)
assert_equals "0|1.4.0|# 1.4.0 install|i18n.sh=# 1.4.0 i18n |backup" "$(run_rb "local:${REL_BAK}")|$(rel_state)|$(paste -sd' ' "${REL_LOG}")" "rollbackScript（本地）：换成备份里的那一套，不联网"
assert_equals "# 1.4.0 install|replaced" "$(cat "${REL_BAK}/install.sh")|$([[ "$(rel_inode)" != "${_inode}" ]] && echo replaced || echo rewritten)" \
    "rollbackScript（本地）：备份还在；install.sh 是改名换上的，不是往正在跑的文件里写"
mk_root
mkdir -p "${REL_ROOT}/backup/empty"
assert_equals "1|${REL_OLD_STATE}" "$(run_rb "local:${REL_ROOT}/backup/empty")|$(rel_state)" "rollbackScript（本地）：备份里什么都没有时报失败，不说回退成功"
# 残缺的快照（缺 install.sh 或 lib/）：拒绝，安装根一个文件都不换，也不先备份
mk_root && : >"${REL_LOG}"
REL_PART="${REL_ROOT}/backup/v1.4.0_part"
mkdir -p "${REL_PART}/lib" && echo "# 1.4.0 i18n" >"${REL_PART}/lib/i18n.sh" && echo 1.4.0 >"${REL_PART}/VERSION"
assert_equals "1|${REL_OLD_STATE}|0" "$(run_rb "local:${REL_PART}")|$(rel_state)|$(grep -c backup "${REL_LOG}")" "rollbackScript（本地）：快照缺 install.sh 时拒绝，安装根不动"
rm -rf "${REL_PART}/lib" && echo "# 1.4.0 install" >"${REL_PART}/install.sh"
assert_equals "1|${REL_OLD_STATE}|0" "$(run_rb "local:${REL_PART}")|$(rel_state)|$(grep -c backup "${REL_LOG}")" "rollbackScript（本地）：快照缺 lib/ 时拒绝，安装根不动"
# 订阅的版本标记：换上了才删（回退到的版本重建订阅不写它，留着的话升回本版就不重建）
REL_BUILT="${REL_ROOT}/subscribe_local/built_version"
mk_root && mkdir -p "${REL_BUILT%/*}" && echo v1.5.0 >"${REL_BUILT}"
assert_equals "0|gone" "$(run_rb github:v1.4.1)|$([[ -e "${REL_BUILT}" ]] && echo kept || echo gone)" "rollbackScript：换上了就删掉订阅的版本标记，再升回本版时订阅会重建"
mk_root && mkdir -p "${REL_BUILT%/*}" && echo v1.5.0 >"${REL_BUILT}"
echo tampered >>"${REL_SITE}/download/v1.4.1/install.sh"
assert_equals "1|kept" "$(run_rb github:v1.4.1)|$([[ -e "${REL_BUILT}" ]] && echo kept || echo gone)" "rollbackScript（校验不过）：没换，订阅的版本标记留着"
mk_rel download/v1.4.1 1.4.1 i18n utils
mk_root && mkdir -p "${REL_BUILT%/*}" && echo v1.5.0 >"${REL_BUILT}"
assert_equals "0|kept|${REL_OLD_STATE}" "$(run_rb github:v1.4.1 n)|$([[ -e "${REL_BUILT}" ]] && echo kept || echo gone)|$(rel_state)" "rollbackScript（取消）：没换，订阅的版本标记留着"

for lang in zh_CN en_US; do
    _out=$(V2RAY_LANG="${lang}" bash -c 'source lib/i18n.sh; t SCRIPT_ROLLBACK_NOTE3; t SCRIPT_ROLLBACK_CONFIG_PROMPT')
    if [[ "${lang}" == zh_CN ]]; then
        note='只回退脚本' members='拼车成员' preference='语言偏好' usage='已用流量'
    else
        note='script alone' members='carpool members' preference='language preference' usage='usage counters'
    fi
    assert_contains "${_out%%$'\n'*}" "${note}" "脚本回退（${lang}）：配置不变的说明限定为只回退脚本"
    prompt=${_out#*$'\n'}
    assert_equals yes "$([[ "${prompt}" == *"${members}"* && "${prompt}" == *Telegram* && "${prompt}" == *"${preference}"* && "${prompt}" == *"${usage}"* ]] && echo yes || echo no)" \
        "恢复配置（${lang}）：确认前列出成员、Telegram、语言偏好和保留的用量"
done

# 菜单 22：0、回车与没有的选项都回主菜单，不是退出脚本
SVM_FN=$(sed -n '/^scriptVersionMenu() {/,/^}/p' install.sh)
for _n in 0 "" 9; do
    assert_equals "MAIN" "$(printf '%s\n' "${_n}" | env PROXY_AGENT_DIR="${MOCK_ROOT}/svm.none" SVM_FN="${SVM_FN}" V2RAY_LANG=zh_CN bash -c '
        source lib/i18n.sh; source lib/utils.sh
        eval "${SVM_FN}"
        menu() { echo MAIN; }
        scriptVersionMenu' 2>/dev/null | grep -x MAIN)" "菜单 22：选「${_n}」回主菜单"
done

# run_up API_VERSION [ANSWER] → updateV2RayAgent，本机是 v1.5.0；API_VERSION 是查到的最新版本号（空 = 查不到）。打印退出码
run_up() {
    printf '%s\n' "${2:-}" | REL_API="$1" run_rel '
        SCRIPT_VERSION=v1.5.0 totalProgress=1
        getLatestReleaseVersion() { echo "${REL_API}"; }
        backupScript() { echo backup >>"${REL_LOG}"; echo "${PROXY_AGENT_DIR}/backup/x"; }
        stdinIsTty() { return 1; }
        menu() { echo menu >>"${REL_LOG}"; }
        updateV2RayAgent 1' >/dev/null 2>&1
    echo $?
}
mk_rel download/v1.6.0 1.6.0 i18n utils carpool topo
mk_root
assert_equals "0|1.6.0|# 1.6.0 install|carpool.sh=# 1.6.0 carpool i18n.sh=# 1.6.0 i18n topo.sh=# 1.6.0 topo utils.sh=# 1.6.0 utils " "$(run_up v1.6.0)|$(rel_state)" \
    "自更新：脚本、模块、版本号整套换成最新 release 的（版本号取包里的 VERSION）"
assert_equals "download/v1.6.0/lib_bundle.tar.gz download/v1.6.0/lib_bundle.tar.gz.sha256 download/v1.6.0/install.sh download/v1.6.0/install.sh.sha256 backup" "$(paste -sd' ' "${REL_LOG}")" \
    "自更新：只取那个 tag 的四个 release 资产（不再逐个文件从 raw 取），全下完、校验过才备份"
mk_root
assert_equals "0|1.6.0|latest/download/lib_bundle.tar.gz" "$(run_up "")|$(cat "${REL_ROOT}/VERSION")|$(head -1 "${REL_LOG}")" "自更新（API 查不到版本号）：改取 latest 的 release 资产，照样校验，不退到没有校验的 master"
mk_root
echo tampered >>"${REL_SITE}/download/v1.6.0/lib_bundle.tar.gz"
assert_equals "1|${REL_OLD_STATE}|0" "$(run_up v1.6.0)|$(rel_state)|$(grep -c backup "${REL_LOG}")" "自更新（模块包校验不过）：中止，本机一个文件都不动，不留备份"
mk_rel download/v1.6.0 1.6.0 i18n utils carpool topo
mk_root
assert_equals "0|${REL_OLD_STATE}|menu" "$(run_up v1.5.0 n)|$(rel_state)|$(cat "${REL_LOG}")" "自更新（已是最新、答 n）：回菜单，什么都不下"
rm -rf "${REL_SITE}" "${REL_ROOT}" "${REL_TMP}" "${REL_LOG}" "${REL_SRC}" "${MOCK_ROOT}"/rel.no-*

# 回退前先备份当前版本，轮转只留 5 份：选中的那份恰好最老时不能被这次轮转删掉（原文执行；函数里有顶格的 }，按下一个函数截）
BK_FN=$(awk '/^backupScript\(\) \{/{f=1} /^listScriptVersions\(\) \{/{f=0} f' install.sh)
BK_ROOT="${MOCK_ROOT}/bk.root"
# run_bk [KEEP_NAME] → 摆 5 份旧备份后再备份一次，打印最老那份还在不在、现在共几份
run_bk() {
    local i d
    rm -rf "${BK_ROOT}" && mkdir -p "${BK_ROOT}/backup"
    echo 1.5.8 >"${BK_ROOT}/VERSION"
    for i in 1 2 3 4 5; do
        d="${BK_ROOT}/backup/v1.5.${i}_2026010${i}_000000"
        mkdir -p "${d}" && touch -t "2026010${i}0000" "${d}"
    done
    env PROXY_AGENT_DIR="${BK_ROOT}" BK_FN="${BK_FN}" bash -c '
        eval "${BK_FN}"
        backupConfigSnapshot() { return 1; }
        backupScript rollback ${1:+"${PROXY_AGENT_DIR}/backup/$1"} >/dev/null' _ "${1:-}"
    echo "$([[ -d "${BK_ROOT}/backup/v1.5.1_20260101_000000" ]] && echo kept || echo gone)|$(find "${BK_ROOT}/backup" -mindepth 1 -maxdepth 1 | wc -l | tr -d ' ')"
}
assert_equals "gone|5" "$(run_bk)" "备份轮转：超过 5 份删最老的"
assert_equals "kept|6" "$(run_bk v1.5.1_20260101_000000)" "备份轮转：回退选中的那份不删（删了的话回退什么都没恢复却报成功）"
assert_contains "$(sed -n '/^rollbackScript() {/,/^}/p' install.sh)" 'backupScript "rollback" "${sourcePath}"' "rollbackScript：备份时带上选中的那份"
rm -rf "${BK_ROOT}"

# Hysteria2 重装时原来开着混淆：回车沿用，明确选 1 才关（原文执行）
HN_FN=$(sed -n '/^initHysteria2Network() {/,/^}/p' install.sh)
# run_hn OLD_TYPE OLD_PASSWORD ANSWERS… → 打印问完之后的混淆类型与密码。HN_SB 非空时是装到 sing-box 上、它的版本是 HN_SB，否则装到 Xray 上
run_hn() {
    local oldType=$1 oldPassword=$2
    shift 2
    printf '%s\n' "$@" | env HN_FN="${HN_FN}" HN_TYPE="${oldType}" HN_PW="${oldPassword}" HN_SB="${HN_SB:-}" bash -c '
        source lib/utils.sh
        eval "${HN_FN}"
        echoContent() { [[ "$2" != *GECKO_DROPPED* ]] || echo dropped >&3; }; t() { echo "$1"; }
        singBoxInstalledVersion() { echo "${HN_SB}"; }
        hysteria2ObfsType=${HN_TYPE} hysteria2ObfsPassword=${HN_PW}
        initHysteria2Network ${HN_SB:+""} ${HN_SB:-xray} 3>&1 >/dev/null 2>&1
        echo "${hysteria2ObfsType}|${hysteria2ObfsPassword}"' | paste -sd' ' -
}
assert_equals "gecko|oldpw" "$(run_hn gecko oldpw "" "")" "Hysteria2 重装：一路回车沿用原来的混淆与密码（关掉的话拿着分享链接的客户端全断）"
assert_equals "|" "$(run_hn gecko oldpw "" 1)" "Hysteria2 重装：选 1 才关混淆"
assert_equals "salamander|newpw" "$(run_hn gecko oldpw "" 2 newpw)" "Hysteria2 重装：也能换一种混淆"
assert_equals "|" "$(run_hn "" "" "" "")" "Hysteria2 新装：回车仍是不混淆"
assert_equals "gecko|oldpw" "$(HN_SB=1.14.0 run_hn gecko oldpw "" "")" "Hysteria2 换到 sing-box（认得 gecko 的版本）：回车照样沿用"
assert_equals "dropped |" "$(HN_SB=1.13.9 run_hn gecko oldpw "" "")" "Hysteria2 换到不认 gecko 的 sing-box：不沿用并说明，回车就是不混淆（沿用的话片段合并不过，两个内核都起不来）"
assert_equals "salamander|oldpw" "$(HN_SB=1.13.9 run_hn salamander oldpw "" "")" "Hysteria2 换到旧 sing-box：salamander 照常沿用"

# 装 17 会删掉旁挂的 6：新配置内核不认时退回去，6 与在跑的 Xray 都不动（原文执行）
HI_FN=$(sed -n '/^xrayHysteriaInstall() {/,/^}/p;/^hysteriaSidecarConfirm() {/,/^}/p;/^hysteriaSidecarAccountDiff() {/,/^}/p' install.sh)
HI_DIR="${MOCK_ROOT}/hi.conf"
# run_hi TEST_RC [OLD_17] → 打印调用顺序与结束后 17 文件的内容
run_hi() {
    rm -rf "${HI_DIR}" && mkdir -p "${HI_DIR}"
    [[ -z "${2:-}" ]] || printf '%s\n' "$2" >"${HI_DIR}/17_hysteria_inbounds.json"
    [[ -z "${HI_OLD6:-}" ]] || printf '%s\n' "${HI_OLD6}" >"${HI_DIR}/06_hysteria2_inbounds.json"
    printf '%s\n' "${HI_ANSWER:-}" | env HI_FN="${HI_FN}" HI_DIR="${HI_DIR}" HI_RC="$1" HI_CLIENTS="${HI_CLIENTS:-[]}" bash -c '
        source lib/json-utils.sh
        eval "${HI_FN}"
        XRAY_CONF_DIR=${HI_DIR} SINGBOX_FRAGMENT_DIR=${HI_DIR} currentInstallProtocolType=",0,7," currentHost=a.example currentClients=${HI_CLIENTS}
        echoContent() { [[ "$2" != *HY2_MIGRATE* ]] || echo "said ${2#*HY2_MIGRATE_}"; }; t() { echo "$*"; }
        isYesInput() { [[ "$1" == y ]]; }
        xrayHysteriaSupported() { return 0; }
        initXrayConfig() { echo "{\"new\":1}" >"${HI_DIR}/17_hysteria_inbounds.json"; hysteria17Port=8443; echo init; }
        xrayConfigTest() { return "${HI_RC}"; }
        releaseDroppedPorts() { echo "release $*"; }
        for f in hysteria2HoppingFollow cleanUp reloadCore refreshSubscribeAfterInstall showAccounts; do eval "$f() { echo $f; }"; done
        (xrayHysteriaInstall); echo "rc=$?"' 2>&1 | paste -sd'|' -
    echo "|$(jq -c . "${HI_DIR}/17_hysteria_inbounds.json" 2>/dev/null)"
}
assert_equals 'init|hysteria2HoppingFollow|cleanUp|reloadCore|refreshSubscribeAfterInstall|showAccounts|rc=0 |{"new":1}' "$(run_hi 0 | paste -sd' ' -)" "装 17：配置过了内核检查才动跳跃规则、清旁挂的 6、再重启"
assert_equals 'init|release 8443/udp|rc=1 |' "$(run_hi 1 | paste -sd' ' -)" \
    "装 17（内核不认）：17 撤掉，这次放行的端口交给 releaseDroppedPorts 判（没人用才收），跳跃规则没动、不清 6、不重启"
assert_equals 'init|release 8443/udp|rc=1 |{"old":1}' "$(run_hi 1 '{"old":1}' | paste -sd' ' -)" "重装 17（内核不认）：退回原来的 17"
# 旁挂的 6 当初另建过账号：换成 17 之前列出谁会连不上、谁多出 Hysteria2、谁的密码会变，确认了才换；一致就不问
_hiOld6='{"inbounds":[{"users":[{"name":"legacy-singbox_hysteria2","password":"p1"},{"name":"bob-singbox_hysteria2","password":"old"},{"name":"same-singbox_hysteria2","password":"s"}]}]}'
_hiClients='[{"id":"new","email":"bob-VLESS_TCP/TLS_Vision"},{"id":"s","email":"same-VLESS_TCP/TLS_Vision"},{"id":"e","email":"e2e-VLESS_TCP/TLS_Vision"}]'
assert_equals 'said ACCOUNTS_DIFFER|said LOST legacy|said GAINED e2e|said CHANGED bob|said CANCELLED|rc=0|' \
    "$(HI_OLD6="${_hiOld6}" HI_CLIENTS="${_hiClients}" HI_ANSWER=n run_hi 0 | sed 's/^  - //' | paste -sd' ' - | sed 's/ |$/|/; s/| said/|said/g')" \
    "装 17（旁挂的 6 账号不一样、答 n）：三类变化各说一行，不换，17 没写、6 没清"
assert_contains "$(HI_OLD6="${_hiOld6}" HI_CLIENTS="${_hiClients}" HI_ANSWER=y run_hi 0 | paste -sd' ' -)" 'init|hysteria2HoppingFollow|cleanUp|reloadCore|refreshSubscribeAfterInstall|showAccounts|rc=0' \
    "装 17（旁挂的 6 账号不一样、答 y）：照常换"
assert_equals 'init|hysteria2HoppingFollow|cleanUp|reloadCore|refreshSubscribeAfterInstall|showAccounts|rc=0 |{"new":1}' \
    "$(HI_OLD6='{"inbounds":[{"users":[{"name":"same-singbox_hysteria2","password":"s"}]}]}' HI_CLIENTS='[{"id":"s","email":"same-VLESS_TCP/TLS_Vision"}]' HI_ANSWER=n run_hi 0 | paste -sd' ' -)" \
    "装 17（旁挂的 6 与主协议账号一致）：不问，直接换（喂进来的 n 没被读走也不影响）"

# 菜单 4 换掉旁挂的 6：用实际的片段判断还要不要保留 sing-box。
run_hi_swap() {
    rm -rf "${HI_DIR}" && mkdir -p "${HI_DIR}/xray/conf" "${HI_DIR}/sing-box/conf/config"
    env PROXY_AGENT_DIR="${HI_DIR}" HI_FN="${HI_FN}" HI_CLEAN="$(sed -n '/^cleanUp() {/,/^}/p;/^singBoxFragmentsHaveInbounds() {/,/^}/p' install.sh)" \
        bash -c '
        source lib/constants.sh
        eval "${HI_FN}"; eval "${HI_CLEAN}"
        currentInstallProtocolType=",0,6,"
        : >"${SINGBOX_BIN}"; echo "{}" >"${SINGBOX_FRAGMENT_DIR}/06_hysteria2_inbounds.json"
        if [[ "$1" == keep ]]; then echo "{\"inbounds\":[{}]}" >"${SINGBOX_FRAGMENT_DIR}/09_tuic_inbounds.json"; fi
        for f in xrayHysteriaSupported hysteriaSidecarConfirm xrayConfigTest hysteria2HoppingFollow echoContent t handleSingBox refreshSubscribeAfterInstall showAccounts; do eval "$f() { :; }"; done
        initXrayConfig() { echo "{}" >"${XRAY_CONF_DIR}/17_hysteria_inbounds.json"; }
        reloadCore() { echo reload; [[ "${scenario}" != fail ]]; }
        singBoxKeepOrRemove() { echo remove; rm -f "${SINGBOX_BIN}"; }
        scenario=$1
        (xrayHysteriaInstall)
        [[ -e "${SINGBOX_BIN}" ]] && echo kept || echo gone' _ "$1" | paste -sd' ' -
}
assert_equals "reload remove gone" "$(run_hi_swap empty)" "菜单 4（最后一个旁挂换成 17）：重载成功后卸空内核"
assert_equals "reload kept" "$(run_hi_swap keep)" "菜单 4（还有 TUIC）：换成 17 后保留旁挂"
assert_equals "reload kept" "$(run_hi_swap fail)" "菜单 4（重载失败）：保留旁挂内核与服务"

# 全部安装、个性化安装写 17 的那一段（initXrayConfig 里从 hy17File 到 installSniffing 之前，原文执行）：这两个入口也会换掉旁挂的 6，
# 换之前同样列差异、要 y；没答应就这次不装 17
HS_FN=$(sed -n '/^hysteriaSidecarConfirm() {/,/^}/p;/^hysteriaSidecarAccountDiff() {/,/^}/p' install.sh)
HS_SECTION=$(awk '/^    local hy17File="[^"]*"$/{f=1} /^    installSniffing$/{f=0} f' install.sh)
assert_equals "1|1" "$(grep -c 'hysteriaXrayInboundJson' <<<"${HS_SECTION}")|$(grep -c '^    local hy17File=' <<<"${HS_SECTION}")" "17 段：抽到原文，且只抽到这一段"
# run_hs17 MODE APPEND ANSWER [OLD_17] → 打印提示、跳跃跟随的调用，以及结束后 17 与旁挂 6 在不在；HS_SELECT 是个性化安装选的协议
run_hs17() {
    rm -rf "${HI_DIR}" && mkdir -p "${HI_DIR}"
    [[ -z "${4:-}" ]] || printf '%s\n' "$4" >"${HI_DIR}/17_hysteria_inbounds.json"
    printf '%s\n' "${HI_OLD6}" >"${HI_DIR}/06_hysteria2_inbounds.json"
    printf '%s\n' "$3" | env HS_FN="${HS_FN}" HS_SECTION="${HS_SECTION}" HS_SELECT="${HS_SELECT:-}" HS_PREV="${HS_PREV:-}" HI_DIR="${HI_DIR}" HI_CLIENTS="${HI_CLIENTS}" bash -c '
        source lib/json-utils.sh
        eval "${HS_FN}"
        eval "hy17Section() {
${HS_SECTION}
}"
        XRAY_CONF_DIR=${HI_DIR} SINGBOX_FRAGMENT_DIR=${HI_DIR} currentClients=${HI_CLIENTS} selectCustomInstallType=${HS_SELECT} hysteria2InboundPort=443
        previousCoreKind=${HS_PREV}
        echoContent() { [[ "$2" != *HY2_MIGRATE* ]] || echo "said ${2#*HY2_MIGRATE_}"; }; t() { echo "$*"; }
        isYesInput() { [[ "$1" == y ]]; }
        xrayHysteriaSupported() { return 0; }
        getProtocolDisplayName() { :; }; initHysteria2Network() { :; }; initXrayClients() { echo "[]"; }
        initXrayHysteriaPort() { hysteria17Port=443; }
        hysteriaXrayInboundJson() { echo "{\"new\":1}"; }
        hysteria2HoppingFollow() { echo "follow $*"; }
        hy17Section "$@"' _ "$1" "" "$2" 2>&1 | sed 's/^  - //' | grep -E '^(said (SKIPPED|ACCOUNTS_DIFFER)|follow)' | paste -sd'|' -
    echo "|17=$(jq -c . "${HI_DIR}/17_hysteria_inbounds.json" 2>/dev/null)|6=$([[ -f "${HI_DIR}/06_hysteria2_inbounds.json" ]] && echo kept)"
}
assert_equals 'said ACCOUNTS_DIFFER|said SKIPPED |17=|6=kept' "$(HI_OLD6="${_hiOld6}" HI_CLIENTS="${_hiClients}" run_hs17 all "" n | paste -sd' ' -)" \
    "全部安装（旁挂的 6 账号不一样、答 n）：这次不装 17，6 留着"
assert_equals 'said ACCOUNTS_DIFFER|said SKIPPED |17=|6=kept' "$(HI_OLD6="${_hiOld6}" HI_CLIENTS="${_hiClients}" run_hs17 all "" n '{"old":1}' | paste -sd' ' -)" \
    "全部安装（答 n，盘上还留着一份 17）：17 一并删掉，不然随后的清理照样把 6 换掉"
assert_equals 'said ACCOUNTS_DIFFER|follow 443 443 |17={"new":1}|6=kept' "$(HI_OLD6="${_hiOld6}" HI_CLIENTS="${_hiClients}" run_hs17 all "" y | paste -sd' ' -)" \
    "全部安装（旁挂的 6 账号不一样、答 y）：写 17，跳跃规则跟过去（6 由随后的清理删）"
assert_equals 'follow 443 443 |17={"new":1}|6=kept' \
    "$(HI_OLD6='{"inbounds":[{"users":[{"name":"same-singbox_hysteria2","password":"s"}]}]}' HI_CLIENTS='[{"id":"s","email":"same-VLESS_TCP/TLS_Vision"}]' run_hs17 all "" n | paste -sd' ' -)" \
    "全部安装（旁挂的 6 与主协议账号一致）：不问"
assert_equals ' |17={"new":1}|6=kept' "$(HI_OLD6="${_hiOld6}" HI_CLIENTS="${_hiClients}" HS_SELECT=",17," run_hs17 custom true n | paste -sd' ' -)" \
    "追加安装（菜单 4）：这一段不再问（入口已经问过），也不动跳跃规则（留给内核校验之后）"
assert_equals 'follow 443 443 |17={"new":1}|6=kept' "$(HI_OLD6="${_hiOld6}" HI_CLIENTS="${_hiClients}" HS_PREV=2 run_hs17 all "" n | paste -sd' ' -)" \
    "从 sing-box 内核换过来（它的 6 账号不一样）：不问，照装 17；6 随整套协议一起删，答否留不住、还会落得两头都没有"

# sing-box 机的 6：重装后跳跃规则跟着端口走（同 17 的 hysteria2HoppingFollow）；不选 6 的重装把它连同跳跃规则一起收掉
H6_SECTION=$(awk -v s='    if echo "${selectCustomInstallType}" | grep -q ",6," || [[ "$1" == "all" ]]; then' '$0 == s {f=1} f; f && /^    fi$/ {exit}' install.sh)
assert_equals "1|1" "$(grep -c 'hysteria2InboundJson' <<<"${H6_SECTION}")|$(grep -c '^    fi$' <<<"${H6_SECTION}")" "6 段：抽到原文，且只抽到这一段"
# run_h6 MODE APPEND NEW_PORT → 打印跳跃跟随、跳跃收回的调用，以及结束后 6 的入站；原来的 6 在 443，H6_SELECT 是个性化安装选的协议
run_h6() {
    rm -rf "${HI_DIR}" && mkdir -p "${HI_DIR}"
    printf '%s\n' '{"inbounds":[{"listen_port":443}]}' >"${HI_DIR}/06_hysteria2_inbounds.json"
    env H6_SECTION="${H6_SECTION}" H6_SELECT="${H6_SELECT:-}" H6_PORT="$3" HI_DIR="${HI_DIR}" bash -c '
        source lib/json-utils.sh
        eval "h6Section() {
${H6_SECTION}
}"
        SINGBOX_FRAGMENT_DIR=${HI_DIR} selectCustomInstallType=${H6_SELECT} hysteria2InboundPort=443
        echoContent() { :; }; t() { :; }
        initSingBoxPort() { echo "${H6_PORT}"; }
        initHysteria2Network() { :; }; initSingBoxClients() { echo "[]"; }
        blogSiteTemplate() { return 1; }; nginxBlog() { :; }
        hysteria2InboundJson() { echo "{\"listen_port\":$1}"; }
        hysteria2HoppingFollow() { echo "follow $*"; }
        removeProtocolPortHopping() { echo "remove $1 ${2##*/} $(jq -c .inbounds[0].listen_port "$2")"; }
        h6Section "$@"' _ "$1" "" "$2" 2>&1 | grep -E '^(follow|remove) ' | paste -sd'|' -
    echo "|6=$(jq -c '.listen_port // .inbounds[0].listen_port' "${HI_DIR}/06_hysteria2_inbounds.json" 2>/dev/null)"
}
assert_equals 'follow 443 8443 |6=8443' "$(run_h6 all "" 8443 | paste -sd' ' -)" "重装 6（换了端口）：跳跃规则跟着走，旧端口传给 hysteria2HoppingFollow"
assert_equals 'follow 443 443 |6=443' "$(H6_SELECT=",6," run_h6 custom true 443 | paste -sd' ' -)" "重装 6（菜单 4 → 1，端口没变）：跳跃规则按现在的写法重加"
assert_equals 'remove hysteria2 06_hysteria2_inbounds.json 443 |6=' "$(H6_SELECT=",7," run_h6 custom "" 443 | paste -sd' ' -)" \
    "sing-box 重装没选 6：6 删掉之前先收它的跳跃规则（读得到它的端口）"
assert_equals ' |6=443' "$(H6_SELECT=",9," run_h6 custom true 443 | paste -sd' ' -)" "追加安装别的协议：6 与它的跳跃规则都不动"

# 追加安装（菜单 4、5、6）不问「是否使用上次配置」：答 n 会让这次写的协议用一份别的协议都没有的账号，下次加删用户时被整份名单盖掉
RA_FN=$(sed -n '/^reuseInstallAccounts() {/,/^}/p' install.sh)
# run_ra UUID LAST APPEND ANSWER → 打印返回码与有没有读走答案
run_ra() {
    printf '%s\nleft\n' "$4" | env RA_FN="${RA_FN}" RA_UUID="$1" RA_LAST="$2" RA_APPEND="$3" bash -c '
        eval "${RA_FN}"
        echoContent() { :; }; isYesInput() { [[ "$1" == y ]]; }
        currentUUID=${RA_UUID} lastInstallationConfig=${RA_LAST}
        reuseInstallAccounts "${RA_APPEND}" 2>/dev/null; rc=$?
        read -r next; echo "rc=${rc} next=${next}"'
}
assert_equals "rc=1 next=n" "$(run_ra "" "" true n)" "沿用账号：本机还没有账号时不沿用、也不问"
assert_equals "rc=0 next=n" "$(run_ra u1 "" true n)" "沿用账号（追加安装）：不问，直接沿用"
assert_equals "rc=0 next=n" "$(run_ra u1 true "" n)" "沿用账号（重装全流程里选了沿用上次配置）：不再问"
assert_equals "rc=0 next=left|rc=1 next=left" "$(run_ra u1 "" "" y)|$(run_ra u1 "" "" n)" "沿用账号（个性化安装）：照旧问一次，按回答定"
assert_equals "2|1" "$(grep -c 'reuseInstallAccounts "${3:-}"' install.sh)|$(grep -c '是否使用上次安装的配置' install.sh)" \
    "沿用账号：Xray 与 sing-box 两个初始化函数走同一个判断，提问只有一处"
rm -rf "${HI_DIR}"

# 本地备份回滚 + 配置快照：快照里 sing-box 片段是空的、Xray 有入站时跳过 sing-box 那半，不把整个回退撤销
RB_LOCAL_FN=$(sed -n '/^rollbackScript() {/,/^}/p;/^scriptTreeCommit() {/,/^}/p;/^backupConfigSnapshot() {/,/^}/p;/^restoreConfigSnapshot() {/,/^}/p;/^readInstallType() {/,/^}/p;/^nginxConfigRequired() {/,/^}/p;/^realityLocalDestInUse() {/,/^}/p' install.sh)
RB_LOCAL_FN+=$'\n'"$(sed -n '/^undoScriptConfig() {/,/^}/p;/^restorePriorConfig() {/,/^}/p;/^removeRollbackAdditions() {/,/^}/p' install.sh)"
RB_LOCAL_FN+=$'\n'"${BK_FN}"
RB_RELOAD_FN=$(sed -n '/^restartXray() {/,/^}/p;/^xrayRestartAbort() {/,/^}/p;/^reloadCore() {/,/^}/p;/^singBoxWanted() {/,/^}/p;/^singBoxFragmentsHaveInbounds() {/,/^}/p;/^sidecarBlocksReload() {/,/^}/p' install.sh)
RB_ROOT="${MOCK_ROOT}/rollback.root"
RB_BAK="${MOCK_ROOT}/rollback.bak"
rm -rf "${RB_ROOT}" "${RB_BAK}"
mkdir -p "${RB_ROOT}/xray/conf" "${RB_ROOT}/sing-box/conf/config" "${RB_BAK}/config/xray/conf" "${RB_BAK}/config/sing-box/conf/config"
touch "${RB_ROOT}/xray/xray" "${RB_ROOT}/sing-box/sing-box"
echo '{"inbounds": [{"tag": "now"}]}' >"${RB_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json"
echo '{"inbounds": [{"tag": "chain"}]}' >"${RB_ROOT}/sing-box/conf/config/chain_inbound.json"
echo '{"inbounds": [{"tag": "old"}]}' >"${RB_BAK}/config/xray/conf/07_VLESS_vision_reality_inbounds.json"
echo 1.4.1 >"${RB_BAK}/VERSION"
mkdir -p "${RB_BAK}/lib" && echo "# 1.4.1 i18n" >"${RB_BAK}/lib/i18n.sh" && echo "# 1.4.1 install" >"${RB_BAK}/install.sh"
_out=$(printf '1\ny\ny\n' | env PROXY_AGENT_DIR="${RB_ROOT}" RB_BAK="${RB_BAK}" RB_LOCAL_FN="${RB_LOCAL_FN}" V2RAY_LANG=zh_CN bash -c '
    source lib/i18n.sh; source lib/constants.sh; source lib/utils.sh
    listScriptVersions() { scriptVersionList=("local:${RB_BAK}"); }
    xrayDaemonPid() { echo 11; }; singBoxDaemonPid() { :; }; nginxPids() { :; }; singBoxDaemonRunning() { return 1; }
    handleXray() { :; }; handleSingBox() { :; }
    singBoxMergeConfig() { echo MERGE; return 1; }
    reloadCore() { echo RELOAD; }
    proxyPortsInUse() { :; }; allowPort() { :; }; settlePortRules() { :; }
    eval "${RB_LOCAL_FN}"
    rollbackScript' 2>&1; echo "rc=$?")
assert_contains "${_out}" "rc=0" "rollbackScript（本地，快照 sing-box 片段为空）：返回 0"
assert_contains "${_out}" "跳过 sing-box 那一半" "rollbackScript（本地，快照 sing-box 片段为空）：黄字说明跳过"
assert_equals "no|yes" "$([[ "${_out}" == *MERGE* ]] && echo yes || echo no)|$([[ "${_out}" == *RELOAD* ]] && echo yes || echo no)" "rollbackScript（本地，快照 sing-box 片段为空）：不合并零片段，照常重载"
assert_equals "old" "$(jq -r '.inbounds[0].tag' "${RB_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json")" "rollbackScript（本地，快照 sing-box 片段为空）：Xray 配置恢复成快照里的，没被撤销"
rm -rf "${RB_ROOT}" "${RB_BAK}"

# 配置快照的恢复：各项先抄到旁边、抄齐了才换上，快照带着脚本写在 nginx 目录里的文件（原文执行；内核启停、合并、nginx 是记账的桩）
RB_NGINX="${MOCK_ROOT}/rollback.nginx"
RB_CALLS="${MOCK_ROOT}/rollback.calls"
# rb_site DOMAIN → 把现场摆成装着 DOMAIN 的样子：两个内核的配置、证书、写着这张证书路径的 nginx 文件；mine.conf 是机主自己的
rb_site() {
    local d=$1
    rm -rf "${RB_ROOT}/xray/conf" "${RB_ROOT}/sing-box/conf" "${RB_ROOT}/tls" "${RB_NGINX}"
    mkdir -p "${RB_ROOT}/xray/conf" "${RB_ROOT}/sing-box/conf/config" "${RB_ROOT}/tls" "${RB_NGINX}"
    touch "${RB_ROOT}/xray/xray" "${RB_ROOT}/sing-box/sing-box"
    echo "{\"inbounds\": [{\"tag\": \"${d}\"}]}" >"${RB_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json"
    echo "{\"inbounds\": [{\"tag\": \"${d}\"}]}" >"${RB_ROOT}/sing-box/conf/config/chain_inbound.json"
    echo "cert ${d}" >"${RB_ROOT}/tls/${d}.crt"
    echo "key ${d}" >"${RB_ROOT}/tls/${d}.key"
    printf 'server {\n    server_name %s;\n    ssl_certificate %s;\n    ssl_certificate_key %s;\n}\n' "${d}" "${RB_ROOT}/tls/${d}.crt" "${RB_ROOT}/tls/${d}.key" >"${RB_NGINX}/reality_dest.conf"
    printf 'server {\n    server_name %s;\n}\n' "${d}" >"${RB_NGINX}/alone.conf"
    echo "# mine ${d}" >"${RB_NGINX}/mine.conf"
}
# run_rbc [CODE] → 备好桩后在子 shell 里执行 CODE（缺省：菜单 22 选这份本地备份，两个问题都答 y），输出末行是 rc=<退出码>。
# RB_PRE 是先执行的代码（再桩掉 cp / mv 用）；nginx -t 的桩按配置里写的证书在不在判，nginx 目录里有文件含 RB_NGINX_REJECT 这串时也不过；
# RB_NGINX_RELOAD_RC 是 nginx -s reload 的返回码
run_rbc() {
    printf '1\ny\ny\n' | env PROXY_AGENT_DIR="${RB_ROOT}" RB_BAK="${RB_BAK}" RB_NGINX="${RB_NGINX}/" RB_CALLS="${RB_CALLS}" RB_LOCAL_FN="${RB_LOCAL_FN}" \
        RB_PRE="${RB_PRE:-}" RB_RELOAD_FN="${RB_RELOAD_FN}" RB_NGINX_REJECT="${RB_NGINX_REJECT:-}" RB_NGINX_RELOAD_RC="${RB_NGINX_RELOAD_RC:-0}" RB_CODE="${1:-rollbackScript}" V2RAY_LANG=zh_CN bash -c '
        source lib/i18n.sh; source lib/constants.sh; source lib/utils.sh
        eval "${RB_LOCAL_FN}"
        nginxConfigPath="${RB_NGINX}"
        listScriptVersions() { scriptVersionList=("local:${RB_BAK}"); }
        xrayDaemonPid() { echo 11; }; singBoxDaemonPid() { echo 12; }
        xrayDaemonRunning() { return 0; }; singBoxDaemonRunning() { return 0; }
        handleXray() { echo "xray $1" >>"${RB_CALLS}"; }
        handleSingBox() { echo "singbox $1" >>"${RB_CALLS}"; }
        singBoxMergeConfig() { echo merge >>"${RB_CALLS}"; [[ ! -e "${SINGBOX_FRAGMENT_DIR}/bad.json" ]]; }
        reloadCore() { echo reloadCore >>"${RB_CALLS}"; }
        proxyPortsInUse() { printf "%s\n" 443/tcp 8443/udp; }
        allowPort() { echo "allow $*" >>"${RB_CALLS}"; }
        settlePortRules() { echo settle >>"${RB_CALLS}"; }
        nginxPids() { echo 4242; }
        nginx() {
            local f p
            echo "nginx $*" >>"${RB_CALLS}"
            if [[ "$1" != "-t" ]]; then
                [[ "${RB_NGINX_RELOAD_RC}" == 0 ]] || echo "nginx: [error] invalid PID number"
                return "${RB_NGINX_RELOAD_RC}"
            fi
            if [[ -n "${RB_NGINX_REJECT}" ]] && grep -sF -e "${RB_NGINX_REJECT}" "${nginxConfigPath}"*.conf >/dev/null; then
                echo "nginx: [emerg] rejected ${RB_NGINX_REJECT}"
                return 1
            fi
            for f in "${nginxConfigPath}"*.conf; do
                [[ -f "${f}" ]] || continue
                for p in $(sed -n "s/^ *ssl_certificate[_key]* \(.*\);$/\1/p" "${f}"); do
                    if [[ ! -f "${p}" ]]; then
                        echo "nginx: [emerg] cannot load certificate \"${p}\""
                        return 1
                    fi
                done
            done
        }
        eval "${RB_PRE}"
        (eval "${RB_CODE}") 2>&1; echo "rc=$?"' 2>/dev/null
}
# rb_begin → 清场：现场装着 a.test，RB_BAK 是这时留下的一份带配置快照的本地备份
rb_begin() {
    rm -rf "${RB_ROOT}" "${RB_BAK}" "${RB_NGINX}" "${RB_CALLS}"
    mkdir -p "${RB_BAK}/lib"
    echo 1.4.1 >"${RB_BAK}/VERSION"
    echo "# 1.4.1 i18n" >"${RB_BAK}/lib/i18n.sh"
    echo "# 1.4.1 install" >"${RB_BAK}/install.sh"
    rb_site a.test
    run_rbc 'backupConfigSnapshot "${RB_BAK}/config"' >/dev/null
}
# rb_sum → 现用配置的指纹：两个内核的目录、证书、nginx 目录里每个文件的路径与内容（恢复途中的 .restore.* 不算，另由 rb_left 数）
rb_sum() {
    (cd "${MOCK_ROOT}" && find rollback.root/xray rollback.root/sing-box rollback.root/tls rollback.nginx -type f ! -path '*.restore.*' -exec sha256sum {} + 2>/dev/null | LC_ALL=C sort | sha256sum | cut -c1-16)
}
rb_left() { find "${RB_ROOT}" "${RB_NGINX}" -name '*.restore.*' 2>/dev/null | wc -l | tr -d ' '; }
rb_tag() { jq -r '.inbounds[0].tag' "${RB_ROOT}/$1" 2>/dev/null; }
rb_calls() { grep -v '^nginx -t' "${RB_CALLS}" 2>/dev/null | paste -sd'|' -; }
# rb_diff → 现用的内核配置、证书与快照里的逐个文件比，一样时没有输出
rb_diff() {
    diff -r "${RB_BAK}/config/xray/conf" "${RB_ROOT}/xray/conf" 2>&1
    diff -r "${RB_BAK}/config/sing-box/conf" "${RB_ROOT}/sing-box/conf" 2>&1
    diff -r "${RB_BAK}/config/tls" "${RB_ROOT}/tls" 2>&1
}

rb_begin
assert_equals "alone.conf reality_dest.conf" "$(cd "${RB_BAK}/config/nginx" 2>/dev/null && ls | paste -sd' ' -)" "配置快照：脚本写在 nginx 目录里的文件随快照带走，机主自己的不带"
_out=$(RB_PRE='cp() { [[ "$2" != */tls ]] && command cp "$@"; }' run_rbc 'backupConfigSnapshot "${RB_BAK}/config2"' | tail -1)
assert_equals "rc=1|no" "${_out}|$([[ -e "${RB_BAK}/config2" ]] && echo yes || echo no)" "配置快照：有一样没抄成就返回 1，不留残缺的快照（留着的话回退时会被当成完整的拿去恢复）"
mkdir -p "${RB_BAK}/config3" && echo keep >"${RB_BAK}/config3/note"
_out=$(run_rbc 'backupConfigSnapshot "${RB_BAK}/config3"' | tail -1)
assert_equals "rc=1|keep" "${_out}|$(cat "${RB_BAK}/config3/note" 2>/dev/null)" "配置快照：目标目录已经在就拒绝，里面的东西不动"
rm -rf "${RB_ROOT}/xray" "${RB_ROOT}/sing-box" "${RB_ROOT}/tls" "${RB_NGINX}"
_out=$(run_rbc 'backupConfigSnapshot "${RB_BAK}/config4"' | tail -1)
assert_equals "rc=1|no" "${_out}|$([[ -e "${RB_BAK}/config4" ]] && echo yes || echo no)" "配置快照：一样可抄的都没有时返回 1，不留空目录"

rb_begin
mkdir -p "${RB_BAK}/config/carpool"
echo '{}' >"${RB_BAK}/config/carpool/members.json"
echo en >"${RB_BAK}/config/lang_pref"
rb_site b.test
echo keep >"${RB_ROOT}/owner"
_out=$(run_rbc 'restoreConfigSnapshot "${RB_BAK}/config" && backupConfigSnapshot "${RB_BAK}/again"')
assert_equals "rc=0|same|keep" \
    "$(tail -1 <<<"${_out}")|$(diff -r "${RB_BAK}/config" "${RB_BAK}/again" >/dev/null && echo same)|$(cat "${RB_ROOT}/owner")" \
    "配置快照：两核、证书、语言、拼车与受管 nginx 文件恢复后再备份，逐文件相同"
_out=$(env PROXY_AGENT_DIR="${RB_ROOT}" nginxConfigPath="${RB_NGINX}/" NGINX_SCRIPT_CONFS=alone.conf bash -c '
    unset CONFIG_SNAPSHOT_ITEMS
    eval "$1"
    if backupConfigSnapshot "$2"; then
        diff -r "${PROXY_AGENT_DIR}/xray/conf" "$2/xray/conf" >/dev/null && echo complete
    elif [[ ! -e "$2" ]]; then
        echo refused
    fi' _ "$(sed -n '/^backupConfigSnapshot() {/,/^}/p' install.sh)" "${RB_BAK}/old-lib")
assert_equals yes "$([[ "${_out}" == complete || "${_out}" == refused ]] && echo yes)" \
    "配置快照（沿用旧 lib）：只有 nginx 文件的备份不能报完整"

# 只有 Xray 那一项抄不成（磁盘满）：现用配置原样、内核没被停、不报成功
rb_begin && rb_site b.test
_sum=$(rb_sum)
_out=$(RB_PRE='cp() { [[ "$2" != */config/xray/conf ]] && command cp "$@"; }' run_rbc)
assert_equals "rc=1|${_sum}|0" "$(tail -1 <<<"${_out}")|$(rb_sum)|$(rb_left)" "恢复配置（Xray 那一项抄不成）：返回 1，现用的 Xray、sing-box、证书、nginx 文件与恢复前逐字节相同，不留 .restore.*"
assert_equals "" "$(rb_calls)" "恢复配置（Xray 那一项抄不成）：内核没被停过，照原配置在跑"
assert_equals "no|yes" "$([[ "${_out}" == *配置已恢复* ]] && echo yes || echo no)|$([[ "${_out}" == *配置恢复失败* ]] && echo yes || echo no)" "恢复配置（Xray 那一项抄不成）：不报「配置已恢复」，红字说恢复失败"

# 快照在域名 a.test，现场换成了 b.test（证书、nginx 文件都是 b 的，还多了一个 80 跳转）：恢复后 nginx 文件与证书成套回到 a
rb_begin && rb_site b.test
echo "server { listen 80; server_name b.test; }" >"${RB_NGINX}/http_redirect.conf"
_out=$(run_rbc)
assert_equals "rc=0|a.test|a.test|a.test.crt a.test.key" "$(tail -1 <<<"${_out}")|$(rb_tag xray/conf/02_VLESS_TCP_inbounds.json)|$(awk '$1 == "server_name" { sub(/;/, "", $2); print $2 }' "${RB_NGINX}/reality_dest.conf")|$(cd "${RB_ROOT}/tls" && ls | paste -sd' ' -)" \
    "恢复配置（换过域名）：内核配置、证书、reality_dest.conf 都回到快照那个域名"
assert_equals "alone.conf mine.conf reality_dest.conf|# mine b.test|0" "$(cd "${RB_NGINX}" && ls | paste -sd' ' -)|$(cat "${RB_NGINX}/mine.conf")|$(rb_left)" \
    "恢复配置（换过域名）：快照那时没有的 80 跳转从现场拿掉，机主自己的 mine.conf 不动，不留 .restore.*"
assert_equals "rc=0" "$(run_rbc 'nginx -t >/dev/null' | tail -1)" "恢复配置（换过域名）：恢复后的 nginx 配置引用的证书都在，nginx -t 通过"
assert_equals "nginx -s reload|merge|singbox stop|reloadCore|settle" "$(rb_calls)" \
    "恢复配置：合并通过再交接端口，内核重载后结算防火墙"
assert_equals "http_redirect.conf" "$(cd "${RB_ROOT}"/backup/v*/config/nginx 2>/dev/null && ls http_redirect.conf)" "恢复配置：回滚前的快照里留着现场的 nginx 文件"

# 不带 nginx/ 的快照（旧版脚本留下的）：nginx 目录里的文件一个都不动
rb_begin && rm -rf "${RB_BAK}/config/nginx"
echo "# 现场改过" >>"${RB_NGINX}/alone.conf"
echo '{"inbounds": [{"tag": "later"}]}' >"${RB_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json"
_sum=$(cd "${RB_NGINX}" && cat ./* | sha256sum)
_out=$(run_rbc)
assert_equals "rc=0|a.test|${_sum}" "$(tail -1 <<<"${_out}")|$(rb_tag xray/conf/02_VLESS_TCP_inbounds.json)|$(cd "${RB_NGINX}" && cat ./* | sha256sum)" "恢复配置（快照不带 nginx 文件）：内核配置照常恢复，现有的 nginx 文件不动"
# 同样的旧快照，但现场换过域名：证书换回去后 nginx 文件引用的证书没了，过不了 nginx -t，整体换回
rb_begin && rm -rf "${RB_BAK}/config/nginx" && rb_site b.test
_sum=$(rb_sum)
_out=$(run_rbc)
assert_equals "rc=1|${_sum}|0|" "$(tail -1 <<<"${_out}")|$(rb_sum)|$(rb_left)|$(rb_calls)" "恢复配置（换完 nginx -t 不过）：返回 1，配置与证书整体换回，内核没被停"
assert_equals "yes|yes|no" "$([[ "${_out}" == *"nginx -t 不过"* ]] && echo yes || echo no)|$([[ "${_out}" == *"[emerg] cannot load certificate"* ]] && echo yes || echo no)|$([[ "${_out}" == *配置已恢复* ]] && echo yes || echo no)" \
    "恢复配置（换完 nginx -t 不过）：说明原因并带上 nginx 的报错，不报「配置已恢复」"
rb_begin && rb_site b.test
_sum=$(rb_sum)
_out=$(RB_NGINX_REJECT=a.test run_rbc)
assert_equals "rc=1|${_sum}|0" "$(tail -1 <<<"${_out}")|$(rb_sum)|$(rb_left)" "恢复配置（快照带 nginx 文件，换完 nginx -t 不过）：nginx 文件也一并换回现场那份"
rb_begin && rb_site b.test
_sum=$(rb_sum)
_out=$(RB_NGINX_RELOAD_RC=1 run_rbc)
assert_equals "rc=1|${_sum}|0|yes" "$(tail -1 <<<"${_out}")|$(rb_sum)|$(rb_left)|$([[ "${_out}" == *"[error] invalid PID number"* ]] && echo yes || echo no)" \
    "恢复配置（在跑的 nginx 重读不了）：整体换回并带上 nginx 的报错，盘上的文件与它在跑的配置不分叉"
# 换之前 nginx -t 就不过（放 pid 的目录不在、机主自己的站点配置有错）：算不到这次恢复头上，照常恢复
rb_begin && rb_site b.test
_out=$(RB_NGINX_REJECT=mine run_rbc)
assert_equals "rc=0||a.test|0" "$(tail -1 <<<"${_out}")|$(rb_diff)|$(awk '$1 == "server_name" { sub(/;/, "", $2); print $2 }' "${RB_NGINX}/reality_dest.conf")|$(rb_left)" \
    "恢复配置（换之前 nginx -t 就不过）：照常换成快照里的那份，不因为本来就有的问题拒绝"

# 抄到一半被打断（SSH 断开）：现用配置没动；再恢复一次照常完成
rb_begin && rb_site b.test
_sum=$(rb_sum)
_out=$(RB_PRE='cp() { if [[ "$2" == */config/sing-box/conf ]]; then kill -HUP "${BASHPID}"; fi; command cp "$@"; }' run_rbc 'restoreConfigSnapshot "${RB_BAK}/config"' | tail -1)
assert_equals "rc=129|${_sum}" "${_out}|$(rb_sum)" "恢复配置（抄到一半收到 HUP）：现用配置与恢复前逐字节相同"
_out=$(run_rbc 'restoreConfigSnapshot "${RB_BAK}/config"' | tail -1)
assert_equals "rc=0||0" "${_out}|$(rb_diff)|$(rb_left)" "恢复配置（被打断后再恢复一次）：内核配置与证书和快照里的逐个文件相同，上次留下的 .restore.new 没混进来"
# 换名换到一半被打断：Xray 那项换上了，后面的还没换。再恢复一次整套收敛成快照里的那份
RB_HUP_SWAP='mv() { if [[ "$1" == */sing-box/conf ]]; then kill -HUP "${BASHPID}"; fi; command mv "$@"; }'
rb_begin && rb_site b.test
_out=$(RB_PRE="${RB_HUP_SWAP}" run_rbc 'restoreConfigSnapshot "${RB_BAK}/config"' | tail -1)
assert_equals "rc=129|a.test|b.test" "${_out}|$(rb_tag xray/conf/02_VLESS_TCP_inbounds.json)|$(rb_tag sing-box/conf/config/chain_inbound.json)" "恢复配置（换名中途收到 HUP）：停在换了一半"
_out=$(run_rbc 'restoreConfigSnapshot "${RB_BAK}/config"' | tail -1)
assert_equals "rc=0||0" "${_out}|$(rb_diff)|$(rb_left)" "恢复配置（上次换到一半，再恢复一次）：整套收敛成快照里的那份，上次留下的 .restore.* 没混进来"
# 同样换到一半，但下一次恢复没过检查：留下的 .restore.old 是上一次的原件，这次换回的得是这次动手前的现场
rb_begin && rb_site b.test
RB_PRE="${RB_HUP_SWAP}" run_rbc 'restoreConfigSnapshot "${RB_BAK}/config"' >/dev/null
_sum=$(rb_sum)
_out=$(RB_NGINX_REJECT=a.test run_rbc 'restoreConfigSnapshot "${RB_BAK}/config"' | tail -1)
assert_equals "rc=1|${_sum}|0" "${_out}|$(rb_sum)|$(rb_left)" "恢复配置（上次换到一半，这次没过检查）：换回这次动手前的现场，上次留下的 .restore.old 没被当成原件放回去"

# 快照里的 sing-box 片段合并不出来：从回滚前的快照换回，内核在这之前没被停
rb_begin && echo '{}' >"${RB_BAK}/config/sing-box/conf/config/bad.json" && rb_site b.test
_sum=$(rb_sum)
_out=$(run_rbc)
assert_equals "rc=1|${_sum}|0" "$(tail -1 <<<"${_out}")|$(rb_sum)|$(rb_left)" "恢复配置（快照的 sing-box 片段合并不出来）：返回 1，内核配置、证书、nginx 文件都换回回滚前那份"
assert_equals "nginx -s reload|merge|nginx -s reload" "$(rb_calls)" "恢复配置（合并不出来）：还原现场，两个旧进程一直服务"
assert_contains "${_out}" "配置恢复失败，已保留当前配置不变" "恢复配置（合并不出来、已换回）：红字说当前配置没变"
rb_begin && rb_site b.test
echo en >"${RB_BAK}/config/lang_pref"
_out=$(RB_PRE='singBoxMergeConfig() {
    mkdir -p "${CARPOOL_DIR}"; echo keep >"${CARPOOL_DIR}/note"
    kill -HUP "${BASHPID}"
}' run_rbc)
assert_equals "rc=129|b.test|keep" \
    "$(tail -1 <<<"${_out}")|$(rb_tag xray/conf/02_VLESS_TCP_inbounds.json)|$([[ ! -e "${RB_ROOT}/lang_pref" ]] && cat "${RB_ROOT}/carpool/note")" \
    "配置回退撤销（HUP）：放回原配置，只清除所选快照带进来的语言文件"
for _fault in missing stop; do
    rb_begin && rb_site b.test
    echo en >"${RB_BAK}/config/lang_pref"
    _out=$(RB_PRE="fault=${_fault};"'
        xrayDaemonPid() { if [[ -f "${TLS_DIR}/a.test.crt" ]]; then echo 72; else echo 11; fi; }
        handleXray() { echo "xray $1" >>"${RB_CALLS}"; exit 1; }
        singBoxMergeConfig() {
            : >"${RB_CALLS}"
            if [[ "${fault}" == missing ]]; then rm -rf "${PROXY_AGENT_DIR}"/backup/v*/config; fi
            return 1
        }' run_rbc)
    _calls='xray stop'; [[ "${_fault}" != missing ]] || _calls=
    assert_equals "rc=1|a.test|en|${_calls}|failed" \
        "$(tail -1 <<<"${_out}")|$(rb_tag xray/conf/02_VLESS_TCP_inbounds.json)|$(cat "${RB_ROOT}/lang_pref" 2>/dev/null)|$(rb_calls)|$([[ "${_out}" == *回滚前的配置或服务未能完整恢复* ]] && echo failed)" \
        "配置回退撤销（${_fault}）：缺备份就不碰进程，停新核失败就保留现场文件"
done
# 现场没有完整备份时保留正在服务的配置。
rb_begin && echo '{}' >"${RB_BAK}/config/sing-box/conf/config/bad.json" && rb_site b.test
_out=$(RB_PRE='cp() { [[ "${*: -1}" != */backup/v*/config/* ]] && command cp "$@"; }' run_rbc)
assert_equals "rc=1|b.test|" "$(tail -1 <<<"${_out}")|$(rb_tag xray/conf/02_VLESS_TCP_inbounds.json)|$(rb_calls)" \
    "恢复配置（现场快照未备全）：保留当前配置和服务"

rb_begin && rb_site b.test
_out=$(RB_PRE='proxyPortsInUse() {
    echo 443/tcp
    if [[ -f "${TLS_DIR}/a.test.crt" ]]; then printf "%s\n" 443/udp 8443/tcp; else echo 2083/tcp; fi
}' run_rbc)
assert_equals 'rc=0|allow 443 udp|allow 8443 tcp' "$(tail -1 <<<"${_out}")|$(grep '^allow ' "${RB_CALLS}" | paste -sd'|' -)" \
    "恢复配置（防火墙）：共同的 443/tcp 保留来源限制，只放行新增的 443/udp 和 8443/tcp"

rb_begin && rb_site b.test
_out=$(RB_PRE='nginxPids() { :; }; handleNginx() { echo "nginx $* $(cat "${TLS_DIR}/a.test.crt")" >>"${RB_CALLS}"; }' run_rbc)
assert_equals 'rc=0|nginx start force cert a.test' "$(tail -1 <<<"${_out}")|$(grep '^nginx start' "${RB_CALLS}")" \
    "恢复配置（nginx 原先停着）：用快照的证书启动回落站点"

for _switch in xray-to-singbox sidecar-to-singbox singbox-to-xray missing-sidecar missing-xray; do
    rb_begin && rb_site b.test
    _reason='需要 Xray'
    case "${_switch}" in
        xray-to-singbox|sidecar-to-singbox)
            rm -rf "${RB_ROOT}/xray"; echo '{}' >"${RB_ROOT}/sing-box/conf/config.json"
            if [[ "${_switch}" == xray-to-singbox ]]; then rm -f "${RB_BAK}/config/sing-box/conf/config/chain_inbound.json"; fi ;;
        singbox-to-xray) rm -rf "${RB_BAK}/config/xray"; _reason='主内核与本机不同' ;;
        missing-sidecar) rm "${RB_ROOT}/sing-box/sing-box"; _reason='需要 sing-box' ;;
        missing-xray) rm "${RB_ROOT}/xray/xray" ;;
    esac
    _sum=$(rb_sum)
    _out=$(run_rbc)
    assert_equals "rc=1|1.4.1|${_sum}||reason" "$(tail -1 <<<"${_out}")|$(cat "${RB_ROOT}/VERSION")|$(rb_sum)|$(rb_calls)|$([[ "${_out}" == *"${_reason}"* ]] && echo reason)" \
        "恢复配置（${_switch}）：脚本回退，配置与服务保留现场"
done

RB_SERVICES='eval "${RB_RELOAD_FN}"
    xrayDaemonPid() { cat "${PROXY_AGENT_DIR}/pid.xray" 2>/dev/null; }
    singBoxDaemonPid() { cat "${PROXY_AGENT_DIR}/pid.sing" 2>/dev/null; }
    xrayDaemonRunning() { [[ -s "${PROXY_AGENT_DIR}/pid.xray" ]]; }
    singBoxDaemonRunning() { [[ -s "${PROXY_AGENT_DIR}/pid.sing" ]]; }
    handleXray() {
        if [[ "$1" == stop ]]; then
            rm -f "${PROXY_AGENT_DIR}/pid.xray"
            if [[ "$fault" == TERM && ! -e "${PROXY_AGENT_DIR}/interrupted" ]]; then
                : >"${PROXY_AGENT_DIR}/interrupted"; kill -TERM "${BASHPID}"
            fi
            return 0
        fi
        if [[ -f "${TLS_DIR}/a.test.crt" && "$fault" == bind ]]; then exit 1; fi
        cat "${TLS_DIR}"/*.crt >"${PROXY_AGENT_DIR}/pid.xray"
    }
    handleSingBox() {
        if [[ "$1" == stop ]]; then rm -f "${PROXY_AGENT_DIR}/pid.sing"; return; fi
        rm -f "${PROXY_AGENT_DIR}/pid.sing"
        if [[ -f "${TLS_DIR}/a.test.crt" && "$fault" == sidecar ]]; then exit 1; fi
        cat "${TLS_DIR}"/*.crt >"${PROXY_AGENT_DIR}/pid.sing"
    }
    if [[ "$fault" == nginx ]]; then nginxPids() { :; }; handleNginx() { exit 1; }; fi'
for _fault in bind TERM sidecar nginx; do
    rb_begin && rb_site b.test
    echo 'cert b.test' >"${RB_ROOT}/pid.xray"; echo 'cert b.test' >"${RB_ROOT}/pid.sing"
    _rc=1; [[ "${_fault}" == TERM ]] && _rc=143
    _out=$(RB_PRE="fault=${_fault}; ${RB_SERVICES}" run_rbc)
    assert_equals "rc=${_rc}|b.test|cert b.test|cert b.test" "$(tail -1 <<<"${_out}")|$(rb_tag xray/conf/02_VLESS_TCP_inbounds.json)|$(cat "${RB_ROOT}/pid.xray" 2>/dev/null)|$(cat "${RB_ROOT}/pid.sing" 2>/dev/null)" \
        "恢复配置（${_fault}）：恢复回滚前的配置，Xray 和旁挂重新服务"
done
rb_begin && rb_site b.test
echo en >"${RB_BAK}/config/lang_pref"
for _pid in xray sing; do echo 42 >"${RB_ROOT}/pid.${_pid}"; done
_out=$(RB_PRE="fault=cleanup; ${RB_SERVICES}"'
    singBoxMergeConfig() { rm -f "${PROXY_AGENT_DIR}"/pid.*; return 1; }
    rm() { [[ "${*: -1}" != "${PROXY_AGENT_DIR}/lang_pref" ]] && command rm "$@"; }' run_rbc)
assert_equals "rc=1|cert b.test|cert b.test|en|failed" \
    "$(tail -1 <<<"${_out}")|$(cat "${RB_ROOT}/pid.xray")|$(cat "${RB_ROOT}/pid.sing")|$(cat "${RB_ROOT}/lang_pref")|$([[ "${_out}" == *回滚前的配置或服务未能完整恢复* ]] && echo failed)" \
    "配置回退撤销（新增项删不掉）：两核按原配置重新服务，仍报告撤销失败"
rb_begin && rb_site b.test
rm -rf "${RB_ROOT}/xray" "${RB_BAK}/config/xray"
cp "${RB_ROOT}/sing-box/conf/config/chain_inbound.json" "${RB_ROOT}/sing-box/conf/config.json"
cp "${RB_BAK}/config/sing-box/conf/config/chain_inbound.json" "${RB_BAK}/config/sing-box/conf/config.json"
echo 'cert b.test' >"${RB_ROOT}/pid.sing"
_out=$(RB_PRE="fault=sidecar; ${RB_SERVICES}" run_rbc)
assert_equals 'rc=1|cert b.test|off' "$(tail -1 <<<"${_out}")|$(cat "${RB_ROOT}/pid.sing" 2>/dev/null)|$([[ -e "${RB_ROOT}/pid.xray" ]] && echo on || echo off)" \
    "恢复配置（sing-box 主核启动失败）：只按原配置拉回 sing-box"
rm -rf "${RB_ROOT}" "${RB_BAK}" "${RB_NGINX}" "${RB_CALLS}"

echo ""

# --- 分享片段：Xray 上的 Trojan 不进 Clash 订阅；VMess WS 的 sing-box 片段用两种服务端都认的 xudp ---
DB_FN=$(sed -n '/^defaultBase64Code() {/,/^}/p;/^shareQrCode() {/,/^}/p' install.sh)
DB_SUB="${MOCK_ROOT}/sharecode.root/subscribe_local"
# run_db COREKIND ARGS... → 装在 sharecode.root、内核为 COREKIND 时跑 defaultBase64Code ARGS
run_db() (
    env PROXY_AGENT_DIR="${MOCK_ROOT}/sharecode.root" DB_FN="${DB_FN}" V2RAY_LANG=zh_CN bash -c '
        source lib/i18n.sh; source lib/constants.sh; source lib/utils.sh
        eval "${DB_FN}"
        coreKind=$1; shift; currentHost=example.org
        defaultBase64Code "$@"' _ "$@"
)
db_reset() { rm -rf "${MOCK_ROOT}/sharecode.root" && mkdir -p "${DB_SUB}/default" "${DB_SUB}/clashMeta" "${DB_SUB}/sing-box"; }
db_reset
_dbOut=$(run_db 1 trojan 443 tro-x pw123 2>&1)
assert_equals "0" "$(cat "${DB_SUB}/clashMeta/tro" 2>/dev/null | grep -c 'type: trojan')" \
    "Trojan（Xray）：不进 Clash 订阅（mihomo 带指纹时报 h2，被 443 回落给 nginx）"
assert_contains "$(cat "${DB_SUB}/default/tro")" "trojan://pw123@example.org:443" "Trojan（Xray）：通用订阅照发"
assert_equals "trojan" "$(jq -r '.[0].type' "${DB_SUB}/sing-box/tro")" "Trojan（Xray）：sing-box 订阅照发（sing-box 的 utls 认 alpn）"
assert_contains "${_dbOut}" "    alpn:
      - http/1.1" "Trojan（Xray）：打印一段只报 http/1.1 的 Clash 配置供测试"
assert_equals "0" "$(grep -c 'client-fingerprint' <<<"${_dbOut}")" "Trojan（Xray）：测试用的那段不带指纹（带了 mihomo 就不理 alpn）"
db_reset
run_db 2 trojan 8443 tro-x pw123 >/dev/null 2>&1
assert_equals "1" "$(grep -c 'type: trojan' "${DB_SUB}/clashMeta/tro")" "Trojan（sing-box）：照进 Clash 订阅（自带 TLS，没有按 ALPN 的回落）"
# Clash 的 Reality 节点要开 support-x25519mlkem768，并且缩进在 reality-opts 里：写错层 mihomo 不报错，只是连不上新版 Xray
db_reset
run_db 1 vlessReality 443 rea-x uuid1 >/dev/null 2>&1
run_db 1 vlessXHTTP 8443 rea-y uuid2 example.org /path >/dev/null 2>&1
assert_equals "2" "$(grep -A3 'reality-opts:' "${DB_SUB}/clashMeta/rea" | grep -c '^      support-x25519mlkem768: true$')" \
    "Clash 订阅：Xray 的 Reality Vision 与 XHTTP 都开 support-x25519mlkem768"
assert_equals "2" "$(grep -c '^vless://.*security=reality.*&support-x25519mlkem768=true#' "${DB_SUB}/default/rea")" \
    "分享链接：Reality Vision 与 XHTTP 都带 support-x25519mlkem768（mihomo 吃通用订阅、手动导链接时靠它，不带就连不上新版 Xray）"
# mihomo 的 XHTTP 不写 reuse-settings 就每条代理连接都重新握手；它得缩进在 xhttp-opts 里，Vision 节点不带
assert_equals "1|1" "$(grep -A3 '^    xhttp-opts:' "${DB_SUB}/clashMeta/rea" | grep -c '^      reuse-settings:$')|$(grep -c 'reuse-settings' "${DB_SUB}/clashMeta/rea")" \
    "Clash 订阅：Reality XHTTP 在 xhttp-opts 里带连接复用，Reality Vision 不带"
db_reset
run_db 2 vlessReality 443 rea-x uuid1 >/dev/null 2>&1
assert_equals "1" "$(grep -A3 'reality-opts:' "${DB_SUB}/clashMeta/rea" | grep -c '^      support-x25519mlkem768: true$')" \
    "Clash 订阅：sing-box 的 Reality Vision 也开 support-x25519mlkem768"
# 15 的地址可以是 CDN，SNI 和 Host 始终是本机域名；sing-box 没有 XHTTP，写进它的订阅整份配置都起不来
db_reset
run_db 1 vlessXHTTPTLS 443 xt-x uuid3 cdn.example.net /abcdxhttp >/dev/null 2>&1
assert_equals "vless://uuid3@cdn.example.net:443?encryption=none&security=tls&type=xhttp&mode=auto&host=example.org&sni=example.org&fp=chrome&alpn=h2&path=/abcdxhttp#xt-x" \
    "$(cat "${DB_SUB}/default/xt")" "XHTTP+TLS：分享链接"
assert_equals "$(printf '%s\n' '  - name: "xt-x"' '    type: vless' '    server: cdn.example.net' '    port: 443' '    uuid: uuid3' '    udp: true' '    tls: true' \
    '    network: xhttp' '    client-fingerprint: chrome' '    alpn:' '      - h2' '    servername: example.org' '    xhttp-opts:' '      path: /abcdxhttp' '      host: example.org' \
    '      reuse-settings:' '        max-concurrency: "16-32"' '        h-max-request-times: "600-900"' '        h-max-reusable-secs: "1800-3000"')" \
    "$(cat "${DB_SUB}/clashMeta/xt")" "XHTTP+TLS：Clash 节点没有 reality-opts，SNI 和 Host 是本机域名，带连接复用"
assert_equals "[]" "$(jq -c . "${DB_SUB}/sing-box/xt")" "XHTTP+TLS：不进 sing-box 订阅"
# 15 开了加密：链接与 Clash 节点带 encryption 与 Vision 的 flow；没开时照旧是 none、不写 flow
db_reset
run_db 1 vlessXHTTPTLS 443 xt-x uuid3 cdn.example.net /abcdxhttp "mlkem768x25519plus.native.0rtt.PW" >/dev/null 2>&1
assert_equals "vless://uuid3@cdn.example.net:443?encryption=mlkem768x25519plus.native.0rtt.PW&flow=xtls-rprx-vision&security=tls&type=xhttp&mode=auto&host=example.org&sni=example.org&fp=chrome&alpn=h2&path=/abcdxhttp#xt-x" \
    "$(cat "${DB_SUB}/default/xt")" "XHTTP+TLS 开加密：分享链接带 encryption 与 flow"
assert_equals "$(printf '%s\n' '    uuid: uuid3' '    encryption: mlkem768x25519plus.native.0rtt.PW' '    flow: xtls-rprx-vision' '    udp: true')" \
    "$(grep -A3 '^    uuid: ' "${DB_SUB}/clashMeta/xt")" "XHTTP+TLS 开加密：Clash 节点在 uuid 后面带 encryption 与 flow"
db_reset
run_db 1 vlessXHTTPTLS 443 xt-x uuid3 cdn.example.net /abcdxhttp none >/dev/null 2>&1
assert_equals "0|0" "$(grep -c 'flow' "${DB_SUB}/default/xt")|$(grep -c 'encryption\|flow' "${DB_SUB}/clashMeta/xt")" "XHTTP+TLS 没开加密：链接不带 flow，Clash 节点不写 encryption 与 flow"

# --- 15 的 VLESS Encryption 开关（主菜单 10）：入站怎么改、客户端串怎么推、内核校验不过就整份还原 ---
XE_GUARD_FN=$(sed -n '/^sidecarReloadGuard() {/,/^}/p' install.sh)
XE_FN=$(sed -n '/^xhttpTlsKeptSettings() {/,/^}/p;/^xhttpTlsSettingsLines() {/,/^}/p;/^xhttpTlsWriteSettings() {/,/^}/p;/^xhttpTlsClientEncryption() {/,/^}/p;/^xhttpTlsSetEncryption() {/,/^}/p;/^manageXhttpTls() {/,/^}/p' install.sh)
assert_equals "6" "$(grep -c '^[a-zA-Z]*() {$' <<<"${XE_FN}")" "15 的加密开关：六个函数都抽到了"
XE_ROOT="${MOCK_ROOT}/xhttpenc.root"
XE_FILE="${XE_ROOT}/xray/conf/15_VLESS_XHTTP_TLS_inbounds.json"
XE_PRIV="$(printf 'k%.0s' {1..42})1"
XE_PW="$(printf 'p%.0s' {1..41})_2"
# xe_reset → 一份只有 15 的安装根：入站没开加密；xray 桩照 26.11.9 的格式打 x25519，-i 只认 XE_PRIV；XE_NOKEY 非空时 x25519 什么都不打
xe_reset() {
    rm -rf "${XE_ROOT}" && mkdir -p "${XE_ROOT}/xray/conf"
    jq -n '{inbounds: [{port: 31307, listen: "127.0.0.1", protocol: "vless", tag: "VLESSXHTTPTLS",
        settings: {clients: [{id: "a1", email: "alice-VLESS_XHTTP_TLS"}], decryption: "none"}}]}' >"${XE_FILE}"
    cat >"${XE_ROOT}/xray/xray" <<'EOF'
#!/usr/bin/env bash
[[ "$1" == "x25519" && -z "${XE_NOKEY}" ]] || exit 0
if [[ "${2:-}" == "-i" ]]; then
    [[ "$3" == "${XE_PRIV}" ]] && printf 'PrivateKey: %s\nPassword (PublicKey): %s\nHash32: h\n' "$3" "${XE_PW}"
else
    printf 'PrivateKey: %s\nPassword (PublicKey): %s\nHash32: h\n' "${XE_PRIV}" "${XE_PW}"
fi
EOF
    chmod +x "${XE_ROOT}/xray/xray"
}
# run_xe CMD → 以 XE_ROOT 为安装根跑 CMD；内核校验（XE_TEST_RC）、重载、重建订阅是桩，调用记进 calls
run_xe() (
    env PROXY_AGENT_DIR="${XE_ROOT}" XE_FN="${XE_FN}"$'\n'"${XE_GUARD_FN}" XE_PRIV="${XE_PRIV}" XE_PW="${XE_PW}" XE_NOKEY="${XE_NOKEY:-}" \
        XE_TEST_RC="${XE_TEST_RC:-0}" XE_CORE="${XE_CORE:-1}" XE_BLOCKED="${XE_BLOCKED:-}" V2RAY_LANG=zh_CN bash -c '
        source lib/i18n.sh; source lib/constants.sh; source lib/utils.sh; source lib/json-utils.sh
        eval "${XE_FN}"
        sidecarBlocksReload() { [[ -n "${XE_BLOCKED}" ]]; }
        xrayConfigTest() { echo xrayConfigTest >>"${PROXY_AGENT_DIR}/calls"; return "${XE_TEST_RC}"; }
        reloadCore() { echo reloadCore >>"${PROXY_AGENT_DIR}/calls"; }
        carpoolRefreshSubscribe() { echo refreshSubscribe >>"${PROXY_AGENT_DIR}/calls"; }
        coreKind="${XE_CORE}"
        eval "$1"' _ "$1" 2>&1
)
xe_calls() { paste -sd'|' "${XE_ROOT}/calls" 2>/dev/null; }
xe_settings() { jq -c '.inbounds[0].settings | [.decryption, (.flow // "-"), [.clients[].email]]' "${XE_FILE}"; }
xe_reset
assert_equals "none" "$(run_xe xhttpTlsClientEncryption)" "15 没开加密：客户端串是 none"
assert_equals '"decryption": "none"' "$(run_xe xhttpTlsSettingsLines)" "15 没开加密：重写入站时 clients 之后只有 decryption none"
_out=$(run_xe 'xhttpTlsSetEncryption on')
assert_equals "[\"mlkem768x25519plus.native.600s.${XE_PRIV}\",\"xtls-rprx-vision\",[\"alice-VLESS_XHTTP_TLS\"]]" "$(xe_settings)" \
    "开启：decryption 用新生成的 X25519 私钥、600 秒票据，入站级 flow 是 Vision，用户不动"
assert_equals "xrayConfigTest|reloadCore|refreshSubscribe" "$(xe_calls)" "开启：先过内核校验，再重载、重建订阅"
assert_contains "${_out}" "现在要更新一次订阅" "开启：提醒 15 的客户端要更新订阅"
assert_equals "mlkem768x25519plus.native.0rtt.${XE_PW}" "$(run_xe xhttpTlsClientEncryption)" "开启后：客户端串由私钥经 xray x25519 -i 推出，0rtt"
assert_equals "\"decryption\": \"mlkem768x25519plus.native.600s.${XE_PRIV}\", \"flow\": \"xtls-rprx-vision\"" "$(run_xe xhttpTlsSettingsLines)" \
    "开启后：重写入站时 clients 之后是原来的 decryption 与入站级 flow"
rm -f "${XE_ROOT}/calls"
run_xe 'xhttpTlsSetEncryption off' >/dev/null
assert_equals '["none","-",["alice-VLESS_XHTTP_TLS"]]|xrayConfigTest|reloadCore|refreshSubscribe' "$(xe_settings)|$(xe_calls)" "关闭：decryption 回到 none、flow 删掉，照样校验、重载、重建"
assert_equals "|\"decryption\": \"none\"" "$(run_xe xhttpTlsKeptSettings)|$(run_xe xhttpTlsSettingsLines)" "关闭后：没有要沿用的加密设置，重写时是 none、不带 flow"
xe_reset
cp "${XE_FILE}" "${XE_ROOT}/before.json"
_out=$(XE_TEST_RC=1 run_xe 'xhttpTlsSetEncryption on; echo rc=$?')
assert_equals "rc=1|xrayConfigTest|same" "$(grep -o 'rc=[0-9]*' <<<"${_out}")|$(xe_calls)|$(cmp -s "${XE_FILE}" "${XE_ROOT}/before.json" && echo same || echo changed)" \
    "内核校验不过：返回 1、不重载不重建，15 的入站整份还原"
assert_contains "${_out}" "已还原" "内核校验不过：说明配置已还原"
rm -f "${XE_ROOT}/calls"
_out=$(XE_NOKEY=1 run_xe 'xhttpTlsSetEncryption on; echo rc=$?')
assert_equals "rc=1||same" "$(grep -o 'rc=[0-9]*' <<<"${_out}")|$(xe_calls)|$(cmp -s "${XE_FILE}" "${XE_ROOT}/before.json" && echo same || echo changed)" \
    "生成不出私钥：返回 1，什么都不碰"
# 旁挂的片段合并不出来时 reloadCore 一个内核都不动：落盘之前就拒绝。不然盘上换了加密、在跑的没换、订阅没重建，下次 Xray 重启 15 的客户端全断
_out=$(XE_BLOCKED=1 run_xe 'xhttpTlsSetEncryption on; echo rc=$?')
assert_equals "rc=1||same" "$(grep -o 'rc=[0-9]*' <<<"${_out}")|$(xe_calls)|$(cmp -s "${XE_FILE}" "${XE_ROOT}/before.json" && echo same || echo changed)" \
    "旁挂的片段合并不过：开加密返回 1，入站没动、没去校验也没重载"
assert_contains "${_out}" "先修好它再来改" "旁挂的片段合并不过：说明现在改了也重载不进去"
jq --arg d "mlkem768x25519plus.native.600s.$(printf 'm%.0s' {1..86})" '.inbounds[0].settings.decryption = $d' "${XE_ROOT}/before.json" >"${XE_FILE}"
assert_equals "rc=1|" "$(run_xe 'out=$(xhttpTlsClientEncryption); echo "rc=$?|${out}"')" "decryption 不是脚本写的格式（ML-KEM 认证）：返回 1，不拿 none 顶上"
jq --arg d "mlkem768x25519plus.native.600s.$(printf 'z%.0s' {1..43})" '.inbounds[0].settings.decryption = $d' "${XE_ROOT}/before.json" >"${XE_FILE}"
assert_equals "rc=1|" "$(run_xe 'out=$(xhttpTlsClientEncryption); echo "rc=$?|${out}"')" "私钥推不出 Password（xray x25519 -i 不认）：返回 1，不拿 none 顶上"
xe_reset
_out=$(printf '1\nn\n' | run_xe manageXhttpTls)
assert_equals '["none","-",["alice-VLESS_XHTTP_TLS"]]|' "$(xe_settings)|$(xe_calls)" "菜单 10：确认时答 n 什么都不改"
assert_contains "${_out}" "VLESS Encryption：未开启" "菜单 10：显示当前状态"
assert_contains "${_out}" "mihomo ≥ 1.19.22" "菜单 10：确认前说明客户端门槛"
printf '1\ny\n' | run_xe manageXhttpTls >/dev/null
assert_equals "xtls-rprx-vision|xrayConfigTest|reloadCore|refreshSubscribe" "$(jq -r '.inbounds[0].settings.flow' "${XE_FILE}")|$(xe_calls)" "菜单 10：没开时 1 是开启，答 y 才开"
assert_contains "$(printf '0\n' | run_xe manageXhttpTls)" "1.关闭" "菜单 10：开着时 1 是关闭"
rm -f "${XE_FILE}"
assert_contains "$(run_xe manageXhttpTls </dev/null)" "没装 15" "菜单 10：没装 15 只说明、不问"
xe_reset
assert_contains "$(XE_CORE=2 run_xe manageXhttpTls </dev/null)" "没装 15" "菜单 10：sing-box 内核的机器没有 15"
_xtBlock=$(sed -n '/# VLESS_XHTTP_TLS：只听回环/,/rm ${XRAY_CONF_DIR}\/15_VLESS_XHTTP_TLS_inbounds.json/p' install.sh)
assert_equals "xhttpTlsSettingsLines|cat <<EOF|0" "$(grep -oE 'xhttpTlsSettingsLines|cat <<EOF|xhttpTlsWriteSettings' <<<"${_xtBlock}" | paste -sd'|' -)|$(grep -c '"decryption": "none"' <<<"${_xtBlock}")" \
    "initXrayConfig：重写 15 的入站前取出加密设置，和入站一次写下去（不先写 none 再补）"
# 重装 15（个性化安装选 0 与 15）：initXrayConfig 原文整个跑一遍，入站按新名单与路径重写，加密开关与入站级 flow 跟着原来的走
XI_FN=$(for _n in initXrayConfig reuseInstallAccounts initXrayClients addXrayOutbound removeXrayOutbound; do
    awk -v n="${_n}() {" 'f && /^[a-zA-Z_][a-zA-Z0-9_]*\(\) \{/ {exit} index($0, n) == 1 {f=1} f' install.sh
done)
assert_equals "5" "$(grep -cE '^[a-zA-Z]+\(\) \{$' <<<"${XI_FN}")" "重装 15：五个函数都抽到了"
# run_xi [PRE] → 以 XE_ROOT 为安装根跑 initXrayConfig custom：选 0 与 15、沿用 alice 与 bob 两个账号不问、路径 abcd；嗅探是桩，
# PRE 在函数都定义好之后、开跑之前执行
run_xi() (
    env PROXY_AGENT_DIR="${XE_ROOT}" XE_FN="${XE_FN}" XI_FN="${XI_FN}" XI_PRE="${1:-}" V2RAY_LANG=zh_CN bash -c '
        source lib/i18n.sh; source lib/constants.sh; source lib/utils.sh; source lib/json-utils.sh
        eval "${XE_FN}"; eval "${XI_FN}"
        installSniffing() { :; }
        eval "${XI_PRE}"
        selectCustomInstallType=",0,15," currentUUID=a1 lastInstallationConfig=true port=443 domain=example.com customPath=abcd totalProgress=9
        currentClients="[{\"id\":\"a1\",\"email\":\"alice-VLESS_TCP/TLS_Vision\"},{\"id\":\"b2\",\"email\":\"bob-VLESS_TCP/TLS_Vision\"}]"
        initXrayConfig custom 9' 2>&1
)
xi_result() { printf '%s|%s' "$(xe_settings)" "$(jq -r '.inbounds[0].streamSettings.xhttpSettings.path' "${XE_FILE}")"; }
xe_reset
jq --arg d "mlkem768x25519plus.native.600s.${XE_PRIV}" '.inbounds[0].settings += {decryption: $d, flow: "xtls-rprx-vision"}
    | .inbounds[0].streamSettings = {network: "xhttp", xhttpSettings: {path: "/oldxhttp"}}' "${XE_FILE}" >"${XE_FILE}.t" && mv "${XE_FILE}.t" "${XE_FILE}"
cp "${XE_FILE}" "${XE_ROOT}/enc-on.json"
run_xi >/dev/null
assert_equals "[\"mlkem768x25519plus.native.600s.${XE_PRIV}\",\"xtls-rprx-vision\",[\"alice-VLESS_XHTTP_TLS\",\"bob-VLESS_XHTTP_TLS\"]]|/abcdxhttp" \
    "$(xi_result)" "重装 15：开着的加密原样留着（decryption 与入站级 flow），名单与路径按这次的重写"
# 入站写下去之后任何一次改写都不成（磁盘满、jq 出错）：加密设置已经在那一次写入里，不会落成 none
cp "${XE_ROOT}/enc-on.json" "${XE_FILE}"
run_xi 'jsonWriteFile() { return 1; }; jsonModifyFile() { return 1; }' >/dev/null
assert_equals "[\"mlkem768x25519plus.native.600s.${XE_PRIV}\",\"xtls-rprx-vision\",[\"alice-VLESS_XHTTP_TLS\",\"bob-VLESS_XHTTP_TLS\"]]|/abcdxhttp" \
    "$(xi_result)" "重装 15：之后的改写全失败，开着的加密照样留着（不靠第二次写入）"
xe_reset
jq '.inbounds[0].streamSettings = {network: "xhttp", xhttpSettings: {path: "/oldxhttp"}}' "${XE_FILE}" >"${XE_FILE}.t" && mv "${XE_FILE}.t" "${XE_FILE}"
run_xi >/dev/null
assert_equals '["none","-",["alice-VLESS_XHTTP_TLS","bob-VLESS_XHTTP_TLS"]]|/abcdxhttp' \
    "$(xi_result)" "重装 15：原来没开加密的仍是没开、不带 flow"
# 不沿用账号、手填带连字符的用户名：写进每个入站的是整个名字加协议后缀（不能被剥后缀剥成第一段）
xe_reset
printf '11111111-2222-3333-4444-555555555555\nmy-phone\n' | run_xi "$(sed -n '/^readInstallAccount() {/,/^}/p' install.sh)"$'\n''reuseInstallAccounts() { return 1; }' >/dev/null
assert_equals '["my-phone-VLESS_TCP/TLS_Vision"]|["my-phone-VLESS_XHTTP_TLS"]' \
    "$(jq -c '[.inbounds[0].settings.clients[].email]' "${XE_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json" 2>/dev/null)|$(jq -c '[.inbounds[0].settings.clients[].email]' "${XE_FILE}")" \
    "从零安装：手填的用户名 my-phone 原样进入站，带上协议后缀"
assert_equals "1" "$(grep -c '"/${currentPath}xhttp" "${xhttpTlsEnc}"$' install.sh)" "showAccounts：15 的客户端串算一次、交给每个人的链接"
_menuFn=$(sed -n '/^menu() {/,/^}/p' install.sh)
assert_equals "1|1" "$(grep -c '"10.$(t MENU_XHTTP_TLS)"' <<<"${_menuFn}")|$(grep -A1 '^    10)$' <<<"${_menuFn}" | grep -c 'manageXhttpTls')" "主菜单：10 是 XHTTP+TLS 管理"
# 16：通用订阅一行都不写（v2rayN、mihomo 的链接解析器会丢掉 plugin，退化成裸 SS2022），两种带它的订阅都要有 UDP 通路
db_reset
getPublicIP() { echo 203.0.113.9; }; export -f getPublicIP
_dbOut=$(run_db 2 shadowtls 8443 st-x stpw upsk== srvkey== dl.google.com 2>&1)
unset -f getPublicIP
assert_equals "no" "$([[ -s "${DB_SUB}/default/st" ]] && echo yes || echo no)" "ShadowTLS：不进通用订阅"
assert_contains "${_dbOut}" "plugin=shadow-tls%3Bhost%3Ddl.google.com%3Bpassword%3Dstpw%3Bversion%3D3#st-x" "ShadowTLS：账号页打印分享链接"
assert_contains "${_dbOut}" "v2rayN" "ShadowTLS：分享链接旁边说明哪些客户端用不了"
assert_equals "$(printf '%s\n' '  - name: "st-x"' '    type: ss' '    server: 203.0.113.9' '    port: 8443' '    cipher: 2022-blake3-aes-128-gcm' '    password: "srvkey==:upsk=="' '    udp: true' \
    '    client-fingerprint: chrome' '    plugin: shadow-tls' '    plugin-opts:' '      host: dl.google.com' '      password: "stpw"' '      version: 3' '    smux:' '      enabled: true' '      protocol: h2mux')" \
    "$(cat "${DB_SUB}/clashMeta/st")" "ShadowTLS：Clash 节点带 plugin 与 smux（没有 smux 时 mihomo 的 UDP 不通）"
assert_equals '["shadowsocks","st-st-x",true,"srvkey==:upsk=="]' "$(jq -c '.[0] | [.type, .detour, .multiplex.enabled, .password]' "${DB_SUB}/sing-box/st")" "ShadowTLS：sing-box 的 SS 出站经 detour 走外层，开 multiplex（UDP 靠它）"
assert_equals '["shadowtls","st-st-x","203.0.113.9",8443,3,"stpw","dl.google.com","chrome"]' "$(jq -c '.[1] | [.type, .tag, .server, .server_port, .version, .password, .tls.server_name, .tls.utls.fingerprint]' "${DB_SUB}/sing-box/st")" \
    "ShadowTLS：sing-box 的外层出站，SNI 是握手目标"
getPublicIP() { echo "${DB_ADDR}"; }; export -f getPublicIP
while IFS='|' read -r _type _port _id _arg5 _arg6 _expected; do
    db_reset
    _dbOut=$(DB_ADDR=2001:db8::9 currentRealityMldsa65Verify=pqv_A xrayVLESSRealityServerName=vision.example \
        currentRealityPublicKey=P7 currentRealityShortId=07 xrayVLESSRealityXHTTPServerName=xhttp.example \
        currentRealityXHTTPPublicKey=P12 currentRealityXHTTPShortId=12 hysteria2InboundPort=8443 \
        hysteria2ObfsPassword='a &%#' singBoxAnyTLSPort=8443 run_db 1 "${_type}" "${_port}" alice-x "${_id}" "${_arg5}" "${_arg6}")
    printf '%s\n' "${_expected}" | cmp -s - "${DB_SUB}/default/alice"
    assert_equals "0" "$?" "分享链接（${_type}）：通用订阅逐字保留"
    assert_equals "$(cat "${DB_SUB}/default/alice")" "$(grep -oE '[a-z0-9+]+://[^[:space:]]+' <<<"${_dbOut}")" \
        "分享链接（${_type}）：终端与落盘一致"
done <<'LINKS'
vlesstcp|443|uuid|||vless://uuid@example.org:443?encryption=none&security=tls&type=tcp&host=example.org&fp=chrome&headerType=none&sni=example.org&flow=xtls-rprx-vision#alice-x
vlessws|443|uuid|cdn.example|/ws|vless://uuid@cdn.example:443?encryption=none&security=tls&type=ws&host=example.org&sni=example.org&fp=chrome&path=/ws#alice-x
vmessws|443|uuid|cdn.example|/path|vmess://eyJwb3J0Ijo0NDMsInBzIjoiYWxpY2UteCIsInRscyI6InRscyIsImlkIjoidXVpZCIsImFpZCI6MCwidiI6MiwiaG9zdCI6ImV4YW1wbGUub3JnIiwidHlwZSI6Im5vbmUiLCJwYXRoIjoiL3BhdGgiLCJuZXQiOiJ3cyIsImFkZCI6ImNkbi5leGFtcGxlIiwic2N5IjoiYWVzLTEyOC1nY20iLCJwZWVyIjoiZXhhbXBsZS5vcmciLCJzbmkiOiJleGFtcGxlLm9yZyJ9
vmessHTTPUpgrade|443|uuid|cdn.example|/path|vmess://eyJwb3J0Ijo0NDMsInBzIjoiYWxpY2UteCIsInRscyI6InRscyIsImlkIjoidXVpZCIsImFpZCI6MCwidiI6MiwiaG9zdCI6ImV4YW1wbGUub3JnIiwidHlwZSI6Im5vbmUiLCJwYXRoIjoiL3BhdGgiLCJuZXQiOiJodHRwdXBncmFkZSIsImFkZCI6ImNkbi5leGFtcGxlIiwic2N5IjoiYXV0byIsInBlZXIiOiJleGFtcGxlLm9yZyIsInNuaSI6ImV4YW1wbGUub3JnIn0=
vlessXHTTP|8443|uuid|cdn.example|/xhttp|vless://uuid@[2001:db8::9]:8443?encryption=none&security=reality&pqv=pqv_A&type=xhttp&sni=xhttp.example&fp=chrome&path=/xhttp&pbk=P12&sid=12&support-x25519mlkem768=true#alice-x
trojan|443|pw|||trojan://pw@example.org:443?peer=example.org&fp=chrome&sni=example.org&alpn=http/1.1#alice-x_Trojan
hysteria|4000-4010|pw|||hysteria2://pw@example.org:8443?mport=4000-4010&obfs=salamander&obfs-password=a%20%26%25%23&peer=example.org&insecure=0&sni=example.org&alpn=h3#alice-x
vlessReality|443|uuid|||vless://uuid@[2001:db8::9]:443?encryption=none&security=reality&pqv=pqv_A&type=tcp&sni=vision.example&fp=chrome&pbk=P7&sid=07&flow=xtls-rprx-vision&support-x25519mlkem768=true#alice-x
naive|8443|pw|||naive+https://alice-x:pw@example.org:8443?padding=true#alice-x
anytls|8443|pw|||anytls://pw@example.org:8443?peer=example.org&insecure=0&sni=example.org#alice-x
ss2022|8443|upsk|srvkey|2022-blake3-aes-128-gcm|ss://MjAyMi1ibGFrZTMtYWVzLTEyOC1nY206c3J2a2V5OnVwc2s=@[2001:db8::9]:8443#alice-x
LINKS
# 地址取公网 IP 的四种节点：带端口的链接读回本机地址与端口（IPv6 要包方括号），Clash 与 sing-box 分字段的 server 是裸地址
for DB_ADDR in 203.0.113.9 vps.example.net 2001:db8::9; do
    export DB_ADDR
    db_reset
    run_db 1 vlessReality 443 rea-x uuid1 >/dev/null 2>&1
    run_db 1 vlessXHTTP 8443 rea-y uuid2 example.org /path >/dev/null 2>&1
    run_db 2 ss2022 2053 ss-x upsk srvkey 2022-blake3-aes-128-gcm >/dev/null 2>&1
    _stLink=$(run_db 2 shadowtls 2083 st-x stpw upsk== srvkey== dl.google.com 2>&1 | grep -m1 -oE 'ss://[^[:space:]]*plugin=shadow-tls[^[:space:]]*#st-x')
    assert_equals "${DB_ADDR} 443|${DB_ADDR} 8443|${DB_ADDR} 2053|${DB_ADDR} 2083" \
        "$(uri_host_port "$(sed -n 1p "${DB_SUB}/default/rea")")|$(uri_host_port "$(sed -n 2p "${DB_SUB}/default/rea")")|$(uri_host_port "$(cat "${DB_SUB}/default/ss")")|$(uri_host_port "${_stLink}")" \
        "公网地址 ${DB_ADDR}：Reality Vision、Reality XHTTP、SS2022 的链接与 ShadowTLS 终端里的链接，读回的主机与端口是本机地址与节点端口"
    assert_equals "${DB_ADDR}|${DB_ADDR}" \
        "$(sed -n 's/^    server: //p' "${DB_SUB}/clashMeta/rea" "${DB_SUB}/clashMeta/ss" "${DB_SUB}/clashMeta/st" | sort -u | paste -sd'|' -)|$(jq -rs '[.[][] | .server // empty] | unique | join(",")' "${DB_SUB}/sing-box/rea" "${DB_SUB}/sing-box/ss" "${DB_SUB}/sing-box/st")" \
        "公网地址 ${DB_ADDR}：Clash 与 sing-box 节点的 server 字段是裸地址"
done
unset -f getPublicIP
unset DB_ADDR
# Naive 进 sing-box 订阅：UDP 要显式开，用户名与入站写的一致
db_reset
run_db 2 naive 8443 nv-singbox_naive nvpw >/dev/null 2>&1
assert_equals '[{"tag":"nv-singbox_naive","type":"naive","server":"example.org","server_port":8443,"username":"nv-singbox_naive","password":"nvpw","udp_over_tcp":true,"tls":{"enabled":true,"server_name":"example.org"}}]' \
    "$(jq -c . "${DB_SUB}/sing-box/nv")" "Naive：sing-box 节点带 udp_over_tcp（naive 出站默认不带 UDP）"
assert_contains "$(cat "${DB_SUB}/default/nv")" "naive+https://nv-singbox_naive:nvpw@example.org:8443" "Naive：分享链接照旧"
assert_equals "no" "$([[ -s "${DB_SUB}/clashMeta/nv" ]] && echo yes || echo no)" "Naive：不进 Clash 订阅（mihomo 不支持）"
db_reset
run_db 1 vmessws 443 vm-x 0f3c8a4e-1b2d-4c5e-8f90-123456789abc example.net /vws >/dev/null 2>&1
assert_equals "xudp" "$(jq -r '.[0].packet_encoding' "${DB_SUB}/sing-box/vm")" "VMess WS：sing-box 片段的 UDP 用 xudp（packetaddr 只有 sing-box 服务端认，Xray 上 UDP 全丢）"
assert_equals "aes-128-gcm" "$(jq -r '.[0].security' "${DB_SUB}/sing-box/vm")" "VMess WS：sing-box 节点写明 aes-128-gcm（不写时 sing-box 在 TLS 上发 zero，Xray 26.7.11 起拒收）"
assert_contains "$(cat "${DB_SUB}/clashMeta/vm")" "cipher: auto" "VMess WS：Clash 节点的 cipher 是 auto（Xray 26.7.11 起服务端拒收 none）"
assert_equals "aes-128-gcm|null" "$(sed -n 's#^vmess://##p' "${DB_SUB}/default/vm" | base64 -d | jq -r '"\(.scy)|\(.method)"')" \
    "VMess WS：分享链接用标准的 scy 字段写明 aes-128-gcm（写 auto 的话，sing-box 系客户端导入后在 TLS 上发 zero），不再写客户端不认的 method"
# hy2_client OBFSTYPE OBFSPW UP DOWN → 打印出的官方客户端 JSON（从「v2rayN(hysteria+TLS)」那行之后截到下一个提示或输出结束）
hy2_client() {
    db_reset
    run_db 2 hysteria 443 hy-x pw123 2>&1 <<<"" | sed -n '/v2rayN(hysteria+TLS)/,/--->/p' | sed '1d;/--->/d' | sed 's/\x1b\[[0-9;]*m//g'
}
_hyJson=$(hysteria2ObfsType='' hysteria2ObfsPassword='' hysteria2ClientUploadSpeed='' hysteria2ClientDownloadSpeed='' hysteria2InboundPort=443 hy2_client)
assert_equals 'null|null|example.org:443|pw123' "$(jq -r '[.obfs, .bandwidth, .server, .auth] | map(tostring) | join("|")' <<<"${_hyJson}")" \
    "Hysteria2 官方客户端 JSON：没开混淆、BBR 时不带 obfs 与 bandwidth"
_hyJson=$(hysteria2ObfsType=salamander hysteria2ObfsPassword='a&b=c' hysteria2InboundPort=443 hy2_client)
assert_equals '{"type":"salamander","salamander":{"password":"a&b=c"}}' "$(jq -c .obfs <<<"${_hyJson}")" \
    "Hysteria2 官方客户端 JSON：带上 salamander 混淆（按类型嵌一层，缺了连不上开着混淆的服务端）"
_hyJson=$(hysteria2ObfsType=gecko hysteria2ObfsPassword=pw hysteria2ClientUploadSpeed=20 hysteria2ClientDownloadSpeed=200 hysteria2InboundPort=443 hy2_client)
assert_equals '{"type":"gecko","gecko":{"password":"pw"}}|{"up":"20 mbps","down":"200 mbps"}' "$(jq -c .obfs <<<"${_hyJson}")|$(jq -c .bandwidth <<<"${_hyJson}")" \
    "Hysteria2 官方客户端 JSON：gecko 混淆与 Brutal 的带宽"
rm -rf "${MOCK_ROOT}/sharecode.root"

# --- Reality 密钥：sing-box 入站只存私钥，订阅读的公钥在 reality_key；沿用旧密钥时也要写 ---
RK_FN=$(sed -n '/^initRealityKey() {/,/^}/p' install.sh)
RK_ROOT="${MOCK_ROOT}/realitykey.root"
# run_rk SELECTCORE COREKIND LAST CURPUB → 跑 initRealityKey（桩 sing-box 生成 genpub），打印 reality_key 里记的公钥
run_rk() {
    rm -rf "${RK_ROOT}" && mkdir -p "${RK_ROOT}/sing-box/conf/config"
    printf '#!/bin/sh\necho "PrivateKey: genpriv"\necho "PublicKey: genpub"\n' >"${RK_ROOT}/sing-box/sing-box"
    chmod +x "${RK_ROOT}/sing-box/sing-box"
    env PROXY_AGENT_DIR="${RK_ROOT}" RK_FN="${RK_FN}" V2RAY_LANG=zh_CN bash -c '
        source lib/i18n.sh; source lib/constants.sh; source lib/utils.sh
        eval "${RK_FN}"
        selectCoreType=$1 coreKind=$2 lastInstallationConfig=$3 currentRealityPublicKey=$4 currentRealityPrivateKey=${4:+priv-$4}
        initRealityKey </dev/null >/dev/null 2>&1
        sed -n "s/^publicKey://p" "${SINGBOX_FRAGMENT_DIR}/reality_key" 2>/dev/null' _ "$@"
}
assert_equals "oldpub" "$(run_rk 2 1 1 oldpub)" "Reality 密钥：从 Xray 切到 sing-box、沿用上次配置时也记下公钥（不记订阅里的 public_key 是空的，整份 sing-box 订阅加载失败）"
assert_equals "genpub" "$(run_rk 2 "" "" "")" "Reality 密钥：sing-box 新装记下新生成的公钥"
assert_equals "" "$(run_rk 1 1 1 oldpub)" "Reality 密钥：Xray 内核上不写 sing-box 的公钥文件"
rm -rf "${RK_ROOT}"

# --- SS2022 不走 initSingBoxPort，端口要自己放行 ---
SS_FN=$(sed -n '/^initSS2022Config() {/,/^}/p' install.sh)
_ssCalls=$(env SS_FN="${SS_FN}" bash -c '
    eval "${SS_FN}"
    allowPort() { echo "allow $*"; }
    readValidPort() { printf -v "$2" %s 23456; }
    echoContent() { :; }; portAvailable() { :; }; randomFreePort() { echo 23456; }; portsTakenFor() { :; }; portListed() { return 1; }
    singBoxConfigPath=/nonexistent/ ss2022Method=2022-blake3-aes-128-gcm ss2022ServerKey=k
    initSS2022Config </dev/null' 2>&1)
assert_equals "allow 23456|allow 23456 udp" "$(paste -sd'|' - <<<"${_ssCalls}")" "SS2022：端口的 TCP、UDP 都放行（两个都监听，漏了防火墙直接拒连）"

# --- 防火墙只放协议实际监听的网络：多放的那种没进程听，探测时回 RST / ICMP 而不是静默丢弃，平白多个特征 ---
ISP_FN=$(sed -n '/^initSingBoxPort() {/,/^}/p' install.sh)
# run_isp ARGS… → initSingBoxPort 的放行调用，用 | 连起来
run_isp() {
    env ISP_FN="${ISP_FN}" bash -c '
        source lib/i18n.sh; source lib/constants.sh; source lib/utils.sh; source lib/protocol-registry.sh
        eval "${ISP_FN}"
        allowPort() { echo "allow $*" >&2; }
        pickInboundPort() { echo 23456; }
        readValidPort() { printf -v "$2" %s 23456; }
        portAvailable() { :; }; nginxListenPorts() { :; }; randomFreePort() { echo 23456; }
        initSingBoxPort "$@" </dev/null' _ "$@" 2>&1 >/dev/null | paste -sd'|' -
}
assert_equals "allow 23456" "$(run_isp "" 0 "")" "端口放行：0（TCP）不放 UDP"
assert_equals "allow 23456" "$(run_isp "" 16 "")" "端口放行：16（TCP）不放 UDP"
assert_equals "allow 23456 udp" "$(run_isp "" 6 "")" "端口放行：Hysteria2 只放 UDP"
assert_equals "allow 23456 udp" "$(run_isp "" 9 "")" "端口放行：TUIC 只放 UDP"
assert_equals "allow 23456|allow 23456 udp" "$(run_isp "" 10 "")" "端口放行：naive 两种都听，两种都放"
assert_equals "allow 23456" "$(run_isp "")" "端口放行：订阅端口（nginx）只放 TCP"
XH_FN=$(sed -n '/^initXrayXHTTPort() {/,/^}/p' install.sh)
assert_equals "allow 23456" "$(env XH_FN="${XH_FN}" bash -c 'eval "${XH_FN}"; allowPort() { echo "allow $*"; }; pickInboundPort() { echo 23456; }; echoContent() { :; }; getProtocolDisplayName() { :; }; initXrayXHTTPort' 2>&1)" \
    "端口放行：Xray 的 12（Reality 上的 XHTTP，TCP）不放 UDP"

# --- 手输端口查本机监听：配置检查不 bind，被别的程序占着的端口照样过检查、启动时整个内核起不来 ---
LP_FNS=$(sed -n '/^readValidPort() {/,/^}/p;/^portAvailable() {/,/^}/p;/^randomFreePort() {/,/^}/p;/^nginxListenPorts() {/,/^}/p;/^initSingBoxPort() {/,/^}/p;/^initSS2022Config() {/,/^}/p' install.sh)
assert_equals "6" "$(grep -c '^[a-zA-Z0-9_]*() {$' <<<"${LP_FNS}")" "手输端口查监听：六个函数都抽到了"
LP_ROOT="${MOCK_ROOT}/listenport"
# lp_run CODE → LIVE_TCP / LIVE_UDP 是桩掉的本机监听，LP_NGINX 是 nginx -T 的输出；提示与 CODE 的输出都打到 stdout。
# 限时 30 秒：重问循环在 stdin 关掉后空转的话，这里超时、用例变红，而不是整套卡住
lp_run() {
    env PROXY_AGENT_DIR="${LP_ROOT}" LP_FNS="${LP_FNS}" LIVE_TCP="${LIVE_TCP:-}" LIVE_UDP="${LIVE_UDP:-}" LP_NGINX="${LP_NGINX:-}" V2RAY_LANG=zh_CN timeout 30 bash -c '
        source lib/i18n.sh; source lib/constants.sh; source lib/utils.sh; source lib/protocol-registry.sh
        eval "${LP_FNS}"
        portsTakenFor() { :; }
        listeningPorts() { if [[ "$1" == "tcp" ]]; then printf "%s\n" ${LIVE_TCP}; else printf "%s\n" ${LIVE_UDP}; fi; }
        nginx() { if [[ "$1" == "-T" ]]; then printf "%s\n" "${LP_NGINX}"; fi; }
        echoContent() { echo "$2"; }; allowPort() { echo "allow $*"; }; randomNum() { echo 23456; }; openssl() { echo KEY; }
        exec 2>&1
        '"$1"
}
assert_equals "rc=0" "$(LIVE_UDP=7000 lp_run 'portAvailable 7000 tcp; echo rc=$?')" "portAvailable：只查要听的网络，UDP 被占不挡只听 TCP 的"
assert_equals "端口 7000 已被本机其他协议或程序占用，请换一个|rc=1" "$(LIVE_UDP=7000 lp_run 'portAvailable 7000 both; echo rc=$?' | sed 's/^ ---> //' | paste -sd'|' -)" \
    "portAvailable：两种都听的，UDP 被占也不能用，说明是哪个端口"
assert_equals "rc=0" "$(LIVE_TCP='6000 7000' lp_run 'portAvailable 7000 both "6000 7000"; echo rc=$?')" "portAvailable：这个入口自己正占着的端口照收"
mkdir -p "${LP_ROOT}/sing-box/conf/config"
_out=$(printf '22\n2096\n' | LIVE_TCP=22 lp_run 'initSingBoxPort ""')
assert_equals "allow 2096|2096|1" "$(tail -n 2 <<<"${_out}" | paste -sd'|' -)|$(grep -c '端口 22 已被本机其他协议或程序占用' <<<"${_out}")" \
    "订阅端口：填了别的程序在听的端口，说明并重问，用的是重填的那个"
_out=$(printf '443\n' | LIVE_TCP=443 LP_NGINX=$'server {\n    listen 443 ssl; # site\n    listen [::]:443 ssl;\n}' lp_run 'initSingBoxPort ""')
assert_equals "allow 443|443|0" "$(tail -n 2 <<<"${_out}" | paste -sd'|' -)|$(grep -c '已被本机其他协议或程序占用' <<<"${_out}")" \
    "订阅端口：本机 nginx 自己在听的端口可以共用，不算被占"
_out=$(printf '5353\n\n1\n' | LIVE_UDP=5353 lp_run 'singBoxConfigPath="${SINGBOX_FRAGMENT_DIR}/"; initSS2022Config; echo "port=${ss2022Port}"')
assert_equals "port=23456|1" "$(tail -n 1 <<<"${_out}")|$(grep -c '端口 5353 已被本机其他协议或程序占用' <<<"${_out}")" \
    "SS2022 端口：TCP、UDP 都听，UDP 被别的程序占着也重问（回车随机）"
assert_equals "" "$(grep -F 'command not found' <<<"${_out}")" "SS2022 端口：占用后重问没有 command not found"
printf '%s\n' '{"inbounds":[{"type":"shadowsocks","listen_port":30000,"method":"2022-blake3-aes-128-gcm","password":"k"}]}' \
    >"${LP_ROOT}/sing-box/conf/config/14_ss2022_inbounds.json"
_out=$(printf 'n\n30000\n' | LIVE_TCP=30000 LIVE_UDP=30000 lp_run 'singBoxConfigPath="${SINGBOX_FRAGMENT_DIR}/"; initSS2022Config; echo "port=${ss2022Port}"')
assert_equals "port=30000|0" "$(tail -n 1 <<<"${_out}")|$(grep -c '已被本机其他协议或程序占用' <<<"${_out}")" \
    "SS2022 端口：重装时不沿用、又填回自己现在的端口，sing-box 正占着它也照收"
rm -f "${LP_ROOT}/sing-box/conf/config/14_ss2022_inbounds.json"
# 回车（含 stdin 关掉）取的默认端口本身不能被占：随机落在被占的端口上就往后找空的，重问循环不会在 EOF 上空转
assert_equals "10002" "$(printf '10000\n' | LIVE_TCP='10000 10001' lp_run 'randomNum() { echo 10000; }; initSingBoxPort ""' | tail -n 1)" \
    "订阅端口：填了被占的端口后 stdin 关了，取随机起点之后第一个空着的端口，不空转"
assert_equals "port=10002" "$(printf '10000\n' | LIVE_UDP='10000 10001' lp_run 'randomNum() { echo 10000; }; singBoxConfigPath="${SINGBOX_FRAGMENT_DIR}/"; initSS2022Config; echo "port=${ss2022Port}"' | tail -n 1)" \
    "SS2022 端口：填了被占的端口后 stdin 关了，取随机起点之后第一个空着的端口，不空转"
assert_equals "10000|rc=1" "$(LIVE_TCP='29999 10001' LIVE_UDP=30000 lp_run 'randomNum() { echo 29999; }; randomFreePort 10000 30000; randomFreePort 10001 10001; echo rc=$?' | paste -sd'|' -)" \
    "randomFreePort：TCP、UDP 被占的都跳过，到区间末尾绕回起点；整段都被占返回 1"
rm -rf "${LP_ROOT}"

# --- 装机守卫：从动手到新内核、nginx 都起来，中间怎么退出都把配置换回快照、把起步时在跑的拉回来 ---
IA_FN=$(sed -n '/^nginxPids() {/,/^}/p;/^installAbortArm() {/,/^}/p;/^installAbortDisarm() {/,/^}/p;/^installAbortRestore() {/,/^}/p;/^installSettle() {/,/^}/p;/^singBoxTakeOver() {/,/^}/p;/^xrayCoreInstall() {/,/^}/p;/^singBoxInstall() {/,/^}/p;/^installXrayRealityOnly() {/,/^}/p;/^installSingBoxRealityOnly() {/,/^}/p' install.sh)
IA_FN+=$'\n'$(sed -n '/^nginxConfigRequired() {/,/^}/p;/^realityLocalDestInUse() {/,/^}/p' install.sh)
assert_equals "12" "$(grep -c '^[a-zA-Z]*() {$' <<<"${IA_FN}")" "装机守卫：抽到十二个函数原文"
IA_FN+=$'\n'"${IG_RECOVERY_FNS}"
IA_DIR="${MOCK_ROOT}/ia"
IG_FILES_FN=$(sed -n '/^installAbortCoreFiles() {/,/^}/p' install.sh)
# run_ia FN FAILAT RUNNING → 桩掉 FN 的每一步、在 FAILAT 那步 exit 1（xray-start / singbox-start / nginx-start 是起服务那步）。服务在不在跑、
# 配置动没动过记成 IA_DIR 里的标记文件：handle* 的桩改前者，写配置的两步标后者，恢复快照的桩清掉它。输出「调用序列|还在跑的|快照在不在」。
# IA_NOXRAY 本机没装 Xray，IA_FRESH 全新机器（一样配置都没有），IA_SNAP_RC 取快照的返回码，IA_SWAPPED 这次换掉了旁挂的 6
run_ia() {
    rm -rf "${IA_DIR}" && mkdir -p "${IA_DIR}/root/xray"
    : >"${IA_DIR}/log"
    local s
    for s in $3; do echo 41 >"${IA_DIR}/run.${s}"; done
    [[ -n "${IA_NOXRAY:-}" ]] || : >"${IA_DIR}/root/xray/xray"
    env IA_FN="${IA_FN}" IA_FAIL="$2" IA_DIR="${IA_DIR}" PROXY_AGENT_DIR="${IA_DIR}/root" IG_FILES_FN="${IG_FILES_FN}" IA_FRESH="${IA_FRESH:-}" \
        IA_SNAP_RC="${IA_SNAP_RC:-0}" IA_SWAPPED="${IA_SWAPPED:-}" bash -c '
        source lib/constants.sh; source lib/utils.sh
        eval "${IA_FN}"
        eval "${IG_FILES_FN/installAbortCoreFiles/iaCoreFiles}"
        installAbortCoreFiles() { iaCoreFiles "$1" "${PROXY_AGENT_DIR}/etc"; }
        nginxConfigPath="${PROXY_AGENT_DIR}/nginx/"
        [[ -n "${IA_FRESH}" ]] || mkdir -p "${XRAY_CONF_DIR}" "${SINGBOX_CONF_DIR}"
        log() { echo "$1" >>"${IA_DIR}/log"; }
        for f in chainRefuseCoreSwitch readLastInstallationConfig installTools initTLSNginxConfig installTLS customPortFunction carpoolRefuseIfEnabled \
            randomPathFunction installXrayService syncSidecarTlsDomain installCronTLS nginxBlog updateRedirectNginxConf \
            refreshSubscribeAfterInstall settlePortRules nginx checkGFWStatue showAccounts installSingBox installSingBoxService echoContent realityQuickConfirm t singBoxAutostart systemctl rc-update; do
            eval "$f() { [[ \"\${IA_FAIL}\" == $f ]] && exit 1; return 0; }"
        done
        installXray() { [[ "${IA_FAIL}" != installXray ]] || exit 1; : >"${XRAY_BIN}"; }
        initXrayConfig() { mkdir -p "${XRAY_CONF_DIR}"; : >"${XRAY_CONF_DIR}/new"; hysteriaSidecarSwapped=${IA_SWAPPED}; [[ "${IA_FAIL}" != initXrayConfig ]] || exit 1; }
        initSingBoxConfig() { mkdir -p "${SINGBOX_CONF_DIR}"; : >"${SINGBOX_CONF_DIR}/new"; [[ "${IA_FAIL}" != initSingBoxConfig ]] || exit 1; }
        reloadCore() { [[ "${IA_FAIL}" != reloadCore ]] || exit 1; handleXray stop; handleXray start; }
        cleanUp() { log "cleanUp-$1"; }
        singBoxKeepOrRemove() { log keepOrRemove; }
        singBoxFragmentsHaveInbounds() { return 1; }
        anyProtocolRequiresTLS() { return 1; }
        backupConfigSnapshot() { log snapshot; [[ "${IA_SNAP_RC}" == 0 ]] && mkdir -p "$1/xray/conf" "$1/sing-box/conf"; return "${IA_SNAP_RC}"; }
        restoreConfigSnapshot() { log restore; rm -f "${XRAY_CONF_DIR}/new" "${SINGBOX_CONF_DIR}/new"; }
        svc() {
            if [[ "$2" == start ]]; then
                [[ "${IA_FAIL}" != "$1-start" ]] || { log "$1-start-failed"; exit 1; }
                echo 42 >"${IA_DIR}/run.$1"; log "$1-start"
            elif [[ -e "${IA_DIR}/run.$1" ]]; then
                rm -f "${IA_DIR}/run.$1"; log "$1-stop"
            fi
        }
        handleXray() { svc xray "$1"; }; handleSingBox() { svc singbox "$1"; }
        handleNginx() { [[ "$1" == start && -e "${IA_DIR}/run.nginx" ]] || svc nginx "$1"; }
        xrayDaemonPid() { cat "${IA_DIR}/run.xray" 2>/dev/null; }
        singBoxDaemonPid() { cat "${IA_DIR}/run.singbox" 2>/dev/null; }
        xrayDaemonRunning() { [[ -e "${IA_DIR}/run.xray" ]]; }
        singBoxDaemonRunning() { [[ -e "${IA_DIR}/run.singbox" ]]; }
        pgrep() { [[ -e "${IA_DIR}/run.nginx" ]] && echo 42; return 0; }
        "$0"' "$1" >/dev/null 2>&1
    echo "$(paste -sd' ' - <"${IA_DIR}/log" 2>/dev/null)|$(cd "${IA_DIR}" && ls run.* 2>/dev/null | sed 's/^run\.//' | paste -sd' ' -)|$([[ -e "${IA_DIR}/root/backup/.install-guard" ]] && echo snap-left || echo snap-gone)"
}
assert_equals "snapshot restore|nginx singbox xray|snap-gone" "$(run_ia xrayCoreInstall installTools "xray singbox nginx")" \
    "装机守卫（头一步就退出）：配置没动过、还在跑的服务一个都不重启"
assert_equals "snapshot xray-stop restore xray-start|nginx xray|snap-gone" "$(run_ia xrayCoreInstall installTLS "xray nginx")" \
    "装机守卫（Xray，证书没签下来）：被流程停掉的 Xray 拉回来，没停过的 nginx 不碰"
assert_equals "snapshot xray-stop nginx-stop restore xray-start nginx-start|nginx xray|snap-gone" "$(run_ia xrayCoreInstall initXrayConfig "xray nginx")" \
    "装机守卫（Xray，新配置写到一半）：配置换回快照，再把起步时在跑的拉回来"
assert_equals "snapshot xray-stop nginx-stop cleanUp-singBoxProtocolsDel restore xray-start nginx-start|nginx singbox xray|snap-gone" \
    "$(run_ia xrayCoreInstall reloadCore "xray singbox nginx")" "装机守卫（Xray，新内核起不来）：同样换回、拉回；配置没动过的旁挂 sing-box 不碰"
assert_equals "snapshot xray-stop nginx-stop cleanUp-singBoxProtocolsDel xray-start nginx-start-failed xray-stop restore xray-start nginx-start-failed|xray|snap-gone" \
    "$(run_ia xrayCoreInstall nginx-start "xray nginx")" "装机守卫（新内核起来了、nginx 起不来）：用新配置起来的 Xray 先停，换回配置再按旧的起"
assert_equals "snapshot xray-stop nginx-stop cleanUp-singBoxProtocolsDel xray-start nginx-start|nginx xray|snap-gone" "$(run_ia xrayCoreInstall "" "xray nginx")" \
    "装机正常走完（Xray）：不恢复，快照删掉"
assert_equals "snapshot xray-stop nginx-stop cleanUp-singBoxProtocolsDel xray-start nginx-start keepOrRemove|nginx singbox xray|snap-gone" \
    "$(IA_SWAPPED=1 run_ia xrayCoreInstall "" "xray singbox nginx")" "装机正常走完（换掉了旁挂的 6、没有别的片段）：sing-box 留不留等内核与 nginx 都起来、守卫撤了才定"
assert_equals "snapshot xray-stop nginx-stop singbox-start-failed restore xray-start nginx-start|nginx xray|snap-gone" \
    "$(run_ia singBoxInstall singbox-start "xray nginx")" "装机守卫（从 Xray 换到 sing-box、sing-box 起不来）：配置换回，Xray 与 nginx 拉回，不去删 Xray"
assert_equals "snapshot xray-stop nginx-stop singbox-start nginx-start cleanUp-xrayDel|nginx singbox|snap-gone" "$(run_ia singBoxInstall "" "xray nginx")" \
    "装机正常走完（从 Xray 换到 sing-box）：sing-box 与 nginx 都起来了才删 Xray"
assert_equals "snapshot restore|singbox|snap-gone" "$(IA_NOXRAY=1 run_ia installSingBoxRealityOnly initSingBoxConfig "singbox")" \
    "装机守卫（一键 Reality 的 sing-box 分支，片段写到一半）：这条流程也在守卫里，配置换回、原来的 sing-box 继续跑"
assert_equals "snapshot singbox-start cleanUp-xrayDel|nginx singbox|snap-gone" "$(IA_NOXRAY=1 run_ia installSingBoxRealityOnly "" "singbox nginx")" \
    "一键 Reality（sing-box）：起步时在跑的 nginx 装完仍在跑"
assert_equals "snapshot nginx-stop restore nginx-start|nginx xray|snap-gone" "$(run_ia installXrayRealityOnly installXray "xray nginx")" \
    "装机守卫（一键 Reality 的 Xray 分支，下载失败）：先前停掉的 nginx 拉回来，没动过的 Xray 不碰"
assert_equals "snapshot nginx-stop cleanUp-singBoxProtocolsDel xray-start nginx-start|nginx xray|snap-gone" "$(run_ia installXrayRealityOnly "" "nginx")" \
    "一键 Reality（Xray）：起步时在跑的 nginx 装完仍在跑"
assert_equals "||snap-gone|gone" "$(IA_FRESH=1 IA_NOXRAY=1 run_ia xrayCoreInstall initXrayConfig "")|$([[ -e "${IA_DIR}/root/xray/xray" ]] && echo left || echo gone)" \
    "装机守卫（全新机器装到一半）：没有快照可换回，把这次才装上的内核拿掉，什么服务都不起"
assert_equals "snapshot|nginx xray|snap-gone" "$(IA_SNAP_RC=1 run_ia xrayCoreInstall "" "xray nginx")" \
    "装机守卫（有配置却取不成快照）：不开工，一步都没走、服务照旧"

# 真文件上走一遍：改过的换回、新增的拿掉、起步时没有的目录与内核删掉；撤了守卫就不再恢复；恢复不成时快照留着
IG_FN=$(sed -n '/^installAbortArm() {/,/^}/p;/^installAbortDisarm() {/,/^}/p;/^installAbortRestore() {/,/^}/p;/^backupConfigSnapshot() {/,/^}/p;/^restoreConfigSnapshot() {/,/^}/p' install.sh)
IG_FN+=$'\n'"${IG_RECOVERY_FNS}"
IG_ROOT="${MOCK_ROOT}/guard.root"
# ig_reset → 一台装着 Xray（一个入站、一张证书）、没有 sing-box 的机器；ig_sum → 配置与证书的指纹
ig_reset() {
    rm -rf "${IG_ROOT}" && mkdir -p "${IG_ROOT}/xray/conf" "${IG_ROOT}/tls"
    : >"${IG_ROOT}/xray/xray"
    echo '{"inbounds":[{"port":443}]}' >"${IG_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json"
    echo "cert a" >"${IG_ROOT}/tls/a.crt"
}
ig_sum() { (cd "${IG_ROOT}" && find xray/conf tls sing-box -type f -exec sha256sum {} + 2>/dev/null | LC_ALL=C sort | sha256sum | cut -c1-16); }
# run_ig CODE → 在私有安装根上登记、执行、退出。PID 写在文件里，两个服务管理器都指向夹具。
run_ig() {
    env PROXY_AGENT_DIR="${IG_ROOT}" IG_FN="${IG_FN}" IG_FILES_FN="${IG_FILES_FN}" V2RAY_LANG=zh_CN bash -c '
        source lib/i18n.sh; source lib/constants.sh; source lib/utils.sh
        eval "${IG_FN}"
        eval "${IG_FILES_FN/installAbortCoreFiles/igCoreFiles}"
        installAbortCoreFiles() { igCoreFiles "$1" "${PROXY_AGENT_DIR}/etc"; }
        nginxConfigPath="${PROXY_AGENT_DIR}/nginx/"
        xrayDaemonPid() { cat "${PROXY_AGENT_DIR}/xray.pid" 2>/dev/null; }
        singBoxDaemonPid() { cat "${PROXY_AGENT_DIR}/singbox.pid" 2>/dev/null; }
        xrayDaemonRunning() { [[ -n $(xrayDaemonPid) ]]; }; singBoxDaemonRunning() { [[ -n $(singBoxDaemonPid) ]]; }
        nginxPids() { cat "${PROXY_AGENT_DIR}/nginx.pid" 2>/dev/null; }
        ig_service() {
            echo "$1 $2" >>"${PROXY_AGENT_DIR}/calls"
            if [[ "$2" == stop ]]; then rm -f "${PROXY_AGENT_DIR}/$1.pid"; else echo 99 >"${PROXY_AGENT_DIR}/$1.pid"; fi
        }
        handleXray() { ig_service xray "$1"; }; handleSingBox() { ig_service singbox "$1"; }; handleNginx() { ig_service nginx "$1"; }
        systemctl() { echo "$*" >>"${PROXY_AGENT_DIR}/units.log"; }
        rc-update() { echo "$*" >>"${PROXY_AGENT_DIR}/units.log"; }
        singBoxAutostart() { echo "sing-box $*" >>"${PROXY_AGENT_DIR}/units.log"; }
        cleanUp() { echo "cleanUp $*"; }
        command() { if [[ "$1" == -v && "$2" == nginx ]]; then return 1; fi; builtin command "$@"; }
        installAbortArm
        eval "$1"' _ "$1" 2>&1
}
IG_HALF='echo "{\"inbounds\":[{\"port\":8443}]}" >"${XRAY_CONF_DIR}/07_VLESS_vision_reality_inbounds.json"; : >"${XRAY_CONF_DIR}/12_VLESS_XHTTP_inbounds.json"
    echo "cert b" >"${TLS_DIR}/b.crt"; mkdir -p "${SINGBOX_FRAGMENT_DIR}"; : >"${SINGBOX_FRAGMENT_DIR}/07_VLESS_vision_reality_inbounds.json"; : >"${SINGBOX_BIN}"'
ig_reset
_sum=$(ig_sum)
_out=$(run_ig "${IG_HALF}; exit 1")
assert_equals "${_sum}|gone gone gone" "$(ig_sum)|$(for _p in sing-box/conf sing-box/sing-box backup/.install-guard; do [[ -e "${IG_ROOT}/${_p}" ]] && echo left || echo gone; done | paste -sd' ' -)" \
    "装机守卫（真文件，装到一半退出）：改过的入站与证书换回、新增的拿掉，起步时没有的 sing-box 配置与二进制删掉，快照用完就删"
assert_contains "${_out}" "安装没有完成" "装机守卫：退出时说明安装没完成、正在放回"
assert_equals "" "$(grep -c 'cleanUp xrayDel' <<<"${_out}" | sed 's/^0$//')" "装机守卫（真文件）：起步时就装着的 Xray 不删"
ig_reset
run_ig "${IG_HALF}; installAbortDisarm; exit 1" >/dev/null
assert_equals "8443|left|gone" "$(jq -r '.inbounds[0].port' "${IG_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json")|$([[ -e "${IG_ROOT}/sing-box/sing-box" ]] && echo left || echo gone)|$([[ -e "${IG_ROOT}/backup/.install-guard" ]] && echo left || echo gone)" \
    "装机守卫（真文件，守卫撤了之后退出）：新配置留着，不再恢复，快照已删"
ig_reset
_out=$(run_ig "${IG_HALF}; cp() { return 1; }; exit 1")
assert_equals "8443|left|left" "$(jq -r '.inbounds[0].port' "${IG_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json")|$([[ -e "${IG_ROOT}/sing-box/sing-box" ]] && echo left || echo gone)|$([[ -e "${IG_ROOT}/backup/.install-guard/xray/conf" ]] && echo left || echo gone)" \
    "装机守卫（真文件，恢复不成）：盘上留着装到一半的样子，这次新建的不删，快照留着"
assert_contains "${_out}" "安装之前的那一份留在 ${IG_ROOT}/backup/.install-guard" "装机守卫（恢复不成）：红字说明，并给出快照的位置"

ig_reset
rm -rf "${IG_ROOT}/xray" "${IG_ROOT}/tls"
run_ig 'mkdir -p "${nginxConfigPath}"
    echo site >"${nginxConfigPath}alone.conf"; echo owner >"${nginxConfigPath}mine.conf"
    echo en >"${PROXY_AGENT_DIR}/lang_pref"; exit 1' >/dev/null
assert_equals owner "$([[ ! -e "${IG_ROOT}/nginx/alone.conf" && ! -e "${IG_ROOT}/lang_pref" ]] && cat "${IG_ROOT}/nginx/mine.conf")" \
    "装机守卫（起步没有快照）：清理新建的语言文件和受管 nginx 片段，保留机主站点"

ig_reset
mkdir -p "${IG_ROOT}/sing-box/conf" "${IG_ROOT}/etc/systemd/system"
echo '{"nodes":[{"tag":"kept"}]}' >"${IG_ROOT}/sing-box/conf/external_node_info.json"
echo 'owner unit' >"${IG_ROOT}/etc/systemd/system/sing-box.service"
run_ig 'exit 1' >/dev/null
assert_equals "kept" "$(jq -r '.nodes[0].tag' "${IG_ROOT}/sing-box/conf/external_node_info.json" 2>/dev/null)" \
    "装机守卫（无 sing-box 二进制）：取消后外部节点清单还在"
assert_equals "owner unit|" "$(cat "${IG_ROOT}/etc/systemd/system/sing-box.service" 2>/dev/null)|$(cat "${IG_ROOT}/units.log" 2>/dev/null)" \
    "装机守卫（已有同名服务）：保留原单元与自启"

ig_reset
rm -f "${IG_ROOT}/xray/xray"
mkdir -p "${IG_ROOT}/sing-box" "${IG_ROOT}/etc/init.d" "${IG_ROOT}/etc/systemd/system"
for _core in xray sing-box; do
    echo keep >"${IG_ROOT}/${_core}/local data"
    ln -s missing "${IG_ROOT}/${_core}/.owner-link"
done
echo original >"${IG_ROOT}/etc/init.d/xray"
run_ig 'for core in xray sing-box; do
        : >"${PROXY_AGENT_DIR}/${core}/${core}"; mkdir "${PROXY_AGENT_DIR}/${core}/.stage"
    done
    : >"${PROXY_AGENT_DIR}/etc/systemd/system/xray.service"
    : >"${PROXY_AGENT_DIR}/etc/init.d/sing-box"
    exit 1' >/dev/null
for _core in xray sing-box; do
    assert_equals "keep" "$([[ -L "${IG_ROOT}/${_core}/.owner-link" && ! -e "${IG_ROOT}/${_core}/${_core}" && ! -e "${IG_ROOT}/${_core}/.stage" ]] && cat "${IG_ROOT}/${_core}/local data")" \
        "装机守卫（${_core} 顶层目录）：旧文件和链接留下，新二进制和暂存目录拿掉"
done
assert_equals "original" "$([[ ! -e "${IG_ROOT}/etc/systemd/system/xray.service" && ! -e "${IG_ROOT}/etc/init.d/sing-box" ]] && cat "${IG_ROOT}/etc/init.d/xray")" \
    "装机守卫（新建单元）：按路径清理，另一种服务管理器的旧单元保留"

ig_reset
mkdir -p "${IG_ROOT}/nginx" "${IG_ROOT}/sing-box/conf/config" "${IG_ROOT}/carpool"
: >"${IG_ROOT}/sing-box/sing-box"
echo en >"${IG_ROOT}/lang_pref"
echo site >"${IG_ROOT}/nginx/alone.conf"
for _p in sing-box/conf/box.log sing-box/conf/cache.db carpool/state.json; do echo old >"${IG_ROOT}/${_p}"; done
ig_inodes() { (cd "${IG_ROOT}" && ls -di "$@" | awk '{print $1}'); }
_igKept=(xray/conf sing-box/conf tls lang_pref nginx/alone.conf carpool sing-box/conf/box.log sing-box/conf/cache.db carpool/state.json)
_igStamp=$(ig_inodes "${_igKept[@]}")
touch -t 201901010000 "${IG_ROOT}/stamp" "${IG_ROOT}"/xray/conf/*.json
run_ig 'for p in sing-box/conf/box.log sing-box/conf/cache.db carpool/state.json; do echo live >>"${PROXY_AGENT_DIR}/${p}"; done
    : >"${CARPOOL_LOCK_FILE}"; exit 1' >/dev/null
assert_equals "${_igStamp}" "$([[ ! "${IG_ROOT}/xray/conf/07_VLESS_vision_reality_inbounds.json" -nt "${IG_ROOT}/stamp" ]] && ig_inodes "${_igKept[@]}")" \
    "装机守卫（只写了运行时文件）：保留原 inode 与配置修改时间"
assert_equals "live live live" "$([[ -f "${IG_ROOT}/carpool/.lock" ]] && for _p in sing-box/conf/box.log sing-box/conf/cache.db carpool/state.json; do tail -1 "${IG_ROOT}/${_p}"; done | paste -sd' ' -)" \
    "装机守卫（运行时文件）：保留现场日志、缓存、流量与新建的锁"

ig_reset
mkdir -p "${IG_ROOT}/nginx" "${IG_ROOT}/sing-box/conf/config"
: >"${IG_ROOT}/sing-box/sing-box"
echo original >"${IG_ROOT}/sing-box/conf/config/cache.db"
_igStamp=$(ig_inodes xray/conf tls)
run_ig 'echo changed >"${SINGBOX_FRAGMENT_DIR}/cache.db"; echo new >"${nginxConfigPath}http_redirect.conf"; exit 1' >/dev/null
assert_equals "${_igStamp}|original" "$(ig_inodes xray/conf tls)|$([[ ! -e "${IG_ROOT}/nginx/http_redirect.conf" ]] && cat "${IG_ROOT}/sing-box/conf/config/cache.db")" \
    "装机守卫（部分配置改过）：改动项换回、额外 nginx 文件拿掉，其余目录保留原 inode"

ig_reset
echo key >"${IG_ROOT}/tls/a.key"
chmod 600 "${IG_ROOT}/tls/a.key"
chmod 664 "${IG_ROOT}"/xray/conf/*.json
_igStamp=$(ig_inodes xray/conf)
run_ig 'chmod 644 "${TLS_DIR}/a.key"; exit 1' >/dev/null
assert_equals "${_igStamp}|-rw-------|-rw-rw-r--" "$(ig_inodes xray/conf)|$(LC_ALL=C ls -ld "${IG_ROOT}/tls/a.key" | cut -c1-10)|$(LC_ALL=C ls -ld "${IG_ROOT}"/xray/conf/*.json | cut -c1-10)" \
    "装机守卫（只有私钥权限改过）：恢复私钥权限，保留原 Xray 目录和组写权限"

ig_reset
mkdir -p "${IG_ROOT}/sing-box/conf/config"
: >"${IG_ROOT}/sing-box/sing-box"
echo '{' >"${IG_ROOT}/sing-box/conf/config/bad.json"
echo '{"uuid":"original"}' >"${IG_ROOT}/sing-box/conf/config/account.json"
echo 61 >"${IG_ROOT}/singbox.pid"
run_ig 'echo "{\"uuid\":\"new\"}" >"${SINGBOX_FRAGMENT_DIR}/account.json"; exit 1' >/dev/null
assert_equals "61|original|" "$(cat "${IG_ROOT}/singbox.pid" 2>/dev/null)|$(jq -r .uuid "${IG_ROOT}/sing-box/conf/config/account.json")|$(cat "${IG_ROOT}/calls" 2>/dev/null)" \
    "装机守卫（坏片段重装失败）：放回旧账号，原 PID 一直在跑"

ig_reset
echo 60 >"${IG_ROOT}/xray.pid"
run_ig 'echo 72 >"${PROXY_AGENT_DIR}/xray.pid"; echo 73 >"${PROXY_AGENT_DIR}/singbox.pid"; exit 1' >/dev/null
assert_equals "99|xray stop singbox stop xray start" "$([[ ! -e "${IG_ROOT}/singbox.pid" ]] && cat "${IG_ROOT}/xray.pid")|$(paste -sd' ' - <"${IG_ROOT}/calls")" \
    "装机守卫（配置相同、PID 已换）：停掉替代和新增进程，只拉回原来在跑的内核"

ig_reset
(run_ig 'echo 73 >"${PROXY_AGENT_DIR}/nginx.pid"; echo partial >"${TLS_DIR}/a.crt"
    handleNginx() { cat "${TLS_DIR}/a.crt" >"${PROXY_AGENT_DIR}/seen"; ig_service nginx "$1"; }
    kill -TERM "${BASHPID}"') >/dev/null 2>&1
_rc=$?
assert_equals "143|partial|cert a|nginx stop" \
    "${_rc}|$(cat "${IG_ROOT}/seen")|$(cat "${IG_ROOT}/tls/a.crt")|$(cat "${IG_ROOT}/calls")" \
    "装机守卫（TERM）：仅本次启动的 nginx 停下时仍是新证书，随后还原旧证书"
for _rc in 1 0; do
    ig_reset
    run_ig "stopRc=${_rc};"'
        echo 73 >"${PROXY_AGENT_DIR}/nginx.pid"; echo partial >"${TLS_DIR}/a.crt"
        handleNginx() { return "${stopRc}"; }
        exitGuardPop installAbortRestore; installAbortRestore' >/dev/null
    _result=$?
    assert_equals "1|73|partial|cert a" \
        "${_result}|$(cat "${IG_ROOT}/nginx.pid")|$(cat "${IG_ROOT}/tls/a.crt")|$(cat "${IG_ROOT}/backup/.install-guard/tls/a.crt" 2>/dev/null)" \
        "装机守卫（nginx stop 返回 ${_rc}、进程仍在）：恢复失败，保留现场和快照"
done
ig_reset
for _svc in xray singbox nginx; do echo 60 >"${IG_ROOT}/${_svc}.pid"; done
run_ig 'rm -f "${PROXY_AGENT_DIR}"/*.pid; echo partial >"${TLS_DIR}/a.crt"
    installAbortCoreFiles() { return 1; }
    exitGuardPop installAbortRestore; installAbortRestore' >/dev/null
_rc=$?
assert_equals "1|cert a|xray start singbox start nginx start|kept" \
    "${_rc}|$(cat "${IG_ROOT}/tls/a.crt")|$(paste -sd' ' "${IG_ROOT}/calls" 2>/dev/null)|$([[ -d "${IG_ROOT}/backup/.install-guard" ]] && echo kept)" \
    "装机守卫（清理失败）：保留快照，旧配置上三个服务都拉回，仍返回失败"
ig_reset
for _svc in xray singbox nginx; do echo 60 >"${IG_ROOT}/${_svc}.pid"; done
run_ig 'rm -f "${PROXY_AGENT_DIR}"/*.pid
    handleXray() { exit 1; }; exitGuardPop installAbortRestore; installAbortRestore' >/dev/null
_rc=$?
assert_equals "1|singbox start nginx start" "${_rc}|$(paste -sd' ' "${IG_ROOT}/calls")" \
    "装机守卫（Xray 拉不回）：仍启动原有的 sing-box 和 nginx"

ig_reset
for _svc in xray singbox nginx; do echo 60 >"${IG_ROOT}/${_svc}.pid"; done
_out=$(run_ig 'rm -f "${PROXY_AGENT_DIR}"/*.pid; echo changed >>"${TLS_DIR}/a.crt"; cp() { return 1; }; exit 1')
assert_equals "kept|" "$([[ -d "${IG_ROOT}/backup/.install-guard/tls" && "${_out}" == *"${IG_ROOT}/backup/.install-guard"* ]] && echo kept)|$(cat "${IG_ROOT}/calls" 2>/dev/null)" \
    "装机守卫（恢复失败）：留下快照并报告路径，两个内核和 nginx 都不起"

ig_reset
mkdir -p "${IG_ROOT}/nginx"
echo site >"${IG_ROOT}/nginx/alone.conf"
_out=$(run_ig '(installAbortArm; exit 1)
    mkdir -p "${SINGBOX_DIR}"; : >"${SINGBOX_BIN}"
    echo 74 >"${PROXY_AGENT_DIR}/xray.pid"; exit 1')
assert_equals "site|74|" "$([[ -f "${IG_ROOT}/sing-box/sing-box" ]] && cat "${IG_ROOT}/nginx/alone.conf" 2>/dev/null)|$(cat "${IG_ROOT}/xray.pid" 2>/dev/null)|$(cat "${IG_ROOT}/calls" 2>/dev/null)" \
    "装机守卫（两个会话先后取消）：后退出的保留现场文件与进程"
assert_contains "${_out}" "找不到安装前的快照 ${IG_ROOT}/backup/.install-guard" \
    "装机守卫（快照已被另一个会话用掉）：报出缺失的快照路径"

ig_reset
mkfifo "${IG_ROOT}/pipe"
: <"${IG_ROOT}/pipe" &
_igReader=$!
exec {_igFd}>"${IG_ROOT}/pipe"
wait "${_igReader}"
run_ig 'echo changed >"${TLS_DIR}/a.crt"; exit 7' >&"${_igFd}"
_igRc=$?
exec {_igFd}>&-
assert_equals "7|cert a" "${_igRc}|$([[ ! -e "${IG_ROOT}/backup/.install-guard" ]] && cat "${IG_ROOT}/tls/a.crt")" \
    "退出守卫（管道读端已关）：退出时仍放回文件、用完快照，退出码保留"

ig_reset
: >"${IG_ROOT}/host-rm"
(
    export IG_HOST_RM="${IG_ROOT}/host-rm"
    rm() {
        local path
        for path in "$@"; do
            case "${path}" in /etc/systemd/system/*|/etc/init.d/*) echo "${path}" >>"${IG_HOST_RM}"; return 1 ;; esac
        done
        command rm "$@"
    }
    export -f rm
    run_ia xrayCoreInstall installTools "" >/dev/null
    run_ig 'mkdir -p "${PROXY_AGENT_DIR}/etc/systemd/system"; : >"${PROXY_AGENT_DIR}/etc/systemd/system/sing-box.service"; exit 1' >/dev/null
)
assert_equals "" "$(cat "${IG_ROOT}/host-rm")" "装机守卫夹具：run_ia 与 run_ig 均不向宿主删除服务文件"
rm -rf "${IG_ROOT}" "${IA_DIR}"

# 换到 sing-box：Xray 只停不删、80 跳转在 nginx 再起来之前拿掉；sing-box 起不来就退出，交给装机守卫
STO_FN=$(sed -n '/^singBoxTakeOver() {/,/^}/p' install.sh)
# run_sto XRAY_BIN → 打印 singBoxTakeOver 的调用序列与 80 跳转还在不在
run_sto() {
    mkdir -p "${MOCK_ROOT}/sto" && : >"${MOCK_ROOT}/sto/http_redirect.conf"
    env STO_FN="${STO_FN}" XRAY_BIN="$1" nginxConfigPath="${MOCK_ROOT}/sto/" bash -c '
        eval "${STO_FN}"
        handleXray() { echo "xray-$1"; }; handleSingBox() { echo "singbox-$1 redirect=$([[ -e "${nginxConfigPath}http_redirect.conf" ]] && echo left || echo gone)"; }
        cleanUp() { echo "cleanUp-$1"; }
        singBoxTakeOver' 2>&1 | paste -sd' ' -
}
: >"${MOCK_ROOT}/sto-xray-bin"
assert_equals "xray-stop singbox-start redirect=gone" "$(run_sto "${MOCK_ROOT}/sto-xray-bin")" "换到 sing-box：先停 Xray 再起 sing-box，这时不删 Xray；80 跳转已拿掉"
assert_equals "singbox-start redirect=gone" "$(run_sto "${MOCK_ROOT}/no-such-xray")" "本机没有 Xray：直接起 sing-box"
rm -rf "${MOCK_ROOT}/sto" "${MOCK_ROOT}/sto-xray-bin"
# 删 Xray 只许在守卫撤掉之后（收尾里）：别处直接删，新内核起不来时旧内核已经没了
assert_equals "installSettle" "$(awk '/^[a-zA-Z0-9_]+\(\) \{$/ { fn = $1; sub(/\(\)$/, "", fn) } /^[^#]*cleanUp xrayDel/ { print fn }' install.sh | sort -u | paste -sd' ' -)" \
    "静态守门：cleanUp xrayDel 只在装机收尾里调"
assert_equals "installAbortDisarm cleanUp-xrayDel" "$(sed -n '/^installSettle() {/,/^}/p' install.sh | grep -oE '^ *(installAbortDisarm|cleanUp xrayDel)' | sed 's/^ *//; s/cleanUp xrayDel/cleanUp-xrayDel/' | paste -sd' ' -)" \
    "静态守门：收尾里先撤守卫、后删 Xray"
for _fn in customSingBoxInstall installSingBoxRealityOnly singBoxInstall customXrayInstall installXrayRealityOnly xrayCoreInstall; do
    assert_equals "1 1 0" "$(sed -n "/^${_fn}() {/,/^}/p" install.sh | grep -c '^ *installAbortArm$') $(sed -n "/^${_fn}() {/,/^}/p" install.sh | grep -cE '^ *installSettle (xray|singbox) [0-9]+$') $(sed -n "/^${_fn}() {/,/^}/p" install.sh | grep -cE '^ *(installAbortDisarm|singBoxTakeOver|reloadCore|handleSingBox start|handleXray start|checkGFWStatue|showAccounts)')" \
        "静态守门：${_fn} 开工时登记守卫、写完配置交给共同的收尾，自己不起内核、不撤守卫"
done

# --- 只装 Reality 的安装（菜单 19、菜单 2 只选 7）不起 nginx，但开着订阅时收尾得把它起来 ---
RS_FN=$(sed -n '/^nginxPids() {/,/^}/p;/^handleNginx() {/,/^}/p;/^realityLocalDestInUse() {/,/^}/p;/^nginxConfigRequired() {/,/^}/p;/^installSettle() {/,/^}/p;/^refreshSubscribeAfterInstall() {/,/^}/p' install.sh)
RS_FN+=$'\n'"$(sed -n '/^readInstallType() {/,/^}/p' install.sh)"
RS_DIR="${MOCK_ROOT}/refreshsub"
# run_rs SELECTION CALL → 桩掉 systemctl 与订阅重建的各步，SELECTION 是本次安装选的协议；打印 systemctl 调用
run_rs() {
    rm -rf "${RS_DIR}" && mkdir -p "${RS_DIR}/nginx"
    printf '%s\n' 'server {' '    listen 50930;' >"${RS_DIR}/nginx/subscribe.conf"
    env RS_FN="${RS_FN}" RS_DIR="${RS_DIR}" PROXY_AGENT_DIR="${RS_DIR}" SEL="$1" bash -c '
        eval "${RS_FN}"
        for f in ensureAlpineProcps labelNginxPorts echoContent subscribeConfPort readInstallProtocolType readConfigHostPathUUID \
            renderSubscribeConf carpoolEnsureNginxLocation bootStartup carpoolRefreshSubscribe settlePortRules sleep nginx; do eval "$f() { :; }"; done
        subscribeConfPort() { echo 50930; }
        subscribeIsMerged() { return 1; }
        systemctl() { echo "systemctl $*"; [[ "$1" == start ]] && : >"${RS_DIR}/up"; return 0; }
        pgrep() { [[ -f "${RS_DIR}/up" ]] && echo 42; return 0; }
        nginxConfigPath="${RS_DIR}/nginx/" release=debian selectCustomInstallType="${SEL}"
        '"$2" 2>&1 | paste -sd'|' -
}
assert_equals "systemctl start nginx" "$(run_rs ",7," refreshSubscribeAfterInstall)" \
    "只装 Reality 后开着订阅：收尾照样把 nginx 起来（不起订阅就一直连不上，到重启才好）"
assert_equals "" "$(run_rs ",7," 'handleNginx start')" "只装 Reality 的安装流程里，不带 force 的 handleNginx start 照旧不起 nginx"
assert_equals "systemctl start nginx" "$(run_rs ",0,7," 'handleNginx start')" "带 TLS 协议的安装照常起 nginx"
# 没装订阅时收尾只看一件事：有没有 Reality 入站把握手转给本机 nginx（回环上的 31305）。有就得把流程开头停掉的 nginx 起来，
# 不然装完显示成功、7 / 12 每次握手都没处转。RS_NOSUB 接在调用前面：订阅没装，两个内核的配置目录建好
RS_NOSUB='source lib/constants.sh; subscribeConfPort() { :; }; mkdir -p "${XRAY_CONF_DIR}" "${SINGBOX_FRAGMENT_DIR}"
    rs_x7() { jq -n --arg t "$1" "{inbounds:[{port:443},{streamSettings:{realitySettings:{target:\$t}}}]}" >"${XRAY_CONF_DIR}/07_VLESS_vision_reality_inbounds.json"; }
    rs_s7() { jq -n --arg h "$1" --argjson p "$2" "{inbounds:[{type:\"vless\",tls:{enabled:true,reality:{handshake:{server:\$h,server_port:\$p}}}}]}" >"${SINGBOX_FRAGMENT_DIR}/07_VLESS_vision_reality_inbounds.json"; }
    '
assert_equals "systemctl start nginx" "$(run_rs ",7," "${RS_NOSUB}"'rs_x7 127.0.0.1:31305; refreshSubscribeAfterInstall')" \
    "只装 Reality、没装订阅、目标是本机域名（Xray）：收尾把 nginx 起来"
assert_equals "systemctl start nginx" "$(run_rs ",7," "${RS_NOSUB}"'rs_s7 127.0.0.1 31305; refreshSubscribeAfterInstall')" \
    "只装 Reality、没装订阅、目标是本机域名（sing-box）：收尾把 nginx 起来"
assert_equals "" "$(run_rs ",7," "${RS_NOSUB}"'rs_x7 dl.google.com:443; rs_s7 dl.google.com 443; refreshSubscribeAfterInstall')" \
    "只装 Reality、没装订阅、目标是外站：照旧不起 nginx"
assert_equals "" "$(run_rs ",7," "${RS_NOSUB}"'rs_x7 127.0.0.1:443; rs_s7 127.0.0.1 443; refreshSubscribeAfterInstall')" \
    "目标在回环上但不是 reality_dest.conf 的端口：不算本机伪装站，不起 nginx"
assert_equals "" "$(run_rs ",7," "${RS_NOSUB}"'rs_x7 127.0.0.1:31305; : >"${RS_DIR}/up"; refreshSubscribeAfterInstall')" \
    "目标是本机域名而 nginx 已经在跑：不重复起"
assert_equals "" "$(run_rs ",7," "${RS_NOSUB}"'echo "not json" >"${XRAY_CONF_DIR}/07_VLESS_vision_reality_inbounds.json"; refreshSubscribeAfterInstall')" \
    "入站文件读不懂：当没有，不起 nginx"
RS_INSTALL='source lib/utils.sh
    rm -f "${nginxConfigPath}subscribe.conf"
    mkdir -p "${SUBSCRIBE_LOCAL_DIR}"
    : >"${SUBSCRIBE_BUILT_VERSION_FILE}"
    for f in singBoxTakeOver reloadCore checkGFWStatue showAccounts; do eval "$f() { :; }"; done
    anyProtocolRequiresTLS() { return 1; }
    undoInstall() { echo restored; }
    installAbortDisarm() { exitGuardPop undoInstall; echo accepted; }
    cleanUp() { echo removed; }
    failStart() { if [[ "$1" == start ]]; then exit 1; fi; }
    '
assert_equals 'restored|rc=1' "$(run_rs ",7," "${RS_NOSUB}${RS_INSTALL}"'rs_s7 127.0.0.1 31305
    (exitGuardPush undoInstall; handleNginx() { failStart "$@"; }; installSettle singbox 1); echo rc=$?')" \
    "装机收尾（本机 Reality）：nginx 起不来时回到守卫，保留原内核"
assert_equals 'new.test|restored|rc=1' "$(run_rs ",7," "${RS_NOSUB}${RS_INSTALL}"'
    : >"${XRAY_BIN}"; : >"${XRAY_CONF_DIR}/02_VLESS_TCP_inbounds.json"
    echo "listen 50930;" >"${nginxConfigPath}subscribe.conf"; subscribeConfPort() { echo 50930; }
    readConfigHostPathUUID() { if [[ "$coreKind" == 2 ]]; then currentHost=new.test; else currentHost=old.test; fi; }
    renderSubscribeConf() { echo "$2" >"${nginxConfigPath}subscribe.conf"; }
    (exitGuardPush undoInstall; handleNginx() { if [[ "$1" == start ]]; then cat "${nginxConfigPath}subscribe.conf"; exit 1; fi; }
        installSettle singbox 1); echo rc=$?')" \
    "装机收尾（换核换域名）：先按新内核重写订阅，nginx 启动失败时保留旧内核"
_out=$(run_rs ",7," 'source lib/constants.sh
    mkdir -p "${XRAY_CONF_DIR}" "${SINGBOX_FRAGMENT_DIR}"
    touch "${XRAY_BIN}" "${XRAY_CONF_DIR}/02_VLESS_TCP_inbounds.json" "${SINGBOX_BIN}" "${SINGBOX_MERGED_CONFIG}"
    renderSubscribeConf() { echo "${coreKind} ${ctlPath#"${RS_DIR}"/} ${configPath#"${RS_DIR}"/} ${singBoxConfigPath#"${RS_DIR}"/}"; }
    refreshSubscribeAfterInstall xray; refreshSubscribeAfterInstall singbox
    rm "${SINGBOX_MERGED_CONFIG}"; refreshSubscribeAfterInstall singbox')
_boxPaths='2 sing-box/sing-box sing-box/conf/config/ sing-box/conf/config/'
assert_equals "1 xray/xray xray/conf/ |${_boxPaths}|${_boxPaths}" "${_out}" \
    "订阅刷新（双核同在）：自动识别 Xray，换到 sing-box 时四个值都取新核，合并文件尚未生成也一样"
assert_equals 'accepted|removed|rebuilt' "$(run_rs ",7," "${RS_NOSUB}${RS_INSTALL}"'
    echo "# merged old.test" >"${nginxConfigPath}subscribe.conf"; subscribeIsMerged() { return 0; }
    subscribeSettleMerged() { echo "# merged new.test" >"${nginxConfigPath}subscribe.conf"; }
    installAbortDisarm() { [[ -f "${RS_DIR}/up" ]] && echo accepted; }
    cleanUp() { : >"${RS_DIR}/removed"; echo removed; }
    handleNginx() { if [[ "$*" == "start force" && "$(cat "${nginxConfigPath}subscribe.conf")" == "# merged new.test" ]]; then : >"${RS_DIR}/up"; fi; }
    carpoolRefreshSubscribe() { [[ -f "${RS_DIR}/removed" ]] && echo rebuilt; }
    installSettle singbox 1')" "装机收尾（并口订阅）：新站点能服务才删旧内核，随后重建订阅"
assert_equals 'accepted|removed' "$(run_rs ",7," "${RS_NOSUB}${RS_INSTALL}"'
    : >"${XRAY_BIN}"; : >"${XRAY_CONF_DIR}/02_VLESS_TCP_inbounds.json"; rs_x7 127.0.0.1:31305
    rs_s7 outside.test 443; installSettle singbox 1')" \
    "装机收尾（换到外站 Reality）：待删除的 Xray 回落与本机目标都不要求启动 nginx"
assert_equals up "$(run_rs ",14," "${RS_NOSUB}${RS_INSTALL}"'installAbortNginxPids=42
    installSettle singbox 1 >/dev/null; [[ -e "${RS_DIR}/up" ]] && echo up || echo down')" \
    "无证书协议（14）：装机前运行的独立 nginx 站点恢复服务"
assert_equals 'stale' "$(run_rs ",7," "${RS_NOSUB}${RS_INSTALL}"'
    reloadCore() { if [[ -f "${SUBSCRIBE_BUILT_VERSION_FILE}" ]]; then echo built; else echo stale; fi; exit 1; }
    installSettle xray 1')" "订阅标记（装机）：交接内核之前已经撤掉"
assert_equals 'no yes yes yes yes no' "$(run_rs ",7," "${RS_NOSUB}"'
    rm -f "${nginxConfigPath}subscribe.conf"; rs_x7 outside.test:443; : >"${nginxConfigPath}reality_dest.conf"
    needed() { if nginxConfigRequired; then echo yes; else echo no; fi; }
    needed; : >"${XRAY_CONF_DIR}/02_VLESS_TCP_inbounds.json"; needed; rm "${XRAY_CONF_DIR}/02_VLESS_TCP_inbounds.json"
    : >"${SINGBOX_FRAGMENT_DIR}/11_VMess_HTTPUpgrade_inbounds.json"; needed; rm "${SINGBOX_FRAGMENT_DIR}/11_VMess_HTTPUpgrade_inbounds.json"
    echo "listen 50930;" >"${nginxConfigPath}subscribe.conf"; needed
    echo "# merged site.test" >"${nginxConfigPath}subscribe.conf"; needed; rm "${nginxConfigPath}subscribe.conf"
    touch "${SINGBOX_FRAGMENT_DIR}/06_hysteria2_inbounds.json" "${SINGBOX_FRAGMENT_DIR}/09_tuic_inbounds.json"; needed' | tr '|' ' ')" \
    "nginx 依赖：外站目标、0 回落、11、独立与并口订阅、仅旁挂 6/9"
rm -rf "${RS_DIR}"

# 菜单 5 的两种内核共用一次 nginx 装载。用文件记进程实际装入的配置和防火墙规则。
RE_FN=$(sed -n '/^manageReality() {/,/^}/p;/^realityLocalDestInUse() {/,/^}/p;/^nginxConfigRequired() {/,/^}/p;/^carpoolReloadNginx() {/,/^}/p;/^releaseDroppedPorts() {/,/^}/p' install.sh)
run_reality_edit() {
    local root="${MOCK_ROOT}/reality-edit" rc
    rm -rf "${root}" && mkdir -p "${root}/nginx"
    env PROXY_AGENT_DIR="${root}" RE_FN="${RE_FN}" bash -c '
        source lib/constants.sh; source lib/utils.sh; source lib/json-utils.sh
        eval "${RE_FN}"
        coreKind=$1 fail=$2 nginxConfigPath="${PROXY_AGENT_DIR}/nginx/"
        dir=${XRAY_CONF_DIR}; other=12_VLESS_XHTTP_inbounds.json
        if [[ "$coreKind" == 2 ]]; then dir=${SINGBOX_FRAGMENT_DIR}; other=08_VLESS_vision_gRPC_inbounds.json; fi
        mkdir -p "${dir}"
        conf="${nginxConfigPath}reality_dest.conf"; first="${dir}/07_VLESS_vision_reality_inbounds.json"
        echo old >"${dir}/${other}"; echo old >"${dir}/reality_key"; echo old >"${conf}"
        jq -n "{inbounds:[{port:443}]}" >"${first}"
        readInstallProtocolType() { currentInstallProtocolType=",7,12,"; }
        for f in readConfigHostPathUUID readCustomPort readSingBoxConfig sidecarReloadGuard settlePortRules readNginxSubscribe showAccounts t; do eval "$f() { :; }"; done
        subscribeIsMerged() { [[ "$fail" == merged ]]; }; echoContent() { [[ "$1" != red ]]; }
        if subscribeIsMerged; then echo "# merged site.test" >"${nginxConfigPath}subscribe.conf"; fi
        subscribeSettleMerged() { echo "listen 9443;" >"${nginxConfigPath}subscribe.conf"; }
        initXrayConfig() {
            jq -n "{inbounds:[{port:8443,streamSettings:{realitySettings:{target:\"127.0.0.1:31305\"}}}]}" >"${first}"
            echo new >"${dir}/${other}"; echo new >"${conf}"; : >"${PROXY_AGENT_DIR}/allow-8443"
            if [[ "$fail" == TERM ]]; then kill -TERM "${BASHPID}"; fi
        }
        initSingBoxConfig() {
            initXrayConfig
            jq -n "{inbounds:[{listen_port:8443,tls:{reality:{handshake:{server:\"127.0.0.1\",server_port:31305}}}}]}" >"${first}"
            echo new >"${dir}/reality_key"
        }
        nginxPids() { [[ "$fail" == start ]] || echo 21; }
        nginx() {
            [[ "$1" != -t || "$fail" != check ]] && [[ "$1" != -s || "$fail" != reload ]] &&
                ! grep -qs "^listen" "${nginxConfigPath}subscribe.conf"
        }
        handleNginx() { if [[ "$*" == "start force" && "$fail" == start ]]; then exit 1; fi; }
        reloadCore() { : >"${PROXY_AGENT_DIR}/reloaded"; }
        proxyPortsInUse() { jq -r ".inbounds[] | (.port // .listen_port | tostring) + \"/tcp\"" "${first}"; }
        listeningPorts() { echo 443; }; removeOwnFirewallRules() { return 1; }
        revokePort() { rm -f "${PROXY_AGENT_DIR}/allow-$1"; }
        manageReality' _ "$1" "$2" >/dev/null
    rc=$?
    local dir="${root}/xray/conf" other=12_VLESS_XHTTP_inbounds.json
    if [[ "$1" == 2 ]]; then dir="${root}/sing-box/conf/config"; other=08_VLESS_vision_gRPC_inbounds.json; fi
    printf '%s|%s|%s|%s|%s|%s|%s\n' "${rc}" "$(jq -r '.inbounds[0] | .port // .listen_port' "${dir}/07_VLESS_vision_reality_inbounds.json")" \
        "$(cat "${dir}/${other}")" "$(cat "${dir}/reality_key")" "$(cat "${root}/nginx/reality_dest.conf")" \
        "$([[ -e "${root}/allow-8443" ]] && echo open || echo closed)" "$([[ -e "${root}/reloaded" ]] && echo reloaded || echo kept)"
}
for _failure in check reload start; do
    assert_equals '1|443|old|old|old|closed|kept' "$(run_reality_edit 1 "${_failure}")" "菜单 5（Xray）：nginx ${_failure} 失败时还原两份入站、站点和端口，保留在跑的内核"
done
assert_equals '1|443|old|old|old|closed|kept' "$(run_reality_edit 2 reload)" "菜单 5（sing-box）：nginx 重读失败时公钥也换回"
assert_equals '143|443|old|old|old|closed|kept' "$(run_reality_edit 1 TERM)" "菜单 5：写入新端口后收到 TERM，撤回端口和配置"
_out=$(run_reality_edit 1 merged)
assert_equals '1|443|old|old|old|closed|kept|# merged site.test' "${_out}|$(cat "${MOCK_ROOT}/reality-edit/nginx/subscribe.conf")" \
    "菜单 5：并口订阅换出的配置装载失败，订阅与 Reality 一起还原"
assert_equals '0|8443|new|old|new|open|reloaded' "$(run_reality_edit 1 ok)" "菜单 5：nginx 接受本机域名后新端口和目标生效"
assert_equals 1 "$(env RE_FN="${RE_FN}" bash -c 'eval "${RE_FN}"; nginxPids() { echo 21; }; nginx() { return 1; }
    handleNginx() { echo start; }; carpoolReloadNginx; echo $?')" "拼车重读：在跑的 nginx 拒绝 reload 时返回失败"

# --- handleNginx start 起不来一律退出；要收尾、要接着走的调用方用子 shell 接住 ---
# checkPortOpen 的 heredoc 里有顶格的 }，按下一个函数名截
NS_FN=$(sed -n '/^nginxPids() {/,/^}/p;/^handleNginx() {/,/^}/p;/^carpoolReloadNginx() {/,/^}/p;/^updateNginxBlog() {/,/^}/p;/^customSingBoxInstall() {/,/^}/p;/^checkPortOpenCleanup() {/,/^}/p' install.sh
    sed -n '/^checkPortOpen() {/,/^initTLSNginxConfig() {/p' install.sh | sed '$d')
assert_equals "7" "$(grep -c '^[a-zA-Z0-9]*() {$' <<<"${NS_FN}")" "nginx 起不来：抽到七个函数原文"
NS_DIR="${MOCK_ROOT}/nginxstart"
# run_ns RELEASE MODE CALL → 桩掉服务管理器与 nginx 进程。MODE：ok 服务起得来 · flap 服务报成功、进程却没了 ·
# dead 都起不来 · manual 只有手动 nginx 起得来 · badconf 配置坏着时起不来、恢复备份后才行
run_ns() {
    rm -rf "${NS_DIR}" && mkdir -p "${NS_DIR}/nginx" "${NS_DIR}/log"
    env NS_FN="${NS_FN}" NS_DIR="${NS_DIR}" NS_MODE="$2" PROXY_AGENT_DIR="${NS_DIR}" release="$1" bash -c '
        source lib/utils.sh
        eval "${NS_FN}"
        for f in ensureAlpineProcps labelNginxPorts sleep handleSingBox handleXray allowPort checkIP checkNginx302 removeNginx302 isValidRedirectUrl; do eval "$f() { :; }"; done
        handleSingBox() {
            [[ "$1" != start ]] || jq -s "{inbounds: [.[].inbounds[]?]}" "${SINGBOX_FRAGMENT_DIR}"/*.json >"${SINGBOX_MERGED_CONFIG}"
        }
        echoContent() { printf "%s\n" "$2"; }
        t() { printf "%s\n" "$1"; }
        curl() { :; }
        nsCanStart() { case "${NS_MODE}" in ok) return 0 ;; badconf) [[ ! -f "${NS_DIR}/bad" ]] ;; *) return 1 ;; esac; }
        systemctl() {
            [[ "$1" == start ]] || return 0
            nsCanStart && { : >"${NS_DIR}/up"; return 0; }
            [[ "${NS_MODE}" == flap ]] && return 0
            printf "%s\n" "Job for nginx.service failed." "See \"systemctl status nginx.service\" and \"journalctl -xe\" for details." >&2
            return 1
        }
        rc-service() {
            [[ "$2" == start ]] || return 0
            nsCanStart && { : >"${NS_DIR}/up"; return 0; }
            [[ "${NS_MODE}" == manual ]] && { echo " * WARNING: nginx has already been started" >&2; return 0; }
            echo " * start-stop-daemon: failed to start" >&2
            return 1
        }
        nginx() {
            [[ "${NS_MODE}" == manual ]] && { : >"${NS_DIR}/up"; return 0; }
            [[ "$*" == "-s reload" ]] && return 1
            echo "nginx: bind() failed" >&2
            return 1
        }
        pgrep() { [[ -f "${NS_DIR}/up" ]] && echo 42; return 0; }
        addNginx302() { : >"${NS_DIR}/bad"; }
        backupNginxConfig() { echo "backup $1"; [[ "$1" == restoreBackup ]] && mv "${NS_DIR}/bad" "${NS_DIR}/log/bad"; return 0; }
        nginxConfigPath="${NS_DIR}/nginx/" selectCustomInstallType= coreKind=1 currentInstallProtocolType=,0, nginxStaticPath="${NS_DIR}" totalProgress=1
        '"$3" 2>&1
}
_ns=$(run_ns debian ok 'handleNginx start'); _rc=$?
assert_equals "0" "${_rc}" "nginx 起得来：handleNginx start 返回 0"
assert_contains "${_ns}" "Nginx启动成功" "nginx 起得来：打出成功"
_ns=$(run_ns alpine dead 'handleNginx start'); _rc=$?
assert_equals "1" "${_rc}" "nginx 起不来（OpenRC，错误里没有 journalctl）：退出码 1，之前这里返回 0"
assert_equals "0" "$(grep -c "Nginx启动成功" <<<"${_ns}")" "nginx 起不来：不打成功"
run_ns debian flap 'handleNginx start' >/dev/null; assert_equals "1" "$?" "systemd 报成功、进程却没了：退出码 1，之前这里返回 0"
_ns=$(run_ns debian dead 'handleNginx start'); _rc=$?
assert_equals "1" "${_rc}" "nginx 起不来（systemd）：退出码 1"
assert_equals "1" "$(grep -c "Nginx启动失败" <<<"${_ns}")" "nginx 起不来（systemd）：只试一次，不循环重试"
run_ns alpine manual 'handleNginx start' >/dev/null; assert_equals "0" "$?" "OpenRC 记成 started、进程没了：手动那条 nginx 救回来就算起来了"
_ns=$(run_ns debian manual 'handleNginx start'); _rc=$?
assert_equals "0" "${_rc}" "systemd 起不来但手动起来了：不再退出（否则留下一个没人管的 nginx）"
assert_contains "${_ns}" "NGINX_STARTED_DIRECTLY" "systemd 起不来但手动起来了：说清它是直接运行的，不停在「启动失败」上"

_ns=$(run_ns debian dead 'checkPortOpen 12345 example.test; echo "after=$?"'); _rc=$?
assert_equals "1" "${_rc}" "端口自检时 nginx 起不来：退出码 1"
assert_equals "0" "$(grep -c "after=" <<<"${_ns}")" "端口自检时 nginx 起不来：不往下走"
assert_equals "0" "$(grep -c "未检测到" <<<"${_ns}")" "端口自检时 nginx 起不来：不误报成端口没开放"
assert_equals "0" "$(ls -A "${NS_DIR}/nginx" | grep -c checkPortOpen)" "端口自检时 nginx 起不来：临时配置删掉了（留着的话之后每次起 nginx 都多听这个端口）"
# 探测还没回来就掉线（129 = 死于 HUP，没走到自检自己的收尾）：只删文件的话，在跑的那份 nginx 还对外答着自检用的 server 块
_ns=$(run_ns debian ok 'systemctl() { if [[ "$1" == start ]]; then : >"${NS_DIR}/up"; else rm -f "${NS_DIR}/up"; fi; }
    curl() { [[ "$*" != *checkPort ]] || kill -HUP "${nsShell}"; }
    (nsShell=${BASHPID}; checkPortOpen 12345 example.test); echo "after=$?"')
assert_equals "after=129|0|stopped" "$(grep -o 'after=[0-9]*' <<<"${_ns}")|$(ls -A "${NS_DIR}/nginx" | grep -c checkPortOpen)|$([[ -e "${NS_DIR}/up" ]] && echo up || echo stopped)" \
    "端口自检探测时掉线：临时配置删掉，带着它起来的 nginx 停掉"

_ns=$(run_ns debian dead 'carpoolReloadNginx; echo "after=$?"'); _rc=$?
assert_equals "0" "${_rc}" "拼车重载 nginx 起不来：不退出（关拼车还要接着把账号放回去）"
assert_contains "${_ns}" "after=1" "拼车重载 nginx 起不来：把失败返回给调用方"

_ns=$(run_ns debian badconf 'updateNginxBlog 1' <<<$'10\n1\nhttps://example.test\n'); _rc=$?
assert_equals "1" "${_rc}" "302 配置让 nginx 起不来：退出码 1"
assert_contains "${_ns}" "backup restoreBackup" "302 配置让 nginx 起不来：配置回滚（之前 systemd 上走不到这里）"
assert_contains "${_ns}" "NGINX_302_ROLLED_BACK" "302 配置让 nginx 起不来：告诉用户已回滚"
assert_equals "up" "$(ls "${NS_DIR}" | grep -x up)" "302 配置让 nginx 起不来：回滚后 nginx 重新起来了"
rm -rf "${NS_DIR}"

# run_csb SELECTION → 自定义安装 sing-box 到收尾，打印 handleNginx 的调用
run_csb() {
    local root="${MOCK_ROOT}/custom-singbox"
    rm -rf "${root}"
    env NS_FN="${NS_FN}" RS_FN="${RS_FN}" PROXY_AGENT_DIR="${root}" bash -c '
        eval "${NS_FN}"; eval "${RS_FN}"
        source lib/constants.sh; source lib/protocol-registry.sh
        nginxConfigPath="${PROXY_AGENT_DIR}/nginx/"
        mkdir -p "${SINGBOX_FRAGMENT_DIR}"
        for f in echoContent t validateCustomInstallTokens chainRefuseCoreSwitch readLastInstallationConfig installAbortArm installAbortDisarm installTools initTLSNginxConfig installTLS \
            installSingBox installSingBoxService initSingBoxConfig singBoxTakeOver installCronTLS refreshSubscribeAfterInstall settlePortRules checkGFWStatue showAccounts cleanUp; do eval "$f() { :; }"; done
        initSingBoxConfig() {
            if [[ "${selectCustomInstallType}" == *",0,"* ]]; then : >"${SINGBOX_FRAGMENT_DIR}/02_VLESS_TCP_inbounds.json"; fi
        }
        handleNginx() { echo "handleNginx $*"; }
        customSingBoxInstall' <<<"$1" 2>&1 | paste -sd'|' -
}
assert_equals "handleNginx stop" "$(run_csb 14)" "sing-box 只选 SS2022：没装 nginx，不去起它"
assert_equals "handleNginx stop" "$(run_csb 7,14)" "sing-box 选 7、14：同样不要证书，不去起 nginx"
assert_equals "handleNginx stop|handleNginx stop" "$(run_csb 0,14)" "sing-box 的 0 自己终止 TLS：收尾不为它单独启动 nginx"

# run_cxi SELECTION → 自定义安装 Xray 到收尾；initXrayConfig 的桩写 reality_dest.conf（目标选了本机域名），
# 打印 handleNginx 的调用，起 nginx 时那份文件已在就带 dest
CX_DIR="${MOCK_ROOT}/customxray"
run_cxi() {
    rm -rf "${CX_DIR}" && mkdir -p "${CX_DIR}"
    env CX_FN="$(sed -n '/^customXrayInstall() {/,/^}/p' install.sh)" RS_FN="${RS_FN}" PROXY_AGENT_DIR="${CX_DIR}" CX_DIR="${CX_DIR}" bash -c '
        eval "${CX_FN}"; eval "${RS_FN}"
        source lib/constants.sh; source lib/protocol-registry.sh
        nginxConfigPath="${CX_DIR}/"
        mkdir -p "${XRAY_CONF_DIR}"
        for f in echoContent t validateCustomInstallTokens chainRefuseCoreSwitch readLastInstallationConfig installAbortArm installAbortDisarm installTools \
            initTLSNginxConfig handleXray installTLS randomPathFunction nginxBlog updateRedirectNginxConf installXray installXrayService cleanUp \
            syncSidecarTlsDomain installCronTLS reloadCore refreshSubscribeAfterInstall settlePortRules nginx checkGFWStatue showAccounts; do eval "$f() { :; }"; done
        initXrayConfig() {
            : >"${CX_DIR}/reality_dest.conf"
            if [[ "${selectCustomInstallType}" == *",0,"* ]]; then : >"${XRAY_CONF_DIR}/02_VLESS_TCP_inbounds.json"; fi
        }
        handleNginx() { if [[ -f "${CX_DIR}/reality_dest.conf" ]]; then echo "handleNginx $1 dest"; else echo "handleNginx $1"; fi; }
        customXrayInstall' <<<"$1" 2>&1 | paste -sd'|' -
    rm -rf "${CX_DIR}"
}
assert_equals "handleNginx stop|handleNginx stop dest|handleNginx start dest" "$(run_cxi 0,7,12)" \
    "Xray 个性化装 0,7,12、目标选本机域名：nginx 在 reality_dest.conf 写完后才起（先起就不听回环目标，7 和 12 握手全断）"
assert_equals "handleNginx stop|handleNginx stop dest" "$(run_cxi 7,12)" "Xray 个性化装只选 7,12：不要证书，不去起 nginx"
# run_cxs SELECTION → Xray 个性化安装交给 initXrayConfig 的协议清单
run_cxs() {
    env CX_FN="$(sed -n '/^customXrayInstall() {/,/^}/p;/^installSettle() {/,/^}/p' install.sh)" REG_FILE="$(pwd)/lib/protocol-registry.sh" bash -c '
        eval "${CX_FN}"
        source "${REG_FILE}"
        for f in echoContent t validateCustomInstallTokens chainRefuseCoreSwitch readLastInstallationConfig installAbortArm installAbortDisarm installTools \
            initTLSNginxConfig handleXray installTLS randomPathFunction nginxBlog updateRedirectNginxConf installXray installXrayService cleanUp \
            syncSidecarTlsDomain installCronTLS reloadCore handleNginx refreshSubscribeAfterInstall settlePortRules nginxConfigRequired nginx checkGFWStatue showAccounts; do eval "$f() { :; }"; done
        initXrayConfig() { echo "${selectCustomInstallType}"; }
        customXrayInstall' <<<"$1" 2>&1
}
assert_equals ",0,17," "$(run_cxs 17)" "Xray 个性化装单选 17：两位数不当成漏了逗号，自动带上 0（证书与订阅地址取自它）"
assert_equals ",0,7,17," "$(run_cxs 7,17)" "Xray 个性化装 7,17：7 没有证书，照样带上 0"

# --- 17 的端口：回车沿用 17 或旁挂 6 的；Xray 机上旁挂 sing-box 留着的 UDP 入站（9）算占用，要换掉的 6 不算 ---
XH_FN=$(sed -n '/^initXrayHysteriaPort() {/,/^}/p;/^configuredPorts() {/,/^}/p' install.sh)
XH_ROOT="${MOCK_ROOT}/hy17port"
rm -rf "${XH_ROOT}" && mkdir -p "${XH_ROOT}/sing-box/conf/config" "${XH_ROOT}/xray/conf"
echo '{"inbounds":[{"listen_port":443}]}' >"${XH_ROOT}/sing-box/conf/config/06_hysteria2_inbounds.json"
echo '{"inbounds":[{"listen_port":8443}]}' >"${XH_ROOT}/sing-box/conf/config/09_tuic_inbounds.json"
# run_xh COREKIND → 打印 pickInboundPort 拿到的参数、放行与选定的端口
run_xh() {
    env PROXY_AGENT_DIR="${XH_ROOT}" XH_FN="${XH_FN}" XH_CORE="$1" bash -c '
        source lib/constants.sh; source lib/protocol-registry.sh
        eval "${XH_FN}"
        coreKind=${XH_CORE} hysteria2InboundPort=443
        echoContent() { :; }
        pickInboundPort() { echo "pick $*" >&2; echo 443; }
        allowPort() { echo "allow $*" >&2; }
        initXrayHysteriaPort ",17," ",0,"; echo "port=${hysteria17Port}" >&2' 2>&1 | paste -sd'|' -
}
assert_equals "pick 17 443 ${XH_ROOT}/xray/conf ,17, ,0, 8443|allow 443 udp|port=443" "$(run_xh 1)" \
    "17 的端口：沿用上次的 443；旁挂 9 的 8443/udp 算占用，6 的不算，放行 UDP"
assert_equals "pick 17 443 ${XH_ROOT}/xray/conf ,17, ,0,|allow 443 udp|port=443" "$(run_xh 2)" \
    "17 的端口：从 sing-box 内核换过来时它的协议入站随后就删，那边的端口都不算占用"
rm -rf "${XH_ROOT:?}"
ISP_FN=$(sed -n '/^initSingBoxPort() {/,/^}/p' install.sh)
assert_equals "pick 9 2053 DIR ,9,  443|allow 2053 udp|2053" "$(env ISP_FN="${ISP_FN}" bash -c '
    eval "${ISP_FN}"
    SINGBOX_FRAGMENT_DIR=DIR
    getProtocolListenNetwork() { echo udp; }
    pickInboundPort() { echo "pick $*" >&2; echo 2053; }
    allowPort() { echo "allow $*" >&2; }
    initSingBoxPort 2053 9 ",9," 443' 2>&1 | paste -sd'|' -)" "initSingBoxPort：另外给的占用端口（旁挂时 Xray 的 17）交给选端口，UDP 协议只放行 UDP"

# --- 链式与账号菜单的几处：抽真函数，注册表和 JSON 工具都用真的，只桩内核、探测与合并 ---
# 这些函数里的 heredoc 有顶格的 }，按下一个函数名截
ah_src() {
    local n
    for n in "$@"; do
        awk -v n="${n}" 'f && /^[a-zA-Z_][a-zA-Z0-9_]*\(\) \{/ {exit} index($0, n "() {") == 1 {f=1} f' install.sh
    done
}
AH_NAMES="singBoxProbeExitIP testChainConnection getExternalNodeById initExternalNodeFile updateChainKey chainIsExitMachine writeChainInfoAtomic chainFileModify multiChainRestoreAccounts chainAccountAssignPorts chainAccountReadState setupMultiChainEntry chainXrayWired chainWiringSync chainBridgeSync xrayChainSync removeAccount shareQrCode removeSubscriptionFiles carpoolSubscribeMd5"
AH_FN=$(ah_src ${AH_NAMES})
assert_equals "$(wc -w <<<"${AH_NAMES}" | tr -d ' ')" "$(grep -cE '^[a-zA-Z_][a-zA-Z0-9_]*\(\) \{$' <<<"${AH_FN}")" "链式与账号菜单：函数都抽到了"
AH_ROOT="${MOCK_ROOT}/ah.root"
AH_CONF="${AH_ROOT}/sing-box/conf"
AH_FRAG="${AH_CONF}/config"
ah_reset() {
    rm -rf "${AH_ROOT}"
    mkdir -p "${AH_FRAG}" "${AH_ROOT}/xray/conf"
    : >"${AH_ROOT}/sing-box/sing-box"
    : >"${AH_ROOT}/xray/xray"
}
# run_ah CALL → 跑 CALL，stdin 照传；AH_MERGE_FAIL=1 让合并失败
run_ah() {
    env PROXY_AGENT_DIR="${AH_ROOT}" AH_FN="${AH_FN}" V2RAY_LANG=zh_CN AH_MERGE_FAIL="${AH_MERGE_FAIL:-}" bash -c '
        source lib/i18n.sh; source lib/constants.sh; source lib/utils.sh; source lib/json-utils.sh; source lib/protocol-registry.sh; source lib/carpool.sh
        eval "${AH_FN}"
        handleSingBox() {
            [[ "$1" != start ]] || jq -s "{inbounds: [.[].inbounds[]?]}" "${SINGBOX_FRAGMENT_DIR}"/*.json >"${SINGBOX_MERGED_CONFIG}"
        }
        echoContent() { printf "%s\n" "$2"; }
        _chainTCPProbe() { echo "PROBE $1:$2"; return 1; }
        singBoxMergeConfig() { [[ -z "${AH_MERGE_FAIL}" ]]; }
        reloadCore() { echo RELOAD; }
        listeningPorts() { :; }
        planAction() { return 1; }
        ensureSingBoxInstalled() { return 0; }
        '"$1" 2>&1
}

# 中继：经 chain_outbound.json 里的出站真取出口 IP，不再只测首跳 TCP
# 假 sing-box（tools fetch -c CONF -o TAG URL）：选中的出站密码对、detour 也在、解析器是本地的，才「取到」出口 IP
ah_fake_singbox() {
    printf '%s\n' '#!/bin/bash' \
        'jq -e --arg t "$6" "(.outbounds[] | select(.tag == \$t)) as \$o | \$o.password == \"right\" and \$o.domain_resolver == null
            and ((\$o.detour // null) == null or any(.outbounds[]; .tag == \$o.detour)) and .route.default_domain_resolver == \"local\"" "$4" >/dev/null \
            && echo 203.0.113.5' >"${AH_ROOT}/sing-box/sing-box"
    chmod +x "${AH_ROOT}/sing-box/sing-box"
    mkdir -p "${AH_ROOT}/tmp"
}
AH_PROBE='export TMPDIR="${PROXY_AGENT_DIR}/tmp"; _chainTCPProbe() { return 0; }; singBoxDaemonRunning() { return 0; }; timeout() { shift; "$@"; }; date() { echo 1000000000; }; testChainConnection; echo "rc=$?"'
ah_reset
ah_fake_singbox
printf '%s\n' '{"role":"relay","downstream_hops":[{"ip":"198.51.100.7","port":5000}]}' >"${AH_CONF}/chain_relay_info.json"
printf '%s\n' '{"outbounds":[{"type":"shadowsocks","tag":"chain_outbound","server":"198.51.100.7","server_port":5000,"password":"right","domain_resolver":"google"}]}' >"${AH_FRAG}/chain_outbound.json"
_out=$(run_ah "${AH_PROBE}" </dev/null)
assert_contains "${_out}" "取到出口 IP 203.0.113.5" "测链路（中继，下游一跳）：经链路取到出口 IP"
assert_equals "rc=0|0" "$(tail -n 1 <<<"${_out}")|$(grep -c '客户端' <<<"${_out}")" "测链路（中继，下游一跳）：返回 0，不再叫人去客户端验证"
assert_equals "" "$(ls -A "${AH_ROOT}/tmp")" "测链路：带密钥的临时配置用完即删"
jq -c '.outbounds[0].password = "wrong"' "${AH_FRAG}/chain_outbound.json" >"${AH_FRAG}/x" && mv "${AH_FRAG}/x" "${AH_FRAG}/chain_outbound.json"
_out=$(run_ah "${AH_PROBE}" </dev/null)
assert_equals "rc=1|1" "$(tail -n 1 <<<"${_out}")|$(grep -c '链路转发失败' <<<"${_out}")" "测链路（密钥不对）：首跳 TCP 通也报失败、返回 1"
ah_reset
ah_fake_singbox
printf '%s\n' '{"role":"relay","downstream_hops":[{"ip":"198.51.100.8","port":6000},{"ip":"198.51.100.9","port":6001}]}' >"${AH_CONF}/chain_relay_info.json"
printf '%s\n' '{"outbounds":[{"type":"shadowsocks","tag":"chain_hop_1","server":"198.51.100.8","server_port":6000,"password":"right"},
    {"type":"shadowsocks","tag":"chain_outbound","server":"198.51.100.9","server_port":6001,"password":"right","detour":"chain_hop_1"}]}' >"${AH_FRAG}/chain_outbound.json"
_out=$(run_ah "${AH_PROBE}" </dev/null)
assert_equals "rc=0|1" "$(tail -n 1 <<<"${_out}")|$(grep -c '取到出口 IP 203.0.113.5' <<<"${_out}")" "测链路（中继，下游两跳）：带着中间那一跳一起拨，取到出口 IP"

# 中继上更新密钥：说清楚怎么换，不说没配置
ah_reset
printf '%s\n' '{"role":"relay"}' >"${AH_CONF}/chain_relay_info.json"
_out=$(run_ah 'updateChainKey' </dev/null)
assert_contains "${_out}" "中继节点的密钥在配置时生成" "中继（更新密钥）：说明要重新配置中继"
assert_equals "0" "$(grep -c '未配置链式代理' <<<"${_out}")" "中继（更新密钥）：不打「未配置链式代理」"
ah_reset
_out=$(run_ah 'updateChainKey' </dev/null)
assert_contains "${_out}" "未配置链式代理" "没有链式配置（更新密钥）：照旧提示未配置"

# 重新配置多链路：账号的出口映射带过去，指向没了的当场列出；结果必须过映射校验，否则 sing-box 整个合并失败
ah_multi_state() {
    jq -n '{role: "entry", mode: "multi_chain", chains: [{name: "a"}, {name: "b", bridge_port: 31120}], rules: [], default_chain: "direct"}' >"${AH_CONF}/chain_multi_info.json"
}
ah_reset; ah_multi_state
_out=$(run_ah 'multiChainCarriedAccounts='"'"'{"alice":"a","bob":"gone","carol":"direct","dan":"b"}'"'"'; multiChainRestoreAccounts "${CHAIN_MULTI_INFO}"; echo "rc=$?"; chainAccountReadState >/dev/null; echo "valid=$?"' </dev/null)
assert_equals '{"alice":"a","carol":"direct","dan":"b"}' "$(jq -cS '.accounts' "${AH_CONF}/chain_multi_info.json")" "多链路重配：指向还在的链路和直连的映射带上"
assert_contains "${_out}" "bob→gone" "多链路重配：指向没了的链路当场列出"
assert_contains "${_out}" "已带上 3 个账号" "多链路重配：说明带上了几个"
assert_contains "${_out}" "rc=0" "多链路重配：返回 0"
assert_contains "${_out}" "valid=0" "多链路重配：结果过映射校验（缺桥端口时不过，sing-box 就合并失败）"
assert_equals "31112|31120" "$(jq -r '[.chains[].bridge_port] | map(tostring) | join("|")' "${AH_CONF}/chain_multi_info.json")" "多链路重配：新被引用的链路分到空着的桥端口，已有的不变"
# 新表里同名的出口换成了解锁 SNI：它只能当分流规则的目标，带回去的话映射校验不过、两个内核都起不来
ah_reset
jq -n '{role: "entry", mode: "multi_chain", chains: [{name: "chain_1", source: "sni", server: "198.51.100.40"}, {name: "a"}], rules: [], default_chain: "direct"}' >"${AH_CONF}/chain_multi_info.json"
_out=$(run_ah 'multiChainCarriedAccounts='"'"'{"alice":"chain_1","dan":"a"}'"'"'; multiChainRestoreAccounts "${CHAIN_MULTI_INFO}"; echo "rc=$?"; chainAccountReadState >/dev/null; echo "valid=$?"' </dev/null)
assert_equals 'rc=0|valid=0|{"dan":"a"}|null' "$(grep -E '^(rc|valid)=' <<<"${_out}" | paste -sd'|' -)|$(jq -c '.accounts' "${AH_CONF}/chain_multi_info.json")|$(jq -c '.chains[0].bridge_port' "${AH_CONF}/chain_multi_info.json")" \
    "多链路重配（同名出口换成了解锁 SNI）：指向它的映射不带，结果过映射校验，也不给它分桥端口"
assert_contains "${_out}" "alice→chain_1" "多链路重配（同名出口换成了解锁 SNI）：没带上的当场列出"
ah_reset; ah_multi_state
_before=$(cat "${AH_CONF}/chain_multi_info.json")
_out=$(run_ah 'multiChainRestoreAccounts "${CHAIN_MULTI_INFO}"; echo "rc=$?"' </dev/null)
assert_equals "rc=0|${_before}" "$(tail -n 1 <<<"${_out}")|$(cat "${AH_CONF}/chain_multi_info.json")" "多链路（首次配置，没有要带的映射）：文件不动"
# 走向导的真实分支：旧状态删掉之前要先记下映射
ah_reset
jq -n '{role: "entry", mode: "multi_chain", has_xray: false, chains: [{name: "a", bridge_port: 31111}], accounts: {alice: "a"}}' >"${AH_CONF}/chain_multi_info.json"
printf '2\ny\n1\n' | run_ah 'setupMultiChainInteractive() { jq -n "{role: \"entry\", mode: \"multi_chain\", chains: [{name: \"a\"}]}" >"${CHAIN_MULTI_INFO}"; multiChainRestoreAccounts "${CHAIN_MULTI_INFO}"; }; setupMultiChainEntry' >/dev/null
assert_equals '{"alice":"a"}' "$(jq -c '.accounts' "${AH_CONF}/chain_multi_info.json")" "多链路向导（选重新配置）：账号的出口映射没丢"

# 删除用户要确认
ah_rm_setup() {
    ah_reset
    jq -n '{inbounds: [{settings: {clients: [{id: "u1", email: "alice-VLESS_TCP"}]}}]}' >"${AH_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json"
}
AH_RM='applyAccountChangeAllProtocols() { echo "APPLY $*"; }; chainAccountForget() { :; }; reloadCore() { :; }; carpoolRefreshSubscribe() { :; }; configPath="${XRAY_CONF_DIR}/" coreKind=1; removeAccount alice'
ah_rm_setup
_out=$(printf 'n\n' | run_ah "${AH_RM}")
assert_equals "0|1" "$(grep -c APPLY <<<"${_out}")|$(grep -c '已取消' <<<"${_out}")" "删除用户（答 n）：不删"
_out=$(printf '\n' | run_ah "${AH_RM}")
assert_equals "0" "$(grep -c APPLY <<<"${_out}")" "删除用户（直接回车）：不删"
_out=$(run_ah "${AH_RM}" </dev/null)
assert_equals "0" "$(grep -c APPLY <<<"${_out}")" "删除用户（没有输入）：不删"
_out=$(printf 'y\n' | run_ah "${AH_RM}")
assert_contains "${_out}" "APPLY delName alice" "删除用户（答 y）：按名字删"
assert_contains "$(printf 'y\n' | run_ah 'read -r -p "$(t REMOVE_USER_CONFIRM alice)" x; printf "%s" "$(t REMOVE_USER_CONFIRM alice)"')" "确认删除用户 alice" "删除用户：确认提示点名"
# 删掉的人五种格式的订阅文件都要没（subscribe 只清 default/ 与 clashMeta/）；文件按名字第一段命名，还有人用这一段就不删
ah_rm_subs() {
    local n d
    mkdir -p "${AH_ROOT}/subscribe_local/default"
    printf 'salt1\n' >"${AH_ROOT}/subscribe_local/subscribeSalt"
    for n in "$@"; do
        : >"${AH_ROOT}/subscribe_local/default/${n}"
        for d in default clashMeta clashMetaProfiles sing-box sing-box_profiles; do
            mkdir -p "${AH_ROOT}/subscribe/${d}"
            echo x >"${AH_ROOT}/subscribe/${d}/$(printf '%s%s\n' "${n}" salt1 | md5sum | awk '{print $1}')"
        done
    done
}
ah_subs_of() { find "${AH_ROOT}/subscribe" -name "$(printf '%s%s\n' "$1" salt1 | md5sum | awk '{print $1}')" | wc -l | tr -d ' '; }
ah_rm_with_sub() {
    printf 'y\n' | run_ah "applyAccountChangeAllProtocols() { :; }; chainAccountForget() { :; }; reloadCore() { :; }; carpoolRefreshSubscribe() { rm -f \"\${SUBSCRIBE_LOCAL_DIR}/default/$2\"; }; configPath=\"\${XRAY_CONF_DIR}/\" coreKind=1; removeAccount $1" >/dev/null
}
ah_reset
jq -n '{inbounds: [{settings: {clients: [{id: "u1", email: "alice-VLESS_TCP"}, {id: "u2", email: "bob-VLESS_TCP"}]}}]}' >"${AH_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json"
ah_rm_subs alice bob
ah_rm_with_sub alice alice
assert_equals "0|5" "$(ah_subs_of alice)|$(ah_subs_of bob)" "删除用户：他的五个订阅文件都删了（sing-box 与 Clash 的不再按老地址给），别人的不动"
ah_reset
jq -n '{inbounds: [{settings: {clients: [{id: "u1", email: "alice-VLESS_TCP"}, {id: "u2", email: "alice-2-VLESS_TCP"}]}}]}' >"${AH_ROOT}/xray/conf/02_VLESS_TCP_inbounds.json"
ah_rm_subs alice
ah_rm_with_sub alice-2 nobody
assert_equals "5" "$(ah_subs_of alice)" "删除用户：删 alice-2 时 alice 还在用同一个订阅文件，不删"
unset -f ah_rm_subs ah_subs_of ah_rm_with_sub
# 查看账号前三个本地目录都清空：各协议按人追加，改过端口后旧链接留在 default/ 里，照着复制拿到的是旧端口
for d in default clashMeta sing-box; do mkdir -p "${AH_ROOT}/subscribe_local/${d}" && echo "vless://old@1.2.3.4:443" >"${AH_ROOT}/subscribe_local/${d}/alice"; done
env PROXY_AGENT_DIR="${AH_ROOT}" FN="$(sed -n '/^initSubscribeLocalConfig() {/,/^}/p' install.sh)" bash -c 'source lib/constants.sh; eval "${FN}"; initSubscribeLocalConfig'
assert_equals "0" "$(find "${AH_ROOT}/subscribe_local" -type f -path '*/default/*' -o -type f -path '*/clashMeta/*' -o -type f -path '*/sing-box/*' | wc -l | tr -d ' ')" \
    "查看账号前：default、clashMeta、sing-box 三个本地目录都清空"

# 二维码只在本机生成，分享链接不发给第三方
assert_equals "0" "$(grep -c 'qrserver' install.sh)" "二维码：脚本里没有第三方二维码服务"
ah_reset
assert_equals "" "$(run_ah 'qrencode() { echo QR; }; shareQrCode title vless://x' </dev/null)" "二维码：输出不是终端时什么都不打（订阅重建不用白画）"
assert_equals "13" "$(sed -n '/^defaultBase64Code() {/,/^}/p' install.sh | grep -cF 'shareQrCode "')" "二维码：账号页每种协议都接上了"
assert_equals "13" "$(sed -n '/^defaultBase64Code() {/,/^}/p' install.sh | grep -F 'shareQrCode "' | grep -cF '"$(tail -n 1 "${SUBSCRIBE_LOCAL_DIR}/default/${user}")"')" "二维码：账号页都画刚写进订阅的那条链接"
# run_db_qr ARGS... → 同 run_db，只把画二维码换成打印它拿到的链接
run_db_qr() {
    env PROXY_AGENT_DIR="${MOCK_ROOT}/sharecode.root" DB_FN="${DB_FN}" V2RAY_LANG=zh_CN bash -c '
        source lib/i18n.sh; source lib/constants.sh; source lib/utils.sh
        eval "${DB_FN}"
        shareQrCode() { printf "QR:%s\n" "$2"; }
        coreKind=1; currentHost=example.org
        defaultBase64Code "$@"' _ "$@" 2>&1 | grep '^QR:'
}
db_reset
assert_equals "QR:$(run_db 1 trojan 443 tro-x pw123 >/dev/null 2>&1; tail -n 1 "${DB_SUB}/default/tro")" "$(db_reset; run_db_qr trojan 443 tro-x pw123)" "二维码（Trojan）：内容就是订阅里那条链接"
assert_contains "$(tail -n 1 "${DB_SUB}/default/tro")" "trojan://pw123@example.org:443" "二维码（Trojan）：订阅里确实是分享链接"
db_reset
_qr=$(run_db_qr vlesstcp 443 vl-x 0f3c8a4e-1b2d-4c5e-8f90-123456789abc)
assert_equals "QR:$(tail -n 1 "${DB_SUB}/default/vl")" "${_qr}" "二维码（VLESS）：内容就是订阅里那条链接"
assert_contains "${_qr}" "QR:vless://0f3c8a4e-1b2d-4c5e-8f90-123456789abc@example.org:443" "二维码（VLESS）：是未转义的原始链接，客户端才能识别"

# 进度显示：最后一步不超过总步数
AH_PROG=$(ah_src singBoxInstall installSettle)
_prog=$(env AH_PROG="${AH_PROG}" bash -c '
    eval "${AH_PROG}"
    for f in chainRefuseCoreSwitch readLastInstallationConfig installAbortArm installAbortDisarm installTools initTLSNginxConfig installTLS installSingBox installSingBoxService \
        initSingBoxConfig singBoxTakeOver installCronTLS handleXray handleNginx refreshSubscribeAfterInstall settlePortRules nginxConfigRequired nginx echoContent cleanUp; do eval "$f() { :; }"; done
    checkGFWStatue() { echo "check $1/${totalProgress}"; }
    showAccounts() { echo "accounts $1/${totalProgress}"; }
    singBoxInstall' 2>&1 | paste -sd'|' -)
assert_equals "check 9/10|accounts 10/10" "${_prog}" "sing-box 全量安装：和别的流程一样验服务状态（9/10），最后一步是 10/10"
rm -rf "${AH_ROOT}"

# UFW_I18N 定义 ufwI18n：照会话语言翻译 ufw 的状态行，语言取法同 Python 的 gettext（LANGUAGE、LC_ALL、LC_MESSAGES、LANG 里第一个非空的）
UFW_I18N='ufwI18n() { if [[ "${LANGUAGE:-${LC_ALL:-${LC_MESSAGES:-${LANG:-}}}}" == zh* ]]; then sed "s/^Status: active/状态： 激活/; s/^Status: inactive/状态：不活动/"; else cat; fi; }'

# --- 防火墙放行按「端口/协议」整条比对：443 是 8443 的子串，按子串查会把没放行的端口当成已放行 ---
AP_FN=$(sed -n '/^allowPort() {/,/^}/p;/^inboundDefaultDenies() {/,/^}/p;/^debPackageInstalled() {/,/^}/p;/^allowPortIptables() {/,/^}/p;/^checkUFWAllowPort() {/,/^}/p' install.sh)
AP_DIR="${MOCK_ROOT}/allowport"
# run_ap FIREWALL EXISTING PORT [TYPE] → 桩出 ufw 或 iptables（netfilter-persistent）防火墙，EXISTING 是已放行的「端口/协议」；
# 打印 allowPort 真正下的放行命令与它的退出码。nftables 装着但没在跑（nft 在 PATH 里、服务 inactive）
run_ap() {
    rm -rf "${AP_DIR}" && mkdir -p "${AP_DIR}/bin"
    printf '#!/bin/sh\n[ "$1 $2" = "list ruleset" ] && [ -n "$AP_NFT" ] && { echo "$AP_NFT"; exit 0; }\nexit 1\n' >"${AP_DIR}/bin/nft" && chmod +x "${AP_DIR}/bin/nft"
    tr ' ' '\n' <<<"$2" | grep . >"${AP_DIR}/rules"
    env AP_FN="${AP_FN}" AP_DIR="${AP_DIR}" AP_BIG="${AP_BIG:-}" AP_INPUT="${AP_INPUT:-}" AP_NFT="${AP_NFT:-}" AP_UFW_OFF="${AP_UFW_OFF:-}" FW="$1" PATH="${AP_DIR}/bin:${PATH}" UFW_I18N="${UFW_I18N}" bash -c '
        set -o pipefail
        eval "${AP_FN}"; eval "${UFW_I18N}"
        echoContent() { [[ "$1" != yellow ]] || echo "yellow:$2"; }
        t() { echo "$*"; }
        netfilter-persistent() { :; }
        rc-update() { return 1; }
        dpkg-query() { [[ "$4" == "${FW/iptables/netfilter-persistent}" ]] && printf "install ok installed"; }
        systemctl() {
            [[ "$1 $2" == "status netfilter-persistent" ]] && { echo "Active: active (exited)"; return 0; }
            return 3
        }
        ufw() {
            if [[ "$1" == status ]]; then
                # 状态行之后再分多次写一大段：读的一方要是命中就退出，写的一方会被 SIGPIPE 打断，pipefail 下整条管道算失败
                [[ -z "${AP_UFW_OFF}" ]] || { echo "Status: inactive" | ufwI18n; return 0; }
                printf "Status: active\n%s\n" "$(sed "s/$/ ALLOW Anywhere/" "${AP_DIR}/rules")" | ufwI18n
                if [[ -n "${AP_BIG:-}" ]]; then for _ in $(seq 1 4000); do printf "%s\n" "60000:60100/udp ALLOW Anywhere # padding padding padding"; done; fi
            else
                echo "ufw $*"
                echo "$2" >>"${AP_DIR}/rules"
            fi
        }
        ipt() {
            local tool=$1 spec
            shift
            spec="$*"
            [[ "$1" == -C ]] && { grep -qx -- "${spec#-C }" "${AP_DIR}/${tool}" 2>/dev/null; return; }
            [[ "$1" == -L ]] && { sed "s/^/ACCEPT /" "${AP_DIR}/${tool}" 2>/dev/null; return 0; }
            [[ "$1" == -S ]] && { printf "%s\n" "-P INPUT ACCEPT" ${AP_INPUT:+"${AP_INPUT}"}; return 0; }
            [[ "$1" == -I ]] && { echo "${tool} $*"; echo "${spec#-I }" >>"${AP_DIR}/${tool}"; }
            return 0
        }
        iptables() { ipt iptables "$@"; }
        ip6tables() { ipt ip6tables "$@"; }
        while read -r r; do
            [[ "${FW}" == iptables ]] && echo "INPUT -p ${r#*/} --dport ${r%/*} -m comment --comment allow ${r}(Proxy-agent) -j ACCEPT" | tee -a "${AP_DIR}/iptables" >>"${AP_DIR}/ip6tables"
        done <"${AP_DIR}/rules"
        allowPort "$0" "$1"
        echo "rc=$?"' "$3" "${4:-}" 2>&1 | paste -sd'|' -
}
assert_equals "ufw allow 443/tcp|rc=0" "$(run_ap ufw "8443/tcp" 443)" "ufw：已放行 8443/tcp 时照样放行 443/tcp"
assert_equals "ufw allow 443/udp|rc=0" "$(run_ap ufw "8443/udp 443/tcp" 443 udp)" "ufw：已放行 8443/udp 与 443/tcp 时照样放行 443/udp"
assert_equals "ufw allow 30000:30020/udp|rc=0" "$(run_ap ufw "" 30000:30020 udp)" "ufw：端口区间照常放行"
assert_equals "ufw allow 80/tcp|rc=0" "$(AP_BIG=1 run_ap ufw "" 80)" "ufw：状态输出很长时照样认出它开着并放行（管道下游不能命中就退出）"
assert_equals "ufw allow 443/tcp|rc=0" "$(LANGUAGE=zh_CN run_ap ufw "8443/tcp" 443)" "ufw：会话语言是中文（ufw 打「状态： 激活」）时照样认出它开着并放行"
# 全文件的守门：外部命令的输出接 grep -q，命中即退出会让上游吃 SIGPIPE，pipefail 下把「有」判成「没有」
assert_equals "" "$(grep -nE '\| *grep -q' install.sh lib/*.sh | grep -vE '^[^:]+:[0-9]+:[[:space:]]*#' | grep -vE '(echo|printf) [^|]*(\| *(sed|awk) [^|]*)?\| *grep -q' | grep -vE '\|\| grep -q' | cut -c1-120)" \
    "管道守门：grep -q 只跟在 echo / printf 后面，外部命令的输出用 grep … >/dev/null"
assert_equals "0" "$(grep -hE 'dpkg -l *\|' install.sh lib/*.sh | grep -cvE '^[[:space:]]*#')" "管道守门：查 deb 包装没装不经 dpkg -l 的管道"
assert_equals "iptables -I INPUT -p tcp --dport 443 -m comment --comment allow 443/tcp(Proxy-agent) -j ACCEPT|ip6tables -I INPUT -p tcp --dport 443 -m comment --comment allow 443/tcp(Proxy-agent) -j ACCEPT|rc=0" \
    "$(run_ap iptables "8443/tcp" 443)" "iptables：已放行 8443/tcp 时照样放行 443/tcp（nftables 装着没在跑，不走它）；IPv4、IPv6 各一条"
assert_equals "rc=0" "$(run_ap iptables "443/tcp" 443)" "iptables：同一条规则已在就不重复加"
# 没有一支接得住的机器：入站默认拒绝就提示这个端口没放行，默认放行就不出声
assert_equals "rc=0" "$(run_ap none "" 80)" "认不出防火墙、入站默认放行：不提示"
assert_equals "yellow: ---> FIREWALL_UNHANDLED 80/tcp|rc=0" "$(AP_INPUT="-P INPUT DROP" run_ap none "" 80)" "认不出防火墙、INPUT 策略 DROP：提示 80/tcp 没放行"
assert_equals "yellow: ---> FIREWALL_UNHANDLED 443/udp|rc=0" "$(AP_INPUT="-A INPUT -j REJECT --reject-with icmp-host-prohibited" run_ap none "" 443 udp)" \
    "认不出防火墙、INPUT 以无条件 REJECT 收尾：提示"
assert_equals "rc=0" "$(AP_INPUT="-A INPUT -p tcp -m tcp --dport 25 -j DROP" run_ap none "" 80)" "认不出防火墙、只有带条件的 DROP：不提示"
assert_equals "yellow: ---> FIREWALL_UNHANDLED 80/tcp|rc=0" "$(AP_NFT="		type filter hook input priority filter; policy drop;" run_ap none "" 80)" \
    "认不出防火墙、nft 的 input 钩子链策略 drop：提示"
assert_equals "yellow: ---> FIREWALL_UNHANDLED 80/tcp|rc=0" "$(AP_UFW_OFF=1 AP_NFT="		type filter hook input priority filter; policy drop;" run_ap ufw "" 80)" \
    "装着 ufw 但没启用、nft 默认拒绝：提示"
assert_equals "ufw allow 80/tcp|rc=0" "$(AP_INPUT="-P INPUT DROP" run_ap ufw "" 80)" "ufw 开着（它自己把 INPUT 设成 DROP）：照常放行，不提示"
assert_equals "rc=0" "$(AP_INPUT="-P INPUT DROP" run_ap iptables "80/tcp" 80)" "netfilter-persistent 管着、INPUT 策略 DROP：不提示"

# --- listeningPorts：内核关了 IPv6（没有 tcp6）时照样列出端口并返回 0，调用方接管道的占用检查才不会漏判 ---
LP_DIR="${MOCK_ROOT}/procnet"
mkdir -p "${LP_DIR}/both" "${LP_DIR}/v4only"
printf '%s\n' 'sl local rem st' '0: 00000000:7CFF 00000000:0000 0A' | tee "${LP_DIR}/both/tcp" >"${LP_DIR}/v4only/tcp"
printf '%s\n' 'sl local rem st' '0: 00000000000000000000000000000000:01BB 00000000000000000000000000000000:0000 0A' >"${LP_DIR}/both/tcp6"
LP_FN=$(sed -n '/^listeningPorts() {/,/^}/p' install.sh)
# run_lp DIR → 把函数里的 /proc/net 换成 DIR，在 pipefail 下跑：打印端口、函数退出码、接管道查 31999 的结果
run_lp() {
    env LP_FN="${LP_FN//\/proc\/net/$1}" bash -c 'set -o pipefail; eval "${LP_FN}"
        out=$(listeningPorts tcp | paste -sd, -); listeningPorts tcp >/dev/null; rc=$?
        if listeningPorts tcp | grep -x 31999 >/dev/null; then busy=busy; else busy=free; fi
        echo "${out} rc=${rc} ${busy}"' 2>&1
}
assert_equals "443,31999 rc=0 busy" "$(run_lp "${LP_DIR}/both")" "listeningPorts：tcp 与 tcp6 都在，两张表的端口都列出"
assert_equals "31999 rc=0 busy" "$(run_lp "${LP_DIR}/v4only")" "listeningPorts：没有 tcp6 时返回 0，占着的端口照样认得出"
assert_equals " rc=0 free" "$(run_lp "${LP_DIR}/none")" "listeningPorts：两张表都没有时输出为空、返回 0"

# --- 装了 ufw 的机器不装 iptables-persistent：两包互斥，apt -y 会卸掉 ufw，整机防火墙失效 ---
BT_FN=$(sed -n '/^installBaseTools() {/,/^}/p;/^debPackageInstalled() {/,/^}/p' install.sh)
# run_bt UFW_STATE → 桩掉包管理器（记下要装的包）与 dpkg-query（ufw 的安装状态），打印 installBaseTools 要装的包里跟防火墙有关的
run_bt() {
    rm -rf "${AP_DIR}" && mkdir -p "${AP_DIR}"
    env BT_FN="${BT_FN}" AP_DIR="${AP_DIR}" UFW_STATE="$1" OFFER_UFW="${2:-}" bash -c '
        eval "${BT_FN}"
        for f in echoContent t ensureCronService ensureAlpineProcps sleep debconf-set-selections; do eval "$f() { :; }"; done
        offerUfw() { [[ -n "${OFFER_UFW}" ]]; }
        pgrep() { return 1; }
        dpkg-query() { [[ -n "${UFW_STATE}" ]] && printf "%s" "${UFW_STATE}"; [[ -n "${UFW_STATE}" ]]; }
        instRec() { shift 2; echo "$*" >>"${AP_DIR}/installed"; }
        release=debian upgrade=true installType="instRec -y install" PROXY_AGENT_DIR="${AP_DIR}"
        installBaseTools
        grep -E "iptables|ufw" "${AP_DIR}/installed" 2>/dev/null' 2>&1 | paste -sd'|' -
}
if command -v netfilter-persistent >/dev/null 2>&1; then
    echo -e "${YELLOW}跳过 iptables-persistent 的两条：本机已有 netfilter-persistent，installBaseTools 不会去装${NC}"
else
    assert_equals "" "$(run_bt "install ok installed")" "装了 ufw：installBaseTools 不装 iptables-persistent"
    assert_equals "iptables-persistent" "$(run_bt "")" "没装 ufw：照常装 iptables-persistent（端口跳跃靠它活过重启）"
    assert_equals "" "$(run_bt "" y)" "装机时答应装 ufw：不再装与它互斥的 iptables-persistent"
fi

# --- 没有防火墙的 Debian / Ubuntu 装机时只在终端里问 ufw，默认不要；要的话先放行 SSH 再启用，启用前列出别的对外监听 ---
OU_FN=$(sed -n '/^standaloneRenewalNeedsHttp() {/,/^}/p;/^offerUfw() {/,/^}/p;/^externalListeners() {/,/^}/p;/^debPackageInstalled() {/,/^}/p;/^corePortEntries() {/,/^}/p;/^corePortExtras() {/,/^}/p;/^proxyPortsInUse() {/,/^}/p' install.sh)
assert_equals "3" "$(grep -cE '^(offerUfw|externalListeners|debPackageInstalled)\(\) \{$' <<<"${OU_FN}")" "offerUfw：抽到三个函数原文"
# run_ou ANSWER [TTY] [SSH_PORTS] [ACTIVE_UNIT] → ANSWER 从 stdin 喂给提问；打印提示、ufw 收到的命令，最后一行是返回码。
# OU_ALLOW_RC / OU_ENABLE_RC 是 ufw allow / enable 的返回码，OU_DENY 让入站已是默认拒绝，OU_EXTRA 造出附加端口与 nginx 的 80 跳转，
# OU_ACME 是 acme.sh 域名配置里 Le_Webroot 的值（空就没有证书）
run_ou() {
    env OU_FN="${OU_FN}" OU_TTY="${2-1}" OU_SSH="${3:-}" OU_ACTIVE="${4:-}" OU_ALLOW_RC="${OU_ALLOW_RC:-0}" OU_CHAIN="${OU_CHAIN:-}" \
        OU_ENABLE_RC="${OU_ENABLE_RC:-0}" OU_DENY="${OU_DENY:-}" OU_EXTRA="${OU_EXTRA:-}" OU_ACME="${OU_ACME:-}" UFW_I18N="${UFW_I18N}" V2RAY_LANG=en bash -c '
        source lib/i18n.sh; source lib/utils.sh
        eval "${OU_FN}"; eval "${UFW_I18N}"
        handleSingBox() {
            [[ "$1" != start ]] || jq -s "{inbounds: [.[].inbounds[]?]}" "${SINGBOX_FRAGMENT_DIR}"/*.json >"${SINGBOX_MERGED_CONFIG}"
        }
        echoContent() { printf "%s\n" "$2"; }
        stdinIsTty() { [[ -n "${OU_TTY}" ]]; }
        systemctl() { [[ "$3" == "${OU_ACTIVE}" ]]; }
        inboundDefaultDenies() { [[ -n "${OU_DENY}" ]]; }
        sshListenPorts() { [[ -z "${OU_SSH}" ]] || printf "%s\n" ${OU_SSH}; }
        SINGBOX_FRAGMENT_DIR=$(mktemp -d); trap "rm -rf ${SINGBOX_FRAGMENT_DIR}" EXIT
        XRAY_CONF_DIR=${SINGBOX_FRAGMENT_DIR}/xray nginxConfigPath=${SINGBOX_FRAGMENT_DIR}/ HOME=${SINGBOX_FRAGMENT_DIR}
        mkdir -p "${XRAY_CONF_DIR}"
        configuredPorts() { [[ "$1" != "${XRAY_CONF_DIR}" ]] || echo 443; }; subscribeConfPort() { :; }
        if [[ -n "${OU_ACME}" ]]; then
            mkdir -p "${HOME}/.acme.sh/a.example_ecc"
            printf "Le_Domain=\047a.example\047\nLe_Webroot=\047%s\047\n" "${OU_ACME}" >"${HOME}/.acme.sh/a.example_ecc/a.example.conf"
        fi
        [[ -z "${OU_CHAIN}" ]] || echo "{\"inbounds\":[{\"listen_port\":24680}]}" >"${SINGBOX_FRAGMENT_DIR}/chain_inbound.json"
        if [[ -n "${OU_EXTRA}" ]]; then
            echo "{\"inbounds\":[{\"port\":2053}]}" >"${XRAY_CONF_DIR}/02_dokodemodoor_inbounds_2053.json"
            echo "{\"inbounds\":[{\"port\":2053}]}" >"${XRAY_CONF_DIR}/02_dokodemodoor_inbounds_hysteria_2053.json"
            echo "{\"inbounds\":[{\"port\":2083}]}" >"${XRAY_CONF_DIR}/02_dokodemodoor_inbounds_2083_default.json"
            : >"${nginxConfigPath}http_redirect.conf"
        fi
        chainInboundAllowedIP() { [[ "${OU_CHAIN}" != src ]] || echo 198.51.100.7; }
        ss() {
            printf "%s\n" "tcp LISTEN 0 128 0.0.0.0:22 0.0.0.0:* users:((\"sshd\",pid=1,fd=3))" \
                "tcp LISTEN 0 128 [::]:8080 [::]:* users:((\"python3\",pid=2,fd=3))" \
                "tcp LISTEN 0 128 127.0.0.1:631 0.0.0.0:* users:((\"cupsd\",pid=3,fd=3))" \
                "tcp LISTEN 0 128 *:443 *:* users:((\"xray\",pid=4,fd=3))" \
                "udp UNCONN 0 0 0.0.0.0:68 0.0.0.0:* users:((\"dhclient\",pid=5,fd=3))" \
                "udp UNCONN 0 0 0.0.0.0:51820 0.0.0.0:*"
            [[ -z "${OU_EXTRA}" ]] || printf "%s\n" "tcp LISTEN 0 511 0.0.0.0:80 0.0.0.0:* users:((\"nginx\",pid=6,fd=6))" \
                "tcp LISTEN 0 4096 *:2053 *:* users:((\"xray\",pid=4,fd=7))"
            [[ -z "${OU_CHAIN}" ]] || echo "tcp LISTEN 0 4096 *:24680 *:* users:((\"sing-box\",pid=7,fd=8))"
        }
        ouLog=$(mktemp)
        pkg() { echo installed >>"${ouLog}"; }
        dpkg-query() { grep -qx installed "${ouLog}" && printf "install ok installed"; }
        ufw() {
            echo "ufw $*" >>"${ouLog}"; [[ "$1" == status ]] && echo "Status: active" | ufwI18n
            [[ "$1" != allow ]] || return "${OU_ALLOW_RC}"; [[ "$2" != enable ]] || return "${OU_ENABLE_RC}"; return 0
        }
        installType="pkg -y install"
        offerUfw; rc=$?
        grep "^ufw " "${ouLog}"; rm -f "${ouLog}"
        echo "rc=${rc}"' <<<"$1" 2>&1
}
assert_equals "rc=1" "$(run_ou y "")" "ufw：不是终端不问、不装（管道喂进来的答案不能被它吃掉）"
assert_equals "rc=1" "$(run_ou y 1 "" firewalld)" "ufw：firewalld 开着就不问"
assert_equals "rc=1" "$(run_ou y 1 "" nftables)" "ufw：nftables 服务开着就不问"
_out=$(run_ou "")
assert_equals "rc=1" "$(tail -n 1 <<<"${_out}")" "ufw：回车就是不要"
assert_equals "" "$(grep '^ufw ' <<<"${_out}")" "ufw：答不要时一条 ufw 命令都不发"
assert_contains "${_out}" "8080/tcp python3" "ufw：启用前列出别的程序在听的对外端口"
assert_contains "${_out}" "51820/udp -" "ufw：UDP 的也列（WireGuard 这类）"
assert_equals "" "$(grep -E '631|68/udp|443/tcp|22/tcp' <<<"${_out}")" "ufw：只听回环的、DHCP 客户端、本脚本的端口、SSH 都不列"
_out=$(run_ou y)
assert_equals "ufw default deny incoming|ufw default allow outgoing|ufw allow 22/tcp|ufw allow 443/tcp|ufw allow 443/udp|ufw --force enable|ufw status" "$(grep '^ufw ' <<<"${_out}" | paste -sd'|' -)" \
    "ufw：认不出 sshd 的端口就放行 22，本脚本已经在用的端口一起放行，都在启用之前（存量机器上这次没重装的协议不会再有人替它放行）"
assert_equals "ufw allow 24680/tcp|ufw allow from 198.51.100.7 to any port 24680 proto tcp" \
    "$({ OU_CHAIN=any run_ou y; OU_CHAIN=src run_ou y; } | grep 'ufw allow.*24680' | paste -sd'|' -)" \
    "ufw：出口 / 中继收链路的端口也放行，限了来源的带着来源（和向导放行它时同一个写法，之后收得回）"
assert_equals "" "$({ OU_CHAIN=any run_ou ""; OU_CHAIN=src run_ou ""; } | grep -E '^ +24680/tcp ')" "ufw：启用前要放行的链路端口不列进「别的程序在听」"
assert_equals "ufw --force enable|ufw status|rc=0" "$(LANGUAGE=zh_CN run_ou y | grep -E '^(ufw (--force enable|status|disable)|rc=)' | paste -sd'|' -)" \
    "ufw：会话语言是中文（ufw 打「状态： 激活」）时照样认出已启用，不会再关掉"
assert_equals "rc=0" "$(tail -n 1 <<<"${_out}")" "ufw：装上并启用返回 0，调用方不再装 iptables-persistent"
assert_contains "${_out}" "SSH (22) allowed" "ufw：启用后说明放行了哪个 SSH 端口"
_out=$(run_ou y 1 "2222 2222")
assert_contains "${_out}" "ufw allow 2222/tcp" "ufw：放行 sshd 实际用的端口"
assert_equals "" "$(grep 'ufw allow 22/tcp' <<<"${_out}")" "ufw：sshd 不在 22 时不多放 22"
assert_contains "${_out}" "22/tcp sshd" "ufw：sshd 改了端口时，22 上别的监听照样列出来"
_out=$(OU_ALLOW_RC=1 run_ou y 1 2222)
assert_equals "|" "$(grep 'ufw --force enable' <<<"${_out}")|$(grep 'SSH (2222) allowed' <<<"${_out}")" "ufw：SSH 端口没放行成就不启用，也不说已放行"
assert_contains "${_out}" "first open SSH and the ports you need with ufw allow" "ufw：没启用时提示先 ufw allow SSH 和要用的端口再启用（ufw 关着 allowPort 不往里加规则）"
_out=$(OU_ENABLE_RC=1 run_ou y)
assert_equals "ufw --force enable|ufw disable" "$(grep '^ufw ' <<<"${_out}" | tail -n 2 | paste -sd'|' -)" \
    "ufw：启用失败立刻 ufw disable（失败的 enable 把已加载的规则留在内核里，INPUT 停在 DROP）"
assert_contains "${_out}" "inbound is open as before. To turn it on, first open SSH and the ports you need with ufw allow" "ufw：启用失败时说入站照旧放行、启用前先放行 SSH 和要用的端口"
assert_equals "" "$(grep 'SSH (22) allowed' <<<"${_out}")" "ufw：启用失败不说已启用"
assert_equals "rc=0" "$(tail -n 1 <<<"${_out}")" "ufw：启用失败也返回 0（ufw 已经装上，调用方不能再装与它互斥的 iptables-persistent）"
assert_equals "rc=1" "$(OU_DENY=1 run_ou y)" "ufw：入站已经默认拒绝（手工的 iptables 规则）就不问、不发 ufw 命令，返回 1 让调用方照旧装 iptables-persistent"
_out=$(OU_EXTRA=1 run_ou y)
assert_equals "ufw allow 2053/tcp|ufw allow 2053/udp|ufw allow 2083/tcp|ufw allow 80/tcp" \
    "$(sed '/^ufw --force enable/q' <<<"${_out}" | grep -E '^ufw allow (2053|2083|80)/' | LC_ALL=C sort | paste -sd'|' -)" \
    "ufw：「添加新端口」的附加端口（给 Hysteria2 的那份是 UDP）与 nginx 的 80 跳转也在启用前放行"
assert_equals "" "$(grep -E '^ +(80|2053)/tcp ' <<<"${_out}")" "ufw：启用前要放行的附加端口与 80 不列进「别的程序在听」"
assert_contains "$(OU_ACME=no run_ou y | sed '/^ufw --force enable/q')" "ufw allow 80/tcp" \
    "ufw：证书是 standalone 签的（续签时 acme.sh 自己听 80），没有 80 跳转也在启用前放行 80，不然续签被挡、到期后 TLS 协议全断"
assert_equals "" "$(OU_ACME=dns_cf run_ou y | grep 'ufw allow 80/tcp')" "ufw：DNS 签的证书续签不用 80，不多放"
assert_equals "1" "$(OU_EXTRA=1 OU_ACME=no run_ou y | grep -c 'ufw allow 80/tcp')" "ufw：80 跳转与 standalone 续签都要 80 时只放行一次"

# --- 端口跳跃菜单认 iptables：find | grep -q 在 pipefail 下会因 SIGPIPE 误判没有 ---
PH_FN=$(sed -n '/^portHoppingMenu() {/,/^}/p' install.sh)
mkdir -p "${AP_DIR}/bin" && printf '#!/bin/sh\nexit 0\n' >"${AP_DIR}/bin/iptables" && chmod +x "${AP_DIR}/bin/iptables"
phOut=$(env PH_FN="${PH_FN}" PATH="${AP_DIR}/bin:${PATH}" bash -c '
    set -o pipefail
    eval "${PH_FN}"
    for f in echoContent readPortHopping addPortHopping deletePortHoppingRules carpoolRefreshSubscribe; do eval "$f() { :; }"; done
    for i in $(seq 1 20); do echo 3 | portHoppingMenu hysteria2 >/dev/null 2>&1 || { echo "exit at try ${i}"; break; }; done
    echo done' 2>&1)
assert_equals "done" "${phOut}" "端口跳跃菜单：有 iptables 时连进 20 次都不误判退出"

# --- cron 不装推荐包（Debian 上会拉进常驻 25 端口的 exim4）；不再为 ping6 换掉系统的 iputils-ping ---
mkdir -p "${AP_DIR}"
: >"${AP_DIR}/installed"
btPkgs=$(env BT_FN="${BT_FN}" AP_DIR="${AP_DIR}" bash -c '
    eval "${BT_FN}"
    for f in echoContent t ensureCronService ensureAlpineProcps sleep debconf-set-selections; do eval "$f() { :; }"; done
    offerUfw() { return 1; }
    pgrep() { return 1; }
    crontab() { return 1; }
    ping6() { return 2; }
    dpkg-query() { return 1; }
    instRec() { shift 2; echo "$*" >>"${AP_DIR}/installed"; }
    release=debian upgrade=true installType="instRec -y install" PROXY_AGENT_DIR="${AP_DIR}"
    installBaseTools
    grep -E "cron|ping" "${AP_DIR}/installed"' 2>&1 | paste -sd'|' -)
assert_equals "--no-install-recommends cron" "${btPkgs}" "installBaseTools：cron 不带推荐包，也不再装 inetutils-ping"

# --- 确认一律走 isYesInput（裸比较不认 Y / yes，同一句提示在不同菜单行为不一样）；脚本只以 root 跑，不用 sudo（主机名解析不了时它还会打噪音） ---
assert_equals "0" "$(grep -cE '(==|!=) "[Yy]"' install.sh)" "install.sh 里没有裸的 y / Y 比较"
assert_equals "0" "$(grep -cE '(^|[^A-Za-z_-])sudo( |$)' install.sh)" "install.sh 里没有 sudo"

# --- qrencode 的包名按发行版来：Alpine 没有叫 qrencode 的包，装错名字是静默失败，账号页一直没有二维码 ---
# run_bt_qr RELEASE → 本机有没有 qrencode 都当没有，打印 installBaseTools 要装的跟二维码有关的包
run_bt_qr() {
    : >"${AP_DIR}/installed"
    env BT_FN="${BT_FN}" AP_DIR="${AP_DIR}" RELEASE="$1" bash -c '
        eval "${BT_FN}"
        for f in echoContent t ensureCronService ensureAlpineProcps sleep debconf-set-selections; do eval "$f() { :; }"; done
        offerUfw() { return 1; }
        pgrep() { return 1; }
        dpkg-query() { return 1; }
        qrencode() { return 127; }
        instRec() { shift 2; echo "$*" >>"${AP_DIR}/installed"; }
        release="${RELEASE}" upgrade=true installType="instRec -y install" PROXY_AGENT_DIR="${AP_DIR}"
        installBaseTools
        grep qrencode "${AP_DIR}/installed"' 2>&1 | paste -sd'|' -
}
assert_equals "libqrencode-tools" "$(run_bt_qr alpine)" "installBaseTools：Alpine 装 libqrencode-tools"
assert_equals "qrencode" "$(run_bt_qr debian)" "installBaseTools：其他发行版装 qrencode"

# --- 端口跳跃只给 Hysteria2；加规则时不放行区间（INPUT 看到的是 DNAT 之后的目标端口，那条放行匹配不到） ---
MT_FN=$(sed -n '/^manageTuic() {/,/^}/p;/^manageHysteria() {/,/^}/p' install.sh)
MT_DIR="${MOCK_ROOT}/managehop"
mkdir -p "${MT_DIR}"
: >"${MT_DIR}/06_hysteria2_inbounds.json"
: >"${MT_DIR}/09_tuic_inbounds.json"
run_mt() {
    env MT_FN="${MT_FN}" MT_DIR="${MT_DIR}" bash -c '
        eval "${MT_FN}"
        singBoxConfigPath="${MT_DIR}/" SINGBOX_FRAGMENT_DIR="${MT_DIR}"
        for f in echoContent singBoxTuicInstall singBoxHysteria2Install unInstallSingBox; do eval "$f() { :; }"; done
        portHoppingMenu() { echo "hop $1"; }
        echo 3 | "$0"' "$1" 2>&1
}
assert_equals "" "$(run_mt manageTuic)" "TUIC 菜单：没有端口跳跃入口（三种订阅都带不了区间，服务端 DNAT 白开）"
assert_equals "hop hysteria2" "$(run_mt manageHysteria)" "Hysteria2 菜单：端口跳跃入口还在"
# run_mh COREKIND HAS17 HAS6 CHOICE → 菜单 4 选 CHOICE 走到哪个函数
run_mh() {
    rm -rf "${MT_DIR}/x" "${MT_DIR}/s" && mkdir -p "${MT_DIR}/x" "${MT_DIR}/s"
    [[ -n "$2" ]] && : >"${MT_DIR}/x/17_hysteria_inbounds.json"
    [[ -n "$3" ]] && : >"${MT_DIR}/s/06_hysteria2_inbounds.json"
    env MT_FN="${MT_FN}" MT_DIR="${MT_DIR}" MH_CORE="$1" MH_6="$3" MH_CHOICE="$4" bash -c '
        eval "${MT_FN}"
        coreKind=${MH_CORE} XRAY_CONF_DIR="${MT_DIR}/x" SINGBOX_FRAGMENT_DIR="${MT_DIR}/s" singBoxConfigPath=
        [[ -n "${MH_6}" ]] && singBoxConfigPath="${MT_DIR}/s/"
        echoContent() { :; }; t() { :; }
        for f in xrayHysteriaInstall singBoxHysteria2Install unInstallXrayHysteria unInstallSingBox portHoppingMenu; do eval "$f() { echo $f \$*; }"; done
        echo "${MH_CHOICE}" | manageHysteria' 2>&1 | paste -sd'|' -
}
assert_equals "xrayHysteriaInstall" "$(run_mh 1 "" "" 1)" "菜单 4（Xray 机，没装）：装的是 Xray 原生的 17"
assert_equals "" "$(run_mh 1 "" "" 2)" "菜单 4（Xray 机，没装）：只有安装一项"
assert_equals "unInstallXrayHysteria|portHoppingMenu hysteria2|xrayHysteriaInstall" \
    "$({ run_mh 1 y "" 2; run_mh 1 y "" 3; run_mh 1 y "" 1; } | paste -sd'|' -)" "菜单 4（Xray 机，装着 17）：卸、跳跃、重装都对着 17"
assert_equals "unInstallSingBox hysteria2|portHoppingMenu hysteria2|xrayHysteriaInstall" \
    "$({ run_mh 1 "" y 2; run_mh 1 "" y 3; run_mh 1 "" y 1; } | paste -sd'|' -)" "菜单 4（Xray 机，旧版的旁挂 6）：照旧能卸、管跳跃，重装就换成 17"
assert_equals "singBoxHysteria2Install|unInstallSingBox hysteria2" "$({ run_mh 2 "" y 1; run_mh 2 "" y 2; } | paste -sd'|' -)" "菜单 4（sing-box 机）：照旧是 6"
rm -rf "${MT_DIR}/x" "${MT_DIR}/s"

HOP_ADD_FN=$(sed -n '/^addPortHopping() {/,/^}/p;/^portHoppingApply() {/,/^}/p;/^portHoppingRule() {/,/^}/p' install.sh)
# run_hop_add [NO_V6] → 桩掉 iptables / ip6tables，打印加规则的调用；NO_V6 非空时 ip6tables 的 nat 表不可用
run_hop_add() {
    env HOP_ADD_FN="${HOP_ADD_FN}" NO_V6="${1:-}" bash -c '
        eval "${HOP_ADD_FN}"
        echoContent() { if [[ "$2" == *NO_IPV6* ]]; then echo "notice ${2##* }"; fi; return 0; }
        t() { echo "$1"; }
        allowPort() { echo "allowPort $*"; }
        iptables() { echo "iptables $*"; }
        ip6tables() { if [[ "$*" == "-t nat -S PREROUTING" ]]; then [[ -z "${NO_V6}" ]]; else echo "ip6tables $*"; fi; }
        iptables-save() { echo "Proxy-agent_hysteria2_portHopping"; }
        netfilter-persistent() { :; }
        portHoppingBootHook() { echo "hook $*"; }
        release=debian
        echo 30000-30010 | addPortHopping hysteria2 443' 2>&1
}
_hopRule="PREROUTING -p udp --dport 30000:30010 -m addrtype --dst-type LOCAL -m comment --comment Proxy-agent_hysteria2_portHopping -j REDIRECT --to-ports 443"
assert_equals "iptables -t nat -A ${_hopRule}|ip6tables -t nat -A ${_hopRule}|hook hysteria2 on 30000 30010 443" "$(run_hop_add | paste -sd'|' -)" \
    "加端口跳跃：IPv4、IPv6 各一条，只改发给本机的包，不放行区间；挂上 sing-box 启动前的补规则钩子"
assert_equals "iptables -t nat -A ${_hopRule}|notice PORT_HOPPING_NO_IPV6|hook hysteria2 on 30000 30010 443" "$(run_hop_add no | paste -sd'|' -)" \
    "加端口跳跃：ip6tables 的 nat 表用不了时只加 IPv4，并明说"

mkdir -p "${AP_DIR}/bin" && printf '#!/bin/sh\nexit 0\n' >"${AP_DIR}/bin/iptables" && chmod +x "${AP_DIR}/bin/iptables"
phType=$(env PH_FN="${PH_FN}" PATH="${AP_DIR}/bin:${PATH}" bash -c '
    eval "${PH_FN}"
    for f in echoContent addPortHopping deletePortHoppingRules carpoolRefreshSubscribe; do eval "$f() { :; }"; done
    readPortHopping() { echo "$1"; }
    printf "x\n3\n" | portHoppingMenu hysteria2' 2>&1 | paste -sd' ' -)
assert_equals "hysteria2 hysteria2" "${phType}" "端口跳跃菜单：选错重来时协议类型不丢"

# --- doctor 查时钟：容差最小的 SS2022 是 30 秒，两台机器各偏一半就到头，15 秒起告警；只告警，取不到对时源就跳过 ---
CK_FN=$(sed -n '/^_doctorCheckClock() {/,/^}/p' install.sh)
# run_ck TRACE_TS LOCAL_TS IN_CONTAINER → 桩掉 curl / date / systemd-detect-virt，打印 状态 明细键 差值
run_ck() {
    env CK_FN="${CK_FN}" TS="$1" NOW="$2" CT="${3:-}" bash -c '
        eval "${CK_FN}"
        t() { echo "$*"; }
        _doctorRow() { echo "$2 $3"; }
        curl() { [[ -n "${TS}" ]] || return 7; printf "fl=1\nts=%s.000\nip=1.2.3.4\n" "${TS}"; }
        date() { echo "${NOW}"; }
        systemd-detect-virt() { [[ -n "${CT}" ]]; }
        _doctorCheckClock' 2>&1
}
assert_equals "pass DOCTOR_DETAIL_CLOCK_OK 14" "$(run_ck 1000 1014)" "时钟：快 14 秒不告警"
assert_equals "pass DOCTOR_DETAIL_CLOCK_OK 14" "$(run_ck 1014 1000)" "时钟：慢 14 秒不告警"
assert_equals "warn DOCTOR_DETAIL_CLOCK_DRIFT 15" "$(run_ck 1000 1015)" "时钟：差 15 秒告警"
assert_equals "warn DOCTOR_DETAIL_CLOCK_DRIFT 300" "$(run_ck 1300 1000)" "时钟：慢的方向一样告警"
assert_equals "warn DOCTOR_DETAIL_CLOCK_DRIFT_CONTAINER 300" "$(run_ck 1000 1300 yes)" "时钟：容器里提示去宿主机校"
assert_equals "skip unreachable / timeout" "$(run_ck "" 1000)" "时钟：取不到对时源就跳过，不告警"

# --- 已有证书也要对得上私钥：不查的话写完配置内核才起不来，那时服务已停 ---
IT_FN=$(sed -n '/^installTLS() {/,/^}/p' install.sh)
IT_DIR="${MOCK_ROOT}/installtls"
mkdir -p "${IT_DIR}/tls"
echo cert >"${IT_DIR}/tls/a.example.crt"
echo key >"${IT_DIR}/tls/a.example.key"
# run_it MATCH_RC → verifyCertKeyMatch 返回 MATCH_RC；走完打印 finished 和退出码
run_it() {
    env IT_FN="${IT_FN}" IT_DIR="${IT_DIR}" MATCH_RC="$1" HOME="${IT_DIR}" bash -c '
        eval "${IT_FN}"
        for f in echoContent readAcmeTLS renewalTLS verifyCertExpiry; do eval "$f() { :; }"; done
        verifyCertKeyMatch() { return "${MATCH_RC}"; }
        TLS_DIR="${IT_DIR}/tls" domain=a.example lastInstallationConfig=true
        installTLS 3
        echo finished' 2>&1
    echo "rc=$?"
}
assert_equals "finished|rc=0" "$(run_it 0 | paste -sd'|' -)" "已有证书且匹配：安装接着走"
assert_equals "rc=1" "$(run_it 1 | paste -sd'|' -)" "已有证书与私钥不匹配：退出（还在保护区间内，旧服务会拉回来）"

# --- 协议卸载带走跳跃规则：iptables 按标记删；firewalld 只能按目标端口认，读不到端口就不动 ---
RH_FN=$(sed -n '/^firewallForwardPortSpecs() {/,/^}/p;/^readPortHopping() {/,/^}/p;/^deletePortHoppingRules() {/,/^}/p;/^removeProtocolPortHopping() {/,/^}/p' install.sh)
assert_equals "30000-31000" "$(env RH_FN="${RH_FN}" bash -c 'eval "${RH_FN}"; release=debian
    iptables-save() {
        echo "-A PREROUTING -p udp -m udp --dport 30000:31000 -m comment --comment Proxy-agent_hysteria2_portHopping -j DNAT --to-destination :443"
        echo "-A PREROUTING -p udp -m udp --dport 30000:31000 -m addrtype --dst-type LOCAL -m comment --comment Proxy-agent_hysteria2_portHopping -j REDIRECT --to-ports 443"
    }
    readPortHopping hysteria2 443; echo "${hysteria2PortHopping}"')" "读跳跃区间：同一标记有两条规则时只认一条（两行拼进订阅，链接断行、Clash 的 YAML 不合法）"
RH_DIR="${MOCK_ROOT}/hoprm"
mkdir -p "${RH_DIR}"
echo '{"inbounds":[{"listen_port":443}]}' >"${RH_DIR}/06.json"
# run_rh_ipt TYPE FRAGMENT [SAVED] → iptables 第 2、4 条、ip6tables 第 1 条是 hysteria2 的跳跃规则；打印删除与保存的调用。
# SAVED 是 iptables-save 里那条规则，默认是旧版的 DNAT 写法
run_rh_ipt() {
    env RH_FN="${RH_FN}" RH_SAVED="${3:--A PREROUTING -p udp -m udp --dport 30000:30010 -m comment --comment Proxy-agent_hysteria2_portHopping -j DNAT --to-destination :443}" bash -c '
        eval "${RH_FN}"
        iptables-save() { echo "${RH_SAVED}"; }
        iptables() {
            if [[ "$*" == *--line-numbers* ]]; then
                printf "1 DNAT mine\n2 DNAT /* Proxy-agent_hysteria2_portHopping */\n3 DNAT mine\n4 DNAT /* Proxy-agent_hysteria2_portHopping */\n"
            else
                echo "iptables $*"
            fi
        }
        ip6tables() {
            if [[ "$*" == *--line-numbers* ]]; then
                printf "1 REDIRECT /* Proxy-agent_hysteria2_portHopping */\n2 DNAT mine\n"
            else
                echo "ip6tables $*"
            fi
        }
        exec 3>&1
        netfilter-persistent() { echo "persist $*" >&3; }
        portHoppingBootHook() { :; }
        release=debian
        removeProtocolPortHopping "$0" "$1"' "$1" "$2" 2>&1 | paste -sd'|' -
}
_rhDel="iptables -t nat -D PREROUTING 4|iptables -t nat -D PREROUTING 2|ip6tables -t nat -D PREROUTING 1|persist save"
assert_equals "${_rhDel}" "$(run_rh_ipt hysteria2 "${RH_DIR}/06.json")" \
    "iptables：IPv4、IPv6 都只删带标记的跳跃规则，行号降序，再保存一次"
assert_equals "${_rhDel}" "$(run_rh_ipt hysteria2 "${RH_DIR}/missing.json")" \
    "iptables：片段没了也能按标记收"
assert_equals "${_rhDel}" "$(run_rh_ipt hysteria2 "${RH_DIR}/06.json" "-A PREROUTING -p udp -m udp --dport 30000:30010 -m addrtype --dst-type LOCAL -m comment --comment Proxy-agent_hysteria2_portHopping -j REDIRECT --to-ports 443")" \
    "iptables：新写法（多了 addrtype）的区间也读得出来"
assert_equals "" "$(run_rh_ipt tuic "${RH_DIR}/06.json")" "iptables：这个协议没有跳跃规则就什么都不动"
# run_rh_fw FRAGMENT → firewalld 桩：两条指向 443 的跳跃、一条用户自己指向 4430 的转发；删除调用打到 stderr（真代码把 stdout 丢了）
run_rh_fw() {
    env RH_FN="${RH_FN}" RH_RICH="${RH_RICH:-}" RH_LIST="${RH_LIST:-port=30000:proto=udp:toport=443:toaddr=\nport=30001:proto=udp:toport=443:toaddr=\nport=8080:proto=tcp:toport=4430:toaddr=\n}" bash -c '
        eval "${RH_FN}"
        systemctl() { return 0; }
        firewall-cmd() {
            case "$*" in
                --list-forward-ports) printf "%b" "${RH_LIST}" ;;
                --list-rich-rules) printf "%b" "${RH_RICH}" ;;
                *remove-forward-port* | *remove-rich-rule*) echo "$*" >&2 ;;
            esac
        }
        release=centos
        removeProtocolPortHopping hysteria2 "$0"' "$1" 2>&1 | paste -sd'|' -
}
assert_equals "--permanent --remove-forward-port=port=30000:proto=udp:toport=443|--permanent --remove-forward-port=port=30001:proto=udp:toport=443" \
    "$(run_rh_fw "${RH_DIR}/06.json")" "firewalld：只删指向这个协议端口的转发，4430 不是 443"
assert_equals "" "$(run_rh_fw "${RH_DIR}/missing.json")" "firewalld：读不到目标端口就不动（空端口的 toport= 会匹配到用户自己的转发）"
# 现在一条区间；转发到别的主机的（toaddr 非空）不是跳跃规则
assert_equals "--permanent --remove-forward-port=port=30000-30999:proto=udp:toport=443" \
    "$(RH_LIST='port=30000-30999:proto=udp:toport=443:toaddr=\nport=40000:proto=udp:toport=443:toaddr=10.0.0.2\n' run_rh_fw "${RH_DIR}/06.json")" "firewalld：区间规则一条删掉，转发到别的主机的不动"
# IPv6 那条是富规则：只删指向这个协议端口、没有 to-addr 的
_rich='rule family="ipv6" forward-port port="30000-30999" protocol="udp" to-port="443"'
assert_equals "--permanent --remove-forward-port=port=30000-30999:proto=udp:toport=443|--permanent --remove-rich-rule=${_rich}" \
    "$(RH_LIST='port=30000-30999:proto=udp:toport=443:toaddr=\n' RH_RICH="${_rich}"'\nrule family="ipv6" forward-port port="40000-40009" protocol="udp" to-port="443" to-addr="fd00::2"\nrule family="ipv6" forward-port port="50000-50009" protocol="udp" to-port="4430"\n' run_rh_fw "${RH_DIR}/06.json")" \
    "firewalld：IPv6 富规则一起删，转发到别的主机的、指向别的端口的不动"
# 加规则：一条区间，不开 masquerade（本机转发用不着，开了还会顺带打开 ip_forward）
AF_FN=$(sed -n '/^addFirewalldPortHopping() {/,/^}/p;/^firewallHopRichRule() {/,/^}/p' install.sh)
assert_equals "--permanent --add-forward-port=port=30000-30999:proto=udp:toport=443|--permanent --add-rich-rule=${_rich}|--reload" \
    "$(env AF_FN="${AF_FN}" bash -c 'eval "${AF_FN}"; firewall-cmd() { echo "$*"; }; addFirewalldPortHopping 30000 30999 443' | paste -sd'|' -)" "firewalld 加跳跃：IPv4 一条区间、IPv6 一条富规则，再 reload"
assert_equals "--permanent --add-forward-port=port=30000-30999:proto=udp:toport=443|notice PORT_HOPPING_NO_IPV6|--reload|rc=0" \
    "$(env AF_FN="${AF_FN}" bash -c 'eval "${AF_FN}"
        firewall-cmd() { [[ "$*" == *add-rich-rule* ]] && return 1; echo "$*"; }
        echoContent() { echo "notice ${2##* }"; }; t() { echo "$1"; }
        addFirewalldPortHopping 30000 30999 443; echo "rc=$?"' | paste -sd'|' -)" "firewalld 加跳跃：IPv6 富规则加不上时明说，IPv4 的照常生效"
assert_equals "" "$(grep -n 'add-masquerade' install.sh)" "端口跳跃不开 masquerade"
# installNginxTools：装不上要返回 1 并说明，不能让安装流程走到起 nginx 时才报「启动失败」
NT_FN=$(sed -n '/^installNginxTools() {/,/^}/p' install.sh)
run_nt() {
    env NT_FN="${NT_FN}" NT_RC="$1" bash -c '
        eval "${NT_FN}"
        release=debian; installType=nt_install
        nt_install() { return "${NT_RC}"; }
        addNginxAptRepo() { :; }
        echoContent() { echo "$2"; }; t() { echo "$1"; }; bootStartup() { echo "bootStartup $1"; }
        installNginxTools; echo "rc=$?"' 2>&1 | paste -sd'|' -
}
assert_equals " ---> NGINX_INSTALL_FAILED|rc=1" "$(run_nt 100)" "installNginxTools：包没装上返回 1 并说明，不设开机自启"
assert_equals "bootStartup nginx|rc=0" "$(run_nt 0)" "installNginxTools：装上了照常设开机自启"

# --- 卸载收回带标记的放行：没标记的是用户自己的；ufw、firewalld 认不出，列出来不动 ---
RF_FN=$(sed -n '/^sshListenPorts() {/,/^}/p;/^isOwnRuleOnSshPort() {/,/^}/p;/^removeOwnFirewallRules() {/,/^}/p' install.sh)
# run_rf IPT_LIST NFT_LIST [SSH_LISTEN] [SSH_CONFIG] [SSH_CONNECTION] → 桩掉 iptables / nft / ss / sshd，打印删除、保存与保留提示；
# RF_ARG 是传给 removeOwnFirewallRules 的 PORT/PROTO
run_rf() {
    env -u SSH_CONNECTION RF_FN="${RF_FN}" IPT="$1" IPT6="${IPT6:-}" RF_ARG="${RF_ARG:-}" NFT="$2" SSH_LISTEN="${3:-}" SSH_CONFIG="${4:-}" ${5:+SSH_CONNECTION="$5"} bash -c '
        eval "${RF_FN}"
        t() { echo "$1"; }
        echoContent() { echo "$2"; }
        ss() { [[ -n "${SSH_LISTEN}" ]] && echo "LISTEN 0 128 0.0.0.0:${SSH_LISTEN} 0.0.0.0:* users:((\"sshd\",pid=1,fd=3))"; echo "LISTEN 0 128 0.0.0.0:443 0.0.0.0:* users:((\"xray\",pid=2,fd=3))"; }
        sshd() { [[ -n "${SSH_CONFIG}" ]] && printf "port %s\naddressfamily any\n" "${SSH_CONFIG}"; return 0; }
        iptables() { if [[ "$*" == *--line-numbers* ]]; then printf "%b" "${IPT}"; else echo "iptables $*"; fi; }
        ip6tables() { if [[ "$*" == *--line-numbers* ]]; then printf "%b" "${IPT6:-}"; else echo "ip6tables $*"; fi; }
        exec 3>&1
        netfilter-persistent() { echo "persist $*" >&3; }
        nft() {
            case "$*" in
                "list chain inet filter input") ;;
                "-a list chain inet filter input") printf "%b" "${NFT}" ;;
                *) echo "nft $*" ;;
            esac
        }
        systemctl() { return 1; }
        removeOwnFirewallRules ${RF_ARG:+"${RF_ARG}"}' 2>&1 | paste -sd'|' -
}
RF_IPT='num target\n1 ACCEPT tcp dpt:22 /* ssh */\n2 ACCEPT udp dpt:443 /* allow 443/udp(Proxy-agent) */\n3 ACCEPT tcp dpt:80\n4 ACCEPT tcp dpt:443 /* allow 443/tcp(Proxy-agent) */\n'
RF_NFT='\t\ttcp dport 22 accept comment "mine" # handle 3\n\t\tip saddr 0.0.0.0/0 tcp dport 443 counter packets 0 bytes 0 accept comment "allow 443/tcp(Proxy-agent)" # handle 7\n'
assert_equals "iptables -D INPUT 4|iptables -D INPUT 2|persist save|nft delete rule inet filter input handle 7" "$(run_rf "${RF_IPT}" "${RF_NFT}")" \
    "卸载：iptables、nft 里带标记的放行都收回，行号降序，用户自己的规则不动"
assert_equals "" "$(run_rf 'num target\n1 ACCEPT tcp dpt:22 /* ssh */\n' '\t\ttcp dport 22 accept comment "mine" # handle 3\n')" "卸载：没有带标记的规则就不删也不保存"
RF_IPT_SSH='num target\n1 ACCEPT tcp dpt:2222 /* allow 2222/tcp(Proxy-agent) */\n2 ACCEPT tcp dpt:443 /* allow 443/tcp(Proxy-agent) */\n3 ACCEPT udp dpt:2222 /* allow 2222/udp(Proxy-agent) */\n'
RF_NFT_SSH='\t\tip saddr 0.0.0.0/0 tcp dport 2222 counter accept comment "allow 2222/tcp(Proxy-agent)" # handle 8\n\t\tip saddr 0.0.0.0/0 tcp dport 443 counter accept comment "allow 443/tcp(Proxy-agent)" # handle 9\n'
RF_KEEP="iptables -D INPUT 3|iptables -D INPUT 2| ---> UNINSTALL_KEEP_SSH_RULE|persist save| ---> UNINSTALL_KEEP_SSH_RULE|nft delete rule inet filter input handle 9"
assert_equals "${RF_KEEP}" "$(run_rf "${RF_IPT_SSH}" "${RF_NFT_SSH}" 2222)" "卸载：sshd 在听的端口的放行留着（只留 tcp），其余照收"
assert_equals "${RF_KEEP}" "$(run_rf "${RF_IPT_SSH}" "${RF_NFT_SSH}" "" 2222)" "卸载：ss 看不到 sshd（ssh.socket）时按 sshd -T 认"
assert_equals "${RF_KEEP}" "$(run_rf "${RF_IPT_SSH}" "${RF_NFT_SSH}" "" "" "1.2.3.4 5555 10.0.0.1 2222")" "卸载：这条 SSH 连接自己的端口也算"
assert_equals "iptables -D INPUT 4|iptables -D INPUT 2|ip6tables -D INPUT 1|persist save" \
    "$(IPT6='num target\n1 ACCEPT tcp dpt:443 /* allow 443/tcp(Proxy-agent) */\n' run_rf "${RF_IPT}" "")" "卸载：ip6tables 里带标记的放行也收回"
assert_equals "iptables -D INPUT 4|persist save|nft delete rule inet filter input handle 7" "$(RF_ARG=443/tcp run_rf "${RF_IPT}" "${RF_NFT}")" \
    "收回一个端口：只删这个端口、这个协议带标记的放行"
assert_equals "" "$(RF_ARG=44/tcp run_rf "${RF_IPT}" "${RF_NFT}")" "收回一个端口：44 不会连带删掉 443"

# --- 链式入站换端口或卸载：带标记的收回，ufw、firewalld 上删 allowPort 加的那一条；没删到、端口又不再用时提示 ---
CR_FN=$(sed -n '/^chainReleasePort() {/,/^}/p' install.sh)
# run_cr UFW_STATUS FIREWALLD_RC REVOKE_RC PORT SOURCE [NEW_PORT] → 桩掉收回、revokePort、ufw 与 systemctl，打印调用、提示与返回值
run_cr() {
    env CR_FN="${CR_FN}" UFW_STATUS="$1" FWD_RC="$2" REVOKE_RC="$3" UFW_I18N="${UFW_I18N}" bash -c '
        eval "${CR_FN}"; eval "${UFW_I18N}"
        t() { echo "$1 $2"; }
        echoContent() { echo "$2"; }
        removeOwnFirewallRules() { echo "remove $1"; }
        revokePort() { echo "revoke $1 $2 ${3:-any}"; return "${REVOKE_RC}"; }
        ufw() { echo "${UFW_STATUS}" | ufwI18n; }
        systemctl() { return "${FWD_RC}"; }
        chainReleasePort "$@"; echo "rc=$?"' _ "${@:4}" 2>&1 | paste -sd'|' -
}
assert_equals "remove 5000/tcp|revoke 5000 tcp 203.0.113.9|rc=0" "$(run_cr 'Status: active' 1 0 5000 203.0.113.9)" \
    "收回链式端口（ufw）：带标记的照收，ufw 上按端口与来源删那一条，删到了不提示"
assert_equals "remove 5000/tcp|revoke 5000 tcp any| ---> CHAIN_PORT_RULE_NOT_FOUND 5000|rc=0" "$(run_cr 'Status: active' 1 1 5000 '')" \
    "收回链式端口（ufw，没找到那一条）：提示用户自己查"
assert_contains "$(LANGUAGE=zh_CN run_cr 'Status: active' 1 1 5000 '')" "CHAIN_PORT_RULE_NOT_FOUND 5000" "收回链式端口：会话语言是中文时照样认出 ufw 开着、照样提示"
assert_equals "remove 5000/tcp|revoke 5000 tcp any|rc=0" "$(run_cr 'Status: active' 1 1 5000 '' 5000)" "收回链式端口（重配同一端口，没找到那一条）：端口还在用，不提示"
assert_equals "remove 5000/tcp|revoke 5000 tcp any| ---> CHAIN_PORT_RULE_NOT_FOUND 5000|rc=0" "$(run_cr 'Status: inactive' 0 1 5000 '' 6000)" \
    "收回链式端口（firewalld，换了端口、没找到那一条）：提示"
assert_equals "remove 5000/tcp|revoke 5000 tcp any|rc=0" "$(run_cr 'Status: inactive' 1 1 5000 '')" "收回链式端口（iptables / nft）：收回带标记的就够了，不提示"

# --- revokePort：只删 allowPort 同样参数加的那一条（ufw 整行、firewalld 整项），同端口的别的规则不碰 ---
RP_FN=$(sed -n '/^revokePort() {/,/^}/p;/^ipv6Hex() {/,/^}/p;/^firewalldRichRule() {/,/^}/p;/^allowPort() {/,/^}/p;/^debPackageInstalled() {/,/^}/p;/^inboundDefaultDenies() {/,/^}/p' install.sh)
RP_DIR="${MOCK_ROOT}/revokeport"
# run_rp UFW FIREWALLD CODE → UFW 是 ufw 的状态（active / inactive / alpine 为 OpenRC 上开着，空为没装），FIREWALLD 非空为在跑；
# 规则存在 RP_DIR 的 ufw（show added 的命令原文）、ports、rich 里，桩出的 ufw / firewall-cmd 照真的加删，加删记在 stderr（被测函数会丢掉 stdout）。打印改动、提示与 CODE 的输出
run_rp() {
    env RP_FN="${RP_FN}" RP_DIR="${RP_DIR}" UFW="$1" FWD="$2" RP_SSH="${RP_SSH:-}" RP_UFW_FAIL="${RP_UFW_FAIL:-}" bash -c '
        set -o pipefail
        eval "${RP_FN}"
        t() { echo "$1"; }
        echoContent() { [[ "$1" != yellow ]] || echo "yellow:$2"; }
        sshListenPorts() { [[ -z "${RP_SSH}" ]] || echo "${RP_SSH}"; echo 22; }
        checkUFWAllowPort() { :; }; checkFirewalldAllowPort() { :; }
        dpkg-query() { [[ -n "${UFW}" && "${UFW}" != alpine && "$4" == ufw ]] && printf "install ok installed"; }
        rc-update() { [[ "${UFW}" == alpine ]] && echo "                  ufw | boot"; }
        systemctl() {
            [[ -n "${FWD}" && "$*" == *firewalld* ]] || return 3
            [[ "$1" == status ]] && echo "   Active: active (running)"
            return 0
        }
        has() { grep -xF -- "$2" "${RP_DIR}/$1" >/dev/null; }
        drop() { grep -vxF -- "$2" "${RP_DIR}/$1" >"${RP_DIR}/tmp"; cat "${RP_DIR}/tmp" >"${RP_DIR}/$1"; }
        if [[ -n "${UFW}" ]]; then
            ufw() {
                local line
                case "$1" in
                    status) [[ "${UFW}" == inactive ]] && echo "Status: inactive" || echo "Status: active" ;;
                    show) echo "Added user rules (see '"'"'ufw status'"'"' for running firewall):"; cat "${RP_DIR}/ufw" ;;
                    allow) line="ufw $*"; has ufw "${line}" || echo "${line}" >>"${RP_DIR}/ufw"; echo "${line}" >&2 ;;
                    delete) shift; line="ufw $*"; echo "ufw delete $*" >&2; has ufw "${line}" && drop ufw "${line}"; [[ -z "${RP_UFW_FAIL}" ]] ;;
                esac
            }
        fi
        firewall-cmd() {
            local a
            for a in "$@"; do
                case "${a}" in
                    --permanent) ;;
                    --list-ports) paste -sd" " - <"${RP_DIR}/ports" ;;
                    --list-rich-rules) cat "${RP_DIR}/rich" ;;
                    --query-rich-rule=*) has rich "${a#*=}" || return 1 ;;
                    --add-rich-rule=*) echo "${a#*=}" >>"${RP_DIR}/rich"; echo "fw ${a}" >&2 ;;
                    --add-port=*) echo "${a#*=}" >>"${RP_DIR}/ports"; echo "fw ${a}" >&2 ;;
                    --remove-rich-rule=*) has rich "${a#*=}" && drop rich "${a#*=}"; echo "fw ${a}" >&2 ;;
                    --remove-port=*) has ports "${a#*=}" && drop ports "${a#*=}"; echo "fw ${a}" >&2 ;;
                    --reload) echo "fw reload" >&2 ;;
                    *) return 2 ;;
                esac
            done
        }
        eval "$0"' "$3" 2>&1 | paste -sd'|' -
}
# rp_reset UFW_RULES PORTS RICH → 每个参数一行一条
rp_reset() { rm -rf "${RP_DIR}" && mkdir -p "${RP_DIR}" && printf '%b' "$1" >"${RP_DIR}/ufw" && printf '%b' "$2" >"${RP_DIR}/ports" && printf '%b' "$3" >"${RP_DIR}/rich"; }
RP_UFW='ufw allow 443/tcp\nufw allow 8443/tcp\nufw allow 5000/udp\nufw allow 5000\nufw limit 5000/tcp\nufw allow from 198.51.100.1 to any port 5000 proto tcp\nufw allow from 203.0.113.9 to any port 5000 proto tcp\n'
rp_reset "${RP_UFW}" '' ''
assert_equals "rc=1" "$(run_rp active '' 'revokePort 5000 tcp; echo rc=$?')" "ufw：同端口只有 UDP、不带协议、limit、限来源的规则时，不限来源的那一条算没找到，什么都不删"
assert_equals "$(printf '%b' "${RP_UFW}")" "$(cat "${RP_DIR}/ufw")" "ufw：没找到时一条规则都没动"
assert_equals "ufw delete allow from 203.0.113.9 to any port 5000 proto tcp|rc=0|0|6" \
    "$(run_rp active '' 'revokePort 5000 tcp 203.0.113.9; echo rc=$?')|$(grep -c '203.0.113.9' "${RP_DIR}/ufw")|$(wc -l <"${RP_DIR}/ufw" | tr -d ' ')" \
    "ufw：限来源的按来源删那一条，别的来源、别的形状都留着"
assert_equals "ufw delete allow 443/tcp|rc=0|1" "$(run_rp inactive '' 'revokePort 443 tcp; echo rc=$?')|$(grep -cx 'ufw allow 8443/tcp' "${RP_DIR}/ufw")" \
    "ufw 关着也删存着的那一条；删 443 不连带 8443"
assert_equals "ufw delete allow 8443/tcp|rc=1" "$(RP_UFW_FAIL=1 run_rp active '' 'revokePort 8443 tcp; echo rc=$?')" "ufw 删失败：返回 1，调用方照没删到处理"
# ufw 0.36.2 实测把 IPv6 来源记成小写压缩的写法；存下的来源是用户输入的原文（大写、带前导零）时也要认得出
rp_reset 'ufw allow from 2001:db8::1 to any port 5000 proto tcp\nufw allow from 2001:db8::2 to any port 5000 proto tcp\nufw allow from 2001:db8::1 to any port 5001 proto tcp\n' '' ''
assert_equals "ufw delete allow from 2001:db8::1 to any port 5000 proto tcp|rc=0|ufw allow from 2001:db8::2 to any port 5000 proto tcp|ufw allow from 2001:db8::1 to any port 5001 proto tcp" \
    "$(run_rp active '' 'revokePort 5000 tcp 2001:0DB8:0::0001; echo rc=$?')|$(paste -sd'|' "${RP_DIR}/ufw")" \
    "ufw：IPv6 来源写法和 ufw 记的不一样也收得掉，别的来源、别的端口留着"
assert_equals "rc=1|2" "$(run_rp active '' 'revokePort 5000 tcp 2001:db8::9; echo rc=$?')|$(wc -l <"${RP_DIR}/ufw" | tr -d ' ')" "ufw：没有这个 IPv6 来源的规则时算没找到，什么都不删"
rp_reset 'ufw allow 2222/tcp\n' '' ''
assert_equals "yellow: ---> UNINSTALL_KEEP_SSH_RULE|rc=0|ufw allow 2222/tcp" "$(RP_SSH=2222 run_rp active '' 'revokePort 2222 tcp; echo rc=$?')|$(cat "${RP_DIR}/ufw")" \
    "sshd 在用的端口：找到了也留着，说一声"
assert_equals "rc=1" "$(RP_SSH=2222 run_rp active '' 'revokePort 3333 tcp; echo rc=$?')" "sshd 在用别的端口、这个端口没有那一条：不提 sshd"
rp_reset '' '443/tcp\n8443/tcp\n50000-50100/tcp\n' 'rule family="ipv4" source address="198.51.100.1" port protocol="tcp" port="9443" accept\nrule family="ipv6" source address="2001:db8::1" port protocol="tcp" port="9443" accept\n'
assert_equals "rc=1|3" "$(run_rp '' on 'revokePort 50050 tcp; echo rc=$?')|$(wc -l <"${RP_DIR}/ports" | tr -d ' ')" "firewalld：落在用户端口区间里的不算那一条，不删（删了会拆开区间）"
assert_equals "rc=1" "$(run_rp '' on 'revokePort 844 tcp; echo rc=$?')" "firewalld：只有 8443/tcp 时 844 算没找到（整项比，不按子串）"
assert_equals "fw --remove-port=443/tcp|fw reload|rc=0|8443/tcp 50000-50100/tcp" "$(run_rp '' on 'revokePort 443 tcp; echo rc=$?')|$(paste -sd' ' - <"${RP_DIR}/ports")" \
    "firewalld：不限来源的按端口整项删再 reload，8443 不动"
assert_equals "fw --remove-rich-rule=rule family=\"ipv6\" source address=\"2001:db8::1\" port protocol=\"tcp\" port=\"9443\" accept|fw reload|rc=0|198.51.100.1" \
    "$(run_rp '' on 'revokePort 9443 tcp 2001:db8::1; echo rc=$?')|$(grep -o 'address="[^"]*"' "${RP_DIR}/rich" | cut -d'"' -f2)" \
    "firewalld：IPv6 来源按 family=ipv6 的 rich rule 删，另一条来源的留着"
assert_equals "rc=1" "$(run_rp '' '' 'revokePort 443 tcp; echo rc=$?')" "ufw 没装、firewalld 没在跑：返回 1"
# 放行再收回要回到原样：revokePort 认的形状必须和 allowPort 加的一致
for _rp in "active|" "active|203.0.113.9" "alpine|203.0.113.9" "alpine|2001:db8::2" "|" "|203.0.113.9" "|2001:db8::2"; do
    _ufw=${_rp%%|*} _src=${_rp#*|} _fwd=on
    [[ -n "${_ufw}" ]] && _fwd=
    rp_reset 'ufw allow 22/tcp\n' '22/tcp\n' ''
    _out=$(run_rp "${_ufw}" "${_fwd}" "allowPort 41000 tcp ${_src}; revokePort 41000 tcp ${_src}; echo rc=\$?")
    assert_equals "rc=0|ufw allow 22/tcp|22/tcp|" "${_out##*|}|$(cat "${RP_DIR}/ufw")|$(cat "${RP_DIR}/ports")|$(cat "${RP_DIR}/rich")" \
        "放行再收回（${_ufw:-firewalld}，来源 ${_src:-不限}）：规则回到原样"
done
assert_contains "$(rp_reset '' '' ''; run_rp alpine '' 'allowPort 41000 tcp 203.0.113.9')" "ufw allow from 203.0.113.9 to any port 41000 proto tcp" \
    "Alpine 上的 ufw 也按来源放行"
# firewallDefaultDenies 判的必须是 allowPort 会用的那个防火墙：两边第一层分支的条件逐行相同
_fwConds() { sed -n "/^$1() {/,/^}/p" install.sh | awk '/^    fi$/ {exit} /^    (if|elif) / {sub(/^    (if|elif) /, ""); print}'; }
assert_equals "4|$(_fwConds allowPort)" "$(_fwConds firewallDefaultDenies | wc -l | tr -d ' ')|$(_fwConds firewallDefaultDenies)" \
    "firewallDefaultDenies 与 allowPort 按同样的顺序认防火墙（四支条件逐行相同）"
FD_FN=$(sed -n '/^firewallDefaultDenies() {/,/^}/p;/^debPackageInstalled() {/,/^}/p' install.sh)
# run_fd UFW_SOURCE VERBOSE → UFW_SOURCE 是 deb 或 alpine，ufw status verbose 打印 VERBOSE；打印 firewallDefaultDenies 的返回值
run_fd() {
    env FD_FN="${FD_FN}" SRC="$1" VERBOSE="$2" UFW_I18N="${UFW_I18N}" bash -c 'set -o pipefail; eval "${FD_FN}"; eval "${UFW_I18N}"
        dpkg-query() { [[ "${SRC}" == deb ]] && printf "install ok installed"; }
        rc-update() { [[ "${SRC}" == alpine ]] && echo "                  ufw | default"; }
        systemctl() { return 3; }
        ufw() { printf "%b\n" "${VERBOSE}" | ufwI18n; }
        firewallDefaultDenies; echo "rc=$?"'
}
assert_equals "rc=0|rc=1|rc=0|rc=1" "$(run_fd alpine 'Status: active\nDefault: deny (incoming), allow (outgoing)')|$(run_fd alpine 'Status: inactive')|$(run_fd deb 'Status: active\nDefault: reject (incoming), allow (outgoing)')|$(run_fd deb 'Status: active\nDefault: allow (incoming), allow (outgoing)')" \
    "firewallDefaultDenies：Alpine（OpenRC）与 Debian 上的 ufw 开着且默认拒绝才算，关着或默认放行不算"
assert_equals "rc=0" "$(LANGUAGE=zh_CN run_fd deb 'Status: active\nDefault: deny (incoming), allow (outgoing)')" \
    "firewallDefaultDenies：会话语言是中文（ufw 打「状态： 激活」）时照样认出开着且默认拒绝"

run_fw_owner() {
    env OWNER="$1" FUNCS="$(sed -n '/^allowPort() {/,/^}/p;/^firewallDefaultDenies() {/,/^}/p' install.sh)" bash -c '
        set -o pipefail; eval "${FUNCS}"
        debPackageInstalled() { [[ "$1" == ufw || "$1" == "${OWNER}" ]]; }
        rc-update() { return 1; }
        ufw() { [[ "$1" == status ]] && echo "Status: inactive"; }
        systemctl() {
            case "$*:${OWNER}" in
                "status firewalld:firewalld") echo "active (running)" ;;
                "is-active --quiet nftables:nftables") return 0 ;;
                "status netfilter-persistent:netfilter-persistent") echo "active (exited)" ;;
                *) return 3 ;;
            esac
        }
        firewall-cmd() {
            case "$1" in
                --add-port=*) echo "firewalld ${1#*=}" ;;
                --get-default-zone) echo public ;;
                --permanent) echo DROP ;;
            esac
        }
        checkFirewalldAllowPort() { :; }
        nft() { echo "policy drop"; }; iptables() { echo "-P INPUT DROP"; }
        allowPortNft() { echo "nftables $1/$2"; }; allowPortIptables() { echo "netfilter-persistent $1/$2"; }
        inboundDefaultDenies() { return 1; }
        allowPort 8443 udp
        firewallDefaultDenies; echo "denies=$?"' | paste -sd'|' -
}
for _owner in firewalld nftables netfilter-persistent; do
    assert_equals "${_owner} 8443/udp|denies=0" "$(run_fw_owner "${_owner}")" "ufw 未启用：由 ${_owner} 放行并判断默认入站策略"
done

# --- allowPort 的 nft 与 iptables 分支 ---
FW_FNS=$(sed -n '/^allowPortNft() {/,/^}/p;/^nftSaveOwnRules() {/,/^}/p;/^nftablesConfFile() {/,/^}/p;/^allowPortIptables() {/,/^}/p;/^ipv6Hex() {/,/^}/p' install.sh)
assert_equals "5" "$(grep -c '^[a-zA-Z0-9]*() {$' <<<"${FW_FNS}")" "allowPort：抽到 nft、iptables 两个分支的五个函数"
FW_DIR="${MOCK_ROOT}/allowport-nft"
FW_CONF="${FW_DIR}/nftables.conf"
# run_fw LIVE CHECK_RC CMD → 桩掉 nft（list 打印 LIVE、-c 返回 CHECK_RC、其余逐个参数记下）、iptables / ip6tables、netfilter-persistent
run_fw() {
    env FW_FNS="${FW_FNS}" FW_CONF="${FW_CONF}" LIVE="$1" CHECK_RC="$2" FW_CMD="$3" bash -c '
        eval "${FW_FNS}"
        t() { echo "$1"; }
        echoContent() { [[ "$1" != yellow ]] || echo "$2"; }
        systemctl() { echo "{ path=/usr/sbin/nft ; argv[]=/usr/sbin/nft -f ${FW_CONF} ; ignore_errors=no }"; }
        nft() {
            case "$1 $2" in
                "list chain") printf "%b" "${LIVE}" ;;
                "-c -f") return "${CHECK_RC}" ;;
                *) printf "nft"; printf " [%s]" "$@"; echo ;;
            esac
        }
        iptables() { [[ "$1" == -C ]] && return 1; echo "iptables $*"; }
        ip6tables() { [[ "$1" == -C ]] && return 1; echo "ip6tables $*"; }
        netfilter-persistent() { echo "persist $*"; }
        eval "${FW_CMD}"' 2>&1 | grep -v '^$' | paste -sd'|' -
}
rm -rf "${FW_DIR}" && mkdir -p "${FW_DIR}"
FW_ADMIN=$'flush ruleset\n# admin\ntable inet filter {\n\tchain input {\n\t\ttype filter hook input priority filter; policy drop;\n\t}\n}'
printf '%s\n' "${FW_ADMIN}" >"${FW_CONF}"
assert_equals 'nft [insert] [rule] [inet] [filter] [input] [tcp] [dport] [8443] [counter] [accept] [comment] ["allow 8443/tcp(Proxy-agent)"]' \
    "$(run_fw "" 0 'allowPortNft 8443 tcp')" "nft：注释套了引号（不套 nft 报语法错误），不限来源不写 saddr（ip saddr 只匹配 IPv4）"
assert_contains "$(run_fw "" 0 'allowPortNft 9443 tcp 2001:DB8::1')" "[ip6] [saddr] [2001:DB8::1] [tcp]" "nft：IPv6 来源用 ip6 saddr"
assert_contains "$(run_fw "" 0 'allowPortNft 9443 tcp 1.2.3.4')" "[ip] [saddr] [1.2.3.4] [tcp]" "nft：IPv4 来源用 ip saddr，不拼 /32"
assert_contains "$(run_fw "" 0 'allowPortNft 20000:30000 udp')" "[udp] [dport] [20000-30000]" "nft：端口区间写成 a-b"
FW_LIVE_V6='\t\tip6 saddr 2001:db8::1 tcp dport 9443 counter packets 3 bytes 180 accept comment "allow 9443/tcp(Proxy-agent)"\n'
assert_equals "" "$(run_fw "${FW_LIVE_V6}" 0 'allowPortNft 9443 tcp 2001:0DB8:0:0:0:0:0:1')" "nft：同来源换种写法（nft 打成压缩形式）不重复加"
assert_contains "$(run_fw "${FW_LIVE_V6}" 0 'allowPortNft 9443 tcp')" "[insert]" "nft：已有的是限来源的，不限来源的照加"
assert_equals "" "$(run_fw '\t\ttcp dport 9443 counter packets 0 bytes 0 accept comment "allow 9443/tcp(Proxy-agent)"\n' 0 'allowPortNft 9443 tcp')" "nft：不限来源的已有就不加"
printf '%s\n' "${FW_ADMIN}" '# Proxy-agent begin' 'insert rule inet filter input tcp dport 1 counter accept comment "allow 1/tcp(Proxy-agent)"' '# Proxy-agent end' >"${FW_CONF}"
FW_LIVE='\t\ttcp dport 22 accept comment "mine"\n\t\ttcp dport 8443 counter packets 9 bytes 540 accept comment "allow 8443/tcp(Proxy-agent)"\n\t\tip saddr 1.2.3.4 udp dport 9443 counter packets 0 bytes 0 accept comment "allow 9443/udp(Proxy-agent)"\n'
run_fw "${FW_LIVE}" 0 'nftSaveOwnRules' >/dev/null
assert_equals "${FW_ADMIN}"$'\n# Proxy-agent begin\ninsert rule inet filter input tcp dport 8443 counter accept comment "allow 8443/tcp(Proxy-agent)"\ninsert rule inet filter input ip saddr 1.2.3.4 udp dport 9443 counter accept comment "allow 9443/udp(Proxy-agent)"\n# Proxy-agent end' \
    "$(cat "${FW_CONF}")" "nft 写回：标记段按现有的自己的规则重写（计数清掉），管理员的内容与规则一字不动"
_fwBefore=$(cat "${FW_CONF}")
assert_contains "$(run_fw '\t\ttcp dport 7 counter accept comment "allow 7/tcp(Proxy-agent)"\n' 1 'nftSaveOwnRules')" "NFT_PERSIST_CHECK_FAILED" "nft 写回：nft -c 不过就提示"
assert_equals "${_fwBefore}" "$(cat "${FW_CONF}")" "nft 写回：nft -c 不过就不写（段里一条加载不了，开机时整套规则都起不来）"
run_fw '\t\ttcp dport 22 accept comment "mine"\n' 0 'nftSaveOwnRules' >/dev/null
assert_equals "${FW_ADMIN}" "$(cat "${FW_CONF}")" "nft 写回：自己的规则都没了就去掉整段"
rm -f "${FW_CONF}"
assert_contains "$(run_fw "" 0 'nftSaveOwnRules')" "NFT_PERSIST_NO_CONF" "nft 写回：找不到开机加载的配置就提示，不新建"
assert_equals "iptables -I INPUT -p tcp --dport 8443 -m comment --comment allow 8443/tcp(Proxy-agent) -j ACCEPT|ip6tables -I INPUT -p tcp --dport 8443 -m comment --comment allow 8443/tcp(Proxy-agent) -j ACCEPT|persist save" \
    "$(run_fw "" 0 'allowPortIptables 8443 tcp')" "iptables：不限来源时 IPv4、IPv6 各放一条（IPv6 归 ip6tables 的策略管）"
assert_equals "iptables -I INPUT -p tcp --dport 8443 -m comment --comment allow 8443/tcp(Proxy-agent) -j ACCEPT| ---> IPT6_UNAVAILABLE|persist save|rc=0" \
    "$(run_fw "" 0 'ip6tables() { return 1; }; allowPortIptables 8443 tcp; echo rc=$?')" "iptables：内核没有 IPv6 防火墙时只放 IPv4、提示一句，不让安装停下"
assert_equals "ip6tables -I INPUT -p tcp -s 2001:db8::1 --dport 9443 -m comment --comment allow 9443/tcp(Proxy-agent) -j ACCEPT|persist save" \
    "$(run_fw "" 0 'allowPortIptables 9443 tcp 2001:db8::1')" "iptables：IPv6 来源只进 ip6tables（iptables -s 不认 IPv6）"
assert_equals "iptables -I INPUT -p tcp -s 1.2.3.4 --dport 9443 -m comment --comment allow 9443/tcp(Proxy-agent) -j ACCEPT|persist save" \
    "$(run_fw "" 0 'allowPortIptables 9443 tcp 1.2.3.4')" "iptables：IPv4 来源只进 iptables"
FW_AP_FN=$(sed -n '/^allowPort() {/,/^}/p;/^firewalldRichRule() {/,/^}/p' install.sh)
assert_contains "$(env FW_AP_FN="${FW_AP_FN}" bash -c 'eval "${FW_AP_FN}"
    systemctl() { echo "active (running)"; }; debPackageInstalled() { return 1; }; checkFirewalldAllowPort() { :; }
    firewall-cmd() { echo "firewall-cmd $*"; [[ "$1" != --permanent || "$2" != --query-rich-rule=* ]]; }
    allowPort 9443 tcp 2001:db8::1' 2>&1)" 'rule family="ipv6" source address="2001:db8::1" port protocol="tcp" port="9443" accept' \
    "firewalld：IPv6 来源的 rich rule 写 family=ipv6（写死 ipv4 加不上）"
assert_equals "0" "$(grep -c 'allowedIP}/32' install.sh)" "链式出口按入口 IP 限来源时传裸地址，地址族由 allowPort 选（拼 /32 遇到 IPv6 就成了整段网段）"

RL_SYSCTL="${MOCK_ROOT}/rl-sysctl"
RL_FN=$(sed -n '/^reportUninstallLeftovers() {/,/^}/p' install.sh | sed "s#/etc/sysctl.d/#${RL_SYSCTL}/#g")
# run_rl HAVE → HAVE 里的工具算装着 / 在跑；打印列出来的键。nginx 源的两个路径没法桩，这里只看其余几项；/etc/sysctl.d 换成 RL_SYSCTL
run_rl() {
    env RL_FN="${RL_FN}" HAVE=" $1 " UFW_I18N="${UFW_I18N}" bash -c '
        eval "${RL_FN}"; eval "${UFW_I18N}"
        t() { echo "$*"; }
        echoContent() { echo "$2"; }
        command() { [[ "${HAVE}" == *" $2 "* ]]; }
        ufw() { echo "Status: active" | ufwI18n; }
        systemctl() { [[ "${HAVE}" == *" firewalld "* ]]; }
        firewall-cmd() { [[ "${HAVE}" == *" masq "* ]]; }
        semanage() { echo "/etc/Proxy-agent/xray/xray all files bin_t"; }
        getsebool() { [[ "${HAVE}" == *" relay "* ]] && echo "$1 --> on" || echo "$1 --> off"; }
        rpm() {
            case "$2" in
                epel-release) [[ "${HAVE}" == *" epel "* ]] ;;
                gpg-pubkey) [[ "${HAVE}" == *" keys "* ]] && printf "%s\n" \
                    "gpg-pubkey-350d275d-6279464b Rocky Enterprise Software Foundation - Release key 2022 <releng@rockylinux.org> public key" \
                    "gpg-pubkey-7bd9bf62-4e4e3262 nginx signing key <signing-key@nginx.com> public key" \
                    "gpg-pubkey-3228467c-613798eb Fedora (epel9) <epel@fedoraproject.org> public key" ;;
            esac
        }
        reportUninstallLeftovers' 2>&1 | paste -sd' ' -
}
assert_contains "$(run_rl "ufw")" "UNINSTALL_LEFT_UFW" "卸载结尾：ufw 在用就列出它的放行"
assert_contains "$(LANGUAGE=zh_CN run_rl "ufw")" "UNINSTALL_LEFT_UFW" "卸载结尾：会话语言是中文（ufw 打「状态： 激活」）时照样认出 ufw 在用"
assert_contains "$(run_rl "firewalld masq")" "UNINSTALL_LEFT_FIREWALLD" "卸载结尾：firewalld 在跑就列出它的放行"
assert_contains "$(run_rl "firewalld masq")" "UNINSTALL_LEFT_MASQUERADE" "卸载结尾：masquerade 开着就列出来"
assert_contains "$(run_rl "semanage")" "UNINSTALL_LEFT_SELINUX" "卸载结尾：SELinux 里登记过就列出来"
assert_contains "$(run_rl "nginx")" "UNINSTALL_LEFT_NGINX" "卸载结尾：nginx 软件包还在就说一声"
assert_contains "$(run_rl "getsebool relay")" "UNINSTALL_LEFT_SELINUX_RELAY" "卸载结尾：httpd_can_network_relay 开着就列出来"
assert_equals "no" "$(run_rl "getsebool" | grep -q SELINUX_RELAY && echo yes || echo no)" "卸载结尾：httpd_can_network_relay 关着不提"
assert_contains "$(run_rl "rpm epel")" "UNINSTALL_LEFT_EPEL" "卸载结尾：RHEL 上装着 epel-release 就列出来"
assert_contains "$(run_rl "rpm keys")" "UNINSTALL_LEFT_RPM_KEYS gpg-pubkey-7bd9bf62-4e4e3262 gpg-pubkey-3228467c-613798eb" \
    "卸载结尾：rpm 库里 nginx.org 与 EPEL 的签名钥逐个点名，发行版自己的钥不列"
assert_equals "no" "$(run_rl "rpm" | grep -qE 'EPEL|RPM_KEYS' && echo yes || echo no)" "卸载结尾：没有 EPEL 与那几把钥时不提"
assert_equals "no" "$(run_rl "" | grep -qE 'UFW|FIREWALLD|MASQUERADE|SELINUX|LEFT_NGINX( |$)|EPEL|RPM_KEYS|SYSCTL' && echo yes || echo no)" "卸载结尾：没有的东西不列"
mkdir -p "${RL_SYSCTL}" && : >"${RL_SYSCTL}/99-proxy-agent-tcp.conf"
assert_contains "$(run_rl "")" "UNINSTALL_LEFT_SYSCTL ${RL_SYSCTL}/99-proxy-agent-tcp.conf" "卸载结尾：菜单 18 写的 sysctl 文件还在就列出来（卸载后照旧生效）"
: >"${RL_SYSCTL}/99-proxy-agent-bbr.conf"
assert_contains "$(run_rl "")" "UNINSTALL_LEFT_SYSCTL ${RL_SYSCTL}/99-proxy-agent-bbr.conf ${RL_SYSCTL}/99-proxy-agent-tcp.conf" "卸载结尾：BBR 与缓冲区的两个文件都在就一起列"
rm -rf "${RL_SYSCTL}"
mkdir -p "${MOCK_ROOT}/rl-home/.acme.sh"
assert_contains "$(HOME="${MOCK_ROOT}/rl-home" run_rl "")" "UNINSTALL_LEFT_ACME" "卸载结尾：装过 acme.sh 才列它（先 --uninstall 再删，只 rm -rf 会留下 .bashrc 那行）"
assert_equals "no" "$(HOME="${MOCK_ROOT}/rl-nohome" run_rl "" | grep -q ACME && echo yes || echo no)" "卸载结尾：没装过 acme.sh（只装 Reality）不提它"

# --- 安装走到这些提示时服务已停，输错要重问：退出会把整机留在断线状态 ---
RA_FN=$(sed -n '/^readInstallAccount() {/,/^}/p' install.sh)
run_ra() {
    printf "$1" | env RA_FN="${RA_FN}" bash -c '
        source lib/utils.sh
        eval "${RA_FN}"
        echoContent() { :; }
        readInstallAccount "echo aaaaaaaa-0000-4000-8000-000000000000"
        echo "${uuid}|${customEmail}"' 2>&1
}
assert_equals "aaaaaaaa-0000-4000-8000-000000000000|alice-VLESS_TCP/TLS_Vision" "$(run_ra 'not-a-uuid\n\nbad name!\nalice\n')" "UUID、用户名输错都重问，改对后照常往下走（手填的名字和默认名一样带协议后缀）"
assert_equals "11111111-2222-3333-4444-555555555555|11111111-VLESS_TCP/TLS_Vision" "$(run_ra '11111111-2222-3333-4444-555555555555\n\n')" "合法 UUID 照收，用户名回车取默认"
assert_equals "aaaaaaaa-0000-4000-8000-000000000000|aaaaaaaa-VLESS_TCP/TLS_Vision" "$(run_ra '')" "stdin 关了也不空转：两项都取默认"
_out=$(RA_FN="${RA_FN}" bash -c 'source lib/utils.sh; eval "${RA_FN}"; readInstallAccount true' <<<$'11111111-2222-3333-4444-555555555555\n')
assert_contains "${_out}" "[回车]取UUID第一段" "装机：用户名提示说明回车取 UUID 第一段"

RP_FN=$(sed -n '/^randomPathFunction() {/,/^}/p' install.sh)
assert_equals "valid1" "$(printf 'ab\nvalid1\n' | env RP_FN="${RP_FN}" bash -c '
    eval "${RP_FN}"
    echoContent() { :; }
    currentPath= lastInstallationConfig=
    randomPathFunction
    echo "${currentPath}"' 2>&1 | tail -n 1)" "path 输错重问，不退出"

SS_FN=$(sed -n '/^readValidPort() {/,/^}/p;/^portAvailable() {/,/^}/p;/^randomFreePort() {/,/^}/p;/^initSS2022Config() {/,/^}/p' install.sh)
_out=$(printf 'abc\n70000\n23456\n\n' | env SS_FN="${SS_FN}" timeout 30 bash -c '
    source lib/utils.sh
    eval "${SS_FN}"
    echoContent() { :; }
    t() { :; }
    allowPort() { :; }; listeningPorts() { :; }; portsTakenFor() { :; }
    singBoxConfigPath=/nonexistent/
    initSS2022Config
    echo "${ss2022Port}"' 2>&1)
assert_equals "23456" "$(tail -n 1 <<<"${_out}")" "SS2022 端口输错重问，不退出"
assert_equals "" "$(grep -F 'command not found' <<<"${_out}")" "SS2022 端口：输错后重问没有 command not found"

RDT_FN=$(sed -n '/^destProbe() {/,/^}/p;/^noteDestLatency() {/,/^}/p;/^checkRealityDest() {/,/^}/p;/^realityDestList() {/,/^}/p;/^pickRandomDest() {/,/^}/p;/^initRealityClientServersName() {/,/^}/p' install.sh)
# run_rd_typed INPUT CF_HOSTS → 手输 Reality 目标；打印最后定下的 目标:端口
run_rd_typed() {
    printf "$1" | env RDT_FN="${RDT_FN}" CF="$2" bash -c '
        source lib/constants.sh; eval "${RDT_FN}"
        echoContent() { :; }
        t() { echo "$1"; }
        isYesInput() { [[ "${1,,}" == y ]]; }
        isValidDomain() { [[ "$1" != *"!"* ]]; }
        curl() { local u="${*: -1}"; u=${u#https://}; u=${u%%/*}; u=${u%:*}; [[ " ${CF} " == *" ${u} "* ]] && echo "visit_scheme=https"; printf "\n0.001 0.020"; }
        realityServerName= domain= lastInstallationConfig=
        initRealityClientServersName >/dev/null 2>&1
        echo "${realityServerName}:${realityDomainPort}"' 2>&1
}
assert_equals "ok.example:443" "$(run_rd_typed 'bad!name\nok.example\n' "")" "Reality 目标：格式不对重问，不退出"
assert_equals "ok.example:443" "$(run_rd_typed 'cf.example\nn\nok.example\n' "cf.example")" "Reality 目标：挂 Cloudflare 答否重问，不退出"
assert_equals "ok.example:8443" "$(run_rd_typed 'cf.example:9443\nn\nok.example:8443\n' "cf.example")" "Reality 目标：重问后端口跟新输入走，不留上一次的"
assert_equals "cf.example:443" "$(run_rd_typed 'cf.example\ny\n' "cf.example")" "Reality 目标：挂 Cloudflare 答是照用"
assert_equals "no" "$(run_rd_typed 'cf.example\n' "cf.example" | grep -q '^cf\.example:' && echo yes || echo no)" "Reality 目标：确认时 stdin 关了算答否，回车随机不空转"
# run_rd_prev NAME PORT DEST_HOST INPUT [LAST] → 带着上次的目标重装；打印「定下的 目标:端口|提示过不在列表里」。
# read -p 不在终端上不打提示，问没问沿用看输入被谁吃掉：没问的话第一行就被当成新目标
run_rd_prev() {
    printf "$4" | env RDT_FN="${RDT_FN}" P_NAME="$1" P_PORT="$2" P_HOST="$3" P_LAST="${5:-}" bash -c '
        source lib/constants.sh; eval "${RDT_FN}"
        echoContent() { [[ "$2" != *REALITY_DEST_NOT_IN_LIST* ]] || hint=1; return 0; }
        t() { echo "$1"; }
        isYesInput() { [[ "${1,,}" == y ]]; }
        isValidDomain() { return 0; }
        curl() { return 0; }
        realityServerName=${P_NAME} realityDomainPort=${P_PORT} realityDestHost=${P_HOST} domain= lastInstallationConfig=${P_LAST}
        initRealityClientServersName >/dev/null 2>&1
        echo "${realityServerName}:${realityDomainPort}|${hint:-0}"' 2>&1
}
assert_equals "my.example:8443|1" "$(run_rd_prev my.example 8443 '' 'y\n')" "重装：上次自己输的目标也问沿用，答 y 连端口一起留着，并提示不在默认列表里"
assert_equals "ok.example:443|1" "$(run_rd_prev my.example 8443 '' 'n\nok.example\n')" "重装：上次自己输的目标答 n 就重新输"
assert_equals "www.python.org:443|0" "$(run_rd_prev www.python.org 443 '' 'y\n')" "重装：默认列表里的目标照旧问沿用，不提示"
assert_equals "ok.example:443|0" "$(run_rd_prev a.example 31305 127.0.0.1 'ok.example\n')" "重装：上次是本机域名不问沿用（换了域名会指向没证书的旧域名）"
assert_equals "my.example:8443|0" "$(run_rd_prev my.example 8443 '' '' 1)" "重装：选了沿用上次配置就不问也不提示"
assert_equals "no" "$(run_rd_prev my.example 8443 '' '' | grep -qE '^(my\.example)?:' && echo yes || echo no)" "重装：问沿用时 stdin 关了算答否，随机挑一个不空转"

# --- Xray 机上卸 Hysteria2：片段里还有链式的入站就留着 sing-box，不能把链式的片段、状态文件连二进制一起删 ---
US_FN=$(sed -n '/^removeProtocolInbounds() {/,/^}/p;/^unInstallSingBox() {/,/^}/p;/^singBoxKeepOrRemove() {/,/^}/p;/^singBoxFragmentsHaveInbounds() {/,/^}/p' install.sh)
US_DIR="${MOCK_ROOT}/uninstallsb"
# 真实的配置检测、合并发布和放行对账。Xray 的 UDP 监听只在重启桩里按磁盘刷新。
US_PORT_FNS=$(sed -n '/^corePortEntries() {/,/^}/p;/^corePortExtras() {/,/^}/p;/^unInstallXrayHysteria() {/,/^}/p;/^readInstallType() {/,/^}/p;/^singBoxMergeConfig() {/,/^}/p;/^chainBridgeSync() {/,/^}/p;/^chainXrayWired() {/,/^}/p;/^configuredPorts() {/,/^}/p;/^proxyPortsInUse() {/,/^}/p;/^refreshSubscribeAfterInstall() {/,/^}/p;/^releaseDroppedPorts() {/,/^}/p;/^settlePortRules() {/,/^}/p' install.sh)
run_us_tree() {
    printf '%s\n' '#!/bin/sh' 'case "$1" in' \
        'merge) jq -s add "$4"/*.json >"$2" ;;' \
        'check) jq -e "(.inbounds // []) | type == \"array\"" "$3" >/dev/null ;;' 'esac' >"${US_DIR}/sing-box/sing-box"
    chmod +x "${US_DIR}/sing-box/sing-box"
    env PROXY_AGENT_DIR="${US_DIR}" US_FNS="${US_FN}
${US_PORT_FNS}" US_TTY="${US_TTY:-}" V2RAY_LANG=zh_CN bash -c '
        source lib/i18n.sh; source lib/constants.sh; source lib/utils.sh; source lib/protocol-registry.sh; source lib/json-utils.sh
        eval "${US_FNS}"
        for f in removeProtocolPortHopping singBoxAutostart migrateChainEntryState legacyRoutingClear ensureSingBoxLogLevel \
            migrateRetiredRuleSets migrateChainRouteResolve migrateChainHopMultiplex normalizeSingBoxRuleSetHttpClient \
            chainAccountInject chainInboundSourceInject defaultDomainResolverInject localBlockInject mainlandBlockSync mainlandBlockInject subscribeConfPort; do eval "$f() { :; }"; done
        rm() { local a=() x; for x in "$@"; do a+=("${x/#\/etc\//${PROXY_AGENT_DIR}/etc/}"); done; command rm "${a[@]}"; }
        stdinIsTty() { [[ -n "${US_TTY}" ]]; }
        handleSingBox() { if [[ "$1" == start ]]; then singBoxMergeConfig || exit 1; fi; }
        xrayDaemonRunning() { [[ -f "${XRAY_BIN}" ]]; }
        restartXray() { corePortExtras udp >"${PROXY_AGENT_DIR}/live-udp"; }
        reloadCore() { restartXray; }
        listeningPorts() { if [[ "$1" == udp ]]; then cat "${PROXY_AGENT_DIR}/live-udp"; fi; }
        subscribeIsMerged() { return 1; }; realityLocalDestInUse() { return 1; }
        removeOwnFirewallRules() { return 1; }; revokePort() { echo "$1/$2" >>"${PROXY_AGENT_DIR}/revoked"; }
        readInstallType
        corePortExtras udp >"${PROXY_AGENT_DIR}/live-udp"
        portsAtStart=$(proxyPortsInUse)
        eval "$1"' _ "$1" 2>&1
}
# run_us WITH_CHAIN [NODES] → 造一台 Xray 机：旁挂 6，WITH_CHAIN 非空时再有链式入口的桥片段与状态文件，NODES 是外部节点清单；
# 卸掉 6 后打印 sing-box 目录里还剩什么，打印过的话记进 said。US_CORE 默认 1，设空时只装 sing-box
run_us() {
    rm -rf "${US_DIR}" && mkdir -p "${US_DIR}/sing-box/conf/config"
    echo '{"inbounds":[{"type":"hysteria2","tag":"hy2"}]}' >"${US_DIR}/sing-box/conf/config/06_hysteria2_inbounds.json"
    echo '{"inbounds":[{"type":"hysteria2"}]}' >"${US_DIR}/sing-box/conf/config.json"
    if [[ -n "$1" ]]; then
        echo '{"inbounds":[{"type":"socks","tag":"chain_bridge_in"}]}' >"${US_DIR}/sing-box/conf/config/chain_bridge_inbound.json"
        echo '{"role":"entry","has_xray":true}' >"${US_DIR}/sing-box/conf/chain_multi_info.json"
    fi
    [[ -n "$2" ]] && echo "$2" >"${US_DIR}/sing-box/conf/external_node_info.json"
    mkdir -p "${US_DIR}/etc/systemd/system" "${US_DIR}/etc/init.d"
    : >"${US_DIR}/etc/systemd/system/sing-box.service"
    : >"${US_DIR}/etc/init.d/sing-box"
    if [[ -n "${US_CORE-1}" ]]; then
        mkdir -p "${US_DIR}/xray/conf"
        : >"${US_DIR}/xray/xray"
        echo '{}' >"${US_DIR}/xray/conf/02_VLESS_TCP_inbounds.json"
    fi
    run_us_tree 'unInstallSingBox hysteria2' >"${US_DIR}/said" || return 1
    (cd "${US_DIR}/sing-box" && find . -type f | sort | paste -sd" " -)
}
assert_equals "./conf/chain_multi_info.json ./conf/config.json ./conf/config/chain_bridge_inbound.json ./sing-box" "$(run_us chain)" \
    "Xray 机上卸 Hysteria2：链式的桥片段、入口状态与 sing-box 二进制都留着"
assert_equals "" "$(run_us "")" "Xray 机上卸 Hysteria2、没有别的入站：sing-box 整个删掉"
assert_equals "" "$(cd "${US_DIR}/etc" && find . -type f)" "没有别的入站：systemd 单元和 OpenRC 服务脚本都删掉"
US_NODES='{"nodes":[{"id":"n1","password":"secret"}]}'
assert_equals "./conf/external_node_info.json" "$(run_us "" "${US_NODES}")" "卸掉最后一个入站：存着的外部节点留下，其余全删"
assert_equals "secret" "$(jq -r '.nodes[0].password' "${US_DIR}/sing-box/conf/external_node_info.json")" "卸掉最后一个入站：节点内容原样"
assert_equals "" "$(run_us "" '{"nodes":[]}')" "外部节点清单是空的：照样整个删掉，不留空目录之外的东西"
assert_equals "./conf/chain_multi_info.json ./conf/config.json ./conf/config/chain_bridge_inbound.json ./conf/external_node_info.json ./sing-box" \
    "$(run_us chain "${US_NODES}")" "还有链式入站：外部节点清单和其余状态一样留着"
# sing-box 机卸掉最后一个协议：出口表里还有出口就先问；不在终端里问不了，留着
# run_us_exits TTY ANSWER → 没有桥、出口表里两个出口，卸掉 6 之后 sing-box 目录里还剩什么
run_us_exits() {
    rm -rf "${US_DIR}" && mkdir -p "${US_DIR}/sing-box/conf/config" "${US_DIR}/etc/systemd/system" "${US_DIR}/etc/init.d"
    echo '{"inbounds":[{"type":"hysteria2","tag":"hy2"}]}' >"${US_DIR}/sing-box/conf/config/06_hysteria2_inbounds.json"
    echo '{"outbounds":[{"tag":"us"}]}' >"${US_DIR}/sing-box/conf/config/chain_outbound_us.json"
    echo '{"inbounds":[{"type":"hysteria2"}]}' >"${US_DIR}/sing-box/conf/config.json"
    echo '{"role":"entry","chains":[{"name":"us"},{"name":"hk"}]}' >"${US_DIR}/sing-box/conf/chain_multi_info.json"
    US_TTY="$1" run_us_tree 'unInstallSingBox hysteria2' <<<"$2" >/dev/null || return 1
    (cd "${US_DIR}/sing-box" && find . -type f | sort | paste -sd" " -)
}
assert_equals "./conf/chain_multi_info.json ./conf/config/chain_outbound_us.json" "$(run_us_exits "" "")" "卸掉最后一个协议（不在终端）：出口表与出口片段留着，二进制删掉"
_usConf="${US_DIR}/sing-box/conf"
echo '{"inbounds":[{"type":"hysteria2"}]}' >"${_usConf}/config.json"
run_us_tree 'singBoxKeepOrRemove' >/dev/null
assert_equals "0|gone|kept" "$?|$([[ ! -e "${_usConf}/config.json" && ! -e "${US_DIR}/sing-box/sing-box" ]] && echo gone)|$([[ -f "${_usConf}/chain_multi_info.json" && -f "${_usConf}/config/chain_outbound_us.json" ]] && echo kept)" \
    "singBoxKeepOrRemove：只剩旧合并文件与出口表时，清退内核和合并文件、保留出口表与出站片段"
rm -f "${_usConf}/config.json"
echo '{"inbounds":"bad"}' >"${_usConf}/config/09_tuic_inbounds.json"
run_us_tree 'singBoxKeepOrRemove' >/dev/null
assert_equals "1|kept" "$?|$([[ -f "${US_DIR}/sing-box/sing-box" && -f "${_usConf}/config/09_tuic_inbounds.json" && ! -e "${_usConf}/config.json" ]] && echo kept)" \
    "singBoxKeepOrRemove：合并文件缺失、协议入站片段损坏时仍尝试合并，留着内核与片段供修复"
assert_equals "./conf/chain_multi_info.json ./conf/config/chain_outbound_us.json" "$(run_us_exits 1 "")" "卸掉最后一个协议（终端里回车）：默认不删出口表"
assert_equals "" "$(run_us_exits 1 y)" "卸掉最后一个协议（终端里答 y）：出口表一起删"

_usX="${US_DIR}/xray/conf" _usF="${US_DIR}/sing-box/conf/config" _usMerged="${US_DIR}/sing-box/conf/config.json"
_us6="${_usF}/06_hysteria2_inbounds.json" _us9="${_usF}/09_tuic_inbounds.json"
_us17="${_usX}/17_hysteria_inbounds.json" _usTCP="${_usX}/02_dokodemodoor_inbounds_2053_default.json"
_usUDP="${_usX}/02_dokodemodoor_inbounds_hysteria_2053.json"
for _usCase in native sidecar tuic broken-tuic broken-hysteria2 broken-tuic-shape failed-start; do
    rm -rf "${US_DIR}" && mkdir -p "${_usX}" "${_usF}"
    : >"${US_DIR}/xray/xray"
    printf '%s\n' '{"inbounds":[{"port":443}]}' >"${_usX}/02_VLESS_TCP_inbounds.json"
    printf '%s\n' '{"inbounds":[{"port":2053}]}' | tee "${_usTCP}" >"${_usUDP}"
    : >"${US_DIR}/revoked"
    printf '%s\n' '{"inbounds":[{"type":"tuic","listen_port":42000}]}' >"${_us9}"
    printf '%s\n' '{"inbounds":[{"type":"hysteria2","listen_port":41000}]}' >"${_us6}"
    jq -s '{inbounds: [.[].inbounds[]]}' "${_us6}" "${_us9}" >"${_usMerged}"
    cp "${_usMerged}" "${US_DIR}/before.json"
    _usAction='unInstallSingBox hysteria2' _usRemoved="${_us6}"
    case "${_usCase}" in
    native)
        rm -f "${_us6}"
        printf '%s\n' '{"inbounds":[{"port":41000}]}' >"${_us17}"
        _usAction=unInstallXrayHysteria _usRemoved="${_us17}" ;;
    tuic) _usAction='unInstallSingBox tuic' _usRemoved="${_us9}" ;;
    broken-tuic) echo '{' >"${_us9}" ;;
    failed-start)
        _usAction='handleSingBox() { singBoxMergeConfig || exit 1; exit 1; }; unInstallSingBox tuic' ;;
    broken-tuic-shape) echo '{"inbounds":"bad"}' >"${_us9}" ;;
    broken-hysteria2) rm -f "${US_DIR}/xray/xray"; echo '{' >"${_us6}"; _usAction='unInstallSingBox tuic' _usRemoved="${_us9}" ;;
    esac
    run_us_tree "${_usAction}" >/dev/null
    _usRc=$?
    case "${_usCase}" in
    native|sidecar)
        assert_equals "0|gone|tcp|2053/udp" "${_usRc}|$([[ ! -e "${_usRemoved}" && ! -e "${_usUDP}" ]] && echo gone)|$([[ -f "${_usTCP}" ]] && echo tcp)|$(grep '^2053/' "${US_DIR}/revoked")" \
            "卸 Hysteria2（${_usCase}）：入站与 UDP 附加片段删除，收回 UDP 放行，保留同号 TCP" ;;
    tuic)
        assert_equals "0|kept|hysteria2" "${_usRc}|$([[ ! -e "${_us9}" && -f "${_usTCP}" && -f "${_usUDP}" ]] && echo kept)|$(jq -r '.inbounds[].type' "${_usMerged}" 2>/dev/null)" \
            "卸 TUIC：合并配置只剩 Hysteria2，它的附加端口原样" ;;
    failed-start)
        assert_equals "1|hysteria2" "${_usRc}|$(jq -r '.inbounds[].type' "${_usMerged}")" \
            "卸 TUIC：合并通过后服务启动失败，盘上是新配置" ;;
    broken-*)
        assert_equals "1|gone|same" "${_usRc}|$([[ ! -e "${_usRemoved}" ]] && echo gone)|$(cmp -s "${_usMerged}" "${US_DIR}/before.json" && echo same)" \
            "卸 sing-box 协议（${_usCase}）：剩余片段合并失败，服务配置逐字保留" ;;
    esac
done

# 伪装站是不是本脚本铺的：标记记在安装根，旧版留在站点目录里的 check（对外取得到）见到就挪走
BS_FN=$(sed -n '/^blogSiteTemplate() {/,/^}/p;/^blogSiteMark() {/,/^}/p' install.sh)
BS_DIR="${MOCK_ROOT}/blogsite"
run_bs() {
    env BS_FN="${BS_FN}" BS_DIR="${BS_DIR}" bash -c '
        eval "${BS_FN}"
        BLOG_SITE_MARK_FILE="${BS_DIR}/root/blog_site" nginxStaticPath="${BS_DIR}/html/"
        eval "$1"' _ "$1" 2>&1
}
rm -rf "${BS_DIR}" && mkdir -p "${BS_DIR}/root" "${BS_DIR}/html"
assert_equals "rc=1" "$(run_bs 'blogSiteTemplate; echo rc=$?')" "伪装站标记：没铺过返回 1"
echo cloud-drive >"${BS_DIR}/html/check"
assert_equals "cloud-drive|rc=0|no" "$(run_bs 'blogSiteTemplate; echo rc=$?' | paste -sd'|' -)|$([[ -e "${BS_DIR}/html/check" ]] && echo yes || echo no)" \
    "伪装站标记（旧版的 check 文件）：读得到模板名，文件从站点目录里挪走"
assert_equals "blog|rc=0|no" "$(run_bs 'blogSiteMark blog; blogSiteTemplate; echo rc=$?' | paste -sd'|' -)|$([[ -e "${BS_DIR}/html/check" ]] && echo yes || echo no)" \
    "伪装站标记：新铺的站点只记在安装根，站点目录里不再有 check"
assert_equals "rc=1" "$(run_bs 'nginxStaticPath=/www/other/; blogSiteTemplate; echo rc=$?')" "伪装站标记：换了站点目录（面板接管的站点）不算本脚本铺的，卸载时不会去删它"
# --- 伪装站个性化：同一份模板原样铺在每台机器上，按页面哈希或固定路径就能认出来（原文执行，模板是这里现造的最小结构）---
BP_ROOT="${MOCK_ROOT}/blogperson"
BP_FN=$(sed -n '/^blogSiteTemplate() {/,/^}/p;/^blogSiteMark() {/,/^}/p;/^blogPick() {/,/^}/p;/^blogTintCss() {/,/^}/p;/^blogSitePersonalize() {/,/^}/p;/^blogSiteLay() {/,/^}/p;/^ensureBlogSitePersonalized() {/,/^}/p' install.sh)
assert_equals "7" "$(grep -cE '^(blogSiteTemplate|blogSiteMark|blogPick|blogTintCss|blogSitePersonalize|blogSiteLay|ensureBlogSitePersonalized)\(\) \{$' <<<"${BP_FN}")" "伪装站个性化：抽到七个函数原文"
# bp_fixture DIR → 最小的模板：站名有连写、分开写、全小写、全大写四种写法，首页与内页互相引用
bp_fixture() {
    rm -rf "$1" && mkdir -p "$1/css" "$1/js" "$1/pages"
    printf '%s\n' '<html><head>' '<link rel="icon" href="favicon.ico">' '<link rel="apple-touch-icon" href="apple-touch-icon.png">' '<title>VideoPortal - demo</title>' \
        '<link rel="stylesheet" href="css/style.css">' '</head><body><a href="pages/about.html">About VideoPortal</a> Video Portal support@videoportal.example VIDEOPORTAL' \
        '<script src="js/main.js"></script></body></html>' >"$1/index.html"
    printf '%s\n' '<html><head><link rel="icon" href="../favicon.ico">' '<link rel="apple-touch-icon" href="../apple-touch-icon.png">' '<title>About - VideoPortal</title>' \
        '<link rel="stylesheet" href="../css/style.css"></head><body><a href="../index.html">home</a><script src="../js/main.js"></script></body></html>' >"$1/pages/about.html"
    printf '%s\n' '/* VideoPortal theme */' ':root {' '    --primary: #667eea;' '    --white: #ffffff;' '    --dark: #000000;' '}' 'body { color: var(--primary); }' >"$1/css/style.css"
    printf '%s\n' "var inPages = location.pathname.indexOf('/pages/') !== -1;" "var P = inPages ? '' : 'pages/'; // VideoPortal" >"$1/js/main.js"
    printf 'ico' >"$1/favicon.ico"; printf 'png' >"$1/apple-touch-icon.png"; printf 'User-agent: *\nAllow: /\n' >"$1/robots.txt"
}
# run_bp CODE → 在 BP_ROOT 当安装根、站点目录是 BP_ROOT/html/ 的环境里跑 CODE。词表与模板首页的哈希由 BP_SUMS 等给，不读 constants.sh
run_bp() {
    env BP_FN="${BP_FN}" BP_ROOT="${BP_ROOT}" BP_SUMS="${BP_SUMS:-}" BP_WGET="${BP_WGET:-ok}" BP_UNZIP="${BP_UNZIP:-ok}" bash -c '
        source lib/utils.sh
        BLOG_BRAND_HEADS="Nova Lumen Orbit" BLOG_BRAND_TAILS="Hub Deck Vault" BLOG_PAGE_DIRS="site web view" BLOG_ASSET_NAMES="app core"
        BLOG_REPO_URL=https://templates.invalid/main.zip BLOG_PRISTINE_INDEX_SHA256="${BP_SUMS}"
        BLOG_SITE_MARK_FILE="${BP_ROOT}/blog_site" nginxStaticPath="${BP_ROOT}/html/" release=debian wgetShowProgressStatus=
        t() { printf "%s" "$1"; [[ $# -gt 1 ]] && printf " %s" "${@:2}"; return 0; }
        echoContent() { echo "$2"; }
        wget() { local out=; while [[ $# -gt 0 ]]; do [[ "$1" == -O ]] && out=$2; shift; done; [[ "${BP_WGET}" == ok ]] || return 4; echo zip >"${out}"; }
        unzip() { [[ "${BP_UNZIP}" == ok ]] || return 9; cp -r "${BP_ROOT}/repo/website-examples-main" "$5/"; }
        eval "${BP_FN}"
        eval "$1"' _ "$1" 2>&1
}
# bp_links DIR → 每个 html 里相对的 href / src 指向的文件都在就输出 ok，不在的逐个列出
bp_links() {
    local f u bad=
    while IFS= read -r f; do
        while IFS= read -r u; do
            [[ -f "$(dirname "${f}")/${u}" ]] || bad+="${f#"$1"/}:${u} "
        done < <(grep -oE '(href|src)="[^"#]+"' "${f}" | sed -E 's/^[a-z]+="//; s/"$//' | grep -vE '^(https?:|data:|mailto:)')
    done < <(find "$1" -name '*.html')
    echo "${bad:-ok}"
}
bp_fixture "${BP_ROOT}/a"; bp_fixture "${BP_ROOT}/b"
assert_equals "rc=0" "$(run_bp 'blogSitePersonalize "${BP_ROOT}/a"; echo "rc=$?"')" "伪装站个性化：认得的模板结构返回 0"
run_bp 'blogSitePersonalize "${BP_ROOT}/b"' >/dev/null
_bpA="${BP_ROOT}/a"
_bpBrand=$(sed -n 's/.*<title>\([A-Za-z]*\) - demo.*/\1/p' "${_bpA}/index.html")
_bpPages=$(basename "$(dirname "$(find "${_bpA}" -name about.html)")")
_bpCss=$(ls "${_bpA}/css"); _bpJs=$(ls "${_bpA}/js"); _bpIcon=$(cd "${_bpA}" && ls ./*.svg | sed 's|^\./||')
assert_equals "0" "$(grep -rci 'videoportal\|video portal' "${_bpA}" | awk -F: '{n += $NF} END {print n + 0}')" "伪装站个性化：原来的站名四种写法（连写、分开、小写、大写）一处不剩"
assert_equals "yes|yes" "$([[ "${_bpBrand}" =~ ^(Nova|Lumen|Orbit)(Hub|Deck|Vault)$ ]] && echo yes)|$(grep -c "support@${_bpBrand,,}.example ${_bpBrand^^}" "${_bpA}/index.html" | sed 's/^1$/yes/')" \
    "伪装站个性化：新站名是词表里一个头加一个尾，小写与大写的写法跟着换"
assert_equals "yes|yes|ok" "$([[ "${_bpCss}" =~ ^(app|core)\.[0-9a-f]{8}\.css$ ]] && echo yes)|$([[ "${_bpJs}" =~ ^(app|core)\.[0-9a-f]{8}\.js$ ]] && echo yes)|$(bp_links "${_bpA}")" \
    "伪装站个性化：css / js 换成带随机串的文件名，首页与内页的引用都跟着改、没有断链"
assert_equals "yes|1|1|1" "$([[ "${_bpPages}" =~ ^(site|web|view)$ ]] && echo yes)|$(grep -c "href=\"${_bpPages}/about.html\"" "${_bpA}/index.html")|$(grep -c "indexOf('/${_bpPages}/')" "${_bpA}/js/${_bpJs}")|$(grep -c "'' : '${_bpPages}/'" "${_bpA}/js/${_bpJs}")" \
    "伪装站个性化：pages 目录换名，首页的链接与 js 里认路径的两处一起换（固定路径扫不到了）"
assert_equals "0|0|2|${_bpBrand:0:1}" "$(ls "${_bpA}" | grep -c 'favicon.ico\|apple-touch-icon')|$(grep -rc 'apple-touch-icon\|favicon\.ico' "${_bpA}" | awk -F: '{n += $NF} END {print n + 0}')|$(grep -rl "href=\"\(\.\./\)\?${_bpIcon}\"" "${_bpA}" | wc -l | tr -d ' ')|$(sed -n 's/.*>\([A-Z]\)<\/text>.*/\1/p' "${_bpA}/${_bpIcon}")" \
    "伪装站个性化：图标换成现生成的 svg（站名首字母），原来的 ico / png 删掉，两个页面都改引新图标"
assert_equals "User-agent: *|yes" "$(head -n 1 "${_bpA}/robots.txt")|$([[ "$(grep -c '^Disallow: /' "${_bpA}/robots.txt")" =~ ^[1-4]$ && "$(wc -l <"${_bpA}/robots.txt" | tr -d ' ')" -le 5 ]] && echo yes)" \
    "伪装站个性化：robots.txt 重新生成，一到四条随机的 Disallow"
assert_equals "yes|    --white: #ffffff;|    --dark: #000000;|yes" \
    "$(sed -n 1p "${_bpA}/css/${_bpCss}" | grep -cE "^/\*! ${_bpBrand} v[0-9]+\.[0-9]+\.[0-9]+ \*/$" | sed 's/^1$/yes/')|$(grep -- '--white' "${_bpA}/css/${_bpCss}")|$(grep -- '--dark' "${_bpA}/css/${_bpCss}")|$(grep -cE '^    --primary: #[0-9a-f]{6};$' "${_bpA}/css/${_bpCss}" | sed 's/^1$/yes/')" \
    "伪装站个性化：css 开头加带站名的版本注释，变量里的颜色整体偏一点，纯白纯黑不动"
assert_equals "0" "$( { cd "${BP_ROOT}/a" && find . -type f ! -name robots.txt -exec cat {} + | sha256sum; cd "${BP_ROOT}/b" && find . -type f ! -name robots.txt -exec cat {} + | sha256sum; } | sort | uniq -d | wc -l | tr -d ' ')" \
    "伪装站个性化：同一份模板改两遍，结果不一样"
bp_fixture "${BP_ROOT}/c"; rm -f "${BP_ROOT}/c/css/style.css"
_bpSum=$(cd "${BP_ROOT}/c" && find . -type f | sort | xargs cat | sha256sum)
assert_equals "rc=1|same" "$(run_bp 'blogSitePersonalize "${BP_ROOT}/c"; echo "rc=$?"')|$([[ "$(cd "${BP_ROOT}/c" && find . -type f | sort | xargs cat | sha256sum)" == "${_bpSum}" ]] && echo same)" \
    "伪装站个性化：不是认得的模板结构（缺 css/style.css）返回 1，什么都不动"
# 铺站：下载、解压、选语言、个性化、记标记。wget 与 unzip 是桩，仓库是 BP_ROOT/repo
bp_repo() { rm -rf "${BP_ROOT}/repo" "${BP_ROOT}/html" "${BP_ROOT}/blog_site"; mkdir -p "${BP_ROOT}/html"; bp_fixture "${BP_ROOT}/repo/website-examples-main/cloud-drive"; [[ "$1" == zh-only ]] || bp_fixture "${BP_ROOT}/repo/website-examples-main/en/cloud-drive"; }
bp_state() { printf '%s|%s|%s|%s' "$(sed -n 2p "${BP_ROOT}/blog_site" 2>/dev/null)" "$(sed -n 3p "${BP_ROOT}/blog_site" 2>/dev/null)" "$(ls "${BP_ROOT}/html" | grep -c 'index.html\|keep.txt')" "$(ls "${BP_ROOT}/html/css" 2>/dev/null | grep -c '^style.css$')"; }
bp_repo both
assert_equals "rc=0|en/cloud-drive|personalized|1|0|ok" "$(run_bp 'blogSiteLay cloud-drive; echo "rc=$?"')|$(bp_state)|$(bp_links "${BP_ROOT}/html")" "铺站：默认铺仓库 en/ 下的英文版，铺下去的已经个性化，标记记下模板与这一点"
bp_repo both
assert_equals "rc=0|cloud-drive|personalized|1|0" "$(run_bp 'blogSiteLay cloud-drive zh; echo "rc=$?"')|$(bp_state)" "铺站：选中文就铺顶层的那份"
bp_repo zh-only
assert_equals "rc=0|cloud-drive|personalized|1|0" "$(run_bp 'blogSiteLay cloud-drive en; echo "rc=$?"')|$(bp_state)" "铺站：仓库里没有英文版时退回中文那份，不报错"
bp_repo both; echo mine >"${BP_ROOT}/html/keep.txt"
assert_equals " ---> BLOG_TEMPLATE_MISSING no-such|rc=1|||1|0" "$(run_bp 'blogSiteLay no-such; echo "rc=$?"' | paste -sd'|' -)|$(bp_state)" "铺站：仓库里没有这个模板时返回 1，现有内容不动"
assert_equals " ---> BLOG_DOWNLOAD_FAILED|rc=1|||1|0" "$(BP_WGET=fail run_bp 'blogSiteLay cloud-drive; echo "rc=$?"' | paste -sd'|' -)|$(bp_state)" "铺站：下载失败返回 1，现有内容不动"
assert_equals " ---> BLOG_DOWNLOAD_FAILED|rc=1|||1|0" "$(BP_UNZIP=fail run_bp 'blogSiteLay cloud-drive; echo "rc=$?"' | paste -sd'|' -)|$(bp_state)" "铺站：解压失败返回 1，现有内容不动"
assert_equals "rc=1|mine" "$(run_bp 'nginxStaticPath=; blogSiteLay cloud-drive; echo "rc=$?"')|$(cat "${BP_ROOT}/html/keep.txt")" "铺站：站点目录是空串时不动手（rm -rf 会落到当前目录上）"
# 往站点目录复制失败（磁盘满之类）：不写标记、返回 1
_bpCpFail='cp() { [[ "${*: -1}" != "${BP_ROOT}/html/" ]] || return 1; command cp "$@"; }; '
bp_repo both
assert_equals "rc=1|||0|0" "$(run_bp "${_bpCpFail}"'blogSiteLay cloud-drive; echo "rc=$?"' | paste -sd'|' -)|$(bp_state)" "铺站：复制进站点目录失败时返回 1，不写标记"
assert_equals "0" "$(find /tmp -maxdepth 1 -name 'website-examples.*' 2>/dev/null | wc -l | tr -d ' ')" "铺站：成功与失败都不在 /tmp 留临时目录"
# 旧版原样铺下的站点就地个性化：只动首页和模板一字不差的
bp_old() { rm -rf "${BP_ROOT}/html" "${BP_ROOT}/blog_site"; bp_fixture "${BP_ROOT}/html"; [[ -z "${1:-}" ]] || printf '%s\n%s\n%s\n' "${BP_ROOT}/html/" cloud-drive "${2:-}" >"${BP_ROOT}/blog_site"; }
bp_old marked
_bpPristine=$(sha256sum "${BP_ROOT}/html/index.html" | awk '{print $1}')
assert_equals " ---> BLOG_PERSONALIZED|rc=0|cloud-drive|personalized|1|0|ok" "$(BP_SUMS="aaaa ${_bpPristine} bbbb" run_bp 'ensureBlogSitePersonalized; echo "rc=$?"' | paste -sd'|' -)|$(bp_state)|$(bp_links "${BP_ROOT}/html")" \
    "旧版铺的伪装站：首页和模板一字不差时就地个性化一次，说一声，标记补上"
assert_equals "rc=0" "$(BP_SUMS="${_bpPristine}" run_bp 'ensureBlogSitePersonalized; echo "rc=$?"')" "旧版铺的伪装站：个性化过的不再动、不再提示"
# 上一版模板带 sitemap.xml，里面是原来的站名与 pages/ 路径：个性化时删掉，不然换了名的站还挂着一份指向旧路径的站点地图
bp_old marked; echo '<urlset><url><loc>https://www.videoportal.com/pages/about.html</loc></url></urlset>' >"${BP_ROOT}/html/sitemap.xml"
BP_SUMS="${_bpPristine}" run_bp 'ensureBlogSitePersonalized' >/dev/null
assert_equals "personalized|gone|0" "$(sed -n 3p "${BP_ROOT}/blog_site")|$([[ -e "${BP_ROOT}/html/sitemap.xml" ]] && echo left || echo gone)|$(grep -rci 'videoportal' "${BP_ROOT}/html" | awk -F: '{n += $NF} END {print n + 0}')" \
    "旧版铺的伪装站（上一版模板）：就地个性化时 sitemap.xml 一起删掉，原来的站名一处不剩"
bp_old marked; echo '<!-- mine -->' >>"${BP_ROOT}/html/index.html"
assert_equals "rc=0|cloud-drive||1|1" "$(BP_SUMS="${_bpPristine}" run_bp 'ensureBlogSitePersonalized; echo "rc=$?"')|$(bp_state)" "旧版铺的伪装站：机主改过首页的认不出来，不碰"
bp_old
assert_equals "rc=0|||1|1" "$(BP_SUMS="${_bpPristine}" run_bp 'ensureBlogSitePersonalized; echo "rc=$?"')|$(bp_state)" "不是本脚本铺的站点（没有标记）：首页恰好一样也不碰"
bp_old marked
assert_equals "rc=0|cloud-drive||1|1" "$(BP_SUMS="${_bpPristine}" run_bp 'nginxStaticPath="${BP_ROOT}/elsewhere/"; ensureBlogSitePersonalized; echo "rc=$?"')|$(bp_state)" "站点目录换了地方（面板接管）：标记对不上，不碰"
bp_old marked
assert_equals "rc=1|cloud-drive||0|0" "$(BP_SUMS="${_bpPristine}" run_bp "${_bpCpFail}"'ensureBlogSitePersonalized; echo "rc=$?"' | paste -sd'|' -)|$(bp_state)" \
    "旧版铺的伪装站：改好的副本复制回站点目录失败时返回 1，不标成已个性化、不提示"
assert_equals "9|18|9" "$(wc -w <<<"$(sed -n 's/^readonly BLOG_TEMPLATES="\(.*\)"$/\1/p' lib/constants.sh)" | tr -d ' ')|$(sed -n 's/^readonly BLOG_PRISTINE_INDEX_SHA256="\(.*\)"$/\1/p' lib/constants.sh | tr ' ' '\n' | grep -cE '^[0-9a-f]{64}$')|$(sed -n '/^updateNginxBlog() {/,/^}/p' install.sh | sed -n 's/.*local templateNames=(\(.*\))$/\1/p' | grep -o '"[^"]*"' | wc -l | tr -d ' ')" \
    "模板名单与菜单里的中文名各九个，一一对应；原样首页的哈希是模板仓库现在与上一版的各九个"
assert_equals "1|1|1" "$(sed -n '/^menu() {/,/^}/p' install.sh | grep -c '^        ensureBlogSitePersonalized$')|$(sed -n '/^updateNginxBlog() {/,/^}/p' install.sh | grep -c 'blogSiteLay "${selectedTemplate}" "${blogLang}" || exit 1')|$(sed -n '/^nginxBlog() {/,/^}/p' install.sh | grep -c 'blogSiteLay "$(blogPick "${BLOG_TEMPLATES}")" || return 1')" \
    "进菜单时就地个性化一次；装机与换模板都走 blogSiteLay"
assert_equals "0" "$(grep -c 'website-examples-\$\$' install.sh)" "下载模板不再用 /tmp 下猜得到名字的目录"
rm -rf "${BP_ROOT}"
rm -rf "${BS_DIR}"
# 卸掉的是本机最后一个协议才提示菜单 20：Xray 还在、或链式的入站让 sing-box 留着都不提示
US_CORE= run_us "" >/dev/null
assert_contains "$(cat "${US_DIR}/said")" "本机已经没有协议" "sing-box 机上卸掉最后一个协议：提示整机清理走菜单 20"
run_us "" >/dev/null
assert_equals "0" "$(grep -c 本机已经没有协议 "${US_DIR}/said")" "Xray 机上卸 Hysteria2：Xray 还在，不提示"
US_CORE= run_us chain >/dev/null
assert_equals "0" "$(grep -c 本机已经没有协议 "${US_DIR}/said")" "sing-box 机上还有链式入站：sing-box 留着，不提示"

# --- Xray 带域名重装换了域名：旁挂的 6 / 9 跟着换证书，不然按新域名校验必失败 ---
SC_FN=$(sed -n '/^syncSidecarTlsDomain() {/,/^}/p' install.sh)
SC_DIR="${MOCK_ROOT}/sidecarcert"
rm -rf "${SC_DIR}" && mkdir -p "${SC_DIR}/tls" "${SC_DIR}/config"
: >"${SC_DIR}/tls/new.example.crt"
: >"${SC_DIR}/tls/new.example.key"
for f in 06_hysteria2_inbounds 09_tuic_inbounds; do
    jq -n --arg d "${SC_DIR}/tls/old.example" '{inbounds: [{type: "x", tls: {enabled: true, server_name: "old.example", certificate_path: "\($d).crt", key_path: "\($d).key"}}]}' \
        >"${SC_DIR}/config/${f}.json"
done
env SC_FN="${SC_FN}" SC_DIR="${SC_DIR}" bash -c '
    source lib/json-utils.sh
    eval "${SC_FN}"
    TLS_DIR="${SC_DIR}/tls" SINGBOX_FRAGMENT_DIR="${SC_DIR}/config" domain=new.example
    syncSidecarTlsDomain' >/dev/null 2>&1
for f in 06_hysteria2_inbounds 09_tuic_inbounds; do
    assert_equals "new.example ${SC_DIR}/tls/new.example.crt ${SC_DIR}/tls/new.example.key" \
        "$(jq -r '.inbounds[0].tls | "\(.server_name) \(.certificate_path) \(.key_path)"' "${SC_DIR}/config/${f}.json")" \
        "换域名重装：${f} 的证书换成新域名的"
done

# --- Reality 回车随机目标：挑到挂在 Cloudflare 后面的就换一个，不问（问了回车即退出，服务已停着） ---
RD_FN=$(sed -n '/^destProbe() {/,/^}/p;/^noteDestLatency() {/,/^}/p;/^checkRealityDest() {/,/^}/p;/^realityDestList() {/,/^}/p;/^pickRandomDest() {/,/^}/p;/^initRealityClientServersName() {/,/^}/p' install.sh)
# run_rd CF_HOSTS → curl 桩：CF_HOSTS 里的域名回 Cloudflare trace；回车选随机 30 次，打印挑中过的目标（去重），
# 30 次都没被追问、没退出才在末尾打 END（追问后回车会 exit，END 就打不出来）
run_rd() {
    env RD_FN="${RD_FN}" CF="$1" bash -c '
        source lib/constants.sh; eval "${RD_FN}"
        echoContent() { :; }
        t() { echo "$1"; }
        isValidDomain() { return 0; }
        curl() { local u="${*: -1}"; u=${u#https://}; u=${u%%/*}; u=${u%:*}; [[ " ${CF} " == *" ${u} "* ]] && echo "visit_scheme=https"; printf "\n0.001 0.020"; }
        for i in $(seq 1 30); do
            realityServerName= domain= lastInstallationConfig=
            initRealityClientServersName </dev/null >/dev/null 2>&1
            echo "${realityServerName}"
        done
        echo END' 2>&1 | LC_ALL=C sort -u | paste -sd' ' -
}
rdAll=$(sed -n 's/^    local realityDestDomainList="\(.*\)"$/\1/p' install.sh | tr ',' ' ')
assert_equals "END $(cut -d' ' -f1 <<<"${rdAll}")" "$(run_rd "$(cut -d' ' -f2- <<<"${rdAll}")")" \
    "随机目标：只剩一个没挂 Cloudflare 时 30 次都挑它，不追问也不退出"
assert_equals "yes" "$(run_rd "" | awk '{ok = ($1 == "END" && NF > 2); print (ok ? "yes" : "no")}')" "随机目标：都没挂时照常随机（30 次挑中不止一个）"

# --- 回车随机挑目标看握手耗时：最快的 DEST_PICK_TOP 个里、比最快的慢不过 DEST_PICK_SPREAD_MS 的随机挑，挂 Cloudflare 的不算（函数原文执行） ---
RDP_FN=$(sed -n '/^destProbe() {/,/^}/p;/^noteDestLatency() {/,/^}/p;/^checkRealityDest() {/,/^}/p;/^realityDestList() {/,/^}/p;/^pickRandomDest() {/,/^}/p' install.sh)
RDP_CNT="${MOCK_ROOT}/destprobe.cnt"
# run_probe [PORT] SAMPLE… → curl 桩依次回各次的「DNS 秒 握手秒」（握手 0 是没握上手，cf: 开头的正文带 Cloudflare trace）；打印 destProbe 的输出、返回码与请求的地址
run_probe() {
    rm -f "${RDP_CNT}" "${RDP_CNT}.url"
    env RDP_FN="${RDP_FN}" C="${RDP_CNT}" bash -c '
        source lib/constants.sh; eval "${RDP_FN}"
        port=$1; shift; samples=("$@")
        curl() {
            local i s; i=$(cat "${C}" 2>/dev/null || echo 0); echo $((i + 1)) >"${C}"; echo "${*: -1}" >"${C}.url"
            s=${samples[i]}; [[ "${s}" == cf:* ]] && { echo "visit_scheme=https"; s=${s#cf:}; }; printf "\n%s" "${s}"
        }
        out=$(destProbe x.example ${port}); echo "${out}|rc=$?|$(cat "${C}.url")"' _ "$@"
}
assert_equals "40 0|rc=0|https://x.example:443/cdn-cgi/trace" "$(run_probe "" "0.010000 0.130000" "0.005000 0.045000")" \
    "destProbe：两次里取快的，扣掉 DNS（120 与 40 取 40）"
assert_equals "120 0|rc=0|https://x.example:8443/cdn-cgi/trace" "$(run_probe 8443 "0.010000 0.130000" "0.000000 0.000000")" \
    "destProbe：一次没握上手只算另一次；测的是给的端口"
assert_equals "|rc=1|https://x.example:443/cdn-cgi/trace" "$(run_probe "" "0.000000 0.000000" "0.004000 0.000000")" "destProbe：两次都没握上手返回 1、不打印"
assert_equals "20 1|rc=0|https://x.example:443/cdn-cgi/trace" "$(run_probe "" "cf:0.001000 0.021000" "0.001000 0.031000")" "destProbe：正文是 Cloudflare 的 trace 就标 1"
rm -f "${RDP_CNT}" "${RDP_CNT}.url"
# run_pick TABLE [N] → destProbe 桩按 TABLE（每行「域名 毫秒 Cloudflare」，不在表里的算测不通）回；挑 N 次，打印挑中过的（去重），
# 再挑一次打印「rc=返回码 stderr 的提示」
run_pick() {
    env RDP_FN="${RDP_FN}" TABLE="$1" N="${2:-1}" bash -c '
        source lib/constants.sh; eval "${RDP_FN}"
        echoContent() { echo "$2"; }; t() { echo "$1"; }
        destProbe() { local h ms cf; while read -r h ms cf; do [[ "${h}" == "$1" ]] && { echo "${ms} ${cf}"; return 0; }; done <<<"${TABLE}"; return 1; }
        for i in $(seq 1 "${N}"); do pickRandomDest 2>/dev/null; done | LC_ALL=C sort -u | paste -sd" " -
        note=$(pickRandomDest 2>&1 >/dev/null); pickRandomDest >/dev/null 2>&1; echo "rc=$? ${note}"'
}
RDP_TABLE=$'dl.google.com 10 0\nwww.python.org 12 0\ngo.dev 15 0\npypi.org 20 0\nreact.dev 25 0\nnextjs.org 26 0\nwww.kernel.org 60 0\nvuejs.org 11 1'
assert_equals "dl.google.com go.dev pypi.org react.dev www.python.org|rc=0  ---> DEST_PICKED" "$(run_pick "${RDP_TABLE}" 60 | paste -sd'|' -)" \
    "随机目标：只在最快的 5 个里挑（第 6 快、慢的、挂 Cloudflare 的都不挑），挑中的耗时打出来"
assert_equals "dl.google.com pypi.org" "$(run_pick $'dl.google.com 10 0\npypi.org 40 0\nwww.python.org 41 0\ngo.dev 50 0' 40 | head -n 1)" \
    "随机目标：比最快的慢 30 ms 以内的才算（40 算、41 不算），近的不足 5 个时不混进远的"
_out=$(run_pick "" 30)
assert_equals "yes|rc=0  ---> DEST_PROBE_FAILED" "$([[ $(head -n 1 <<<"${_out}" | wc -w) -gt 1 ]] && echo yes || echo no)|$(tail -n 1 <<<"${_out}")" \
    "随机目标：一个都测不到（断网）照旧随机挑、不报错，说一声没测到"
assert_equals "rc=1 " "$(run_pick $'dl.google.com 10 1\ngo.dev 12 1' | tail -n 1)" "随机目标：测到的全挂在 Cloudflare 后面就返回 1，由调用方追问"
# run_note TABLE ARGS… → destProbe 按表打桩，跑 checkRealityDest ARGS，打印它报的耗时那一行（颜色 键 参数）
run_note() {
    env RDP_FN="${RDP_FN}" TABLE="$1" bash -c '
        source lib/constants.sh; eval "${RDP_FN}"
        echoContent() { echo "$1$2"; }; t() { echo "$*"; }
        destProbe() { local h ms cf; while read -r h ms cf; do [[ "${h}" == "$1" ]] && { echo "${ms} ${cf}"; return 0; }; done <<<"${TABLE}"; return 1; }
        checkRealityDest "$@"; echo "rc=$?"' _ "${@:2}" | paste -sd'|' -
}
assert_equals "yellow ---> DEST_SLOW a.example:443 101|rc=0" "$(run_note 'a.example 101 0' a.example 443)" "手输目标：握手超过 100 ms 黄字提醒，不拦"
assert_equals "green ---> DEST_LATENCY a.example:8443 100|rc=0" "$(run_note 'a.example 100 0' a.example 8443)" "手输目标：100 ms 以内照常报耗时"
assert_equals "yellow ---> DEST_UNREACHABLE a.example:443|rc=0" "$(run_note '' a.example 443)" "手输目标：本机连不上也说一声"
assert_equals "rc=0" "$(run_note 'a.example 300 0' a.example)" "本机域名当目标（不给端口）：不报耗时，真正拨的是回环"

# --- 开了端口跳跃：sing-box 订阅也要带上区间，不然 sing-box 系客户端只连固定端口 ---
assert_contains "$(grep -F 'singBoxPorts=",' install.sh)" '\"server_ports\":[\"${port/-/:}' \
    "Hysteria2 的 sing-box 出站在跳跃时写 server_ports，区间换成 sing-box 认的 a:b"

# --- SELinux 没禁用时 nginx 的 listen 端口先登记成 http_port_t：不然回到 Enforcing（含重启）后 nginx 绑不上、整个起不来 ---
LN_FN=$(sed -n '/^labelNginxPorts() {/,/^}/p' install.sh)
LN_DIR="${MOCK_ROOT}/selinuxnginx"
rm -rf "${LN_DIR}" && mkdir -p "${LN_DIR}/conf.d"
printf '%s\n' 'server {' '    listen 2087 so_keepalive=on ssl;' '    listen [::]:2087 ssl;' '}' >"${LN_DIR}/conf.d/a.conf"
printf '%s\n' 'server {' '    listen 127.0.0.1:31305 ssl;' '    listen 443 ssl;' '    # listen 9999;' '    location /site/ {' '        proxy_pass http://127.0.0.1:8080;' '    }' '}' >"${LN_DIR}/conf.d/b.conf"
printf '%s\n' 'server {' '    location /a/ {' '        grpc_pass grpc://127.0.0.1:31307;' '    }' '}' >"${LN_DIR}/conf.d/alone.conf"
printf '%s\n' 'server {' '    location /b {' '        proxy_pass                          http://127.0.0.1:31306;' '    }' '}' >"${LN_DIR}/conf.d/sing_box_VMess_HTTPUpgrade.conf"
# run_ln ENFORCE → getenforce 报 ENFORCE；semanage 桩：已登记 80 443 8443，打印它被要求登记的端口
run_ln() {
    env LN_FN="${LN_FN}" LN_DIR="${LN_DIR}" ENF="$1" RELAY="${2:-off}" bash -c '
        eval "${LN_FN}"
        echoContent() { :; }
        getenforce() { echo "${ENF}"; }
        getsebool() { echo "httpd_can_network_relay --> ${RELAY}"; }
        setsebool() { echo "setsebool $*"; }
        semanage() {
            [[ "$1 $2" == "port -l" ]] && { echo "http_port_t                    tcp      80, 81, 443, 8443"; return 0; }
            echo "$*"
        }
        nginxConfigPath="${LN_DIR}/conf.d/"
        labelNginxPorts' 2>&1 | paste -sd'|' -
}
LN_RELAY="setsebool -P httpd_can_network_relay on"
LN_PORTS="port -a -t http_port_t -p tcp 2087|port -a -t http_port_t -p tcp 31305|port -a -t http_port_t -p tcp 31306|port -a -t http_port_t -p tcp 31307"
assert_equals "${LN_PORTS}|${LN_RELAY}" "$(run_ln Enforcing)" \
    "SELinux Enforcing：只登记还不是 http_port_t 的 listen 端口（IPv6、带地址的写法都认，注释掉的不算），以及 15 / 11 要连的回环端口；别人站点的 proxy_pass 不算"
assert_equals "${LN_PORTS}|${LN_RELAY}" "$(run_ln Permissive)" "Permissive 也登记：之后切回 Enforcing 或重启照样能绑"
assert_equals "${LN_PORTS}" "$(run_ln Enforcing on)" "relay 已经开着就不再 setsebool（-P 要改策略存储）"
assert_equals "" "$(run_ln Disabled)" "SELinux 关掉时什么都不做"
rm -f "${LN_DIR}/conf.d/alone.conf"
assert_equals "port -a -t http_port_t -p tcp 2087|port -a -t http_port_t -p tcp 31305|port -a -t http_port_t -p tcp 31306|${LN_RELAY}" "$(run_ln Enforcing)" "只有 11 也要 relay"
rm -f "${LN_DIR}/conf.d/sing_box_VMess_HTTPUpgrade.conf"
assert_equals "port -a -t http_port_t -p tcp 2087|port -a -t http_port_t -p tcp 31305" "$(run_ln Enforcing)" "没装 15 和 11：别人站点里的 proxy_pass 不让脚本开 relay"

# --- 15 的 location 只进 h2 块：Xray 只把 h2 回落给 31302。全部安装时 selectCustomInstallType 是空的，靠 all 参数 ---
UR_FN=$(sed -n '/^nginxAtLeast() {/,/^}/p;/^xhttpTlsNginxLocation() {/,/^}/p;/^updateRedirectNginxConf() {/,/^# writeHttpRedirectNginxConf/p' install.sh)
UR_DIR="${MOCK_ROOT}/redirectnginx"
# run_ur SELECTION ARG → 跑 updateRedirectNginxConf，打印 31302 那个 server 块里的 location 行与 grpc_pass，再打印一行 h1= 另一个块的 grpc_pass 数
run_ur() {
    rm -rf "${UR_DIR}" && mkdir -p "${UR_DIR}"
    env UR_FN="${UR_FN}" UR_DIR="${UR_DIR}" SEL="$1" ARG="$2" bash -c '
        source lib/constants.sh; source lib/utils.sh
        eval "${UR_FN}"
        nginx() { echo "${VPS_NGINX_VERSION-nginx version: nginx/1.22.1}" >&2; }
        handleNginx() { :; }; writeHttpRedirectNginxConf() { :; }
        nginxConfigPath="${UR_DIR}/"; domain=ex.org; port=443; nginxStaticPath=/www; customPath=abcd; selectCustomInstallType="${SEL}"
        updateRedirectNginxConf ${ARG}' >/dev/null 2>&1
    awk '/^server \{/ { block = "" } /listen 127.0.0.1:31302/ { block = "h2" } /listen 127.0.0.1:31300/ { block = "h1" }
        block == "h2" && /location \/[a-z]+xhttp|grpc_pass/ { gsub(/^[ \t]+/, ""); print }
        block == "h1" && /grpc_pass/ { h1++ } END { print "h1=" h1 + 0 }' "${UR_DIR}/alone.conf" | paste -sd'|' -
}
_urWant="location /abcdxhttp/ {|grpc_pass grpc://127.0.0.1:${XHTTP_TLS_LOCAL_PORT:-31307};|h1=0"
assert_equals "${_urWant}" "$(run_ur "" all)" "15 的 location：全部安装写进 h2 块，路径与端口对得上入站"
assert_equals "1|1" "$(grep -c $'^\t\tclient_body_buffer_size 1m;$' "${UR_DIR}/alone.conf")|$(sed -n '/listen 127.0.0.1:31302/,/location \/abcdxhttp/p' "${UR_DIR}/alone.conf" | grep -c $'^\thttp2_body_preread_size 1m;$')" \
    "15 的上传窗口：location 里带 client_body_buffer_size 1m，h2 块里带 http2_body_preread_size 1m（不写的话每条流的上传窗口只有 64 KB）"
run_ur ",0,1," "" >/dev/null
assert_equals "0" "$(grep -c 'http2_body_preread_size\|client_body_buffer_size' "${UR_DIR}/alone.conf")" "15 的上传窗口：没装 15 时两项都不写（h2 握手里通告的窗口保持 nginx 默认）"
assert_equals "${_urWant}" "$(run_ur ",0,15," "")" "15 的 location：个性化选了 15 也写"
assert_equals "h1=0" "$(run_ur ",0,1," "")" "15 的 location：没选 15 不写，猜中路径也只看到伪装站"
VPS_NGINX_VERSION='nginx/1.25.3 (Ubuntu)' run_ur "" all >/dev/null
assert_contains "$(cat "${UR_DIR}/alone.conf")" 'listen 127.0.0.1:31302 so_keepalive=on proxy_protocol;http2 on;' \
    "nginx（1.25.3 Ubuntu）：TLS 回落的 31302 使用 http2 on"
run_ur "" all >/dev/null
assert_equals 'grpc_set_header X-Forwarded-For $remote_addr;' "$(grep -o 'grpc_set_header X-Forwarded-For [^;]*;' "${UR_DIR}/alone.conf")" \
    "15 的 location：XFF 只填对端地址，客户端自己带的 XFF 不往后传（Xray 采信这个头）"

# --- 16 的配置：内层只听回环、只开 TCP；重装沿用目标与密钥；验证连不出去时不能卡死安装 ---
SC_FN=$(sed -n '/^ssUserKey() {/,/^}/p;/^shadowTlsWithInnerUsers() {/,/^}/p;/^shadowTlsInbound() {/,/^}/p;/^initShadowTlsConfig() {/,/^}/p;/^ensureSingBoxLocalDns() {/,/^}/p' install.sh)
_scConf=$(env SC_FN="${SC_FN}" bash -c 'eval "${SC_FN}"; shadowTlsWithInnerUsers "$(shadowTlsInbound 8443 dl.google.com srvkey '"'"'[{"name":"a-ShadowTLS","password":"p1"}]'"'"')"')
assert_equals '["shadowtls",8443,"shadowtls-ss-in",3,true,"dl.google.com",443]' "$(jq -c '.inbounds[0] | [.type, .listen_port, .detour, .version, .strict_mode, .handshake.server, .handshake.server_port]' <<<"${_scConf}")" \
    "16：外层 v3 + strict，detour 给内层"
assert_equals '["shadowsocks","shadowtls-ss-in","127.0.0.1","tcp",null,true]' "$(jq -c '.inbounds[1] | [.type, .tag, .listen, .network, .listen_port, .multiplex.enabled]' <<<"${_scConf}")" \
    "16：内层只听回环、只开 TCP，不占固定端口，开 multiplex"
assert_equals "24" "$(jq -r '.inbounds[1].users[0].password | length' <<<"${_scConf}")" "16：uPSK 是 16 字节的 base64（长度错了 sing-box 起不来）"
SC_DIR="${MOCK_ROOT}/shadowtlscfg"
# run_sc LAST TLS13 FILE_JSON INPUT → 跑 initShadowTlsConfig，打印目标与密钥（目标随机时固定是 random.example）
run_sc() {
    rm -rf "${SC_DIR}" && mkdir -p "${SC_DIR}"
    [[ -n "$3" ]] && printf '%s\n' "$3" >"${SC_DIR}/16_shadowtls_inbounds.json"
    printf '%b' "$4" | env SC_FN="${SC_FN}" SC_DIR="${SC_DIR}" LAST="$1" TLS13="$2" bash -c '
        eval "${SC_FN}"
        SINGBOX_FRAGMENT_DIR="${SC_DIR}"; lastInstallationConfig="${LAST}"
        getProtocolConfigFileName() { echo 16_shadowtls_inbounds.json; }
        t() { echo "$1"; }; echoContent() { :; }
        jsonWriteFile() { echo "$2" >"$1"; }
        isYesInput() { [[ "$1" == "y" ]]; }; isValidDomain() { [[ "$1" != *" "* ]]; }
        checkRealityDest() { echo "check $*" >>"${SC_DIR}/notes"; }
        destProbe() { echo "180 0"; }; noteDestLatency() { echo "note $*" >>"${SC_DIR}/notes"; }
        pickRandomDest() { echo random.example; }
        destSupportsTls13() { [[ "${TLS13}" == yes ]]; }
        initShadowTlsConfig >/dev/null 2>&1
        echo "${shadowTlsTarget}|${shadowTlsServerKey}"'
}
SC_OLD='{"inbounds":[{"handshake":{"server":"old.example"}},{"password":"oldkey"}]}'
assert_equals "old.example|oldkey" "$(run_sc y yes "${SC_OLD}" "")" "16：沿用上次配置时不问，目标与密钥都不变（已发出去的节点才不失效）"
assert_equals "old.example|oldkey" "$(run_sc "" yes "${SC_OLD}" "y\n")" "16：问要不要沿用，答 y"
assert_equals "new.example|oldkey" "$(run_sc "" yes "${SC_OLD}" "n\nnew.example\n")" "16：换目标时密钥不变"
assert_equals "random.example" "$(run_sc "" yes "" "\n" | cut -d'|' -f1)" "16：新装回车就随机"
assert_equals '{"dns":{"servers":[{"type":"local","tag":"local"}]}}' "$(cat "${SC_DIR}/02_dns_local.json" 2>/dev/null)" "16：singBoxConfigPath 还是空的（从 Xray 切过来）时也写出握手目标要用的 local DNS"
assert_equals "24" "$(run_sc "" yes "" "\n" | cut -d'|' -f2 | tr -d '\n' | wc -c | tr -d ' ')" "16：新装生成 16 字节服务端密钥"
assert_equals "random.example" "$(run_sc "" no "" "" | cut -d'|' -f1)" "16：TLS 1.3 一直验不过、输入也读完了：试几次后用最后一个，不卡死安装"
assert_equals "good.example" "$(run_sc "" yes "" "bad domain\ngood.example\n" | cut -d'|' -f1)" "16：输错重问"
# 握手耗时：沿用的目标现测一次报出来；手输的经 checkRealityDest 按 443 报；回车随机的由 pickRandomDest 自己报
run_sc y yes "${SC_OLD}" "" >/dev/null
assert_equals "note old.example 443 180" "$(cat "${SC_DIR}/notes" 2>/dev/null)" "16：沿用的握手目标也报耗时"
run_sc "" yes "${SC_OLD}" "n\nnew.example\n" >/dev/null
assert_equals "check new.example 443" "$(cat "${SC_DIR}/notes" 2>/dev/null)" "16：手输的目标按 443 查 Cloudflare 并报耗时"
run_sc "" yes "" "\n" >/dev/null
assert_equals "" "$(cat "${SC_DIR}/notes" 2>/dev/null)" "16：回车随机时这里不再报一遍"
rm -rf "${SC_DIR}"

# --- Clash 的 TUIC 节点按域名发 SNI 并校验证书：mihomo 见 disable-sni 会直接关掉证书校验 ---
tuicClash=$(sed -n '/^    type: tuic$/,/^EOF$/p' install.sh)
assert_equals "" "$(grep -F 'disable-sni' <<<"${tuicClash}")" "Clash 的 TUIC 节点不写 disable-sni（mihomo 遇到它就不校验证书）"
assert_contains "${tuicClash}" 'sni: ${currentHost}' "Clash 的 TUIC 节点 SNI 是本机域名"

# ============================================================================
# 测试结果汇总
# ============================================================================

# --- 发版只改 VERSION 就推的话两份 README 还写着旧版本号 ---
assert_contains "$(cat README.md)" "当前版本: v$(cat VERSION)" "README.md 的版本号跟 VERSION 一致"
assert_contains "$(cat README.en.md)" "Version: v$(cat VERSION)" "README.en.md 的版本号跟 VERSION 一致"
mkdir -p "${MOCK_ROOT}/readme-clone"
printf 'echo installed\n' >"${MOCK_ROOT}/readme-clone/install.sh"
chmod 644 "${MOCK_ROOT}/readme-clone/install.sh"
for readme in README.md README.en.md; do
    read -r -a cloneCmd <<<"$(sed -nE 's/^cd Proxy-agent && sudo ((bash )?(\.\/)?install\.sh)$/\1/p' "${readme}")"
    _out=$(cd "${MOCK_ROOT}/readme-clone" && "${cloneCmd[@]}" 2>/dev/null)
    assert_equals installed "${_out}" "${readme}：clone 安装命令能运行 0644 的脚本"
done

# --- SELinux 入口检查：菜单照旧退出，只读入口、定时任务和服务停止钩子放行。定时任务被挡的话证书到期也续不上 ---
SE_BLOCK=$(awk '/^# 只读入口、定时任务和服务停止钩子/{f=1} f{print} f && /^esac$/{exit}' install.sh)
SE_STUB=$(mktemp -d)
printf '#!/bin/sh\necho Enforcing\n' >"${SE_STUB}/getenforce"
chmod +x "${SE_STUB}/getenforce"
# run_se ARG → 用 install.sh 的那段判断处理 ARG，再过入口检查；放行打印 passed
run_se() {
    env SE_BLOCK="${SE_BLOCK}" PATH="${SE_STUB}:${PATH}" bash -c '
        source lib/i18n.sh; source lib/constants.sh; source lib/utils.sh; source lib/system-detect.sh
        echoContent() { :; }
        eval "${SE_BLOCK}"
        checkCentosSELinux
        echo passed' _ "$1" 2>/dev/null
}
for _seEntry in doctor topo RenewTLS UpdateGeo CarpoolTick CarpoolCollect; do
    assert_equals "passed" "$(run_se "${_seEntry}")" "SELinux Enforcing：${_seEntry} 放行"
done
assert_equals "" "$(run_se "")" "SELinux Enforcing：菜单照旧退出"
assert_equals "" "$(run_se "--dry-run")" "SELinux Enforcing：别的入口照旧退出"
rm -rf "${SE_STUB}"

# --- doctor 的退出码：有一行 FAIL 就非零（脚本化调用靠它）；WARN 不算 ---
DR_FN=$(sed -n '/^doctor() {/,/^}/p;/^_doctorRow() {/,/^}/p' install.sh)
# run_dr STATUS → 九段检查各出一行 pass，系统那段改出 STATUS，打印 doctor 的退出码
run_dr() {
    env DR_FN="${DR_FN}" DR_STATUS="$1" V2RAY_LANG=en bash -c '
        source lib/i18n.sh; source lib/constants.sh; source lib/utils.sh
        eval "${DR_FN}"
        for f in $(grep -oE "^    _doctorCheck[A-Za-z]+$" <<<"${DR_FN}"); do eval "${f}() { _doctorRow x pass; }"; done
        _doctorCheckSystem() { _doctorRow x "${DR_STATUS}"; }
        doctor >/dev/null; echo "rc=$?"' 2>&1
}
assert_equals "9" "$(grep -cE '^    _doctorCheck[A-Za-z]+$' <<<"${DR_FN}")" "doctor：九段检查都认到了"
assert_equals "rc=1" "$(run_dr fail)" "doctor：有一行 FAIL 退出 1"
assert_equals "rc=0|rc=0" "$(run_dr warn)|$(run_dr pass)" "doctor：只有 WARN 或全过退出 0"

# --- 计划模式的六个入口：DRY_RUN=1 时打印一行计划就返回 0，后面的真实逻辑一步都不走（没定义的函数一调就有报错输出）---
for _planFn in unInstall setupChainExit setupChainRelay setupMultiChainEntry selectCoreInstall selectRealityCoreInstall; do
    _out=$(env PLAN_FN="$(sed -n "/^${_planFn}() {/,/^}/p" install.sh)" PLAN_NAME="${_planFn}" V2RAY_LANG=zh_CN DRY_RUN=1 bash -c '
        source lib/i18n.sh; source lib/constants.sh; source lib/utils.sh
        eval "${PLAN_FN}"
        "${PLAN_NAME}" </dev/null; echo "rc=$?"' 2>&1 | sed 's/\x1b\[[0-9;]*m//g')
    assert_equals "1|rc=0|2" "$(grep -c '^\[plan\] ' <<<"${_out}")|$(tail -n 1 <<<"${_out}")|$(grep -c . <<<"${_out}")" "计划模式：${_planFn} 只打印计划、返回 0"
done
assert_equals "6" "$(grep -c 'if planAction "$(t PLAN_[A-Z_]*)"; then return 0; fi' install.sh)" "计划模式：install.sh 里就这六个入口（多了少了要同步上面的名单与横幅）"

# --- 入口参数：不认识的报用法并退出 2（落进菜单的话 cron 里写错的入口名什么都不做也不报错）；认识的往下走 ---
ARG_BLOCK=$(awk '/^# 不认识的参数报用法/{f=1} f{print} f && /^esac$/{exit}' install.sh)
# run_arg ARGS... → 用 install.sh 的那段判断处理 ARGS，打印它的输出与「passed」或退出码
run_arg() {
    env ARG_BLOCK="${ARG_BLOCK}" V2RAY_LANG=zh_CN bash -c '
        source lib/i18n.sh; source lib/constants.sh; source lib/utils.sh
        (eval "${ARG_BLOCK}"; echo passed)
        rc=$?; [[ ${rc} -eq 0 ]] || echo "rc=${rc}"' _ "$@" 2>&1 | sed 's/\x1b\[[0-9;]*m//g'
}
for _argEntry in "" doctor topo RenewTLS UpdateGeo UpdateMainland CarpoolTick CarpoolApply CarpoolCollect --dry-run -n; do
    assert_equals "passed" "$(run_arg ${_argEntry:+"${_argEntry}"})" "入口参数：「${_argEntry}」认识，往下走"
done
assert_equals "passed" "$(run_arg topo --out /root/t.html)" "入口参数：topo 自己的选项不归这里管"
_out=$(run_arg CarpoolTik)
assert_contains "${_out}" "rc=2" "入口参数：写错的入口名退出 2，不进菜单"
assert_contains "${_out}" "不认识的参数：CarpoolTik" "入口参数：报出写错的是哪个，并列出可用的"
assert_contains "$(run_arg --dry-run doctor)" "rc=2" "入口参数：--dry-run 后面接别的也报用法（以前静默进菜单、不跑 doctor）"
_entryTop=$(sed -n '/^# 顶层入口分发/,$p' install.sh)
_entryNames=$(grep -oE '"\$\{cronName\}" == "[A-Za-z]+"' install.sh | grep -oE '"[A-Za-z]+"$' | tr -d '"' | sort -u | paste -sd' ' -)
assert_equals "CarpoolApply CarpoolTick RenewTLS UpdateGeo UpdateMainland" "${_entryNames}" "入口参数：cronFunction 认的入口名都在放行名单里（加了新入口要同步）"
for _argEntry in ${_entryNames} $(grep -oE '^    (doctor|topo|CarpoolCollect)\)' <<<"${_entryTop}" | tr -d ' )'); do
    assert_equals "passed" "$(run_arg "${_argEntry}")" "入口参数：分发里有的「${_argEntry}」不被挡"
done

# doctor 的 SELinux 一行：Enforcing 下核心二进制都是 bin_t 就算通过（代理与定时任务照常跑），没登记上的才警告并点名
DSE_FN=$(sed -n '/^_doctorCheckSystem() {/,/^}/p' install.sh)
DSE_DIR=$(mktemp -d)
mkdir -p "${DSE_DIR}/xray" "${DSE_DIR}/sing-box"
: >"${DSE_DIR}/xray/xray"
# run_dse XRAY_CTX SB_CTX → stat 报两个二进制的上下文；打印 SELinux 那一行的「状态|说明」
run_dse() {
    env PROXY_AGENT_DIR="${DSE_DIR}" DSE_FN="${DSE_FN}" XC="$1" SC="$2" bash -c '
        source lib/constants.sh; eval "${DSE_FN}"
        t() { echo "$1"; }; _doctorSection() { :; }
        _doctorRow() { [[ "$1" == DOCTOR_CHECK_SELINUX ]] && echo "$2|$3"; return 0; }
        getenforce() { echo Enforcing; }
        stat() { [[ "$3" == */xray ]] && echo "${XC}" || echo "${SC}"; }
        _doctorCheckSystem' 2>/dev/null
}
assert_contains "$(run_dse system_u:object_r:bin_t:s0 "")" "pass|Enforcing (core binaries labeled bin_t" "doctor：Enforcing 下只装 Xray 且已是 bin_t，算通过"
: >"${DSE_DIR}/sing-box/sing-box"
assert_equals "warn|Enforcing, not labeled bin_t: sing-box (restart the core once to label it)" \
    "$(run_dse system_u:object_r:bin_t:s0 unconfined_u:object_r:etc_t:s0)" "doctor：Enforcing 下有核心二进制没登记成 bin_t，警告并点名"
rm -rf "${DSE_DIR}"

# --- 路由总览：采集器在 mock 树上跑。断言画出来的走向，也断言密钥进不了模型和页面 ---
TP_FN_NAMES="topoInbounds topoDirectExit topoRoutingPlain topoRoutingMulti topoRoutingEntry topoRouting topoCoreStart topoIssues xrayDaemonPid topoCoresText topoCollect topoSshTarget topoServe topoCommand chainRuleLabel getPresetDisplayName chainExternalSingleOnXray carpoolEnabled singBoxFragmentsHaveInbounds"
TP_FNS=""
for _tpName in ${TP_FN_NAMES}; do
    TP_FNS+=$(sed -n "/^${_tpName}() {/,/^}/p" install.sh)$'\n'
done
TP_ROOT="${MOCK_ROOT}/topo.root"
TP_UUID=ABcd1234-aBcD-0000-F00d-0123456789aB
TP_X="${TP_ROOT}/xray/conf"
TP_F="${TP_ROOT}/sing-box/conf/config"
TP_C="${TP_ROOT}/sing-box/conf"
# run_tp CODE → 装在 TP_ROOT、内核为 TP_CORE（默认 1）时跑 CODE。getPublicIP、pgrep 桩掉：不打外网；pgrep 答这个刚起的子进程，
# 所以 mock 文件都比它旧，TP_PID 置空就是内核没在跑。getPublicIP 不带地址族时答域名（Reality 自偷时的真实行为），TP_V6 非空才有 IPv6 路由
run_tp() (
    env PROXY_AGENT_DIR="${TP_ROOT}" TP_FNS="${TP_FNS}" TP_CORE="${TP_CORE-1}" TP_PID="${TP_PID-1}" TP_V6="${TP_V6:-}" V2RAY_LANG=zh_CN bash -c '
        source lib/i18n.sh; source lib/constants.sh; source lib/utils.sh; source lib/json-utils.sh; source lib/protocol-registry.sh; source lib/carpool.sh; source lib/topo.sh
        eval "${TP_FNS}"
        getPublicIP() { case "${1:-}" in 6) echo 2001:db8::10 ;; 4) echo 203.0.113.10 ;; *) echo self.example.com ;; esac; }
        hostHasRouteTo() { [[ "$1" != *:* || -n "${TP_V6:-}" ]]; }
        pgrep() { [[ -n "${TP_PID}" ]] && echo "$$"; }
        readInstallType() { coreKind=${TP_CORE}; }
        coreKind=${TP_CORE}; nginxConfigPath=/nonexistent/; nginxStaticPath=/nonexistent/static/
        eval "$1"' _ "$1"
)
tp_reset() {
    rm -rf "${TP_ROOT}" && mkdir -p "${TP_X}" "${TP_F}"
    jq -n --arg u "${TP_UUID}" '{inbounds: [{port: 443, protocol: "vless", settings: {clients: [{id: "uuid-secret-1", email: "alice-VLESS_TCP"}, {id: "uuid-secret-2", email: "carol-VLESS_TCP"}, {id: $u, email: ($u + "-VLESS_TCP")}]}}]}' >"${TP_X}/02_VLESS_TCP_inbounds.json"
    jq -n '{inbounds: [{port: 2053, protocol: "dokodemo-door", tag: "dokodemo-in-VLESSReality"}, {port: 45987, listen: "127.0.0.1", settings: {clients: [{id: "uuid-secret-1", email: "alice-VLESS_Reality_Vision"}]}}]}' >"${TP_X}/07_VLESS_vision_reality_inbounds.json"
    printf '%s\n' '{"outbounds":[{"tag":"z_direct_outbound","protocol":"freedom"}]}' >"${TP_X}/z_direct_outbound.json"
    jq -n '{routing: {rules: [{ruleTag: "local-block-ip", ip: ["127.0.0.0/8"], outboundTag: "local_block"}, {domain: ["domain:gstatic.com"], outboundTag: "z_direct_outbound"}]}}' >"${TP_X}/09_routing.json"
}
tp_model() { run_tp "topoCollect ${1:-false}" 2>/dev/null; }

# 没接链式：入站全称、账号的协议集合、默认走直连
tp_reset
_tp=$(tp_model)
assert_equals 'VLESS+TCP[TLS_Vision]|tcp :443|VLESS+Reality+Vision|tcp :2053' "$(jq -r '.inbounds | "\(.[0].name)|\(.[0].sub)|\(.[1].name)|\(.[1].sub)"' <<<"${_tp}")" \
    "路由总览：入站写全称，Reality 的端口取对外的那个，不取回环上的"
assert_equals 'all|[0]' "$(jq -r '.accounts[] | select(.name == "alice") | .protocols' <<<"${_tp}")|$(jq -c '.accounts[] | select(.name == "carol") | .protocols' <<<"${_tp}")" \
    "路由总览：alice 开了全部协议，carol 只开一个"
assert_equals 'direct|全部|203.x.x.x|' "$(jq -r '"\(.flows[0].exit)|\(.flows[0].when)|\(.exits[0].host)|\(.exits[0].host2 // "")"' <<<"${_tp}")" \
    "路由总览：没接链式、没有分流时全走直连，本机地址默认也打码（带地址族取，Reality 自偷时也不会标成域名）；指向默认出口的 gstatic 不算一条分流"
assert_equals '203.0.113.10|2001:db8::10' "$(TP_V6=1 tp_model true | jq -r '.exits[0] | "\(.host)|\(.host2)"')" "路由总览：双栈机器的直连两个地址都标"
jq '.outbounds[0].settings.domainStrategy = "ForceIPv4"' "${TP_X}/z_direct_outbound.json" >"${TP_X}/d.tmp" && mv "${TP_X}/d.tmp" "${TP_X}/z_direct_outbound.json"
assert_equals '203.0.113.10|' "$(TP_V6=1 tp_model true | jq -r '.exits[0] | "\(.host)|\(.host2 // "")"')" "路由总览：直连限定了 IPv4 时双栈也只标 IPv4"
assert_contains "$(jq -r '.generated' <<<"${_tp}")" " UTC" "路由总览：页头时间带时区，几台机器的页面放在一起比得出先后"
assert_equals "0" "$(grep -Ec "uuid-secret|rawHost|203[.]0[.]113[.]10|${TP_UUID}" <<<"${_tp}")" "路由总览：模型里没有 UUID，也没有未打码的地址"
assert_contains "$(tp_model true)" "203.0.113.10" "路由总览：--full 才显示本机地址"
assert_equals "" "$(jq -r '.host' <<<"${_tp}")" "路由总览：默认不写主机名，截图和地址打码一样认不出机器"
assert_not_empty "$(tp_model true | jq -r '.host')" "路由总览：--full 才写主机名"

# 多链路：密钥和 ip、port 并排放在状态文件里，只能取需要的字段；出口标下一跳，下一跳是中继时注明，出站配置缺失的标红
tp_reset
_tpOrphanUuid=0123abcd-1234-abcd-0000-123456789abc
jq -n --arg u "${TP_UUID}" --arg orphan "${_tpOrphanUuid}" '{mode: "multi_chain", default_chain: "a", accounts: {alice: "b", zed: "nosuch", ($u): "nosuch", ($orphan): "nosuch"},
    rules: [{type: "custom", value: "x.example, w.example", chain: "b"}, {type: "ip_cidr", value: "1.2.3.0/24", chain: "b"}, {type: "custom", value: "y.example", chain: "a"}],
    chains: [{name: "a", ip: "198.51.100.20", port: 50080, method: "m", password: "pw-secret-a"}, {name: "b", ip: "198.51.100.30", port: 44074, method: "m", password: "pw-secret-b"},
             {name: "c", ip: "198.51.100.40", port: 1, method: "m", password: "pw-secret-c"},
             {name: "jp_owner", ip: "198.51.100.50", port: 443, source: "external", external_type: "vless", external_node_id: "n1"}]}' >"${TP_C}/chain_multi_info.json"
printf '%s\n' '{"outbounds":[{"tag":"a","server":"198.51.100.20","server_port":50080,"password":"pw-secret-a"}]}' >"${TP_F}/chain_outbound_a.json"
printf '%s\n' '{"outbounds":[{"tag":"b-hop-1","server":"192.0.2.1","server_port":40000,"password":"pw-secret-r"},{"tag":"b","server":"198.51.100.30","server_port":44074,"password":"pw-secret-b"}]}' >"${TP_F}/chain_outbound_b.json"
_tp=$(tp_model)
assert_equals '198.x.x.x:50080|192.x.x.x:40000|下一跳是中继，共 2 跳' "$(jq -r '[.exits[] | select(.key == "a" or .key == "b")] | "\(.[0].host):\(.[0].port)|\(.[1].host):\(.[1].port)|\(.[1].note)"' <<<"${_tp}")" \
    "路由总览（多链路）：出口标下一跳的地址和端口，不标最终出口；下一跳是中继时注明"
assert_equals 'b' "$(jq -r '.accounts[] | select(.name == "alice") | .exit' <<<"${_tp}")" "路由总览（多链路）：账号指定的出口带上"
assert_equals 'b|x.example 等 3 项' "$(jq -r '.flows[0] | "\(.exit)|\(.when)"' <<<"${_tp}")" "路由总览（多链路）：同一条链路的规则合成一根线，自定义域名写域名本身、按域名计数；指向默认链路的规则不重复画"
assert_equals '外部节点 1|vless|0' "$(jq -r '(.exits[] | select(.key == "jp_owner") | "\(.name)|\(.kind)") + "|" + ([.issues[] | select(contains("jp_owner"))] | length | tostring)' <<<"${_tp}")" \
    "路由总览（多链路）：外部节点的名字取自链接备注，默认打码，问题列表里也不露"
assert_equals 'jp_owner' "$(tp_model true | jq -r '.exits[] | select(.key == "jp_owner") | .name')" "路由总览（多链路）：--full 显示外部节点原名"
assert_equals 'a|其余（默认）' "$(jq -r '.flows[-1] | "\(.exit)|\(.when)"' <<<"${_tp}")" "路由总览（多链路）：默认链路"
assert_equals 'true' "$(jq -r '.exits[] | select(.key == "c") | .bad' <<<"${_tp}")" "路由总览（多链路）：状态里有、出站配置没有的链路标红"
assert_contains "$(jq -r '.issues[]' <<<"${_tp}")" "账号 zed 指定的出口 nosuch 不存在" "路由总览（多链路）：指向不存在链路的账号要报出来"
assert_equals "0" "$(grep -Ec "pw-secret|192[.]0[.]2[.]1|${TP_UUID}" <<<"${_tp}")" "路由总览（多链路）：模型里没有密钥"
assert_equals "0" "$(run_tp 'topoRenderHtml "$(topoCollect true)"' 2>/dev/null | grep -c 'pw-secret')" "路由总览（多链路）：--full 的页面里也没有密钥"
_tpHtml=$(run_tp 'topoRenderHtml "$(topoCollect false)"' 2>/dev/null)
_short=${TP_UUID%%-*}
assert_equals yes "$( [[ "${_tpHtml}" == *">${_short}</text>"* && "${_tpHtml}" == *"<td>${_short}</td>"* &&
    "${_tpHtml}" == *"账号 ${_short} 指定的出口 nosuch 不存在"* && "${_tpHtml}" != *"${TP_UUID}"* &&
    "${_tpHtml}" == *"账号 ${_tpOrphanUuid%%-*} 指定的出口 nosuch 不存在"* && "${_tpHtml}" != *"${_tpOrphanUuid}"* ]] && echo yes)" \
    "路由总览：图、账号表、失效出口提示只显示 UUID 账号的首段"
_tpHtml=$(run_tp 'topoRenderHtml "$(topoCollect true)"' 2>/dev/null)
assert_equals yes "$( [[ "${_tpHtml}" == *"<td>${TP_UUID}</td>"* && "${_tpHtml}" == *"账号 ${TP_UUID} 指定的出口 nosuch 不存在"* ]] && echo yes)" \
    "路由总览：--full 保留完整 UUID 账号和它的失效出口提示"
# 本机类出口进总览：类型标清楚，WARP 的 endpoint 片段不算「出站配置没有」，私钥不进模型
jq '.chains += [{name: "w6", source: "warp", family: "ipv6"}, {name: "nf", source: "dns", server: "203.0.113.53"}, {name: "v4", source: "local", family: "ipv4"}]' \
    "${TP_C}/chain_multi_info.json" >"${TP_C}/chain_multi_info.json.t" && cp "${TP_C}/chain_multi_info.json.t" "${TP_C}/chain_multi_info.json" && rm -f "${TP_C}/chain_multi_info.json.t"
printf '%s\n' '{"endpoints":[{"type":"wireguard","tag":"w6","private_key":"pw-secret-w"}]}' >"${TP_F}/chain_outbound_w6.json"
printf '%s\n' '{"outbounds":[{"type":"direct","tag":"nf"}],"dns":{"servers":[{"type":"udp","tag":"dns-nf","server":"203.0.113.53"}]}}' >"${TP_F}/chain_outbound_nf.json"
printf '%s\n' '{"outbounds":[{"type":"direct","tag":"v4"}]}' >"${TP_F}/chain_outbound_v4.json"
_tp=$(tp_model)
assert_equals 'WARP IPv6|Cloudflare|false|解锁 DNS|203.x.x.x|false|本机 IPv4|203.x.x.x|false' "$(jq -r '[.exits[] | select(.key == "w6" or .key == "nf" or .key == "v4") | "\(.kind)|\(.host)|\(.bad // false)"] | join("|")' <<<"${_tp}")" \
    "路由总览（多链路）：WARP 标 Cloudflare，解锁 DNS 带服务器地址、本机 IPv4 带本机那一族的地址（都打码），都不标红"
assert_equals "0" "$(grep -c 'pw-secret' <<<"${_tp}")" "路由总览（多链路）：WARP 的私钥不进模型"

# sing-box 内核：入站里的密码和 UUID 不进模型
tp_reset
rm -f "${TP_X}"/*.json
jq -n '{inbounds: [{listen_port: 443, tag: "VLESSReality", users: [{name: "alice-VLESS_Reality_Vision", uuid: "uuid-secret-1"}]}]}' >"${TP_F}/07_VLESS_vision_reality_inbounds.json"
jq -n '{inbounds: [{listen_port: 2087, tag: "Hysteria2", users: [{name: "alice-Hysteria2", password: "pw-secret-h"}]}]}' >"${TP_F}/06_hysteria2_inbounds.json"
_tp=$(TP_CORE=2 tp_model)
assert_equals "0" "$(grep -c 'pw-secret\|uuid-secret' <<<"${_tp}")" "路由总览（sing-box）：模型里没有密码和 UUID"

# 本机当链式出口或中继：多一个收别的机器流量的入站
tp_reset
jq -n '{role: "exit", ip: "203.0.113.10", port: 50080, key: "pw-secret-a"}' >"${TP_C}/chain_exit_info.json"
_tp=$(tp_model)
assert_equals 'chain|tcp :50080|direct|来自入口' "$(jq -r '"\(.inbounds[-1].id)|\(.inbounds[-1].sub)|\(.inboundExits[0].exit)|\(.inboundExits[0].when)"' <<<"${_tp}")" "路由总览（链式出口）：入口来的流量从本机出去"
assert_equals 'all' "$(jq -r '.accounts[] | select(.name == "alice") | .protocols' <<<"${_tp}")" "路由总览（链式出口）：链式入站不算账号要开的协议"
# 出口机给自己配了出口与规则：经链路进来的流量和本机流量走同一张规则表，照规则画，不再一律画成直连
jq -n '{mode: "multi_chain", default_chain: "w", accounts: {}, rules: [{type: "custom", value: "x.example", chain: "nf"}],
    chains: [{name: "w", source: "warp", family: "ipv4"}, {name: "nf", source: "dns", server: "203.0.113.53"}]}' >"${TP_C}/chain_multi_info.json"
printf '%s\n' '{"endpoints":[{"type":"wireguard","tag":"w"}]}' >"${TP_F}/chain_outbound_w.json"
printf '%s\n' '{"outbounds":[{"type":"direct","tag":"nf"}]}' >"${TP_F}/chain_outbound_nf.json"
_tp=$(tp_model)
assert_equals '[["chain","nf","x.example"],["chain","w","其余（默认）"]]' "$(jq -c '[.inboundExits[] | [.inbound, .exit, .when]]' <<<"${_tp}")" \
    "路由总览（链式出口，有自己的出口表）：链路流量按出口机的规则各画一根线，默认那根指向默认出口"
jq '.rules = []' "${TP_C}/chain_multi_info.json" >"${TP_C}/chain_multi_info.json.t" && cp "${TP_C}/chain_multi_info.json.t" "${TP_C}/chain_multi_info.json" && rm -f "${TP_C}/chain_multi_info.json.t"
assert_equals '[["chain","w","来自入口"]]' "$(tp_model | jq -c '[.inboundExits[] | [.inbound, .exit, .when]]')" "路由总览（链式出口，只有默认出口）：一根线指向默认出口"
rm -f "${TP_C}/chain_multi_info.json"
rm -f "${TP_C}/chain_exit_info.json"
jq -n '{role: "relay", port: 40000, key: "pw-secret-a", downstream_hops: [{ip: "192.0.2.1", port: 1000, key: "pw-secret-r"}, {ip: "198.51.100.20", port: 50080, key: "pw-secret-b"}], total_hops: 3}' >"${TP_C}/chain_relay_info.json"
_tp=$(tp_model true)
assert_equals 'next|192.0.2.1|下一跳是中继，共 2 跳' "$(jq -r '.inboundExits[0].exit as $k | .exits[] | select(.key == $k) | "\(.key)|\(.host)|\(.note)"' <<<"${_tp}")" "路由总览（中继）：标下一跳的地址，后面还有中继时注明"
assert_equals "0" "$(grep -c 'pw-secret' <<<"${_tp}")" "路由总览（中继）：模型里没有密钥"

# 拼车与对不上的检查
tp_reset
mkdir -p "${TP_ROOT}/carpool"
jq -n '{enabled: true, billing: "both", members: {alice: {status: "active", upBytes: 0, downBytes: 0, quotaBytes: 0, expire: ""}, bob: {status: "disabled", reason: "quota", upBytes: 0, downBytes: 0, quotaBytes: 1, expire: ""}}}' >"${TP_ROOT}/carpool/state.json"
jq -n '{members: {alice: {}, bob: {}}}' >"${TP_ROOT}/carpool/members.json"
_tp=$(tp_model)
assert_equals 'disabled|未纳入计量' "$(jq -r '"\(.accounts[] | select(.name == "bob") | .status)|\(.accounts[] | select(.name == "carol") | .sub)"' <<<"${_tp}")" "路由总览（拼车）：停用的成员列出来，表外账号标未纳入计量"
assert_equals "[]" "$(jq -c '.issues' <<<"${_tp}")" "路由总览（拼车）：内核在跑、成员表一致时不报对不上"
jq -n '{members: {alice: {}, bob: {}, newbie: {}}}' >"${TP_ROOT}/carpool/members.json"
assert_contains "$(tp_model | jq -r '.issues[]')" "members.json 改过还没应用" "路由总览（拼车）：成员表改了没应用要报出来"
assert_contains "$(TP_PID="" tp_model | jq -r '.issues[]')" "Xray 没在运行" "路由总览：内核没在跑要报出来"
if [[ -r /proc/self/stat ]]; then
    touch -t 209901010000 "${TP_X}/09_routing.json"
    assert_contains "$(tp_model | jq -r '.issues[]')" "Xray 的配置比进程新" "路由总览：配置比进程新要报出来"
fi

# 入口：写文件的权限、拒绝写进 nginx 对外的目录、参数错误、没装内核
tp_reset
_tpOut="${MOCK_ROOT}/topo.html"
: >"${_tpOut}" && chmod 644 "${_tpOut}"
run_tp "topoCommand --out ${_tpOut}" >/dev/null 2>&1
assert_equals "0" "$?" "路由总览：--out 退出码 0"
assert_contains "$(cat "${_tpOut}")" "<svg" "路由总览：--out 写出页面"
if stat -c %a "${_tpOut}" >/dev/null 2>&1; then
    assert_equals "600" "$(stat -c %a "${_tpOut}")" "路由总览：页面文件只有 root 可读，已有文件的权限也收紧"
fi
mkdir -p "${TP_ROOT}/subscribe"
_tpSub=$(run_tp "topoCommand --out ${TP_ROOT}/subscribe/x.html; echo rc=\$?" 2>&1)
assert_contains "${_tpSub}" "rc=1" "路由总览：拒绝写进订阅目录（nginx 对外提供）"
assert_equals "no" "$([[ -e "${TP_ROOT}/subscribe/x.html" ]] && echo yes || echo no)" "路由总览：拒绝时文件没写出来"
assert_contains "$(run_tp 'topoCommand --bogus; echo rc=$?' 2>&1)" "rc=1" "路由总览：不认识的参数返回 1"
assert_contains "$(TP_CORE="" run_tp 'topoCommand; echo rc=$?' 2>&1)" "rc=1" "路由总览：没装内核返回 1"

# 页面端口在桥端口段里，分桥端口时要让开：撞上的话开页面会占掉一条链路的桥
_tpChains=$(jq -cn '{mode: "multi_chain", chains: [range(1; 99) | {name: "c\(.)", ip: "x", port: 1}], accounts: ([range(1; 99) | {key: "u\(.)", value: "c\(.)"}] | from_entries)}')
printf '%s\n' "${_tpChains}" >"${MOCK_ROOT}/topo-chains.json"
assert_equals "31209" "$(run_ca "chainAccountAssignPorts \"\$(cat ${MOCK_ROOT}/topo-chains.json)\"" 2>/dev/null | jq '[.chains[].bridge_port] | max')" "路由总览：桥端口分配让开页面端口 31210"
assert_equals "31210" "$(bash -c 'source lib/constants.sh; echo "${TOPO_PAGE_PORT}"')" "路由总览：页面端口是被两边封住的桥端口段的最后一个"

# 隧道命令照这次登录抄：直接登录用自己的；sudo 清掉了 SSH_CONNECTION 就从上层进程的环境里找，内网地址（1:1 NAT）换成公网地址
assert_equals "-p 2222 $(id -un)@203.0.113.7" "$(SSH_CONNECTION="198.51.100.9 50000 203.0.113.7 2222" SUDO_USER= run_tp 'topoSshTarget' 2>/dev/null)" "路由总览：隧道命令用登录时的端口与地址"
if [[ -r /proc/self/environ ]]; then
    assert_equals "-p 22 azureuser@203.0.113.10" \
        "$(SSH_CONNECTION="198.51.100.9 50000 10.0.0.4 22" USER=azureuser run_tp 'env -u SSH_CONNECTION -u USER bash -c "$(declare -f topoSshTarget getPublicIP); topoSshTarget"' 2>/dev/null)" \
        "路由总览：sudo 后从登录 shell 的环境找回用户与端口，内网地址换成公网地址"
fi

# Reality 日志开关：07 的 Reality 入站在 inbounds[1]（[0] 是 dokodemo），12 的在 [0]；按 realitySettings 找，不按下标
RLS_ROOT="${MOCK_ROOT}/rls.root/xray/conf"
mkdir -p "${RLS_ROOT}"
jq -n '{inbounds: [{tag: "dokodemo-in-VLESSReality", protocol: "dokodemo-door", settings: {address: "127.0.0.1"}},
    {tag: "VLESSReality", protocol: "vless", streamSettings: {security: "reality", realitySettings: {show: false, target: "x:443"}}}]}' \
    >"${RLS_ROOT}/07_VLESS_vision_reality_inbounds.json"
jq -n '{inbounds: [{tag: "VLESSRealityXHTTP", protocol: "vless", streamSettings: {security: "reality", realitySettings: {show: false}}}]}' \
    >"${RLS_ROOT}/12_VLESS_XHTTP_inbounds.json"
RLS_FN=$(sed -n '/^setRealityLogShow() {/,/^}/p' install.sh)
run_rls() {
    env RLS_FN="${RLS_FN}" RLS_ROOT="${RLS_ROOT}" bash -c '
        source lib/constants.sh; source lib/utils.sh; source lib/json-utils.sh
        eval "${RLS_FN}"
        configPath="${RLS_ROOT}/"
        '"$1"
}
run_rls 'setRealityLogShow true; echo rc=$?' >"${MOCK_ROOT}/rls.out" 2>&1
assert_contains "$(cat "${MOCK_ROOT}/rls.out")" "rc=0" "Reality 日志开关：true 返回 0"
assert_equals "true" "$(jq '.inbounds[1].streamSettings.realitySettings.show' "${RLS_ROOT}/07_VLESS_vision_reality_inbounds.json")" "Reality 日志开关：07 改的是 Reality 入站（inbounds[1]）"
assert_equals "null" "$(jq '.inbounds[0].streamSettings' "${RLS_ROOT}/07_VLESS_vision_reality_inbounds.json")" "Reality 日志开关：07 的 dokodemo 没被塞进 realitySettings"
assert_equals "true" "$(jq '.inbounds[0].streamSettings.realitySettings.show' "${RLS_ROOT}/12_VLESS_XHTTP_inbounds.json")" "Reality 日志开关：12 的 Reality 入站一起改"
assert_equals "0" "$(ls "${RLS_ROOT}" | grep -c '\.bak')" "Reality 日志开关：不留备份文件"
run_rls 'setRealityLogShow false; echo rc=$?' >/dev/null 2>&1
assert_equals "false" "$(jq '.inbounds[1].streamSettings.realitySettings.show' "${RLS_ROOT}/07_VLESS_vision_reality_inbounds.json")" "Reality 日志开关：false 改回去"
run_rls 'setRealityLogShow "true; rm -rf /"; echo rc=$?' >"${MOCK_ROOT}/rls.out" 2>&1
assert_contains "$(cat "${MOCK_ROOT}/rls.out")" "rc=1" "Reality 日志开关：非布尔字面量拒绝"
assert_equals "false" "$(jq '.inbounds[1].streamSettings.realitySettings.show' "${RLS_ROOT}/07_VLESS_vision_reality_inbounds.json")" "Reality 日志开关：拒绝时文件不动"
rm -f "${RLS_ROOT}/12_VLESS_XHTTP_inbounds.json"
run_rls 'setRealityLogShow true; echo rc=$?' >"${MOCK_ROOT}/rls.out" 2>&1
assert_contains "$(cat "${MOCK_ROOT}/rls.out")" "rc=0" "Reality 日志开关：没装 12 时只改 07、照常返回 0"

# ============================================================================
# 测试：核心二进制属主、Xray 日志目录、nginx.org 签名钥、收回不再用的端口、doctor 的防火墙与 nginx 更新、跳跃规则的启动前钩子
# ============================================================================

echo -e "${YELLOW}=== 测试 二进制属主、日志目录、nginx 签名钥、端口收回、doctor、跳跃钩子 ===${NC}"

# --- ownCoreBinary：stat / chown / chmod 桩掉（CI 不是 root） ---
OC_FN=$(sed -n '/^ownCoreBinary() {/,/^}/p' install.sh)
run_oc() {
    env OC_FN="${OC_FN}" OC_STAT="$1" OC_FILE="$2" bash -c '
        eval "${OC_FN}"
        stat() { echo "${OC_STAT}"; }
        chown() { echo "chown $*"; }
        chmod() { echo "chmod $*"; }
        ownCoreBinary "${OC_FILE}"; echo "rc=$?"' 2>&1 | paste -sd'|' -
}
: >"${MOCK_ROOT}/oc-bin"
assert_equals "chown 0:0 ${MOCK_ROOT}/oc-bin|chmod 755 ${MOCK_ROOT}/oc-bin|rc=0" "$(run_oc 1001:1001:655 "${MOCK_ROOT}/oc-bin")" \
    "ownCoreBinary：属主是上游打包机的 uid、模式 655 时收成 root:root 0755"
assert_equals "rc=0" "$(run_oc 0:0:755 "${MOCK_ROOT}/oc-bin")" "ownCoreBinary：已经是 root:root 0755 就不碰"
assert_equals "rc=0" "$(run_oc 1001:1001:655 "${MOCK_ROOT}/oc-missing")" "ownCoreBinary：二进制不在就不碰"
assert_equals "1 1 1" "$(grep -c 'tar --no-same-owner -xzf "${dir}/${tarName}"' install.sh) $(sed -n '/^handleSingBox() {/,/^}/p' install.sh | grep -c 'ownCoreBinary "${SINGBOX_BIN}"') $(sed -n '/^handleXray() {/,/^}/p' install.sh | grep -c 'ownCoreBinary "${XRAY_BIN}"')" \
    "sing-box 解包不照搬包里的属主；两个内核启动前都收一次属主"
assert_equals "" "$(grep -nE 'chmod 655' install.sh)" "核心与 warp-reg 的二进制不用 655（属主没有执行位、属组可写）"

# --- ensureXrayLogPaths：/tmp/Proxy-agent 下的日志改到 Xray 目录，别处的不动 ---
EL_FN=$(sed -n '/^ensureXrayLogPaths() {/,/^}/p' install.sh)
EL_ROOT="${MOCK_ROOT}/xraylog"
# run_el LOG_JSON → 写成 00_log.json 跑一次，打印提示与改后的 .log
run_el() {
    rm -rf "${EL_ROOT:?}" && mkdir -p "${EL_ROOT}/xray/conf"
    printf '%s\n' "$1" >"${EL_ROOT}/xray/conf/00_log.json"
    env EL_FN="${EL_FN}" PROXY_AGENT_DIR="${EL_ROOT}" bash -c '
        source lib/constants.sh; source lib/json-utils.sh
        eval "${EL_FN}"
        echoContent() { echo "$2"; }; t() { echo "$1 $2"; }
        ensureXrayLogPaths' 2>&1
    jq -c .log "${EL_ROOT}/xray/conf/00_log.json"
}
assert_equals " ---> XRAY_LOG_MOVED ${EL_ROOT}/xray/|{\"access\":\"${EL_ROOT}/xray/access.log\",\"error\":\"${EL_ROOT}/xray/error.log\",\"loglevel\":\"warning\",\"dnsLog\":false}" \
    "$(run_el '{"log":{"access":"/tmp/Proxy-agent/access.log","error":"/tmp/Proxy-agent/error.log","loglevel":"warning","dnsLog":false}}' | paste -sd'|' -)" \
    "ensureXrayLogPaths：最小日志模式写在 /tmp/Proxy-agent 的两个文件都改到 Xray 目录，别的字段不动"
assert_equals "{\"access\":\"/var/log/x.log\",\"error\":\"${EL_ROOT}/xray/error.log\"}" \
    "$(run_el '{"log":{"access":"/var/log/x.log","error":"/tmp/Proxy-agent/error.log"}}' | tail -1)" "ensureXrayLogPaths：只改落在 /tmp/Proxy-agent 下的那个"
assert_equals '{"error":"/etc/Proxy-agent/xray/error.log","loglevel":"warning"}' \
    "$(run_el '{"log":{"error":"/etc/Proxy-agent/xray/error.log","loglevel":"warning"}}' | paste -sd'|' -)" "ensureXrayLogPaths：日志不在 /tmp/Proxy-agent 下就不改、不提示"
assert_equals "0" "$(find "${EL_ROOT}" -name '*.bak*' | wc -l | tr -d ' ')" "ensureXrayLogPaths：不留备份文件"

# --- 访问日志默认关：模板写 none，存量机器在启动前补上；sing-box 的 info 改 warn；证书项的 OCSP 删掉（原文执行）---
assert_contains "$(sed -n '/XRAY_CONF_DIR}\/00_log.json" \]\]; then/,/^EOF/p' install.sh)" '"access": "none"' \
    "新装的 Xray 日志模板写明 access 为 none（有 log 段而不写这一项，Xray 把每条连接记到标准输出、进 journal）"
assert_contains "$(sed -n '/SINGBOX_FRAGMENT_DIR}\/00_log.json" \]\]; then/,/^EOF/p' install.sh)" '"level": "warn"' \
    "链式与旁挂用的 sing-box 日志模板是 warn（info 逐条记连接和 DNS 查询）"
_alTls=$(sed -n '/^        cat <<EOF >${XRAY_CONF_DIR}\/02_VLESS_TCP_inbounds.json/,/^EOF/p' install.sh)
assert_equals "1|0" "$(grep -c '"certificateFile"' <<<"${_alTls}")|$(grep -c 'ocspStapling' <<<"${_alTls}")" \
    "0 的证书项不再写 ocspStapling（Let's Encrypt 的证书不带 OCSP 地址，写了每小时往 error.log 记一条 ignoring invalid OCSP）"
AL_ROOT="${MOCK_ROOT}/access-log.root"
AL_FN=$(sed -n '/^ensureXrayAccessLog() {/,/^}/p;/^ensureXrayOcspOff() {/,/^}/p;/^ensureSingBoxLogLevel() {/,/^}/p' install.sh)
assert_equals "3" "$(grep -cE '^(ensureXrayAccessLog|ensureXrayOcspOff|ensureSingBoxLogLevel)\(\) \{$' <<<"${AL_FN}")" "日志与 OCSP 的启动前修正：抽到三个函数原文"
# run_al FILE JSON CALL → 把 JSON 写成安装根下的 FILE（none 不建），跑 CALL；打印提示、rc、之后的文件，| 分隔
run_al() {
    rm -rf "${AL_ROOT}" && mkdir -p "${AL_ROOT}/xray/conf" "${AL_ROOT}/sing-box/conf/config"
    [[ "$2" == none ]] || printf '%s\n' "$2" >"${AL_ROOT}/$1"
    env PROXY_AGENT_DIR="${AL_ROOT}" AL_FN="${AL_FN}" AL_FILE="${AL_ROOT}/$1" AL_CALL="$3" bash -c '
        source lib/constants.sh; source lib/utils.sh; source lib/json-utils.sh
        eval "${AL_FN}"
        t() { printf "%s" "$1"; [[ $# -gt 1 ]] && printf " %s" "${@:2}"; return 0; }
        echoContent() { echo "$2"; }
        eval "${AL_CALL}"; echo "rc=$?"
        jq -c . "${AL_FILE}" 2>/dev/null || echo none' 2>&1 | paste -sd'|' -
}
al_x() { run_al xray/conf/00_log.json "$1" ensureXrayAccessLog; }
assert_equals ' ---> XRAY_ACCESS_LOG_OFF|rc=0|{"log":{"error":"/x/error.log","loglevel":"warning","dnsLog":false,"access":"none"}}' \
    "$(al_x '{"log":{"error":"/x/error.log","loglevel":"warning","dnsLog":false}}')" "访问日志（旧版装的，没写 access）：补成 none 并说一声，别的字段不动"
assert_equals 'rc=0|{"log":{"access":"/x/access.log","error":"/x/error.log","loglevel":"warning"}}' \
    "$(al_x '{"log":{"access":"/x/access.log","error":"/x/error.log","loglevel":"warning"}}')" "访问日志：写了路径的是机主自己开的，不动、不提示"
assert_equals 'rc=0|{"log":{"access":"none","loglevel":"info"}}' "$(al_x '{"log":{"access":"none","loglevel":"info"}}')" "访问日志：已经是 none 的不动"
assert_equals 'rc=0|{"inbounds":[]}' "$(al_x '{"inbounds":[]}')" "访问日志：文件里没有 log 段就不加（Xray 没有 log 配置时本来就不记）"
assert_equals 'rc=0|none' "$(al_x none)" "访问日志：没有 00_log.json 时什么都不建"
assert_equals "0" "$(find "${AL_ROOT}" -name '*.bak*' | wc -l | tr -d ' ')" "访问日志：不留备份文件"
al_o() { run_al xray/conf/02_VLESS_TCP_inbounds.json "$1" ensureXrayOcspOff; }
assert_equals 'rc=0|{"inbounds":[{"port":443,"streamSettings":{"security":"tls","tlsSettings":{"alpn":["h2"],"certificates":[{"certificateFile":"/t/a.crt","keyFile":"/t/a.key"}]}}}]}' \
    "$(al_o '{"inbounds":[{"port":443,"streamSettings":{"security":"tls","tlsSettings":{"alpn":["h2"],"certificates":[{"certificateFile":"/t/a.crt","keyFile":"/t/a.key","ocspStapling":3600}]}}}]}')" \
    "OCSP（旧版装的）：证书项里脚本写的 3600 删掉，别的字段不动"
assert_equals 'rc=0|{"inbounds":[{"streamSettings":{"tlsSettings":{"certificates":[{"certificateFile":"/t/a.crt","ocspStapling":600},{"certificateFile":"/t/b.crt"}]}}},{"port":1}]}' \
    "$(al_o '{"inbounds":[{"streamSettings":{"tlsSettings":{"certificates":[{"certificateFile":"/t/a.crt","ocspStapling":600},{"certificateFile":"/t/b.crt","ocspStapling":3600}]}}},{"port":1}]}')" \
    "OCSP：别的值是机主手改的，留着；同一个文件里只删 3600 的那一项，没有 TLS 的入站不受影响"
assert_equals 'rc=0|{"inbounds":[{"streamSettings":{"tlsSettings":{"certificates":[{"certificateFile":"/t/a.crt"}]}}}]}' \
    "$(al_o '{"inbounds":[{"streamSettings":{"tlsSettings":{"certificates":[{"certificateFile":"/t/a.crt"}]}}}]}')" "OCSP：本来就没有这一项的不动"
assert_equals 'rc=0|none' "$(al_o none)" "OCSP：配置目录是空的也不报错"
al_s() { run_al sing-box/conf/config/00_log.json "$1" 'ensureSingBoxLogLevel "${SINGBOX_FRAGMENT_DIR}/"'; }
assert_equals ' ---> SINGBOX_LOG_LEVEL_LOWERED|rc=0|{"log":{"disabled":false,"level":"warn","timestamp":true}}' \
    "$(al_s '{"log":{"disabled":false,"level":"info","timestamp":true}}')" "sing-box 日志级别（旧版模板写的 info）：改成 warn 并说一声，别的字段不动"
assert_equals 'rc=0|{"log":{"level":"debug"}}' "$(al_s '{"log":{"level":"debug"}}')" "sing-box 日志级别：别的值是手改的，不动"
assert_equals 'rc=0|{"log":{"level":"warn"}}' "$(al_s '{"log":{"level":"warn"}}')" "sing-box 日志级别：已经是 warn 的不动、不提示"
assert_equals 'rc=0|none' "$(al_s none)" "sing-box 日志级别：没有 00_log.json 时什么都不建"
_alXray=$(sed -n '/^handleXray() {/,/^}/p' install.sh)
assert_equals "1|1|1" "$(grep -c '^        ensureXrayAccessLog$' <<<"${_alXray}")|$(grep -c '^        ensureXrayOcspOff$' <<<"${_alXray}")|$(sed -n '/^singBoxMergeConfig() {/,/^}/p' install.sh | grep -c '^    ensureSingBoxLogLevel "${fragmentDir}"$')" \
    "日志与 OCSP 的修正挂在 handleXray start 与 sing-box 合并之前（存量机器重启一次核心就改掉）"
# 日志菜单：开着 = access 是文件路径；关 = 写成 none，不是删掉这一项（原文执行，重启与 Reality 的 show 桩掉）。
# run_cl JSON INPUT → 00_log.json 写成 JSON，INPUT 逐行喂给菜单；打印菜单第 1 项的字样与调用序列、之后的文件，| 分隔
CL_FN=$(sed -n '/^checkLog() {/,/^}/p' install.sh)
run_cl() {
    rm -rf "${AL_ROOT}" && mkdir -p "${AL_ROOT}/xray/conf"
    printf '%s\n' "$1" >"${AL_ROOT}/xray/conf/00_log.json"
    env PROXY_AGENT_DIR="${AL_ROOT}" CL_FN="${CL_FN}" bash -c '
        source lib/constants.sh; source lib/utils.sh; source lib/json-utils.sh
        eval "${CL_FN}"
        t() { printf "%s" "$1"; }
        echoContent() { echo "$2"; }
        setRealityLogShow() { echo "show=$1"; }; reloadCore() { echo reload; }
        coreKind=1 configPath="${XRAY_CONF_DIR}/" totalProgress=1
        checkLog 1 2>&1 | sed -n "s/^1\.\(.*\)access日志$/\1/p; /^show=/p; /^reload$/p" | paste -sd, -
        jq -c . "${XRAY_CONF_DIR}/00_log.json"' <<<"$2" 2>&1 | paste -sd'|' -
}
_clDir="${AL_ROOT}/xray"
assert_equals "打开,show=true,reload,关闭|{\"log\":{\"access\":\"${_clDir}/access.log\",\"error\":\"/x/error.log\",\"loglevel\":\"warning\",\"dnsLog\":false}}" \
    "$(run_cl '{"log":{"access":"none","error":"/x/error.log","loglevel":"warning","dnsLog":false}}' 1)" "日志菜单：access 是 none 时显示「打开」，选了才写成文件路径"
assert_equals "关闭,show=false,reload,打开|{\"log\":{\"access\":\"none\",\"error\":\"/x/error.log\",\"loglevel\":\"info\",\"dnsLog\":false}}" \
    "$(run_cl '{"log":{"access":"/x/access.log","error":"/x/error.log","loglevel":"info","dnsLog":false}}' 1)" "日志菜单：关掉是写成 none（删掉这一项的话访问日志改打到标准输出），级别不变"
assert_contains "$(run_cl '{"log":{"error":"/x/error.log","loglevel":"warning"}}' "")" "打开|" "日志菜单：旧版装的没有 access 这一项，也显示「打开」"
assert_equals "关闭,show=false,reload,打开|{\"log\":{\"access\":\"none\",\"error\":\"${_clDir}/error.log\",\"loglevel\":\"warning\",\"dnsLog\":false}}" \
    "$(run_cl '{"log":{"access":"/x/access.log","error":"/x/error.log","loglevel":"debug","dnsLog":false}}' $'7\n4')" "日志菜单：最小日志 = warning 级别、access 关掉（以前反而把 access 打开）"
assert_equals "关闭,show=false,reload,打开,show=false,reload,打开|{\"log\":{\"access\":\"none\",\"error\":\"${_clDir}/error.log\",\"loglevel\":\"debug\",\"dnsLog\":false}}" \
    "$(run_cl '{"log":{"access":"/x/access.log","error":"/x/error.log","loglevel":"info"}}' $'7\n4\n7\n3\n0')" "日志菜单：最小日志后切 debug，返回时 access 仍关闭，只重载两次"
assert_equals "关闭,show=true,reload,关闭|{\"log\":{\"access\":\"/x/access.log\",\"error\":\"/x/error.log\",\"loglevel\":\"info\",\"dnsLog\":false}}" \
    "$(run_cl '{"log":{"access":"/x/access.log","error":"/x/error.log","loglevel":"warning","dnsLog":false}}' $'7\n2')" "日志菜单：换级别时 access 开着的照旧开着"
assert_equals "打开,show=false,reload,打开|{\"log\":{\"access\":\"none\",\"error\":\"/x/error.log\",\"loglevel\":\"debug\",\"dnsLog\":false}}" \
    "$(run_cl '{"log":{"access":"none","error":"/x/error.log","loglevel":"warning","dnsLog":false}}' $'7\n3')" "日志菜单：换级别时 access 关着的写成 none，不是删掉"
rm -rf "${AL_ROOT}"

# --- OpenRC 服务脚本的描述符上限：新装的带那一行，旧版写的在启动前补上（原文执行，/etc/init.d 换到临时目录）---
OR_ROOT="${MOCK_ROOT}/openrc.root"
OR_FN=$(sed -n '/^ensureOpenrcNofile() {/,/^}/p;/^installAlpineStartup() {/,/^}/p' install.sh | sed "s#/etc/init.d/#${OR_ROOT}/#g")
assert_equals "2" "$(grep -cE '^(ensureOpenrcNofile|installAlpineStartup)\(\) \{$' <<<"${OR_FN}")" "OpenRC 描述符上限：抽到两个函数原文"
run_or() { env PROXY_AGENT_DIR="${OR_ROOT}/pa" OR_FN="${OR_FN}" OR_ROOT="${OR_ROOT}" bash -c 'source lib/constants.sh; eval "${OR_FN}"; '"$1" 2>&1; }
rm -rf "${OR_ROOT}" && mkdir -p "${OR_ROOT}"
_orLine='if (ulimit -n 1048576) 2>/dev/null; then rc_ulimit="-n 1048576"; fi'
run_or 'installAlpineStartup xray; installAlpineStartup sing-box'
assert_equals "1|1|x|x" "$(grep -cxF "${_orLine}" "${OR_ROOT}/xray")|$(grep -cxF "${_orLine}" "${OR_ROOT}/sing-box")|$([[ -x "${OR_ROOT}/xray" ]] && echo x)|$([[ -x "${OR_ROOT}/sing-box" ]] && echo x)" \
    "OpenRC 描述符上限：新装的两个服务脚本都带那一行"
assert_equals "3" "$(grep -c '^${OPENRC_NOFILE_LINE}$' install.sh)" "OpenRC 描述符上限：三处写服务脚本的地方（Xray、sing-box、链式装的 sing-box）都带"
printf '%s\n' '#!/sbin/openrc-run' 'command="/x/xray"' 'command_background=true' >"${OR_ROOT}/xray"
run_or 'ensureOpenrcNofile xray; ensureOpenrcNofile xray; echo "rc=$?"' >/dev/null
assert_equals "1|${_orLine}" "$(grep -cF 'rc_ulimit' "${OR_ROOT}/xray")|$(tail -n 1 "${OR_ROOT}/xray")" "OpenRC 描述符上限（旧版装的）：补在脚本末尾，跑两次也只有一行"
printf '%s\n%s' '#!/sbin/openrc-run' 'command_background=true' >"${OR_ROOT}/xray"
run_or 'ensureOpenrcNofile xray' >/dev/null
assert_equals "rc=0|command_background=true|${_orLine}" "$(sh -n "${OR_ROOT}/xray" 2>&1; echo "rc=$?")|$(tail -n 2 "${OR_ROOT}/xray" | paste -sd'|' -)" \
    "OpenRC 描述符上限：手改过、末尾没有换行的脚本，补的那一行另起一行，脚本语法照样过"
printf '%s\n' '#!/sbin/openrc-run' 'rc_ulimit="-n 65535"' >"${OR_ROOT}/xray"
run_or 'ensureOpenrcNofile xray' >/dev/null
assert_equals 'rc_ulimit="-n 65535"' "$(grep -F 'rc_ulimit' "${OR_ROOT}/xray")" "OpenRC 描述符上限：机主自己写过 rc_ulimit 的不动"
rm -f "${OR_ROOT}/sing-box"
assert_equals "rc=0|" "$(run_or 'ensureOpenrcNofile sing-box; echo "rc=$?"')|$([[ -e "${OR_ROOT}/sing-box" ]] && echo exists)" "OpenRC 描述符上限：没有这个服务脚本（systemd 的机器）时什么都不建"
# 那一行排在脚本末尾：提不了上限（容器里没这个权限）时也得返回 0，不然 OpenRC 判脚本加载失败、服务起不来
assert_equals "rc=0 unset|rc=0 -n 1048576" \
    "$(run_or 'ulimit() { return 1; }; eval "${OPENRC_NOFILE_LINE}"; echo "rc=$? ${rc_ulimit:-unset}"')|$(run_or 'ulimit() { return 0; }; eval "${OPENRC_NOFILE_LINE}"; echo "rc=$? ${rc_ulimit:-unset}"')" \
    "OpenRC 描述符上限：提不了时不设 rc_ulimit 且返回 0，提得了才设"
assert_equals "1|1" "$(sed -n '/^handleXray() {/,/^}/p' install.sh | grep -c '^        ensureOpenrcNofile xray$')|$(sed -n '/^handleSingBox() {/,/^}/p' install.sh | grep -c '^        ensureOpenrcNofile sing-box$')" \
    "OpenRC 描述符上限：两个核心启动前都挂了修正"
rm -rf "${OR_ROOT}"
assert_equals "" "$(grep -n 'tmpLogDir\|mkdir -p "/tmp/Proxy-agent' install.sh)" "最小日志模式不再往 /tmp/Proxy-agent 写"

# --- addNginxAptRepo：系统路径挪到 MOCK_ROOT 下；gpg、curl、apt、lsb_release 桩掉 ---
AN_ROOT="${MOCK_ROOT}/nginxrepo"
AN_FN=$(sed -n '/^addNginxAptRepo() {/,/^}/p' install.sh | sed "s|/etc/apt/|${AN_ROOT}/etc/apt/|g; s|/usr/share/keyrings/|${AN_ROOT}/keyrings/|g")
AN_OFFICIAL=$'pub:-:2048:1:ABF5BD827BD9BF62:1313747554:1811172661::-:::scSC::::::23::0:\nfpr:::::::::573BFD6B3D8FBC641079A6ABABF5BD827BD9BF62:\nuid:-::::1716564661::F18C::nginx signing key <signing-key@nginx.com>::::::'
AN_OTHER=$'pub:-:4096:1:2FD21310B49F6B46:1716988950:::-:::scSC::::::23::0:\nfpr:::::::::8540A6F18833A80E9C1653A42FD21310B49F6B46:\nuid:-::::1716988950::7E7F::nginx signing key <signing-key-2@nginx.com>::::'
AN_SUB=$'pub:-:4096:1:2FD21310B49F6B46:1716988950:::-:::scSC::::::23::0:\nfpr:::::::::8540A6F18833A80E9C1653A42FD21310B49F6B46:\nsub:-:2048:1:ABF5BD827BD9BF62:1313747554::::::e::::::23:\nfpr:::::::::573BFD6B3D8FBC641079A6ABABF5BD827BD9BF62:'
# run_an COLONS [CURL_RC] [LSB] → gpg 的 import-show 打印 COLONS；打印提示与退出码
run_an() {
    rm -rf "${AN_ROOT:?}" && mkdir -p "${AN_ROOT}/etc/apt/sources.list.d" "${AN_ROOT}/etc/apt/preferences.d" "${AN_ROOT}/etc/apt/trusted.gpg.d" "${AN_ROOT}/tmp"
    : >"${AN_ROOT}/etc/apt/trusted.gpg.d/nginx_signing.asc"
    env AN_FN="${AN_FN}" AN_COLONS="$1" AN_CURL_RC="${2:-0}" AN_LSB="${3-trixie}" TMPDIR="${AN_ROOT}/tmp" PROXY_AGENT_DIR="${AN_ROOT}" bash -c '
        source lib/constants.sh
        eval "${AN_FN}"
        gpg() {
            if [[ "$*" == *--import-options* ]]; then printf "%s\n" "${AN_COLONS}"
            elif [[ "$*" == *--dearmor* ]]; then cat; fi
        }
        curl() {
            [[ "${AN_CURL_RC}" == 0 ]] || return "${AN_CURL_RC}"
            local out=
            while [[ $# -gt 0 ]]; do [[ "$1" == -o ]] && out=$2; shift; done
            printf KEY >"${out}"
        }
        lsb_release() { [[ -n "${AN_LSB}" ]] && echo "${AN_LSB}"; }
        apt() { :; }
        echoContent() { echo "$2"; }; t() { echo "$1"; }
        addNginxAptRepo debian; echo "rc=$?"' 2>&1 | paste -sd'|' -
}
assert_equals " ---> NGINX_REPO_NO_AUTO_UPDATE|rc=0" "$(run_an "${AN_OTHER}"$'\n'"${AN_OFFICIAL}")" "addNginxAptRepo：钥文件里有官网那把（另有别的钥也行）就配源"
assert_equals "deb [signed-by=${AN_ROOT}/keyrings/nginx-archive-keyring.gpg] https://nginx.org/packages/mainline/debian trixie nginx" \
    "$(cat "${AN_ROOT}/etc/apt/sources.list.d/nginx.list")" "addNginxAptRepo：源只认这把钥（signed-by），走 mainline"
assert_equals "KEY 644 no" "$(cat "${AN_ROOT}/keyrings/nginx-archive-keyring.gpg") $(stat -c %a "${AN_ROOT}/keyrings/nginx-archive-keyring.gpg" 2>/dev/null || stat -f %Lp "${AN_ROOT}/keyrings/nginx-archive-keyring.gpg") $([[ -e "${AN_ROOT}/etc/apt/trusted.gpg.d/nginx_signing.asc" ]] && echo yes || echo no)" \
    "addNginxAptRepo：钥写进 keyrings、644；trusted.gpg.d 里对所有源生效的那份收掉"
assert_equals $'Package: *\nPin: origin nginx.org\nPin: release o=nginx\nPin-Priority: 900' "$(cat "${AN_ROOT}/etc/apt/preferences.d/99nginx")" "addNginxAptRepo：优先级设置照旧"
assert_equals "0" "$(find "${AN_ROOT}/tmp" -mindepth 1 | wc -l | tr -d ' ')" "addNginxAptRepo：临时钥文件与 gpg 临时目录都删掉"
# an_untouched → 失败时什么都没配：没有 nginx.list、没有 keyring，旧的那份也还在，不留临时文件
an_untouched() {
    echo "$([[ -e "${AN_ROOT}/etc/apt/sources.list.d/nginx.list" || -e "${AN_ROOT}/keyrings/nginx-archive-keyring.gpg" ]] && echo written || echo clean)" \
        "$([[ -e "${AN_ROOT}/etc/apt/trusted.gpg.d/nginx_signing.asc" ]] && echo old-kept)" "$(find "${AN_ROOT}/tmp" -mindepth 1 | wc -l | tr -d ' ')"
}
assert_equals " ---> NGINX_KEY_FPR_MISMATCH|rc=1" "$(run_an "${AN_OTHER}")" "addNginxAptRepo：没有官网那把就不配，返回 1"
assert_equals "clean old-kept 0" "$(an_untouched)" "addNginxAptRepo：指纹不对时什么都不写，不留临时文件"
assert_equals " ---> NGINX_KEY_FPR_MISMATCH|rc=1" "$(run_an "${AN_SUB}")" "addNginxAptRepo：官网那把的指纹只出现在子钥上不算"
assert_equals " ---> NGINX_KEY_DOWNLOAD_FAILED|rc=1|clean old-kept 0" "$(run_an "${AN_OFFICIAL}" 22)|$(an_untouched)" "addNginxAptRepo：钥没下下来（curl -f 失败）就不配"
assert_equals " ---> NGINX_REPO_TOOLS_MISSING|rc=1|clean old-kept 0" "$(run_an "${AN_OFFICIAL}" 0 "")|$(an_untouched)" "addNginxAptRepo：取不到发行版代号就不配"
assert_equals "" "$(grep -n 'nginx_signing.key "\|/tmp/nginx_signing' install.sh)" "nginx 签名钥不再经固定的 /tmp 文件名"
rm -rf "${AN_ROOT:?}"

# --- releaseDroppedPorts / settlePortRules：配置不用了、也没有程序在听才收 ---
RP_FN=$(sed -n '/^standaloneRenewalNeedsHttp() {/,/^}/p;/^corePortEntries() {/,/^}/p;/^corePortExtras() {/,/^}/p;/^proxyPortsInUse() {/,/^}/p;/^releaseDroppedPorts() {/,/^}/p;/^settlePortRules() {/,/^}/p' install.sh)$'\n'"$(sed -n '/^portListed() {/,/^}/p' lib/utils.sh)"
# run_rp CODE → RP_X_TCP / RP_X_UDP / RP_S_TCP / RP_S_UDP 是两个内核配置里的端口，RP_SUB 是订阅端口，RP_LISTEN_TCP / _UDP 是在听的；
# RP_OWN_HIT、RP_REVOKE_HIT 是删得到的那条（PORT/PROTO）。打印删除调用与提示
run_rp() {
    env RP_FN="${RP_FN}" bash -c '
        eval "${RP_FN}"
        XRAY_CONF_DIR=X SINGBOX_FRAGMENT_DIR=S
        configuredPorts() { local v="RP_$1_${2^^}"; printf "%b" "${!v:-}"; }
        subscribeConfPort() { printf "%b" "${RP_SUB:-}"; }
        listeningPorts() { local v="RP_LISTEN_${1^^}"; printf "%b" "${!v:-}"; }
        removeOwnFirewallRules() { echo "own $1"; [[ "${RP_OWN_HIT:-}" == "$1" ]]; }
        revokePort() { echo "revoke $*"; [[ "${RP_REVOKE_HIT:-}" == "$1/$2" ]]; }
        echoContent() { echo "$2"; }; t() { echo "$1 $2"; }
        '"$1" 2>&1 | paste -sd'|' -
}
assert_equals "443/tcp|8443/tcp|443/udp|50930/tcp" "$(RP_X_TCP='443\n' RP_S_TCP='8443\n' RP_S_UDP='443\n' RP_SUB='50930\n' run_rp proxyPortsInUse)" \
    "proxyPortsInUse：两个内核的协议端口按网络列，加上独立端口的订阅"
assert_equals "own 2053/tcp|revoke 2053 tcp| ---> PORT_RULE_RELEASED 2053/tcp" \
    "$(RP_X_TCP='443\n8443\n' RP_LISTEN_TCP='443\n8443\n' RP_REVOKE_HIT=2053/tcp run_rp 'releaseDroppedPorts "$(printf "443/tcp\n2053/tcp\n8443/tcp\n")"')" \
    "releaseDroppedPorts：配置里不再有、也没有程序在听的 2053 收回，还在用的不碰"
assert_equals "" "$(RP_LISTEN_TCP='2053\n' RP_REVOKE_HIT=2053/tcp run_rp 'releaseDroppedPorts 2053/tcp')" "releaseDroppedPorts：配置不用了但还有程序在听（可能是用户自己的服务）就不收"
assert_equals "own 2053/tcp|revoke 2053 tcp" "$(run_rp 'releaseDroppedPorts 2053/tcp')" "releaseDroppedPorts：没删到规则就不说收回了"
assert_equals "own 443/udp|revoke 443 udp| ---> PORT_RULE_RELEASED 443/udp" "$(RP_X_TCP='443\n' RP_LISTEN_TCP='443\n' RP_OWN_HIT=443/udp run_rp 'releaseDroppedPorts "$(printf "443/tcp\n443/udp\n")"')" \
    "releaseDroppedPorts：同端口按协议分开算（卸了 Hysteria2 的 443/udp，Xray 的 443/tcp 留着）"
assert_equals "own 50930/tcp|revoke 50930 tcp| ---> PORT_RULE_RELEASED 50930/tcp" "$(RP_X_TCP='443\n' RP_LISTEN_TCP='443\n' RP_REVOKE_HIT=50930/tcp run_rp 'releaseDroppedPorts "$(printf "443/tcp\n50930/tcp\n")"')" \
    "releaseDroppedPorts：订阅并到节点端口后，原来的独立订阅端口收回"
assert_equals "" "$(RP_S_UDP='443\n' RP_OWN_HIT=443/udp RP_REVOKE_HIT=443/udp run_rp 'releaseDroppedPorts 443/udp')" \
    "releaseDroppedPorts：17 没装成退回时，沿用的端口旁挂的 6 还在用，不收"
_rpAcme="${MOCK_ROOT}/renewal-home/.acme.sh/site.example_ecc"
mkdir -p "${_rpAcme}"
printf "Le_Webroot='no'\n" >"${_rpAcme}/site.example.conf"
assert_equals "own 80/udp|revoke 80 udp" "$(HOME="${MOCK_ROOT}/renewal-home" run_rp 'releaseDroppedPorts "$(printf "80/tcp\n80/udp\n")"')" \
    "收回端口：standalone 续签留 80/tcp，80/udp 照常收回"
printf "Le_Webroot='dns_cf'\n" >"${_rpAcme}/site.example.conf"
assert_equals "own 80/tcp|revoke 80 tcp" "$(HOME="${MOCK_ROOT}/renewal-home" run_rp 'releaseDroppedPorts 80/tcp')" \
    "收回端口：只有 DNS 验证时闲置的 80/tcp 照常收回"
assert_equals "" "$(RP_REVOKE_HIT=2053/tcp run_rp 'releaseDroppedPorts ""; unset portsAtStart; settlePortRules')" "settlePortRules：没记过起点（定时任务、测试）就什么都不收"
assert_equals "own 2053/tcp|revoke 2053 tcp| ---> PORT_RULE_RELEASED 2053/tcp|after 443/tcp" \
    "$(RP_X_TCP='443\n' RP_LISTEN_TCP='443\n' RP_REVOKE_HIT=2053/tcp run_rp 'portsAtStart=$(printf "443/tcp\n2053/tcp\n"); settlePortRules; echo "after ${portsAtStart}"; settlePortRules')" \
    "settlePortRules：比起点收回，再把现在记成新起点（第二次不重复收）"
assert_equals "1 1 1 1" "$(sed -n '/^installSettle() {/,/^}/p' install.sh | grep -c 'settlePortRules') $(sed -n '/^refreshSubscribeAfterInstall() {/,/^}/p' install.sh | grep -c 'settlePortRules') $(sed -n '/^subscribeMergeExisting() {/,/^}/p' install.sh | grep -c 'settlePortRules') $(tail -3 install.sh | grep -c '^portsAtStart=$(proxyPortsInUse)$')" \
    "装机、追加与卸载协议、订阅并口之后各收一次；起点在进菜单前记"
assert_equals "0" "$(sed -n '/^unInstall() {/,/^}/p' install.sh | grep -c 'settlePortRules\|refreshSubscribeAfterInstall')" "整机卸载不走这条（ufw、firewalld 的放行整机卸载照旧不收）"

# --- doctor 的防火墙：认出了工具还要看默认策略 ---
DF_FN=$(sed -n '/^_doctorRow() {/,/^}/p;/^_doctorCheckFirewall() {/,/^}/p' install.sh)
# run_df UFW_STATUS DENIES → ufw 桩打印 UFW_STATUS；DENIES 非空时 firewallDefaultDenies 判默认拒绝
run_df() {
    env DF_FN="${DF_FN}" DF_UFW="$1" DF_DENIES="${2:-}" bash -c '
        eval "${DF_FN}"
        _doctorSection() { :; }; _doctorCheckFirewallPorts() { :; }
        ufw() { echo "${DF_UFW}"; }
        firewallDefaultDenies() { [[ -n "${DF_DENIES}" ]]; }
        inboundDefaultDenies() { return 1; }
        echoContent() { echo "$2"; }; t() { echo "$1${2:+ $2}"; }
        _doctorCheckFirewall' 2>&1 | tr -s ' '
}
assert_equals " [DOCTOR_STATUS_WARN] DOCTOR_CHECK_FIREWALL — DOCTOR_DETAIL_FIREWALL_DEFAULT_ALLOW ufw: Status: inactive" "$(run_df "Status: inactive")" \
    "doctor 防火墙：ufw 装了没开，入站默认放行，判警告"
assert_equals " [DOCTOR_STATUS_PASS] DOCTOR_CHECK_FIREWALL — ufw: Status: active" "$(run_df "Status: active" yes)" "doctor 防火墙：开着、默认拒绝，判通过"

# --- 认得出的放行：ufw 已加的规则、firewalld 的永久配置、带标记的 iptables / nft ---
AL_FN=$(sed -n '/^ufwAllowedPorts() {/,/^}/p;/^firewalldAllowedPorts() {/,/^}/p;/^ownMarkedAllowedPorts() {/,/^}/p;/^portAllowedIn() {/,/^}/p' install.sh)
AL_UFW=$'Added user rules (see \'ufw status\' for running firewall):\nufw allow 27771/tcp comment \'SSH (vpssec)\'\nufw allow 80/tcp
ufw allow from 203.0.113.5 to any port 40000 proto tcp\nufw allow 53\nufw limit 22/tcp\nufw allow 30000:31000/udp
ufw allow proto tcp from any to any port 8443,2083\nufw allow OpenSSH\nufw allow out 25/tcp\nufw route allow 9000/tcp\nufw deny 23/tcp
ufw allow in on eth0 to any port 2096 proto tcp'
AL_RICH='rule family="ipv4" source address="203.0.113.5" port port="40000" protocol="tcp" accept
rule family="ipv4" source address="203.0.113.5" port port="5000" protocol="tcp" reject'
run_al() {
    env AL_FN="${AL_FN}" AL_UFW="${AL_UFW}" AL_RICH="${AL_RICH}" bash -c '
        eval "${AL_FN}"
        ufw() { printf "%s\n" "${AL_UFW}"; }
        firewall-cmd() {
            case "$*" in
                "--permanent --list-ports") echo "8443/tcp 30000-31000/udp" ;;
                "--permanent --list-services") echo "ssh https" ;;
                "--permanent --service=ssh --get-ports") echo "22/tcp" ;;
                "--permanent --service=https --get-ports") echo "443/tcp" ;;
                "--permanent --list-rich-rules") printf "%s\n" "${AL_RICH}" ;;
            esac
        }
        iptables() { printf "%s\n" "-A INPUT -p tcp -m tcp --dport 443 -m comment --comment \"allow 443/tcp(Proxy-agent)\" -j ACCEPT" "-A INPUT -p tcp --dport 22 -j ACCEPT"; }
        ip6tables() { echo "-A INPUT -p udp -m udp --dport 443 -m comment --comment \"allow 443/udp(Proxy-agent)\" -j ACCEPT"; }
        nft() { echo "udp dport 30000-31000 counter packets 0 bytes 0 accept comment \"allow 30000:31000/udp(Proxy-agent)\""; }
        '"$1" 2>&1 | paste -sd' ' -
}
assert_equals "27771/tcp 80/tcp 40000/tcp 53/tcp 53/udp 22/tcp 30000:31000/udp 8443/tcp 2083/tcp 2096/tcp" "$(run_al ufwAllowedPorts)" \
    "ufwAllowedPorts：简写、限来源、限网卡、多端口、区间都认，没写协议的两个都算；应用名、出站、转发、拒绝的不算"
assert_equals "8443/tcp 30000:31000/udp 40000/tcp" "$(run_al firewalldAllowedPorts)" "firewalldAllowedPorts：直接放行的端口、accept 的富规则；reject 的不算"
assert_equals "22/tcp 443/tcp" "$(run_al 'firewalldAllowedPorts services')" "firewalldAllowedPorts services：区里各服务带的端口另列"
assert_equals "30000:31000/udp 443/tcp 443/udp" "$(run_al ownMarkedAllowedPorts)" "ownMarkedAllowedPorts：只认带 (Proxy-agent) 注释的"
assert_equals "yes yes no no" "$(for e in 443/tcp 30500/udp 30500/tcp 2053/tcp; do run_al "portAllowedIn ${e} \"\$(printf '443/tcp\n30000:31000/udp\n')\" && echo yes || echo no"; done | paste -sd' ' -)" \
    "portAllowedIn：同协议的单端口或区间盖住才算"

# --- doctor 的端口对账 ---
DP_FN=$(sed -n '/^_doctorRow() {/,/^}/p;/^_doctorCheckFirewallPorts() {/,/^}/p;/^portAllowedIn() {/,/^}/p' install.sh)$'\n'"$(sed -n '/^portListed() {/,/^}/p' lib/utils.sh)"
# run_dp → DP_ALLOWED 是 ufw 认出的放行，DP_MARKED 是带标记的，DP_INUSE 是配置里在用的，DP_LISTEN_TCP / _UDP 是在听的，DP_UID 默认 0
run_dp() {
    env DP_FN="${DP_FN}" bash -c '
        eval "${DP_FN}"
        id() { echo "${DP_UID:-0}"; }
        ufw() { :; }
        ufwAllowedPorts() { printf "%b" "${DP_ALLOWED:-}"; }
        ownMarkedAllowedPorts() { printf "%b" "${DP_MARKED:-}"; }
        proxyPortsInUse() { printf "%b" "${DP_INUSE:-}"; }
        sshListenPorts() { echo 27771; }
        listeningPorts() { local v="DP_LISTEN_${1^^}"; printf "%b" "${!v:-}"; }
        echoContent() { echo "$2"; }; t() { echo "$1${2:+ $2}${3:+ $3}"; }
        _doctorCheckFirewallPorts' 2>&1 | tr -s ' ' | paste -sd'|' -
}
assert_equals " [DOCTOR_STATUS_WARN] DOCTOR_CHECK_PORTS_ALLOWED — DOCTOR_DETAIL_PORTS_NOT_ALLOWED ufw 443/udp 8443/tcp| [DOCTOR_STATUS_WARN] DOCTOR_CHECK_PORTS_IDLE — DOCTOR_DETAIL_PORTS_IDLE 2053/tcp" \
    "$(DP_ALLOWED='27771/tcp\n80/tcp\n443/tcp\n2053/tcp\n30000:31000/udp\n' DP_INUSE='443/tcp\n8443/tcp\n443/udp\n30500/udp\n' DP_LISTEN_TCP='443\n8443\n27771\n' DP_LISTEN_UDP='443\n' run_dp)" \
    "doctor 端口对账：配置里有、ufw 没放行的列出来（区间盖住的不算）；放行了没人听的列出来，sshd 的端口与 80/tcp 不算"
assert_equals " [DOCTOR_STATUS_PASS] DOCTOR_CHECK_PORTS_ALLOWED — ufw| [DOCTOR_STATUS_WARN] DOCTOR_CHECK_PORTS_IDLE — DOCTOR_DETAIL_PORTS_IDLE 42356/udp" \
    "$(DP_ALLOWED='443/tcp\n' DP_MARKED='42356/udp\n' DP_INUSE='443/tcp\n' DP_LISTEN_TCP='443\n42356\n' run_dp)" "doctor 端口对账：带标记的放行也查有没有人听（同端口 TCP 有人听不算 UDP）"
assert_equals " [DOCTOR_STATUS_SKIP] DOCTOR_CHECK_PORTS_ALLOWED — DOCTOR_DETAIL_NEED_ROOT" "$(DP_UID=1000 run_dp)" "doctor 端口对账：不是 root 读不到配置与规则，跳过"
# firewalld：服务带的端口算放行，但不进「没人听」（dhcpv6-client 的 546/udp、cockpit 的 9090/tcp 是系统自带的，没有常驻监听）
DPF_FN=$(sed -n '/^_doctorRow() {/,/^}/p;/^_doctorCheckFirewallPorts() {/,/^}/p;/^portAllowedIn() {/,/^}/p' install.sh)$'\n'"$(sed -n '/^portListed() {/,/^}/p' lib/utils.sh)"
assert_equals " [DOCTOR_STATUS_PASS] DOCTOR_CHECK_PORTS_ALLOWED — firewalld| [DOCTOR_STATUS_WARN] DOCTOR_CHECK_PORTS_IDLE — DOCTOR_DETAIL_PORTS_IDLE 23456/tcp" \
    "$(env DPF_FN="${DPF_FN}" bash -c '
        eval "${DPF_FN}"
        id() { echo 0; }
        command() { [[ "$*" == "-v ufw" ]] && return 1; builtin command "$@"; }
        systemctl() { [[ "$*" == "is-active --quiet firewalld" ]]; }
        firewalldAllowedPorts() { if [[ "${1:-}" == services ]]; then printf "443/tcp\n546/udp\n9090/tcp\n22/tcp\n"; else printf "23456/tcp\n"; fi; }
        ownMarkedAllowedPorts() { :; }
        proxyPortsInUse() { echo 443/tcp; }
        sshListenPorts() { echo 22; }
        listeningPorts() { [[ "$1" == tcp ]] && echo 443; }
        echoContent() { echo "$2"; }; t() { echo "$1${2:+ $2}${3:+ $3}"; }
        _doctorCheckFirewallPorts' 2>&1 | tr -s ' ' | paste -sd'|' -)" \
    "doctor 端口对账（firewalld）：443 靠 https 服务放行也算；服务带的端口不进「没人听」，直接放行的才进"

# --- doctor 的 nginx 更新：只管 nginx.org 源装的；按本机索引比版本 ---
NU_FN=$(sed -n '/^_doctorRow() {/,/^}/p;/^_doctorCheckNginxUpdate() {/,/^}/p' install.sh | sed "s|/etc/apt/sources.list.d/nginx.list|${MOCK_ROOT}/nginx.list|")
# run_nu INSTALLED CANDIDATE → apt-cache policy 桩；dpkg --compare-versions 按字串比（够用）。NU_AGE 是这个源的索引上次刷新距今的天数，空 = 读不到
run_nu() {
    env NU_FN="${NU_FN}" NU_I="$1" NU_C="$2" NU_AGE="${NU_AGE:-}" bash -c '
        eval "${NU_FN}"
        apt-cache() { printf "nginx:\n  Installed: %s\n  Candidate: %s\n" "${NU_I}" "${NU_C}"; }
        dpkg() { [[ "$1" == --compare-versions && "$3" == gt && "$2" > "$4" ]]; }
        stat() { [[ -z "${NU_AGE:-}" ]] || echo "$(($(date +%s) - NU_AGE * 86400 - 60))"; }
        echoContent() { echo "$2"; }; t() { echo "$1${2:+ $2}${3:+ $3}"; }
        _doctorCheckNginxUpdate' 2>&1 | tr -s ' '
}
: >"${MOCK_ROOT}/nginx.list"
assert_equals " [DOCTOR_STATUS_WARN] DOCTOR_CHECK_NGINX_UPDATE — DOCTOR_DETAIL_NGINX_OUTDATED 1.31.8-1~trixie 1.31.9-1~trixie" "$(run_nu 1.31.8-1~trixie 1.31.9-1~trixie)" \
    "doctor nginx 更新：源里有更新的版本就警告（自动安全更新不管 nginx.org 源）"
assert_equals " [DOCTOR_STATUS_PASS] DOCTOR_CHECK_NGINX_UPDATE — 1.31.9-1~trixie" "$(NU_AGE=0 run_nu 1.31.9-1~trixie 1.31.9-1~trixie)" "doctor nginx 更新：已是最新就通过"
assert_equals " [DOCTOR_STATUS_WARN] DOCTOR_CHECK_NGINX_UPDATE — DOCTOR_DETAIL_NGINX_INDEX_MISSING 1.31.9-1~trixie" "$(run_nu 1.31.9-1~trixie 1.31.9-1~trixie)" \
    "doctor nginx 更新：本机没有这个源的索引时不说「已是最新」，报看不出来、先 apt update"
assert_equals " [DOCTOR_STATUS_SKIP] DOCTOR_CHECK_NGINX_UPDATE — DOCTOR_DETAIL_NGINX_NOT_INSTALLED" "$(run_nu "(none)" 1.31.9-1~trixie)" "doctor nginx 更新：没装就跳过"
assert_equals " [DOCTOR_STATUS_WARN] DOCTOR_CHECK_NGINX_UPDATE — DOCTOR_DETAIL_NGINX_INDEX_STALE 1.31.9-1~trixie 11" "$(NU_AGE=11 run_nu 1.31.9-1~trixie 1.31.9-1~trixie)" \
    "doctor nginx 更新：索引 7 天以上没刷新时不说「已是最新」，改报索引旧了（按旧索引比不出新版）"
assert_equals " [DOCTOR_STATUS_PASS] DOCTOR_CHECK_NGINX_UPDATE — 1.31.9-1~trixie" "$(NU_AGE=6 run_nu 1.31.9-1~trixie 1.31.9-1~trixie)" "doctor nginx 更新：索引在 7 天内就照常通过"
assert_contains "$(NU_AGE=30 run_nu 1.31.8-1~trixie 1.31.9-1~trixie)" "DOCTOR_DETAIL_NGINX_OUTDATED" "doctor nginx 更新：旧索引里已经看得到新版时照报有新版"
rm -f "${MOCK_ROOT}/nginx.list"
assert_equals "" "$(run_nu 1.31.8-1~trixie 1.31.9-1~trixie)" "doctor nginx 更新：没配 nginx.org 源就不出这一行"

# --- 端口跳跃的启动前钩子：/etc 挪到 MOCK_ROOT 下；systemctl 桩掉 ---
HB_ROOT="${MOCK_ROOT}/hophook"
HB_FN=$(sed -n '/^portHoppingRule() {/,/^}/p;/^portHoppingBootHook() {/,/^}/p;/^portHoppingServiceHook() {/,/^}/p' install.sh | sed "s|/etc/|${HB_ROOT}/etc/|g")
# run_hb CODE → 打印 daemon-reload 与 CODE 的输出
run_hb() {
    env HB_FN="${HB_FN}" bash -c '
        eval "${HB_FN}"
        systemctl() { echo "systemctl $*"; }
        '"$1" 2>&1 | paste -sd'|' -
}
hb_dropin="${HB_ROOT}/etc/systemd/system/sing-box.service.d/port-hopping-hysteria2.conf"
rm -rf "${HB_ROOT:?}" && mkdir -p "${HB_ROOT}/etc/systemd/system" && : >"${HB_ROOT}/etc/systemd/system/sing-box.service"
assert_equals "systemctl daemon-reload|rc=0" "$(run_hb 'portHoppingBootHook hysteria2 on 30000 30010 443; echo "rc=$?"')" "跳跃钩子（systemd）：写 drop-in 后 daemon-reload"
assert_equals "[Service]" "$(head -1 "${hb_dropin}")" "跳跃钩子（systemd）：drop-in 是 [Service] 段"
assert_equals "rc=0" "$(run_hb 'portHoppingBootHook hysteria2 on 30000 30010 443; echo "rc=$?"')" "跳跃钩子（systemd）：内容没变就不再 daemon-reload"
# 钩子里的命令真拿 sh 跑一遍：iptables / ip6tables 换成记账的假命令，-C 按 HB_HAVE 判有没有
mkdir -p "${HB_ROOT}/bin"
printf '#!/bin/sh\necho "$(basename "$0") $*" >>"%s/calls"\ncase "$*" in *" -C "*) [ -n "$HB_HAVE" ] ;; *) exit 0 ;; esac\n' "${HB_ROOT}" >"${HB_ROOT}/bin/iptables"
cp "${HB_ROOT}/bin/iptables" "${HB_ROOT}/bin/ip6tables" && chmod +x "${HB_ROOT}/bin/iptables" "${HB_ROOT}/bin/ip6tables"
hb_cmd=$(sed -n "s/^ExecStartPre=+\/bin\/sh -c '\(.*\)'$/\1/p" "${hb_dropin}")
_hopRule="PREROUTING -p udp --dport 30000:30010 -m addrtype --dst-type LOCAL -m comment --comment Proxy-agent_hysteria2_portHopping -j REDIRECT --to-ports 443"
rm -f "${HB_ROOT}/calls"; env PATH="${HB_ROOT}/bin:${PATH}" HB_HAVE= sh -c "${hb_cmd}"; _rc=$?
assert_equals "0|iptables -t nat -C ${_hopRule}|iptables -t nat -A ${_hopRule}|ip6tables -t nat -C ${_hopRule}|ip6tables -t nat -A ${_hopRule}" "${_rc}|$(paste -sd'|' - <"${HB_ROOT}/calls")" \
    "跳跃钩子（systemd）：启动前规则不在就补上，IPv4、IPv6 各一条，退出码 0（失败也不拦 sing-box）"
rm -f "${HB_ROOT}/calls"; env PATH="${HB_ROOT}/bin:${PATH}" HB_HAVE=1 sh -c "${hb_cmd}"
assert_equals "iptables -t nat -C ${_hopRule}|ip6tables -t nat -C ${_hopRule}" "$(paste -sd'|' - <"${HB_ROOT}/calls")" "跳跃钩子（systemd）：规则已在（netfilter-persistent 补过）就不重复加"
assert_equals "systemctl daemon-reload|gone" "$({ run_hb 'portHoppingBootHook hysteria2 off'; [[ -e "${hb_dropin%/*}" ]] || echo gone; } | paste -sd'|' -)" "跳跃钩子（systemd）：撤掉时连空目录一起删"
assert_equals "" "$(run_hb 'portHoppingBootHook hysteria2 off')" "跳跃钩子（systemd）：没挂过就什么都不做"
rm -rf "${HB_ROOT:?}/etc" && mkdir -p "${HB_ROOT}/etc/init.d" "${HB_ROOT}/etc/conf.d" && : >"${HB_ROOT}/etc/init.d/sing-box"
printf 'export FOO=1\n' >"${HB_ROOT}/etc/conf.d/sing-box"
run_hb 'portHoppingBootHook hysteria2 on 30000 30010 443' >/dev/null
assert_equals "export FOO=1|start_pre() { iptables -t nat -C ${_hopRule} 2>/dev/null || iptables -t nat -A ${_hopRule} 2>/dev/null; ip6tables -t nat -C ${_hopRule} 2>/dev/null || ip6tables -t nat -A ${_hopRule} 2>/dev/null; true; }" \
    "$(paste -sd'|' - <"${HB_ROOT}/etc/conf.d/sing-box")" "跳跃钩子（OpenRC）：conf.d 里加一行 start_pre，用户自己的行留着"
run_hb 'portHoppingBootHook hysteria2 off' >/dev/null
assert_equals "export FOO=1" "$(cat "${HB_ROOT}/etc/conf.d/sing-box")" "跳跃钩子（OpenRC）：撤掉只删自己那行"
rm -f "${HB_ROOT}/etc/conf.d/sing-box"; run_hb 'portHoppingBootHook hysteria2 on 30000 30010 443; portHoppingBootHook hysteria2 off' >/dev/null
assert_equals "no" "$([[ -e "${HB_ROOT}/etc/conf.d/sing-box" ]] && echo yes || echo no)" "跳跃钩子（OpenRC）：conf.d 只剩自己那行时撤掉就删文件"
rm -rf "${HB_ROOT:?}/etc"
assert_equals "1|0" "$(run_hb 'portHoppingBootHook hysteria2 on 30000 30010 443; echo $?; portHoppingBootHook hysteria2 off; echo $?')" "跳跃钩子：两种服务都没有时，挂返回 1（调用方黄字提示重启会丢），撤返回 0"
assert_equals "1 1" "$(sed -n '/^deletePortHoppingRules() {/,/^}/p' install.sh | grep -c 'portHoppingBootHook "${type}" off') $(sed -n '/^removeProtocolPortHopping() {/,/^}/p' install.sh | grep -c 'portHoppingBootHook "${type}" off')" \
    "删跳跃、卸协议都撤钩子（卸协议时规则不在也撤，不然下次启动按旧端口补回来）"
# 17 的跳跃目标是 Xray：钩子挂在 xray.service 上，sing-box 上留着的旧钩子（从 6 换过来的）撤掉；TUIC 照旧在 sing-box 上
rm -rf "${HB_ROOT:?}/etc" "${HB_ROOT}/xconf" && mkdir -p "${HB_ROOT}/etc/systemd/system" "${HB_ROOT}/xconf"
: >"${HB_ROOT}/etc/systemd/system/sing-box.service"
: >"${HB_ROOT}/etc/systemd/system/xray.service"
run_hb 'portHoppingBootHook hysteria2 on 30000 30010 443' >/dev/null
: >"${HB_ROOT}/xconf/17_hysteria_inbounds.json"
run_hb 'XRAY_CONF_DIR='"${HB_ROOT}"'/xconf; portHoppingBootHook hysteria2 on 30000 30010 443; echo "rc=$?"' >/dev/null
assert_equals "no yes" "$([[ -e "${hb_dropin}" ]] && echo yes || echo no) $([[ -e "${HB_ROOT}/etc/systemd/system/xray.service.d/port-hopping-hysteria2.conf" ]] && echo yes || echo no)" \
    "跳跃钩子：装着 17 时挂到 xray.service，sing-box 上的旧钩子撤掉"
assert_equals "[Service]" "$(head -1 "${HB_ROOT}/etc/systemd/system/xray.service.d/port-hopping-hysteria2.conf")" "跳跃钩子：Xray 的 drop-in 与 sing-box 的同一个写法"
run_hb 'XRAY_CONF_DIR='"${HB_ROOT}"'/xconf; portHoppingBootHook tuic on 30000 30010 4443' >/dev/null
assert_equals "yes" "$([[ -e "${HB_ROOT}/etc/systemd/system/sing-box.service.d/port-hopping-tuic.conf" ]] && echo yes || echo no)" "跳跃钩子：TUIC 装着 17 时也挂在 sing-box 上"
run_hb 'XRAY_CONF_DIR='"${HB_ROOT}"'/xconf; portHoppingBootHook hysteria2 off' >/dev/null
assert_equals "no" "$([[ -e "${HB_ROOT}/etc/systemd/system/xray.service.d" ]] && echo yes || echo no)" "跳跃钩子：撤掉时 Xray 上那份连空目录一起删"
run_hb 'XRAY_CONF_DIR='"${HB_ROOT}"'/xconf; portHoppingBootHook hysteria2 on 30000 30010 443' >/dev/null
rm -f "${HB_ROOT}/etc/systemd/system/xray.service"
run_hb 'XRAY_CONF_DIR='"${HB_ROOT}"'/xconf; portHoppingBootHook hysteria2 off' >/dev/null
assert_equals "no" "$([[ -e "${HB_ROOT}/etc/systemd/system/xray.service.d" ]] && echo yes || echo no)" "跳跃钩子：整机卸载先删了服务单元，撤的时候 drop-in 照样删，不留孤儿"
rm -rf "${HB_ROOT:?}/etc" && mkdir -p "${HB_ROOT}/etc/systemd/system"
assert_equals "1" "$(run_hb 'XRAY_CONF_DIR='"${HB_ROOT}"'/xconf; portHoppingBootHook hysteria2 on 30000 30010 443; echo $?')" "跳跃钩子：装着 17 而 Xray 没有服务单元时返回 1"
rm -rf "${HB_ROOT:?}"

# --- 重装 Hysteria2 或从 6 换成 17 之后：端口没变就按现在的写法重加一遍（钩子随之挂到现在的内核上）；换了端口就删掉跳跃并提示 ---
HF_FN=$(sed -n '/^hysteria2HoppingFollow() {/,/^}/p' install.sh)
# run_hf OLD NEW [RANGE] → 跳跃规则的区间是 RANGE（空就是没有），打印删除、重加与提示；HF_APPLY_RC 是重加的返回值
run_hf() {
    env HF_FN="${HF_FN}" HF_RANGE="${3:-}" HF_APPLY_RC="${HF_APPLY_RC:-0}" bash -c '
        eval "${HF_FN}"
        release=debian
        iptables-save() { :; }
        readPortHopping() { [[ -n "${HF_RANGE}" ]] && hysteria2PortHoppingStart=${HF_RANGE%-*} hysteria2PortHoppingEnd=${HF_RANGE#*-}; return 0; }
        deletePortHoppingRules() { echo "delete $*"; }
        portHoppingApply() { echo "apply $*"; return "${HF_APPLY_RC}"; }
        echoContent() { echo "$2"; }; t() { echo "$1 $2"; }
        hysteria2HoppingFollow "$@"' _ "$1" "$2" 2>&1 | paste -sd'|' -
}
assert_equals "delete hysteria2 30000 30010 443|apply hysteria2 30000 30010 443" "$(run_hf 443 443 30000-30010)" "跳跃跟随：端口没变，活规则删掉、按现在的写法重加"
assert_contains "$(HF_APPLY_RC=1 run_hf 443 443 30000-30010)" "HY2_HOPPING_READD_FAILED" "跳跃跟随：重加没成要说出来，不能悄悄丢了跳跃"
assert_equals "delete hysteria2 30000 30010 443| ---> HY2_HOPPING_DROPPED 443" "$(run_hf 443 8443 30000-30010)" "跳跃跟随：换了端口就删掉指向旧端口的跳跃并提示"
assert_equals "" "$(run_hf 443 8443)" "跳跃跟随：没有跳跃什么都不做"
assert_equals "" "$(run_hf "" 8443 30000-30010)" "跳跃跟随：之前没装过 Hysteria2 什么都不做"

# 活规则是旧写法（DNAT、不限本机地址）时，原文从头走一遍：跟随 → 内核启动跑钩子 → 读回。iptables 是拿文件当 nat 表的假命令，
# -C 按整条规则比（真 iptables 也是匹配与目标都对上才算有）；iptables-save 像真的那样在 -p udp 后面带 -m udp
HFL_ROOT="${MOCK_ROOT}/hopfollow"
HFL_FN=$(sed -n '/^hysteria2HoppingFollow() {/,/^}/p;/^readPortHopping() {/,/^}/p;/^deletePortHoppingRules() {/,/^}/p;/^portHoppingApply() {/,/^}/p;/^portHoppingRule() {/,/^}/p;/^portHoppingBootHook() {/,/^}/p;/^portHoppingServiceHook() {/,/^}/p' install.sh | sed "s|/etc/|${HFL_ROOT}/etc/|g")
rm -rf "${HFL_ROOT}" && mkdir -p "${HFL_ROOT}/bin" "${HFL_ROOT}/xconf" "${HFL_ROOT}/etc/systemd/system"
: >"${HFL_ROOT}/etc/systemd/system/xray.service"; : >"${HFL_ROOT}/etc/systemd/system/sing-box.service"; : >"${HFL_ROOT}/xconf/17_hysteria_inbounds.json"
cat >"${HFL_ROOT}/bin/iptables" <<'EOF'
#!/bin/sh
f="${HFL_ROOT}/$(basename "$0").rules"
[ "$1" = "-t" ] && shift 2
case "$1" in
    -A) shift; echo "$*" >>"$f" ;;
    -C) shift; grep -xF -- "$*" "$f" >/dev/null 2>&1 ;;
    -D) awk -v n="$3" 'NR != n' "$f" >"$f.tmp" && mv "$f.tmp" "$f" ;;
    -L) awk '{ print NR, $0 }' "$f" ;;
esac
EOF
cp "${HFL_ROOT}/bin/iptables" "${HFL_ROOT}/bin/ip6tables" && chmod +x "${HFL_ROOT}/bin/iptables" "${HFL_ROOT}/bin/ip6tables"
# run_hfl OLD_RULE… → 活规则是这几条时：打印读回的区间与最后 nat 表里的规则
run_hfl() {
    printf '%s\n' "$@" >"${HFL_ROOT}/iptables.rules"; : >"${HFL_ROOT}/ip6tables.rules"
    env PATH="${HFL_ROOT}/bin:${PATH}" HFL_ROOT="${HFL_ROOT}" HFL_FN="${HFL_FN}" bash -c '
        eval "${HFL_FN}"
        release=debian XRAY_CONF_DIR="${HFL_ROOT}/xconf"
        iptables-save() { sed "s/^/-A /; s/ -p udp --dport/ -p udp -m udp --dport/" "${HFL_ROOT}/iptables.rules"; }
        systemctl() { :; }; echoContent() { :; }; t() { :; }
        hysteria2HoppingFollow 443 443
        sh -c "$(sed -n "s/^ExecStartPre=+\/bin\/sh -c .\(.*\).\$/\1/p" "${HFL_ROOT}/etc/systemd/system/xray.service.d/port-hopping-hysteria2.conf")"
        readPortHopping hysteria2 443
        echo "range=${hysteria2PortHopping}"; cat "${HFL_ROOT}/iptables.rules"' 2>&1 | paste -sd'|' -
}
_hopNew="PREROUTING -p udp --dport 30000:30010 -m addrtype --dst-type LOCAL -m comment --comment Proxy-agent_hysteria2_portHopping -j REDIRECT --to-ports 443"
assert_equals "range=30000-30010|${_hopNew}" "$(run_hfl "PREROUTING -p udp --dport 30000:30010 -m comment --comment Proxy-agent_hysteria2_portHopping -j DNAT --to-destination :443")" \
    "跳跃跟随（活规则是旧写法）：换成一条现在写法的，内核启动时钩子不再补第二条，读回的区间是一行"
assert_equals "range=30000-30010|${_hopNew}" "$(run_hfl "PREROUTING -p udp --dport 30000:30010 -m addrtype --dst-type LOCAL -m comment --comment Proxy-agent_hysteria2_portHopping -j REDIRECT --to-ports 8443")" \
    "跳跃跟随（活规则指着别的端口）：改指现在的端口，仍只有一条"
assert_equals "range=30000-30010|${_hopNew}" "$(run_hfl "${_hopNew}")" "跳跃跟随（活规则已是现在的写法）：还是那一条"
assert_equals "${_hopNew}" "$(cat "${HFL_ROOT}/ip6tables.rules")" "跳跃跟随：IPv6 那条一起补上"
rm -rf "${HFL_ROOT}"

echo "=============================================="
echo -e "${YELLOW}测试结果汇总${NC}"
echo "=============================================="
echo -e "通过: ${GREEN}${TESTS_PASSED}${NC}"
echo -e "失败: ${RED}${TESTS_FAILED}${NC}"
echo ""

if [[ ${TESTS_FAILED} -eq 0 ]]; then
    echo -e "${GREEN}所有集成测试通过！${NC}"
    exit 0
else
    echo -e "${RED}有 ${TESTS_FAILED} 个测试失败！${NC}"
    exit 1
fi
