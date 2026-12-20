import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/localization/fallback_localizations.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/preferences/general_preferences.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/core/router/adaptive_layout/design_dock.dart';
import 'package:hiddify/core/theme/app_theme.dart';
import 'package:hiddify/core/theme/app_theme_mode.dart';
import 'package:hiddify/core/theme/blizzard_theme.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_presentation.dart';
import 'package:hiddify/features/connection/data/connection_data_providers.dart';
import 'package:hiddify/features/connection/model/connection_status.dart';
import 'package:hiddify/features/connection/notifier/connection_notifier.dart';
import 'package:hiddify/features/home/orbit/design_scene.dart';
import 'package:hiddify/features/home/orbit/orbit_city.dart';
import 'package:hiddify/features/home/widget/home_page.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hiddify/features/profile/notifier/active_profile_notifier.dart';
import 'package:hiddify/features/profile/overview/profiles_notifier.dart';
import 'package:hiddify/features/proxy/active/active_proxy_notifier.dart';
import 'package:hiddify/features/proxy/model/proxy_entity.dart';
import 'package:hiddify/features/settings/widget/design_picker.dart';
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
  @override
  AsyncValue<OutboundInfo> build() => AsyncData(server);
}

class _Profile extends ActiveProfile {
  @override
  Stream<ProfileEntity?> build() =>
      Stream.value(ProfileEntity.local(id: 'test', active: true, name: 'Luma', lastUpdate: DateTime(2026)));
}

class _Profiles extends ProfilesNotifier {
  @override
  Stream<List<ProfileEntity>> build() => Stream.value([]);
}

class _Connected extends ConnectionNotifier {
  int toggles = 0;
  @override
  Stream<ConnectionStatus> build() => Stream.value(const Connected());
  @override
  Future<void> toggleConnection() async => toggles++;
}

class _Stats extends StatsNotifier {
  @override
  Stream<SystemInfo> build() => Stream.value(SystemInfo(trafficAvailable: true));
}

Future<ProviderContainer> setup(WidgetTester tester, Translations t, double width) async {
  debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final container = ProviderContainer(
    overrides: [
      translationsProvider.overrideWith((ref) => t),
      appliedServiceModeProvider.overrideWithValue(ServiceMode.tun),
      orbitCitiesProvider.overrideWith((ref) => [OrbitCity.moscow, helsinki]),
      activeProxyCardProvider.overrideWith(_Card.new),
      activeProxyNotifierProvider.overrideWith(_Proxy.new),
      connectionHealthProvider.overrideWith((ref) => null),
      connectionNotifierProvider.overrideWith(_Connected.new),
      activeProfileProvider.overrideWith(_Profile.new),
      profilesNotifierProvider.overrideWith(_Profiles.new),
      hasAnyProfileProvider.overrideWith((ref) => Stream.value(true)),
      statsNotifierProvider.overrideWith(_Stats.new),
    ],
  );
  addTearDown(container.dispose);
  await container.read(sharedPreferencesProvider.future);
  return container;
}

Widget screen(ProviderContainer container, Translations t, double scale, {bool settings = false}) =>
    UncontrolledProviderScope(
      container: container,
      child: Consumer(
        builder: (context, ref, child) {
          final design = ref.watch(Preferences.design);
          return MaterialApp(
            debugShowCheckedModeBanner: false,
            locale: const Locale('ru'),
            supportedLocales: const [Locale('ru')],
            localizationsDelegates: appLocalizationsDelegates,
            themeAnimationDuration: Duration.zero,
            theme: AppTheme(AppThemeMode.dark, null, design: design).darkTheme(null),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale), highContrast: true),
              child: BlizzardPresentation(child: child!),
            ),
            home: Scaffold(
              body: settings
                  ? ListView(
                      children: [
                        const DesignPicker(featured: true),
                        if (design == LumaDesign.orbit) const OrbitOriginTile(),
                      ],
                    )
                  : const HomePage(),
              bottomNavigationBar: design == LumaDesign.aurora
                  ? null
                  : DesignDock(design: design, labels: t, path: '/home', switchBranch: (_) {}),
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
    expect(container.read(Preferences.design), LumaDesign.aurora);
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
  for (final design in LumaDesign.values) {
    for (final width in [320.0, 390.0, 440.0]) {
      testWidgets('${design.name} connected, RU width $width, quick settings remain reachable', (tester) async {
        final t = (await tester.runAsync(AppLocale.ru.build))!;
        final container = await setup(tester, t, width);
        await container.read(Preferences.design.notifier).update(design);
        await tester.pumpWidget(screen(container, t, width == 320 ? 2 : 1));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        expect(find.byKey(const ValueKey('home_quick_settings')).hitTestable(), findsOneWidget);
        if (design != LumaDesign.aurora) {
          for (var i = 0; i < 4; i++) {
            expect(find.byKey(ValueKey('design_tab_$i')).hitTestable(), findsOneWidget);
          }
          expect(find.byType(DesignScene), findsOneWidget);
        }
        if (design == LumaDesign.orbit) expect(find.text('Москва → Хельсинки'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }
}
