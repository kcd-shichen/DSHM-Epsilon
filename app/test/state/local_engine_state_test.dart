import 'package:dsh_app/state/local_engine_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A launch: the stored values are read before the first frame, then a container
/// is built — the same order `main` uses.
Future<ProviderContainer> _launch(Map<String, Object> stored) async {
  LocalEnginePreference.resetForTest();
  SharedPreferences.setMockInitialValues(stored);
  await LocalEnginePreference.load();
  final container = ProviderContainer();
  addTearDown(container.dispose);
  return container;
}

void main() {
  test('a new install runs DSH and points at the address --serve prints', () async {
    final c = await _launch({});
    final state = c.read(localEngineProvider);
    expect(state.engine, LocalEngine.dsh);
    expect(state.codebuddy, isFalse);
    expect(state.codeBuddyUrl, defaultCodeBuddyUrl);
    expect(state.codeBuddyUri, Uri.parse('http://127.0.0.1:4599/'));
  });

  test('the choice is on frame one, not one frame later', () async {
    LocalEnginePreference.resetForTest();
    SharedPreferences.setMockInitialValues({LocalEngineController.engineKey: 'codebuddy'});
    await LocalEnginePreference.load();
    final c = ProviderContainer();
    addTearDown(c.dispose);
    expect(c.read(localEngineProvider).engine, LocalEngine.codebuddy);
  });

  test('the engine choice is kept and the next launch opens with it', () async {
    final first = await _launch({});
    expect(await first.read(localEngineProvider.notifier).setEngine(LocalEngine.codebuddy), isTrue);
    expect(first.read(localEngineProvider).codebuddy, isTrue);
    expect((await SharedPreferences.getInstance()).getString(LocalEngineController.engineKey), 'codebuddy');

    final next = await _launch({LocalEngineController.engineKey: 'codebuddy'});
    expect(next.read(localEngineProvider).engine, LocalEngine.codebuddy);
  });

  test('switching the engine keeps the address already typed', () async {
    final c = await _launch({});
    await c.read(localEngineProvider.notifier).setCodeBuddyUrl('http://10.0.0.2:4599/');
    await c.read(localEngineProvider.notifier).setEngine(LocalEngine.codebuddy);
    expect(c.read(localEngineProvider).codeBuddyUrl, 'http://10.0.0.2:4599/');
    await c.read(localEngineProvider.notifier).setEngine(LocalEngine.dsh);
    expect(c.read(localEngineProvider).codeBuddyUrl, 'http://10.0.0.2:4599/');
    expect(c.read(localEngineProvider).engine, LocalEngine.dsh);
  });

  test('the address is trimmed, kept, and the next launch opens it', () async {
    final first = await _launch({});
    await first.read(localEngineProvider.notifier).setCodeBuddyUrl('  http://192.168.1.9:4599/  ');
    expect(first.read(localEngineProvider).codeBuddyUrl, 'http://192.168.1.9:4599/');
    expect(
      (await SharedPreferences.getInstance()).getString(LocalEngineController.codeBuddyUrlKey),
      'http://192.168.1.9:4599/',
    );

    final next = await _launch({LocalEngineController.codeBuddyUrlKey: 'http://192.168.1.9:4599/'});
    expect(next.read(localEngineProvider).codeBuddyUri, Uri.parse('http://192.168.1.9:4599/'));
  });

  test('blank goes back to the default', () async {
    final c = await _launch({LocalEngineController.codeBuddyUrlKey: 'http://10.0.0.2:4599/'});
    await c.read(localEngineProvider.notifier).setCodeBuddyUrl('   ');
    expect(c.read(localEngineProvider).codeBuddyUrl, defaultCodeBuddyUrl);
  });

  test('anything that is not an http(s) address has no page', () async {
    final c = await _launch({});
    for (final bad in ['not a url', 'ftp://127.0.0.1:4599/', 'http://', '127.0.0.1:4599']) {
      await c.read(localEngineProvider.notifier).setCodeBuddyUrl(bad);
      expect(c.read(localEngineProvider).codeBuddyUri, isNull, reason: bad);
    }
  });

  test('an unknown stored engine falls back to DSH', () async {
    final c = await _launch({LocalEngineController.engineKey: 'openai'});
    expect(c.read(localEngineProvider).engine, LocalEngine.dsh);
  });
}
