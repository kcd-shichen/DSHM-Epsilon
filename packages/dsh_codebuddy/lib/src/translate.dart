/// Turns CodeBuddy's ACP `sessionUpdate` frames into the session-log events
/// the app's `ChatTranscript` already reads.
///
/// Both sources feed this one translator: `GET /sessions/<id>/replay` returns
/// the same `sessionUpdate` objects a live turn streams, so history and live
/// differ only in who calls [beginTurn].
///
/// What ACP gives and what DSH needs (measured on 2.189.0, see
/// `docs/DSH-S3-垫片.md` §6):
/// * `agent_message_chunk` / `agent_thought_chunk` carry `messageId` (top-level
///   on text, `_meta["codebuddy.ai/messageId"]` on thought); one id is one
///   model call, which is DSH's *step*.
/// * `tool_call` arrives twice: an announcement with empty `rawInput`, then
///   the real one with arguments; the call is emitted once, on the first
///   frame that has arguments (or a terminal status).
/// * `tool_call_update` with `status: completed` closes it; `rawOutput.text`
///   is the output.
/// * `usage_update` carries per-message tokens in
///   `_meta["codebuddy.ai/usage"]` keyed by `codebuddy.ai/messageId`.
/// * `session_info_update.title` is the conversation title.
///
/// DSH needs and ACP lacks: `turn/start|end`, `step/start|end`, `user/message`
/// for a live prompt (the server does not echo it), and approval events. Those
/// are synthesized here.
library;

import 'dart:convert';

/// One conversation's ACP frames → DSH session-log events.
///
/// The translator owns `seq` (monotonic, starting at [startSeq]) and the turn
/// counter, so replaying the same history twice yields the same numbers.
class SessionTranslator {
  SessionTranslator({int startSeq = 0, int startTurn = 0})
    : _seq = startSeq,
      turn = startTurn;

  int _seq;
  int turn;
  int step = 0;

  bool _open = false;
  bool _stepOpen = false;
  bool _turnHasUser = false;

  _Message? _user;
  _Message? _assistant;
  final Map<String, _Tool> _tools = {};
  final Map<String, Map<String, Object?>> _usage = {};
  String? _title;

  /// The next `seq` this translator will hand out.
  int get nextSeq => _seq;

  /// Starts a turn. [text] is the prompt the app just sent — ACP does not echo
  /// it, so live turns pass it; replay passes null and gets the text from
  /// `user_message_chunk`.
  List<Map<String, Object?>> beginTurn({String? text, String? id, String? rpcId, DateTime? time}) {
    final at = time ?? DateTime.now();
    final out = <Map<String, Object?>>[];
    if (_open) out.addAll(endTurn(time: at));
    turn++;
    step = 0;
    _open = true;
    _turnHasUser = text != null;
    out.add(_event('turn/start', {'turn': turn}, at));
    if (text != null) {
      out.add(
        _event('user/message', {
          'content': [
            {'type': 'text', 'text': text},
          ],
          'source': {'kind': 'user', 'rpcId': ?rpcId},
          'role': 'user',
          'id': id ?? 'user-$turn',
        }, at, extra: {'surfaceOp': 'append'}),
      );
    }
    return out;
  }

  /// One `session/update` payload (the `update` object, not the envelope).
  List<Map<String, Object?>> add(Map<String, Object?> update, {DateTime? time}) {
    final at = time ?? _timeOf(update) ?? DateTime.now();
    switch (update['sessionUpdate']) {
      case 'user_message_chunk':
        return _userChunk(update, at);
      case 'agent_message_chunk':
      case 'agent_thought_chunk':
        return _assistantChunk(update, at);
      case 'tool_call':
      case 'tool_call_update':
        return _tool(update, at);
      case 'usage_update':
        _rememberUsage(update);
        return const [];
      case 'session_info_update':
        return _info(update, at);
      default:
        return const [];
    }
  }

  /// Closes the open turn. [stopReason] is the `session/prompt` answer's
  /// `stopReason` (`end_turn`, `cancelled`, …); [error] is set when the turn
  /// failed with a JSON-RPC error instead.
  List<Map<String, Object?>> endTurn({
    String? stopReason,
    String? errorCode,
    String? errorMessage,
    DateTime? time,
  }) {
    if (!_open) return const [];
    final at = time ?? DateTime.now();
    final out = <Map<String, Object?>>[];
    out.addAll(_flushUser(at));
    out.addAll(_flushAssistant(at));
    _open = false;
    out.add(_event('turn/end', {'turn': turn, 'reason': _reason(stopReason, errorCode, errorMessage)}, at));
    return out;
  }

  /// End of a replay: closes whatever is still open as a completed turn.
  List<Map<String, Object?>> finish({DateTime? time}) => endTurn(time: time);

  /// `session/request_permission` → `approval/asked`.
  Map<String, Object?> approvalAsked({
    required String id,
    required String toolName,
    String? callId,
    String? reason,
    DateTime? time,
  }) => _event('approval/asked', {
    'id': id,
    'toolName': toolName,
    'callId': ?callId,
    'reason': ?reason,
  }, time ?? DateTime.now());

