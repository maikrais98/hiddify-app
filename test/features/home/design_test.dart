import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hiddify/core/localization/fallback_localizations.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/preferences/general_preferences.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/core/router/adaptive_layout/blizzard_dock.dart';
import 'package:hiddify/core/router/adaptive_layout/shell_route_action.dart';
import 'package:hiddify/core/router/bottom_sheets/bottom_sheets_notifier.dart';
import 'package:hiddify/core/router/dialog/dialog_notifier.dart';
import 'package:hiddify/core/theme/app_theme.dart';
import 'package:hiddify/core/theme/app_theme_mode.dart';
import 'package:hiddify/core/theme/blizzard_theme.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_native_tab_bar.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_presentation.dart';
import 'package:hiddify/features/connection/data/connection_data_providers.dart';
import 'package:hiddify/features/connection/model/connection_failure.dart';
import 'package:hiddify/features/connection/model/connection_status.dart';
import 'package:hiddify/features/connection/notifier/connection_notifier.dart';
import 'package:hiddify/features/home/orbit/design_scene.dart';
import 'package:hiddify/features/home/orbit/orbit_city.dart';
import 'package:hiddify/features/home/widget/advanced_home.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hiddify/features/profile/notifier/active_profile_notifier.dart';
import 'package:hiddify/features/profile/overview/profiles_notifier.dart';
import 'package:hiddify/features/proxy/active/active_proxy_delay_indicator.dart';
import 'package:hiddify/features/proxy/active/active_proxy_notifier.dart';
import 'package:hiddify/features/proxy/model/proxy_entity.dart';
import 'package:hiddify/features/settings/widget/app_icon_picker.dart';
import 'package:hiddify/features/settings/widget/design_picker.dart';
import 'package:hiddify/features/simple/interface_mode.dart';
import 'package:hiddify/features/simple/simple_latency.dart';
import 'package:hiddify/features/stats/notifier/stats_notifier.dart';
import 'package:hiddify/hiddifycore/generated/v2/hcore/hcore.pb.dart' show IpInfo, OutboundInfo, SystemInfo;
import 'package:hiddify/singbox/model/singbox_config_enum.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const helsinki = OrbitCity('Helsinki', 'Хельсинки', 'FI', 24.932457, 60.163804);
final server = OutboundInfo(
  tag: 'Finland',
  urlTestDelay: 32,
  type: 'VLESS',
  ipinfo: IpInfo(countryCode: 'FI', city: 'Helsinki'),
);
final localProfile = ProfileEntity.local(id: 'test', active: true, name: 'Luma', lastUpdate: DateTime(2026));

class _Card extends ActiveProxyCard {
  @override
  ActiveProxyCardData build() => ActiveProxyCardData(
    server: server,
    group: null,
    hop: null,
    chain: ChainStatus.off,
    hopMode: ChainMode.warp,
    serverStatus: StepStatus.connected,
    hopStatus: null,
    mainGroup: 'select',
    offerLowest: false,
  );
}

class _Proxy extends ActiveProxyNotifier {
  int tests = 0;

  @override
  AsyncValue<OutboundInfo> build() => AsyncData(server);

  @override
  Future<void> urlTest(String? groupTag) async => tests++;
}

class _Profile extends ActiveProfile {
  _Profile(this.profile);
  final ProfileEntity profile;

  @override
  Stream<ProfileEntity?> build() => Stream.value(profile);
}

class _Profiles extends ProfilesNotifier {
  _Profiles(this.profile);
  final ProfileEntity profile;

  @override
  Stream<List<ProfileEntity>> build() => Stream.value([profile]);

  @override
  Future<String> rawConfig(ProfileEntity profile) async => '{"outbounds": []}';
}

class _Connected extends ConnectionNotifier {
  _Connected(this.initialStatus);
  final ConnectionStatus initialStatus;
  int toggles = 0;

  @override
  Stream<ConnectionStatus> build() => Stream.value(initialStatus);

  @override
  Future<void> toggleConnection() async => toggles++;
}

class _Sheets extends BottomSheetsNotifier {
  int imports = 0;
  int profiles = 0;
  int quick = 0;

  @override
  Future<void> showAddProfile({String? url, bool triggeredByDeepLink = false, bool paste = false}) async => imports++;

  @override
  Future<void> showProfilesOverview() async => profiles++;

  @override
  Future<void> showQuickSettings() async => quick++;
}

class _Dialogs extends DialogNotifier {
  ({String type, String? message})? lastError;

