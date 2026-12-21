import 'package:dartx/dartx.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hiddify/core/app_info/app_info_provider.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/model/constants.dart';
import 'package:hiddify/core/router/bottom_sheets/bottom_sheets_notifier.dart';
import 'package:hiddify/core/router/dialog/dialog_notifier.dart';
import 'package:hiddify/core/router/go_router/helper/active_breakpoint_notifier.dart';
import 'package:hiddify/core/theme/blizzard_theme.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_presentation.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_toolbar.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_tooltip.dart';
import 'package:hiddify/features/connection/data/connection_data_providers.dart';
import 'package:hiddify/features/connection/notifier/connection_notifier.dart';
import 'package:hiddify/features/home/widget/advanced_home.dart';
import 'package:hiddify/features/home/widget/connection_button.dart';
import 'package:hiddify/features/home/widget/local_proxy_hint.dart';
import 'package:hiddify/features/home/widget/switch_profile_hint.dart';
import 'package:hiddify/features/profile/notifier/active_profile_notifier.dart';
import 'package:hiddify/features/profile/widget/profile_tile.dart';
import 'package:hiddify/features/proxy/active/active_proxy_card.dart';
import 'package:hiddify/features/proxy/active/active_proxy_delay_indicator.dart';
import 'package:hiddify/features/settings/data/config_option_repository.dart';
import 'package:hiddify/features/settings/widget/design_picker.dart';
import 'package:hiddify/features/simple/interface_mode.dart';
import 'package:hiddify/features/simple/simple_home.dart';
import 'package:hiddify/gen/assets.gen.dart';
import 'package:hiddify/singbox/model/singbox_config_enum.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sliver_tools/sliver_tools.dart';

