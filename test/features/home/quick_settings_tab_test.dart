import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/app_info/app_info_provider.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/model/app_info_entity.dart';
import 'package:hiddify/core/model/environment.dart';
import 'package:hiddify/core/preferences/general_preferences.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/core/router/bottom_sheets/bottom_sheets_notifier.dart';
import 'package:hiddify/core/router/bottom_sheets/widgets/quick_settings_modal.dart';
import 'package:hiddify/core/theme/app_theme_mode.dart';
import 'package:hiddify/core/theme/blizzard_theme.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_presentation.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_surface.dart';
import 'package:hiddify/features/connection/model/connection_status.dart';
import 'package:hiddify/features/connection/notifier/connection_notifier.dart';
import 'package:hiddify/features/home/widget/advanced_home.dart';
import 'package:hiddify/features/home/widget/home_page.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hiddify/features/profile/notifier/active_profile_notifier.dart';
import 'package:hiddify/features/profile/overview/profiles_notifier.dart';
import 'package:hiddify/features/settings/data/config_option_repository.dart';
import 'package:hiddify/singbox/model/singbox_config_enum.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Spectrum quick mode uses its accent and only clicks when the segment changes', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    final messenger = tester.binding.defaultBinaryMessenger;
    final haptics = <Object?>[];
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') haptics.add(call.arguments);
      return null;
    });
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
      tester.view.reset();
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    });

    SharedPreferences.setMockInitialValues({});
    final t = AppLocale.en.buildSync();
    final container = ProviderContainer(overrides: [translationsProvider.overrideWith((ref) => t)]);
    addTearDown(container.dispose);
    await container.read(sharedPreferencesProvider.future);
    await container.read(Preferences.quickSettingsItems.notifier).update(['mode']);
    await container.read(ConfigOptions.serviceMode.notifier).update(ServiceMode.tun);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: ThemeData.dark().copyWith(
            extensions: const [BlizzardEligibility(mode: AppThemeMode.dark, design: LumaDesign.spectrum)],
          ),
          builder: (_, child) => BlizzardPresentation(child: child!),
          home: const Scaffold(body: QuickSettingsModal()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final segment = tester.widget<SegmentedButton<ServiceMode>>(find.byType(SegmentedButton<ServiceMode>));
    expect(segment.style?.foregroundColor?.resolve({WidgetState.selected}), LumaDesign.spectrum.accent);
    final proxy = find.text(ServiceMode.proxy.presentShort(t));
    await tester.tap(proxy);
    await tester.pumpAndSettle();
    expect(container.read(ConfigOptions.serviceMode), ServiceMode.proxy);
    await tester.tap(proxy);
    await tester.pumpAndSettle();
    expect(haptics, ['HapticFeedbackType.selectionClick']);
  });

  for (final withProfile in [false, true]) {
    testWidgets('Aurora keeps profiles and VPN recheck available at 200% (stored profile: $withProfile)', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      tester.view.physicalSize = const Size(390, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final russian = await tester.runAsync(AppLocale.ru.build);
      SharedPreferences.setMockInitialValues({'luma_simple_interface': false});
      var sheetsOpened = 0;
      var quickOpened = 0;
      var profilesOpened = 0;
      final profile = withProfile
          ? ProfileEntity.local(id: 'fixture', active: true, name: 'Локальный профиль', lastUpdate: DateTime(2026))
          : null;
      final connection = _UnavailableConnection();
      final container = ProviderContainer(
        overrides: [
          translationsProvider.overrideWith((ref) => russian!),
          hasAnyProfileProvider.overrideWith((ref) => Stream.value(withProfile)),
          activeProfileProvider.overrideWith(() => _ActiveTestProfile(profile)),
          profilesNotifierProvider.overrideWith(_NoProfiles.new),
          connectionNotifierProvider.overrideWith(() => connection),
          bottomSheetsNotifierProvider.overrideWith(
            () => _RecordingSheets(() => sheetsOpened++, () => quickOpened++, () => profilesOpened++),
          ),
        ],
      );
      addTearDown(container.dispose);
      await container.read(sharedPreferencesProvider.future);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: ThemeData.dark().copyWith(extensions: const [BlizzardEligibility(mode: AppThemeMode.dark)]),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(highContrast: true, textScaler: const TextScaler.linear(2)),
              child: BlizzardPresentation(child: child!),
            ),
            home: const AdvancedHome(),
          ),
        ),
      );
      await tester.pump();
      final quick = find.byKey(const ValueKey('home_quick_settings'));
      final plus = find.descendant(
        of: find.byKey(const ValueKey('profile_add_button')),
        matching: find.byType(IconButton),
      );
      final status = find.byWidgetPredicate(
        (widget) => widget is BlizzardSurface && widget.kind == BlizzardSurfaceKind.status,
      );
      expect(tester.getSize(status).width, 350);
      expect(tester.getSize(quick), const Size.square(48));
      expect(tester.getSize(plus), const Size.square(48));
      expect(tester.getRect(plus).left - tester.getRect(quick).right, 8);
      expect(find.text(russian!.connection.vpnStatusUnavailable), findsOneWidget);
      expect(find.text(russian.connection.failed), findsNothing);
      final retry = find.widgetWithText(FilledButton, russian.connection.checkVpnStatusAgain);
      await tester.ensureVisible(retry);
      await tester.pump();
      await tester.tap(retry);
      expect(connection.checks, 1);
      expect(connection.toggles, 0);
      await tester.tap(quick);
      expect(quickOpened, 1);
      if (profile == null) {
        final add = find.widgetWithText(FilledButton, 'Добавить подписку');
        await tester.ensureVisible(add);
        await tester.pump();
        expect(add.hitTestable(), findsOneWidget);
        await tester.tap(add);
        expect(sheetsOpened, 1);
      } else {
        final name = find.text(profile.name);
        await tester.ensureVisible(name);
        await tester.pump();
        expect(name, findsOneWidget);
        final manage = find.text(russian.pages.profiles.openProfiles);
        await tester.scrollUntilVisible(manage, 150, scrollable: find.byType(Scrollable).first);
        await tester.pump();
        expect(manage.hitTestable(), findsOneWidget);
        await tester.tap(manage);
        expect(profilesOpened, 1);
      }
      expect(tester.takeException(), isNull);
    });
  }

  // On a phone the shell's bottom navigation bar keeps the body above the system bar.
  // A wide layout (a tablet, a desktop window) has no such bar: the tab must still stand
  // on the safe area, not under the gesture bar that used to cut it in half.
  testWidgets('the quick settings tab stands on the safe area', (tester) async {
    const screen = Size(700, 900);
    const systemBar = 48.0;
    tester.view.physicalSize = screen;
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(bottom: systemBar);
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer(
      overrides: [
        translationsProvider.overrideWith((ref) => AppLocale.en.buildSync()),
        appInfoProvider.overrideWith(_AppInfo.new),
        hasAnyProfileProvider.overrideWith((ref) => Stream.value(true)),
        activeProfileProvider.overrideWith(_NoActiveProfile.new),
        profilesNotifierProvider.overrideWith(_NoProfiles.new),
      ],
    );
    addTearDown(container.dispose);
    await container.read(appInfoProvider.future);
    await container.read(sharedPreferencesProvider.future);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: HomePage()),
      ),
    );
    await tester.pump();

    final tab = find.ancestor(of: find.byIcon(Icons.arrow_drop_up_rounded), matching: find.byType(Material)).first;

    expect(tester.getBottomRight(tab).dy, screen.height - systemBar);
    // The content keeps clear of the system bar too: the gap it leaves for the tab stays under
    // the tab, so the active proxy footer is never covered by it nor drawn under the bar.
    expect(tester.getBottomRight(find.byType(CustomScrollView)).dy, screen.height - systemBar);
  });
}

