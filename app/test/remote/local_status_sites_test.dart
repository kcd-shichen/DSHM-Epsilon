// 本机状态只有一个入口。
//
// R3 第一次只改了 `watchHostStatus()`（抽屉 / 侧栏 / 聊天页头都走它），
// 而设置首页那颗「本机引擎」chip、概览卡底下那行、诊断页的状态行各读各的
// `EngineStatusView.of(localRuntimeProvider)` — 只认 DSH。于是选了 CodeBuddy
// 之后设置里仍报「已停止」(He 2026-12-01)。
//
// 这里对源码断言那几处都走同一个入口。不测像素：这条说的是"谁在答"，
// 不是"答得多好看"，widget 测试要搭整个 runtime 才看得见，得不偿失。

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('诊断的运行环境读的是选中的引擎，不是 DSH', () {
    final source = File('lib/ui/settings/diagnostics_page.dart').readAsStringSync();
    // 版本、地址、错误三处都得问过引擎选择（He 2026-12-01：诊断里全是 DSH 的读数）。
    expect(source, contains('cb.shownVersion'), reason: '版本行没按引擎分流');
    expect(source, contains('codeBuddyErrorText('), reason: '错误行没按引擎分流');
    expect(source, contains('local.codeBuddyUri'), reason: '地址行没按引擎分流');
  });

  test('设置与诊断的本机状态都走 watchLocalEngineStatus', () {
    const sites = [
      'lib/ui/settings/settings_screen.dart',
      'lib/ui/settings/diagnostics_page.dart',
    ];
    for (final path in sites) {
      final source = File(path).readAsStringSync();
      expect(source, contains('watchLocalEngineStatus'), reason: '$path 没走统一入口');
      expect(
        source,
        isNot(contains('EngineStatusView.of(')),
        reason: '$path 还在直接读 DSH 的运行时',
      );
    }
  });
}
