import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/notification/in_app_notification_controller.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/features/kill_switch/widget/kill_switch_controls.dart';
import 'package:hiddify/features/kill_switch/widget/kill_switch_page.dart';
import 'package:hiddify/features/settings/data/config_option_repository.dart';
import 'package:hiddify/hiddifycore/core_interface/core_interface.dart';
import 'package:hiddify/hiddifycore/hiddify_core_service.dart';
import 'package:hiddify/hiddifycore/hiddify_core_service_provider.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The kill switch's row in the settings (#2942): its icon is as big as the other rows' icons, and
/// its text stays in line with theirs (#2797), off and on.
void main() {
  testWidgets('a pending policy change survives dismissal of its widget', (tester) async {
    SharedPreferences.setMockInitialValues({'kill-switch': true, 'kill-switch-allow-lan': true});
    final pending = _PendingPolicy();
    final container = ProviderContainer(
      overrides: [
        translationsProvider.overrideWith((_) => AppLocale.en.buildSync()),
        hiddifyCoreServiceProvider.overrideWithValue(_Service(pending)),
      ],
    );
    addTearDown(container.dispose);
    await container.read(sharedPreferencesProvider.future);
    await container.read(translationsProvider.future);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: Consumer(
              builder: (_, ref, _) =>
                  TextButton(onPressed: () => setKillSwitchAllowLan(ref, false), child: const Text('Change policy')),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Change policy'));
    await tester.pump();
    expect(container.read(ConfigOptions.killSwitchAllowLan), isTrue);

    await tester.pumpWidget(const SizedBox());
    pending.saved.complete();
    await tester.pump();

    expect(container.read(ConfigOptions.killSwitchAllowLan), isFalse);
    expect(tester.takeException(), isNull);
  });

  test('a rejected system change leaves Kill Switch enabled and reports the failure', () async {
    SharedPreferences.setMockInitialValues({'kill-switch': true});
    final notifications = _Notifications();
    final container = ProviderContainer(
      overrides: [
        translationsProvider.overrideWith((_) => AppLocale.en.buildSync()),
        inAppNotificationControllerProvider.overrideWithValue(notifications),
        hiddifyCoreServiceProvider.overrideWithValue(_Service()),
      ],
    );
    addTearDown(container.dispose);
    await container.read(sharedPreferencesProvider.future);
    await container.read(translationsProvider.future);

    await setKillSwitchWith(container.read, false);

    expect(container.read(ConfigOptions.killSwitch), isTrue);
    expect(notifications.error, AppLocale.en.buildSync().pages.settings.vpnPolicyUpdateFailed);
  });

  for (final on in [false, true]) {
    testWidgets('the icon is 24 and the title in line with the other rows (on: $on)', (tester) async {
      SharedPreferences.setMockInitialValues({'kill-switch': on});
      final t = await AppLocale.en.build();
      final container = ProviderContainer(overrides: [translationsProvider.overrideWith((ref) => t)]);
      addTearDown(container.dispose);
      await container.read(sharedPreferencesProvider.future);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  ListTile(leading: Icon(Icons.layers_rounded), title: Text('other')),
                  KillSwitchSection(),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final glyph = tester.widget<Icon>(find.byIcon(Icons.public_off_rounded));
      expect(glyph.size, 24);
      expect(tester.getSize(find.byIcon(Icons.public_off_rounded)), tester.getSize(find.byIcon(Icons.layers_rounded)));
      expect(tester.getTopLeft(find.text(t.pages.killSwitch.title)).dx, tester.getTopLeft(find.text('other')).dx);
      expect(
        tester.getCenter(find.byIcon(Icons.public_off_rounded)).dx,
        tester.getCenter(find.byIcon(Icons.layers_rounded)).dx,
      );
    });
  }
}

class _Service extends Fake implements HiddifyCoreService {
  _Service([CoreInterface? override]) : core = override ?? _RejectedPolicy();

  @override
  final CoreInterface core;
}

class _Notifications extends InAppNotificationController {
  String? error;

  @override
  void showErrorToast(String message) => error = message;
}

class _RejectedPolicy extends Fake implements CoreInterface {
  @override
  Future<void> killSwitchChanged({required bool on, required bool allowLan}) =>
      Future.error(PlatformException(code: 'SET_KILL_SWITCH'));
}

class _PendingPolicy extends Fake implements CoreInterface {
  final saved = Completer<void>();

  @override
  Future<void> killSwitchChanged({required bool on, required bool allowLan}) => saved.future;
}
