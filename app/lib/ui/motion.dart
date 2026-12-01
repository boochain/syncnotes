// ignore_for_file: prefer_initializing_formals
import 'dart:async';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'glass.dart';
import 'tokens.dart';

/// 动效与浮层套组见 `docs/motion.md`（v0.8.4）。
///
/// 两条规则：
/// 1. **连贯**：任何浮层都从触发它的地方长出来——全屏页面从被点的卡片 / 按钮做容器变换
///    （M3 container transform），底部面板从底边滑入，菜单从锚点缩放展开，对话框从触发按钮
///    方向放大。退出就是同一条路径倒放。只动 transform 与 opacity，不触发重新布局。
/// 2. **透明规则**：铺满屏幕的页面不透明；只盖住一部分的浮层（菜单、对话框、底部面板、抽屉）
///    让后面的内容保持可见，只加淡压暗（[OverlayTokens.scrim]），浮层本身是实心表面。

/// 全屏页面容器变换：进入 250ms（M3 medium1）、返回 200ms（M3 short4），同一条 emphasized 曲线，
/// 返回就是进入的倒放。比 v0.8.3 的 400/300ms 更干脆，仍然连续、不会突然冒出一大块。
const kPageEnter = Motion.medium1;
const kPageExit = Motion.short4;

/// 对话框 / 底部面板 / 抽屉：进入 250ms，退出 200ms；菜单：进入 200ms，退出 150ms（M3 / Fluent）。
const kDialogEnter = Motion.medium1;
const kDialogExit = Motion.short4;
const kMenuEnter = Motion.short4;
const kMenuExit = Motion.short3;


/// 卡片外边距：手机 12（[OverlayTokens.insetMobile]），桌面 24，内容最宽 960 居中；并让开安全区。
EdgeInsets cardMarginFor(MediaQueryData mq) {
  final w = mq.size.width;
  final inset = OverlayTokens.inset(w);
  final side = w < 600 ? inset : ((w - 960) / 2).clamp(inset, double.infinity);
  return EdgeInsets.fromLTRB(side + mq.padding.left, mq.padding.top + inset, side + mq.padding.right, mq.padding.bottom + inset);
}

double cardRadiusFor(MediaQueryData mq) => OverlayTokens.radiusCard;

/// 浮层表面：实心（alpha = 1）+ 1px 发丝描边 + 多层柔和阴影（Notion / Fluent shadow16 量级）。
class CardSurface extends StatelessWidget {
  final Widget child;
  final double radius;
  const CardSurface({super.key, required this.child, this.radius = OverlayTokens.radiusCard});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final surface = OverlayTokens.surface(dark);
    final r = BorderRadius.circular(radius);
    return DecoratedBox(
      key: const Key('cardSurface'),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: r,
        border: Border.all(color: OverlayTokens.hairline(dark), width: 1),
        boxShadow: OverlayTokens.shadow(dark),
      ),
      child: ClipRRect(
        borderRadius: r,
        // Material 而不是 ColoredBox：卡片里的 ListTile / InkWell 水波纹画在卡片表面上
        child: Material(color: surface, child: child),
      ),
    );
  }
}

// ------------------------------------------------------------------ tap origin

/// 记录最近一次按下的控件（卡片、列表行、按钮）在窗口里的位置，作为下一个浮层「长出来」的原点。
///
/// 用全局指针路由（不需要包任何控件）：按下时做一次命中测试，取最内层手势区域
/// （[RenderPointerListener]，即 InkWell / GestureDetector 的那块）作为原点矩形。
class TapOrigin {
  TapOrigin._();
  static Rect? _rect;
  static int _atMs = 0;
  static bool _installed = false;
  static final Stopwatch _clock = Stopwatch()..start();

  /// 原点有效期：点下到推出页面一般 < 600ms（含长按）；超过就当作键盘 / 程序触发。
  static const maxAge = Duration(milliseconds: 1200);

  static void install() {
    if (_installed) return;
    _installed = true;
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
  }

