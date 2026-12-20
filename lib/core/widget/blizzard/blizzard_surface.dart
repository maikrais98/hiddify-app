import 'package:hiddify/core/theme/blizzard_theme.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_environment.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_popup.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_scene_glass.dart';
import 'package:material_ui/material_ui.dart';

enum BlizzardSurfaceKind {
  /// List/settings cards: neutral, translucent, over the dimmed scene.
  plate,

  /// Modal sheets: neutral and opaque, they float over any screen.
  sheet,

  /// Home cards share one stable background with the connection status.
  onScene,

  /// The Home connection status over the undimmed Aurora.
  status,
}

/// Pure surface styling around existing content and existing interactions.
class BlizzardSurface extends StatelessWidget {
  const BlizzardSurface({
    super.key,
    required this.child,
    this.radius = BlizzardRadii.card,
    this.padding = EdgeInsets.zero,
    this.kind = BlizzardSurfaceKind.plate,
  });
  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;
  final BlizzardSurfaceKind kind;

  @override
  Widget build(BuildContext context) {
    final active = Theme.of(context).extension<BlizzardEligibility>()?.applied ?? false;
    final design = BlizzardEligibility.designOf(context);
    final content = Padding(padding: padding, child: child);
    final highContrast = BlizzardEnvironment.highContrastOf(context);
    final reducedTransparency = BlizzardEnvironment.reduceTransparencyOf(context);
    final materials = BlizzardMaterials(highContrast: highContrast);
    if (active && kind == BlizzardSurfaceKind.sheet) {
      return BlizzardPopupMaterial(radius: radius, role: BlizzardPopupRole.sheet, child: content);
    }
    if (active) {
      final onGlass = kind == BlizzardSurfaceKind.plate && BlizzardGlassPopupScope.of(context);
      return ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: switch (kind) {
              BlizzardSurfaceKind.sheet => materials.sheet,
              BlizzardSurfaceKind.status ||
              BlizzardSurfaceKind.onScene => highContrast ? design.background : design.panel,
              BlizzardSurfaceKind.plate =>
                design != LumaDesign.aurora || reducedTransparency
                    ? highContrast
                          ? design.background
                          : design.panel
                    : onGlass && !highContrast
                    ? BlizzardPopupGlass.plateTint
                    : materials.plate,
            },
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: materials.highContrast ? materials.edge : BlizzardPalette.separator),
          ),
          child: content,
        ),
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: materials.content,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: materials.edge),
      ),
      child: content,
    );
  }
}
