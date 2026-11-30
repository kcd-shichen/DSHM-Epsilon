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
//
// 本机 DSH 的地址里，App 能定的只有端口：host 由启动清单钉死 127.0.0.1
// (DirectLaunch 的白名单把 0.0.0.0 判非法)，端口则由引擎在 [defaultDshPort] 起顺延。
// 所以「地址」在 DSH 这边是「先试哪个端口」，存在 engine.dsh.port。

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

/// Where 本机 DSH serves: this phone, on the port it was started with.
const String localEngineHost = '127.0.0.1';

/// The port `dsh web` tries first when nothing else was chosen
/// (`DshProcess.DEFAULT_PORT`; the engine walks up from here).
const int defaultDshPort = 3080;

/// The chosen engine and everything the CodeBuddy half needs.
@immutable
class LocalEngineState {
  const LocalEngineState({
    this.engine = LocalEngine.dsh,
    this.codeBuddyUrl = defaultCodeBuddyUrl,
    this.dshPort,
  });

  final LocalEngine engine;

  /// The CodeBuddy address, trimmed; [defaultCodeBuddyUrl] when none was stored.
  final String codeBuddyUrl;

  /// The port 本机 DSH tries first; null — the engine picks one from [defaultDshPort] up.
  final int? dshPort;

  bool get codebuddy => engine == LocalEngine.codebuddy;

  /// Where 本机 DSH serves, or will the next time it starts. While it runs, the
  /// runtime's own `baseUrl` is the truth; this is the address this page offers to change.
  String get dshAuthority => '$localEngineHost:${dshPort ?? defaultDshPort}';

  /// [codeBuddyUrl] as a page address; null when it is not http(s) with a host.
  Uri? get codeBuddyUri {
    final parsed = Uri.tryParse(codeBuddyUrl);
    if (parsed == null) return null;
    if (parsed.scheme != 'http' && parsed.scheme != 'https') return null;
    return parsed.host.isEmpty ? null : parsed;
  }

  @override
  bool operator ==(Object other) =>
      other is LocalEngineState &&
      other.engine == engine &&
      other.codeBuddyUrl == codeBuddyUrl &&
      other.dshPort == dshPort;

  @override
  int get hashCode => Object.hash(engine, codeBuddyUrl, dshPort);
}

/// The stored preference, read before the first frame and kept in step with
/// every write. Reads here are synchronous on purpose: the engine page and the
/// web entry need an answer on frame one, not after a plugin round-trip.
abstract final class LocalEnginePreference {
  static String? _engine;
  static String? _url;
  static String? _port;

  /// Called from `main` beside `AppLanguageController.load()`; a store that
  /// cannot be read leaves the defaults in place.
  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _engine = prefs.getString(LocalEngineController.engineKey);
      _url = prefs.getString(LocalEngineController.codeBuddyUrlKey);
      _port = prefs.getString(LocalEngineController.dshPortKey);
    } catch (_) {
      // No store (tests, a broken platform channel): DSH's own engine.
    }
  }

  static LocalEngine get engine => LocalEngine.values.asNameMap()[_engine] ?? LocalEngine.dsh;

  static String get url {
    final stored = _url?.trim();
    return stored == null || stored.isEmpty ? defaultCodeBuddyUrl : stored;
  }

  /// The stored port as a number; anything unusable reads as "nothing chosen", which
  /// is also how the engine reads it (`EnginePreferences.preferredPort`).
  static int? get dshPort {
    final port = int.tryParse(_port?.trim() ?? '');
    return port == null || port < 1024 || port > 65535 ? null : port;
  }

  static void rememberEngine(LocalEngine engine) => _engine = engine.name;

  static void rememberPort(int? port) => _port = port?.toString();

  static void rememberUrl(String url) => _url = url.trim().isEmpty ? defaultCodeBuddyUrl : url.trim();

  @visibleForTesting
  static void resetForTest() {
    _engine = null;
    _url = null;
    _port = null;
  }
}

class LocalEngineController extends Notifier<LocalEngineState> {
  static const engineKey = 'engine.local';
  static const codeBuddyUrlKey = 'codebuddy.url';
  static const dshPortKey = 'engine.dsh.port';

  @override
  LocalEngineState build() => LocalEngineState(
    engine: LocalEnginePreference.engine,
    codeBuddyUrl: LocalEnginePreference.url,
    dshPort: LocalEnginePreference.dshPort,
  );

  /// Switches which engine 本机 runs. False when the store refused the write:
  /// the state goes back to what it was, rather than showing a choice that
  /// would be gone at the next launch.
  Future<bool> setEngine(LocalEngine engine) async {
    final before = state;
    state = LocalEngineState(engine: engine, codeBuddyUrl: before.codeBuddyUrl, dshPort: before.dshPort);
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
    state = LocalEngineState(engine: before.engine, codeBuddyUrl: value, dshPort: before.dshPort);
    LocalEnginePreference.rememberUrl(value);
    if (await _write(codeBuddyUrlKey, value)) return true;
    state = before;
    LocalEnginePreference.rememberUrl(before.codeBuddyUrl);
    return false;
  }

  /// Stores the port 本机 DSH tries first; null clears it back to "pick one".
  /// Applied by the next engine start (`DshProcess.pickPort`), not retroactively.
  Future<bool> setDshPort(int? port) async {
    final value = port == null || port < 1024 || port > 65535 ? null : port;
    final before = state;
    state = LocalEngineState(engine: before.engine, codeBuddyUrl: before.codeBuddyUrl, dshPort: value);
    LocalEnginePreference.rememberPort(value);
    if (await _write(dshPortKey, value?.toString() ?? '')) return true;
    state = before;
    LocalEnginePreference.rememberPort(before.dshPort);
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
