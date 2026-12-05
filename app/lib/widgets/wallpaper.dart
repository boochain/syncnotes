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
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        image: image,
      ),
      child: child,
    );
  }
}
