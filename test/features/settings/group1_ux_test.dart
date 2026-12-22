import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hiddify/core/directories/directories_provider.dart';
import 'package:hiddify/core/localization/fallback_localizations.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/model/directories.dart';
import 'package:hiddify/core/model/region.dart';
import 'package:hiddify/core/notification/in_app_notification_controller.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/core/router/dialog/widgets/setting_input_dialog.dart';
import 'package:hiddify/core/router/go_router/go_router_notifier.dart';
import 'package:hiddify/core/theme/app_theme_mode.dart';
import 'package:hiddify/core/theme/blizzard_theme.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_presentation.dart';
import 'package:hiddify/features/route_rules/notifier/rule_notifier.dart';
import 'package:hiddify/features/route_rules/notifier/rules_notifier.dart';
import 'package:hiddify/features/route_rules/overview/generic_list_page.dart';
import 'package:hiddify/features/route_rules/overview/rule_page.dart';
import 'package:hiddify/features/route_rules/widget/rule_tile.dart';
import 'package:hiddify/features/route_rules/widget/setting_generic_list.dart';
import 'package:hiddify/features/settings/data/config_option_repository.dart';
import 'package:hiddify/features/settings/overview/sections/dns_options_page.dart';
import 'package:hiddify/features/settings/overview/sections/routing_options_page.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Finder _dnsLabel(String label) => find.byWidgetPredicate(
  (widget) => widget is Semantics && widget.properties.label == label && widget.excludeSemantics,
);

Finder _dnsRow(String label) => find.ancestor(of: _dnsLabel(label), matching: find.byType(ListTile));

Future<void> _reveal(WidgetTester tester, Finder target, {required Finder scrollable}) async {
  if (target.evaluate().isEmpty) {
    await tester.scrollUntilVisible(target, 150, scrollable: scrollable);
  } else {
    await tester.ensureVisible(target);
  }
  await tester.pumpAndSettle();
  expect(target.hitTestable(), findsOneWidget);
}

