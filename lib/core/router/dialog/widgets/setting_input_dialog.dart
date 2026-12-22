import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_popup.dart';
import 'package:hiddify/utils/utils.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class SettingInputDialog<T> extends HookConsumerWidget with PresLogger {
  const SettingInputDialog({
    super.key,
    required this.title,
    this.titleContent,
    required this.initialValue,
    this.mapTo,
    this.validator,
    this.valueFormatter,
    this.possibleValues,
    this.onReset,
    this.optionalAction,
    this.icon,
    this.digitsOnly = false,
    this.groupSuggestions = false,
  });

  final String title;
  final Widget? titleContent;
  final T initialValue;
  final T? Function(String value)? mapTo;
  final bool Function(String value)? validator;
  final String Function(T value)? valueFormatter;
  final List<T>? possibleValues;
  final VoidCallback? onReset;
  final (String text, VoidCallback)? optionalAction;
  final IconData? icon;
  final bool digitsOnly;
  final bool groupSuggestions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final localizations = MaterialLocalizations.of(context);

    final textController = useTextEditingController(
      text: valueFormatter?.call(initialValue) ?? initialValue.toString(),
    );
    // a refused value keeps the dialog open and says so, until the text changes
    final invalid = useState(false);
    useEffect(() {
      void clear() => invalid.value = false;
      textController.addListener(clear);
      return () => textController.removeListener(clear);
    }, [textController]);
    final inputKey = useMemoized(GlobalKey.new);
    useValueListenable(textController);
    final filter = useState('');
    final choices = [for (final value in possibleValues ?? <T>[]) valueFormatter?.call(value) ?? value.toString()];
    final hasChoices = choices.isNotEmpty;
    final query = filter.value.toLowerCase();
    final suggestions = choices.where((value) => value.toLowerCase().contains(query)).toList();
    final inputFormatters = [
      FilteringTextInputFormatter.singleLineFormatter,
      if (digitsOnly) FilteringTextInputFormatter.digitsOnly,
    ];

    void save() {
      final value = textController.text;
      if (validator?.call(value) == false) {
        invalid.value = true;
        return;
      }
      context.pop(mapTo != null ? mapTo!(value) : (T == String ? value : null));
    }

    final reset = onReset == null
        ? null
        : TextButton(
            onPressed: () {
              onReset!();
              context.pop();
            },
            child: Text(t.common.reset),
          );
    Widget suggestionRow(String suggestion) => ListTile(
      contentPadding: groupSuggestions ? const EdgeInsets.symmetric(horizontal: 14) : EdgeInsets.zero,
      minTileHeight: 48,
      title: Text(suggestion, textDirection: TextDirection.ltr, style: Theme.of(context).textTheme.bodySmall),
      trailing: groupSuggestions && textController.text == suggestion ? const Icon(Icons.check_rounded) : null,
      onTap: () {
        textController.value = TextEditingValue(
          text: suggestion,
          selection: TextSelection.collapsed(offset: suggestion.length),
        );
        filter.value = '';
        final input = inputKey.currentContext;
        if (input != null) Scrollable.ensureVisible(input);
      },
    );

    final actions = [
      if (optionalAction != null)
        TextButton(
          onPressed: () {
            optionalAction!.$2();
            context.pop(T == String ? textController.text : null);
          },
          child: Text(optionalAction!.$1.toUpperCase()),
        ),
      if ((!hasChoices || groupSuggestions) && reset != null) reset,
      TextButton(
        onPressed: () => context.pop(),
        child: Text(hasChoices ? t.common.cancel : localizations.cancelButtonLabel.toUpperCase()),
      ),
      TextButton(onPressed: save, child: Text(hasChoices ? t.common.save : localizations.okButtonLabel.toUpperCase())),
    ];

    return BlizzardAlertDialog(
      title: titleContent ?? Text(title),
      icon: icon != null ? Icon(icon) : null,
      // Suggestions are part of the scrollable form. The action bar stays above the keyboard.
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      contentPadding: const EdgeInsetsDirectional.fromSTEB(24, 12, 24, 8),
      actionsPadding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 8),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (hasChoices)
              Semantics(
                key: inputKey,
                label: title,
                child: TextField(
                  controller: textController,
                  inputFormatters: inputFormatters,
                  textDirection: TextDirection.ltr,
                  autofocus: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  minLines: 1,
                  maxLines: 2,
                  textInputAction: TextInputAction.done,
                  onChanged: (value) => filter.value = value,
                  onSubmitted: (_) => save(),
                ),
              )
            else
              CustomTextFormField(
                controller: textController,
                inputFormatters: inputFormatters,
                autoCorrect: true,
                hint: title,
              ),
            if (invalid.value)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    t.common.invalidValue,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.error),
                  ),
                ),
              ),
            if (groupSuggestions && suggestions.isNotEmpty) ...[
              const SizedBox(height: 14),
              Material(
                color: Theme.of(context).colorScheme.surfaceContainer,
                borderRadius: BorderRadius.circular(16),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    for (final (index, suggestion) in suggestions.indexed) ...[
                      if (index != 0) const Divider(height: 1, indent: 14, endIndent: 14),
                      suggestionRow(suggestion),
                    ],
                  ],
                ),
              ),
            ] else if (hasChoices)
              for (final suggestion in suggestions) suggestionRow(suggestion),
            if (hasChoices && !groupSuggestions && reset != null)
              Align(alignment: AlignmentDirectional.centerStart, child: reset),
          ],
        ),
      ),
      actions: hasChoices ? [Wrap(alignment: WrapAlignment.end, spacing: 4, children: actions)] : actions,
    );
  }
}
