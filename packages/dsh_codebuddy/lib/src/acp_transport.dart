/// ACP half of `codebuddy --serve`: JSON-RPC over SSE at `/api/v1/acp`.
///
/// Shape measured on 2.189.0 (2026-12-13):
/// * `POST /api/v1/acp/connect` → `{connectionId, sessionToken}`; every later
///   request carries `acp-connection-id`.
/// * A JSON-RPC request is `POST /api/v1/acp` and its **response body is
///   SSE**: `:ok`, then `event: message` / `data: {…}` frames. Notifications
///   and server→client requests for that turn arrive on the *same* stream,
///   before the response frame.
/// * `session/request_permission` arrives there too (id starts at 0) with
///   options `allow_always` / `allow` / `reject`; answering is a separate
///   `POST /api/v1/acp` carrying a JSON-RPC response, answered with 202.
/// * `GET /api/v1/acp` is an observer stream. It stayed empty through a full
///   prompt with a permission round-trip, so v1 does not open it; background
///   events (tasks finishing after `result`) are the reason to add it later.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// A frame the server pushed while a request was in flight.
class AcpIncoming {
  const AcpIncoming({this.id, this.method, this.params = const {}, this.result, this.error});

  /// Set for server→client requests (`session/request_permission`); null for
  /// notifications.
  final Object? id;

  /// JSON-RPC method; null when the frame is a response.
  final String? method;

  final Map<String, Object?> params;
  final Map<String, Object?>? result;
  final Map<String, Object?>? error;

  /// The server asks us something and waits for [AcpTransport.respond].
  bool get isServerRequest => method != null && id != null;

  /// Fire-and-forget (`session/update`).
  bool get isNotification => method != null && id == null;
}

/// The JSON-RPC answer that ends one [AcpTransport.request].
class AcpResponse {
  const AcpResponse({this.result, this.error});

  final Map<String, Object?>? result;
  final Map<String, Object?>? error;

  bool get ok => error == null;

  /// [result] or throws, for callers that only handle success.
  Map<String, Object?> get value {
    final error = this.error;
    if (error != null) {
      throw CodeBuddyAcpException(
        error['code']?.toString() ?? 'error',
        error['message']?.toString() ?? 'ACP request failed',
      );
    }
    return result ?? const {};
  }
}

/// Transport-level ACP failure (not a JSON-RPC error: those come back as
/// [AcpResponse.error]).
class CodeBuddyAcpException implements Exception {
  const CodeBuddyAcpException(this.code, this.message, {this.statusCode = 0});

  final String code;
  final String message;
  final int statusCode;

  @override
  String toString() => 'CodeBuddyAcpException($code${statusCode == 0 ? '' : ', HTTP $statusCode'}): $message';
}

/// One ACP connection to one `codebuddy --serve`.
class AcpTransport {
  AcpTransport({required this.baseUrl, this.password, HttpClient? client})
    : _client = client ?? HttpClient() {
    _client.connectionTimeout = const Duration(seconds: 10);
  }

  final Uri baseUrl;
  final String? password;
  final HttpClient _client;

  String? _connectionId;
  Future<Map<String, Object?>>? _initialized;
  int _nextId = 1;

  String? get connectionId => _connectionId;

  Map<String, String> get _headers => {
    'X-CodeBuddy-Request': '1',
    'X-CodeBuddy-Web-Ui': '1',
    'Content-Type': 'application/json',
    if (password case final value?) 'Authorization': 'Bearer $value',
    'acp-connection-id': ?_connectionId,
  };

  /// `POST /api/v1/acp/connect`. Idempotent; later calls reuse the id.
  Future<String> connect() async {
    if (_connectionId case final existing?) return existing;
    final response = await _post('/api/v1/acp/connect', const {}, accept: 'application/json');
    final text = await utf8.decodeStream(response);
    if (response.statusCode != 200) {
      throw CodeBuddyAcpException('connect-failed', 'connect: HTTP ${response.statusCode}: $text', statusCode: response.statusCode);
    }
    final decoded = _decodeObject(text, 'connect');
    // This one endpoint answers flat (`{connectionId}`), not in the `data` envelope.
    final data = decoded['data'] is Map ? _stringKeyed(decoded['data'] as Map) : decoded;
    final id = data['connectionId'];
    if (id is! String || id.isEmpty) {
      throw const CodeBuddyAcpException('connect-failed', 'connect: no connectionId in the answer');
    }
    _connectionId = id;
    return id;
  }

