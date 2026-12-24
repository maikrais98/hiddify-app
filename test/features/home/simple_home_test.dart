import 'dart:async';
import 'dart:io' show Directory;

import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart' show Unit, unit;
import 'package:go_router/go_router.dart';
import 'package:hiddify/core/db/db.dart';
import 'package:hiddify/core/localization/fallback_localizations.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/preferences/general_preferences.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/core/router/adaptive_layout/blizzard_dock.dart';
import 'package:hiddify/core/router/adaptive_layout/my_adaptive_layout.dart';
import 'package:hiddify/core/router/bottom_sheets/bottom_sheets_notifier.dart';
import 'package:hiddify/core/router/go_router/go_router_notifier.dart';
import 'package:hiddify/core/theme/app_theme.dart';
import 'package:hiddify/core/theme/app_theme_mode.dart';
import 'package:hiddify/core/theme/blizzard_theme.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_presentation.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_toolbar.dart';
import 'package:hiddify/features/connection/data/connection_data_providers.dart';
import 'package:hiddify/features/connection/model/connection_failure.dart';
import 'package:hiddify/features/connection/model/connection_status.dart';
import 'package:hiddify/features/connection/notifier/connection_notifier.dart';
import 'package:hiddify/features/home/orbit/design_scene.dart';
import 'package:hiddify/features/home/orbit/orbit_city.dart';
import 'package:hiddify/features/home/widget/home_page.dart';
import 'package:hiddify/features/profile/add/add_profile_modal.dart';
import 'package:hiddify/features/profile/data/profile_data_mapper.dart';
import 'package:hiddify/features/profile/data/profile_parser.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hiddify/features/profile/notifier/active_profile_notifier.dart';
import 'package:hiddify/features/profile/overview/profiles_notifier.dart';
import 'package:hiddify/features/proxy/active/active_proxy_notifier.dart';
import 'package:hiddify/features/proxy/active/ip_widget.dart';
import 'package:hiddify/features/proxy/keep_top/keep_top.dart';
import 'package:hiddify/features/proxy/model/proxy_entity.dart';
import 'package:hiddify/features/proxy/overview/proxies_overview_notifier.dart';
import 'package:hiddify/features/settings/data/config_option_repository.dart';
import 'package:hiddify/features/settings/widget/design_picker.dart';
import 'package:hiddify/features/simple/interface_mode.dart';
import 'package:hiddify/features/simple/simple_choices.dart';
import 'package:hiddify/features/simple/simple_home.dart';
import 'package:hiddify/features/simple/simple_latency.dart';
import 'package:hiddify/features/stats/notifier/stats_notifier.dart';
import 'package:hiddify/hiddifycore/core_interface/core_interface_mobile.dart';
import 'package:hiddify/hiddifycore/generated/v2/hcore/hcore.pb.dart'
    show FetchUrlResponse, HttpHeader, IpInfo, OutboundGroup, OutboundInfo, SystemInfo;
import 'package:hiddify/singbox/model/singbox_config_enum.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _server = OutboundInfo(
  tag: 'FI VLESS TCP REALITY',
  type: 'VLESS',
  urlTestDelay: 24,
  ipinfo: IpInfo(countryCode: 'FI', city: 'Helsinki'),
);
final _hop = OutboundInfo(
  tag: 'Hop',
  urlTestDelay: 370,
  ipinfo: IpInfo(countryCode: 'SE', city: 'Stockholm'),
);
final _profiles = [
  ProfileEntity.local(id: 'first', name: 'Дом', active: true, lastUpdate: DateTime(2026)),
  ProfileEntity.local(id: 'second', name: 'Работа | VLESS TCP REALITY', active: false, lastUpdate: DateTime(2026)),
];

class _Active extends ActiveProfile {
  _Active(this.empty, this.subscription);
  final RemoteProfileEntity? subscription;
  final bool empty;
  @override
  Stream<ProfileEntity?> build() => Stream.value(empty ? null : subscription ?? _profiles.first);
}

class _Profiles extends ProfilesNotifier {
  _Profiles(this.subscription, this.singleConfig);
  final RemoteProfileEntity? subscription;
  final bool singleConfig;
  String? chosen;
  @override
  Stream<List<ProfileEntity>> build() =>
      Stream.value([subscription ?? _profiles.first, if (!singleConfig) _profiles.last]);
  @override
  Future<Unit> selectActiveProfile(String id) async {
    chosen = id;
    return unit;
  }
}

