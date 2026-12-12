import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../remote/remote_background.dart';
import '../../runtime/background_protection.dart';
import '../../runtime/runtime_state.dart';
import '../../state/android_features.dart';
import '../../state/app_info.dart';
import '../../state/notify_state.dart';
import '../common/brief_notice.dart';
import '../shell/page_frame.dart';
import '../theme/theme.dart';
import 'settings_widgets.dart';

/// Platform-specific background guidance and opt-in native protection.
class BackgroundGuidePage extends ConsumerWidget {
  const BackgroundGuidePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ref.watch(androidSystemFeaturesProvider) ? const _KeepRunningGuide() : const _SuspendedPage();
}

/// Keeping conversations running in the background: the system battery
/// exemption and the app's own background-protection switches.
class _KeepRunningGuide extends ConsumerStatefulWidget {
  const _KeepRunningGuide();

  @override
  ConsumerState<_KeepRunningGuide> createState() => _KeepRunningGuideState();
}

class _KeepRunningGuideState extends _ProtectionPageState<_KeepRunningGuide> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () {
        ref.invalidate(batteryExemptProvider);
        if (ref.read(operatingSystemProvider) == 'android') ref.invalidate(backgroundProtectionProvider);
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Widget _androidProtectionSection(BackgroundProtection protection, {required bool readFailed}) {
    final l10n = context.l10n;
    final servicesOff = protection.error == 'android_background_location_services_disabled';
    final locationIssue = switch ((protection.locationEnabled, servicesOff, protection.locationAuthorization)) {
      (true, true, _) => l10n.backgroundProtectionLocationServicesOff,
      (true, false, 'notDetermined') => l10n.androidBackgroundProtectionNeedsLocation,
      (true, false, 'authorizedWhenInUse') => l10n.androidBackgroundProtectionNeedsAlways,
      _ => null,
    };
    final issues = [?locationIssue, if (protection.hasError && !servicesOff) l10n.backgroundProtectionUnavailable];
    final issue = issues.isEmpty ? null : issues.join(' · ');
    final canOpenSettings = !readFailed && locationIssue != null && !_updating;
    return SettingsSection(
      title: l10n.androidBackgroundProtectionTitle,
      footer: Text(l10n.backgroundProtectionDescription),
      children: [
        ..._audioAndLocationSwitches(protection, android: true),
        SettingsTile(
          key: const ValueKey('background-protection-status'),
          title: l10n.backgroundProtectionStatus,
          subtitle: readFailed ? l10n.backgroundProtectionUnavailable : _audioAndLocationStatus(protection, issue),
          chevron: canOpenSettings,
          onTap: canOpenSettings ? () => unawaited(_openProtectionSettings()) : null,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final protection = ref.watch(operatingSystemProvider) == 'android'
        ? ref.watch(backgroundProtectionProvider)
        : const AsyncData<BackgroundProtection?>(null);
    final actual = protection.value;
    // Null without the native side (or on error): no row.
    final exempt = ref.watch(batteryExemptProvider).value;
    final app = AppInfo.name;
    return AppPage.list(
      title: l10n.pluginsBackgroundTitle,
      subtitle: Text(l10n.pluginsBackgroundDescription),
      children: [
        if (exempt != null)
          SettingsSection(
            title: l10n.pluginsSystem,
            children: [
              SettingsTile(
                title: l10n.pluginsSystemBatteryOptimization,
                value: Text(
                  exempt ? l10n.pluginsTurnedOff : l10n.pluginsNotTurnedOff,
                  style: TextStyle(color: exempt ? null : DshColors.of(context).warning),
                ),
                onTap: exempt
                    ? null
                    : () async {
                        await ref.read(runtimeBridgeProvider).requestBatteryExempt();
                        if (mounted) ref.invalidate(batteryExemptProvider);
                      },
              ),
            ],
          ),
        if (actual != null && actual.supported) _androidProtectionSection(actual, readFailed: protection.hasError),
        if (ref.watch(operatingSystemProvider) == 'android') const _RemoteBackgroundSection(location: true),
        SettingsSection(
          title: l10n.pluginsStayOnline,
          children: [
            _Step(index: 1, text: l10n.pluginsKeepEngineNotification),
            _Step(index: 2, text: l10n.pluginsLockInRecents(app)),
          ],
        ),
      ],
    );
  }
}

abstract class _ProtectionPageState<T extends ConsumerStatefulWidget> extends ConsumerState<T> {
  bool _updating = false;

  Future<void> _setProtection({bool? audioEnabled, bool? locationEnabled, bool? taskEnabled}) async {
    if (_updating) return;
    setState(() => _updating = true);
    var failed = false;
    try {
      final result = await ref
          .read(runtimeBridgeProvider)
          .setBackgroundProtection(
            audioEnabled: audioEnabled,
            locationEnabled: locationEnabled,
            taskEnabled: taskEnabled,
          );
      failed = result == null || !result.supported;
    } catch (_) {
      failed = true;
    }
    if (!mounted) return;
    // A request is not a grant, including when the system dialog was dismissed.
    try {
      final actual = await ref.refresh(backgroundProtectionProvider.future);
      failed =
          failed ||
          actual == null ||
          !actual.supported ||
          (audioEnabled != null && actual.audioEnabled != audioEnabled) ||
          (locationEnabled != null && actual.locationEnabled != locationEnabled) ||
          (taskEnabled != null && actual.taskEnabled != taskEnabled);
    } catch (_) {
      failed = true;
    }
    if (!mounted) return;
    setState(() => _updating = false);
    if (failed) showBriefNotice(context, context.l10n.backgroundProtectionUpdateFailed);
  }

  Future<void> _openProtectionSettings() async {
    final opened = await ref.read(runtimeBridgeProvider).openBackgroundProtectionSettings();
    if (!mounted) return;
    ref.invalidate(backgroundProtectionProvider);
    if (!opened) showBriefNotice(context, context.l10n.accessOpenFailed);
  }

  String _audioAndLocationStatus(BackgroundProtection protection, String? issue) {
    final l10n = context.l10n;
    final active = switch ((protection.audioActive, protection.locationActive)) {
      (true, true) => l10n.backgroundProtectionBothActive,
      (true, false) => l10n.backgroundProtectionAudioActive,
      (false, true) => l10n.backgroundProtectionLocationActive,
      _ => null,
    };
    if (issue != null) return active == null ? issue : '$active · $issue';
    return active ??
        (protection.audioEnabled || protection.locationEnabled
            ? l10n.backgroundProtectionReady
            : l10n.backgroundProtectionOff);
  }

  List<Widget> _audioAndLocationSwitches(BackgroundProtection protection, {bool android = false}) {
    final l10n = context.l10n;
    return [
      SettingsSwitchTile(
        key: const ValueKey('background-protection-audio'),
        title: l10n.backgroundProtectionAudio,
        subtitle: android ? l10n.androidBackgroundProtectionAudioHint : l10n.backgroundProtectionAudioHint,
        value: protection.audioEnabled,
        onChanged: _updating ? null : (value) => unawaited(_setProtection(audioEnabled: value)),
      ),
      SettingsSwitchTile(
        key: const ValueKey('background-protection-location'),
        title: l10n.backgroundProtectionLocation,
        subtitle: android ? l10n.androidBackgroundProtectionLocationHint : l10n.backgroundProtectionLocationHint,
        value: protection.locationEnabled,
        onChanged: _updating ? null : (value) => unawaited(_setProtection(locationEnabled: value)),
      ),
    ];
  }
}

/// Older native hosts retain the suspension guide instead of non-working switches.
class _SuspendedPage extends ConsumerStatefulWidget {
  const _SuspendedPage();

  @override
  ConsumerState<_SuspendedPage> createState() => _SuspendedPageState();
}

class _SuspendedPageState extends _ProtectionPageState<_SuspendedPage> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () {
        ref.invalidate(notifySystemStatusProvider);
        ref.invalidate(backgroundProtectionProvider);
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _openNotifications() async {
    final opened = await ref.read(notifyChannelProvider).openSettings();
    if (!mounted) return;
    // A half-sheet over the app: there may be no resume to read again on.
    ref.invalidate(notifySystemStatusProvider);
    if (!opened) showBriefNotice(context, context.l10n.accessOpenFailed);
  }

  String _protectionStatus(BackgroundProtection protection, {required bool ios}) {
    final l10n = context.l10n;
    if (protection.cleanupPending) return l10n.backgroundProtectionCleanup;
    if (!ios) {
      if (const {
        'permission_required',
        'eligibility_required',
        'mode_unsupported',
        'unsupported',
      }.contains(protection.permissionStatus)) {
        return l10n.backgroundProtectionTaskUnavailable;
      }
      if (protection.hasError || protection.permissionStatus == 'unknown') {
        return l10n.backgroundProtectionUnavailable;
      }
      if (protection.taskActive) return l10n.backgroundProtectionTaskActive;
      return protection.taskEnabled ? l10n.backgroundProtectionReady : l10n.backgroundProtectionOff;
    }
    final String? issue;
    if (protection.locationEnabled && protection.locationAuthorization == 'restricted') {
      issue = l10n.backgroundProtectionLocationRestricted;
    } else if (protection.locationEnabled && protection.error == 'ios_background_location_services_disabled') {
      issue = l10n.backgroundProtectionLocationServicesOff;
    } else if (protection.locationEnabled && protection.locationAuthorization != 'authorizedAlways') {
      issue = l10n.backgroundProtectionNeedsAlways;
    } else if (protection.hasError) {
      issue = l10n.backgroundProtectionUnavailable;
    } else {
      issue = null;
    }
    return _audioAndLocationStatus(protection, issue);
  }

  Widget _protectionPage(BackgroundProtection protection, {required bool readFailed, required bool ios}) {
    final l10n = context.l10n;
    final settingsNeeded =
        ios &&
        protection.locationEnabled &&
        protection.locationAuthorization != 'restricted' &&
        (protection.locationAuthorization != 'authorizedAlways' ||
            protection.error == 'ios_background_location_services_disabled');
    return AppPage.list(
      title: l10n.pluginsBackgroundTitle,
      subtitle: Text(l10n.backgroundProtectionDescription),
      children: [
        SettingsSection(
          children: [
            if (ios)
              ..._audioAndLocationSwitches(protection)
            else
              SettingsSwitchTile(
                key: const ValueKey('background-protection-task'),
                title: l10n.backgroundProtectionTask,
                subtitle: l10n.backgroundProtectionTaskHint,
                value: protection.taskEnabled,
                onChanged: _updating ? null : (value) => unawaited(_setProtection(taskEnabled: value)),
              ),
            SettingsTile(
              key: const ValueKey('background-protection-status'),
              title: l10n.backgroundProtectionStatus,
              subtitle: readFailed ? l10n.backgroundProtectionUnavailable : _protectionStatus(protection, ios: ios),
              onTap: settingsNeeded && !_updating ? () => unawaited(_openProtectionSettings()) : null,
            ),
          ],
        ),
        if (!ios) const _RemoteBackgroundSection(),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final protection = ref.watch(backgroundProtectionProvider);
    final actual = protection.value;
    final os = ref.watch(operatingSystemProvider);
    if (actual != null && actual.supported && (os == 'ios' || os == 'ohos')) {
      return _protectionPage(actual, readFailed: protection.hasError, ios: os == 'ios');
    }
    final system = ref.watch(notifySystemStatusProvider).value;
    // Unknown (not answered, or it couldn't tell): no value rather than a wrong one.
    final notifications = system == null || !system.native ? null : system.allOpen;
    final longTask = ref.watch(localRuntimeProvider.select((s) => s.status.longTaskEligible));
    return AppPage.list(
      title: l10n.pluginsBackgroundTitle,
      subtitle: Text(longTask ? l10n.harmonyBackgroundSubtitleLong : l10n.harmonyBackgroundSubtitle),
      children: [
        SettingsSection(
          title: l10n.harmonyBackgroundAway,
          children: [
            SettingsTile(
              title: l10n.phoneEngineLocal,
              subtitle: longTask ? l10n.harmonyBackgroundLocalLong : l10n.harmonyBackgroundLocal,
            ),
            SettingsTile(title: l10n.harmonyBackgroundRemoteTitle, subtitle: l10n.harmonyBackgroundRemote),
          ],
        ),
        if (os == 'ohos') const _RemoteBackgroundSection(),
        SettingsSection(
          title: l10n.harmonyBackgroundLong,
          children: [
            SettingsTile(title: l10n.harmonyBackgroundStay),
            SettingsTile(title: l10n.harmonyBackgroundUseRemote),
          ],
        ),
        SettingsSection(
          footer: Text(l10n.harmonyNotifyWhy),
          children: [
            SettingsTile(
              key: const ValueKey('background-notifications'),
              title: l10n.pluginsNotifications,
              value: notifications == null
                  ? null
                  : Text(
                      notifications ? l10n.accessStateOn : l10n.accessStateOff,
                      style: notifications ? null : TextStyle(color: DshColors.of(context).warning),
                    ),
              onTap: () => unawaited(_openNotifications()),
            ),
          ],
        ),
      ],
    );
  }
}

class _RemoteBackgroundSection extends ConsumerWidget {
  const _RemoteBackgroundSection({this.location = false});

  final bool location;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final options = ref.watch(remoteBackgroundOptionsProvider).value;
    return SettingsSection(
      title: l10n.remoteBackgroundProtectionTitle,
      children: [
        SettingsSwitchTile(
          key: const ValueKey('remote-background-audio'),
          title: l10n.backgroundProtectionAudio,
          subtitle: l10n.remoteBackgroundAudioHint,
          value: options?.audio ?? false,
          onChanged: options == null
              ? null
              : (value) => _set(context, () => ref.read(remoteBackgroundOptionsProvider.notifier).setAudio(value)),
        ),
        if (location)
          SettingsSwitchTile(
            key: const ValueKey('remote-background-location'),
            title: l10n.backgroundProtectionLocation,
            subtitle: l10n.remoteBackgroundLocationHint,
            value: options?.location ?? false,
            onChanged: options == null
                ? null
                : (value) => _set(context, () async {
                    if (value && !await requestRemoteBackgroundLocation()) {
                      if (context.mounted) showBriefNotice(context, l10n.remoteBackgroundLocationPermission);
                      return;
                    }
                    if (context.mounted) await ref.read(remoteBackgroundOptionsProvider.notifier).setLocation(value);
                  }),
          ),
      ],
    );
  }

  Future<void> _set(BuildContext context, Future<void> Function() change) async {
    try {
      await change();
    } catch (_) {
      if (context.mounted) showBriefNotice(context, context.l10n.backgroundProtectionUpdateFailed);
    }
  }
}

class _Step extends StatelessWidget {
  const _Step({required this.index, required this.text});

  final int index;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: SettingsMetrics.rowHeight),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(SettingsMetrics.inset, 8, SettingsMetrics.inset, 8),
        child: Row(
          children: [
            SizedBox.square(
              dimension: SettingsMetrics.icon,
              child: Center(
                child: DecoratedBox(
                  decoration: ShapeDecoration(color: scheme.primaryContainer, shape: const CircleBorder()),
                  child: SizedBox.square(
                    dimension: 24,
                    child: Center(
                      child: Text(
                        '$index',
                        style: AppType.tabular(theme.textTheme.labelMedium!.copyWith(color: scheme.onPrimaryContainer)),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: SettingsMetrics.iconGap),
            Expanded(child: Text(text, style: settingsTitleStyle(context))),
          ],
        ),
      ),
    );
  }
}
