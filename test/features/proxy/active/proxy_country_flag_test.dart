import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/core/theme/app_theme_mode.dart';
import 'package:hiddify/core/theme/blizzard_theme.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_presentation.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hiddify/features/profile/notifier/active_profile_notifier.dart';
import 'package:hiddify/features/proxy/active/ip_widget.dart';
import 'package:hiddify/features/proxy/model/proxy_entity.dart';
import 'package:hiddify/features/proxy/widget/proxy_tile.dart';
import 'package:hiddify/hiddifycore/generated/v2/hcore/hcore.pb.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

// A proxy out in Germany, in through Iran: by default its flag is Germany's, with Iran's in a
// bubble over it; the split flag stays a choice of its own.
void main() {
  final relay = OutboundInfo(
    tag: 'relay',
    ipinfo: IpInfo(ip: '198.51.100.7', countryCode: 'DE'),
    serverIpinfo: IpInfo(ip: '203.0.113.5', countryCode: 'IR'),
  );

  final bubbleFinder = find.byWidgetPredicate(
    (widget) => widget is CustomPaint && widget.painter.runtimeType.toString() == '_SpeechBubble',
  );

  Future<void> show(WidgetTester tester, ProxyFlag mode, {TextDirection direction = TextDirection.ltr}) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [translationsProvider.overrideWith((ref) => AppLocale.en.build())],
        child: MaterialApp(
          home: Directionality(
            textDirection: direction,
            child: Scaffold(
              body: Center(
                child: Consumer(
                  builder: (context, ref, _) => ref.watch(translationsProvider).hasValue
                      ? proxyCountryFlag(relay.flagCountries(mode), size: 40)
                      : const SizedBox(),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('the bubble: the exit flag, the server in a bubble over it', (tester) async {
    await show(tester, ProxyFlag.bubble);
    expect(find.byType(BubbleCountryFlag), findsOneWidget);
    expect(find.byType(SplitCountryFlag), findsNothing);
    expect(find.bySemanticsLabel('Exit country: DE, Server country: IR'), findsOneWidget);
    // the bubble stays inside the flag's box
    final box = tester.getRect(find.byType(BubbleCountryFlag));
    final bubble = tester.getRect(bubbleFinder);
    expect(box.contains(bubble.topLeft) && box.contains(bubble.bottomRight - const Offset(.01, .01)), isTrue);
    expect(bubble.left, box.left);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the bubble sits on the start side in a right-to-left text', (tester) async {
    await show(tester, ProxyFlag.bubble, direction: TextDirection.rtl);
    final box = tester.getRect(find.byType(BubbleCountryFlag));
    final bubble = tester.getRect(bubbleFinder);
    expect(bubble.right, box.right);
    expect(tester.takeException(), isNull);
  });

  testWidgets('both keeps the split flag', (tester) async {
    await show(tester, ProxyFlag.both);
    expect(find.byType(SplitCountryFlag), findsOneWidget);
    expect(find.byType(BubbleCountryFlag), findsNothing);
  });

  testWidgets('Aurora keeps both flags and a 44-point ping target at 200% text size', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.view.physicalSize = const Size(390, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final russian = await tester.runAsync(AppLocale.ru.build);
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer(
      overrides: [
        translationsProvider.overrideWith((ref) => russian!),
        activeProfileProvider.overrideWith(_NoActiveProfile.new),
      ],
    );
    addTearDown(container.dispose);
    await container.read(sharedPreferencesProvider.future);
    final proxy = OutboundInfo(
      tag: 'Сервер с длинным названием',
      type: 'VLESS',
      urlTestDelay: 1234,
      ipinfo: relay.ipinfo,
      serverIpinfo: relay.serverIpinfo,
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: ThemeData.dark().copyWith(extensions: const [BlizzardEligibility(mode: AppThemeMode.dark)]),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(highContrast: true, textScaler: const TextScaler.linear(2)),
            child: BlizzardPresentation(child: child!),
          ),
          home: Scaffold(body: ProxyTile(proxy, selected: true, onTap: () {}, quiet: true)),
        ),
      ),
    );
    await tester.pump();
    final value = find.text('1234');
    final ping = find.ancestor(of: value, matching: find.byType(InkWell)).first;
    expect(tester.renderObject<RenderParagraph>(value).didExceedMaxLines, isFalse);
    expect(tester.getSize(ping).width, greaterThanOrEqualTo(44));
    expect(tester.getSize(ping).height, greaterThanOrEqualTo(44));
    expect(find.byType(BubbleCountryFlag), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('DE.*IR')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('signal has three bars, latency semantics and a static testing state', (tester) async {
    SharedPreferences.setMockInitialValues({'proxies_ping_style': 'signal'});
    final container = ProviderContainer(
      overrides: [
        translationsProvider.overrideWith((ref) => AppLocale.en.buildSync()),
        activeProfileProvider.overrideWith(_NoActiveProfile.new),
      ],
    );
    addTearDown(container.dispose);
    await container.read(sharedPreferencesProvider.future);

    final signal = find.byKey(const ValueKey('proxy-signal-bars'));
    List<Color> barColors() => tester
        .widgetList<Container>(find.descendant(of: signal, matching: find.byType(Container)))
        .map((bar) => (bar.decoration! as BoxDecoration).color!)
        .toList();

    Future<void> show(int delay, {bool testing = false}) async {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            builder: (context, child) =>
                MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: true), child: child!),
            home: Scaffold(
              body: ProxyTile(
                OutboundInfo(tag: 'Fixture', type: 'VLESS', urlTestDelay: delay),
                selected: false,
                onTap: () {},
                testing: testing,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    for (final (delay, lit) in [(299, 3), (300, 2), (799, 2), (800, 1)]) {
      await show(delay);
      expect(tester.getSize(signal), const Size.square(13));
      expect(barColors(), hasLength(3));
      expect(barColors().where((color) => color.a == 1), hasLength(lit));
      final ping = find.ancestor(of: signal, matching: find.byType(InkWell)).first;
      expect(tester.getSize(ping).shortestSide, greaterThanOrEqualTo(44));
      final target = find.ancestor(
        of: signal,
        matching: find.byWidgetPredicate(
          (widget) => widget is Semantics && widget.properties.value == 'Delay: ${delay}ms',
        ),
      );
      expect(target, findsOneWidget);
    }
    await show(299, testing: true);
    final colors = barColors();
    await tester.pump(const Duration(milliseconds: 900));
    expect(barColors(), colors);
    expect(tester.takeException(), isNull);
  });
}

class _NoActiveProfile extends ActiveProfile {
  @override
  Stream<ProfileEntity?> build() => Stream.value(null);
}
