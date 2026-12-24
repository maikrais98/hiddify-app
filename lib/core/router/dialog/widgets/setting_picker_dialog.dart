import 'package:go_router/go_router.dart';
import 'package:hiddify/core/haptic/haptic_service.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:hiddify/core/widget/arrow_keys_move_focus.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_popup.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_presentation.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_toolbar.dart';
import 'package:hiddify/features/settings/widget/preference_tile.dart';
import 'package:hiddify/utils/custom_loggers.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class SettingPickerDialog<T> extends HookConsumerWidget with PresLogger {
  const SettingPickerDialog({
    super.key,
    required this.title,
    this.showFlag = false,
    this.sheet = false,
    required this.selected,
    required this.options,
    required this.getTitle,
    this.onReset,
    this.getSecondary,
  });

  final String title;
  final bool showFlag;
  final bool sheet;
  final T selected;
  final List<T> options;
  final String Function(T e) getTitle;
  final VoidCallback? onReset;

  /// A picture before an option's title, such as a flag; [showFlag] reads one from the title.
  final Widget? Function(T e)? getSecondary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;

    final theme = Theme.of(context);
    final content = SingleChildScrollView(
      child: RadioGroup<T>(
        groupValue: selected,
        onChanged: (value) => context.pop(value),
        child: ArrowKeysMoveFocus(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: options.map((e) {
              final title = getTitle(e);
              final picture = getSecondary?.call(e) ?? (showFlag ? ChoicePreferenceWidget.flagByTitle(title) : null);
              if (sheet || BlizzardPresentation.isActive(context)) {
                final active = e == selected;
                return ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                  leading: picture,
                  title: Text(title),
                  selected: e == selected,
                  shape: sheet
                      ? RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(SpectrumSheet.fieldRadius),
                          side: active
                              ? const BorderSide(color: SpectrumSheet.selectedEdge, width: 1.5)
                              : BorderSide.none,
                        )
                      : null,
                  selectedTileColor: sheet ? SpectrumSheet.selectedFill : null,
                  selectedColor: sheet ? SpectrumSheet.ink : theme.colorScheme.primary,
                  trailing: active ? Icon(Icons.check_rounded, color: theme.colorScheme.primary) : null,
                  onTap: () {
                    if (e != selected) ref.read(hapticServiceProvider.notifier).selectionClick();
                    context.pop(e);
                  },
                );
              }
              return RadioListTile<T>(
                title: picture == null
                    ? Text(title)
                    : Row(
                        children: [
                          picture,
                          const SizedBox(width: 12),
                          Expanded(child: Text(title)),
                        ],
                      ),
                value: e,
                // the remote starts on the current choice
                autofocus: e == selected,
              );
            }).toList(),
          ),
        ),
      ),
    );
    final actions = <Widget>[
      if (onReset != null)
        TextButton(
          onPressed: () {
            onReset!();
            context.pop();
          },
          child: Text(t.common.reset),
        ),
      TextButton(onPressed: () => context.pop(), child: Text(t.common.cancel)),
    ];
    if (!sheet) return BlizzardAlertDialog(title: Text(title), content: content, actions: actions);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(child: Text(title, style: theme.textTheme.titleLarge)),
              const BlizzardSheetCloseButton(),
            ],
          ),
          const SizedBox(height: 10),
          Flexible(child: content),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [if (onReset == null) const SizedBox.shrink(), ...actions],
          ),
        ],
      ),
    );
  }
}
