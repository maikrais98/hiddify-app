import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hiddify/core/analytics/analytics_controller.dart';
import 'package:hiddify/core/app_info/app_info_provider.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/model/app_info_entity.dart';
import 'package:hiddify/core/model/environment.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/core/router/bottom_sheets/bottom_sheets_notifier.dart';
import 'package:hiddify/core/router/bottom_sheets/widgets/quick_settings_modal.dart';
import 'package:hiddify/core/router/dialog/widgets/confirmation_dialog.dart';
import 'package:hiddify/core/router/go_router/go_router_notifier.dart';
import 'package:hiddify/core/theme/app_theme_mode.dart';
import 'package:hiddify/core/theme/blizzard_theme.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_presentation.dart';
import 'package:hiddify/features/about/widget/about_page.dart';
import 'package:hiddify/features/about/widget/build_versions.dart';
import 'package:hiddify/features/auto_start/notifier/auto_start_notifier.dart';
import 'package:hiddify/features/chain/model/chain_enum.dart';
import 'package:hiddify/features/chain/overview/chain_mode_button.dart';
import 'package:hiddify/features/chain/overview/chain_timeline.dart';
import 'package:hiddify/features/chain/overview/chain_timeline_header.dart';
import 'package:hiddify/features/connection/notifier/connection_notifier.dart';
import 'package:hiddify/features/log/overview/logs_page.dart';
import 'package:hiddify/features/profile/add/add_profile_modal.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hiddify/features/profile/notifier/active_profile_notifier.dart';
import 'package:hiddify/features/profile/notifier/profile_notifier.dart';
import 'package:hiddify/features/profile/overview/profiles_modal.dart';
import 'package:hiddify/features/profile/overview/profiles_notifier.dart';
import 'package:hiddify/features/settings/notifier/config_option/config_option_notifier.dart';
import 'package:hiddify/features/settings/notifier/reset_tunnel/reset_tunnel_notifier.dart';
import 'package:hiddify/features/settings/overview/sections/general_page.dart';
import 'package:hiddify/features/settings/overview/settings_page.dart';
import 'package:hiddify/features/settings/widget/psiphon_keep_server_tile.dart';
import 'package:hiddify/features/settings/widget/tun_excluded_ranges_tile.dart';
import 'package:hiddify/hiddifycore/core_interface/core_interface.dart';
import 'package:hiddify/hiddifycore/hiddify_core_service.dart';
import 'package:hiddify/hiddifycore/hiddify_core_service_provider.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(AppLocale.ru.build);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('iOS exposes app haptics next to the VPN preference without desktop actions', (tester) async {
    await _show(tester, const GeneralPage());
    final labels = AppLocale.en.buildSync().pages.settings.general;
    final toggle = find.text(labels.hapticFeedback);
    await tester.ensureVisible(toggle);
    await tester.pumpAndSettle();
    expect(find.text(labels.alwaysOnVpn), findsOneWidget);
    expect(find.text(labels.autoStart), findsNothing);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect((await SharedPreferences.getInstance()).getBool('haptic_feedback'), isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final width in [320.0, 390.0]) {
    testWidgets('Aurora Settings keeps Appearance and Diagnostics reachable at ${width.toInt()} pt and 200%', (
      tester,
    ) async {
      final t = AppLocale.ru.buildSync();
      await _show(tester, SettingsPage(), size: Size(width, 640), scale: 2, locale: AppLocale.ru);
      final general = find.text(t.pages.settings.general.title);
      expect(general.hitTestable(), findsOneWidget);
      await tester.tap(general);
      // Only wait for the route. Theme previews can keep scheduling frames.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      final appearance = find.byKey(const ValueKey('general_appearance'));
      expect(appearance, findsOneWidget);
      expect(find.text(t.pages.settings.general.themeMode), findsNothing);
      final theme = find.descendant(
        of: appearance,
        matching: find.widgetWithText(ListTile, t.pages.settings.general.locale),
      );
      await tester.ensureVisible(theme);
      await tester.pump(const Duration(milliseconds: 350));
      expect(theme.hitTestable(), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      for (var frame = 0; frame < 20 && appearance.evaluate().isNotEmpty; frame++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(appearance, findsNothing);
      final journal = find.text(t.pages.logs.title);
      await tester.scrollUntilVisible(journal, 250);
      await tester.ensureVisible(journal);
      await tester.pump();
      expect(journal.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Export closes the parent menu and dispatches each sheet action with its privacy scope', (tester) async {
    final exporter = _SettingsOptions();
    await _show(tester, SettingsPage(), options: exporter, locale: AppLocale.ru);
    final t = AppLocale.ru.buildSync();
    final labels = t.pages.settings.options.export;
    for (final (label, expected) in [
      (labels.anonymousToClipboard, (false, true)),
      (labels.anonymousToFile, (true, true)),
      (labels.allToClipboard, (false, false)),
      (labels.allToFile, (true, false)),
    ]) {
      await tester.tap(find.byIcon(Icons.more_vert_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.tap(find.text(t.common.export));
      final option = find.widgetWithText(ListTile, label);
      // MenuItemButton invokes its action after the menu closes. The sheet animation starts
      // on a subsequent frame, while the theme previews can keep scheduling frames.
      for (var frame = 0; frame < 20 && option.hitTestable().evaluate().isEmpty; frame++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.text(t.common.import), findsNothing);
      expect(option.hitTestable(), findsOneWidget);
      await tester.tap(option);
      for (var frame = 0; frame < 20 && option.evaluate().isNotEmpty; frame++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(option, findsNothing);
      expect(exporter.calls.last, expected);
    }
    expect(exporter.calls, hasLength(4));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Russian import replaces the menu and confirms before reading either source', (tester) async {
    final importer = _SettingsOptions();
    final t = AppLocale.ru.buildSync();
    final labels = t.pages.settings.options.import;
    await _show(tester, SettingsPage(), options: importer, locale: AppLocale.ru, size: const Size(320, 640), scale: 2);

    Future<void> showSheet() async {
      await tester.tap(find.byIcon(Icons.more_vert_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      final menuItem = find.widgetWithText(MenuItemButton, t.common.import);
      expect(menuItem.hitTestable(), findsOneWidget);
      await tester.tap(menuItem);
      final clipboard = find.widgetWithText(ListTile, labels.clipboard);
      for (var frame = 0; frame < 20 && clipboard.hitTestable().evaluate().isEmpty; frame++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text(t.common.export), findsNothing);
      expect(clipboard.hitTestable(), findsOneWidget);
    }

    for (final (label, accept) in [(labels.clipboard, false), (labels.clipboard, true), (labels.file, true)]) {
      final count = importer.imports.length;
      await showSheet();
      final source = find.widgetWithText(ListTile, label);
      await tester.ensureVisible(source);
      await tester.pump();
      expect(source.hitTestable(), findsOneWidget);
      await tester.tap(source);
      final confirmation = find.byType(ConfirmationDialog);
      for (var frame = 0; frame < 20 && confirmation.evaluate().isEmpty; frame++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pump(const Duration(milliseconds: 350));
      expect(confirmation, findsOneWidget);
      expect(importer.imports, hasLength(count));
      final action = find.descendant(
        of: confirmation,
        matching: find.widgetWithText(TextButton, accept ? t.common.ok : t.common.cancel),
      );
      await tester.tap(action);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(importer.imports, hasLength(count + (accept ? 1 : 0)));
    }
    expect(importer.imports, ['clipboard', 'file']);
    expect(tester.takeException(), isNull);
  });

  for (final (width, scale) in [(390.0, 1.0), (320.0, 2.0)]) {
    testWidgets('Russian chain titles fit at ${width.toInt()} pt and ${(scale * 100).toInt()}%', (tester) async {
      SharedPreferences.setMockInitialValues({'chain-status': 'extraSecurity'});
      final t = AppLocale.ru.buildSync();
      await _show(
        tester,
        const Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: [
                ChainTimelineHeader(ChainTimelineLevel.extraSecurity),
                ChainTimelineHeader(ChainTimelineLevel.mainProfile),
                ChainTimelineHeader(ChainTimelineLevel.unblocker),
              ],
            ),
          ),
        ),
        size: Size(width, 640),
        scale: scale,
        locale: AppLocale.ru,
      );
      try {
        for (final level in [
          ChainTimelineLevel.extraSecurity,
          ChainTimelineLevel.mainProfile,
          ChainTimelineLevel.unblocker,
        ]) {
          final text = find.text(level.present(t).title);
          expect(tester.renderObject<RenderParagraph>(text).didExceedMaxLines, isFalse);
        }
        final finalIp = find.text(t.pages.settings.chain.finalIp);
        expect(finalIp, findsOneWidget);
        final extraHeader = find.ancestor(of: finalIp, matching: find.byType(ChainTimelineHeader));
        expect(tester.widget<ChainTimelineHeader>(extraHeader).level, ChainTimelineLevel.extraSecurity);
        for (final button in find.byType(ChainModeButton).evaluate()) {
          final finder = find.byWidget(button.widget);
          await tester.ensureVisible(finder);
          await tester.pump();
          expect(finder.hitTestable(), findsOneWidget);
        }
        expect(find.byType(ChainModeButton), findsNWidgets(2));
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        // text_scroll's bounce pause uses an uncancellable Future.delayed.
        await tester.pump(const Duration(seconds: 2));
      }
    });
  }

  testWidgets('the Russian Psiphon subtitle fits before the next chain level at 200%', (tester) async {
    final t = AppLocale.ru.buildSync();
    await _show(
      tester,
      const Scaffold(
        body: SingleChildScrollView(
          child: Column(
            children: [
              ChainTimeline(level: ChainTimelineLevel.mainProfile, childeren: [PsiphonKeepServerTile()]),
              ChainTimeline(level: ChainTimelineLevel.filtering),
            ],
          ),
        ),
      ),
      size: const Size(320, 640),
      scale: 2,
      locale: AppLocale.ru,
    );
    final explanation = find.text(t.pages.settings.chain.psiphon.keepServerMsg);
    final next = find.text(ChainTimelineLevel.filtering.present(t).title);
    expect(tester.getBottomLeft(explanation).dy, lessThanOrEqualTo(tester.getTopLeft(next).dy));
    expect(tester.takeException(), isNull);
  });

  testWidgets('TUN ranges remain editable with the keyboard open at 200%', (tester) async {
    final t = AppLocale.ru.buildSync();
    final labels = t.pages.settings.inbound.excludedRanges;
    await _show(
      tester,
      const Scaffold(body: TunExcludedRangesTile(killSwitch: false)),
      size: const Size(320, 640),
      scale: 2,
      locale: AppLocale.ru,
    );
    await tester.tap(find.text(labels.title));
    await tester.pumpAndSettle();
    final dialog = find.byType(TunExcludedRangesDialog);
    final input = find.descendant(of: dialog, matching: find.byType(TextField));
    await tester.ensureVisible(input);
    await tester.enterText(input, 'invalid');
    tester.view.viewInsets = const FakeViewPadding(bottom: 240);
    await tester.pumpAndSettle();
    expect(find.text(labels.invalid), findsOneWidget);
    const address = '192.0.2.0/24';
    await tester.enterText(input, address);
    await tester.pumpAndSettle();
    final add = find.byTooltip(t.common.add);
    await tester.ensureVisible(add);
    expect(add.hitTestable(), findsOneWidget);
    await tester.tap(add);
    await tester.pumpAndSettle();
    final row = find.descendant(of: dialog, matching: find.widgetWithText(ListTile, address));
    expect(row, findsOneWidget);
    expect(find.widgetWithText(TextButton, t.common.close).hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Settings opens the subscription cabinet, including the empty state', (tester) async {
    final t = AppLocale.ru.buildSync();
    await _show(tester, SettingsPage(), locale: AppLocale.ru);
    final entry = find.byKey(const ValueKey('settings_cabinet'));
    await tester.ensureVisible(entry);
    // The Settings theme previews keep animating while the sheet opens.
    await tester.pump(const Duration(milliseconds: 350));
    expect(entry.hitTestable(), findsOneWidget);
    await tester.tap(entry);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(find.text(t.pages.profiles.cabinet.noSubscription), findsOneWidget);
    expect(find.text(t.pages.home.addSubscription), findsOneWidget);
  });

  testWidgets('opening an empty profile list keeps Add profile available until the sheet is dismissed', (tester) async {
    final t = AppLocale.en.buildSync();
    await _show(
      tester,
      Scaffold(
        body: Consumer(
          builder: (_, ref, _) => TextButton(
            onPressed: () => ref.read(bottomSheetsNotifierProvider.notifier).showProfilesOverview(),
            child: Text(t.pages.profiles.openProfiles),
          ),
        ),
      ),
    );
    await tester.tap(find.text(t.pages.profiles.openProfiles));
    await tester.pumpAndSettle();
    expect(find.byType(ProfilesModal), findsOneWidget);
    expect(find.widgetWithText(FilledButton, t.pages.profiles.add).hitTestable(), findsOneWidget);
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    expect(find.byType(ProfilesModal), findsNothing);
    expect(find.text(t.pages.profiles.openProfiles).hitTestable(), findsOneWidget);
  });

  testWidgets('Aurora can restore rows after hiding every Quick Settings item', (tester) async {
    SharedPreferences.setMockInitialValues({'quick_settings_items': ''});
    final t = AppLocale.en.buildSync();
    await _show(tester, const Scaffold(body: QuickSettingsModal()));
    expect(find.text(t.pages.settings.inbound.shortServiceModes.tun), findsNothing);
    await tester.tap(find.text(t.pages.home.quickSettingsCustomize));
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.pages.settings.inbound.serviceMode));
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.pages.home.quickSettingsEditDone));
    await tester.pumpAndSettle();
    expect(find.text(t.pages.settings.inbound.shortServiceModes.tun), findsOneWidget);
    expect(find.text(t.pages.home.quickSettingsCustomize), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a VPN profile reset must be confirmed and Cancel does nothing', (tester) async {
    final reset = _Reset();
    final t = AppLocale.en.buildSync();
    await _show(tester, SettingsPage(), reset: reset);
    final tile = find.widgetWithText(ListTile, t.pages.settings.resetTunnel);
    await tester.scrollUntilVisible(
      tile,
      200,
      scrollable: find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)),
    );
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(tile);
    await tester.pumpAndSettle();
    final warning = find.text(t.pages.settings.resetTunnelWarning);
    final confirm = find.widgetWithText(TextButton, t.common.reset);
    expect(warning, findsOneWidget);
    expect(tester.getTopLeft(confirm).dy, greaterThan(tester.getBottomLeft(warning).dy));
    expect(reset.calls, 0);
    await tester.tap(find.text(t.common.cancel));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(reset.calls, 0);
    await tester.tap(tile);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(confirm);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(reset.calls, 1);
  }, skip: !Platform.isMacOS && !Platform.isIOS);

  testWidgets('Add Profile shows four import rows without a free catalog or help, then validates manual input', (
    tester,
  ) async {
    await _show(tester, const Scaffold(body: _AddProfileBody()));
    final rows = [
      'add_from_clipboard_button',
      'add_from_file_button',
      'add_by_qr_code_button',
      'add_manually_button',
    ].map((key) => find.byKey(ValueKey(key))).toList();
    for (final (index, row) in rows.indexed) {
      expect(row, findsOneWidget);
      expect(tester.getSize(row).height, greaterThanOrEqualTo(52));
      if (index > 0) expect(tester.getRect(row).top, greaterThanOrEqualTo(tester.getRect(rows[index - 1]).bottom));
    }
    expect(find.byKey(const ValueKey('free')), findsNothing);
    expect(find.byKey(const ValueKey('help')), findsNothing);
    await tester.tap(rows[3]);
    await tester.pumpAndSettle();
    final inputs = find.byType(TextFormField);
    expect(inputs, findsNWidgets(2));
    await tester.enterText(inputs.last, 'invalid');
    final button = find.widgetWithText(FilledButton, 'Add');
    await tester.tap(button);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Name is required'), findsOneWidget);
    expect(find.text('Enter the full subscription link'), findsOneWidget);
    await tester.enterText(inputs.first, 'Example');
    tester.view.viewInsets = const FakeViewPadding(bottom: 240);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(button);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Name is required'), findsNothing);
    final error = find.text('Enter the full subscription link');
    expect(error.hitTestable(), findsOneWidget);
    expect(tester.getBottomLeft(error).dy, lessThanOrEqualTo(tester.getTopLeft(button).dy));
    expect(tester.takeException(), isNull);
  });

  testWidgets('log search keeps Clear Filters reachable above the keyboard at 200%', (tester) async {
    final t = AppLocale.en.buildSync();
    await _show(tester, const LogsPage(), size: const Size(320, 568), scale: 2);
    final search = find.byType(TextField).first;
    await tester.enterText(search, 'no-matching-log-entry');
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    final clear = find.widgetWithText(TextButton, t.common.reset);
    expect(tester.takeException(), isNull);
    expect(clear.hitTestable(), findsOneWidget);
    expect(tester.getBottomLeft(clear).dy, lessThanOrEqualTo(568 - 300));
    await tester.tap(clear);
    await tester.pump();
    expect(tester.widget<TextField>(search).controller!.text, isEmpty);
    expect(tester.testTextInput.isVisible, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the About source links share a panel', (tester) async {
    await _show(tester, const AboutPage());
    expect(find.text('Luma'), findsOneWidget);
    expect(find.textContaining('(1)'), findsOneWidget);
    expect(find.textContaining('6.1.0'), findsOneWidget);
    expect(find.text('Luma source code'), findsOneWidget);
    expect(find.text('Hiddify upstream source code'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Settings groups diagnostics separately from connection and app', (tester) async {
    await _show(tester, SettingsPage());
    final settings = find.byType(SettingsPage);
    final list = find.descendant(of: settings, matching: find.byType(ListView));
    expect(find.text('App'), findsOneWidget);
    expect(find.text('Connection'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Diagnostics'),
      100,
      scrollable: find.descendant(of: list, matching: find.byType(Scrollable)),
    );
    final networkCheck = find.text(AppLocale.en.buildSync().pages.networkCheck.title);
    await tester.ensureVisible(networkCheck);
    await tester.pump();
    expect(networkCheck.hitTestable(), findsOneWidget);
    await tester.tap(networkCheck);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Fixture Network Check'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Diagnostics'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

class _AddProfileBody extends ConsumerWidget {
  const _AddProfileBody();

  @override
  Widget build(BuildContext context, WidgetRef ref) => switch (ref.watch(addProfilePageNotifierProvider)) {
    AddProfilePages.options => const AddProfileOptions(),
    AddProfilePages.manual => const AddProfileManual(),
  };
}

Future<void> _show(
  WidgetTester tester,
  Widget page, {
  _Reset? reset,
  _SettingsOptions? options,
  Size size = const Size(390, 844),
  double scale = 1,
  AppLocale locale = AppLocale.en,
}) async {
  debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      translationsProvider.overrideWith((ref) => locale.buildSync()),
      analyticsControllerProvider.overrideWith(_Analytics.new),
      appInfoProvider.overrideWith(_AppInfo.new),
      autoStartNotifierProvider.overrideWith(_AutoStart.new),
      if (reset != null) ...[
        resetTunnelNotifierProvider.overrideWith(() => reset),
        hiddifyCoreServiceProvider.overrideWithValue(_Service()),
      ],
      if (options != null) configOptionNotifierProvider.overrideWith(() => options),
      coreVersionProvider.overrideWith((ref) => null),
      hasAnyProfileProvider.overrideWith((ref) => Stream.value(false)),
      profilesNotifierProvider.overrideWith(_NoProfiles.new),
      serviceRunningProvider.overrideWith((ref) => false),
    ],
  );
  addTearDown(container.dispose);
  await container.read(sharedPreferencesProvider.future);
  await container.read(analyticsControllerProvider.future);
  await container.read(appInfoProvider.future);
  await container.read(autoStartNotifierProvider.future);
  final router = GoRouter(
    navigatorKey: rootNavKey,
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => page,
        routes: [
          GoRoute(path: 'general', name: 'general', builder: (_, _) => const GeneralPage()),
          GoRoute(
            path: 'network-check',
            name: 'settingsNetworkCheck',
            builder: (_, _) => Scaffold(appBar: AppBar(title: const Text('Fixture Network Check'))),
          ),
        ],
      ),
      for (final name in [
        'subscriptionOptions',
        'autoSelect',
        'routingOptions',
        'dnsOptions',
        'inboundOptions',
        'tlsTricks',
        'advanced',
        'logs',
        'about',
        'killSwitchOptions',
        'chainOptions',
      ])
        GoRoute(path: '/$name', name: name, builder: (_, _) => const SizedBox()),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        routerConfig: router,
        theme: ThemeData.dark().copyWith(extensions: const [BlizzardEligibility(mode: AppThemeMode.dark)]),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(highContrast: true, textScaler: TextScaler.linear(scale)),
          child: BlizzardPresentation(child: child!),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

class _Analytics extends AnalyticsController {
  @override
  Future<bool> build() async => false;
}

class _NoProfiles extends ProfilesNotifier {
  @override
  Stream<List<ProfileEntity>> build() => Stream.value(const []);
}

class _AutoStart extends AutoStartNotifier {
  @override
  Future<bool> build() async => false;
}

class _AppInfo extends AppInfo {
  @override
  Future<AppInfoEntity> build() => Future.value(
    const AppInfoEntity(
      name: 'Luma',
      version: '6.1.0',
      buildNumber: '1',
      release: Release.general,
      operatingSystem: 'ios',
      operatingSystemVersion: '27.2',
      environment: Environment.dev,
    ),
  );
}

class _Reset extends ResetTunnelNotifier {
  int calls = 0;
  @override
  Future<void> run() async {
    calls++;
  }
}

class _Service extends Fake implements HiddifyCoreService {
  @override
  CoreInterface get core => _Core();
}

class _Core extends Fake implements CoreInterface {
  @override
  bool get hasVpnProfile => true;
  @override
  bool get killSwitchBySystem => true;
  @override
  bool get hasKillSwitchFirewall => false;
}

class _SettingsOptions extends ConfigOptionNotifier {
  final calls = <(bool, bool)>[];
  final imports = <String>[];

  @override
  Future<bool> build() async => true;

  @override
  Future<bool> importFromClipboard() async {
    imports.add('clipboard');
    return true;
  }

  @override
  Future<bool> importFromJsonFile() async {
    imports.add('file');
    return true;
  }

  @override
  Future<bool> exportJsonClipboard({bool excludePrivate = true}) async {
    calls.add((false, excludePrivate));
    return true;
  }

  @override
  Future<bool> exportJsonFile({bool excludePrivate = true}) async {
    calls.add((true, excludePrivate));
    return true;
  }
}
