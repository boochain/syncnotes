import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncnotes/sync/local_store.dart';
import 'package:syncnotes/sync/models.dart';
import 'package:syncnotes/sync/session.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('session survives a reload so refresh can keep the user signed in', () async {
    final prefs = await SharedPreferences.getInstance();
    final store = SessionStore(prefs);
    final session = Session(
      serverUrl: 'http://127.0.0.1:7700',
      userId: 'u1',
      username: 'alice',
      accessToken: 'access',
      accessExpiresAt: 1,
      refreshToken: 'refresh-token',
      deviceId: store.deviceId(),
      deviceName: 'Test',
      transportPin: 'abc',
      cursor: 'r:3',
    );
    await store.save(session);

    final reloaded = SessionStore(prefs).load();
    expect(reloaded, isNotNull);
    expect(reloaded!.username, 'alice');
    expect(reloaded.refreshToken, 'refresh-token');
    expect(reloaded.transportPin, 'abc');
    expect(reloaded.cursor, 'r:3');
    expect(reloaded.accessValid, isFalse);
    expect(store.deviceId(), session.deviceId);
  });

  test('local store keeps the offline queue and item cache', () async {
    final prefs = await SharedPreferences.getInstance();
    final store = LocalStore(prefs, namespace: 'test-user');
    final item = Item(
      id: 'i1',
      type: 'message',
      revision: 0,
      payload: {'text': '排队中'},
      pending: true,
    );
    final change = Change(
      id: 'i1',
      type: 'message',
      baseRevision: 0,
      clientMutationId: 'm1',
      payload: {'text': '排队中'},
    );
    await store.save(items: {'i1': item}, outbox: [change], cursor: 'r:0');

    final loaded = LocalStore(prefs, namespace: 'test-user');
    expect(loaded.loadItems()['i1']?.title, '排队中');
    expect(loaded.loadOutbox(), hasLength(1));
    expect(loaded.loadOutbox().first.clientMutationId, 'm1');
    expect(loaded.loadCursor(), 'r:0');
  });
}
