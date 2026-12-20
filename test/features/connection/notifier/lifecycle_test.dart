import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/core/router/dialog/dialog_notifier.dart';
import 'package:hiddify/features/connection/data/connection_data_providers.dart';
import 'package:hiddify/features/connection/data/connection_repository.dart';
import 'package:hiddify/features/connection/model/connection_failure.dart';
import 'package:hiddify/features/connection/model/connection_status.dart';
import 'package:hiddify/features/connection/notifier/connection_notifier.dart';
import 'package:hiddify/features/profile/data/profile_data_providers.dart';
import 'package:hiddify/features/profile/data/profile_parser.dart';
import 'package:hiddify/features/profile/data/profile_path_resolver.dart';
import 'package:hiddify/features/profile/data/profile_repository.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hiddify/features/profile/model/profile_failure.dart';
import 'package:hiddify/features/profile/notifier/active_profile_notifier.dart';
import 'package:hiddify/features/route_rules/notifier/rules_notifier.dart';
import 'package:hiddify/features/settings/data/config_option_data_providers.dart';
import 'package:hiddify/features/settings/data/config_option_repository.dart';
import 'package:hiddify/features/settings/notifier/config_option/config_option_notifier.dart';
import 'package:hiddify/hiddifycore/core_interface/core_interface.dart';
import 'package:hiddify/hiddifycore/generated/v2/config/route_rule.pb.dart';
import 'package:hiddify/hiddifycore/hiddify_core_service.dart';
import 'package:hiddify/singbox/model/singbox_config_enum.dart';
import 'package:hiddify/singbox/model/singbox_config_option.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:rxdart/rxdart.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a Stop while restoring a missing subscription never calls connect', () async {
    final work = Directory.systemTemp.createTempSync('luma-connect-');
    addTearDown(() => work.deleteSync(recursive: true));
    final paths = ProfilePathResolver(work);
    final connections = _Connections(const Disconnected());
    final profiles = _Profiles();
    final container = await _container(connections, paths: paths, profiles: profiles);
    final notifier = container.read(connectionNotifierProvider.notifier);
    await container.read(connectionNotifierProvider.future).timeout(const Duration(seconds: 3));

    final start = notifier.toggleConnection();
    await Future.any<void>([
      profiles.downloading.future,
      start.then((_) => throw StateError('Connect completed before restoring the fixture profile')),
    ]).timeout(const Duration(seconds: 3));
    expect(container.read(connectionNotifierProvider).value, const Connecting());
    await notifier.abortConnection();
    await paths.directory.create(recursive: true);
    await paths.file('fixture').writeAsString('{}');
    profiles.downloaded.complete(right(unit));
    await start;

    expect(connections.starts, 0);
    expect(connections.stops, 1);
    expect(container.read(connectionNotifierProvider).value, const Disconnected());
  });

  test('a Stop while reading connection options leaves the core configuration and snapshot alone', () async {
    final container = await _container(_Connections(const Disconnected()));
    final core = _OptionsCore();
    final repo = container.read(
      Provider((ref) {
        final dir = Directory.current;
        return _SlowOptionsRepository(
          ref: ref,
          directories: (baseDir: dir, workingDir: dir, tempDir: dir),
          singbox: HiddifyCoreService(ref, core: core),
          configOptionRepository: ref.read(configOptionRepositoryProvider),
          profilePathResolver: _ExistingPaths(),
        );
      }),
    );
    final profile = (await container.read(activeProfileProvider.future))!;
    var stopped = false;
    final connect = repo.connect(profile, false, isCancelled: () => stopped).run();
    await repo.readingOptions.future.timeout(const Duration(seconds: 3));
    stopped = true;
    expect((await repo.disconnect().run()).isRight(), isTrue);
    repo.readFinished.complete();

    expect((await connect).isRight(), isTrue);
    expect(core.optionsWrites, 0);
    expect(core.starts, 0);
    expect(repo.configOptionsSnapshot, isNull);
  });

  test('a failed Stop retains the connected state and allows a second Stop', () async {
    final connections = _Connections(const Connected())..failStop = true;
    final dialogs = _Dialogs();
    final container = await _container(connections, dialogs: dialogs);
    final notifier = container.read(connectionNotifierProvider.notifier);
    await container.read(connectionNotifierProvider.future).timeout(const Duration(seconds: 3));

    await notifier.abortConnection();
    expect(container.read(connectionNotifierProvider).value, const Connected());
    expect(dialogs.errors, 1);
    connections
      ..failStop = false
      ..sendStopEvent = false;
    await notifier.abortConnection();
    await container.pump();
    expect(connections.stops, 2);
    expect(container.read(connectionNotifierProvider).value, const Disconnected());
  });

  test('a rejected preparatory Stop leaves the next tap as Stop', () async {
    final work = Directory.systemTemp.createTempSync('luma-connect-');
    addTearDown(() => work.deleteSync(recursive: true));
    final paths = ProfilePathResolver(work);
    await paths.directory.create(recursive: true);
    await paths.file('fixture').writeAsString('{}');
    final connections = _Connections(const Disconnected())
      ..startFailure = ConnectionFailure.unexpected(PlatformException(code: 'STOP_CONNECTION'));
    final container = await _container(connections, paths: paths, profiles: _Profiles(), dialogs: _Dialogs());
    final notifier = container.read(connectionNotifierProvider.notifier);
    await container.read(connectionNotifierProvider.future).timeout(const Duration(seconds: 3));

    await notifier.toggleConnection();
    expect(container.read(connectionNotifierProvider).value, const Connecting());
    await notifier.toggleConnection();
    await container.pump();

    expect(connections.starts, 1);
    expect(connections.stops, 1);
    expect(container.read(connectionNotifierProvider).value, const Disconnected());
  });

  testWidgets('a failed Proxy to VPN change never restarts after a manual Stop', (tester) async {
    final connections = _Connections(const Connected())..failStop = true;
    final container = await _modeContainer(connections);
    final connection = container.read(connectionNotifierProvider.notifier);
    final mode = container.read(ConfigOptions.serviceMode.notifier);

    await mode.update(ServiceMode.tun);
    await tester.pump(Duration.zero);
    expect(connections.stops, 1);
    expect(connections.starts, 0);
    expect(container.read(ConfigOptions.serviceMode), ServiceMode.proxy);
    expect(container.read(connectionNotifierProvider).value, const Connected());

    await mode.update(ServiceMode.tun);
    await tester.pump(Duration.zero);
    expect(connections.stops, 2);
    expect(container.read(ConfigOptions.serviceMode), ServiceMode.proxy);

    connections.failStop = false;
    await connection.toggleConnection();
    await tester.pump(const Duration(seconds: 15));
    expect(connections.stops, 3);
    expect(connections.starts, 0);
    expect(container.read(connectionNotifierProvider).value, const Disconnected());
  });

  testWidgets('Proxy to VPN connects once after its own confirmed Stop', (tester) async {
    final connections = _Connections(const Connected())..startConnected = true;
    final container = await _modeContainer(connections);
    final mode = container.read(ConfigOptions.serviceMode.notifier);

    final stop = Completer<void>();
    connections.stopWait = stop.future;
    await mode.update(ServiceMode.tun);
    await tester.pump(Duration.zero);
    expect(connections.stops, 1);
    expect(connections.starts, 0);
    stop.complete();
    await tester.pump(Duration.zero);

    expect(connections.stops, 1);
    expect(connections.starts, 1);
    expect(container.read(ConfigOptions.serviceMode), ServiceMode.tun);
    expect(container.read(connectionNotifierProvider).value, const Connected());
  });

  testWidgets('a second mode choice during Stop starts the latest mode once', (tester) async {
    final connections = _Connections(const Connected())..startConnected = true;
    final container = await _modeContainer(connections);
    final mode = container.read(ConfigOptions.serviceMode.notifier);
    final stop = Completer<void>();
    connections.stopWait = stop.future;

    await mode.update(ServiceMode.tun);
    await tester.pump(Duration.zero);
    expect(container.read(connectionNotifierProvider).value, const Disconnecting());
    await mode.update(ServiceMode.proxy);
    await tester.pump(Duration.zero);
    expect(connections.stops, 1);
    expect(connections.starts, 0);

    stop.complete();
    await tester.pump(Duration.zero);

    expect(connections.stops, 1);
    expect(connections.starts, 1);
    expect(container.read(connectionNotifierProvider).value, const Connected());
    expect(container.read(appliedServiceModeProvider), ServiceMode.proxy);
  });

  testWidgets('an explicit Stop supersedes a pending mode restart', (tester) async {
    final connections = _Connections(const Connected())..startConnected = true;
    final container = await _modeContainer(connections);
    final stop = Completer<void>();
    connections.stopWait = stop.future;

    await container.read(ConfigOptions.serviceMode.notifier).update(ServiceMode.tun);
    await tester.pump(Duration.zero);
    expect(connections.stops, 1);

    connections.status.add(const Connected());
    await tester.pump(Duration.zero);
    connections.stopWait = null;
    await container.read(connectionNotifierProvider.notifier).abortConnection();
    await tester.pump(Duration.zero);
    expect(connections.stops, 2);
    expect(container.read(connectionNotifierProvider).value, const Disconnected());

    stop.complete();
    await tester.pump(Duration.zero);
    expect(connections.starts, 0);
    expect(container.read(connectionNotifierProvider).value, const Disconnected());
  });

  testWidgets('a failed mode change keeps the VPN preference if Kill Switch requires it', (tester) async {
    final connections = _Connections(const Connected())..failStop = true;
    final container = await _modeContainer(connections);
    final stop = Completer<void>();
    connections.stopWait = stop.future;

    await container.read(ConfigOptions.serviceMode.notifier).update(ServiceMode.tun);
    await tester.pump(Duration.zero);
    await container.read(ConfigOptions.killSwitch.notifier).update(true);
    stop.complete();
    await tester.pump(Duration.zero);

    expect(connections.stops, 1);
    expect(connections.starts, 0);
    expect(container.read(ConfigOptions.serviceMode), ServiceMode.tun);
    expect(container.read(ConfigOptions.killSwitch), isTrue);
    expect(connections.configOptionsSnapshot?.enableTun, isFalse);
    expect(container.read(appliedServiceModeProvider), ServiceMode.proxy);
    expect(container.read(connectionNotifierProvider).value, const Connected());
  });
}

