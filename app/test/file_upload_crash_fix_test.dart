import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncnotes/platform/file_pick.dart';
import 'package:syncnotes/sync/controller.dart';
import 'package:syncnotes/sync/disk_blob_store.dart';

void main() {
  group('P0 file upload / picker crash fixes', () {
    test('buildPlatformSafeTypeGroup never produces Windows-invalid mime-only group', () {
      final withExt = buildPlatformSafeTypeGroup(
        label: 'All files',
        mimeTypes: const ['application/pdf'],
        suggestedFileName: 'report.PDF',
      );
      expect(withExt.extensions, contains('pdf'));

      final noExt = buildPlatformSafeTypeGroup(
        label: 'All files',
        mimeTypes: const ['application/octet-stream'],
        suggestedFileName: 'README',
      );
      if (Platform.isWindows) {
        // file_selector_windows throws ArgumentError if !allowsAny && extensions empty.
        expect(noExt.allowsAny || (noExt.extensions?.isNotEmpty ?? false), isTrue);
      }
    });

    test('DiskBlobStore.stage(moveSource: true) moves file atomically and removes source', () async {
      final tmp = Directory.systemTemp.createTempSync('sn-move-stage-');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final blobs = Directory('${tmp.path}${Platform.pathSeparator}blobs');
      final store = DiskBlobStore(blobs);
      final src = File('${tmp.path}${Platform.pathSeparator}picked.bin');
      final payload = Uint8List.fromList(List<int>.generate(4096, (i) => i & 0xFF));
      await src.writeAsBytes(payload, flush: true);

      final staged = await store.stage(id: 'blob-move-1', path: src.path, moveSource: true);
      expect(staged, payload.length);
      expect(await src.exists(), isFalse);
      expect(store.hasComplete('blob-move-1', payload.length), isTrue);
      expect(await store.readRange('blob-move-1', 0, payload.length), payload);
    });

    test('pickAndUploadFiles catches native picker errors without crashing', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final sync = SyncController(prefs: prefs);
      addTearDown(() {
        FileUploadPickHook.debugPick = null;
        sync.dispose();
      });

      FileUploadPickHook.debugPick = () async {
        throw FilePickException('模拟器文件选择器不可用');
      };

      final msg = await sync.pickAndUploadFiles();
      expect(msg, isNotNull);
      expect(msg, contains('模拟器文件选择器不可用'));
    });

    test('ingestPickedFile stages file and cleans up temporary copy', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final sync = SyncController(prefs: prefs);
      final tmp = Directory.systemTemp.createTempSync('sn-picked-clean-');
      addTearDown(() {
        sync.dispose();
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      });

      final bucket = Directory('${tmp.path}${Platform.pathSeparator}bucket')..createSync();
      final tempCopy = File('${bucket.path}${Platform.pathSeparator}photo.png');
      final bytes = Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10, 1, 2, 3, 4]);
      await tempCopy.writeAsBytes(bytes, flush: true);

      final picked = PickedFile(
        name: 'photo.png',
        path: tempCopy.path,
        size: bytes.length,
        mime: 'image/png',
        temporaryCopy: true,
      );

      final job = await sync.ingestPickedFile(picked);
      expect(job.total, bytes.length);
      expect(job.name, 'photo.png');
      expect(await tempCopy.exists(), isFalse);
      expect(sync.transfers.jobs.any((j) => j.id == job.id), isTrue);
    });

    test('Android MainActivity uses safe single-shot background streaming picker', () {
      final kt = File('android/app/src/main/kotlin/com/frec86/syncnotes/MainActivity.kt').readAsStringSync();
      expect(kt, contains('"syncnotes/picker"'));
      expect(kt, contains('AtomicBoolean(false)'));
      expect(kt, contains('ByteArray(64 * 1024)'));
      expect(kt, contains('if (clip != null && clip.itemCount > 0)'));
      expect(kt, contains('cursor.getLong(sizeIdx)'));
    });
  });
}