class _Proxies extends ProxiesOverviewNotifier {
  bool fail = false;
  Completer<bool>? pendingSelection;
  final main = OutboundGroup(
    tag: 'select',
    selected: _server.tag,
    selectable: true,
    items: [
      OutboundInfo(tag: 'lowest', isGroup: true),
      _server,
      OutboundInfo(
        tag: 'Berlin | VLESS TCP REALITY',
        ipinfo: IpInfo(countryCode: 'DE', city: 'Berlin'),
      ),
      OutboundInfo(
        tag: 'Stockholm',
        ipinfo: IpInfo(countryCode: 'SE', city: 'Stockholm'),
      ),
    ],
  );
  String? chosen;
  @override
  Stream<OutboundGroup?> build() {
    groups = [main];
    return Stream.value(
      OutboundGroup(
        tag: 'rule',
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
    if (groupTag != main.tag || state.value?.tag != main.tag) throw StateError('wrong group');
    if (fail) return false;
    chosen = outboundTag;
    if (pendingSelection case final pending?) return pending.future;
    main.selected = outboundTag;
    state = AsyncData(main);
    return true;
  }

  void replaceMainGroup(OutboundGroup replacement) {
    groups = [replacement];
    state = AsyncData(replacement);
  }
}

class _Card extends ActiveProxyCard {
  _Card(this.extraSecurity, this.activeServer);

  final bool extraSecurity;
  final OutboundInfo? activeServer;

  @override
  ActiveProxyCardData build() => ActiveProxyCardData(
    server: activeServer ?? _server,
    group: null,
    hop: extraSecurity ? _hop : null,
    chain: extraSecurity ? ChainStatus.extraSecurity : ChainStatus.off,
    hopMode: ChainMode.warp,
    serverStatus: StepStatus.connected,
    hopStatus: extraSecurity ? StepStatus.connected : null,
    mainGroup: 'select',
    offerLowest: false,
  );
}

class _Proxy extends ActiveProxyNotifier {
  @override
  AsyncValue<OutboundInfo> build() => AsyncData(_server);
}

class _Stats extends StatsNotifier {
  @override
  Stream<SystemInfo> build() => Stream.value(SystemInfo(trafficAvailable: true));
}

class Session extends ConnectionNotifier {
  Session(this.initial);
  final ConnectionStatus initial;
  int toggles = 0;
  int statusChecks = 0;
  @override
  Stream<ConnectionStatus> build() => Stream.value(initial);
  @override
  Future<void> toggleConnection() async {
    toggles++;
    state = AsyncData(state.value is Disconnected ? const Connected() : const Disconnected());
  }

  void publish(ConnectionStatus status) => state = AsyncData(status);

  @override
  Future<void> retryVpnStatus() async {
    statusChecks++;
    state = const AsyncData(Disconnected());
  }
}

class _Sheets extends BottomSheetsNotifier {
  int imports = 0;

  @override
  Future<void> showAddProfile({String? url, bool triggeredByDeepLink = false, bool paste = false}) async {
    imports++;
  }
}

Future<ProviderContainer> mount(
  WidgetTester tester, {
  double width = 390,
  double scale = 1,
  LumaDesign design = LumaDesign.aurora,
  bool simple = true,
  bool resolveEffectiveDesign = false,
  bool realSheets = false,
  RemoteProfileEntity? subscription,
  bool empty = false,
  bool singleConfig = false,
  bool hold = false,
  bool extraSecurity = false,
  OutboundInfo? activeServer,
  ServiceMode mode = ServiceMode.tun,
  ConnectionStatus status = const Connected(),
  bool light = false,
  bool highContrast = true,
  bool userReduceMotion = true,
  bool systemReduceMotion = false,
}) async {
  debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
  tester.view.physicalSize = Size(width, width == 320 ? 568 : 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({'luma_design': design.name, if (!simple) 'luma_simple_interface': false});
  final t = (await tester.runAsync(AppLocale.ru.build))!;
  final container = ProviderContainer(
    overrides: [
      translationsProvider.overrideWith((ref) => t),
      appliedServiceModeProvider.overrideWithValue(mode),
      activeProxyCardProvider.overrideWith(() => _Card(extraSecurity, activeServer)),
      activeProxyNotifierProvider.overrideWith(_Proxy.new),
      connectionHealthProvider.overrideWith((ref) => null),
      connectionNotifierProvider.overrideWith(() => Session(status)),
      activeProfileProvider.overrideWith(() => _Active(empty, subscription)),
      profilesNotifierProvider.overrideWith(() => _Profiles(subscription, singleConfig)),
      if (!realSheets) bottomSheetsNotifierProvider.overrideWith(_Sheets.new),
      hasAnyProfileProvider.overrideWith((ref) => Stream.value(!empty)),
      profileProxyListProvider(
        'first',
      ).overrideWith((ref) => Future.value(const [(tag: '🇸🇪 Stockholm', type: 'vless', transport: null)])),
      proxiesOverviewNotifierProvider.overrideWith(_Proxies.new),
      statsNotifierProvider.overrideWith(_Stats.new),
      ConfigOptions.killSwitchHoldToStop.overrideWithValue(hold),
      orbitCitiesProvider.overrideWith(
        (ref) => [
          OrbitCity.moscow,
          const OrbitCity('Helsinki', 'Хельсинки', 'FI', 24.93, 60.16),
          const OrbitCity('Berlin', 'Берлин', 'DE', 13.4, 52.52),
          const OrbitCity('Stockholm', 'Стокгольм', 'SE', 18, 59),
        ],
      ),
    ],
  );
  addTearDown(container.dispose);
  final sheets = container.listen(bottomSheetsNotifierProvider, (_, _) {});
  addTearDown(sheets.close);
  await container.read(sharedPreferencesProvider.future);
  await container.read(Preferences.reduceAnimations.notifier).update(userReduceMotion);
  final router = GoRouter(
    navigatorKey: realSheets ? rootNavKey : null,
    initialLocation: '/home',
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (_, _, shell) =>
            MyAdaptiveLayout(navigationShell: shell, isMobileBreakpoint: true, showProfilesAction: true),
        branches: [
          StatefulShellBranch(
            routes: [GoRoute(name: 'home', path: '/home', builder: (_, _) => const HomePage())],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                name: 'settings',
                path: '/settings',
                builder: (_, _) => const Scaffold(body: InterfaceModeTile()),
              ),
            ],
          ),
        ],
      ),
    ],
  );
  addTearDown(router.dispose);
  if (resolveEffectiveDesign) {
    await tester.pumpWidget(const MaterialApp(home: SizedBox(key: ValueKey('theme_breakpoint'))));
  }
  final appTheme = AppTheme(
    light ? AppThemeMode.light : AppThemeMode.dark,
    null,
    design: resolveEffectiveDesign
        ? DesignPicker.effectiveDesign(
            tester.element(find.byKey(const ValueKey('theme_breakpoint'))),
            container.read(Preferences.design),
          )
        : design,
  );
  await tester.pumpWidget(
    RepaintBoundary(
      key: const ValueKey('capture'),
      child: UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          debugShowCheckedModeBanner: false,
          routerConfig: router,
          locale: const Locale('ru'),
          supportedLocales: const [Locale('ru')],
          localizationsDelegates: appLocalizationsDelegates,
          theme: light ? appTheme.lightTheme(null) : appTheme.darkTheme(null),
          builder: (c, ch) => MediaQuery(
            data: MediaQuery.of(c).copyWith(
              highContrast: highContrast,
              disableAnimations: systemReduceMotion,
              textScaler: TextScaler.linear(scale),
            ),
            child: BlizzardPresentation(child: ch!),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> tapChoice(WidgetTester tester, String id) async {
  final sheet = find.byType(BottomSheet);
  final row = find.descendant(of: sheet, matching: find.byKey(ValueKey(id)));
  final scrollable = find.descendant(
    of: sheet,
    matching: find.byWidgetPredicate((widget) => widget is Scrollable && widget.axisDirection == AxisDirection.down),
  );
  await tester.scrollUntilVisible(row, 100, scrollable: scrollable);
  await tap(tester, row);
}

const gib = 1024 * 1024 * 1024;

Future<RemoteProfileEntity> storedSubscription({String? userInfo}) async {
  final dir = await Directory.systemTemp.createTemp('simple-cabinet');
  final db = Db(NativeDatabase.memory());
  try {
    final parser = ProfileParser(
      userAgent: 'LumaTest',
      coreFetch: (link, identity, {required cancel}) async => FetchUrlResponse(
        statusCode: 200,
        headers: [
          HttpHeader(name: 'profile-title', value: 'Akonit Premium'),
          HttpHeader(
            name: 'subscription-userinfo',
            value: userInfo ?? 'upload=${2 * gib}; download=${10 * gib}; total=${100 * gib}; expire=1893456000',
          ),
          HttpHeader(name: 'support-url', value: 'https://help.example.org'),
          HttpHeader(name: 'profile-web-page-url', value: 'https://portal.example.org'),
        ],
        body: 'vless://test'.codeUnits,
      ),
    );
    final result = await parser
        .addRemote(
          id: 'first',
          url: 'https://example.org/sub/private-path',
          tempFilePath: '${dir.path}/profile.tmp',
          userOverride: null,
        )
        .run();
    await db.into(db.profileEntries).insert(result.match((failure) => throw failure, (row) => row));
    final saved = (await db.select(db.profileEntries).getSingle()).toEntity() as RemoteProfileEntity;
    return saved.copyWith(active: true);
  } finally {
    await db.close();
    await dir.delete(recursive: true);
  }
}

void main() {
  for (final state in const <ConnectionStatus>[
    Waiting(),
    NoAvailableProxies(),
    HotReloading(),
    Disconnected(ConnectionFailure.invalidConfig()),
    Connecting(),
    Disconnecting(),
  ]) {
    testWidgets('Orbit keeps subscription choice above the home indicator during $state', (tester) async {
      tester.view.padding = const FakeViewPadding(top: 47, bottom: 34);
      tester.view.viewPadding = const FakeViewPadding(top: 47, bottom: 34);
      addTearDown(tester.view.resetPadding);
      addTearDown(tester.view.resetViewPadding);
      await mount(tester, status: state, design: LumaDesign.orbit, highContrast: false);
      final action = find.byKey(const ValueKey('simple_config'));
      expect(action.hitTestable(), findsOneWidget);
      expect(tester.getBottomRight(action).dy, lessThanOrEqualTo(844 - 34));
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('Open the active subscription from simple Home with persisted provider headers', (tester) async {
    final subscription = (await tester.runAsync(storedSubscription))!;
    final c = await mount(tester, subscription: subscription);
    expect(find.text('Akonit Premium'), findsOneWidget);
    await tap(tester, find.byKey(const ValueKey('simple_subscription')));
    final stats = find.byKey(const ValueKey('simple_subscription_scroll'));
    expect(stats, findsOneWidget);
    expect(find.textContaining('private-path'), findsNothing);
    expect(find.text('Это устройство'), findsNothing);
    expect((c.read(profilesNotifierProvider.notifier) as _Profiles).chosen, isNull);
    expect((c.read(connectionNotifierProvider.notifier) as Session).toggles, 0);
    await tap(tester, find.byType(CloseButton));
    expect(stats, findsNothing);
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.byType(SimpleHome), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Connected selectors show the country and service with concise VoiceOver labels', (tester) async {
    final stored = (await tester.runAsync(
      () => storedSubscription(userInfo: 'upload=0; download=0; total=100; expire=0'),
    ))!;
    final profile = stored.copyWith(userOverride: const UserOverride(name: 'Личный'));
    final c = await mount(tester, subscription: profile);
    final t = c.read(translationsProvider).requireValue;
    final labels = t.pages.settings.general.interfaceMode;
    final location = find.byKey(const ValueKey('simple_location'));
    final subscription = find.byKey(const ValueKey('simple_subscription'));
    Finder inRow(Finder row, Finder target) => find.descendant(of: row, matching: target);

    await tester.ensureVisible(subscription);
    await tester.pumpAndSettle();
    expect(inRow(location, find.text('Финляндия')), findsOneWidget);
    expect(inRow(location, find.byType(IPCountryFlag)), findsOneWidget);
    expect(tester.widget<SimpleLatency>(inRow(location, find.byType(SimpleLatency))).delayMs, 24);
    expect(inRow(subscription, find.text('Akonit Premium')), findsOneWidget);
    expect(inRow(subscription, find.text(t.pages.profiles.cabinet.stats.perpetual)), findsOneWidget);
    expect(inRow(subscription, find.byIcon(Icons.layers_outlined)), findsOneWidget);

    for (final (row, action, value, extra) in [
      (location, labels.location, 'Финляндия', 'Хельсинки'),
      (subscription, labels.subscription, 'Akonit Premium', 'Личный'),
    ]) {
      final chevron = inRow(row, find.byIcon(Icons.chevron_right_rounded));
      expect(chevron, findsOneWidget);
      expect(tester.getCenter(chevron).dy, closeTo(tester.getCenter(row).dy, 1));
      expect(inRow(row, find.textContaining(action)), findsNothing);
      expect(inRow(row, find.textContaining(extra)), findsNothing);
      final node = tester.getSemantics(row).getSemanticsData();
      expect(node.label.split('\n').where((label) => label == action), hasLength(1));
      expect(node.label, contains(value));
      expect(node.label, isNot(contains(extra)));
      expect(node.hasAction(SemanticsAction.tap), isTrue);
    }
    await tap(tester, location);
    final sheet = find.byType(BottomSheet);
    expect(inRow(sheet, find.text('Akonit Premium')), findsOneWidget);
    expect(inRow(sheet, find.textContaining('Личный')), findsNothing);
    expect(inRow(sheet, find.textContaining('Хельсинки')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Connected location falls back to the city without a flag when the country is unknown', (tester) async {
    await mount(
      tester,
      activeServer: OutboundInfo(
        tag: 'Unknown',
        ipinfo: IpInfo(city: 'Тестовый город'),
      ),
    );
    final row = find.byKey(const ValueKey('simple_location'));
    expect(find.descendant(of: row, matching: find.text('Тестовый город')), findsOneWidget);
    expect(find.descendant(of: row, matching: find.byType(IPCountryFlag)), findsNothing);
    expect(find.descendant(of: row, matching: find.byIcon(Icons.public_rounded)), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('Only display names are simplified', () {
    expect(simpleName('Berlin | VLESS TCP REALITY', 'server'), 'Berlin');
    expect(simpleName('vless://test@example.invalid', 'server'), 'server');
    expect(simpleName('TCP Reality', 'server'), 'server');
    expect(simpleName('Дом', 'server'), 'Дом');
  });
  for (final saved in [LumaDesign.aurora, LumaDesign.orbit]) {
    testWidgets('Compact iOS overrides saved ${saved.name} and Pro for the session', (tester) async {
      final c = await mount(tester, design: saved, simple: false, resolveEffectiveDesign: true);
      final home = find.byType(SimpleHome);
      expect(home, findsOneWidget);
      expect(BlizzardEligibility.designOf(tester.element(home)), LumaDesign.spectrum);
      expect(c.read(Preferences.design), saved);
      expect(c.read(simpleModeProvider), isFalse);
      expect(find.byType(BlizzardDock), findsNothing);
      expect(find.byKey(const ValueKey('simple_settings')), findsNothing);
      expect(find.byKey(const ValueKey('luma_mark_azimuth')), findsOneWidget);
      expect((c.read(connectionNotifierProvider.notifier) as Session).toggles, 0);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
  for (final design in LumaDesign.values) {
    testWidgets('Compact ${design.name} 320pt at 200% keeps one control and both selectors', (tester) async {
      final c = await mount(tester, width: 320, scale: 2, design: design);
      expect(find.textContaining('Хельсинки'), design == LumaDesign.spectrum ? findsOneWidget : findsNothing);
      expect(find.text('Финляндия'), findsOneWidget);
      expect(find.byKey(const ValueKey('home_quick_settings')), findsNothing);
      expect(find.textContaining('VLESS'), findsNothing);
      expect(find.byKey(const ValueKey('home_connection_button')), findsOneWidget);
      await tap(tester, find.byKey(const ValueKey('simple_location')));
      expect(find.textContaining('REALITY'), findsNothing);
      expect(find.text('Rule only'), findsNothing);
      final proxies = c.read(proxiesOverviewNotifierProvider.notifier) as _Proxies;
      await tapChoice(tester, 'Berlin | VLESS TCP REALITY');
      expect(proxies.chosen, 'Berlin | VLESS TCP REALITY');
      await tap(tester, find.byKey(const ValueKey('simple_config')));
      final profiles = c.read(profilesNotifierProvider.notifier) as _Profiles;
      await tapChoice(tester, 'second');
      expect(profiles.chosen, isNull);
      await tap(tester, find.byKey(const ValueKey('simple_use_for_vpn')));
      expect(profiles.chosen, 'second');
      await tap(tester, find.byKey(const ValueKey('home_connection_button')));
      expect((c.read(connectionNotifierProvider.notifier) as Session).toggles, 1);
      await tester.ensureVisible(find.byKey(const ValueKey('simple_location')));
      expect(find.text('Подключитесь для выбора'), findsOneWidget);
      expect(find.byType(SimpleLatency), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('The same power button starts and stops through the existing notifier', (tester) async {
    final c = await mount(tester, status: const Disconnected());
    final button = find.byKey(const ValueKey('home_connection_button'));
    expect(find.text('VPN выключен'), findsOneWidget);
    await tap(tester, button);
    expect(find.text('VPN подключён'), findsOneWidget);
    await tap(tester, button);
    expect(find.text('VPN выключен'), findsOneWidget);
    expect((c.read(connectionNotifierProvider.notifier) as Session).toggles, 2);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Duplicate cities keep different full tags and a failed switch keeps the sheet open', (tester) async {
    final c = await mount(tester);
    final watch = c.listen(proxiesOverviewNotifierProvider, (_, _) {});
    addTearDown(watch.close);
    final proxies = c.read(proxiesOverviewNotifierProvider.notifier) as _Proxies;
    proxies.main.items.add(
      OutboundInfo(
        tag: 'Berlin 2 VLESS',
        ipinfo: IpInfo(countryCode: 'DE', city: 'Berlin'),
      ),
    );
    await tap(tester, find.byKey(const ValueKey('simple_location')));
    expect(find.text('Берлин · 2'), findsOneWidget);
    proxies.fail = true;
    await tap(tester, find.text('Берлин · 1'));
    expect(find.text(c.read(translationsProvider).requireValue.pages.proxies.switchFailed), findsOneWidget);
    expect(proxies.main.selected, _server.tag);
    proxies.fail = false;
    await tap(tester, find.text('Берлин · 1'));
    expect(proxies.chosen, 'Berlin 2 VLESS');
    expect(find.byType(BottomSheet), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('An accepted location closes the sheet before the stream confirms its selection', (tester) async {
    final c = await mount(tester);
    await tap(tester, find.byKey(const ValueKey('simple_location')));
    final proxies = c.read(proxiesOverviewNotifierProvider.notifier) as _Proxies;
    final pending = proxies.pendingSelection = Completer<bool>();
    await tester.tap(find.text('Берлин'));
    await tester.pump();
    expect(proxies.chosen, 'Berlin | VLESS TCP REALITY');

    final replacement = OutboundGroup(
      tag: proxies.main.tag,
      selected: proxies.main.selected,
      items: proxies.main.items,
    );
    proxies.replaceMainGroup(replacement);
    await tester.pump();
    expect(proxies.mainGroup?.selected, _server.tag);
    pending.complete(true);
    await tester.pumpAndSettle();

    expect(find.byType(BottomSheet), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('No subscription offers import, no fake location or power button', (tester) async {
    final c = await mount(tester, empty: true, status: const Disconnected());
    expect(find.text('Добавить подписку'), findsOneWidget);
    expect(find.byKey(const ValueKey('home_connection_button')), findsNothing);
    expect(find.byKey(const ValueKey('simple_location')), findsNothing);
    await tap(tester, find.byKey(const ValueKey('simple_primary')));
    expect((c.read(bottomSheetsNotifierProvider.notifier) as _Sheets).imports, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('The header plus opens the normal import action', (tester) async {
    final c = await mount(tester);
    await tap(tester, find.byKey(const ValueKey('simple_import')));
    expect((c.read(bottomSheetsNotifierProvider.notifier) as _Sheets).imports, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  for (final viaSelector in [false, true]) {
    testWidgets('Simple import via ${viaSelector ? "VPN picker" : "plus"} reaches the same manual form', (
      tester,
    ) async {
      await mount(tester, realSheets: true, status: const Disconnected());
      if (viaSelector) {
        await tap(tester, find.byKey(const ValueKey('simple_config')));
        await tap(tester, find.byKey(const ValueKey('simple_add_subscription')));
      } else {
        await tap(tester, find.byKey(const ValueKey('simple_import')));
      }
      expect(find.byType(AddProfileOptions), findsOneWidget);
      expect(find.byKey(const ValueKey('free')), findsNothing);
      expect(find.byKey(const ValueKey('help')), findsNothing);
      expect(find.byKey(const ValueKey('add_by_qr_code_button')), findsOneWidget);
      expect(find.byKey(const ValueKey('add_from_other_device_button')), findsNothing);
      await tap(tester, find.byKey(const ValueKey('add_manually_button')));
      expect(find.byType(AddProfileManual), findsOneWidget);
      expect(find.byType(TextFormField), findsNWidgets(2));
      await tap(tester, find.byType(BackButton));
      expect(find.byType(AddProfileOptions), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('Spectrum location uses one flush smoked-glass surface and a 40-point close control', (tester) async {
    await mount(tester, design: LumaDesign.spectrum, highContrast: false);
    await tap(tester, find.byKey(const ValueKey('simple_location')));
    final sheets = find.byType(BottomSheet);
    final blur = find.descendant(of: sheets, matching: find.byType(BackdropFilter));
    expect(blur, findsOneWidget);
    final clip = tester.widget<ClipRRect>(find.ancestor(of: blur, matching: find.byType(ClipRRect)).first);
    expect(clip.borderRadius, const BorderRadius.vertical(top: Radius.circular(SpectrumSheet.radius)));
    final close = find.descendant(of: sheets, matching: find.byType(BlizzardSheetCloseButton));
    expect(tester.getSize(close), const Size.square(SpectrumSheet.closeDiameter));
    await tap(tester, close);
    expect(sheets, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final (state, title, subtitle, wave, glyph) in const [
    (Disconnected(), 'Тишина', 'VPN выключен', EclipseWave.off, Icons.power_settings_new_rounded),
    (Connecting(), 'Импульс', 'Подключаем VPN…', EclipseWave.pending, Icons.close_rounded),
    (Connected(), 'Поток', 'VPN подключён', EclipseWave.on, Icons.power_settings_new_rounded),
    (Disconnecting(), 'Затухание', 'Отключаем VPN…', EclipseWave.pending, Icons.power_settings_new_rounded),
    (
      Disconnected(ConnectionFailure.invalidConfig()),
      'Нет связи',
      'Нет подключения',
      EclipseWave.off,
      Icons.refresh_rounded,
    ),
    (NoAvailableProxies(), 'Нет серверов', 'Нет доступных серверов', EclipseWave.off, Icons.power_settings_new_rounded),
  ]) {
    testWidgets('Eclipse shows $title with its VPN status, wave and glyph', (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      const channel = CoreInterfaceMobile.methodChannel;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'vpn_connected_since');
        return DateTime.now().subtract(const Duration(minutes: 42)).millisecondsSinceEpoch;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await mount(tester, design: LumaDesign.spectrum, status: state, highContrast: false);
      expect(find.text(title), findsOneWidget);
      expect(find.text(subtitle), findsOneWidget);
      expect(tester.widget<DesignScene>(find.byType(DesignScene)).wave, wave);
      expect(find.byIcon(glyph), findsOneWidget);
      final timer = find.byKey(const ValueKey('eclipse_session_time'));
      expect(timer, state is Connected ? findsOneWidget : findsNothing);
      if (state is Connected) {
        expect(tester.getCenter(timer).dy, closeTo(tester.getCenter(find.text(subtitle)).dy, 1));
      } else {
        expect(find.byType(SimpleLatency), findsNothing);
      }
      if (state is Disconnected && state.connectionFailure != null) {
        final retry = tester.getTopLeft(find.text('Повторить')).dy;
        final help = tester.getTopLeft(find.text('Проверьте интернет или смените локацию')).dy;
        final details = tester.getTopLeft(find.text('Детали ошибки')).dy;
        expect(retry, lessThan(help));
        expect(help, lessThan(details));
      }
      if (state is NoAvailableProxies) {
        expect(find.text('Отключить'), findsOneWidget);
        expect(find.text('Проверка подключения'), findsOneWidget);
        expect(tester.widget<Icon>(find.byIcon(glyph)).color, BlizzardPalette.warning);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
  testWidgets('Rapid Eclipse transitions keep one active card and hide stale latency after an error', (tester) async {
    final c = await mount(tester, design: LumaDesign.spectrum, userReduceMotion: false);
    final session = c.read(connectionNotifierProvider.notifier) as Session;
    for (final state in const [
      Connecting(),
      Connected(),
      Disconnecting(),
      Connected(),
      Disconnected(ConnectionFailure.invalidConfig()),
      Connected(),
      Disconnected(ConnectionFailure.invalidConfig()),
    ]) {
      session.publish(state);
      await tester.pump(const Duration(milliseconds: 35));
      expect(tester.takeException(), isNull);
    }
    await tester.pumpAndSettle();
    final location = find.byKey(const ValueKey('simple_location'));
    expect(location, findsOneWidget);
    expect(find.descendant(of: location, matching: find.text('Финляндия')), findsOneWidget);
    expect(find.descendant(of: location, matching: find.byType(SimpleLatency)), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('One configuration keeps subscription stats accessible and hides the configuration switcher', (
    tester,
  ) async {
    await mount(tester, singleConfig: true);
    expect(find.byKey(const ValueKey('simple_subscription')), findsOneWidget);
    expect(find.byKey(const ValueKey('simple_config')), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('Proxy is never presented as VPN', (tester) async {
    await mount(tester, mode: ServiceMode.proxy, light: true);
    expect(find.text('Прокси включён'), findsOneWidget);
    expect(find.textContaining('Выбран прокси'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  for (final mode in [ServiceMode.proxy, ServiceMode.systemProxy]) {
    for (final (state, subtitle) in const [(Connecting(), 'Подключение…'), (Disconnecting(), 'Отключение…')]) {
      testWidgets('Spectrum uses a neutral status during $state in $mode', (tester) async {
        await mount(tester, design: LumaDesign.spectrum, mode: mode, status: state);
        final status = find.byKey(const ValueKey('simple_connection_status'));
        expect(find.descendant(of: status, matching: find.text(subtitle)), findsOneWidget);
        expect(find.descendant(of: status, matching: find.textContaining('VPN')), findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }
  testWidgets('Unknown status checks the VPN status before a connect action is offered', (tester) async {
    final c = await mount(tester, status: const VpnStatusUnavailable('internal'));
    expect(find.text('Статус VPN недоступен'), findsOneWidget);
    expect(find.text('Проверить снова'), findsOneWidget);
    expect(find.text('internal'), findsNothing);
    expect(find.byKey(const ValueKey('home_connection_button')), findsNothing);
    await tap(tester, find.byKey(const ValueKey('simple_primary')));
    final session = c.read(connectionNotifierProvider.notifier) as Session;
    expect(session.statusChecks, 1);
    expect(session.toggles, 0);
    expect(find.text('VPN выключен'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('Failure offers a real retry without reporting a stale location or latency', (tester) async {
    final c = await mount(tester, status: const Disconnected(ConnectionFailure.invalidConfig()));
    expect(find.text('Нет подключения'), findsOneWidget);
    expect(find.text('Повторить'), findsOneWidget);
    expect(find.textContaining('Хельсинки'), findsNothing);
    expect(find.byType(SimpleLatency), findsNothing);
    await tap(tester, find.byKey(const ValueKey('home_connection_button')));
    expect((c.read(connectionNotifierProvider.notifier) as Session).toggles, 1);
    expect(find.text('VPN подключён'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('Offline locations can be browsed without switching a server or starting the VPN', (tester) async {
    final c = await mount(tester, status: const Disconnected());
    expect(find.text('Подключитесь для выбора'), findsOneWidget);
    expect(find.byType(IPCountryFlag), findsNothing);
    await tap(tester, find.byKey(const ValueKey('simple_location')));
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.byKey(const ValueKey('🇸🇪 Stockholm')), findsOneWidget);
    await tap(tester, find.byKey(const ValueKey(('simple_location_favorite', '🇸🇪 Stockholm'))));
    expect(c.read(sharedPreferencesProvider).requireValue.getStringList('simple_location_favorites.first'), [
      // SHA-256 of the UTF-8 bytes for 'first\u0000🇸🇪 Stockholm'.
      'cbe83ec56affe1f2c43616126fe0267fcb591bc447a7436b79367d47f53ad487',
    ]);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.byType(SimpleLatency), findsNothing);
    expect((c.read(connectionNotifierProvider.notifier) as Session).toggles, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('Extra Security shows the final hop flag and its measured latency', (tester) async {
    await mount(tester, extraSecurity: true);
    expect(find.text('Швеция'), findsOneWidget);
    expect(find.textContaining('Хельсинки'), findsNothing);
    expect(tester.widget<IPCountryFlag>(find.byType(IPCountryFlag)).countryCode, 'SE');
    final latency = tester.widget<SimpleLatency>(find.byType(SimpleLatency));
    expect(latency.delayMs, 370);
    expect(latency.showBars, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  void expectOrbitAboveLens(WidgetTester tester) {
    final scene = find.byType(DesignScene);
    final orbit = tester.widget<DesignScene>(scene);
    final destination = orbit.destination!;
    final frame = tester.getRect(scene);
    final lensTop = tester.getTopLeft(find.byKey(const ValueKey('simple_connection_lens'))).dy;
    final titleBottom = tester.getBottomLeft(find.byKey(const ValueKey('simple_connection_status'))).dy;
    final camera = GlobeCamera(frame.size, orbit.origin, destination, 0);
    expect(frame.top + camera.center.dy - camera.radius, greaterThan(titleBottom + 12));
    for (final city in [orbit.origin, destination]) {
      expect(frame.top + camera.project(city).dy + 10, lessThan(lensTop));
    }
  }

  testWidgets('Orbit keeps both Moscow–Helsinki route pins above the lens at 390pt', (tester) async {
    await mount(tester, design: LumaDesign.orbit, highContrast: false);
    expectOrbitAboveLens(tester);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Orbit keeps both route pins clear of the lens while scrolling at 320pt and 200%', (tester) async {
    tester.view.padding = const FakeViewPadding(top: 47, bottom: 34);
    await mount(tester, design: LumaDesign.orbit, highContrast: false, width: 320, scale: 2);
    expectOrbitAboveLens(tester);
    final scene = find.byType(DesignScene);
    final lens = find.byKey(const ValueKey('simple_connection_lens'));
    final scroll = Scrollable.of(tester.element(lens)).position;
    final sceneTop = tester.getTopLeft(scene).dy;
    final lensTop = tester.getTopLeft(lens).dy;
    expect(scroll.maxScrollExtent, greaterThan(0));
    final offset = scroll.maxScrollExtent.clamp(0, 40).toDouble();
    scroll.jumpTo(offset);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(scene).dy, closeTo(sceneTop - offset, .01));
    expect(tester.getTopLeft(lens).dy, closeTo(lensTop - offset, .01));
    expectOrbitAboveLens(tester);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('System Reduce Motion keeps the scene still and preserves the cancellation action', (tester) async {
    final c = await mount(
      tester,
      design: LumaDesign.orbit,
      status: const Connecting(),
      highContrast: false,
      userReduceMotion: false,
      systemReduceMotion: true,
    );
    expect(tester.widget<DesignScene>(find.byType(DesignScene)).reduceMotion, isTrue);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tap(tester, find.byKey(const ValueKey('home_connection_button')));
    expect((c.read(connectionNotifierProvider.notifier) as Session).toggles, 1);
    expect(find.text('VPN выключен'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('Protected stop still requires a hold', (tester) async {
    final c = await mount(tester, hold: true);
    final power = find.byKey(const ValueKey('home_connection_button'));
    final press = await tester.startGesture(tester.getCenter(power));
    await tester.pump(const Duration(milliseconds: 500));
    expect((c.read(connectionNotifierProvider.notifier) as Session).toggles, 0);
    await tester.pump(const Duration(milliseconds: 1200));
    await press.up();
    await tester.pumpAndSettle();
    expect((c.read(connectionNotifierProvider.notifier) as Session).toggles, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
