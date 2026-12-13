import 'dart:async';

import 'package:dsh_codebuddy/dsh_codebuddy.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:test/test.dart';

import 'fake_gateway.dart';

void main() {
  late FakeGateway gateway;
  late CodeBuddyCarrier carrier;
  late DshClient client;

  setUp(() async {
    gateway = await FakeGateway.start();
    carrier = CodeBuddyCarrier(baseUrl: gateway.baseUrl);
    client = DshClient.withCarrier(carrier, muxOptions: const MuxOptions(autoReconnect: false));
  });

  tearDown(() async {
    await client.close();
    await gateway.close();
  });

  test(r'the mux reaches ready through $events', () async {
    final generation = await client.mux.ready();
    expect(generation.clientId, startsWith('codebuddy-'));
    expect(generation.home, '/root');
  });

  test('session/list: rows become SessionSummary', () async {
    gateway.sessionsData = {
      'sessions': [
        {
          'id': 's1',
          'name': 'First',
          'cwd': '/tmp',
          'messageCount': 4,
          'updatedAt': 1797163379741.9,
        },
        {'id': 's2', 'name': '', 'cwd': '/tmp', 'messageCount': 0, 'updatedAt': 1797163000000},
      ],
    };

    final sessions = await client.listSessions();

    expect(sessions.map((s) => s.sessionId), ['s1', 's2']);
    expect(sessions.first.projections.title, 'First');
    expect(sessions.first.updatedAt.millisecondsSinceEpoch, 1797163379742);
    expect(sessions.first.blank, isFalse);
    expect(sessions.last.blank, isTrue);
  });

  test('session/create: session/new, then an added event', () async {
    _answerSessionNew(gateway, 's1');
    // `api-session/added` goes out on `$events`; the mux must be up first.
    await client.mux.ready();
    final added = <HostEvent>[];
    final subscription = client.hostEvents.listen(added.add);
    addTearDown(subscription.cancel);

    final created = await client.createSession(cwd: '/tmp');

    expect(created.sessionId, 's1');
    await _until(() => added.whereType<SessionAddedEvent>().isNotEmpty);
    expect((added.whereType<SessionAddedEvent>().single).summary.sessionId, 's1');
    expect(gateway.acpBodies.map((b) => b['method']), contains('session/new'));
  });

  test('prompt + follow + approval: one turn end to end', () async {
    _answerSessionNew(gateway, 's1');
    await client.createSession(cwd: '/tmp');

    final events = <DshEvent>[];
    final turnEnded = Completer<void>();
    final subscription = client.watch('s1').listen((event) {
      // The snapshot carries the history as one event; flatten it the way the
      // app's transcript does.
      if (event is SessionSnapshotEvent) {
        events.addAll(event.events);
      } else {
        events.add(event);
      }
      if (event is TurnEndedEvent && !turnEnded.isCompleted) turnEnded.complete();
      if (event is ApprovalRequestedEvent) {
        unawaited(client.respondApproval(event.request, ApprovalDecision.allowOnce));
      }
    });
    addTearDown(subscription.cancel);

    gateway.onAcp = (fake, response, body) async {
      if (body['method'] != 'session/prompt') {
        await fake.sse(response, [
          FakeGateway.frame({
            'jsonrpc': '2.0',
            'id': body['id'],
            'result': {'configOptions': <Object?>[]},
          }),
        ]);
        return;
      }
      await FakeGateway.beginSse(response);
      await FakeGateway.push(
        response,
        FakeGateway.frame({
          'jsonrpc': '2.0',
          'method': 'session/update',
          'params': {
            'sessionId': 's1',
            'update': {
              'sessionUpdate': 'tool_call',
              'toolCallId': 'c1',
              'status': 'pending',
              'rawInput': {'command': 'echo hello'},
              '_meta': {'codebuddy.ai/toolName': 'Bash'},
            },
          },
        }),
      );
      await FakeGateway.push(
        response,
        FakeGateway.frame({
          'jsonrpc': '2.0',
          'id': 0,
          'method': 'session/request_permission',
          'params': {
            'sessionId': 's1',
            'options': [
              {'kind': 'allow_once', 'name': 'Allow', 'optionId': 'allow'},
              {'kind': 'reject_once', 'name': 'Reject', 'optionId': 'reject'},
            ],
            'toolCall': {
              'toolCallId': 'c1',
              'rawInput': {'command': 'echo hello'},
              '_meta': {'codebuddy.ai/toolName': 'Bash'},
            },
          },
        }),
      );
      // Hold the turn open until the app answers through $events/result.
      await fake.responsePosted.future;
      await FakeGateway.push(
        response,
        FakeGateway.frame({
          'jsonrpc': '2.0',
          'method': 'session/update',
          'params': {
            'sessionId': 's1',
            'update': {
              'sessionUpdate': 'tool_call_update',
              'toolCallId': 'c1',
              'status': 'completed',
              'rawOutput': {'type': 'text', 'text': 'Stdout: hello\n'},
            },
          },
        }),
      );
      await FakeGateway.push(
        response,
        FakeGateway.frame({
          'jsonrpc': '2.0',
          'method': 'session/update',
          'params': {
            'sessionId': 's1',
            'update': {
              'sessionUpdate': 'agent_message_chunk',
              'messageId': 'a2',
              'content': {'type': 'text', 'text': 'hello'},
            },
          },
        }),
      );
      await FakeGateway.push(
        response,
        FakeGateway.frame({
          'jsonrpc': '2.0',
          'id': body['id'],
          'result': {'stopReason': 'end_turn'},
        }),
      );
      await response.close();
    };

    final requestId = await client.prompt('s1', 'run it');
    await turnEnded.future.timeout(const Duration(seconds: 10));

    final log = events.whereType<SessionLogEvent>().toList();
    // The model produced only a tool call, so there is no assistant message
    // (and no step) for that first step — the tool card is the whole step.
    expect(log.map((e) => e.type), [
      'turn/start',
      'user/message',
      'tool/call',
      'approval/asked',
      'approval/decided',
      'tool/result',
      'step/start',
      'assistant/message',
      'step/end',
      'turn/end',
    ]);
    expect(log.whereType<ToolResultEvent>().single.message.text, 'Stdout: hello\n');
    expect(log.whereType<AssistantMessageEvent>().last.message.text, 'hello');
    expect(events.whereType<ApprovalRequestedEvent>().single.request.toolName, 'Bash');
    // The app settles its optimistic row by `source.rpcId`; ACP never echoes
    // the prompt id, so the carrier must put it on the user message.
    expect(log.whereType<UserMessageEvent>().single.message.source.requestId, requestId);
  });

  test('session/page: a stored session replays through the translator', () async {
    gateway.replayData = {
      'sessionId': 's1',
      'cwd': '/tmp',
      'events': [
        {
          'type': 'sessionUpdate',
          'update': {
            'sessionUpdate': 'user_message_chunk',
            'messageId': 'u1',
            'content': {'type': 'text', 'text': 'hi'},
          },
        },
        {
          'type': 'sessionUpdate',
          'update': {
            'sessionUpdate': 'agent_message_chunk',
            'messageId': 'a1',
            'content': {'type': 'text', 'text': 'ok'},
          },
        },
      ],
    };

    final page = await client.history('s1', throughSeq: 100);

    expect(page.events.map((e) => e.type), [
      'turn/start',
      'user/message',
      'step/start',
      'assistant/message',
      'step/end',
      'turn/end',
    ]);
    expect(page.hasMore, isFalse);
  });

  test('session/follow: a stored session loads, then snapshots its history', () async {
    gateway.sessionsData = {
      'sessions': [
        {'id': 's1', 'name': 'Stored', 'cwd': '/tmp', 'messageCount': 2, 'updatedAt': 1797163379741.9},
      ],
    };
    gateway.onAcp = (fake, response, body) async {
      if (body['method'] != 'session/load') {
        await fake.sse(response, [
          FakeGateway.frame({'jsonrpc': '2.0', 'id': body['id'], 'result': <String, Object?>{}}),
        ]);
        return;
      }
      await FakeGateway.beginSse(response);
      for (final update in [
        {
          'sessionUpdate': 'user_message_chunk',
          'content': {'type': 'text', 'text': 'hi'},
          'messageId': 'u1',
        },
        {
          'sessionUpdate': 'agent_message_chunk',
          'content': {'type': 'text', 'text': 'hello'},
          'messageId': 'a1',
        },
      ]) {
        await FakeGateway.push(
          response,
          FakeGateway.frame({
            'jsonrpc': '2.0',
            'method': 'session/update',
            'params': {'sessionId': 's1', 'update': update},
          }),
        );
      }
      await FakeGateway.push(
        response,
        FakeGateway.frame({
          'jsonrpc': '2.0',
          'id': body['id'],
          'result': {'configOptions': <Object?>[]},
        }),
      );
      await response.close();
    };

    final events = <DshEvent>[];
    final subscription = client.watch('s1').listen(events.add);
    addTearDown(subscription.cancel);

    await _until(() => events.whereType<SessionSnapshotEvent>().isNotEmpty);
    final snapshot = events.whereType<SessionSnapshotEvent>().single;
    expect(snapshot.events.whereType<AssistantMessageEvent>().single.message.text, 'hello');
    expect(gateway.requests, contains('POST /api/v1/acp'));
  });

  test('an unserved endpoint is refused without a throw', () async {
    await expectLater(
      client.rpc.call('workspace/list'),
      throwsA(isA<DshRemoteException>().having((e) => e.code, 'code', 'unavailable')),
    );
  });
}

void _answerSessionNew(FakeGateway gateway, String sessionId) {
  gateway.onAcp = (fake, response, body) async {
    if (body['method'] == 'session/new') {
      await fake.sse(response, [
        FakeGateway.frame({
          'jsonrpc': '2.0',
          'id': body['id'],
          'result': {
            'sessionId': sessionId,
            'models': {
              'availableModels': [
                {'modelId': 'fast-model', 'name': 'Fast'},
              ],
            },
            'configOptions': [
              {'id': 'model', 'currentValue': 'default-model'},
              {'id': 'mode', 'currentValue': 'default'},
            ],
          },
        }),
      ]);
      return;
    }
    await fake.sse(response, [
      FakeGateway.frame({
        'jsonrpc': '2.0',
        'id': body['id'],
        'result': <String, Object?>{},
      }),
    ]);
  };
}

Future<void> _until(bool Function() condition, {Duration timeout = const Duration(seconds: 5)}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) throw TimeoutException('condition not met');
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}
