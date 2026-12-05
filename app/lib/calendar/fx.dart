import 'dart:convert';

import 'package:http/http.dart' as http;

/// Units of [code] per 1 unit of [base]. Offline fallback rates are approximate.
class FxTable {
  const FxTable({
    required this.base,
    required this.rates,
    required this.asOf,
    this.live = false,
  });

  final String base;
  final Map<String, double> rates;
  final DateTime asOf;
  final bool live;

  double? convert(double amount, String from, String to) {
    final src = from.toUpperCase();
    final dst = to.toUpperCase();
    if (src == dst) return amount;
    final fromRate = src == base ? 1.0 : rates[src];
    final toRate = dst == base ? 1.0 : rates[dst];
    if (fromRate == null || toRate == null || fromRate == 0) return null;
    return amount / fromRate * toRate;
  }
}

/// Rough rates so a summary still converts when the network is down.
/// Not a market quote.
FxTable fallbackFx({DateTime? asOf}) => FxTable(
      base: 'CNY',
      asOf: asOf ?? DateTime.utc(2026, 1, 1),
      rates: const {
        'USD': 0.14,
        'EUR': 0.13,
        'GBP': 0.11,
        'JPY': 21.0,
        'HKD': 1.09,
        'TWD': 4.4,
      },
    );

FxTable? parseFrankfurter(String body) {
  final Object? decoded;
  try {
    decoded = jsonDecode(body);
  } catch (_) {
    return null;
  }
  if (decoded is! Map) return null;
  final base = (decoded['base'] ?? '').toString().toUpperCase();
  final ratesRaw = decoded['rates'];
  if (base.isEmpty || ratesRaw is! Map) return null;
  final rates = <String, double>{};
  for (final entry in ratesRaw.entries) {
    final value = entry.value;
    if (value is num) rates[entry.key.toString().toUpperCase()] = value.toDouble();
  }
  final date = DateTime.tryParse((decoded['date'] ?? '').toString()) ?? DateTime.now().toUtc();
  return FxTable(base: base, rates: rates, asOf: date, live: true);
}

/// ECB rates via Frankfurter. Falls back to [fallbackFx] on any failure.
Future<FxTable> fetchFx({http.Client? client, String base = 'CNY'}) async {
  final httpClient = client ?? http.Client();
  final owns = client == null;
  try {
    final res = await httpClient
        .get(Uri.parse('https://api.frankfurter.app/latest?from=$base'))
        .timeout(const Duration(seconds: 8));
    if (res.statusCode != 200) return fallbackFx();
    return parseFrankfurter(res.body) ?? fallbackFx();
  } catch (_) {
    return fallbackFx();
  } finally {
    if (owns) httpClient.close();
  }
}

/// Sum mixed-currency amounts into [target]. Null when a currency is unknown.
double? sumInCurrency(Map<String, double> byCurrency, FxTable fx, String target) {
  var total = 0.0;
  for (final entry in byCurrency.entries) {
    final converted = fx.convert(entry.value, entry.key, target);
    if (converted == null) return null;
    total += converted;
  }
  return total;
}
