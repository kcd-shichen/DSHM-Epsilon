// SPDX-FileCopyrightText: 2026 CikeSeven
// SPDX-License-Identifier: MIT
// See THIRD_PARTY_NOTICES.md.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../diagnostics/diagnostics_publish.dart';
import '../../diagnostics/redact.dart';
import '../../runtime/runtime_state.dart';
import '../../runtime/runtime_bridge.dart';
import '../../state/android_features.dart';
import '../../state/app_info.dart';
import '../../state/codebuddy_engine.dart';
import '../../state/connection_state.dart';
import '../../state/settings_state.dart';
import '../../state/local_engine_state.dart';
import '../common/list_page_row.dart';
import '../engine/codebuddy_status_text.dart';
import '../engine/engine_screen.dart' show shortRuntimeVersion;
import '../remote/host_status.dart';
import '../shell/page_frame.dart';
import '../theme/app_icons.dart';
import 'settings_widgets.dart';
import 'direct_engine_settings.dart';
import '../common/brief_notice.dart';

/// Self-service diagnostics: what the app knows about the runtime and the
/// connection, plus a copyable report with every secret redacted.
class DiagnosticsPage extends ConsumerWidget {
  const DiagnosticsPage({super.key});

  static Map<String, Object?> report({
    required LocalRuntimeState runtime,
    required AppSettings settings,
    required String connection,
    required int logLines,
  }) {
    final s = runtime.status;
    return {
      'app': AppInfo.version,
      'runtime': {
        'phase': s.phase.name,
        'abi': s.abi,
        'bundledVersion': s.bundledVersion,
        'installedVersion': s.installedVersion,
        'dshVersion': s.dshVersion,
        'nodeVersion': s.nodeVersion,
        'baseUrl': s.baseUrl,
        'token': s.token == null ? null : '<redacted>',
        'error': s.error,
        'logLines': logLines,
        ...s.launchDiagnostics,
      },
      'connection': connection,
      'settings': {
        'hasApiKey': settings.hasApiKey,
        'themeMode': settings.themeMode.name,
        'autoStartLocal': settings.autoStartLocal,
        'autoApproveCommands': settings.autoApproveCommands,
      },
    };
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final runtime = ref.watch(localRuntimeProvider);
    final settings = ref.watch(settingsProvider);
    final conn = ref.watch(localConnectionProvider);
    final status = runtime.status;
    // 同一个诊断页跑到哪个引擎的「更多 › 诊断」，就报哪个引擎 —— 引擎页自己也是按
    // 这个选择分段的，所以这里是同一个判断，不是第二套。
    // 分两半：引擎自己的行（状态 / 版本 / 错误 / 地址 / 启动方式）问引擎；
    // 架构、内置与已装版本、Node.js 说的是那个 rootfs，两个引擎共用（`codebuddy --serve`
    // 和 `dsh web` 跑在同一个 guest），照旧从运行时读。
    final local = ref.watch(localEngineProvider);
    final codebuddy = local.codebuddy;
    // 只在看 CodeBuddy 时才碰它的通道（`watchLocalEngineStatus` 也是这么分的）：
    // DSH 页不该去订阅另一台引擎的流。
    final cb = codebuddy ? ref.watch(codeBuddyEngineProvider) : const CodeBuddyStatus();
    // DSH 的地址是运行时报的 baseUrl；CodeBuddy 的地址是存下来的那一条，
    // 同一个形状（scheme://host:port），因为这一行在两页上该长得一样。
    final address = switch (local.codeBuddyUri) {
      final uri? => '${uri.scheme}://${uri.authority}',
      null => local.codeBuddyUrl,
    };
    final engineError = codebuddy
        ? (cb.error == null ? null : codeBuddyErrorText(l10n, cb.error))
        : status.error;
    final connection = switch (conn) {
      AsyncData(:final value) => value == null ? l10n.commonNotConnected : l10n.pluginsConnectedHost(value.label),
      AsyncError(:final error) => l10n.pluginsConnectionError('$error'),
      _ => l10n.pluginsConnecting,
    };
    Future<void> copyReport() async {
      final json = const JsonEncoder.withIndent('  ').convert(
        redactJson(
          report(
            runtime: runtime,
            settings: settings,
            connection: connection,
            logLines: ref.read(localRuntimeLogsProvider).length,
          ),
        ),
      );
      await Clipboard.setData(ClipboardData(text: json));
      if (context.mounted) {
        showBriefNotice(context, l10n.pluginsDiagnosticsCopied);
      }
    }

    Future<void> publishForAi() async {
      final published = await ref.read(diagnosticsPublisherProvider).publish(manual: true);
      if (!context.mounted) return;
      showBriefNotice(context, published == null ? l10n.diagnosticsForAiFailed : l10n.diagnosticsForAiDone);
    }

    return AppPage.list(
      title: l10n.pluginsDiagnostics,
      subtitle: Text(l10n.pluginsDiagnosticsDescription),
      children: [
        SettingsSection(
          title: l10n.pluginsRuntime,
          children: [
            InfoRow(label: l10n.commonStatus, value: watchLocalEngineStatus(ref).label),
            InfoRow(label: l10n.pluginsArchitecture, value: status.abi ?? '—', mono: true),
            InfoRow(label: l10n.pluginsBundledVersion, value: shortRuntimeVersion(status.bundledVersion), mono: true),
            InfoRow(
              label: l10n.pluginsInstalledVersion,
              value: shortRuntimeVersion(status.installedVersion),
              mono: true,
            ),
            // 启动方式是「启动它的那个人」写下的观察：DSH 由 `DshProcess.launchDiagnostics`
            // 写，CodeBuddy 由 `CodeBuddyProcess` 写。同一行，各取各的源——CodeBuddy 走的是
            // manifest 的 PRoot 模板，所以它报的是它自己的那一种，不是 DSH 的。
            if (codebuddy)
              RuntimeLaunchFacts(
                currentMode: cb.executionMode,
                selectedMode: cb.launchSelectedMode,
                failureReason: cb.launchFailureReason,
              )
            else
              RuntimeLaunchFacts.ofStatus(status),
            if (codebuddy)
              InfoRow(label: local.engine.label, value: cb.shownVersion ?? '—', mono: true)
            else
              InfoRow(label: 'DSH', value: status.dshVersion ?? '—', mono: true),
            InfoRow(label: 'Node.js', value: status.nodeVersion ?? '—', mono: true),
            if (engineError case final text?) InfoRow(label: l10n.pluginsErrorLabel, value: text, mono: true),
          ],
        ),
        SettingsSection(
          title: l10n.pluginsConnection,
          children: [
            InfoRow(label: l10n.pluginsAddress, value: codebuddy ? address : (status.baseUrl ?? '—'), mono: true),
            InfoRow(label: l10n.pluginsClient, value: connection),
            InfoRow(label: 'API Key', value: settings.hasApiKey ? l10n.pluginsConfigured : l10n.commonNotSet),
          ],
        ),
        SettingsSection(
          title: l10n.pluginsExport,
          children: [
            ListPageRow(
              icon: AppIcons.copy,
              title: l10n.pluginsCopyDiagnostics,
              subtitle: l10n.pluginsDiagnosticsContents,
              onTap: copyReport,
            ),
            ListPageRow(
              icon: AppIcons.bot,
              title: l10n.diagnosticsForAi,
              subtitle: l10n.diagnosticsForAiHint,
              onTap: publishForAi,
            ),
          ],
        ),
        if (ref.watch(androidSystemFeaturesProvider)) ...[const SizedBox(height: 24), const DirectEngineSettings()],
      ],
    );
  }
}

