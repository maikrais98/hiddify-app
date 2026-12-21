import 'dart:async';

import 'package:fixnum/fixnum.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/notification/in_app_notification_controller.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/core/router/bottom_sheets/bottom_sheets_notifier.dart';
import 'package:hiddify/core/router/dialog/dialog_notifier.dart';
import 'package:hiddify/features/connection/notifier/connection_notifier.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hiddify/features/profile/notifier/active_profile_notifier.dart';
import 'package:hiddify/features/proxy/data/proxy_data_providers.dart';
import 'package:hiddify/features/proxy/data/proxy_repository.dart';
import 'package:hiddify/features/proxy/model/proxy_failure.dart';
import 'package:hiddify/features/proxy/overview/proxies_overview_notifier.dart';
import 'package:hiddify/features/proxy/overview/proxies_overview_page.dart';
import 'package:hiddify/features/proxy/widget/proxy_tile.dart';
import 'package:hiddify/features/settings/data/config_option_repository.dart';
import 'package:hiddify/hiddifycore/generated/google/protobuf/timestamp.pb.dart';
import 'package:hiddify/hiddifycore/generated/v2/hcore/hcore.pb.dart';
import 'package:hiddify/singbox/model/singbox_config_enum.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The core's side: the test sends each proxy list the core would stream.
class _Repository implements ProxyRepository {
  final updates = StreamController<Either<ProxyFailure, OutboundGroupList>>.broadcast();
  bool selectFails = false;
  final selectionStarted = Completer<void>();
  Completer<Either<ProxyFailure, Unit>>? pendingSelection;
  final tested = <String>[];

  @override
  Stream<Either<ProxyFailure, OutboundGroupList>> watchProxies() => updates.stream;

  @override
  TaskEither<ProxyFailure, Unit> selectProxy(String groupTag, String outboundTag) {
    if (pendingSelection case final pending?) {
      return TaskEither(() {
        selectionStarted.complete();
        return pending.future;
      });
    }
    return selectFails ? TaskEither.left(const ProxyFailure.unexpected()) : TaskEither.right(unit);
  }

  bool testFails = false;

  @override
  TaskEither<ProxyFailure, Unit> urlTestProxies(List<String> tags) {
    tested.addAll(tags);
    return testFails ? TaskEither.left(const ProxyFailure.unexpected()) : TaskEither.right(unit);
  }

  @override
  TaskEither<ProxyFailure, Unit> urlTest(String groupTag) {
    tested.add(groupTag);
    return testFails ? TaskEither.left(const ProxyFailure.unexpected()) : TaskEither.right(unit);
  }

  final uploaded = <(String, int)>[];

  @override
  TaskEither<ProxyFailure, Unit> uploadTest(String tag, int bytes) {
    uploaded.add((tag, bytes));
    return TaskEither.right(unit);
  }

  final downloaded = <(String, int)>[];
  int cleared = 0;

  @override
  TaskEither<ProxyFailure, Unit> clearSpeedTests() {
    cleared++;
    return TaskEither.right(unit);
  }

  int usedMarksCleared = 0;
  bool clearUsedMarksFails = false;

  @override
  TaskEither<ProxyFailure, Unit> clearUsedMarks() {
    usedMarksCleared++;
    return clearUsedMarksFails ? TaskEither.left(const ProxyFailure.unexpected()) : TaskEither.right(unit);
  }

