// Which engine 本机 runs, and where CodeBuddy's is served from.
//
// A choice of backend, not of interface: 界面 (ui_mode_state.dart) still says
// how any engine is shown — the native interface or that engine's own web UI —
// and applies to whichever engine is chosen here.
//
// DSH answers the app's own protocol (`dsh web`, the 101 Remote endpoints).
// CodeBuddy is a server the app does not own: it answers its own `/api/v1/*`
// and serves its own web UI, so its half is one address and a page.

import 'dart:async';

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
class LocalEngineState {
  const LocalEngineState({
    this.engine = LocalEngine.dsh,
    this.codeBuddyUrl = defaultCodeBuddyUrl,
    this.loaded = false,
  });

  final LocalEngine engine;

  /// The CodeBuddy address, trimmed; [defaultCodeBuddyUrl] when none was stored.
  final String codeBuddyUrl;

  /// False until the stored choice is read back at launch.
  final bool loaded;

  bool get codebuddy => engine == LocalEngine.codebuddy;

  /// [codeBuddyUrl] as a page address; null when it is not http(s) with a host.
  Uri? get codeBuddyUri {
    final parsed = Uri.tryParse(codeBuddyUrl);
    if (parsed == null) return null;
    if (parsed.scheme != 'http' && parsed.scheme != 'https') return null;
    return parsed.host.isEmpty ? null : parsed;
  }
}

class LocalEngineController extends Notifier<LocalEngineState> {
  static const engineKey = 'engine.local';
  static const codeBuddyUrlKey = 'codebuddy.url';

  @override
  LocalEngineState build() {
    unawaited(_load());
    return const LocalEngineState();
  }

  Future<void> _load() async {
    var engine = LocalEngine.dsh;
    var url = defaultCodeBuddyUrl;
    try {
      final prefs = await SharedPreferences.getInstance();
      engine = LocalEngine.values.asNameMap()[prefs.getString(engineKey)] ?? LocalEngine.dsh;
      final stored = prefs.getString(codeBuddyUrlKey)?.trim();
      if (stored != null && stored.isNotEmpty) url = stored;
    } catch (_) {
      // No preferences backend (tests) or an unreadable store: DSH's own engine.
    }
    // A choice made while reading back wins over the stored one.
    if (!state.loaded) state = LocalEngineState(engine: engine, codeBuddyUrl: url, loaded: true);
  }

  /// Switches which engine 本机 runs; the next launch opens with it.
  Future<void> setEngine(LocalEngine engine) async {
    state = LocalEngineState(engine: engine, codeBuddyUrl: state.codeBuddyUrl, loaded: true);
    await _write(engineKey, engine.name);
  }

  /// Stores [url] for the next launch; blank goes back to the default.
  Future<void> setCodeBuddyUrl(String url) async {
    final value = url.trim().isEmpty ? defaultCodeBuddyUrl : url.trim();
    state = LocalEngineState(engine: state.engine, codeBuddyUrl: value, loaded: true);
    await _write(codeBuddyUrlKey, value);
  }

  Future<void> _write(String key, String value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, value);
    } catch (_) {}
  }
}

final localEngineProvider = NotifierProvider<LocalEngineController, LocalEngineState>(
  LocalEngineController.new,
);
