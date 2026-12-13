import 'dart:io';

import 'package:dsh_codebuddy/dsh_codebuddy.dart';

/// Talks to a real `codebuddy --serve`: initialize → session/new → set model →
/// prompt (with one approval), then replay and the session list.
///
/// ```sh
/// codebuddy --serve --host 127.0.0.1 --port 4613 --auth none &
/// dart run tool/smoke.dart 4613
/// ```
Future<void> main(List<String> args) async {
  final port = args.isEmpty ? 4613 : int.parse(args.first);
  final base = Uri.parse('http://127.0.0.1:$port');
  final transport = AcpTransport(baseUrl: base);
  final gateway = CodeBuddyGateway(baseUrl: base);

  final info = await gateway.info();
  stdout.writeln('info: ${info['version']}');

  final init = await transport.request('initialize', {
    'protocolVersion': 1,
    'clientInfo': {'name': 'dsh_codebuddy', 'version': '0.1.0'},
    'clientCapabilities': {
      'fs': {'readTextFile': false, 'writeTextFile': false},
      'terminal': false,
    },
  });
  stdout.writeln('initialize: ${init.value['protocolVersion']}');

  final created = await transport.request('session/new', {'cwd': '/tmp/cbtest', 'mcpServers': <Object?>[]});
  final sessionId = created.value['sessionId'] as String;
  stdout.writeln('session: $sessionId');

  await transport.request('session/set_config_option', {
    'sessionId': sessionId,
    'configId': 'model',
    'value': 'fast-model',
  });
  await transport.request('session/set_config_option', {
    'sessionId': sessionId,
    'configId': 'mode',
    'value': 'default',
  });

  final text = StringBuffer();
  final answer = await transport.request(
    'session/prompt',
    {
      'sessionId': sessionId,
      'prompt': [
        {'type': 'text', 'text': '用 Bash 运行 echo hello，然后只回复输出'},
      ],
    },
    onMessage: (message) {
      if (message.isServerRequest && message.method == 'session/request_permission') {
        stdout.writeln('permission: ${message.params['options']}');
        final options = (message.params['options'] as List).cast<Map<String, Object?>>();
        final allow = options.firstWhere((o) => o['optionId'] == 'allow', orElse: () => options.first);
        transport.selectOption(message.id, allow['optionId'] as String);
      } else if (message.isNotification) {
        final update = message.params['update'];
        if (update is Map && update['sessionUpdate'] == 'agent_message_chunk') {
          final content = update['content'];
          if (content is Map && content['text'] is String) text.write(content['text']);
        }
      }
    },
  );
  stdout.writeln('answer: ${answer.ok} stop=${answer.value['stopReason']} text=${text.toString().trim()}');

  final replay = await gateway.replay(sessionId);
  stdout.writeln('replay events: ${(replay['events'] as List).length}');
  final sessions = await gateway.sessions();
  stdout.writeln('sessions: ${sessions.length}');

  await transport.close();
  gateway.close();
}
