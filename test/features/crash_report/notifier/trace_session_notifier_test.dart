import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/features/crash_report/notifier/trace_session_notifier.dart';
import 'package:hiddify/features/log/model/log_level.dart';
import 'package:hiddify/features/route_rules/notifier/rules_notifier.dart';
import 'package:hiddify/features/settings/data/config_option_repository.dart';
import 'package:hiddify/hiddifycore/generated/v2/config/route_rule.pb.dart';
import 'package:hiddify/singbox/model/singbox_config_option.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

void main() {
  late ProviderContainer container;
  late List<SingboxConfigOption> changes;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    container = ProviderContainer(overrides: [rulesNotifierProvider.overrideWith(_NoRules.new)]);
    await container.read(sharedPreferencesProvider.future);
    changes = [];
    container.listen(ConfigOptions.singboxConfigOptions, (_, next) => changes.add(next));
  });
  tearDown(() => container.dispose());

  test('the core is told when a trace session ends, and what it goes back to', () async {
    final trace = container.read(traceSessionProvider.notifier);
    await trace.start();
    await pumpEventQueue();

    final until = container.read(traceSessionProvider)!;
    final on = container.read(ConfigOptions.singboxConfigOptions);
    expect(on.logLevel, LogLevel.trace);
    expect(on.logLevelUntil, until.toUtc());
    expect(on.logLevelAfter, LogLevel.warn);
    expect(on.toJson()['log-level-until'], endsWith('Z'));
    expect(changes, hasLength(1), reason: 'one reconnect for the start');

    await trace.stop();
    await pumpEventQueue();
    final off = container.read(ConfigOptions.singboxConfigOptions);
    expect(off.logLevel, LogLevel.warn);
    expect(off.logLevelUntil, isNull);
    expect(off.logLevelAfter, isNull);
    expect(changes, hasLength(2), reason: 'one reconnect for the end');
  });

  test('a user already on trace stays on it: the core is told no end', () async {
    await container.read(ConfigOptions.logLevel.notifier).update(LogLevel.trace);
    await container.read(traceSessionProvider.notifier).start();
    await pumpEventQueue();
    final on = container.read(ConfigOptions.singboxConfigOptions);
    expect(on.logLevel, LogLevel.trace);
    expect(on.logLevelUntil, isNull);
  });

  for (final key in ['trace-session-level-before', 'trace-session-until']) {
    test('disposing the container while saving $key cancels a first trace start', () async {
      SharedPreferences.setMockInitialValues({});
      final store = _DelayedPreferences('flutter.$key');
      SharedPreferencesStorePlatform.instance = store;
      final scope = ProviderContainer();
      await scope.read(sharedPreferencesProvider.future);
      final start = scope.read(traceSessionProvider.notifier).start();
      await store.entered.future;
      scope.dispose();
      store.release.complete();
      await start;
      final saved = await store.getAll();
      expect(saved.keys, isNot(contains('flutter.trace-session-level-before')));
      expect(saved.keys, isNot(contains('flutter.trace-session-until')));
      expect(saved.values, isNot(contains(LogLevel.trace.name)));
    });
  }
}

class _NoRules extends RulesNotifier {
  @override
  List<Rule> build() => [];
}

class _DelayedPreferences extends InMemorySharedPreferencesStore {
  _DelayedPreferences(this.delayedKey) : super.empty();

  final String delayedKey;
  final entered = Completer<void>();
  final release = Completer<void>();

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (key == delayedKey) {
      entered.complete();
      await release.future;
    }
    return super.setValue(valueType, key, value);
  }
}
