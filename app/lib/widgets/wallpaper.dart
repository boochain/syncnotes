import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'wallpaper_stub.dart' if (dart.library.io) 'wallpaper_io.dart' as impl;

/// Darkest and brightest relative luminance of a wallpaper (WCAG, 0..1).
class WallpaperTone {
  const WallpaperTone(this.min, this.max);
  final double min;
  final double max;

  /// Filled by [WallpaperLayer]; tests can seed it to avoid async decoding.
  static final Map<String, WallpaperTone> cache = {};
}

double _contrast(double a, double b) {
  final hi = a > b ? a : b;
  final lo = a > b ? b : a;
  return (hi + 0.05) / (lo + 0.05);
}

Color _grayOf(double luminance) {
  final c = luminance <= 0.0031308 ? 12.92 * luminance : 1.055 * math.pow(luminance, 1 / 2.4) - 0.055;
  final v = (c.clamp(0.0, 1.0) * 255).round();
  return Color.fromARGB(255, v, v, v);
}

/// Smallest tint opacity that keeps [text] at [target]:1 on [tint] laid over
/// the worst part of the wallpaper. Without a measured [tone] the answer is a
/// conservative fixed value. Frosted panes and the base wash use this so the
/// wallpaper shows through as much as AA allows and no more.
double frostAlphaFor({
  required Color tint,
  required Color text,
  required bool dark,
  WallpaperTone? tone,
  double floor = 0.42,
  double cap = 0.94,
  double target = 4.6,
}) {
  if (tone == null) return 0.88;
  // Dark text suffers over dark wallpaper, light text over bright wallpaper.
  final worst = _grayOf(dark ? tone.max : tone.min);
  final textLum = text.computeLuminance();
  for (var a = floor; a <= cap + 1e-9; a += 0.01) {
    final bg = Color.alphaBlend(tint.withValues(alpha: a), worst);
    if (_contrast(bg.computeLuminance(), textLum) >= target) return a;
  }
  return cap;
}

/// Image behind the shell. Frost, when it is allowed, blurs this image.
/// This widget itself never installs a backdrop filter.
class WallpaperLayer extends StatefulWidget {
  const WallpaperLayer({super.key, required this.path, required this.color, required this.child});

  final String? path;
  final Color color;
  final Widget child;

  @override
  State<WallpaperLayer> createState() => _WallpaperLayerState();
}

class _WallpaperLayerState extends State<WallpaperLayer> {
  WallpaperTone? _tone;

  @override
  void initState() {
    super.initState();
    _measure();
  }

  @override
  void didUpdateWidget(WallpaperLayer old) {
    super.didUpdateWidget(old);
    if (old.path != widget.path) _measure();
  }

  void _measure() {
    final path = widget.path;
    _tone = path == null ? null : WallpaperTone.cache[path];
    if (path == null || _tone != null) return;
    impl.loadWallpaperTone(path).then((tone) {
      if (tone == null) return;
      WallpaperTone.cache[path] = tone;
      if (mounted && widget.path == path) setState(() => _tone = tone);
    });
  }

  @override
  Widget build(BuildContext context) {
    final image = impl.wallpaperImage(widget.path);
    return WallpaperScope(
      active: image != null,
      tone: _tone,
      child: DecoratedBox(
        decoration: BoxDecoration(color: widget.color, image: image),
        child: widget.child,
      ),
    );
  }
}

/// Tells panes below a [WallpaperLayer] that an image shows through, so they
/// switch from an opaque fill to a frosted (or, on Windows, matte) tint.
class WallpaperScope extends InheritedWidget {
  const WallpaperScope({super.key, required this.active, this.tone, required super.child});

  final bool active;
  final WallpaperTone? tone;

  static bool of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<WallpaperScope>()?.active ?? false;

  static WallpaperTone? toneOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<WallpaperScope>()?.tone;

  @override
  bool updateShouldNotify(WallpaperScope oldWidget) => oldWidget.active != active || oldWidget.tone != tone;
}
