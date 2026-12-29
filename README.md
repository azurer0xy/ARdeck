# ARdeck

一个运行在 iOS 上的 **Windows / Steam Deck 模拟器**：用 Wine/FEX（DXMT）跑 Windows 游戏，配 Steam Deck 式掌机模式（Game Mode）前端。
路线 A：**自研 SwiftUI Deck Shell + Madeira 运行时/Steam 协议模块（适配层隔离）+ Playport 能力参考**。
适配 **iOS 26 / iOS 27**，支持 **手柄与触屏双操作方式**，设计目标为启动后直接进入掌机主界面：**登录 Steam 账户 → 同步库存 → 下载安装游戏 → 运行（Wine/FEX）→ 保存退出并同步 Steam 云存档**。

> 当前状态：**内嵌真实 Steam 客户端协议（SwiftSteam）与真实 depot 下载器，Windows/Wine 二进制运行时仍为接口挂载**。本 IPA 直接内置 Madeira 的 `SwiftSteam` 模块（`Vendor/SwiftSteam`，GPL-3.0 + Madeira Converter Exception）：
> - **Steam 账号密码 + Steam Guard 登录**：走 Valve 官方 `IAuthenticationService`（RSA 加密密码），支持手机 App / 邮箱验证码与手机端批准；token 只写入本机 Keychain。
> - **CM 会话库存同步**：通过 `wss://` 加密 WebSocket 连接 Steam CM 服务器并建立 `SteamSession`，按账号许可证列表（License List）+ PICS 拉取库存——**不要求库存设为公开**，比 Web API Key 方式更完整。
> - **真实 depot 下载**：`DepotDownloader` 使用 CM 会话下发的 depot 密钥与清单码，从 Steam 官方内容服务器 HTTPS 下载 Windows depot，支持断点续传日志、SHA-1 校验、VZstd（zstd 1.5.7）/ VZip（LZMA）/ PKZip 块解压，落地为标准 `steamapps/common/<游戏目录>` + `appmanifest_<appid>.acf`，库存设为已安装。
> - **边界说明**：iOS 包体本身尚未内嵌编译好的 Wine/FEX + DXMT 可执行运行时（全量编译 LLVM/FEX/Wine 需数小时重型工具链），因此下载到磁盘的 Windows 游戏文件是真实的，但点击「开始游戏」仍进入模拟运行界面（挂载点已就绪，见 `docs/INTEGRATION.md`）。下载期间请保持前台（iOS 会挂起后台网络）。

## 目标体验

- **开机即掌机模式**：首次进入引导（JIT / Increased Memory Limit 自检 → Steam 登录并同步库存 → Home），之后直接进入 Home。
- **Steam 账号**：推荐 **账号密码 + Steam Guard** 登录（官方 `SteamCredentialAuth` → Keychain refresh token → CM 会话），可同步私密库存并直接下载 depot 游戏；同时保留 SteamID64 + Web API Key 只读方式作为备选。
- **界面结构**：Home（最近游玩/全部游戏）、Library（封面网格、筛选、搜索、兼容徽章、云状态角标）、Game 页（开始/安装、每游戏图形配置）、Downloads（真实下载队列：进度/字节/重试/移除）、Settings，以及左侧 Steam 菜单、右侧 Quick Access（…）、游戏内覆盖层与电源菜单。
- **手柄**：GameController 框架，支持 Xbox / DualSense / Switch Pro / MFi，热插拔、Xbox/PS 按键提示自适应，2D 空间焦点导航、焦点记忆、LT/RT 翻页、方向键/左摇杆长按连发；游戏内走 XInput，Guide 单击打开 Steam 菜单、双击 Quick Access、长按电源菜单（手柄震动触觉待接入）。
- **触屏**：所有界面可直接点击、手势滚动、中文输入；游戏内虚拟按键（合并为玩家 1）、可拖动悬浮按钮、游戏内快捷面板。
- **双输入仲裁**：触摸后隐藏焦点环但点击直接生效；任何手柄输入立即恢复焦点环；覆盖层打开时游戏输入锁定。

## 仓库结构

