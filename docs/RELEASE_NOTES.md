# ARdeck v1.0.0 — 首个可用版本（前端 Shell 原型）

## 本版本包含

- **Deck 式 Game Mode 横屏界面**：Home（最近游玩/全部游戏）、Library（兼容徽章/云状态角标/筛选/搜索/焦点自动滚动）、游戏详情页（每游戏图形后端与 FPS 上限切换）、Downloads、Settings。
- **覆盖层**：左侧 Steam 主菜单、右侧 Quick Access（…）、游戏内覆盖层、电源菜单、云存档冲突选择页。
- **手柄与触屏双操作**：GameController 热插拔（Xbox / DualSense / Switch Pro / MFi），Xbox/PS 按键提示自适应；2D 空间焦点导航 + 焦点记忆 + LT/RT 翻页 + 方向键/左摇杆长按连发（0.42s 首延迟 / 0.13s 间隔）；触摸即隐藏焦点环、点击直接生效；覆盖层打开时只允许覆盖层内焦点导航。
- **Guide 手势**：单击 = Steam 菜单，双击 = Quick Access，长按（≥0.65s）= 电源菜单；松开时才判定单击。游戏内双击 = Quick Access，长按 = 电源菜单（保存并退出），覆盖层打开时长按忽略。
- **虚拟手柄**：游戏内左下方向键、右下 ABXY 可按下/松开并显示按下态，经 `InputArbitrator` 路由（覆盖层打开时自动屏蔽），集成钩子预留 `GamepadInput` 合并玩家 1。
- **开机自检**：JIT / Increased Memory Limit / 调试器附加状态（真机有效）；设置页可重新运行自检。
- **会话状态机**：启动环境检查 → 拉云（先补交 `pending-sync.json` 残留上传并部分确认）→ 启动运行时 → 保存退出 → 收集变更文件上传 → 重启清理；启动失败会进入 `failed(reason)` 并可重试，不会卡死。
- **偏好持久化**：每游戏图形配置（后端 / FPS 上限）与性能 HUD 开关保存到 UserDefaults。
- **App 图标**：`App/ARdeck/Assets.xcassets/AppIcon.appiconset`，1024×1024 单尺寸通用图标。
- **测试与 CI**：`ARdeckCore` 30 个单元测试（`swift test` 全绿）；CI 拆分为 Linux 单测（`ubuntu-latest` + `swift:6.0`）+ iOS 模拟器构建（`macos-15` + Xcode 26）。

## 安装包说明

本 Release 附件 `ARdeck-v1.0.0.ipa` 是 **真机 arm64（iPhoneOS）构建** 的未上架自签包：
- 构建时用 `CODE_SIGNING_ALLOWED=NO` 编译，再对 `.app` 做了 **ad-hoc（`codesign -s -`）签名**，并写入 JIT / Increased Memory Limit / Extended Virtual Addressing 的 entitlements。
- 安装时请用 **AltStore Classic / SideStore / AltStore Impactor / Xcode** 等侧载工具，用你的 Apple ID **重签后安装**（SideStore/AltStore 会自动替换证书签名）。

## 系统适配

- 部署目标 iOS 26.0，**单一通用 IPA** 同时适配 **iOS 26 与 iOS 27**（使用 Xcode 26 / iOS 26 SDK 编译）。

## 已知边界

- 本 IPA 是前端 Shell 与交互框架（内置演示库、演示运行界面与可交互虚拟手柄），**尚未内嵌 Wine/FEX 运行时与 Steam 下载模块**；`MadeiraBridge*` 目前为空实现（库永远返回样例数据、云拉取无远端、下载为静态演示）。
- 把 ARdeck Shell 与 Madeira 合并编译需在其重型工具链环境（LLVM/FEX/Wine 全量编译，耗时数小时）下进行，映射表见仓库 `docs/INTEGRATION.md`。
- “保存并退出后清理 Wine 状态的重启”在 iOS 上不能由 App 自行完成：独立演示构建原地回到 `.idle`；集成构建需外层 launcher 重启进程，启动后读取同一 `pending-sync.json` 续传。

## 侧载后首次运行提示

1. 若登录免费 Apple ID 证书只有 7 天有效期，到期需在 AltStore/SideStore 中续签。
2. `Increased Memory Limit` entitlement 在部分免费证书下会被剥离，游戏场景可用 GetMoreRam 配合处理；本演示版界面本身在常规内存下即可运行。
3. 玩实际游戏需要 JIT（StikDebug / LiveContainer / 调试器附加）与 Madeira 运行时。