  @override
  TaskEither<ProxyFailure, Unit> downloadTest(String tag, int bytes) {
    downloaded.add((tag, bytes));
    return TaskEither.right(unit);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Notifications extends InAppNotificationController {
  final errors = <String>[];

  @override
  void showErrorToast(String message) => errors.add(message);
}

class _NoActiveProfile extends ActiveProfile {
  @override
  Stream<ProfileEntity?> build() => Stream.value(null);
}

class _Dialogs extends DialogNotifier {
  final opened = <String>[];

  @override
  Future<void> showProxyInfo({required OutboundInfo outboundInfo}) async => opened.add(outboundInfo.tag);
}

class _ProfilesSheet extends BottomSheetsNotifier {
  int opened = 0;

  @override
  Future<void> showProfilesOverview() async => opened++;
}

/// A proxy as the core reports it; [testedAt] is the second its ping was measured. The core sends
/// the ping again as sort_delay, which the list sorts by.
OutboundInfo proxy(String tag, int delay, {int testedAt = 1, bool group = false}) => OutboundInfo(
  tag: tag,
  isGroup: group,
  urlTestDelay: delay,
  sortDelay: delay,
  urlTestTime: Timestamp.fromDateTime(DateTime.fromMillisecondsSinceEpoch(testedAt * 1000, isUtc: true)),
);

void main() {
  late _Repository repository;
  late _Notifications notifications;
  late ProviderContainer container;
  late _Dialogs dialogs;
  late _ProfilesSheet profilesSheet;

  Future<void> open(WidgetTester tester, {bool running = true}) async {
    SharedPreferences.setMockInitialValues({'haptic_feedback': false});
    repository = _Repository();
    notifications = _Notifications();
    dialogs = _Dialogs();
    profilesSheet = _ProfilesSheet();
    container = ProviderContainer(
      overrides: [
        serviceRunningProvider.overrideWithValue(running),
        activeProfileProvider.overrideWith(_NoActiveProfile.new),
        dialogNotifierProvider.overrideWith(() => dialogs),
        bottomSheetsNotifierProvider.overrideWith(() => profilesSheet),
        proxyRepositoryProvider.overrideWithValue(repository),
        inAppNotificationControllerProvider.overrideWithValue(notifications),
        translationsProvider.overrideWith((ref) => AppLocale.en.build()),
      ],
    );
    addTearDown(container.dispose);
    await tester.runAsync(() => container.read(sharedPreferencesProvider.future));
    await tester.runAsync(() => container.read(translationsProvider.future));
    // the page listens while it is open
    container.listen(proxiesOverviewNotifierProvider, (_, _) {});
    await tester.pump();
  }

  ProxiesOverviewNotifier notifier() => container.read(proxiesOverviewNotifierProvider.notifier);

  List<String> rows() => [
    for (final item in container.read(proxiesOverviewNotifierProvider).requireValue!.items) item.tag,
  ];

  /// The rows the page shows after the core streams [items], with [selected] picked (the first by default).
  Future<List<String>> stream(WidgetTester tester, List<OutboundInfo> items, {String? selected}) async {
    final group = OutboundGroup(tag: 'select', selected: selected ?? items.first.tag, items: items);
    repository.updates.add(right(OutboundGroupList(items: [group])));
    await tester.pump();
    return rows();
  }

  testWidgets('a failed selection tells the user', (tester) async {
    await open(tester);
    await stream(tester, [proxy('a', 300), proxy('b', 100)]);
    repository.selectFails = true;
    expect(await notifier().changeProxy('select', 'b'), isFalse);
    expect(notifications.errors, [container.read(translationsProvider).requireValue.pages.proxies.switchFailed]);
    expect(container.read(proxiesOverviewNotifierProvider).requireValue!.selected, 'a');
  });

  testWidgets('a successful selection keeps the group streamed during the request', (tester) async {
    await open(tester);
    await stream(tester, [proxy('a', 100), proxy('b', 200)]);
    final oldGroup = notifier().mainGroup!;
    final pending = repository.pendingSelection = Completer<Either<ProxyFailure, Unit>>();
    final selection = notifier().changeProxy('select', 'b');
    await repository.selectionStarted.future;

    expect(await stream(tester, [proxy('a', 100), proxy('b', 400), proxy('c', 300)]), ['a', 'c', 'b']);
    final replacement = notifier().mainGroup!;
    expect(replacement, isNot(same(oldGroup)));
    expect(replacement.selected, 'a');
    pending.complete(right(unit));

    expect(await selection, isTrue);
    expect(container.read(proxiesOverviewNotifierProvider).requireValue, same(replacement));
    expect(replacement.selected, 'b');
    expect(rows(), ['a', 'b', 'c']);
    expect(notifications.errors, isEmpty);
  });

  // #2838: the failure was rethrown from a tap nothing awaits and ended as an uncaught error
  testWidgets('a failed ping test tells the user instead of throwing', (tester) async {
    await open(tester);
    await stream(tester, [proxy('a', 300), proxy('b', 100)]);
    repository.testFails = true;
    await notifier().urlTest('select');
    // the keep top card and the picker stop waiting for results on this
    expect(await notifier().urlTestProxies(['a', 'b']), isFalse);
    final failed = container.read(translationsProvider).requireValue.pages.proxies.testFailed;
    expect(notifications.errors, [failed, failed]);
  });

  testWidgets('the picked proxy stays in its row while the rest re-sorts', (tester) async {
    await open(tester);
    expect(await stream(tester, [proxy('a', 100), proxy('b', 200), proxy('c', 300)]), ['a', 'b', 'c']);
    await notifier().changeProxy('select', 'b');
    // its new ping would send it to the end
    expect(await stream(tester, [proxy('a', 100), proxy('b', 900), proxy('c', 300)], selected: 'b'), ['a', 'b', 'c']);
    // the others still sort
    expect(await stream(tester, [proxy('a', 500), proxy('b', 900), proxy('c', 300)], selected: 'b'), ['c', 'b', 'a']);
  });

  testWidgets('the row is free again once another proxy is selected elsewhere', (tester) async {
    await open(tester);
    await stream(tester, [proxy('a', 100), proxy('b', 200), proxy('c', 300)]);
    await notifier().changeProxy('select', 'b');
    expect(await stream(tester, [proxy('a', 100), proxy('b', 900), proxy('c', 300)], selected: 'a'), ['a', 'c', 'b']);
  });

  testWidgets('picking lowest pins the lowest row, not the proxy lowest picks', (tester) async {
    await open(tester);
    final before = [
      proxy('balance', 200, group: true),
      proxy('lowest', 300, group: true),
      proxy('a', 100),
      proxy('b', 150),
    ];
    expect(await stream(tester, before), ['balance', 'lowest', 'a', 'b']);
    await notifier().changeProxy('select', 'lowest');
    // lowest's new ping would move it up; a and b, among them lowest's pick, still re-sort
    final after = [
      proxy('balance', 200, group: true),
      proxy('lowest', 50, group: true),
      proxy('a', 400),
      proxy('b', 150),
    ];
    expect(await stream(tester, after, selected: 'lowest'), ['balance', 'lowest', 'b', 'a']);
  });

  group('proxy row', () {
    /// One row of the page, for [info].
    Future<void> row(WidgetTester tester, OutboundInfo info) async {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(body: ProxyTile(info, selected: false, onTap: () {})),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));
    }

    // the ping's own tap area, inside the row's
    Finder ping() => find.descendant(of: find.byType(ListTile), matching: find.byType(InkWell)).last;

    testWidgets('a tap on the ping tests only that proxy', (tester) async {
      await open(tester);
      await stream(tester, [proxy('a', 300), proxy('b', 100)]);
      await row(tester, proxy('b', 100));
      await tester.tap(ping());
      await tester.pump();
      expect(repository.tested, ['b']);
    });

    testWidgets("a long press on the ping tests the proxy's upload speed", (tester) async {
      await open(tester);
      await row(tester, proxy('a', 182));
      await tester.longPress(ping());
      await tester.pump(const Duration(milliseconds: 500));
      expect(repository.uploaded, [('a', 1 << 20)]);
      expect(repository.tested, isEmpty);
    });

    testWidgets('the signal style switch keeps the choice', (tester) async {
      await open(tester);
      await row(tester, proxy('a', 182));
      expect(find.text('182'), findsOneWidget);
      await tester.runAsync(() => container.read(proxyPingStyleNotifierProvider.notifier).toggle());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(container.read(proxyPingStyleNotifierProvider), ProxyPingStyle.signal);
      expect(find.text('182'), findsNothing);
      final saved = await tester.runAsync(SharedPreferences.getInstance);
      expect(saved!.getString('proxies_ping_style'), 'signal');
    });

    testWidgets('a proxy that gave up says so; a waiting one shows its status, not the core mark', (tester) async {
      await open(tester);
      final t = container.read(translationsProvider).requireValue;
      await row(tester, OutboundInfo(tag: 'd', type: 'DNSTT ❌ Failed', status: Status.FAILED));
      expect(find.text(t.pages.proxies.status.failed), findsOneWidget);
      await row(tester, OutboundInfo(tag: 'w', type: 'WARP ⏳ Connecting...', status: Status.CONNECTING));
      expect(find.text('WARP'), findsOneWidget);
      expect(find.textContaining(t.pages.proxies.status.connecting), findsOneWidget);
      expect(find.textContaining('⏳'), findsNothing);
    });

    testWidgets('a proxy the user picked before shows the history mark; another does not', (tester) async {
      await open(tester);
      final t = container.read(translationsProvider).requireValue;
      await row(tester, proxy('a', 182));
      expect(find.byIcon(Icons.history_rounded), findsNothing);
      await row(tester, proxy('b', 182)..lastUse = Int64(DateTime(2026, 12, 7, 14, 5).millisecondsSinceEpoch));
      expect(find.byIcon(Icons.history_rounded), findsOneWidget);
      // the tooltip says when, the last time
      final tooltip = tester.widget<Tooltip>(
        find.ancestor(of: find.byIcon(Icons.history_rounded), matching: find.byType(Tooltip)).first,
      );
      expect(tooltip.message, startsWith(t.pages.proxies.usedBefore));
      expect(tooltip.message, contains('2:05'));
    });
  });

