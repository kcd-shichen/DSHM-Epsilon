// 我们自建的设置行：**一处定义，多处显示**（He 2026-11-29 定）。
//
// 同一条设置会同时出现在两个地方——它本来的设置页（原位就能改），和
// 设置 → Epsilon 里那份目录（那里也能改）。以前是两份代码各写一遍，已经漂过
// 一次：同一个「选字工具条」行，界面页的图标色相是 appearance，Epsilon 那份
// 是 general，同一个设置两个样子。测试也抓不到，因为两份都不在索引里。
//
// 所以这里只写一遍：文案、副标题、图标、回调全在这一份里，两处各调一次。
// 只有两样留给调用方：
//   * `key` —— 各自的测试锚点（`selection-toolbar-items` / `epsilon-…`）；
//   * `tint` —— 跟着所在那一栏的色相走（界面页 appearance，Epsilon general）。
//
// 登记进搜索索引的只有**正主**那条 spot（[Spots.selectionToolbarItems] 等），
// 所以「两处能改、搜索里只有一条、点进去落在正主那页」同时成立。

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// 前缀是必须的：下面两个构造与这两个 notifier 同名。
import '../../dev/perf_toggles.dart' as perf;
import '../../l10n/l10n.dart';
import '../../state/composer_voice_off.dart';
import '../../state/selection_toolbar_state.dart';
import '../theme/app_icons.dart';
import 'selection_toolbar_sheet.dart';
import 'settings_widgets.dart';

abstract final class OurRows {
  /// 通用 → 界面 → 文本选择工具栏：工具条上有哪几项、什么顺序。
  static Widget selectionToolbarItems({required Key key, required int tint}) =>
      Consumer(
        builder: (context, ref, _) {
          final l10n = context.l10n;
          final toolbar = ref.watch(selectionToolbarProvider);
          return SettingsTile(
            key: key,
            spot: Spots.selectionToolbarItems,
            // 自建的项一律带图标（He 2026-11-29）：和官方的区分开。
            icon: AppIcons.selectText,
            tint: tint,
            title: l10n.hubSelectionToolbarItems,
            subtitle: toolbar.items.isEmpty
                ? l10n.hubSelectionToolbarNone
                : toolbar.items.map((i) => i.label(l10n)).join(l10n.shellListSeparator),
            onTap: () => unawaited(showSelectionToolbarItems(context)),
          );
        },
      );

  /// 通用 → 界面 → 输入条：那颗键是语音还是 ↑。
  static Widget composerVoiceOff({required Key key, required int tint}) =>
      Consumer(
        builder: (context, ref, _) {
          final off = ref.watch(composerVoiceOffProvider);
          return SettingsSwitchTile(
            key: key,
            spot: Spots.composerVoiceOff,
            icon: AppIcons.enterKey,
            tint: tint,
            title: '关闭语音输入，只用 ↑', // l10n:keep developer-only
            subtitle: '开启后输入条上不再有语音键；没字时那颗 ↑ 是灰的，连语音控制器都不构造', // l10n:keep developer-only
            value: off,
            onChanged: (value) => unawaited(ref.read(composerVoiceOffProvider.notifier).setOff(value)),
          );
        },
      );

  /// 性能 → 排查开关：顶栏四颗钮不做背景模糊。
  ///
  /// 调试用，**故意不进搜索索引**（`index_sync_test` 的白名单里注明了理由）。
  static Widget devNoHeaderBlur({required Key key, required int tint}) =>
      ValueListenableBuilder<bool>(
        valueListenable: perf.devNoHeaderBlur,
        builder: (context, off, _) => SettingsSwitchTile(
          key: key,
          icon: AppIcons.theme,
          tint: tint,
          title: '关闭顶栏玻璃采样', // l10n:keep developer-only
          subtitle: '排查用：顶栏四颗钮不做背景模糊', // l10n:keep developer-only
          value: off,
          onChanged: (value) => perf.devNoHeaderBlur.value = value,
        ),
      );

  /// 性能 → 排查开关：输入条上方那条跟着重画的渐变不画。
  static Widget devNoVeil({required Key key, required int tint}) => ValueListenableBuilder<bool>(
    valueListenable: perf.devNoVeil,
    builder: (context, off, _) => SettingsSwitchTile(
      key: key,
      icon: AppIcons.overlayOpacity,
      tint: tint,
      title: '关闭输入条上方的渐隐带', // l10n:keep developer-only
      subtitle: '排查用：那条跟着输入条重画的渐变不画', // l10n:keep developer-only
      value: off,
      onChanged: (value) => perf.devNoVeil.value = value,
    ),
  );
}
