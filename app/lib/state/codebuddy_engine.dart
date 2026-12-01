// The CodeBuddy half of 本机引擎: `codebuddy --serve` in the same guest as
// `dsh web`. Chosen in 本机引擎 (`local_engine_state.dart`), driven here.
//
// Native side: `CodeBuddyController` behind the `dsh/runtime` channel —
// `cbStatus` / `cbStart` / `cbStop` / `cbLogs`. It keeps the process, picks a
// free port when the asked one is taken, and only answers `running` once
// `/api/v1/info` has answered with a version.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'local_engine_state.dart';

enum CodeBuddyPhase { stopped, starting, running, stopping, error }

@immutable
class CodeBuddyStatus {
  const CodeBuddyStatus({
    this.phase = CodeBuddyPhase.stopped,
    this.port = CodeBuddyEngine.defaultPort,
    this.version,
    this.installedVersion,
    this.error,
    this.installed = true,
    this.executionMode,
    this.launchSelectedMode,
    this.launchFailureReason,
  });

  final CodeBuddyPhase phase;
  final int port;
  /// What the running server answered (`/api/v1/info`); null while it is down.
  final String? version;

  /// What the image carries (`package.json` of the installed CLI). Present
  /// whether or not anything runs — the same kind of fact as DSH's version.
  final String? installedVersion;

  /// The version the row shows: the installed one, like DSH.
  String? get shownVersion => installedVersion ?? version;

  /// Native failure code: `runtime_missing` / `no_answer` / `exited`, or the
  /// exception's message. The page turns it into a sentence.
  final String? error;

  /// False when the runtime image has no CLI (nothing to start).
  final bool installed;

  /// How this engine was launched while it runs — `proot` / `direct` / `tawcroot`,
  /// reported by the launch itself the way DSH's half does
  /// (`DshProcess.launchDiagnostics`). Null when nothing of ours is running.
  final String? executionMode;

  /// What the last attempt chose, kept after it ended: 「上次启动方式」.
  final String? launchSelectedMode;

  /// `exit:N` / `startFailed` when that attempt failed, so the same row can say it.
  final String? launchFailureReason;

  bool get running => phase == CodeBuddyPhase.running;
  bool get busy => phase == CodeBuddyPhase.starting || phase == CodeBuddyPhase.stopping;

  CodeBuddyStatus copyWith({
    CodeBuddyPhase? phase,
    int? port,
    String? version,
    String? installedVersion,
    String? error,
    bool? installed,
    String? executionMode,
    String? launchSelectedMode,
    String? launchFailureReason,
    bool clearError = false,
    bool clearVersion = false,
  }) => CodeBuddyStatus(
    phase: phase ?? this.phase,
    port: port ?? this.port,
    version: clearVersion ? null : (version ?? this.version),
    installedVersion: installedVersion ?? this.installedVersion,
    error: clearError ? null : (error ?? this.error),
    installed: installed ?? this.installed,
    executionMode: executionMode ?? this.executionMode,
    launchSelectedMode: launchSelectedMode ?? this.launchSelectedMode,
    launchFailureReason: launchFailureReason ?? this.launchFailureReason,
  );

  /// Tolerant of a missing or half-filled map: the page must render even when
  /// the native side is older than this build.
  factory CodeBuddyStatus.fromWire(Object? raw) {
    if (raw is! Map) return const CodeBuddyStatus();
    final phase = switch (raw['phase']) {
      'starting' => CodeBuddyPhase.starting,
      'running' => CodeBuddyPhase.running,
      'stopping' => CodeBuddyPhase.stopping,
      'error' => CodeBuddyPhase.error,
      _ => CodeBuddyPhase.stopped,
    };
    return CodeBuddyStatus(
      phase: phase,
      port: raw['port'] is num ? (raw['port'] as num).toInt() : CodeBuddyEngine.defaultPort,
      version: _text(raw['version']),
      installedVersion: _text(raw['installedVersion']),
      error: _text(raw['error']),
      installed: raw['installed'] is bool ? raw['installed'] as bool : true,
      executionMode: _text(raw['currentExecutionMode']),
      launchSelectedMode: _text(raw['launchSelectedMode']),
      launchFailureReason: _text(raw['launchFailureReason']),
    );
  }

