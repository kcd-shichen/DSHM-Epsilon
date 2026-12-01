// 本机引擎页的版面事实，量出来而不是看一眼：
//
//   1. 两个引擎的「启动·停止·重启」那一行，到下面「启动」那一栏的距离必须相同，
//      而且是同一处代码给的（不是两个各写一遍的 16 / 24）。
//   2. 选择行副标题里的地址只在引擎真的在跑时出现 —— 存着的地址是偏好，不是证据。
//   3. 运行环境在「日志」和「更多」之下，两个引擎页都如此。
//   4. 运行环境的地址那一行就是改地址的入口（DSH 改端口，CodeBuddy 改整条）。

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/runtime/runtime_bridge.dart';
import 'package:dsh_app/runtime/runtime_state.dart';
import 'package:dsh_app/state/codebuddy_engine.dart';
import 'package:dsh_app/state/local_engine_state.dart';
import 'package:dsh_app/state/settings_state.dart';
import 'package:dsh_app/ui/engine/engine_screen.dart';
import 'package:dsh_app/ui/settings/settings_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

const _running = CodeBuddyStatus(
  phase: CodeBuddyPhase.running,
  port: 4599,
  version: '2.184.0',
  installedVersion: '2.184.0',
);

const _stopped = CodeBuddyStatus(installedVersion: '2.184.0');

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  /// A phone tall enough for the whole page, so one screenshot holds 日志、更多、
  /// 运行环境 and their order can be read off the rectangles.
  Future<void> pump(
    WidgetTester tester, {
    required LocalEngine engine,
    CodeBuddyStatus codebuddy = _stopped,
    int? port,
    RuntimePhase phase = RuntimePhase.installed,
  }) async {
    usePhoneSurface(tester);
    tester.view.physicalSize = const Size(390 * 2, 2400 * 2);
    // A second page in the same test is a new app: let the old container go, so
    // the overrides below are the ones that build (a kept notifier would answer
    // with the previous engine's state).
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(
      goldenApp(
        home: const EngineScreen(),
        brightness: Brightness.light,
        overrides: [
          localEngineProvider.overrideWith(
            () => _Chosen(LocalEngineState(engine: engine, dshPort: port)),
          ),
          codeBuddyEngineProvider.overrideWith(() => _CodeBuddy(codebuddy)),
          codeBuddyLogsProvider.overrideWith((ref) => Stream<List<String>>.value(const [])),
          localRuntimeProvider.overrideWith(
            () => RecordingRuntime(
              LocalRuntimeState(loaded: true, status: RuntimeStatus(phase: phase)),
            ),
          ),
          runtimeBridgeProvider.overrideWithValue(FakeBridge()),
          settingsProvider.overrideWith(() => FakeSettings(const AppSettings(loaded: true))),
        ],
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
  }

  testWidgets('both engine pages keep the action row the same distance from 启动', (tester) async {
    final gaps = <LocalEngine, double>{};
    final rows = <LocalEngine, Rect>{};
    for (final engine in LocalEngine.values) {
      await pump(tester, engine: engine);
      final slot = find.byKey(const ValueKey('engine-actions'));
      expect(slot, findsOneWidget, reason: engine.name);
      expect(
        tester.widget<Padding>(slot).padding,
        const EdgeInsets.fromLTRB(16, 0, 16, 24),
        reason: '${engine.name}: one constant, both pages',
      );
      final row = tester.getRect(find.descendant(of: slot, matching: find.byType(Row)).first);
      final startup = tester.getRect(find.byType(EngineStartupSection));
      rows[engine] = row;
      gaps[engine] = startup.top - row.bottom;
      debugPrint('[rect] ${engine.name}: row=$row 启动=$startup gap=${gaps[engine]}');
    }
    expect(rows[LocalEngine.dsh]!.height, rows[LocalEngine.codebuddy]!.height);
    expect(gaps[LocalEngine.dsh], closeTo(gaps[LocalEngine.codebuddy]!, 0.01));
  });

  testWidgets('the row subtitle names the address only while the engine answers', (tester) async {
    await pump(tester, engine: LocalEngine.codebuddy);
    final tile = find.byKey(const ValueKey('local-engine-codebuddy'));
    expect(tester.widget<SettingsTile>(tile).subtitle, 'v2.184.0');
    // Choosing is the only thing this row does now; editing lives in 运行环境.
    expect(tester.widget<SettingsTile>(tile).chevron, isNull);

    await pump(tester, engine: LocalEngine.codebuddy, codebuddy: _running);
    expect(tester.widget<SettingsTile>(tile).subtitle, 'v2.184.0 · 127.0.0.1:4599');
  });

  testWidgets('运行环境 comes after 日志 and 更多 on both pages', (tester) async {
    for (final engine in LocalEngine.values) {
      await pump(tester, engine: engine);
      final logs = tester.getRect(find.text(appL10n.phoneEngineLogs));
      final more = tester.getRect(find.text(appL10n.commonMore));
      final runtime = tester.getRect(find.text(appL10n.phoneEngineRuntime));
      debugPrint('[rect] ${engine.name}: 日志=$logs 更多=$more 运行环境=$runtime');
      expect(logs.top, lessThan(more.top), reason: engine.name);
      expect(more.top, lessThan(runtime.top), reason: engine.name);
    }
  });

  testWidgets('both engines ask before they stop', (tester) async {
    for (final engine in LocalEngine.values) {
      await pump(
        tester,
        engine: engine,
        codebuddy: _running,
        phase: RuntimePhase.running,
      );
      await tester.tap(find.text(appL10n.commonStop).first);
      await tester.pumpAndSettle();
      expect(find.text(appL10n.phoneEngineStopTitle), findsOneWidget, reason: engine.name);
      await tester.tap(find.text(appL10n.commonCancel));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('运行环境 states the same three facts, and its address is the way to change it', (tester) async {
    await pump(tester, engine: LocalEngine.dsh, port: 3099);
    expect(find.text(appL10n.commonStatus), findsOneWidget);
    expect(find.text(appL10n.commonVersion), findsOneWidget);
    expect(find.text(appL10n.engineFieldAddress), findsOneWidget);
    expect(find.text('127.0.0.1:3099'), findsOneWidget);

    await tester.tap(find.text(appL10n.engineFieldAddress));
    await tester.pumpAndSettle();
    expect(find.text(appL10n.engineFieldPort), findsOneWidget);
    await tester.enterText(find.byType(TextField), '3100');
    await tester.tap(find.text(appL10n.commonSave));
    await tester.pumpAndSettle();
    expect(find.text('127.0.0.1:3100'), findsOneWidget);

    await pump(tester, engine: LocalEngine.codebuddy);
    expect(find.text(appL10n.engineFieldAddress), findsOneWidget);
    // 架构这一条两页都有（CodeBuddy 跑在同一个 guest 里，ABI 是 guest 的）。
    expect(find.text(appL10n.phoneEngineArchitecture), findsOneWidget);
    await tester.tap(find.text(appL10n.engineFieldAddress));
    await tester.pumpAndSettle();
    expect(find.text(appL10n.engineFieldAddress), findsNWidgets(2)); // 行 + 对话框标题
  });
}
