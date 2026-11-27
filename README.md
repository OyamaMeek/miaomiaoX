# MMWX - Xray 服务器管理与订阅管理系统

MMWX 是一款 Xray 服务器管理与订阅管理系统，在 Clash 订阅管理基础上提供 Xray 多服务器管理、远程节点部署、流量监控、证书管理与独立探针等功能。系统采用主控与子服务器架构，通过 `mmw-agent` 统一管理远程服务器。

## 功能特性

### Xray 服务器管理
- 🖥️ 多服务器管理 - 主控统一管理多台远程 Xray 服务器
- 🔌 远程连接 - WebSocket / HTTP / Pull 三种连接模式，自动回退
- 📊 实时流量 - 各服务器流量统计与实时速度监控
- 🔧 远程配置 - 在线管理远程服务器的 Xray/Nginx 配置
- 📡 入站/出站管理 - 可视化管理 Xray 入站、出站与路由规则
- 🔐 证书管理 - ACME 自动申请/续期 SSL 证书，支持多种 DNS 提供商
- 🚀 一键部署 - 远程服务器一键安装 Xray + Nginx + Agent
- 📦 套餐管理 - 用户套餐与流量限额管理
- 🔄 节点同步 - 入站变更自动同步到订阅节点

### 订阅管理
- 📊 流量监控 - 支持 Xray 流量采集与外部订阅流量聚合统计
- 📈 历史流量 - 30 天流量使用趋势图表
- 📦 节点管理 - 导入个人节点或机场节点，支持批量操作、节点测速与限速策略
- 👥 用户管理 - 管理员与普通用户角色区分、订阅权限管理及服务器分享
- 🎨 外观与品牌 - 支持自定义品牌、亮色/暗色模式与多套界面主题

### 支持的客户端格式
Clash(Meta) / Surge / Loon / Quantumult X / Shadowrocket / SingBox / Stash / Surfboard / V2Ray / Egern

## 安装部署

### 一键安装（Linux x86_64）

