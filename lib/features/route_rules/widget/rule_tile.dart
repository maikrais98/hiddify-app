import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/router/dialog/dialog_notifier.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_presentation.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_tooltip.dart';
import 'package:hiddify/features/route_rules/notifier/rule_notifier.dart';
import 'package:hiddify/features/route_rules/notifier/rules_notifier.dart';
import 'package:hiddify/features/route_rules/widget/routing_presentation.dart';
import 'package:hiddify/features/route_rules/widget/setting_detail_chips.dart';
import 'package:hiddify/features/settings/data/config_option_repository.dart';
import 'package:hiddify/hiddifycore/generated/v2/config/route_rule.pb.dart';
import 'package:hiddify/utils/platform_utils.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:protobuf/protobuf.dart';

enum _RuleAction { duplicate, delete }

class RuleTile extends HookConsumerWidget {
  const RuleTile({super.key, required this.index, required this.rule});

  final Rule rule;
  final int index;

  Map detailChipsValue() {
    final map = rule.toProto3Json()! as Map<String, dynamic>;
    map.removeWhere((key, value) => ['list_order', 'enabled', 'name', 'outbound'].contains(key));
    map.updateAll(
      (key, value) => value is List
          ? value.length
          : value is ProtobufEnum
          ? value.name
          : value,
    );
    return map;
  }

