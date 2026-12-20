import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/core/router/bottom_sheets/bottom_sheets_notifier.dart';
import 'package:hiddify/core/theme/app_theme_mode.dart';
import 'package:hiddify/core/theme/blizzard_theme.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_presentation.dart';
import 'package:hiddify/features/connection/data/connection_data_providers.dart';
import 'package:hiddify/features/connection/model/connection_status.dart';
import 'package:hiddify/features/connection/notifier/connection_notifier.dart';
import 'package:hiddify/features/home/widget/connection_button.dart';
import 'package:hiddify/features/profile/notifier/active_profile_notifier.dart';
import 'package:hiddify/features/proxy/active/active_proxy_notifier.dart';
import 'package:hiddify/features/settings/data/config_option_repository.dart';
import 'package:hiddify/singbox/model/singbox_config_enum.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _lens = find.byKey(const ValueKey('home_connection_button'));
const _hold = Duration(milliseconds: 1500);

void main() {
  setUpAll(AppLocale.ru.build);

  for (final (width, locale) in [(320.0, AppLocale.ru), (390.0, AppLocale.en)]) {
    for (final mode in [ServiceMode.proxy, ServiceMode.tun]) {
      testWidgets('Aurora describes ${mode.name} at ${width.toInt()} pt and 200%', (tester) async {
        final connection = await _pumpLens(
          tester,
          mode: mode == ServiceMode.proxy ? ServiceMode.tun : ServiceMode.proxy,
          appliedMode: mode,
          width: width,
          locale: locale,
          scale: 2,
        );
        final t = locale.buildSync().connection;
        connection.report(const Connected());
        await tester.pump();

        if (mode == ServiceMode.proxy) {
          expect(find.text(t.proxyRunning), findsOneWidget);
          expect(find.text(t.proxyModeHint), findsOneWidget);
          expect(find.text(t.connected), findsNothing);
        } else {
          expect(find.text(t.connected), findsOneWidget);
          expect(find.text(t.proxyModeHint), findsNothing);
        }
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('no available servers opens profiles and keeps hold to disconnect', (tester) async {
    final sheets = _Sheets();
    final connection = await _pumpLens(tester, sheets: sheets);
    connection.report(const NoAvailableProxies());
    await tester.pump();

    await tester.tap(find.widgetWithText(FilledButton, 'Open profiles'));
    await tester.pump();
    expect(sheets.profilesOpened, 1);
    expect(connection.stops, 0);
    expect(find.text(AppLocale.en.buildSync().pages.killSwitch.holdRoundButton), findsOneWidget);

    final gesture = await tester.startGesture(tester.getCenter(_lens));
    await tester.pump();
    await tester.pump(_hold);
    expect(connection.stops, 1);
    await gesture.up();
  });

  testWidgets('a protected connection explains which control to hold without a second stop button', (tester) async {
    final connection = await _pumpLens(tester);
    connection.report(const Connected());
    await tester.pump();
    expect(find.text(AppLocale.en.buildSync().pages.killSwitch.holdRoundButton), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Disconnect'), findsNothing);
    expect(connection.stops, 0);
  });

  testWidgets('leaving the lens cancels the hold even if the pointer returns', (tester) async {
    final connection = await _pumpLens(tester);
    final center = tester.getCenter(_lens);
    // Start near the circular boundary. Cross it without exceeding the gesture arena's touch slop.
    final nearEdge = center + Offset(tester.getSize(_lens).width / 2 - 2, 0);
    final moving = await tester.startGesture(nearEdge);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(_progress(tester), greaterThan(0));
    await moving.moveBy(const Offset(4, 0));
    await moving.moveTo(nearEdge);
    await tester.pump();
    expect(_progress(tester), 0);
    await tester.pump(_hold);
    expect(connection.stops, 0);
    await moving.up();
  });

  testWidgets('pointer cancellation clears the ring and never stops the tunnel', (tester) async {
    final connection = await _pumpLens(tester);
    final gesture = await tester.startGesture(tester.getCenter(_lens));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    expect(_progress(tester), greaterThan(0));
    await gesture.cancel();
    await tester.pump(_hold);
    expect(_progress(tester), 0);
    expect(connection.stops, 0);
  });

  testWidgets('a scroll drag wins the gesture arena and clears the hold', (tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final connection = await _pumpLens(tester, scroll: scroll);
    final gesture = await tester.startGesture(tester.getCenter(_lens));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await gesture.moveBy(const Offset(0, -26));
    await gesture.moveBy(const Offset(0, -8));
    await tester.pump();
    expect(scroll.offset, greaterThan(0));
    expect(_progress(tester), 0);
    await tester.pump(_hold);
    expect(connection.stops, 0);
    await gesture.up();
  });

  testWidgets('a quick second press starts from zero and requires its own 1500 ms', (tester) async {
    final connection = await _pumpLens(tester);
    final center = tester.getCenter(_lens);
    final first = await tester.startGesture(center);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 900));
    expect(_progress(tester), greaterThan(0.5));
    await first.up();

    final second = await tester.startGesture(center);
    await tester.pump();
    expect(_progress(tester), 0);
    await tester.pump(const Duration(milliseconds: 1499));
    expect(connection.stops, 0);
    await tester.pump(const Duration(milliseconds: 1));
    expect(connection.stops, 1);
    await tester.pump(_hold);
    expect(connection.stops, 1);
    await second.up();
  });

  testWidgets('another finger cannot restart or stop the active hold', (tester) async {
    final connection = await _pumpLens(tester);
    final center = tester.getCenter(_lens);
    final first = await tester.startGesture(center);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final second = await tester.startGesture(center + const Offset(2, 0));
    await second.cancel();
    await tester.pump(const Duration(seconds: 1));
    expect(connection.stops, 1);
    await tester.pump(_hold);
    expect(connection.stops, 1);
    await first.up();
  });

  testWidgets('a VPN status change cancels a hold even when stop remains available', (tester) async {
    final connection = await _pumpLens(tester);
    final gesture = await tester.startGesture(tester.getCenter(_lens));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    // The core can emit a transition and return to the same status before Flutter draws a frame.
    connection.report(const Waiting());
    connection.report(const Connecting());
    await tester.pump();
    await tester.pump(_hold);
    expect(_progress(tester), 0);
    expect(connection.stops, 0);
    await gesture.up();
  });

  testWidgets('covering the route and backgrounding cancel in-progress holds', (tester) async {
    final navigator = GlobalKey<NavigatorState>();
    final connection = await _pumpLens(tester, navigator: navigator);
    final center = tester.getCenter(_lens);
    final first = await tester.startGesture(center);
    await tester.pump(const Duration(milliseconds: 600));
    navigator.currentState!.push<void>(MaterialPageRoute(builder: (_) => const Scaffold()));
    await tester.pump(_hold);
    expect(connection.stops, 0);
    await first.cancel();
    navigator.currentState!.pop();
    await tester.pumpAndSettle();

    final second = await tester.startGesture(center);
    await tester.pump(const Duration(milliseconds: 600));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(_hold);
    expect(_progress(tester), 0);
    expect(connection.stops, 0);
    await second.cancel();
  });

  testWidgets('the VoiceOver custom Disconnect action requests a stop', (tester) async {
    final connection = await _pumpLens(tester);
    final control = find.ancestor(
      of: _lens,
      matching: find.byWidgetPredicate(
        (widget) => widget is Semantics && widget.properties.customSemanticsActions?.isNotEmpty == true,
      ),
    );
    final node = tester.getSemantics(control);
    const disconnect = CustomSemanticsAction(label: 'Disconnect');
    final actionId = CustomSemanticsAction.getIdentifier(disconnect);
    expect(node.getSemanticsData().customSemanticsActionIds, contains(actionId));
    node.owner!.performAction(node.id, SemanticsAction.customAction, actionId);
    expect(connection.stops, 1);
  });
}

double? _progress(WidgetTester tester) => tester
    .widget<CircularProgressIndicator>(find.descendant(of: _lens, matching: find.byType(CircularProgressIndicator)))
    .value;

Future<_Connection> _pumpLens(
  WidgetTester tester, {
  GlobalKey<NavigatorState>? navigator,
  ScrollController? scroll,
  _Sheets? sheets,
  ServiceMode mode = ServiceMode.tun,
  ServiceMode? appliedMode,
  double width = 390,
  AppLocale locale = AppLocale.en,
  double scale = 1,
}) async {
  debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
  tester.view.physicalSize = Size(width, 740);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  SharedPreferences.setMockInitialValues({'kill-switch': true, 'kill-switch-hold': true, 'service-mode': mode.key});
  final connection = _Connection();
  final container = ProviderContainer(
    overrides: [
      translationsProvider.overrideWith((ref) => locale.buildSync()),
      connectionNotifierProvider.overrideWith(() => connection),
      appliedServiceModeProvider.overrideWithValue(appliedMode),
      connectionHealthProvider.overrideWith((ref) => null),
      hasAnyProfileProvider.overrideWith((ref) => Stream.value(false)),
      if (sheets != null) bottomSheetsNotifierProvider.overrideWith(() => sheets),
      ConfigOptions.killSwitchHoldToStop.overrideWithValue(true),
    ],
  );
  addTearDown(container.dispose);
  await container.read(sharedPreferencesProvider.future);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        navigatorKey: navigator,
        theme: ThemeData.dark().copyWith(extensions: const [BlizzardEligibility(mode: AppThemeMode.dark)]),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(highContrast: true, textScaler: TextScaler.linear(scale)),
          child: BlizzardPresentation(child: child!),
        ),
        home: Scaffold(
          body: scroll == null && scale == 1
              ? const Center(child: ConnectionButton())
              : SingleChildScrollView(
                  controller: scroll,
                  child: scroll == null
                      ? const ConnectionButton()
                      : const Column(children: [ConnectionButton(), SizedBox(height: 800)]),
                ),
        ),
      ),
    ),
  );
  await tester.pump();
  expect(_lens, findsOneWidget);
  return connection;
}

class _Connection extends ConnectionNotifier {
  int stops = 0;

  @override
  Stream<ConnectionStatus> build() => Stream.value(const Connecting());

  void report(ConnectionStatus status) => state = AsyncData(status);

  @override
  Future<void> toggleConnection() async => stops++;
}

class _Sheets extends BottomSheetsNotifier {
  int profilesOpened = 0;

  @override
  Future<void> showProfilesOverview() async => profilesOpened++;
}
