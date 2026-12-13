import 'dart:async';
import 'dart:io';

import 'package:dsh_codebuddy/dsh_codebuddy.dart';
import 'package:dsh_client/dsh_client.dart';

/// Drives a real `codebuddy --serve` through the app's own client:
/// ready → list → create → watch → prompt (one approval) → history → catalog.
///
/// ```sh
/// codebuddy --serve --host 127.0.0.1 --port 4613 --auth none &
/// dart run tool/smoke.dart 4613
/// ```
Future<void> main(List<String> args) async {
  final port = args.isEmpty ? 4613 : int.parse(args.first);
  final base = Uri.parse('http://127.0.0.1:$port');
  final client = DshClient.withCarrier(
    CodeBuddyCarrier(baseUrl: base),
    muxOptions: const MuxOptions(autoReconnect: false),
  );

  try {
    final generation = await client.mux.ready();
    stdout.writeln('ready: ${generation.clientId} home=${generation.home}');

    final sessions = await client.listSessions();
    stdout.writeln('sessions: ${sessions.length}');

    final catalog = await client.listModels();
    stdout.writeln('catalog: ${catalog.models.length} models, default=${catalog.defaultSelection?.model}');

    final created = await client.createSession(cwd: '/tmp/cbtest');
    stdout.writeln('created: ${created.sessionId}');
    // `default-model` (Auto) can route to the rate-limited free model; the
    // smoke pins the one that is known to answer.
    await client.setModel(created.sessionId, provider: 'codebuddy', model: 'fast-model');

    final events = <DshEvent>[];
    final turnEnded = Completer<void>();
    final approvals = <String>[];
    final subscription = client.watch(created.sessionId).listen((event) {
      if (event is SessionSnapshotEvent) {
        events.addAll(event.events);
      } else {
        events.add(event);
      }
      if (event is ApprovalRequestedEvent) {
        approvals.add(event.request.toolName);
        stdout.writeln('approval: ${event.request.toolName} — ${event.request.describe('zh')}');
        unawaited(client.respondApproval(event.request, ApprovalDecision.allowOnce));
      }
      if (event is TurnEndedEvent && !turnEnded.isCompleted) turnEnded.complete();
    });

    await client.prompt(created.sessionId, '用 Bash 运行 echo hello，然后只回复输出');
    await turnEnded.future.timeout(const Duration(seconds: 120));

    final log = events.whereType<SessionLogEvent>().toList();
    final counts = <String, int>{};
    for (final event in log) {
      counts[event.type] = (counts[event.type] ?? 0) + 1;
    }
    final ended = log.whereType<TurnEndedEvent>().lastOrNull;
    stdout.writeln('turn: ${counts['turn/start']} start / ${counts['turn/end']} end '
        '(${ended?.reason.kind}${ended?.reason.error == null ? '' : ': ${ended!.reason.error}'}), '
        'approvals=${approvals.length}, assistant=${counts['assistant/message']}, '
        'tools=${counts['tool/call']}/${counts['tool/result']}');

    final transcript = ChatTranscript();
    for (final event in log) {
      transcript.apply(event);
    }
    final answer = transcript.items.whereType<AssistantChatItem>().map((item) => item.text).join();
    stdout.writeln('transcript: ${transcript.items.length} items, answer=${answer.trim()}');

    final page = await client.history(created.sessionId, throughSeq: 10000);
    stdout.writeln('history: ${page.events.length} events, hasMore=${page.hasMore}');

    final selection = await client.setModel(created.sessionId, provider: 'codebuddy', model: 'fast-model');
    stdout.writeln('model: ${selection.provider}/${selection.model}');

    await subscription.cancel();
  } finally {
    await client.close();
  }
}