  /// 测试 / 程序触发时手动指定原点。
  @visibleForTesting
  static void debugSet(Rect? r) {
    _rect = r;
    _atMs = _clock.elapsedMilliseconds;
  }

  static void _onPointer(PointerEvent e) {
    if (e is! PointerDownEvent) return;
    try {
      _rect = _hit(e.position, e.viewId);
      _atMs = _clock.elapsedMilliseconds;
    } catch (_) {
      _rect = null;
    }
  }

  static Rect? _hit(Offset position, int viewId) {
    final binding = WidgetsBinding.instance;
    final view = binding.platformDispatcher.view(id: viewId);
    if (view == null) return null;
    final screen = view.physicalSize / view.devicePixelRatio;
    final screenArea = screen.width * screen.height;
    final result = HitTestResult();
    binding.hitTestInView(result, position, viewId);
    Rect? fallback;
    for (final entry in result.path) {
      final t = entry.target;
      if (t is! RenderBox || !t.attached || !t.hasSize) continue;
      final s = t.size;
      if (s.height > 320 || s.width * s.height > screenArea * 0.35) break;
      if (s.width < 16 || s.height < 16) continue;
      final r = MatrixUtils.transformRect(t.getTransformTo(null), Offset.zero & s);
      if (t is RenderPointerListener) return r;
      fallback ??= r;
    }
    return fallback ?? Rect.fromCenter(center: position, width: 40, height: 40);
  }

  /// 丢掉当前原点。窄屏抽屉关闭后再开页面时不要沿用已经错位的行矩形。
  static void clear() {
    _rect = null;
  }

  /// 取走原点（只用一次）。过期返回 null。
  static Rect? take() {
    final r = _rect;
    if (r == null) return null;
    _rect = null;
    if (_clock.elapsedMilliseconds - _atMs > maxAge.inMilliseconds) return null;
    return r;
  }

  /// 只看不取（菜单 / 对话框定位用）。
  static Rect? peek() {
    final r = _rect;
    if (r == null || _clock.elapsedMilliseconds - _atMs > maxAge.inMilliseconds) return null;
    return r;
  }
}

class _OriginBox {
  final Rect? rect;
  const _OriginBox(this.rect);
}

final Expando<_OriginBox> _routeOrigins = Expando('routeOrigin');

Rect? _originFor(Route<dynamic> route) => _routeOrigins[route]?.rect;

/// 推入页面时（[didPush] 一定发生在动画开始前）记下原点，返回时用同一个原点倒放。
/// 每个 Navigator 都要挂一个（根 MaterialApp 与宽屏内容区的嵌套 Navigator）。
class TapOriginObserver extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PageRoute && previousRoute != null && _routeOrigins[route] == null) {
      _routeOrigins[route] = _OriginBox(TapOrigin.take());
    }
  }
}

// ------------------------------------------------------------- container transform

/// 全屏页面的容器变换（M3 container transform）。
///
/// - 有原点（刚点过的卡片 / 按钮）：页面从那块矩形长成整屏，圆角 [OverlayTokens.radiusCard]→0；
///   页面内容按宽度等比缩放跟着容器走（只做 transform + clip，不重新布局），
///   内容在 15%–55% 区间淡入；容器本身从第一帧就是实心的小卡片，没有「突然一大块」。
/// - 没有原点（键盘 / 程序触发）：页面从尾侧边缘整页滑入（iOS / Android 推入），不做淡入。
/// - 下层页面不动，只随进度加一层淡压暗；结束后下层被完全挡住（不透明全屏页）。
class ContainerTransform extends SingleChildRenderObjectWidget {
  final double t;
  final Rect? origin;
  final double fromRadius;
  final double toRadius;
  final Color scrimColor;
  final bool fadeContent;

  /// 容器本身的不透明底色：从卡片长到整页的每一帧都是一块实心面，内容稍后再淡入，
  /// 不会出现“文字飘在下层页面上”或一下子冒出一大块的情况。
  final Color? surfaceColor;
  const ContainerTransform({
    super.key,
    required this.t,
    required this.origin,
    this.fromRadius = OverlayTokens.radiusCard,
    this.toRadius = 0,
    required this.scrimColor,
    this.fadeContent = true,
    this.surfaceColor,
    super.child,
  });

