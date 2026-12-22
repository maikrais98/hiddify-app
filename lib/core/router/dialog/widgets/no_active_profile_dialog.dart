import 'package:go_router/go_router.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_popup.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class NoActiveProfileDialog extends HookConsumerWidget {
  const NoActiveProfileDialog({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final welcome = t.pages.settings.general.interfaceMode;
    return BlizzardAlertDialog(
      scrollable: true,
      title: Text(welcome.welcomeTitle),
      content: Text(welcome.welcomeBody),
      actions: [
        TextButton(onPressed: () => context.pop(false), child: Text(t.common.cancel)),
        FilledButton(onPressed: () => context.pop(true), child: Text(t.pages.home.addSubscription)),
      ],
    );
  }
}
