// 选 CodeBuddy 之后，原生界面没有引擎可连（S3 的垫片才接上）。所以
// 「引擎未运行」那两个空态不许去起一个这里用不上的引擎。
//
// He 2026-12-01 的 R4：留规则、不留词。空态只说「引擎未运行」，不给按钮 ——
// 「对话在它自己的网页里」那种话是把临时的权宜写进产品，S3 之后还得删。
// 两处少一处就是一个白起的引擎，所以这里对源码断言「两处都有这条规则」。

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('聊天页与抽屉的空态都认得引擎选择，且都不给动作', () {
    const sites = [
      'lib/ui/chat/chat_screen.dart',
      'lib/ui/shell/sessions_drawer.dart',
    ];
    for (final path in sites) {
      final source = File(path).readAsStringSync();
      expect(source.contains('localEngineProvider).codebuddy'), isTrue, reason: '$path 少了引擎判断');
      expect(source.contains('openDshWeb('), isFalse, reason: '$path 又把网页写进了空态');
      expect(source.contains('shellOpenWeb'), isFalse, reason: '$path 还留着中间词条');
    }
  });

  test('空态那两条中间词条已经删干净（parts 与生成物都不许回潮）', () {
    for (final path in ['lib/l10n/parts/shell_zh.arb', 'lib/l10n/parts/shell_en.arb']) {
      final source = File(path).readAsStringSync();
      expect(source.contains('shellCodeBuddyNativePending'), isFalse, reason: path);
      expect(source.contains('shellOpenWeb'), isFalse, reason: path);
    }
  });
}
