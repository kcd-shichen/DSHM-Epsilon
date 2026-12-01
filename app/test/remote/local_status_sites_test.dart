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
  // 诊断页是同一张卡，跑到哪个引擎的「更多 › 诊断」就报哪个引擎（He 2026-12-02：
  // 「使诊断页对所在引擎页读取所在引擎的参数」）。分两半断言：
  // 引擎自己的行问引擎；rootfs 的事实（架构 / 两个版本 / Node）两边共用，必须还在。
  test('诊断 › 运行环境 的引擎行问所在引擎，共用的行照旧', () {
    final source = File('lib/ui/settings/diagnostics_page.dart').readAsStringSync();

    // 引擎自己的四行：版本、错误、地址，以及启动方式那一段的归属。
    expect(source, contains('cb.shownVersion'), reason: '版本行没问 CodeBuddy');
    expect(source, contains('codeBuddyErrorText(l10n'), reason: '错误行没问 CodeBuddy');
    expect(source, contains('codeBuddyUri'), reason: '地址行没问 CodeBuddy');
    // 启动方式这一行两页都在，各问各的启动器：DSH 从 RuntimeStatus 读，CodeBuddy 从
    // 自己的 `CodeBuddyProcess.launchDiagnostics` 读——不是不画，是报它自己那一种。
    expect(source, contains('RuntimeLaunchFacts.ofStatus('), reason: 'DSH 那一路的源没了');
    expect(
      source,
      contains('currentMode: cb.executionMode'),
      reason: 'CodeBuddy 没有报自己的启动方式',
    );

    // 共用的行：`codebuddy --serve` 与 `dsh web` 在同一个 guest，说这是那个 rootfs。
    for (final shared in [
      'status.abi',
      'status.bundledVersion',
      'status.installedVersion',
      'status.nodeVersion',
    ]) {
      expect(source, contains(shared), reason: '$shared 是 guest 的事实，不该被引擎分行带走');
    }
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
