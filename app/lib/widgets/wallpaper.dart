import 'package:flutter/widgets.dart';

import 'wallpaper_stub.dart' if (dart.library.io) 'wallpaper_io.dart' as impl;

/// Image behind the shell. Frost, when it is allowed, blurs this image.
/// This widget itself never installs a backdrop filter.
class WallpaperLayer extends StatelessWidget {
  const WallpaperLayer({super.key, required this.path, required this.color, required this.child});

  final String? path;
  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final image = impl.wallpaperImage(path);
    return WallpaperScope(
      active: image != null,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: color,
          image: image,
        ),
        child: child,
      ),
    );
  }
}

/// Tells panes below a [WallpaperLayer] that an image shows through, so they
/// switch from an opaque fill to a frosted (or, on Windows, matte) tint.
class WallpaperScope extends InheritedWidget {
  const WallpaperScope({super.key, required this.active, required super.child});

  final bool active;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<WallpaperScope>()?.active ?? false;

  @override
  bool updateShouldNotify(WallpaperScope oldWidget) => oldWidget.active != active;
}
