/// `DshCarrier` over `codebuddy --serve`: unary calls on the REST/ACP pair,
/// streams on the mux vocabulary.
///
/// The app's pages talk to this exactly as they talk to `dsh web`; the
/// translation lives here:
///
/// | DSH | CodeBuddy |
/// |---|---|
/// | `session/list` | `GET /api/v1/sessions?cwd=*` |
/// | `session/create` | ACP `session/new` (or `session/load` when adopting) |
/// | `session/page` | `GET /sessions/<id>/replay`, run through [SessionTranslator] |
/// | `session/prompt` | ACP `session/prompt`, started in the background |
/// | `session/cancel` | ACP `session/cancel` (a notification) |
/// | `session/modelCatalog` / `selectModel` | `models.availableModels` / `set_config_option` |
/// | `$events` | `ready`, then `waterfall` approvals and `api-session/*` emits |
/// | `session/follow` | translated history snapshot, then live events |
///
/// `session/prompt` is the one place the two models disagree: DSH's call
/// returns as soon as the turn is accepted and the events arrive on the follow
/// stream; ACP's call *is* the event stream and only returns when the turn
/// ends. So this carrier accepts the prompt, answers at once, and forwards the
/// ACP updates into the follow subscribers while the turn runs.
library;

import 'dart:async';

import 'package:dsh_client/dsh_client.dart';

import 'acp_transport.dart';
import 'gateway.dart';
import 'session.dart';
import 'translate.dart';

/// Endpoints this carrier answers. Everything else resolves to a
/// `METHOD_NOT_ALLOWED` [RpcError] before the app builds UI for it.
const _served = {
  'session/list',
  'session/create',
  'session/page',
  'session/prompt',
  'session/cancel',
  'session/modelCatalog',
  'session/selectModel',
  r'$events/result',
};

class CodeBuddyCarrier extends DshCarrier {
  CodeBuddyCarrier({
    required this.baseUrl,
    this.password,
    this.permissionMode = 'default',
    CodeBuddyGateway? gateway,
    AcpTransport? transport,
  }) : gateway = gateway ?? CodeBuddyGateway(baseUrl: baseUrl, password: password),
       transport = transport ?? AcpTransport(baseUrl: baseUrl, password: password);

  final Uri baseUrl;
  final String? password;

  /// Mode a freshly created session starts in.
  ///
  /// `--serve` hands new sessions `bypassPermissions` (that is what its own
  /// Web UI wants); the app must ask instead, so `default` is the default
  /// here. Sessions that already exist keep whatever mode they stored.
  final String permissionMode;
  final CodeBuddyGateway gateway;
  final AcpTransport transport;

  final Map<String, _LiveSession> _live = {};
  final Map<String, Future<_LiveSession>> _loading = {};
  final Set<String> _eventStreams = {};
  _CodeBuddyLink? _link;
  String? _version;
  String? _cwd;
  List<Map<String, Object?>> _catalog = const [];

  @override
  String get kind => 'codebuddy';

  @override
  String? get hostVersion => _version;

  @override
  DshTracer? get tracer => null;

  @override
  bool allowsEndpoint(String endpoint) => _served.contains(endpoint);

  @override
  Future<RpcResult> call(String endpoint, Map<String, Object?> args, {Duration? timeout}) async {
    try {
      return RpcOk(await _dispatch(endpoint, args));
    } on DshRemoteException catch (error) {
      return RpcError(error);
    } on CodeBuddyGatewayException catch (error) {
      return RpcError(DshRemoteException('codebuddy/${error.code}', error.message, {'status': error.statusCode}));
    } on CodeBuddyAcpException catch (error) {
      return RpcError(DshRemoteException('codebuddy/${error.code}', error.message, {'status': error.statusCode}));
    } on TimeoutException {
      return RpcError(DshRemoteException('codebuddy/timeout', '$endpoint timed out'));
    }
  }

  @override
  Future<DshMuxLink> openLink(MuxOptions options) async {
    final link = _CodeBuddyLink(this);
    _link = link;
    return link;
  }

  @override
  Future<void> close() async {
    final link = _link;
    _link = null;
    await link?.shut();
    await transport.close();
    gateway.close();
  }

  // --- dispatch -----------------------------------------------------------

  Future<Object?> _dispatch(String endpoint, Map<String, Object?> args) async {
    final request = _mapOf(args['request']);
    switch (endpoint) {
      case 'session/list':
        return _list();
      case 'session/create':
        return _create(request);
      case 'session/page':
        return _page(request);
      case 'session/prompt':
        return _prompt(request);
      case 'session/cancel':
        return _cancel(request);
      case 'session/modelCatalog':
        return _modelCatalog();
      case 'session/selectModel':
        return _selectModel(request);
      case r'$events/result':
        return _resolve(args);
      default:
        throw DshRemoteException('unavailable', '$endpoint is not served by the CodeBuddy engine');
    }
  }