  /// The answer → `approval/decided`. [outcome] uses DSH's vocabulary:
  /// `allowed-once`, `rejected`, `cancelled`.
  Map<String, Object?> approvalDecided({
    required String id,
    required String outcome,
    DateTime? time,
  }) => _event('approval/decided', {'id': id, 'outcome': outcome}, time ?? DateTime.now());

  // --- frames -------------------------------------------------------------

  List<Map<String, Object?>> _userChunk(Map<String, Object?> update, DateTime at) {
    final out = <Map<String, Object?>>[];
    final id = _messageIdOf(update);
    // Chunks of the same message continue it; anything else is a new prompt,
    // and a prompt after a turn's user message opens the next turn.
    final continuation = _user != null && (id == null || _user!.id == id);
    if (!continuation && _turnHasUser) {
      out.addAll(_flushUser(at));
      out.addAll(endTurn(time: at));
    }
    if (!_open) out.addAll(beginTurn(time: at));
    _user ??= _Message(id ?? 'user-$turn', at);
    _user!.text.write(_textOf(update));
    _turnHasUser = true;
    return out;
  }

  List<Map<String, Object?>> _assistantChunk(Map<String, Object?> update, DateTime at) {
    final out = <Map<String, Object?>>[];
    out.addAll(_flushUser(at));
    final id = _messageIdOf(update);
    if (id != null && _assistant != null && _assistant!.id != id) {
      out.addAll(_flushAssistant(at));
    }
    if (_assistant == null) {
      step++;
      _assistant = _Message(id ?? 'asst-$turn-$step', at);
    }
    final text = _textOf(update);
    if (update['sessionUpdate'] == 'agent_thought_chunk') {
      _assistant!.reasoning.write(text);
    } else {
      _assistant!.text.write(text);
    }
    return out;
  }

  List<Map<String, Object?>> _tool(Map<String, Object?> update, DateTime at) {
    final out = <Map<String, Object?>>[];
    final callId = update['toolCallId'];
    if (callId is! String || callId.isEmpty) return out;
    final status = update['status'];
    final terminal = _isTerminal(status);
    final rawInput = update['rawInput'];
    final hasArguments = rawInput is Map && rawInput.isNotEmpty;

    var known = _tools[callId];
    if (known == null && (hasArguments || terminal)) {
      out.addAll(_flushUser(at));
      out.addAll(_flushAssistant(at));
      if (step == 0) step = 1;
      final call = _Tool(callId, _toolNameOf(update), at);
      _tools[callId] = call;
      known = call;
      call.callSeq = _seq;
      out.add(
        _event('tool/call', {
          'turn': turn,
          'step': step,
          'callId': callId,
          'name': call.name,
          'arguments': jsonEncode(rawInput is Map ? rawInput : const <String, Object?>{}),
        }, at, extra: {'surfaceOp': 'append'}),
      );
    }

    if (terminal && known != null && !known.closed) {
      known.closed = true;
      out.addAll(_flushAssistant(at));
      out.add(
        _event('tool/result', {
          'turn': turn,
          'step': step,
          'message': {
            'role': 'tool',
            'source': {'kind': 'tool', 'callId': callId},
            'toolCallId': callId,
            'content': [
              {'type': 'text', 'text': _resultTextOf(update)},
            ],
            'isError': _isError(status, update),
            'id': 'tool-$callId',
          },
        }, at, extra: {
          'surfaceOp': 'append',
          if (known.callSeq != null) 'sourceEventSeqs': [known.callSeq],
        }),
      );
    }
    return out;
  }

  List<Map<String, Object?>> _info(Map<String, Object?> update, DateTime at) {
    final title = update['title'];
    if (title is! String || title.trim().isEmpty || title == _title) return const [];
    _title = title;
    return [
      _event('session/title', {
        'title': title,
        'messageSeqs': const <int>[],
        'source': {'kind': 'user'},
      }, at),
    ];
  }

  void _rememberUsage(Map<String, Object?> update) {
    final meta = update['_meta'];
    if (meta is! Map) return;
    final usage = meta['codebuddy.ai/usage'];
    final messageId = meta['codebuddy.ai/messageId'];
    if (usage is! Map || messageId is! String || messageId.isEmpty) return;
    final promptDetails = usage['prompt_tokens_details'];
    _usage[messageId] = {
      'inputTokens': _int(usage['prompt_tokens']),
      'outputTokens': _int(usage['completion_tokens']),
      if (usage['total_tokens'] case final int total) 'totalTokens': total,
      'cacheReadTokens': promptDetails is Map ? _int(promptDetails['cached_tokens']) : 0,
      'cacheWriteTokens': 0,
    };
  }

  // --- flushing -----------------------------------------------------------

  List<Map<String, Object?>> _flushUser(DateTime at) {
    final user = _user;
    if (user == null) return const [];
    _user = null;
    if (user.text.isEmpty) return const [];
    return [
      _event('user/message', {
        'content': [
          {'type': 'text', 'text': user.text.toString()},
        ],
        'source': {'kind': 'user'},
        'role': 'user',
        'id': user.id,
      }, user.at, extra: {'surfaceOp': 'append'}),
    ];
  }

