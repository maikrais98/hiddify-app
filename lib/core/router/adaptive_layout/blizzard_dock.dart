import 'package:flutter/foundation.dart';
import 'package:hiddify/core/router/adaptive_layout/design_dock.dart';
import 'package:hiddify/core/router/adaptive_layout/shell_route_action.dart';
import 'package:hiddify/core/theme/blizzard_theme.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_environment.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_glass.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_native_tab_bar.dart';
import 'package:material_ui/material_ui.dart';

double _dockTextGrowth(BuildContext context) {
  final style = Theme.of(context).textTheme.labelSmall!;
  final labelHeight = MediaQuery.textScalerOf(context).scale(style.fontSize!) * (style.height ?? 1);
  return (24 + 2 + labelHeight.ceilToDouble() - BlizzardMetrics.dockTabHeight).clamp(0.0, double.infinity);
}

bool dockReducesMotion(BuildContext context) =>
    BlizzardEnvironment.reduceMotionOf(context) ||
    MediaQuery.accessibleNavigationOf(context) ||
    BlizzardEnvironment.lowPowerModeOf(context);

class BlizzardDock extends StatelessWidget {
  const BlizzardDock({
    super.key,
    required this.actions,
    required this.selectedIndex,
    required this.onDestinationSelected,
  });

  final List<ShellRouteAction> actions;
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = dockReducesMotion(context);
    final native = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS && !BlizzardEnvironment.opaqueOf(context);
    if (native) {
      final fontSize = MediaQuery.textScalerOf(context).scale(BlizzardNativeTabBar.labelFontSize);
      return SafeArea(
        top: false,
        minimum: const EdgeInsets.only(bottom: 12),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
          child: Center(
            heightFactor: 1,
            child: SizedBox(
              key: const ValueKey('blizzard_bottom_dock'),
              width: BlizzardMetrics.dockWidth,
              height: (fontSize * 1.25 + 18).clamp(56.0, double.infinity),
              child: BlizzardNativeTabBar(
                titles: actions.map((action) => action.title).toList(growable: false),
                selectedIndex: selectedIndex,
                tint: BlizzardEligibility.designOf(context).accent,
                fontSize: fontSize,
                reduceMotion: reduceMotion,
                onDestinationSelected: onDestinationSelected,
              ),
            ),
          ),
        ),
      );
    }

    final textGrowth = _dockTextGrowth(context);
    final tabHeight = BlizzardMetrics.dockTabHeight + textGrowth;
    final direction = Directionality.of(context);
    final dock = SizedBox(
      key: const ValueKey('blizzard_bottom_dock'),
      width: BlizzardMetrics.dockWidth,
      height: BlizzardMetrics.dockHeight + textGrowth,
      child: BlizzardGlass(
        active: true,
        radius: BlizzardRadii.dock,
        child: Padding(
          padding: const EdgeInsets.all(BlizzardMetrics.dockInset),
          child: LayoutBuilder(
            builder: (context, constraints) {
              const gap = BlizzardSpacing.s4;
              final width = constraints.maxWidth;
              final tabWidth = (width - gap * (actions.length - 1)) / actions.length;
              final tabRects = List.generate(actions.length, (index) {
                final leading = index * (tabWidth + gap);
                final left = direction == TextDirection.ltr ? leading : width - leading - tabWidth;
                return Rect.fromLTWH(left, 0, tabWidth, tabHeight);
              });
              return DockSelectionMotion(
                key: ValueKey((width, tabHeight, direction)),
                selectedIndex: selectedIndex,
                tabRects: tabRects,
                color: BlizzardPalette.selected.withValues(alpha: 0.72),
                radius: BlizzardRadii.tab,
                reduceMotion: reduceMotion,
                tabBuilder: (context, index, _, _) => _BlizzardDockTab(
                  key: ValueKey('blizzard_bottom_dock_tab_$index'),
                  action: actions[index],
                  icon: switch (index) {
                    0 => Icons.home_outlined,
                    1 => Icons.settings_outlined,
                    _ => actions[index].icon,
                  },
                  selected: index == selectedIndex,
                  onTap: () => onDestinationSelected(index),
                ),
              );
            },
          ),
        ),
      ),
    );
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: 12),
      child: Center(heightFactor: 1, child: dock),
    );
  }
}

class _BlizzardDockTab extends StatelessWidget {
  const _BlizzardDockTab({
    super.key,
    required this.action,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final ShellRouteAction action;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = selected ? BlizzardEligibility.designOf(context).accent : theme.colorScheme.onSurfaceVariant;
    return Semantics(
      selected: selected,
      button: true,
      label: action.title,
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          splashFactory: NoSplash.splashFactory,
          highlightColor: Colors.transparent,
          borderRadius: BorderRadius.circular(BlizzardRadii.tab),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 24, color: color),
              const SizedBox(height: 2),
              Text(
                action.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: color,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
