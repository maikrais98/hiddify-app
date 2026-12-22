import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/localization/fallback_localizations.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/features/log/data/log_data_providers.dart';
import 'package:hiddify/features/log/data/log_path_resolver.dart';
import 'package:hiddify/features/log/overview/logs_modals.dart';
import 'package:hiddify/features/log/overview/logs_overview_notifier.dart';
import 'package:hiddify/features/log/overview/logs_overview_state.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

class _Logs extends LogsOverviewNotifier {
  @override
  LogsOverviewState build() => const LogsOverviewState(minLevel: Level.WARNING);
}

void main() {
  late Translations t;
  setUpAll(() async => t = await AppLocale.ru.build());

  for (final scale in [1.0, 2.0]) {
    testWidgets('Recent logs actions fit a 390-point Russian sheet at $scale×', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            translationsProvider.overrideWith((_) => t),
            logsOverviewNotifierProvider.overrideWith(_Logs.new),
            logPathResolverProvider.overrideWithValue(LogPathResolver(Directory.systemTemp)),
          ],
          child: MaterialApp(
            locale: const Locale('ru'),
            supportedLocales: const [Locale('ru')],
            localizationsDelegates: appLocalizationsDelegates,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () =>
                      showModalBottomSheet<void>(context: context, builder: (_) => const LogsRecentModal()),
                  child: const Text('Open share options'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open share options'));
      await tester.pumpAndSettle();

      final copy = find.ancestor(
        of: find.text(t.common.addToClipboard),
        matching: find.byWidgetPredicate((widget) => widget is FilledButton),
      );
      final save = find.ancestor(
        of: find.text(t.pages.logs.exportToFile),
        matching: find.byWidgetPredicate((widget) => widget is OutlinedButton),
      );
      final sheet = tester.getRect(find.byType(LogsRecentModal));
      for (final button in [copy, save]) {
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        expect(button.hitTestable(), findsOneWidget);
        expect(tester.getRect(button).right, lessThanOrEqualTo(sheet.right));
      }
      expect(tester.takeException(), isNull);
    });
  }
}
