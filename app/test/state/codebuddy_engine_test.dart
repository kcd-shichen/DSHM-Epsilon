import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dsh_app/state/codebuddy_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(CodeBuddyEngine.channel, null));

  test('start reports running with the version the server answered', () async {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(CodeBuddyEngine.channel, (call) async {
      calls.add(call.method);
      return switch (call.method) {
        'cbStatus' => {'phase': 'stopped', 'port': 4599, 'installed': true},
        'cbStart' => {'phase': 'running', 'port': 4599, 'version': '2.184.0', 'installed': true},
        _ => null,
      };
    });
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final port = await container.read(codeBuddyEngineProvider.notifier).start(port: 4599);
    expect(port, 4599);
    final state = container.read(codeBuddyEngineProvider);
    expect(state.running, isTrue);
    expect(state.version, '2.184.0');
    expect(calls, containsAllInOrder(['cbStart']));
  });

  test('a taken port comes back moved', () async {
    messenger.setMockMethodCallHandler(CodeBuddyEngine.channel, (call) async {
      if (call.method == 'cbStatus') return {'phase': 'stopped', 'port': 4599};
      return {'phase': 'running', 'port': 4601, 'version': '2.184.0'};
    });
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final port = await container.read(codeBuddyEngineProvider.notifier).start(port: 4599);
    expect(port, 4601);
    expect(container.read(codeBuddyEngineProvider).port, 4601);
  });

  test('a failure keeps the code and never says running', () async {
    messenger.setMockMethodCallHandler(CodeBuddyEngine.channel, (call) async {
      if (call.method == 'cbStatus') return {'phase': 'stopped'};
      throw PlatformException(code: 'no_answer');
    });
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final port = await container.read(codeBuddyEngineProvider.notifier).start();
    expect(port, isNull);
    final state = container.read(codeBuddyEngineProvider);
    expect(state.phase, CodeBuddyPhase.error);
    expect(state.error, 'no_answer');
    expect(state.running, isFalse);
  });

  test('stop lands on stopped and drops the version', () async {
    messenger.setMockMethodCallHandler(CodeBuddyEngine.channel, (call) async {
      if (call.method == 'cbStatus') return {'phase': 'running', 'port': 4599, 'version': '2.184.0'};
      return {'phase': 'stopped', 'port': 4599};
    });
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await container.read(codeBuddyEngineProvider.notifier).refresh();
    expect(container.read(codeBuddyEngineProvider).version, '2.184.0');
    await container.read(codeBuddyEngineProvider.notifier).stop();
    final state = container.read(codeBuddyEngineProvider);
    expect(state.phase, CodeBuddyPhase.stopped);
    expect(state.version, isNull);
  });

  test('a stop that leaves the server answering is reported, not swallowed', () async {
    messenger.setMockMethodCallHandler(CodeBuddyEngine.channel, (call) async {
      if (call.method == 'cbStatus') return {'phase': 'running', 'port': 4599, 'version': '2.188.0'};
      return {'phase': 'error', 'port': 4599, 'version': '2.188.0', 'error': 'still_running'};
    });
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await container.read(codeBuddyEngineProvider.notifier).refresh();
    await container.read(codeBuddyEngineProvider.notifier).stop();
    final state = container.read(codeBuddyEngineProvider);
    expect(state.phase, CodeBuddyPhase.error);
    expect(state.error, 'still_running');
  });

  test('a wire map from an older build reads as stopped, not as a crash', () {
    expect(CodeBuddyStatus.fromWire(null).phase, CodeBuddyPhase.stopped);
    expect(CodeBuddyStatus.fromWire({'phase': 'nonsense'}).phase, CodeBuddyPhase.stopped);
    expect(CodeBuddyStatus.fromWire({'port': 'x'}).port, CodeBuddyEngine.defaultPort);
    expect(CodeBuddyStatus.fromWire({'version': '  '}).version, isNull);
  });
}
