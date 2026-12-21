import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:hiddify/features/profile/cabinet/subscription_cabinet_data.dart';
import 'package:hiddify/features/profile/cabinet/subscription_cabinet_traffic.dart';
import 'package:hiddify/features/profile/data/profile_parser.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:material_ui/material_ui.dart';

import 'subscription_cabinet_fixture.dart';

void main() {
  final profile = cabinetFixtureProfile();

  test('only an explicit zero announces unlimited traffic or expiry', () {
    final subInfo = profile.subInfo!.copyWith(
      total: ProfileParser.infiniteTrafficThreshold + 1,
      expire: DateTime.fromMillisecondsSinceEpoch(ProfileParser.infiniteTimeThreshold * 1000),
    );
    final saved = profile.copyWith(subInfo: subInfo);
    final unknown = SubscriptionCabinetData.fromProfile(saved);
    expect(unknown.unlimited, isFalse);
    expect(unknown.noExpiry, isFalse);
    expect(unknown.remaining, isNull);
    expect(unknown.expires, isNull);
    for (final fields in ['total=invalid', 'total=0.1; expire=0.1', 'upload=10; download=20']) {
      final partial = SubscriptionCabinetData.fromProfile(
        saved.copyWith(populatedHeaders: {'subscription-userinfo': fields}),
      );
      expect(partial.unlimited, isFalse);
      expect(partial.noExpiry, isFalse);
    }

    final unlimited = SubscriptionCabinetData.fromProfile(
      saved.copyWith(populatedHeaders: {'subscription-userinfo': 'upload=10; download=20; total=0; expire=0'}),
    );
    expect(unlimited.used, 30);
    expect(unlimited.unlimited, isTrue);
    expect(unlimited.noExpiry, isTrue);
    expect(unlimited.usageRatio, isNull);
  });

  test('finite overage keeps actual usage and clamps only the balance and progress', () {
    final now = DateTime(2026, 12, 21);
    final expires = now.add(const Duration(days: 400));
    final state = SubscriptionCabinetData.fromProfile(
      profile.copyWith(subInfo: SubscriptionInfo(upload: 30, download: 90, total: 100, expire: expires)),
    );
    expect(state.expires, expires);
    expect(state.used, 120);
    expect(state.remaining, 0);
    expect(state.usageRatio, 1);
    expect(state.statusAt(now), SubscriptionCabinetStatus.exhausted);
    expect(state.statusAt(expires), SubscriptionCabinetStatus.expired);
  });

  test('cabinet traffic uses localized numbers and binary units separated by a space', () async {
    final ru = await AppLocale.ru.build();
    final en = await AppLocale.en.build();
    final remaining = profile.subInfo!.remainingBW;
    expect(formatCabinetTraffic(remaining, ru), '87,6 ГиБ');
    expect(formatCabinetTraffic(remaining, en), '87.6 GiB');
    expect(formatCabinetTraffic(0, ru, zeroUnitFrom: profile.subInfo!.total), '0 ГиБ');
    expect(formatCabinetTraffic(12, ru), '12 Б');
  });

  test('private subscription URLs, technical names and standalone tokens stay out of the cabinet', () {
    expect(cabinetProfileName(profile), profile.name);
    for (final name in [
      profile.url,
      'VLESS TCP',
      'TCP REALITY',
      cabinetFixturePrivateToken,
      '$cabinetFixturePrivateToken (2)',
      '$cabinetFixturePrivateToken · TCP REALITY',
    ]) {
      expect(cabinetProfileName(profile.copyWith(name: name)), isNull);
    }
    expect(cabinetProfileName(profile.copyWith(name: 'Nordline · VLESS TCP REALITY')), 'Nordline');
    expect(
      cabinetProfileName(profile.copyWith(name: 'queryToken', url: 'https://example.com/sub?key=queryToken')),
      isNull,
    );
    for (final rejected in [
      profile.url,
      '${profile.url}/',
      'http://example.com',
      'javascript:alert(1)',
      'https://user@example.com',
      'https://example.com/help?token=hidden',
      'https://example.com/help#code',
      'https://127.0.0.1/local',
      'https://device.local',
    ]) {
      expect(cabinetProviderDestination(rejected, subscriptionUrl: profile.url), isNull);
    }
    expect(cabinetProviderDestination(profile.supportUrl, subscriptionUrl: profile.url)?.host, 'support.example.com');
  });

  for (final design in LumaDesign.values) {
    testWidgets('the cabinet is scrollable at large type in ${design.name}', (tester) async {
      final fixtureProfile = profile.copyWith(name: 'Очень длинное пользовательское название подписки для поездок');
      final mounted = await mountSubscriptionCabinet(
        tester,
        active: fixtureProfile,
        width: 320,
        height: 568,
        textScale: 2,
        highContrast: true,
        design: design,
      );
      final t = mounted.t.pages.profiles.cabinet;
      expect(find.text(fixtureProfile.name), findsOneWidget);
      expect(find.text(t.trafficLeft), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(find.text(cabinetFixturePrivateToken), findsNothing);
      expect(find.text('подписка'), findsOneWidget);
      await tester.ensureVisible(find.text(t.update));
      await tester.pumpAndSettle();
      expect(find.text(t.update).hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('refresh uses the manual updater and the saved values replace the old snapshot', (tester) async {
    final mounted = await mountSubscriptionCabinet(tester, active: profile);
    final t = mounted.t.pages.profiles.cabinet;
    final original = find.text(t.trafficUsed(used: formatCabinetTraffic(profile.subInfo!.consumption, mounted.t)));
    expect(original, findsOneWidget);
    final balance = tester.widget<Text>(find.text('87,6 ГиБ'));
    final unit = (balance.textSpan! as TextSpan).children!.single as TextSpan;
    expect(unit.style!.fontSize, lessThan(balance.style!.fontSize!));

    final button = find.text(t.update);
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pump();
    expect(find.text(t.updating), findsOneWidget);
    expect(original, findsOneWidget);
    expect(mounted.updater.attempted?.id, profile.id);
    expect(mounted.updater.reportedGlobally, isFalse);

    final next = profile.copyWith(
      lastUpdate: DateTime.now(),
      subInfo: profile.subInfo!.copyWith(download: 20 * cabinetFixtureGiB),
    );
    mounted.updater.finish(saved: next);
    await tester.pumpAndSettle();
    expect(original, findsNothing);
    expect(find.text(t.trafficUsed(used: formatCabinetTraffic(next.subInfo!.consumption, mounted.t))), findsOneWidget);
    expect(find.text(t.updated), findsOneWidget);
  });

  testWidgets('a failed refresh preserves the saved details and hides raw errors', (tester) async {
    final mounted = await mountSubscriptionCabinet(tester, active: profile);
    final t = mounted.t.pages.profiles.cabinet;
    final original = find.text(t.trafficUsed(used: formatCabinetTraffic(profile.subInfo!.consumption, mounted.t)));
    final button = find.text(t.update);
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pump();
    mounted.updater.finish();
    await tester.pumpAndSettle();

    expect(find.text(t.refreshFailedTitle), findsOneWidget);
    expect(find.text(t.updateFailed), findsOneWidget);
    expect(original, findsOneWidget);
    expect(find.textContaining(cabinetFixturePrivateToken), findsNothing);
  });

  testWidgets('a selected profile stays separate from the active one and is never replaced by it', (tester) async {
    final selected = cabinetFixtureProfile(id: 'another-subscription', active: false, name: 'Поездки');
    final mounted = await mountSubscriptionCabinet(tester, active: profile, selected: selected);
    final t = mounted.t.pages.profiles.cabinet;
    expect(find.byKey(ValueKey('cabinet_service_${selected.id}')), findsOneWidget);
    expect(find.byKey(ValueKey(selected.id)), findsOneWidget);
    expect(find.byKey(ValueKey(profile.id)), findsNothing);
    expect(find.text(t.devicesUnavailable), findsNothing);
    expect(find.text(t.deviceSettings), findsOneWidget);

    mounted.profiles.show([profile]);
    await tester.pumpAndSettle();
    expect(find.text(t.removed), findsOneWidget);
    expect(find.byKey(ValueKey(profile.id)), findsNothing);
    expect(find.text(selected.name), findsNothing);
    await tester.tap(find.byKey(ValueKey('cabinet_service_${profile.id}')));
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey(profile.id)), findsOneWidget);
  });

  testWidgets('missing metadata and invalid destinations are omitted from the cabinet', (tester) async {
    final mounted = await mountSubscriptionCabinet(
      tester,
      active: profile.copyWith(
        subInfo: null,
        url: '',
        webPageUrl: null,
        supportUrl: 'https://user:pass@example.com/private',
      ),
    );
    final t = mounted.t.pages.profiles.cabinet;
    expect(find.text(t.trafficLeft), findsNothing);
    expect(find.text(t.providerSite), findsNothing);
    expect(find.text(mounted.t.components.subscriptionInfo.support), findsNothing);
    expect(find.text(t.update), findsNothing);
    expect(find.text(t.devices), findsNothing);
    expect(tester.widget<ListTile>(find.widgetWithText(ListTile, t.deviceSettings)).onTap, isNotNull);
    expect(find.text(t.active), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });

  testWidgets('expiry and exhaustion notices follow the viewed service', (tester) async {
    final expired = profile.copyWith(subInfo: profile.subInfo!.copyWith(expire: DateTime(2020)));
    final exhausted = cabinetFixtureProfile(id: 'exhausted-subscription', active: false, name: 'Поездки');
    final fullQuota = exhausted.copyWith(subInfo: exhausted.subInfo!.copyWith(download: exhausted.subInfo!.total));
    final mounted = await mountSubscriptionCabinet(tester, active: expired, availableProfiles: [expired, fullQuota]);
    final t = mounted.t.pages.profiles.cabinet;

    expect(find.text(t.expiredNotice), findsOneWidget);
    expect(find.text(t.exhaustedNotice), findsNothing);
    await tester.tap(find.byKey(ValueKey('cabinet_service_${fullQuota.id}')));
    await tester.pumpAndSettle();

    expect(find.text(t.expiredNotice), findsNothing);
    expect(find.text(t.exhaustedNotice), findsOneWidget);
    expect(tester.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator)).value, 1);
    expect(mounted.profiles.requestedActivations, isEmpty);
  });

  testWidgets('the empty cabinet offers adding a subscription', (tester) async {
    final mounted = await mountSubscriptionCabinet(tester, active: null);
    final t = mounted.t;
    expect(find.text(t.pages.profiles.cabinet.noSubscription), findsOneWidget);
    expect(find.text(t.pages.home.addSubscription), findsOneWidget);
    expect(find.text(t.pages.profiles.cabinet.update), findsNothing);
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    expect(find.text(t.pages.profiles.cabinet.noSubscription), findsNothing);
    expect(find.text(t.pages.profiles.cabinet.title).hitTestable(), findsOneWidget);
  });

  testWidgets('initial load error offers a retry and restores the cabinet after it succeeds', (tester) async {
    final mounted = await mountSubscriptionCabinet(tester, active: profile);
    final t = mounted.t.pages.profiles.cabinet;
    mounted.profiles.showLoading();
    await tester.pump();
    expect(find.text(t.loading), findsOneWidget);
    expect(find.text(t.update), findsNothing);

    mounted.profiles.showLoadError();
    await tester.pumpAndSettle();
    expect(find.text(t.loadFailed), findsOneWidget);
    expect(find.text(t.heading), findsNothing);

    await tester.tap(find.text(t.retry));
    await tester.pumpAndSettle();
    expect(find.text(t.heading), findsOneWidget);
    expect(find.text(profile.name), findsOneWidget);
    expect(find.text(t.loadFailed), findsNothing);
  });
}
