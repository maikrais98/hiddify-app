import 'package:hiddify/core/theme/blizzard_theme.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_scene_glass.dart';
import 'package:material_ui/material_ui.dart';

enum BlizzardPopupRole { sheet, menu }

/// Paints one opaque material for the entire popup.
class BlizzardPopupMaterial extends StatelessWidget {
  const BlizzardPopupMaterial({super.key, required this.child, required this.radius, required this.role});

  final Widget child;
  final double radius;
  final BlizzardPopupRole role;

  @override
  Widget build(BuildContext context) => BlizzardSceneGlass(
    radius: radius,
    flushBottom: role == BlizzardPopupRole.sheet,
    tint: switch (role) {
      BlizzardPopupRole.sheet => BlizzardPopupGlass.sheetTint,
      BlizzardPopupRole.menu => BlizzardPopupGlass.menuTint,
    },
    child: Material(type: MaterialType.transparency, child: child),
  );
}

/// A Material alert whose surface follows the selected Aurora popup style.
class BlizzardAlertDialog extends StatelessWidget {
  const BlizzardAlertDialog({
    super.key,
    this.icon,
    this.title,
    this.content,
    this.actions,
    this.titlePadding,
    this.contentPadding,
    this.insetPadding,
    this.actionsPadding,
    this.actionsOverflowButtonSpacing,
    this.constraints,
    this.scrollable = false,
    this.accentLast = true,
  });

  final Widget? icon;
  final Widget? title;
  final Widget? content;
  final List<Widget>? actions;
  final EdgeInsetsGeometry? titlePadding;
  final EdgeInsetsGeometry? contentPadding;
  final EdgeInsets? insetPadding;
  final EdgeInsetsGeometry? actionsPadding;
  final double? actionsOverflowButtonSpacing;
  final BoxConstraints? constraints;
  final bool scrollable;
  final bool accentLast;

  @override
  Widget build(BuildContext context) {
    final applied = Theme.of(context).extension<BlizzardEligibility>()?.applied ?? false;
    final buttonStyle = TextButtonTheme.of(context).style ?? const ButtonStyle();
    final secondary = buttonStyle.copyWith(
      foregroundColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.disabled)
            ? buttonStyle.foregroundColor?.resolve(states)
            : BlizzardPalette.secondary,
      ),
    );

    final width = MediaQuery.sizeOf(context).width;
    final compact = applied && width < 600;
    // Keep the native alert focus and scrolling model. On iPhone let the
    // surface use the available width, even for a one-line title.
    final margins = compact ? const EdgeInsets.symmetric(horizontal: 12, vertical: 10) : insetPadding;
    return _BlizzardAlertLayout(
      applied: applied,
      icon: icon,
      title: title,
      content: applied && content != null
          ? ListTileTheme.merge(tileColor: Colors.transparent, selectedTileColor: Colors.transparent, child: content!)
          : content,
      actions: applied && actions != null
          ? [
              for (var i = 0; i < actions!.length; i++)
                if (accentLast && i == actions!.length - 1)
                  actions![i]
                else
                  TextButtonTheme(
                    data: TextButtonThemeData(style: secondary),
                    child: actions![i],
                  ),
            ]
          : actions,
      titlePadding: titlePadding ?? (compact ? const EdgeInsets.fromLTRB(20, 22, 20, 0) : null),
      contentPadding: contentPadding ?? (compact ? const EdgeInsets.fromLTRB(20, 14, 20, 20) : null),
      insetPadding: margins,
      actionsPadding: actionsPadding ?? (compact ? const EdgeInsets.fromLTRB(12, 0, 12, 12) : null),
      actionsOverflowButtonSpacing: actionsOverflowButtonSpacing,
      constraints: compact
          ? BoxConstraints.tightFor(width: (width - margins!.horizontal).clamp(0.0, 560.0))
          : constraints,
      scrollable: scrollable,
    );
  }
}

class _BlizzardAlertLayout extends AlertDialog {
  const _BlizzardAlertLayout({
    required this.applied,
    super.icon,
    super.title,
    super.content,
    super.actions,
    super.titlePadding,
    super.contentPadding,
    super.insetPadding,
    super.actionsPadding,
    super.actionsOverflowButtonSpacing,
    super.constraints,
    super.scrollable,
  });

  final bool applied;

  @override
  Widget build(BuildContext context) {
    final dialog = super.build(context);
    if (!applied) return dialog;

    // AlertDialog builds a Dialog in the pinned Flutter SDK. Reuse its laid-out
    // child (including alert semantics, focus, and scrolling) inside the surface.
    if (dialog is! Dialog) return dialog;
    final material = dialog;
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      shadowColor: material.shadowColor,
      surfaceTintColor: Colors.transparent,
      insetPadding: material.insetPadding,
      clipBehavior: material.clipBehavior,
      shape: material.shape,
      alignment: MediaQuery.sizeOf(context).width < 600 ? Alignment.bottomCenter : material.alignment,
      constraints: material.constraints,
      semanticsRole: material.semanticsRole,
      child: BlizzardSceneGlass(
        radius: BlizzardRadii.dialog,
        tint: BlizzardPopupGlass.dialogTint,
        child: Material(type: MaterialType.transparency, child: material.child),
      ),
    );
  }
}

/// For dialogs with their own scrollable layout, such as QR sharing.
class BlizzardDialog extends StatelessWidget {
  const BlizzardDialog({super.key, this.insetPadding, this.clipBehavior, this.shape, required this.child});

  final EdgeInsets? insetPadding;
  final Clip? clipBehavior;
  final ShapeBorder? shape;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final active = Theme.of(context).extension<BlizzardEligibility>()?.applied ?? false;
    return Dialog(
      insetPadding: active ? const EdgeInsets.symmetric(horizontal: 12, vertical: 10) : insetPadding,
      clipBehavior: active ? Clip.none : clipBehavior,
      shape: active ? null : shape,
      elevation: active ? 0 : null,
      backgroundColor: active ? Colors.transparent : null,
      surfaceTintColor: active ? Colors.transparent : null,
      child: active
          ? BlizzardSceneGlass(radius: BlizzardRadii.dialog, tint: BlizzardPopupGlass.dialogTint, child: child)
          : child,
    );
  }
}
