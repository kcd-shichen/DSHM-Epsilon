/// One CodeBuddy conversation over an [AcpTransport].
///
/// `session/new` opens a conversation, `session/load` attaches an existing
/// one (the server replays its history on that stream), `session/prompt` runs
/// a turn, `session/cancel` stops it. Model and permission mode are
/// `session/set_config_option` calls against `configId: model|mode`; the
/// server answers with the new `configOptions` and also pushes
/// `config_option_update` on the stream, so this class keeps one list in sync
/// from both.
library;

import 'acp_transport.dart';

/// A conversation the server knows by [sessionId].
class CodeBuddySession {
  CodeBuddySession._({
    required this.transport,
    required this.sessionId,
    required this.cwd,
    required List<Map<String, Object?>> models,
    required List<Map<String, Object?>> configOptions,
    required List<Map<String, Object?>> modes,
  }) : _models = models,
       _configOptions = configOptions,
       _modes = modes;

  /// Opens a fresh conversation (`session/new`).
  ///
  /// [onMessage] sees every frame of the creation stream — the server pushes
  /// `session_info_update`, `config_option_update` and
  /// `available_commands_update` before the result.
  static Future<CodeBuddySession> create({
    required AcpTransport transport,
    required String cwd,
    void Function(AcpIncoming message)? onMessage,
  }) async {
    var streamed = const <Map<String, Object?>>[];
    final answer = await transport.request(
      'session/new',
      {'cwd': cwd, 'mcpServers': <Object?>[]},
      onMessage: (message) {
        final options = _optionsFromUpdate(message);
        if (options.isNotEmpty) streamed = options;
        onMessage?.call(message);
      },
    );
    final result = answer.value;
    final sessionId = result['sessionId'];
    if (sessionId is! String || sessionId.isEmpty) {
      throw const CodeBuddyAcpException('session-failed', 'session/new: no sessionId in the answer');
    }
    return CodeBuddySession._(
      transport: transport,
      sessionId: sessionId,
      cwd: cwd,
      models: _modelsOf(result),
      // The creation stream's config_option_update is newer than the answer.
      configOptions: streamed.isNotEmpty ? streamed : _optionsOf(result),
      modes: _listOf(result['modes']),
    );
  }

  /// Attaches an existing conversation (`session/load`).
  ///
  /// The stream carries the history replay (`historyReplay: start`, the
  /// chunks, `historyReplay: end`); [onMessage] sees all of it, so the caller
  /// can render the past from here or from `GET /sessions/<id>/replay`.
  static Future<CodeBuddySession> load({
    required AcpTransport transport,
    required String sessionId,
    required String cwd,
    void Function(AcpIncoming message)? onMessage,
  }) async {
    var streamed = const <Map<String, Object?>>[];
    final answer = await transport.request(
      'session/load',
      {'sessionId': sessionId, 'cwd': cwd, 'mcpServers': <Object?>[]},
      onMessage: (message) {
        final options = _optionsFromUpdate(message);
        if (options.isNotEmpty) streamed = options;
        onMessage?.call(message);
      },
    );
    final result = answer.value;
    return CodeBuddySession._(
      transport: transport,
      sessionId: sessionId,
      cwd: cwd,
      models: _modelsOf(result),
      configOptions: streamed.isNotEmpty ? streamed : _optionsOf(result),
      modes: _listOf(result['modes']),
    );
  }

  final AcpTransport transport;
  final String sessionId;
  final String cwd;

  final List<Map<String, Object?>> _models;
  List<Map<String, Object?>> _configOptions;
  final List<Map<String, Object?>> _modes;
  bool _running = false;

  /// `models.availableModels` from the creation answer.
  List<Map<String, Object?>> get models => List.unmodifiable(_models);

  /// Every config option (`model`, `mode`, …) with its current value.
  List<Map<String, Object?>> get configOptions => List.unmodifiable(_configOptions);

