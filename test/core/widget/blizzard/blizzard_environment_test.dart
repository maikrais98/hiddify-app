import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_environment.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_scene_glass.dart';
import 'package:material_ui/material_ui.dart';

const _methods = MethodChannel('app.blizzard/environment');
const _changes = MethodChannel('app.blizzard/environment/changes');
const _codec = StandardMethodCodec();

void main() {
  testWidgets('a missing iOS plugin leaves glass on and low power mode off', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    expect(find.text('false'), findsOneWidget);
    expect(_popupUsesGlass(tester), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Increase Contrast selects opaque glass without a native channel', (tester) async {
    await tester.pumpWidget(_app(highContrast: true));
    await tester.pumpAndSettle();

    expect(_popupUsesGlass(tester), isFalse);
  });

  testWidgets('iOS Reduce Transparency and Low Power Mode follow native changes', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_methods, (call) async {
      expect(call.method, 'current');
      return {'reduceTransparency': true, 'lowPowerMode': true};
    });
    final actions = <String>[];
    messenger.setMockMethodCallHandler(_changes, (call) async => actions.add(call.method));
    addTearDown(() {
      messenger.setMockMethodCallHandler(_methods, null);
      messenger.setMockMethodCallHandler(_changes, null);
    });

    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    expect(actions, ['listen']);
    expect(find.text('true'), findsOneWidget);
    expect(_popupUsesGlass(tester), isFalse);

    await messenger.handlePlatformMessage(
      _changes.name,
      _codec.encodeSuccessEnvelope({'reduceTransparency': false, 'lowPowerMode': false}),
      null,
    );
    await tester.pumpAndSettle();

    expect(find.text('false'), findsOneWidget);
    expect(_popupUsesGlass(tester), isTrue);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    expect(actions, ['listen', 'cancel']);
  });
}

Widget _app({bool highContrast = false}) => MediaQuery(
  data: MediaQueryData(highContrast: highContrast),
  child: Directionality(
    textDirection: TextDirection.ltr,
    child: BlizzardEnvironment(
      child: BlizzardSceneGlass(
        radius: BlizzardRadii.dialog,
        tint: BlizzardPopupGlass.dialogTint,
        child: Builder(builder: (context) => Text(BlizzardEnvironment.lowPowerModeOf(context).toString())),
      ),
    ),
  ),
);

bool _popupUsesGlass(WidgetTester tester) => BlizzardGlassPopupScope.of(tester.element(find.byType(Text)));
