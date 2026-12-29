# 接入 Madeira 运行时与 Steam 模块（M0 → P0 集成指南）

ARdeck 采用 **Shell 与运行时解耦** 的设计。当前仓库单独 clone 后即可在 Xcode 编译运行演示模式；要跑真实 Steam 游戏，建议把 `App/ARdeck` 合并进一个 **Madeira fork**（因为 Madeira 的游戏渲染、FEX/Wine 内存映射、JIT 分配器和 200+ 相关开关都在同一个主进程里紧密耦合）。

## 方式选择

- **方式 1（推荐，真机跑游戏）**：fork `willfaust/Madeira`，将本仓库的 `Sources/ARdeckCore` 作为本地 Swift Package 引入 Madeira 的 Xcode 工程，把 `App/ARdeck`（除 `ARdeckApp.swift` 外）加入主 target，在 Madeira App 入口里把根视图替换为 `RootShellView()`（保留 Madeira 原有的 Wine 窗口/Metal 容器挂载逻辑）。其余 Madeira 原 UI 保留在调试/设置入口。
- **方式 2（纯前端先行）**：直接构建本仓库 `ARdeck` target，仅做 UI 评审、手柄/触屏交互打磨与焦点回归测试。

## 模块对照表（Madeira v0.3.31 源码已核对）

| ARdeck 接口 / 位置 | Madeira 对应代码 | 说明 |
|---|---|---|
| `EnvironmentProbing`（`IOSEnvironmentProbe`） | `app/Madeira/EntitlementChecker.swift` (`EntitlementStatus.check()`, P_TRACED 检测) | 已实现等价 SecTask + P_TRACED 检查，可直接合并 Madeira 的日志/自检扩展 |
| `OnboardingView` 登录框 | `app/Madeira/SwiftSteam/SteamSignIn.swift` (`SteamSignIn.isSignedIn`, `store(...)`, `SteamAccounts.switchTo`) + `SwiftSteam/Auth/SteamAuthAPI.swift` + `SteamCredentialAuth.swift` | 密码 + Steam Guard；token 已存 Keychain（`SteamTokenStore`）。支持 `switchAccount` 多账号 |
| `LibraryProviding` (`MadeiraBridgeLibraryProvider`) | `app/Madeira/SwiftSteam/Library/SteamLibraryFetcher.swift` + `app/Madeira/SteamGames.swift` (`SteamGamesRules.items`, `SteamGamesRules.cover`, `SteamGamesRules.status`) | 把返回的 `SteamOwnedGame` + `DockGame` 安装态映射成 `[GameItem]` |
| `RuntimeHosting.launch` (`MadeiraBridgeRuntimeHost`) | `app/Madeira/ContentView.swift` (`launchLibraryEntry`, `launchSteamID`) + `app/Madeira/GameProfiles.swift` | 调用前把 `GameLaunchProfile` 的 `graphicsBackend` / `fpsCap` 写入对应游戏的 `GameProfiles` 或 config；启动后把 Wine 的 Metal 宿主 view 放到 `RunningGameView` 底层 |
| `RuntimeHosting.requestGracefulExit` | `app/Madeira/RunStatus.swift` + `app/Madeira/DockGameSession.swift` + Madeira 会话结束清理钩子 | 向 Wine 游戏窗口发关闭消息并等待超时强杀；退出前后对云存档目录做 SHA-1 差异收集（见下） |
| `.pullCloud` / `.collectChangedFilesAndUpload` 效果 | `app/Madeira/SteamCloud.swift` (`SteamCloudListing.parse` `GetAppFileChangelist`, `SteamCloudPaths` `%Root%` 映射, `SteamCloudAudit.run(listing:saveFiles:paths:)`, 上传接口) | Madeira 的云同步引擎已包含路径映射、备份与 `remotecache.vdf` 重写；在退出保存时，把 `CloudPlanner` 产出的 `CloudPlan` 交给它的执行层，或在 `SteamCloud` 层做适配调用 |
| 冲突页 `CloudConflictOverlay` | `SteamCloudAudit` 的冲突项判定逻辑 | 我们的 `CloudPlanner` 已给出 conflict 列表，用户选择后映射回 `SteamCloud` 的本地/远端/备份执行函数 |
| 触屏虚拟按键 (`VirtualPadButton`) | `app/Madeira/TouchGamepad.swift` + `app/Madeira/GamepadInput.swift` (`GamepadInput.shared.configureTouch`, 250Hz XInput 合并) | 按现有虚拟控件 `controls: Set<UUID>` 回调把按下/松开交给 `GamepadInput`，天然与物理手柄合并为玩家 1 |
| 手柄输入 `GamepadMonitor` | `app/Madeira/GamepadInput.swift`（游戏内 XInput 轮询） | Shell 页面由 `GamepadMonitor` 消费按键；进入 `.running` 后除 Guide/Menu 外交给 Madeira `GamepadInput`，避免双重消费 |
| 游戏内 FPS 叠加层 | `app/Madeira/FPSOverlay.swift` | `RunningGameView` 顶部 HUD 可替换为读取 Madeira `FPSOverlay` 的真实 FPS/帧时间 |
| DRM 单机启动校验 | `docs/MADEIRA_DOCK.md`（Madeira Dock 启动官方 Steam 客户端） | 对 DRM 游戏走 Dock 启动路径，与 ARdeck 的无 DRM 直接启动路径在 `RuntimeHosting` 内分流 |

## 单进程与重启注意事项

- iOS 不允许 `fork/exec`，Madeira 采用 **wineserver 线程化 + 单 Mach 进程**。一局游戏结束后 Wine 全局状态不能彻底干净重置，因此 `SessionMachine` 把 `relaunchApp` 作为独立阶段。
- 在独立 `ARdeck` 仓库的 `DeckShellModel.executeSessionEffects` 中，`.relaunchApp` 默认原地复位（方便演示）。合并进 Madeira 后改为：**先确认 `pending-sync.json` 已原子写入 → 调起 App 外 launcher 或触发进程重启**；App 下次启动 `DeckShellModel.init` 会自动从磁盘恢复 `PendingSyncQueue`，并在下一次 `pullCloud` 时先续传未确认的存档。

## 许可证合规

- 将 Madeira 源码文件复制或合并进 ARdeck 后，保留原文件顶部的 SPDX / Copyright 注释、`LICENSE`、`LICENSE-EXCEPTION.md` 与 `THIRD-PARTY-NOTICES.md`。
- 合并后整体仍按 `GPL-3.0-or-later` 发布并附带源码获取方式。Madeira Converter Exception 允许链接 Apple Metal / Foundation 等系统框架。
- 不要直接把 GPL-2.0 的 DepotDownloader 源码并入（Madeira 自己实现的是 Swift depot downloader）；StikDebug（AGPL-3.0）仅作为外部安装引导跳转。
