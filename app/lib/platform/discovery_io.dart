import 'package:multicast_dns/multicast_dns.dart';

import '../sync/url.dart';

class DiscoveredServer {
  DiscoveredServer({required this.name, required this.host, required this.port});
  final String name;
  final String host;
  final int port;

  /// Uses the same address rules as a typed server: IP and `.local` stay http.
  String get url => normalizeServer(host.contains(':') ? '[$host]:$port' : '$host:$port');
}

/// Browse `_syncnotes._tcp`. A failure (no multicast, web, tests) is an empty list.
/// Filling the address does not accept a new TOFU pin.
Future<List<DiscoveredServer>> discoverLanServers({
  Duration timeout = const Duration(seconds: 3),
}) async {
  const service = '_syncnotes._tcp.local';
  final client = MDnsClient();
  final found = <String, DiscoveredServer>{};
  try {
    await client.start();
    await for (final ptr in client
        .lookup<PtrResourceRecord>(ResourceRecordQuery.serverPointer(service))
        .timeout(timeout, onTimeout: (sink) => sink.close())) {
      await for (final srv in client
          .lookup<SrvResourceRecord>(ResourceRecordQuery.service(ptr.domainName))
          .timeout(timeout, onTimeout: (sink) => sink.close())) {
        await for (final ip in client
            .lookup<IPAddressResourceRecord>(ResourceRecordQuery.addressIPv4(srv.target))
            .timeout(timeout, onTimeout: (sink) => sink.close())) {
          final name = ptr.domainName.split('.').first;
          final server = DiscoveredServer(name: name, host: ip.address.address, port: srv.port);
          found[server.url] = server;
        }
      }
    }
  } catch (_) {
    // The platform has no multicast, or nothing answered. Manual address still works.
  } finally {
    client.stop();
  }
  return found.values.toList();
}
