import 'dart:math';

import 'package:gap/gap.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/preferences/general_preferences.dart';
import 'package:hiddify/core/router/bottom_sheets/bottom_sheets_notifier.dart';
import 'package:hiddify/core/router/dialog/dialog_notifier.dart';
import 'package:hiddify/core/theme/blizzard_theme.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:hiddify/core/widget/adaptive_icon.dart';
import 'package:hiddify/core/widget/adaptive_menu.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_page.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_presentation.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_sheet.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_toolbar.dart';
import 'package:hiddify/features/connection/notifier/connection_notifier.dart';
import 'package:hiddify/features/proxy/keep_top/keep_top_widgets.dart';
import 'package:hiddify/features/proxy/model/proxy_entity.dart';
import 'package:hiddify/features/proxy/overview/proxies_overview_notifier.dart';
import 'package:hiddify/features/proxy/widget/proxy_tile.dart';
import 'package:hiddify/hiddifycore/generated/v2/hcore/hcore.pb.dart';
import 'package:hiddify/utils/utils.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class ProxiesOverviewPage extends HookConsumerWidget with PresLogger {
  const ProxiesOverviewPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;

    final proxies = ref.watch(proxiesOverviewNotifierProvider);
    final sortBy = ref.watch(proxiesSortNotifierProvider);
    final filter = ref.watch(proxiesFilterNotifierProvider);
    // the proxies keep top left at rest, under the list: shown at first, then folded or not as the user left them
    final showResting = ref.watch(Preferences.showSleepingProxies);

    final aurora = BlizzardPresentation.isActive(context);
    final scaler = MediaQuery.textScalerOf(context);
    final alternate = BlizzardEligibility.designOf(context) != LumaDesign.aurora;
    void testDelay() => ref.read(proxiesOverviewNotifierProvider.notifier).urlTest(proxies.value?.tag ?? 'select');
    void showFilters() => showBlizzardSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => _FilterDialog(protocols: proxyProtocols(proxies.value?.items ?? const [])),
    );
    Future<void> speedTest() async {
      final group = proxies.value;
      if (group == null) return;
      final count = group.items.where((e) => !e.isGroup && !e.resting).length;
      if (await ref.read(dialogNotifierProvider.notifier).showSpeedTest(count: count)) {
        await ref.read(proxiesOverviewNotifierProvider.notifier).speedTestAll();
      }
    }

    Widget emptyState({required bool running}) => Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(running ? t.pages.proxies.empty : t.pages.proxies.connectToSeeProxies, textAlign: TextAlign.center),
            const Gap(12),
            TextButton(
              onPressed: () => ref.read(bottomSheetsNotifierProvider.notifier).showProfilesOverview(),
              child: Text(t.pages.profiles.openProfiles),
            ),
          ],
        ),
      ),
    );

    final actions = [
      IconButton(
        tooltip: t.pages.proxies.filter.title,
        icon: Icon(filter.active ? Icons.filter_alt_rounded : Icons.filter_alt_outlined),
        isSelected: filter.active,
        onPressed: proxies.value == null ? null : showFilters,
      ),
      IconButton(
        tooltip: t.pages.proxies.testDelay,
        icon: const Icon(Icons.bolt_rounded),
        onPressed: proxies.value?.items.isNotEmpty == true ? testDelay : null,
      ),
      _ProxiesMenu(
        extra: [
          MenuItemButton(
            leadingIcon: Icon(filter.active ? Icons.filter_alt_rounded : Icons.filter_alt_outlined),
            onPressed: showFilters,
            child: Text(t.pages.proxies.filter.title),
          ),
          if (aurora)
            MenuItemButton(
              leadingIcon: const Icon(Icons.import_export_rounded),
              trailingIcon: const Icon(Icons.chevron_right_rounded),
              onPressed: () async {
                if (!context.mounted) return;
                final next = await ref
                    .read(dialogNotifierProvider.notifier)
                    .showSettingPicker<ProxiesSort>(
                      title: t.pages.proxies.sort,
                      selected: sortBy,
                      options: ProxiesSort.values,
                      getTitle: (order) => order.present(t),
                    );
                if (context.mounted && next != null && next != sortBy) {
                  await ref.read(proxiesSortNotifierProvider.notifier).update(next);
                }
              },
              child: Text(t.pages.proxies.sort),
            )
          else
            SubmenuButton(
              leadingIcon: const Icon(Icons.import_export_rounded),
              menuChildren: [
                BlizzardPopupMenuSurface(
                  children: [
                    for (final order in ProxiesSort.values)
                      MenuItemButton(
                        trailingIcon: order == sortBy ? const Icon(Icons.check_rounded) : null,
                        onPressed: () => ref.read(proxiesSortNotifierProvider.notifier).update(order),
                        child: Semantics(selected: order == sortBy, child: Text(order.present(t))),
                      ),
                  ],
                ),
              ],
              child: Text(t.pages.proxies.sort),
            ),
          const KeepTopAction(inMenu: true),
          if (proxies.value?.items.isNotEmpty == true)
            MenuItemButton(
              leadingIcon: const Icon(Icons.speed_rounded),
              onPressed: speedTest,
              child: Text(t.pages.proxies.speedTest.title),
            ),
        ],
      ),
    ];

    return BlizzardPage(
      appBar: AppBar(
        leading: blizzardToolbarLeading(context),
        title: Text(alternate ? t.pages.settings.general.design.servers : t.pages.proxies.title),
        actions: [
          if (aurora) ...blizzardToolbarCircles(actions) else ...blizzardToolbarActions(context, actions),
          SizedBox(width: aurora ? BlizzardMetrics.screenMargin : BlizzardSpacing.s8),
        ],
      ),
      body: proxies.when(
        data: (group) => group != null
            ? LayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.maxWidth;
                  // columns wide enough for a proxy's name: two on a usual window, more only when wider
                  final crossAxisCount = PlatformUtils.isMobile && width < 600 ? 1 : max(1, (width / 420).floor());
                  final horizontalPadding = (aurora ? BlizzardMetrics.screenMargin : 16.0) * 2;
                  final tileWidth = (width - horizontalPadding) / crossAxisCount;
                  final rowHeight =
                      80 +
                      (scaler.scale(17) - 17).clamp(0.0, double.infinity) * 3 +
                      (ProxyTile.stackActions(scaler, tileWidth) ? BlizzardMetrics.minimumTarget : 0);
                  // the proxies in use, then, folded, the ones keep top left at rest
                  final inUse = filter.apply(
                    group.items.where((e) => !e.resting).toList(),
                    selectedTag: group.selected,
                  );
                  final resting = filter.apply(
                    group.items.where((e) => e.resting).toList(),
                    selectedTag: group.selected,
                  );
                  // a routing rule's group has its own auto groups, "lowest §rule-1§": by their shown name
                  final listed = inUse
                      .where((e) => !(e.isGroup && (e.tagDisplay == lowestGroupTag || e.tagDisplay == balanceGroupTag)))
                      .length;
                  final groups = ref.read(proxiesOverviewNotifierProvider.notifier).groups;
                  final selection = group.items.where((item) => item.tag == group.selected).firstOrNull;
                  Widget grid(List<OutboundInfo> items) => SliverPadding(
                    padding: EdgeInsets.symmetric(horizontal: horizontalPadding / 2),
                    sliver: SliverGrid.builder(
                      itemCount: items.length,
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: crossAxisCount,
                        mainAxisExtent: rowHeight,
                        mainAxisSpacing: BlizzardSpacing.s4,
                        crossAxisSpacing: BlizzardSpacing.s8,
                      ),
                      itemBuilder: (context, index) {
                        final proxy = items[index];
                        return ProxyTile(
                          proxy,
                          // a row keeps its own proxy when the list re-sorts, so a pop plays only on arrival
                          key: ValueKey(proxy.tag),
                          selected: group.selected == proxy.tag,
                          // a pick goes through hundreds of proxies, a row or two change every second:
                          // their values change in place, nothing pops or loops
                          quiet: group.keepTopPicking,
                          showDetailsButton: true,
                          // selecting one at rest loads it and tests it
                          onTap: () async {
                            await ref.read(proxiesOverviewNotifierProvider.notifier).changeProxy(group.tag, proxy.tag);
                          },
                        );
                      },
                    ),
                  );
                  // a big profile: how many of its proxies run, and what changes it
                  final keepTop = SliverToBoxAdapter(
                    child: KeepTopFooter(listed: listed, picking: group.keepTopPicking, proxies: group.items),
                  );
                  return CustomScrollView(
                    slivers: [
                      // the main group and, beside it, the group of each routing rule's proxy filter
                      if (groups.length > 1)
                        SliverToBoxAdapter(
                          child: _GroupSwitcher(
                            groups: groups,
                            shown: group.tag,
                            onShow: ref.read(proxiesOverviewNotifierProvider.notifier).showGroup,
                          ),
                        ),
                      if (selection != null)
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(horizontalPadding / 2, 8, horizontalPadding / 2, 12),
                            child: _ActiveServerSummary(proxy: selection),
                          ),
                        ),
                      if (group.items.isEmpty)
                        SliverFillRemaining(hasScrollBody: false, child: emptyState(running: true))
                      else if (filter.active && inUse.isEmpty && resting.isEmpty)
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(t.pages.proxies.filter.noMatch, textAlign: TextAlign.center),
                          ),
                        ),
                      // under the proxies that run; over the ones still being tested, none of which
                      // is kept yet
                      if (group.items.isNotEmpty && group.keepTopPicking) ...[
                        keepTop,
                        const SliverPadding(padding: EdgeInsets.only(top: 12)),
                        grid(inUse),
                      ] else if (group.items.isNotEmpty) ...[
                        grid(inUse),
                        keepTop,
                      ],
                      if (resting.isNotEmpty) ...[
                        SliverToBoxAdapter(
                          child: RestingProxiesHeader(
                            count: resting.length,
                            shown: showResting,
                            onToggle: () => ref.read(Preferences.showSleepingProxies.notifier).update(!showResting),
                          ),
                        ),
                        if (showResting) grid(resting),
                      ],
                      if (group.items.isNotEmpty)
                        const SliverPadding(padding: EdgeInsets.only(bottom: BlizzardSpacing.s8)),
                    ],
                  );
                },
              )
            : emptyState(running: ref.watch(serviceRunningProvider)),
        error: (error, stackTrace) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(t.pages.proxies.loadFailed, textAlign: TextAlign.center),
                const Gap(12),
                TextButton(
                  onPressed: () => ref.invalidate(proxiesOverviewNotifierProvider),
                  child: Text(t.connection.tapToRetry),
                ),
              ],
            ),
          ),
        ),
        loading: () => const Center(child: CircularProgressIndicator()),
      ),
    );
  }
}

