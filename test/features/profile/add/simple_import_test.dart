import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart' show Unit;
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/core/theme/app_theme_mode.dart';
import 'package:hiddify/core/theme/blizzard_theme.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_presentation.dart';
import 'package:hiddify/features/profile/add/add_profile_modal.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hiddify/features/profile/notifier/profile_notifier.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final brightness in Brightness.values) {
    for (final simple in [true, false]) {
      testWidgets('Compact iOS manual import in ${brightness.name}, simple mode: $simple', (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        SharedPreferences.setMockInitialValues({'luma_simple_interface': simple});
        final t = AppLocale.en.buildSync();
        final notifier = _AddProfile();
        final container = ProviderContainer(
          overrides: [
            translationsProvider.overrideWith((ref) => t),
            addProfileNotifierProvider.overrideWith(() => notifier),
          ],
        );
        addTearDown(container.dispose);
        await container.read(sharedPreferencesProvider.future);
        final themeMode = brightness == Brightness.dark ? AppThemeMode.dark : AppThemeMode.light;
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: ThemeData(
                brightness: brightness,
                extensions: [BlizzardEligibility(mode: themeMode)],
              ),
              home: const BlizzardPresentation(child: Scaffold(body: AddProfileManual())),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final wizard = simple ? findsNothing : findsOneWidget;
        expect(find.text(t.pages.configEditor.manual.entry), wizard);
        expect(find.text(t.pages.configEditor.manual.entryHint), wizard);
        expect(find.text(t.pages.configEditor.manual.subscriptionTitle), findsOneWidget);
        expect(find.text(t.common.manually), simple ? findsNothing : findsOneWidget);
        expect(find.byType(BackButton), findsOneWidget);
        expect(find.byType(Slider), findsOneWidget);

        const url = 'https://example.com/subscription';
        final fields = find.byType(TextFormField);
        expect(fields, findsNWidgets(2));
        final add = find.widgetWithText(FilledButton, t.common.add);
        await tester.tap(add);
        await tester.pumpAndSettle();
        expect(find.text(t.pages.profileDetails.form.emptyName), findsOneWidget);
        expect(find.text(t.pages.profileDetails.form.subscriptionUrlError), findsOneWidget);
        await tester.enterText(fields.first, 'Example');
        await tester.enterText(fields.last, url);
        await tester.pumpAndSettle();
        expect(find.text(t.pages.profileDetails.form.emptyName), findsNothing);
        expect(find.text(t.pages.profileDetails.form.subscriptionUrlError), findsNothing);
        expect(add.hitTestable(), findsOneWidget);
        await tester.tap(add);
        await tester.pumpAndSettle();
        expect(notifier.submissions, [(url, 'Example')]);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }
}

class _AddProfile extends AddProfileNotifier {
  final submissions = <(String, String?)>[];

  @override
  AsyncValue<Unit?> build() => const AsyncData(null);

  @override
  Future<void> addManual({required String url, required UserOverride userOverride}) async {
    submissions.add((url, userOverride.name));
  }
}
