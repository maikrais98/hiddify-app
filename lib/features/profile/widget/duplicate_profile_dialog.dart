import 'package:go_router/go_router.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/model/constants.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_popup.dart';
import 'package:hiddify/features/profile/cabinet/subscription_cabinet_data.dart';
import 'package:hiddify/features/profile/model/duplicate_profile_choice.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Asks what to do with a link the user adds that is already the stored [profile]: use that profile,
/// the default, or add a copy of it. Pops a [DuplicateProfileChoice], null when cancelled.
class DuplicateProfileDialog extends HookConsumerWidget {
  const DuplicateProfileDialog({super.key, required this.profile});

  final ProfileEntity profile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final d = t.pages.profiles.duplicate;
    final name = profileDisplayName(profile, fallback: t.common.profile);
    return BlizzardAlertDialog(
      icon: const Icon(Icons.copy_all_rounded),
      title: Text(d.title),
      content: ConstrainedBox(
        constraints: AlertDialogConst.boxConstraints,
        child: SingleChildScrollView(child: Text(d.message(name: name))),
      ),
      actions: [
        TextButton(onPressed: () => context.pop(), child: Text(t.common.cancel)),
        TextButton(onPressed: () => context.pop(DuplicateProfileChoice.addCopy), child: Text(d.addCopy)),
        FilledButton(
          autofocus: true,
          onPressed: () => context.pop(DuplicateProfileChoice.useExisting),
          child: Text(d.useExisting),
        ),
      ],
    );
  }
}
