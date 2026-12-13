import 'package:dsh_codebuddy/dsh_codebuddy.dart';
import 'package:dsh_client/dsh_client.dart' show SessionLogEvent, AssistantMessageEvent, ToolResultEvent;
import 'package:test/test.dart';

/// Payloads trimmed from a real 2.189.0 turn (see docs/DSH-S3-垫片.md §2).
Map<String, Object?> thought(String id, String text) => {
  'sessionUpdate': 'agent_thought_chunk',
  'content': {'type': 'text', 'text': text},
  '_meta': {'codebuddy.ai/messageId': id},
};

Map<String, Object?> text(String id, String text) => {
  'sessionUpdate': 'agent_message_chunk',
  'content': {'type': 'text', 'text': text},
  'messageId': id,
};

Map<String, Object?> toolCall(String callId, {Map<String, Object?>? input, String status = 'pending'}) => {
  'sessionUpdate': 'tool_call',
  'toolCallId': callId,
  'title': '`echo hello`',
  'kind': 'execute',
  'status': status,
  'rawInput': input ?? const {},
  '_meta': {'codebuddy.ai/toolName': 'Bash'},
};

Map<String, Object?> toolUpdate(String callId, String status, {String? output}) => {
  'sessionUpdate': 'tool_call_update',
  'toolCallId': callId,
  'status': status,
  if (output != null) 'rawOutput': {'type': 'text', 'text': output},
};

