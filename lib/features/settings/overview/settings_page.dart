import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/router/bottom_sheets/bottom_sheets_notifier.dart';
import 'package:hiddify/core/router/dialog/dialog_notifier.dart';
import 'package:hiddify/core/router/go_router/helper/active_breakpoint_notifier.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:hiddify/core/widget/adaptive_menu.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_page.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_presentation.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_surface.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_system_symbol.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_toolbar.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_tooltip.dart';
import 'package:hiddify/features/connection/notifier/connection_notifier.dart';
import 'package:hiddify/features/kill_switch/widget/kill_switch_page.dart';
import 'package:hiddify/features/profile/cabinet/subscription_cabinet.dart';
import 'package:hiddify/features/profile/notifier/active_profile_notifier.dart';
import 'package:hiddify/features/settings/data/config_option_repository.dart';
import 'package:hiddify/features/settings/notifier/config_option/config_option_notifier.dart';
import 'package:hiddify/features/settings/notifier/reset_tunnel/reset_tunnel_notifier.dart';
import 'package:hiddify/features/settings/widget/blizzard_settings_group.dart';
import 'package:hiddify/features/settings/widget/blizzard_settings_leading.dart';
import 'package:hiddify/features/settings/widget/design_picker.dart';
import 'package:hiddify/features/simple/interface_mode.dart';
import 'package:hiddify/hiddifycore/hiddify_core_service_provider.dart';
import 'package:hiddify/utils/utils.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

enum ConfigOptionSection {
  warp,
  fragment;

  static final _warpKey = GlobalKey(debugLabel: "warp-section-key");
  static final _fragmentKey = GlobalKey(debugLabel: "fragment-section-key");

  GlobalKey get key => switch (this) {
    ConfigOptionSection.warp => _warpKey,
    ConfigOptionSection.fragment => _fragmentKey,
  };
}

class SettingsPage extends HookConsumerWidget {
  SettingsPage({super.key, String? section})
    : section = section != null ? ConfigOptionSection.values.byName(section) : null;

  final ConfigOptionSection? section;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final resettingTunnel = ref.watch(resetTunnelNotifierProvider).isLoading;
    // final scrollController = useScrollController();

    // useMemoized(
    //   () {
    //     if (section != null) {
    //       WidgetsBinding.instance.addPostFrameCallback(
    //         (_) {
    //           final box = section!.key.currentContext?.findRenderObject() as RenderBox?;

    //           final offset = box?.localToGlobal(Offset.zero);
    //           if (offset == null) return;
    //           final height = scrollController.offset + offset.dy - MediaQueryData.fromView(View.of(context)).padding.top - kToolbarHeight;
    //           scrollController.animateTo(
    //             height,
    //             duration: const Duration(milliseconds: 500),
    //             curve: Curves.decelerate,
    //           );
    //         },
    //       );
    //     }
    //   },
    // );

