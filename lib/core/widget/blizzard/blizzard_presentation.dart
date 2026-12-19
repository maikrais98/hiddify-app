import 'package:flutter/foundation.dart';
import 'package:hiddify/core/router/go_router/helper/active_breakpoint_notifier.dart';
import 'package:hiddify/core/theme/blizzard_theme.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_environment.dart';
import 'package:material_ui/material_ui.dart';

/// Applies Aurora's presentation to the dark mobile iOS theme.
class BlizzardPresentation extends StatelessWidget {
  const BlizzardPresentation({super.key, required this.child});

  final Widget child;

  static bool isActive(BuildContext context) {
    final eligibility = Theme.of(context).extension<BlizzardEligibility>();
    return blizzardVisuals &&
        !kIsWeb &&
        defaultTargetPlatform == TargetPlatform.iOS &&
        Breakpoint(context).isMobile() &&
        (eligibility?.permitsDark ?? false);
  }

  static ThemeData themeOf(BuildContext context) {
    final base = Theme.of(context);
    if (!isActive(context)) return base;
    final popup = BlizzardEnvironment.popupAppearanceOf(context);
    return base.extension<BlizzardEligibility>()!.applied
        ? BlizzardTheme.withPopupStyle(base, popup: popup)
        : BlizzardTheme.from(base, highContrast: BlizzardEnvironment.highContrastOf(context), popup: popup);
  }

  @override
  Widget build(BuildContext context) => Theme(data: themeOf(context), child: child);
}

/// Material routes that would fade the paint of an Aurora surface present it
/// immediately. A route with a geometric transition can keep it.
abstract final class BlizzardPopupTransition {
  static AnimationStyle? styleOf(BuildContext context, {bool alreadyOpaque = false}) {
    if (BlizzardEnvironment.reduceMotionOf(context)) return AnimationStyle.noAnimation;
    if (alreadyOpaque) return null;
    final applied = Theme.of(context).extension<BlizzardEligibility>()?.applied ?? false;
    return applied || BlizzardPresentation.isActive(context) ? AnimationStyle.noAnimation : null;
  }
}

/// Pushes the Material dialog route with Aurora's geometric transition.
Future<T?> showBlizzardDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  bool useRootNavigator = true,
}) {
  final navigator = Navigator.of(context, rootNavigator: useRootNavigator);
  return navigator.push(
    blizzardDialogRoute<T>(
      context: context,
      builder: builder,
      barrierDismissible: barrierDismissible,
      themes: InheritedTheme.capture(from: context, to: navigator.context),
    ),
  );
}

DialogRoute<T> blizzardDialogRoute<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  CapturedThemes? themes,
}) {
  final reduceMotion = BlizzardEnvironment.reduceMotionOf(context);
  final active =
      (Theme.of(context).extension<BlizzardEligibility>()?.applied ?? false) || BlizzardPresentation.isActive(context);
  if (active && !reduceMotion) {
    return _AuroraDialogRoute<T>(
      context: context,
      builder: builder,
      barrierDismissible: barrierDismissible,
      themes: themes,
    );
  }
  return DialogRoute<T>(
    context: context,
    builder: builder,
    barrierDismissible: barrierDismissible,
    animationStyle: reduceMotion ? AnimationStyle.noAnimation : null,
    themes: themes,
  );
}

class _AuroraDialogRoute<T> extends DialogRoute<T> {
  _AuroraDialogRoute({required super.context, required super.builder, super.barrierDismissible, super.themes})
    : super(animationStyle: const AnimationStyle(duration: Duration(milliseconds: 200)));

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 160);

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => ScaleTransition(
    scale: animation.drive(CurveTween(curve: Curves.easeOutCubic)).drive(Tween(begin: .96, end: 1.0)),
    child: child,
  );
}
