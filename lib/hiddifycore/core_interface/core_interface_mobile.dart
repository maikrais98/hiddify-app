import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:grpc/grpc.dart';
import 'package:hiddify/core/model/directories.dart';
import 'package:hiddify/core/utils/laststeam.dart';
import 'package:hiddify/hiddifycore/core_interface/core_interface.dart';
import 'package:hiddify/hiddifycore/core_interface/core_ports.dart';
import 'package:hiddify/hiddifycore/core_interface/grpc_client_identity.dart';
import 'package:hiddify/hiddifycore/core_interface/mtls_channel_cred.dart';
import 'package:hiddify/hiddifycore/generated/v2/hcore/hcore_service.pbgrpc.dart';
import 'package:hiddify/hiddifycore/generated/v2/hello/hello.pb.dart';
import 'package:hiddify/hiddifycore/generated/v2/hello/hello_service.pbgrpc.dart';
import 'package:hiddify/singbox/model/core_status.dart';

import 'package:hiddify/utils/utils.dart';
import 'package:rxdart/rxdart.dart';
import 'package:uuid/uuid.dart';

class CoreInterfaceMobile extends CoreInterface with InfraLogger {
  // iOS: VPNManager.applyKillSwitch sets includeAllNetworks on the VPN profile. Android keeps a
  // blocking VPN of its own (bg/KillSwitch.kt), which is no system kill switch.
  @override
  bool get killSwitchBySystem => Platform.isIOS;

  @override
  Future<void> killSwitchChanged({required bool on, required bool allowLan}) async {
    if (!Platform.isIOS) return;
    await methodChannel.invokeMethod<void>('set_kill_switch', {'on': on, 'allowLan': allowLan});
  }

  @override
  bool get coreSharesProcess => Platform.isAndroid;

  static final _crashes = StreamController<void>.broadcast();

  /// The core writes down a start or stop that does not end as a crash report (hcore hang.go): one
  /// that took too long here is when to look for it, so the user is offered to send it at once.
  @override
  Stream<void> get coreCrashes => _crashes.stream;

  /// After the core's own limits: a stop leaves a start behind 5 s after asking it to give up, and
  /// reports a start that runs 15 s.
  static const _hangCheckAfter = Duration(seconds: 8);

  /// A stop that took this long left a hung start behind (the core gives it 5 s): its report is
  /// written by then.
  static const _leftBehindAfter = Duration(seconds: 4);

  /// After the core reports a start that runs 15 s. The platform service says Started as soon as
  /// it is up, before the core's start ends, so the wait for its status does not tell a hung start.
  static const _startHangCheckAfter = Duration(seconds: 20);
  Timer? _startHangCheck;

  void _checkForHang() => _crashes.add(null);

  static const channelPrefix = "com.hiddify.app";
  static const methodChannel = MethodChannel("$channelPrefix/method");
  static const statusChannel = EventChannel("$channelPrefix/service.status", JSONMethodCodec());
  static const alertsChannel = EventChannel("$channelPrefix/service.alerts", JSONMethodCodec());

  /// Made once and kept in the app's private folder, then reused by every launch and by the
  /// platform service (see GrpcClientIdentity).
  late GrpcClientIdentity _identity;

  /// Where the two cores listen: their usual ports, or free ones when another program holds those
  /// (see [CorePorts]). Loaded by [setup].
  MobileCorePorts? _ports;
  int get portFront => _ports?.front ?? MobileCorePorts.defaultFront;
  int get portBack => _ports?.back ?? MobileCorePorts.defaultBack;

  bool _isBgClientAvailable = false;
  bool _debug = false;
  bool _useMtls = false;
  ChannelCredentials _credentials = const ChannelCredentials.insecure();

  late LastStream<CoreStatus> _status;
  StreamSubscription<CoreStatus>? _nativeStatusSubscription;
  final _managedStatus = Platform.isIOS
      ? BehaviorSubject<CoreStatus>()
      : BehaviorSubject<CoreStatus>.seeded(const CoreStatus.stopped());
  bool _usesVpnStatusRead = Platform.isIOS;
  String? _pendingVpnStatusRead;
  String? _confirmedVpnStatusRead;
  CoreStatus? _statusDuringVpnRead;
  ClientChannel? _fgChannel;
  ClientChannel? _bgChannel;

  bool _isMtlsMode(int mode) => mode == 1 || mode == 2;

  @override
  // Platform VPN/service status is the source of truth on mobile (survives app relaunch).
  Stream<CoreStatus>? get managedStatus => _managedStatus.stream;

  @override
  bool get hasConfirmedVpnStatus =>
      (!_usesVpnStatusRead || _confirmedVpnStatusRead != null) &&
      _managedStatus.valueOrNull is! CoreVpnStatusUnavailable;