```
Package.swift                 SwiftPM 包（ARdeckCore 跨平台纯 Swift 核心）
Sources/ARdeckCore/           焦点引擎 FocusEngine、输入仲裁 InputArbitrator、会话状态机 SessionMachine、
                              云存档计划 CloudPlanner、PendingSyncQueue 持久化、兼容目录解析、端口协议、
                              Steam Web API 客户端 SteamWebAPI、下载队列 DownloadQueue
Tests/ARdeckCoreTests/        49 个单元测试（swift test 可运行）
Vendor/SwiftSteam/            内嵌的 Madeira SwiftSteam（CM 协议、Steam Guard 登录、PICS 库、depot 下载与解密）
App/ARdeck/                   SwiftUI iOS 应用（Shell 界面、手柄桥 GameController、环境自检、MadeiraBridge 适配点、AppIcon 资产目录）
project.yml                   XcodeGen 工程描述（生成 ARdeck.xcodeproj）
docs/                         架构说明、Madeira 集成映射表、操作与键位规范、JIT 回环连接自检（JIT_LOOPBACK.md）
```

## 下载 IPA（自签安装）

发布页：**https://github.com/azurer0xy/ARdeck/releases** （最新版：`v1.0.0` 附带 `ARdeck-v1.0.0.ipa`，单包同时适配 iOS 26 与 iOS 27；若 Release 附件尚未出现，说明 CI 的 macOS runner 仍在排队，可查看 Actions 页的 `Build & Release IPA` 运行状态）

- 该 IPA 为真机 arm64 构建并做了 ad-hoc 签名，请用 SideStore / AltStore Classic / AltStore Impactor 使用你自己的 Apple ID **重签安装**（不要直接点开安装描述文件）。
- 当前 IPA 是 ARdeck 掌机前端 Shell + 真实 Steam 登录/库存同步 + 下载队列（未登录时为演示库；游戏内虚拟手柄可演示）；Wine 游戏运行需合并 Madeira 运行时，可同时安装上游官方运行时包对照：https://github.com/willfaust/Madeira/releases/download/v0.3.31/Madeira-0.3.31.ipa

## 本地构建

要求：macOS + Xcode 26 SDK（部署目标 iOS 26.0，适配 iOS 26 与 iOS 27），可选安装 XcodeGen：

```bash
# 1. 运行核心单元测试（不需要 XcodeGen，macOS 上即可）
swift test

# 2. 生成并打开 iOS 工程（演示模式，无需 Madeira 源码即可编译运行）
brew install xcodegen
xcodegen generate
open ARdeck.xcodeproj
```

真机自签与权限注意：
- `App/ARdeck/ARdeck.entitlements` 声明了 `allow-jit`、`increased-memory-limit`、`extended-virtual-addressing`。**免费开发者证书签出的 ipa 不会带上不受支持的 entitlement**，请使用支持保留 entitlement 的工具（AltStore Classic ≥2.2、Xcode 直接签名、AltStore Impactor），或使用 GetMoreRam 做一次性修复。
- 玩实际游戏需要 JIT（StikDebug / LiveContainer / 调试器附加）与 Madeira 运行时。

## 下一步接入路线（M0 → P0）

1. 按 `docs/INTEGRATION.md` 把 ARdeck 的 `App/` 合并进 Madeira fork 的工程（或链接其模块），将 `MadeiraBridge*` 替换为真实 `SteamSignIn`（账号密码 + Steam Guard）、`SteamLibraryFetcher` / `SteamGamesRules`、`MadeiraBridgeDepotDownloader`（`SteamInstall` / Steam CM 会话下载 depot）、`SteamCloud*` 与 `LibraryEntry` 启动管线。
2. 游戏运行时 Metal 视图嵌入到 `RunningGameView` 底层；手柄输入继续走 Madeira `GamepadInput`（250Hz XInput），Shell 仅截获 Guide 等菜单键。
3. 集成“保存并退出”：向游戏发关闭 → `SessionMachine` 收集变更文件路径 → 上传 Steam Cloud → 重启进程清理 Wine 状态。

## 许可证

- ARdeck 自有代码：`GPL-3.0-or-later`（见 `LICENSE`）。
- 若合并或链接 Madeira 代码：遵循 `GPL-3.0-or-later` 与 `LICENSE-EXCEPTION.md`（Madeira Converter Exception）。
- 不会把 GPL-2.0 的 DepotDownloader 直接合并进本工程；StikDebug（AGPL-3.0）仅作为外部 App 依赖配合引导使用。
- Steam 与 Steam Deck 是 Valve 的注册商标。ARdeck 不内嵌 Valve 商标素材、开机视频或图标，封面图仅在用户登录自己账号后由客户端按需从 Steam CDN 加载。
