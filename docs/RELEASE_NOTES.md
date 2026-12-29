# ARdeck v1.0.2 — 应用图标 + 构建/测试流水线完善

## 本次更新（v1.0.2）

- **新增 App 图标**：`App/ARdeck/Assets.xcassets/AppIcon.appiconset`（1024×1024 单尺寸通用图标，无透明通道），桌面与设置中不再显示空白图标；`project.yml` 启用 `ASSETCATALOG_COMPILER_APPICON_NAME` 并写入 `CFBundleIconName`。
- **版本号与标签对齐**：`MARKETING_VERSION = 1.0.2`，`CURRENT_PROJECT_VERSION = 3`（v1.0.1 的 IPA 内仍是 1.0.0/1）。
- **CI 拆分**：`ARdeckCore` 单测改为 `ubuntu-latest` + `swift:6.0` 容器，不再和 macOS runner 排队互相拖累；iOS 模拟器构建拆成独立 job（Xcode 26，`CODE_SIGNING_ALLOWED=NO`），并补 `workflow_dispatch`。
- **手柄方向连发**：长按十字键或左摇杆约 0.42s 后开始每 0.13s 重复移动焦点（Steam Deck 风格）；游戏运行中（无覆盖层）不触发，交给运行时处理。
- 保留 v1.0.1 全部修复：Guide 手势时序（点击=Steam 菜单 / 双击=Quick Access / 长按=电源菜单，松开才判定）、焦点初始落点与覆盖层焦点隔离、游戏内 Guide 映射对齐、`launchFailed` 解锁状态机、云存档待同步续传、虚拟手柄接通、设置/下载/详情页手柄可达、Home 焦点滚动、LT/RT 翻页、X 键收藏、偏好持久化。

## v1.0.1 更新摘要

- **修复 Guide 按键手势**：新增可单测的 `GuideGestureRecognizer`（点击=Steam 菜单，双击=Quick Access，长按≥0.65s=电源菜单，松开时才判定点击）。修复了旧版“单点 Guide 在 650ms 后又触发长按、最终永远打开电源菜单”的问题，移除了对已废弃 `controllerPausedHandler` 的误用。
- **修复焦点初始化**：切 Tab、进入游戏详情、返回、退出会话后，焦点会落到内容区首项并立即显示焦点环（旧版会落到不可见的顶栏“…”上，第一次按 A 误开 Quick Access）。
- **覆盖层焦点隔离**：覆盖层打开时只允许覆盖层内的候选参与焦点导航，背景页面不再抢焦点。
- **游戏内 Guide 映射对齐 `docs/CONTROLS.md`**：游戏内双击 Guide → Quick Access，长按 → 电源菜单（保存并退出），覆盖层打开时长按忽略。
- **修复启动失败死锁**：`SessionMachine` 新增 `launchFailed(reason:)` 事件，运行时启动抛错会进入 `failed` 并可重试，不再永久停在“正在启动游戏…”。
- **云存档待同步续传**：拉取云端前先把 `pending-sync.json` 中该游戏未完成的上传补交（新增 `pendingSyncFlushed` 事件），再拉取远端；部分上传后剩余文件仍留在队列。
- **虚拟手柄接通**：`RunningGameView` 的虚拟方向键与 ABXY 现在会真正按下/松开（经 `InputArbitrator` 路由，覆盖层打开时自动屏蔽），并显示按下态。
- **补齐手柄可达性**：设置页与下载页改为可聚焦列表；游戏详情“选项”按钮、设置 HUD 开关、重新运行开机自检、下载空态“去库看看”均可手柄操作；Home 焦点自动滚动、LT/RT 翻页跳转、X 键收藏当前游戏。
- **偏好持久化**：每游戏图形配置（后端/FPS）与 HUD 开关落盘到 UserDefaults，重启保留。
- **测试**：ARdeckCore 单元测试由 13 个扩充到 30 个，新增 Guide 手势、焦点优先容器、翻页、游戏内 Guide 映射、虚拟按键路由、启动失败恢复、待同步续传等用例；`swift test` 全绿。

## 安装包说明

本 Release 附件 `ARdeck-v1.0.2.ipa` 是 **真机 arm64（iPhoneOS）构建** 的未上架自签包：
- 构建时用 `CODE_SIGNING_ALLOWED=NO` 编译，再对 `.app` 做了 **ad-hoc（`codesign -s -`）签名**，并写入 JIT / Increased Memory Limit / Extended Virtual Addressing 的 entitlements。
- 安装时请用 **AltStore Classic / SideStore / AltStore Impactor / Xcode** 等侧载工具，用你的 Apple ID **重签后安装**（SideStore/AltStore 会自动替换证书签名）。

## 系统适配

- 部署目标 iOS 26.0，**单一通用 IPA** 同时适配 **iOS 26 与 iOS 27**（使用 Xcode 26 / iOS 26 SDK 编译）。

## 当前版本包含

- Deck 式 Game Mode 横屏界面：Home（最近游玩/全部游戏）、Library（兼容徽章/云状态角标/筛选/搜索/焦点自动滚动）、游戏详情页（每游戏图形后端与 FPS 上限切换）、Downloads、Settings。
- 左侧主菜单、右侧 Quick Access（…）、游戏内覆盖层、电源菜单、云存档冲突选择页。
- 手柄与触屏双操作：2D 空间焦点导航 + 触摸直点；触摸后自动隐藏焦点环；GameController 手柄热插拔与 Xbox/PS 按键提示自适应。
- 开机 JIT / 内存 entitlement / 调试器附加状态自检（真机有效）；设置页可重新运行自检。
- **注意**：本 IPA 仍是前端 Shell 与交互框架（内置演示库和演示运行界面），尚未内嵌 Wine/FEX 运行时与 Steam 下载模块；`MadeiraBridge*` 为空实现。把 ARdeck Shell 与 Madeira 合并编译需在其重型工具链环境（LLVM/FEX/Wine 全量编译，耗时数小时）下进行，映射表见仓库 `docs/INTEGRATION.md`。

## 侧载后首次运行提示

1. 若登录免费 Apple ID 证书只有 7 天有效期，到期需在 AltStore/SideStore 中续签。
2. `Increased Memory Limit` entitlement 在部分免费证书下会被剥离，游戏场景可用 GetMoreRam 配合处理；本演示版界面本身在常规内存下即可运行。