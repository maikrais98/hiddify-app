import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hiddify/core/preferences/general_preferences.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/core/router/bottom_sheets/bottom_sheets_notifier.dart';
import 'package:hiddify/core/router/go_router/helper/active_breakpoint_notifier.dart';
import 'package:hiddify/core/router/go_router/routing_config_notifier.dart';
import 'package:hiddify/utils/link_parsers.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final scheme in ['luma', 'hiddify']) {
    testWidgets('cold $scheme import preserves the query and fragment until confirmation', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final sheets = _ImportSheets();
      final container = ProviderContainer(
        overrides: [
          isMobileBreakpointProvider.overrideWithValue(true),
          bottomSheetsNotifierProvider.overrideWith(() => sheets),
        ],
      );
      addTearDown(container.dispose);
      await container.read(sharedPreferencesProvider.future);
      final routing = container.read(routingConfigNotifierProvider);
      final router = GoRouter(
        routes: [GoRoute(path: '/', builder: (_, _) => const SizedBox())],
      );
      addTearDown(router.dispose);
      late BuildContext context;
      await tester.pumpWidget(
        Builder(
          builder: (current) {
            context = current;
            return const SizedBox();
          },
        ),
      );

      GoRouterState state(String location, String matchedLocation) => GoRouterState(
        router.configuration,
        uri: Uri.parse(location),
        matchedLocation: matchedLocation,
        fullPath: matchedLocation,
        pathParameters: const {},
        pageKey: ValueKey(matchedLocation),
      );

      final subscription = Uri.https('example.invalid', '/subscription', {'one': 'a&b', 'two': 'two'});
      final link = Uri(
        scheme: scheme,
        host: 'import',
        queryParameters: {'url': subscription.toString(), 'source': 'fixture'},
        fragment: 'fixture-profile',
      ).toString();
      final intro = (await routing.redirect(context, state(link, '/')))!;
      expect(Uri.parse(intro).path, '/intro');
      expect(Uri.parse(intro).queryParameters['url'], link);
      expect(sheets.imports, isEmpty);

      await container.read(Preferences.introCompleted.notifier).update(true);
      expect(await routing.redirect(context, state(intro, '/intro')), '/home');
      tester.binding.scheduleFrame();
      await tester.pump();
      expect(sheets.imports, [(link, true)]);
      final parsed = LinkParser.parse(sheets.imports.single.$1!)!;
      expect(Uri.parse(parsed.url).host, 'example.invalid');
      expect(Uri.parse(parsed.url).queryParameters, subscription.queryParameters);
      expect(parsed.name, 'fixture-profile');
    });
  }
}

class _ImportSheets extends BottomSheetsNotifier {
  final imports = <(String?, bool)>[];

  @override
  Future<void> showAddProfile({String? url, bool triggeredByDeepLink = false, bool paste = false}) async {
    imports.add((url, triggeredByDeepLink));
  }
}
