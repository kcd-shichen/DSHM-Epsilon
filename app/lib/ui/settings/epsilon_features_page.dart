// 「设置 → Epsilon → Epsilon 特性」：把**我们改过/加过**的那些设置项收在一处。
//
// 归属照外侧来（"界面"在"通用"下、"性能"也在"通用"下），只是把官方的项滤掉——
// 找"我们动过什么"不用再翻六个大类（He 2026-11-29 定的）。
//
// 每一项的排版、图标、色相都跟外侧一致：自建的项一律带图标，和官方的区分开。

import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../engine/engine_screen.dart';
import '../shell/page_frame.dart';
import '../theme/app_icons.dart';
import 'our_rows.dart';
import 'settings_screen.dart' show SettingsHues;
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
              onTap: () => _push(context, const EpsilonTerminalPage()),
            ),
            // 本机引擎是整块的：引擎选择、启动、运行环境、日志、更多连在一起，
            // 拆不开「我们加的那几栏」，所以这里只有一条，动作就是过去（He 2026-12-01）。
            SettingsTile(
              key: const ValueKey('epsilon-engine'),
              icon: AppIcons.engine,
              tint: SettingsHues.hosts,
              title: context.l10n.phoneEngineTitle,
              subtitle: '引擎选择、启停与运行环境', // l10n:keep developer-only
              onTap: () => _push(context, const EngineScreen()),
            ),
          ],
        ),
      ],
    );
  }
}

/// 主机 → 终端：只列我们加到终端设置里的项（顶部羽化总开关）。
class EpsilonTerminalPage extends StatelessWidget {
  const EpsilonTerminalPage({super.key});

  @override
  Widget build(BuildContext context) {
    return AppPage.list(
      title: context.l10n.terminalSettingsTitle,
      children: [
        SettingsSection(
          title: context.l10n.terminalSectionAppearance,
          children: [
            OurRows.terminalTopFade(key: const ValueKey('epsilon-terminal-top-fade')),
          ],
        ),
      ],
    );
  }
}

/// 外观 → 界面：只列我们加的两项（工具条的按钮、输入条那颗键）。
class EpsilonInterfacePage extends StatelessWidget {
  const EpsilonInterfacePage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AppPage.list(
      title: l10n.hubSettingsInterface,
      children: [
        SettingsSection(
          title: l10n.hubSelectionToolbar,
          children: [
            OurRows.selectionToolbarItems(key: const ValueKey('epsilon-selection-toolbar-items')),
            OurRows.keyboardSelection(key: const ValueKey('epsilon-keyboard-selection')),
          ],
        ),
        SettingsSection(
          title: '输入条', // l10n:keep developer-only
          children: [
            OurRows.composerVoiceOff(key: const ValueKey('epsilon-composer-voice-off')),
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
            OurRows.devNoHeaderBlur(key: const ValueKey('epsilon-dev-header-blur')),
            OurRows.devNoVeil(key: const ValueKey('epsilon-dev-veil')),
          ],
        ),
      ],
    );
  }
}
