import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/localization/fallback_localizations.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/core/widget/adaptive_menu.dart';
import 'package:hiddify/features/connection/model/connection_status.dart';
import 'package:hiddify/features/connection/notifier/connection_notifier.dart';
import 'package:hiddify/features/profile/data/profile_parser.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hiddify/features/profile/notifier/active_profile_notifier.dart';
import 'package:hiddify/features/proxy/keep_top/keep_tags_dialog.dart';
import 'package:hiddify/features/proxy/keep_top/keep_top.dart';
import 'package:hiddify/features/proxy/keep_top/keep_top_widgets.dart';
import 'package:hiddify/features/proxy/model/proxy_entity.dart';
import 'package:hiddify/features/proxy/overview/proxies_overview_notifier.dart';
import 'package:hiddify/features/proxy/widget/upload_speed.dart';
import 'package:hiddify/hiddifycore/generated/google/protobuf/timestamp.pb.dart';
import 'package:hiddify/hiddifycore/generated/v2/hcore/hcore.pb.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _override({Map<String, dynamic>? headers, UserOverride? userOverride}) =>
    jsonDecode(ProfileParser.profileOverride(populatedHeaders: headers, userOverride: userOverride))
        as Map<String, dynamic>;

ProfileEntity _profile({String? header, int? keepTop, UserOverride? userOverride}) => ProfileEntity.local(
  id: 'id',
  active: true,
  name: 'name',
  lastUpdate: DateTime(2026),
  populatedHeaders: header == null ? null : {'keep-top': header},
  userOverride: userOverride ?? UserOverride(keepTop: keepTop),
);

class _Profile extends ActiveProfile {
  _Profile(this.profile);
  final ProfileEntity profile;

  @override
  Stream<ProfileEntity?> build() => Stream.value(profile);
}

/// Keeps the tags it is asked to test, and tests none.
class _Proxies extends ProxiesOverviewNotifier {
  final tested = <List<String>>[];

  @override
  Stream<OutboundGroup?> build() => Stream.value(OutboundGroup(tag: 'select'));

  @override
  Future<bool> urlTestProxies(List<String> tags) async {
    tested.add(tags);
    return true;
  }
}

class _KeepTopRecorder extends KeepTopNotifier {
  final choices = <(String, int)>[];

  @override
  Future<void> choose(ProfileEntity profile, int count, {KeepTopStep initialStep = KeepTopStep.overview}) {
    choices.add((profile.id, count));
    return Future.value();
  }
}

class _PickerSession extends ConnectionNotifier {
  @override
  Stream<ConnectionStatus> build() => Stream.value(const Connected());
}

class _PickerProxies extends ProxiesOverviewNotifier {
  @override
  Stream<OutboundGroup?> build() => Stream.value(
    OutboundGroup(
      tag: 'select',
      items: [OutboundInfo(tag: 'berlin', tagDisplay: 'Берлин', type: 'VLESS', urlTestDelay: 30, isSecure: true)],
    ),
  );
}

