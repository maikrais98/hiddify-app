import 'dart:math' as math;

import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/model/constants.dart';
import 'package:hiddify/core/preferences/general_preferences.dart';
import 'package:hiddify/core/router/bottom_sheets/bottom_sheets_notifier.dart';
import 'package:hiddify/core/router/dialog/dialog_notifier.dart';
import 'package:hiddify/core/theme/blizzard_theme.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_environment.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_glass.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_presentation.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_sheet.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_surface.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_tooltip.dart';
import 'package:hiddify/features/connection/data/connection_data_providers.dart';
import 'package:hiddify/features/connection/model/connection_status.dart';
import 'package:hiddify/features/connection/notifier/connection_notifier.dart';
import 'package:hiddify/features/home/orbit/design_scene.dart';
import 'package:hiddify/features/home/orbit/orbit_city.dart';
import 'package:hiddify/features/home/widget/connection_button.dart';
import 'package:hiddify/features/profile/cabinet/simple_subscription_data.dart';
import 'package:hiddify/features/profile/cabinet/subscription_cabinet.dart';
import 'package:hiddify/features/profile/notifier/active_profile_notifier.dart';
import 'package:hiddify/features/profile/overview/profiles_notifier.dart';
import 'package:hiddify/features/proxy/active/active_proxy_card.dart';
import 'package:hiddify/features/proxy/active/active_proxy_delay_indicator.dart';
import 'package:hiddify/features/proxy/active/active_proxy_notifier.dart';
import 'package:hiddify/features/proxy/model/proxy_entity.dart';
import 'package:hiddify/features/settings/data/config_option_repository.dart';
import 'package:hiddify/features/settings/widget/app_icon_picker.dart';
import 'package:hiddify/features/simple/interface_mode.dart';
import 'package:hiddify/features/simple/simple_latency.dart';
import 'package:hiddify/singbox/model/singbox_config_enum.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

const _pageInset = 20.0;
const _toolbarHeight = 64.0;
const _largeTextThreshold = 21.0;

