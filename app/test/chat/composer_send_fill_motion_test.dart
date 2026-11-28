// 发送键的底色：没字（灰）→ 有字（实心）要**渐变**过去，不许一帧硬切。
//
// 2026-11-29 He 对着 1.3 看出来的。根因不是"没换 AnimatedContainer"，而是
// `Pressable` 在 onTap 为 null 时会换成另一套 tree（Listener 那条），那棵子树被
// 整体重建，`AnimatedContainer` 每次都从终值起算——看着就是一帧切过去。
//
// 这条断言逐帧读那颗键**当前画出来的底色**（AnimatedContainer 内部 DecoratedBox 的
// decoration，不是目标值），要求中间至少出现两种不同的颜色。

import 'package:dsh_app/ui/chat/composer.dart';
import 'package:dsh_app/ui/chat/widgets/attachments.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';

Finder get _shape => find.byKey(const ValueKey('composer-send-shape'));

Color? _fill(WidgetTester tester) {
  final box = find.descendant(of: _shape, matching: find.byType(DecoratedBox)).first;
  final decoration = tester.widget<DecoratedBox>(box).decoration;
  return decoration is BoxDecoration ? decoration.color : null;
}

void main() {
  setUpAll(loadTestFonts);

  testWidgets('有字没字之间，键底色是渐变过去的', (tester) async {
    usePhoneView(tester);
    final input = TextEditingController();
    addTearDown(input.dispose);
    await tester.pumpWidget(
      testApp(
        Scaffold(
          body: Column(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Composer(
                  controller: input,
                  connected: true,
                  running: false,
                  onSend: () {},
                  onStop: () {},
                  leading: AttachButton(onPressed: () {}),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final empty = _fill(tester);
    expect(empty, isNotNull, reason: '空草稿时键底应该有个颜色（灰的）');

    input.text = '好';
    await tester.pump();
    final colors = <Color?>[_fill(tester)];
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      colors.add(_fill(tester));
    }
    await tester.pumpAndSettle();
    final full = _fill(tester);
    colors.add(full);

    expect(full, isNot(empty), reason: '打了字以后颜色应该变了');
    expect(
      colors.toSet().length,
      greaterThanOrEqualTo(3),
      reason: '底色只有 ${colors.toSet().length} 种值：这是一帧切过去的，不是渐变。逐帧：$colors',
    );
    expect(colors.first, empty, reason: '第一帧还没开始变');
    expect(colors.last, full);
  });

  testWidgets('那颗键的形状是带时长的 AnimatedContainer', (tester) async {
    usePhoneView(tester);
    await tester.pumpWidget(
      testApp(
        Scaffold(
          body: Column(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Composer(
                  controller: TextEditingController(),
                  connected: true,
                  running: false,
                  onSend: () {},
                  onStop: () {},
                  leading: AttachButton(onPressed: () {}),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<AnimatedContainer>(_shape).duration, isNot(Duration.zero));
  });
}