  for (final width in [320.0, 390.0]) {
    testWidgets('server actions and a full ping fit at ${width.toInt()} and 200%', (tester) async {
      tester.view.physicalSize = Size(width, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await open(tester);
      final server = proxy('Singapore', 10456)..tagDisplay = 'Singapore';
      await stream(tester, [server]);
      var selected = 0;
      final t = container.read(translationsProvider).requireValue;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2)),
              child: child!,
            ),
            home: Scaffold(
              body: Align(
                alignment: AlignmentDirectional.topStart,
                child: ProxyTile(server, selected: true, onTap: () => selected++, showDetailsButton: true, quiet: true),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final name = find.text('Singapore');
      final details = find.widgetWithIcon(IconButton, Icons.info_outline_rounded);
      final ping = find.widgetWithText(Tooltip, t.pages.proxies.delay.value(delay: 10456));
      final value = find.text(t.pages.proxies.delay.value(delay: 10456));
      expect(value, findsOneWidget);
      expect(tester.renderObject<RenderParagraph>(value).didExceedMaxLines, isFalse);
      expect(tester.getRect(ping).overlaps(tester.getRect(details)), isFalse);
      expect(tester.getRect(ping).contains(tester.getCenter(value)), isTrue);
      expect(tester.getSize(details).shortestSide, greaterThanOrEqualTo(44));
      expect(find.bySemanticsLabel(t.pages.proxies.serverDetails), findsOneWidget);

      await tester.tap(name);
      await tester.longPress(name);
      await tester.tap(ping);
      await tester.tap(details);
      await tester.pumpAndSettle();
      expect(selected, 1);
      expect(dialogs.opened, ['Singapore', 'Singapore']);
      expect(repository.tested, ['Singapore']);

      // The row, meter and details are separate keyboard focus stops.
      for (var i = 0; i < 3; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(dialogs.opened, ['Singapore', 'Singapore', 'Singapore']);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2)),
              child: child!,
            ),
            home: const ProxiesOverviewPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final groupTest = find.widgetWithIcon(IconButton, Icons.bolt_rounded);
      expect(tester.getRect(groupTest).bottom, lessThan(tester.getRect(ping).top));
      expect(tester.renderObject<RenderParagraph>(value).didExceedMaxLines, isFalse);
      await tester.tap(groupTest);
      await tester.pump();
      expect(repository.tested, ['Singapore', 'select']);
      expect(tester.takeException(), isNull);
    });
  }

  for (final running in [true, false]) {
    testWidgets('an empty proxy list opens the profiles sheet (running: $running)', (tester) async {
      await open(tester, running: running);
      if (running) await stream(tester, [], selected: '');
      final t = container.read(translationsProvider).requireValue;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: ProxiesOverviewPage()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(running ? t.pages.proxies.empty : t.pages.proxies.connectToSeeProxies), findsOneWidget);
      await tester.tap(find.text(t.pages.profiles.openProfiles));
      expect(profilesSheet.opened, 1);
    });
  }

  testWidgets('clearing the used marks asks the core', (tester) async {
    await open(tester);
    await notifier().clearUsedMarks();
    expect(repository.usedMarksCleared, 1);
    expect(notifications.errors, isEmpty);
  });

  testWidgets('a failed clearing of the used marks tells the user', (tester) async {
    await open(tester);
    repository.clearUsedMarksFails = true;
    await notifier().clearUsedMarks();
    final t = container.read(translationsProvider).requireValue;
    expect(notifications.errors, [t.pages.proxies.clearUsedMarksFailed]);
  });

  testWidgets('by last use: groups, then the proxy picked last, then the ones never picked', (tester) async {
    await open(tester);
    await tester.runAsync(() => container.read(proxiesSortNotifierProvider.notifier).update(ProxiesSort.lastUse));
    // the list rebuilds for the new order on its next read: it subscribes again before the core
    // streams, as the page's listener makes it do in the app
    container.read(proxiesOverviewNotifierProvider);
    await tester.pump();
    final items = [
      proxy('never', 100),
      proxy('old', 100)..lastUse = Int64(1000),
      proxy('lowest', 100, group: true),
      proxy('latest', 100)..lastUse = Int64(2000),
    ];
    expect(await stream(tester, items, selected: 'lowest'), ['lowest', 'latest', 'old', 'never']);
  });

  testWidgets('a speed test of a short list tests its group, with the megabytes of the settings', (tester) async {
    await open(tester);
    await stream(tester, [proxy('lowest', 100, group: true), proxy('a', 100), proxy('b', 200)]);
    await tester.runAsync(() => container.read(ConfigOptions.uploadTestSize.notifier).update(2));
    await notifier().speedTestAll();
    expect(repository.uploaded, [('select', 2 << 20)]);
  });

  testWidgets('a speed test of a long list tests only the fastest, one by one, the way it is set', (tester) async {
    await open(tester);
    await stream(tester, [proxy('a', 300), proxy('b', 100), proxy('c', 200), proxy('d', 65535)]);
    await tester.runAsync(() async {
      await container.read(ConfigOptions.uploadTestLimit.notifier).update(2);
      await container.read(ConfigOptions.speedTestDirection.notifier).update(SpeedTestDirection.download);
    });
    await notifier().speedTestAll();
    expect(repository.downloaded, [('b', 1 << 20), ('c', 1 << 20)]);
    expect(repository.uploaded, isEmpty);
  });

  testWidgets('a speed test set to all of them tests the group', (tester) async {
    await open(tester);
    await stream(tester, [proxy('a', 300), proxy('b', 100), proxy('c', 200)]);
    await tester.runAsync(() => container.read(ConfigOptions.uploadTestLimit.notifier).update(0));
    await notifier().speedTestAll();
    expect(repository.uploaded, [('select', 1 << 20)]);
  });

  test('the fastest proxies are those that answered, by their ping', () {
    final proxies = [
      proxy('slow', 900),
      proxy('dead', 65535),
      proxy('fast', 80),
      proxy('untested', 0),
      proxy('mid', 300),
    ];
    expect(fastestProxies(proxies, 2), ['fast', 'mid']);
    expect(fastestProxies(proxies, 10), ['fast', 'mid', 'slow']);
  });

  test('a proxy at rest, not tested in this run, counts by its ping of the run before', () {
    final proxies = [
      proxy('running', 120),
      OutboundInfo(tag: 'resting', resting: true, sortDelay: 40),
      OutboundInfo(tag: 'failed now', urlTestDelay: 65535, sortDelay: 30),
      OutboundInfo(tag: 'never tested', resting: true),
    ];
    expect(fastestProxies(proxies, 10), ['resting', 'running']);
  });

  test('by upload speed: this run first, then the cached, then by download, then by ping', () {
    OutboundInfo speeds(String tag, int up, int down, int delay, {bool cached = false}) => OutboundInfo(
      tag: tag,
      uploadSpeed: Int64(up),
      uploadSpeedCached: cached,
      downloadSpeed: Int64(down),
      urlTestDelay: delay,
    );
    final proxies = [
      speeds('untested', 0, 0, 90),
      speeds('cached, fastest', 900, 0, 50, cached: true),
      speeds('slow up', 100, 900, 50),
      speeds('fast up, slow down', 500, 100, 300),
      speeds('fast up, fast down, slow ping', 500, 800, 400),
      speeds('fast up, fast down, fast ping', 500, 800, 120),
      speeds('cached, slower', 300, 0, 50, cached: true),
      speeds('failed up', -1, 900, 40),
    ]..sort((a, b) => compareBySpeeds(a, b, uploadFirst: true));
    expect(proxies.map((e) => e.tag), [
      // this run's uploads, the fastest first
      'fast up, fast down, fast ping',
      'fast up, fast down, slow ping',
      'fast up, slow down',
      'slow up',
      // then the earlier runs', the fastest first
      'cached, fastest',
      'cached, slower',
      // no upload: by download, then ping
      'failed up',
      'untested',
    ]);
    // by download: equal downloads go by upload, a failed one after a measured one
    proxies.sort((a, b) => compareBySpeeds(a, b, uploadFirst: false));
    expect(proxies.take(2).map((e) => e.tag), ['slow up', 'failed up']);
  });

  // hiddify-core proxy_filter: a routing rule's group is shown next to the main one, and picked in
  testWidgets('the page switches between the main group and a routing rule\'s', (tester) async {
    await open(tester);
    const rule = '🇩🇪 §rule-1§';
    OutboundGroupList list({bool withRule = true}) => OutboundGroupList(
      items: [
        OutboundGroup(tag: 'select', selectable: true, selected: 'a', items: [proxy('a', 100), proxy('de', 200)]),
        // the auto groups are not switched to: the page lists them inside their group
        OutboundGroup(tag: 'lowest', selected: 'a', items: [proxy('a', 100)]),
        if (withRule) ...[
          OutboundGroup(
            tag: rule,
            selectable: true,
            selected: 'lowest §rule-1§',
            items: [proxy('lowest §rule-1§', 200, group: true), proxy('de', 200)],
          ),
          OutboundGroup(tag: 'lowest §rule-1§', selected: 'de', items: [proxy('de', 200)]),
        ],
      ],
    );
    repository.updates.add(right(list()));
    await tester.pump();
    expect(notifier().groups.map((g) => g.tag), ['select', rule]);
    expect(container.read(proxiesOverviewNotifierProvider).requireValue!.tag, 'select');

    await notifier().showGroup(rule);
    expect(container.read(proxiesOverviewNotifierProvider).requireValue!.tag, rule);
    expect(rows(), ['lowest §rule-1§', 'de']);
    // the next list keeps the group shown
    repository.updates.add(right(list()));
    await tester.pump();
    expect(container.read(proxiesOverviewNotifierProvider).requireValue!.tag, rule);

    // the rule is gone: back to the main group
    repository.updates.add(right(list(withRule: false)));
    await tester.pump();
    expect(container.read(proxiesOverviewNotifierProvider).requireValue!.tag, 'select');
    expect(notifier().groups.map((g) => g.tag), ['select']);
  });
}