Future<ProviderContainer> _modeContainer(_Connections connections) async {
  final container = await _container(
    connections,
    paths: _ExistingPaths(),
    profiles: _Profiles(),
    dialogs: _Dialogs(),
    initialMode: 'proxy',
  );
  connections.readOptions = () => container.read(ConfigOptions.singboxConfigOptions);
  connections.configOptionsSnapshot = connections.readOptions!();
  await container.read(connectionNotifierProvider.future);
  expect(container.read(serviceRunningProvider), isTrue);
  expect(container.read(ConfigOptions.serviceMode), ServiceMode.proxy);
  expect(connections.configOptionsSnapshot?.enableTun, isFalse);
  final listener = container.listen(configOptionNotifierProvider, (_, _) {});
  addTearDown(listener.close);
  await container.read(configOptionNotifierProvider.future);
  return container;
}

Future<ProviderContainer> _container(
  _Connections connections, {
  ProfilePathResolver? paths,
  _Profiles? profiles,
  _Dialogs? dialogs,
  String initialMode = 'vpn',
}) async {
  SharedPreferences.setMockInitialValues({'haptic_feedback': false, 'service-mode': initialMode});
  final container = ProviderContainer(
    overrides: [
      connectionRepositoryProvider.overrideWithValue(connections),
      activeProfileProvider.overrideWith(_Active.new),
      translationsProvider.overrideWith((ref) => AppLocale.en.buildSync()),
      rulesNotifierProvider.overrideWith(_NoRules.new),
      if (paths != null) profilePathResolverProvider.overrideWithValue(paths),
      if (profiles != null) profileRepositoryProvider.overrideWith((ref) => profiles),
      if (dialogs != null) dialogNotifierProvider.overrideWith(() => dialogs),
    ],
  );
  addTearDown(connections.status.close);
  addTearDown(container.dispose);
  await container.read(sharedPreferencesProvider.future).timeout(const Duration(seconds: 3));
  final listening = container.listen(connectionNotifierProvider, (_, _) {});
  addTearDown(listening.close);
  return container;
}