class _ActiveServerSummary extends ConsumerWidget {
  const _ActiveServerSummary({required this.proxy});

  final OutboundInfo proxy;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.outlineVariant)),
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(8, 4, 8, 12),
        child: Row(
          children: [
            Icon(Icons.check_circle_rounded, color: colors.primary, size: 20),
            const Gap(10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    t.pages.proxies.activeProxy,
                    style: theme.textTheme.labelMedium?.copyWith(color: colors.primary),
                  ),
                  Text(proxy.displayName(t), style: theme.textTheme.titleMedium),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The items of the proxies page menu.

/// The groups the proxies page shows, one at a time: the main one, and the group of each routing
/// rule's proxy filter, with a word on what such a group is while it is shown.
class _GroupSwitcher extends ConsumerWidget {
  const _GroupSwitcher({required this.groups, required this.shown, required this.onShow});

  final List<OutboundGroup> groups;
  final String shown;
  final Future<void> Function(String tag) onShow;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final group in groups)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: ChoiceChip(
                      avatar: isRuleGroupTag(group.tag)
                          ? const Icon(Icons.alt_route_rounded, size: 18)
                          : isChainProfileGroupTag(group.tag)
                          ? const Icon(Icons.link_rounded, size: 18)
                          : null,
                      label: Text(
                        isRuleGroupTag(group.tag) || isChainProfileGroupTag(group.tag)
                            ? groupTagName(group.tag)
                            : t.pages.proxies.mainGroup,
                      ),
                      selected: group.tag == shown,
                      onSelected: (_) => onShow(group.tag),
                    ),
                  ),
              ],
            ),
          ),
          if (isRuleGroupTag(shown))
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                t.pages.proxies.ruleGroupNote(filter: groupTagName(shown)),
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ),
        ],
      ),
    );
  }
}

