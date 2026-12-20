import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/core/router/dialog/widgets/proxy_info_dialog.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hiddify/features/profile/model/profile_protection.dart';
import 'package:hiddify/features/profile/notifier/active_profile_notifier.dart';
import 'package:hiddify/features/proxy/active/active_proxy_notifier.dart';
import 'package:hiddify/features/proxy/keep_top/keep_top.dart';
import 'package:hiddify/features/proxy/overview/proxies_overview_notifier.dart';
import 'package:hiddify/hiddifycore/generated/v2/hcore/hcore.pb.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoProxies extends ProxiesOverviewNotifier {
  @override
  Stream<OutboundGroup?> build() => Stream.value(null);
}

class _Measures extends _NoProxies {
  final requests = <(String, String)>[];

  @override
  Future<void> urlTest(String groupTag) async => requests.add(('ping', groupTag));

  @override
  Future<void> uploadTest(String tag) async => requests.add(('upload', tag));

  @override
  Future<void> downloadTest(String tag) async => requests.add(('download', tag));

  void report(OutboundInfo proxy) => state = AsyncData(OutboundGroup(items: [proxy]));
}

// no profile: the dialog reads the active one for keep top, which would open the database
class _NoProfile extends ActiveProfile {
  @override
  Stream<ProfileEntity?> build() => Stream.value(null);
}

class _ActiveProfile extends ActiveProfile {
  _ActiveProfile(this.profile);

  final ProfileEntity profile;

  @override
  Stream<ProfileEntity?> build() => Stream.value(profile);
}

class _PinNotifier extends KeepTopNotifier {
  final requests = <(String, bool)>[];

  @override
  Future<void> setPinned(ProfileEntity profile, String tag, {required bool keep}) async {
    requests.add((tag, keep));
  }
}

class _NoMainOutbounds extends MainOutboundsNotifier {
  @override
  Stream<OutboundGroupList> build() => const Stream.empty();
}

/// The core's list with [hop] as the chain hop.
class _WithHop extends MainOutboundsNotifier {
  _WithHop(this.hop);
  final OutboundInfo hop;

  @override
  Stream<OutboundGroupList> build() => Stream.value(OutboundGroupList(chainHop: hop));
}

final _psiphonHop = OutboundInfo(tag: 'psiphon-hop', tagDisplay: 'Psiphon', type: 'Psiphon', urlTestDelay: 300);

