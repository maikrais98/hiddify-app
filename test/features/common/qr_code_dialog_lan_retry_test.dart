import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:hiddify/core/localization/fallback_localizations.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/model/constants.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/core/theme/app_theme_mode.dart';
import 'package:hiddify/core/theme/blizzard_theme.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_presentation.dart';
import 'package:hiddify/features/common/qr_code_dialog.dart';
import 'package:hiddify/hiddifycore/generated/v2/hcore/hcore.pb.dart';
import 'package:hiddify/hiddifycore/hiddify_core_service.dart';
import 'package:hiddify/hiddifycore/hiddify_core_service_provider.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const host = '192.0.2.10';
  const port = 18080;
  late Translations t;
  setUpAll(() async => t = await AppLocale.ru.build());

  for (final size in const [Size(320, 568), Size(390, 844), Size(402, 874)]) {
    testWidgets('LAN retry enables QR and copying in the same dialog at ${size.width} / 200%', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({
        'allow-connection-from-lan': true,
        'lan-sharing-port': port,
        'lan_sharing_password': '',
      });
      final service = _LanService();
      final container = ProviderContainer(
        overrides: [translationsProvider.overrideWith((_) => t), hiddifyCoreServiceProvider.overrideWithValue(service)],
      );
      addTearDown(container.dispose);
      await container.read(sharedPreferencesProvider.future);

      final clipboard = <String>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboard.add((call.arguments as Map)['text'] as String);
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            locale: const Locale('ru'),
            supportedLocales: const [Locale('ru')],
            localizationsDelegates: appLocalizationsDelegates,
            theme: ThemeData.dark().copyWith(extensions: const [BlizzardEligibility(mode: AppThemeMode.dark)]),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2), disableAnimations: true),
              child: BlizzardPresentation(child: child!),
            ),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () =>
                      showBlizzardDialog<void>(context: context, builder: (_) => const LanSharingQrDialog()),
                  child: const Text('Open LAN'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open LAN'));
      await tester.pumpAndSettle();

      final dialog = find.byType(LanSharingQrDialog);
      final originalDialog = tester.element(dialog);
      final missing = _wholeLabel(t.dialogs.qrCode.noLocalNetwork);
      final status = find.byKey(const ValueKey('lan_lookup_status'));
      final qr = find.byKey(const ValueKey('lan_sharing_qr'));
      final retry = find.ancestor(of: _wholeLabel(t.connection.health.retry), matching: find.byType(TextButton));
      final copy = find.widgetWithText(TextButton, t.dialogs.localProxy.copyLink);

      expect(service.calls, 1);
      expect(missing, findsOneWidget);
      expect(tester.getSize(status).width, greaterThan(QrCodeDialogConst.qrBoxSize));
      for (final text in [
        t.dialogs.qrCode.noLocalNetwork,
        t.dialogs.qrCode.noLocalNetworkHint,
        t.connection.health.retry,
      ]) {
        final label = _wholeLabel(text);
        final words = find.descendant(of: label, matching: find.byType(Text));
        expect(tester.widgetList<Text>(words).map((word) => word.data).join(' '), text);
        expect(tester.widgetList<Text>(words).every((word) => word.softWrap == false), isTrue);
      }
      expect(tester.getSemantics(status), isSemantics(label: t.dialogs.qrCode.noLocalNetwork, isLiveRegion: true));
      expect(qr, findsNothing);
      expect(tester.widget<TextButton>(copy).onPressed, isNull);
      expect(find.text('127.0.0.1'), findsNothing);
      await tester.ensureVisible(retry);
      await tester.pumpAndSettle();
      expect(retry.hitTestable(), findsOneWidget);
      expect(tester.getSize(retry).shortestSide, greaterThanOrEqualTo(44));
      expect(find.bySemanticsLabel(t.connection.health.retry), findsOneWidget);
      await tester.tap(retry);
      await tester.pump();

      expect(service.calls, 2);
      expect(retry, findsNothing);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(tester.getSize(status).width, QrCodeDialogConst.qrBoxSize);
      expect(tester.getSemantics(status), isSemantics(label: t.pages.proxies.checkingIp, isLiveRegion: true));
      expect(qr, findsNothing);
      expect(tester.widget<TextButton>(copy).onPressed, isNull);
      expect(clipboard, isEmpty);

      service.retry.complete(LANIPResponse(ip: host));
      await tester.pumpAndSettle();
      expect(tester.element(dialog), same(originalDialog));
      expect(service.calls, 2);
      expect(missing, findsNothing);
      expect(retry, findsNothing);
      expect(qr, findsOneWidget);
      final qrSize = tester.getSize(qr);
      expect(qrSize.width, qrSize.height);
      expect(qrSize.width, lessThanOrEqualTo(QrCodeDialogConst.qrBoxSize));
      expect(find.descendant(of: qr, matching: find.byType(CustomPaint)), findsOneWidget);
      expect(find.text(host), findsOneWidget);
      expect(tester.getSemantics(status), isSemantics(label: '${t.dialogs.qrCode.ip}: $host', isLiveRegion: true));
      expect(tester.widget<TextButton>(copy).onPressed, isNotNull);
      await tester.ensureVisible(copy);
      await tester.pumpAndSettle();
      await tester.tap(copy);
      await tester.pumpAndSettle();
      await tester.tap(find.text(t.dialogs.localProxy.fullLink));
      await tester.pumpAndSettle();
      expect(clipboard, ['socks://$host:$port#${QrCodeDialogConst.lanProfileName}']);
      expect(tester.takeException(), isNull);
    });
  }
}

Finder _wholeLabel(String label) => find.byWidgetPredicate(
  (widget) => widget is Semantics && widget.properties.label == label && widget.excludeSemantics,
);

class _LanService extends Fake implements HiddifyCoreService {
  final retry = Completer<LANIPResponse>();
  int calls = 0;

  @override
  TaskEither<String, LANIPResponse> getLANIP() {
    calls++;
    return calls == 1
        ? TaskEither.right(LANIPResponse(ip: '127.0.0.1'))
        : TaskEither(() async => Right(await retry.future));
  }
}
