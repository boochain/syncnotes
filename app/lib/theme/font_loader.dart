import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../platform/support.dart';
import 'typography.dart';

/// On-demand CJK font loader.
///
/// Bundled CJK TTF files live under `assets/fonts/` instead of `pubspec.yaml`'s
/// `fonts:` block so Flutter Web does not block first paint on downloading all
/// ~22 MB of unused weights and secondary font families. At startup we load
/// only the active preset's Regular weight (keeping CJK crisp from frame 1
/// with zero tofu boxes), then load Medium/SemiBold in the background and fetch
/// WenKai only when the user selects it.
abstract final class AppFonts {
  static final Set<String> _loadedAssets = <String>{};
  static final Map<String, Future<void>> _inflight = <String, Future<void>>{};

  static const _notoRegular = 'assets/fonts/NotoSansSC-Regular.ttf';
  static const _notoExtra = <String>[
    'assets/fonts/NotoSansSC-Medium.ttf',
    'assets/fonts/NotoSansSC-SemiBold.ttf',
  ];
  static const _wenkaiRegular = 'assets/fonts/SyncNotesWenKai-Regular.ttf';
  static const _wenkaiExtra = <String>[
    'assets/fonts/SyncNotesWenKai-Medium.ttf',
  ];

  /// Loads the minimal primary Regular weight required before frame 1.
  static Future<void> ensurePrimaryLoaded(AppFontPreset preset) async {
    if (inFlutterTest) return;
    switch (preset) {
      case AppFontPreset.noto:
        await _loadAssets(FontTokens.bundled, const [_notoRegular]);
      case AppFontPreset.wenkai:
        await _loadAssets(FontTokens.wenkai, const [_wenkaiRegular]);
      case AppFontPreset.system:
        // On Flutter Web (Skwasm/CanvasKit), canvas rendering cannot read local
        // OS CJK fonts directly, so keep Noto Sans SC Regular ready as fallback.
        if (kIsWeb) {
          await _loadAssets(FontTokens.bundled, const [_notoRegular]);
        }
    }
  }

  /// Loads secondary weights (Medium / SemiBold) asynchronously after frame 1.
  static Future<void> loadSecondaryWeights(AppFontPreset preset) async {
    if (inFlutterTest) return;
    switch (preset) {
      case AppFontPreset.noto:
        await _loadAssets(FontTokens.bundled, _notoExtra);
      case AppFontPreset.wenkai:
        await _loadAssets(FontTokens.wenkai, _wenkaiExtra);
      case AppFontPreset.system:
        if (kIsWeb) {
          await _loadAssets(FontTokens.bundled, _notoExtra);
        }
    }
  }

  /// Loads both primary and secondary weights (used when switching font live).
  static Future<void> ensureFullLoaded(AppFontPreset preset) async {
    await ensurePrimaryLoaded(preset);
    await loadSecondaryWeights(preset);
  }

  static Future<void> _loadAssets(String family, List<String> assets) async {
    final pending = <String>[];
    for (final path in assets) {
      if (!_loadedAssets.contains(path)) pending.add(path);
    }
    if (pending.isEmpty) return;

    final key = '$family:${pending.join(",")}';
    final existing = _inflight[key];
    if (existing != null) return existing;

    final future = () async {
      try {
        final loader = FontLoader(family);
        for (final path in pending) {
          loader.addFont(rootBundle.load(path));
        }
        await loader.load();
        _loadedAssets.addAll(pending);
      } catch (e) {
        debugPrint('AppFonts: failed to load $family ($pending): $e');
      } finally {
        _inflight.remove(key);
      }
    }();
    _inflight[key] = future;
    return future;
  }
}
