import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart' show SecretKey;

import 'transport.dart';

/// Chunk size agreed with the server (`docs/v0.9-protocol.md` §4).
const int blobChunkSize = 4 * 1024 * 1024;

/// About 4 GB. The server rejects anything larger.
const int maxFileBytes = 4 * 1024 * 1024 * 1024;

class BlobException implements Exception {
  BlobException(this.status, this.message, {this.sessionId});
  final int status;
  final String message;
  final String? sessionId;
  @override
  String toString() => message.isEmpty ? '文件传输失败 ($status)' : message;
}

class BlobDownload {
  BlobDownload({required this.bytes, required this.total, required this.start, required this.end});
  final List<int> bytes;
  final int total;
  final int start;
  final int end;
}

/// Sealed `/v1/blobs` client. File bytes never go through `/v1/call` or the WebSocket.
class BlobApi {
  BlobApi(this.transport);
  final Transport transport;

  static const _metaTimeout = Duration(seconds: 30);
  static const _chunkTimeout = Duration(seconds: 120);

  Future<Map<String, dynamic>> create({
    required String access,
    required String id,
    required int size,
    required String filename,
    String? contentType,
  }) async {
    final plain = utf8.encode(jsonEncode({
      'authorization': 'Bearer $access',
      'size': size,
      'filename': filename,
      'content_type': contentType ?? 'application/octet-stream',
      'id': id,
    }));
    return _json('POST', '/v1/blobs', plain, sendTimeout: _metaTimeout);
  }

  Future<void> putChunk({
    required String access,
    required String id,
    required int index,
    required List<int> bytes,
  }) async {
    final path = '/v1/blobs/$id/chunks/$index';
    await _json('PUT', path, chunkPlaintext(access, bytes), sendTimeout: _chunkTimeout);
  }

  Future<Map<String, dynamic>> complete({
    required String access,
    required String id,
  }) async {
    final path = '/v1/blobs/$id/complete';
    final plain = utf8.encode(jsonEncode({'authorization': 'Bearer $access'}));
    return _json('POST', path, plain, sendTimeout: _chunkTimeout, receiveTimeout: _chunkTimeout);
  }

  Future<BlobDownload> download({
    required String access,
    required String id,
    int? start,
    int? endInclusive,
    void Function(int receivedBytes, int? totalBytes)? onReceiveProgress,
    bool Function()? isCancelled,
  }) async {
    final path = '/v1/blobs/$id';
    final headers = <String, String>{};
    if (start != null) {
      final end = endInclusive == null ? '' : '$endInclusive';
      headers['Range'] = 'bytes=$start-$end';
    }
    final plain = utf8.encode(jsonEncode({'authorization': 'Bearer $access'}));
    final res = await transport.exchange(
      method: 'GET',
      path: path,
      plaintext: plain,
      headers: headers,
      sendTimeout: _metaTimeout,
      receiveTimeout: _chunkTimeout,
      onReceiveProgress: onReceiveProgress,
      isCancelled: isCancelled,
    );
    if (res.status >= 400) {
      throw BlobException(res.status, _errorText(res.body), sessionId: res.sessionId);
    }
    final total = int.tryParse(res.headers['x-syncnotes-total'] ?? '');
    if (total == null || total < 0) {
      throw BlobException(res.status, '服务器响应缺少有效文件长度头（可能被代理拦截）');
    }
    if (total == 0) {
      return BlobDownload(bytes: const [], total: 0, start: 0, end: 0);
    }
    final rangeStart = int.tryParse(res.headers['x-syncnotes-start'] ?? '');
    final rangeEnd = int.tryParse(res.headers['x-syncnotes-end'] ?? '');
    if (rangeStart == null ||
        rangeEnd == null ||
        rangeStart < 0 ||
        rangeEnd < rangeStart ||
        rangeEnd >= total) {
      throw BlobException(res.status, '服务器返回了无效的文件分片范围头');
    }
    final bytes = await openFrames(
      transport,
      res.body,
      'GET $path $rangeStart-$rangeEnd',
      sessionKey: res.sessionKey,
    );
    return BlobDownload(bytes: bytes, total: total, start: rangeStart, end: rangeEnd);
  }

  Future<Map<String, dynamic>> _json(
    String method,
    String path,
    List<int> plain, {
    Duration sendTimeout = _metaTimeout,
    Duration receiveTimeout = const Duration(seconds: 60),
  }) async {
    final res = await transport.exchange(
      method: method,
      path: path,
      plaintext: plain,
      sendTimeout: sendTimeout,
      receiveTimeout: receiveTimeout,
    );
    if (res.status >= 400) {
      throw BlobException(res.status, _errorText(res.body), sessionId: res.sessionId);
    }
    final opened = await transport.openRawWith(
      res.sessionKey,
      res.body,
      utf8.encode('$method $path'),
    );
    final decoded = jsonDecode(utf8.decode(opened));
    if (decoded is Map<String, dynamic>) return decoded;
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
    throw BlobException(res.status, '文件接口返回了无法识别的内容');
  }
}

List<int> chunkPlaintext(String access, List<int> bytes) {
  final header = utf8.encode(jsonEncode({'authorization': 'Bearer $access'}));
  final out = BytesBuilder(copy: false);
  out.add(utf8.encode('SN9C'));
  final len = ByteData(4)..setUint32(0, header.length, Endian.little);
  out.add(len.buffer.asUint8List());
  out.add(header);
  out.add(bytes);
  return out.takeBytes();
}

Future<List<int>> openFrames(
  Transport transport,
  List<int> body,
  String prefix, {
  SecretKey? sessionKey,
}) async {
  final data = Uint8List.fromList(body);
  final out = BytesBuilder(copy: false);
  var i = 0;
  var frame = 0;
  while (i + 4 <= data.length) {
    final len = ByteData.sublistView(data, i, i + 4).getUint32(0, Endian.little);
    i += 4;
    if (len < 28 || i + len > data.length) {
      throw BlobException(200, '下载分片损坏');
    }
    final sealed = data.sublist(i, i + len);
    i += len;
    final aad = utf8.encode('$prefix frame $frame');
    final plain = sessionKey != null
        ? await transport.openRawWith(sessionKey, sealed, aad)
        : await transport.openRaw(sealed, aad);
    out.add(plain);
    frame++;
  }
  if (i != data.length) throw BlobException(200, '下载分片损坏');
  return out.takeBytes();
}

String _errorText(List<int> body) {
  try {
    final decoded = jsonDecode(utf8.decode(body));
    if (decoded is Map && decoded['error'] is String) return decoded['error'] as String;
  } catch (_) {}
  final text = utf8.decode(body, allowMalformed: true).trim();
  return text.isEmpty ? '文件传输失败' : text;
}
