import 'dart:async';

import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hiddify/core/haptic/haptic_service.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/model/region.dart';
import 'package:hiddify/core/preferences/general_preferences.dart';
import 'package:hiddify/core/router/dialog/dialog_notifier.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_page.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_popup.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_presentation.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_toolbar.dart';
import 'package:hiddify/core/widget/shimmer_skeleton.dart';
import 'package:hiddify/features/app_based_routing/data/auto_selection_repository.dart';
import 'package:hiddify/features/app_based_routing/model/per_app_proxy_mode.dart';
import 'package:hiddify/features/app_based_routing/model/pkg_flag.dart';
import 'package:hiddify/features/app_based_routing/overview/app_based_routing_notifier.dart';
import 'package:hiddify/features/app_based_routing/overview/app_list_notifier.dart';
import 'package:hiddify/features/app_based_routing/overview/auto_selection_notifier.dart';
import 'package:hiddify/features/proxy/active/ip_widget.dart';
import 'package:hiddify/features/route_rules/notifier/rules_notifier.dart';
import 'package:hiddify/features/route_rules/widget/routing_presentation.dart';
import 'package:hiddify/features/route_rules/widget/rule_tile.dart';
import 'package:hiddify/features/settings/data/config_option_repository.dart';
import 'package:hiddify/features/settings/widget/blizzard_settings_group.dart';
import 'package:hiddify/singbox/model/singbox_config_enum.dart';
import 'package:hiddify/utils/utils.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class RoutingOptionsPage extends HookConsumerWidget {
  const RoutingOptionsPage({super.key, required this.routeRule});

  // Import route rule from deep link
  final String? routeRule;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final rules = ref.watch(rulesNotifierProvider);
    final aurora = BlizzardPresentation.isActive(context);
    final title = t.pages.settings.routing.title;

    useMemoized(() {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (routeRule != null && context.mounted) {
          await ref.read(rulesNotifierProvider.notifier).importRulesFromDeepLink(routeRule!);
        }
      });
    });
    return BlizzardPage(
      appBar: AppBar(
        leading: blizzardToolbarLeading(context),
        title: aurora ? null : Text(title),
        actions: [
          ...blizzardToolbarActions(context, [
            if (aurora)
              IconButton(
                tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
                icon: const Icon(Icons.more_vert_rounded),
                onPressed: () => _showActions(context, ref),
              )
            else
              PopupMenuButton(
                icon: const Icon(Icons.more_vert_rounded),
                itemBuilder: (_) {
                  final actions = _routingActions(
                    t,
                    ref.read(rulesNotifierProvider.notifier),
                    () => _editGithubProxy(ref),
                  );
                  return <PopupMenuEntry>[
                    for (final (index, action) in actions.indexed) ...[
                      if (index == 2 || index >= 4) const PopupMenuDivider(),
                      PopupMenuItem(
                        onTap: action.run,
                        child: Text(
                          action.title,
                          style: action.destructive ? TextStyle(color: Theme.of(context).colorScheme.error) : null,
                        ),
                      ),
                    ],
                  ];
                },
              ),
          ]),
          const Gap(8),
        ],
      ),
      // the built-in rules are always there, so the list is never empty
      body: ReorderableListView.builder(
        padding: aurora
            ? const EdgeInsets.fromLTRB(BlizzardMetrics.screenMargin, 12, BlizzardMetrics.screenMargin, 16)
            : const EdgeInsets.only(bottom: 16),
        buildDefaultDragHandles: false,
        header: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (aurora) RoutingHeading(title),
            // native, so it applies before every rule
            if (PlatformUtils.isAndroid) const _AppBasedRoutingSection(),
            const _PinnedOptions(),
            RoutingSection(
              title: aurora ? t.pages.settings.routing.ruleListTitle : null,
              children: [
                ListTile(
                  minTileHeight: BlizzardMetrics.minimumTarget,
                  leading: Icon(Icons.add_rounded, color: aurora ? Theme.of(context).colorScheme.primary : null),
                  title: Text(t.pages.settings.routing.routeRule.add),
                  onTap: () => context.goNamed('rule', pathParameters: {'orderId': 'new'}),
                ),
              ],
            ),
          ],
        ),
        onReorderItem: ref.read(rulesNotifierProvider.notifier).reorder,
        itemBuilder: (context, index) => aurora
            ? Padding(
                key: ValueKey(index),
                padding: const EdgeInsets.only(bottom: BlizzardSpacing.s8),
                child: BlizzardSettingsPanel(
                  children: [RuleTile(index: index, rule: rules[index])],
                ),
              )
            : RuleTile(key: ValueKey(index), index: index, rule: rules[index]),
        itemCount: rules.length,
      ),
    );
  }
}

