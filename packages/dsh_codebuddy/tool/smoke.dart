import 'dart:async';
import 'dart:io';

import 'package:dsh_codebuddy/dsh_codebuddy.dart';
import 'package:dsh_client/dsh_client.dart' show ChatTranscript, SessionLogEvent, UnknownEvent;

/// Talks to a real `codebuddy --serve`: create → set model/mode → prompt (one
/// approval) → cancel a second turn → load the session on a fresh connection
/// (history replay) → replay and the session list.
///
/// ```sh
/// codebuddy --serve --host 127.0.0.1 --port 4613 --auth none &
/// dart run tool/smoke.dart 4613
/// ```
Future<void> main(List<String> args) async {
  final port = args.isEmpty ? 4613 : int.parse(args.first);
  final base = Uri.parse('http://127.0.0.1:$port');
  final gateway = CodeBuddyGateway(baseUrl: base);
  final transport = AcpTransport(baseUrl: base);

  final info = await gateway.info();
  stdout.writeln('info: ${info['version']}');

  final session = await CodeBuddySession.create(transport: transport, cwd: '/tmp/cbtest');
  stdout.writeln('session: ${session.sessionId} models=${session.models.length}');

  await session.setModel('fast-model');
  await session.setMode('default');
  stdout.writeln('model=${session.model} mode=${session.mode}');

  final text = StringBuffer();
  final first = await session.prompt(
    text: '用 Bash 运行 echo hello，然后只回复输出',
    onMessage: (message) {
      if (message.isServerRequest && message.method == 'session/request_permission') {
        final options = (message.params['options'] as List).cast<Map<String, Object?>>();
        final allow = options.firstWhere((o) => o['optionId'] == 'allow', orElse: () => options.first);
        stdout.writeln('permission: ${options.map((o) => o['optionId']).join(', ')}');
        unawaited(session.selectPermissionOption(message.id, allow['optionId'] as String));
      } else if (message.method == 'session/update') {
        final update = message.params['update'];
        if (update is Map && update['sessionUpdate'] == 'agent_message_chunk') {
          final content = update['content'];
          if (content is Map && content['text'] is String) text.write(content['text']);
        }
      }
    },
  );
  stdout.writeln('turn 1: stop=${first.value['stopReason']} text=${text.toString().trim()}');

  final second = session.prompt(text: '用 Bash 运行 sleep 30，然后只回复 done');
  await Future<void>.delayed(const Duration(seconds: 4));
  await session.cancel();
  final cancelled = await second;
  stdout.writeln('turn 2: stop=${cancelled.value['stopReason']}');

  // A new connection, as after an app restart: session/load replays history.
  final reopened = AcpTransport(baseUrl: base);
  final chunks = <String>{};
  var replayed = 0;
  final loaded = await CodeBuddySession.load(
    transport: reopened,
    sessionId: session.sessionId,
    cwd: '/tmp/cbtest',
    onMessage: (message) {
      if (message.method != 'session/update') return;
      final update = message.params['update'];
      if (update is! Map) return;
      final kind = update['sessionUpdate'];
      if (kind is String && kind.endsWith('_chunk')) {
        replayed++;
        chunks.add(kind);
      }
    },
  );
  stdout.writeln('reloaded: models=${loaded.models.length} chunks=$replayed kinds=${chunks.join(',')}');

  final replay = await gateway.replay(session.sessionId);
  stdout.writeln('replay events: ${(replay['events'] as List).length}');

  // History and live share one translator; feed the app's own reducer.
  final translator = SessionTranslator();
  final translated = <Map<String, Object?>>[];
  for (final raw in replay['events'] as List) {
    final update = raw is Map ? raw['update'] : null;
    if (update is Map) {
      translated.addAll(translator.add({for (final entry in update.entries) '${entry.key}': entry.value}));
    }
  }
  translated.addAll(translator.finish());

  final transcript = ChatTranscript();
  var unknown = 0;
  final counts = <String, int>{};
  for (final event in translated) {
    final parsed = SessionLogEvent.fromJson(event);
    if (parsed is UnknownEvent) unknown++;
    counts[parsed.type] = (counts[parsed.type] ?? 0) + 1;
    transcript.apply(parsed);
  }
  stdout.writeln('translated: ${translated.length} events, unknown=$unknown, counts=$counts');
  stdout.writeln('chat items: ${transcript.items.length}');
  stdout.writeln('sessions: ${(await gateway.sessions()).length}');

  await reopened.close();
  await transport.close();
  gateway.close();
}