  Future<Map<String, Object?>> _list() async {
    final rows = await gateway.sessions();
    return {
      'items': [for (final row in rows) _summaryOf(row)],
    };
  }

  Map<String, Object?> _summaryOf(Map<String, Object?> row) {
    final id = row['id'] as String? ?? '';
    final live = _live[id];
    final title = row['name'] as String? ?? '';
    final updated = row['updatedAt'];
    return {
      'sessionId': id,
      'updatedAt': updated is num ? updated.round() : DateTime.now().millisecondsSinceEpoch,
      'running': live?.running ?? false,
      'blank': (row['messageCount'] as num?)?.toInt() == 0,
      'agentAvailable': true,
      'cwd': row['cwd'],
      'projections': {
        'asOfSeq': -1,
        'values': {'title': title},
      },
    };
  }

  Future<Map<String, Object?>> _create(Map<String, Object?> request) async {
    final sessionId = request['sessionId'] as String?;
    if (sessionId != null) {
      if (_live[sessionId] case final existing?) {
        return {'sessionId': existing.session.sessionId, 'agentPreset': null};
      }
    }
    final cwd = request['cwd'] as String? ?? await _defaultCwd();
    final state = sessionId == null ? await _openNew(cwd) : await _openExisting(sessionId, cwd);
    _live[state.session.sessionId] = state;
    _catalog = state.session.models;
    _emitAdded(state);
    return {'sessionId': state.session.sessionId, 'agentPreset': null};
  }

  Future<_LiveSession> _openNew(String cwd) async {
    final translator = SessionTranslator();
    final log = <Map<String, Object?>>[];
    final session = await CodeBuddySession.create(transport: transport, cwd: cwd);
    if (session.mode != permissionMode) await session.setMode(permissionMode);
    return _LiveSession(session, translator, log);
  }

  Future<_LiveSession> _openExisting(String sessionId, String cwd) async {
    final translator = SessionTranslator();
    final log = <Map<String, Object?>>[];
    final session = await CodeBuddySession.load(
      transport: transport,
      sessionId: sessionId,
      cwd: cwd,
      onMessage: (message) {
        if (message.method != 'session/update') return;
        final update = message.params['update'];
        if (update is Map) log.addAll(translator.add(_stringKeyed(update)));
      },
    );
    log.addAll(translator.finish());
    return _LiveSession(session, translator, log);
  }

  Future<Map<String, Object?>> _page(Map<String, Object?> request) async {
    final sessionId = _sessionIdOf(request['address']);
    final throughSeq = (request['throughSeq'] as num?)?.toInt();
    final beforeSeq = (request['beforeSeq'] as num?)?.toInt();
    final log = await _historyOf(sessionId);
    final records = [
      for (final event in log)
        if (_seqOf(event) case final seq when (beforeSeq == null || seq < beforeSeq) && (throughSeq == null || seq <= throughSeq))
          {'event': event},
    ];
    return {'records': records, 'hasMore': false};
  }

  /// The session's translated log: the live one when it exists, else the
  /// replay run through a fresh translator (same numbering, same shapes).
  Future<List<Map<String, Object?>>> _historyOf(String sessionId) async {
    if (_live[sessionId] case final live?) return live.log;
    final replay = await gateway.replay(sessionId);
    final translator = SessionTranslator();
    final log = <Map<String, Object?>>[];
    for (final raw in replay['events'] as List? ?? const []) {
      final update = raw is Map ? raw['update'] : null;
      if (update is Map) log.addAll(translator.add(_stringKeyed(update)));
    }
    log.addAll(translator.finish());
    return log;
  }

  Future<Object?> _prompt(Map<String, Object?> request) async {
    final sessionId = _sessionIdOf({'kind': 'session', 'sessionId': request['sessionId']});
    final state = _live[sessionId] ?? await _adopt(sessionId);
    final content = request['content'] as List? ?? const [];
    final text = StringBuffer();
    final images = <Map<String, Object?>>[];
    for (final block in content) {
      if (block is! Map) continue;
      switch (block['type']) {
        case 'text':
          if (block['text'] is String) text.write(block['text']);
        case 'image':
          images.add({
            'type': 'image',
            'source': {'type': 'base64', 'media_type': block['mediaType'], 'data': block['data']},
          });
      }
    }
    // The prompt's requestId is what the app matches its optimistic row by
    // (`source.rpcId`); ACP does not echo it, so the live turn carries it.
    final requestId = request['requestId'] as String?;
    unawaited(_runTurn(state, text.toString(), images, requestId));
    return null;
  }