typedef _RoutingAction = ({String title, IconData icon, VoidCallback run, bool destructive});

List<_RoutingAction> _routingActions(Translations t, RulesNotifier notifier, VoidCallback editGithubProxy) {
  final routing = t.pages.settings.routing;
  final options = routing.routeRule.options;
  return [
    (
      title: options.import.clipboard,
      icon: Icons.content_paste_rounded,
      run: notifier.importRulesFromClipboard,
      destructive: false,
    ),
    (
      title: options.import.file,
      icon: Icons.file_open_outlined,
      run: notifier.importRulesFromJsonFile,
      destructive: false,
    ),
    (
      title: options.export.clipboard,
      icon: Icons.copy_rounded,
      run: notifier.exportJsonToClipboard,
      destructive: false,
    ),
    (title: options.export.file, icon: Icons.save_alt_rounded, run: notifier.saveRulesAsJsonFile, destructive: false),
    (title: routing.githubProxy, icon: Icons.link_rounded, run: editGithubProxy, destructive: false),
    (title: options.reset, icon: Icons.restart_alt_rounded, run: notifier.resetRules, destructive: true),
  ];
}

Future<void> _showActions(BuildContext context, WidgetRef ref) async {
  final t = ref.read(translationsProvider).requireValue;
  final actions = _routingActions(t, ref.read(rulesNotifierProvider.notifier), () => _editGithubProxy(ref));
  final action = await showRoutingSheet<_RoutingAction>(
    context: context,
    title: t.pages.settings.routing.ruleListTitle,
    rows: (context) => [
      for (final action in actions)
        RoutingSheetRow(
          title: action.title,
          leading: Icon(action.icon, color: action.destructive ? Theme.of(context).colorScheme.error : null),
          destructive: action.destructive,
          onTap: () => Navigator.of(context).pop(action),
        ),
    ],
  );
  if (context.mounted) action?.run();
}

Future<void> _editGithubProxy(WidgetRef ref) async {
  final t = ref.read(translationsProvider).requireValue;
  final preferences = ref.read(ConfigOptions.githubProxy.notifier);
  final input = await ref
      .read(dialogNotifierProvider.notifier)
      .showSettingInput(
        title: t.pages.settings.routing.githubProxy,
        initialValue: ref.read(ConfigOptions.githubProxy),
        validator: isGithubProxy,
        onReset: preferences.reset,
        mapTo: (input) => input.trim(),
        possibleValues: preferences.possibleValues,
      );
  if (input != null) await preferences.update(input);
}

/// The region decides the region rule and auto selection, so it stays in sight; the flag shows which one.
class _RegionRow extends ConsumerWidget {
  const _RegionRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final region = ref.watch(ConfigOptions.region);
    Future<void> select(Region selection) async {
      if (selection == ref.read(ConfigOptions.region)) return;
      final haptics = ref.read(hapticServiceProvider.notifier);
      await ref.read(ConfigOptions.region.notifier).update(selection);
      if (context.mounted && ref.read(ConfigOptions.region) == selection) await haptics.selectionClick();
    }

