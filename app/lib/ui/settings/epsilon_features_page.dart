// 「设置 → Epsilon → Epsilon 特性」：把**我们改过/加过**的那些设置项收在一处。
//
// 归属照外侧来（"界面"在"通用"下、"性能"也在"通用"下），只是把官方的项滤掉——
// 找"我们动过什么"不用再翻六个大类（He 2026-11-29 定的）。
//
// 每一项的排版、图标、色相都跟外侧一致：自建的项一律带图标，和官方的区分开。

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../dev/perf_toggles.dart';
import '../../l10n/l10n.dart';
import '../../state/composer_voice_off.dart';
import '../../state/selection_toolbar_state.dart';
import '../shell/page_frame.dart';
import '../theme/app_icons.dart';
import 'selection_toolbar_sheet.dart';
import 'settings_screen.dart' show SettingsHues;
import 'terminal_settings_page.dart';
import 'settings_widgets.dart';

/// 索引页：按外侧的分组摆，每一条点进去只列我们加的那些项。
class EpsilonFeaturesPage extends StatelessWidget {
  const EpsilonFeaturesPage({super.key});

  void _push(BuildContext context, Widget page) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    return AppPage.list(
      title: 'Epsilon 特性', // l10n:keep developer-only
      children: [
        // 图标和色相照外侧那一条来（He 2026-11-29）：界面是 `swap`、
        // 性能是 `configure`，都在"通用"这一类里，色相都是 general。
        SettingsSection(
          title: context.l10n.hubGroupGeneral,
          children: [
            SettingsTile(
              key: const ValueKey('epsilon-interface'),
              icon: AppIcons.swap,
              tint: SettingsHues.general,
              title: context.l10n.hubSettingsInterface,
              subtitle: '文本选择工具栏、输入条', // l10n:keep developer-only
              onTap: () => _push(context, const EpsilonInterfacePage()),
            ),
            SettingsTile(
              key: const ValueKey('epsilon-performance'),
              icon: AppIcons.configure,
              tint: SettingsHues.general,
              title: '性能', // l10n:keep developer-only
              subtitle: '排查用的几个开关', // l10n:keep developer-only
              onTap: () => _push(context, const EpsilonPerformancePage()),
            ),
          ],
        ),
        // 主机那一类：终端是我们整块加的（Termux 引擎那一套），照外侧的图标与色相。
        SettingsSection(
          title: context.l10n.hubGroupHosts,
          children: [
            SettingsTile(
              key: const ValueKey('epsilon-terminal'),
              icon: AppIcons.terminal,
              tint: SettingsHues.hosts,
              title: context.l10n.terminalSettingsTitle,
              subtitle: '终端引擎、键栏与手势', // l10n:keep developer-only
              onTap: () => _push(context, const TerminalSettingsPage()),
            ),
          ],
        ),
      ],
    );
  }
}

/// 外观 → 界面：只列我们加的两项（工具条的按钮、输入条那颗键）。
class EpsilonInterfacePage extends ConsumerWidget {
  const EpsilonInterfacePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final selectionToolbar = ref.watch(selectionToolbarProvider);
    final voiceOff = ref.watch(composerVoiceOffProvider);
    return AppPage.list(
      title: l10n.hubSettingsInterface,
      children: [
        SettingsSection(
          title: l10n.hubSelectionToolbar,
          children: [
            SettingsTile(
              key: const ValueKey('epsilon-selection-toolbar-items'),
              icon: AppIcons.selectText,
              tint: SettingsHues.general,
              title: l10n.hubSelectionToolbarItems,
              subtitle: selectionToolbar.items.isEmpty
                  ? l10n.hubSelectionToolbarNone
                  : selectionToolbar.items.map((i) => i.label(l10n)).join(l10n.shellListSeparator),
              onTap: () => unawaited(showSelectionToolbarItems(context)),
            ),
          ],
        ),
        SettingsSection(
          title: '输入条', // l10n:keep developer-only
          children: [
            SettingsSwitchTile(
              key: const ValueKey('epsilon-composer-voice-off'),
              icon: AppIcons.enterKey,
              tint: SettingsHues.general,
              title: '关闭语音输入，只用 ↑', // l10n:keep developer-only
              subtitle: '开启后输入条上不再有语音键；没字时那颗 ↑ 是灰的，连语音控制器都不构造', // l10n:keep developer-only
              value: voiceOff,
              onChanged: (value) => unawaited(ref.read(composerVoiceOffProvider.notifier).setOff(value)),
            ),
          ],
        ),
      ],
    );
  }
}

/// 通用 → 性能：我们加在那页里的排查开关。
class EpsilonPerformancePage extends StatelessWidget {
  const EpsilonPerformancePage({super.key});

  @override
  Widget build(BuildContext context) {
    return AppPage.list(
      title: '性能', // l10n:keep developer-only
      children: [
        SettingsSection(
          title: '排查开关', // l10n:keep developer-only
          children: [
            ValueListenableBuilder<bool>(
              valueListenable: devNoHeaderBlur,
              builder: (context, off, _) => SettingsSwitchTile(
                key: const ValueKey('epsilon-dev-header-blur'),
                icon: AppIcons.theme,
                tint: SettingsHues.general,
                title: '关闭顶栏玻璃采样', // l10n:keep developer-only
                subtitle: '排查用：顶栏四颗钮不做背景模糊', // l10n:keep developer-only
                value: off,
                onChanged: (value) => devNoHeaderBlur.value = value,
              ),
            ),
            ValueListenableBuilder<bool>(
              valueListenable: devNoVeil,
              builder: (context, off, _) => SettingsSwitchTile(
                key: const ValueKey('epsilon-dev-veil'),
                icon: AppIcons.overlayOpacity,
                tint: SettingsHues.general,
                title: '关闭输入条上方的渐隐带', // l10n:keep developer-only
                subtitle: '排查用：那条跟着输入条重画的渐变不画', // l10n:keep developer-only
                value: off,
                onChanged: (value) => devNoVeil.value = value,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
