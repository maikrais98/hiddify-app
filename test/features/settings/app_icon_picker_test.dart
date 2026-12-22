import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/localization/fallback_localizations.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/preferences/general_preferences.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/core/theme/app_theme.dart';
import 'package:hiddify/core/theme/app_theme_mode.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:hiddify/core/theme/theme_preferences.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_presentation.dart';
import 'package:hiddify/features/home/orbit/orbit_city.dart';
import 'package:hiddify/features/settings/widget/app_icon_picker.dart';
import 'package:hiddify/features/simple/interface_mode.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class IconHost {
  String current = 'classic';
  bool supported = true;
  bool reject = false;
  bool failRead = false;
  Completer<void>? delay;
  final requests = <String>[];
  Future<Object?> handle(MethodCall method) async {
    switch (method.method) {
      case 'supportsAlternateIcons':
        return supported;
      case 'getIcon':
        if (failRead) throw PlatformException(code: 'read_error');
        return current;
      case 'setIcon':
        requests.add(method.arguments as String);
        await delay?.future;
        if (!reject) current = method.arguments as String;
        return current;
      default:
        throw MissingPluginException();
    }
  }
}

Future<ProviderContainer> mountPicker(
  WidgetTester tester,
  IconHost host, {
  double width = 390,
  double scale = 1,
  LumaDesign design = LumaDesign.aurora,
}) async {
  debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  const channel = MethodChannel('luma/app_icon');
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(channel, host.handle);
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  SharedPreferences.setMockInitialValues({'luma_design': design.name});
  final translations = (await tester.runAsync(AppLocale.ru.build))!;
  final c = ProviderContainer(
    overrides: [
      translationsProvider.overrideWith((ref) => translations),
      orbitCitiesProvider.overrideWith((ref) => [OrbitCity.moscow]),
    ],
  );
  addTearDown(c.dispose);
  await c.read(sharedPreferencesProvider.future);
  await c.read(Preferences.reduceAnimations.notifier).update(true);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: Consumer(
        builder: (context, ref, _) => MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: const Locale('ru'),
          supportedLocales: const [Locale('ru')],
          localizationsDelegates: appLocalizationsDelegates,
          theme: AppTheme(AppThemeMode.dark, null, design: ref.watch(Preferences.design)).darkTheme(null),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
            child: BlizzardPresentation(child: child!),
          ),
          home: const Scaffold(body: Column(children: [LumaMark(size: 26), InterfaceModeTile()])),
        ),
      ),
    ),
  );
  await tapPicker(tester, 'interface_mode');
  return c;
}

Future<void> tapPicker(WidgetTester tester, String key) async {
  final target = find.byKey(ValueKey(key));
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('iOS ignores an inherited light theme without overwriting the preference', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    SharedPreferences.setMockInitialValues({'theme_mode': AppThemeMode.light.name});
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final prefs = await c.read(sharedPreferencesProvider.future);
    expect(c.read(themePreferencesProvider), AppThemeMode.dark);
    await c.read(themePreferencesProvider.notifier).changeThemeMode(AppThemeMode.system);
    expect(c.read(themePreferencesProvider), AppThemeMode.dark);
    expect(prefs.getString('theme_mode'), AppThemeMode.light.name);
  });

  testWidgets('Each system icon survives design and mode changes, including return to Classic', (tester) async {
    final host = IconHost();
    final c = await mountPicker(tester, host);
    for (final icon in ['azimuth', 'moon', 'tunnel', 'classic']) {
      await tapPicker(tester, 'app_icon_$icon');
      expect(host.current, icon);
      expect(find.byKey(ValueKey('luma_mark_$icon'), skipOffstage: false), findsOneWidget);
      expect(
        find.descendant(of: find.byKey(ValueKey('app_icon_$icon')), matching: find.byIcon(Icons.check_rounded)),
        findsOneWidget,
      );
    }
    await tapPicker(tester, 'app_icon_moon');
    await tapPicker(tester, 'design_spectrum');
    await tapPicker(tester, 'pick_advanced');
    await tapPicker(tester, 'appearance_done');
    expect(c.read(simpleModeProvider), false);
    expect(c.read(Preferences.design), LumaDesign.spectrum);
    await tapPicker(tester, 'interface_mode');
    expect(host.requests, ['azimuth', 'moon', 'tunnel', 'classic', 'moon']);
    expect(
      find.descendant(of: find.byKey(const ValueKey('app_icon_moon')), matching: find.byIcon(Icons.check_rounded)),
      findsOneWidget,
    );
  });
  testWidgets('An iOS rejection keeps the actual icon and offers a retry', (tester) async {
    final host = IconHost()..reject = true;
    await mountPicker(tester, host);
    await tapPicker(tester, 'app_icon_tunnel');
    expect(host.current, 'classic');
    expect(find.textContaining('Не удалось сменить иконку'), findsOneWidget);
    expect(
      find.descendant(of: find.byKey(const ValueKey('app_icon_classic')), matching: find.byIcon(Icons.check_rounded)),
      findsOneWidget,
    );
    host.reject = false;
    await tapPicker(tester, 'app_icon_tunnel');
    expect(host.current, 'tunnel');
    expect(find.textContaining('Не удалось сменить иконку'), findsNothing);
  });
  testWidgets('Busy host allows one request and can complete after dismissal', (tester) async {
    final host = IconHost()..delay = Completer<void>();
    await mountPicker(tester, host);
    await tester.tap(find.byKey(const ValueKey('app_icon_moon')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('app_icon_tunnel')));
    expect(host.requests, ['moon']);
    Navigator.of(tester.element(find.byType(BottomSheet))).pop();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    host.delay!.complete();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('luma_mark_moon')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('Unavailable icon capability leaves design and mode reachable', (tester) async {
    final host = IconHost()..supported = false;
    final c = await mountPicker(tester, host);
    expect(find.byKey(const ValueKey('app_icon_moon')), findsNothing);
    await tapPicker(tester, 'design_orbit');
    expect(c.read(Preferences.design), LumaDesign.orbit);
    expect(host.requests, isEmpty);
  });
  testWidgets('A failed initial read can recover without a write', (tester) async {
    final host = IconHost()..failRead = true;
    await mountPicker(tester, host);
    host.failRead = false;
    await tester.tap(find.textContaining('Не удалось определить'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('app_icon_moon')), findsOneWidget);
    expect(host.requests, isEmpty);
  });
  for (final design in LumaDesign.values) {
    testWidgets('Compact RU 200% ${design.name} can switch icons and reach Done', (tester) async {
      final host = IconHost();
      await mountPicker(tester, host, width: 320, scale: 2, design: design);
      await tapPicker(tester, 'app_icon_azimuth');
      expect(host.current, 'azimuth');
      await tapPicker(tester, 'appearance_done');
      expect(find.byType(BottomSheet), findsNothing);
    });
  }
}