  @override
  RenderContainerTransform createRenderObject(BuildContext context) => RenderContainerTransform(
    t: t,
    origin: origin,
    fromRadius: fromRadius,
    toRadius: toRadius,
    scrimColor: scrimColor,
    fadeContent: fadeContent,
    surfaceColor: surfaceColor,
    textDirection: Directionality.maybeOf(context) ?? TextDirection.ltr,
  );

  @override
  void updateRenderObject(BuildContext context, RenderContainerTransform renderObject) {
    renderObject
      ..t = t
      ..origin = origin
      ..fromRadius = fromRadius
      ..toRadius = toRadius
      ..scrimColor = scrimColor
      ..fadeContent = fadeContent
      ..surfaceColor = surfaceColor
      ..textDirection = Directionality.maybeOf(context) ?? TextDirection.ltr;
  }
}

class RenderContainerTransform extends RenderProxyBox {
  RenderContainerTransform({
    required double t,
    required Rect? origin,
    required double fromRadius,
    required double toRadius,
    required Color scrimColor,
    required bool fadeContent,
    Color? surfaceColor,
    required TextDirection textDirection,
  }) : _t = t,
       _surfaceColor = surfaceColor,
       _origin = origin,
       _fromRadius = fromRadius,
       _toRadius = toRadius,
       _scrimColor = scrimColor,
       _fadeContent = fadeContent,
       _textDirection = textDirection;

  double _t;
  set t(double v) {
    if (v == _t) return;
    _t = v;
    markNeedsPaint();
  }

  Rect? _origin;
  set origin(Rect? v) {
    if (v == _origin) return;
    _origin = v;
    markNeedsPaint();
  }

  double _fromRadius;
  set fromRadius(double v) {
    if (v == _fromRadius) return;
    _fromRadius = v;
    markNeedsPaint();
  }

  double _toRadius;
  set toRadius(double v) {
    if (v == _toRadius) return;
    _toRadius = v;
    markNeedsPaint();
  }

  Color _scrimColor;
  set scrimColor(Color v) {
    if (v == _scrimColor) return;
    _scrimColor = v;
    markNeedsPaint();
  }

  bool _fadeContent;
  set fadeContent(bool v) {
    if (v == _fadeContent) return;
    _fadeContent = v;
    markNeedsPaint();
  }

  Color? _surfaceColor;
  set surfaceColor(Color? v) {
    if (v == _surfaceColor) return;
    _surfaceColor = v;
    markNeedsPaint();
  }

  TextDirection _textDirection;
  set textDirection(TextDirection v) {
    if (v == _textDirection) return;
    _textDirection = v;
    markNeedsPaint();
  }

  final _clip = LayerHandle<ClipRRectLayer>();
  final _transform = LayerHandle<TransformLayer>();
  final _opacity = LayerHandle<OpacityLayer>();

  bool get _settled => _t >= 1;
  @visibleForTesting
  double get debugT => _t;

  /// 当前帧容器矩形（本地坐标）。
  @visibleForTesting
  Rect get containerRect {
    final full = Offset.zero & size;
    final from = _localOrigin(full);
    return Rect.lerp(from, full, _t.clamp(0.0, 1.0))!;
  }

  Rect _localOrigin(Rect full) {
    final o = _origin;
    if (o == null || !attached) {
      // 没有原点：从尾侧边缘整页滑入
      final dx = _textDirection == TextDirection.rtl ? -full.width : full.width;
      return full.shift(Offset(dx, 0));
    }
    final a = globalToLocal(o.topLeft);
    final b = globalToLocal(o.bottomRight);
    final r = Rect.fromPoints(a, b);
    // 原点在本区域之外（例如宽屏侧栏里点的）时夹到区域边缘，仍然从那一侧长出来
    final l = r.left.clamp(full.left - r.width, full.right);
    final tp = r.top.clamp(full.top, full.bottom - 1);
    return Rect.fromLTWH(l, tp, r.width.clamp(1.0, full.width), r.height.clamp(1.0, full.height));
  }

