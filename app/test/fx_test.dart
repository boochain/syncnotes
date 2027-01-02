import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:syncnotes/calendar/fx.dart';

void main() {
  test('a live table without TWD still converts TWD from the rough rates', () async {
    final client = MockClient((_) async => http.Response(
          '{"base":"CNY","date":"2026-12-04","rates":{"USD":0.15,"EUR":0.13}}',
          200,
        ));
    final fx = await fetchFx(client: client);
    expect(fx.live, isTrue);
    expect(fx.rates['USD'], 0.15, reason: 'live quotes win over the rough table');
    expect(sumInCurrency({'CNY': 100, 'TWD': 440}, fx, 'CNY'), closeTo(200, 1e-6));
  });

  test('gaps are filled relative to a non-CNY base', () {
    final fx = withFallbackGaps(FxTable(base: 'USD', rates: const {'EUR': 0.9}, asOf: DateTime.utc(2026)));
    expect(fx.convert(1, 'USD', 'CNY'), closeTo(1 / 0.14, 1e-6));
    expect(fx.rates['EUR'], 0.9);
  });

  test('network failure and bad status use the rough table', () async {
    final down = await fetchFx(client: MockClient((_) async => throw Exception('offline')));
    expect(down.live, isFalse);
    final bad = await fetchFx(client: MockClient((_) async => http.Response('x', 503)));
    expect(bad.live, isFalse);
  });
}
