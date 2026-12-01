// 选 CodeBuddy 之后，原生界面没有引擎可连（S3 的垫片才接上）。所以
// 「引擎未运行」那两个空态不许再给一个「启动引擎」——那会起一个这里用不上的东西。
//
// He 2026-12-01 的 R4。两处少一处就是一个白起的引擎，所以这里对源码断言
// 「两处都有这条规则」（与 epsilon_features_test 对 OurRows 的做法同一路数）。

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('聊天页与抽屉的空态都认得引擎选择，也都给的是网页', () {
    const sites = ['lib/ui/chat/chat_screen.dart', 'lib/ui/shell/sessions_drawer.dart'];
    for (final path in sites) {
      final source = File(path).readAsStringSync();
      expect(source.contains('localEngineProvider).codebuddy'), isTrue, reason: '$path 少了引擎判断');
      expect(source.contains('openDshWeb('), isTrue, reason: '$path 没有通往网页的路');
      expect(source.contains('shellOpenWeb'), isTrue, reason: '$path 的动作文案不是「打开网页版」');
    }
  });
}