  @override
  Future<void> dispose() async {
    final subscription = _nativeStatusSubscription;
    if (subscription == null) return;
    _nativeStatusSubscription = null;
    await subscription.cancel();
    await _status.close();
  }

  @override
  Future<String> setup(Directories directories, bool debug, int mode) async {
    final readId = Platform.isIOS ? _beginVpnStatusRead() : null;
    _debug = debug;
    _useMtls = _isMtlsMode(mode);
    // The identity is kept in the private base folder only while the core runs with mTLS: the
    // core and the platform service take its presence as the switch, and trust it by reading the
    // file, so nothing is passed over the method channel.
    final identityDirectory = Directory('${directories.baseDir.path}/grpc');
    if (_useMtls) {
      _identity = await GrpcClientIdentity.loadOrCreate(identityDirectory);
    } else if (await identityDirectory.exists()) {
      await identityDirectory.delete(recursive: true);
    }

    _listenToNativeStatus();

    final ports = _ports ??= await MobileCorePorts.load(directories.baseDir);
    // An open port is this app's core only when this process set it up there: the core outlives
    // the Flutter engine (resume, an Android activity made again), but not the process. Open in a
    // new process, another program holds it, and its core would be taken for this app's.
    var frontUp = await isPortOpen('127.0.0.1', ports.front);
    if (frontUp && !ports.frontIsOurs) {
      ports.front = await CorePorts.pick(MobileCorePorts.defaultFront);
      frontUp = false;
    }

    // Start the core first — the server certificate only exists after setup.
    if (!frontUp) {
      final dynamic setupResult;
      try {
        setupResult = await methodChannel.invokeMethod<dynamic>('setup', {
          'baseDir': directories.baseDir.path,
          'workingDir': directories.workingDir.path,
          'tempDir': directories.tempDir.path,
          'grpcPort': portFront,
          'mode': mode,
          'debug': debug,
          if (readId != null) 'vpnStatusReadID': readId,
        });
      } on PlatformException catch (e) {
        // the native setup answers a failure (the core could not be set up) with an error
        return 'core setup failed: ${e.message}';
      }
      _applyNativeStatusPayload(setupResult, readId);
      if (!await waitUntilPort(portFront, true, null)) {
        return 'failed to start foreground gRPC';
      }
      ports.frontPid = pid;
      await ports.save();
    } else if (Platform.isIOS) {
      // Fg core already up (e.g. resume); still reload NE status so a live tunnel is mirrored.
      await refreshVpnStatus();
    }

    try {
      _credentials = await _buildCredentials();
    } catch (e, st) {
      loggy.error('mTLS credentials failed', e, st);
      return 'mTLS setup failed: $e';
    }

    // Probe that the channel works before replacing clients.
    final helloChannel = ClientChannel(
      '127.0.0.1',
      port: portFront,
      options: ChannelOptions(credentials: _credentials),
    );
    try {
      final helloClient = HelloClient(helloChannel);
      final res = await helloClient.sayHello(HelloRequest(name: 'test'));
      loggy.info(res.toString());
    } catch (e, st) {
      loggy.error('gRPC hello failed', e, st);
      await helloChannel.shutdown();
      return 'gRPC hello failed: $e';
    } finally {
      unawaited(helloChannel.shutdown());
    }

    // setup runs again every time the app is resumed. The channels it replaces
    // used to stay open until their idle timeout, so each resume left one more
    // connection to the VPN extension, which has a tight memory cap on iOS.
    final previousChannels = [_fgChannel, _bgChannel];
    _fgChannel = ClientChannel(
      '127.0.0.1',
      port: portFront,
      options: ChannelOptions(credentials: _credentials),
    );
    _bgChannel = ClientChannel(
      '127.0.0.1',
      port: portBack,
      options: ChannelOptions(credentials: _credentials),
    );
    fgClient = CoreClient(_fgChannel!);
    bgClient = CoreClient(_bgChannel!);
    for (final channel in previousChannels) {
      unawaited(channel?.shutdown());
    }

    // Tunnel can outlive the Flutter process; treat a live bg port as available.
    if (await isPortOpen('127.0.0.1', portBack)) {
      _isBgClientAvailable = true;
    }
    return '';
  }

  void _listenToNativeStatus() {
    // Keep the stream across resume so pending start status listeners stay attached.
    if (_nativeStatusSubscription != null) return;
    final status = statusChannel.receiveBroadcastStream().expand(_nativeStatusEvents);
    // An alert is encoded as Stopped, but cannot resolve an unknown native status.
    final alerts = alertsChannel.receiveBroadcastStream().where((_) => hasConfirmedVpnStatus).map(CoreStatus.fromEvent);
    final merged = Rx.merge([status, alerts]).share();
    _status = LastStream(merged);
    _nativeStatusSubscription = merged.listen(_managedStatus.add);
  }

