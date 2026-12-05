import '../sync/url.dart';

class DiscoveredServer {
  DiscoveredServer({required this.name, required this.host, required this.port});
  final String name;
  final String host;
  final int port;

  /// Uses the same address rules as a typed server: IP and `.local` stay http.
  String get url => normalizeServer(host.contains(':') ? '[$host]:$port' : '$host:$port');
}

Future<List<DiscoveredServer>> discoverLanServers({
  Duration timeout = const Duration(seconds: 3),
}) async {
  return const [];
}
