// B7 的最后一环：我们自建的设置行**登记进索引之后，真的能被搜到**。
//
// `index_sync_test` 只保证"页上的行 ↔ 索引里的行"一一对应，
// `spots_test` 只保证"每条 spot 都有中英同义词"。
// 两者合起来仍然允许一种情况：登记了、词也有了，但搜不出来（词写得太偏、或者页面
// 归属写错导致排序把它压到最后）。所以这里按用户会输入的说法挨个搜一遍。
//
// 加行的规矩照旧：登记 spot ＋ 挂 `spot:` ＋ **在这里补一条搜索断言**。

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/ui/features/feature_catalog.dart';
import 'package:dsh_app/ui/settings/index/spots.dart';
import 'package:dsh_app/ui/settings/search/settings_search.dart';
import 'package:flutter_test/flutter_test.dart';

final _zh = lookupL10n(AppLocale.zhCN);
final _en = lookupL10n(AppLocale.en);

List<String> _ids(String query) => [
  for (final hit in searchSettings(query, spots: SettingsIndex.spots, features: featureSections, zh: _zh, en: _en))
    hit.spot?.id ?? 'feature:${hit.feature!.id}',
];

/// 我们自建的、**登记进索引**的那几条（调试开关故意不登记，不在本表里）。
///
/// 查询词一条一个词：`normalizeQuery` 会把空格删掉（「selection toolbar」→
/// 「selectiontoolbar」），所以**多词英文短语搜不到任何东西**——别拿它当断言，
/// 也别指望把短语写进 keywords 就能被短语命中。中文没有这个问题。
const _ours = {
  // id: 用户会输入的说法
  'selection-toolbar-items': ['选字工具条', '选字', '工具条', 'selection', 'toolbar', 'copy'],
  'keyboard-selection': ['键盘选字', '键盘', 'keyboard', 'select'],
  'composer-voice-off': ['语音输入', '语音', 'voice'],
  'epsilon-features': ['Epsilon 特性', 'Epsilon', 'features'],
  'terminal-top-fade': ['顶部羽化', '羽化', '渐隐', 'fade', 'terminal'],
};

void main() {
  group('我们自建的设置项：登记了就要搜得到', () {
    _ours.forEach((id, queries) {
      test(id, () {
        for (final q in queries) {
          expect(_ids(q), contains(id), reason: '搜「$q」应该能落到 $id');
        }
      });
    });
  });

  test('它们都属于它们所在的那一页，不是挂到 hub 上', () {
    expect(SettingsIndex.spot('selection-toolbar-items')!.page, SettingsPageId.interface);
    expect(SettingsIndex.spot('keyboard-selection')!.page, SettingsPageId.interface);
    expect(SettingsIndex.spot('composer-voice-off')!.page, SettingsPageId.interface);
    expect(SettingsIndex.spot('epsilon-features')!.page, SettingsPageId.hub);
    expect(SettingsIndex.spot('terminal-top-fade')!.page, SettingsPageId.terminal);
  });

  test('调试开关故意不登记：搜不到才是对的', () {
    expect(SettingsIndex.spot('performance-dev-header-blur'), isNull);
    expect(SettingsIndex.spot('performance-dev-veil'), isNull);
  });
}
