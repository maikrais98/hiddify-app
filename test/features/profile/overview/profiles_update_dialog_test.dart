import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hiddify/features/profile/model/profile_failure.dart';
import 'package:hiddify/features/profile/notifier/profiles_update_run.dart';
import 'package:hiddify/features/profile/overview/profiles_update_dialog.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final now = DateTime.now();

  RemoteProfileEntity remote(String id) =>
      ProfileEntity.remote(id: id, active: false, name: id, url: 'https://example.com/sub-$id', lastUpdate: now)
          as RemoteProfileEntity;

  ProviderContainer container() {
    final c = ProviderContainer(overrides: [translationsProvider.overrideWith((ref) => AppLocale.en.build())]);
    addTearDown(c.dispose);
    return c;
  }

  test('a run reports each step, then ends; closing its dialog keeps it only while it runs', () {
    final c = container();
    final run = c.read(profilesUpdateRunProvider.notifier);
    run.begin();
    expect(run.isRunning, isTrue);
    run.plan([remote('a'), remote('b')], localCount: 3);
    run.step('a', ProfileUpdateStep.updating);
    expect(c.read(profilesUpdateRunProvider)!.current!.profile.id, 'a');
    run.step('a', ProfileUpdateStep.updated);
    run.step('b', ProfileUpdateStep.failed, error: const ProfileFailure.unexpected(), failingSince: now);

    run.closed();
    expect(c.read(profilesUpdateRunProvider)!.expanded, isFalse, reason: 'minimized while it runs');

    run.finish();
    final state = c.read(profilesUpdateRunProvider)!;
    expect((state.done, state.total, state.updated, state.failures.length, state.localCount), (2, 2, 1, 1, 3));

    run.closed();
    expect(c.read(profilesUpdateRunProvider), isNull, reason: 'gone once it ended');
  });

  testWidgets('progress and summary remain readable and scrollable at 320 pt with 200% text', (tester) async {
    final c = container();
    final t = await c.read(translationsProvider.future);
    final strings = t.pages.profiles.updateAll;
    final entries = [for (var i = 1; i <= 18; i++) remote('Service ${i.toString().padLeft(2, '0')}')];
    final run = c.read(profilesUpdateRunProvider.notifier)
      ..begin()
      ..plan(entries, localCount: 2)
      ..step(entries.first.id, ProfileUpdateStep.updating);
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showDialog<void>(context: context, builder: (_) => const ProfilesUpdateDialog()),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text(strings.background).hitTestable(), findsOneWidget);
    final viewport = find.descendant(of: find.byType(CustomScrollView), matching: find.byType(Scrollable));
    final last = find.text(entries.last.name).hitTestable();
    expect(viewport.hitTestable(), findsOneWidget);
    expect(tester.state<ScrollableState>(viewport).position.viewportDimension, greaterThan(0));
    expect(last, findsNothing);
    await tester.scrollUntilVisible(last, 120, scrollable: viewport, maxScrolls: 40);
    await tester.pump();
    expect(last, findsOneWidget);
    expect(find.text(strings.background).hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);

    for (final entry in entries) {
      run.step(entry.id, ProfileUpdateStep.updated);
    }
    run.finish();
    await tester.pumpAndSettle();
    expect(tester.state<ScrollableState>(viewport).position.pixels, 0);
    expect(find.text(strings.doneTitle).hitTestable(), findsOneWidget);
    for (final label in [strings.stat.updated, strings.stat.files, strings.stat.failed]) {
      final caption = find.text(label);
      await tester.ensureVisible(caption);
      await tester.pumpAndSettle();
      expect(caption.hitTestable(), findsOneWidget);
      expect(tester.widget<Text>(caption).maxLines, isNull);
    }
    expect(tester.takeException(), isNull);
    await tester.tap(find.text(t.common.done).hitTestable());
    await tester.pumpAndSettle();
    expect(find.byType(ProfilesUpdateDialog), findsNothing);
  });

  testWidgets('URL-derived names stay private and distinct in the deletion summary', (tester) async {
    final c = container();
    final t = await c.read(translationsProvider.future);
    final entries = [
      for (final id in ['b', 'a']) remote(id).copyWith(name: 'token-$id', url: 'https://example.com/token-$id'),
    ];
    final update = c.read(profilesUpdateRunProvider.notifier)
      ..begin()
      ..plan(entries, localCount: 0);
    for (final item in entries) {
      update.step(
        item.id,
        ProfileUpdateStep.failed,
        error: const ProfileFailure.unexpected(),
        failingSince: now.subtract(const Duration(days: 4)),
      );
    }
    update.finish();
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: const MaterialApp(home: Scaffold(body: ProfilesUpdateDialog())),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('token-'), findsNothing);
    for (final index in [1, 2]) {
      expect(find.widgetWithText(CheckboxListTile, '$index · ${t.common.profile}'), findsOneWidget);
    }
    await tester.tap(find.widgetWithText(CheckboxListTile, '1 · ${t.common.profile}'));
    await tester.pump();
    expect(find.text(t.pages.profiles.updateAll.stale.delete(count: 1)), findsOneWidget);
  });

  testWidgets('the summary counts updated, files and failed, and offers deleting the ones failing for days', (
    tester,
  ) async {
    final c = container();
    final t = await c.read(translationsProvider.future);
    final strings = t.pages.profiles.updateAll;
    final run = c.read(profilesUpdateRunProvider.notifier)
      ..begin()
      ..plan([remote('fresh'), remote('broken'), remote('dead'), remote('ok1'), remote('ok2')], localCount: 4)
      ..step('ok1', ProfileUpdateStep.updated)
      ..step('ok2', ProfileUpdateStep.updated)
      ..step('fresh', ProfileUpdateStep.updated)
      ..step(
        'broken',
        ProfileUpdateStep.failed,
        error: const ProfileFailure.unexpected(),
        failingSince: now.subtract(const Duration(hours: 5)),
      )
      ..step(
        'dead',
        ProfileUpdateStep.failed,
        error: const ProfileFailure.unexpected(),
        failingSince: now.subtract(const Duration(days: 4)),
      )
      ..finish();
    expect(run.isRunning, isFalse);

    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: const MaterialApp(home: Scaffold(body: ProfilesUpdateDialog())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(strings.doneTitle), findsOneWidget);
    expect(find.text('3'), findsOneWidget, reason: 'updated');
    expect(find.text('4'), findsOneWidget, reason: 'files');
    expect(find.text('2'), findsOneWidget, reason: 'failed');
    expect(find.text(strings.local(count: 4)), findsOneWidget);

    // only the one failing for over 3 days is offered for deleting, checked
    expect(find.text(strings.stale.title), findsOneWidget);
    expect(find.widgetWithText(CheckboxListTile, 'dead'), findsOneWidget);
    expect(find.widgetWithText(CheckboxListTile, 'broken'), findsNothing);
    expect(find.text('broken'), findsOneWidget, reason: 'listed with its error');
    expect(find.text(strings.stale.delete(count: 1)), findsOneWidget);

    await tester.tap(find.widgetWithText(CheckboxListTile, 'dead'));
    await tester.pump();
    expect(find.text(strings.stale.delete(count: 0)), findsOneWidget);
  });
}