    final row = ListTile(
      leading: _RegionFlag(region),
      title: Text(t.pages.settings.routing.region),
      subtitle: BlizzardPresentation.isActive(context)
          ? RoutingSecondaryText(region.presentName(t))
          : Text(region.presentName(t)),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: BlizzardPresentation.isActive(context)
          ? () async {
              final choice = await showRoutingSheet<Region>(
                context: context,
                title: t.pages.settings.routing.region,
                rows: (context) => [
                  for (final option in Region.values)
                    RoutingSheetRow(
                      title: option.presentName(t),
                      leading: _RegionFlag(option),
                      selected: option == region,
                      onTap: () => Navigator.of(context).pop(option),
                    ),
                ],
              );
              if (context.mounted && choice != null) await select(choice);
            }
          : null,
    );
    if (BlizzardPresentation.isActive(context)) return row;

    return PopupMenuButton<Region>(
      tooltip: region.presentName(t),
      position: PopupMenuPosition.under,
      onSelected: select,
      itemBuilder: (_) => [
        for (final option in Region.values)
          PopupMenuItem(
            value: option,
            child: Row(
              children: [
                _RegionFlag(option),
                const Gap(12),
                Expanded(child: Text(option.presentName(t))),
                if (option == region) const Icon(Icons.check_rounded),
              ],
            ),
          ),
      ],
      child: row,
    );
  }
}

/// Square, like the other flags in the app; Other has a gray tile with a globe in the same shape.
class _RegionFlag extends StatelessWidget {
  const _RegionFlag(this.region);

  final Region region;
  static const double size = 24;
  static const borderRadius = BorderRadius.all(Radius.circular(6));

  @override
  Widget build(BuildContext context) {
    if (region == Region.other) {
      final colorScheme = Theme.of(context).colorScheme;
      return Container(
        width: size,
        height: size,
        // a tint of the text color, so it shows on any background
        decoration: BoxDecoration(color: colorScheme.onSurface.withValues(alpha: 0.1), borderRadius: borderRadius),
        child: Icon(Icons.public_rounded, size: size * 2 / 3, color: colorScheme.onSurfaceVariant),
      );
    }
    return countryFlag(
      region.name,
      size: size,
      shape: const RoundedRectangleBorder(borderRadius: borderRadius),
    );
  }
}

/// App-based routing works through the Android VPN app list, so it sits above the rules and can't be moved.
class _AppBasedRoutingSection extends ConsumerWidget {
  const _AppBasedRoutingSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final appBasedRouting = t.pages.settings.routing.appBasedRouting;
    final mode = ref.watch(Preferences.perAppProxyModeInUse);
    final region = ref.watch(ConfigOptions.region);
    final service = ref.read(appBasedRoutingProvider.notifier);
    return AnimatedSize(
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
      alignment: Alignment.topCenter,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // both modes sit under the name, the other one a tap away; only the switch turns it off
          ListTile(
            title: Text(appBasedRouting.title),
            subtitle: mode == null
                ? null
                // the pills start where the title starts, a little below it
                : Transform.translate(
                    offset: const Offset(0, 2),
                    child: Wrap(
                      spacing: 4,
                      children: [
                        for (final option in const [AppProxyMode.exclude, AppProxyMode.include])
                          _ModeOption(
                            label: option.present(t),
                            selected: option == mode,
                            onTap: () => service.changeMode(option),
                          ),
                      ],
                    ),
                  ),
            onTap: mode == null ? () => service.setEnabled(true) : null,
            trailing: Switch(value: mode != null, onChanged: service.setEnabled),
          ),
          if (mode != null) ...[
            _AppListRow(mode: mode),
            if (region != Region.other) ...[
              const Divider(height: 1, indent: 16, endIndent: 16),
              _AutoSelection(region: region),
            ],
          ],
          const Divider(height: 3, thickness: 3),
        ],
      ),
    );
  }
}

/// A mode under the section's name: the current one sits in a tinted pill, the other is a tap away.
class _ModeOption extends StatelessWidget {
  const _ModeOption({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    const radius = BorderRadius.all(Radius.circular(12));
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        onTap: selected ? null : onTap,
        borderRadius: radius,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: selected ? BoxDecoration(color: colorScheme.secondaryContainer, borderRadius: radius) : null,
          child: Text(
            label,
            style: TextStyle(color: selected ? colorScheme.onSecondaryContainer : colorScheme.onSurfaceVariant),
          ),
        ),
      ),
    );
  }
}

