import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'wallpaper.dart' show WallpaperTone;

DecorationImage? wallpaperImage(String? path) {
  if (path == null || path.isEmpty) return null;
  final file = File(path);
  if (!file.existsSync()) return null;
  return DecorationImage(image: FileImage(file), fit: BoxFit.cover);
}

/// Darkest and brightest area of the image (16x16 averages, about the size of
/// the frost blur), used to pick a tint that keeps text at AA.
Future<WallpaperTone?> loadWallpaperTone(String? path) async {
  if (path == null || path.isEmpty) return null;
  try {
    final file = File(path);
    if (!file.existsSync()) return null;
    final codec = await ui.instantiateImageCodec(await file.readAsBytes(), targetWidth: 16, targetHeight: 16);
    final frame = await codec.getNextFrame();
    final data = await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (data == null) return null;
    var lo = 1.0;
    var hi = 0.0;
    for (var i = 0; i + 3 < data.lengthInBytes; i += 4) {
      final l = Color.fromARGB(255, data.getUint8(i), data.getUint8(i + 1), data.getUint8(i + 2)).computeLuminance();
      if (l < lo) lo = l;
      if (l > hi) hi = l;
    }
    return WallpaperTone(lo, hi);
  } catch (_) {
    return null;
  }
}
