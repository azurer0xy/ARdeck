# ARdeck

一个运行在 iOS 上的 **Windows / Steam Deck 模拟器**：用 Wine / FEX / DXMT 运行 Windows 游戏，配 Steam Deck 式掌机模式（Game Mode）前端。

- **路线**：自研 SwiftUI Deck Shell + Madeira 运行时 / Steam 协议模块（适配层隔离）+ Playport 能力参考。
- **系统**：iOS 26 / iOS 27，手柄与触屏双操作。
- **目标流程**：开机即掌机主界面 → 登录 Steam 账号 → 同步库存 → 下载安装游戏 → 运行（Wine/FEX）→ 保存退出并同步 Steam 云存档。

## 当前状态

| 模块 | 状态 | 说明 |
|---|---|---|
| Deck Shell（Home / Library / Game / Downloads / Settings） | 可用 | 手柄焦点导航 + 触屏双输入 |
| Steam 账号密码 + Steam Guard 登录 | 可用 | 官方 `IAuthenticationService`，token 只写入本机 Keychain |
| CM 会话库存同步 | 可用 | `wss://` 连接 Steam CM，License List + PICS 拉取，**不要求库存公开** |
| depot 下载 | 可用 | CM 下发密钥，HTTPS 下载、断点续传、SHA-1 校验、VZstd / VZip / PKZip 解压，落地为 `steamapps/common/<游戏>` + `appmanifest_<appid>.acf` |
| JIT 回环连接自检 | 新增 | 设置页与引导页显示 Wi-Fi / 回环隧道 / `10.7.0.1` 三项状态与修复步骤，详见下文 |
| Wine / FEX / DXMT 运行时 | 接口挂载 | IPA 尚未内嵌编译好的运行时（LLVM / FEX / Wine 全量编译需数小时）；下载到磁盘的游戏文件是真实的，「开始游戏」仍进入模拟运行界面，挂载点见 `docs/INTEGRATION.md` |

下载期间请保持 App 在前台（iOS 会挂起后台网络）。

## JIT 与回环连接

游戏能否运行取决于 Madeira 运行时本体；**SideStore / WireGuard 只在「启用 JIT」的几秒内提供一条到本机 `10.7.0.1` 的回环通道**，JIT 开启、调试器断开后即可关闭隧道。

ARdeck 内置的自检按顺序检查三项，失败项给出编号步骤与跳转按钮，App 回到前台时自动重新检测：

| 项目 | 通过条件 | 常见失败 |
|---|---|---|
| Wi-Fi | 当前不走蜂窝网络 | 正在使用蜂窝数据：回环只在 Wi-Fi 下工作 |
| 回环隧道 | 到 `10.7.0.1` 的路由经 `utun` 且本地址在 `10.7.0.0/16` | 没开隧道；或开着其他 VPN（iOS 同一时间只允许一个 VPN） |
| 本机回环 `10.7.0.1:62078` | 通过隧道 TCP 连接成功（≤0.4 s） | 隧道另一端的 App 没有运行 |

两种提供回环的方式（修复弹层内可切换）：

- **LocalDevVPN**（已安装时默认）：打开并连接即可。
- **SideStore + WireGuard**：
  1. SideStore › Settings › User Customizations，开启 **EMProxy (WireGuard) Server**，提示时点 **Restart Now**（一次性）。
  2. 同页 **Export WireGuard Config** 分享到 WireGuard，允许 VPN 配置（一次性）。
  3. WireGuard 中开启 **SideStore** 隧道；SideStore 保持在后台（隧道的另一端 `127.0.0.1:51820` 是它的 EMProxy）。

补充说明：
- JIT 必须由 Madeira 自己发起（它用自己的 PID 与调试脚本），ARdeck 只负责把回环修通并引导下一步。
- JIT 是进程级标志，Madeira 重启后需要重新启用。
- 自带 VPN（Network Extension）需要付费开发者证书保留 `packet-tunnel-provider` 权限，ARdeck 当前不内置。
- 实现细节与源码结论见 `docs/JIT_LOOPBACK.md`。

## 目标体验

- **开机即掌机模式**：首次进入引导（JIT / Increased Memory Limit / 回环连接自检 → Steam 登录并同步库存 → Home），之后直接进入 Home。
- **Steam 账号**：推荐账号密码 + Steam Guard 登录（`SteamCredentialAuth` → Keychain refresh token → CM 会话）；保留 SteamID64 + Web API Key 只读方式作为备选。
- **界面结构**：Home（最近游玩 / 全部游戏）、Library（封面网格、筛选、搜索、兼容徽章、云状态角标）、Game 页（开始 / 安装、每游戏图形配置）、Downloads（进度 / 字节 / 重试 / 移除）、Settings，以及左侧 Steam 菜单、右侧 Quick Access、游戏内覆盖层与电源菜单。
- **手柄**：GameController 框架，支持 Xbox / DualSense / Switch Pro / MFi，热插拔、按键提示自适应，2D 焦点导航、焦点记忆、LT/RT 翻页、长按连发；游戏内走 XInput，Guide 单击 Steam 菜单、双击 Quick Access、长按电源菜单（震动触觉待接入）。
- **触屏**：所有界面可直接点击、手势滚动、中文输入；游戏内虚拟按键（合并为玩家 1）、可拖动悬浮按钮、快捷面板。
- **双输入仲裁**：触摸后隐藏焦点环但点击直接生效；任何手柄输入立即恢复焦点环；覆盖层打开时游戏输入锁定。

