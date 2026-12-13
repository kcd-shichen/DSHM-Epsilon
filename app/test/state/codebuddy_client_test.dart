// 本机的对话链只有一条：选中的引擎决定 activeConnectionProvider 用哪个客户端。
// 这里只测 CodeBuddy 这一半的取舍——loopback 地址是这台手机自己的引擎，没跑就
// 不建连接；另一台机器的地址没有本机状态可读，按存的地址直接试。

import 'dart:async';

import 'package:dsh_app/state/codebuddy_client.dart';
import 'package:dsh_app/state/codebuddy_engine.dart';
import 'package:dsh_app/state/local_engine_state.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Chosen extends LocalEngineController {
  _Chosen(this.initial);

  final LocalEngineState initial;

  @override
  LocalEngineState build() => initial;
}

class _CodeBuddy extends CodeBuddyEngine {
  _CodeBuddy(this.initial);

  final CodeBuddyStatus initial;

  @override
  CodeBuddyStatus build() => initial;
}

/// Answers `mux.ready` the way a live carrier does: `$events` opens with ready.
class _ReadyCarrier extends DshCarrier {
  bool closed = false;

  @override
  String get kind => 'test';

  @override
  DshTracer? get tracer => null;

  @override
  Future<RpcResult> call(String endpoint, Map<String, Object?> args, {Duration? timeout}) async => const RpcOk(null);

  @override
  Future<DshMuxLink> openLink(MuxOptions options) async => _ReadyLink();

  @override
  Future<void> close() async => closed = true;
}

class _ReadyLink implements DshMuxLink {
  DshMuxFrameHandler? _frames;

  @override
  void start({required DshMuxFrameHandler onFrame, required DshMuxLossHandler onLost}) => _frames = onFrame;

  @override
  void open(String streamId, String endpoint, Map<String, Object?> payload) {
    if (endpoint != hostEventsEndpoint) return;
    scheduleMicrotask(
      () => _frames?.call({
        'type': 'item',
        'streamId': streamId,
        'value': {
          'type': 'ready',
          'clientId': 'test-client',
          'host': {'home': '/tmp'},
        },
      }),
    );
  }

  @override
  void sendItem(String streamId, Object? value) {}

  @override
  void endUplink(String streamId) {}

  @override
  void cancel(String streamId) {}

  @override
  Future<void> close(int code, String reason) async {}
}

const _running = CodeBuddyStatus(
  phase: CodeBuddyPhase.running,
  port: 4599,
  version: '2.189.0',
  installedVersion: '2.189.0',
);

const _stopped = CodeBuddyStatus(installedVersion: '2.189.0');

ProviderContainer _container({
  required LocalEngineState engine,
  required CodeBuddyStatus codebuddy,
  required CodeBuddyClientFactory factory,
}) {
  final container = ProviderContainer(
    overrides: [
      localEngineProvider.overrideWith(() => _Chosen(engine)),
      codeBuddyEngineProvider.overrideWith(() => _CodeBuddy(codebuddy)),
      codeBuddyClientFactoryProvider.overrideWithValue(factory),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  test('DSH 选着时不建 CodeBuddy 客户端', () async {
    final container = _container(
      engine: const LocalEngineState(),
      codebuddy: _running,
      factory: (_) => fail('a client was built while DSH is chosen'),
    );
    expect(await container.read(codeBuddyClientProvider.future), isNull);
  });

  test('loopback 引擎没跑时不建客户端', () async {
    final container = _container(
      engine: const LocalEngineState(engine: LocalEngine.codebuddy),
      codebuddy: _stopped,
      factory: (_) => fail('a client was built while the engine is stopped'),
    );
    expect(await container.read(codeBuddyClientProvider.future), isNull);
  });

  test('loopback 引擎在跑时给一个已 ready 的客户端，地址用引擎报的端口', () async {
    final carrier = _ReadyCarrier();
    Uri? seen;
    final container = _container(
      engine: const LocalEngineState(engine: LocalEngine.codebuddy),
      codebuddy: const CodeBuddyStatus(
        phase: CodeBuddyPhase.running,
        port: 4601,
        version: '2.189.0',
        installedVersion: '2.189.0',
      ),
      factory: (uri) {
        seen = uri;
        return DshClient.withCarrier(carrier);
      },
    );
    container.read(codeBuddyClientProvider);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    final client = container.read(codeBuddyClientProvider).value;
    expect(client, isNotNull);
    expect(seen?.port, 4601, reason: '引擎回报的端口比存的地址新');
    await client!.mux.ready(timeout: const Duration(seconds: 1));
    expect(client.mux.generation, isNotNull);
    expect(carrier.closed, isFalse);

    container.dispose();
    await Future<void>.delayed(Duration.zero);
    expect(carrier.closed, isTrue, reason: '离开 CodeBuddy 或停止引擎后连接要关掉');
  });

  test('另一台机器的地址不需要本机引擎在跑', () async {
    final container = _container(
      engine: const LocalEngineState(engine: LocalEngine.codebuddy, codeBuddyUrl: 'http://192.168.1.9:4599/'),
      codebuddy: _stopped,
      factory: (_) => DshClient.withCarrier(_ReadyCarrier()),
    );
    container.read(codeBuddyClientProvider);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    final client = container.read(codeBuddyClientProvider).value;
    expect(client, isNotNull);
    await client!.mux.ready(timeout: const Duration(seconds: 1));
  });
}
