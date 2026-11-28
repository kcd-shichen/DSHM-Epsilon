// 「设置 → Epsilon → Epsilon 特性」这一页：入口、分组、以及点进去只有我们加的项。

import 'package:dsh_app/ui/settings/epsilon_features_page.dart';
import 'package:dsh_app/state/composer_voice_off.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../chat/support/harness.dart';

void main() {
  setUpAll(loadTestFonts);

  testWidgets('索引页按外侧的归属摆：通用 → 界面 / 性能', (tester) async {
    usePhoneView(tester);
    await tester.pumpWidget(testApp(const EpsilonFeaturesPage()));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('epsilon-interface')), findsOneWidget);
    expect(find.byKey(const ValueKey('epsilon-performance')), findsOneWidget);
    expect(find.byKey(const ValueKey('epsilon-terminal')), findsOneWidget);
  });

  testWidgets('界面那一页只列我们加的两项，开关能翻', (tester) async {
    usePhoneView(tester);
    await tester.pumpWidget(testApp(const EpsilonInterfacePage()));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('epsilon-selection-toolbar-items')), findsOneWidget);
    expect(find.byKey(const ValueKey('epsilon-composer-voice-off')), findsOneWidget);

    final before = tester.widget<Switch>(find.byType(Switch)).value;
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(find.byType(Switch)).value, isNot(before), reason: '点一下开关应该翻过来');
  });

  testWidgets('性能那一页有我们那两个排查开关', (tester) async {
    usePhoneView(tester);
    await tester.pumpWidget(testApp(const EpsilonPerformancePage()));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('epsilon-dev-header-blur')), findsOneWidget);
    expect(find.byKey(const ValueKey('epsilon-dev-veil')), findsOneWidget);
  });

  test('开关默认是"关闭语音"', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(composerVoiceOffProvider), isTrue);
  });
}
