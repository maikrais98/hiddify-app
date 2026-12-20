import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/features/connection/data/connection_data_providers.dart';
import 'package:hiddify/features/connections/notifier/connections_notifier.dart';
import 'package:hiddify/features/connections/widget/route_test_card.dart';
import 'package:hiddify/hiddifycore/generated/v2/hcore/hcore.pb.dart';
import 'package:hiddify/singbox/model/singbox_config_enum.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final mode in [ServiceMode.proxy, ServiceMode.tun]) {
    testWidgets('Route Test labels the predicted route in ${mode.name} mode', (tester) async {
      tester.view.physicalSize = const Size(320, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final t = AppLocale.en.buildSync();
      const target = 'example.com';
      SharedPreferences.setMockInitialValues({
        'service-mode': (mode == ServiceMode.proxy ? ServiceMode.tun : ServiceMode.proxy).key,
      });
      final container = ProviderContainer(
        overrides: [
          translationsProvider.overrideWith((_) => t),
          appliedServiceModeProvider.overrideWithValue(mode),
          routeTestNotifierProvider.overrideWith(_RoutePrediction.new),
        ],
      );
      addTearDown(container.dispose);
      await container.read(sharedPreferencesProvider.future);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2)),
              child: child!,
            ),
            home: const Scaffold(
              body: SingleChildScrollView(child: RouteTestCard(query: target)),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text(t.pages.connections.routeOf(query: target)), findsOneWidget);
      expect(find.text(t.pages.connections.routeTest.outbound), findsOneWidget);
      expect(
        find.text(t.pages.connections.routeTest.proxyModeNote),
        mode == ServiceMode.proxy ? findsOneWidget : findsNothing,
      );
      expect(tester.takeException(), isNull);
    });
  }

  final connection = Connection(
    id: '1',
    network: 'tcp',
    host: 'www.Example.com',
    destination: '10.0.0.1:443',
    process: r'C:\Program Files\Browser\browser.exe',
    rule: 'domain_suffix=[ir] => route(direct)',
    protocol: 'tls',
    chain: ['select', 'lowest', 'proxy-de'],
  );

  group('connectionMatches', () {
    test('an empty filter shows everything', () {
      expect(connectionMatches(connection, ''), isTrue);
      expect(connectionMatches(connection, '   '), isTrue);
    });

    test('matches the site, program, rule, protocol and proxies, whatever the case', () {
      for (final query in ['example.COM', 'browser.exe', 'route(direct)', 'TLS', 'proxy-de', '10.0.0.1']) {
        expect(connectionMatches(connection, query), isTrue, reason: query);
      }
    });

    test('leaves out what does not match', () {
      expect(connectionMatches(connection, 'netflix'), isFalse);
    });
  });

  test('displayTag drops the hidden part of a tag', () {
    expect(displayTag('direct §hide§'), 'direct');
    expect(displayTag('proxy-de'), 'proxy-de');
  });

  test('programName keeps the file name of a path, and a package name as it is', () {
    expect(programName(r'C:\Program Files\Browser\browser.exe'), 'browser.exe');
    expect(programName('/usr/lib/firefox/firefox'), 'firefox');
    expect(programName('org.example.app'), 'org.example.app');
    expect(programName(''), '');
  });
}

class _RoutePrediction extends RouteTestNotifier {
  @override
  AsyncValue<RouteTestResponse> build() =>
      AsyncData(RouteTestResponse(outbound: 'fixture-proxy', destination: 'example.com:443'));
}