    final aurora = BlizzardPresentation.isActive(context);
    final compact = Breakpoint(context).isMobile();
    final appRows = <Widget>[
      if (DesignPicker.supported(context)) const InterfaceModeTile(),
      if (!aurora && DesignPicker.supported(context)) DesignPicker(onOpen: () => showInterfaceModes(context, ref)),
      SettingsSection(
        title: t.pages.settings.general.title,
        icon: Icons.layers_rounded,
        namedLocation: context.namedLocation('general'),
      ),
      if (hasCompactSubscriptionCabinet(context))
        SettingsSection(
          key: const ValueKey('settings_cabinet'),
          title: t.pages.profiles.cabinet.title,
          icon: Icons.pie_chart_outline_rounded,
          onTap: () => showSubscriptionCabinet(context),
        ),
      SettingsSection(
        title: t.pages.settings.subscription.title,
        icon: Icons.badge_rounded,
        subtitle: Text(t.pages.settings.subscription.subtitle),
        namedLocation: context.namedLocation('subscriptionOptions'),
      ),
      if (compact)
        SettingsSection(
          title: t.pages.about.title,
          icon: Icons.info_rounded,
          namedLocation: context.namedLocation('about'),
        ),
    ];
    final connectionRows = <Widget>[
      const ChainSection(),
      const KillSwitchSection(),
      SettingsSection(
        title: t.pages.settings.autoSelect.title,
        icon: Icons.auto_awesome_rounded,
        subtitle: Text(ref.watch(ConfigOptions.defaultProxy).present(t)),
        namedLocation: context.namedLocation('autoSelect'),
      ),
      SettingsSection(
        title: t.pages.settings.routing.title,
        icon: Icons.route_rounded,
        namedLocation: context.namedLocation('routingOptions'),
      ),
      SettingsSection(
        title: t.pages.settings.dns.title,
        icon: Icons.dns_rounded,
        namedLocation: context.namedLocation('dnsOptions'),
      ),
      SettingsSection(
        title: t.pages.settings.inbound.title,
        icon: Icons.input_rounded,
        namedLocation: context.namedLocation('inboundOptions'),
      ),
      SettingsSection(
        title: t.pages.settings.tlsTricks.title,
        icon: Icons.content_cut_rounded,
        namedLocation: context.namedLocation('tlsTricks'),
      ),
      SettingsSection(
        title: t.pages.settings.advanced.title,
        icon: Icons.construction_rounded,
        subtitle: Text(t.pages.settings.advanced.subtitle),
        namedLocation: context.namedLocation('advanced'),
      ),
    ];
    final diagnosticRows = <Widget>[
      SettingsSection(
        title: t.pages.leakTest.title,
        icon: Icons.water_drop_outlined,
        onTap: () => context.goNamed(compact ? 'settingsLeakTest' : 'leakTest'),
      ),
      SettingsSection(
        title: t.pages.networkCheck.title,
        icon: Icons.network_check_rounded,
        onTap: () => context.goNamed(compact ? 'settingsNetworkCheck' : 'networkCheck'),
      ),
      if (ref.watch(serviceRunningProvider))
        SettingsSection(
          title: t.pages.connections.title,
          icon: Icons.swap_vert_rounded,
          onTap: () => context.goNamed(compact ? 'settingsConnections' : 'connections'),
        ),
      if (compact) ...[
        SettingsSection(
          title: t.pages.logs.title,
          icon: Icons.description_rounded,
          namedLocation: context.namedLocation('logs'),
        ),
      ],
    ];
    final resetTunnel =
        (PlatformUtils.isIOS || PlatformUtils.isMacOS) && ref.watch(hiddifyCoreServiceProvider).core.hasVpnProfile
        ? ListTile(
            title: Text(t.pages.settings.resetTunnel),
            textColor: Theme.of(context).colorScheme.error,
            iconColor: Theme.of(context).colorScheme.error,
            leading: const Icon(Icons.delete_outline_rounded),
            onTap: resettingTunnel
                ? null
                : () async {
                    final confirmed = await ref
                        .read(dialogNotifierProvider.notifier)
                        .showConfirmation(
                          title: t.pages.settings.resetTunnel,
                          message: t.pages.settings.resetTunnelWarning,
                          positiveBtnTxt: t.common.reset,
                          destructive: true,
                          icon: Icons.warning_amber_rounded,
                        );
                    if (confirmed && context.mounted) await ref.read(resetTunnelNotifierProvider.notifier).run();
                  },
          )
        : null;

