import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/model/failures.dart';
import 'package:hiddify/core/notification/in_app_notification_controller.dart';
import 'package:hiddify/core/router/bottom_sheets/bottom_sheets_notifier.dart';
import 'package:hiddify/core/router/dialog/dialog_notifier.dart';
import 'package:hiddify/core/theme/blizzard_theme.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_page.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_toolbar.dart';
import 'package:hiddify/core/widget/blizzard/design_banner.dart';
import 'package:hiddify/features/profile/cabinet/subscription_cabinet.dart';
import 'package:hiddify/features/profile/cabinet/subscription_cabinet_data.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hiddify/features/profile/notifier/active_profile_notifier.dart';
import 'package:hiddify/features/profile/overview/profiles_notifier.dart';
import 'package:hiddify/features/profile/overview/profiles_sort_sheet.dart';
import 'package:hiddify/features/profile/overview/profiles_update_dialog.dart';
import 'package:hiddify/features/profile/widget/profile_tile.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class ProfilesPage extends HookConsumerWidget {
  const ProfilesPage({super.key});

  Future<void> _removeInactive(BuildContext context, WidgetRef ref) async {
    final notifier = ref.read(profilesNotifierProvider.notifier);
    final inactive = await notifier.findInactive();
    if (!context.mounted) return;
    if (inactive.isEmpty) {
      final t = ref.read(translationsProvider).requireValue;
      ref.read(inAppNotificationControllerProvider).showInfoToast(t.pages.profiles.removeInactive.none);
      return;
    }
    final ids = await ref.read(dialogNotifierProvider.notifier).showRemoveInactiveProfiles(inactive);
    if (ids == null || ids.isEmpty) return;
    await notifier.deleteProfiles([
      for (final item in inactive)
        if (ids.contains(item.profile.id)) item.profile,
    ]);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final alternate = BlizzardEligibility.designOf(context) != LumaDesign.aurora;
    final compact = hasCompactSubscriptionCabinet(context);
    final asyncProfiles = ref.watch(profilesNotifierProvider);

    ref.listen(hasAnyProfileProvider, (_, next) {
      if (!alternate && next.value == false) {
        context.goNamed('home');
      }
    });

    return BlizzardPage(
      appBar: AppBar(
        leading: blizzardToolbarLeading(context),
        title: Text(t.pages.profiles.title),
        actions: [
          IconButton(
            onPressed: () => startProfilesUpdate(ref),
            icon: const Icon(Icons.sync_rounded),
            tooltip: t.pages.profiles.updateSubscriptions,
          ),
          IconButton(
            onPressed: () => _removeInactive(context, ref),
            icon: const Icon(Icons.delete_sweep_rounded),
            tooltip: t.pages.profiles.removeInactive.action,
          ),
          IconButton(
            onPressed: () => showProfilesSortSheet(context),
            icon: const Icon(Icons.sort_rounded),
            tooltip: t.common.sort,
          ),
          const Gap(8),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async => await ref.read(bottomSheetsNotifierProvider.notifier).showAddProfile(),
        label: Text(t.pages.profiles.add),
        icon: const Icon(Icons.add_rounded),
      ),
      body: asyncProfiles.when(
        data: (data) {
          final names = profileDisplayNames(data, fallback: t.common.profile);
          final current = data.where((profile) => profile.active).firstOrNull;
          final labels = t.pages.settings.general.design;
          if (alternate && data.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: DesignBanner(
                  caption: t.pages.profiles.title,
                  title: labels.emptyProfiles,
                  onTap: () => ref.read(bottomSheetsNotifierProvider.notifier).showAddProfile(),
                ),
              ),
            );
          }
          return ReorderableListView.builder(
            header: compact && data.isNotEmpty
                ? Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Material(
                      color: Theme.of(context).colorScheme.surfaceContainer,
                      borderRadius: BorderRadius.circular(18),
                      clipBehavior: Clip.antiAlias,
                      child: ListTile(
                        minTileHeight: 54,
                        leading: const Icon(Icons.insights_rounded),
                        title: Text(t.pages.profiles.cabinet.title),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => showSubscriptionCabinet(context),
                      ),
                    ),
                  )
                : alternate && current != null
                ? Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: DesignBanner(
                      caption: current is RemoteProfileEntity && current.subInfo != null
                          ? ProfileSubscriptionInfo(current).remainingText(t, Theme.of(context)).$1
                          : labels.activeProfile,
                      title: names[current.id]!,
                      onTap: current is RemoteProfileEntity && hasCompactSubscriptionCabinet(context)
                          ? () => showSubscriptionCabinet(context, profile: current)
                          : null,
                    ),
                  )
                : null,
            padding: const EdgeInsets.all(12).copyWith(bottom: 84),
            buildDefaultDragHandles: false,
            // onReorderItem reports newIndex already adjusted for the dragged item's removal
            onReorderItem: (oldIndex, newIndex) =>
                ref.read(profilesNotifierProvider.notifier).reorder(oldIndex, newIndex),
            itemBuilder: (context, index) => Padding(
              // the gap a separated list would put between items, kept on the item itself
              key: ValueKey(data[index].id),
              padding: EdgeInsets.only(bottom: index < data.length - 1 ? 12 : 0),
              child: ProfileTile(
                profile: data[index],
                displayName: names[data[index].id],
                dragIndex: index,
                compactList: compact,
              ),
            ),
            itemCount: data.length,
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stackTrace) => Text(t.presentShortError(error)),
      ),
    );
  }
}