  /// Anything but a non-empty string reads as "not known".
  static String? _text(Object? value) {
    if (value is! String) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  @override
  bool operator ==(Object other) =>
      other is CodeBuddyStatus &&
      other.phase == phase &&
      other.port == port &&
      other.version == version &&
      other.installedVersion == installedVersion &&
      other.error == error &&
      other.installed == installed &&
      other.executionMode == executionMode &&
      other.launchSelectedMode == launchSelectedMode &&
      other.launchFailureReason == launchFailureReason;

  @override
  int get hashCode => Object.hash(phase, port, version, installedVersion, error, installed, executionMode);
}

class CodeBuddyEngine extends Notifier<CodeBuddyStatus> {
  static const channel = MethodChannel('dsh/runtime');

  /// The engine's own status stream, the shape `dsh/runtime/events` has for DSH.
  static const stream = EventChannel('dsh/runtime/codebuddy');

  static const defaultPort = 4599;

  StreamSubscription<Object?>? _events;

  @override
  CodeBuddyStatus build() {
    // A stop can come from somewhere this page never touched — the notification, or a
    // recovery — so the state has to arrive, not be asked for (He 2026-12-01).
    _events = stream.receiveBroadcastStream().listen(_onStatus, onError: (Object _) {});
    ref.onDispose(() => _events?.cancel());
    unawaited(refresh());
    return const CodeBuddyStatus();
  }

  void _onStatus(Object? event) {
    if (event is! Map || event['type'] != 'status') return;
    final next = CodeBuddyStatus.fromWire(event['status']);
    state = next;
    unawaited(_followPort(next));
  }

  Future<void> refresh() async {
    try {
      final next = CodeBuddyStatus.fromWire(await channel.invokeMethod<Object?>('cbStatus'));
      state = next;
      await _followPort(next);
    } on PlatformException {
      // An older build has no such method: leave the default (stopped).
    } on MissingPluginException {
      // Tests and unsupported platforms.
    }
  }

  /// Starts the server and returns the port it actually listens on (the asked
  /// one when free), or null when it did not come up.
  Future<int?> start({int? port}) async {
    state = state.copyWith(phase: CodeBuddyPhase.starting, clearError: true);
    try {
      final raw = await channel.invokeMethod<Object?>('cbStart', {'port': port ?? state.port});
      final next = CodeBuddyStatus.fromWire(raw);
      state = next;
      await _followPort(next);
      return next.running ? next.port : null;
    } on PlatformException catch (e) {
      state = state.copyWith(phase: CodeBuddyPhase.error, error: e.code);
      return null;
    } on MissingPluginException {
      state = state.copyWith(phase: CodeBuddyPhase.error, error: 'runtime_missing');
      return null;
    }
  }

  /// The running engine is the one that says which port it took. After a recovery
  /// (the service recreated the process off its own hint) that may not be the port we
  /// asked for, and a stored address pointing at the old one would open nothing.
  /// Only a loopback address is ours to move: an address on another machine is not
  /// what this phone's engine just bound.
  Future<void> _followPort(CodeBuddyStatus next) async {
    if (!next.running) return;
    final stored = ref.read(localEngineProvider).codeBuddyUri;
    if (stored == null || stored.port == next.port) return;
    if (stored.host != '127.0.0.1' && stored.host != 'localhost') return;
    await ref.read(localEngineProvider.notifier).setCodeBuddyUrl('http://${stored.host}:${next.port}/');
  }

  Future<void> stop() async {
    state = state.copyWith(phase: CodeBuddyPhase.stopping);
    try {
      state = CodeBuddyStatus.fromWire(await channel.invokeMethod<Object?>('cbStop'));
    } on PlatformException catch (e) {
      state = state.copyWith(phase: CodeBuddyPhase.error, error: e.code);
    } on MissingPluginException {
      state = state.copyWith(phase: CodeBuddyPhase.stopped, clearVersion: true);
    }
  }

  Future<List<String>> logs({int lines = 200}) async {
    try {
      return await channel.invokeListMethod<String>('cbLogs', {'lines': lines}) ?? const [];
    } on PlatformException {
      return const [];
    } on MissingPluginException {
      return const [];
    }
  }
}

final codeBuddyEngineProvider = NotifierProvider<CodeBuddyEngine, CodeBuddyStatus>(CodeBuddyEngine.new);

/// The engine log, re-read while the page is open. A poll instead of a stream:
/// the process writes at most a few lines a second and only the page reads them.
final codeBuddyLogsProvider = StreamProvider.autoDispose<List<String>>((ref) async* {
  final status = ref.watch(codeBuddyEngineProvider);
  if (!status.busy && !status.running) {
    yield await ref.read(codeBuddyEngineProvider.notifier).logs();
    return;
  }
  while (true) {
    yield await ref.read(codeBuddyEngineProvider.notifier).logs();
    await Future<void>.delayed(const Duration(seconds: 2));
  }
});