  Map<String, String> mergeTranslation(List<Map<String, String>> translations) {
    return Map.fromEntries(translations.expand((map) => map.entries).toList());
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final t = ref.read(translationsProvider).requireValue;
    final result = await ref
        .read(dialogNotifierProvider.notifier)
        .showConfirmation(
          title: t.dialogs.confirmation.routeRule.delete.title,
          message: t.dialogs.confirmation.routeRule.delete.msg(rulename: rule.name),
          positiveBtnTxt: t.common.delete,
          destructive: true,
        );
    if (context.mounted &&
        result == true &&
        ref.read(rulesNotifierProvider).any((current) => identical(current, rule))) {
      await ref.read(rulesNotifierProvider.notifier).deleteRule(rule.listOrder);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final theme = Theme.of(context);
    final aurora = BlizzardPresentation.isActive(context);
    final builtin = BuiltinRule.of(rule);
    final region = ref.watch(ConfigOptions.region);
    final scrollController = useScrollController();
    ref.listen(rulesNotifierProvider, (_, _) {
      if (scrollController.hasClients && scrollController.offset > 0) scrollController.jumpTo(0);
    });
    Future<void> handleDuplicate() async {
      final order = await ref
          .read(rulesNotifierProvider.notifier)
          .duplicateRule(rule.listOrder, builtinName: builtin?.present(t, region));
      if (context.mounted) context.goNamed('rule', pathParameters: {'orderId': order.toString()});
    }

    Future<void> runAction(_RuleAction? action) async {
      if (!context.mounted || action == null) return;
      switch (action) {
        case _RuleAction.duplicate:
          await handleDuplicate();
        case _RuleAction.delete:
          await _delete(context, ref);
      }
    }

    final title = builtin?.present(t, region) ?? rule.name;
    final ruleStrings = t.pages.settings.routing.routeRule;

    Future<void> showSheet() async {
      final action = await showRoutingSheet<_RuleAction>(
        context: context,
        title: title,
        rows: (context) => [
          RoutingSheetRow(
            title: ruleStrings.duplicate,
            leading: const Icon(Icons.copy_rounded),
            onTap: () => Navigator.of(context).pop(_RuleAction.duplicate),
          ),
          if (builtin == null)
            RoutingSheetRow(
              title: ruleStrings.delete,
              leading: Icon(Icons.delete_outline_rounded, color: Theme.of(context).colorScheme.error),
              destructive: true,
              onTap: () => Navigator.of(context).pop(_RuleAction.delete),
            ),
        ],
      );
      await runAction(action);
    }

    Future<void> showActions(Offset offset) async {
      Future<Object?>? menuClosed;
      Widget row(IconData icon, String title, {Color? color}) => Builder(
        builder: (context) {
          menuClosed ??= ModalRoute.of(context)?.completed;
          return ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(icon, color: color),
            title: Text(title, style: TextStyle(color: color)),
          );
        },
      );
      final overlay = Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox;
      final action = await showMenu<_RuleAction>(
        context: context,
        position: RelativeRect.fromSize(overlay.globalToLocal(offset) & Size.zero, overlay.size),
        items: [
          PopupMenuItem(
            value: _RuleAction.duplicate,
            child: row(Icons.copy_rounded, t.pages.settings.routing.routeRule.duplicate),
          ),
          if (builtin == null)
            PopupMenuItem(
              value: _RuleAction.delete,
              child: row(
                Icons.delete_outline_rounded,
                t.pages.settings.routing.routeRule.delete,
                color: theme.colorScheme.error,
              ),
            ),
        ],
      );
      if (action == null) return;
      // showMenu resolves on selection, before the route's exit transition has finished.
      await menuClosed;
      await runAction(action);
    }

    final heading = Text(
      title,
      style: theme.textTheme.bodyLarge?.copyWith(fontWeight: aurora ? FontWeight.w600 : null),
    );
    final outbound = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(_outboundIcon(rule.outbound), size: 14, color: _outboundColor(rule.outbound, theme, aurora)),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            ruleStrings.rule.outbound[rule.outbound.name] ?? rule.outbound.name,
            style: theme.textTheme.labelMedium?.copyWith(
              color: _outboundColor(rule.outbound, theme, aurora),
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
    final details = SettingDetailChips<MapEntry>(
      values: detailChipsValue().entries.toList(),
      scrollController: scrollController,
      t: mergeTranslation([ruleStrings.rule.tileTitle, ruleStrings.rule.network, ruleStrings.rule.outbound])
        ..['domain_suffix'] = RuleEnum.domainSuffix.present(t),
    );

    return Material(
      type: aurora ? MaterialType.transparency : MaterialType.canvas,
      child: InkWell(
        // a built-in rule opens read-only: it can only be switched and moved
        onTap: () => context.goNamed('rule', pathParameters: {'orderId': rule.listOrder.toString()}),
        onLongPress: aurora
            ? showSheet
            : () {
                final box = context.findRenderObject() as RenderBox?;
                final origin = box?.localToGlobal(box.size.center(Offset.zero)) ?? Offset.zero;
                showActions(origin);
              },
        onSecondaryTapUp: PlatformUtils.isDesktop ? (details) => showActions(details.globalPosition) : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(
              title: aurora ? heading : outbound,
              subtitle: aurora ? outbound : heading,
              leading: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  BlizzardTooltip(
                    message: t.pages.profiles.reorder,
                    child: ReorderableDragStartListener(
                      index: index,
                      child: const SizedBox.square(
                        dimension: BlizzardMetrics.minimumTarget,
                        child: ColoredBox(color: Colors.transparent, child: Icon(Icons.drag_handle_rounded)),
                      ),
                    ),
                  ),
                  // a built-in rule: switch and move it, nothing else
                  if (builtin != null) ...[
                    const SizedBox(width: 6),
                    Icon(Icons.lock_outline_rounded, size: 16, color: theme.colorScheme.onSurfaceVariant),
                  ],
                ],
              ),
              trailing: Switch.adaptive(
                value: rule.enabled,
                activeTrackColor: aurora ? theme.colorScheme.primary : null,
                onChanged: (value) async =>
                    await ref.read(rulesNotifierProvider.notifier).updateEnabled(value, rule.listOrder),
              ),
            ),
            if (aurora)
              Row(
                children: [
                  Expanded(child: details),
                  IconButton(
                    tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
                    onPressed: showSheet,
                    icon: const Icon(Icons.more_horiz_rounded),
                  ).withBlizzardTooltip(),
                  const SizedBox(width: BlizzardSpacing.s8),
                ],
              )
            else
              details,
          ],
        ),
      ),
    );
  }
}

IconData _outboundIcon(Outbound outbound) => switch (outbound) {
  Outbound.block => Icons.block_rounded,
  Outbound.proxy => Icons.vpn_lock_rounded,
  _ => Icons.arrow_outward_rounded,
};

Color _outboundColor(Outbound outbound, ThemeData theme, bool aurora) => switch (outbound) {
  Outbound.block => theme.colorScheme.error,
  Outbound.proxy => theme.colorScheme.primary,
  _ => aurora ? theme.colorScheme.onSurfaceVariant : Colors.green.shade700,
};
