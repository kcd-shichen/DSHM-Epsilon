import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' show MockStreamHandler;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dsh_app/state/codebuddy_engine.dart';
import 'package:dsh_app/state/local_engine_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
      return {'phase': 'error', 'port': 4599, 'version': '2.188.0', 'error': 'not_stopped'};
    });
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await container.read(codeBuddyEngineProvider.notifier).refresh();
    await container.read(codeBuddyEngineProvider.notifier).stop();
    final state = container.read(codeBuddyEngineProvider);
    expect(state.phase, CodeBuddyPhase.error);
    expect(state.error, 'not_stopped');
  });

  // 恢复（服务被系统重建后把引擎拉起来）可能落在另一个端口上：存着的地址要跟着走，
  // 否则「网页」那一格会去开一个没人监听的端口。只跟 loopback —— 存的是别人机器的地址时
  // 不动它，那不是这台手机刚绑的端口。
  test('a recovered engine on another port moves the stored address with it', () async {
    LocalEnginePreference.resetForTest();
    SharedPreferences.setMockInitialValues({});
    messenger.setMockMethodCallHandler(CodeBuddyEngine.channel, (call) async {
      if (call.method == 'cbStatus') return {'phase': 'running', 'port': 4601, 'version': '2.184.0'};
      return null;
    });
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await container.read(codeBuddyEngineProvider.notifier).refresh();
    expect(container.read(localEngineProvider).codeBuddyUri?.port, 4601);
  });

  test('an address on another machine is left alone', () async {
    LocalEnginePreference.resetForTest();
    SharedPreferences.setMockInitialValues({
      LocalEngineController.codeBuddyUrlKey: 'http://192.168.1.9:4599/',
    });
    await LocalEnginePreference.load();
    messenger.setMockMethodCallHandler(CodeBuddyEngine.channel, (call) async {
      if (call.method == 'cbStatus') return {'phase': 'running', 'port': 4601};
      return null;
    });
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await container.read(codeBuddyEngineProvider.notifier).refresh();
    expect(container.read(localEngineProvider).codeBuddyUrl, 'http://192.168.1.9:4599/');
  });

  // 通知里点「停止」、或者系统重建服务之后，页面没有发起这一笔：状态得"推"过来。
  // DSH 靠 `dsh/runtime/events`，CodeBuddy 靠同形状的 `dsh/runtime/codebuddy`。
  test('a stop that happened elsewhere arrives as a status event', () async {
    MockStreamHandlerEventSink? sink;
    messenger.setMockStreamHandler(
      CodeBuddyEngine.stream,
      MockStreamHandler.inline(onListen: (_, events) => sink = events),
    );
    messenger.setMockMethodCallHandler(CodeBuddyEngine.channel, (call) async {
      if (call.method == 'cbStatus') return {'phase': 'running', 'port': 4599, 'version': '2.184.0'};
      return null;
    });
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await container.read(codeBuddyEngineProvider.notifier).refresh();
    expect(container.read(codeBuddyEngineProvider).running, isTrue);

    // 通知里那一笔：原生 stop 完推一条 status 过来。
    sink!.success({
      'type': 'status',
      'status': {'phase': 'stopped', 'port': 4599, 'installed': true},
    });
    await Future<void>.delayed(Duration.zero);
    expect(container.read(codeBuddyEngineProvider).phase, CodeBuddyPhase.stopped);
    expect(container.read(codeBuddyEngineProvider).running, isFalse);
    messenger.setMockStreamHandler(CodeBuddyEngine.stream, null);
  });

  test('a wire map from an older build reads as stopped, not as a crash', () {
    expect(CodeBuddyStatus.fromWire(null).phase, CodeBuddyPhase.stopped);
    expect(CodeBuddyStatus.fromWire({'phase': 'nonsense'}).phase, CodeBuddyPhase.stopped);
    expect(CodeBuddyStatus.fromWire({'port': 'x'}).port, CodeBuddyEngine.defaultPort);
    expect(CodeBuddyStatus.fromWire({'version': '  '}).version, isNull);
  });
}
