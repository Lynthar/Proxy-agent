#!/usr/bin/env bash
# ============================================================================
# constants.sh - Proxy-agent 常量定义（readonly，防误改）
# ============================================================================

# 防止重复加载
[[ -n "${_CONSTANTS_LOADED:-}" ]] && return 0
readonly _CONSTANTS_LOADED=1

# ============================================================================
# 安装根与布局：根可由环境变量覆盖（install.sh 开头已校验），其余全部派生，主脚本不再写字面量
# ============================================================================

readonly PROXY_AGENT_DIR="${PROXY_AGENT_DIR:-/etc/Proxy-agent}"
readonly XRAY_DIR="${PROXY_AGENT_DIR}/xray"
readonly XRAY_BIN="${XRAY_DIR}/xray"
readonly XRAY_CONF_DIR="${XRAY_DIR}/conf"
readonly SINGBOX_DIR="${PROXY_AGENT_DIR}/sing-box"
readonly SINGBOX_BIN="${SINGBOX_DIR}/sing-box"
readonly SINGBOX_CONF_DIR="${SINGBOX_DIR}/conf"
readonly SINGBOX_FRAGMENT_DIR="${SINGBOX_CONF_DIR}/config"
readonly SINGBOX_MERGED_CONFIG="${SINGBOX_CONF_DIR}/config.json"
# 上一次由脚本起这个内核的脚本版本。和当前版本不同，说明在跑的内核没用上本版的启动前修正：自更新不重启内核
readonly XRAY_STARTED_VERSION_FILE="${XRAY_DIR}/started_version"
readonly SINGBOX_STARTED_VERSION_FILE="${SINGBOX_DIR}/started_version"
# 链式代理与外部节点的状态文件住在 sing-box/conf 根，不是 conf/config/ 片段目录，merge 不读它们
readonly CHAIN_EXIT_INFO="${SINGBOX_CONF_DIR}/chain_exit_info.json"
readonly CHAIN_RELAY_INFO="${SINGBOX_CONF_DIR}/chain_relay_info.json"
readonly CHAIN_ENTRY_INFO="${SINGBOX_CONF_DIR}/chain_entry_info.json"
readonly CHAIN_MULTI_INFO="${SINGBOX_CONF_DIR}/chain_multi_info.json"
# 配置码最多几跳：导入时超了拒收，中继在下游前面加本机一跳，下游已满就不能再接
readonly CHAIN_MAX_HOPS=8
# 链式入口里 Xray 进 sing-box 的本机 socks 桥。按账号选出口在多链路里另开的桥占 +1 到 LAST，整段对代理用户封掉；
# 低于 Linux 临时端口段，也不与 randomPort 的 10000-30000 重叠
readonly CHAIN_BRIDGE_PORT=31111
readonly CHAIN_BRIDGE_PORT_LAST=31210
# 路由总览页面的端口：桥端口段最后一个，这段两边内核都按端口封，成员写成解析到 127.0.0.1 的域名也连不到。分桥端口时要跳过它
readonly TOPO_PAGE_PORT="${CHAIN_BRIDGE_PORT_LAST}"
# 拼车统计 API 从紧挨桥端口段的这段里挑：本机封锁按端口封、对所有目标生效，被封的端口因此都在 31111-31299 之内
readonly CARPOOL_API_PORT_FIRST=31211
readonly CARPOOL_API_PORT_LAST=31299
readonly EXTERNAL_NODE_FILE="${SINGBOX_CONF_DIR}/external_node_info.json"
readonly TLS_DIR="${PROXY_AGENT_DIR}/tls"
readonly SUBSCRIBE_DIR="${PROXY_AGENT_DIR}/subscribe"
readonly SUBSCRIBE_LOCAL_DIR="${PROXY_AGENT_DIR}/subscribe_local"
readonly SUBSCRIBE_REMOTE_DIR="${PROXY_AGENT_DIR}/subscribe_remote"
# 15 的 VLESS Encryption：服务端 600 秒票据，客户端 0rtt，认证用 X25519（末段分别是私钥与 xray x25519 -i 推出的 Password）
readonly XHTTP_TLS_DECRYPTION_PREFIX="mlkem768x25519plus.native.600s."
readonly XHTTP_TLS_ENCRYPTION_PREFIX="mlkem768x25519plus.native.0rtt."
# 订阅文件上次完整重建时的脚本版本：与 SCRIPT_VERSION 不同，菜单入口就沿用 salt 静默重建一次，新版的节点写法不用等机主查看订阅
readonly SUBSCRIBE_BUILT_VERSION_FILE="${SUBSCRIBE_LOCAL_DIR}/built_version"
# 伪装站目录是不是本脚本铺的、用的哪个模板。不放进站点目录：那里的文件对外取得到
readonly BLOG_SITE_MARK_FILE="${PROXY_AGENT_DIR}/blog_site"
# 屏蔽大陆网站的开关：文件在就开，两个内核启动前按它生成封锁规则
readonly MAINLAND_BLOCK_FILE="${PROXY_AGENT_DIR}/mainland_block"
# 屏蔽大陆网站的清单：v2fly 发布的 cn 转成的 sing-box 规则集，两个内核都从它生成规则，每天的定时任务换新
readonly MAINLAND_BLOCK_LIST="${PROXY_AGENT_DIR}/mainland_block_list.json"
# 补进清单的外企中国区站点与平台（含它们自己的接口与 CDN）：不在 .cn 下，v2fly 只把它们和全球服务在大陆的接入点混标成 @cn。
# 全球服务在大陆的下载、CDN 节点（windowsupdate、th.bing.com、Steam 的大陆下载）不收；Google 的大陆域名照下面放行
readonly MAINLAND_BLOCK_EXTRA='["steamchina.com","wmsjsteam.com",
"21vbc.com","21vbluecloud.com","21vbluecloud.net","aggresmart.com","blueaggrestore.com","bluecloudprod.com","mcchcdn.com","mschcdn.com","o365cn.com",
"azchcdna.com","azchcdnb.com","azchcdnc.com","azchcdnd.com","azchcdne.com","azchcdnf.com","azchcdng.com","azchcdnh.com","azchcdni.com","azchcdnj.com",
"azchcdnk.com","azchcdnl.com","azchcdnm.com","azchcdnn.com","azchcdno.com","azchcdnp.com","azchcdnq.com","azchcdnr.com","azchcdns.com",
"cn.bing.com","cn.bing.net","cn.mm.bing.net","bj1.api.bing.com","cn.windowssearch.com","ditu.live.com","engkoo.com",
"samsungcloudcn.com","samsunghealthcn.com","images-cn.ssl-images-amazon.com","images-cn-8.ssl-images-amazon.com",
"shanghaidisneyresort.com","cn.eset.com","sectigochina.com","shopeesz.com","bluearchive-cn.com"]'
# 屏蔽大陆网站时放行的 Google 大陆域名（.cn 下的几个与 gvt2-cn.com）：客户端按 Google 走代理，Play 商店连 services.googleapis.cn
readonly MAINLAND_BLOCK_EXEMPT='["googleapis.cn","google.cn","g.cn","gstatic.cn","ggpht.cn","gkecnapps.cn","googlecnapps.cn","gstaticcnapps.cn","gvt2-cn.com"]'
# 装机守卫的配置快照：装机流程开工时取，新内核起来后删；留着说明上一次装机没走完也没恢复成
readonly INSTALL_GUARD_DIR="${PROXY_AGENT_DIR}/backup/.install-guard"
# 伪装站模板的来源与名单（仓库里的目录名，英文版在 en/ 下同名），菜单里的序号按这个顺序
readonly BLOG_REPO_URL="https://github.com/Lynthar/website-examples/archive/refs/heads/main.zip"
readonly BLOG_TEMPLATES="cloud-drive game-zone net-disk play-hub stream-box video-portal music-flow podcast-hub ai-forge"
# 个性化用的词表（blogSitePersonalize）：站名是一个头加一个尾，另有 pages 目录与 css / js 文件的备选名
readonly BLOG_BRAND_HEADS="Nova Lumen Orbit Vertex Echo Pixel Astra Nimbus Quanta Helio Zenith Ember Cobalt Indigo Aero Solace Mira Tidal Arbor Onyx Flux Halo Juno Kite Lyra Maple Nexa Opal Pine Quill Raven Sable Terra Umbra Vela Wren Yarrow Zephyr Alto Brio Cinder Delta Fable Glint Harbor Ivory"
readonly BLOG_BRAND_TAILS="Hub Box Flow Zone Drive Base Works Deck Nest Port Loop Dock Cast Stack Field Point Wave Path Gate Mint Forge Labs Space Stream Vault Sphere Line Beam Grid Yard"
readonly BLOG_PAGE_DIRS="pages page site web view views content info portal sections main docs p s app"
readonly BLOG_ASSET_NAMES="app main site core bundle index theme base common global ui"
# 中文模板原样的首页的 SHA256：模板仓库现在的九个（顺序同 BLOG_TEMPLATES），接着是它上一版的九个（带 sitemap.xml 的那版）。
# 旧版铺下的伪装站首页还和其中一个一字不差时才就地个性化（ensureBlogSitePersonalized），机主改过首页的认不出来，也就不碰
readonly BLOG_PRISTINE_INDEX_SHA256="bc212e62002133b7e328811d19024c3a4fd9d63bac6ff1cf4f2c66541a12b68f fdcaf0419c5dedb57857a7898c0d72a3040feb21ab4f59772dafb37580f9498e bb28284451c4cf5d8ae040b4031f4aface8b05b17c2cb5d488bce0c73ba86a6c fb4ee43cde76fd4391ac7cf93b5672ce4612951aacc0dace383940f02998c636 5ebebe343672fda33381e465ced3d4c85f21605f87cd9cf84739acab1cce4a28 1f07b44192fb2e7dfd50129f1059d623d584ad6cb4fb9e08bf677780019cea1c 5ab2b3b905677e0f17f794af11a4dba6e5d76a142ced76a51a94a1bc22a7b443 abd53a4990604984c5d65ffd7e547e52937abf1d13d492f5136272ee6e0c05b4 32ed29eb65b2c8cfa6ef2068ed5712b928e4b6abb992e747c012cba6fc00b631 9b5aaaa5050177c955fa20819d9c07c3d5793e9a361676e7c49df85300c3d062 1434cdfe70d46e6fb144edc43586bcf8918e12a4ed7e8f7db149be0f760c0d5a dce879b4d841cf3fc83e35430e140a2ed9379ffc79fbb73a2da0584ce56392a3 15279ea1123f36be4720bc0988f6a8208e805362c9e5f26edc2160be9862e8ee d72533f67466ce8852e0a84e04a7653e8f9ae621df14c687374aafbfb0537fcc 0fb5d48b5c3a85cd5ac14d4e974ee555920768f3004208be45550f01a59ad607 97db0b0a5937c657d2d9dc3bee5f0b85acd1b89850c7357f1ce4fe2c4a3abfc2 c490683d462040a24e7b55b18b71a242843c3b953f2fe42d45fad8756afe886f e78ea0ffc143dfbeb5650125c49b6f1809d897ae923fb6c53a079dbb92263983"
# subscribe.conf 第一行记的模板修订号：renderSubscribeConf 的输出一改就加一，旧号的机器进菜单时按原端口与域名重写
readonly SUBSCRIBE_CONF_REVISION=6
# 订阅响应的 subscription-userinfo 从这个 nginx map 来；文件名要与 renderSubscribeConf 里 include 的通配对得上
readonly SUBSCRIBE_USERINFO_MAP="${PROXY_AGENT_DIR}/subscribe_userinfo.map"
# 脚本写进 nginx 配置目录（nginxConfigPath）的文件。配置快照整套带上、恢复时整套换：里面写着域名与证书的绝对路径，
# 只换 tls/ 不换它们，nginx -t 就过不了。脚本往那个目录多写一种文件时加到这里
readonly NGINX_SCRIPT_CONFS="alone.conf subscribe.conf subscribe_locations.inc reality_dest.conf http_redirect.conf sing_box_VMess_HTTPUpgrade.conf"
readonly CONFIG_SNAPSHOT_ITEMS="xray/conf sing-box/conf tls lang_pref carpool"
readonly WARP_DIR="${PROXY_AGENT_DIR}/warp"
# 拼车状态住安装根下的 carpool/，不能进 xray/conf：-confdir 会把目录里所有 .json 当配置读
readonly CARPOOL_DIR="${PROXY_AGENT_DIR}/carpool"
readonly CARPOOL_MEMBERS_FILE="${CARPOOL_DIR}/members.json"
readonly CARPOOL_STATE_FILE="${CARPOOL_DIR}/state.json"
readonly CARPOOL_TELEGRAM_FILE="${CARPOOL_DIR}/telegram.conf"
readonly CARPOOL_LOCK_FILE="${CARPOOL_DIR}/.lock"
readonly CARPOOL_LOG_FILE="${PROXY_AGENT_DIR}/crontab_carpool.log"
readonly CARPOOL_PAGE_DIR="${SUBSCRIBE_DIR}/carpool"

