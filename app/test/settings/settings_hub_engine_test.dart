// 双引擎设置框架：hub 的引擎层按选中引擎整块换。
//
// 2026-12-04 定的做法：通用层常驻，引擎层（AI、能力、引擎参数）只在 DSH 下出现；
// CodeBuddy 自己的那一块等它的模型/权限页接上 ACP 后再补。

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/runtime/runtime_state.dart';
import 'package:dsh_app/state/codebuddy_engine.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/state/local_engine_state.dart';
import 'package:dsh_app/state/settings_state.dart';
import 'package:dsh_app/ui/settings/settings_screen.dart';
import 'package:dsh_app/ui/settings/settings_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../phone/support.dart' show FixedActiveHost, FixedHosts;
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

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<List<String>> sections(WidgetTester tester, LocalEngine engine) async {
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(390 * 2, 2600 * 2);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      goldenApp(
        home: const SettingsScreen(),
        brightness: Brightness.light,
        overrides: [
          activeHostProvider.overrideWith(() => FixedActiveHost(HostRef.local)),
          hostsProvider.overrideWith(FixedHosts.new),
          localEngineProvider.overrideWith(() => _Chosen(LocalEngineState(engine: engine))),
          codeBuddyEngineProvider.overrideWith(
            () => _CodeBuddy(const CodeBuddyStatus(installedVersion: '2.189.0')),
          ),
          localRuntimeProvider.overrideWith(
            () => FakeRuntime(const LocalRuntimeState(loaded: true, status: runningStatus)),
          ),
          settingsProvider.overrideWith(() => FakeSettings(const AppSettings(loaded: true))),
        ],
      ),
    );
    await tester.pumpAndSettle();
    return [for (final s in tester.widgetList<SettingsSection>(find.byType(SettingsSection))) s.title!];
  }

  testWidgets('DSH：AI、能力、主机都在', (tester) async {
    final titles = await sections(tester, LocalEngine.dsh);
    expect(titles, containsAll([appL10n.hubGroupAi, appL10n.hubGroupCapabilities, appL10n.hubGroupHosts]));
  });

  testWidgets('CodeBuddy：引擎层整块不出现，通用层还在', (tester) async {
    final titles = await sections(tester, LocalEngine.codebuddy);
    expect(titles, isNot(contains(appL10n.hubGroupAi)));
    expect(titles, isNot(contains(appL10n.hubGroupCapabilities)));
    expect(titles, containsAll([appL10n.hubSettingsAppearance, appL10n.hubGroupGeneral, appL10n.hubGroupHosts]));
  });
}