  Future<_LiveSession> _adopt(String sessionId) => _ensureLive(sessionId);

  /// The session's live state, loading it once when it is stored: a follow and
  /// a prompt that arrive together share one `session/load`.
  Future<_LiveSession> _ensureLive(String sessionId) {
    if (_live[sessionId] case final live?) return Future.value(live);
    return _loading.putIfAbsent(sessionId, () async {
      try {
        final row = await _findSession(sessionId);
        final state = await _openExisting(sessionId, row?['cwd'] as String? ?? await _defaultCwd());
        _live[sessionId] = state;
        return state;
      } finally {
        _loading.remove(sessionId);
      }
    });
  }

  /// A `session/follow` for a stored session: load it, then send the snapshot.
  /// A stream cancelled while loading is not added.
  Future<void> _followStored(_CodeBuddyLink link, String streamId, String sessionId) async {
    try {
      final state = await _ensureLive(sessionId);
      if (!identical(link, _link) || !link._pendingFollows.remove(streamId)) return;
      link._follow(streamId, state);
    } on Object catch (error) {
      if (!identical(link, _link)) return;
      link._pendingFollows.remove(streamId);
      link._error(streamId, 'session/not-found', 'cannot load CodeBuddy session $sessionId: $error');
    }
  }

  Future<void> _runTurn(
    _LiveSession state,
    String text,
    List<Map<String, Object?>> images,
    String? requestId,
  ) async {
    _append(state, state.translator.beginTurn(text: text, id: requestId, rpcId: requestId));
    state.running = true;
    _emitStatus(state, true);
    try {
      final answer = await state.session.prompt(
        blocks: [
          if (text.isNotEmpty) {'type': 'text', 'text': text},
          ...images,
        ],
        onMessage: (message) => _onAcp(state, message),
      );
      _append(state, state.translator.endTurn(stopReason: answer.value['stopReason'] as String?));
    } on CodeBuddyAcpException catch (error) {
      _append(state, state.translator.endTurn(errorCode: error.code, errorMessage: error.message));
    } finally {
      state.running = false;
      _emitStatus(state, false);
      _emitActivity(state);
    }
  }

  void _onAcp(_LiveSession state, AcpIncoming message) {
    if (message.method == 'session/request_permission') {
      _askApproval(state, message);
      return;
    }
    if (message.method != 'session/update') return;
    final update = message.params['update'];
    if (update is! Map) return;
    _append(state, state.translator.add(_stringKeyed(update)));
  }

  void _askApproval(_LiveSession state, AcpIncoming message) {
    final eventId = 'cb-${state.session.sessionId}-${message.id}';
    final toolCall = _mapOf(message.params['toolCall']);
    final meta = _mapOf(toolCall['_meta']);
    final toolName = (meta['codebuddy.ai/toolName'] as String?) ?? (toolCall['title'] as String?) ?? 'tool';
    final callId = toolCall['toolCallId'] as String?;
    final input = _mapOf(toolCall['rawInput']);
    final reason = (input['description'] as String?) ?? (input['command'] as String?);
    state.pending[eventId] = message.id;
    _append(state, [
      state.translator.approvalAsked(id: eventId, toolName: toolName, callId: callId, reason: reason),
    ]);
    _emit({
      'type': 'waterfall',
      'event': 'approval/request',
      'eventId': eventId,
      'agentId': state.session.sessionId,
      'request': {
        'toolName': toolName,
        'callId': ?callId,
        'reason': ?reason,
        'displayReason': {'en': 'Allow $toolName?', 'zh': '允许 $toolName？'},
      },
    });
  }

  Future<Object?> _resolve(Map<String, Object?> args) async {
    final eventId = args['eventId'] as String? ?? '';
    final outcome = _mapOf(args['outcome']);
    final kind = outcome['kind'] as String?;
    final value = outcome['value'] as String?;
    // `next` means "let another client answer"; with one client that is a yes.
    final decided = kind == 'result' ? (value ?? 'allowed-once') : 'allowed-once';
    for (final state in _live.values) {
      if (state.pending.remove(eventId) case final requestId?) {
        switch (decided) {
          case 'rejected':
            await state.session.selectPermissionOption(requestId, 'reject');
          case 'cancelled':
            await state.session.cancelPermission(requestId);
          default:
            await state.session.selectPermissionOption(requestId, 'allow');
        }
        _append(state, [state.translator.approvalDecided(id: eventId, outcome: decided)]);
        return null;
      }
    }
    throw DshRemoteException('codebuddy/stale', 'no pending approval $eventId');
  }

