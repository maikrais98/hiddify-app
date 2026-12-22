import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/theme/app_theme_mode.dart';
import 'package:hiddify/core/theme/blizzard_theme.dart';
import 'package:hiddify/core/widget/adaptive_menu.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_presentation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('Compact action sheet scrolls, cancels, and dismisses before dispatch', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    addTearDown(tester.view.reset);
    final actions = <int>[];
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: ThemeData.dark().copyWith(extensions: const [BlizzardEligibility(mode: AppThemeMode.dark)]),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2)),
            child: BlizzardPresentation(child: child!),
          ),
          home: Scaffold(
            body: AdaptiveMenu(
              sheetTitle: 'Menu',
              items: [
                for (var i = 0; i < 10; i++)
                  AdaptiveMenuItem(
                    title: 'Action $i',
                    destructive: i == 9,
                    onTap: () {
                      expect(find.byType(BottomSheet), findsNothing);
                      actions.add(i);
                    },
                  ),
              ],
              builder: (context, open, child) => TextButton(onPressed: open, child: const Text('Open')),
              child: null,
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    expect(actions, isEmpty);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final last = find.text('Action 9');
    await tester.ensureVisible(last);
    await tester.pumpAndSettle();
    await tester.tap(last.hitTestable());
    await tester.pumpAndSettle();
    expect(actions, [9]);
    expect(tester.takeException(), isNull);
  });
}