/// The proxies page's menu: the ping's look, forgetting the used marks, and whose country the
/// flag is, in a menu of its own.
class _ProxiesMenu extends ConsumerWidget {
  const _ProxiesMenu({this.extra = const []});

  final List<Widget> extra;

  static IconData _flagIcon(ProxyFlag flag) => switch (flag) {
    ProxyFlag.bubble => Icons.mode_comment_rounded,
    ProxyFlag.both => Icons.flaky_rounded,
    ProxyFlag.server => Icons.dns_rounded,
    ProxyFlag.exit => Icons.public_rounded,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final selectedFlag = ref.watch(proxyFlagNotifierProvider);
    final signal = ref.watch(proxyPingStyleNotifierProvider) == ProxyPingStyle.signal;
    return BlizzardMenuAnchor(
      menuChildren: [
        ...extra,
        if (extra.isNotEmpty) const Divider(height: 1),
        // an icon in front and a check behind, as in the flag's menu, not a checkbox: a checkbox
        // is wider than the other items' icons and pushed this item's text out of line with theirs
        MenuItemButton(
          leadingIcon: const Icon(Icons.signal_cellular_alt_rounded),
          trailingIcon: signal ? const Icon(Icons.check_rounded, size: 20) : null,
          onPressed: () => ref.read(proxyPingStyleNotifierProvider.notifier).toggle(),
          child: Semantics(toggled: signal, child: Text(t.pages.proxies.signalStyle)),
        ),
        // the marks of the proxies picked before (the history icon) go, of every profile.
        // Only while connected: the core that runs the proxies keeps the marks, and with
        // none running the call reached no core (mobile) or one that keeps other marks
        // (the VPN service of a desktop), so the marks were back at the next connect
        MenuItemButton(
          leadingIcon: const Icon(Icons.history_toggle_off_rounded),
          onPressed: ref.watch(serviceRunningProvider)
              ? () => ref.read(proxiesOverviewNotifierProvider.notifier).clearUsedMarks()
              : null,
          child: Text(t.pages.proxies.clearUsedMarks),
        ),
        const Divider(height: 1),
        if (BlizzardPresentation.isActive(context))
          MenuItemButton(
            leadingIcon: Icon(_flagIcon(selectedFlag)),
            trailingIcon: const Icon(Icons.chevron_right_rounded),
            onPressed: () async {
              if (!context.mounted) return;
              final next = await ref
                  .read(dialogNotifierProvider.notifier)
                  .showSettingPicker<ProxyFlag>(
                    title: t.pages.proxies.flag.title,
                    selected: selectedFlag,
                    options: ProxyFlag.values,
                    getTitle: (flag) => flag.present(t),
                    getSecondary: (flag) => Icon(_flagIcon(flag)),
                  );
              if (context.mounted && next != null && next != selectedFlag) {
                await ref.read(proxyFlagNotifierProvider.notifier).update(next);
              }
            },
            child: Text(t.pages.proxies.flag.title),
          )
        else
          SubmenuButton(
            leadingIcon: Icon(_flagIcon(selectedFlag)),
            menuChildren: [
              BlizzardPopupMenuSurface(
                children: [
                  for (final flag in ProxyFlag.values)
                    MenuItemButton(
                      leadingIcon: Icon(_flagIcon(flag)),
                      trailingIcon: flag == selectedFlag ? const Icon(Icons.check_rounded, size: 20) : null,
                      onPressed: () => ref.read(proxyFlagNotifierProvider.notifier).update(flag),
                      child: Semantics(selected: flag == selectedFlag, child: Text(flag.present(t))),
                    ),
                ],
              ),
            ],
            child: Text(t.pages.proxies.flag.title),
          ),
      ],
      builder: (context, controller, _) => IconButton(
        icon: Icon(AdaptiveIcon(context).more),
        tooltip: MaterialLocalizations.of(context).showMenuTooltip,
        onPressed: () => controller.isOpen ? controller.close() : controller.open(),
      ),
    );
  }
}

