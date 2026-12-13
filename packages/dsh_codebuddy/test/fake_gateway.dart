import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// A stand-in for `codebuddy --serve` on loopback.
///
/// It records what the client sent and lets each test decide what the ACP
/// stream does; the REST answers are plain fields.
class FakeGateway {
  FakeGateway._(this._server) {
    _server.listen(_handle);
  }

  static Future<FakeGateway> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    return FakeGateway._(server);
  }

  final HttpServer _server;

  Uri get baseUrl => Uri.parse('http://127.0.0.1:${_server.port}');

  /// Every request line, in order: `METHOD /path`.
  final List<String> requests = [];

  /// Every JSON body posted to `/api/v1/acp`, in order.
  final List<Map<String, Object?>> acpBodies = [];

  /// Headers of the last `/api/v1/acp` request.
  Map<String, String> lastAcpHeaders = const {};

  /// Answer for `POST /api/v1/acp/connect`.
  Map<String, Object?> connectAnswer = {'connectionId': 'conn-1', 'sessionToken': 't'};

  /// Answer for `GET /api/v1/sessions` (already the `data` value).
  Object? sessionsData = {'sessions': <Object?>[]};

  /// Answer for `GET /api/v1/sessions/<id>/replay` (already the `data` value).
  Object? replayData;

  /// When set, `{"error": {...}}` with this status is returned for every GET.
  Map<String, Object?>? errorEnvelope;
  int errorStatus = 400;

  /// Runs the ACP exchange for one request. Default: answer immediately.
  Future<void> Function(FakeGateway gateway, HttpResponse response, Map<String, Object?> body)? onAcp;

  /// Completed when a JSON-RPC *response* (no `method`) is posted.
  final Completer<Map<String, Object?>> responsePosted = Completer<Map<String, Object?>>();

  Future<void> close() => _server.close(force: true);

  Future<void> _handle(HttpRequest request) async {
    try {
      await _dispatch(request);
    } catch (error, stack) {
      stderr.writeln('FAKE ERROR: $error\n$stack');
      try {
        request.response.statusCode = 500;
        await request.response.close();
      } catch (_) {}
    }
  }

  Future<void> _dispatch(HttpRequest request) async {
    final path = request.uri.path;
    requests.add('${request.method} $path');

    if (path == '/api/v1/acp/connect' && request.method == 'POST') {
      await _readJson(request);
      _json(request.response, connectAnswer);
      return;
    }

    if (path == '/api/v1/acp' && request.method == 'POST') {
      lastAcpHeaders = {
        for (final name in ['x-codebuddy-request', 'x-codebuddy-web-ui', 'acp-connection-id', 'accept'])
          name: ?request.headers.value(name),
      };
      final body = await _readJson(request);
      acpBodies.add(body);
      if (!body.containsKey('method')) {
        // A JSON-RPC response to a server request (the permission answer).
        if (!responsePosted.isCompleted) responsePosted.complete(body);
        request.response.statusCode = HttpStatus.accepted;
        await request.response.close();
        return;
      }
      // initialize is infrastructure: answer it here so a test's handler only
      // sees the method it cares about.
      if (body['method'] == 'initialize') {
        await _sse(request.response, [
          _frame({
            'jsonrpc': '2.0',
            'id': body['id'],
            'result': {'protocolVersion': 1},
          }),
        ]);
        return;
      }
      final handler = onAcp;
      if (handler != null) {
        await handler(this, request.response, body);
        return;
      }
      await _sse(request.response, [
        _frame({'jsonrpc': '2.0', 'id': body['id'], 'result': {'ok': true}}),
      ]);
      return;
    }

    if (path == '/api/v1/sessions' && request.method == 'GET') {
      if (errorEnvelope case final envelope?) {
        _json(request.response, envelope, status: errorStatus);
        return;
      }
      _json(request.response, {'data': sessionsData});
      return;
    }

    if (path.startsWith('/api/v1/sessions/') && path.endsWith('/replay')) {
      _json(request.response, {'data': replayData ?? {'sessionId': 's', 'cwd': '/tmp', 'events': <Object?>[]}});
      return;
    }

    if (path == '/api/v1/info') {
      _json(request.response, {'data': {'version': '2.189.0'}});
      return;
    }

    request.response.statusCode = HttpStatus.notFound;
    request.response.write('No mapping found: ${request.method} $path');
    await request.response.close();
  }

  /// Starts an SSE answer; [frames] are written in order, then the body closes.
  Future<void> sse(HttpResponse response, List<String> frames) => _sse(response, frames);

  /// Turns [response] into an open SSE body (`:ok` + the event-stream type).
  static Future<void> beginSse(HttpResponse response) async {
    response.bufferOutput = false;
    response.headers.contentType = ContentType('text', 'event-stream', charset: 'utf-8');
    response.write(':ok\n\n');
    await response.flush();
  }

  /// Writes one SSE frame and flushes, keeping the body open.
  static Future<void> push(HttpResponse response, String frame) async {
    response.write(frame);
    await response.flush();
  }

  static String frame(Map<String, Object?> json) => _frame(json);

  static Future<void> _sse(HttpResponse response, List<String> frames) async {
    response.bufferOutput = false;
    response.headers.contentType = ContentType('text', 'event-stream', charset: 'utf-8');
    response.write(':ok\n\n');
    for (final frame in frames) {
      response.write(frame);
    }
    await response.flush();
    await response.close();
  }

  static String _frame(Map<String, Object?> json) =>
      'event: message\ndata: ${jsonEncode(json)}\n\n';

  static Future<Map<String, Object?>> _readJson(HttpRequest request) async {
    final text = await utf8.decodeStream(request);
    if (text.isEmpty) return const {};
    final decoded = jsonDecode(text);
    return decoded is Map ? {for (final e in decoded.entries) '${e.key}': e.value} : const {};
  }

  static void _json(HttpResponse response, Object? body, {int status = 200}) {
    response.statusCode = status;
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode(body));
    response.close();
  }
}