  bool get _hasOrigin => _origin != null;

  /// 内容淡入（只在容器变换时；滑入不淡）。
  double get _contentOpacity {
    if (!_fadeContent || !_hasOrigin) return 1;
    // 容器先长到约三成再开始显示内容（M3 container transform：内容在后半段淡入）
    return const Interval(0.3, 0.75, curve: Curves.easeOut).transform(_t.clamp(0.0, 1.0));
  }

  Matrix4 _childMatrix() {
    final rect = containerRect;
    final s = _hasOrigin ? (rect.width / size.width).clamp(0.001, 1.0) : 1.0;
    return Matrix4.translationValues(rect.left, rect.top, 0)..scaleByDouble(s, s, 1, 1);
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (!_settled) return false; // 动画过程中不接收点击（下层页面也被路由挡住）
    return super.hitTest(result, position: position);
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    if (_settled) return;
    transform.multiply(_childMatrix());
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final c = child;
    if (c == null) return;
    if (_settled) {
      _clip.layer = null;
      _transform.layer = null;
      _opacity.layer = null;
      context.paintChild(c, offset);
      return;
    }
    if (_t <= 0) {
      _clip.layer = null;
      _transform.layer = null;
      _opacity.layer = null;
      return;
    }
    // 下层页面上的淡压暗：随进度出现（只在原点模式；整页滑入时同样压暗，强度一致）
    final scrimAlpha = (_scrimColor.a * _t).clamp(0.0, 1.0);
    if (scrimAlpha > 0) {
      context.canvas.drawRect(offset & size, Paint()..color = _scrimColor.withValues(alpha: scrimAlpha));
    }
    final rect = containerRect;
    final radius = _hasOrigin ? _lerp(_fromRadius, _toRadius, _t) : _toRadius;
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    final opacity = _contentOpacity;
    _clip.layer = context.pushClipRRect(true, offset, rect, rrect, (ctx, off) {
      final surface = _surfaceColor;
      if (surface != null && _hasOrigin) {
        ctx.canvas.drawRRect(rrect.shift(off), Paint()..color = surface);
        // 发丝描边让容器边界在浅色下也清楚（随容器一起变圆角）
        ctx.canvas.drawRRect(
          rrect.shift(off).deflate(0.25),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.5
            ..color = const Color(0x1F000000).withValues(alpha: 0.12 * (1 - _t)),
        );
      }
      _transform.layer = ctx.pushTransform(true, off, _childMatrix(), (ctx2, off2) {
        if (opacity >= 1) {
          _opacity.layer = null;
          ctx2.paintChild(c, off2);
        } else {
          _opacity.layer = ctx2.pushOpacity(off2, (opacity * 255).round(), (ctx3, off3) {
            ctx3.paintChild(c, off3);
          }, oldLayer: _opacity.layer);
        }
      }, oldLayer: _transform.layer);
    }, oldLayer: _clip.layer);
  }

  @override
  void dispose() {
    _clip.layer = null;
    _transform.layer = null;
    _opacity.layer = null;
    super.dispose();
  }
}

double _lerp(double a, double b, double t) => a + (b - a) * t;

Widget _buildPageTransition(BuildContext context, PageRoute<dynamic> route, Animation<double> animation, Widget child) {
  if (route.isFirst) return child;
  final reduce = MediaQuery.disableAnimationsOf(context);
  if (reduce) return child;
  final origin = _originFor(route);
  final dark = Theme.of(context).brightness == Brightness.dark;
  // 同一条曲线进出：返回就是进入的倒放
  final curved = CurvedAnimation(parent: animation, curve: MotionCurves.emphasized);
  // 结构始终不变（只换 Stack 第 0 位的背景），页面状态不会被重建。
  return AnimatedBuilder(
    animation: curved,
    child: child,
    builder: (context, page) {
      final t = curved.value;
      return ContainerTransform(
        key: const Key('containerTransform'),
        t: animation.status == AnimationStatus.completed ? 1 : t,
        origin: origin,
        scrimColor: OverlayTokens.scrim(dark),
        surfaceColor: Theme.of(context).colorScheme.surface,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // 动画过程中给页面垫上与窗口背景一致的不透明底（页面本身可能是透明 Scaffold）；
            // 结束后下层路由已离屏，不再需要这一层。
            if (t < 1) const BackdropCover(key: Key('pageBackdrop')) else const SizedBox.shrink(),
            page!,
          ],
        ),
      );
    },
  );
}

