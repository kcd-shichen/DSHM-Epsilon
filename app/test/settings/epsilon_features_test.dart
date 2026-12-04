// 「设置 → Epsilon → Epsilon 特性」这一页：入口、分组、以及点进去只有我们加的项。

import 'dart:io';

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
    expect(find.byKey(const ValueKey('epsilon-engine')), findsOneWidget);
    // 顺序照主设置页：引擎在前，终端在后。
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('epsilon-engine'))).dy,
      lessThan(tester.getTopLeft(find.byKey(const ValueKey('epsilon-terminal'))).dy),
    );
  });

  testWidgets('终端那一条进的是完整终端设置页，不是只剩羽化的副本', (tester) async {
    usePhoneView(tester);
    await tester.pumpWidget(testApp(const EpsilonFeaturesPage()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('epsilon-terminal')));
    await tester.pumpAndSettle();
    // 完整页用 `terminal-top-fade`；被删掉的分流页用的是 `epsilon-terminal-top-fade`。
    expect(find.byKey(const ValueKey('terminal-top-fade')), findsOneWidget);
    expect(find.byKey(const ValueKey('epsilon-terminal-top-fade')), findsNothing);
  });

  testWidgets('本机引擎那一条是「转到其设置」，点进去就是引擎页本身', (tester) async {
    usePhoneView(tester);
    await tester.pumpWidget(testApp(const EpsilonFeaturesPage()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('epsilon-engine')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('local-engine-dsh')), findsOneWidget);
    expect(find.byKey(const ValueKey('local-engine-codebuddy')), findsOneWidget);
  });

  testWidgets('界面那一页只列我们加的那几项，开关能翻', (tester) async {
    usePhoneView(tester);
    await tester.pumpWidget(testApp(const EpsilonInterfacePage()));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('epsilon-selection-toolbar-items')), findsOneWidget);
    expect(find.byKey(const ValueKey('epsilon-keyboard-selection')), findsOneWidget);
    expect(find.byKey(const ValueKey('epsilon-composer-voice-off')), findsOneWidget);

    // 按各自那颗开关找，不要按"页上唯一一颗 Switch"——加一行就破。
    final voice = find.descendant(
      of: find.byKey(const ValueKey('epsilon-composer-voice-off')),
      matching: find.byType(Switch),
    );
    final before = tester.widget<Switch>(voice).value;
    await tester.tap(voice);
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(voice).value, isNot(before), reason: '点一下开关应该翻过来');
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

  // 两处显示的行必须一一对应：「正主」（设置 → 界面 / 性能）和「Epsilon 副本」。
  // He 2026-11-29 抓到过一次：键盘选字只挂到了界面页，Epsilon 里没有——
  // 因为上一版测试只断言"我认识的那两行在"，没断言"该在的都在"。
  //
  // 这里不做 widget 断言，直接对源码：两处必须调**同一批** `OurRows.xxx`。
  // 视觉/文案本来就共用一份定义，所以唯一可能漂的就是"哪几行摆上去了"。
  test('界面 / 性能两处的 OurRows 必须一一对应', () {
    Set<String> calls(String source) => {
      for (final m in RegExp(r'OurRows\.(\w+)\(').allMatches(source)) m.group(1)!,
    };

    String classBody(String source, String name) {
      final start = source.indexOf('class $name');
      expect(start, isNonNegative, reason: '找不到 class $name');
      final next = source.indexOf('\nclass ', start + 1);
      return source.substring(start, next < 0 ? source.length : next);
    }

    final interfacePage = File('lib/ui/settings/interface_page.dart').readAsStringSync();
    final performancePage = File('lib/ui/settings/performance_page.dart').readAsStringSync();
    final epsilon = File('lib/ui/settings/epsilon_features_page.dart').readAsStringSync();

    expect(
      calls(interfacePage),
      isNotEmpty,
      reason: '界面页应当列出我们自建的行（否则这条测试本身失效）',
    );
    expect(
      calls(classBody(epsilon, 'EpsilonInterfacePage')),
      calls(interfacePage),
      reason: '设置 → 界面 与 设置 → Epsilon → 界面 必须摆同一批行',
    );
    expect(
      calls(classBody(epsilon, 'EpsilonPerformancePage')),
      calls(performancePage),
      reason: '设置 → 性能 与 设置 → Epsilon → 性能 必须摆同一批行',
    );
  });
}
