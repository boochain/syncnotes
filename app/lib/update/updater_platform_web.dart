import 'dart:js_interop';

import 'package:http/http.dart' as http;

import '../l10n/strings.dart';
import 'updater_platform_stub.dart';

export 'updater_platform_stub.dart' show PlatformApplyResult;

@JS('navigator.serviceWorker')
external _JSServiceWorkerContainer? get _serviceWorker;

@JS('caches')
external _JSCacheStorage? get _caches;

@JS('location')
external _JSLocation get _location;

extension type _JSServiceWorkerContainer._(JSObject _) implements JSObject {
  external JSPromise<JSArray<_JSServiceWorkerRegistration>> getRegistrations();
}

extension type _JSServiceWorkerRegistration._(JSObject _) implements JSObject {
  external JSPromise<JSBoolean> unregister();
}

extension type _JSCacheStorage._(JSObject _) implements JSObject {
  external JSPromise<JSArray<JSString>> keys();
  external JSPromise<JSBoolean> delete(JSString cacheName);
}

extension type _JSLocation._(JSObject _) implements JSObject {
  external String get href;
  external void replace(String url);
  external void reload();
}

String currentUpdatePlatform() => 'web';

/// Purges browser CacheStorage + active Service Workers, then reloads the page
/// with a cache-busting timestamp so the newest Flutter Wasm bundle runs immediately.
Future<PlatformApplyResult> applyWebHotReload() async {
  try {
    final sw = _serviceWorker;
    if (sw != null) {
      final regs = (await sw.getRegistrations().toDart).toDart;
      for (final reg in regs) {
        await reg.unregister().toDart;
      }
    }
  } catch (_) {}

  try {
    final cs = _caches;
    if (cs != null) {
      final keys = (await cs.keys().toDart).toDart;
      for (final key in keys) {
        await cs.delete(key).toDart;
      }
    }
  } catch (_) {}

  try {
    final href = _location.href;
    if (href.isNotEmpty) {
      final uri = Uri.parse(href);
      final qp = Map<String, String>.from(uri.queryParameters)
        ..['sn_hot'] = DateTime.now().millisecondsSinceEpoch.toString();
      _location.replace(uri.replace(queryParameters: qp).toString());
    } else {
      _location.reload();
    }
  } catch (_) {}

  return PlatformApplyResult(
    ok: true,
    message: tr('正在刷新网页热更新…', 'Reloading web application…'),
  );
}

Future<PlatformApplyResult> downloadAndApplyNativeUpdate({
  required http.Client client,
  required Uri url,
  required String filename,
  String? expectedSha256,
  required void Function(int received, int total) onProgress,
}) => applyWebHotReload();
