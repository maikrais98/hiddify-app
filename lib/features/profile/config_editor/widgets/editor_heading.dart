import 'package:gap/gap.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:material_ui/material_ui.dart';

class EditorHeading extends StatelessWidget {
  const EditorHeading(this.title, {super.key, this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: BlizzardSpacing.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(title, style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w700)),
          ),
          if (subtitle != null) ...[
            const Gap(BlizzardSpacing.s4),
            Text(subtitle!, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ],
        ],
      ),
    );
  }
}
