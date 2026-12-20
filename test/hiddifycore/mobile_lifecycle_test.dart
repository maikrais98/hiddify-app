import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/directories/directories_provider.dart';
import 'package:hiddify/core/model/directories.dart';
import 'package:hiddify/hiddifycore/core_interface/core_interface.dart';
import 'package:hiddify/hiddifycore/core_interface/core_interface_mobile.dart';
import 'package:hiddify/hiddifycore/generated/v2/hcore/hcore_service.pbgrpc.dart';
import 'package:hiddify/hiddifycore/hiddify_core_service.dart';
import 'package:hiddify/singbox/model/core_status.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('a rejected platform stop never emits Stopped', () async {
    final core = _ManagedCore();
    final service = _service(core);
    service.statusController.add(service.currentState = const CoreStatus.started());
    final seen = <CoreStatus>[];
    final listening = service.watchStatus().listen(seen.add);
    addTearDown(listening.cancel);

    for (final stop in <Future<bool> Function()>[
      () async => throw PlatformException(code: 'STOP_CONNECTION', message: 'load failed'),
      () async => throw PlatformException(code: 'STOP_CONNECTION', message: 'save failed'),
      () async => false,
    ]) {
      core.stopResult = stop;
      expect((await service.stop().run()).isLeft(), isTrue);
      expect(service.currentState, const CoreStatus.started());
      expect(seen.whereType<CoreStopped>(), isEmpty);
    }

    core.stopResult = () async => true;
    expect((await service.stop().run()).isRight(), isTrue);
    expect(service.currentState, const CoreStatus.stopped());
  });

  testWidgets('a platform stop timeout never emits Stopped', (tester) async {
    final pending = Completer<bool>();
    final core = _ManagedCore()..stopResult = (() => pending.future);
    final service = _service(core);
    service.statusController.add(service.currentState = const CoreStatus.started());
    final seen = <CoreStatus>[];
    final listening = service.watchStatus().listen(seen.add);
    addTearDown(listening.cancel);

    final stop = service.stop().run();
    await tester.pump();
    await tester.pump(const Duration(seconds: 12));
    expect((await stop).isLeft(), isTrue);
    expect(service.currentState, const CoreStatus.started());
    expect(seen.whereType<CoreStopped>(), isEmpty);
    pending.complete(true);
    await tester.pump();
    expect(seen.whereType<CoreStopped>(), isEmpty);
  });

  test('a late successful stop does not overwrite the next start', () async {
    final oldStopped = Completer<bool>();
    final core = _ManagedCore()..stopResult = (() => oldStopped.future);
    final service = _service(core);
    service.statusController.add(service.currentState = const CoreStatus.started());
    final stop = service.stop().run();
    service.statusController.add(service.currentState = const CoreStatus.stopped());

    final prepared = Completer<CoreStatus>();
    core.prepare = prepared.future;
    final start = service.start('fixture', 'fixture', false).run();
    expect(service.currentState, const CoreStatus.starting());
    oldStopped.complete(true);
    expect((await stop).isRight(), isTrue);
    expect(service.currentState, const CoreStatus.starting());
    prepared.complete(const CoreStatus.stopped());
    expect((await start).isLeft(), isTrue);
  });

  test('a failed preparatory stop leaves the running VPN state intact', () async {
    final core = _DelayedMobile()
      ..stopResult = (() async => throw PlatformException(code: 'STOP_CONNECTION', message: 'load failed'));
    final service = _service(core);
    service.statusController.add(service.currentState = const CoreStatus.started());
    final seen = <CoreStatus>[];
    final listening = service.watchStatus().listen(seen.add);
    addTearDown(listening.cancel);

    expect((await service.start('fixture', 'fixture', false).run()).isLeft(), isTrue);
    expect(service.currentState, const CoreStatus.started());
    expect(seen.whereType<CoreStopped>(), isEmpty);
  });

  test('a failed preparatory stop does not replay the initial Stopped state', () async {
    final core = _DelayedMobile()
      ..stopResult = (() async => throw PlatformException(code: 'STOP_CONNECTION', message: 'load failed'));
    final service = _service(core);
    final seen = <CoreStatus>[];
    final listening = service.watchStatus().listen(seen.add);
    addTearDown(listening.cancel);

    expect((await service.start('fixture', 'fixture', false).run()).isLeft(), isTrue);
    expect(service.currentState, const CoreStatus.starting());
    expect(seen, [const CoreStatus.starting()]);
  });

  test('a Stop during mobile preparation prevents the native start', () async {
    final core = _DelayedMobile();
    final service = _service(core);
    final nativeStarts = <MethodCall>[];
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(CoreInterfaceMobile.methodChannel, (call) async {
      nativeStarts.add(call);
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(CoreInterfaceMobile.methodChannel, null));

    final preparing = Completer<bool>();
    final waiting = Completer<void>();
    core.stopResult = () {
      waiting.complete();
      return preparing.future;
    };
    final start = service.start('fixture', 'fixture', false).run();
    await waiting.future;
    core.stopResult = () async => true;
    expect((await service.stop().run()).isRight(), isTrue);
    preparing.complete(true);

    expect((await start).isRight(), isTrue);
    expect(nativeStarts, isEmpty);
    expect(service.currentState, const CoreStatus.stopped());
  });

  test('status watch survives two cold VPN load failures and an empty-profile retry', () async {
    final core = _ManagedCore()..setupFailures = 2;
    final service = _service(core);
    await service.ref.read(appDirectoriesProvider.future);
    final firstStatus = service.watchStatus().first;

    for (var attempt = 0; attempt < 2; attempt++) {
      expect((await service.setup().run()).isLeft(), isTrue);
      expect(core.backgroundReads, 0);
    }
    expect((await service.setup().run()).isRight(), isTrue);
    expect(await firstStatus, const CoreStatus.stopped());
    expect(core.backgroundReads, greaterThan(0));
    expect(core.bgClient, same(core.fgClient));
  });

  test('a fresh successful setup with no VPN profile reports Stopped', () async {
    final service = _service(_ManagedCore());
    await service.ref.read(appDirectoriesProvider.future);
    expect((await service.setup().run()).isRight(), isTrue);
    expect(await service.watchStatus().first, const CoreStatus.stopped());
  });

  test('the native status channel can recover after a VPN load failure', () async {
    final mobile = CoreInterfaceMobile();
    addTearDown(mobile.dispose);
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final recovery = Completer<Map<String, String>>();
    final calls = <String>[];
    messenger.setMockMethodCallHandler(CoreInterfaceMobile.methodChannel, (call) async {
      calls.add(call.method);
      return switch (calls.length) {
        1 => {'status': 'VpnStatusUnavailable', 'message': 'VPN load failed (NEVPNError 5)'},
        2 => await recovery.future,
        3 => {'status': 'VpnStatusUnavailable'},
        _ => {'status': 'Stopped'},
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(CoreInterfaceMobile.methodChannel, null));

    await mobile.refreshVpnStatus();
    expect(await mobile.managedStatus!.first, const CoreVpnStatusUnavailable('VPN load failed (NEVPNError 5)'));
    expect(mobile.hasConfirmedVpnStatus, isFalse);

    final refreshing = mobile.refreshVpnStatus();
    expect(mobile.hasConfirmedVpnStatus, isFalse);
    recovery.complete({'status': 'Started'});
    await refreshing;
    expect(await mobile.managedStatus!.first, const CoreStatus.started());
    expect(mobile.hasConfirmedVpnStatus, isTrue);

    await mobile.refreshVpnStatus();
    expect(await mobile.managedStatus!.first, const CoreVpnStatusUnavailable(null));
    expect(mobile.hasConfirmedVpnStatus, isFalse);
    await mobile.refreshVpnStatus();
    expect(await mobile.managedStatus!.first, const CoreStatus.stopped());
    expect(mobile.hasConfirmedVpnStatus, isTrue);
    expect(calls, List.filled(4, 'setup_vpn'));
  });
}

HiddifyCoreService _service(CoreInterface core) {
  final container = ProviderContainer(overrides: [appDirectoriesProvider.overrideWith(_Directories.new)]);
  addTearDown(container.dispose);
  return container.read(Provider((ref) => _Service(ref, core: core)));
}

class _Service extends HiddifyCoreService {
  _Service(super.ref, {required super.core});

  @override
  Future<void> startListeningLogs(String key, CoreClient cc) async {}
}

class _Directories extends AppDirectories {
  @override
  Future<Directories> build() async {
    final dir = Directory.current;
    return (baseDir: dir, workingDir: dir, tempDir: dir);
  }
}

class _IdleClient extends Fake implements CoreClient {}

class _ManagedCore extends CoreInterface {
  int setupFailures = 0;
  int backgroundReads = 0;
  Future<bool> Function() stopResult = () async => true;
  Future<CoreStatus>? prepare;

  @override
  Stream<CoreStatus> get managedStatus => Stream.value(const CoreStatus.stopped());

  @override
  CoreClient get bgClient {
    backgroundReads++;
    return super.bgClient;
  }

  @override
  Future<bool> stop() => stopResult();

  @override
  Future<CoreStatus> setupBackground(String path, String name, {bool Function()? isCancelled}) =>
      prepare ?? super.setupBackground(path, name, isCancelled: isCancelled);

  @override
  Future<String> setup(Directories directories, bool debug, int mode) async {
    if (setupFailures > 0) {
      setupFailures--;
      return 'VPN load failed';
    }
    bgClient = fgClient = _IdleClient();
    return '';
  }
}

class _DelayedMobile extends CoreInterfaceMobile {
  Future<bool> Function() stopResult = () async => true;

  @override
  Future<bool> stop() => stopResult();
}