  @override
  Future<bool> showExperimentalFeatureNotice() async => true;

  @override
  Future<void> showCustomAlertFromErr(({String type, String? message}) err) async => lastError = err;
}

class _Stats extends StatsNotifier {
  @override
  Stream<SystemInfo> build() => Stream.value(SystemInfo(trafficAvailable: true));
}

Future<ProviderContainer> setup(
  WidgetTester tester,
  Translations t,
  double width, {
  double height = 844,
  ConnectionStatus status = const Connected(),
  ProfileEntity? profile,
}) async {
  debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({'luma_simple_interface': false});
  final container = ProviderContainer(
    overrides: [
      translationsProvider.overrideWith((ref) => t),
      appliedServiceModeProvider.overrideWithValue(ServiceMode.tun),
      orbitCitiesProvider.overrideWith((ref) => [OrbitCity.moscow, helsinki]),
      activeProxyCardProvider.overrideWith(_Card.new),
      activeProxyNotifierProvider.overrideWith(_Proxy.new),
      connectionHealthProvider.overrideWith((ref) => null),
      connectionNotifierProvider.overrideWith(() => _Connected(status)),
      activeProfileProvider.overrideWith(() => _Profile(profile ?? localProfile)),
      profilesNotifierProvider.overrideWith(() => _Profiles(profile ?? localProfile)),
      bottomSheetsNotifierProvider.overrideWith(_Sheets.new),
      dialogNotifierProvider.overrideWith(_Dialogs.new),
      hasAnyProfileProvider.overrideWith((ref) => Stream.value(true)),
      statsNotifierProvider.overrideWith(_Stats.new),
    ],
  );
  addTearDown(container.dispose);
  await container.read(sharedPreferencesProvider.future);
  return container;
}