void main() {
  late Translations t;
  setUpAll(() async => t = await AppLocale.ru.build());
  for (final width in [320.0, 390.0, 402.0]) {
    testWidgets('large DNS list and editor keep words whole with reachable actions at $width pt', (tester) async {
      await _open(tester, size: Size(width, 874), page: const DnsOptionsPage(), scale: 3.2);
      final dns = t.pages.settings.dns;
      for (final title in [
        dns.remoteDns,
        dns.remoteDnsDomainStrategy,
        dns.directDns,
        dns.directDnsDomainStrategy,
        dns.enableFakeDns,
      ]) {
        final label = _dnsLabel(title);
        await _reveal(tester, label, scrollable: find.byType(Scrollable));
        final words = find.descendant(of: label, matching: find.byType(Text));
        expect(tester.widgetList<Text>(words).map((text) => text.data).join(' '), title);
        for (final text in tester.widgetList<Text>(words)) {
          expect(text.softWrap, isFalse);
          final fittedWord = find.ancestor(of: find.byWidget(text), matching: find.byType(FittedBox));
          expect(tester.getSize(fittedWord).width, lessThanOrEqualTo(tester.getSize(label).width));
        }
      }
      tester.state<ScrollableState>(find.byType(Scrollable)).position.jumpTo(0);
      await tester.pumpAndSettle();
      await tester.tap(_dnsLabel(dns.remoteDns));
      await tester.pumpAndSettle();
      tester.view.viewInsets = const FakeViewPadding(bottom: 370);
      await tester.pumpAndSettle();

      final dialog = find.byType(SettingInputDialog<String>);
      final word = find.descendant(of: dialog, matching: find.text('Удалённый'));
      expect(word, findsOneWidget);
      expect(tester.widget<Text>(word).softWrap, isFalse);
      final fittedWord = find.ancestor(of: word, matching: find.byType(FittedBox));
      expect(fittedWord, findsOneWidget);
      final viewport = find.descendant(of: dialog, matching: find.byType(SingleChildScrollView));
      expect(tester.getRect(viewport).contains(tester.getRect(fittedWord).center), isTrue);
      final titleSemantics = find.descendant(of: dialog, matching: _dnsLabel(dns.remoteDns));
      expect(titleSemantics, findsOneWidget);
      for (final action in [t.common.cancel, t.common.save]) {
        final button = find.widgetWithText(TextButton, action).hitTestable();
        expect(button, findsOneWidget);
        expect(tester.getBottomLeft(button).dy, lessThanOrEqualTo(504));
      }
      await tester.tap(find.widgetWithText(TextButton, t.common.cancel));
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
  for (final size in const [Size(320, 568), Size(390, 844)]) {
    testWidgets('DNS can filter, choose, save, reopen and reset at ${size.width} / 200%', (tester) async {
      final container = await _open(tester, size: size, page: const DnsOptionsPage());
      final dns = t.pages.settings.dns;
      final rows = [
        dns.remoteDns,
        dns.remoteDnsDomainStrategy,
        dns.directDns,
        dns.directDnsDomainStrategy,
        dns.enableFakeDns,
      ].map(_dnsRow).toList();
      double lastTop = 0;
      for (final row in rows) {
        await _reveal(tester, row, scrollable: find.byType(Scrollable));
        // Inspect content coordinates, including the list's current scroll position.
        final scroll = tester.state<ScrollableState>(find.byType(Scrollable)).position;
        final top = tester.getTopLeft(row).dy + scroll.pixels;
        expect(top, greaterThan(lastTop));
        lastTop = top;
      }
      tester.state<ScrollableState>(find.byType(Scrollable)).position.jumpTo(0);
      await tester.pumpAndSettle();
      await tester.tap(rows.first);
      await tester.pumpAndSettle();
      final keyboardTop = size.height - 300;
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();

      final dialog = find.byType(SettingInputDialog<String>);
      final field = find.descendant(of: dialog, matching: find.byType(TextField));
      final save = find.widgetWithText(TextButton, t.common.save);
      final cancel = find.widgetWithText(TextButton, t.common.cancel);
      final reset = find.widgetWithText(TextButton, t.common.reset);
      const preset = 'https://dns.cloudflare.com/dns-query';
      await tester.enterText(field, 'cloudflare');
      await tester.pumpAndSettle();
      final suggestion = find.widgetWithText(ListTile, preset);
      await tester.ensureVisible(suggestion);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ListTile, 'tcp://1.1.1.1'), findsNothing);
      expect(find.bySemanticsLabel(preset), findsOneWidget);
      final viewport = find.descendant(of: dialog, matching: find.byType(SingleChildScrollView));
      final visibleSuggestion = tester.getRect(suggestion).intersect(tester.getRect(viewport));
      expect(visibleSuggestion.isEmpty, isFalse);
      for (final action in [save, cancel]) {
        expect(action.hitTestable(), findsOneWidget);
        expect(tester.getBottomLeft(action).dy, lessThanOrEqualTo(keyboardTop));
        expect(tester.getSize(action).height, greaterThanOrEqualTo(44));
        expect(visibleSuggestion.overlaps(tester.getRect(action)), isFalse);
      }

      await tester.tapAt(visibleSuggestion.center);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(field).controller!.text, preset);
      expect(tester.widget<TextField>(field).controller!.selection.baseOffset, preset.length);

      const secondPreset = 'https://1.1.1.1/dns-query';
      final secondSuggestion = find.widgetWithText(ListTile, secondPreset);
      await tester.ensureVisible(secondSuggestion);
      await tester.pumpAndSettle();
      final visibleSecondSuggestion = tester.getRect(secondSuggestion).intersect(tester.getRect(viewport));
      expect(visibleSecondSuggestion.isEmpty, isFalse);
      await tester.tapAt(visibleSecondSuggestion.center);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(field).controller!.text, secondPreset);
      await tester.tap(save);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(container.read(ConfigOptions.remoteDnsAddress), secondPreset);
      final remoteDnsRow = _dnsRow(dns.remoteDns);
      expect(find.descendant(of: remoteDnsRow, matching: find.text('1.1.1.1')), findsOneWidget);

      await tester.tap(rows.first);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(field).controller!.text, secondPreset);
      const longAddress = 'https://resolver.example/with/a/long/dns-query/path/that/must/be/kept/in/full';
      await tester.enterText(field, longAddress);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(container.read(ConfigOptions.remoteDnsAddress), longAddress);
      expect(find.text('resolver.example'), findsOneWidget);

      await tester.tap(rows.first);
      await tester.pumpAndSettle();
      await tester.enterText(field, ' ');
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(find.text(t.common.invalidValue), findsOneWidget);
      await tester.tap(cancel);
      await tester.pumpAndSettle();
      expect(container.read(ConfigOptions.remoteDnsAddress), longAddress);
      await tester.tap(rows.first);
      await tester.pumpAndSettle();
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      await tester.ensureVisible(reset);
      await tester.pumpAndSettle();
      expect(reset.hitTestable(), findsOneWidget);
      await tester.tap(reset);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(find.text('tcp://8.8.8.8'), findsOneWidget);

      final directRow = _dnsRow(dns.directDns);
      await _reveal(tester, directRow, scrollable: find.byType(Scrollable));
      await tester.tap(directRow);
      await tester.pumpAndSettle();
      await tester.enterText(field, '223.5.5.5');
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      const directPreset = 'https://223.5.5.5/dns-query';
      final directSuggestion = find.widgetWithText(ListTile, directPreset);
      await tester.ensureVisible(directSuggestion);
      await tester.pumpAndSettle();
      final visibleDirectSuggestion = tester.getRect(directSuggestion).intersect(tester.getRect(viewport));
      expect(visibleDirectSuggestion.isEmpty, isFalse);
      await tester.tapAt(visibleDirectSuggestion.center);
      await tester.pumpAndSettle();
      await tester.tap(save);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(container.read(ConfigOptions.directDnsAddress), directPreset);
      expect(tester.takeException(), isNull);
    });

    testWidgets('routing Add rule and CIDR actions at ${size.width} / 200%', (tester) async {
      await _open(tester, size: size, page: const RoutingOptionsPage(routeRule: null));
      final add = find.widgetWithText(ListTile, t.pages.settings.routing.routeRule.add);
      final ruleTiles = find.byType(RuleTile);
      await tester.ensureVisible(add);
      await tester.pumpAndSettle();
      expect(add.hitTestable(), findsOneWidget);
      expect(tester.getSize(add).height, greaterThanOrEqualTo(48));
      expect(find.byType(FloatingActionButton), findsNothing);
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(find.byType(RulePage), findsOneWidget);
      expect(tester.widget<RulePage>(find.byType(RulePage)).ruleListOrder, isNull);
      final router = GoRouter.of(tester.element(find.byType(RulePage)));
      router.pop();
      await tester.pumpAndSettle();

      final bypass = find.text(BuiltinRule.bypassLan.present(t, Region.other));
      await tester.scrollUntilVisible(bypass, 150, scrollable: find.byType(Scrollable).first);
      final toggle = find.descendant(of: ruleTiles.first, matching: find.byType(Switch));
      expect(tester.getRect(add).overlaps(tester.getRect(toggle)), isFalse);
      await tester.longPress(bypass);
      await tester.pumpAndSettle();
      expect(find.text(t.pages.settings.routing.routeRule.duplicate).hitTestable(), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      await tester.tap(bypass);
      await tester.pumpAndSettle();
      final cidr = find.ancestor(
        of: find.text(RuleEnum.ipCidr.present(t)),
        matching: find.byWidgetPredicate((widget) => widget is SettingGenericList),
      );
      final expand = find.descendant(of: cidr, matching: find.byIcon(Icons.open_in_full_rounded));
      await tester.ensureVisible(expand);
      await tester.pumpAndSettle();
      await tester.tap(expand);
      await tester.pumpAndSettle();

      String? clipboard;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') clipboard = (call.arguments as Map)['text'] as String?;
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      final sheet = find.byType(BottomSheet);
      final copy = find.descendant(
        of: sheet,
        matching: find.widgetWithText(TextButton, t.pages.settings.routing.routeRule.copyAll),
      );
      final close = find.descendant(of: sheet, matching: find.byIcon(Icons.close_rounded));
      final title = find.descendant(of: sheet, matching: find.text(RuleEnum.ipCidr.present(t)));
      final copyLabel = find.descendant(of: copy, matching: find.byType(Text));
      expect(copy.hitTestable(), findsOneWidget);
      expect(close.hitTestable(), findsOneWidget);
      expect(tester.getTopLeft(copyLabel).dx, closeTo(tester.getTopLeft(title).dx, 0.1));
      expect(tester.getSize(copy).height, greaterThanOrEqualTo(44));
      expect(tester.getRect(copy).overlaps(tester.getRect(close)), isFalse);
      await tester.tap(copy);
      await tester.pumpAndSettle();
      expect(clipboard, BuiltinRule.bypassLan.rule.ipCidrs.join('\n'));
      await tester.tap(close);
      await tester.pumpAndSettle();
      expect(find.byType(RulePage), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('GitHub proxy validates through the routing menu with the keyboard open', (tester) async {
    final container = await _open(tester, size: const Size(320, 568), page: const RoutingOptionsPage(routeRule: null));
    await tester.tap(find.byIcon(Icons.more_vert_rounded));
    await tester.pumpAndSettle();
    final sheet = find.byType(BottomSheet);
    final entry = find.descendant(of: sheet, matching: find.text(t.pages.settings.routing.githubProxy));
    final scrollable = find.descendant(of: sheet, matching: find.byType(Scrollable));
    await _reveal(tester, entry, scrollable: scrollable);
    await tester.tap(entry);
    await tester.pumpAndSettle();
    final input = find.byType(TextFormField);
    final dialog = find.byType(SettingInputDialog<String>);
    final localizations = MaterialLocalizations.of(tester.element(dialog));
    final ok = find.widgetWithText(TextButton, localizations.okButtonLabel.toUpperCase());
    await tester.enterText(input, 'invalid');
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    expect(ok.hitTestable(), findsOneWidget);
    expect(tester.getBottomLeft(ok).dy, lessThanOrEqualTo(268));
    await tester.tap(ok);
    await tester.pumpAndSettle();
    expect(find.text(t.common.invalidValue), findsOneWidget);
    expect(container.read(ConfigOptions.githubProxy), isEmpty);
    await tester.enterText(input, ' https://mirror.example/path ');
    await tester.tap(ok);
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(dialog, findsNothing);
    expect(container.read(ConfigOptions.githubProxy), 'https://mirror.example/path');
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty rule value list keeps its Add action in the list', (tester) async {
    await _open(
      tester,
      size: const Size(320, 568),
      page: const GenericListPage(ruleEnum: RuleEnum.ipCidr),
    );
    final add = find.widgetWithText(ListTile, t.pages.settings.routing.routeRule.genericList.addNew);
    expect(add.hitTestable(), findsOneWidget);
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(find.byType(TextFormField), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

Future<ProviderContainer> _open(
  WidgetTester tester, {
  required Size size,
  required Widget page,
  double scale = 2,
}) async {
  debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final dir = Directory.systemTemp.createTempSync('luma-settings-');
  addTearDown(() => dir.deleteSync(recursive: true));
  final container = ProviderContainer(
    overrides: [
      translationsProvider.overrideWith((_) => AppLocale.ru.buildSync()),
      appDirectoriesProvider.overrideWith(() => _Directories(dir)),
    ],
  );
  addTearDown(container.dispose);
  await container.read(sharedPreferencesProvider.future);
  await container.read(appDirectoriesProvider.future);
  final router = GoRouter(
    navigatorKey: rootNavKey,
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => page,
        routes: [
          GoRoute(
            name: 'rule',
            path: 'rule/:orderId',
            builder: (_, state) => RulePage(ruleListOrder: int.tryParse(state.pathParameters['orderId']!)),
          ),
          GoRoute(name: 'autoSelect', path: 'auto-select', builder: (_, _) => const SizedBox()),
        ],
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        routerConfig: router,
        scaffoldMessengerKey: appScaffoldMessengerKey,
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: const [Locale('ru')],
        locale: const Locale('ru'),
        theme: ThemeData.dark().copyWith(extensions: const [BlizzardEligibility(mode: AppThemeMode.dark)]),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(highContrast: true, disableAnimations: true, textScaler: TextScaler.linear(scale)),
          child: BlizzardPresentation(child: child!),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

class _Directories extends AppDirectories {
  _Directories(this.directory);

  final Directory directory;

  @override
  Future<Directories> build() async => (baseDir: directory, workingDir: directory, tempDir: directory);
}
