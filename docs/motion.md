> 本文是 v0.8 的动效规范。v0.9 重写请看 [`v0.9-design-system.md`](v0.9-design-system.md) 中的动效一节。本分支已退役 React `web/`，实现只在 Flutter `app/`。

# SyncNotes 动效规范

本规范是笔记/页面进入退出、对话框、侧边栏切换与页内切换的**唯一套组**。不要再临时拼凑曲线或时长。

实现：App `app/lib/ui/motion.dart`（token 在 `app/lib/ui/tokens.dart` 的 `Motion` / `MotionCurves` / `kPageEnter` 等），网页 `web/src/ui/motion.ts` 与 `web/src/styles/tokens.css`。两边同名同值。

## 为何选这一套

对照了 [Apple HIG Motion](https://developer.apple.com/design/human-interface-guidelines/motion)、[Material 3 Easing and duration](https://m3.material.io/styles/motion/easing-and-duration/tokens-specs)、Fluent 2，以及 Notion、Linear、iOS `UINavigationController` 的转场做法。

| 来源 | 采用的部分 | 不直接整套搬来的原因 |
| --- | --- | --- |
| Material 3 Emphasized | 缓动 token（进入 `emphasized-decelerate`，退出同一条曲线倒放）与时长档位 | 单用 M3 Fade-through 会让两层正文在中间同时透明，造成闪屏 |
| Apple HIG + iOS push | 空间让位：新页从触发处或尾侧覆盖进来；可被返回打断 | 纯 Cupertino 水平推页在 Windows 上不像本机 |
| Fluent 2 | 进入用减速曲线、退出更快；用位移表达前进，而不是只用透明度；较短的时长（150–250ms） | — |
| Linear / Notion | 路径短、不弹跳、侧边栏切换要连续、不闪成空白 | 没有对外公布完整 token |
| Figma Easy Ease / Smart Animate | 尾部减速 | 社区文件曲线不统一，不适合当运行时规范 |

v0.8.3 用 400/300ms 做全屏进入/返回，用户反馈「动画不用那么慢」，也「肉眼可见掉帧」。v0.8.4 把时长收到 Material / Fluent 常用的干脆区间，并在动画期间关掉大面积模糊。

结论：**缓动仍用 Material 3 Emphasized，时长按场景取 Fluent / M3 的短档，空间上从触发处连续长出来或共享轴交叉，不允许中间变空白。**

## Token

一律使用已有常量，禁止在调用处写裸 `Duration(milliseconds: …)` 或 `Curves.easeOutCubic`。

| 角色 | Token | 值 |
| --- | --- | --- |
| 页面进入（容器变换 / 全屏） | `kPageEnter` = `Motion.medium1` + `MotionCurves.emphasizedDecelerate` | 250ms，`cubic-bezier(0.05, 0.7, 0.1, 1)` |
| 页面返回（精确倒放） | `kPageExit` = `Motion.short4` + 同一条曲线反向 | 200ms |
| 对话框 / 底部面板 / 抽屉 | `kDialogEnter` / `kDialogExit` | 250ms / 200ms |
| 菜单（新建、右键、斜杠） | `kMenuEnter` / `kMenuExit` | 200ms / 150ms |
| 页内 / 侧边栏切换（`MotionSwitch` / `ViewSwitch`） | `Motion.medium1`，共享轴交叉淡化 | 250ms；两层时间上重叠，空间上错开 12px，不做缩放 |
| 侧边栏折叠 | `kDialogEnter` + `emphasized` | 250ms，只动宽度（裁剪），内容区连续让位 |
| 微交互（芯片、按钮、悬停、选中高亮） | `Motion.short2`–`short3` + `MotionCurves.standard` | 100–150ms |

`Motion.medium4`（400ms）等较长 token 仍保留在表里，但默认播放不再用于页面。`SYNCNOTES_ANIM_SLOW` / `?animSlow=` 只用于逐帧验收，默认必须是上表时长。

减少动态效果（`MediaQuery.disableAnimations` / `prefers-reduced-motion`）时：所有转场时长视为 0，直接切到终态。

## 浮层与页面（v0.8.3 路径，v0.8.4 时长与侧边栏）

进入仍然**从触发处长出来、退出精确倒放**，不能突然冒出一整块。

### 1. 全屏页面：容器变换（Material 3 Container transform）

- 起点是被点的元素（列表卡片、常驻侧边栏条目、按钮）的矩形，由 `TapOrigin`（App）/ `installTapOrigin`（网页）在按下时记录。
- 时间轴 t ∈ [0,1]：进入 250ms，返回 200ms，同一条 `emphasizedDecelerate`；返回时不另设 reverseCurve，所以是进入的**精确倒放**。
- 容器从第一帧起就是一块实心表面，从起点矩形和圆角连续长到整页；页面内容随后淡入。下层同步淡压暗，结束后离屏。
- 没有起点（键盘快捷键、深链，或窄屏抽屉已经收起）时从尾侧滑入。
- **窄屏抽屉：** 从抽屉里打开页面或设置时，先瞬间收起抽屉（避免从正在滑走的行做容器变换，造成错位），再从侧边滑入目标页。
- 网页：`.page-layer-card` 用 WAAPI 只动 `transform` / `opacity` / 反算圆角，不动宽高、不触发布局。

### 2. 侧边栏切换（必须连续，不能闪屏）

宽屏点击侧边栏（收件箱、页面、设置、任务、日历、回收站、传输）时：

- 若内容区已经叠着设置等路由，**立刻**卸掉（时长 0），不要先退回主页再推入目标——那会造成闪屏。
- 收件箱与页面之间用共享轴交叉淡化（`MotionSwitch` / `ViewSwitch`）：旧页向左 12px 淡出，新页从右侧 12px 淡入，时间上重叠。任意一帧都至少有一层清楚地在，不能两层同时透明。
- 不做缩放（0.96→1 会造成错位感）。
- 选中高亮、侧边栏折叠宽度都要连续过渡，不能突然跳变。
- 设置 / 任务等覆盖页之间用 `pushReplacement`，同样不闪回主页。

### 3. 部分覆盖的浮层

| 浮层 | 进入 | 退出 | 运动 |
| --- | --- | --- | --- |
| 对话框、快速查找、日期 / 时间选择器 | 250ms | 200ms | 从触发点方向缩放 0.8→1；前 20% 变成实心 |
| 菜单（新建、右键、斜杠） | 200ms | 150ms | 以锚点（指针 / 按钮）为变换原点缩放 0.85→1 |
| 底部面板（手机） | 250ms | 200ms | 从底边滑入到离边 12 的位置，滑回底边退出 |
| 抽屉（手机 / 平板） | 250ms | 200ms | 从左边滑入到离边 12 的位置；打开页面时可瞬间收起 |

- 压暗层与浮层用同一时钟淡入淡出；菜单不压暗。
- 退出都是同一路径的倒放。中途再次触发会从当前帧接着反向，不跳帧。

### 4. 性能（避免掉帧）

- 只动 `transform` 与 `opacity`。不要动画宽高、`top/left`、大面积 `box-shadow` 或 `backdrop-filter`。
- 动画进行中（`MotionBusy` / `html.motion-active`）暂停侧边栏等处的 BackdropFilter，并暂停流体背景，把 GPU 留给转场。
- 列表行不用 BackdropFilter（见 `Frosted` 注释）。

### 5. 禁止

- 浮层或页面在某一帧突然以完整尺寸出现。
- 进入和退出走不同路径，或只有进入没有退出。
- 页内切换中间出现空白帧（闪屏），或从已经错位的抽屉行做容器变换。
- 部分覆盖的浮层把背后的内容完全遮住或做模糊。

### 6. 验收

- 逐帧截图：App `CAPTURE_DIR=… flutter test test/capture/frames_capture_test.dart`；网页 `CAPTURE_DIR=… npx playwright test e2e/capture.spec.ts`（动画可放慢，按正常速度时间点截图）。用 `docs/design-audit/make-strip.sh` 拼成帧条，存放于 `docs/design-audit/v084/app/` 和 `docs/design-audit/v084/web/`。必须包含**从左侧栏打开**的帧条，确认没有闪屏或跳动。
- 帧时间：`PERF_OUT=… npx playwright test e2e/perf.spec.ts`，结果见 `docs/design-audit/v084/perf.md`。测量环境要写清楚（是否无头、是否软件光栅）。
- 自动测试：`app/test/motion_dpi_test.dart`、`route_transition_test.dart`、`web/test/v084.test.ts`、`web/e2e/overlays.spec.ts`。
- 慢放：网页 `?animSlow=4` 或 `localStorage.SYNCNOTES_ANIM_SLOW`；App `SYNCNOTES_ANIM_SLOW` 环境变量。默认播放必须是上表的较快时长。

## 其它运动

- 滑块、开关、分段控件、筛选芯片、侧边栏选中态使用平台或 token 里的短时长连续过渡，不要瞬间跳变。
- 弹簧（`Springs.smooth` / `snappy`）只用于菜单出现等手感反馈，不用于全屏转场。

## 无障碍

跟随系统「减少动态效果」。运动不是唯一信息通道（返回、关闭、状态都有静态界面）。
