# SyncNotes 动效规范

本规范是笔记/页面进入退出、对话框与页内切换的**唯一套组**。不要再临时拼凑曲线或时长。

实现：`app/lib/ui/motion.dart`，token 在 `app/lib/ui/tokens.dart` 的 `Motion` / `MotionCurves`。

## 为何选这一套

对照了 Figma 官方与社区常用的 Smart Animate 节奏、[Apple HIG Motion](https://developer.apple.com/design/human-interface-guidelines/motion)、[Material 3 Easing and duration](https://m3.material.io/styles/motion/easing-and-duration/tokens-specs)、Fluent 2 的减速/加速曲线，以及 Notion、Linear、iOS `UINavigationController` 的转场做法。

| 来源 | 采用的部分 | 不直接整套搬来的原因 |
| --- | --- | --- |
| Material 3 Emphasized | 时长与缓动 token（进入 `emphasized-decelerate` + 400ms，可返回的退出用 `emphasized` + 300ms） | 单用 M3 Fade-through / Fade-forwards 会把两层正文做透明度交叉，正是叠字与闪一下的根因 |
| Apple HIG + iOS push | 空间让位：新页从尾侧滑入盖住旧页；旧页只做 30% 视差与压暗；**不对正文做透明度交叉**；动画可被手势/返回打断 | 纯 Cupertino 水平推页在 Windows 上不像本机，且与 Android 预测性返回的默认淡化不一致 |
| Fluent 2 | 进入用减速曲线、退出更快；用位移表达前进，而不是只用透明度 | 时长偏短（150–250ms），全屏页面会显得抢 |
| Linear / Notion | 路径短、不弹跳、不让两层字叠在一起 | 没有对外公布完整 token，不能当单一依据 |
| Figma Easy Ease / Smart Animate | 常见 300–400ms、尾部减速，与 M3 medium 段一致 | 社区文件曲线不统一，不适合当运行时规范 |
| 平台原生 builder | 仅在「减少动态效果」时退回无动画即时切换 | Android FadeForwards、iOS cupertino、Windows zoom 三者不一致；FadeForwards 仍用透明度，无法保证双端同一手感 |

结论：**时间轴用 Material 3 Emphasized token（仓库已有），空间层级用 iOS 式覆盖推入 + Fluent「不要只做透明度」**。这是一套完整套组，不是把几条曲线拼在一起。

## Token

一律使用已有常量，禁止在调用处写裸 `Duration(milliseconds: …)` 或 `Curves.easeOutCubic`。

| 角色 | Token | 值 |
| --- | --- | --- |
| 页面进入（走过大部分屏幕） | `Motion.medium4` + `MotionCurves.emphasizedDecelerate` | 400ms，`cubic-bezier(0.05, 0.7, 0.1, 1)` |
| 页面返回（精确倒放） | `Motion.medium2` + 同一条 `emphasizedDecelerate` 反向 | 300ms |
| 被盖住的下层视差/压暗 | 与当前转场同一时钟，曲线 `MotionCurves.emphasizedAccelerate` 用于压暗出现 | 视差位移最大 30% 屏宽 |
| 对话框 / 快速切换器 | `kDialogEnter` / `kDialogExit` + `emphasizedDecelerate`（关闭倒放） | 300ms / 200ms，缩放 0.8→1 |
| 菜单 | `kMenuEnter` / `kMenuExit` | 200ms / 150ms，缩放 0.85→1 |
| 页内切换（`MotionSwitch`） | `Motion.short4` + `emphasizedDecelerate` | 200ms；**只绘制当前子视图**，旧层立即卸下 |
| 微交互（芯片、按钮、悬停） | `Motion.short2`–`short3` + `MotionCurves.standard` | 100–150ms |

减少动态效果（`MediaQuery.disableAnimations`）时：所有页面转场时长视为 0，直接切到终态。

## 浮层与页面（v0.8.3 起）

v0.8.2 的“先盖住再让卡片突然出现”被用户否决：卡片在 0.35 处一下子冒出一大块，不连贯。v0.8.3 改成**从触发处长出来、退出精确倒放**。

### 1. 全屏页面：容器变换（Material 3 Container transform）

- 起点是被点的元素（列表卡片、侧边栏条目、按钮）的矩形，由 `TapOrigin`（App）/ `installTapOrigin`（网页）在按下时记录。
- 时间轴 t ∈ [0,1]：进入 400ms（`Motion.medium4`），返回 300ms（`Motion.medium2`），同一条 `emphasizedDecelerate` 曲线；返回时不另设 reverseCurve，所以是进入的**精确倒放**。
- 容器从第一帧起就是一块实心表面（`ContainerTransform.surfaceColor`），从起点矩形和圆角连续长到整页；页面内容在 t = 0.30–0.75 淡入。下层页面同步淡压暗，结束后离屏。
- 没有起点（键盘快捷键、深链）时从尾侧滑入 + 轻微缩放。
- 网页：`.page-layer-card` 用 WAAPI 只动 `transform` / `opacity` / 反算圆角，不动宽高、不触发布局。

### 2. 部分覆盖的浮层

| 浮层 | 进入 | 退出 | 运动 |
| --- | --- | --- | --- |
| 对话框、快速查找、日期 / 时间选择器 | 300ms | 200ms | 从触发点方向缩放 0.8→1；前 20%（约 60ms）变成实心 |
| 菜单（新建、右键、斜杠） | 200ms | 150ms | 以锚点（指针 / 按钮）为变换原点缩放 0.85→1；约 50ms 后实心 |
| 底部面板（手机） | 400ms | 300ms | 从底边滑入到离边 12 的位置，滑回底边退出 |
| 抽屉（手机 / 平板） | 300ms | 250ms | 从左边滑入到离边 12 的位置 |

- 压暗层与浮层用同一时钟淡入淡出；菜单不压暗。
- 退出都是同一路径的倒放（网页 `Animation.reverse()`，App 同一条曲线反向）。中途再次触发会从当前帧接着反向，不跳帧。

### 3. 禁止

- 浮层或页面在某一帧突然以完整尺寸出现。
- 进入和退出走不同路径，或只有进入没有退出。
- 动画宽高、`top/left` 等会触发布局的属性，或 `box-shadow`、`backdrop-filter` 这类昂贵的重绘（网页）。容器变换只动 `transform`、`opacity` 和按缩放反算的 `border-radius`（只重绘一张卡片，见 perf.md）。
- 部分覆盖的浮层把背后的内容完全遮住或做模糊。

### 4. 验收

- 逐帧截图：App `CAPTURE_DIR=… flutter test test/capture/frames_capture_test.dart`；网页 `CAPTURE_DIR=… npx playwright test e2e/capture.spec.ts`（动画放慢 10 倍按正常速度时间点截图）。用 `docs/design-audit/make-strip.sh` 拼成帧条，存放于 `docs/design-audit/v083/app/` 和 `docs/design-audit/v083/web/`。
- 帧时间：`PERF_OUT=… npx playwright test e2e/perf.spec.ts`，结果见 `docs/design-audit/v083/perf.md`。
- 自动测试：`web/e2e/overlays.spec.ts`（容器变换起点与倒放、浮层背后可见且不贴边、z-index 刻度、手机抽屉、侧边栏与 App 一致）。
- 慢放：网页 `?animSlow=4` 或 `localStorage.SYNCNOTES_ANIM_SLOW`；App `SYNCNOTES_ANIM_SLOW` 环境变量。

## 其它运动

- **`MotionSwitch`**：零叠层，只保留进入的子视图，避免宽屏收件箱/页面切换时叠字。宽屏切换分区时离开的视图先模糊再淡出。
- 弹簧（`Springs.smooth` / `snappy`）只用于菜单出现等手感反馈，不用于全屏转场。

## 无障碍

跟随系统「减少动态效果」。运动不是唯一信息通道（返回、关闭、状态都有静态界面）。
