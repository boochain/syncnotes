import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'tokens.dart';

/// v0.8.3 材质：参照 Apple 系统材质（regular / thick）与 Fluent Acrylic / Mica，取代 v0.8.2 的
/// 「液态玻璃」光泽渐变（被反馈「太塑料」）。
///
/// 组成（从下到上）：
/// 1. 克制的背景模糊（σ 16–24，只在浮动栏 / 侧边栏这类小面积表面上用，列表卡片不模糊）+ 轻微饱和提升（vibrancy）；
/// 2. 色调层：表面色 70%–94% 不透明（保证正文对比度）；
/// 3. 极淡噪点（2% 灰阶，打破色带，和 Acrylic 一样）；
/// 4. 1px 发丝描边 + 顶部 1px 内高光（只在上沿，渐隐，不做大面积光泽渐变）；
/// 5. 外部多层柔和阴影（[materialShadow]）。
///
/// 没有镜面光斑、色散、彩虹边，也没有对角线白色光泽渐变。
class AcrylicStyle {
  final Color tint;
  final double tintOpacity;
  final double blurSigma;
  final bool noise;
  final bool highlight;
  final bool border;
  const AcrylicStyle({
    required this.tint,
    required this.tintOpacity,
    this.blurSigma = 0,
    this.noise = true,
    this.highlight = true,
    this.border = true,
  });
}

/// 外部阴影：近处一层收边 + 远处一层柔和环境阴影（Apple / Fluent shadow8–16 量级）。
List<BoxShadow> materialShadow(bool dark, {double elevation = 1}) {
  final e = elevation.clamp(0.0, 3.0);
  return [
    BoxShadow(color: Color.fromRGBO(0, 0, 0, dark ? 0.28 : 0.05), offset: const Offset(0, 1), blurRadius: 2),
    BoxShadow(
      color: Color.fromRGBO(0, 0, 0, (dark ? 0.26 : 0.06) * e),
      offset: Offset(0, 4 * e),
      blurRadius: 12 * e,
    ),
  ];
}

Color hairlineColor(bool dark) => dark ? const Color(0x24FFFFFF) : const Color(0x14000000);

/// 给背景加一点饱和度（Apple vibrancy），再模糊。
ui.ImageFilter _vibrantBlur(double sigma) {
  const s = 1.35; // 饱和度
  const lr = 0.2126, lg = 0.7152, lb = 0.0722;
  final m = <double>[
    lr * (1 - s) + s, lg * (1 - s), lb * (1 - s), 0, 0, //
    lr * (1 - s), lg * (1 - s) + s, lb * (1 - s), 0, 0, //
    lr * (1 - s), lg * (1 - s), lb * (1 - s) + s, 0, 0, //
    0, 0, 0, 1, 0,
  ];
  return ui.ImageFilter.compose(
    outer: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma, tileMode: TileMode.clamp),
    inner: ColorFilter.matrix(m),
  );
}

class AcrylicSurface extends StatelessWidget {
  final AcrylicStyle style;
  final double radius;
  final Widget child;
  final BoxBorder? customBorder;
  const AcrylicSurface({super.key, required this.style, required this.radius, required this.child, this.customBorder});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final br = radius > 0 ? BorderRadius.circular(radius) : null;
    Widget body = DecoratedBox(
      decoration: BoxDecoration(color: style.tint.withValues(alpha: style.tintOpacity), borderRadius: br),
      child: child,
    );
    if (style.noise) {
      body = CustomPaint(painter: const _NoisePainter(), child: body);
    }
    body = CustomPaint(
      foregroundPainter: _EdgePainter(
        radius: radius,
        dark: dark,
        border: style.border && customBorder == null,
        highlight: style.highlight,
      ),
      child: customBorder == null
          ? body
          : DecoratedBox(decoration: BoxDecoration(border: customBorder, borderRadius: br), child: body),
    );
    if (style.blurSigma > 0) {
      final blurred = body;
      body = ValueListenableBuilder<int>(
        valueListenable: MotionBusy.value,
        child: blurred,
        builder: (context, busy, child) {
          if (busy > 0) return child!;
          return BackdropFilter(filter: _vibrantBlur(style.blurSigma), child: child);
        },
      );
    }
    return radius > 0
        ? ClipRRect(borderRadius: br!, child: body)
        : (style.blurSigma > 0 ? ClipRect(child: body) : body);
  }
}

/// 1px 发丝描边 + 顶部 1px 渐隐内高光。
class _EdgePainter extends CustomPainter {
  final double radius;
  final bool dark;
  final bool border;
  final bool highlight;
  const _EdgePainter({required this.radius, required this.dark, required this.border, required this.highlight});

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    if (border) {
      final rr = RRect.fromRectAndRadius(rect.deflate(0.5), Radius.circular(math.max(0, radius - 0.5)));
      canvas.drawRRect(
        rr,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = hairlineColor(dark),
      );
    }
    if (highlight && radius > 0) {
      final rr = RRect.fromRectAndRadius(rect.deflate(1.5), Radius.circular(math.max(0, radius - 1.5)));
      final h = math.min(size.height, math.max(radius * 2, 24.0));
      canvas.drawRRect(
        rr,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..shader = ui.Gradient.linear(
            Offset.zero,
            Offset(0, h),
            [Colors.white.withValues(alpha: dark ? 0.10 : 0.55), Colors.white.withValues(alpha: 0)],
          ),
      );
    }
  }

  @override
  bool shouldRepaint(_EdgePainter old) =>
      old.radius != radius || old.dark != dark || old.border != border || old.highlight != highlight;
}

/// 2% 灰阶噪点（64×64 平铺），只生成一次。
class _NoisePainter extends CustomPainter {
  const _NoisePainter();
  static ui.Image? _image;
  static bool _requested = false;

  static void _ensure() {
    if (_requested) return;
    _requested = true;
    const n = 64;
    final rnd = math.Random(7);
    final px = Uint8List(n * n * 4);
    for (var i = 0; i < n * n; i++) {
      final v = rnd.nextInt(256);
      px[i * 4] = v;
      px[i * 4 + 1] = v;
      px[i * 4 + 2] = v;
      px[i * 4 + 3] = 5; // ≈2%
    }
    ui.decodeImageFromPixels(px, n, n, ui.PixelFormat.rgba8888, (img) => _image = img);
  }

  @override
  void paint(Canvas canvas, Size size) {
    _ensure();
    final img = _image;
    if (img == null || size.isEmpty) return;
    canvas.drawRect(
      Offset.zero & size,
      Paint()..shader = ImageShader(img, TileMode.repeated, TileMode.repeated, Matrix4.identity().storage),
    );
  }

  @override
  bool shouldRepaint(_NoisePainter old) => _image != null && old != this;
}