  /// `initialize` once per connection (the server refuses anything else
  /// before it: `-32000 Bad Request: Server not initialized`).
  ///
  /// Cached, so every caller may ask; a failure clears the cache so a retry
  /// can try again.
  Future<Map<String, Object?>> initialize({
    Map<String, Object?>? clientInfo,
    Map<String, Object?>? clientCapabilities,
  }) {
    return _initialized ??= _initialize(clientInfo, clientCapabilities).then(
      (value) => value,
      onError: (Object error, StackTrace stack) {
        _initialized = null;
        throw error;
      },
    );
  }

  Future<Map<String, Object?>> _initialize(
    Map<String, Object?>? clientInfo,
    Map<String, Object?>? clientCapabilities,
  ) async {
    final answer = await request(
      'initialize',
      {
        'protocolVersion': 1,
        'clientInfo': clientInfo ?? {'name': 'dsh_app', 'version': '1'},
        'clientCapabilities':
            clientCapabilities ??
            {
              'fs': {'readTextFile': false, 'writeTextFile': false},
              'terminal': false,
            },
      },
    );
    return answer.value;
  }

  /// Sends one JSON-RPC request and reads its SSE stream to the response.
  ///
  /// Every frame that is not the response — notifications, permission
  /// requests — goes to [onMessage] in arrival order. [onMessage] may call
  /// [respond] synchronously; that posts on a separate connection, so it does
  /// not disturb this stream.
  Future<AcpResponse> request(
    String method,
    Map<String, Object?> params, {
    void Function(AcpIncoming message)? onMessage,
    Duration timeout = const Duration(minutes: 10),
  }) async {
    await connect();
    if (method != 'initialize') await initialize();
    final id = _nextId++;
    final response = await _post(
      '/api/v1/acp',
      {'jsonrpc': '2.0', 'id': id, 'method': method, 'params': params},
      accept: 'application/json, text/event-stream',
      timeout: timeout,
    );

    final contentType = response.headers.contentType?.mimeType ?? '';
    if (!contentType.contains('text/event-stream')) {
      // Some failures answer with one plain JSON frame instead of a stream.
      final text = await utf8.decodeStream(response);
      if (response.statusCode >= 400) {
        throw CodeBuddyAcpException('http-${response.statusCode}', '$method: $text', statusCode: response.statusCode);
      }
      return _responseOf(_decodeObject(text, method), method);
    }

    final completer = Completer<AcpResponse>();
    final sse = _SseBuffer();
    final subscription = response
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(
          (line) {
            final frame = sse.add(line);
            if (frame == null || completer.isCompleted) return;
            final Map<String, Object?> message;
            try {
              message = _stringKeyed(jsonDecode(frame) as Map);
            } on Object {
              return; // A frame we cannot read is not the answer.
            }
            if (message['method'] == null && message['id'] == id && (message.containsKey('result') || message.containsKey('error'))) {
              completer.complete(_responseOf(message, method));
              return;
            }
            final incoming = _incomingOf(message);
            if (incoming != null) onMessage?.call(incoming);
          },
          onError: (Object error) {
            if (!completer.isCompleted) {
              completer.completeError(CodeBuddyAcpException('stream', '$method: $error'));
            }
          },
          onDone: () {
            if (!completer.isCompleted) {
              completer.completeError(CodeBuddyAcpException('closed', '$method: the stream ended before its response'));
            }
          },
          cancelOnError: true,
        );

    try {
      return await completer.future.timeout(timeout, onTimeout: () {
        throw CodeBuddyAcpException('timeout', '$method: no response in ${timeout.inSeconds}s');
      });
    } finally {
      await subscription.cancel();
    }
  }