  Future<Object?> _cancel(Map<String, Object?> request) async {
    final sessionId = request['sessionId'] as String? ?? '';
    if (_live[sessionId] case final state?) {
      for (final requestId in state.pending.values) {
        try {
          await state.session.cancelPermission(requestId);
        } on Object {
          // The turn is going away anyway.
        }
      }
      state.pending.clear();
      await state.session.cancel();
    }
    return {'accepted': true};
  }

  Future<Map<String, Object?>> _modelCatalog() async {
    var models = _catalog;
    if (models.isEmpty) {
      // An empty ACP session is not persisted (verified 2026-12-13), so the
      // catalog can be read without leaving a blank conversation behind.
      final probe = await CodeBuddySession.create(transport: transport, cwd: await _defaultCwd());
      models = _catalog = probe.models;
    }
    final defaultModel = models.where((m) => m['modelId'] == 'default-model').firstOrNull ?? models.firstOrNull;
    return {
      'default': defaultModel == null
          ? null
          : {'provider': 'codebuddy', 'model': defaultModel['modelId'], 'reasoningEffort': null},
      'routableProviders': models.isEmpty ? <String>[] : ['codebuddy'],
      'groups': [
        if (models.isNotEmpty)
          {
            'id': 'codebuddy',
            'name': 'CodeBuddy',
            'models': [
              for (final model in models)
                {
                  'id': model['modelId'],
                  'name': model['name'] ?? model['modelId'],
                  'description': model['description'],
                  if (_mapOf(model['_meta'])['effortOptions'] case final List<Object?> efforts when efforts.isNotEmpty)
                    'reasoning': {
                      'efforts': [
                        for (final effort in efforts)
                          if (effort is Map)
                            {
                              'id': effort['value'],
                              'name': effort['name'] ?? effort['value'],
                            },
                      ],
                    },
                },
            ],
          },
      ],
      'failures': <Object?>[],
    };
  }

  Future<Map<String, Object?>> _selectModel(Map<String, Object?> request) async {
    final sessionId = request['sessionId'] as String? ?? '';
    final model = request['model'] as String? ?? '';
    final state = _live[sessionId] ?? await _adopt(sessionId);
    await state.session.setModel(model);
    return {
      'selected': {'provider': 'codebuddy', 'model': model, 'reasoningEffort': request['reasoningEffort']},
    };
  }

  // --- plumbing -----------------------------------------------------------

  void _append(_LiveSession state, List<Map<String, Object?>> events) {
    if (events.isEmpty) return;
    state.log.addAll(events);
    for (final event in events) {
      for (final streamId in state.followers) {
        _link?._item(streamId, {'type': 'event', 'event': event});
      }
    }
  }

  void _emitStatus(_LiveSession state, bool running) => _emit({
    'type': 'emit',
    'event': 'api-session/status',
    'args': [state.session.sessionId, running],
  });

  void _emitActivity(_LiveSession state) => _emit({
    'type': 'emit',
    'event': 'api-session/activity',
    'args': [state.session.sessionId, DateTime.now().millisecondsSinceEpoch],
  });

  void _emitAdded(_LiveSession state) => _emit({
    'type': 'emit',
    'event': 'api-session/added',
    'args': [
      {
        'sessionId': state.session.sessionId,
        'updatedAt': DateTime.now().millisecondsSinceEpoch,
        'running': false,
        'blank': true,
        'agentAvailable': true,
        'cwd': state.session.cwd,
        'projections': {
          'asOfSeq': -1,
          'values': {'title': ''},
        },
      },
    ],
  });

  void _emit(Map<String, Object?> value) {
    for (final streamId in _eventStreams) {
      _link?._item(streamId, value);
    }
  }

  Future<Map<String, Object?>?> _findSession(String sessionId) async {
    for (final row in await gateway.sessions()) {
      if (row['id'] == sessionId) return row;
    }
    return null;
  }

  Future<String> _defaultCwd() async {
    if (_cwd case final cached?) return cached;
    try {
      final info = await gateway.info();
      _version = info['version'] as String?;
      return _cwd = (info['cwd'] as String?) ?? '/';
    } on CodeBuddyGatewayException {
      return _cwd = '/';
    }
  }

  static String _sessionIdOf(Object? address) {
    final map = _mapOf(address);
    return (map['sessionId'] as String?) ?? (map['id'] as String?) ?? '';
  }

  static int _seqOf(Map<String, Object?> event) => (event['seq'] as num?)?.toInt() ?? -1;

