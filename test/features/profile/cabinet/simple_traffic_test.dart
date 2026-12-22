import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:material_ui/material_ui.dart';

import 'subscription_cabinet_fixture.dart';

const _amount = ValueKey('simple_subscription_traffic_amount');
const _progress = ValueKey('simple_subscription_traffic_progress');

void main() {
  for (final design in LumaDesign.values) {
    testWidgets('${design.name} shows remaining traffic and warns strictly below 10%', (tester) async {
      final profile = cabinetFixtureProfile();
      final mounted = await mountSubscriptionCabinet(tester, active: profile, design: design, simple: true);
      final cabinet = mounted.t.pages.profiles.cabinet;
      for (final (left, total, low) in [
        (100, 100, false),
        (10, 100, false),
        (10, 101, true),
        (1, 100, true),
        (0, 100, true),
      ]) {
        mounted.profiles.show([
          profile.copyWith(
            populatedHeaders: {'subscription-userinfo': 'upload=0; download=${total - left}; total=$total; expire=0'},
          ),
        ]);
        await tester.pumpAndSettle();
        final text = tester.widget<Text>(find.byKey(_amount));
        final bar = tester.widget<LinearProgressIndicator>(find.byKey(_progress));
        expect(text.data, '$left Б');
        expect(bar.value, closeTo(left / total, 1e-10));
        expect(bar.color, text.style!.color);
        expect(bar.color, low ? const Color(0xFFFF797F) : const Color(0xFF63DFAB));
        expect(bar.semanticsLabel, cabinet.trafficLeft);
        final spoken = tester.getSemantics(find.byKey(_progress)).value;
        if (total == 101) {
          expect(spoken, '9.9%');
        } else {
          expect(double.parse(spoken.replaceAll('%', '')), left);
        }
        expect(find.text(cabinet.stats.lowTraffic), low && left > 0 ? findsOneWidget : findsNothing);
        expect(find.text(cabinet.exhausted), left == 0 ? findsOneWidget : findsNothing);
        expect(find.text(cabinet.stats.used), findsNothing);
      }
      expect(mounted.profiles.requestedActivations, isEmpty);
    });
  }

  testWidgets('known usage alone never substitutes for the remaining amount', (tester) async {
    final profile = cabinetFixtureProfile().copyWith(
      populatedHeaders: {'subscription-userinfo': 'upload=3; download=8; expire=0'},
    );
    final mounted = await mountSubscriptionCabinet(tester, active: profile, simple: true);
    expect(tester.widget<Text>(find.byKey(_amount)).data, mounted.t.pages.profiles.cabinet.stats.noData);
    expect(find.text('11 Б'), findsNothing);
    expect(find.byKey(_progress), findsNothing);
  });
}