class _NoActiveProfile extends _ActiveTestProfile {
  _NoActiveProfile() : super(null);
}

class _ActiveTestProfile extends ActiveProfile {
  _ActiveTestProfile(this.profile);

  final ProfileEntity? profile;

  @override
  Stream<ProfileEntity?> build() => Stream.value(profile);
}

class _AppInfo extends AppInfo {
  @override
  Future<AppInfoEntity> build() async => const AppInfoEntity(
    name: 'Hiddify',
    version: '6.0.0',
    buildNumber: '1',
    release: Release.general,
    operatingSystem: 'android',
    operatingSystemVersion: '12',
    environment: Environment.dev,
  );
}

class _UnavailableConnection extends ConnectionNotifier {
  int checks = 0;
  int toggles = 0;

  @override
  Stream<ConnectionStatus> build() => Stream.value(const VpnStatusUnavailable('VPN load failed (NEVPNError 5)'));

  @override
  Future<void> retryVpnStatus() async => checks++;

  @override
  Future<void> toggleConnection() async => toggles++;
}

class _NoProfiles extends ProfilesNotifier {
  @override
  Stream<List<ProfileEntity>> build() => Stream.value(const []);
}

class _RecordingSheets extends BottomSheetsNotifier {
  _RecordingSheets(this.onOpen, this.onQuick, this.onProfiles);

  final VoidCallback onQuick;
  final VoidCallback onProfiles;

  @override
  Future<void> showProfilesOverview() async => onProfiles();

  @override
  Future<void> showQuickSettings() async => onQuick();

  final VoidCallback onOpen;

  @override
  Future<void> showAddProfile({String? url, bool triggeredByDeepLink = false, bool paste = false}) async {
    onOpen();
  }
}
