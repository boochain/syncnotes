/// Normalize a user-typed server address into a base URL (no trailing slash).
String normalizeServer(String raw) {
  var s = raw.trim();
  if (s.isEmpty) return s;
  while (s.endsWith('/')) {
    s = s.substring(0, s.length - 1);
  }
  if (s.startsWith('http://') || s.startsWith('https://')) return s;
  final authority = s.split('/').first;
  String host;
  if (authority.startsWith('[')) {
    final close = authority.indexOf(']');
    host = close > 1 ? authority.substring(1, close) : authority;
  } else if (authority.indexOf(':') != authority.lastIndexOf(':')) {
    // Bare IPv6 literal without brackets.
    host = authority;
  } else {
    host = authority.split(':').first;
  }
  final local = host == 'localhost' ||
      host == '::1' ||
      host.endsWith('.local') ||
      _isIp(host);
  return local ? 'http://$s' : 'https://$s';
}

String syncWsUrl(String base) {
  final ws = base.startsWith('https://')
      ? 'wss://${base.substring('https://'.length)}'
      : base.startsWith('http://')
          ? 'ws://${base.substring('http://'.length)}'
          : 'ws://$base';
  return '$ws/v1/sync';
}

bool _isIp(String host) {
  if (host.contains(':')) {
    // Very loose IPv6 check; bracketed forms are handled by the caller.
    return host.split(':').length > 2;
  }
  final parts = host.split('.');
  if (parts.length != 4) return false;
  return parts.every((p) {
    final n = int.tryParse(p);
    return n != null && n >= 0 && n <= 255;
  });
}

String hexEncode(List<int> bytes) {
  const hex = '0123456789abcdef';
  final out = StringBuffer();
  for (final b in bytes) {
    out.write(hex[(b >> 4) & 0x0f]);
    out.write(hex[b & 0x0f]);
  }
  return out.toString();
}
