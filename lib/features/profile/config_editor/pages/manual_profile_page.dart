import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/notification/in_app_notification_controller.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_page.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_presentation.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_toolbar.dart';
import 'package:hiddify/features/profile/config_editor/model/config_document.dart';
import 'package:hiddify/features/profile/config_editor/widgets/config_editor.dart';
import 'package:hiddify/features/profile/config_editor/widgets/editor_heading.dart';
import 'package:hiddify/features/profile/notifier/profile_notifier.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// A new local profile made of proxies the user adds one by one in the config editor.
class ManualProfilePage extends HookConsumerWidget {
  const ManualProfilePage({super.key});

  static const _empty = '{"outbounds": [], "endpoints": []}';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final s = t.pages.configEditor;
    final name = useTextEditingController();
    final content = useRef(_empty);
    final aurora = BlizzardPresentation.isActive(context);
    final adding = ref.watch(addProfileNotifierProvider).isLoading;
    ref.listen(addProfileNotifierProvider, (previous, next) {
      if (previous?.isLoading != true) return;
      if (next case AsyncData(value: final _?) when context.mounted) Navigator.of(context).pop();
    });

    Future<void> save() async {
      final doc = ConfigDocument.tryParse(content.value);
      if (doc == null || doc.count == 0) {
        ref.read(inAppNotificationControllerProvider).showErrorToast(s.manual.empty);
        return;
      }
      final title = name.text.trim().isNotEmpty ? name.text.trim() : (doc.tags.firstOrNull ?? s.manual.title);
      await ref.read(addProfileNotifierProvider.notifier).addConfig(content.value, name: title);
    }

    return BlizzardPage(
      appBar: AppBar(
        leading: blizzardToolbarLeading(context),
        centerTitle: false,
        titleSpacing: 8,
        title: aurora ? null : Text(s.manual.title, maxLines: 2, overflow: TextOverflow.ellipsis),
        actions: [
          if (aurora && MediaQuery.textScalerOf(context).scale(17) >= 25)
            ...blizzardToolbarActions(context, [
              IconButton(
                tooltip: t.common.save,
                onPressed: adding ? null : save,
                icon: adding
                    ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.check_rounded),
              ),
            ])
          else
            FilledButton(
              onPressed: adding ? null : save,
              child: adding
                  ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : Text(t.common.save),
            ),
          const SizedBox(width: 12),
        ],
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (aurora)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    BlizzardMetrics.screenMargin,
                    BlizzardSpacing.s12,
                    BlizzardMetrics.screenMargin,
                    0,
                  ),
                  child: EditorHeading(s.manual.title),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                child: TextField(
                  controller: name,
                  textInputAction: TextInputAction.done,
                  decoration: InputDecoration(
                    labelText: t.common.name,
                    hintText: s.manual.nameHint,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
              Expanded(
                child: ConfigEditor(json: _empty, onChanged: (json) => content.value = json),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
