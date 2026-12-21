import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:hiddify/features/profile/cabinet/simple_subscription_data.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:material_ui/material_ui.dart';

import 'subscription_cabinet_fixture.dart';

const _picker = ValueKey('simple_subscription_picker');
const _search = ValueKey('simple_subscription_search');
const _traffic = ValueKey('simple_subscription_traffic_progress');

void main() {
  final first = cabinetFixtureProfile(
    id: 'personal',
    name: 'Личный',
  ).copyWith(populatedHeaders: {'profile-title': 'Akonit Premium'});
  final second = cabinetFixtureProfile(id: 'work', name: 'Рабочий', active: false).copyWith(
    populatedHeaders: {'profile-title': 'Akonit Premium'},
    subInfo: SubscriptionInfo(
      upload: cabinetFixtureGiB,
      download: 3 * cabinetFixtureGiB,
      total: 20 * cabinetFixtureGiB,
      expire: DateTime(2060, 5, 6),
    ),
  );
  final local = ProfileEntity.local(id: 'local-key', name: 'Дом', active: true, lastUpdate: DateTime(2026, 12, 12));

  test('server count uses only real proxies and endpoints from the stored config', () {
    expect(
      cabinetServerCount('''
      {"outbounds":[
        {"type":"selector","tag":"auto"},
        {"type":"direct","tag":"local"},
        {"type":"block","tag":"block"},
        {"type":"vless","tag":"bypass"}
      ],"endpoints":[{"type":"wireguard","tag":"server-2"}]}
      '''),
      2,
    );
    expect(cabinetServerCount('{"outbounds":[]}'), 0);
    expect(cabinetServerCount('{"type":"opaque"}'), isNull);
    expect(cabinetServerCount('{"outbounds":"opaque","endpoints":[]}'), isNull);
    expect(cabinetServerCount('not a JSON configuration'), isNull);
  });

  test('a partial day still shows one day left and expired subscriptions have no countdown', () {
    final now = DateTime.utc(2027);
    expect(cabinetDaysLeft(now.add(const Duration(minutes: 1)), now), 1);
    expect(cabinetDaysLeft(now.add(const Duration(days: 1)), now), 1);
    expect(cabinetDaysLeft(now.add(const Duration(days: 1, hours: 2)), now), 2);
    expect(cabinetDaysLeft(now, now), isNull);
    expect(cabinetDaysLeft(null, now), isNull);
  });

  testWidgets('a searchable key picker switches only the viewed traffic and server count', (tester) async {
    final mounted = await mountSubscriptionCabinet(
      tester,
      active: first,
      availableProfiles: [first, second],
      rawConfigs: {
        first.id: '{"outbounds":[{"type":"vless"},{"type":"trojan"}]}',
        second.id: '{"outbounds":[{"type":"vless"},{"type":"trojan"},{"type":"hysteria2"}]}',
      },
      simple: true,
    );
    final cabinet = mounted.t.pages.profiles.cabinet;
    final stats = cabinet.stats;
    expect(find.text('Akonit Premium'), findsOneWidget);
    expect(find.text('Личный'), findsNothing);
    expect(find.text('87,6 ГиБ'), findsOneWidget);
    expect(find.text(stats.servers), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(mounted.profiles.rawConfigReads, [first.id]);
    expect(tester.widget<LinearProgressIndicator>(find.byKey(_traffic)).value, closeTo(.876, .00001));

    await tester.tap(find.byKey(_picker));
    await tester.pumpAndSettle();
    expect(find.text(stats.pickerTitle), findsOneWidget);
    expect(find.text('2 ключа в 1 сервисе'), findsOneWidget);
    final firstRow = find.byKey(ValueKey('simple_subscription_key_${first.id}'));
    final secondRow = find.byKey(ValueKey('simple_subscription_key_${second.id}'));
    expect(firstRow, findsOneWidget);
    expect(secondRow, findsOneWidget);
    await tester.enterText(find.byKey(_search), 'нет совпадений');
    await tester.pumpAndSettle();
    expect(find.text(stats.noMatches), findsOneWidget);
    await tester.enterText(find.byKey(_search), 'рабочий');
    await tester.pumpAndSettle();
    expect(firstRow, findsNothing);
    expect(secondRow, findsOneWidget);
    await tester.tap(secondRow);
    await tester.pumpAndSettle();

    expect(find.text('Akonit Premium'), findsOneWidget);
    expect(find.text('Рабочий'), findsNothing);
    expect(find.text('16 ГиБ'), findsOneWidget);
    expect(find.text('87,6 ГиБ'), findsNothing);
    expect(find.text('3'), findsOneWidget);
    expect(tester.widget<LinearProgressIndicator>(find.byKey(_traffic)).value, .8);
    expect(find.text(cabinet.update), findsNothing);
    expect(find.text(cabinet.providerSite), findsNothing);
    expect(find.text(cabinet.deviceSettings), findsNothing);
    expect(find.text(mounted.t.components.subscriptionInfo.support), findsNothing);
    expect(mounted.profiles.rawConfigReads, [first.id, second.id]);
    expect(mounted.profiles.requestedActivations, isEmpty);
    expect(mounted.updaters.values.every((updater) => updater.attempted == null), isTrue);
    expect(mounted.profiles.current, [first, second]);
  });

  testWidgets('the active local key is shown when Home does not supply a profile', (tester) async {
    final mounted = await mountSubscriptionCabinet(
      tester,
      active: local,
      availableProfiles: [first.copyWith(active: false), local],
      rawConfigs: {local.id: '{"outbounds":[{"type":"vless"}]}'},
      simple: true,
    );
    final stats = mounted.t.pages.profiles.cabinet.stats;
    expect(find.text('Дом'), findsOneWidget);
    expect(find.text(stats.perpetual), findsOneWidget);
    expect(find.text(stats.noData), findsOneWidget);
    expect(find.text(stats.servers), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    expect(find.byKey(_traffic), findsNothing);
    expect(find.text(stats.validUntil), findsNothing);
    expect(mounted.profiles.requestedActivations, isEmpty);
  });

  testWidgets('an unlimited quota shows real use without a progress bar or server estimate', (tester) async {
    final profile = first.copyWith(
      populatedHeaders: {
        'profile-title': 'Akonit Premium',
        'subscription-userinfo': 'upload=0; download=24; total=0; expire=0',
      },
    );
    final mounted = await mountSubscriptionCabinet(tester, active: profile, simple: true);
    final stats = mounted.t.pages.profiles.cabinet.stats;
    expect(find.text(stats.perpetual), findsOneWidget);
    expect(find.text(stats.noLimit), findsOneWidget);
    expect(find.text(stats.used), findsOneWidget);
    expect(find.text('24 Б'), findsOneWidget);
    expect(find.byKey(_traffic), findsNothing);
    expect(find.text(stats.servers), findsNothing);
  });

  testWidgets('expired keys show used traffic and a removed key stays selected until browsing', (tester) async {
    final expired = second.copyWith(subInfo: second.subInfo!.copyWith(expire: DateTime(2020)));
    final mounted = await mountSubscriptionCabinet(
      tester,
      active: first,
      selected: expired,
      availableProfiles: [first, expired],
      simple: true,
    );
    final cabinet = mounted.t.pages.profiles.cabinet;
    expect(find.text(cabinet.expired), findsNWidgets(2));
    expect(find.text(cabinet.stats.used), findsOneWidget);
    expect(find.text('4 ГиБ'), findsOneWidget);
    expect(tester.widget<LinearProgressIndicator>(find.byKey(_traffic)).value, .2);

    mounted.profiles.show([first]);
    await tester.pumpAndSettle();
    expect(find.text(cabinet.removed), findsOneWidget);
    expect(find.byKey(_traffic), findsNothing);
    await tester.tap(find.byKey(_picker));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('simple_subscription_key_${first.id}')));
    await tester.pumpAndSettle();
    expect(find.text('87,6 ГиБ'), findsOneWidget);
    expect(mounted.profiles.requestedActivations, isEmpty);
  });

  testWidgets('unknown metadata never produces a quota or unavailable management actions', (tester) async {
    final partial = first.copyWith(subInfo: null);
    final mounted = await mountSubscriptionCabinet(tester, active: partial, simple: true);
    final cabinet = mounted.t.pages.profiles.cabinet;
    expect(find.text(cabinet.stats.noData), findsNWidgets(2));
    expect(find.text(cabinet.stats.noLimit), findsNothing);
    final selector = tester.widget<InkWell>(find.byKey(_picker));
    expect(selector.onTap, isNull);
    expect(find.text(cabinet.update), findsNothing);
  });

  testWidgets('the empty cabinet offers only dismissal', (tester) async {
    final mounted = await mountSubscriptionCabinet(tester, active: null, simple: true);
    final cabinet = mounted.t.pages.profiles.cabinet;
    expect(find.text(cabinet.noSubscription), findsOneWidget);
    expect(find.text(mounted.t.pages.home.addSubscription), findsNothing);
    expect(find.byKey(_picker), findsNothing);
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    expect(find.text(cabinet.title), findsOneWidget);
  });

  for (final design in LumaDesign.values) {
    testWidgets('the ${design.name} card and its statistics scroll at large type', (tester) async {
      final mounted = await mountSubscriptionCabinet(
        tester,
        active: first,
        availableProfiles: [first, second],
        width: 320,
        height: 568,
        textScale: 2,
        design: design,
        simple: true,
      );
      final scroll = find.byKey(const ValueKey('simple_subscription_scroll'));
      expect(find.byKey(ValueKey('simple_subscription_card_${design.name}')), findsOneWidget);
      final expiryText = tester.getRect(find.byKey(const ValueKey('simple_subscription_expiry_text')));
      final expiryArtwork = tester.getRect(find.byKey(const ValueKey('simple_subscription_expiry_art')));
      expect(expiryText.bottom, lessThan(expiryArtwork.top));
      final updated = find.text(mounted.t.pages.profiles.cabinet.stats.updated);
      await tester.scrollUntilVisible(
        updated,
        160,
        scrollable: find.descendant(of: scroll, matching: find.byType(Scrollable)),
      );
      await tester.pumpAndSettle();
      expect(updated.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
