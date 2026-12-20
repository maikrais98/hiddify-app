import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/router/adaptive_layout/blizzard_dock.dart';
import 'package:hiddify/core/router/adaptive_layout/shell_route_action.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:material_ui/material_ui.dart';

const _viewType = 'app.blizzard/native-tab-bar';
const _dockKey = ValueKey('blizzard_bottom_dock');
const _codec = StandardMethodCodec();
const _bottomInset = 34.0;

void main() {
  for (final width in [320.0, 390.0]) {
    for (final scale in [1.0, 2.0]) {
      for (final direction in TextDirection.values) {
        testWidgets('Aurora native dock at $width pt, scale $scale, $direction, switches both ways', (tester) async {
          debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
          addTearDown(() => debugDefaultTargetPlatformOverride = null);
          await tester.binding.setSurfaceSize(Size(width, 844));
          addTearDown(() => tester.binding.setSurfaceSize(null));

          final titles = direction == TextDirection.ltr ? ['Главная', 'Настройки'] : ['خانه', 'تنظیمات'];
          final actions = [
            ShellRouteAction(Icons.home_outlined, titles.first),
            ShellRouteAction(Icons.settings, titles.last),
          ];
          final selected = ValueNotifier(0);
          final reduced = ValueNotifier(false);
          addTearDown(selected.dispose);
          addTearDown(reduced.dispose);

          final messenger = tester.binding.defaultBinaryMessenger;
          final selections = <int>[];
          final updates = <Map<Object?, Object?>>[];
          late MethodChannel channel;
          late Map<Object?, Object?> creation;
          messenger.setMockMethodCallHandler(SystemChannels.platform_views, (call) async {
            if (call.method != 'create') return null;
            final arguments = call.arguments as Map<Object?, Object?>;
            expect(arguments['viewType'], _viewType);
            creation =
                (const StandardMessageCodec().decodeMessage(ByteData.sublistView(arguments['params']! as Uint8List)))
                    as Map<Object?, Object?>;
            channel = MethodChannel('$_viewType/${arguments['id']}');
            messenger.setMockMethodCallHandler(channel, (call) async {
              expect(call.method, 'update');
              updates.add(call.arguments as Map<Object?, Object?>);
              return null;
            });
            addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
            return null;
          });
          addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform_views, null));

          await tester.pumpWidget(
            MaterialApp(
              home: ValueListenableBuilder(
                valueListenable: reduced,
                builder: (context, reduceMotion, _) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    padding: const EdgeInsets.only(bottom: _bottomInset),
                    viewPadding: const EdgeInsets.only(bottom: _bottomInset),
                    textScaler: TextScaler.linear(scale),
                    reduceMotion: reduceMotion,
                  ),
                  child: Directionality(
                    textDirection: direction,
                    child: Scaffold(
                      bottomNavigationBar: ValueListenableBuilder(
                        valueListenable: selected,
                        builder: (context, index, _) => BlizzardDock(
                          actions: actions,
                          selectedIndex: index,
                          onDestinationSelected: (index) {
                            selections.add(index);
                            selected.value = index;
                          },
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.byType(UiKitView), findsOneWidget);
          expect(creation['titles'], titles);
          expect(creation['selectedIndex'], 0);
          expect(creation['tint'], BlizzardPalette.accent.toARGB32());
          expect(creation['fontSize'], 13 * scale);
          expect(creation['rightToLeft'], direction == TextDirection.rtl);
          expect(creation['reduceMotion'], isFalse);
          final dock = tester.getRect(find.byKey(_dockKey));
          expect(dock.center.dx, width / 2);
          expect(dock.left, greaterThanOrEqualTo(12));
          expect(dock.right, lessThanOrEqualTo(width - 12));
          expect(dock.bottom, 844 - _bottomInset - 10);
          expect(dock.height, 56);

          Future<ByteData?> tapNative(int index) => messenger.handlePlatformMessage(
            channel.name,
            _codec.encodeMethodCall(MethodCall('select', {'index': index})),
            null,
          );

          await tapNative(1);
          expect(selections, [1]);
          await tester.pump();
          expect(updates.last['selectedIndex'], 1);

          reduced.value = true;
          await tester.pump();
          expect(updates.last['reduceMotion'], isTrue);

          await tapNative(0);
          expect(selections, [1, 0]);
          await tester.pump();
          expect(updates.last['selectedIndex'], 0);
          expect(updates.last['reduceMotion'], isTrue);

          await tapNative(2);
          expect(selections, [1, 0]);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
        });
      }
    }
  }

  testWidgets('Aurora high contrast on iOS and Android retain the Flutter dock', (tester) async {
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
      debugDefaultTargetPlatformOverride = platform;
      final taps = <int>[];
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(highContrast: platform == TargetPlatform.iOS),
            child: Scaffold(
              bottomNavigationBar: BlizzardDock(
                actions: [ShellRouteAction(Icons.home_outlined, 'Home'), ShellRouteAction(Icons.settings, 'Settings')],
                selectedIndex: 0,
                onDestinationSelected: taps.add,
              ),
            ),
          ),
        ),
      );
      expect(find.byType(UiKitView), findsNothing);
      expect(find.text('Home'), findsOneWidget);
      await tester.tap(find.text('Settings'));
      expect(taps, [1]);
    }
  });
}
