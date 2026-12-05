import 'dart:io';

import 'package:flutter/widgets.dart';

DecorationImage? wallpaperImage(String? path) {
  if (path == null || path.isEmpty) return null;
  final file = File(path);
  if (!file.existsSync()) return null;
  return DecorationImage(image: FileImage(file), fit: BoxFit.cover);
}
