import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/features/profile/data/profile_parser.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hiddify/features/profile/overview/profiles_notifier.dart';
import 'package:hiddify/features/profile/overview/remove_inactive_profiles_dialog.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final now = DateTime(2026, 11, 9);
  final lastUpdate = DateTime(2026, 11);

  RemoteProfileEntity remote(String id, {SubscriptionInfo? subInfo}) =>
      ProfileEntity.remote(
            id: id,
            active: false,
            name: id,
            url: 'https://example.com/$id',
            lastUpdate: lastUpdate,
            subInfo: subInfo,
          )
          as RemoteProfileEntity;

  SubscriptionInfo info({int used = 0, int total = 100, DateTime? expire}) =>
      SubscriptionInfo(upload: 0, download: used, total: total, expire: expire ?? DateTime(2027));

  Map<String, InactiveReason> reasons(List<ProfileEntity> profiles, [Map<String, DateTime> failing = const {}]) => {
    for (final item in findInactiveProfiles(profiles, failing, now)) item.profile.id: item.reason,
  };

  test('lists expired and used-up subscriptions', () {
    expect(
      reasons([
        remote('ok', subInfo: info()),
        remote('expired', subInfo: info(expire: DateTime(2026, 10))),
        remote('used', subInfo: info(used: 100)),
        remote('both', subInfo: info(used: 100, expire: DateTime(2026, 10))),
      ]),
      {'expired': InactiveReason.expired, 'used': InactiveReason.noTraffic, 'both': InactiveReason.expired},
    );
  });

  test('unlimited traffic and no subscription info are active', () {
    expect(
      reasons([
        remote(
          'unlimited',
          subInfo: info(used: 1 << 40, total: ProfileParser.infiniteTrafficThreshold + 1),
        ),
        remote('noInfo'),
        ProfileEntity.local(id: 'local', active: false, name: 'local', lastUpdate: lastUpdate),
      ]),
      isEmpty,
    );
  });

  test('a subscription failing to update counts only once updates gave up', () {
    expect(
      reasons(
        [remote('gaveUp'), remote('recent'), remote('recovered')],
        {
          'gaveUp': DateTime(2026, 11, 2),
          'recent': DateTime(2026, 11, 8),
          // updated again after it began to fail
          'recovered': DateTime(2026, 10),
        },
      ),
      {'gaveUp': InactiveReason.updateFailing},
    );
  });

  testWidgets('the removal dialog scrolls and returns only checked IDs at 320 pt and 200% text', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final translations = (await tester.runAsync(AppLocale.en.build))!;
    final c = ProviderContainer(overrides: [translationsProvider.overrideWith((ref) => translations)]);
    addTearDown(c.dispose);
    await c.read(translationsProvider.future);

    final profiles = [
      for (var i = 1; i <= 14; i++)
        remote('Service ${i.toString().padLeft(2, '0')}', subInfo: info(expire: DateTime(2026, 10))),
    ];
    final inactive = findInactiveProfiles(profiles, const {}, now);
    List<String>? removed;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  removed = await showDialog<List<String>>(
                    context: context,
                    builder: (_) => RemoveInactiveProfilesDialog(inactive),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final dialog = find.byType(RemoveInactiveProfilesDialog);
    // The fixture names match URL path segments and must stay hidden.
    expect(find.text(profiles.last.name), findsNothing);
    final last = find.widgetWithText(CheckboxListTile, '${profiles.length} · ${translations.common.profile}');
    expect(last, findsOneWidget);
    final scrollable = find.descendant(of: dialog, matching: find.byType(Scrollable));
    expect(scrollable.hitTestable(), findsOneWidget);
    expect(tester.state<ScrollableState>(scrollable).position.viewportDimension, greaterThan(0));
    expect(last.hitTestable(), findsNothing);
    await tester.dragUntilVisible(last.hitTestable(), scrollable, const Offset(0, -120));
    await tester.pumpAndSettle();
    expect(last.hitTestable(), findsOneWidget);
    await tester.tap(last.hitTestable());
    await tester.pumpAndSettle();
    expect(tester.widget<CheckboxListTile>(last).value, isFalse);
    final remove = find.text(translations.pages.profiles.removeInactive.remove(count: profiles.length - 1));
    expect(remove.hitTestable(), findsOneWidget);
    await tester.tap(remove.hitTestable());
    await tester.pumpAndSettle();

    expect(removed, unorderedEquals(profiles.take(profiles.length - 1).map((p) => p.id)));
    expect(dialog, findsNothing);
    expect(tester.takeException(), isNull);
  });
}
