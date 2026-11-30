// 引擎: which backend 本机 runs — DSH's own `dsh web`, or a `codebuddy
// --serve`. Sits under the hero on the 本机引擎 page because it decides what
// everything below it is about.
//
// Not a 界面 choice: 界面 (ui_mode_state.dart) still says how any engine is
// shown — the native interface or that engine's own web UI.
//
// Both rows are always here, each with its own spot in the settings index
// (spots.dart): the index requires every row to exist in every state, so the
// address is not a row of its own here. A tap on either row means the same thing
// — choose this engine — and the address is edited where it is a fact about the
// engine: 运行环境 › 地址 on that engine's page (He 2026-12-01).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../runtime/runtime_state.dart';
import '../../state/codebuddy_engine.dart';
import '../../state/local_engine_state.dart';
import '../settings/settings_widgets.dart';
import '../theme/app_icons.dart';

/// `v0.2.2-rc.1 · 127.0.0.1:3080`, whichever halves are known; null for neither.
///
/// Empty counts as unknown: `Uri.tryParse('')` yields an empty authority
/// rather than null, and an empty subtitle string would still reserve the
/// two-line row height while drawing nothing.
String? dshEngineSubtitle(String? version, String? authority) {
  final parts = <String>[
    if (version != null && version.isNotEmpty) 'v$version',
    if (authority != null && authority.isNotEmpty) authority,
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}

class LocalEngineSection extends ConsumerWidget {
  const LocalEngineSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Rendered from the first frame with the default state: gating on
    // `loaded` would grow the page under whoever is already scrolling it, and
    // the default (DSH, the printed address) is the right first-launch answer
    // anyway — a stored choice lands one frame later.
    final state = ref.watch(localEngineProvider);
    final status = ref.watch(localRuntimeProvider.select((s) => s.status));
    final codebuddy = ref.watch(codeBuddyEngineProvider);
    IconData mark(LocalEngine engine) => state.engine == engine ? AppIcons.radioOn : AppIcons.radioOff;
    return SettingsSection(
      children: [
        SettingsTile(
          key: const ValueKey('local-engine-dsh'),
          spot: Spots.localEngineDsh,
          title: LocalEngine.dsh.label,
          subtitle: dshEngineSubtitle(
            status.dshVersion,
            Uri.tryParse(status.baseUrl ?? '')?.authority,
          ),
          trailing: Icon(mark(LocalEngine.dsh), size: 24),
          onTap: () => unawaited(_choose(context, ref, LocalEngine.dsh)),
        ),
        // The same tap as the row above: choose this engine. Editing the address is
        // not a meaning this row can carry — it lives in 运行环境 › 地址.
        SettingsTile(
          key: const ValueKey('local-engine-codebuddy'),
          spot: Spots.localEngineCodeBuddy,
          title: LocalEngine.codebuddy.label,
          // The same line DSH's row carries: the installed version, and the address
          // only while something answers there. A stored address is a preference,
          // not evidence that anything is listening on it.
          subtitle: dshEngineSubtitle(
            codebuddy.shownVersion,
            codebuddy.running ? state.codeBuddyUri?.authority : null,
          ),
          trailing: Icon(mark(LocalEngine.codebuddy), size: 24),
          onTap: () => unawaited(_choose(context, ref, LocalEngine.codebuddy)),
        ),
      ],
    );
  }
}

/// A choice the store refused is said out loud: the row goes back, and a
/// preference that would vanish at the next launch is not left looking saved.
Future<void> _choose(BuildContext context, WidgetRef ref, LocalEngine engine) async {
  final saved = await ref.read(localEngineProvider.notifier).setEngine(engine);
  if (saved || !context.mounted) return;
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(context.l10n.commonSaveFailed)));
}