void main() {
  test('live turn: turn/start, user/message, one assistant message', () {
    final t = SessionTranslator();
    final events = <Map<String, Object?>>[];

    events.addAll(t.beginTurn(text: '只回复 ok'));
    events.addAll(t.add(thought('a1', 'Simple task.')));
    events.addAll(t.add(text('a1', 'ok')));
    events.addAll(t.endTurn(stopReason: 'end_turn'));

    expect(_types(events), [
      'turn/start',
      'user/message',
      'step/start',
      'assistant/message',
      'step/end',
      'turn/end',
    ]);

    final assistant = SessionLogEvent.fromJson(events[3]) as AssistantMessageEvent;
    expect(assistant.turn, 1);
    expect(assistant.step, 1);
    expect(assistant.message.parts.map((p) => p.runtimeType.toString()), ['ReasoningPart', 'TextPart']);
    expect(assistant.message.text, 'ok');
    expect(assistant.message.id, 'a1');

    expect(_data(events.last)['reason'], {'kind': 'completed'});
  });

  test('a tool call closes the step that produced it, then step 2 follows', () {
    final t = SessionTranslator();
    final events = <Map<String, Object?>>[];

    events.addAll(t.beginTurn(text: 'run it'));
    events.addAll(t.add(thought('a1', 'run echo')));
    events.addAll(t.add(toolCall('c1', input: {'command': 'echo hello'})));
    events.addAll(t.add(text('a2', 'hello')));
    events.addAll(t.endTurn(stopReason: 'end_turn'));

    expect(_types(events), [
      'turn/start',
      'user/message',
      'step/start',
      'assistant/message',
      'step/end',
      'tool/call',
      'step/start',
      'assistant/message',
      'step/end',
      'turn/end',
    ]);

    final call = _data(events[5]);
    expect(call['callId'], 'c1');
    expect(call['name'], 'Bash');
    expect(call['arguments'], '{"command":"echo hello"}');
    expect(call['step'], 1);

    final second = SessionLogEvent.fromJson(events[7]) as AssistantMessageEvent;
    expect(second.step, 2);
    expect(second.message.text, 'hello');
  });

  test('tool lifecycle: announcement ignored, call once, result once', () {
    final t = SessionTranslator();
    final events = <Map<String, Object?>>[];

    events.addAll(t.beginTurn(text: 'run it'));
    // The server announces the call before its arguments exist.
    events.addAll(t.add(toolCall('c1', status: 'in_progress')));
    expect(_types(events), ['turn/start', 'user/message']);

    events.addAll(t.add(toolCall('c1', input: {'command': 'echo hello'})));
    expect(_types(events), ['turn/start', 'user/message', 'tool/call']);

    events.addAll(t.add(toolUpdate('c1', 'completed', output: 'Stdout: hello\n')));
    events.addAll(t.add(toolUpdate('c1', 'completed', output: 'again')));
    expect(_types(events).where((type) => type == 'tool/result'), hasLength(1));

    final result = SessionLogEvent.fromJson(events.last) as ToolResultEvent;
    expect(result.message.text, 'Stdout: hello\n');
    expect(result.failure, isNull);
    expect(result.message.toolCallId, 'c1');
  });

  test('failed tool: isError and the raw output still land', () {
    final t = SessionTranslator();
    final events = <Map<String, Object?>>[];
    events.addAll(t.beginTurn(text: 'run it'));
    events.addAll(t.add(toolCall('c1', input: {'command': 'nope'})));
    events.addAll(
      t.add({
        'sessionUpdate': 'tool_call_update',
        'toolCallId': 'c1',
        'status': 'failed',
        'rawOutput': {'type': 'text', 'text': 'exit 1'},
        '_meta': {
          'codebuddy.ai/rawResponse': {'tool_error_code': '1'},
        },
      }),
    );

    final result = SessionLogEvent.fromJson(events.last) as ToolResultEvent;
    expect(result.message.isError, isTrue);
    expect(result.message.text, 'exit 1');
  });

  test('usage_update lands on the message it names', () {
    final t = SessionTranslator();
    final events = <Map<String, Object?>>[];
    events.addAll(t.beginTurn(text: 'hi'));
    events.addAll(t.add(text('a1', 'ok')));
    events.addAll(
      t.add({
        'sessionUpdate': 'usage_update',
        'used': 32548,
        'size': 200000,
        '_meta': {
          'codebuddy.ai/messageId': 'a1',
          'codebuddy.ai/usage': {
            'prompt_tokens': 32548,
            'completion_tokens': 3,
            'total_tokens': 32551,
            'prompt_tokens_details': {'cached_tokens': 128},
          },
        },
      }),
    );
    events.addAll(t.endTurn(stopReason: 'end_turn'));

    final assistant = SessionLogEvent.fromJson(events.firstWhere((e) => e['type'] == 'assistant/message')) as AssistantMessageEvent;
    expect(assistant.usage?.inputTokens, 32548);
    expect(assistant.usage?.outputTokens, 3);
    expect(assistant.usage?.cacheReadTokens, 128);
  });

  test('title: emitted once per distinct value', () {
    final t = SessionTranslator();
    final events = <Map<String, Object?>>[];
    events.addAll(t.beginTurn(text: 'hi'));
    events.addAll(t.add({'sessionUpdate': 'session_info_update', 'title': '只回复 ok'}));
    events.addAll(t.add({'sessionUpdate': 'session_info_update', 'title': '只回复 ok'}));
    events.addAll(t.add({'sessionUpdate': 'session_info_update', 'title': '新标题'}));

    expect(_types(events), ['turn/start', 'user/message', 'session/title', 'session/title']);
    expect(_data(events[2])['title'], '只回复 ok');
    expect(_data(events[3])['title'], '新标题');
  });

  test('replay: the recorded sequence folds into one readable turn', () {
    // The 8 events GET /sessions/<id>/replay returned for one real turn.
    final replay = <Map<String, Object?>>[
      {'sessionUpdate': 'session_info_update'},
      {'sessionUpdate': 'session_info_update'},
      {
        'sessionUpdate': 'user_message_chunk',
        'messageId': 'u1',
        'content': {'type': 'text', 'text': '用 Bash 运行 echo hello'},
      },
      thought('a1', 'Simple task. Run echo hello.'),
      toolCall('c1', input: {'command': 'echo hello', 'description': 'Run echo hello'}),
      toolUpdate('c1', 'completed', output: 'Stdout: hello\n'),
      text('a2', 'hello'),
      {'sessionUpdate': 'session_info_update'},
    ];

    final t = SessionTranslator();
    final events = <Map<String, Object?>>[];
    for (final update in replay) {
      events.addAll(t.add(update));
    }
    events.addAll(t.finish());

    expect(_types(events), [
      'turn/start',
      'user/message',
      'step/start',
      'assistant/message',
      'step/end',
      'tool/call',
      'tool/result',
      'step/start',
      'assistant/message',
      'step/end',
      'turn/end',
    ]);
    expect(_data(events[1])['id'], 'u1');
    expect(_data(events[1])['content'], [
      {'type': 'text', 'text': '用 Bash 运行 echo hello'},
    ]);
  });

  test('replay: a second user message opens the next turn', () {
    final t = SessionTranslator();
    final events = <Map<String, Object?>>[];
    events.addAll(t.add({
      'sessionUpdate': 'user_message_chunk',
      'messageId': 'u1',
      'content': {'type': 'text', 'text': 'first'},
    }));
    events.addAll(t.add(text('a1', 'one')));
    events.addAll(t.add({
      'sessionUpdate': 'user_message_chunk',
      'messageId': 'u2',
      'content': {'type': 'text', 'text': 'second'},
    }));
    events.addAll(t.finish());

    expect(_types(events), [
      'turn/start',
      'user/message',
      'step/start',
      'assistant/message',
      'step/end',
      'turn/end',
      'turn/start',
      'user/message',
      'turn/end',
    ]);
    expect(_data(events[5])['turn'], 1);
    expect(_data(events[6])['turn'], 2);
    expect(_data(events[7])['id'], 'u2');
  });

  test('cancelled: turn/end says aborted by the user', () {
    final t = SessionTranslator();
    final events = <Map<String, Object?>>[];
    events.addAll(t.beginTurn(text: 'sleep 30'));
    events.addAll(t.endTurn(stopReason: 'cancelled'));

    expect(_data(events.last)['reason'], {
      'kind': 'aborted',
      'reason': {'kind': 'user'},
    });
  });

  test('seq increases by one and survives a restart at a given base', () {
    final t = SessionTranslator(startSeq: 40, startTurn: 3);
    final events = <Map<String, Object?>>[];
    events.addAll(t.beginTurn(text: 'hi'));
    events.addAll(t.add(text('a1', 'ok')));
    events.addAll(t.endTurn(stopReason: 'end_turn'));

    expect(events.map((e) => e['seq']), [40, 41, 42, 43, 44, 45]);
    expect(_data(events.first)['turn'], 4);
  });
}

List<String> _types(List<Map<String, Object?>> events) => [for (final e in events) e['type'] as String];

Map<String, Object?> _data(Map<String, Object?> event) => event['data'] as Map<String, Object?>;