/// The proxies page's filter: the highest ping shown, one protocol, and REALITY only. Each change
/// applies at once and is kept.
class _FilterDialog extends ConsumerWidget {
  const _FilterDialog({required this.protocols});

  /// The protocols of the proxies the page lists, to pick one from.
  final List<String> protocols;

  static const _pings = [100, 200, 300, 500, 1000];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final filter = ref.watch(proxiesFilterNotifierProvider);
    final notifier = ref.read(proxiesFilterNotifierProvider.notifier);
    // the one chosen stays offered even when no proxy of it is listed now
    final shownProtocols = [
      ...protocols,
      if (filter.protocol.isNotEmpty && !protocols.contains(filter.protocol)) filter.protocol,
    ];
    final title = Theme.of(context).textTheme.titleSmall;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(24, 4, 24, 8),
            child: Text(t.pages.proxies.filter.title, style: Theme.of(context).textTheme.headlineSmall),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsetsDirectional.fromSTEB(24, 8, 24, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(t.pages.proxies.filter.maxPing, style: title),
                  const Gap(8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      ChoiceChip(
                        label: Text(t.pages.proxies.filter.any),
                        selected: filter.maxPing == 0,
                        onSelected: (_) => notifier.update(filter.copyWith(maxPing: 0)),
                      ),
                      for (final ping in _pings)
                        ChoiceChip(
                          label: Text('≤ $ping'),
                          selected: filter.maxPing == ping,
                          onSelected: (_) => notifier.update(filter.copyWith(maxPing: ping)),
                        ),
                    ],
                  ),
                  const Gap(16),
                  Text(t.pages.proxies.filter.protocol, style: title),
                  const Gap(8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      ChoiceChip(
                        label: Text(t.pages.proxies.filter.any),
                        selected: filter.protocol.isEmpty,
                        onSelected: (_) => notifier.update(filter.copyWith(protocol: '')),
                      ),
                      for (final protocol in shownProtocols)
                        ChoiceChip(
                          label: Text(protocol),
                          selected: filter.protocol == protocol,
                          onSelected: (_) => notifier.update(filter.copyWith(protocol: protocol)),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(24, 4, 24, 16),
            child: OverflowBar(
              alignment: MainAxisAlignment.end,
              spacing: 8,
              children: [
                TextButton(onPressed: filter.active ? notifier.clear : null, child: Text(t.pages.proxies.filter.clear)),
                FilledButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(MaterialLocalizations.of(context).okButtonLabel),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
