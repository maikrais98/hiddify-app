import 'package:hiddify/core/theme/blizzard_theme.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_environment.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_glass.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_presentation.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_surface.dart';
import 'package:material_ui/material_ui.dart';

/// Uses the platform's sheet route, with one surface and one keyboard inset in Aurora.
Future<T?> showBlizzardSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool useRootNavigator = false,
  bool isScrollControlled = false,
  bool useSafeArea = false,
  bool showDragHandle = false,
  BoxConstraints? constraints,
  ShapeBorder? fallbackShape,
}) {
  final active =
      (Theme.of(context).extension<BlizzardEligibility>()?.applied ?? false) || BlizzardPresentation.isActive(context);
  final theme = BlizzardPresentation.themeOf(context);
  final spectrum = active && theme.extension<BlizzardEligibility>()?.design == LumaDesign.spectrum;
  return showModalBottomSheet<T>(
    context: context,
    useRootNavigator: useRootNavigator,
    isScrollControlled: isScrollControlled,
    useSafeArea: active || useSafeArea,
    showDragHandle: !active && showDragHandle,
    constraints: constraints,
    sheetAnimationStyle: BlizzardEnvironment.reduceMotionOf(context) ? AnimationStyle.noAnimation : null,
    backgroundColor: active
        ? Colors.transparent
        : fallbackShape == null
        ? null
        : Theme.of(context).canvasColor,
    elevation: active ? 0 : null,
    shape: active ? const RoundedRectangleBorder() : fallbackShape,
    clipBehavior: active
        ? Clip.none
        : fallbackShape == null
        ? null
        : Clip.antiAlias,
    builder: (context) {
      final child = BlizzardSheetScope(child: Builder(builder: builder));
      final keyboard = MediaQuery.viewInsetsOf(context).bottom;
      if (!active && fallbackShape == null) return child;
      final content = Padding(
        padding: EdgeInsets.only(bottom: keyboard),
        child: MediaQuery.removeViewInsets(
          context: context,
          removeBottom: true,
          child: active ? SafeArea(top: false, child: child) : child,
        ),
      );
      if (!active) return content;
      return Theme(
        data: theme,
        child: BlizzardSurface(
          radius: BlizzardRadii.sheet,
          kind: BlizzardSurfaceKind.sheet,
          child: Material(
            type: MaterialType.transparency,
            child: showDragHandle || spectrum
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        margin: const EdgeInsets.symmetric(vertical: 10),
                        width: 36,
                        height: 4,
                        decoration: BoxDecoration(
                          color: spectrum ? SpectrumSheet.grabber : BlizzardPalette.muted,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      Flexible(child: content),
                    ],
                  )
                : content,
          ),
        ),
      );
    },
  );
}
