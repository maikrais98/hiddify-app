import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart' show Unit, unit;
import 'package:hiddify/core/localization/fallback_localizations.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/features/connection/notifier/connection_notifier.dart';
import 'package:hiddify/features/home/orbit/orbit_city.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hiddify/features/profile/notifier/active_profile_notifier.dart';
import 'package:hiddify/features/profile/overview/profiles_notifier.dart';
import 'package:hiddify/features/proxy/keep_top/keep_top.dart';
import 'package:hiddify/features/proxy/overview/proxies_overview_notifier.dart';
import 'package:hiddify/features/simple/simple_choices.dart';
import 'package:hiddify/features/simple/simple_label.dart';
import 'package:hiddify/features/simple/simple_latency.dart';
import 'package:hiddify/hiddifycore/generated/v2/hcore/hcore.pb.dart' show IpInfo, OutboundGroup, OutboundInfo;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _profiles = [
  ProfileEntity.local(id: 'home', active: true, name: 'Дом', lastUpdate: DateTime(2026)),
  ProfileEntity.local(id: 'work', active: false, name: 'Работа | VLESS TCP', lastUpdate: DateTime(2026)),
];

const _stockholmTag = '🇸🇪 Stockholm | VLESS';
const _warsawTag = '🇵🇱 Warsaw';
const _search = ValueKey('simple_choice_search');
const _open = ValueKey('open_choices');

class _Profiles extends ProfilesNotifier {
  _Profiles([this.extra = const []]);
  final List<ProfileEntity> extra;
  String? chosen;

  @override
  Stream<List<ProfileEntity>> build() => Stream.value([..._profiles, ...extra]);

  @override
  Future<Unit> selectActiveProfile(String id) async {
    chosen = id;
    return unit;
  }
}

class _ActiveProfile extends ActiveProfile {
  @override
  Stream<ProfileEntity?> build() => Stream.value(_profiles.first);
}

class _Proxies extends ProxiesOverviewNotifier {
  final main = OutboundGroup(
    tag: 'main',
    selectable: true,
    selected: _warsawTag,
    items: [
      OutboundInfo(tag: 'lowest', isGroup: true),
      OutboundInfo(
        tag: _stockholmTag,
        urlTestDelay: 370,
        ipinfo: IpInfo(countryCode: 'SE', city: 'Stockholm'),
      ),
      OutboundInfo(
        tag: _warsawTag,
        urlTestDelay: 830,
        ipinfo: IpInfo(countryCode: 'PL', city: 'Warsaw'),
      ),
    ],
  );
  final calls = <(String, String)>[];
  bool reject = false;
  bool subscribed = false;

  @override
  Stream<OutboundGroup?> build() {
    subscribed = true;
    groups = [main];
    return Stream.value(
      OutboundGroup(
        tag: 'rule',
        selectable: true,
        items: [OutboundInfo(tag: 'Rule only')],
      ),
    );
  }

  @override
  Future<void> showGroup(String tag) async {
    if (tag == main.tag) state = AsyncData(main);
  }

  @override
  Future<bool> changeProxy(String groupTag, String outboundTag) async {
    if (state.value?.tag != groupTag) throw StateError('Tried to select from a different group');
    calls.add((groupTag, outboundTag));
    return !reject;
  }
}