  Iterable<CoreStatus> _nativeStatusEvents(dynamic event) sync* {
    if (!_usesVpnStatusRead) {
      yield CoreStatus.fromEvent(event);
      return;
    }
    final readId = (event as Map?)?['vpnStatusReadID'];
    if (readId == null) return;
    if (readId == _pendingVpnStatusRead) {
      _statusDuringVpnRead = CoreStatus.fromEvent(event);
    } else if (readId == _confirmedVpnStatusRead) {
      yield CoreStatus.fromEvent(event);
    }
  }

  String _beginVpnStatusRead() {
    _usesVpnStatusRead = true;
    _confirmedVpnStatusRead = null;
    _statusDuringVpnRead = null;
    final readId = const Uuid().v4();
    _pendingVpnStatusRead = readId;
    return readId;
  }

  void _applyNativeStatusPayload(dynamic payload, String? readId) {
    if (readId != null && readId != _pendingVpnStatusRead) return;
    if (payload is! Map) return;
    try {
      final data = Map<String, dynamic>.from(payload);
      var status = CoreStatus.fromEvent(data);
      if (readId != null) {
        // Only events from this successful read can be newer than its snapshot.
        if (data['vpnStatusReadID'] == readId) {
          _confirmedVpnStatusRead = readId;
          status = _statusDuringVpnRead ?? status;
        }
        _pendingVpnStatusRead = null;
        _statusDuringVpnRead = null;
      }
      _managedStatus.add(status);
    } catch (e) {
      loggy.warning('native status payload: $e');
    }
  }

  @override
  Future<void> refreshVpnStatus() async {
    final readId = _beginVpnStatusRead();
    _listenToNativeStatus();
    try {
      final result = await methodChannel.invokeMethod<dynamic>('setup_vpn', {'vpnStatusReadID': readId});
      _applyNativeStatusPayload(result, readId);
    } on PlatformException catch (error) {
      _applyNativeStatusPayload({'status': 'VpnStatusUnavailable', 'message': error.message ?? error.code}, readId);
    }
  }

  Future<ChannelCredentials> _buildCredentials() async {
    if (!_useMtls) {
      return const ChannelCredentials.insecure();
    }

    final serverCert = await methodChannel.invokeMethod<Uint8List>('get_grpc_server_public_key');
    if (serverCert == null || serverCert.isEmpty) {
      throw StateError('empty gRPC server certificate');
    }

    final mtls = MTLSChannelCredentials.fromPem(
      serverCertificatePem: serverCert,
      clientCertificatePem: _identity.certificatePem,
      clientPrivateKeyPem: _identity.privateKeyPem,
    );
    // nothing is passed to the platform: the core and the platform service read the same identity
    // from the private storage
    return mtls;
  }

  @override
  Future<CoreStatus> setupBackground(String path, String name, {bool Function()? isCancelled}) async {
    bool cancelled() => isCancelled?.call() ?? false;
    if (cancelled()) return const CoreStatus.stopped();
    try {
      final stopped = await stop();
      if (cancelled()) return const CoreStatus.stopped();
      if (!stopped) throw PlatformException(code: 'STOP_CONNECTION', message: 'Previous VPN stop was not confirmed');
      await _freeBackgroundPort();
      if (cancelled()) return const CoreStatus.stopped();
      _status.clean();
      await methodChannel.invokeMethod('start', {
        'path': path,
        'name': name,
        'grpcPort': portBack,
        'startBg': true,
        'debug': _debug,
      });
    } on PlatformException catch (error) {
      if (!Platform.isIOS || error.code != 'SETUP_CONNECTION') rethrow;
      return CoreStatus.stopped(alert: CoreAlert.startService, message: error.message);
    }
    if (cancelled()) return const CoreStatus.stopped();
    _startHangCheck?.cancel();
    _startHangCheck = Timer(_startHangCheckAfter, _checkForHang);

    _isBgClientAvailable = true;
    loggy.info('Waiting for starting core');
    final waitingSince = DateTime.now();
    // The reply to "start" only means the service was asked to start; whether it did arrives
    // later on the status stream. Wait for the first status that settles it: up, or stopped
    // with a reason. On timeout the port check below decides.
    try {
      final res = await _status.get(
        timeout: const Duration(seconds: 20),
        where: (status) => switch (status) {
          // the platform service is up: the core's own status takes over from here
          CoreStarted() || CoreWaiting() || CoreNoAvailableProxies() || CoreHotReloading() => true,
          CoreStopped(:final alert) => alert != null,
          _ => false,
        },
      );
      if (res is CoreStopped) return res;
    } on TimeoutException {
      loggy.warning('no start status from the service in 20 s');
    }
    loggy.info('Waiting for starting core finished after ${DateTime.now().difference(waitingSince).inMilliseconds}ms');

    if (cancelled()) return const CoreStatus.stopped();
    final portReady = await waitUntilPort(portBack, true, null);
    if (cancelled()) return const CoreStatus.stopped();
    if (!portReady) {
      await stopMethodChannel();
      return const CoreStatus.stopped(alert: CoreAlert.startService, message: 'starting background core...');
    }

    return const CoreStarted();
  }