class _AppListRow extends ConsumerWidget {
  const _AppListRow({required this.mode});

  final AppProxyMode mode;

  static const _maxLogos = 10;
  static const _loadingLogo = ClipOval(child: ShimmerSkeleton(width: 24, height: 24));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final theme = Theme.of(context);
    final appBasedRouting = t.pages.settings.routing.appBasedRouting;
    final flags = ref.watch(appListProvider(mode)).value;
    // the text sits close to the logos and is smaller than a list title; the row is 48 dp, like auto selection
    ListTile row({required Widget leading, required Widget title}) => ListTile(
      minTileHeight: 48,
      horizontalTitleGap: 8,
      titleTextStyle: theme.textTheme.bodyMedium,
      leading: leading,
      title: title,
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: () => context.goNamed('appList'),
    );

    // placeholders until the list loads, at the loaded row's height, so nothing jumps
    if (flags == null) {
      return row(
        leading: _LogoStack(children: List.filled(3, _loadingLogo)),
        title: const Align(alignment: AlignmentDirectional.centerStart, child: ShimmerSkeleton(width: 56, height: 14)),
      );
    }
    bool active(int flag) => !PkgFlag.forceDeselection.check(flag);
    // your own picks get a logo first
    final apps = [
      for (final entry in flags.entries)
        if (active(entry.value) && PkgFlag.userSelection.check(entry.value)) entry.key,
      for (final entry in flags.entries)
        if (active(entry.value) && !PkgFlag.userSelection.check(entry.value)) entry.key,
    ];
    if (apps.isEmpty) {
      final color = theme.colorScheme.primary;
      return row(
        // an empty slot the size of a logo
        leading: _LogoStack(
          children: [
            Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: color, width: 1.5),
              ),
              child: Icon(Icons.add_rounded, size: 16, color: color),
            ),
          ],
        ),
        title: Text(appBasedRouting.chooseApps, style: TextStyle(color: color)),
      );
    }
    final logoApps = apps.take(_maxLogos).toList();
    // decoded at the screen's density, so the logos stay sharp
    final logoPx = (24 * MediaQuery.devicePixelRatioOf(context)).round();
    return row(
      // each logo fills its place when it loads; the text is final already
      leading: _LogoStack(
        children: [
          for (final pkg in logoApps)
            switch (ref.watch(appLogoProvider(pkg))) {
              AsyncData(value: final icon?) => ClipOval(
                child: Image.memory(icon, width: 24, height: 24, cacheWidth: logoPx, cacheHeight: logoPx),
              ),
              AsyncLoading() => _loadingLogo,
              _ => const Icon(Icons.android_rounded),
            },
        ],
      ),
      // the logos stand for the first apps, so the text counts only the rest
      title: Text(
        apps.length > logoApps.length
            ? appBasedRouting.moreApps(n: apps.length - logoApps.length)
            : appBasedRouting.apps(n: apps.length),
      ),
    );
  }
}

/// App logos laid over each other, each in a ring of the page color so it stays clear.
class _LogoStack extends StatelessWidget {
  const _LogoStack({required this.children});

  final List<Widget> children;

  // a 24 dp logo in a 2 dp ring
  static const _size = 28.0;
  static const _step = 16.0;

  @override
  Widget build(BuildContext context) {
    final ring = Theme.of(context).scaffoldBackgroundColor;
    return SizedBox(
      width: _size + (children.length - 1) * _step,
      height: _size,
      child: Stack(
        children: [
          for (final (index, child) in children.indexed)
            PositionedDirectional(
              start: index * _step,
              child: Container(
                width: _size,
                height: _size,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: ring, shape: BoxShape.circle),
                child: child,
              ),
            ),
        ],
      ),
    );
  }
}

