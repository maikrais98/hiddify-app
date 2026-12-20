import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/features/common/qr_code_dialog.dart';
import 'package:hiddify/features/settings/data/config_option_repository.dart';
import 'package:hiddify/hiddifycore/generated/v2/hcore/hcore.pb.dart';
import 'package:hiddify/hiddifycore/hiddify_core_service.dart';
import 'package:hiddify/hiddifycore/hiddify_core_service_provider.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late ProviderContainer container;
  late Translations t;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    container = ProviderContainer(
      overrides: [
        translationsProvider.overrideWith((ref) => AppLocale.en.build()),
        hiddifyCoreServiceProvider.overrideWithValue(_LanService()),
      ],
    );
    await container.read(sharedPreferencesProvider.future);
    t = await container.read(translationsProvider.future);
  });
  tearDown(() => container.dispose());

  Future<void> show(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1000, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: LocalProxyDialog())),
      ),
    );
    await tester.pumpAndSettle();
  }

  // #2597: a password set from the dialog could only be edited there, never taken off again
  testWidgets('a password set in the local proxy dialog can be removed there', (tester) async {
    await show(tester);
    final text = t.dialogs.localProxy;
    expect(container.read(ConfigOptions.localProxyAuth), isFalse);

    await tester.tap(find.text(text.setPassword));
    await tester.pumpAndSettle();
    expect(container.read(ConfigOptions.localProxyAuth), isTrue);
    expect(find.text(text.noPassword), findsNothing);
    // removing is offered only while the password is edited
    expect(find.text(text.removePassword), findsNothing);

    await tester.tap(find.byTooltip(text.edit).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(text.removePassword));
    await tester.pumpAndSettle();

    expect(container.read(ConfigOptions.localProxyAuth), isFalse);
    expect(find.text(text.noPassword), findsOneWidget);
    // the local network's port keeps asking for the same secret
    expect(container.read(ConfigOptions.lanSharingPassword), isNotEmpty);
  });

  testWidgets('editing the port offers no remove', (tester) async {
    await show(tester);
    await tester.tap(find.byTooltip(t.dialogs.localProxy.edit).first);
    await tester.pumpAndSettle();
    expect(find.text(t.dialogs.localProxy.removePassword), findsNothing);
  });

  Future<void> showLan(WidgetTester tester, {bool reduceMotion = false}) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await container.read(ConfigOptions.allowConnectionFromLan.notifier).update(true);
    await container.read(ConfigOptions.lanSharingPassword.notifier).update('test-only');
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
            child: child!,
          ),
          home: const Scaffold(body: LanSharingQrDialog()),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('LAN password and port remain editable with a whole QR above the keyboard', (tester) async {
    await showLan(tester);
    final qr = find.byKey(const ValueKey('lan_sharing_qr'));
    final text = t.dialogs.localProxy;
    final edit = find.byTooltip(text.edit);
    final save = find.byTooltip('Save');
    expect(qr, findsOneWidget);
    final qrSize = tester.getSize(qr);

    await tester.tap(edit.last);
    tester.view.viewInsets = const FakeViewPadding(bottom: 298);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).decoration?.labelText, t.dialogs.qrCode.password);
    expect(save.hitTestable(), findsOneWidget);
    expect(qr.hitTestable(), findsOneWidget);
    expect(tester.getSize(qr), qrSize);
    expect(tester.getBottomLeft(qr).dy, lessThan(tester.getTopLeft(save).dy));
    await tester.enterText(find.byType(TextField), 'new-fixture');
    await tester.pump();
    await tester.tap(save);
    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pumpAndSettle();
    expect(container.read(ConfigOptions.lanSharingPassword), 'new-fixture');

    await tester.tap(edit.first);
    tester.view.viewInsets = const FakeViewPadding(bottom: 298);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).decoration?.labelText, t.dialogs.qrCode.port);
    expect(qr.hitTestable(), findsOneWidget);
    await tester.tap(find.byTooltip('Cancel'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('LAN copy announces success after clipboard write and resets after 1400 ms', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    var pending = Completer<void>();
    var writes = 0;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method != 'Clipboard.setData') return null;
      writes++;
      await pending.future;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await showLan(tester, reduceMotion: true);
    final text = t.dialogs.localProxy;
    final button = find.widgetWithText(TextButton, text.copyLink);
    final copied = find.text(t.dialogs.qrCode.copied).hitTestable();

    for (final option in [text.telegramLink, text.fullLink]) {
      await tester.tap(button);
      await tester.pumpAndSettle();
      await tester.tap(find.text(option));
      await tester.pump();
      expect(copied, findsNothing);
      pending.complete();
      await tester.pump();
      expect(copied, findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1399));
      expect(copied, findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1));
      expect(copied, findsNothing);
      pending = Completer<void>();
    }
    expect(writes, 2);
  });
}

class _LanService extends Fake implements HiddifyCoreService {
  @override
  TaskEither<String, LANIPResponse> getLANIP() => TaskEither.right(LANIPResponse(ip: '192.0.2.10'));
}
