#!/usr/bin/env bash
# 妙妙屋X 补丁版一键安装脚本（Linux x86_64）
# 直接从 GitHub Releases 下载已构建的补丁版二进制，校验 SHA256 后配置 systemd 服务。
#
# 用法：
#   curl -fsSL https://raw.githubusercontent.com/OyamaMeek/miaomiaoX/main/install-pro.sh | sudo bash
#   curl -fsSL https://raw.githubusercontent.com/OyamaMeek/miaomiaoX/main/install-pro.sh | sudo bash -s update
#   curl -fsSL https://raw.githubusercontent.com/OyamaMeek/miaomiaoX/main/install-pro.sh | sudo bash -s uninstall
#   curl -fsSL https://raw.githubusercontent.com/OyamaMeek/miaomiaoX/main/install-pro.sh | sudo bash -s uninstall --purge
#
# 环境变量：
#   MMWX_PORT     监听端口（默认 12889；更新时若未显式指定则沿用现有端口）
#   MMWX_VERSION  Release 标签（默认 latest，例如 v0.6.3）
#   MMWX_REPO     GitHub 仓库（默认 OyamaMeek/miaomiaoX）
set -Eeuo pipefail

REPO="${MMWX_REPO:-OyamaMeek/miaomiaoX}"
VERSION="${MMWX_VERSION:-latest}"
ASSET="mmwx-linux-amd64"
CHECKSUMS_FILE="SHA256SUMS.txt"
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
        *) die "当前只提供 x86_64 补丁版，当前架构：$(uname -m)" ;;
    esac
    need systemctl || die "需要 systemd"
}

install_deps() {
    local missing=()
    need curl || missing+=(curl)
    need sha256sum || missing+=(coreutils)
    [ ${#missing[@]} -eq 0 ] && return 0
    log "安装依赖：${missing[*]}"
    if need apt-get; then
        export DEBIAN_FRONTEND=noninteractive
        apt-get update -qq
        apt-get install -y -qq "${missing[@]}" >/dev/null
    elif need dnf; then
        dnf install -y -q "${missing[@]}" >/dev/null
    elif need yum; then
        yum install -y -q "${missing[@]}" >/dev/null
    elif need apk; then
        apk add --no-cache "${missing[@]}" >/dev/null
    else
        die "无法自动安装依赖 ${missing[*]}，请手动安装后重试"
    fi
}

release_base_url() {
    if [ "$VERSION" = "latest" ]; then
        printf 'https://github.com/%s/releases/latest/download' "$REPO"
    else
        printf 'https://github.com/%s/releases/download/%s' "$REPO" "$VERSION"
    fi
}

resolve_port() {
    if [ -z "${MMWX_PORT:-}" ] && [ -f "$UNIT_PATH" ]; then
        local existing_port
        existing_port=$(sed -n 's/^Environment=PORT=//p' "$UNIT_PATH" | head -n1)
        if [ -n "$existing_port" ]; then
            PORT="$existing_port"
        fi
    fi
}

download_and_verify() {
    local base_url asset_url sums_url expected got
    base_url=$(release_base_url)
    asset_url="${base_url}/${ASSET}"
    sums_url="${base_url}/${CHECKSUMS_FILE}"

    log "下载校验清单：${sums_url}"
    curl -fsSL --retry 3 -o "$WORK/$CHECKSUMS_FILE" "$sums_url" \
        || die "下载 ${CHECKSUMS_FILE} 失败（请确认仓库 ${REPO} 已通过 GitHub Actions 发布 ${VERSION} Release）"

    expected=$(awk -v asset="$ASSET" '$2 == asset || $2 == "*" asset {print $1; exit}' "$WORK/$CHECKSUMS_FILE")
    [ -n "$expected" ] || die "${CHECKSUMS_FILE} 中未找到 ${ASSET} 的校验和"

    log "下载补丁版二进制（${VERSION}）：${asset_url}"
    curl -fL --retry 3 --progress-bar -o "$WORK/$ASSET" "$asset_url" \
        || die "下载失败：${asset_url}"

    got=$(sha256sum "$WORK/$ASSET" | awk '{print $1}')
    [ "$got" = "$expected" ] || die "SHA256 校验失败：期望 ${expected:0:16}…，实际 ${got:0:16}…"
    log "SHA256 校验通过（${got:0:16}…）"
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

install_service() {
    log "安装到 $BIN_PATH"
    install -m 755 "$WORK/$ASSET" "$BIN_PATH"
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
    resolve_port
    WORK=$(mktemp -d /var/tmp/mmwx-install.XXXXXXXX)
    trap 'rm -rf "$WORK"' EXIT
    local free_mb
    free_mb=$(df -Pm "$WORK" | awk 'NR==2{print $4}')
    [ "${free_mb:-0}" -ge 200 ] || die "磁盘可用空间不足（${free_mb} MB，需要至少 200 MB）"

    install_deps
    download_and_verify
    stop_existing
    backup_binary
    install_service
    verify_service || true

    cat <<EOF

安装完成。

  面板地址   http://<服务器IP>:${PORT}
  数据目录   ${DATA_DIR}
  服务管理   systemctl status/restart/stop mmwx
  更新       curl -fsSL https://raw.githubusercontent.com/${REPO}/main/install-pro.sh | sudo bash -s update
  卸载       curl -fsSL https://raw.githubusercontent.com/${REPO}/main/install-pro.sh | sudo bash -s uninstall
  日志       journalctl -u mmwx -f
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
    install|update) do_install ;;
    uninstall) do_uninstall "${2:-}" ;;
    *) echo "用法：$0 [install|update|uninstall [--purge]]"; exit 1 ;;
esac
