#!/usr/bin/env bash
# 妙妙屋X 补丁版一键安装脚本（Linux x86_64）
# 用法：
#   curl -fsSL https://raw.githubusercontent.com/OyamaMeek/miaomiaoX/main/install-pro.sh | sudo bash
#   sudo bash install-pro.sh uninstall          # 卸载，保留数据
#   sudo bash install-pro.sh uninstall --purge  # 卸载并删除数据
# 环境变量：MMWX_PORT（默认 12889）、MMWX_VERSION（默认 v0.6.3）
set -Eeuo pipefail

VERSION="${MMWX_VERSION:-v0.6.3}"
ASSET="mmwx-linux-amd64"
ASSET_SHA256="c588b305c719a082edf4ba6aac60cba407762617154eb03019dd712e7edd70ff"
UPX_VERSION="4.2.4"
PORT="${MMWX_PORT:-12889}"

BIN_PATH="/usr/local/bin/mmwx"
SERVICE_DIR="/etc/mmwx"
DATA_DIR="/etc/mmwx/data"
UNIT_PATH="/etc/systemd/system/mmwx.service"

log()  { printf '\033[1;36m[mmwx]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[mmwx]\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31m[mmwx]\033[0m %s\n' "$*" >&2; exit 1; }

need() { command -v "$1" >/dev/null 2>&1; }

require_root() {
    [ "$(id -u)" -eq 0 ] || die "需要 root 权限，请用 sudo 运行"
}

require_platform() {
    [ "$(uname -s)" = "Linux" ] || die "本脚本只支持 Linux"
    case "$(uname -m)" in
        x86_64|amd64) ;;
        *) die "补丁偏移只对 x86_64 有效，当前架构：$(uname -m)" ;;
    esac
    need systemctl || die "需要 systemd"
}