  /// Answers a server→client request (a permission prompt). The server acks
  /// with 202 and an empty body.
  Future<void> respond(Object? id, Map<String, Object?> result) async {
    // The server answers a JSON-RPC response with 202, but only when the
    // client also accepts the event-stream type (plain JSON gets 406).
    final response = await _post(
      '/api/v1/acp',
      {'jsonrpc': '2.0', 'id': id, 'result': result},
      accept: 'application/json, text/event-stream',
    );
    await response.drain<void>();
    if (response.statusCode >= 400) {
      throw CodeBuddyAcpException('respond-failed', 'respond($id): HTTP ${response.statusCode}', statusCode: response.statusCode);
    }
  }

  /// Sends a JSON-RPC **notification** (no id, no response body). The server
  /// acks with 202.
  ///
  /// `session/cancel` is a notification: sent as a request it answers
  /// `-32601 Method not found`, yet still cancels the turn — the id is simply
  /// not part of its shape.
  Future<void> notify(String method, Map<String, Object?> params) async {
    final response = await _post(
      '/api/v1/acp',
      {'jsonrpc': '2.0', 'method': method, 'params': params},
      accept: 'application/json, text/event-stream',
    );
    await response.drain<void>();
    if (response.statusCode >= 400) {
      throw CodeBuddyAcpException('notify-failed', '$method: HTTP ${response.statusCode}', statusCode: response.statusCode);
    }
  }

  /// `session/request_permission`'s answer for one of its `optionId`s.
  Future<void> selectOption(Object? requestId, String optionId) =>
      respond(requestId, {'outcome': {'outcome': 'selected', 'optionId': optionId}});

  /// The `cancelled` outcome of `session/request_permission`.
  Future<void> cancelPermission(Object? requestId) => respond(requestId, {'outcome': {'outcome': 'cancelled'}});

  /// Closes the ACP connection (the server drops it) and the HTTP client.
  Future<void> close() async {
    if (_connectionId != null) {
      try {
        final response = await _post('/api/v1/acp', const {}, method: 'DELETE', accept: 'application/json');
        await response.drain<void>();
      } on Object {
        // Closing is best-effort; the client goes away next.
      }
      _connectionId = null;
    }
    _initialized = null;
    _client.close(force: true);
  }

  Future<HttpClientResponse> _post(
    String path,
    Map<String, Object?> body, {
    String method = 'POST',
    String accept = 'application/json',
    Duration? timeout,
  }) async {
    final request = await _client.openUrl(method, baseUrl.replace(path: path));
    request.headers.set(HttpHeaders.acceptHeader, accept);
    _headers.forEach(request.headers.set);
    // A bare write() encodes Latin-1 and throws on any non-ASCII prompt.
    request.add(utf8.encode(jsonEncode(body)));
    return request.close();
  }

  static AcpResponse _responseOf(Map<String, Object?> message, String method) {
    final error = message['error'];
    final result = message['result'];
    return AcpResponse(
      result: result is Map ? _stringKeyed(result) : null,
      error: error is Map ? _stringKeyed(error) : null,
    );
  }

  static AcpIncoming? _incomingOf(Map<String, Object?> message) {
    final method = message['method'];
    if (method is! String) return null;
    final params = message['params'];
    return AcpIncoming(
      id: message['id'],
      method: method,
      params: params is Map ? _stringKeyed(params) : const {},
    );
  }

  static Map<String, Object?> _decodeObject(String text, String what) {
    try {
      final decoded = jsonDecode(text);
      if (decoded is Map) return _stringKeyed(decoded);
    } on FormatException {
      // Falls through to the exception below.
    }
    throw CodeBuddyAcpException('bad-json', '$what: expected a JSON object, got ${text.length > 120 ? '${text.substring(0, 120)}…' : text}');
  }

  static Map<String, Object?> _stringKeyed(Map<Object?, Object?> map) => {
    for (final entry in map.entries) '${entry.key}': entry.value,
  };
}

/// Rebuilds `data:` payloads from SSE lines; `event:` / `id:` / `:` are
/// ignored and a blank line ends a frame. One instance per response stream.
class _SseBuffer {
  final List<String> _lines = [];

  String? add(String line) {
    if (line.isEmpty) {
      if (_lines.isEmpty) return null;
      final frame = _lines.join('\n');
      _lines.clear();
      return frame;
    }
    if (line.startsWith('data:')) _lines.add(line.substring(5).trimLeft());
    return null;
  }
}