// ------------------------------------------------------------- partial overlays

/// 底部面板：实心卡片，离左右和底边 12（桌面 24）并让开安全区；从底边滑入，滑回底边退出。
/// 后面的内容保持可见，只加 [OverlayTokens.scrim] 淡压暗。
Future<T?> showCardSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = false,
  bool showDragHandle = true,
  BoxConstraints? constraints,
}) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return showModalBottomSheet<T>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: isScrollControlled,
    backgroundColor: Colors.transparent,
    barrierColor: OverlayTokens.scrim(dark),
    elevation: 0,
    showDragHandle: false,
    constraints: constraints ?? const BoxConstraints(maxWidth: 560),
    sheetAnimationStyle: AnimationStyle(
      duration: kDialogEnter,
      reverseDuration: kDialogExit,
      curve: MotionCurves.emphasizedDecelerate,
      reverseCurve: MotionCurves.emphasizedDecelerate,
    ),
    builder: (ctx) {
      final mq = MediaQuery.of(ctx);
      final dark = Theme.of(ctx).brightness == Brightness.dark;
      final inset = OverlayTokens.inset(mq.size.width);
      return Padding(
        key: const Key('cardSheet'),
        padding: EdgeInsets.fromLTRB(
          inset + mq.padding.left,
          inset,
          inset + mq.padding.right,
          inset + mq.padding.bottom + mq.viewInsets.bottom,
        ),
        child: CardSurface(
          child: MediaQuery.removePadding(
            context: ctx,
            removeBottom: true,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (showDragHandle)
                  Center(
                    child: Container(
                      margin: const EdgeInsets.symmetric(vertical: 8),
                      width: 36,
                      height: 5,
                      decoration: BoxDecoration(
                        color: dark ? const Color(0x66FFFFFF) : const Color(0x4D000000),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                Flexible(child: builder(ctx)),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// 把窗口坐标的原点换成 [Transform.scale] 的对齐点（相对整屏）。
Alignment _alignmentFor(Rect? origin, Size screen) {
  if (origin == null || screen.isEmpty) return Alignment.center;
  final c = origin.center;
  return Alignment(((c.dx / screen.width) * 2 - 1).clamp(-1.0, 1.0), ((c.dy / screen.height) * 2 - 1).clamp(-1.0, 1.0));
}

/// 浮层（对话框 / 快速切换器 / 取色器）出现：从原点方向放大（0.8→1）并在前 40% 淡入；
/// 关闭倒放。后面内容可见，只有淡压暗（由 barrierColor 跟同一时钟淡入淡出）。
class OverlayGrow extends StatelessWidget {
  final Animation<double> animation;
  final Rect? origin;
  final double fromScale;
  final Widget child;
  const OverlayGrow({super.key, required this.animation, required this.child, this.origin, this.fromScale = 0.8});

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final screen = MediaQuery.sizeOf(context);
    final align = _alignmentFor(origin, screen);
    final scaleFrom = origin == null ? (fromScale + 1) / 2 : fromScale; // 无原点：0.9→1，居中
    final move = CurvedAnimation(
      parent: animation,
      // 不设 reverseCurve：关闭时沿同一曲线倒放，就是进入的精确倒放（时间上表现为加速离场）
      curve: MotionCurves.emphasizedDecelerate,
    );
    // 卡片只在最初约 50ms 内从透明变实心，之后全程是实心卡片，不会透出下层文字
    final fade = CurvedAnimation(
      parent: animation,
      curve: const Interval(0, 0.2, curve: Curves.easeOut),
    );
    return FadeTransition(
      key: const Key('overlayFade'),
      opacity: fade,
      child: AnimatedBuilder(
        animation: move,
        child: RepaintBoundary(child: child),
        builder: (context, c) =>
            Transform.scale(key: const Key('overlayScale'), scale: scaleFrom + (1 - scaleFrom) * move.value, alignment: align, child: c),
      ),
    );
  }
}

/// 兼容旧名：快速切换器 / 取色器 / Spotlight 弹层。
class MotionFade extends StatelessWidget {
  final Animation<double> animation;
  final Widget child;
  final Rect? origin;
  const MotionFade({super.key, required this.animation, required this.child, this.origin});
  @override
  Widget build(BuildContext context) => OverlayGrow(animation: animation, origin: origin, fromScale: 0.92, child: child);
}

/// 对话框：实心卡片，从触发按钮方向放大淡入，关闭倒放；后面内容可见（淡压暗，无模糊）。
Future<T?> showCardDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  bool useRootNavigator = true,
}) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  final origin = TapOrigin.peek();
  return showGeneralDialog<T>(
    context: context,
    useRootNavigator: useRootNavigator,
    barrierDismissible: barrierDismissible,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: OverlayTokens.scrim(dark),
    transitionDuration: kDialogEnter,
    pageBuilder: (ctx, _, _) {
      final mq = MediaQuery.of(ctx);
      final inset = OverlayTokens.inset(mq.size.width);
      return SafeArea(
        child: Padding(
          padding: EdgeInsets.all(inset),
          child: Builder(builder: builder),
        ),
      );
    },
    transitionBuilder: (ctx, animation, _, child) =>
        OverlayGrow(key: const Key('cardDialogGrow'), animation: animation, origin: origin, child: child),
  );
}

/// 日期 / 时间选择器也走卡片对话框（系统 showDatePicker 是长时间半透明淡入）。
Future<DateTime?> showCardDatePicker({
  required BuildContext context,
  required DateTime initialDate,
  required DateTime firstDate,
  required DateTime lastDate,
}) => showCardDialog<DateTime>(
  context: context,
  builder: (_) => DatePickerDialog(initialDate: initialDate, firstDate: firstDate, lastDate: lastDate),
);

Future<TimeOfDay?> showCardTimePicker({required BuildContext context, required TimeOfDay initialTime}) => showCardDialog<TimeOfDay>(
  context: context,
  builder: (_) => TimePickerDialog(initialTime: initialTime),
);

// ------------------------------------------------------------------ in-place switch

/// 页内内容切换器（宽屏收件箱 ⇄ 页面等）：Material 3 Fade-through。
///
/// 旧视图在前 35% 淡出（加速），新视图在后 65% 淡入并从 0.96 放大到 1（减速）。
/// 两层不透明度区间不重叠，不会叠字；不做模糊（v0.8.3：不用大面积模糊盖内容）。
class MotionSwitch extends StatelessWidget {
  final Widget child;
  final Duration duration;
  const MotionSwitch({super.key, required this.child, this.duration = Motion.medium1});

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    if (reduce) return child;
    return _MotionBusySwitch(
      duration: duration,
      child: AnimatedSwitcher(
        duration: duration,
        reverseDuration: duration,
        switchInCurve: Curves.linear,
        switchOutCurve: Curves.linear,
        layoutBuilder: (currentChild, previousChildren) => Stack(
          fit: StackFit.passthrough,
          alignment: Alignment.topLeft,
          children: [
            for (final p in previousChildren) IgnorePointer(child: p),
            ?currentChild,
          ],
        ),
        transitionBuilder: (child, animation) => _SharedAxis(animation: animation, child: child),
        child: child,
      ),
    );
  }
}

/// 切换期间标记 [MotionBusy]，让模糊层先关掉。
class _MotionBusySwitch extends StatefulWidget {
  final Duration duration;
  final Widget child;
  const _MotionBusySwitch({required this.duration, required this.child});
  @override
  State<_MotionBusySwitch> createState() => _MotionBusySwitchState();
}

class _MotionBusySwitchState extends State<_MotionBusySwitch> {
  Timer? _busy;
  bool _held = false;

  void _arm() {
    if (!_held) {
      MotionBusy.begin();
      _held = true;
    }
    _busy?.cancel();
    _busy = Timer(widget.duration, () {
      _busy = null;
      if (_held) {
        MotionBusy.end();
        _held = false;
      }
    });
  }

  @override
  void didUpdateWidget(covariant _MotionBusySwitch old) {
    super.didUpdateWidget(old);
    if (!identical(old.child, widget.child)) _arm();
  }

  @override
  void dispose() {
    _busy?.cancel();
    if (_held) MotionBusy.end();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// 共享轴（横向轻移 + 交叉淡化）：两层在时间上重叠，任何一帧都不会同时透明（避免闪屏），
/// 空间上错开 12px（避免叠字），不做缩放（避免错位感）。
class _SharedAxis extends StatelessWidget {
  final Animation<double> animation;
  final Widget child;
  const _SharedAxis({required this.animation, required this.child});

  static const _slide = 12.0;
  static final _in = CurveTween(curve: const Interval(0.0, 0.85, curve: MotionCurves.emphasizedDecelerate));
  static final _out = CurveTween(curve: const Interval(0.15, 1.0, curve: MotionCurves.emphasizedAccelerate));

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      child: RepaintBoundary(child: child),
      builder: (context, child) {
        final v = animation.value;
        final leaving = animation.status == AnimationStatus.reverse;
        final t = leaving ? _out.transform(v) : _in.transform(v);
        final opacity = t.clamp(0.0, 1.0);
        final dx = leaving ? -_slide * (1 - t) : _slide * (1 - t);
        return Opacity(
          opacity: opacity,
          child: Transform.translate(offset: Offset(dx, 0), child: child),
        );
      },
    );
  }
}

/// 全局页面路由转场：容器变换（有原点）/ 整页滑入（无原点）。
class OpaqueFadeTransitionsBuilder extends PageTransitionsBuilder {
  const OpaqueFadeTransitionsBuilder();

  @override
  Duration get transitionDuration => kPageEnter;

  @override
  Duration get reverseTransitionDuration => kPageExit;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return _buildPageTransition(context, route, animation, child);
  }
}

/// 独立页面路由（笔记编辑器、页面、文件夹、设置等）：走主题里的 [OpaqueFadeTransitionsBuilder]。
/// [skipTransition] 为真时进入/返回时长为 0，用于侧边栏切换时立刻清掉盖在上面的设置等页面，避免先闪回主页。
class AppPageRoute<T> extends MaterialPageRoute<T> {
  AppPageRoute({
    required super.builder,
    super.settings,
    super.fullscreenDialog,
    Duration? duration,
    Duration? reverse,
    this.instant = false,
  })  : _duration = duration ?? kPageEnter,
        _reverse = reverse ?? kPageExit;

  final Duration _duration;
  final Duration _reverse;
  final bool instant;

  /// 下一次（或当前进行中的）转场跳过动画。在 [popUntil] 之前置位，结束后清掉。
  static bool skipTransition = false;

  bool get _skip => instant || skipTransition;

  @override
  Duration get transitionDuration => _skip ? Duration.zero : _duration;

  @override
  Duration get reverseTransitionDuration => _skip ? Duration.zero : _reverse;

  @override
  void install() {
    super.install();
    animation?.addStatusListener(_onStatus);
  }

  @override
  void dispose() {
    animation?.removeStatusListener(_onStatus);
    super.dispose();
  }

  void _onStatus(AnimationStatus s) {
    switch (s) {
      case AnimationStatus.forward:
      case AnimationStatus.reverse:
        MotionBusy.begin();
      case AnimationStatus.completed:
      case AnimationStatus.dismissed:
        MotionBusy.end();
    }
  }
}

PageRoute<T> fadeRoute<T>(Widget page, {Duration? duration, Duration? reverse, bool instant = false}) =>
    AppPageRoute<T>(builder: (_) => page, duration: duration, reverse: reverse, instant: instant);

/// 立刻把嵌套导航栈弹回到根（无退场动画），避免侧边栏切换时闪出下层页面。
void popToRootInstant(NavigatorState? nav) {
  if (nav == null || !nav.canPop()) return;
  AppPageRoute.skipTransition = true;
  try {
    nav.popUntil((r) => r.isFirst);
  } finally {
    AppPageRoute.skipTransition = false;
  }
}

/// 列表项退出动画：被删除 / 移走的一行先淡出并收起高度，再真正从列表里拿掉（与进入的
/// 淡入 + 上移对称）。用法：每次 build 把当前行交给 [merge]，按返回顺序渲染；
/// 离场行用 [CollapseOut] 包好，动画结束后回调 [onSettled] 触发重建。
class ExitTracker {
  List<String> _prev = const [];
  final Map<String, Widget> _lastWidgets = {};
  final Map<String, Widget> _leaving = {};
  static final Set<String> _skip = {};
  Object? _context;

  /// 这一行已经由自己的手势动画移走（例如左滑删除），不要再播一次退出。
  static void skipNext(String id) => _skip.add(id);

  /// [context] 变化（换筛选、换视图）时不播退出动画，直接切换。
  List<(String, Widget)> merge(List<(String, Widget)> rows, {required Object? context, required VoidCallback onSettled, int maxBatch = 6}) {
    final ids = [for (final r in rows) r.$1];
    final now = ids.toSet();
    if (!identical(context, _context) && context != _context) {
      _leaving.clear();
    } else {
      final removed = [
        for (final id in _prev)
          if (!now.contains(id) && !_leaving.containsKey(id)) id,
      ];
      if (removed.length <= maxBatch) {
        for (final id in removed) {
          if (_skip.remove(id)) continue;
          final w = _lastWidgets[id];
          if (w == null) continue;
          _leaving[id] = CollapseOut(
            key: ValueKey('leaving-$id'),
            onDone: () {
              _leaving.remove(id);
              onSettled();
            },
            child: w,
          );
        }
      }
    }
    // 回来的行（例如撤销删除）立刻取消离场。
    _leaving.removeWhere((id, _) => now.contains(id));
    _context = context;

    final out = <(String, Widget)>[...rows];
    if (_leaving.isNotEmpty) {
      // 离场行插在它原来前一个邻居的后面。
      for (final id in _leaving.keys) {
        final at = _prev.indexOf(id);
        var insert = 0;
        for (var i = at - 1; i >= 0; i--) {
          final j = out.indexWhere((r) => r.$1 == _prev[i]);
          if (j >= 0) {
            insert = j + 1;
            break;
          }
        }
        out.insert(insert.clamp(0, out.length), (id, _leaving[id]!));
      }
    }
    _lastWidgets
      ..clear()
      ..addEntries(rows.map((r) => MapEntry(r.$1, r.$2)));
    _prev = [for (final r in out) r.$1];
    return out;
  }
}

/// 退出：淡出 + 高度收起（M3 emphasized-accelerate，[Motion.medium1]）。
class CollapseOut extends StatefulWidget {
  final Widget child;
  final VoidCallback onDone;
  const CollapseOut({super.key, required this.child, required this.onDone});
  @override
  State<CollapseOut> createState() => _CollapseOutState();
}

class _CollapseOutState extends State<CollapseOut> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: Motion.medium1, value: 1);
  late final Animation<double> _fade = CurvedAnimation(
    parent: _c,
    curve: const Interval(0.4, 1.0, curve: MotionCurves.emphasizedAccelerate),
  );
  late final Animation<double> _size = CurvedAnimation(parent: _c, curve: MotionCurves.emphasized);

  @override
  void initState() {
    super.initState();
    _c.reverse().whenComplete(() {
      if (mounted) widget.onDone();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return const SizedBox.shrink();
    return IgnorePointer(
      child: SizeTransition(
        sizeFactor: _size,
        alignment: Alignment.topCenter,
        child: FadeTransition(opacity: _fade, child: widget.child),
      ),
    );
  }
}