  /// Moves the VPN's core to a free port when another program holds its port. This app's own core,
  /// still closing after the stop just before, answers with this app's certificate and keeps the
  /// port: on Android it runs in this process and is set up again where it listens. The new port is
  /// saved before the start, so the platform service, a start by the system (Android's tile, iOS
  /// On-Demand) and the next launch find it.
  Future<void> _freeBackgroundPort() async {
    final ports = _ports;
    if (ports == null || !await isPortOpen('127.0.0.1', ports.back)) return;
    if (await _answersAsOwnCore(ports.back)) return;
    ports.back = await CorePorts.pick(MobileCorePorts.defaultBack);
    await ports.save();
    final previous = _bgChannel;
    _bgChannel = ClientChannel(
      '127.0.0.1',
      port: ports.back,
      options: ChannelOptions(credentials: _credentials),
    );
    bgClient = CoreClient(_bgChannel!);
    unawaited(previous?.shutdown());
  }

  /// Whether the server on [port] accepts this app's credentials: with mTLS, only a core of this
  /// app does. Without mTLS any hiddify-core answers, so no server counts as this app's.
  Future<bool> _answersAsOwnCore(int port) async {
    if (!_useMtls) return false;
    final channel = ClientChannel(
      '127.0.0.1',
      port: port,
      options: ChannelOptions(credentials: _credentials),
    );
    try {
      await HelloClient(channel).sayHello(HelloRequest(name: 'test')).timeout(const Duration(seconds: 3));
      return true;
    } catch (_) {
      return false;
    } finally {
      unawaited(channel.shutdown());
    }
  }

  @override
  Future<bool> stop() async {
    // Always ask the platform to stop: on iOS the tunnel can be up while the
    // extension gRPC port is unreachable (new app process / mTLS key), and
    // skipping disconnect left the VPN stuck in Settings.
    // MethodChannel stop already waits until the VPN service reports Stopped
    // (after Mobile.close), so only briefly poll the gRPC port.
    // A stop that waits long is held by a start that hung: its report is ready by then.
    _startHangCheck?.cancel();
    final began = DateTime.now();
    final slow = Timer(_hangCheckAfter, _checkForHang);
    try {
      await stopMethodChannel();
      if (!await isPortOpen('127.0.0.1', portBack)) {
        _isBgClientAvailable = false;
        return true;
      }
      // another program holds the port (with mTLS only this app's core answers): nothing to wait
      // for, the start moves the core off it
      if (_useMtls && !await _answersAsOwnCore(portBack)) {
        _isBgClientAvailable = false;
        return true;
      }
      if (!await waitUntilPort(portBack, false, null)) {
        loggy.warning('background port $portBack still open after stop');
        _checkForHang();
        return false;
      }

      _isBgClientAvailable = false;
      return true;
    } finally {
      if (slow.isActive) {
        slow.cancel();
        if (DateTime.now().difference(began) >= _leftBehindAfter) _checkForHang();
      }
    }
  }

  Future stopMethodChannel() async {
    await methodChannel.invokeMethod('stop');
  }

  @override
  Future<bool> isBgClientAvailable() async {
    return _isBgClientAvailable;
  }

  @override
  bool get hasVpnProfile => true;

  @override
  Future<bool> resetTunnel() async {
    await methodChannel.invokeMethod('reset');
    return true;
  }

  @override
  Future<bool> isActiveFg() async {
    return await isPortOpen('127.0.0.1', portFront);
  }

  @override
  Future<bool> isActiveBg() async {
    return await isPortOpen('127.0.0.1', portBack);
  }
}

Future<bool> waitUntilPort(
  int portNumber,
  bool isOpen,
  Future Function()? callFunctionAfterEachFail, {
  int maxTry = 10,
}) async {
  for (var i = 0; i < maxTry; i++) {
    if (await isPortOpen('127.0.0.1', portNumber) == isOpen) {
      return true;
    }
    if (callFunctionAfterEachFail != null) {
      await callFunctionAfterEachFail();
    }

    await Future.delayed(const Duration(milliseconds: 200));
  }
  return false;
}

Future<bool> isPortOpen(String host, int port, {Duration timeout = const Duration(milliseconds: 300)}) async {
  try {
    final socket = await Socket.connect(host, port, timeout: timeout);
    await socket.close();
    return true;
  } on SocketException catch (_) {
    return false;
  } catch (_) {
    return false;
  }
}