void main() {
  test('counts the proxies the core keeps top of', () {
    final config = jsonEncode({
      'outbounds': [
        {'type': 'vless', 'tag': 'a § 0'},
        {'type': 'trojan', 'tag': 'b § 1'},
        {'type': 'direct', 'tag': 'own direct'},
        {'type': 'socks', 'tag': 'hidden §hide§'},
        {'type': 'selector', 'tag': 'group'},
        {'type': 'urltest', 'tag': 'auto'},
        {'type': 'direct', 'tag': 'direct'},
        {'type': 'block', 'tag': 'block'},
        {'type': 'dns', 'tag': 'dns-out'},
      ],
      'endpoints': [
        {'type': 'wireguard', 'tag': 'wg § 2'},
      ],
    });
    expect(countProxies(config), 4);
    expect(countProxies('{}'), 0);
  });

  test('a keep-top header is a count, or -1 for all', () {
    expect(ProfileParser.keepTopHeader('10'), 10);
    expect(ProfileParser.keepTopHeader(' 5 '), 5);
    expect(ProfileParser.keepTopHeader('-1'), -1);
    for (final wrong in [null, '', '0', '-2', 'ten', '1.5']) {
      expect(ProfileParser.keepTopHeader(wrong), isNull, reason: '$wrong');
    }
  });

  test('the core gets the user choice, else the header, else the default', () {
    expect(_override(headers: {'keep-top': '10'})['keep-top'], 10);
    expect(_override(headers: {'keep-top': '-1'})['keep-top'], -1);
    expect(_override(headers: {'keep-top': 'x'})['keep-top'], keepTopDefault);
    expect(_override()['keep-top'], keepTopDefault);
    expect(_override(headers: {'keep-top': '10'}, userOverride: const UserOverride(keepTop: -1))['keep-top'], -1);
    expect(_override(userOverride: const UserOverride(keepTop: 10))['keep-top'], 10);
  });

  test('the core gets the quick test unless the user turned it off', () {
    expect(_override(userOverride: const UserOverride(keepTop: 10, keepTopQuick: true))['keep-top-quick'], isTrue);
    expect(
      _override(userOverride: const UserOverride(keepTop: 10, keepTopQuick: false)).containsKey('keep-top-quick'),
      isFalse,
    );
    expect(_override(userOverride: const UserOverride(keepTop: 10))['keep-top-quick'], isTrue, reason: 'on by default');
    expect(
      _override(headers: {'keep-top-quick': 'false'})['keep-top-quick'],
      isTrue,
      reason: 'a subscription can not turn it off',
    );
  });

  test('the core ends the pick at the first ones only when the user turned it on', () {
    expect(
      _override(userOverride: const UserOverride(keepTop: 10, keepTopFirstFound: true))['keep-top-first-found'],
      isTrue,
    );
    expect(_override(userOverride: const UserOverride(keepTop: 10)).containsKey('keep-top-first-found'), isFalse);
    expect(
      _override(headers: {'keep-top-first-found': 'true'}).containsKey('keep-top-first-found'),
      isFalse,
      reason: 'a subscription can not turn it on',
    );
    expect(UserOverride.fromStr(const UserOverride(keepTopFirstFound: true).toStr())!.keepTopFirstFound, isTrue);
  });

  test("the core gets the countries the user chose, never a subscription's", () {
    expect(
      _override(userOverride: const UserOverride(keepTop: 5, keepTopCountries: ['DE', 'FR']))['keep-top-countries'],
      ['DE', 'FR'],
    );
    expect(_override(userOverride: const UserOverride(keepTop: 5)).containsKey('keep-top-countries'), isFalse);
    expect(_override(headers: {'keep-top-countries': 'DE'}).containsKey('keep-top-countries'), isFalse);
  });

  test("the core gets the proxies the user keeps loaded, never a subscription's", () {
    expect(
      _override(userOverride: const UserOverride(keepTop: 5, keepTopPinned: ['a § 0', 'b § 1']))['keep-top-pinned'],
      ['a § 0', 'b § 1'],
    );
    expect(_override(userOverride: const UserOverride(keepTop: 5)).containsKey('keep-top-pinned'), isFalse);
    expect(_override(headers: {'keep-top-pinned': 'a'}).containsKey('keep-top-pinned'), isFalse);
  });

  test("the core gets the protocols and transports the user chose, never a subscription's", () {
    final override = _override(
      userOverride: const UserOverride(keepTopProtocols: ['vless'], keepTopTransports: ['xhttp', 'grpc']),
    );
    expect(override['keep-top-protocols'], ['vless']);
    expect(override['keep-top-transports'], ['xhttp', 'grpc']);
    expect(_override(userOverride: const UserOverride(keepTop: 5)).containsKey('keep-top-protocols'), isFalse);
    expect(_override(userOverride: const UserOverride(keepTop: 5)).containsKey('keep-top-transports'), isFalse);
    final sub = _override(headers: {'keep-top-protocols': 'vless', 'keep-top-transports': 'ws'});
    expect(sub.containsKey('keep-top-protocols') || sub.containsKey('keep-top-transports'), isFalse);
  });

  test('a proxy has the transport the core names it by, and keeps the kinds it filters on', () {
    const config = """
{"outbounds":[
      {"type":"vless","tag":"tcp"},
      {"type":"vless","tag":"raw","transport":{"type":"raw"}},
      {"type":"vless","tag":"xhttp","transport":{"type":"xhttp"}},
      {"type":"vmess","tag":"grpc","transport":{"type":"grpc"}},
      {"type":"trojan","tag":"kcp","transport":{"type":"kcp"}},
      {"type":"hysteria2","tag":"hy2"},
      {"type":"direct","tag":"direct"}
    ],"endpoints":[{"type":"warp","tag":"warp"}]}""";
    final proxies = profileProxies(config);
    expect(
      {for (final p in proxies) p.tag: p.transport},
      {'tcp': 'tcp', 'raw': 'tcp', 'xhttp': 'xhttp', 'grpc': 'grpc', 'kcp': 'mkcp', 'hy2': null, 'warp': null},
    );
    expect(kindsOf(proxies).protocols.first, ('vless', 3));
    expect(kindsOf(proxies).transports.first, ('tcp', 2));
    expect(transportName('grpc'), 'gRPC');
    expect(countOfKinds(proxies, const [], const []), 7);
    expect(countOfKinds(proxies, const ['vless'], const []), 3);
    expect(countOfKinds(proxies, const [], const ['tcp', 'grpc']), 3);
    expect(countOfKinds(proxies, const ['vless'], const ['grpc']), 7, reason: 'none of them: all run');
    expect(countOfKinds(proxies, const ['Hysteria2', 'warp'], const []), 2);
  });

  test('a proxy keep top left at rest shows as resting, not as waiting for a ping', () {
    expect(OutboundInfo(tag: 'a').rowState, ProxyRowState.untested);
    expect(OutboundInfo(tag: 'a', resting: true).rowState, ProxyRowState.resting);
    expect(OutboundInfo(tag: 'a', resting: true, urlTestDelay: 120).rowState, ProxyRowState.resting);
  });

  test('keep top is on with a count, the answering ones or countries, and not with chosen proxies', () {
    expect(_profile().keepsTop, isTrue);
    expect(_profile(userOverride: const UserOverride(keepTop: -1)).keepsTop, isFalse);
    expect(_profile(userOverride: const UserOverride(keepTop: 5)).keepsTop, isTrue);
    expect(_profile(userOverride: const UserOverride(keepTop: keepTopAnswering)).keepsTop, isTrue);
    expect(_profile(userOverride: const UserOverride(keepTop: -1, keepTopCountries: ['DE'])).keepsTop, isTrue);
    expect(_profile(userOverride: const UserOverride(keepTop: 5, keepTags: ['a'])).keepsTop, isFalse);
  });

  test('the fastest few run unless the user or the subscription says otherwise', () {
    expect(_profile().keepTop, keepTopDefault);
    expect(_profile(header: 'x').keepTop, keepTopDefault);
    expect(_profile(header: '10').keepTop, 10);
    expect(_profile(header: '-1').keepTop, -1);
    expect(_profile(header: '10', keepTop: -1).keepTop, -1);
    expect(_profile(keepTop: 10).keepTop, 10);
  });

  test('an old user override reads without a choice', () {
    final old = UserOverride.fromStr('{"version":3,"name":"n","adminPreference":"unset"}')!;
    expect(old.keepTop, isNull);
    expect(UserOverride.fromStr(const UserOverride(keepTop: 10).toStr())!.keepTop, 10);
  });

  Future<KeepTopChoice?> answer(
    WidgetTester tester,
    Future<void> Function() act, {
    List<(String, int)> available = const [],
    AppLocale locale = AppLocale.en,
    double scale = 1,
  }) async {
    KeepTopChoice? result;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [translationsProvider.overrideWith((ref) => locale.buildSync())],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale), disableAnimations: true),
            child: child!,
          ),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await showDialog<KeepTopChoice>(
                context: context,
                builder: (_) => KeepTopDialog(count: 50, keep: 10, available: available),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await act();
    await tester.pumpAndSettle();
    return result;
  }

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> openCounts(WidgetTester tester) => tapVisible(tester, find.text('How many to keep running'));

  Future<void> back(WidgetTester tester) => tapVisible(tester, find.byTooltip('Back'));

  testWidgets('the dialog keeps the count the user picks', (tester) async {
    final result = await answer(tester, () async {
      await openCounts(tester);
      expect(find.text('20'), findsOneWidget);
      expect(find.text('100'), findsNothing, reason: 'not more than the profile has');
      await tester.tap(find.text('20'));
      await tester.pumpAndSettle();
      await back(tester);
      await tapVisible(tester, find.text('Keep the 20 fastest'));
    });
    expect((result?.keep, result?.quick), (20, true));
  });

  testWidgets('the dialog can run them all', (tester) async {
    final result = await answer(tester, () async {
      await openCounts(tester);
      await tester.tap(find.text('All'));
      await tester.pumpAndSettle();
      await back(tester);
      await tapVisible(tester, find.text('Use all 50'));
    });
    expect((result?.keep, result?.quick), (-1, true));
  });

  testWidgets('the dialog can keep the ones that answer', (tester) async {
    final result = await answer(tester, () async {
      await openCounts(tester);
      await tester.tap(find.text('Working'));
      await tester.pumpAndSettle();
      await back(tester);
      await tapVisible(tester, find.text('Keep working ones'));
    });
    expect((result?.keep, result?.quick), (keepTopAnswering, true));
  });

  for (final width in [320.0, 390.0]) {
    testWidgets('quantity and Russian regions share one dialog at ${width.toInt()} and 200%', (tester) async {
      tester.view.physicalSize = Size(width, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final t = (await tester.runAsync(AppLocale.ru.build))!;
      final strings = t.dialogs.keepTop;
      final result = await answer(
        tester,
        () async {
          await tapVisible(tester, find.text(strings.howMany));
          await tapVisible(tester, find.text('20'));
          await tapVisible(tester, find.text(strings.region));
          expect(find.byType(Dialog), findsOneWidget);
          expect(find.text(strings.title), findsNothing);
          expect(find.byType(ChoiceChip), findsNothing);
          final field = find.byType(TextField);
          await tester.showKeyboard(field);
          tester.view.viewInsets = const FakeViewPadding(bottom: 300);
          await tester.enterText(field, 'норвег');
          await tester.pumpAndSettle();
          await tapVisible(tester, find.textContaining('Норвегия'));
          await tester.enterText(field, 'North Macedonia');
          await tester.pumpAndSettle();
          await tapVisible(tester, find.textContaining('Северная Македония'));
          await tester.enterText(field, 'KP');
          await tester.pumpAndSettle();
          await tapVisible(tester, find.textContaining('Северная Корея'));
          expect(tester.takeException(), isNull);
          tester.view.resetViewInsets();
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '20')).selected, isTrue);
          await back(tester);
          await tapVisible(tester, find.text(strings.keep(keep: 20)));
          expect(tester.takeException(), isNull);
        },
        available: const [('NO', 12), ('MK', 7), ('KP', 4)],
        locale: AppLocale.ru,
        scale: 2,
      );
      expect(result?.keep, 20);
      expect(result?.countries, unorderedEquals(['NO', 'MK', 'KP']));
    });
  }

  testWidgets('the dialog hands over to choosing by hand', (tester) async {
    final result = await answer(tester, () async {
      await tester.ensureVisible(find.text('Choose the proxies yourself'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Choose the proxies yourself'));
    });
    expect(result?.keep, KeepTopDialog.pickByHand);
  });

  testWidgets('the quick test can be turned off', (tester) async {
    final result = await answer(tester, () async {
      await tester.ensureVisible(find.text('Quick test'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Quick test'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Keep the 10 fastest'));
    });
    expect((result?.keep, result?.quick), (10, false));
  });

  testWidgets('the pick can end at the first ones that answer', (tester) async {
    final result = await answer(tester, () async {
      expect(find.text('Stops once 20 proxies work, keeps the 10 fastest'), findsOneWidget);
      await tester.ensureVisible(find.text('Stop at the first working'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Stop at the first working'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Keep the 10 fastest'));
    });
    expect((result?.keep, result?.quick, result?.firstFound), (10, true, true));
  });

  testWidgets('ending at the first ones needs a count', (tester) async {
    final result = await answer(tester, () async {
      await openCounts(tester);
      await tester.tap(find.text('Working'));
      await tester.pumpAndSettle();
      await back(tester);
      expect(find.text('Stop at the first working'), findsNothing);
      await tapVisible(tester, find.text('Keep working ones'));
    });
    expect((result?.keep, result?.firstFound), (keepTopAnswering, false));
  });

  test('speeds read in Mbps: three decimals below 1, one below 10, none above', () {
    String mbps(double megabits) => formatMbps((megabits * 1e6 / 8).round());
    expect(mbps(.04), '0.040');
    expect(mbps(.5), '0.500');
    expect(mbps(.0004), '0.000');
    expect(mbps(3.25), '3.3');
    expect(mbps(42.9), '43');
  });

  test('proxies of other regions that answered faster than the running ones are counted', () {
    OutboundInfo proxy(String tag, {int delay = 0, int sortDelay = 0, bool resting = false, String country = ''}) =>
        OutboundInfo(
          tag: tag,
          urlTestDelay: delay,
          sortDelay: sortDelay,
          resting: resting,
          ipinfo: IpInfo(countryCode: country),
        );
    final proxies = [
      proxy('de1', delay: 200, country: 'DE'),
      proxy('de2', delay: 300, country: 'DE'),
      proxy('us1', sortDelay: 90, resting: true, country: 'US'),
      proxy('🇫🇷 fr1', sortDelay: 150, resting: true),
      proxy('nl1', sortDelay: 400, resting: true, country: 'NL'),
      proxy('de3', sortDelay: 50, resting: true, country: 'DE'),
      proxy('gb1', resting: true, country: 'GB'),
    ];
    expect(fasterOutsideRegions(proxies, ['DE']), 2);
    expect(fasterOutsideRegions(proxies, []), 0);
    expect(fasterOutsideRegions([proxy('de1', country: 'DE'), ...proxies.skip(2)], ['de']), 0);
  });

  testWidgets('the server menu opens keep top after the menu item is unmounted', (tester) async {
    final t = AppLocale.en.buildSync();
    final recorder = _KeepTopRecorder();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          translationsProvider.overrideWith((ref) => t),
          activeProfileProvider.overrideWith(() => _Profile(_profile())),
          profileProxyCountProvider('id').overrideWith((ref) => Future.value(60)),
          keepTopNotifierProvider.overrideWith(() => recorder),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: BlizzardMenuAnchor(
              menuChildren: const [KeepTopAction(inMenu: true)],
              builder: (_, controller, _) => TextButton(onPressed: controller.open, child: const Text('Open menu')),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.dialogs.keepTop.howMany));
    await tester.pumpAndSettle();

    expect(find.text(t.dialogs.keepTop.howMany), findsNothing);
    expect(recorder.choices, [('id', 60)]);
    expect(tester.takeException(), isNull);
  });

  for (final (width, scale) in [(390.0, 1.0), (320.0, 2.0)]) {
    testWidgets('the Russian manual picker selects and confirms at $width pt and $scale×', (tester) async {
      tester.view.physicalSize = Size(width, width == 320 ? 568 : 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final t = (await tester.runAsync(AppLocale.ru.build))!;
      final profile = _profile();
      final container = ProviderContainer(
        overrides: [
          translationsProvider.overrideWith((ref) => t),
          activeProfileProvider.overrideWith(() => _Profile(profile)),
          connectionNotifierProvider.overrideWith(_PickerSession.new),
          proxiesOverviewNotifierProvider.overrideWith(_PickerProxies.new),
        ],
      );
      addTearDown(container.dispose);
      await container.read(sharedPreferencesProvider.future);
      List<String>? picked;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            locale: const Locale('ru'),
            supportedLocales: const [Locale('ru')],
            localizationsDelegates: appLocalizationsDelegates,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () async {
                    picked = await showDialog<List<String>>(
                      context: context,
                      builder: (_) => KeepTagsDialog(
                        profile: profile,
                        proxies: const [(tag: 'berlin', type: 'vless', transport: 'tcp')],
                      ),
                    );
                  },
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final search = find.byType(TextField);
      final scroll = find.descendant(
        of: find.byKey(const ValueKey('keep_tags_scroll')),
        matching: find.byWidgetPredicate(
          (widget) => widget is Scrollable && widget.axisDirection == AxisDirection.down,
        ),
      );
      await tester.scrollUntilVisible(search, 100, scrollable: scroll);
      await tester.enterText(search, 'berlin');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      final row = find.byKey(const ValueKey('berlin'));
      await tester.scrollUntilVisible(row.hitTestable(), 64, scrollable: scroll);
      await tester.pumpAndSettle();
      expect(row.hitTestable(), findsOneWidget);
      await tester.tap(row.hitTestable());
      await tester.pumpAndSettle();
      tester.state<ScrollableState>(scroll).position.jumpTo(0);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(search, 100, scrollable: scroll);
      expect(tester.widget<TextField>(search).controller!.text, 'berlin');
      final confirm = find.text(t.dialogs.keepTags.run(n: 1));
      expect(confirm.hitTestable(), findsOneWidget);
      await tester.tap(confirm.hitTestable());
      await tester.pumpAndSettle();
      expect(picked, ['berlin']);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('with protocols and transports kept, the footer counts only the proxies of them', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          translationsProvider.overrideWith((ref) => AppLocale.en.buildSync()),
          activeProfileProvider.overrideWith(
            () => _Profile(
              _profile(
                userOverride: const UserOverride(
                  keepTop: -1,
                  keepTopProtocols: ['vless'],
                  keepTopTransports: ['xhttp'],
                ),
              ),
            ),
          ),
          profileProxyListProvider('id').overrideWith(
            (ref) => Future.value([
              (tag: 'a', type: 'vless', transport: 'xhttp'),
              (tag: 'b', type: 'vless', transport: 'xhttp'),
              (tag: 'c', type: 'vless', transport: 'tcp'),
              (tag: 'd', type: 'hysteria2', transport: null),
            ]),
          ),
          proxiesOverviewNotifierProvider.overrideWith(_Proxies.new),
        ],
        child: const MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: KeepTopFooter(listed: 2, picking: false))),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('VLESS · XHTTP'), findsOneWidget);
    expect(find.text('/ 2'), findsNothing, reason: 'the 2 of those kinds all run: none rests');
    expect(find.text('2'), findsOneWidget, reason: 'of the 4, the 2 VLESS XHTTP ones run');
  });

  testWidgets('"test again" tests every proxy, the ones at rest too, and waits for their results', (tester) async {
    final proxies = _Proxies();
    final items = [
      OutboundInfo(tag: 'a', urlTestDelay: 100),
      OutboundInfo(tag: 'b', resting: true),
      OutboundInfo(tag: 'c', resting: true),
      OutboundInfo(tag: 'auto', isGroup: true),
    ];
    Widget footer(List<OutboundInfo> items) => ProviderScope(
      overrides: [
        translationsProvider.overrideWith((ref) => AppLocale.en.buildSync()),
        activeProfileProvider.overrideWith(() => _Profile(_profile(keepTop: 1))),
        profileProxyListProvider('id').overrideWith(
          (ref) => Future.value([
            for (final tag in ['a', 'b', 'c']) (tag: tag, type: 'socks', transport: null),
          ]),
        ),
        proxiesOverviewNotifierProvider.overrideWith(() => proxies),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: KeepTopFooter(listed: 1, picking: false, proxies: items)),
        ),
      ),
    );
    await tester.pumpWidget(footer(items));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Test again'));
    await tester.pump();
    expect(proxies.tested, [
      ['a', 'b', 'c'],
    ]);
    expect(find.text('Testing… 3 left'), findsOneWidget);

    // results come in: one is left
    OutboundInfo tested(OutboundInfo p) => p.deepCopy()..urlTestTime = Timestamp.fromDateTime(DateTime.utc(2026));
    await tester.pumpWidget(footer([tested(items[0]), tested(items[1]), items[2], items[3]]));
    expect(find.text('Testing… 1 left'), findsOneWidget);
    await tester.pumpWidget(footer([...items.take(3).map(tested), items[3]]));
    await tester.pump();
    expect(find.text('Test again'), findsOneWidget);
    // the timer that gives up on the results
    await tester.pump(const Duration(minutes: 3));
  });

  // L20: keep top is offered for a subscription of more than 50 proxies, not 20
  test('a profile is big above 50 proxies', () {
    expect(_profile().offersKeepTop(50), isFalse);
    expect(_profile().offersKeepTop(51), isTrue);
    // one whose keep top was chosen keeps the offer, to change it back
    expect(_profile(keepTop: 3).offersKeepTop(10), isTrue);
  });

  // L20: "stop at the first working" waits for more than it keeps, as the core asks sing-box
  test('the first working are max(2 × keep, min(20, 4 × keep))', () {
    expect(firstFoundCount(1), 4);
    expect(firstFoundCount(5), 20);
    expect(firstFoundCount(10), 20);
    expect(firstFoundCount(30), 60);
    expect(firstFoundCount(keepTopAnswering), 0);
  });
}
