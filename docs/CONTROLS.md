# 手柄与触屏操作规范

## 手柄（GamepadMonitor）

Shell 键位与映射（`buttonMenu` 作为 Guide/菜单键，`buttonOptions` 作为 Start）：

| 按键 | Shell 界面 | 游戏内覆盖层 | 游戏内（未开覆盖层） |
|---|---|---|---|
| 左摇杆 / 十字键 | 移动焦点 | 移动覆盖层焦点 | 透传游戏 XInput |
| A（PS 显示 ✕） | 确认 / 进入 | 确认 | 透传游戏 |
| B（PS 显示 ○） | 返回 / 关闭面板 | 关闭覆盖层 | 透传游戏 |
| LB / RB | 切换 Home/库/下载/设置 | 忽略（防穿透） | 透传游戏 |
| LT / RT | 列表翻页（pageUp/pageDown 接口） | 忽略 | 透传游戏 |
| buttonMenu（Guide） | 短按：左侧主菜单 | 关闭覆盖层 | 打开游戏内覆盖层 |
| 双击 Guide | 右侧 Quick Access（…） | 关闭覆盖层 | Quick Access |
| 长按 Guide（≥0.65s） | 电源菜单 | 忽略 | 电源菜单（保存并退出） |
| Start / buttonOptions | 打开主菜单 | 关闭覆盖层 | 预留自定义 |

按键提示字形根据 `GCController.vendorName` 自动判断 Xbox / PlayStation / Nintendo / MFi 并在顶栏与底部提示条切换。

## 触屏

- Shell 所有卡片、按钮、筛选与菜单同时提供 `.focusTarget`（手柄焦点）和原生 `Button`（触摸直点）。
- 手指触摸屏幕任意位置会触发 `model.noteTouch()` → 隐藏焦点环，但**不会抢走焦点位置**；下一次手柄输入原位置恢复。
- 游戏内：
  - 左侧虚拟十字键、右侧 ABXY 圆钮，带按压放大/描边视觉反馈；按下/松开经 `DeckShellModel.virtualControl` → `InputArbitrator(.virtualControl)` 路由，覆盖层打开时自动屏蔽；集成构建在钩子处转发到 Madeira `GamepadInput` 合并为玩家 1。
  - 右上角可拖动的悬浮按钮打开游戏内菜单（模拟点击外覆盖层选项）。
- 文本输入：触摸下直接弹系统键盘（支持中文与 Steam Guard）；手柄独立输入时在 `OnboardingView` 接入网格键盘（Core 已具备焦点引擎，网格键盘就是一个标准 4×10 的 FocusCandidate 容器）。
