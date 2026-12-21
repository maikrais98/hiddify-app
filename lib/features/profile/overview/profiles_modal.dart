import 'package:gap/gap.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/model/failures.dart';
import 'package:hiddify/core/router/bottom_sheets/bottom_sheets_notifier.dart';
import 'package:hiddify/core/router/dialog/dialog_notifier.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_presentation.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_toolbar.dart';
import 'package:hiddify/features/profile/cabinet/subscription_cabinet.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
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

    final aurora = BlizzardPresentation.isActive(context);
    final cabinetEnabled = hasCompactSubscriptionCabinet(context);
    final hasSubscriptions = cabinetEnabled && (asyncProfiles.value?.any((p) => p is RemoteProfileEntity) ?? false);
    final largeText = MediaQuery.textScalerOf(context).scale(16) > 20;
    final initialSize = aurora
        ? (largeText ? .78 : .50)
        : PlatformUtils.isDesktop
        ? .60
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
                if (aurora) ...[
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      margin: const EdgeInsets.only(top: 12),
                      decoration: BoxDecoration(color: BlizzardPalette.muted, borderRadius: BorderRadius.circular(2)),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 0),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            t.pages.profiles.title,
                            style: largeText
                                ? Theme.of(context).textTheme.titleMedium
                                : Theme.of(context).textTheme.titleLarge,
                          ),
                        ),
                        SizedBox.square(
                          dimension: BlizzardMetrics.toolbarButton,
                          child: IconButton(
                            tooltip: t.common.sort,
                            icon: const Icon(Icons.sort_rounded),
                            onPressed: () => ref.read(dialogNotifierProvider.notifier).showSortProfiles(),
                          ),
                        ),
                        const BlizzardSheetCloseButton(),
                      ],
                    ),
                  ),
                ],
                Expanded(
                  child: ListView.separated(
                    padding: EdgeInsets.all(aurora ? BlizzardSpacing.s16 : BlizzardSpacing.s12),
                    separatorBuilder: (context, index) => const Gap(BlizzardSpacing.s12),
                    controller: scrollController,
                    itemBuilder: (context, index) {
                      if (data.isEmpty) {
                        return FilledButton.icon(
                          onPressed: () {
                            final sheets = ref.read(bottomSheetsNotifierProvider.notifier);
                            Navigator.of(context).pop();
                            sheets.showAddProfile();
                          },
                          icon: const Icon(Icons.add_rounded),
                          label: Text(t.pages.profiles.add, textAlign: TextAlign.center),
                        );
                      }
                      if (hasSubscriptions && index == 0) {
                        return OutlinedButton.icon(
                          onPressed: () => showSubscriptionCabinet(context),
                          icon: const Icon(Icons.receipt_long_rounded),
                          label: Text(t.pages.profiles.cabinet.title, textAlign: TextAlign.center),
                        );
                      }
                      final profileIndex = !hasSubscriptions ? index : index - 1;
                      if (profileIndex == data.length) {
                        return FilledButton.tonal(
                          onPressed: () => startProfilesUpdate(ref),
                          style: FilledButton.styleFrom(
                            backgroundColor: Theme.of(context).colorScheme.surfaceContainerHigh,
                            foregroundColor: BlizzardPalette.primary,
                            minimumSize: const Size(0, BlizzardMetrics.minimumTarget),
                            shape: const StadiumBorder(),
                          ),
                          child: Text(t.pages.profiles.updateSubscriptions, textAlign: TextAlign.center),
                        );
                      }
                      return ProfileTile(key: ValueKey(data[profileIndex].id), profile: data[profileIndex]);
                    },
                    itemCount: data.isEmpty ? 1 : data.length + (aurora ? 1 : 0) + (!hasSubscriptions ? 0 : 1),
                  ),
                ),
                if (!aurora && data.isNotEmpty)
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