class _Active extends ActiveProfile {
  @override
  Stream<ProfileEntity?> build() => Stream.value(
    ProfileEntity.remote(
      id: 'fixture',
      name: 'fixture',
      active: true,
      url: 'https://example.invalid/fixture',
      lastUpdate: DateTime.utc(2020),
    ),
  );
}

class _Connections extends Fake implements ConnectionRepository {
  _Connections(ConnectionStatus initial) : status = BehaviorSubject.seeded(initial);
  final BehaviorSubject<ConnectionStatus> status;
  bool failStop = false;
  bool sendStopEvent = true;
  bool startConnected = false;
  SingboxConfigOption Function()? readOptions;
  Future<void>? stopWait;
  ConnectionFailure? startFailure;
  int starts = 0;
  int stops = 0;

  @override
  SingboxConfigOption? configOptionsSnapshot;

  @override
  Stream<ConnectionStatus> watchConnectionStatus() => status.stream;

  @override
  TaskEither<ConnectionFailure, Unit> connect(
    ProfileEntity activeProfile,
    bool disableMemoryLimit, {
    bool Function()? isCancelled,
  }) => TaskEither(() async {
    starts++;
    if (startFailure case final failure?) return left(failure);
    if (startConnected) {
      configOptionsSnapshot = readOptions?.call();
      status.add(const Connected());
    }
    return right(unit);
  });

