import 'package:flutter_test/flutter_test.dart';
import 'package:syncnotes/sync/url.dart';

void main() {
  test('normalizes loopback and LAN IPs to http', () {
    expect(normalizeServer('127.0.0.1:7700'), 'http://127.0.0.1:7700');
    expect(normalizeServer('localhost:7700/'), 'http://localhost:7700');
    expect(normalizeServer('10.0.0.8:7700'), 'http://10.0.0.8:7700');
    expect(normalizeServer('notes.local'), 'http://notes.local');
  });

  test('normalizes public hostnames to https and strips a trailing slash', () {
    expect(normalizeServer('notes.example.com'), 'https://notes.example.com');
    expect(normalizeServer('https://notes.example.com/'), 'https://notes.example.com');
    expect(normalizeServer('http://already.example/path/'), 'http://already.example/path');
  });

  test('builds a websocket URL for /v1/sync', () {
    expect(syncWsUrl('http://127.0.0.1:7700'), 'ws://127.0.0.1:7700/v1/sync');
    expect(syncWsUrl('https://notes.example.com'), 'wss://notes.example.com/v1/sync');
  });
}