## 仓库结构

```
Package.swift                 SwiftPM 包（ARdeckCore 跨平台纯 Swift 核心）
Sources/ARdeckCore/           FocusEngine、InputArbitrator、SessionMachine、CloudSync、兼容目录、SteamWebAPI、DownloadQueue
Tests/ARdeckCoreTests/        单元测试（swift test 可运行）
Vendor/SwiftSteam/            内嵌的 Madeira SwiftSteam（CM 协议、Steam Guard、PICS 库、depot 下载与解密）
App/ARdeck/
  Shell/                      DeckShellModel、RootShellView、ShellTheme、手柄监听、系统适配
  Shell/LoopbackStatus.swift  JIT 回环连接自检（LoopbackProbe、状态模型、状态行、修复弹层）
  Screens/                    Home / Library / Game / Downloads / Settings / Onboarding / 运行界面
  Services/                   EnvironmentProbe（entitlement / P_TRACED 自检）、MadeiraBridge、SteamCMBridge
project.yml                   XcodeGen 工程描述（生成 ARdeck.xcodeproj）
docs/                         ARCHITECTURE、INTEGRATION（Madeira 集成映射表）、CONTROLS、RELEASE_NOTES、JIT_LOOPBACK
```

## 下载 IPA（自签安装）

发布页：**https://github.com/azurer0xy/ARdeck/releases**（最新 `v1.0.0`：`ARdeck-v1.0.0.ipa`，适配 iOS 26 与 iOS 27；若附件尚未出现，说明 CI 的 macOS runner 仍在排队，可在 Actions 页查看 `Build & Release IPA` 状态）。

- IPA 为真机 arm64 构建并做了 ad-hoc 签名，请用 SideStore / AltStore Classic / AltStore Impactor 以你自己的 Apple ID **重签安装**。
- 当前 IPA 包含掌机前端 Shell、Steam 登录 / 库存同步、下载队列与 JIT 回环自检；Wine 游戏运行需合并 Madeira 运行时。可同时安装上游官方包对照：https://github.com/willfaust/Madeira/releases/download/v0.3.31/Madeira-0.3.31.ipa

## 本地构建

要求：macOS + Xcode 26 SDK（部署目标 iOS 26.0），可选 XcodeGen。

```bash
# 1. 运行核心单元测试（Linux / macOS 均可，CI 亦执行）
swift test

# 2. 生成并打开 iOS 工程（演示模式，无需 Madeira 源码即可编译运行）
brew install xcodegen
xcodegen generate
open ARdeck.xcodeproj
```

真机自签与权限注意：
- `App/ARdeck/ARdeck.entitlements` 声明了 `allow-jit`、`increased-memory-limit`、`extended-virtual-addressing`。**免费开发者证书签出的 IPA 不会带上这些 entitlement**，请使用能保留 entitlement 的工具（AltStore Classic ≥ 2.2、Xcode 直接签名、AltStore Impactor），或用 GetMoreRam 做一次性修复。
- 玩实际游戏需要 JIT（StikDebug / LiveContainer / 调试器附加）与 Madeira 运行时。

## 下一步

1. 按 `docs/INTEGRATION.md` 把 ARdeck 的 `App/` 合并进 Madeira fork 工程（或链接其模块），将 `MadeiraBridge*` 替换为真实的 Steam 登录 / 库存拉取 / depot 下载 / 云存档与 `LibraryEntry` 启动管线。
2. 游戏运行时 Metal 视图嵌入 `RunningGameView` 底层；手柄输入继续走 Madeira `GamepadInput`（250 Hz XInput），Shell 仅截获 Guide 等菜单键。
3. 集成「保存并退出」：向游戏发关闭 → `SessionMachine` 收集变更文件 → 上传 Steam Cloud → 重启进程清理 Wine 状态。
4. 回环自检：手柄焦点接入 FocusEngine；真机验证蜂窝 / 无隧道 / EMProxy 未运行三种失败场景；为 Madeira 增加 `madeira://jit?x-success=` 回调以显示「JIT 已开启」。

## 许可证

- ARdeck 自有代码：`GPL-3.0-or-later`（见 `LICENSE`）。
- 合并或链接的 Madeira 代码（`Vendor/SwiftSteam`、回环探测逻辑）：遵循 `GPL-3.0-or-later` 与 `LICENSE-EXCEPTION.md`（Madeira Converter Exception）。
- 不会把 GPL-2.0 的 DepotDownloader 直接合并进本工程；StikDebug（AGPL-3.0）仅作为外部 App 依赖配合引导使用。
- Steam 与 Steam Deck 是 Valve 的注册商标。ARdeck 不内嵌 Valve 商标素材、开机视频或图标，封面图仅在用户登录自己账号后由客户端按需从 Steam CDN 加载。
