# 妙妙屋X 授权去除补丁（v0.6.3）

把许可证校验从二进制和前端里去掉，所有 PRO 功能默认可用，系统设置里的「许可证」入口删除。

## 产物

| 文件 | 说明 |
| --- | --- |
| `out/mmwx-darwin-arm64` | macOS arm64，已打补丁，运行前需 `codesign --force --sign - <file>` |
| `out/mmwx-linux-amd64` | Linux x86-64，已打补丁并 UPX 重新打包 |
| `patch_darwin.py` | 从原始 `mmwx-darwin-arm64` 生成 macOS 产物的脚本 |
| `patch_linux.py` | 从脱壳后的 `mmwx.unpacked` 生成 Linux 产物的脚本，依赖 capstone |

`out/` 被 `.gitignore` 排除，日常发布的成品由 [`.github/workflows/release.yml`](../.github/workflows/release.yml) 在 GitHub Actions 中自动构建并上传至 GitHub Releases；本地调试也可按下方命令手动生成。

两个产物都与原文件等长，只覆盖字节，不改变文件结构。

## 后端改动（arm64 与 x86-64 各 10 处）

`WFLaYd.(*XOT34ExSvGR)` 是授权管理器，下面这些方法被改成常量返回：

| 方法 | 原语义 | 补丁后 |
| --- | --- | --- |
| `HasFeature` | 检查许可证是否包含某特性 | `return true` |
| `HasFeatureForDataPlane` | 数据面特性检查 | `return true` |
| `IsValid` | 许可证是否有效 | `return true` |
| `CanUsePremiumTheme` | 是否可用付费主题 | `return true` |
| `QuotaEnforced` | 是否强制配额 | `return false` |
| `AgentGuardRequired` | 是否需要授权守护进程 | `return false` |
| `VerificationLevel` | 验证等级 | `return 2` |
| `EffectiveServerQuota` | 服务器上限 | `return 1000000` |
| `EffectiveNodeQuota` | 节点上限 | `return 1000000` |
| `EffectiveUserQuota` | 用户上限 | `return 1000000` |

地址（arm64 为虚拟地址，x86-64 为 pclntab entry，文件偏移 = entry + 0x1000）：

| 方法 | darwin arm64 vm | linux amd64 file offset |
| --- | --- | --- |
| HasFeature | 0x10178bc60 | 0x1be5d80 |
| HasFeatureForDataPlane | 0x10178be70 | 0x1be6000 |
| IsValid | 0x10178af20 | 0x1be4ec0 |
| CanUsePremiumTheme | 0x10178b010 | 0x1be4f80 |
| QuotaEnforced | 0x10178b150 | 0x1be50c0 |
| AgentGuardRequired | 0x10178baa0 | 0x1be5b60 |
| VerificationLevel | 0x10178b8f0 | 0x1be5940 |
| EffectiveServerQuota | 0x10178b240 | 0x1be5180 |
| EffectiveNodeQuota | 0x10178b5f0 | 0x1be55c0 |
| EffectiveUserQuota | 0x10178b770 | 0x1be5780 |

arm64 桩字节：bool 真 `mov w0,#1;ret`，bool 假 `mov w0,#0;ret`，等级 `mov w0,#2;ret`，配额 `movz/movk x0,#1000000;ret`。
x86-64 桩字节：`b8 01 00 00 00 c3` / `31 c0 c3` / `b8 02 00 00 00 c3` / `48 b8 40 42 0f 00 00 00 00 00 c3`。

## 前端改动（内嵌 bundle，等长替换）

前端自己用 Ed25519 校验后端下发的 entitlement 签名，只改后端时界面仍显示「试用版」和 1/5/3 默认配额，所以必须同时改 JS。六处改动：

1. `OS()` 签名验证函数整体替换为恒定返回成功，claims 固定为 `features:['premium_theme']`、三项配额 10000、`plan_name:'PRO'`、`license_expires_at:'2099-12-31T00:00:00Z'`。
2. `Un()` 的未验证分支改为已验证（features 含 `premium_theme`，配额 10000）。
3. `jS()` 高级主题判断恒真。
4. `d1()/dT()` 的 `hasFeature` 恒真。
5. `nk()` 许可证徽章数据源返回空名称，登录页、关于页、探针页不再显示 TRIAL 称号。
6. 系统设置里 `{'value':'license','labelKey':'tabs.license'}` 替换为空数组展开，标签列表里不再出现「许可证」。

补丁保留原有字节长度，用注释填充剩余空间，因此不影响内嵌资源偏移。

## 重新生成

```bash
# macOS
python3 patch_darwin.py mmwx-darwin-arm64 out/mmwx-darwin-arm64
codesign --force --sign - out/mmwx-darwin-arm64

# Linux
pip3 install --user capstone
upx -d mmwx-linux-amd64 -o mmwx.unpacked   # 原始包是 UPX 加壳的
python3 patch_linux.py mmwx.unpacked out/mmwx-linux-amd64-unpacked
upx -9 --lzma -o out/mmwx-linux-amd64 out/mmwx-linux-amd64-unpacked
```

两个脚本按 `输入文件 输出文件` 传参，省略时用 `mmwx-patch/` 下的同名文件输入、`out/` 目录输出。

## 定位方法（换版本时怎么找）

1. 二进制里的 Go pclntab magic 被改写成 `0x1e083209`，常规扫描失效。darwin 从 `__gopclntab` 段取 base，linux 从 file offset `0x7626160` 取；这一版 header 的偏移字段是 8 字节：nfunc(+8)、nfiles(+16)、textStart(+24)、funcnameOffset(+32)、cuOffset(+40)、filetabOffset(+48)、pctabOffset(+56)、pclnOffset(+64)。
2. functab = base + pclnOffset，每项 `{entryoff u32, funcoff u32}`，函数名在 `base + funcnameOffset + _func.NameOff`。
3. darwin 函数虚拟地址 = `0x100001000 + entryoff`；linux 文件偏移 = `entry + 0x1000`（按 entry 处是否有 Go 序言校验，末项前一字节为 `0xcc`/`0xc3`）。
4. 前端 bundle 是明文 JS，直接搜 `function OS(`、`const Xg=`/`const zg=`、`tabs.license` 等锚点。

## 已验证

- macOS：补丁二进制启动后系统设置无「许可证」标签，页面无 TRIAL；「自定义品牌」属 PRO 功能，写入站点标题后 `document.title` 生效。
- Linux：在 Ubuntu 26.10（aarch64 + qemu-x86_64 用户态模拟）上启动补丁二进制，系统设置标签同样无「许可证」，PRO 功能「自定义品牌」同样生效。
