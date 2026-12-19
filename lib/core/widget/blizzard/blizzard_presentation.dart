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
    final opaque = BlizzardEnvironment.opaqueOf(context);
    return base.extension<BlizzardEligibility>()!.applied
        ? BlizzardTheme.withPopupStyle(base, highContrast: opaque)
        : BlizzardTheme.from(base, highContrast: opaque);
  }

  @override
  Widget build(BuildContext context) => Theme(data: themeOf(context), child: child);
}

/// Material routes that would fade the paint of an Aurora surface present it
/// immediately. A route with a geometric transition can keep it.
abstract final class BlizzardPopupTransition {
  static AnimationStyle? styleOf(BuildContext context, {bool alreadyOpaque = false}) {
    if (MediaQuery.disableAnimationsOf(context)) return AnimationStyle.noAnimation;
    if (alreadyOpaque) return null;
    final applied = Theme.of(context).extension<BlizzardEligibility>()?.applied ?? false;
    return applied || BlizzardPresentation.isActive(context) ? AnimationStyle.noAnimation : null;
  }
}
