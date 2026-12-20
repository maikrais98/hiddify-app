import 'package:hiddify/core/theme/blizzard_theme.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// The illustration is decorative. The content sizes the card, including
/// when Dynamic Type needs the entire width.
class DesignBanner extends StatelessWidget {
  const DesignBanner({super.key, required this.caption, required this.title, this.onTap});
  final String caption;
  final String title;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final design = BlizzardEligibility.designOf(context);
    final large = MediaQuery.textScalerOf(context).scale(16) > 20;
    return Material(
      color: theme.colorScheme.surface,
      clipBehavior: Clip.antiAlias,
      borderRadius: BorderRadius.circular(BlizzardRadii.card),
      child: InkWell(
        onTap: onTap,
        child: Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: FractionallySizedBox(
                    widthFactor: .65,
                    heightFactor: 1,
                    child: ShaderMask(
                      blendMode: BlendMode.dstIn,
                      shaderCallback: (rect) => LinearGradient(
                        begin: AlignmentDirectional.centerStart,
                        end: AlignmentDirectional.centerEnd,
                        colors: [
                          Colors.transparent,
                          Colors.white.withValues(alpha: large ? .2 : 1),
                        ],
                        stops: const [.31, .92],
                      ).createShader(rect, textDirection: Directionality.of(context)),
                      child: Image.asset(design.art, fit: BoxFit.cover, cacheWidth: 720, excludeFromSemantics: true),
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(18),
              child: Row(
                children: [
                  Expanded(
                    flex: large ? 1 : 3,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(caption, style: theme.textTheme.bodySmall?.copyWith(color: design.accent)),
                        const SizedBox(height: 4),
                        Text(title, maxLines: 3, overflow: TextOverflow.ellipsis, style: theme.textTheme.headlineSmall),
                      ],
                    ),
                  ),
                  if (!large) const Spacer(flex: 2),
                  if (onTap != null)
                    CircleAvatar(
                      radius: 18,
                      backgroundColor: design.background,
                      child: Icon(Icons.chevron_right_rounded, color: design.accent),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
