// 终端顶部羽化（那条"文字滚到顶上淡出去"的带子）的总开关（He 2026-11-30 定）。
//
// 关掉＝整条不画，顶栏下面的文字就是硬边；打开＝现在这个样子。
// 默认开，因为它是终端和浮在它上面的顶栏之间的过渡，关掉只在个别主题/壁纸下更好看。
//
// 与"只有一行时不淡出"是两件事，互不替代：
//   * 那条是**内容条件**（可见区里 ≤1 行字就不画，避免把唯一那行压暗）；
//   * 这条是**用户意愿**（总开关）。

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 没存过任何值时用哪个默认。测试里覆盖它就能指定初值。
final terminalTopFadeDefaultProvider = Provider<bool>((ref) => true);

class TerminalTopFade extends Notifier<bool> {
  static const key = 'terminal.topFade';

  /// 用户已经动过这只开关：迟到的读取不许把它盖回去。
  bool _touched = false;

  @override
  bool build() {
    unawaited(_load());
    return ref.read(terminalTopFadeDefaultProvider);
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!ref.mounted || _touched) return;
      state = prefs.getBool(key) ?? ref.read(terminalTopFadeDefaultProvider);
    } catch (_) {
      // 没有偏好设置的底层：这一次运行用默认值。
    }
  }

  Future<void> setOn(bool value) async {
    _touched = true;
    // 先翻界面再落盘：读偏好是异步的，等它回来再翻就成了"点了没反应"。
    if (ref.mounted) state = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(key, value);
    } catch (_) {
      // 存不下就只影响这一次运行。
    }
  }
}

final terminalTopFadeProvider = NotifierProvider<TerminalTopFade, bool>(TerminalTopFade.new);
