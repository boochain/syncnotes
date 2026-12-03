import 'dart:io' show Platform;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../theme/colors.dart';

/// Frosted-glass surface (普通毛玻璃). Not liquid glass.
///
/// Use sparingly: a light tinted blur is allowed on the sidebar or a top bar.
/// Full-screen pages must be opaque. Pause this during motion by passing
/// [enableBlur] = false. Set SYNCNOTES_GLASS=0, or reduce-motion, to skip blur.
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
    if (kIsWeb) return false;
    try {
      return Platform.environment['SYNCNOTES_GLASS'] == '0';
    } catch (_) {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final reduce = MediaQuery.disableAnimationsOf(context);
    final tint = this.tint ?? colors.sidebar.withValues(alpha: 0.88);
    final useBlur = enableBlur && !reduce && !envDisabled && sigma > 0;
    final decoration = BoxDecoration(color: tint, borderRadius: borderRadius);
    final body = DecoratedBox(decoration: decoration, child: child);
    if (!useBlur) {
      return borderRadius == null ? body : ClipRRect(borderRadius: borderRadius!, child: body);
    }
    final filtered = BackdropFilter(
      filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
      child: body,
    );
    return borderRadius == null
        ? filtered
        : ClipRRect(borderRadius: borderRadius!, child: filtered);
  }
}
