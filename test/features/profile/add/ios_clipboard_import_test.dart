import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/features/profile/add/widgets/fix_btns.dart';
import 'package:hiddify/features/profile/notifier/profile_notifier.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late Translations t;
  setUpAll(() async => t = await AppLocale.ru.build());
  for (final width in [320.0, 390.0]) {
    testWidgets('iOS paste fallback requires confirmation and leaves the sheet on cancel at $width pt', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 844);
      addTearDown(() {
        debugDefaultTargetPlatformOverride = null;
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.view.resetViewInsets();
      });
      final messenger = tester.binding.defaultBinaryMessenger;
      final notifier = _AddProfile();
      final container = ProviderContainer(
        overrides: [
          addProfileNotifierProvider.overrideWith(() => notifier),
          translationsProvider.overrideWith((_) => t),
        ],
      );
      addTearDown(container.dispose);
      container.listen(addProfileNotifierProvider, (_, _) {});
      await container.read(translationsProvider.future);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(3.2)),
              child: child!,
            ),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  child: const Text('Open sheet'),
                  onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    builder: (_) => Consumer(
                      builder: (_, ref, _) =>
                          TextButton(onPressed: () => addFromClipboard(ref), child: const Text('Paste')),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      final permissionDenied = PlatformException(code: 'paste-denied');
      Object? reply;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method != 'Clipboard.getData') return null;
        expect(call.arguments, Clipboard.kTextPlain);
        if (reply case final PlatformException error) throw error;
        return reply;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));

      await tester.tap(find.text('Open sheet'));
      await tester.pumpAndSettle();
      final paste = find.text('Paste');
      final add = find.widgetWithText(TextButton, t.common.add);
      final cancel = find.widgetWithText(TextButton, t.common.cancel);
      final field = find.byType(TextField);
      const syntheticText = '  {"outbounds":[]}\n';

      for (final unavailable in [
        null,
        {'text': ' \n\t'},
        permissionDenied,
      ]) {
        reply = unavailable;
        await tester.tap(paste);
        await tester.pumpAndSettle();
        expect(field, findsOneWidget);
        final decoration = tester.widget<TextField>(field).decoration!;
        expect(decoration.hintText, t.pages.profiles.addFrom.clipboardProfile);
        expect(decoration.labelText, isNull);
        expect(tester.widget<TextButton>(add).onPressed, isNull);
        expect(notifier.inputs, isEmpty);
        await tester.enterText(field, syntheticText);
        tester.view.viewInsets = const FakeViewPadding(bottom: 370);
        await tester.pumpAndSettle();
        for (final action in [cancel, add]) {
          expect(action.hitTestable(), findsOneWidget);
          expect(tester.getBottomLeft(action).dy, lessThanOrEqualTo(474));
        }
        expect(notifier.inputs, isEmpty);
        await tester.tap(cancel);
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
        expect(field, findsNothing);
        expect(paste.hitTestable(), findsOneWidget);
        expect(notifier.inputs, isEmpty);
      }

      await tester.tap(paste);
      await tester.pumpAndSettle();
      await tester.enterText(field, ' \n ');
      await tester.pump();
      expect(tester.widget<TextButton>(add).onPressed, isNull);
      await tester.enterText(field, syntheticText);
      await tester.pump();
      expect(notifier.inputs, isEmpty);
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(notifier.inputs, [syntheticText]);
      expect(field, findsNothing);

      reply = {'text': syntheticText};
      await tester.tap(paste);
      await tester.pumpAndSettle();
      expect(field, findsNothing);
      expect(notifier.inputs, [syntheticText, syntheticText]);
      expect(tester.takeException(), isNull);
    });
  }
}

class _AddProfile extends AddProfileNotifier {
  final inputs = <String>[];

  @override
  AsyncValue<Unit?> build() => const AsyncData(null);

  @override
  Future<void> addClipboard(String rawInput) async => inputs.add(rawInput);
}