Future<Translations> _mount(
  WidgetTester tester, {
  required bool locations,
  bool running = true,
  bool single = false,
  double scale = 1,
  _Proxies? proxies,
  _Profiles? profiles,
}) async {
  tester.view.physicalSize = Size(scale > 1 ? 320 : 390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = (await tester.runAsync(SharedPreferences.getInstance))!;
  final t = (await tester.runAsync(AppLocale.ru.build))!;
  final overrides = [
    translationsProvider.overrideWith((ref) => t),
    serviceRunningProvider.overrideWithValue(running),
    sharedPreferencesProvider.overrideWith((ref) => prefs),
    activeProfileProvider.overrideWith(_ActiveProfile.new),
    proxiesOverviewNotifierProvider.overrideWith(() => proxies ?? _Proxies()),
    profilesNotifierProvider.overrideWith(() => profiles ?? _Profiles()),
    profileProxyListProvider('home').overrideWith(
      (ref) => [
        (tag: _stockholmTag, type: 'vless', transport: null),
        if (!single) (tag: _warsawTag, type: 'vless', transport: null),
      ],
    ),
    orbitCitiesProvider.overrideWith(
      (ref) => const [OrbitCity('Stockholm', 'Стокгольм', 'SE', 18, 59), OrbitCity('Warsaw', 'Варшава', 'PL', 21, 52)],
    ),
  ];
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        locale: const Locale('ru'),
        supportedLocales: const [Locale('ru')],
        localizationsDelegates: appLocalizationsDelegates,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Consumer(
          builder: (context, ref, _) => Scaffold(
            body: TextButton(
              key: _open,
              onPressed: () => showSimpleChoices(context, ref, locations: locations),
              child: const Text('Open picker'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.byKey(_open));
  await tester.pumpAndSettle();
  return t;
}

void main() {
  test('Latency uses the Hiddify thresholds and distinguishes an absent test from a timeout', () {
    final cases = <int?, (SimpleLatencyBand, int)>{
      null: (SimpleLatencyBand.unmeasured, 0),
      0: (SimpleLatencyBand.unmeasured, 0),
      299: (SimpleLatencyBand.fast, 3),
      300: (SimpleLatencyBand.fast, 2),
      799: (SimpleLatencyBand.fast, 2),
      800: (SimpleLatencyBand.moderate, 1),
      1499: (SimpleLatencyBand.moderate, 1),
      1500: (SimpleLatencyBand.slow, 1),
      64999: (SimpleLatencyBand.slow, 1),
      65000: (SimpleLatencyBand.timeout, 0),
      -1: (SimpleLatencyBand.timeout, 0),
    };
    for (final MapEntry(key: delay, value: (band, bars)) in cases.entries) {
      expect(simpleLatencyBand(delay), band, reason: '$delay');
      expect(simpleLatencyBarCount(delay), bars, reason: '$delay');
    }
  });

  test('Location country uses a fresh exit country or the provider’s flag', () {
    final item = OutboundInfo(
      tag: _stockholmTag,
      ipinfo: IpInfo(countryCode: 'FI'),
    );
    expect(simpleLocationCountryCode(item), 'FI');
    item.ipinfo.fromCache = true;
    expect(simpleLocationCountryCode(item), 'SE');
    expect(simpleLocationCountryCode(OutboundInfo(tag: 'Private server')), isNull);
  });

  testWidgets('Search matches city and country aliases and switches only in the main selector', (tester) async {
    final proxies = _Proxies()..reject = true;
    final t = await _mount(tester, locations: true, proxies: proxies);
    expect(find.text('Rule only'), findsNothing);
    expect(find.textContaining('VLESS'), findsNothing);
    await tester.enterText(find.byKey(_search), '  STOCKHOLM Швеция SE ');
    await tester.pumpAndSettle();
    expect(find.text('Стокгольм'), findsOneWidget);
    expect(find.text('Варшава'), findsNothing);
    expect(find.text(t.pages.settings.general.interfaceMode.locationResults(n: 1)), findsOneWidget);

    final row = find.text('Стокгольм');
    final country = find.text('Швеция');
    expect(tester.getCenter(country).dy, lessThan(tester.getCenter(row).dy));
    expect(tester.widget<Text>(country).style!.fontWeight, FontWeight.w600);
    expect(tester.widget<Text>(row).style!.color, Theme.of(tester.element(row)).colorScheme.onSurfaceVariant);
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(proxies.calls, [('main', _stockholmTag)]);
    expect(find.text(t.pages.proxies.switchFailed), findsOneWidget);

    proxies.reject = false;
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(proxies.calls, [('main', _stockholmTag), ('main', _stockholmTag)]);
    expect(find.byKey(_search), findsNothing);
  });

  testWidgets('All locations clears the query and restores the live list', (tester) async {
    final t = await _mount(tester, locations: true);
    final labels = t.pages.settings.general.interfaceMode;
    await tester.enterText(find.byKey(_search), 'no matching name');
    await tester.pumpAndSettle();
    expect(find.text(labels.locationResults(n: 0)), findsOneWidget);
    await tester.tap(find.text(labels.allLocations));
    await tester.pumpAndSettle();
    expect(find.text(labels.automatic), findsOneWidget);
    expect(find.text('Варшава'), findsOneWidget);
  });

  testWidgets('Offline list searches saved profile and remembers favorites without contacting the core', (
    tester,
  ) async {
    final proxies = _Proxies();
    final t = await _mount(tester, locations: true, running: false, proxies: proxies);
    final labels = t.pages.settings.general.interfaceMode;
    await tester.enterText(find.byKey(_search), 'швеция');
    await tester.pumpAndSettle();
    expect(find.text(labels.offline), findsOneWidget);
    expect(find.text('Стокгольм'), findsOneWidget);
    expect(find.text('Варшава'), findsNothing);
    expect(find.byType(SimpleLatency), findsNothing);

    final favorite = find.byKey(const ValueKey(('simple_location_favorite', _stockholmTag)));
    await tester.tap(favorite);
    await tester.pumpAndSettle();
    expect(tester.widget<IconButton>(favorite).isSelected, isTrue);
    final preferences = (await tester.runAsync(SharedPreferences.getInstance))!;
    final expected = sha256.convert(utf8.encode('home\u0000$_stockholmTag')).toString();
    expect(preferences.getStringList('simple_location_favorites.home'), [expected]);
    await tester.tap(find.byTooltip(t.common.close));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(_open));
    await tester.pumpAndSettle();
    expect(find.text(labels.favoriteLocations), findsOneWidget);
    expect(tester.widget<IconButton>(favorite).isSelected, isTrue);
    expect(proxies.subscribed, isFalse);
    expect(proxies.calls, isEmpty);
  });

  testWidgets('A single saved location is visible at large text size with no empty controls', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      final t = await _mount(tester, locations: true, running: false, single: true, scale: 2);
      final labels = t.pages.settings.general.interfaceMode;
      expect(find.bySemanticsLabel(labels.singleLocation), findsOneWidget);
      expect(find.text(labels.availableLocations), findsNothing);
      expect(find.byKey(const ValueKey(_stockholmTag)), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(tester.takeException(), isNull);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('Large RTL labels keep a Latin subscription name in reading order', (tester) async {
    const name = 'Premium Europe';
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Directionality(
            textDirection: TextDirection.rtl,
            child: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(2)),
              child: SimpleLabel(name),
            ),
          ),
        ),
      ),
    );
    final paragraph = tester.renderObject<RenderParagraph>(find.text(name));
    final premium = paragraph.getBoxesForSelection(const TextSelection(baseOffset: 0, extentOffset: 7)).single;
    final europe = paragraph.getBoxesForSelection(const TextSelection(baseOffset: 8, extentOffset: 14)).single;
    expect(premium.right, lessThan(europe.left));
  });

  testWidgets('Few subscriptions fit a short sheet, with only one confirmation and no repeated emoji', (tester) async {
    final profiles = _Profiles([
      ProfileEntity.local(id: 'emoji', name: '🚀 North', active: false, lastUpdate: DateTime(2026)),
    ]);
    final t = await _mount(tester, locations: false, running: false, profiles: profiles);
    expect(find.byKey(_search), findsNothing);
    expect(find.textContaining('🚀'), findsOneWidget);
    expect(tester.getSize(find.byType(BottomSheet)).height, lessThan(500));
    expect(find.byType(FilledButton), findsNothing);
    await tester.tap(find.text('🚀 North'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('simple_use_for_vpn')), findsOneWidget);
    expect(find.textContaining(t.pages.profiles.cabinet.active), findsNothing);
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    expect(
      find.descendant(of: find.byKey(const ValueKey('emoji')), matching: find.byIcon(Icons.check_rounded)),
      findsOneWidget,
    );
    await tester.tap(find.text('Дом'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('simple_use_for_vpn')), findsNothing);
    expect(profiles.chosen, isNull);
  });

  testWidgets('Subscription terms stay on the name row and aligned when moving the check', (tester) async {
    final expires = DateTime.now().add(const Duration(hours: 3069)).millisecondsSinceEpoch ~/ 1000;
    final profiles = _Profiles([
      for (final (id, name, expiry) in [('a', 'Личный', expires), ('b', 'Рабочий', 0)])
        RemoteProfileEntity(
          id: id,
          name: name,
          url: 'https://example.invalid/sub',
          active: false,
          lastUpdate: DateTime(2026),
          populatedHeaders: {'profile-title': 'Akonit Premium', 'subscription-userinfo': 'expire=$expiry'},
        ),
    ]);
    final t = await _mount(tester, locations: false, profiles: profiles);
    final days = find.text(t.common.interval.day(n: 128));
    final perpetual = find.descendant(
      of: find.byKey(const ValueKey('b')),
      matching: find.text(t.pages.profiles.cabinet.stats.perpetual),
    );
    for (final id in ['a', 'b']) {
      await tester.tap(find.byKey(ValueKey(id)));
      await tester.pumpAndSettle();
      expect(profiles.chosen, isNull);
      expect(find.textContaining(RegExp('Личный|Рабочий|Активна')), findsNothing);
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
      expect(tester.getTopRight(days).dx, closeTo(tester.getTopRight(perpetual).dx, 1));
      for (final (row, term) in [('a', days), ('b', perpetual)]) {
        final title = find.descendant(of: find.byKey(ValueKey(row)), matching: find.text('Akonit Premium'));
        expect(tester.getCenter(title).dy, closeTo(tester.getCenter(term).dy, 1));
      }
    }
    await tester.tap(find.byKey(const ValueKey('simple_use_for_vpn')));
    await tester.pumpAndSettle();
    expect(profiles.chosen, 'b');
  });

  testWidgets('Search uses only visible labels and does not expose aliases or URL fallbacks', (tester) async {
    final profiles = _Profiles([
      for (final (id, name) in [('one', 'Личный'), ('two', 'Проект'), ('three', 'sub?token=hidden')])
        RemoteProfileEntity(
          id: id,
          name: name,
          url: 'https://example.invalid/sub?token=hidden',
          active: false,
          lastUpdate: DateTime(2026),
          populatedHeaders: const {'profile-title': 'North', 'subscription-userinfo': 'expire=0'},
        ),
    ]);
    final t = await _mount(tester, locations: false, running: false, profiles: profiles);
    expect(find.textContaining('hidden'), findsNothing);
    await tester.enterText(find.byKey(_search), 'проект');
    await tester.pumpAndSettle();
    expect(find.text(t.pages.settings.general.interfaceMode.noMatchingSubscriptions), findsOneWidget);
    await tester.enterText(find.byKey(_search), 'North 3');
    await tester.pumpAndSettle();
    expect(find.text('North · 3'), findsOneWidget);
    expect(find.textContaining('Проект'), findsNothing);
    expect(find.textContaining('Личный'), findsNothing);
    expect(find.textContaining(t.pages.profiles.cabinet.stats.perpetual), findsOneWidget);
    await tester.tap(find.text('North · 3'));
    await tester.pumpAndSettle();
    expect(profiles.chosen, isNull);
    await tester.tap(find.byKey(const ValueKey('simple_use_for_vpn')));
    await tester.pumpAndSettle();
    expect(profiles.chosen, 'two');
  });

  testWidgets('An offline VPN subscription changes only on explicit confirmation', (tester) async {
    final profiles = _Profiles([
      for (var i = 1; i <= 5; i++)
        ProfileEntity.local(id: 'extra$i', name: 'Personal $i', active: false, lastUpdate: DateTime(2026)),
    ]);
    await _mount(tester, locations: false, running: false, profiles: profiles);
    await tester.enterText(find.byKey(_search), 'работ');
    await tester.pumpAndSettle();
    expect(find.text('Дом'), findsNothing);
    expect(find.textContaining('VLESS'), findsNothing);
    await tester.tap(find.text('Работа'));
    await tester.pumpAndSettle();
    expect(profiles.chosen, isNull);
    await tester.tap(find.byKey(const ValueKey('simple_use_for_vpn')));
    await tester.pumpAndSettle();
    expect(profiles.chosen, 'work');
    expect(find.byKey(_search), findsNothing);
  });
}
