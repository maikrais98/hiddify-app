import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grpc/grpc.dart';
import 'package:hiddify/core/db/db.dart';
import 'package:hiddify/core/db/provider/db_providers.dart';
import 'package:hiddify/core/directories/directories_provider.dart';
import 'package:hiddify/core/model/directories.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/features/connection/data/ios_system_vpn.dart';
import 'package:hiddify/features/connection/model/connection_failure.dart';
import 'package:hiddify/features/profile/data/profile_data_providers.dart';
import 'package:hiddify/features/profile/data/profile_parser.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hiddify/features/settings/data/config_option_repository.dart';
import 'package:hiddify/hiddifycore/core_interface/core_interface.dart';
import 'package:hiddify/hiddifycore/generated/v2/hcommon/common.pb.dart';
import 'package:hiddify/hiddifycore/generated/v2/hcore/hcore.pb.dart';
import 'package:hiddify/hiddifycore/generated/v2/hcore/hcore_service.pbgrpc.dart';
import 'package:hiddify/hiddifycore/hiddify_core_service.dart';
import 'package:hiddify/hiddifycore/hiddify_core_service_provider.dart';
import 'package:hiddify/singbox/model/core_status.dart';
import 'package:hiddify/singbox/model/singbox_config_enum.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:rxdart/rxdart.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'test_grpc_server.dart';

