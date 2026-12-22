import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/features/profile/cabinet/subscription_cabinet_traffic.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:material_ui/material_ui.dart';

import 'subscription_cabinet_fixture.dart';

const _picker = ValueKey('simple_subscription_picker');
const _scroll = ValueKey('simple_subscription_scroll');

Finder _serviceRow(String id) => find.byKey(ValueKey('simple_subscription_key_$id'));

Future<void> _tapService(WidgetTester tester, String id) async {
  await tester.ensureVisible(find.byKey(_picker));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(_picker));
  await tester.pumpAndSettle();
  final row = _serviceRow(id);
  await tester.ensureVisible(row);
  await tester.tap(row);
  await tester.pumpAndSettle();
}

Future<void> _showManagement(WidgetTester tester, String label) async {
  final scrolling = find.descendant(of: find.byKey(_scroll), matching: find.byType(Scrollable));
  await tester.scrollUntilVisible(find.text(label), 220, scrollable: scrolling.first);
  await tester.ensureVisible(find.text(label));
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

void _expectBalance(Translations t, RemoteProfileEntity shown, RemoteProfileEntity hidden) {
  expect(find.text(formatCabinetTraffic(shown.subInfo!.remainingBW, t)), findsOneWidget);
  expect(find.text(formatCabinetTraffic(hidden.subInfo!.remainingBW, t)), findsNothing);
}

void _expectProviderLinks(RemoteProfileEntity shown, RemoteProfileEntity hidden) {
  Finder tile(String? url) => find.widgetWithText(ListTile, Uri.parse(url!).host);
  expect(tile(shown.webPageUrl), findsOneWidget);
  expect(tile(shown.supportUrl), findsOneWidget);
  expect(tile(hidden.webPageUrl), findsNothing);
  expect(tile(hidden.supportUrl), findsNothing);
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
    final picker = find.byKey(_picker);
    expect(find.descendant(of: picker, matching: find.text(name)), findsOneWidget);
    _expectBalance(mounted.t, a, b);
    await tester.tap(picker);
    await tester.pumpAndSettle();
    expect(_serviceRow(local.id), findsOneWidget);
    expect(_serviceRow(a.id), findsOneWidget);
    expect(_serviceRow(b.id), findsOneWidget);
    expect(find.descendant(of: _serviceRow(a.id), matching: find.byIcon(Icons.check_rounded)), findsOneWidget);
    await tester.tap(_serviceRow(b.id));
    await tester.pumpAndSettle();
    _expectBalance(mounted.t, b, a);
    await _showManagement(tester, t.management);
    _expectProviderLinks(b, a);
    expect(mounted.profiles.requestedActivations, isEmpty);

    final update = find.text(t.update);
    await tester.ensureVisible(update);
    await tester.pumpAndSettle();
    await tester.tap(update);
    await tester.pump();
    final updater = mounted.updaters[b.id]!;
    expect(updater.attempted, b);
    expect(mounted.updaters[a.id]!.attempted, isNull);
    expect(find.text(t.updating), findsOneWidget);

    final updatedB = b.copyWith(
      lastUpdate: b.lastUpdate.add(const Duration(days: 1)),
      subInfo: b.subInfo!.copyWith(download: 40 * cabinetFixtureGiB, expire: DateTime(2060, 7, 5)),
    );
    updater.finish(saved: updatedB);
    await tester.pumpAndSettle();
    expect(find.text(t.updated), findsOneWidget);
    expect(mounted.profiles.current, [local, updatedB, a]);
    await tester.ensureVisible(find.byKey(const ValueKey('simple_subscription_traffic_amount')));
    await tester.pumpAndSettle();
    _expectBalance(mounted.t, updatedB, a);

    mounted.profiles.show([local, a]);
    await tester.pumpAndSettle();
    expect(find.text(t.removed), findsOneWidget);
    expect(find.text(t.update), findsNothing);
    await _tapService(tester, a.id);
    _expectBalance(mounted.t, a, updatedB);
    expect(mounted.profiles.requestedActivations, isEmpty);
  });

  testWidgets('an explicit service opens ahead of the active service', (tester) async {
    final mounted = await mountSubscriptionCabinet(tester, active: a, selected: b);
    _expectBalance(mounted.t, b, a);
    expect(mounted.profiles.requestedActivations, isEmpty);
  });

  testWidgets('the active local profile stays selected until the user chooses a subscription', (tester) async {
    final current = local.copyWith(active: true);
    final mounted = await mountSubscriptionCabinet(tester, active: current, availableProfiles: [current, b]);
    expect(find.text(current.name), findsOneWidget);
    expect(find.text(formatCabinetTraffic(b.subInfo!.remainingBW, mounted.t)), findsNothing);
    await _tapService(tester, b.id);
    _expectBalance(mounted.t, b, a);
    expect(mounted.profiles.requestedActivations, isEmpty);
  });

  testWidgets('a pending refresh remains associated with the profile that requested it', (tester) async {
    final mounted = await mountSubscriptionCabinet(tester, active: a, selected: b);
    final t = mounted.t.pages.profiles.cabinet;
    await _showManagement(tester, t.management);
    await tester.ensureVisible(find.text(t.update));
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.update));
    await tester.pump();
    expect(find.text(t.updating), findsOneWidget);

    // The switch must work even though the spinner keeps scheduling frames.
    final scrolling = find.descendant(of: find.byKey(_scroll), matching: find.byType(Scrollable));
    tester.state<ScrollableState>(scrolling.first).position.jumpTo(0);
    await tester.pump();
    await tester.tap(find.byKey(_picker));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(_serviceRow(a.id));
    await tester.pumpAndSettle();
    _expectBalance(mounted.t, a, b);
    expect(find.text(t.updating), findsNothing);

    mounted.updaters[b.id]!.finish();
    await tester.pumpAndSettle();
    expect(find.text(t.updateFailed), findsNothing);
    expect(mounted.updaters[a.id]!.attempted, isNull);
    await _tapService(tester, b.id);
    await _showManagement(tester, t.management);
    expect(find.text(t.updateFailed), findsOneWidget);
    expect(find.text(t.updated), findsNothing);
  });
}