  @override
  TaskEither<ConnectionFailure, Unit> disconnect() => TaskEither(() async {
    stops++;
    await stopWait;
    if (failStop) return left(const ConnectionFailure.unexpected('stop failed'));
    if (sendStopEvent) status.add(const Disconnected());
    return right(unit);
  });
}

class _ExistingPaths extends ProfilePathResolver {
  _ExistingPaths() : super(Directory.current);

  @override
  File file(String fileName) => _ExistingFile();
}

class _ExistingFile extends Fake implements File {
  @override
  Future<bool> exists() async => true;
}

class _NoRules extends RulesNotifier {
  @override
  List<Rule> build() => [];
}

class _SlowOptionsRepository extends ConnectionRepositoryImpl {
  _SlowOptionsRepository({
    required super.ref,
    required super.directories,
    required super.singbox,
    required super.configOptionRepository,
    required super.profilePathResolver,
  });

  final Completer<void> readingOptions = Completer<void>();
  final Completer<void> readFinished = Completer<void>();

  @override
  TaskEither<ConnectionFailure, Unit> setup() => TaskEither.of(unit);

  @override
  Future<SingboxConfigOption> withChainProfileContent(SingboxConfigOption options) async {
    readingOptions.complete();
    await readFinished.future;
    return options;
  }
}

class _OptionsCore extends CoreInterface {
  int optionsWrites = 0;
  int starts = 0;

  @override
  bool get managesLifecycle => true;

  @override
  Future<void> setOptions(SingboxConfigOption options) async {
    optionsWrites++;
  }

  @override
  Future<bool> stop() async => true;

  @override
  Future<void> startManaged(String path, String name, bool disableMemoryLimit) {
    starts++;
    return Future<void>.error(StateError('Unexpected start'));
  }
}

class _Profiles extends Fake implements ProfileRepository {
  final downloading = Completer<void>();
  final downloaded = Completer<Either<ProfileFailure, Unit>>();

  @override
  TaskEither<ProfileFailure, Unit> upsertRemote(
    String url, {
    String? replaces,
    UserOverride? userOverride,
    CancelToken? cancelToken,
    bool activate = false,
    String? profileId,
    DuplicateProfileCallback? onDuplicate,
    DownloadRetryCallback? onRetry,
  }) => TaskEither(() {
    downloading.complete();
    return downloaded.future;
  });
}

class _Dialogs extends DialogNotifier {
  int errors = 0;

  @override
  Future<void> showCustomAlertFromErr(({String type, String? message}) err) async {
    errors++;
  }
}
