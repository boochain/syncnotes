import 'package:flutter_test/flutter_test.dart';
import 'package:syncnotes/platform/discovery.dart';
import 'package:syncnotes/sync/transfers.dart';

void main() {
  test('two uploads and three downloads run concurrently, the rest stay queued', () {
    final queue = TransferQueue();
    for (var i = 0; i < 4; i++) {
      queue.add(TransferJob(
        id: 'up$i',
        direction: TransferDirection.upload,
        name: 'u$i',
        blobId: 'b$i',
        total: 10,
      ));
    }
    for (var i = 0; i < 4; i++) {
      queue.add(TransferJob(
        id: 'down$i',
        direction: TransferDirection.download,
        name: 'd$i',
        blobId: 'd$i',
        total: 10,
      ));
    }
    final first = queue.claim();
    expect(first.where((j) => j.direction == TransferDirection.upload), hasLength(2));
    expect(first.where((j) => j.direction == TransferDirection.download), hasLength(3));
    expect(queue.jobs.where((j) => j.phase == TransferPhase.queued), hasLength(3));

    queue.succeed(first.firstWhere((j) => j.direction == TransferDirection.upload));
    final next = queue.claim();
    expect(next, hasLength(1));
    expect(next.single.direction, TransferDirection.upload);
  });

  test('progress reports a byte rate', () {
    final queue = TransferQueue();
    final job = queue.add(TransferJob(
      id: 'up',
      direction: TransferDirection.upload,
      name: 'a.txt',
      blobId: 'blob',
      total: 1000,
    ));
    queue.claim();
    final start = DateTime.utc(2026, 12, 5, 9);
    job.note(0, start);
    job.note(500, start.add(const Duration(seconds: 1)));
    expect(job.done, 500);
    expect(job.bytesPerSecond, closeTo(500, 0.01));
    expect(formatRate(job.bytesPerSecond), '500 B/s');
    expect(job.fraction, closeTo(0.5, 0.001));
  });

  test('a failed transfer can be queued again without resetting progress', () {
    final queue = TransferQueue();
    final job = queue.add(TransferJob(
      id: 'up',
      direction: TransferDirection.upload,
      name: 'a.txt',
      blobId: 'blob',
      total: 100,
    ));
    queue.claim();
    job.note(40, DateTime.utc(2026));
    queue.fail(job, '网络中断');
    expect(queue.claim(), isEmpty);
    expect(queue.retry('up'), isTrue);
    expect(job.done, 40);
    expect(queue.claim().single.phase, TransferPhase.active);
  });

  test('discovered addresses use the same http rule as a typed IP', () {
    final server = DiscoveredServer(name: 'SyncNotes', host: '192.168.1.20', port: 7700);
    expect(server.url, 'http://192.168.1.20:7700');
  });
}