# ============================================================================
# 版本下限
# ============================================================================

# 最低支持的 sing-box 版本
# 路由级 sniff/resolve action 需 1.11+；生成的配置还用了 1.12 引入的
# domain_resolver 与新格式 DNS server（{type,tag}），故必须 1.12+
readonly SINGBOX_MIN_VERSION="1.12.0"

# Reality 入站显式写的最低客户端版本。Xray-core 26.7.11、26.7.28 两个预发布未写时默认 26.3.27，会拒掉脚本自己
# 发的 sing-box/clash 订阅（sing-box 1.14.4 及更早报 1.8.1、mihomo 与 1.14.5 起的 sing-box 报 1.8.2）；26.9.9 起没有默认值。
# 只用 Xray 客户端、想收紧的用户可手动改成 26.3.27
readonly REALITY_MIN_CLIENT_VER="1.8.0"
# Reality 目标选本机域名时转交连接的落点：nginx 只在回环上听、用这个域名的证书。不指订阅端口（订阅一改一删 Reality 就断），
# 也不经公网 IP 回连自己（云上的 1:1 NAT 常常不回环）。避开端口池、链式桥与拼车 API 段、nginx 的 31300 / 31302 回落
readonly REALITY_LOCAL_DEST_PORT=31305
# Reality / ShadowTLS 服务端每条新连接都先拨目标、等它回 ServerHello，目标远就每条连接多等约两个来回。回车随机时在握手最快的
# DEST_PICK_TOP 个里、比最快的慢不过 DEST_PICK_SPREAD_MS 毫秒的随机挑（留着随机，各台机器才不扎堆用同一个目标）；超过 DEST_SLOW_MS 就提醒
readonly DEST_PICK_TOP=5
readonly DEST_PICK_SPREAD_MS=30
readonly DEST_SLOW_MS=100
# OpenRC 服务脚本里的一行：能把描述符上限提到 1048576 就提（Alpine 的 init 给的硬上限是 4096，一条代理连接占两个），容器里没这个
# 权限就不设。必须是 if 形式：写成 A && B 又排在脚本末尾时，A 不成立整个脚本的返回码非零，OpenRC 判加载失败、服务起不来
readonly OPENRC_NOFILE_LINE='if (ulimit -n 1048576) 2>/dev/null; then rc_ulimit="-n 1048576"; fi'
# 15（VLESS+XHTTP+TLS）的入站只在回环上听，nginx 的 h2 块按路径 grpc_pass 到这里。与上面同样避开那些段，也避开 sing-box 11 的 31306
readonly XHTTP_TLS_LOCAL_PORT=31307
# Clash 订阅里 XHTTP 节点的连接复用：mihomo 不写就不复用，每条代理连接都重新握手；1.19.23 起认，更早的忽略。值取 mihomo 文档的示例，
# h-max-request-times 要低于 nginx 默认的 keepalive_requests（1000）：15 经 nginx 进来，请求数到了 nginx 就关连接
readonly CLASH_XHTTP_REUSE_SETTINGS=$'      reuse-settings:\n        max-concurrency: "16-32"\n        h-max-request-times: "600-900"\n        h-max-reusable-secs: "1800-3000"'

