import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:hiddify/features/chain/model/chain_enum.dart';
import 'package:hiddify/features/chain/overview/chain_timeline_arrow.dart';
import 'package:hiddify/features/chain/overview/chain_timeline_header.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class ChainTimeline extends HookConsumerWidget {
  const ChainTimeline({super.key, required this.level, this.childeren = const []});
  final ChainTimelineLevel level;
  final List<Widget> childeren;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final theme = Theme.of(context);
    return Column(
      children: [
        ChainTimelineHeader(level),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ChainTimelineArrow(showArrow: !level.isFiltering()),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!level.isMainProfile())
                      Padding(
                        padding: EdgeInsetsDirectional.fromSTEB(
                          BlizzardSpacing.s16,
                          BlizzardSpacing.s8,
                          BlizzardSpacing.s16,
                          childeren.isEmpty ? BlizzardSpacing.s12 : BlizzardSpacing.s4,
                        ),
                        child: Text(
                          level.present(t).message,
                          style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                        ),
                      ),
                    ...childeren,
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
