import 'package:hiddify/core/theme/blizzard_theme.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_glass.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_presentation.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_tooltip.dart';
import 'package:material_ui/material_ui.dart';

bool _active(BuildContext context) =>
    BlizzardPresentation.isActive(context) || (Theme.of(context).extension<BlizzardEligibility>()?.applied ?? false);

Widget? blizzardToolbarLeading(BuildContext context, {bool glass = true}) {
  final route = ModalRoute.of(context);
  final dismissible = glass ? route?.canPop : route?.impliesAppBarDismissal;
  if (!_active(context) || dismissible != true) return null;
  final button = route is PageRoute && route.fullscreenDialog
      ? const BlizzardTooltip.button(child: CloseButton())
      : const BlizzardTooltip.button(child: BackButton());
  if (!glass) return button;
  return Center(
    child: BlizzardGlass(
      active: true,
      radius: BlizzardRadii.sheet,
      child: SizedBox.square(dimension: 48, child: button),
    ),
  );
}

List<Widget> blizzardToolbarActions(BuildContext context, List<Widget> actions) {
  if (!_active(context) || actions.isEmpty) return actions;
  return [
    Center(
      child: BlizzardGlass(
        active: true,
        radius: BlizzardRadii.sheet,
        child: Row(mainAxisSize: MainAxisSize.min, children: actions),
      ),
    ),
  ];
}

/// Independent circular targets for the compact Home and server toolbars.
List<Widget> blizzardToolbarCircles(List<Widget> actions) => [
  for (final (index, action) in actions.indexed) ...[
    if (index > 0) const SizedBox(width: BlizzardSpacing.s8),
    Center(
      child: BlizzardGlass(
        active: true,
        radius: BlizzardRadii.sheet,
        child: SizedBox.square(dimension: BlizzardMetrics.toolbarButton, child: action),
      ),
    ),
  ],
];

/// Shared target for dismissing compact sheets.
class BlizzardSheetCloseButton extends StatelessWidget {
  const BlizzardSheetCloseButton({super.key});

  @override
  Widget build(BuildContext context) => BlizzardEligibility.designOf(context) == LumaDesign.spectrum
      ? const SpectrumSheetControl(child: CloseButton())
      : const BlizzardGlass(
          active: true,
          radius: BlizzardRadii.sheet,
          child: SizedBox.square(dimension: BlizzardMetrics.toolbarButton, child: CloseButton()),
        );
}

class SpectrumSheetControl extends StatelessWidget {
  const SpectrumSheetControl({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Material(
    color: LumaDesign.spectrum.control,
    shape: const CircleBorder(side: BorderSide(color: Color(0x18FFFFFF))),
    clipBehavior: Clip.antiAlias,
    child: SizedBox.square(dimension: SpectrumSheet.closeDiameter, child: child),
  );
}