class _AutoSelection extends ConsumerWidget {
  const _AutoSelection({required this.region});

  final Region region;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final autoSelection = t.pages.settings.routing.appBasedRouting.autoSelection;
    final theme = Theme.of(context);
    final service = ref.read(appBasedRoutingProvider.notifier);
    final loading = ref.watch(autoSelectionLoadingProvider);
    final isOn = ref.watch(Preferences.autoAppsSelectionRegion) != null;
    final lastUpdate = ref.watch(Preferences.autoAppsSelectionLastUpdate);
    final issue = ref.watch(autoSelectionIssueProvider);

    final Widget? status = switch (issue) {
      AutoSelectionResult.notFound => _AutoSelectionIssue(
        icon: Icons.cloud_off_rounded,
        text: autoSelection.noList,
        color: theme.colorScheme.onSurfaceVariant,
      ),
      AutoSelectionResult.failure => _AutoSelectionIssue(
        icon: Icons.error_outline_rounded,
        text: autoSelection.loadFailed,
        color: theme.colorScheme.error,
      ),
      AutoSelectionResult.unreachable => _AutoSelectionIssue(
        icon: Icons.error_outline_rounded,
        text: t.errors.githubUnreachable,
        color: theme.colorScheme.error,
      ),
      _ when isOn && lastUpdate != null => Text(
        // in hours, since the day a clock change falls in has 23 or 25 of them
        autoSelection.updated(
          n: (DateUtils.dateOnly(DateTime.now()).difference(DateUtils.dateOnly(lastUpdate)).inHours / 24).round(),
        ),
      ),
      _ => null,
    };

    // the switch already spaces the row, so the status is its subtitle and refresh sits beside it;
    // smaller text and padding keep the row 48 dp with or without the status, so turning it on moves nothing
    return ListTile(
      minTileHeight: 48,
      minVerticalPadding: 6,
      titleTextStyle: theme.textTheme.bodyMedium,
      subtitleTextStyle: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
      title: Text(autoSelection.title(region: region.presentName(t))),
      subtitle: status,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isOn)
            IconButton(
              tooltip: autoSelection.performNow,
              onPressed: loading ? null : service.updateAutoSelection,
              icon: const Icon(Icons.sync_rounded),
            ),
          // the bar takes the switch's place and keeps its space, so nothing moves
          Stack(
            alignment: Alignment.center,
            children: [
              Visibility(
                visible: !loading,
                maintainSize: true,
                maintainAnimation: true,
                maintainState: true,
                child: Switch(value: isOn, onChanged: service.setAutoSelection),
              ),
              if (loading)
                const SizedBox(
                  width: 52,
                  child: LinearProgressIndicator(borderRadius: BorderRadius.all(Radius.circular(2))),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AutoSelectionIssue extends StatelessWidget {
  const _AutoSelectionIssue({required this.icon, required this.text, required this.color});

  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 14, color: color),
        const Gap(4),
        Flexible(
          child: Text(text, style: TextStyle(color: color)),
        ),
      ],
    );
  }
}

