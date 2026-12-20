import 'package:go_router/go_router.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/model/constants.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_popup.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class ConfirmationDialog extends HookConsumerWidget {
  const ConfirmationDialog({
    super.key,
    required this.title,
    required this.message,
    this.icon,
    this.positiveBtnTxt,
    this.destructive = false,
  });
  final String title;
  final String message;
  final IconData? icon;
  final String? positiveBtnTxt;
  final bool destructive;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final warningColor = destructive ? Theme.of(context).colorScheme.error : null;
    final actions = [
      TextButton(onPressed: () => context.pop(false), child: Text(t.common.cancel)),
      TextButton(
        style: destructive ? TextButton.styleFrom(foregroundColor: warningColor) : null,
        onPressed: () => context.pop(true),
        child: Text(positiveBtnTxt ?? t.common.ok),
      ),
    ];
    return BlizzardAlertDialog(
      scrollable: true,
      insetPadding: MediaQuery.textScalerOf(context).scale(16) > 20 ? const EdgeInsets.all(16) : null,
      icon: icon != null ? Icon(icon, color: warningColor) : null,
      title: Text(title),
      // Keep destructive actions after the whole warning, even when it needs to scroll.
      content: ConstrainedBox(
        constraints: AlertDialogConst.boxConstraints,
        child: destructive
            ? Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(message),
                  const SizedBox(height: 16),
                  OverflowBar(
                    alignment: MainAxisAlignment.end,
                    overflowAlignment: OverflowBarAlignment.end,
                    spacing: 8,
                    children: actions,
                  ),
                ],
              )
            : Text(message),
      ),
      actions: destructive ? null : actions,
    );
  }
}
