import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/model/constants.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_sheet.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_toolbar.dart';
import 'package:hiddify/features/profile/model/profile_sort_enum.dart';
import 'package:hiddify/features/profile/overview/profiles_notifier.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

Future<void> showProfilesSortSheet(BuildContext context) => showBlizzardSheet<void>(
  context: context,
  useRootNavigator: true,
  useSafeArea: true,
  isScrollControlled: true,
  showDragHandle: true,
  constraints: BottomSheetConst.boxConstraints,
  builder: (_) => const _ProfilesSortSheet(),
);

class _ProfilesSortSheet extends ConsumerWidget {
  const _ProfilesSortSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final current = ref.watch(profilesSortNotifierProvider);
    final notifier = ref.read(profilesSortNotifierProvider.notifier);
    final theme = Theme.of(context);
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .82),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(t.dialogs.sortProfiles.title, style: theme.textTheme.headlineSmall),
                      ),
                    ),
                    const BlizzardSheetCloseButton(),
                  ],
                ),
              ),
              Material(
                color: theme.colorScheme.surfaceContainer,
                borderRadius: BorderRadius.circular(18),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    for (final (index, sort) in ProfilesSort.values.indexed) ...[
                      if (index != 0) const Divider(height: 1, indent: 16, endIndent: 16),
                      if (sort != ProfilesSort.manual)
                        Padding(
                          padding: const EdgeInsetsDirectional.fromSTEB(16, 14, 16, 2),
                          child: Row(
                            children: [
                              Icon(sort.icon, size: 18, color: theme.colorScheme.onSurfaceVariant),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Semantics(
                                  header: true,
                                  child: Text(
                                    sort.present(t),
                                    style: theme.textTheme.labelLarge?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      for (final direction in switch (sort) {
                        ProfilesSort.lastUpdate => [SortMode.descending, SortMode.ascending],
                        ProfilesSort.name => [SortMode.ascending, SortMode.descending],
                        ProfilesSort.manual => [SortMode.ascending],
                      })
                        Builder(
                          builder: (context) {
                            final selected =
                                current.by == sort && (sort == ProfilesSort.manual || current.mode == direction);
                            final description = sort.directionLabel(t, direction);
                            return ListTile(
                              minTileHeight: 48,
                              contentPadding: EdgeInsetsDirectional.fromSTEB(description == null ? 16 : 44, 2, 16, 2),
                              title: Text(description ?? sort.present(t)),
                              leading: description == null ? Icon(sort.icon, size: 18) : null,
                              trailing: selected
                                  ? Icon(Icons.check_rounded, color: theme.colorScheme.primary)
                                  : const SizedBox(width: 24),
                              selected: selected,
                              onTap: () {
                                if (!selected) notifier.changeSort(sort, mode: direction);
                                Navigator.pop(context);
                              },
                            );
                          },
                        ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