class HomePage extends HookConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (simpleHomeEnabled(context, ref)) return const SimpleHome();
    if (DesignPicker.supported(context)) return const AdvancedHome();
    final theme = Theme.of(context);
    final t = ref.watch(translationsProvider).requireValue;
    final aurora = BlizzardPresentation.isActive(context);
    final hasProfiles = ref.watch(hasAnyProfileProvider).value;
    final design = BlizzardEligibility.designOf(context);
    final alternate = aurora && design != LumaDesign.aurora;
    final activeProfile = ref.watch(activeProfileProvider);
    final sheets = ref.watch(bottomSheetsNotifierProvider.notifier);
    Widget addSubscriptionButton() => FilledButton.icon(
      onPressed: () => sheets.showAddProfile(),
      icon: const Icon(Icons.add_rounded),
      label: Text(t.pages.home.addSubscription, textAlign: TextAlign.center),
    );

    final addAction = Semantics(
      key: const ValueKey('profile_add_button'),
      label: t.pages.profiles.add,
      child: IconButton(
        tooltip: t.pages.home.addSubscription,
        icon: const Icon(Icons.add_rounded),
        onPressed: () => sheets.showAddProfile(),
      ).withBlizzardTooltip(),
    );

    return Scaffold(
      backgroundColor: aurora ? Colors.transparent : null,
      appBar: AppBar(
        title: alternate
            ? Row(
                children: [
                  Icon(
                    design == LumaDesign.orbit ? Icons.public_rounded : Icons.auto_awesome_rounded,
                    color: design.accent,
                  ),
                  const Gap(6),
                  Flexible(
                    child: Text(
                      Constants.appName.toLowerCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              )
            : aurora
            ? Text(Constants.appName, style: BlizzardTheme.brandStyle(theme))
            : const HomeTitle(),
        actions: [
          if (aurora)
            ...blizzardToolbarCircles([
              IconButton(
                key: const ValueKey('home_quick_settings'),
                tooltip: t.pages.home.quickSettings,
                icon: const Icon(Icons.tune_rounded),
                onPressed: () => sheets.showQuickSettings(),
              ).withBlizzardTooltip(),
              addAction,
            ])
          else
            ...blizzardToolbarActions(context, [
              if (ref.watch(serviceRunningProvider) && (ref.watch(isMobileBreakpointProvider) ?? true))
                IconButton(
                  tooltip: t.pages.connections.title,
                  icon: const Icon(Icons.swap_vert_rounded),
                  onPressed: () => context.goNamed('connections'),
                ).withBlizzardTooltip(),
              IconButton(
                tooltip: t.pages.leakTest.title,
                icon: const Icon(Icons.water_drop_outlined),
                onPressed: () => context.goNamed('leakTest'),
              ).withBlizzardTooltip(),
              addAction,
            ]),
          SizedBox(width: aurora ? BlizzardMetrics.screenMargin : BlizzardSpacing.s8),
        ],
      ),
      // The sky and the map are drawn once into their own layer: a ripple or a label changing on
      // the page no longer redraws the whole map image under it.
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (!aurora)
            RepaintBoundary(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  // A sky behind the connect button, as at an eclipse: in dark mode a touch lighter round
                  // the button, fading to the theme's own dark; in light mode brightest there, a touch
                  // darker towards the edges. Both barely there, centred on where the button sits.
                  gradient: theme.brightness == Brightness.dark
                      ? RadialGradient(
                          center: const Alignment(0, -.15),
                          radius: .85,
                          colors: [
                            Colors.white.withValues(alpha: .045),
                            Colors.white.withValues(alpha: .015),
                            Colors.white.withValues(alpha: 0),
                          ],
                          stops: const [0, .45, 1],
                        )
                      // one smooth fall from the centre: the dark band that followed the light one drew a
                      // visible ring round the button, sharpest where the renderer does not dither
                      : RadialGradient(
                          center: const Alignment(0, -.15),
                          radius: 1.1,
                          colors: [
                            Colors.white.withValues(alpha: .4),
                            Colors.white.withValues(alpha: .12),
                            Colors.white.withValues(alpha: 0),
                          ],
                          stops: const [0, .45, 1],
                        ),
                  image: DecorationImage(
                    image: const AssetImage('assets/images/world_map.png'), // Replace with your image path
                    fit: BoxFit.cover,
                    opacity: 0.09,
                    colorFilter: theme.brightness == Brightness.dark
                        ? ColorFilter.mode(Colors.white.withValues(alpha: .15), BlendMode.srcIn) //
                        : ColorFilter.mode(
                            Colors.grey.withValues(alpha: 1),
                            BlendMode.srcATop,
                          ), // Apply white tint in dark mode
                  ),
                ),
              ),
            ),
          // Wide layouts have no bottom navigation bar, so the body reaches the system bar. The
          // content and the tabs keep clear of the gesture/navigation bar (a tablet, a desktop
          // window) while the sky and the map behind them still reach the edge. On phones the
          // shell's navigation bar already removes the bottom padding, so this adds nothing there.
          SafeArea(
            top: false,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: 600, // Set the maximum width here
                    ),
                    // The page does not move under the finger: no bounce (iOS) or stretch (Android) when it
                    // fits the screen. It still scrolls, without them, when it does not (a small screen or a
                    // large font).
                    child: ScrollConfiguration(
                      behavior: ScrollConfiguration.of(context).copyWith(overscroll: false),
                      child: CustomScrollView(
                        physics: const ClampingScrollPhysics(),
                        slivers: [
                          if (aurora) ...[
                            SliverPadding(
                              padding: const EdgeInsetsDirectional.fromSTEB(0, 12, 0, BlizzardSpacing.s16),
                              sliver: SliverToBoxAdapter(
                                child: Column(
                                  children: [
                                    if (hasProfiles == false) ...[
                                      addSubscriptionButton(),
                                      const Gap(BlizzardSpacing.s16),
                                    ],
                                    Padding(
                                      padding: EdgeInsets.symmetric(
                                        horizontal: alternate ? 0 : BlizzardMetrics.screenMargin,
                                      ),
                                      child: const ConnectionButton(),
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: BlizzardMetrics.screenMargin),
                                      child: Column(
                                        children: [
                                          const Gap(BlizzardSpacing.s16),
                                          if (activeProfile case AsyncData(value: final profile?))
                                            ProfileTile(profile: profile, isMain: true),
                                          const SwitchProfileHint(),
                                          const Gap(BlizzardSpacing.s16),
                                          const ActiveProxyFooter(),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            if (hasProfiles == true)
                              const SliverFillRemaining(
                                hasScrollBody: false,
                                child: Align(
                                  alignment: Alignment.bottomCenter,
                                  child: Padding(
                                    padding: EdgeInsets.fromLTRB(20, 0, 20, 16),
                                    child: _AuroraShortcuts(),
                                  ),
                                ),
                              ),
                          ] else
                            MultiSliver(
                              children: [
                                if (hasProfiles == false)
                                  Padding(
                                    padding: const EdgeInsets.all(16),
                                    child: Center(child: addSubscriptionButton()),
                                  )
                                else if (activeProfile case AsyncData(value: final profile?))
                                  ProfileTile(
                                    profile: profile,
                                    isMain: true,
                                    margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                                  ),
                                const SliverToBoxAdapter(child: SwitchProfileHint()),
                                const SliverFillRemaining(
                                  hasScrollBody: false,
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Expanded(
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          mainAxisAlignment: MainAxisAlignment.center,
                                          children: [ConnectionButton(), ActiveProxyDelayIndicator()],
                                        ),
                                      ),
                                      ActiveProxyFooter(),
                                      Gap(32),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (!aurora && hasProfiles == true)
                  Positioned(
                    right: 0,
                    left: 0,
                    bottom: 0,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      // tabs of either height stand on the bottom edge
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        // in proxy mode, a smaller tab beside this one on how to point apps at the proxy
                        const Flexible(child: LocalProxyHint()),
                        Flexible(
                          child: Material(
                            color: theme.colorScheme.primaryContainer,
                            borderRadius: const BorderRadius.only(
                              topLeft: Radius.circular(16),
                              topRight: Radius.circular(16),
                            ),
                            child: InkWell(
                              borderRadius: const BorderRadius.only(
                                topLeft: Radius.circular(16),
                                topRight: Radius.circular(16),
                              ),
                              onTap: () => sheets.showQuickSettings(),
                              child: Container(
                                constraints: const BoxConstraints(minHeight: 32),
                                padding: const EdgeInsetsDirectional.only(start: 16, end: 8),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Flexible(child: Text(t.pages.home.quickSettings)),
                                    const Gap(4),
                                    const Icon(Icons.arrow_drop_up_rounded, size: 16),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Keep the proxy instructions within reach without covering a tall profile or server card.
class _AuroraShortcuts extends ConsumerWidget {
  const _AuroraShortcuts();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final mode = ref.watch(appliedServiceModeProvider) ?? ref.watch(ConfigOptions.serviceMode);
    final style = FilledButton.styleFrom(
      shape: const StadiumBorder(),
      minimumSize: const Size(0, BlizzardMetrics.minimumTarget),
      foregroundColor: BlizzardPalette.primary,
      backgroundColor: Theme.of(context).colorScheme.surfaceContainer,
      textStyle: Theme.of(context).textTheme.bodySmall,
      side: const BorderSide(color: BlizzardPalette.separator),
    );
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 8,
      runSpacing: 8,
      children: [
        if (mode == ServiceMode.proxy)
          FilledButton.tonal(
            style: style,
            onPressed: () => ref.read(dialogNotifierProvider.notifier).showLocalProxy(),
            child: Text(t.dialogs.localProxy.manual, textAlign: TextAlign.center),
          ),
        FilledButton.tonal(
          style: style,
          onPressed: () => context.goNamed('leakTest'),
          child: Text(t.pages.leakTest.title, textAlign: TextAlign.center),
        ),
      ],
    );
  }
}

/// The logo, the app's name and its version, at the top of the home page.
class HomeTitle extends StatelessWidget {
  const HomeTitle({super.key});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        // Both sides: bootstrap precaches the SVG (#2800), but when that fails or times out it is
        // decoded after the first frame, and until then flutter_svg lays out an empty box of the
        // given size. With the height alone that box had no width, so the title moved right when
        // the logo arrived (#2789).
        Assets.images.lumaMark.svg(width: 24, height: 24),
        const Gap(8),
        const Text.rich(
          TextSpan(
            children: [
              TextSpan(text: Constants.appName),
              TextSpan(text: " "),
              WidgetSpan(child: AppVersionLabel(), alignment: PlaceholderAlignment.middle),
            ],
          ),
        ),
      ],
    );
  }
}

class AppVersionLabel extends HookConsumerWidget {
  const AppVersionLabel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final theme = Theme.of(context);

    final version = ref.watch(appInfoProvider).requireValue.presentVersion;
    if (version.isBlank) return const SizedBox();

    return Semantics(
      label: t.common.version,
      button: false,
      child: Container(
        decoration: BoxDecoration(color: theme.colorScheme.secondaryContainer, borderRadius: BorderRadius.circular(4)),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
        child: Text(
          version,
          textDirection: TextDirection.ltr,
          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSecondaryContainer),
        ),
      ),
    );
  }
}