Widget screen(ProviderContainer container, Translations t, double scale, {bool settings = false, GoRouter? router}) =>
    UncontrolledProviderScope(
      container: container,
      child: Consumer(
        builder: (context, ref, child) {
          final design = ref.watch(Preferences.design);
          final theme = AppTheme(AppThemeMode.dark, null, design: design).darkTheme(null);
          Widget builder(BuildContext context, Widget? child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale), highContrast: scale == 2, disableAnimations: true),
            child: BlizzardPresentation(child: child!),
          );
          if (router != null) {
            return MaterialApp.router(
              routerConfig: router,
              locale: const Locale('ru'),
              supportedLocales: const [Locale('ru')],
              localizationsDelegates: appLocalizationsDelegates,
              theme: theme,
              themeAnimationDuration: Duration.zero,
              builder: builder,
            );
          }
          return MaterialApp(
            locale: const Locale('ru'),
            supportedLocales: const [Locale('ru')],
            localizationsDelegates: appLocalizationsDelegates,
            theme: theme,
            themeAnimationDuration: Duration.zero,
            builder: builder,
            home: Scaffold(
              body: settings
                  ? ListView(
                      children: [
                        const DesignPicker(featured: true),
                        if (design == LumaDesign.orbit) const OrbitOriginTile(),
                      ],
                    )
                  : const AdvancedHome(),
              bottomNavigationBar: settings
                  ? null
                  : BlizzardDock(
                      actions: [
                        ShellRouteAction(Icons.home_outlined, t.pages.home.title),
                        ShellRouteAction(Icons.settings_outlined, t.pages.settings.title),
                      ],
                      selectedIndex: 0,
                      onDestinationSelected: (_) {},
                    ),
            ),
          );
        },
      ),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Offline map starts in Moscow and resolves Helsinki without coordinates', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final cities = await container.read(orbitCitiesProvider.future);
    expect(cities.where((c) => c.id == OrbitCity.moscow.id).single.ru, 'Москва');
    expect(OrbitCity.exit(server.ipinfo, cities)?.id, helsinki.id);
  });
  test('Only a real exit city can pin the second end', () {
    expect(OrbitCity.exit(IpInfo(countryCode: 'FI'), [helsinki]), isNull);
    expect(OrbitCity.exit(server.ipinfo, [helsinki]), helsinki);
    expect(OrbitCity.exit(IpInfo(countryCode: "FI", city: "Helsinki", fromCache: true), [helsinki]), isNull);
    expect(
      OrbitCity.exit(IpInfo(city: 'Helsinki', countryCode: 'FI', latitude: 91, longitude: 10), [helsinki]),
      isNull,
    );
    expect(OrbitCity.exit(IpInfo(countryCode: 'FI', city: 'Helsinki'), [helsinki, helsinki]), isNull);
    for (final phase in [0.0, 1.57, 3.14, 4.71]) {
      const size = Size(390, 250);
      final camera = GlobeCamera(size, OrbitCity.moscow, helsinki, phase);
      final a = camera.project(OrbitCity.moscow);
      final b = camera.project(helsinki);
      expect(a.dx, greaterThan(b.dx));
      expect(a.dy, greaterThan(b.dy));
      expect(size.contains(a) && size.contains(b), isTrue);
    }
  });
  testWidgets('Switching designs persists the local selection without a connection command', (tester) async {
    final t = (await tester.runAsync(AppLocale.ru.build))!;
    final container = await setup(tester, t, 320);
    final connection = container.read(connectionNotifierProvider.notifier) as _Connected;
    await tester.pumpWidget(screen(container, t, 2, settings: true));
    await tester.pumpAndSettle();
    expect(container.read(Preferences.design), LumaDesign.spectrum);
    for (final design in [LumaDesign.spectrum, LumaDesign.orbit, LumaDesign.aurora]) {
      await tester.tap(find.byKey(const ValueKey('design_picker')));
      await tester.pumpAndSettle();
      final target = find.byKey(ValueKey('design_${design.name}'));
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
      expect(container.read(sharedPreferencesProvider).requireValue.getString('luma_design'), design.name);
      expect(container.read(Preferences.design), design);
      expect(BlizzardEligibility.designOf(tester.element(find.byType(DesignPicker))), design);
      expect(connection.toggles, 0);
    }
  });
  testWidgets('Orbit starts in Moscow. Picking a different city only updates the map', (tester) async {
    final t = (await tester.runAsync(AppLocale.ru.build))!;
    final container = await setup(tester, t, 390);
    await container.read(Preferences.design.notifier).update(LumaDesign.orbit);
    await tester.pumpWidget(screen(container, t, 1, settings: true));
    await tester.pumpAndSettle();
    expect(container.read(orbitOriginProvider).id, OrbitCity.moscow.id);
    await tester.tap(find.text('Москва'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'helsinki');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Хельсинки'));
    await tester.pumpAndSettle();
    expect(container.read(orbitOriginProvider).id, helsinki.id);
    expect(container.read(sharedPreferencesProvider).requireValue.getString('orbit_origin'), helsinki.id);
    expect((container.read(connectionNotifierProvider.notifier) as _Connected).toggles, 0);
  });
  for (final (width, height, scale) in [(320.0, 568.0, 2.0), (390.0, 844.0, 1.0)]) {
    testWidgets('Orbit city sits under the themes with Done reachable at $width/$scale', (tester) async {
      final t = (await tester.runAsync(AppLocale.ru.build))!;
      final container = await setup(tester, t, width, height: height);
      tester.view.padding = const FakeViewPadding(top: 47, bottom: 34);
      tester.view.viewPadding = const FakeViewPadding(top: 47, bottom: 34);
      await container.read(Preferences.design.notifier).update(LumaDesign.orbit);
      const iconChannel = MethodChannel('luma/app_icon');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        iconChannel,
        (call) async => switch (call.method) {
          'supportsAlternateIcons' => true,
          'getIcon' => 'classic',
          _ => null,
        },
      );
      addTearDown(() => messenger.setMockMethodCallHandler(iconChannel, null));
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const Scaffold(body: InterfaceModeTile()),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(screen(container, t, scale, router: router));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('interface_mode')));
      await tester.pumpAndSettle();

      final orbit = find.byKey(const ValueKey('design_orbit'));
      final city = find.byType(OrbitOriginTile);
      final labels = t.pages.settings.general.design;
      final hint = find.text(labels.originHint);
      final done = find.byKey(const ValueKey('appearance_done'));
      expect(find.text('${labels.origin} · Москва'), findsOneWidget);
      expect(tester.getTopLeft(city).dy, greaterThanOrEqualTo(tester.getBottomLeft(orbit).dy));
      expect(tester.getBottomLeft(city).dy, lessThanOrEqualTo(tester.getTopLeft(find.byType(AppIconPicker)).dy));
      expect(done.hitTestable(), findsOneWidget);
      await tester.ensureVisible(hint);
      await tester.pumpAndSettle();
      final body = find.ancestor(of: hint, matching: find.byType(SingleChildScrollView)).first;
      if (scale == 1) {
        final description = find.text(t.pages.settings.general.interfaceMode.full);
        expect(tester.getBottomLeft(description).dy, lessThanOrEqualTo(tester.getBottomLeft(body).dy));
      }
      expect(tester.getTopLeft(hint).dy, greaterThanOrEqualTo(tester.getTopLeft(body).dy));
      expect(tester.getBottomLeft(hint).dy, lessThanOrEqualTo(tester.getBottomLeft(body).dy));
      expect(tester.renderObject<RenderParagraph>(hint).didExceedMaxLines, isFalse);
      expect(done.hitTestable(), findsOneWidget);
      await tester.tap(done);
      await tester.pumpAndSettle();
      expect(city, findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
  for (final design in LumaDesign.values) {
    for (final width in [320.0, 390.0, 440.0]) {
      testWidgets('${design.name} connected, RU width $width, quick settings remain reachable', (tester) async {
        final t = (await tester.runAsync(AppLocale.ru.build))!;
        final shortOrbit = design == LumaDesign.orbit && width == 390;
        final container = await setup(tester, t, width, height: shortOrbit ? 740 : 844);
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(SystemChannels.platform_views, (_) async => null);
        addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform_views, null));
        await container.read(Preferences.design.notifier).update(design);
        await tester.pumpWidget(screen(container, t, width == 320 ? 2 : 1));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        if (width == 320) {
          for (var i = 0; i < 2; i++) {
            expect(find.byKey(ValueKey('blizzard_bottom_dock_tab_$i')).hitTestable(), findsOneWidget);
          }
          expect(find.byKey(const ValueKey('blizzard_bottom_dock_tab_2')), findsNothing);
        } else {
          final dock = tester.widget<BlizzardNativeTabBar>(find.byType(BlizzardNativeTabBar));
          expect(dock.titles, [t.pages.home.title, t.pages.settings.title]);
          expect(dock.tint, design.accent);
        }
        expect(find.byType(DesignScene), design != LumaDesign.aurora && width != 320 ? findsOneWidget : findsNothing);
        if (design == LumaDesign.orbit && width != 320) {
          final sceneFinder = find.byType(DesignScene);
          final scene = tester.widget<DesignScene>(sceneFinder);
          final exit = scene.destination!;
          final power = find.byKey(const ValueKey('home_connection_button'));
          void expectArcAbovePower() {
            final sky = tester.getRect(sceneFinder);
            final powerTop = tester.getTopLeft(power).dy;
            for (final phase in [0.0, math.pi / 2, 3 * math.pi / 2]) {
              final camera = GlobeCamera(sky.size, scene.origin, exit, phase);
              expect(sky.top + camera.project(scene.origin).dy + 10, lessThan(powerTop));
              expect(sky.top + camera.project(exit).dy + 10, lessThan(powerTop));
            }
          }

          expectArcAbovePower();
          if (shortOrbit) {
            final originalTop = tester.getTopLeft(power).dy;
            await tester.drag(find.byType(CustomScrollView), const Offset(0, -72));
            await tester.pumpAndSettle();
            expect(tester.getTopLeft(power).dy, lessThan(originalTop));
            expectArcAbovePower();
          }
        }
        expect(find.text('Москва → Хельсинки'), findsOneWidget);
        expect(find.text(t.pages.settings.general.interfaceMode.vpnConnected), findsOneWidget);
        expect(find.textContaining(RegExp(r'32\s*мс')), findsOneWidget);
        final quick = find.byKey(const ValueKey('home_quick_settings'));
        if (width != 320) {
          await tester.scrollUntilVisible(quick, 96);
          await tester.pumpAndSettle();
        }
        expect(quick.hitTestable(), findsOneWidget);
        await tester.tap(quick);
        expect((container.read(bottomSheetsNotifierProvider.notifier) as _Sheets).quick, 1);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }

  testWidgets('Server destination pushes over Home and can return before testing latency', (tester) async {
    final t = (await tester.runAsync(AppLocale.ru.build))!;
    final container = await setup(tester, t, 390);
    final router = GoRouter(
      initialLocation: '/home',
      routes: [
        GoRoute(
          name: 'home',
          path: '/home',
          builder: (_, _) => const AdvancedHome(),
          routes: [
            GoRoute(
              name: 'proxies',
              path: 'proxies',
              builder: (_, _) => Scaffold(appBar: AppBar(), body: const Text('Server route fixture')),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(screen(container, t, 1, router: router));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('advanced_servers')));
    await tester.pumpAndSettle();
    expect(find.text('Server route fixture'), findsOneWidget);
    expect(router.canPop(), isTrue);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    final latency = find.byKey(const ValueKey('advanced_latency'));
    await tester.ensureVisible(latency);
    await tester.tap(latency);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('advanced_latency_sheet')), findsOneWidget);
    await tester.tap(find.descendant(of: find.byType(ActiveProxyDelayIndicator), matching: find.byType(InkWell)));
    await tester.pumpAndSettle();
    expect((container.read(activeProxyNotifierProvider.notifier) as _Proxy).tests, 1);
    expect(tester.takeException(), isNull);
  });

  final cabinetProfiles = [
    localProfile,
    ProfileEntity.remote(
      id: 'remote-fixture',
      active: true,
      name: 'Test subscription',
      url: 'https://example.com/sub',
      lastUpdate: DateTime(2026),
    ),
  ];
  for (final profile in cabinetProfiles) {
    testWidgets('Profile ${profile.id} opens the read-only cabinet and retains management', (tester) async {
      final t = (await tester.runAsync(AppLocale.ru.build))!;
      final container = await setup(tester, t, 390, profile: profile);
      await tester.pumpWidget(screen(container, t, 1));
      await tester.pumpAndSettle();

      final row = find.byKey(const ValueKey('advanced_subscription'));
      expect(find.descendant(of: row, matching: find.text(profile.name)), findsOneWidget);
      await tester.ensureVisible(row);
      await tester.tap(row);
      await tester.pumpAndSettle();
      final cabinet = find.byKey(const ValueKey('simple_subscription_scroll'));
      expect(cabinet, findsOneWidget);
      expect(find.byKey(ValueKey(profile.id)), findsOneWidget);
      final sheets = container.read(bottomSheetsNotifierProvider.notifier) as _Sheets;
      expect(sheets.profiles, 0);
      Navigator.of(tester.element(cabinet)).pop();
      await tester.pumpAndSettle();

      final manage = find.widgetWithText(TextButton, t.pages.profiles.openProfiles);
      await tester.scrollUntilVisible(manage, 96);
      await tester.pumpAndSettle();
      await tester.tap(manage);
      expect(sheets.profiles, 1);
    });
  }

  testWidgets('Failed start leaves error details, retry and import reachable at 200%', (tester) async {
    final t = (await tester.runAsync(AppLocale.ru.build))!;
    const failure = ConnectionFailure.invalidConfig('Fixture failure');
    final container = await setup(tester, t, 320, height: 568, status: const Disconnected(failure));
    await tester.pumpWidget(screen(container, t, 2));
    await tester.pumpAndSettle();
    expect(find.text(t.pages.settings.general.interfaceMode.connectionFailed), findsOneWidget);
    expect(find.text('Москва → Хельсинки'), findsNothing);

    final details = find.widgetWithText(TextButton, t.connection.errorDetails);
    await tester.scrollUntilVisible(details, 80);
    await tester.pumpAndSettle();
    expect(details.hitTestable(), findsOneWidget);
    await tester.tap(details);
    expect((container.read(dialogNotifierProvider.notifier) as _Dialogs).lastError, failure.present(t));

    final retry = find.byKey(const ValueKey('home_connection_button'));
    await tester.scrollUntilVisible(retry, 80);
    await tester.pumpAndSettle();
    expect(retry.hitTestable(), findsOneWidget);
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect((container.read(connectionNotifierProvider.notifier) as _Connected).toggles, 1);

    final add = find.descendant(
      of: find.byKey(const ValueKey('profile_add_button')),
      matching: find.byType(IconButton),
    );
    await tester.tap(add);
    expect((container.read(bottomSheetsNotifierProvider.notifier) as _Sheets).imports, 1);
    await tester.tap(find.byKey(const ValueKey('home_interface_modes')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('pick_advanced')), findsOneWidget);
    Navigator.of(tester.element(find.byKey(const ValueKey('pick_advanced')))).pop();
    await tester.pumpAndSettle();

    final latency = find.byKey(const ValueKey('advanced_latency'));
    await tester.scrollUntilVisible(latency, 96);
    await tester.pumpAndSettle();
    expect(latency.hitTestable(), findsOneWidget);
    expect(tester.widget<SimpleLatency>(find.byType(SimpleLatency)).delayMs, isNull);
    await tester.tap(latency);
    await tester.pumpAndSettle();
    expect(find.text(t.dialogs.keepTags.offline), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