# Xray-core 的默认版本。26.9.9 起 REALITY 服务端要求 ClientHello 带 X25519MLKEM768 份额，官方 sing-box 1.14.5 才不再剥掉它
# （SagerNet/sing-box#4520）：更早的 sing-box 系客户端连 7 / 12 报 reality verification failed。升级菜单装这个版本
readonly XRAY_PINNED_VERSION="v26.11.9"
# Xray 直连出站的 finalRules：26.10.31 起 freedom 把 NAT64 前缀算进私有段，经 vless / vmess / trojan 进来的连接拨到它就进黑洞，
# 纯 IPv6、靠 DNS64 出 IPv4 的机器上几乎全断。用户规则排在默认规则前面；更早的 Xray 不认这个字段，照常加载
readonly XRAY_DIRECT_FINAL_RULES='[{"action":"allow","ip":["64:ff9b::/96","64:ff9b:1::/48"]}]'

# nginx.org 官网（linux_packages.html）公布的软件包签名钥指纹：Debian / Ubuntu 配 nginx.org 源前，下到的钥文件里必须有这一把
readonly NGINX_SIGNING_KEY_FPR="573BFD6B3D8FBC641079A6ABABF5BD827BD9BF62"

# 拼车要的 api.listen 自 Xray 1.8.12 起才有；只拦手动回钉旧核的机器
readonly CARPOOL_XRAY_MIN_VERSION="1.8.12"
# Xray 原生 Hysteria2（17）要的最低内核，也是三种客户端都实测过的版本：更早的丢大包 UDP（隧道里的 HTTP/3 建不起来）或 Salamander 的盐可预测
readonly HYSTERIA_XRAY_MIN_VERSION="26.11.9"

# ============================================================================
# 端口
# ============================================================================

# 看起来像 HTTPS / HTTP3 的协议回车时按此顺序取第一个没被占的端口：443，再是 Cloudflare 也转发的
# HTTPS 端口。都被占才回落随机端口
readonly TLS_PORT_POOL="443 8443 2053 2083 2087 2096"

# ============================================================================
# 脚本版本（SCRIPT_VERSION 由 install.sh 从 VERSION 文件加载，此处仅默认值）
# ============================================================================

: "${SCRIPT_VERSION:=(initial)}"  # 默认版本标识，如果未从VERSION文件加载

# ============================================================================
# 协议 ID 与元数据的真源是 protocol-registry.sh；ID 写在用户机器的状态文件里（",0,1,7,"），永不改号
# ============================================================================