install_deps() {
    local missing=()
    need curl || missing+=(curl)
    need tar || missing+=(tar)
    need python3 || missing+=(python3)
    need xz || missing+=(xz)
    need sha256sum || missing+=(coreutils)
    [ ${#missing[@]} -eq 0 ] && return 0
    log "安装依赖：${missing[*]}"
    if need apt-get; then
        local pkgs=()
        for pkg in "${missing[@]}"; do
            if [ "$pkg" = "xz" ]; then pkgs+=(xz-utils); else pkgs+=("$pkg"); fi
        done
        export DEBIAN_FRONTEND=noninteractive
        apt-get update -qq
        apt-get install -y -qq "${pkgs[@]}" >/dev/null
    elif need dnf; then
        dnf install -y -q "${missing[@]}" >/dev/null
    elif need yum; then
        yum install -y -q "${missing[@]}" >/dev/null
    else
        die "无法自动安装依赖 ${missing[*]}，请手动安装后重试"
    fi
}

ensure_upx() {
    need upx && return 0
    log "下载 static upx ${UPX_VERSION}"
    local url="https://github.com/upx/upx/releases/download/v${UPX_VERSION}/upx-${UPX_VERSION}-amd64_linux.tar.xz"
    curl -fsSL --retry 3 -o "$WORK/upx.tar.xz" "$url" || die "upx 下载失败"
    tar -xJf "$WORK/upx.tar.xz" -C "$WORK" || die "upx 解压失败"
    UPX_BIN="$WORK/upx-${UPX_VERSION}-amd64_linux/upx"
    [ -x "$UPX_BIN" ] || die "upx 解压后未找到可执行文件"
}

write_patcher() {
    cat > "$WORK/patch_mmwx.py" <<'PY'
import os
import sys

SRC, OUT = sys.argv[1], sys.argv[2]
TEXT_OFF_BIAS = 0x1000

STUB_TRUE = bytes.fromhex('b801000000c3')
STUB_FALSE = bytes.fromhex('31c0c3')
STUB_LEVEL = bytes.fromhex('b802000000c3')
STUB_QUOTA = bytes.fromhex('48b840420f0000000000c3')

BACKEND = [
    ('HasFeature', 0x1be4d80, STUB_TRUE),
    ('HasFeatureForDataPlane', 0x1be5000, STUB_TRUE),
    ('IsValid', 0x1be3ec0, STUB_TRUE),
    ('CanUsePremiumTheme', 0x1be3f80, STUB_TRUE),
    ('QuotaEnforced', 0x1be40c0, STUB_FALSE),
    ('AgentGuardRequired', 0x1be4b60, STUB_FALSE),
    ('VerificationLevel', 0x1be4940, STUB_LEVEL),
    ('EffectiveServerQuota', 0x1be4180, STUB_QUOTA),
    ('EffectiveNodeQuota', 0x1be45c0, STUB_QUOTA),
    ('EffectiveUserQuota', 0x1be4780, STUB_QUOTA),
]

PROLOGUES = (b'\x49\x3b\x66', b'\x4c\x8d\x64\x24', b'\x4c\x8d\xa4\x24',
             b'\x48\x83\xec', b'\x65\x48\x8b\x0c\x25', b'\x4c\x8b\x54\x24')

data = bytearray(open(SRC, 'rb').read())
orig = bytes(data)

for name, entry, stub in BACKEND:
    off = entry + TEXT_OFF_BIAS
    head = orig[off:off + 8]
    if not any(head.startswith(p) for p in PROLOGUES):
        sys.exit('函数入口不像 Go 序言：%s off=0x%x bytes=%s' % (name, off, head.hex()))
    data[off:off + len(stub)] = stub

def pad(head, total, tail=''):
    need = total - len(head) - len(tail) - 4
    if need < 0:
        sys.exit('替换内容过长：%r' % head[:40])
    out = head + '/*' + '=' * need + '*/' + tail
    assert len(out) == total
    return out

A1 = ("return{'verified':!0x1,'features':[],'quota':zg,'unverifiedClaim':!!_0x163f37?.['valid']"
      "&&!!_0x372a9e?.['name']&&_0x372a9e['name']!=='TRIAL'&&_0x48257a,'failure':_0x468e99};")
N1 = ("return{'verified':!0x0,'features':['premium_theme'],'quota':{'servers':0x2710,'nodes':0x2710,"
      "'users':0x2710},'unverifiedClaim':!0x1,'failure':null")
A2 = ("return _0xb30743&&_0xb30743['_verified']?_0xb30743['_verified']['features']"
      "['includes']('premium_theme'):!0x1;")
A3 = "Un(_0x28bcc4,Hn)['features']['includes'](_0xf882c3)"

pairs = [
    (A1, N1 + ' ' * (len(A1) - len(N1) - 2) + '};'),
    (A2, pad('return !0x0', len(A2))),
    (A3, pad('!0x0', len(A3))),
]

for old, new in pairs:
    ob, nb = old.encode(), new.encode()
    assert len(ob) == len(nb)
    hits = 0
    idx = -1
    while True:
        idx = orig.find(ob, idx + 1)
        if idx < 0:
            break
        data[idx:idx + len(ob)] = nb
        hits += 1
    if hits != 1:
        sys.exit('锚点出现 %d 次（应为 1）：%r' % (hits, old[:40]))

OS_START = 'function OS('
OS_END = "const zg={'servers':0x1,'nodes':0x5,'users':0x3}"
OS_CODE = ("function OS(){const _0x1c0de9={'features':['premium_theme'],'max_servers':0x2710,"
           "'max_nodes':0x2710,'max_users':0x2710,'plan_name':'PRO','plan_display_name':'PRO',"
           "'paid':!0x0,'license_expires_at':'2099-12-31T00:00:00Z'};"
           "return{'ok':!0x0,'verified':{'claims':_0x1c0de9,'hasFeature':_0x2e7b75=>"
           "_0x1c0de9['features']['includes'](_0x2e7b75)??!0x1}};}")
i, j = orig.find(OS_START.encode()), orig.find(OS_END.encode())
if i < 0 or j <= i:
    sys.exit('未找到前端签名校验区间')
region = orig[i:j]
if region.count(b'function ') != 1 or b'*/' in region:
    sys.exit('前端签名校验区间结构不符合预期')
data[i:j] = pad(OS_CODE, len(region)).encode()

NK_START, NK_END = 'function nk(', '}function ok('
NK_CODE = ("function nk(_0xc13daf='user',_0x4d3a80=!0x0,_0x5d427a){"
           "return{'valid':!0x0,'name':'','displayName':'','nameMode':'both','planName':''};}")
i, j = orig.find(NK_START.encode()), orig.find(NK_END.encode())
if i < 0 or j <= i:
    sys.exit('未找到许可证徽章函数')
region = orig[i:j + 1]
if region.count(b'function ') != 1 or b'*/' in region:
    sys.exit('许可证徽章函数结构不符合预期')
data[i:j + 1] = pad(NK_CODE, len(region)).encode()

TAB = "{'value':'license','labelKey':'tabs.license'}"
if orig.count(TAB.encode()) != 1:
    sys.exit('许可证标签锚点不唯一')
k = orig.find(TAB.encode())
data[k:k + len(TAB)] = ('...[]' + ' ' * (len(TAB) - 5)).encode()

if len(data) != len(orig):
    sys.exit('补丁改变了文件长度')
open(OUT, 'wb').write(bytes(data))
os.chmod(OUT, 0o755)
print('后端桩 10 处、前端 6 处改写完成，输出 %s（%d 字节）' % (OUT, len(data)))
PY
}

stop_existing() {
    if systemctl list-unit-files 2>/dev/null | grep -q '^mmwx.service'; then
        log "停止现有 mmwx 服务"
        systemctl stop mmwx >/dev/null 2>&1 || true
    fi
}

backup_binary() {
    if [ -f "$BIN_PATH" ]; then
        local bak="$BIN_PATH.bak-$(date +%Y%m%d%H%M%S)"
        cp -p "$BIN_PATH" "$bak"
        log "已备份现有二进制到 $bak"
    fi
}

download_asset() {
    local url="https://github.com/iluobei/miaomiaowuX/releases/download/${VERSION}/${ASSET}"
    log "下载官方 ${VERSION} 二进制（约 54 MB）"
    curl -fL --retry 3 --progress-bar -o "$WORK/$ASSET" "$url" || die "下载失败：$url"
    local got
    got=$(sha256sum "$WORK/$ASSET" | awk '{print $1}')
    [ "$got" = "$ASSET_SHA256" ] || die "校验失败：期望 ${ASSET_SHA256:0:16}…，实际 ${got:0:16}…（版本不匹配？检查 MMWX_VERSION）"
    log "SHA256 校验通过"
}

build_patched() {
    log "脱壳"
    "$UPX_BIN" -d "$WORK/$ASSET" -o "$WORK/mmwx.unpacked" >/dev/null || die "UPX 脱壳失败"
    log "打补丁"
    python3 "$WORK/patch_mmwx.py" "$WORK/mmwx.unpacked" "$WORK/mmwx.patched" || die "补丁失败"

    if [ "${MMWX_REPACK:-0}" != "1" ]; then
        log "使用未压缩二进制（约 187 MB）；需要压缩体积时设 MMWX_REPACK=1"
        mv "$WORK/mmwx.patched" "$WORK/mmwx-final"
        return 0
    fi

    local avail_mb
    avail_mb=$(awk '/MemAvailable/{print int($2/1024)}' /proc/meminfo)
    if [ "${avail_mb:-0}" -lt 3000 ]; then
        warn "可用内存 ${avail_mb} MB 不足 3000 MB，跳过重新打包"
        mv "$WORK/mmwx.patched" "$WORK/mmwx-final"
        return 0
    fi

    log "重新打包（UPX -9，需要数分钟且占用大量内存）"
    if "$UPX_BIN" -9 -o "$WORK/mmwx-final" "$WORK/mmwx.patched" >/dev/null 2>&1; then
        return 0
    fi
    warn "重新打包失败，改用未压缩二进制"
    mv "$WORK/mmwx.patched" "$WORK/mmwx-final"
}

install_service() {
    log "安装到 $BIN_PATH"
    install -m 755 "$WORK/mmwx-final" "$BIN_PATH"
    mkdir -p "$DATA_DIR"

    cat > "$UNIT_PATH" <<EOF
[Unit]
Description=MMWX
After=network.target

[Service]
User=root
WorkingDirectory=${SERVICE_DIR}
ExecStart=${BIN_PATH}
Restart=always
Environment=PORT=${PORT}
Environment=MMWX_DATA_DIR=${DATA_DIR}
Environment=LOG_LEVEL=info
NoNewPrivileges=true
PrivateTmp=true

[Install]
WantedBy=multi-user.target
EOF

    systemctl daemon-reload
    systemctl enable mmwx >/dev/null 2>&1
    systemctl restart mmwx
}

verify_service() {
    local i
    for i in $(seq 1 30); do
        if curl -fsS -o /dev/null "http://127.0.0.1:${PORT}/" 2>/dev/null; then
            local badge ip
            badge=$(curl -fsS "http://127.0.0.1:${PORT}/api/public/license-badge" 2>/dev/null || true)
            ip=$(hostname -I 2>/dev/null | awk '{print $1}')
            log "服务已就绪：http://${ip}:${PORT}"
            [ -n "$badge" ] && log "license-badge 响应：$badge"
            return 0
        fi
        sleep 2
    done
    warn "服务未在 60 秒内响应，查看日志：journalctl -u mmwx -n 50 --no-pager"
    return 1
}

do_install() {
    require_root
    require_platform
    WORK=$(mktemp -d)
    trap 'rm -rf "$WORK"' EXIT
    local free_mb
    free_mb=$(df -Pm "$WORK" | awk 'NR==2{print $4}')
    [ "${free_mb:-0}" -ge 1500 ] || die "磁盘可用空间不足（${free_mb} MB，需要 1500 MB）"
    install_deps
    ensure_upx
    UPX_BIN="${UPX_BIN:-$(command -v upx)}"
    write_patcher
    stop_existing
    backup_binary
    download_asset
    build_patched
    install_service
    verify_service || true
    cat <<EOF

安装完成。

  面板地址   http://<服务器IP>:${PORT}
  数据目录   ${DATA_DIR}
  服务管理   systemctl status/restart/stop mmwx
  卸载       sudo bash install-pro.sh uninstall [--purge]
  日志       journalctl -u mmwx -f

补丁版不含许可证校验。不要执行 install.sh update 或 reinstall，
它们会拉取官方二进制覆盖 ${BIN_PATH}。
EOF
}

do_uninstall() {
    require_root
    local purge="${1:-}"
    log "停止并删除 mmwx 服务"
    systemctl stop mmwx >/dev/null 2>&1 || true
    systemctl disable mmwx >/dev/null 2>&1 || true
    rm -f "$UNIT_PATH"
    systemctl daemon-reload
    rm -f "$BIN_PATH"
    if [ "$purge" = "--purge" ]; then
        log "删除数据目录 ${SERVICE_DIR}"
        rm -rf "$SERVICE_DIR"
    else
        log "保留数据目录 ${DATA_DIR}（加 --purge 可一并删除）"
    fi
}

case "${1:-install}" in
    install) do_install ;;
    uninstall) do_uninstall "${2:-}" ;;
    *) echo "用法：$0 [install|uninstall [--purge]]"; exit 1 ;;
esac
