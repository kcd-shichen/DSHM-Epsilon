// 选区走哪一套模型（He 2026-11-29 定：按钮开关，默认关）。
//
// **关（默认）＝我们的模型**：区域永不获焦（`canRequestFocus: false`），选区生命周期
// 归 `MessageSelectionArea` 那本登记簿管（点屏幕任意处才清）。手机手指选字走这条。
//
// **开＝上游的模型**：`SelectionArea` 不传 focusNode，由框架自己造——Tab 进得来，
// Ctrl+A / Ctrl+C 归框架，`_HeldSelectables` 里"获焦就放行"那行才有机会触发。
// 这就是上游 v1.4.1 的写法本身，不是我们自己造一颗能获焦的节点。
//
// 两个模式的差别只有那一处传不传节点，其余代码完全共用——不存在"维护两套选区"。

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 没存过任何值时用哪个默认。测试里覆盖它就能指定跑哪个模式。
final keyboardSelectionDefaultProvider = Provider<bool>((ref) => false);

class KeyboardSelection extends Notifier<bool> {
  static const key = 'keyboard_selection';

  /// 用户已经动过这只开关：迟到的读取不许把它盖回去。
  bool _touched = false;

  @override
  bool build() {
    unawaited(_load());
    return ref.read(keyboardSelectionDefaultProvider);
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!ref.mounted || _touched) return;
      state = prefs.getBool(key) ?? ref.read(keyboardSelectionDefaultProvider);
    } catch (_) {
      // 没有偏好设置的底层：这一次运行用默认值。
    }
  }

  Future<void> setOn(bool value) async {
    _touched = true;
    // 先翻界面，再落盘：读偏好是异步的，等它回来再翻就成了"点了没反应"。
    if (ref.mounted) state = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(key, value);
    } catch (_) {
      // 存不下就只影响这一次运行。
    }
  }
}

final keyboardSelectionProvider = NotifierProvider<KeyboardSelection, bool>(KeyboardSelection.new);
