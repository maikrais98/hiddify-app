import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hiddify/core/localization/fallback_localizations.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_presentation.dart';
import 'package:hiddify/features/connection/model/connection_status.dart';
import 'package:hiddify/features/connection/notifier/connection_notifier.dart';
import 'package:hiddify/features/crash_report/data/diagnostics_exporter.dart';
import 'package:hiddify/features/crash_report/widget/crash_report_dialog.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Connection extends ConnectionNotifier {
  @override
  Stream<ConnectionStatus> build() => Stream.value(const ConnectionStatus.disconnected());
}

class _Exporter extends DiagnosticsExporter {
  _Exporter(super.ref);

  @override
  Future<DiagnosticsReport> export({String? description, bool unencrypted = false}) async =>
      (file: File('fixture.zip'), encrypted: !unencrypted);
}

void main() {
  late Translations t;
  setUpAll(() async => t = await AppLocale.ru.build());

  for (final disposeScope in [false, true]) {
    testWidgets('Reduced motion report flow with scope disposed before close: $disposeScope', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final container = ProviderContainer(
        overrides: [
          translationsProvider.overrideWith((_) => t),
          connectionNotifierProvider.overrideWith(_Connection.new),
          diagnosticsExporterProvider.overrideWith(_Exporter.new),
        ],
      );
      var disposed = false;
      addTearDown(() {
        if (!disposed) container.dispose();
      });
      await tester.runAsync(() async {
        await container.read(sharedPreferencesProvider.future);
        await container.read(translationsProvider.future);
      });
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (context, _) => Scaffold(
              body: TextButton(
                onPressed: () =>
                    showBlizzardDialog<void>(context: context, builder: (_) => const ReportProblemDialog()),
                child: const Text('Open report'),
              ),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            routerConfig: router,
            locale: const Locale('ru'),
            supportedLocales: const [Locale('ru')],
            localizationsDelegates: appLocalizationsDelegates,
            builder: (context, child) =>
                MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: true), child: child!),
          ),
        ),
      );

      Future<void> press(String label) async {
        final finder = find.text(label).last;
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(tester.takeException(), isNull);
      }

      final r = t.dialogs.crashReport;
      await press('Open report');
      await press(r.trace.skip);
      expect(find.byType(TextField), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Синтетическое описание проблемы');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      expect(tester.takeException(), isNull);
      await press(t.common.kContinue);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(find.text(r.chooseHow), findsOneWidget);
      expect(tester.takeException(), isNull);

      await press(r.localOnly);
      expect(find.text(r.recommended), findsOneWidget);
      if (disposeScope) {
        // An app-level unmount may dispose its providers before the modal.
        container.dispose();
        disposed = true;
      } else {
        await press(t.common.done);
        expect(find.byType(ReportProblemDialog), findsNothing);
      }
      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.takeException(), isNull);
    });
  }
}
