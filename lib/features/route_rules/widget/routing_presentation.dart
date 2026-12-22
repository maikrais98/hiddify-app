import 'package:gap/gap.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_presentation.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_surface.dart';
import 'package:hiddify/features/settings/widget/blizzard_settings_group.dart';
import 'package:material_ui/material_ui.dart';

class RoutingHeading extends StatelessWidget {
  const RoutingHeading(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final largeText = MediaQuery.textScalerOf(context).scale(14) >= 21;
    return Padding(
      padding: const EdgeInsetsDirectional.only(bottom: BlizzardSpacing.s20),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Semantics(
          header: true,
          child: Text(
            title,
            style: theme.textTheme.headlineMedium?.copyWith(
              fontSize: largeText ? 20 : null,
              fontWeight: FontWeight.w700,
              height: 1.12,
            ),
          ),
        ),
      ),
    );
  }
}

/// Explanations remain below the setting while the title keeps its normal size.
class RoutingSecondaryText extends StatelessWidget {
  const RoutingSecondaryText(this.label, {super.key, this.compact = false});

  final String label;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = compact ? theme.textTheme.labelLarge : theme.textTheme.bodySmall;
    return Text(label, style: style?.copyWith(color: theme.colorScheme.onSurfaceVariant));
  }
}

class RoutingSection extends StatelessWidget {
  const RoutingSection({super.key, this.title, this.footer, required this.children});

  final String? title;
  final Widget? footer;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final aurora = BlizzardPresentation.isActive(context);
    return Padding(
      padding: EdgeInsets.only(bottom: aurora ? BlizzardSpacing.s16 : 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title case final String label)
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(
                BlizzardSpacing.s4,
                0,
                BlizzardSpacing.s4,
                BlizzardSpacing.s8,
              ),
              child: Semantics(
                header: true,
                child: Text(label, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
              ),
            ),
          BlizzardSettingsPanel(children: children),
          if (footer != null)
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(
                BlizzardSpacing.s12,
                BlizzardSpacing.s8,
                BlizzardSpacing.s12,
                0,
              ),
              child: DefaultTextStyle.merge(
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                child: footer!,
              ),
            ),
        ],
      ),
    );
  }
}

/// The entire row is selectable. A secondary description can expand the row
/// without narrowing its title or the selection mark.
class RoutingSheetRow extends StatelessWidget {
  const RoutingSheetRow({
    super.key,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.leading,
    this.selected,
    this.multiSelect = false,
    this.destructive = false,
  });

  final String title;
  final VoidCallback onTap;
  final String? subtitle;
  final Widget? leading;
  final bool? selected;
  final bool multiSelect;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final color = destructive ? colors.error : colors.onSurface;
    return ListTile(
      minTileHeight: BlizzardMetrics.rowMinHeight,
      selected: selected ?? false,
      leading: leading,
      title: Text(
        title,
        style: TextStyle(color: color, fontWeight: selected == true ? FontWeight.w600 : null),
      ),
      subtitle: subtitle == null ? null : RoutingSecondaryText(subtitle!),
      trailing: selected == null
          ? null
          : multiSelect
          ? Icon(
              selected! ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
              color: selected! ? colors.primary : colors.onSurfaceVariant,
            )
          : Icon(Icons.check_rounded, color: selected! ? colors.primary : Colors.transparent),
      onTap: onTap,
    );
  }
}

/// Shared layout for routing choices and actions on the Aurora presentation.
/// The route is fully dismissed before callers open a confirmation or editor.
Future<T?> showRoutingSheet<T>({
  required BuildContext context,
  required String title,
  required List<Widget> Function(BuildContext context) rows,
  Widget Function(BuildContext context)? footer,
}) async {
  Future<Object?>? completed;
  final result = await showModalBottomSheet<T>(
    context: context,
    useRootNavigator: true,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: false,
    backgroundColor: Colors.transparent,
    constraints: const BoxConstraints(maxWidth: 560),
    sheetAnimationStyle: BlizzardPopupTransition.styleOf(context, alreadyOpaque: true),
    builder: (context) {
      completed ??= ModalRoute.of(context)?.completed;
      final theme = Theme.of(context);
      return SafeArea(
        top: false,
        minimum: const EdgeInsetsDirectional.fromSTEB(
          BlizzardSpacing.s8,
          0,
          BlizzardSpacing.s8,
          BlizzardSpacing.s8,
        ).resolve(Directionality.of(context)),
        child: BlizzardSurface(
          radius: BlizzardRadii.sheet,
          kind: BlizzardSurfaceKind.onScene,
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(
              BlizzardSpacing.s16,
              BlizzardSpacing.s8,
              BlizzardSpacing.s16,
              BlizzardSpacing.s12,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: BlizzardSpacing.s32,
                  height: BlizzardSpacing.s4,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.onSurfaceVariant.withValues(alpha: .45),
                    borderRadius: BorderRadius.circular(BlizzardRadii.pill),
                  ),
                ),
                const Gap(BlizzardSpacing.s12),
                Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(title, style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
                      ),
                    ),
                    IconButton(
                      tooltip: MaterialLocalizations.of(context).closeButtonLabel,
                      onPressed: Navigator.of(context).pop,
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const Gap(BlizzardSpacing.s12),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    padding: EdgeInsets.zero,
                    children: [BlizzardSettingsPanel(children: rows(context))],
                  ),
                ),
                if (footer != null) ...[const Gap(BlizzardSpacing.s8), footer(context)],
              ],
            ),
          ),
        ),
      );
    },
  );
  await completed;
  return result;
}
