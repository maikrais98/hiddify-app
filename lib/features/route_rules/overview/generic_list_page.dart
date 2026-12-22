import 'package:gap/gap.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/router/dialog/dialog_notifier.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_page.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_presentation.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_toolbar.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_tooltip.dart';
import 'package:hiddify/features/route_rules/notifier/generic_list_notifier.dart';
import 'package:hiddify/features/route_rules/notifier/rule_notifier.dart';
import 'package:hiddify/features/route_rules/widget/routing_presentation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class GenericListPage extends HookConsumerWidget {
  const GenericListPage({super.key, this.ruleListOrder, required this.ruleEnum});

  final int? ruleListOrder;
  final RuleEnum ruleEnum;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final strings = t.pages.settings.routing.routeRule.genericList;
    final provider = genericListNotifierProvider(ruleListOrder, ruleEnum);
    final list = ref.watch(provider);
    final theme = Theme.of(context);
    final aurora = BlizzardPresentation.isActive(context);
    final title = ruleEnum.present(t);
    final rule = t.pages.settings.routing.routeRule.rule;
    final example = switch (ruleEnum) {
      RuleEnum.ruleSet => rule.validUrlEx,
      RuleEnum.processName => rule.validProcessNameEx,
      RuleEnum.processPath => rule.validProcessPathEx,
      RuleEnum.portRange || RuleEnum.sourcePortRange => rule.validPortRangeEx,
      RuleEnum.ipCidr || RuleEnum.sourceIpCidr => rule.validIpCidrEx,
      RuleEnum.domain => rule.validDomainEx,
      RuleEnum.domainSuffix => rule.validDomainSuffixEx,
      _ => null,
    };

    Future<void> editValue({int? index}) async {
      final result = await ref
          .read(dialogNotifierProvider.notifier)
          .showSettingText(
            lable: index == null ? strings.addNew : strings.update,
            value: index == null ? '' : '${list[index]}',
            validator: ruleEnum.validator(t),
          );
      if (!context.mounted || result is! String) return;
      final notifier = ref.read(provider.notifier);
      if (index == null) {
        notifier.add(result);
      } else {
        notifier.update(index, result);
      }
    }

    Future<void> clearList() async {
      final confirmed = await ref
          .read(dialogNotifierProvider.notifier)
          .showConfirmation(
            title: strings.clearList,
            message: strings.clearListMsg,
            positiveBtnTxt: strings.clearList,
            destructive: true,
          );
      if (context.mounted && confirmed) ref.read(provider.notifier).reset();
    }

    final add = ListTile(
      minTileHeight: BlizzardMetrics.minimumTarget,
      leading: Icon(Icons.add_rounded, color: aurora ? theme.colorScheme.primary : null),
      title: Text(strings.addNew),
      onTap: editValue,
    );

    return BlizzardPage(
      appBar: AppBar(
        leading: blizzardToolbarLeading(context),
        title: aurora ? null : Text(title),
        actions: [
          ...blizzardToolbarActions(context, [
            IconButton(
              tooltip: strings.clearList,
              onPressed: list.isEmpty ? null : clearList,
              color: theme.colorScheme.error,
              icon: const Icon(Icons.clear_all),
            ).withBlizzardTooltip(),
          ]),
          const Gap(8),
        ],
      ),
      body: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: aurora
                ? const EdgeInsets.fromLTRB(
                    BlizzardMetrics.screenMargin,
                    BlizzardSpacing.s12,
                    BlizzardMetrics.screenMargin,
                    BlizzardSpacing.s16,
                  )
                : EdgeInsets.zero,
            sliver: SliverMainAxisGroup(
              slivers: [
                SliverToBoxAdapter(
                  child: aurora
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            RoutingHeading(title),
                            RoutingSection(
                              footer: list.isEmpty && example != null
                                  ? Text(example, textDirection: TextDirection.ltr)
                                  : null,
                              children: [add],
                            ),
                            if (list.isEmpty)
                              Padding(
                                padding: const EdgeInsetsDirectional.only(start: BlizzardSpacing.s12),
                                child: RoutingSecondaryText(t.common.empty),
                              ),
                          ],
                        )
                      : add,
                ),
                if (list.isNotEmpty)
                  _ValueList(
                    length: list.length,
                    builder: (context, index) => GenericListTile(
                      value: list[index],
                      onRemove: () => ref.read(provider.notifier).remove(index),
                      onUpdate: () => editValue(index: index),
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

class _ValueList extends StatelessWidget {
  const _ValueList({required this.length, required this.builder});

  final int length;
  final IndexedWidgetBuilder builder;

  @override
  Widget build(BuildContext context) {
    final aurora = BlizzardPresentation.isActive(context);
    const radius = Radius.circular(BlizzardRadii.card);
    final rows = SliverList.builder(
      itemCount: length,
      itemBuilder: (context, index) {
        final row = builder(context, index);
        if (!aurora) return row;
        return Material(
          type: MaterialType.transparency,
          borderRadius: BorderRadius.vertical(
            top: index == 0 ? radius : Radius.zero,
            bottom: index == length - 1 ? radius : Radius.zero,
          ),
          clipBehavior: Clip.antiAlias,
          child: ListTileTheme.merge(
            shape: const RoundedRectangleBorder(),
            tileColor: Colors.transparent,
            child: Column(
              children: [
                row,
                if (index < length - 1)
                  const Divider(
                    indent: BlizzardSpacing.s16,
                    endIndent: BlizzardSpacing.s16,
                    height: BlizzardMetrics.hairline,
                  ),
              ],
            ),
          ),
        );
      },
    );
    if (!aurora) return rows;
    final colors = Theme.of(context).colorScheme;
    return DecoratedSliver(
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        borderRadius: const BorderRadius.all(radius),
        border: Border.all(color: colors.outlineVariant),
      ),
      sliver: rows,
    );
  }
}

class GenericListTile extends ConsumerWidget {
  const GenericListTile({super.key, required this.value, required this.onRemove, required this.onUpdate});

  final dynamic value;
  final VoidCallback? onRemove;
  final VoidCallback? onUpdate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    return ListTile(
      minTileHeight: BlizzardMetrics.minimumTarget,
      onTap: onUpdate,
      title: Text('$value', textDirection: TextDirection.ltr, softWrap: true),
      trailing: IconButton(
        tooltip: t.common.delete,
        onPressed: onRemove,
        color: Theme.of(context).colorScheme.error,
        icon: const Icon(Icons.remove_circle_outline_rounded),
      ).withBlizzardTooltip(),
    );
  }
}