  /// Permission modes the server offers.
  List<Map<String, Object?>> get modes => List.unmodifiable(_modes);

  /// True between a prompt going out and its response arriving.
  bool get running => _running;

  /// `configId`'s current value, or null when the server did not send it.
  String? valueOf(String configId) {
    for (final option in _configOptions) {
      if (option['id'] == configId) {
        final value = option['currentValue'];
        return value is String ? value : null;
      }
    }
    return null;
  }

  String? get model => valueOf('model');
  String? get mode => valueOf('mode');

  /// `session/set_config_option`; the answer replaces the cached options.
  Future<void> setConfig(String configId, String value) async {
    final answer = await transport.request('session/set_config_option', {
      'sessionId': sessionId,
      'configId': configId,
      'value': value,
    });
    final options = _optionsOf(answer.value);
    if (options.isNotEmpty) _configOptions = options;
  }

  Future<void> setModel(String modelId) => setConfig('model', modelId);

  Future<void> setMode(String mode) => setConfig('mode', mode);

  /// Runs one turn. [blocks] are ACP content blocks (`text`, `image`, …);
  /// [text] is the shorthand for a single text block.
  ///
  /// [onMessage] receives every frame of the turn — `session/update`,
  /// `session/request_permission` — in arrival order. Config and phase
  /// updates are folded into this session first.
  Future<AcpResponse> prompt({
    String? text,
    List<Map<String, Object?>>? blocks,
    void Function(AcpIncoming message)? onMessage,
    Duration timeout = const Duration(minutes: 30),
  }) async {
    final content = blocks ?? [if (text != null) {'type': 'text', 'text': text}];
    if (content.isEmpty) {
      throw ArgumentError('prompt needs text or blocks');
    }
    _running = true;
    try {
      return await transport.request(
        'session/prompt',
        {'sessionId': sessionId, 'prompt': content},
        timeout: timeout,
        onMessage: (message) {
          _fold(message);
          onMessage?.call(message);
        },
      );
    } finally {
      _running = false;
    }
  }

  /// `session/cancel` (a notification; the turn answers `stopReason:
  /// cancelled`).
  Future<void> cancel() => transport.notify('session/cancel', {'sessionId': sessionId});

  /// Answers a permission request this session forwarded.
  Future<void> selectPermissionOption(Object? requestId, String optionId) =>
      transport.selectOption(requestId, optionId);

  Future<void> cancelPermission(Object? requestId) => transport.cancelPermission(requestId);

  void _fold(AcpIncoming message) {
    final options = _optionsFromUpdate(message);
    if (options.isNotEmpty) {
      _configOptions = options;
      return;
    }
    if (message.method != 'session/update') return;
    final update = message.params['update'];
    if (update is! Map) return;
    switch (update['sessionUpdate']) {
      case 'session_info_update':
        final meta = update['_meta'];
        if (meta is Map) {
          final phase = meta['codebuddy.ai/agentPhase'];
          if (phase is Map && phase['phase'] == 'idle') _running = false;
        }
    }
  }

  /// The `configOptions` a `config_option_update` carries, or empty.
  static List<Map<String, Object?>> _optionsFromUpdate(AcpIncoming message) {
    if (message.method != 'session/update') return const [];
    final update = message.params['update'];
    if (update is! Map || update['sessionUpdate'] != 'config_option_update') return const [];
    return _listOf(update['configOptions']);
  }

  static List<Map<String, Object?>> _modelsOf(Map<String, Object?> result) {
    final models = result['models'];
    if (models is Map) return _listOf(models['availableModels']);
    return const [];
  }

  static List<Map<String, Object?>> _optionsOf(Map<String, Object?> result) => _listOf(result['configOptions']);

  static List<Map<String, Object?>> _listOf(Object? value) {
    if (value is! List) return const [];
    return [
      for (final entry in value)
        if (entry is Map) {for (final e in entry.entries) '${e.key}': e.value},
    ];
  }
}
