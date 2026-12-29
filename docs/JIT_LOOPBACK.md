# JIT 回环连接模块（Loopback Status）

## 结论（基于 Madeira 与 SideStore 源码）

- 游戏能否运行只取决于 Madeira 本体（Wine / FEX / DXMT）。SideStore 与 WireGuard 只在「启用 JIT」的几秒内提供一条到本机 `10.7.0.1` 的回环通道；调试器 detach、JIT 变 On 之后即可关闭。
- JIT 必须由 Madeira 自己发起（它用自己的 PID 和 `madeira-jit.js`），外部 App 不能替它附加调试器。本模块只负责「把路修通并告诉用户下一步」。
- 回环探测规则（与 Madeira `JITNetwork.swift` 的 `LoopbackProbe` 一致）：
  1. 路由：对 `10.7.0.1` 做未发送的 UDP connect，取出口接口；必须是 `utun*/ipsec*/ppp*`，且本地址在 `10.7.0.0/16`。
  2. 回环：通过该隧道 TCP 连接 `10.7.0.1:62078`（lockdownd），超时 0.4 s。
- 蜂窝网络下回环不可用；iOS 同一时间只允许一个 VPN。
- SideStore 的角色：`SideStore.conf` 导出的 WireGuard 隧道（本端 `10.7.0.10/24`，只路由 `10.7.0.1/32`，对端 `127.0.0.1:51820`）由 SideStore 内的 EMProxy 应答，因此 SideStore 必须在后台运行并开启 `EMProxy (WireGuard) Server`。
- JIT 是进程级标志，Madeira 重启后需要重新启用。

## 本仓库的实现

| 文件 | 说明 |
|---|---|
| `App/ARdeck/Shell/LoopbackStatus.swift` | `LoopbackProbe`（路由 + TCP 探测）、`LoopbackStatusModel`（Wi-Fi / 隧道 / 回环三项，顺序检测）、`LoopbackStatusRows`、`LoopbackStatusCard`、`LoopbackFixSheet`（修复步骤 + 跳转） |
| `App/ARdeck/Screens/OnboardingView.swift` | 引导页「运行环境自检」卡片加入回环状态 |
| `App/ARdeck/Screens/DownloadsSettingsViews.swift` | 设置页新增「JIT 回环连接」分组 |
| `project.yml` | `LSApplicationQueriesSchemes`（sidestore / localdevvpn / stikdebug / madeira）、`NSLocalNetworkUsageDescription` |

后端选择（修复弹层内可切换）：`LocalDevVPN`（已安装时默认）或 `SideStore + WireGuard`。
App 回到前台时自动重新检测。

## 同时在 Madeira fork 中完成的对应改动

仓库 `azurer0xy/Madeira`，分支 `feature/loopback-status`（基于上游 `main` `bbe835d`，madeira-0.3.31）：
`app/Madeira/LoopbackStatus.swift` 及设置 › JIT、JIT setup、Onboarding 接入，六语言文案。

## 待办

- [ ] macOS / Xcode 编译验证（ARdeck 用 `xcodegen generate` 后构建；本机无 Swift 工具链）
- [ ] 真机验证三种失败场景：蜂窝网络、无隧道 / 其他 VPN、隧道通但 EMProxy 未运行
- [ ] 手柄焦点：设置页中的「修复 / 重新检测」按钮暂未注册到 FocusEngine，仅触屏可点
- [ ] 可选：为 Madeira 增加 `madeira://jit?x-success=` 回调，让 ARdeck 能显示 JIT 已开启
