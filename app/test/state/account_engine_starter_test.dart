// 签名要的是原生界面连着的那个引擎。选 CodeBuddy 时把 DSH 拉起来不是答案：
// 白占一份内存和一个端口，界面仍然连不上（He 2026-12-01 的 R5）。

import 'package:dsh_app/runtime/runtime_bridge.dart';
import 'package:dsh_app/runtime/runtime_state.dart';
import 'package:dsh_app/state/account_state.dart';
import 'package:dsh_app/state/local_engine_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../safe_mode/support.dart';

class _Chosen extends LocalEngineController {
  _Chosen(this.initial);

  final LocalEngineState initial;

  @override
  LocalEngineState build() => initial;
}

ProviderContainer _container(LocalEngine engine, RecordingRuntime runtime) => ProviderContainer(
  overrides: [
    localRuntimeProvider.overrideWith(() => runtime),
    localEngineProvider.overrideWith(() => _Chosen(LocalEngineState(engine: engine))),
  ],
);

void main() {
  test('选 CodeBuddy 时签名不去拉起 DSH', () async {
    final runtime = RecordingRuntime(
      LocalRuntimeState(loaded: true, status: const RuntimeStatus(phase: RuntimePhase.installed)),
    );
    final container = _container(LocalEngine.codebuddy, runtime);
    addTearDown(container.dispose);
    await container.read(accountEngineStarterProvider)();
    expect(runtime.starts, isEmpty);
  });

  test('选 DSH 时还是照旧把它拉起来', () async {
    final runtime = RecordingRuntime(
      LocalRuntimeState(loaded: true, status: const RuntimeStatus(phase: RuntimePhase.installed)),
    );
    final container = _container(LocalEngine.dsh, runtime);
    addTearDown(container.dispose);
    await container.read(accountEngineStarterProvider)();
    expect(runtime.starts, ['start']);
  });
}
