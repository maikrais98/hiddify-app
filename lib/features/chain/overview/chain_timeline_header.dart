import 'package:gap/gap.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/model/constants.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:hiddify/features/chain/model/chain_enum.dart';
import 'package:hiddify/features/chain/overview/chain_mode_button.dart';
import 'package:hiddify/features/chain/overview/chain_mode_icon.dart';
import 'package:hiddify/features/settings/data/config_option_repository.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class ChainTimelineHeader extends HookConsumerWidget {
  const ChainTimelineHeader(this.level, {super.key});

  final ChainTimelineLevel level;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final theme = Theme.of(context);
    final chain = ref.watch(ConfigOptions.chainStatus);
    final showFinalIp = chain.isExtraSecurity() ? level.isExtraSecurity() : level.isMainProfile();

    return Container(
      padding: const EdgeInsetsDirectional.fromSTEB(8, 6, 12, 6),
      constraints: const BoxConstraints(minHeight: BlizzardMetrics.minimumTarget),
      decoration: BoxDecoration(color: theme.colorScheme.surfaceContainerHigh, borderRadius: BorderRadius.circular(16)),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(shape: BoxShape.circle, color: theme.colorScheme.surfaceContainerLowest),
            // the chain icons as on the home card, moving only while their chain is on
            child: switch (level) {
              ChainTimelineLevel.extraSecurity => ChainTypeIcon(
                type: ChainType.extraSecurity,
                mode: ref.watch(ConfigOptions.extraSecurityMode),
                animate: chain.isExtraSecurity(),
              ),
              ChainTimelineLevel.unblocker => ChainTypeIcon(
                type: ChainType.unblocker,
                mode: ref.watch(ConfigOptions.unblockerMode),
                animate: chain.isUnblocker(),
              ),
              _ => Icon(level.icon(), size: 20, color: theme.colorScheme.onSurfaceVariant),
            },
          ),
          const Gap(11),
          Expanded(
            child: Wrap(
              spacing: BlizzardSpacing.s12,
              runSpacing: BlizzardSpacing.s4,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(level.present(t).title, style: theme.textTheme.titleSmall),
                if (showFinalIp)
                  Text(
                    t.pages.settings.chain.finalIp,
                    style: theme.textTheme.labelMedium?.copyWith(color: ChainConst.finalIpColor(theme)),
                  ),
                if (level.isExtraSecurity()) const ChainModeButton.extraSecurity(),
                if (level.isUnblocker()) const ChainModeButton.unblocker(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
