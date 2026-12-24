import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/model/constants.dart';
import 'package:hiddify/core/preferences/general_preferences.dart';
import 'package:hiddify/core/router/bottom_sheets/bottom_sheets_notifier.dart';
import 'package:hiddify/core/router/dialog/dialog_notifier.dart';
import 'package:hiddify/core/theme/blizzard_theme.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_environment.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_glass.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_scene.dart';
import 'package:hiddify/core/widget/unique_keys_layout.dart';
import 'package:hiddify/features/connection/data/connection_data_providers.dart';
import 'package:hiddify/features/connection/model/connection_failure.dart';
import 'package:hiddify/features/connection/model/connection_status.dart';
import 'package:hiddify/features/connection/notifier/connection_notifier.dart';
import 'package:hiddify/features/home/orbit/design_scene.dart';
import 'package:hiddify/features/home/orbit/orbit_city.dart';
import 'package:hiddify/features/home/widget/connection_button.dart';
import 'package:hiddify/features/profile/cabinet/simple_subscription_data.dart';
import 'package:hiddify/features/profile/cabinet/subscription_cabinet.dart';
import 'package:hiddify/features/profile/notifier/active_profile_notifier.dart';
import 'package:hiddify/features/profile/overview/profiles_notifier.dart';
import 'package:hiddify/features/proxy/active/active_proxy_notifier.dart';
import 'package:hiddify/features/proxy/active/ip_widget.dart';
import 'package:hiddify/features/proxy/keep_top/country_names.dart';
import 'package:hiddify/features/settings/data/config_option_repository.dart';
import 'package:hiddify/features/settings/widget/app_icon_picker.dart';
import 'package:hiddify/features/simple/simple_choices.dart';
import 'package:hiddify/features/simple/simple_label.dart';
import 'package:hiddify/features/simple/simple_latency.dart';
import 'package:hiddify/hiddifycore/core_interface/core_interface_mobile.dart';
import 'package:hiddify/singbox/model/singbox_config_enum.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

part 'simple_home_visuals.dart';

