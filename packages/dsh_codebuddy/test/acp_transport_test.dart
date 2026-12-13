import 'dart:async';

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

  test('connect: one round trip, reused afterwards', () async {
    expect(await transport.connect(), 'conn-1');
    expect(await transport.connect(), 'conn-1');
    expect(gateway.requests.where((r) => r == 'POST /api/v1/acp/connect'), hasLength(1));
  });

  test('request: notifications arrive in order, then the response', () async {
    gateway.onAcp = (fake, response, body) async {
      await fake.sse(response, [
        FakeGateway.frame({
          'jsonrpc': '2.0',
          'method': 'session/update',
          'params': {
            'sessionId': 's1',
            'update': {'sessionUpdate': 'agent_message_chunk', 'content': {'type': 'text', 'text': 'o'}},
          },
        }),
        FakeGateway.frame({
          'jsonrpc': '2.0',
          'method': 'session/update',
          'params': {
            'sessionId': 's1',
            'update': {'sessionUpdate': 'agent_message_chunk', 'content': {'type': 'text', 'text': 'k'}},
          },
        }),
        FakeGateway.frame({
          'jsonrpc': '2.0',
          'id': body['id'],
          'result': {'stopReason': 'end_turn'},
        }),
      ]);
    };

    final seen = <String>[];
    final answer = await transport.request(
      'session/prompt',
      {'sessionId': 's1'},
      onMessage: (message) {
        expect(message.isNotification, isTrue);
        final update = message.params['update'] as Map;
        seen.add((update['content'] as Map)['text'] as String);
      },
    );

    expect(seen, ['o', 'k']);
    expect(answer.ok, isTrue);
    expect(answer.value['stopReason'], 'end_turn');
    expect(gateway.lastAcpHeaders['acp-connection-id'], 'conn-1');
    expect(gateway.lastAcpHeaders['accept'], contains('text/event-stream'));
    expect(gateway.lastAcpHeaders['x-codebuddy-request'], '1');
  });

  test('permission: the request is answered with the chosen optionId', () async {
    gateway.onAcp = (fake, response, body) async {
      await FakeGateway.beginSse(response);
      await FakeGateway.push(
        response,
        FakeGateway.frame({
          'jsonrpc': '2.0',
          'id': 0,
          'method': 'session/request_permission',
          'params': {
            'sessionId': 's1',
            'options': [
              {'kind': 'allow_always', 'name': 'Always Allow', 'optionId': 'allow_always'},
              {'kind': 'allow_once', 'name': 'Allow', 'optionId': 'allow'},
              {'kind': 'reject_once', 'name': 'Reject', 'optionId': 'reject'},
            ],
            'toolCall': {'toolCallId': 'call-1', 'rawInput': {'command': 'echo hello'}},
          },
        }),
      );
      // Hold the turn open until the client answers.
      await fake.responsePosted.future;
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

    final answer = await transport.request(
      'session/prompt',
      {'sessionId': 's1'},
      onMessage: (message) {
        if (message.isServerRequest && message.method == 'session/request_permission') {
          unawaited(transport.selectOption(message.id, 'allow'));
        }
      },
    );

    expect(answer.ok, isTrue);
    final posted = gateway.acpBodies.last;
    expect(posted['jsonrpc'], '2.0');
    expect(posted['id'], 0);
    expect(posted['result'], {
      'outcome': {'outcome': 'selected', 'optionId': 'allow'},
    });
  });

  test('non-ASCII prompt: reaches the server as UTF-8', () async {
    gateway.onAcp = (fake, response, body) async {
      await fake.sse(response, [
        FakeGateway.frame({
          'jsonrpc': '2.0',
          'id': body['id'],
          'result': {'stopReason': 'end_turn'},
        }),
      ]);
    };

    await transport.request('session/prompt', {
      'sessionId': 's1',
      'prompt': [
        {'type': 'text', 'text': '用 Bash 运行 echo hello'},
      ],
    });

    final prompt = gateway.acpBodies.last['params'] as Map;
    expect((prompt['prompt'] as List).single, {'type': 'text', 'text': '用 Bash 运行 echo hello'});
  });

  test('stream ending early: closed, not a hang', () async {
    gateway.onAcp = (fake, response, body) async {
      await FakeGateway.beginSse(response);
      await FakeGateway.push(
        response,
        FakeGateway.frame({
          'jsonrpc': '2.0',
          'method': 'session/update',
          'params': {'sessionId': 's1', 'update': {'sessionUpdate': 'usage_update'}},
        }),
      );
      await response.close();
    };

    await expectLater(
      transport.request('session/prompt', {'sessionId': 's1'}),
      throwsA(isA<CodeBuddyAcpException>().having((e) => e.code, 'code', 'closed')),
    );
  });

  test('JSON-RPC error: comes back as a response, not a throw', () async {
    gateway.onAcp = (fake, response, body) async {
      await fake.sse(response, [
        FakeGateway.frame({
          'jsonrpc': '2.0',
          'id': body['id'],
          'error': {'code': -32003, 'message': 'Quota exceeded: 429'},
        }),
      ]);
    };

    final answer = await transport.request('session/prompt', {'sessionId': 's1'});

    expect(answer.ok, isFalse);
    expect(answer.error?['code'], -32003);
    expect(
      () => answer.value,
      throwsA(isA<CodeBuddyAcpException>().having((e) => e.message, 'message', contains('Quota exceeded'))),
    );
  });
}