    return BlizzardPage(
      appBar: AppBar(
        leading: blizzardSettingsLeading(context),
        title: Text(t.pages.settings.title),
        actions: [
          ...blizzardToolbarActions(context, [
            BlizzardMenuAnchor(
              menuChildren: <Widget>[
                SubmenuButton(
                  menuChildren: <Widget>[
                    MenuItemButton(
                      onPressed: () async => await ref
                          .read(dialogNotifierProvider.notifier)
                          .showConfirmation(
                            title: t.common.msg.import.confirm,
                            message: t.dialogs.confirmation.settings.import.msg,
                          )
                          .then((shouldImport) async {
                            if (shouldImport) {
                              await ref.read(configOptionNotifierProvider.notifier).importFromClipboard();
                            }
                          }),
                      child: Text(t.pages.settings.options.import.clipboard),
                    ),
                    MenuItemButton(
                      onPressed: () async => await ref
                          .read(dialogNotifierProvider.notifier)
                          .showConfirmation(
                            title: t.common.msg.import.confirm,
                            message: t.dialogs.confirmation.settings.import.msg,
                          )
                          .then((shouldImport) async {
                            if (shouldImport) {
                              await ref.read(configOptionNotifierProvider.notifier).importFromJsonFile();
                            }
                          }),
                      child: Text(t.pages.settings.options.import.file),
                    ),
                  ],
                  child: Text(t.common.import),
                ),
                SubmenuButton(
                  menuChildren: <Widget>[
                    MenuItemButton(
                      onPressed: () async =>
                          await ref.read(configOptionNotifierProvider.notifier).exportJsonClipboard(),
                      child: Text(t.pages.settings.options.export.anonymousToClipboard),
                    ),
                    MenuItemButton(
                      onPressed: () async => await ref.read(configOptionNotifierProvider.notifier).exportJsonFile(),
                      child: Text(t.pages.settings.options.export.anonymousToFile),
                    ),
                    const PopupMenuDivider(),
                    MenuItemButton(
                      onPressed: () async => await ref
                          .read(configOptionNotifierProvider.notifier)
                          .exportJsonClipboard(excludePrivate: false),
                      child: Text(t.pages.settings.options.export.allToClipboard),
                    ),
                    MenuItemButton(
                      onPressed: () async =>
                          await ref.read(configOptionNotifierProvider.notifier).exportJsonFile(excludePrivate: false),
                      child: Text(t.pages.settings.options.export.allToFile),
                    ),
                  ],
                  child: Text(t.common.export),
                ),
                const PopupMenuDivider(),
                MenuItemButton(
                  child: Text(t.pages.settings.options.reset),
                  onPressed: () async => await ref.read(configOptionNotifierProvider.notifier).resetOption(),
                ),
              ],
              builder: (context, controller, child) => IconButton(
                onPressed: () {
                  if (controller.isOpen) {
                    controller.close();
                  } else {
                    controller.open();
                  }
                },
                icon: const Icon(Icons.more_vert_rounded),
                tooltip: MaterialLocalizations.of(context).showMenuTooltip,
              ).withBlizzardTooltip(),
            ),
          ]),
          const Gap(8),
        ],
      ),
      body: !aurora
          ? BlizzardSettingsList(
              children: [...appRows, ...connectionRows, if (resetTunnel != null) resetTunnel, ...diagnosticRows],
            )
          : ListView(
              padding: const EdgeInsets.all(BlizzardMetrics.screenMargin),
              children: [
                DesignPicker(featured: true, onOpen: () => showInterfaceModes(context, ref)),
                const Gap(16),
                BlizzardSettingsGroup(
                  groupKey: const ValueKey('settings_app'),
                  title: t.pages.settings.groups.app,
                  children: appRows,
                ),
                const Gap(16),
                BlizzardSettingsGroup(
                  groupKey: const ValueKey('settings_connection'),
                  title: t.pages.settings.groups.connection,
                  children: connectionRows,
                ),
                const Gap(16),
                BlizzardSettingsGroup(
                  groupKey: const ValueKey('settings_diagnostics'),
                  title: t.pages.settings.groups.diagnostics,
                  children: diagnosticRows,
                ),
                if (resetTunnel != null) ...[
                  const Gap(16),
                  BlizzardSurface(
                    child: Material(type: MaterialType.transparency, child: resetTunnel),
                  ),
                ],
              ],
            ),
    );
  }
}

/// The Chain entry. Chain wraps the main profile, so its page stays closed until there is one
/// (see the redirect in routing_config_notifier.dart). The entry is listed anyway, so a new
/// install does not look as if the feature is missing: without a profile it says so, and a tap
/// opens the add-profile sheet.
class ChainSection extends ConsumerWidget {
  const ChainSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    if (ref.watch(hasAnyProfileProvider).value == false) {
      return SettingsSection(
        title: t.pages.settings.chain.title,
        icon: Icons.webhook_rounded,
        subtitle: Text(t.pages.settings.chain.needProfile),
        trailing: const Icon(Icons.add_rounded),
        onTap: () => ref.read(bottomSheetsNotifierProvider.notifier).showAddProfile(),
      );
    }
    return SettingsSection(
      title: t.pages.settings.chain.title,
      icon: Icons.webhook_rounded,
      subtitle: Text(t.pages.settings.chain.subtitle),
      namedLocation: context.namedLocation('chainOptions'),
    );
  }
}

class SettingsSection extends HookConsumerWidget {
  const SettingsSection({
    super.key,
    required this.title,
    required this.icon,
    this.subtitle,
    this.namedLocation,
    this.onTap,
    this.trailing,
  }) : assert((namedLocation == null) != (onTap == null), 'give namedLocation or onTap');

  final String title;
  final Widget? subtitle;
  final IconData icon;
  final String? namedLocation;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ListTile(
      leading: BlizzardSystemSymbol(icon: icon),
      title: Text(title),
      subtitle: subtitle,
      trailing: trailing ?? const Icon(Icons.chevron_right_rounded),
      onTap: onTap ?? () => context.go(namedLocation!),
    );
  }
}