/// The engine process as the native side observes it (never the saved
/// preference), then the latest launch attempt, kept after it exits.
class RuntimeLaunchFacts extends StatelessWidget {
  const RuntimeLaunchFacts({
    super.key,
    required this.currentMode,
    required this.selectedMode,
    this.fallbackReason,
    this.failureReason,
  });

  /// DSH's reading: the launcher's own observation of the running `dsh web`.
  factory RuntimeLaunchFacts.ofStatus(RuntimeStatus status, {Key? key}) => RuntimeLaunchFacts(
    key: key,
    currentMode: status.currentExecutionMode,
    selectedMode: status.launchSelectedMode,
    fallbackReason: status.directEngineFallbackReason,
    failureReason: status.launchFailureReason,
  );

  /// How the engine was started (`proot` / `direct` / `tawcroot`), null when nothing
  /// of ours runs. Each engine answers from its own launch: this row is the same row
  /// on both pages, and the source is whichever launcher started that engine.
  final String? currentMode;
  final String? selectedMode;
  final String? fallbackReason;
  final String? failureReason;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    String method(String mode) => switch (mode) {
      'direct' => l10n.phoneLaunchDirect,
      'proot' => l10n.phoneLaunchCompatible,
      'tawcroot' => l10n.phoneLaunchTawcroot,
      'ohos-embedded' => l10n.harmonyLaunchEmbedded,
      _ => mode,
    };
    // One child of the card: keep SheetGroup's 2dp between its rows.
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 2,
      children: [
        InfoRow(
          label: l10n.phoneActualLaunchMode,
          value: switch (currentMode) {
            final String mode => method(mode),
            null => l10n.phoneLaunchNotObserved,
          },
        ),
        // A live process is that launch: the attempt only adds news once it ended.
        if (selectedMode case final selected? when currentMode == null)
          InfoRow(label: l10n.phoneLastLaunchSelection, value: method(selected)),
        if (fallbackReason case final reason?)
          InfoRow(
            label: l10n.phoneDirectRejectedReason,
            value: switch (reason) {
              'incompatibleFiles' => l10n.phoneDirectIncompatibleFiles,
              'notEnoughSpace' => l10n.phoneDirectNotEnoughSpace,
              'migrationFailed' => l10n.phoneDirectMigrationFailed,
              'directFailed' => l10n.phoneDirectLaunchFailed,
              'tawcrootFailed' => l10n.phoneTawcLaunchFailed,
              'tawcrootUnsupported' => l10n.phoneTawcUnsupported,
              'tawcrootNotBundled' || 'tawcrootApiTooOld' => l10n.phoneTawcUnavailable,
              'safeRecovery' => l10n.phoneSafeMode,
              _ => reason,
            },
          ),
        if (failureReason case final reason?)
          InfoRow(
            label: l10n.phoneLaunchFailureReason,
            value: reason == 'startFailed'
                ? l10n.phoneLaunchStartFailed
                : reason == 'ohos_node_exited'
                ? l10n.harmonyLaunchNodeExited
                : reason.startsWith('exit:') && int.tryParse(reason.substring(5)) != null
                ? l10n.phoneLaunchExited(reason.substring(5))
                : reason,
          ),
      ],
    );
  }
}
