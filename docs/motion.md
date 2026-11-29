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
| 页面返回（临时退出，还可回来） | `Motion.medium2` + `MotionCurves.emphasized` | 300ms，`cubic-bezier(0.2, 0, 0, 1)` |
| 被盖住的下层视差/压暗 | 与当前转场同一时钟，曲线 `MotionCurves.emphasizedAccelerate` 用于压暗出现 | 视差位移最大 30% 屏宽 |
| 对话框 / 快速切换器 | `Motion.medium1` + 进入 `emphasizedDecelerate`、关闭 `emphasizedAccelerate` | 250ms，缩放 0.96→1，透明度仅用于浮层本身 |
| 页内切换（`MotionSwitch`） | `Motion.short4` + `emphasizedDecelerate` | 200ms；**只绘制当前子视图**，旧层立即卸下 |
| 微交互（芯片、按钮、悬停） | `Motion.short2`–`short3` + `MotionCurves.standard` | 100–150ms |

减少动态效果（`MediaQuery.disableAnimations`）时：所有页面转场时长视为 0，直接切到终态。

## 弹出层：不透明卡片（v0.8.2 起）

v0.8.2 起，所有盖在页面上的内容（笔记 / 页面编辑器、任务详情与编辑、日历与日程编辑、设置及其子页、备份与同步、回收站、传输、对话框、底部面板、日期 / 时间选择器、快速切换器、右键菜单、抽屉）都是**不透明的圆角卡片**，四周留边距，边距里露出的只有流动背景图，**任何一帧都不能透出下层文字**。

### 卡片页面（`OpaqueFadeTransitionsBuilder`，所有 `MaterialPageRoute`）

时间轴 t ∈ [0, 1]：进入 `Motion.medium4`（400ms），退出 `Motion.medium2`（300ms），退出完全是进入的倒放。

| 阶段 | 内容 |
| --- | --- |
| 0 – 0.35 | **遮盖层**：下层页面立即做 σ=20 的高斯模糊（0<t<1 全程），再叠一层与窗口背景对齐的不透明流动背景，不透明度 0→1（进入 easeOut，退出 easeIn）。此时卡片尚未出现。 |
| 0.35 | 遮盖层已完全不透明，卡片**一次性以实心出现**（`Threshold(0.35)`，不做透明度渐变）。 |
| 0.35 – 1 | 卡片从下方 40px、缩放 0.92 推入到原位（进入 `emphasizedDecelerate`，退出 `emphasizedAccelerate`）。 |

- 卡片：`CardSurface`，实心表面色，圆角 `cardRadiusFor`（手机 20 / 桌面 24），边距 `cardMarginFor`（手机 8，桌面按宽度居中，最大内容宽度）。
- 宽屏：侧栏由 `OutsideCover` 同步遮住；宽屏内嵌页面也包在卡片里。
- 窄屏抽屉：卡片式抽屉（宽度 `(w-48).clamp(240,320)`），透明遮罩，主体由 140ms 的 `CoverLayer` 模糊+覆盖。

### 对话框 / 选择器（`showCardDialog`、`showCardDatePicker`、`showCardTimePicker`）

`Motion.medium2`（300ms），进出对称：0–0.30 由 `PopupCover` 把下层模糊并覆盖到不透明；0.30 时对话框实心出现；之后缩放 0.92→1、上移 16px 到位。底部面板 `showCardSheet` 同理。

### 浮层（`MotionFade`：快速切换器、取色器、Spotlight；右键菜单）

同样在 0.30 处实心出现，再做 12px 位移 + 微缩放，下层由 `PopupCover` 遮住。

### 网页版

同一时间轴的 CSS 版本：`.shell.covered` 立即模糊、140ms 内不透明覆盖；卡片在 140ms 时以 `steps(1)` 实心出现，再 300ms 推入（translateY 40px、scale .92）；退出 200ms 倒放。弹出菜单 220ms 进 / 130ms 出。`confirm` / `prompt` 换成同风格的卡片对话框。

### 已知例外

- Material 自带的 `PopupMenuButton` / `DropdownButton` 菜单保留框架的短暂淡入，但此时下层页面已被卡片覆盖或模糊，背后只有背景图。
- 系统原生文件选择器（备份 / 恢复选文件）是操作系统窗口，不受应用控制。
- 正文里的 `/` 斜杠菜单不遮盖页面（需要看到正在输入的那一行），但菜单本身是不透明卡片。
- 底部提示条（SnackBar）不透明、短暂出现，不遮盖页面。

### 禁止

- 卡片或对话框以半透明状态和下层正文叠在一起（哪怕一帧）。
- 遮盖层未完全不透明时显示卡片。
- 进入和退出走不同路径。

### 验收

Xvfb 多帧连图：`docs/design-audit/v081-cards/app/`（App，手机 + 宽屏）和 `docs/design-audit/v081-cards/web/`（网页），每张图上排 10 帧进入、下排 10 帧退出，包含中间帧。自动测试：`app/test/route_transition_test.dart`（逐帧检查卡片可见时遮盖层 ≥ 0.999、卡片无半透明帧）、`web/e2e/app.spec.ts`「pop-ups are opaque cards and hide the page below」。

## 其它运动

- **`MotionSwitch`**：零叠层，只保留进入的子视图，避免宽屏收件箱/页面切换时叠字。宽屏切换分区时离开的视图先模糊再淡出。
- 弹簧（`Springs.smooth` / `snappy`）只用于菜单出现等手感反馈，不用于全屏转场。

## 无障碍

跟随系统「减少动态效果」。运动不是唯一信息通道（返回、关闭、状态都有静态界面）。