  static Map<String, Object?> _mapOf(Object? value) =>
      value is Map ? _stringKeyed(value) : const {};

  static Map<String, Object?> _stringKeyed(Map<Object?, Object?> map) => {
    for (final entry in map.entries) '${entry.key}': entry.value,
  };
}

class _LiveSession {
  _LiveSession(this.session, this.translator, this.log);

  final CodeBuddySession session;
  final SessionTranslator translator;

  /// Every DSH event this session has produced, in seq order.
  final List<Map<String, Object?>> log;

  /// `session/follow` stream ids currently watching this session.
  final Set<String> followers = {};

  /// Approval `eventId` → the ACP request id it answers.
  final Map<String, Object?> pending = {};

  bool running = false;
}

/// One physical link: a `$events` stream and any number of `session/follow`
/// streams, all fed from the carrier's live sessions.
class _CodeBuddyLink implements DshMuxLink {
  _CodeBuddyLink(this._carrier);

  final CodeBuddyCarrier _carrier;
  DshMuxFrameHandler? _onFrame;
  DshMuxLossHandler? _onLost;
  bool _lost = false;

  /// `session/follow` streams whose stored session is still loading.
  final Set<String> _pendingFollows = {};

  @override
  void start({required DshMuxFrameHandler onFrame, required DshMuxLossHandler onLost}) {
    _onFrame = onFrame;
    _onLost = onLost;
  }

  @override
  void open(String streamId, String endpoint, Map<String, Object?> payload) {
    final carrier = _carrier;
    switch (endpoint) {
      case r'$events':
        carrier._eventStreams.add(streamId);
        _item(streamId, {
          'type': 'ready',
          'clientId': 'codebuddy-${DateTime.now().microsecondsSinceEpoch}',
          'host': {'home': '/root'},
        });
      case 'session/follow':
        final request = _mapOf(_mapOf(payload['args'])['request']);
        final sessionId = CodeBuddyCarrier._sessionIdOf(request['address']);
        _pendingFollows.add(streamId);
        final state = carrier._live[sessionId];
        if (state != null) {
          _pendingFollows.remove(streamId);
          _follow(streamId, state);
          return;
        }
        // A stored session has no live state yet: load its replay, then follow.
        unawaited(carrier._followStored(this, streamId, sessionId));
      default:
        _error(streamId, 'METHOD_NOT_ALLOWED', 'CodeBuddy does not stream $endpoint');
    }
  }

  /// Sends the snapshot a `session/follow` starts with.
  void _follow(String streamId, _LiveSession state) {
    state.followers.add(streamId);
    final lastSeq = state.log.isEmpty ? -1 : CodeBuddyCarrier._seqOf(state.log.last);
    _item(streamId, {
      'type': 'snapshot',
      'header': {
        'version': 4,
        'id': state.session.sessionId,
        'createdAt': DateTime.now().millisecondsSinceEpoch,
        'isSeeded': false,
        'cwd': state.session.cwd,
      },
      'cursor': lastSeq,
      'records': [for (final event in state.log) {'event': event}],
      'hasMore': false,
      'projections': {
        'asOfSeq': lastSeq,
        'values': {'title': ''},
      },
      'assistantStream': {'revision': 0},
    });
  }

  @override
  void sendItem(String streamId, Object? value) {
    // The app answers approvals with the `$events/result` unary call, not a
    // stream item; nothing to do.
  }

  @override
  void endUplink(String streamId) {}

  @override
  void cancel(String streamId) {
    _pendingFollows.remove(streamId);
    _carrier._eventStreams.remove(streamId);
    for (final state in _carrier._live.values) {
      state.followers.remove(streamId);
    }
  }

  @override
  Future<void> close(int code, String reason) async => shut();

  Future<void> shut() async {
    if (_lost) return;
    _lost = true;
    _pendingFollows.clear();
    _carrier._eventStreams.clear();
    for (final state in _carrier._live.values) {
      state.followers.clear();
    }
    if (identical(_carrier._link, this)) _carrier._link = null;
    _onLost?.call(const DshCarrierLostException('CodeBuddy link closed'), null);
  }

  void _item(String streamId, Map<String, Object?> value) {
    if (_lost) return;
    _onFrame?.call({'type': 'item', 'streamId': streamId, 'value': value});
  }

  void _error(String streamId, String code, String message) {
    if (_lost) return;
    _onFrame?.call({
      'type': 'error',
      'streamId': streamId,
      'error': {'code': code, 'message': message},
    });
  }

  static Map<String, Object?> _mapOf(Object? value) => value is Map
      ? {for (final entry in value.entries) '${entry.key}': entry.value}
      : const {};
}
