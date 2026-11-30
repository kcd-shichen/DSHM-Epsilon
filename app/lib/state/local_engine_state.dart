// Which engine 本机 runs, and where CodeBuddy's is served from.
//
// A choice of backend, not of interface: 界面 (ui_mode_state.dart) still says
// how any engine is shown — the native interface or that engine's own web UI —
// and applies to whichever engine is chosen here.
//
// DSH answers the app's own protocol (`dsh web`, the 101 Remote endpoints).
// CodeBuddy is a server the app does not own: it answers its own `/api/v1/*`
// and serves its own web UI, so its half is one address and a page.
//
// The stored value is read once before the first frame ([LocalEnginePreference]),
// the way the language and the launch theme are: a page that opened on the
// default and corrected itself a frame later was a race with no upside.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum LocalEngine {
  dsh,
  codebuddy;

  /// Short name for the picker (本机引擎).
  String get label => switch (this) {
    dsh => 'DSH',
    // A product name: the same in every language.
    codebuddy => 'CodeBuddy',
  };
}

/// The address a phone-local `codebuddy --serve --port 4599` prints.
///
/// A server on another machine is the same address on that machine's host: run
/// it with `--host 0.0.0.0` there and store `http://<that address>:4599/` here.
const String defaultCodeBuddyUrl = 'http://127.0.0.1:4599/';

/// The chosen engine and everything the CodeBuddy half needs.
@immutable
class LocalEngineState {
  const LocalEngineState({this.engine = LocalEngine.dsh, this.codeBuddyUrl = defaultCodeBuddyUrl});

  final LocalEngine engine;

  /// The CodeBuddy address, trimmed; [defaultCodeBuddyUrl] when none was stored.
  final String codeBuddyUrl;

  bool get codebuddy => engine == LocalEngine.codebuddy;

  /// [codeBuddyUrl] as a page address; null when it is not http(s) with a host.
  Uri? get codeBuddyUri {
    final parsed = Uri.tryParse(codeBuddyUrl);
    if (parsed == null) return null;
    if (parsed.scheme != 'http' && parsed.scheme != 'https') return null;
    return parsed.host.isEmpty ? null : parsed;
  }

  @override
  bool operator ==(Object other) =>
      other is LocalEngineState && other.engine == engine && other.codeBuddyUrl == codeBuddyUrl;

  @override
  int get hashCode => Object.hash(engine, codeBuddyUrl);
}

/// The stored preference, read before the first frame and kept in step with
/// every write. Reads here are synchronous on purpose: the engine page and the
/// web entry need an answer on frame one, not after a plugin round-trip.
abstract final class LocalEnginePreference {
  static String? _engine;
  static String? _url;

  /// Called from `main` beside `AppLanguageController.load()`; a store that
  /// cannot be read leaves the defaults in place.
  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _engine = prefs.getString(LocalEngineController.engineKey);
      _url = prefs.getString(LocalEngineController.codeBuddyUrlKey);
    } catch (_) {
      // No store (tests, a broken platform channel): DSH's own engine.
    }
  }

  static LocalEngine get engine => LocalEngine.values.asNameMap()[_engine] ?? LocalEngine.dsh;

  static String get url {
    final stored = _url?.trim();
    return stored == null || stored.isEmpty ? defaultCodeBuddyUrl : stored;
  }

  static void rememberEngine(LocalEngine engine) => _engine = engine.name;

  static void rememberUrl(String url) => _url = url.trim().isEmpty ? defaultCodeBuddyUrl : url.trim();

  @visibleForTesting
  static void resetForTest() {
    _engine = null;
    _url = null;
  }
}

class LocalEngineController extends Notifier<LocalEngineState> {
  static const engineKey = 'engine.local';
  static const codeBuddyUrlKey = 'codebuddy.url';

  @override
  LocalEngineState build() =>
      LocalEngineState(engine: LocalEnginePreference.engine, codeBuddyUrl: LocalEnginePreference.url);

  /// Switches which engine 本机 runs. False when the store refused the write:
  /// the state goes back to what it was, rather than showing a choice that
  /// would be gone at the next launch.
  Future<bool> setEngine(LocalEngine engine) async {
    final before = state;
    state = LocalEngineState(engine: engine, codeBuddyUrl: before.codeBuddyUrl);
    LocalEnginePreference.rememberEngine(engine);
    if (await _write(engineKey, engine.name)) return true;
    state = before;
    LocalEnginePreference.rememberEngine(before.engine);
    return false;
  }

  /// Stores [url] for the next launch; blank goes back to the default.
  Future<bool> setCodeBuddyUrl(String url) async {
    final value = url.trim().isEmpty ? defaultCodeBuddyUrl : url.trim();
    final before = state;
    state = LocalEngineState(engine: before.engine, codeBuddyUrl: value);
    LocalEnginePreference.rememberUrl(value);
    if (await _write(codeBuddyUrlKey, value)) return true;
    state = before;
    LocalEnginePreference.rememberUrl(before.codeBuddyUrl);
    return false;
  }

  Future<bool> _write(String key, String value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return await prefs.setString(key, value);
    } catch (_) {
      return false;
    }
  }
}

final localEngineProvider = NotifierProvider<LocalEngineController, LocalEngineState>(LocalEngineController.new);
