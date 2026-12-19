import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/model/failures.dart';
import 'package:hiddify/core/router/dialog/dialog_notifier.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_presentation.dart';
import 'package:hiddify/features/profile/overview/profiles_notifier.dart';
import 'package:hiddify/features/profile/overview/profiles_update_dialog.dart';
import 'package:hiddify/features/profile/widget/profile_tile.dart';
import 'package:hiddify/utils/utils.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class ProfilesModal extends HookConsumerWidget {
  const ProfilesModal({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final asyncProfiles = ref.watch(profilesNotifierProvider);

    ref.listen(profilesNotifierProvider, (_, next) {
      if (next.hasValue && next.value!.isEmpty) {
        if (context.canPop()) context.pop();
      }
    });

    final aurora = BlizzardPresentation.isActive(context);
    final initialSize = PlatformUtils.isDesktop
        ? .60
        : aurora
        ? .50
        : .35;
    return SafeArea(
      child: asyncProfiles.when(
        data: (data) => DraggableScrollableSheet(
          initialChildSize: initialSize,
          maxChildSize: 0.85,
          expand: false,
          builder: (context, scrollController) => ScrollConfiguration(
            behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
            child: Column(
              children: [
                if (aurora)
                  Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 0),
                    child: Row(
                      children: [
                        Expanded(child: Text(t.pages.profiles.title, style: Theme.of(context).textTheme.titleLarge)),
                        SizedBox.square(
                          dimension: BlizzardMetrics.toolbarButton,
                          child: IconButton(
                            tooltip: t.common.sort,
                            icon: const Icon(Icons.sort_rounded),
                            onPressed: () => ref.read(dialogNotifierProvider.notifier).showSortProfiles(),
                          ),
                        ),
                        SizedBox.square(
                          dimension: BlizzardMetrics.toolbarButton,
                          child: CloseButton(onPressed: () => Navigator.of(context).pop()),
                        ),
                      ],
                    ),
                  ),
                Expanded(
                  child: ListView.separated(
                    padding: EdgeInsets.all(aurora ? BlizzardSpacing.s16 : BlizzardSpacing.s12),
                    separatorBuilder: (context, index) => const Gap(BlizzardSpacing.s12),
                    controller: scrollController,
                    itemBuilder: (context, index) => ProfileTile(key: ValueKey(data[index].id), profile: data[index]),
                    itemCount: data.length,
                  ),
                ),
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(
                    BlizzardSpacing.s16,
                    0,
                    BlizzardSpacing.s16,
                    BlizzardSpacing.s8,
                  ),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (!aurora)
                        OutlinedButton.icon(
                          label: Text(t.common.sort, maxLines: 1, overflow: TextOverflow.ellipsis),
                          icon: const Icon(Icons.sort_rounded),
                          onPressed: () => ref.read(dialogNotifierProvider.notifier).showSortProfiles(),
                        ),
                      FilledButton.icon(
                        label: Text(t.pages.profiles.updateSubscriptions, textAlign: TextAlign.center),
                        icon: const Icon(Icons.sync_rounded),
                        onPressed: () => startProfilesUpdate(ref),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stackTrace) => Text(t.presentShortError(error)),
      ),
    );
  }
}
