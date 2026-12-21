import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/router/adaptive_layout/blizzard_dock.dart';
import 'package:hiddify/core/router/adaptive_layout/shell_route_action.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_environment.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_scene.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_scene_glass.dart';
import 'package:material_ui/material_ui.dart';

const _methods = MethodChannel('app.blizzard/environment');
const _changes = MethodChannel('app.blizzard/environment/changes');
const _codec = StandardMethodCodec();

void main() {
  testWidgets('iOS Reduce Motion stops and resumes scene drift and dock transitions', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    final reduceMotion = ValueNotifier(false);
    final selected = ValueNotifier(0);
    addTearDown(reduceMotion.dispose);
    addTearDown(selected.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ValueListenableBuilder(
          valueListenable: reduceMotion,
          builder: (context, reduced, _) => MediaQuery(
            // Opaque mode selects the Flutter dock. Low Power Mode is off.
            data: MediaQuery.of(context).copyWith(highContrast: true, reduceMotion: reduced),
            child: Scaffold(
              body: Stack(
                children: [
                  const Positioned.fill(child: BlizzardScene()),
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: ValueListenableBuilder(
                      valueListenable: selected,
                      builder: (context, index, _) => BlizzardDock(
                        actions: [
                          ShellRouteAction(Icons.home_outlined, 'Home'),
                          ShellRouteAction(Icons.settings_outlined, 'Settings'),
                        ],
                        selectedIndex: index,
                        onDestinationSelected: (index) => selected.value = index,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    final scene = find.byType(BlizzardScene);
    final sceneContext = tester.element(scene);
    expect(MediaQuery.disableAnimationsOf(sceneContext), isFalse);
    expect(BlizzardEnvironment.lowPowerModeOf(sceneContext), isFalse);
    await tester.runAsync(() => precacheImage(const AssetImage(blizzardAuroraGlowAsset), sceneContext));
    await tester.pump();
    await tester.pump();
    final transform = find.byKey(const ValueKey('blizzard_aurora_glow_transform'));
    Matrix4 matrix() => tester.widget<Transform>(transform).transform;
    final indicator = find.byKey(const ValueKey('dock_selection_indicator'));
    final home = find.byKey(const ValueKey('blizzard_bottom_dock_tab_0'));
    final settings = find.byKey(const ValueKey('blizzard_bottom_dock_tab_1'));
    final homeRect = tester.getRect(home);
    final settingsRect = tester.getRect(settings);

    final initial = matrix();
    await tester.pump(const Duration(seconds: 1));
    expect(matrix(), isNot(initial));
    expect(tester.getRect(indicator), homeRect);
    await tester.tap(settings);
    await tester.pump();
    expect(tester.getRect(indicator), homeRect);
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.getRect(indicator).width, greaterThan(homeRect.width));

    reduceMotion.value = true;
    await tester.pump();
    expect(tester.getRect(indicator), settingsRect);
    final frozen = matrix();
    await tester.tap(home);
    await tester.pump();
    expect(tester.getRect(indicator), homeRect);
    await tester.pump(const Duration(seconds: 1));
    expect(matrix(), frozen);

    reduceMotion.value = false;
    await tester.pump();
    await tester.tap(settings);
    await tester.pump();
    expect(tester.getRect(indicator), homeRect);
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.getRect(indicator).width, greaterThan(homeRect.width));
    await tester.pump(const Duration(seconds: 1));
    expect(matrix(), isNot(frozen));
    expect(tester.getRect(indicator), settingsRect);
  });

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
  testWidgets('popup appearance restores the saved style when system flags clear', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_methods, (call) async => {'reduceTransparency': true});
    messenger.setMockMethodCallHandler(_changes, (_) async => null);
    addTearDown(() {
      messenger.setMockMethodCallHandler(_methods, null);
      messenger.setMockMethodCallHandler(_changes, null);
    });

    await tester.pumpWidget(_app(highContrast: true, style: BlizzardMenuStyle.solid));
    await tester.pumpAndSettle();
    BlizzardPopupAppearance appearance() => BlizzardEnvironment.popupAppearanceOf(tester.element(find.byType(Text)));
    expect(appearance(), BlizzardPopupAppearance.highContrast);

    await tester.pumpWidget(_app(style: BlizzardMenuStyle.solid));
    await tester.pumpAndSettle();
    expect(appearance(), BlizzardPopupAppearance.solid);
    expect(_popupUsesGlass(tester), isFalse);

    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    expect(appearance(), BlizzardPopupAppearance.solid);

    await messenger.handlePlatformMessage(
      _changes.name,
      _codec.encodeSuccessEnvelope({'reduceTransparency': false}),
      null,
    );
    await tester.pumpAndSettle();
    expect(appearance(), BlizzardPopupAppearance.glass);
    expect(_popupUsesGlass(tester), isTrue);

    await tester.pumpWidget(_app(style: BlizzardMenuStyle.solid));
    await tester.pumpAndSettle();
    expect(appearance(), BlizzardPopupAppearance.solid);
    expect(_popupUsesGlass(tester), isFalse);
  });
}

Widget _app({bool highContrast = false, BlizzardMenuStyle style = BlizzardMenuStyle.glass}) => MediaQuery(
  data: MediaQueryData(highContrast: highContrast),
  child: Directionality(
    textDirection: TextDirection.ltr,
    child: BlizzardEnvironment(
      menuStyle: style,
      child: BlizzardSceneGlass(
        radius: BlizzardRadii.dialog,
        tint: BlizzardPopupGlass.dialogTint,
        child: Builder(builder: (context) => Text(BlizzardEnvironment.lowPowerModeOf(context).toString())),
      ),
    ),
  ),
);

bool _popupUsesGlass(WidgetTester tester) => BlizzardGlassPopupScope.of(tester.element(find.byType(Text)));