/// Picking a file is another screen: the app goes to the background, which closes its own core, and
/// comes back, which sets it up on new channels. The file's import called the core on the old
/// channel at once, to a server that was gone, and failed with "Connection shutting down" when the
/// setup shut that channel (hiddify-app#2796).
void main() {
  late Directory dir;
  late _Core core;
  late ProviderContainer container;

  setUp(() async {
    core = _Core();
    dir = Directory.systemTemp.createTempSync('front-calls');
    SharedPreferences.setMockInitialValues({});
    container = ProviderContainer(
      overrides: [
        appDirectoriesProvider.overrideWith(() => _Directories(dir)),
        dbProvider.overrideWith((ref) {
          final db = Db(NativeDatabase.memory());
          ref.onDispose(db.close);
          return db;
        }),
        profileParserProvider.overrideWith(
          (ref) => ProfileParser(
            userAgent: 'Test',
            coreFetch: (link, identity, {required cancel}) => throw UnimplementedError(),
          ),
        ),
        systemVpnSelectionProvider.overrideWith(createSystemVpnSelection),
        hiddifyCoreServiceProvider.overrideWith((ref) => ref.watch(_service)),
        _service.overrideWith((ref) => HiddifyCoreService(ref, core: core)),
      ],
    );
    await container.read(appDirectoriesProvider.future);
    await container.read(sharedPreferencesProvider.future);
  });

  tearDown(() async {
    container.dispose();
    await core.shutdown();
    dir.deleteSync(recursive: true);
  });

  /// Up, then gone to the background: closed, its server stopped.
  Future<HiddifyCoreService> closedInBackground() async {
    final service = container.read(_service);
    expect((await service.setup().run()).isRight(), isTrue);
    await service.closeFront();
    await core.stopServer();
    return service;
  }

  test('a call made as the app comes back runs on the core set up again', () async {
    final service = await closedInBackground();
    final resumed = service.setup().run();
    final inspect = service.configInspect('');
    expect((await resumed).isRight(), isTrue);
    expect((await inspect.timeout(const Duration(seconds: 10))).publicKey, 'server 2');
  });

  test('a call to a closed core sets it up first', () async {
    final service = await closedInBackground();
    expect((await service.configInspect('').timeout(const Duration(seconds: 10))).publicKey, 'server 2');
    expect(core.setups, 2);
  });

  test('a call to a core that is up does not set it up again', () async {
    final service = container.read(_service);
    expect((await service.setup().run()).isRight(), isTrue);
    expect((await service.configInspect('')).publicKey, 'server 1');
    expect(core.setups, 1);
  });

  test('a call to a core that has gone since its setup sets it up first', () async {
    final service = container.read(_service);
    expect((await service.setup().run()).isRight(), isTrue);
    // its process crashed and was not started again: only a setup starts it (desktop)
    await core.stopServer();
    core.gone = true;
    expect((await service.configInspect('').timeout(const Duration(seconds: 10))).publicKey, 'server 2');
    expect(core.setups, 2);
  });

  test('a download cancelled while waiting for the core does not wait for it', () async {
    final service = await closedInBackground();
    var setUp = false;
    final resumed = service.setup().run().whenComplete(() => setUp = true);
    final download = service.fetchUrl(
      'https://example.com',
      userAgent: 'test',
      timeout: const Duration(seconds: 30),
      cancel: Future<void>.value(),
    );
    await expectLater(download, throwsA(isA<GrpcError>().having((e) => e.code, 'code', StatusCode.cancelled)));
    expect(setUp, isFalse);
    expect((await resumed).isRight(), isTrue);
  });

  test('a core whose setup fails gives the setup failure as the error (hiddify-app#2707)', () async {
    core.failSetup = true;
    final service = container.read(_service);
    final result = await service.validateConfigByPath('${dir.path}/a.json', '${dir.path}/b.json', false).run();
    expect(result.getLeft().toNullable(), 'core setup failed');
    await expectLater(service.configInspect(''), throwsA(isA<CoreSetupFailure>()));
  });

  test('a cold VPN load failure preserves foreground profile validation and can be rechecked', () async {
    final service = container.read(_service);
    final failure = CoreStatus.fromEvent({
      'status': 'VpnStatusUnavailable',
      'message': 'VPN load failed (NEVPNError 5)',
    });
    core.emitVpnStatus(failure);
    final firstStatus = service.watchStatus().first;
    expect((await service.setup().run()).isRight(), isTrue);
    expect(await firstStatus, failure);

    final options = container.read(ConfigOptions.singboxConfigOptions);
    final source = await File('${dir.path}/local-profile.txt').writeAsString('# local test profile');
    expect((await service.changeOptions(options, forConnection: false).run()).isRight(), isTrue);
    expect((await service.validateConfigByPath('${dir.path}/parsed.json', source.path, false).run()).isRight(), isTrue);
    expect(core.front.settingsWrites, 1);
    expect(core.front.parsed, ['# local test profile']);
    expect((await service.changeOptions(options).run()).isLeft(), isTrue);
    expect(core.front.settingsWrites, 1);
    final start = await service.start('fixture', 'fixture', false).run();
    expect(start.getLeft().toNullable(), isA<VpnStatusUnavailableFailure>());
    expect(core.starts, 0);

    // On resume the foreground client is attached again. An unsuccessful read still has no state.
    expect((await service.setup().run()).isRight(), isTrue);
    expect(await service.watchStatus().first, failure);
    final stopped = service.watchStatus().firstWhere((status) => status is CoreStopped);
    await service.refreshVpnStatus();
    expect(await stopped, const CoreStatus.stopped());
    expect(core.setups, 2);
    expect((await service.configInspect('')).publicKey, 'server 1');
  });

  test('system VPN uses the offline choice and its actual overrides on the foreground RPC', () async {
    final service = container.read(_service);
    await container.read(ConfigOptions.serviceMode.notifier).update(ServiceMode.tun);
    await service.init();
    final dao = container.read(profileDataSourceProvider);
    final record = File('${dir.path}/system_vpn_selection.json');
    Future<void> check(String? expected) async {
      expect(jsonDecode(await record.readAsString()), {'profileId': expected});
    }

    await watchSystemVpnSettings(container);
    await check(null);
    for (final id in ['a', 'b']) {
      await dao.insert(
        ProfileEntriesCompanion.insert(
          id: id,
          name: 'Test $id',
          type: ProfileType.remote,
          active: id == 'a',
          lastUpdate: DateTime.utc(2026),
          url: Value('https://example.invalid/$id'),
          populatedHeaders: Value(jsonEncode({'keep-top': id == 'a' ? '3' : '7'})),
        ),
      );
    }
    final repo = await container.read(profileRepositoryProvider.future);
    await container.read(systemVpnSelectionProvider)!.refresh();
    await check('a');
    expect(core.front.keepTop, 3);
    expect((await repo.setAsActive('b').run()).isRight(), isTrue);
    await check('b');
    expect(core.front.keepTop, 7);
    expect(core.starts, 0);
    await service.closeFront();
    expect((await repo.setAsActive('a').run()).isRight(), isTrue);
    await check(null);
    await service.init();
    await container.read(systemVpnSelectionProvider)!.restoreIfNeeded();
    await check('a');
    expect(core.front.keepTop, 3);
    expect(core.starts, 0);
    await container.read(ConfigOptions.serviceMode.notifier).update(ServiceMode.proxy);
    await container.pump();
    await container.read(systemVpnSelectionProvider)!.restoreIfNeeded();
    await check(null);
  });

  test('system preparation persists foreground settings only and never starts VPN', () async {
    final service = container.read(_service);
    final options = container.read(ConfigOptions.singboxConfigOptions);
    await expectLater(service.prepareSystemVpn(options), throwsStateError);
    expect((await service.setup().run()).isRight(), isTrue);
    await service.prepareSystemVpn(options);
    expect(core.front.settingsWrites, 1);
    expect(core.starts, 0);
    expect(core.setups, 1);
    core.gone = true;
    await expectLater(service.prepareSystemVpn(options), throwsStateError);
    expect(core.front.settingsWrites, 1);
  });

  test('a VPN status recheck blocks a pending configuration write to the tunnel', () async {
    final service = container.read(_service);
    expect((await service.setup().run()).isRight(), isTrue);
    final entered = Completer<void>();
    final reply = Completer<void>();
    core.front.beforeSettingsReply = () {
      if (!entered.isCompleted) entered.complete();
      return reply.future;
    };

    final options = container.read(ConfigOptions.singboxConfigOptions);
    final updating = service.changeOptions(options).run();
    await entered.future;
    core.vpnStatusConfirmed = false;
    reply.complete();

    expect((await updating).getLeft().toNullable(), 'VPN status unavailable');
    expect(core.front.settingsWrites, 1);
    final start = await service.start('fixture', 'fixture', false).run();
    expect(start.getLeft().toNullable(), isA<VpnStatusUnavailableFailure>());
    expect(core.starts, 0);
  });
}

