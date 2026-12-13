import 'package:dsh_codebuddy/dsh_codebuddy.dart';
import 'package:test/test.dart';

import 'fake_gateway.dart';

void main() {
  late FakeGateway gateway;
  late AcpTransport transport;

  setUp(() async {
    gateway = await FakeGateway.start();
    transport = AcpTransport(baseUrl: gateway.baseUrl);
  });

  tearDown(() async {
    await transport.close();
    await gateway.close();
  });

  /// A session whose creation answered with a minimal result.
  Future<CodeBuddySession> newSession() async {
    final previous = gateway.onAcp;
    gateway.onAcp = (fake, response, body) async {
      await fake.sse(response, [
        FakeGateway.frame({
          'jsonrpc': '2.0',
          'id': body['id'],
          'result': {
            'sessionId': 's1',
            'models': {'availableModels': <Object?>[]},
            'configOptions': [
              {'id': 'model', 'currentValue': 'default-model'},
              {'id': 'mode', 'currentValue': 'default'},
            ],
          },
        }),
      ]);
    };
    try {
      return await CodeBuddySession.create(transport: transport, cwd: '/tmp');
    } finally {
      // The test's own handler takes over from here.
      gateway.onAcp = previous;
    }
  }

  test('create: models from the answer, config from the stream', () async {
    gateway.onAcp = (fake, response, body) async {
      await FakeGateway.beginSse(response);
      await FakeGateway.push(
        response,
        FakeGateway.frame({
          'jsonrpc': '2.0',
          'method': 'session/update',
          'params': {
            'sessionId': 's1',
            'update': {
              'sessionUpdate': 'config_option_update',
              'configOptions': [
                {'id': 'model', 'currentValue': 'fast-model'},
                {'id': 'mode', 'currentValue': 'default'},
              ],
            },
          },
        }),
      );
      await FakeGateway.push(
        response,
        FakeGateway.frame({
          'jsonrpc': '2.0',
          'id': body['id'],
          'result': {
            'sessionId': 's1',
            'models': {
              'availableModels': [
                {'modelId': 'fast-model', 'name': 'Fast'},
              ],
            },
            'configOptions': [
              {'id': 'model', 'currentValue': 'default-model'},
            ],
          },
        }),
      );
      await response.close();
    };

    final session = await CodeBuddySession.create(transport: transport, cwd: '/tmp');

    expect(session.sessionId, 's1');
    expect(session.models, hasLength(1));
    // The stream's config_option_update is newer than the answer's list.
    expect(session.model, 'fast-model');
    expect(session.mode, 'default');
    expect(gateway.acpBodies.map((b) => b['method']), contains('session/new'));
  });

  test('load: history replay reaches the caller in order', () async {
    gateway.onAcp = (fake, response, body) async {
      await FakeGateway.beginSse(response);
      for (final update in [
        {
          'sessionUpdate': 'session_info_update',
          '_meta': {'codebuddy.ai/historyReplay': 'start'},
        },
        {
          'sessionUpdate': 'user_message_chunk',
          'messageId': 'm1',
          'content': {'type': 'text', 'text': 'hi'},
        },
        {
          'sessionUpdate': 'session_info_update',
          '_meta': {'codebuddy.ai/historyReplay': 'end'},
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
          'result': {
            'models': {'availableModels': <Object?>[]},
            'modes': [
              {'id': 'default', 'name': 'Always Ask'},
            ],
            'configOptions': [
              {'id': 'mode', 'currentValue': 'default'},
            ],
          },
        }),
      );
      await response.close();
    };

    final seen = <String>[];
    final session = await CodeBuddySession.load(
      transport: transport,
      sessionId: 's1',
      cwd: '/tmp',
      onMessage: (message) {
        final update = message.params['update'] as Map;
        seen.add(update['sessionUpdate'] as String);
      },
    );

    expect(seen, ['session_info_update', 'user_message_chunk', 'session_info_update']);
    expect(session.modes.single['id'], 'default');
    expect(
      gateway.acpBodies.firstWhere((b) => b['method'] == 'session/load')['params'],
      containsPair('sessionId', 's1'),
    );
  });

  test('prompt: running is true while the turn streams, false after', () async {
    gateway.onAcp = (fake, response, body) async {
      await FakeGateway.beginSse(response);
      await FakeGateway.push(
        response,
        FakeGateway.frame({
          'jsonrpc': '2.0',
          'method': 'session/update',
          'params': {
            'sessionId': 's1',
            'update': {
              'sessionUpdate': 'agent_message_chunk',
              'content': {'type': 'text', 'text': 'ok'},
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

    final session = await newSession();
    final runningDuring = <bool>[];
    final answer = await session.prompt(
      text: 'hi',
      onMessage: (message) {
        if (message.method == 'session/update') runningDuring.add(session.running);
      },
    );

    expect(runningDuring, [true]);
    expect(session.running, isFalse);
    expect(answer.value['stopReason'], 'end_turn');
  });

  test('cancel: a notification, not a request', () async {
    gateway.onAcp = (fake, response, body) async {
      // The fake only lands here for frames carrying a method; a cancel has no id.
      expect(body['method'], 'session/cancel');
      expect(body.containsKey('id'), isFalse);
      expect(body['params'], {'sessionId': 's1'});
      response.statusCode = 202;
      await response.close();
    };

    final session = await newSession();
    await session.cancel();

    expect(gateway.acpBodies.last['method'], 'session/cancel');
  });

  test('setModel: the answer replaces the cached options', () async {
    gateway.onAcp = (fake, response, body) async {
      await fake.sse(response, [
        FakeGateway.frame({
          'jsonrpc': '2.0',
          'id': body['id'],
          'result': {
            'configOptions': [
              {'id': 'model', 'currentValue': 'primary-model'},
            ],
          },
        }),
      ]);
    };

    final session = await newSession();
    await session.setModel('primary-model');

    expect(session.model, 'primary-model');
    expect(gateway.acpBodies.last['params'], {
      'sessionId': 's1',
      'configId': 'model',
      'value': 'primary-model',
    });
  });
}