class AdvancedHome extends HookConsumerWidget {
  const AdvancedHome({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scroll = useScrollController();
    final t = ref.watch(translationsProvider).requireValue;
    final labels = t.pages.settings.general.design;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final design = BlizzardEligibility.designOf(context);
    final themed = theme.extension<BlizzardEligibility>()?.applied == true && theme.brightness == Brightness.dark;
    final background = themed ? design.background : colors.surface;
    final accent = themed ? design.accent : colors.primary;
    final onAccent = themed ? design.background : colors.onPrimary;
    final opaque = BlizzardEnvironment.opaqueOf(context);
    final largeText = MediaQuery.textScalerOf(context).scale(16) > _largeTextThreshold;
    final connectionState = ref.watch(connectionNotifierProvider);
    final connection = connectionState.hasError ? null : connectionState.value;
    final canMeasure = connection is Connected || connection is NoAvailableProxies;
    final card = canMeasure ? ref.watch(activeProxyCardProvider) : null;
    final proxy = canMeasure ? ref.watch(activeProxyNotifierProvider).value : null;
    final server = card?.server ?? proxy;
    final exit = card?.chain.isExtraSecurity() == true ? card?.hop : server;
    final cities = server == null && exit == null
        ? const <OrbitCity>[]
        : ref.watch(orbitCitiesProvider).value ?? const [];
    final origin = ref.watch(orbitOriginProvider);
    final destination = exit == null ? null : OrbitCity.exit(exit.ipinfo, cities);
    final serverCity = server == null ? null : OrbitCity.exit(server.ipinfo, cities)?.label(context);
    final profiles = ref.watch(hasAnyProfileProvider);
    final active = ref.watch(activeProfileProvider);
    final profile = active.asData?.value;
    final sheets = ref.watch(bottomSheetsNotifierProvider.notifier);
    final mode = ref.watch(appliedServiceModeProvider) ?? ref.watch(ConfigOptions.serviceMode);
    final killSwitch = ref.watch(ConfigOptions.killSwitch);
    final goal = ref.watch(ConfigOptions.defaultProxy);
    final reduceMotion = ref.watch(Preferences.reduceAnimations);
    final health = connection is Connected ? ref.watch(connectionHealthProvider) : null;
    final healthy = connection is Connected && health?.degraded != true && health?.hopPending != true;

    void importProfile() => sheets.showAddProfile();
    void openServers() => context.pushNamed('proxies');
    void openSubscription() => showSubscriptionCabinet(context, profile: profile, simple: true);

    final available = ref.watch(profilesNotifierProvider).value;
    final entry = useMemoized(() => cabinetEntryFor(profile, available, t), [profile, available, t]);
    final profileName = switch (active) {
      AsyncError() => t.pages.settings.general.interfaceMode.loadFailed,
      _ when entry != null => entry.title,
      AsyncData() => labels.emptyProfiles,
      _ => t.pages.profiles.cabinet.loading,
    };
    final quick = _HeaderAction(
      key: const ValueKey('home_quick_settings'),
      label: t.pages.home.quickSettings,
      icon: Icons.tune_rounded,
      onTap: sheets.showQuickSettings,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final padding = MediaQuery.paddingOf(context);
        final height = constraints.maxHeight - padding.vertical;
        final room = ((height - 540) / 170).clamp(0.0, 1.0);
        final statusTop = 16 + 20 * room;
        final controlGap = largeText ? 24.0 : 34 + 48 * room;
        final sceneHeight = 270 + 105 * room;
        final sceneTop = design == LumaDesign.orbit
            ? _orbitSceneTop(
                Size(constraints.maxWidth, sceneHeight),
                origin: origin,
                destination: healthy ? destination : null,
                safeTop: padding.top,
                // Account for the status and the route text above the round control.
                controlTop: padding.top + _toolbarHeight + statusTop + 45 + controlGap,
              )
            : padding.top + _toolbarHeight + 40;
        // Keep Quick Settings pinned when larger text moves the utility links below the fold.
        final pinQuick = largeText;
        final showWordmark = !pinQuick || constraints.maxWidth >= 350;
        Widget? backdrop;
        if (themed && !opaque) {
          backdrop = _AdvancedBackdrop(
            design: design,
            top: sceneTop,
            height: sceneHeight,
            origin: origin,
            destination: healthy ? destination : null,
            reduceMotion: reduceMotion,
            connected: healthy,
          );
          if (design == LumaDesign.orbit) {
            backdrop = ClipRect(
              child: ListenableBuilder(
                listenable: scroll,
                child: backdrop,
                builder: (context, child) =>
                    Transform.translate(offset: Offset(0, scroll.hasClients ? -scroll.offset : 0), child: child),
              ),
            );
          }
        }
        return ColoredBox(
          color: background,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (backdrop != null) backdrop,
              Scaffold(
                backgroundColor: Colors.transparent,
                appBar: AppBar(
                  automaticallyImplyLeading: false,
                  backgroundColor: Colors.transparent,
                  scrolledUnderElevation: 0,
                  toolbarHeight: _toolbarHeight,
                  titleSpacing: _pageInset + 4,
                  title: Semantics(
                    label: Constants.appName,
                    excludeSemantics: true,
                    child: Row(
                      children: [
                        const LumaMark(size: 24),
                        if (showWordmark) ...[
                          const SizedBox(width: 8),
                          const Flexible(child: Text(Constants.appName, maxLines: 1, overflow: TextOverflow.ellipsis)),
                        ],
                      ],
                    ),
                  ),
                  actions: [
                    if (pinQuick) ...[quick, const SizedBox(width: 8)],
                    Semantics(
                      key: const ValueKey('profile_add_button'),
                      child: _HeaderAction(
                        label: t.pages.home.addSubscription,
                        icon: Icons.add_rounded,
                        onTap: importProfile,
                      ),
                    ),
                    const SizedBox(width: 8),
                    _HeaderAction(
                      key: const ValueKey('home_interface_modes'),
                      label: t.pages.settings.general.interfaceMode.title,
                      icon: Icons.settings_outlined,
                      onTap: () => showInterfaceModes(context, ref),
                    ),
                    const SizedBox(width: _pageInset),
                  ],
                ),
                body: SafeArea(
                  top: false,
                  minimum: const EdgeInsets.symmetric(horizontal: _pageInset),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 480),
                      child: CustomScrollView(
                        controller: scroll,
                        physics: const ClampingScrollPhysics(),
                        slivers: [
                          SliverToBoxAdapter(
                            child: Padding(
                              padding: EdgeInsets.only(top: statusTop),
                              child: ConnectionButton(
                                advancedBuilder:
                                    ({
                                      required status,
                                      required action,
                                      required connected,
                                      required checkStatus,
                                      required warning,
                                      required onTap,
                                      required holdControl,
                                      required details,
                                    }) {
                                      final route = connected && healthy ? destination?.label(context) : null;
                                      final statusText = Text(
                                        status,
                                        key: const ValueKey('advanced_connection_status'),
                                        textAlign: TextAlign.center,
                                        style: theme.textTheme.titleLarge?.copyWith(
                                          fontSize: 24,
                                          fontWeight: FontWeight.w600,
                                          color: warning ? colors.error : colors.onSurface,
                                        ),
                                      );
                                      return Column(
                                        crossAxisAlignment: CrossAxisAlignment.stretch,
                                        children: [
                                          if (checkStatus)
                                            BlizzardSurface(
                                              kind: BlizzardSurfaceKind.status,
                                              padding: const EdgeInsets.all(12),
                                              child: Column(
                                                children: [
                                                  statusText,
                                                  const SizedBox(height: 8),
                                                  Text(
                                                    t.pages.settings.general.interfaceMode.statusCheckHelp,
                                                    textAlign: TextAlign.center,
                                                  ),
                                                  const SizedBox(height: 8),
                                                  FilledButton(
                                                    onPressed: onTap,
                                                    child: Text(action, textAlign: TextAlign.center),
                                                  ),
                                                  ...details,
                                                ],
                                              ),
                                            )
                                          else ...[
                                            statusText,
                                            if (warning) ...details,
                                            if (route != null)
                                              Padding(
                                                padding: const EdgeInsets.only(top: 8),
                                                child: BlizzardTooltip(
                                                  message: labels.routeHint,
                                                  child: Text(
                                                    '${origin.label(context)} → $route',
                                                    textAlign: TextAlign.center,
                                                    style: theme.textTheme.bodyMedium,
                                                  ),
                                                ),
                                              ),
                                            SizedBox(height: controlGap),
                                            _ConnectionControl(
                                              label: action == status ? '' : action,
                                              connected: connected,
                                              retry: warning && !canMeasure,
                                              accent: accent,
                                              onAccent: onAccent,
                                              diameter: largeText ? 120 : 126 + 20 * room,
                                              onTap: onTap,
                                              holdControl: holdControl,
                                            ),
                                            if (!warning) ...details,
                                          ],
                                          if (profiles.value == false) ...[
                                            const SizedBox(height: 12),
                                            Center(
                                              child: FilledButton.icon(
                                                onPressed: importProfile,
                                                icon: const Icon(Icons.add_rounded),
                                                label: Text(t.pages.home.addSubscription, textAlign: TextAlign.center),
                                              ),
                                            ),
                                          ],
                                          const SizedBox(height: 20),
                                        ],
                                      );
                                    },
                              ),
                            ),
                          ),
                          SliverToBoxAdapter(
                            child: Material(
                              color: themed && !opaque ? design.panel : colors.surfaceContainerHigh,
                              borderRadius: BorderRadius.circular(32),
                              clipBehavior: Clip.antiAlias,
                              child: Column(
                                children: [
                                  _DestinationRow(
                                    key: const ValueKey('advanced_servers'),
                                    icon: Icons.language_rounded,
                                    label: labels.servers,
                                    accent: accent,
                                    value: server == null || server.tag.isEmpty
                                        ? null
                                        : _RowValue(serverCity ?? server.displayName(t)),
                                    onTap: openServers,
                                  ),
                                  const _DestinationDivider(),
                                  _DestinationRow(
                                    key: const ValueKey('advanced_subscription'),
                                    icon: Icons.layers_outlined,
                                    label: t.pages.settings.general.interfaceMode.subscription,
                                    accent: accent,
                                    value: _RowValue(profileName),
                                    onTap: openSubscription,
                                  ),
                                  const _DestinationDivider(),
                                  _DestinationRow(
                                    key: const ValueKey('advanced_latency'),
                                    icon: Icons.bolt_outlined,
                                    label: labels.latency,
                                    accent: accent,
                                    value: SimpleLatency(delayMs: proxy?.urlTestDelay, showBars: false),
                                    onTap: () => _showLatency(context),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          SliverToBoxAdapter(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              child: Wrap(
                                alignment: WrapAlignment.center,
                                spacing: 8,
                                children: [
                                  if (!pinQuick)
                                    TextButton(
                                      key: const ValueKey('home_quick_settings'),
                                      onPressed: sheets.showQuickSettings,
                                      child: Text(t.pages.home.quickSettings, textAlign: TextAlign.center),
                                    ),
                                  TextButton(
                                    onPressed: sheets.showProfilesOverview,
                                    child: Text(t.pages.profiles.openProfiles, textAlign: TextAlign.center),
                                  ),
                                  if (mode == ServiceMode.proxy)
                                    TextButton(
                                      onPressed: ref.read(dialogNotifierProvider.notifier).showLocalProxy,
                                      child: Text(t.dialogs.localProxy.manual, textAlign: TextAlign.center),
                                    ),
                                  if (killSwitch)
                                    TextButton(
                                      onPressed: () => context.goNamed('killSwitchOptions'),
                                      child: Text(t.pages.killSwitch.title, textAlign: TextAlign.center),
                                    ),
                                  if (profiles.value == true)
                                    TextButton(
                                      onPressed: () => context.goNamed('autoSelect'),
                                      child: Text(goal.present(t), textAlign: TextAlign.center),
                                    ),
                                  if (healthy && health != null)
                                    TextButton(
                                      onPressed: sheets.showConnectionHealth,
                                      child: Text(t.connection.health.title, textAlign: TextAlign.center),
                                    ),
                                  TextButton(
                                    onPressed: () => context.goNamed('leakTest'),
                                    child: Text(t.pages.leakTest.title, textAlign: TextAlign.center),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

double _orbitSceneTop(
  Size scene, {
  required OrbitCity origin,
  required OrbitCity? destination,
  required double safeTop,
  required double controlTop,
}) {
  if (destination == null) return safeTop + _toolbarHeight + 40;
  final pinBottom = [0.0, math.pi / 2, 3 * math.pi / 2]
      .map((phase) {
        final camera = GlobeCamera(scene, origin, destination, phase);
        return math.max(camera.project(origin).dy, camera.project(destination).dy);
      })
      .reduce(math.max);
  const pinClearance = 16.0;
  // The arc bows above its endpoints. Leave room for both pin halos as the globe moves.
  return math.min(safeTop + 16, controlTop - pinBottom - pinClearance);
}

Future<void> _showLatency(BuildContext context) => showBlizzardSheet<void>(
  context: context,
  useRootNavigator: true,
  useSafeArea: true,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (context) => const _LatencySheet(),
);

class _LatencySheet extends ConsumerWidget {
  const _LatencySheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final state = ref.watch(connectionNotifierProvider);
    final status = state.hasError ? null : state.value;
    final canMeasure = status is Connected || status is NoAvailableProxies;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        key: const ValueKey('advanced_latency_sheet'),
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    t.pages.settings.general.design.latency,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                ),
                CloseButton(onPressed: () => Navigator.pop(context)),
              ],
            ),
            if (canMeasure) ...[
              Text(t.pages.proxies.testDelay, textAlign: TextAlign.center),
              const ActiveProxyDelayIndicator(),
              const ActiveProxyFooter(),
            ] else
              Text(t.dialogs.keepTags.offline, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}

class _HeaderAction extends StatelessWidget {
  const _HeaderAction({super.key, required this.label, required this.icon, required this.onTap});

  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final glass = BlizzardPresentation.isActive(context);
    return BlizzardGlass(
      active: glass,
      radius: BlizzardRadii.pill,
      child: SizedBox.square(
        dimension: BlizzardMetrics.toolbarButton,
        child: IconButton(
          onPressed: onTap,
          tooltip: label,
          icon: Icon(icon, size: 22),
          style: IconButton.styleFrom(
            backgroundColor: glass ? Colors.transparent : Theme.of(context).colorScheme.surfaceContainerHigh,
            shape: const CircleBorder(),
          ),
        ).withBlizzardTooltip(),
      ),
    );
  }
}

class _AdvancedBackdrop extends StatelessWidget {
  const _AdvancedBackdrop({
    required this.design,
    required this.top,
    required this.height,
    required this.origin,
    required this.destination,
    required this.reduceMotion,
    required this.connected,
  });

  final LumaDesign design;
  final double top;
  final double height;
  final OrbitCity origin;
  final OrbitCity? destination;
  final bool reduceMotion;
  final bool connected;

  @override
  Widget build(BuildContext context) {
    final aurora = design == LumaDesign.aurora;
    final shade = connected ? (design == LumaDesign.spectrum ? .48 : .22) : .60;
    return IgnorePointer(
      child: ExcludeSemantics(
        child: Stack(
          children: [
            Positioned(
              top: aurora ? 0 : top,
              height: aurora ? top + height : height,
              left: 0,
              right: 0,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (aurora)
                    Image.asset(design.art, fit: BoxFit.cover, alignment: Alignment.topCenter)
                  else
                    DesignScene(design: design, origin: origin, destination: destination, reduceMotion: reduceMotion),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          if (aurora) design.background.withValues(alpha: shade) else design.background,
                          design.background.withValues(alpha: shade),
                          design.background.withValues(alpha: shade),
                          design.background,
                        ],
                        stops: design == LumaDesign.orbit ? const [0, .35, .72, 1] : const [0, .18, .72, 1],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ConnectionControl extends StatelessWidget {
  const _ConnectionControl({
    required this.label,
    required this.connected,
    required this.retry,
    required this.accent,
    required this.onAccent,
    required this.diameter,
    required this.onTap,
    required this.holdControl,
  });

  final String label;
  final bool connected;
  final bool retry;
  final Color accent;
  final Color onAccent;
  final double diameter;
  final VoidCallback? onTap;
  final Widget? holdControl;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final textStyle = Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600);
    if (holdControl case final control?) {
      return Column(
        children: [
          control,
          const SizedBox(height: 12),
          Text(label, textAlign: TextAlign.center, style: textStyle),
        ],
      );
    }
    return Center(
      child: TextButton(
        key: const ValueKey('home_connection_button'),
        style: TextButton.styleFrom(
          foregroundColor: colors.onSurface,
          disabledForegroundColor: colors.onSurfaceVariant,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
        ),
        onPressed: onTap,
        child: Column(
          children: [
            Container(
              width: diameter,
              height: diameter,
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: colors.surfaceContainerHigh.withValues(alpha: BlizzardEnvironment.opaqueOf(context) ? 1 : .58),
                border: Border.all(color: colors.onSurface.withValues(alpha: .30)),
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: connected ? accent : colors.surfaceContainerHigh,
                  shape: BoxShape.circle,
                  border: Border.all(color: colors.onSurface.withValues(alpha: .16)),
                ),
                child: Icon(
                  retry ? Icons.refresh_rounded : Icons.power_settings_new_rounded,
                  size: 44,
                  color: connected ? onAccent : accent,
                ),
              ),
            ),
            if (label.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(label, textAlign: TextAlign.center, style: textStyle),
            ],
          ],
        ),
      ),
    );
  }
}

class _DestinationDivider extends StatelessWidget {
  const _DestinationDivider();

  @override
  Widget build(BuildContext context) => const Divider(indent: 54, endIndent: 20, height: 1);
}

class _DestinationRow extends StatelessWidget {
  const _DestinationRow({
    super.key,
    required this.icon,
    required this.label,
    required this.accent,
    required this.value,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color accent;
  final Widget? value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final title = Text(label, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600));
    final stacked = MediaQuery.textScalerOf(context).scale(16) > _largeTextThreshold;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 68),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(18, 12, 20, 12),
          child: Row(
            children: [
              Icon(icon, size: 22, color: accent),
              const SizedBox(width: 14),
              if (stacked)
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      title,
                      if (value != null) ...[const SizedBox(height: 4), value!],
                    ],
                  ),
                )
              else ...[
                Flexible(flex: 4, fit: FlexFit.tight, child: title),
                if (value != null) ...[
                  const SizedBox(width: 8),
                  Flexible(
                    flex: 5,
                    fit: FlexFit.tight,
                    child: Align(alignment: AlignmentDirectional.centerEnd, child: value),
                  ),
                ],
              ],
              const SizedBox(width: 8),
              Icon(Icons.chevron_right_rounded, size: 18, color: Theme.of(context).colorScheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

class _RowValue extends StatelessWidget {
  const _RowValue(this.value);

  final String value;

  @override
  Widget build(BuildContext context) => Text(
    value,
    maxLines: 2,
    overflow: TextOverflow.ellipsis,
    style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
  );
}
