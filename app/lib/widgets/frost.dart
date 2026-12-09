import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../theme/colors.dart';
import 'frost_env.dart';

/// Whether a frosted surface may run a [BackdropFilter].
///
/// Web never blurs (the page stays on a plain tint so Wasm can hold 60fps).
/// Windows never blurs either: a backdrop sample there is the 0.8 snow-screen
/// path (see the comment on [FrostSurface]). Blur is also off while a
/// transition asks for it, when the user reduces motion, or when
/// `SYNCNOTES_GLASS=0`.
bool frostUsesBlur({
  required bool enableBlur,
  required bool reduceMotion,
  required bool envDisabled,
  required bool web,
  required bool windows,
  required double sigma,
}) {
  return enableBlur && !reduceMotion && !envDisabled && !web && !windows && sigma > 0;
}

/// Ordinary frosted glass: a gaussian blur plus a matte tint.
///
/// This is not liquid glass. Do not add a color-matrix compose, a noise
/// shader, a specular highlight, refraction, or a fluid backdrop. v0.8.5 did
/// all of those in `AcrylicSurface`, and on Windows the composed backdrop
/// filter spread uninitialized GPU memory into a full-window TV-static
/// ("雪花屏"). A plain [ImageFilter.blur] is the same class of bug on the
/// Windows renderer, so this widget never installs a [BackdropFilter] there.
/// The bar is an opaque matte instead. The Win32 window also paints a solid
/// brush and refuses DWM acrylic/mica, so a missed frame cannot show snow.
///
/// Use sparingly: sidebar or a top bar only. Full-screen pages stay opaque.
/// Pause blur during motion with [enableBlur] = false. `SYNCNOTES_GLASS=0`
/// and reduce-motion skip blur on every platform. Flutter web never blurs.
class FrostSurface extends StatelessWidget {
  const FrostSurface({
    super.key,
    required this.child,
    this.enableBlur = true,
    this.sigma = 16,
    this.tint,
    this.borderRadius,
  });

  final Widget child;
  final bool enableBlur;
  final double sigma;
  final Color? tint;
  final BorderRadius? borderRadius;

  static bool get envDisabled {
    const compiled = String.fromEnvironment('SYNCNOTES_GLASS', defaultValue: '');
    if (compiled == '0') return true;
    return glassDisabledByEnvironment();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final reduce = MediaQuery.disableAnimationsOf(context);
    final windows = !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
    final useBlur = frostUsesBlur(
      enableBlur: enableBlur,
      reduceMotion: reduce,
      envDisabled: envDisabled,
      web: kIsWeb,
      windows: windows,
      sigma: sigma,
    );
    // A failed backdrop sample must not leave a translucent hole. Blur, when
    // it is allowed, stays matte (92%) so body text keeps its contrast.
    // Without a blur there is nothing to soften the image, so the tint goes
    // matte (>= 90%) and text keeps its contrast.
    var tint = this.tint ?? colors.sidebar.withValues(alpha: useBlur ? 0.92 : 1);
    if (!useBlur && tint.a < 0.9) tint = tint.withValues(alpha: 0.9);
    final decoration = BoxDecoration(color: tint, borderRadius: borderRadius);
    final body = DecoratedBox(decoration: decoration, child: child);
    if (!useBlur) {
      return borderRadius == null ? body : ClipRRect(borderRadius: borderRadius!, child: body);
    }
    final filtered = BackdropFilter(
      filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
      child: body,
    );
    return borderRadius == null ? filtered : ClipRRect(borderRadius: borderRadius!, child: filtered);
  }
}
