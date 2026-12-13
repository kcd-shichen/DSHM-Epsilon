// 双引擎设置框架的地基：每条 spot 归哪一层，搜索按选中引擎过滤。
//
// 2026-12-04 定的做法：通用层常驻，引擎层按选中引擎整块换，不做逐项开关。
// 这里只测索引层的判断；hub 与「全部功能」的接线在后续切片。

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/ui/settings/index/spots.dart';
import 'package:dsh_app/ui/settings/search/settings_search.dart';
import 'package:flutter_test/flutter_test.dart';

final _zh = lookupL10n(AppLocale.zhCN);
final _en = lookupL10n(AppLocale.en);

List<String> _ids(String query, {required bool codebuddy}) => [
  for (final hit in searchSettings(
    query,
    spots: SettingsIndex.spots,
    features: const [],
    zh: _zh,
    en: _en,
    codebuddy: codebuddy,
  ))
    if (hit.spot case final spot?) spot.id,
];

void main() {
  group('页面归属', () {
    test('引擎层的页面标成 dsh', () {
      for (final id in [
        SettingsPageId.models,
        SettingsPageId.permission,
        SettingsPageId.personalization,
        SettingsPageId.replyPrefs,
        SettingsPageId.agentPresets,
        SettingsPageId.phone,
        SettingsPageId.webSearch,
        SettingsPageId.plugins,
        SettingsPageId.engineParams,
        SettingsPageId.subagent,
        SettingsPageId.agentLoop,
        SettingsPageId.shell,
        SettingsPageId.pluginInventory,
      ]) {
        expect(SettingsIndex.page(id).engineScope, EngineScope.dsh, reason: id.name);
      }
    });

    test('通用层的页面不标', () {
      for (final id in [
        SettingsPageId.hub,
        SettingsPageId.appearance,
        SettingsPageId.interface,
        SettingsPageId.notifications,
        SettingsPageId.voice,
        SettingsPageId.performance,
        SettingsPageId.background,
        SettingsPageId.systemAccess,
        SettingsPageId.privacy,
        SettingsPageId.terminal,
        SettingsPageId.engine,
        SettingsPageId.diagnostics,
        SettingsPageId.about,
      ]) {
        expect(SettingsIndex.page(id).engineScope, EngineScope.common, reason: id.name);
      }
    });

    test('入口行继承页面', () {
      expect(SettingsIndex.entry(SettingsPageId.models).engineScope, EngineScope.dsh);
      expect(SettingsIndex.entry(SettingsPageId.appearance).engineScope, EngineScope.common);
    });

    test('子页面没有自己的标时跟随父页面', () {
      expect(SettingsIndex.engineScope(SettingsIndex.entry(SettingsPageId.phoneDnd)), EngineScope.dsh);
    });
  });

  group('按引擎过滤', () {
    test('dsh 页面在 CodeBuddy 下不出现', () {
      final entry = SettingsIndex.entry(SettingsPageId.models);
      expect(SettingsIndex.inEngine(entry, codebuddy: false), isTrue);
      expect(SettingsIndex.inEngine(entry, codebuddy: true), isFalse);
    });

    test('通用页面两个引擎都在', () {
      final entry = SettingsIndex.entry(SettingsPageId.appearance);
      expect(SettingsIndex.inEngine(entry, codebuddy: false), isTrue);
      expect(SettingsIndex.inEngine(entry, codebuddy: true), isTrue);
    });

    test('搜索：CodeBuddy 下搜不到模型页，DSH 下搜得到', () {
      expect(_ids('模型', codebuddy: false), contains('page:models'));
      expect(_ids('模型', codebuddy: true), isNot(contains('page:models')));
    });

    test('搜索：外观页两个引擎都搜得到', () {
      expect(_ids('外观', codebuddy: false), contains('page:appearance'));
      expect(_ids('外观', codebuddy: true), contains('page:appearance'));
    });
  });
}
