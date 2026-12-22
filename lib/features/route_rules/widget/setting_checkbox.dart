import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/router/dialog/dialog_notifier.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_presentation.dart';
import 'package:hiddify/features/route_rules/widget/routing_presentation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:protobuf/protobuf.dart';

class SettingCheckbox extends ConsumerWidget {
  const SettingCheckbox({
    super.key,
    required this.title,
    required this.values,
    required this.selectedValues,
    required this.setValue,
    this.defaultValue,
    this.t,
  });

  final String title;
  final List<ProtobufEnum> values;
  final List<ProtobufEnum> selectedValues;
  final Function(List<ProtobufEnum> value) setValue;
  final List<ProtobufEnum>? defaultValue;
  final Map<String, String>? t;

  String textWithTranslation(List<ProtobufEnum> e, WidgetRef ref) {
    if (t == null) {
      return e.map((e) => '$e').toList().join(', ');
    } else {
      if (e.isEmpty) return t![''] ?? ref.watch(translationsProvider).requireValue.common.empty;
      return e.map((e) => t!['$e'] ?? '$e').toList().join(', ');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final aurora = BlizzardPresentation.isActive(context);
    final strings = ref.watch(translationsProvider).requireValue;
    return ListTile(
      trailing: aurora ? const Icon(Icons.chevron_right_rounded) : null,
      title: Text(title),
      subtitle: Text(textWithTranslation(selectedValues, ref)),
      onTap: () async {
        final selected = selectedValues.toSet();
        final result = aurora
            ? await showRoutingSheet<List<ProtobufEnum>>(
                context: context,
                title: title,
                rows: (context) => [
                  for (final option in values)
                    StatefulBuilder(
                      builder: (context, setState) => RoutingSheetRow(
                        title: t?['$option'] ?? '$option',
                        selected: selected.contains(option),
                        multiSelect: true,
                        onTap: () => setState(() {
                          if (!selected.remove(option)) selected.add(option);
                        }),
                      ),
                    ),
                ],
                footer: (context) => Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  children: [
                    if (defaultValue != null)
                      TextButton(
                        onPressed: () => Navigator.of(context).pop(defaultValue),
                        child: Text(strings.common.reset),
                      ),
                    FilledButton(
                      onPressed: () => Navigator.of(context).pop(selected.toList()),
                      child: Text(strings.common.done),
                    ),
                  ],
                ),
              )
            : await ref
                  .read(dialogNotifierProvider.notifier)
                  .showSettingCheckbox(
                    title: title,
                    values: values,
                    selectedValues: selectedValues,
                    defaultValue: defaultValue,
                    t: t,
                  );
        if (context.mounted && result != null) setValue(result);
      },
    );
  }
}
