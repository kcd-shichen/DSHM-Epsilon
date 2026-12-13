// The native chat's link to `codebuddy --serve`.
//
// 本机 runs one engine at a time (local_engine_state.dart). DSH's half is
// LocalConnectionController: HTTP + WebSocket through DshHttpCarrier. This half
// is one DshClient over CodeBuddyCarrier, which answers the same Tier 0
// endpoints the chat pages already call (S3, docs/DSH-S3-垫片.md).
//
// A loopback address is this phone's own engine, so it is only tried while the
// native side says that engine runs. An address on another machine has no
// local status to read, so it is tried as stored.

import 'dart:async';

import 'package:dsh_client/dsh_client.dart';
import 'package:dsh_codebuddy/dsh_codebuddy.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'codebuddy_engine.dart';
import 'local_engine_state.dart';

/// Builds the client for [baseUrl]; tests replace it with a fake carrier.
typedef CodeBuddyClientFactory = DshClient Function(Uri baseUrl);

final codeBuddyClientFactoryProvider = Provider<CodeBuddyClientFactory>(
  (ref) =>
      (baseUrl) => DshClient.withCarrier(CodeBuddyCarrier(baseUrl: baseUrl)),
);

/// The client behind 本机 while CodeBuddy is the chosen engine, or null when
/// there is nothing to talk to (DSH chosen, an unusable address, or a loopback
/// engine that is not running).
final codeBuddyClientProvider = AsyncNotifierProvider<CodeBuddyClientController, DshClient?>(
  CodeBuddyClientController.new,
);

class CodeBuddyClientController extends AsyncNotifier<DshClient?> {
  @override
  Future<DshClient?> build() async {
    final chosen = ref.watch(localEngineProvider.select((s) => s.codebuddy));
    if (!chosen) return null;
    final stored = ref.watch(localEngineProvider.select((s) => s.codeBuddyUri));
    if (stored == null) return null;
    final loopback = stored.host == '127.0.0.1' || stored.host == 'localhost';
    final status = ref.watch(codeBuddyEngineProvider.select((s) => (s.running, s.port)));
    if (loopback && !status.$1) return null;
    // A loopback engine is the one that says which port it took; the stored
    // address catches up a moment later (`CodeBuddyEngine._followPort`).
    final baseUrl = loopback ? stored.replace(port: status.$2) : stored;

    final client = ref.read(codeBuddyClientFactoryProvider)(baseUrl);
    ref.onDispose(() => unawaited(client.close()));
    // REST answers before the mux is up; publish the client while the first
    // generation connects, the way LocalConnectionController does.
    state = AsyncData(client);
    try {
      await client.mux.ready(timeout: const Duration(seconds: 20));
    } on Object {
      if (ref.mounted && identical(state.value, client)) state = const AsyncData(null);
      unawaited(client.close());
      rethrow;
    }
    if (!ref.mounted) return null;
    return client;
  }
}
