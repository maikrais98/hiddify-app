import 'package:go_router/go_router.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_page.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_toolbar.dart';
import 'package:hiddify/features/settings/widget/blizzard_settings_group.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The advanced menu of the settings: tools that analyse the user's network.
class AdvancedPage extends ConsumerWidget {
  const AdvancedPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    return BlizzardPage(
      appBar: AppBar(leading: blizzardToolbarLeading(context), title: Text(t.pages.settings.advanced.title)),
      body: BlizzardSettingsList(
        children: [
          ListTile(
            leading: const Icon(Icons.troubleshoot_rounded),
            title: Text(t.pages.filternet.title),
            subtitle: Text(t.pages.filternet.entrySubtitle),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => context.goNamed('filternet'),
          ),
        ],
      ),
    );
  }
}