从 [Releases](https://github.com/OyamaMeek/miaomiaoX/releases) 下载预编译二进制、校验 `SHA256SUMS.txt`、安装到 `/usr/local/bin/mmwx` 并配置启动 `systemd` 服务：

```bash
curl -fsSL https://raw.githubusercontent.com/OyamaMeek/miaomiaoX/main/install-pro.sh | sudo bash
```

安装完成后访问 `http://<服务器IP>:12889` 创建管理员账号。

常用操作：

```bash
# 指定端口安装
curl -fsSL https://raw.githubusercontent.com/OyamaMeek/miaomiaoX/main/install-pro.sh | sudo env MMWX_PORT=12889 bash

# 指定 Release 版本安装（默认 latest）
curl -fsSL https://raw.githubusercontent.com/OyamaMeek/miaomiaoX/main/install-pro.sh | sudo env MMWX_VERSION=v0.6.3 bash

# 更新到最新版本（保留数据、配置与当前端口）
curl -fsSL https://raw.githubusercontent.com/OyamaMeek/miaomiaoX/main/install-pro.sh | sudo bash -s update

# 卸载（保留 /etc/mmwx 数据目录）
curl -fsSL https://raw.githubusercontent.com/OyamaMeek/miaomiaoX/main/install-pro.sh | sudo bash -s uninstall

# 卸载并删除全部数据
curl -fsSL https://raw.githubusercontent.com/OyamaMeek/miaomiaoX/main/install-pro.sh | sudo bash -s uninstall --purge
```

### 手动下载二进制

从 [Releases](https://github.com/OyamaMeek/miaomiaoX/releases) 下载对应平台的二进制文件与 `SHA256SUMS.txt`：

```bash
# Linux x86_64
curl -fLO https://github.com/OyamaMeek/miaomiaoX/releases/latest/download/mmwx-linux-amd64
curl -fLO https://github.com/OyamaMeek/miaomiaoX/releases/latest/download/SHA256SUMS.txt
sha256sum --ignore-missing -c SHA256SUMS.txt
install -m 755 mmwx-linux-amd64 /usr/local/bin/mmwx
```

```bash
# macOS arm64（Release 产物已完成 ad-hoc 签名）
curl -fLO https://github.com/OyamaMeek/miaomiaoX/releases/latest/download/mmwx-darwin-arm64
chmod +x mmwx-darwin-arm64
# 若通过浏览器下载被系统隔离，可先解除隔离属性：xattr -d com.apple.quarantine mmwx-darwin-arm64
./mmwx-darwin-arm64
```

Linux 手动配置 `systemd` 单元参考（监听 `12889`，数据目录 `/etc/mmwx/data`）：

```ini
[Unit]
Description=MMWX
After=network.target

[Service]
User=root
WorkingDirectory=/etc/mmwx
ExecStart=/usr/local/bin/mmwx
Restart=always
Environment=PORT=12889
Environment=MMWX_DATA_DIR=/etc/mmwx/data
Environment=LOG_LEVEL=info
NoNewPrivileges=true
PrivateTmp=true

[Install]
WantedBy=multi-user.target
```

```bash
mkdir -p /etc/mmwx/data
systemctl daemon-reload
systemctl enable --now mmwx
```

### 远程服务器部署

在主控面板添加远程服务器后，会生成一键安装命令，在远程服务器上执行即可自动安装 `mmw-agent` 并连接到主控。

## 架构

```mermaid
flowchart TD
    Master["MMWX 主控：订阅管理 / Xray 管理 / 证书管理 / 用户管理 / 流量统计 / 套餐管理 / 节点同步"]
    A1["Agent 1 (Xray)"]
    A2["Agent 2 (Xray)"]
    A3["Agent 3 (Xray)"]
    Master -->|"WebSocket / HTTP / Pull"| A1
    Master -->|"WebSocket / HTTP / Pull"| A2
    Master -->|"WebSocket / HTTP / Pull"| A3
```

## 探针 API

探针提供当前状态、WebSocket 实时推送和 24 小时历史序列接口。响应采用字段白名单，不包含服务器 ID、IP、Token、Agent 地址或 Xray 配置。

| 接口 | 说明 |
|------|------|
| `GET /api/public/probe-servers` | 服务器状态、系统指标、周期流量、延迟及回程信息 |
| `WS /api/public/probe-ws` | 每 5 秒推送与 `probe-servers` 相同的数据结构 |
| `GET /api/public/probe-series` | 查询 `1h`、`6h` 或 `24h` 延迟和系统指标历史 |

独立探针开启接口保护后，需要发送 `X-MMwx-Probe-Token` 请求头。完整字段单位、历史查询参数与响应结构见下方字段速查。

<details>
<summary>展开查看完整字段速查</summary>

顶层字段：

| 字段 | 类型 | 说明 |
|------|------|------|
| `enabled` | boolean | 探针是否启用；关闭时仅保证包含此字段 |
| `title` / `logo` | string | 自定义标题及 Logo URL 或 `data:` URI |
| `appearance` | object | `theme`、`color_mode`、`revision` |
| `block_login` | boolean | 是否禁止访问原登录页 |
| `show_name` / `show_globe` | boolean | 名称与 3D 地球展示开关 |
| `servers` | array | 展示服务器列表 |

`servers[]` 字段：

| 字段 | 单位/类型 | 说明 |
|------|-----------|------|
| `name` / `online` | string / boolean | 服务器名称与在线状态 |
| `region` / `region_country` / `region_name` / `region_city` | string | 地区 Emoji、国家、完整地域与城市 |
| `provider_name` / `provider_url` / `telecom_paid_peer` | string / boolean | 服务商信息与 163 Paid Peer 标记 |
| `upload_speed` / `download_speed` | B/s | 当前上下行网速 |
| `traffic_used` / `traffic_limit` | byte | 按服务器统计模式计算的当前周期计费用量及限额 |
| `traffic_used_up` / `traffic_used_down` | byte | 当前周期实际上行、下行流量 |
| `traffic_used_total` | byte | 当前周期实际上下行合计 |
| `period_start` / `period_end` | `YYYY-MM-DD` | 当前计费周期起点（含）与下一重置日（不含） |
| `cumulative_up` / `cumulative_down` | byte | 系统网卡当前周期累计上下行 |
| `daily_traffic` | array | `{date, uplink, downlink, total}` 每日流量 |
| `cpu_pct` / `loadavg` | % / string | CPU 使用率与负载 |
| `mem_used` / `mem_total` | byte | 内存使用量及总量 |
| `disk_used` / `disk_total` | byte | 磁盘使用量及总量 |
| `uptime` | second | 系统在线时长 |
| `cpu_model` / `cpu_cores` / `cpu_threads` | string / integer | CPU 信息 |
| `os` / `kernel` / `arch` | string | 系统、内核与架构 |
| `ping` | array | `{key,label,isp,current_ms,loss_pct,buckets}`；`-1` 表示无数据或失败 |
| `expires_at` | `YYYY-MM-DD` | 到期日期 |
| `renewal_price` / `renewal_currency` / `renewal_cycle` | number / string | 原币价格、币种及月/季/半年/年周期 |
| `renewal_price_cny` | number | 按汇率换算的人民币价格 |
| `return_routes` | array | `{carrier,region,route_type,tested_at}` 三网回程 |

历史接口参数：`server` 是 `servers` 数组下标；`metric` 为 `ping` 或 `system`；`range` 支持 `1h`、`6h`、`24h`；`target` 指定延迟目标；`all=1` 返回全部目标。响应包含 `success`、`bucket_sec`、`generated_at`、`series`，系统序列包含 CPU、内存、网速及累计上下行，每个点为 `{t, value}`。

关闭采集开关、Agent 不支持或暂时无数据时，可选字段会被省略，而不是固定返回 `0`。

</details>

## 配置文件

```yaml
mode: master              # master（默认）或 remote
port: "12889"             # 监听端口
# 以下为 remote 模式配置
master_server: ""         # 主控地址
remote_token: ""          # 服务器令牌
connection_mode: "auto"   # auto | websocket | http | pull
```

## 环境变量

| 变量 | 说明 | 默认值 |
|------|------|--------|
| `PORT` | 服务端口 | `12889` |
| `LOG_LEVEL` | 日志级别 | `info` |
| `JWT_SECRET` | 会话令牌签名密钥，设置后 token 使用 HMAC 签名，更换密钥会使所有会话失效。未设置则使用纯随机 token | 未设置 |
| `ALLOWED_ORIGINS` | CORS 允许来源 | `*` |
| `MMWX_MODE` | 运行模式 | `master` |
| `MMWX_FORCE_PUBLIC_ACCESS` | 公网访问自救开关。因“关闭公网访问”配置导致无法进入面板时，设为 `1` 并重启；程序会恢复 `0.0.0.0` 监听并清除本地访问限制。确认恢复后请移除此变量 | 未设置 |
| `MMWX_WAL_CHECKPOINT_INTERVAL` | SQLite WAL 在线 PASSIVE checkpoint 巡检间隔；设为 `0` 可关闭额外巡检 | `1m` |
| `MMWX_WAL_CHECKPOINT_MIN_BYTES` | WAL 达到该大小后才执行在线 checkpoint，避免小 WAL 高频写回主库 | `16777216`（16 MiB） |

## 技术选型

- 后端：Go + `net/http` + SQLite / PostgreSQL 18
- 前端：React 19 + Vite 7 + TanStack Router + TailwindCSS 4 + shadcn/ui
- 部署形式：单二进制文件，前端通过 Go `embed` 嵌入

## ⚠️ 免责声明

- 本程序仅供学习交流使用，请勿用于非法用途
- 请自行承担部署与运维责任，遵守当地法律法规

## 问题反馈

- [GitHub Issues](https://github.com/OyamaMeek/miaomiaoX/issues)