/// Options for every rule, so they head the rules and can't be moved.
class _PinnedOptions extends ConsumerWidget {
  const _PinnedOptions();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final routing = t.pages.settings.routing;
    final aurora = BlizzardPresentation.isActive(context);
    final selection = <Widget>[
      const _RegionRow(),
      // the goal and the test interval are on their own page (#2522)
      ListTile(
        title: Text(t.pages.settings.autoSelect.title),
        leading: aurora ? const Icon(Icons.speed_rounded) : null,
        subtitle: aurora
            ? RoutingSecondaryText(ref.watch(ConfigOptions.defaultProxy).present(t))
            : Text(ref.watch(ConfigOptions.defaultProxy).present(t)),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: () => context.goNamed('autoSelect'),
      ),
    ];
    final traffic = <Widget>[
      SwitchListTile.adaptive(
        title: Text(routing.resolveDestination),
        subtitle: aurora
            ? RoutingSecondaryText(routing.resolveDestinationHint, compact: true)
            : Text(routing.resolveDestinationHint),
        value: ref.watch(ConfigOptions.resolveDestination),
        activeTrackColor: BlizzardPresentation.isActive(context) ? Theme.of(context).colorScheme.primary : null,
        onChanged: ref.read(ConfigOptions.resolveDestination.notifier).update,
      ),
      _MenuOption(
        title: routing.ipv6Route,
        helpTitle: routing.ipv6RouteHelpTitle,
        help: routing.ipv6RouteHelp,
        selected: ref.watch(ConfigOptions.ipv6Mode),
        choices: IPv6Mode.values,
        present: (value) => value.present(t),
        onSelected: ref.read(ConfigOptions.ipv6Mode.notifier).update,
        describe: (value) => value.describe(t),
        // turning IPv6 on is the one choice that can break sites: say why first
        confirm: (context, value) async {
          if (value == IPv6Mode.ipv4Only || ref.read(ConfigOptions.ipv6Mode) != IPv6Mode.ipv4Only) return true;
          final turnOn = await showBlizzardDialog<bool>(
            context: context,
            builder: (context) => BlizzardAlertDialog(
              title: Text(routing.ipv6RouteTurnOnTitle),
              content: SingleChildScrollView(child: Text(routing.ipv6RouteHelp)),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
                ),
                FilledButton(onPressed: () => Navigator.of(context).pop(true), child: Text(routing.ipv6RouteTurnOn)),
              ],
            ),
          );
          return turnOn ?? false;
        },
      ),
      SwitchListTile.adaptive(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(child: Text(routing.blockQuic)),
            _HelpButton(title: routing.blockQuic, help: routing.blockQuicHelp),
          ],
        ),
        subtitle: aurora ? RoutingSecondaryText(routing.blockQuicHint, compact: true) : Text(routing.blockQuicHint),
        value: ref.watch(ConfigOptions.blockQuic),
        activeTrackColor: BlizzardPresentation.isActive(context) ? Theme.of(context).colorScheme.primary : null,
        onChanged: ref.read(ConfigOptions.blockQuic.notifier).update,
      ),
      if (PlatformUtils.isAndroid) ...[
        _MenuOption(
          title: routing.unownedTun,
          helpTitle: routing.unownedTun,
          help: routing.unownedTunHelp,
          selected: ref.watch(ConfigOptions.unownedTun),
          choices: UnownedTun.values,
          present: (value) => value.present(t),
          onSelected: ref.read(ConfigOptions.unownedTun.notifier).update,
          describe: (value) => value.describe(t),
        ),
      ],
    ];
    if (!aurora) return BlizzardSettingsPanel(children: [...selection, ...traffic]);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RoutingSection(children: selection),
        RoutingSection(title: routing.connectionOptions, children: traffic),
      ],
    );
  }
}

/// A choice on one line: the value sits at the end, and its menu opens there.
class _MenuOption<T> extends HookWidget {
  const _MenuOption({
    required this.title,
    required this.selected,
    required this.choices,
    required this.present,
    required this.onSelected,
    this.describe,
    this.subtitle,
    this.helpTitle,
    this.help,
    this.confirm,
  });

  final String title;

  /// One short line under the title, shown whenever the picked choice's description is not.
  final String? subtitle;

  /// The longer story, behind a small info button next to the title.
  final String? helpTitle;
  final String? help;

