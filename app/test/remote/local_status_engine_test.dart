// 本机那一行的状态取「选中的引擎」，不是永远取 DSH 的 runtime。
//
// He 2026-12-01：选了 CodeBuddy 之后，主机/抽屉里的本机仍然显示「已停止」——
// 因为那一处只读 localRuntimeProvider。这里把两种引擎的四种相位都量一遍。

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/runtime/runtime_bridge.dart';
import 'package:dsh_app/runtime/runtime_state.dart';
import 'package:dsh_app/state/codebuddy_engine.dart';
import 'package:dsh_app/state/local_engine_state.dart';
import 'package:dsh_app/state/settings_state.dart';
import 'package:dsh_app/ui/common/status_dot.dart';
import 'package:dsh_app/ui/remote/host_status.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../safe_mode/support.dart';
import '../shell/golden_harness.dart';

class _Chosen extends LocalEngineController {
  _Chosen(this.initial);

  final LocalEngineState initial;

  @override
  LocalEngineState build() => initial;
}

class _CodeBuddy extends CodeBuddyEngine {
  _CodeBuddy(this.initial);

  final CodeBuddyStatus initial;

  @override
  CodeBuddyStatus build() => initial;
}

/// One line: what the 本机 row would say.
class _Probe extends ConsumerWidget {
  const _Probe();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = watchLocalEngineStatus(ref);
    return Text('${view.tone.name}|${view.label}', key: const ValueKey('probe'));
  }
}

void main() {
  Future<String> label(
    WidgetTester tester, {
    required LocalEngine engine,
    RuntimePhase phase = RuntimePhase.installed,
    CodeBuddyStatus codebuddy = const CodeBuddyStatus(installedVersion: '2.184.0'),
  }) async {
    await tester.pumpWidget(
      goldenApp(
        home: const _Probe(),
        brightness: Brightness.light,
        overrides: [
          localEngineProvider.overrideWith(() => _Chosen(LocalEngineState(engine: engine))),
          codeBuddyEngineProvider.overrideWith(() => _CodeBuddy(codebuddy)),
          localRuntimeProvider.overrideWith(
            () => RecordingRuntime(LocalRuntimeState(loaded: true, status: RuntimeStatus(phase: phase))),
          ),
          settingsProvider.overrideWith(() => FakeSettings(const AppSettings(loaded: true))),
        ],
      ),
    );
    await tester.pump();
    final text = tester.widget<Text>(find.byKey(const ValueKey('probe'))).data!;
    return text.split('|').last;
  }

  testWidgets('DSH 选着时读的是 DSH 的运行时', (tester) async {
    expect(
      await label(tester, engine: LocalEngine.dsh, phase: RuntimePhase.running),
      appL10n.commonRunning,
    );
  });

  testWidgets('选了 CodeBuddy，本机那一行说的是 CodeBuddy 的状态', (tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    expect(
      await label(tester, engine: LocalEngine.codebuddy),
      appL10n.commonStopped,
      reason: 'DSH 的 runtime 是 installed（已停止），但那不是选中的引擎',
    );
    await tester.pumpWidget(const SizedBox.shrink());
    expect(
      await label(
        tester,
        engine: LocalEngine.codebuddy,
        codebuddy: const CodeBuddyStatus(
          phase: CodeBuddyPhase.running,
          port: 4599,
          version: '2.184.0',
          installedVersion: '2.184.0',
        ),
      ),
      appL10n.commonRunning,
    );
  });
}
