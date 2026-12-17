import 'package:flutter_test/flutter_test.dart';
import 'package:syncnotes/sync/backup.dart';
import 'package:syncnotes/sync/models.dart';

Item itemOf(
  String id, {
  Lifecycle life = Lifecycle.active,
  int revision = 1,
  String title = 't',
  bool pending = false,
}) {
  return Item(
    id: id,
    type: 'note',
    revision: revision,
    lifecycle: life,
    payload: {'title': title},
    updatedAt: revision * 1000,
    pending: pending,
  );
}

void main() {
  test('syncnotes-backup-9 zip round-trips items, trash and the outbox', () {
    final pack = BackupPack.build(
      items: [
        itemOf('a', title: 'keep'),
        itemOf('b', life: Lifecycle.trashed, title: 'gone'),
      ],
      outbox: [
        Change(id: 'a', type: 'note', baseRevision: 1, clientMutationId: 'm1', payload: {'title': 'keep'}),
      ],
      userId: 'u1',
      username: 'ada',
      source: 'test',
      now: 100,
    );
    final again = decodeBackupZip(encodeBackupZip(pack));
    expect(again.manifest.format, backupFormat);
    expect(again.manifest.username, 'ada');
    expect(again.items.map((i) => i.id), ['a', 'b']);
    expect(again.items[1].lifecycle, Lifecycle.trashed);
    expect(again.outbox, hasLength(1));
    expect(again.outbox.first.clientMutationId, 'm1');
  });

  test('backup zip round-trips attachment bytes under files/{blob_id}', () {
    final pack = BackupPack.build(
      items: [
        Item(
          id: 'file-1',
          type: 'file',
          revision: 1,
          payload: {'filename': 'a.txt', 'blob_id': 'blob-1', 'size': 5},
        ),
      ],
      source: 'test',
      files: {'blob-1': [104, 101, 108, 108, 111]},
    );
    final again = decodeBackupZip(encodeBackupZip(pack));
    expect(again.files['blob-1'], [104, 101, 108, 108, 111]);
    expect(again.items.single.payload['blob_id'], 'blob-1');
  });

  test('decode rejects a foreign or invalid archive', () {
    expect(() => decodeBackupZip([1, 2, 3, 4]), throwsA(isA<BackupException>()));
    final bad = BackupPack(
      manifest: BackupManifest(
        format: 'syncnotes-backup-v1',
        formatVersion: 1,
        protocol: 'syncnotes-9',
        exportedAt: 1,
      ),
      items: const [],
    );
    expect(() => decodeBackupZip(encodeBackupZip(bad)), throwsA(isA<BackupException>()));
  });

  test('overlay keeps pending local items and the remaining outbox', () {
    final server = BackupPack.build(
      items: [itemOf('a', revision: 2, title: 'server')],
      source: 'server',
      now: 1,
    );
    final overlaid = overlayLocal(
      server: server,
      localItems: [
        itemOf('a', revision: 1, title: 'stale'),
        itemOf('b', title: 'pending', pending: true),
      ],
      outbox: [
        Change(id: 'b', type: 'note', baseRevision: 0, clientMutationId: 'm2', payload: {'title': 'pending'}),
      ],
    );
    expect(overlaid.items.firstWhere((i) => i.id == 'a').title, 'server');
    expect(overlaid.items.firstWhere((i) => i.id == 'b').title, 'pending');
    expect(overlaid.outbox, hasLength(1));
    expect(overlaid.manifest.source, 'client');
  });

  test('selectTrashItems filters and sorts by recency', () {
    final items = [
      itemOf('old', life: Lifecycle.trashed, revision: 1, title: '旧笔记'),
      itemOf('new', life: Lifecycle.trashed, revision: 5, title: '新消息'),
      itemOf('live', life: Lifecycle.active, revision: 9, title: '还在'),
      itemOf('dead', life: Lifecycle.purged, revision: 8, title: '墓碑'),
    ];
    final all = selectTrashItems(items: items);
    expect(all.map((i) => i.id), ['new', 'old']);
    final q = selectTrashItems(items: items, query: '消息');
    expect(q.map((i) => i.id), ['new']);
  });
}
