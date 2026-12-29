# ARdeck 架构（路线 A：自研 Deck Shell）

## 分层

```
┌─ App/ARdeck (SwiftUI, iOS 26, 仅横屏) ────────────────────────┐
│ RootShellView · Onboarding · Home · Library · GamePage ·      │
│ Downloads · Settings · SteamMenu / QuickAccess / Power /      │
│ InGame / CloudConflict Overlays · RunningGameView(触控层+HUD)   │
│ Shell/DeckShellModel · FocusBoundsKey(实测几何焦点坐标)         │
│ Shell/GamepadMonitor (GameController + Guide 长短/双击)        │
│ Services/IOSEnvironmentProbe · Services/MadeiraBridge         │
└──────────────────────────┬────────────────────────────────────┘
                           │ import ARdeckCore
┌─ Sources/ARdeckCore (纯 Foundation, 可单测, 跨平台) ────────────┐
│ FocusEngine       2D 空间焦点移动 + 容器焦点记忆 + 焦点环可见性   │
│                   优先容器初始化 / 翻页跳转（LT/RT）              │
│ GuideGestureRecognizer  Guide 点击/双击/长按纯时间状态机          │
│ InputArbitrator   最后输入源判定 / 覆盖层输入锁 / 游戏内外分流    │
│                   虚拟按键(virtualControl) 与触屏同路仲裁          │
│ SessionMachine    Idle→检查→拉云→启动→运行→保存退出→同步→重启    │
│ CloudPlanner      本地/远端/基线 SHA 三方比较 → 上传/下载/冲突    │
│ SteamWebAPI       GetPlayerSummaries + GetOwnedGames（真实库存）  │
│ DownloadQueue     排队→下载→安装→完成 / 暂停 / 失败重试 / 待运行时 │
│ PendingSyncQueue  原子落盘的待上传队列（崩溃恢复 + 部分确认）      │
│ CompatibilityCatalog  四档兼容徽章 + Playport JSON 容错解析     │
│ Ports             EnvironmentProbing / LibraryProviding /       │
│                   RuntimeHosting 协议，隔离运行时与协议实现      │
└───────────────────────────────────────────────────────────────┘
```

## 为什么把核心做成纯状态机

- **可测试**：`swift test` 在 macOS/Linux 上直接跑，无需真机；焦点跳过禁用项、触摸隐藏焦点环、覆盖层吞键、Guide 点击/双击/长按时序、启动失败解锁、崩溃恢复云存档等规则均已写成单元测试（`Tests/ARdeckCoreTests`，30 个用例）。
- **模态焦点隔离**：`DeckShellModel` 按当前覆盖层过滤候选容器（覆盖层打开只保留自身容器，关闭时剔除覆盖层容器），并把切页/进详情后的初始焦点落在内容容器首项而非顶栏。
- **并发安全**：Core 全部是 `Sendable` 值类型 + 同步 reducer（输入 `Event`、返回 `[Effect]`），UI 与副作用执行在 `@MainActor` 的 `DeckShellModel` 里串行化，规避 Swift 6 严格并发问题。
- **不绑死 UI 框架**：以后若把 Shell 嵌入 Madeira 原工程（非独立 App target），Core 包原样引入即可。

## 会话与退出云同步不变量

1. 任何 `startRequested` 必须先过 `probeEnvironment`（JIT 与内存权限）与 `pullCloud`；不通过直接 `.failed(reason)` 并提示。
2. “保存并退出”和**意外崩溃/退出**共用 `.runtimeExited(changedPaths:cleanly:)`：先把变更文件路径写入 `PendingSyncQueue` 并**原子落盘**，再上传。因此强杀或断电后，下次启动 `pendingSyncAppIDs` 仍能找到未确认上传的文件。
3. 云端上传是部分确认（`.cloudSyncCompleted(uploadedPaths:)`）语义：只有确认上传的路径才从队列移除，剩余继续保留，网络失败 `attempts + 1` 并安全回库。
4. 回到库之前，单进程 iOS 模型下需要清理 Wine 状态（`relaunchApp` 效果）：独立演示构建原地回到 `.idle`；集成构建应由外层 launcher 重启进程，启动后读取同一 `pending-sync.json` 续传。
5. 拉云前先补交：`.pullCloud(appID)` 会先读取该 app 在 `pending-sync.json` 中残留路径并通过 `.pendingSyncFlushed(appID:paths:)` 部分确认（仅移除已确认路径），再拉取远端变更。
6. 启动失败必须解锁：`.launchFailed(reason:)` 仅在 `.launching` 生效，进入 `.failed(reason)` 并允许重新 `startRequested`，绝不把状态机卡死在 `.launching`。

## 双输入仲裁规则（InputArbitrator）

| 场景 | 输入 | 结果 |
|---|---|---|
| Shell 页面 | 触摸任意卡片 | 焦点环隐藏；卡片直接触发点击，不移动焦点环 |
| Shell 页面 | 手柄十字键/左摇杆 | 立即显示焦点环，空间移动到最近合法控件并记录到所属容器 |
| Overlay 打开 | 游戏内方向以外的按键（如 X、LT） | `.swallow`，绝不穿透到 Wine 游戏 |
| 游戏运行中（未开覆盖层） | 手柄 A/B/X/Y/LT 等 | `.routeGamepadToGame`（交给运行时 XInput，250Hz） |
| 游戏运行中（未开覆盖层） | 手柄 Guide（Menu 键） | `.toggleInGameOverlay`（Shell 截获） |
