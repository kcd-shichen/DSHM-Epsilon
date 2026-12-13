// 选 CodeBuddy 之后，原生界面现在能连上它（S3 的载体已接进
// activeConnectionProvider）。两处空态要认选中引擎自己的状态：装好而没跑时
// 给同一个「启动引擎」，不能再像 S3 之前那样只说一句、不给按钮。
//
// 两处少一处就会在 CodeBuddy 页面上误报「未运行」或起错引擎，所以这里对
// 源码断言「两处都看 CodeBuddy 的状态，且都保留启动动作」。

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('聊天页与抽屉的空态都认得 CodeBuddy，装好而没跑时给启动', () {
    const sites = ['lib/ui/chat/chat_screen.dart', 'lib/ui/shell/sessions_drawer.dart'];
    for (final path in sites) {
      final source = File(path).readAsStringSync();
      expect(source, contains('codeBuddyEngineProvider'), reason: '$path 没看 CodeBuddy 的状态');
      expect(source, contains('EngineControl.ensureStarted'), reason: '$path 的启动动作没了');
      expect(
        source,
        isNot(contains('when ref.watch(localEngineProvider).codebuddy')),
        reason: '$path 还留着 S3 前“选 CodeBuddy 就不给动作”的分支',
      );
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
