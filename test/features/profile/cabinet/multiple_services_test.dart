import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/features/profile/cabinet/subscription_cabinet_traffic.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:material_ui/material_ui.dart';

import 'subscription_cabinet_fixture.dart';

Finder _serviceChip(String id) => find.byKey(ValueKey('cabinet_service_$id'));

Future<void> _tapService(WidgetTester tester, String id) async {
  final finder = _serviceChip(id);
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void _expectSnapshot(
  WidgetTester tester,
  Translations t, {
  required RemoteProfileEntity shown,
  required RemoteProfileEntity hidden,
}) {
  final text = t.pages.profiles.cabinet;
  final locale = MaterialLocalizations.of(tester.element(find.text(text.lastUpdate)));
  String expiry(RemoteProfileEntity profile) =>
      text.expiresOn(date: locale.formatShortDate(profile.subInfo!.expire.toLocal()));
  String used(RemoteProfileEntity profile) => text.trafficUsed(used: formatCabinetTraffic(profile.subInfo!.consumption, t));
  Finder site(RemoteProfileEntity profile) => find.widgetWithText(ListTile, Uri.parse(profile.webPageUrl!).host);
  Finder support(RemoteProfileEntity profile) => find.widgetWithText(ListTile, Uri.parse(profile.supportUrl!).host);

  expect(find.text(expiry(shown)), findsOneWidget);
  expect(find.text(used(shown)), findsOneWidget);
  expect(find.text(formatCabinetTraffic(shown.subInfo!.remainingBW, t)), findsOneWidget);
  expect(site(shown), findsOneWidget);
  expect(support(shown), findsOneWidget);
  expect(find.text(expiry(hidden)), findsNothing);
  expect(find.text(used(hidden)), findsNothing);
  expect(find.text(formatCabinetTraffic(hidden.subInfo!.remainingBW, t)), findsNothing);
  expect(site(hidden), findsNothing);
  expect(support(hidden), findsNothing);
  expect(
    find.descendant(of: find.byKey(const ValueKey('subscription_cabinet_scroll')), matching: find.text(shown.name)),
    findsOneWidget,
    reason: 'the details use the profile name without a chip suffix',
  );
}

void main() {
  const name = 'Одинаковое название';
  final a = cabinetFixtureProfile(
    id: 'alpha',
    name: name,
    now: DateTime(2060, 3, 5),
    webPageUrl: 'https://alpha.example.com',
    supportUrl: 'https://alpha-help.example.com/contact',
  ).copyWith(url: 'https://updates.alpha.example.com/sub/$cabinetFixturePrivateToken-alpha');
  final b =
      cabinetFixtureProfile(
        id: 'beta',
        name: name,
        active: false,
        now: DateTime(2060, 5, 5),
        webPageUrl: 'https://beta.example.com',
        supportUrl: 'https://beta-help.example.com/contact',
      ).copyWith(
        url: 'https://updates.beta.example.com/sub/$cabinetFixturePrivateToken-beta',
        subInfo: SubscriptionInfo(
          upload: 3 * cabinetFixtureGiB,
          download: 30 * cabinetFixtureGiB,
          total: 250 * cabinetFixtureGiB,
          expire: DateTime(2060, 6, 5),
        ),
      );
  final local = ProfileEntity.local(
    id: 'local',
    name: 'Локальная настройка',
    active: false,
    lastUpdate: DateTime(2060),
  );

  testWidgets('same-name services keep separate details, update and deletion by profile ID', (tester) async {
    final mounted = await mountSubscriptionCabinet(tester, active: a, availableProfiles: [local, b, a]);
    final t = mounted.t.pages.profiles.cabinet;
    expect(_serviceChip(local.id), findsNothing);
    expect(find.text(local.name), findsNothing);
    expect(find.widgetWithText(ChoiceChip, '1 · $name'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, '2 · $name'), findsOneWidget);
    expect(tester.widget<ChoiceChip>(_serviceChip(a.id)).selected, isTrue);
    expect(tester.widget<ChoiceChip>(_serviceChip(b.id)).selected, isFalse);
    _expectSnapshot(tester, mounted.t, shown: a, hidden: b);

    await _tapService(tester, b.id);
    expect(tester.widget<ChoiceChip>(_serviceChip(b.id)).selected, isTrue);
    _expectSnapshot(tester, mounted.t, shown: b, hidden: a);

    await _tapService(tester, a.id);
    expect(tester.widget<ChoiceChip>(_serviceChip(a.id)).selected, isTrue);
    _expectSnapshot(tester, mounted.t, shown: a, hidden: b);

    await _tapService(tester, b.id);
    final update = find.text(t.update);
    await tester.ensureVisible(update);
    await tester.pumpAndSettle();
    await tester.tap(update);
    await tester.pump();
    final updater = mounted.updaters[b.id]!;
    expect(updater.attempted, b);
    expect(mounted.updaters[a.id]!.attempted, isNull);
    expect(mounted.profiles.requestedActivations, isEmpty);
    expect(find.text(t.updating), findsOneWidget);
    _expectSnapshot(tester, mounted.t, shown: b, hidden: a);

    final updatedB = b.copyWith(
      lastUpdate: b.lastUpdate.add(const Duration(days: 1)),
      subInfo: b.subInfo!.copyWith(download: 40 * cabinetFixtureGiB, expire: DateTime(2060, 7, 5)),
    );
    updater.finish(saved: updatedB);
    await tester.pumpAndSettle();
    expect(find.text(t.updated), findsOneWidget);
    expect(mounted.profiles.current, [local, updatedB, a]);
    _expectSnapshot(tester, mounted.t, shown: updatedB, hidden: a);
    expect(find.text(t.trafficUsed(used: formatCabinetTraffic(b.subInfo!.consumption, mounted.t))), findsNothing);
    expect(tester.widget<ChoiceChip>(_serviceChip(b.id)).selected, isTrue);

    mounted.profiles.show([local, a]);
    await tester.pumpAndSettle();
    expect(_serviceChip(b.id), findsNothing);
    expect(_serviceChip(a.id).hitTestable(), findsOneWidget);
    expect(find.text(t.removed), findsOneWidget);
    expect(find.text(t.lastUpdate), findsNothing);
    expect(find.text(t.update), findsNothing);
    expect(find.text(t.trafficUsed(used: formatCabinetTraffic(updatedB.subInfo!.consumption, mounted.t))), findsNothing);

    await _tapService(tester, a.id);
    _expectSnapshot(tester, mounted.t, shown: a, hidden: updatedB);
    expect(find.byType(ChoiceChip), findsNothing);
    expect(mounted.profiles.requestedActivations, isEmpty);
  });

  testWidgets('an explicit service opens ahead of the active remote service', (tester) async {
    final mounted = await mountSubscriptionCabinet(tester, active: a, selected: b);
    expect(tester.widget<ChoiceChip>(_serviceChip(b.id)).selected, isTrue);
    _expectSnapshot(tester, mounted.t, shown: b, hidden: a);
    expect(mounted.profiles.requestedActivations, isEmpty);
  });

  testWidgets('a single remote service opens without chips when the active profile is local', (tester) async {
    final current = local.copyWith(active: true);
    final mounted = await mountSubscriptionCabinet(tester, active: current, availableProfiles: [current, b]);
    expect(find.byType(ChoiceChip), findsNothing);
    expect(find.text(current.name), findsNothing);
    _expectSnapshot(tester, mounted.t, shown: b, hidden: a);
    expect(mounted.profiles.requestedActivations, isEmpty);
  });

  testWidgets('a distant selected service is visible and its pending refresh cannot leak to another service', (
    tester,
  ) async {
    final distant = b.copyWith(name: 'International travel subscription for multiple countries and devices');
    final mounted = await mountSubscriptionCabinet(
      tester,
      active: a,
      selected: distant,
      availableProfiles: [
        a,
        for (final id in ['charlie', 'delta', 'echo', 'foxtrot'])
          cabinetFixtureProfile(id: id, name: 'Regional travel service $id', active: false),
        distant,
      ],
      width: 320,
      height: 568,
      textScale: 2,
    );
    final t = mounted.t.pages.profiles.cabinet;
    final selectedChip = _serviceChip(distant.id).hitTestable();
    expect(selectedChip, findsOneWidget);
    expect(tester.widget<ChoiceChip>(selectedChip).tooltip, distant.name);
    _expectSnapshot(tester, mounted.t, shown: distant, hidden: a);

    final update = find.text(t.update);
    await tester.ensureVisible(update);
    await tester.pumpAndSettle();
    final details = find.descendant(
      of: find.byKey(const ValueKey('subscription_cabinet_scroll')),
      matching: find.byType(Scrollable),
    );
    double detailsOffset() => tester.state<ScrollableState>(details).position.pixels;
    expect(detailsOffset(), greaterThan(0));
    expect(selectedChip, findsOneWidget, reason: 'service choices stay visible while the details scroll');
    await tester.tap(update);
    await tester.pump();
    expect(find.text(t.updating), findsOneWidget);

    await tester.ensureVisible(_serviceChip(a.id));
    await tester.pump();
    await tester.tap(_serviceChip(a.id));
    await tester.pumpAndSettle();
    expect(detailsOffset(), 0);
    _expectSnapshot(tester, mounted.t, shown: a, hidden: distant);
    expect(find.text(t.updating), findsNothing);

    mounted.updaters[distant.id]!.finish();
    await tester.pumpAndSettle();
    expect(find.text(t.updateFailed), findsNothing);
    expect(find.text(t.updated), findsNothing);
    expect(mounted.updaters[a.id]!.attempted, isNull);
    _expectSnapshot(tester, mounted.t, shown: a, hidden: distant);

    await _tapService(tester, distant.id);
    expect(find.text(t.updateFailed), findsOneWidget);
    expect(find.text(t.updated), findsNothing);
    _expectSnapshot(tester, mounted.t, shown: distant, hidden: a);
  });
}
