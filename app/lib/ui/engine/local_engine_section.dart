// 引擎: which backend 本机 runs — DSH's own `dsh web`, or a `codebuddy
// --serve`. Sits under the hero on the 本机引擎 page because it decides what
// everything below it is about.
//
// Not a 界面 choice: 界面 (ui_mode_state.dart) still says how any engine is
// shown — the native interface or that engine's own web UI.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../runtime/runtime_state.dart';
import '../../state/local_engine_state.dart';
import '../settings/settings_widgets.dart';
import '../theme/app_icons.dart';
import 'codebuddy_address_sheet.dart';

/// `v0.2.2-rc.1 · 127.0.0.1:3080`, whichever halves are known; null for neither.
String? dshEngineSubtitle(String? version, String? authority) {
  final parts = <String>[
    if (version != null) 'v$version',
    if (authority != null) authority,
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}

class LocalEngineSection extends ConsumerWidget {
  const LocalEngineSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final state = ref.watch(localEngineProvider);
    if (!state.loaded) return const SizedBox.shrink();
    final status = ref.watch(localRuntimeProvider.select((s) => s.status));
    return SettingsSection(
      children: [
        for (final engine in LocalEngine.values)
          SettingsTile(
            key: ValueKey('local-engine-${engine.name}'),
            title: engine.label,
            subtitle: switch (engine) {
              LocalEngine.dsh => dshEngineSubtitle(
                status.dshVersion,
                Uri.tryParse(status.baseUrl ?? '')?.authority,
              ),
              LocalEngine.codebuddy => state.codeBuddyUrl,
            },
            trailing: Icon(
              state.engine == engine ? AppIcons.radioOn : AppIcons.radioOff,
              size: 24,
            ),
            onTap: () => unawaited(ref.read(localEngineProvider.notifier).setEngine(engine)),
          ),
        // The address is the whole of the CodeBuddy half, so it sits with the
        // choice rather than in a section of its own.
        if (state.codebuddy)
          SettingsTile(
            key: const ValueKey('local-engine-codebuddy-address'),
            title: l10n.engineFieldAddress,
            value: Text(state.codeBuddyUrl, maxLines: 1, overflow: TextOverflow.ellipsis),
            chevron: true,
            onTap: () => unawaited(openCodeBuddyAddressSheet(context, ref)),
          ),
      ],
    );
  }
}
