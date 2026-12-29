# ARdeck v1.0.0 — 首个可用版本

## 安装包说明

本 Release 附件 `ARdeck-v1.0.0.ipa` 是 **真机 arm64（iPhoneOS）构建** 的未上架自签包：
- 构建时用 `CODE_SIGNING_ALLOWED=NO` 编译，再对 `.app` 做了 **ad-hoc（`codesign -s -`）签名**，并写入 JIT / Increased Memory Limit / Extended Virtual Addressing 的 entitlements。
- 安装时请用 **AltStore Classic / SideStore / AltStore Impactor / Xcode** 等侧载工具，用你的 Apple ID **重签后安装**（SideStore/AltStore 会自动替换证书签名）。

## 系统适配

- 部署目标 iOS 26.0，**单一通用 IPA** 同时适配 **iOS 26 与 iOS 27**（使用 Xcode 26 / iOS 26 SDK 编译），在软件内部根据运行系统版本自动切换适配参数，不为两个系统分开发布包体。

## 当前版本包含

- Deck 式 Game Mode 横屏界面：Home、Library（兼容徽章/筛选/搜索/焦点自动滚动）、游戏详情页（每游戏图形后端与 FPS 上限切换）、Downloads、Settings。
- 左侧主菜单、右侧 Quick Access（…）、游戏内覆盖层、电源菜单、云存档冲突选择页。
- 手柄与触屏双操作：2D 空间焦点导航 + 触摸直点；触摸后自动隐藏焦点环；GameController 手柄热插拔与 Xbox/PS 按键提示自适应。
- 开机 JIT / 内存 entitlement / 调试器附加状态自检（真机有效）。
- **注意**：本 IPA 当前是前端 Shell 与交互框架（内置演示库和演示运行界面），尚未内嵌 Wine/FEX 运行时与 Steam 下载模块。想立即在 iPhone 上跑通 Wine 游戏运行时，可另行安装上游官方 Madeira IPA 对照测试；把 ARdeck Shell 与 Madeira 合并编译需在其重型工具链环境（LLVM/FEX/Wine 全量编译，耗时数小时）下进行，映射表见仓库 `docs/INTEGRATION.md`。

## 侧载后首次运行提示

1. 若登录免费 Apple ID 证书只有 7 天有效期，到期需在 AltStore/SideStore 中续签。
2. `Increased Memory Limit` entitlement 在部分免费证书下会被剥离，游戏场景可用 GetMoreRam 配合处理；本演示版界面本身在常规内存下即可运行。