final _service = Provider<HiddifyCoreService>((ref) => throw UnimplementedError());

class _Directories extends AppDirectories {
  _Directories(this.dir);

  final Directory dir;

  @override
  Future<Directories> build() async => (baseDir: dir, workingDir: dir, tempDir: dir);
}

/// The app's own core as on a phone: each setup starts its server when it is not running and
/// replaces both channels, shutting the old ones; closing it stops the server.
class _Core extends CoreInterface {
  Server? _server;
  int _servers = 0;
  final _channels = <ClientChannel>[];
  int setups = 0;
  int starts = 0;
  bool failSetup = false;
  late _Front front;
  final _vpnStatus = BehaviorSubject<CoreStatus>();
  bool vpnStatusConfirmed = true;

  /// The core's process was given up on: only a setup starts it again.
  bool gone = false;

  @override
  bool get frontNeedsSetup => gone;

  @override
  Stream<CoreStatus> get managedStatus => _vpnStatus.stream;

  @override
  bool get hasConfirmedVpnStatus => vpnStatusConfirmed;

  void emitVpnStatus(CoreStatus status) => _vpnStatus.add(status);

  @override
  Future<void> refreshVpnStatus() async => emitVpnStatus(const CoreStatus.stopped());

  @override
  Future<CoreStatus> setupBackground(String path, String name, {bool Function()? isCancelled}) async {
    starts++;
    return const CoreStatus.stopped();
  }

  @override
  Future<String> setup(Directories directories, bool debug, int mode) async {
    setups++;
    if (failSetup) return 'core setup failed';
    // the probe of the new channel takes a while
    await Future<void>.delayed(const Duration(milliseconds: 50));
    if (_server == null) {
      _servers++;
      front = _Front('server $_servers');
      _server = Server.create(services: [front]);
      await serveTestCore(_server!);
    }
    final previous = List.of(_channels);
    _channels.clear();
    ClientChannel channel() {
      final c = ClientChannel(
        '127.0.0.1',
        port: _server!.port!,
        options: const ChannelOptions(credentials: ChannelCredentials.insecure()),
      );
      _channels.add(c);
      return c;
    }

    fgClient = CoreClient(channel());
    bgClient = CoreClient(channel());
    gone = false;
    for (final c in previous) {
      unawaited(c.shutdown());
    }
    return '';
  }

  /// What closing the core does to its server.
  Future<void> stopServer() async {
    await _server?.shutdown();
    _server = null;
  }

  @override
  Future<void> shutdown() async {
    await _vpnStatus.close();
    for (final c in _channels) {
      await c.shutdown();
    }
    await stopServer();
  }
}

/// A core that answers Close and tells which server answered ConfigInspect.
class _Front extends Service {
  _Front(this.name) {
    $addMethod(
      ServiceMethod<ChangeHiddifySettingsRequest, CoreInfoResponse>(
        'ChangeHiddifySettings',
        (call, request) async {
          final input = await (request as Future<ChangeHiddifySettingsRequest>);
          keepTop = (jsonDecode(input.hiddifySettingsJson) as Map<String, dynamic>)['keep-top'] as int?;
          settingsWrites++;
          await beforeSettingsReply?.call();
          return CoreInfoResponse(messageType: MessageType.EMPTY);
        },
        false,
        false,
        ChangeHiddifySettingsRequest.fromBuffer,
        (response) => response.writeToBuffer(),
      ),
    );
    $addMethod(
      ServiceMethod<ParseRequest, ParseResponse>(
        'Parse',
        (call, request) async {
          final input = await (request as Future<ParseRequest>);
          parsed.add(await File(input.tempPath).readAsString());
          return ParseResponse(responseCode: ResponseCode.OK);
        },
        false,
        false,
        ParseRequest.fromBuffer,
        (response) => response.writeToBuffer(),
      ),
    );
    $addMethod(
      ServiceMethod<CloseRequest, Empty>(
        'Close',
        (call, request) async => Empty(),
        false,
        false,
        CloseRequest.fromBuffer,
        (response) => response.writeToBuffer(),
      ),
    );
    $addMethod(
      ServiceMethod<ConfigInspectRequest, ConfigInspectResponse>(
        'ConfigInspect',
        (call, request) async => ConfigInspectResponse(publicKey: name),
        false,
        false,
        ConfigInspectRequest.fromBuffer,
        (response) => response.writeToBuffer(),
      ),
    );
  }

  final String name;
  int? keepTop;
  int settingsWrites = 0;
  Future<void> Function()? beforeSettingsReply;
  final parsed = <String>[];

  @override
  String get $name => 'hcore.Core';
}