  /// Asked before a pick is applied; false leaves the setting as it was.
  final Future<bool> Function(BuildContext context, T value)? confirm;
  final T selected;
  final List<T> choices;
  final String Function(T value) present;
  final ValueChanged<T> onSelected;
  final String Function(T value)? describe;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    final menu = useMemoized(GlobalKey<PopupMenuButtonState<T>>.new);
    // the description shows for a few seconds after a pick; a new pick restarts the count
    final picked = useState(false);
    useEffect(() {
      if (!picked.value) return null;
      final hide = Timer(const Duration(seconds: 8), () => picked.value = false);
      return hide.cancel;
    }, [picked.value, selected]);
    final selectedLabel = present(selected);
    final largeText = MediaQuery.textScalerOf(context).scale(14) >= 21;
    if (BlizzardPresentation.isActive(context)) {
      return ListTile(
        title: Text(title),
        subtitle: RoutingSecondaryText(selectedLabel),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (help != null) _HelpButton(title: helpTitle ?? title, help: help!),
            const Icon(Icons.chevron_right_rounded),
          ],
        ),
        onTap: () async {
          final choice = await showRoutingSheet<T>(
            context: context,
            title: title,
            rows: (context) => [
              for (final value in choices)
                RoutingSheetRow(
                  title: present(value),
                  subtitle: describe?.call(value),
                  selected: value == selected,
                  onTap: () => Navigator.of(context).pop(value),
                ),
            ],
            footer: help == null
                ? null
                : (context) => Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      onPressed: () => _showRoutingHelp(context, helpTitle ?? title, help!),
                      icon: const Icon(Icons.info_outline_rounded),
                      label: Text(helpTitle ?? title),
                    ),
                  ),
          );
          if (choice == null || choice == selected || !context.mounted) return;
          if (confirm != null && !await confirm!(context, choice)) return;
          if (context.mounted) onSelected(choice);
        },
      );
    }
    return ListTile(
      title: help == null
          ? Text(title)
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(child: Text(title)),
                IconButton(
                  icon: Icon(Icons.info_outline_rounded, size: 18, color: color),
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                  tooltip: helpTitle,
                  onPressed: () => showBlizzardDialog<void>(
                    context: context,
                    builder: (context) => BlizzardAlertDialog(
                      title: helpTitle != null ? Text(helpTitle!) : null,
                      content: SingleChildScrollView(child: Text(help!)),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.of(context).pop(),
                          child: Text(MaterialLocalizations.of(context).okButtonLabel),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
      subtitle: largeText || (describe != null && picked.value) || subtitle != null
          ? Text(
              [
                if (largeText) selectedLabel,
                if (describe != null && picked.value) describe!(selected) else if (subtitle != null) subtitle!,
              ].join('\n'),
              style: theme.textTheme.bodySmall?.copyWith(color: color),
            )
          : null,
      // the row takes the tap, so all of it ripples
      onTap: () => menu.currentState?.showButtonMenu(),
      trailing: IgnorePointer(
        // a popup menu, so back closes it and not the page
        child: PopupMenuButton<T>(
          key: menu,
          position: PopupMenuPosition.under,
          onSelected: (value) async {
            if (confirm != null && !await confirm!(context, value)) return;
            if (!context.mounted) return;
            picked.value = true;
            onSelected(value);
          },
          itemBuilder: (_) => [
            for (final choice in choices)
              PopupMenuItem(
                value: choice,
                child: Row(
                  children: [
                    Expanded(child: Text(present(choice))),
                    if (choice == selected) const Icon(Icons.check_rounded),
                  ],
                ),
              ),
          ],
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!largeText) Text(selectedLabel, style: theme.textTheme.bodyMedium?.copyWith(color: color)),
              Icon(Icons.arrow_drop_down_rounded, color: color),
            ],
          ),
        ),
      ),
    );
  }
}

/// A small info button next to a title, with the longer story in a dialog.
class _HelpButton extends StatelessWidget {
  const _HelpButton({required this.title, required this.help});

  final String title;
  final String help;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: Icon(Icons.info_outline_rounded, size: 18, color: Theme.of(context).colorScheme.onSurfaceVariant),
      visualDensity: VisualDensity.standard,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
      tooltip: title,
      onPressed: () => _showRoutingHelp(context, title, help),
    );
  }
}

Future<void> _showRoutingHelp(BuildContext context, String title, String help) => showBlizzardDialog<void>(
  context: context,
  builder: (context) => BlizzardAlertDialog(
    title: Text(title),
    content: SingleChildScrollView(child: Text(help)),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: Text(MaterialLocalizations.of(context).okButtonLabel),
      ),
    ],
  ),
);
