import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/router/dialog/dialog_notifier.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_presentation.dart';
import 'package:hiddify/features/route_rules/widget/routing_presentation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class SettingRadio<T> extends ConsumerWidget {
  const SettingRadio({
    super.key,
    required this.title,
    required this.values,
    required this.value,
    required this.setValue,
    this.defaultValue,
    this.t,
  });

  final String title;
  final List<T> values;
  final T value;
  final Function(T value) setValue;
  final T? defaultValue;
  final Map<String, String>? t;

  String textWithTranslation(T e) {
    if (t == null) return '$e';
    return t!['$e'] ?? '$e';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final aurora = BlizzardPresentation.isActive(context);
    final strings = ref.watch(translationsProvider).requireValue;
    return ListTile(
      trailing: aurora ? const Icon(Icons.chevron_right_rounded) : null,
      title: Text(title),
      subtitle: Text(textWithTranslation(value)),
      onTap: () async {
        final result = aurora
            ? await showRoutingSheet<T>(
                context: context,
                title: title,
                rows: (context) => [
                  for (final option in values)
                    RoutingSheetRow(
                      title: textWithTranslation(option),
                      selected: option == value,
                      onTap: () => Navigator.of(context).pop(option),
                    ),
                ],
                footer: defaultValue == null
                    ? null
                    : (context) => Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: TextButton(
                          onPressed: () => Navigator.of(context).pop(defaultValue),
                          child: Text(strings.common.reset),
                        ),
                      ),
              )
            : await ref
                  .read(dialogNotifierProvider.notifier)
                  .showSettingRadio<T>(title: title, values: values, value: value, defaultValue: defaultValue, t: t);
        if (context.mounted && result is T) setValue(result);
      },
    );
  }
}
