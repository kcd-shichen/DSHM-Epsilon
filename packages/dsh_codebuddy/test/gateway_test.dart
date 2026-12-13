import 'package:dsh_codebuddy/dsh_codebuddy.dart';
import 'package:test/test.dart';

import 'fake_gateway.dart';

void main() {
  late FakeGateway gateway;
  late CodeBuddyGateway client;

  setUp(() async {
    gateway = await FakeGateway.start();
    client = CodeBuddyGateway(baseUrl: gateway.baseUrl);
  });

  tearDown(() async {
    client.close();
    await gateway.close();
  });

  test('sessions: reads the envelope and asks for every project', () async {
    gateway.sessionsData = {
      'sessions': [
        {'id': 's1', 'name': 'First', 'cwd': '/tmp', 'messageCount': 3, 'updatedAt': 1797163379741.97},
      ],
    };

    final sessions = await client.sessions();

    expect(sessions, hasLength(1));
    expect(sessions.single['id'], 's1');
    expect(sessions.single['updatedAt'], isA<num>());
    expect(gateway.requests, contains('GET /api/v1/sessions'));
  });

  test('replay: hands back the ACP events untouched', () async {
    gateway.replayData = {
      'sessionId': 's1',
      'cwd': '/tmp',
      'events': [
        {
          'type': 'sessionUpdate',
          'update': {'sessionUpdate': 'session_info_update', 'title': 'Hi'},
        },
      ],
    };

    final replay = await client.replay('s1');

    expect(replay['sessionId'], 's1');
    expect((replay['events'] as List).single, isA<Map<String, Object?>>());
  });

  test('error envelope: code and message survive', () async {
    gateway.errorEnvelope = {
      'error': {'code': 'AUTH_REQUIRED', 'message': 'Authentication required'},
    };
    gateway.errorStatus = 401;

    await expectLater(
      client.sessions(),
      throwsA(
        isA<CodeBuddyGatewayException>()
            .having((e) => e.code, 'code', 'AUTH_REQUIRED')
            .having((e) => e.statusCode, 'statusCode', 401),
      ),
    );
  });

  test('unmapped path: reported as an HTTP failure, not a parse crash', () async {
    // The fake does not serve /api/v1/plugins and answers 404 text.
    await expectLater(
      client.plugins(),
      throwsA(isA<CodeBuddyGatewayException>().having((e) => e.code, 'code', 'http-404')),
    );
  });
}
