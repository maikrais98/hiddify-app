import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/router/adaptive_layout/blizzard_dock.dart';
import 'package:hiddify/core/router/adaptive_layout/shell_route_action.dart';
import 'package:hiddify/core/theme/app_theme_mode.dart';
import 'package:hiddify/core/theme/blizzard_theme.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:material_ui/material_ui.dart';

final _indicator = find.byKey(const ValueKey('dock_selection_indicator'));

void main() {
  for (final design in LumaDesign.values) {
    for (final direction in TextDirection.values) {
      testWidgets('${design.name} dock stretches, reverses and follows the shell route in $direction', (tester) async {
        final isRtl = direction == TextDirection.rtl;
        final labels = (await tester.runAsync((isRtl ? AppLocale.fa : AppLocale.ru).build))!;
        final homeLabel = labels.pages.home.title;
        final settingsLabel = labels.pages.settings.title;
        final reduced = ValueNotifier(false);
        addTearDown(reduced.dispose);

        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        await tester.binding.setSurfaceSize(isRtl ? const Size(320, 700) : const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final router = GoRouter(
          initialLocation: '/home',
          routes: [
            StatefulShellRoute.indexedStack(
              builder: (context, state, shell) => Scaffold(
                body: shell,
                bottomNavigationBar: BlizzardDock(
                  actions: [
                    ShellRouteAction(Icons.home_outlined, homeLabel),
                    ShellRouteAction(Icons.settings_outlined, settingsLabel),
                  ],
                  selectedIndex: shell.currentIndex,
                  onDestinationSelected: (index) => shell.goBranch(index),
                ),
              ),
              branches: [
                StatefulShellBranch(
                  routes: [
                    GoRoute(
                      path: '/home',
                      name: 'home',
                      builder: (_, _) => const Center(child: Text('/home')),
                      routes: [
                        GoRoute(path: 'proxies', name: 'proxies', builder: (_, _) => const Text('/home/proxies')),
                        GoRoute(
                          path: 'profiles',
                          name: 'mobileProfiles',
                          builder: (_, _) => const Text('/home/profiles'),
                        ),
                        GoRoute(path: 'profile-details/:id', builder: (_, _) => const Text('/home/profile-details')),
                      ],
                    ),
                  ],
                ),
                StatefulShellBranch(
                  routes: [
                    GoRoute(
                      path: '/settings',
                      builder: (_, _) => const Center(child: Text('/settings')),
                    ),
                  ],
                ),
              ],
            ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(
          MaterialApp.router(
            routerConfig: router,
            theme: ThemeData.dark().copyWith(
              extensions: [BlizzardEligibility(mode: AppThemeMode.dark, applied: true, design: design)],
            ),
            builder: (context, child) => ValueListenableBuilder(
              valueListenable: reduced,
              builder: (context, reduceMotion, _) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(isRtl ? 2 : 1),
                  highContrast: true,
                  reduceMotion: reduceMotion,
                ),
                child: Directionality(textDirection: direction, child: child!),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(UiKitView), findsNothing);
        expect(_indicator, findsOneWidget);

        Finder tab(int index) => find.byKey(ValueKey('blizzard_bottom_dock_tab_$index'));
        final home = tab(0);
        final settings = tab(1);
        final start = tester.getRect(_indicator);
        expect(start, tester.getRect(home));
        expect(tester.getSize(home).width, greaterThanOrEqualTo(44));
        expect(tester.getSize(settings).width, greaterThanOrEqualTo(44));

        await tester.tap(settings);
        await tester.pump();
        expect(find.text('/settings'), findsOneWidget);
        expect(
          tester.getSemantics(settings),
          isSemantics(
            label: settingsLabel,
            isButton: true,
            isSelected: true,
            hasSelectedState: true,
            hasTapAction: true,
          ),
        );
        expect(tester.getRect(_indicator), start);
        await tester.pump(const Duration(milliseconds: 100));
        final stretched = tester.getRect(_indicator);
        expect(stretched.width, greaterThan(start.width));
        expect(stretched.center.dx.compareTo(start.center.dx), isRtl ? -1 : 1);

        await tester.tap(home);
        await tester.pump();
        expect(find.text('/home'), findsOneWidget);
        expect(
          tester.getSemantics(home),
          isSemantics(label: homeLabel, isButton: true, isSelected: true, hasSelectedState: true, hasTapAction: true),
        );
        expect(tester.getRect(_indicator), stretched);
        await tester.pumpAndSettle();
        expect(tester.getRect(_indicator), start);

        await tester.tap(settings);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        reduced.value = true;
        await tester.pump();
        expect(tester.getRect(_indicator), tester.getRect(settings));
        await tester.tap(home);
        await tester.pump();
        expect(tester.getRect(_indicator), tester.getRect(home));
        expect(tester.getRect(_indicator), start);

        for (final nested in ['proxies', 'profiles', 'profile-details/1']) {
          router.go('/home/$nested');
          await tester.pumpAndSettle();
          expect(find.text('/home/${nested.split('/').first}'), findsOneWidget);
          expect(tester.getRect(_indicator), tester.getRect(home));
          await tester.tap(settings);
          await tester.pumpAndSettle();
          expect(find.text('/settings'), findsOneWidget);
          await tester.tap(home);
          await tester.pumpAndSettle();
          expect(find.text('/home/${nested.split('/').first}'), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }
}
