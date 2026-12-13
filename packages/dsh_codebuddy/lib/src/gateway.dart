/// REST half of `codebuddy --serve`: the `/api/v1/*` surface.
///
/// Every endpoint answers with the gateway envelope — `{"data": …}` on
/// success, `{"error": {"code", "message"}}` on failure — and every request
/// carries `X-CodeBuddy-Request: 1`, the header that makes cross-origin calls
/// preflight and therefore lets the server refuse them (http-api.md §安全).
/// A server started with `--auth none` (what the app does inside its guest)
/// needs nothing else; a password-protected one also takes
/// `Authorization: Bearer <password>`.
///
/// The unary chat surface lives in [AcpTransport]; this file only carries the
/// stateless reads (sessions, replay, info, plugins) that the carrier maps
/// onto DSH endpoints.
library;

import 'dart:convert';
import 'dart:io';

/// The gateway answered with `{"error": …}` or a non-2xx status.
class CodeBuddyGatewayException implements Exception {
  const CodeBuddyGatewayException(this.code, this.message, {this.statusCode = 0});

  /// Machine-readable code from the envelope (`BAD_REQUEST`, `AUTH_REQUIRED`, …)
  /// or a local one (`bad-json`, `http-404`) when the body was not an envelope.
  final String code;
  final String message;
  final int statusCode;

  @override
  String toString() => 'CodeBuddyGatewayException($code, HTTP $statusCode): $message';
}

/// Reads `/api/v1/*` from one `codebuddy --serve`.
class CodeBuddyGateway {
  CodeBuddyGateway({required this.baseUrl, this.password, HttpClient? client})
    : _client = client ?? HttpClient() {
    _client.connectionTimeout = const Duration(seconds: 10);
  }

  /// `http://127.0.0.1:<port>` — the guest loopback the native side started.
  final Uri baseUrl;

  /// `--auth password` value; null for `--auth none`.
  final String? password;

  final HttpClient _client;

  Map<String, String> get headers => {
    'X-CodeBuddy-Request': '1',
    'X-CodeBuddy-Web-Ui': '1',
    if (password case final value?) 'Authorization': 'Bearer $value',
  };

  /// One GET, unwrapped from the envelope.
  Future<Object?> get(String path, {Map<String, String>? query}) async {
    final uri = baseUrl.replace(path: path, queryParameters: query);
    final request = await _client.getUrl(uri);
    headers.forEach(request.headers.set);
    final response = await request.close();
    final text = await utf8.decodeStream(response);
    return _unwrap(text, response.statusCode, path);
  }

  /// `GET /api/v1/info` — version, cwd, auto-update state.
  Future<Map<String, Object?>> info() async => _map(await get('/api/v1/info'), 'info');

  /// `GET /api/v1/sessions?cwd=*` — every session, newest first.
  ///
  /// `cwd=*` spans all project directories; the older
  /// `/api/v1/sessions/across-projects` is deprecated (http-api.md §会话).
  Future<List<Map<String, Object?>>> sessions({String cwd = '*'}) async {
    final data = _map(await get('/api/v1/sessions', query: {'cwd': cwd}), 'sessions');
    final rows = data['sessions'];
    if (rows is! List) throw const CodeBuddyGatewayException('bad-shape', 'sessions: missing "sessions" array');
    return [for (final row in rows) if (row is Map) _stringKeyed(row)];
  }

  /// `GET /api/v1/sessions/<id>/replay` — `{sessionId, cwd, events}`.
  ///
  /// `events` are ACP `sessionUpdate` payloads, the same shapes the live
  /// stream carries, so history and live share one translator.
  Future<Map<String, Object?>> replay(String sessionId) async =>
      _map(await get('/api/v1/sessions/$sessionId/replay'), 'replay');

  /// `GET /api/v1/plugins` — installed plugins and mods.
  Future<List<Map<String, Object?>>> plugins() async {
    final data = await get('/api/v1/plugins');
    if (data is! List) throw const CodeBuddyGatewayException('bad-shape', 'plugins: expected an array');
    return [for (final row in data) if (row is Map) _stringKeyed(row)];
  }

  void close() => _client.close(force: true);

  Object? _unwrap(String text, int status, String path) {
    Object? decoded;
    try {
      decoded = text.isEmpty ? null : jsonDecode(text);
    } on FormatException {
      if (status >= 400) {
        throw CodeBuddyGatewayException('http-$status', '$path: HTTP $status: ${_clip(text)}', statusCode: status);
      }
      throw CodeBuddyGatewayException('bad-json', '$path: not JSON (HTTP $status): ${_clip(text)}', statusCode: status);
    }
    if (decoded is Map) {
      final map = _stringKeyed(decoded);
      if (map['error'] case final Map<Object?, Object?> error) {
        throw CodeBuddyGatewayException(
          _string(error['code']) ?? 'error',
          _string(error['message']) ?? '$path failed',
          statusCode: status,
        );
      }
      if (status >= 400) {
        throw CodeBuddyGatewayException('http-$status', '$path: HTTP $status: ${_clip(text)}', statusCode: status);
      }
      if (map.containsKey('data')) return map['data'];
      return map;
    }
    if (status >= 400) {
      throw CodeBuddyGatewayException('http-$status', '$path: HTTP $status: ${_clip(text)}', statusCode: status);
    }
    return decoded;
  }

  static String _clip(String text) => text.length <= 200 ? text : '${text.substring(0, 200)}…';

  static Map<String, Object?> _map(Object? value, String what) {
    if (value is! Map) throw CodeBuddyGatewayException('bad-shape', '$what: expected an object');
    return _stringKeyed(value);
  }

  static Map<String, Object?> _stringKeyed(Map<Object?, Object?> map) => {
    for (final entry in map.entries) '${entry.key}': entry.value,
  };

  static String? _string(Object? value) => value is String ? value : null;
}