void main() {
  Future<Translations> show(
    WidgetTester tester,
    OutboundInfo proxy, {
    OutboundInfo? hop,
    Map<String, Object> prefs = const {},
    ProfileEntity? profile,
    _PinNotifier? pins,
    _Measures? measures,
    double scale = 1,
  }) async {
    SharedPreferences.setMockInitialValues(prefs);
    final container = ProviderContainer(
      overrides: [
        translationsProvider.overrideWith((ref) => AppLocale.en.build()),
        proxiesOverviewNotifierProvider.overrideWith(measures == null ? _NoProxies.new : () => measures),
        mainOutboundsNotifierProvider.overrideWith(hop == null ? _NoMainOutbounds.new : () => _WithHop(hop)),
        activeProfileProvider.overrideWith(profile == null ? _NoProfile.new : () => _ActiveProfile(profile)),
        if (profile != null) profileLockProvider(profile).overrideWith((_) => ProfileLock.open),
        if (pins != null) keepTopNotifierProvider.overrideWith(() => pins),
      ],
    );
    addTearDown(container.dispose);
    await container.read(sharedPreferencesProvider.future);
    final t = await container.read(translationsProvider.future);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: profile == null
              ? Scaffold(
                  body: SingleChildScrollView(child: ProxyInfoDialog(outboundInfo: proxy)),
                )
              : Builder(
                  builder: (context) => Scaffold(
                    body: TextButton(
                      onPressed: () => showDialog<void>(
                        context: context,
                        builder: (_) => ProxyInfoDialog(outboundInfo: proxy),
                      ),
                      child: const Text('Open test proxy'),
                    ),
                  ),
                ),
        ),
      ),
    );
    await tester.pump();
    if (profile != null) {
      await tester.tap(find.text('Open test proxy'));
      await tester.pumpAndSettle();
    }
    return t;
  }

  testWidgets('a failed proxy says why', (tester) async {
    const reason = 'connect MASQUE tunnel: CONNECT-IP: 403 Forbidden';
    final t = await show(
      tester,
      OutboundInfo(tag: 'WARP-MASQUE', tagDisplay: 'WARP-MASQUE', status: Status.FAILED, error: reason),
    );
    expect(find.text(t.dialogs.proxyInfo.error), findsOneWidget);
    expect(find.text(reason), findsOneWidget);
    expect(find.text(t.dialogs.proxyInfo.realityRejected), findsNothing);
  });

  // #2729: the core's words for a REALITY server that did not accept the client read as a
  // certificate problem; a translated line says what to do
  testWidgets('a rejected REALITY proxy says to get the link again', (tester) async {
    const reason =
        'open connection to 192.0.2.1:443 using outbound/vless[proxy]: reality: the server did not accept this '
        'client and answered as its camouflage site: check the public key, short id and server name of the link, '
        'and the device clock: x509: certificate is valid for other.example.net, not www.example.com';
    final t = await show(tester, OutboundInfo(tag: 'proxy', tagDisplay: 'proxy', status: Status.FAILED, error: reason));
    expect(find.text(t.dialogs.proxyInfo.realityRejected), findsOneWidget);
    expect(find.text(reason), findsOneWidget, reason: "the core's own words stay");
  });

  testWidgets('a proxy that works has no failure box', (tester) async {
    final t = await show(tester, OutboundInfo(tag: 'proxy', tagDisplay: 'proxy', urlTestDelay: 120));
    expect(find.text(t.dialogs.proxyInfo.error), findsNothing);
  });

  testWidgets('ping, upload and download use independent actions and show the next measurements', (tester) async {
    final measures = _Measures();
    final proxy = OutboundInfo(tag: 'fixture-proxy', type: 'socks', status: Status.READY);
    final t = await show(tester, proxy, measures: measures);
    final info = t.dialogs.proxyInfo;

    await tester.tap(find.text(info.ping));
    await tester.tap(find.text(info.upload));
    await tester.tap(find.text(info.download));
    expect(measures.requests, [('ping', proxy.tag), ('upload', proxy.tag), ('download', proxy.tag)]);

    measures.report(
      OutboundInfo(tag: proxy.tag, urlTestDelay: 123, uploadSpeed: Int64(-1), downloadSpeed: Int64(4000000)),
    );
    await tester.pumpAndSettle();
    expect(find.text('123 ms', findRichText: true), findsOneWidget);
    expect(find.textContaining('Mbps', findRichText: true), findsOneWidget);
    expect(find.byKey(const ValueKey('failed')), findsOneWidget);

    await tester.tap(find.text(info.upload));
    expect(measures.requests.last, ('upload', proxy.tag));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the Psiphon unblocker hop offers to change its country', (tester) async {
    final t = await show(
      tester,
      _psiphonHop,
      hop: _psiphonHop,
      prefs: {'chain-status': 'unblocker', 'unblocker-mode': 'psiphon'},
    );
    expect(find.text(t.dialogs.proxyInfo.changeCountry), findsOneWidget);
  });

  testWidgets('the Psiphon extra security hop offers to change its country', (tester) async {
    final t = await show(
      tester,
      _psiphonHop,
      hop: _psiphonHop,
      prefs: {'chain-status': 'extraSecurity', 'extra-security-mode': 'psiphon'},
    );
    expect(find.text(t.dialogs.proxyInfo.changeCountry), findsOneWidget);
  });

  testWidgets('a WARP hop does not offer a country', (tester) async {
    final t = await show(
      tester,
      _psiphonHop,
      hop: _psiphonHop,
      prefs: {'chain-status': 'unblocker', 'unblocker-mode': 'warp'},
    );
    expect(find.text(t.dialogs.proxyInfo.changeCountry), findsNothing);
  });

  testWidgets('a proxy that is not the hop does not offer a country', (tester) async {
    final t = await show(
      tester,
      OutboundInfo(tag: 'proxy', tagDisplay: 'proxy'),
      hop: _psiphonHop,
      prefs: {'chain-status': 'unblocker', 'unblocker-mode': 'psiphon'},
    );
    expect(find.text(t.dialogs.proxyInfo.changeCountry), findsNothing);
  });

  // #2855: four labelled buttons did not fit a phone, and the dialog stacked them in a column
  testWidgets('on a phone the proxy\'s actions and Close share one row', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final t = await show(tester, OutboundInfo(tag: 'proxy', tagDisplay: 'proxy', type: 'VLESS', urlTestDelay: 120));
    final close = tester.getCenter(find.text(t.common.close)).dy;
    for (final icon in const [Icons.fact_check_outlined, Icons.edit_rounded, Icons.ios_share_rounded]) {
      expect(find.byIcon(icon), findsOneWidget);
      expect(tester.getCenter(find.byIcon(icon)).dy, moreOrLessEquals(close, epsilon: 1), reason: '$icon');
    }
  });

  for (final (width, scale) in [(390.0, 1.0), (320.0, 2.0)]) {
    testWidgets('pinning clears the fixed dialog actions at ${width.toInt()} and ${scale * 100}%', (tester) async {
      tester.view.physicalSize = Size(width, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final pins = _PinNotifier();
      final t = await show(
        tester,
        OutboundInfo(
          tag: 'test',
          tagDisplay: 'test',
          type: 'VLESS',
          host: 'example.test',
          port: 443,
          urlTestDelay: 104,
        ),
        profile: ProfileEntity.local(
          id: 'test',
          active: true,
          name: 'Test',
          lastUpdate: DateTime(2026),
          userOverride: const UserOverride(keepTop: 5),
        ),
        scale: scale,
        pins: pins,
      );

      final pin = find.byType(SwitchListTile);
      if (scale > 1) {
        await tester.ensureVisible(pin);
        await tester.pumpAndSettle();
      }
      final close = find.widgetWithText(TextButton, t.common.close);
      expect(tester.getRect(close).top - tester.getRect(pin).bottom, greaterThanOrEqualTo(8));
      await tester.tap(pin);
      await tester.pumpAndSettle();
      expect(pins.requests, [('test', true)]);
      expect(tester.takeException(), isNull);
    });
  }
}
