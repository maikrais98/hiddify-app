import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart' show Unit, unit;
import 'package:hiddify/core/localization/fallback_localizations.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/core/theme/app_theme.dart';
import 'package:hiddify/core/theme/app_theme_mode.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_backdrop.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_presentation.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_scene.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_scene_glass.dart';
import 'package:hiddify/features/profile/cabinet/subscription_cabinet.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hiddify/features/profile/notifier/profile_notifier.dart';
import 'package:hiddify/features/profile/overview/profiles_notifier.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const subscriptionCabinetCaptureKey = ValueKey('subscription_cabinet_capture');
const _openCabinetKey = ValueKey('open_subscription_cabinet_fixture');
const cabinetFixtureGiB = 1024 * 1024 * 1024;
const cabinetFixturePrivateToken = 'private-test-subscription-token';

RemoteProfileEntity cabinetFixtureProfile({
  String id = 'main-subscription',
  String name = 'Север',
  bool active = true,
  DateTime? now,
  String? webPageUrl = 'https://provider.example.com',
  String? supportUrl = 'https://support.example.com/contact',
}) {
  final time = now ?? DateTime.now();
  return RemoteProfileEntity(
    id: id,
    active: active,
    name: name,
    url: 'https://provider.example.com/sub/$cabinetFixturePrivateToken',
    lastUpdate: time.subtract(const Duration(minutes: 27)),
    subInfo: SubscriptionInfo(
      upload: 2 * cabinetFixtureGiB,
      download: (10.4 * cabinetFixtureGiB).round(),
      total: 100 * cabinetFixtureGiB,
      expire: time.add(const Duration(days: 30)),
    ),
    webPageUrl: webPageUrl,
    supportUrl: supportUrl,
  );
}

class CabinetFixtureProfiles extends ProfilesNotifier {
  CabinetFixtureProfiles(this.initial, this.rawConfigs);
  final List<ProfileEntity> initial;
  final Map<String, String> rawConfigs;
  final requestedActivations = <String>[];
  final rawConfigReads = <String>[];

  @override
  Stream<List<ProfileEntity>> build() => Stream.value(initial);

  List<ProfileEntity> get current => state.requireValue;

  void show(List<ProfileEntity> profiles) => state = AsyncData(profiles);

  void showLoading() => state = const AsyncLoading();

  void showLoadError() => state = AsyncError(StateError('Subscription list unavailable'), StackTrace.current);

  @override
  Future<Unit> selectActiveProfile(String id) async {
    requestedActivations.add(id);
    return unit;
  }

  @override
  Future<String> rawConfig(ProfileEntity profile) async {
    rawConfigReads.add(profile.id);
    final config = rawConfigs[profile.id];
    if (config == null) throw StateError('No saved config');
    return config;
  }
}

class CabinetFixtureUpdate extends UpdateProfileNotifier {
  CabinetFixtureUpdate(this.save);
  final void Function(RemoteProfileEntity) save;
  final _result = Completer<RemoteProfileEntity?>();
  RemoteProfileEntity? attempted;
  bool? reportedGlobally;

  @override
  AsyncValue<Unit?> build(String id) {
    ref.keepAlive();
    return const AsyncData(null);
  }

  @override
  Future<void> updateProfile(RemoteProfileEntity profile, {bool isBulk = false, bool reportResult = true}) async {
    attempted = profile;
    reportedGlobally = reportResult;
    state = const AsyncLoading();
    final result = await _result.future;
    if (result != null) {
      save(result);
      state = const AsyncData(unit);
    } else {
      state = AsyncError(StateError(profile.url), StackTrace.current);
    }
  }

  void finish({RemoteProfileEntity? saved}) => _result.complete(saved);
}

Future<
  ({
    Translations t,
    CabinetFixtureProfiles profiles,
    CabinetFixtureUpdate updater,
    Map<String, CabinetFixtureUpdate> updaters,
  })
>
mountSubscriptionCabinet(
  WidgetTester tester, {
  required ProfileEntity? active,
  ProfileEntity? selected,
  List<ProfileEntity>? availableProfiles,
  Map<String, String> rawConfigs = const {},
  LumaDesign design = LumaDesign.aurora,
  AppLocale language = AppLocale.ru,
  double width = 393,
  double height = 852,
  double textScale = 1,
  bool light = false,
  bool highContrast = false,
  bool simple = false,
  bool backdrop = false,
}) async {
  debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  SharedPreferences.setMockInitialValues({});
  final translations = (await tester.runAsync(language.build))!;
  final displayed = selected ?? active;
  final initial = availableProfiles ?? [?active, ?selected];
  final profiles = CabinetFixtureProfiles(initial, rawConfigs);
  void save(RemoteProfileEntity profile) {
    profiles.show([
      for (final before in profiles.current)
        if (before.id == profile.id) profile else before,
    ]);
  }

  final updaters = {
    for (final remote in initial.whereType<RemoteProfileEntity>()) remote.id: CabinetFixtureUpdate(save),
  };
  final updater = updaters[displayed?.id] ?? CabinetFixtureUpdate(save);
  final container = ProviderContainer(
    overrides: [
      translationsProvider.overrideWith((ref) => translations),
      profilesNotifierProvider.overrideWith(() => profiles),
      for (final entry in updaters.entries) updateProfileNotifierProvider(entry.key).overrideWith(() => entry.value),
    ],
  );
  addTearDown(container.dispose);
  await tester.runAsync(() => container.read(sharedPreferencesProvider.future));
  final appTheme = AppTheme(light ? AppThemeMode.light : AppThemeMode.dark, null, design: design);
  await tester.pumpWidget(
    RepaintBoundary(
      key: subscriptionCabinetCaptureKey,
      child: UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: language.flutterLocale,
          supportedLocales: [language.flutterLocale],
          localizationsDelegates: appLocalizationsDelegates,
          theme: light ? appTheme.lightTheme(null) : appTheme.darkTheme(null),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale), highContrast: highContrast),
            child: BlizzardPresentation(child: backdrop ? BlizzardSceneViewport(child: child!) : child!),
          ),
          home: Builder(
            builder: (context) {
              final button = Scaffold(
                backgroundColor: backdrop ? Colors.transparent : null,
                body: Center(
                  child: TextButton(
                    key: _openCabinetKey,
                    onPressed: () => showSubscriptionCabinet(context, profile: selected, simple: simple),
                    child: Text(translations.pages.profiles.cabinet.title),
                  ),
                ),
              );
              return backdrop ? BlizzardBackdrop(preset: BlizzardParticlePreset.staticHero, child: button) : button;
            },
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(_openCabinetKey));
  await tester.pumpAndSettle();
  return (t: translations, profiles: profiles, updater: updater, updaters: updaters);
}