  List<Map<String, Object?>> _flushAssistant(DateTime at) {
    final assistant = _assistant;
    if (assistant == null) return const [];
    _assistant = null;
    final parts = <Map<String, Object?>>[
      if (assistant.reasoning.isNotEmpty) {'type': 'reasoning', 'text': assistant.reasoning.toString()},
      if (assistant.text.isNotEmpty) {'type': 'text', 'text': assistant.text.toString()},
    ];
    if (parts.isEmpty) return const [];
    final out = <Map<String, Object?>>[];
    if (!_stepOpen) {
      _stepOpen = true;
      out.add(_event('step/start', {'turn': turn, 'step': step}, assistant.at));
    }
    out.add(
      _event('assistant/message', {
        'turn': turn,
        'step': step,
        'message': {'role': 'assistant', 'content': parts, 'source': {'kind': 'model'}, 'id': assistant.id},
        'usage': ?_usage[assistant.id],
      }, assistant.at, extra: {'surfaceOp': 'append'}),
    );
    _stepOpen = false;
    out.add(_event('step/end', {'turn': turn, 'step': step}, assistant.at));
    return out;
  }

  // --- helpers ------------------------------------------------------------

  Map<String, Object?> _event(
    String type,
    Map<String, Object?> data,
    DateTime at, {
    Map<String, Object?> extra = const {},
  }) => {'type': type, 'seq': _seq++, 'time': at.millisecondsSinceEpoch, 'data': data, ...extra};

  Map<String, Object?> _reason(String? stopReason, String? errorCode, String? errorMessage) {
    if (errorCode != null || errorMessage != null) {
      return {
        'kind': 'error',
        'error': {
          'code': errorCode ?? 'UNKNOWN',
          'message': errorMessage ?? '',
        },
      };
    }
    return switch (stopReason) {
      'cancelled' => {
        'kind': 'aborted',
        'reason': {'kind': 'user'},
      },
      'max_tokens' => {'kind': 'max-tokens'},
      _ => {'kind': 'completed'},
    };
  }

  static String _textOf(Map<String, Object?> update) {
    final content = update['content'];
    if (content is Map) {
      final text = content['text'];
      if (text is String) return text;
    }
    return '';
  }

  static String? _messageIdOf(Map<String, Object?> update) {
    final direct = update['messageId'];
    if (direct is String && direct.isNotEmpty) return direct;
    final meta = update['_meta'];
    if (meta is Map) {
      final id = meta['codebuddy.ai/messageId'];
      if (id is String && id.isNotEmpty) return id;
    }
    return null;
  }

  static String _toolNameOf(Map<String, Object?> update) {
    final meta = update['_meta'];
    if (meta is Map) {
      final name = meta['codebuddy.ai/toolName'];
      if (name is String && name.isNotEmpty) return name;
    }
    final title = update['title'];
    return title is String && title.isNotEmpty ? title : 'tool';
  }

  static bool _isTerminal(Object? status) => status == 'completed' || status == 'failed' || status == 'error' || status == 'cancelled';

  static bool _isError(Object? status, Map<String, Object?> update) {
    if (status != 'completed') return true;
    final meta = update['_meta'];
    if (meta is Map) {
      final raw = meta['codebuddy.ai/rawResponse'];
      if (raw is Map) {
        if (raw['sandboxDenied'] == true || raw['interrupted'] == true) return true;
        final code = raw['tool_error_code'];
        if (code is String && code != '0') return true;
      }
    }
    return false;
  }

  static String _resultTextOf(Map<String, Object?> update) {
    final raw = update['rawOutput'];
    if (raw is Map) {
      final text = raw['text'];
      if (text is String) return text;
    }
    final content = update['content'];
    if (content is List) {
      final buffer = StringBuffer();
      for (final block in content) {
        if (block is! Map) continue;
        final inner = block['content'];
        if (inner is Map && inner['text'] is String) {
          buffer.write(inner['text']);
        } else if (block['text'] is String) {
          buffer.write(block['text']);
        }
      }
      return buffer.toString();
    }
    return '';
  }

  static int _int(Object? value) => value is int ? value : (value is num ? value.toInt() : 0);

  static DateTime? _timeOf(Map<String, Object?> update) {
    final meta = update['_meta'];
    if (meta is! Map) return null;
    final stamp = meta['timestamp'];
    if (stamp is String) return DateTime.tryParse(stamp);
    if (stamp is num) return DateTime.fromMillisecondsSinceEpoch(stamp.toInt());
    return null;
  }
}

class _Message {
  _Message(this.id, this.at);

  final String id;
  final DateTime at;
  final StringBuffer text = StringBuffer();
  final StringBuffer reasoning = StringBuffer();
}

class _Tool {
  _Tool(this.callId, this.name, this.at);

  final String callId;
  final String name;
  final DateTime at;
  int? callSeq;
  bool closed = false;
}
