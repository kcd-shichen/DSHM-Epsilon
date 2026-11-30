import 'package:dsh_app/state/local_engine_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<LocalEngineState> _loaded(ProviderContainer c) async {
  c.read(localEngineProvider);
  for (var i = 0; i < 20 && !c.read(localEngineProvider).loaded; i++) {
    await Future<void>.delayed(Duration.zero);
  }
  return c.read(localEngineProvider);
}

void main() {
  test('a new install runs DSH and points at the address --serve prints', () async {
    SharedPreferences.setMockInitialValues({});
    final c = ProviderContainer();
    addTearDown(c.dispose);
    expect(c.read(localEngineProvider).loaded, isFalse);
    final state = await _loaded(c);
    expect(state.engine, LocalEngine.dsh);
    expect(state.codebuddy, isFalse);
    expect(state.codeBuddyUrl, defaultCodeBuddyUrl);
    expect(state.codeBuddyUri, Uri.parse('http://127.0.0.1:4599/'));
  });

  test('the engine choice is kept and the next launch opens with it', () async {
    SharedPreferences.setMockInitialValues({});
    final first = ProviderContainer();
    await _loaded(first);
    await first.read(localEngineProvider.notifier).setEngine(LocalEngine.codebuddy);
    expect(first.read(localEngineProvider).codebuddy, isTrue);
    first.dispose();
    expect((await SharedPreferences.getInstance()).getString(LocalEngineController.engineKey), 'codebuddy');

    final next = ProviderContainer();
    addTearDown(next.dispose);
    expect((await _loaded(next)).engine, LocalEngine.codebuddy);
  });

  test('switching the engine keeps the address already typed', () async {
    SharedPreferences.setMockInitialValues({});
    final c = ProviderContainer();
    addTearDown(c.dispose);
    await _loaded(c);
    await c.read(localEngineProvider.notifier).setCodeBuddyUrl('http://10.0.0.2:4599/');
    await c.read(localEngineProvider.notifier).setEngine(LocalEngine.codebuddy);
    expect(c.read(localEngineProvider).codeBuddyUrl, 'http://10.0.0.2:4599/');
    await c.read(localEngineProvider.notifier).setEngine(LocalEngine.dsh);
    expect(c.read(localEngineProvider).codeBuddyUrl, 'http://10.0.0.2:4599/');
    expect(c.read(localEngineProvider).engine, LocalEngine.dsh);
  });

  test('the address is trimmed, kept, and the next launch opens it', () async {
    SharedPreferences.setMockInitialValues({});
    final first = ProviderContainer();
    await _loaded(first);
    await first.read(localEngineProvider.notifier).setCodeBuddyUrl('  http://192.168.1.9:4599/  ');
    expect(first.read(localEngineProvider).codeBuddyUrl, 'http://192.168.1.9:4599/');
    first.dispose();
    expect(
      (await SharedPreferences.getInstance()).getString(LocalEngineController.codeBuddyUrlKey),
      'http://192.168.1.9:4599/',
    );

    final next = ProviderContainer();
    addTearDown(next.dispose);
    expect((await _loaded(next)).codeBuddyUri, Uri.parse('http://192.168.1.9:4599/'));
  });

  test('blank goes back to the default', () async {
    SharedPreferences.setMockInitialValues({LocalEngineController.codeBuddyUrlKey: 'http://10.0.0.2:4599/'});
    final c = ProviderContainer();
    addTearDown(c.dispose);
    await _loaded(c);
    await c.read(localEngineProvider.notifier).setCodeBuddyUrl('   ');
    expect(c.read(localEngineProvider).codeBuddyUrl, defaultCodeBuddyUrl);
  });

  test('anything that is not an http(s) address has no page', () async {
    SharedPreferences.setMockInitialValues({});
    final c = ProviderContainer();
    addTearDown(c.dispose);
    await _loaded(c);
    for (final bad in ['not a url', 'ftp://127.0.0.1:4599/', 'http://', '127.0.0.1:4599']) {
      await c.read(localEngineProvider.notifier).setCodeBuddyUrl(bad);
      expect(c.read(localEngineProvider).codeBuddyUri, isNull, reason: bad);
    }
  });

  test('an unknown stored engine falls back to DSH', () async {
    SharedPreferences.setMockInitialValues({LocalEngineController.engineKey: 'openai'});
    final c = ProviderContainer();
    addTearDown(c.dispose);
    expect((await _loaded(c)).engine, LocalEngine.dsh);
  });
}