class SimpleHome extends HookConsumerWidget {
  const SimpleHome({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final labels = t.pages.settings.general.interfaceMode;
    final cabinet = t.pages.profiles.cabinet;
    final theme = Theme.of(context);
    final look = _HomeAppearance.of(context);
    final reduceMotion =
        ref.watch(Preferences.reduceAnimations) ||
        BlizzardEnvironment.reduceDecorationOf(context) ||
        MediaQuery.accessibleNavigationOf(context);
    final largeText = MediaQuery.textScalerOf(context).scale(16) > 21;
    final connection = ref.watch(connectionNotifierProvider);
    final status = connection.asData?.value;
    final active = ref.watch(activeProfileProvider);
    final profile = active.asData?.value;
    final hasProfiles = ref.watch(hasAnyProfileProvider).asData?.value;
    final empty = hasProfiles == false;
    final welcome = empty && status is Disconnected && status.connectionFailure == null;
    final running = status?.isRunning ?? false;
    final unknown = status is VpnStatusUnavailable;
    final profiles = ref.watch(profilesNotifierProvider).asData?.value;
    final multipleConfigs = !empty && !unknown && (profiles?.length ?? 0) > 1;
    final mode = ref.watch(appliedServiceModeProvider) ?? ref.watch(ConfigOptions.serviceMode);
    final isProxy = mode == ServiceMode.proxy || mode == ServiceMode.systemProxy;
    final health = status is Connected ? ref.watch(connectionHealthProvider) : null;
    final degraded = health?.degraded == true;
    final hopPending = health?.hopPending == true;
    final failure = switch (connection) {
      AsyncData(value: Disconnected(:final connectionFailure)) => connectionFailure,
      AsyncError(:final error, :final stackTrace) => ConnectionFailure.fromError(error, stackTrace),
      _ => null,
    };
    final card = status is Connected ? ref.watch(activeProxyCardProvider) : null;
    final exit = card?.chain.isExtraSecurity() == true ? card?.hop : card?.server;
    final cities = exit == null ? const <OrbitCity>[] : ref.watch(orbitCitiesProvider).value ?? const [];
    final destination = exit == null || degraded || hopPending ? null : OrbitCity.exit(exit.ipinfo, cities);
    final origin = look.design == LumaDesign.orbit ? ref.watch(orbitOriginProvider) : null;
    final code = exit == null ? null : simpleLocationCountryCode(exit);
    final country = code == null || !countryNames.containsKey(code)
        ? null
        : countryName(code, t.$meta.locale.languageCode);
    final lastPlace = useRef<({String? profileId, String? code, String? country, String city})?>(null);
    if (lastPlace.value?.profileId != profile?.id) lastPlace.value = null;
    if (exit != null && !degraded && !hopPending) {
      lastPlace.value = (
        profileId: profile?.id,
        code: code,
        country: country,
        city: locationName(context, t, exit, cities),
      );
    }
    final place = exit == null && failure == null ? null : lastPlace.value;
    final phase = switch (status) {
      _ when failure != null => _EclipsePhase.error,
      Connected() when degraded => _EclipsePhase.noServers,
      NoAvailableProxies() => _EclipsePhase.noServers,
      Disconnecting() => _EclipsePhase.disconnecting,
      Connecting() || Waiting() || HotReloading() || null => _EclipsePhase.connecting,
      Connected() when hopPending => _EclipsePhase.connecting,
      Connected() => _EclipsePhase.connected,
      _ => _EclipsePhase.off,
    };
    final canChooseLocation = profile != null || running;
    final location =
        country ?? (exit == null ? (running ? labels.choose : labels.offline) : locationName(context, t, exit, cities));

    void showAdd() => ref.read(bottomSheetsNotifierProvider.notifier).showAddProfile();
    void showCabinet() => showSubscriptionCabinet(context, profile: profile, simple: true);

    final entry = useMemoized(() => cabinetEntryFor(profile, profiles, t), [profiles, profile, t]);
    final subscriptionBadge = profile == null ? null : simpleSubscriptionTerm(profile, t, DateTime.now());
    final profileName = switch (active) {
      AsyncError() => labels.loadFailed,
      _ when entry != null => entry.title,
      AsyncData() => cabinet.noSubscription,
      _ => cabinet.loading,
    };

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: look.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: look.background,
        body: LayoutBuilder(
          builder: (context, constraints) {
            final padding = MediaQuery.paddingOf(context);
            final safeHeight = constraints.maxHeight - padding.vertical;
            final room = ((safeHeight - 510) / 245).clamp(0.0, 1.0);
            final needsSpace = status is! Connected || degraded || hopPending || isProxy;
            final statusGap = look.eclipse
                ? 8 + 14 * room
                : needsSpace || largeText
                ? 16 + 10 * room
                : 24 + 40 * room;
            final quiet = status is! Connected || degraded || hopPending;
            final ordinaryStatus = !welcome && !unknown;
            final orbitHero = look.design == LumaDesign.orbit && look.showScene && ordinaryStatus;
            // Leave room between the heading and lens for the globe's horizon and both route pins.
            final routeGap = orbitHero ? 56 - (destination == null && multipleConfigs ? 40 : 20) * room : 0.0;
            final lensGap = look.eclipse ? 24 + 64 * room : 20 + 82 * room + routeGap - (needsSpace ? 46 * room : 0);
            final lensSize = look.eclipse ? 124 + 12 * room : 140 + (needsSpace ? 18 : 44) * room;
            final lowerGap = orbitHero ? 4 + 10 * room : 18 + (look.eclipse ? 28 : 14) * room;
            final sceneTop =
                padding.top +
                (look.eclipse
                    ? 112 + 16 * room
                    : ordinaryStatus
                    ? statusGap + 75
                    : 105);
            // The unmarked globe uses a wider camera, so it needs the full scene height.
            final sceneHeight = orbitHero && destination != null
                ? 84 + 106 * room
                : (lensGap - routeGap + lensSize + (look.eclipse ? 132 : 65)) * (largeText ? 1.08 : 1);
            final backdrop = look.showScene
                ? _HomeBackdrop(
                    look: look,
                    reduceMotion: reduceMotion,
                    quiet: quiet,
                    wave: phase.wave,
                    origin: origin ?? OrbitCity.moscow,
                    destination: destination,
                  )
                : null;

            return Stack(
              fit: StackFit.expand,
              children: [
                if (!orbitHero && backdrop != null)
                  if (look.design == LumaDesign.aurora)
                    Positioned.fill(child: backdrop)
                  else
                    Positioned(top: sceneTop, height: sceneHeight, left: 0, right: 0, child: backdrop),
                SafeArea(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 480),
                      child: CustomScrollView(
                        slivers: [
                          SliverToBoxAdapter(
                            child: _HomeHeader(
                              look: look,
                              importLabel: t.pages.home.addSubscription,
                              onImport: welcome ? null : showAdd,
                            ),
                          ),
                          if (welcome)
                            SliverFillRemaining(
                              hasScrollBody: false,
                              child: _HomeMessage(
                                title: labels.welcomeTitle,
                                detail: labels.welcomeBody,
                                icon: look.eclipse ? Icons.layers_outlined : null,
                                look: look,
                                gap: statusGap,
                                primary: _HomePrimaryAction(
                                  label: t.pages.home.addSubscription,
                                  look: look,
                                  onPressed: showAdd,
                                ),
                              ),
                            )
                          else
                            SliverFillRemaining(
                              hasScrollBody: false,
                              child: ConnectionButton(
                                compactBuilder:
                                    ({
                                      required status,
                                      required action,
                                      required connected,
                                      required onTap,
                                      required holdControl,
                                    }) {
                                      if (unknown) {
                                        return _HomeMessage(
                                          title: status,
                                          detail: labels.statusCheckHelp,
                                          look: look,
                                          gap: statusGap,
                                          icon: Icons.refresh_rounded,
                                          primary: _HomePrimaryAction(label: action, look: look, onPressed: onTap),
                                          secondary: TextButton(
                                            key: const ValueKey('simple_subscription'),
                                            onPressed: showCabinet,
                                            child: SimpleLabel(cabinet.title, center: true),
                                          ),
                                        );
                                      }
                                      final actual = connection.asData?.value;
                                      final failed = failure != null;
                                      final title = switch (actual) {
                                        _ when failed => labels.connectionFailed,
                                        Disconnected() when mode == ServiceMode.tun => labels.vpnDisconnected,
                                        _ when connected && mode == ServiceMode.tun => labels.vpnConnected,
                                        _ => status,
                                      };
                                      final label = failed
                                          ? cabinet.retry
                                          : look.eclipse && actual is Disconnecting
                                          ? labels.disconnectingAction
                                          : action;
                                      final busy =
                                          actual is Connecting ||
                                          actual is Waiting ||
                                          actual is HotReloading ||
                                          actual is Disconnecting ||
                                          hopPending;
                                      final alert = failed || actual is NoAvailableProxies || degraded;
                                      final description = failure?.present(t);
                                      final flag = look.eclipse ? place?.code : code;
                                      return Column(
                                        crossAxisAlignment: CrossAxisAlignment.stretch,
                                        children: [
                                          SizedBox(height: statusGap),
                                          if (look.eclipse)
                                            Padding(
                                              padding: const EdgeInsets.symmetric(horizontal: 20),
                                              child: _EclipseStatus(
                                                key: const ValueKey('simple_connection_status'),
                                                title: switch (phase) {
                                                  _EclipsePhase.off => labels.titleOff,
                                                  _EclipsePhase.connecting => labels.titleConnecting,
                                                  _EclipsePhase.connected => labels.titleConnected,
                                                  _EclipsePhase.disconnecting => labels.titleDisconnecting,
                                                  _EclipsePhase.error => labels.titleError,
                                                  _EclipsePhase.noServers => labels.titleNoServers,
                                                },
                                                subtitle: switch (phase) {
                                                  _EclipsePhase.off => title,
                                                  _EclipsePhase.connecting =>
                                                    isProxy ? t.connection.connecting : labels.vpnConnecting,
                                                  _EclipsePhase.connected => title,
                                                  _EclipsePhase.disconnecting =>
                                                    isProxy ? t.connection.disconnecting : labels.vpnDisconnecting,
                                                  _EclipsePhase.error => labels.connectionFailed,
                                                  _EclipsePhase.noServers => t.connection.noAvailableProxies,
                                                },
                                                phase: phase,
                                                reduceMotion: reduceMotion,
                                                timerLabel: connected && mode == ServiceMode.tun
                                                    ? t.pages.settings.general.design.session
                                                    : null,
                                              ),
                                            )
                                          else
                                            Padding(
                                              padding: const EdgeInsets.symmetric(horizontal: 20),
                                              child: _HomeStatus(
                                                key: const ValueKey('simple_connection_status'),
                                                title: title,
                                                indicator: alert
                                                    ? look.warning
                                                    : connected || busy
                                                    ? look.accent
                                                    : look.muted,
                                              ),
                                            ),
                                          Stack(
                                            clipBehavior: Clip.none,
                                            children: [
                                              // The globe follows the measured heading and scrolls with the lens.
                                              if (orbitHero && backdrop != null)
                                                Positioned(
                                                  top: 10 - 4 * room,
                                                  height: sceneHeight,
                                                  left: 0,
                                                  right: 0,
                                                  child: backdrop,
                                                ),
                                              Padding(
                                                padding: EdgeInsets.only(top: lensGap),
                                                child: Center(
                                                  child: _HomeControl(
                                                    look: look,
                                                    diameter: lensSize,
                                                    reduceMotion: reduceMotion,
                                                    selected: connected,
                                                    busy: busy,
                                                    retry: failed,
                                                    label: label,
                                                    showLabel: look.eclipse || label != title,
                                                    actionGap: look.eclipse ? 12 + 24 * room : 12,
                                                    phase: phase,
                                                    onTap: onTap,
                                                    holdControl: holdControl,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                          if (!look.eclipse && connected && mode == ServiceMode.tun)
                                            _HomeSessionTime(label: t.pages.settings.general.design.session),
                                          if (look.eclipse && description != null)
                                            Padding(
                                              padding: const EdgeInsets.symmetric(horizontal: 20),
                                              child: SimpleLabel(
                                                labels.connectionErrorHelp,
                                                center: true,
                                                style: theme.textTheme.bodySmall?.copyWith(color: look.muted),
                                              ),
                                            ),
                                          if (description != null)
                                            TextButton(
                                              onPressed: () => ref
                                                  .read(dialogNotifierProvider.notifier)
                                                  .showCustomAlertFromErr(description),
                                              child: SimpleLabel(
                                                look.eclipse ? labels.connectionErrorDetails : description.type,
                                                center: true,
                                              ),
                                            ),
                                          if (degraded || hopPending || actual is NoAvailableProxies)
                                            TextButton(
                                              onPressed: ref
                                                  .read(bottomSheetsNotifierProvider.notifier)
                                                  .showConnectionHealth,
                                              child: SimpleLabel(t.connection.health.title, center: true),
                                            ),
                                          if (isProxy)
                                            Padding(
                                              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                                              child: SimpleLabel(
                                                labels.proxy,
                                                center: true,
                                                style: theme.textTheme.bodyMedium,
                                              ),
                                            ),
                                          SizedBox(height: lowerGap),
                                          Padding(
                                            padding: const EdgeInsets.symmetric(horizontal: 20),
                                            child: _HomeCards(
                                              look: look,
                                              location: _HomeRow(
                                                key: const ValueKey('simple_location'),
                                                look: look,
                                                phase: look.eclipse && !reduceMotion ? phase : null,
                                                showCaption: look.eclipse ? place == null : actual is! Connected,
                                                icon: flag != null
                                                    ? IPCountryFlag(countryCode: flag, size: 34, radius: 4)
                                                    : const Icon(Icons.public_rounded, size: 23),
                                                caption: labels.location,
                                                value: look.eclipse
                                                    ? place?.country ??
                                                          place?.city ??
                                                          switch (phase) {
                                                            _EclipsePhase.connecting => t.connection.connecting,
                                                            _EclipsePhase.disconnecting => t.connection.disconnecting,
                                                            _EclipsePhase.noServers ||
                                                            _EclipsePhase.error => labels.choose,
                                                            _ => location,
                                                          }
                                                    : location,
                                                subtitle: look.eclipse && place?.country != place?.city
                                                    ? place?.city
                                                    : null,
                                                accessory:
                                                    actual is Connected &&
                                                        (!look.eclipse || phase == _EclipsePhase.connected)
                                                    ? SimpleLatency(
                                                        delayMs: degraded || hopPending ? null : exit?.urlTestDelay,
                                                        showBars: false,
                                                      )
                                                    : null,
                                                onTap: canChooseLocation
                                                    ? () => showSimpleChoices(context, ref, locations: true)
                                                    : null,
                                              ),
                                              subscription: _HomeRow(
                                                key: const ValueKey('simple_subscription'),
                                                look: look,
                                                showCaption: false,
                                                icon: const Icon(Icons.layers_outlined, size: 24),
                                                caption: labels.subscription,
                                                value: empty ? t.pages.home.addSubscription : profileName,
                                                subtitle: look.eclipse ? labels.subscription : null,
                                                accessory: subscriptionBadge == null
                                                    ? null
                                                    : Text(
                                                        subscriptionBadge,
                                                        style: theme.textTheme.bodyMedium?.copyWith(color: look.muted),
                                                      ),
                                                onTap: empty ? showAdd : showCabinet,
                                              ),
                                            ),
                                          ),
                                          if (multipleConfigs || (look.eclipse && !empty && !unknown))
                                            Align(
                                              child: TextButton(
                                                key: const ValueKey('simple_config'),
                                                onPressed: () => showSimpleChoices(context, ref, locations: false),
                                                child: SimpleLabel(
                                                  labels.chooseConfig,
                                                  center: true,
                                                  style: TextStyle(
                                                    color: look.accent,
                                                    fontSize: 16,
                                                    fontWeight: FontWeight.w500,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          const SizedBox(height: 8),
                                        ],
                                      );
                                    },
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
