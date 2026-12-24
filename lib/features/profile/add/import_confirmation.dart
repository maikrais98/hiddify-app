import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/theme/blizzard_theme.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_toolbar.dart';
import 'package:hiddify/features/simple/simple_label.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Only host names or file names belong here, never the link or its credentials.
class ImportConfirmation extends ConsumerWidget {
  const ImportConfirmation({required this.sources, required this.files, super.key});
  final List<String> sources;
  final bool files;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final copy = t.pages.profiles.addFrom;
    final theme = Theme.of(context);
    final accent = theme.colorScheme.primary;
    final spectrum = BlizzardEligibility.designOf(context) == LumaDesign.spectrum;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Semantics(
                            header: true,
                            child: SimpleLabel(
                              files ? copy.openFiles : copy.openLink,
                              style: theme.textTheme.titleLarge,
                            ),
                          ),
                        ),
                        if (spectrum) const BlizzardSheetCloseButton(),
                      ],
                    ),
                    const SizedBox(height: 18),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: spectrum
                            ? LumaDesign.spectrum.control
                            : theme.colorScheme.onSurface.withValues(alpha: .065),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Column(
                        children: [
                          for (final source in sources)
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                              child: Row(
                                children: [
                                  Icon(files ? Icons.insert_drive_file_outlined : Icons.link_rounded, color: accent),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      source.replaceAll(RegExp(r'[\u0000-\u001f\u202a-\u202e\u2066-\u2069]'), ' '),
                                      textDirection: TextDirection.ltr,
                                      style: theme.textTheme.titleMedium,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    SimpleLabel(
                      copy.trustSource,
                      style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(0, 52), shape: const StadiumBorder()),
              onPressed: () => Navigator.pop(context, true),
              child: Text(t.common.add),
            ),
            const SizedBox(height: 4),
            TextButton(
              style: spectrum ? TextButton.styleFrom(foregroundColor: SpectrumSheet.secondary) : null,
              onPressed: () => Navigator.pop(context, false),
              child: Text(t.common.cancel),
            ),
          ],
        ),
      ),
    );
  }
}
