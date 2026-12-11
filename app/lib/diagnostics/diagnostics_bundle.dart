// The diagnostics snapshot shared by the Markdown file and the native
// analysis tool. The ZIP export was removed with the diagnostics cut.

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../phone/phone_channel.dart';
import '../runtime/runtime_bridge.dart';
import '../performance/performance_state.dart';
import '../runtime/runtime_state.dart';
import '../state/app_info.dart';
import '../state/connection_state.dart';
import '../state/settings_state.dart';
import '../state/phone_state.dart' show phoneChannelProvider;
import '../state/voice_settings.dart';
import 'diagnostics_channel.dart';
import 'app_error_log.dart';

/// Most engine log lines a snapshot carries (the native in-memory log's size).
const diagnosticsLogLines = 2000;

/// Everything a snapshot is made of, read from the app and Android.
class DiagnosticsSnapshot {
  const DiagnosticsSnapshot({
    required this.at,
    required this.status,
    required this.settings,
    this.native = const NativeDiagnostics(),
    this.phone = const PhoneStatus.notReady(),
    this.connection = const {},
    this.performance = const {},
    this.voiceMode = VoiceMode.auto,
    this.engineLog = const [],
    this.failureLog = const [],
    this.appErrors = const [],
  });

  final DateTime at;
  final RuntimeStatus status;
  final AppSettings settings;
  final NativeDiagnostics native;

  /// A current local status sample; notReady means no observation, not disabled.
  final PhoneStatus phone;

  /// Last observed connection state and remote link stage; may be stale.
  /// `not_observed` means no active observation is currently retained.
  final Map<String, Object?> connection;
  final Map<String, Object?> performance;
  final VoiceMode voiceMode;
  final List<String> engineLog;
  final List<String> failureLog;
  final List<AppErrorRecord> appErrors;
}

abstract final class DiagnosticsBundle {
  static Map<String, Object?> summary(DiagnosticsSnapshot s) {
    final status = s.status;
    return {
      'generatedAt': s.at.toUtc().toIso8601String(),
      'timeZoneOffsetMinutes': s.at.timeZoneOffset.inMinutes,
      'app': {'version': AppInfo.version, ...s.native.app},
      'device': s.native.device,
      'runtime': {
        'phase': status.phase.name,
        ...status.launchDiagnostics,
        'mode': status.mode.name,
        'safeState': status.safeState.name,
        'safeReason': status.safeReason,
        'strikes': status.strikes,
        'autoSafe': status.autoSafe,
        'abi': status.abi,
        'bundledVersion': status.bundledVersion,
        'installedVersion': status.installedVersion,
        'dshVersion': status.dshVersion,
        'nodeVersion': status.nodeVersion,
        'baseUrl': status.baseUrl,
        'error': status.error,
      },
      'manifest': s.native.manifest,
      'phone': {
        'available': s.phone.ready,
        if (s.phone.ready) ...{
          'enabled': s.phone.enabled,
          'bridgeListening': s.phone.bridgeListening,
          'a11y': {'enabled': s.phone.a11y.enabled, 'serviceConnected': s.phone.a11y.serviceConnected},
        },
      },
      'connection': s.connection,
      'performance': s.performance,
      'voice': {...voiceDiagnosticsFacts(s.native.voice), 'mode': s.voiceMode.name},
      'evidence': diagnosticEvidenceFacts(s.native.evidence),
    };
  }

  /// The app's settings; the API key only as whether one is set.
  static Map<String, Object?> settingsSummary(AppSettings s) => {
    'hasApiKey': s.hasApiKey,
    'customProviders': s.customProviderIds.length,
    'themeMode': s.themeMode.name,
    'chatTextScale': s.chatTextScale,
    'autoStartLocal': s.autoStartLocal,
    'autoStartLocalExplicit': s.autoStartLocalExplicit,
    'autoApproveCommands': s.autoApproveCommands,
    'phoneStorage': s.phoneStorage,
    'webPhoneLayout': s.webPhoneLayout,
    'foldCompletedTurns': s.foldCompletedTurns,
    'visualReplies': s.visualReplies,
  };

  /// The native crash classification: the last unexpected exit and, when it
  /// is a different one, the main profile's last failure. Null without
  /// either.
  static Map<String, Object?>? crash(RuntimeStatus status) {
    final latest = status.failure;
    final main = status.mainFailure;
    if (latest == null && main == null) return null;
    final sameAsLatest = latest != null && main != null && main.at == latest.at && main.kind == latest.kind;
    return {
      if (latest != null) 'latest': _failure(latest),
      if (main != null && !sameAsLatest) 'mainProfile': _failure(main),
    };
  }

  static Map<String, Object?> _failure(RuntimeFailure f) => {
    'kind': f.kind.name,
    'at': f.at.toUtc().toIso8601String(),
    'exitCode': f.exitCode,
    'safeMode': f.safeMode,
    'upSeconds': f.upSeconds,
    'summary': f.summary,
    'requiredRows': f.requiredRows,
    'suspects': f.suspects,
    'recent': f.recent,
    'diagnostics': f.diagnostics,
  };

}

/// Reads a [DiagnosticsSnapshot] from the app's state and Android. Every
/// source is optional: a part that can't be read is left out.
Future<DiagnosticsSnapshot> collectDiagnostics(Ref ref, DateTime at) async {
  final runtime = ref.read(localRuntimeProvider);
  final logs = ref.read(localRuntimeLogsProvider);
  final settings = ref.read(settingsProvider);
  final bridge = ref.read(runtimeBridgeProvider);
  final channel = ref.read(diagnosticsChannelProvider);
  const wait = Duration(seconds: 5);

  Future<T> attempt<T>(Future<T> Function() read, T fallback) async {
    try {
      return await read().timeout(wait);
    } catch (_) {
      return fallback;
    }
  }

  final native = await attempt(channel.info, const NativeDiagnostics());
  final phone = await attempt(() => ref.read(phoneChannelProvider).status(), const PhoneStatus.notReady());
  // The log file outlives the app process; the in-memory log is the
  // fallback (and what tests see).
  var engineLog = await attempt(channel.engineLog, const <String>[]);
  if (engineLog.isEmpty) {
    engineLog = await attempt(() => bridge.logs(lines: diagnosticsLogLines), logs);
  }
  if (engineLog.isEmpty) engineLog = logs;
  final status = runtime.status;
  final failureLog = status.failure != null || status.mainFailure != null
      ? await attempt(bridge.failureLog, const <String>[])
      : const <String>[];

  return DiagnosticsSnapshot(
    at: at,
    status: status,
    settings: settings,
    native: native,
    phone: phone,
    connection: ref.read(connectionDiagnosticsProvider).snapshot,
    performance: performanceDiagnostics(ref),
    voiceMode: await attempt(() => ref.read(voiceSettingsProvider.notifier).ready(), VoiceMode.auto),
    engineLog: engineLog,
    failureLog: failureLog,
    appErrors: appErrorLog.snapshot(),
  );
}
