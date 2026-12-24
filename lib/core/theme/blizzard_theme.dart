import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:hiddify/core/theme/app_theme_mode.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:material_ui/material_ui.dart';

// The verified visual candidate is enabled by default; explicit false preserves the legacy skin.
const blizzardVisuals = bool.fromEnvironment('BLIZZARD_VISUALS', defaultValue: true);

@immutable
class BlizzardEligibility extends ThemeExtension<BlizzardEligibility> {
  const BlizzardEligibility({required this.mode, this.applied = false, this.design = LumaDesign.aurora});
  final AppThemeMode mode;
  final bool applied;
  final LumaDesign design;

  static LumaDesign designOf(BuildContext context) {
    final active = Theme.of(context).extension<BlizzardEligibility>();
    return active?.applied == true ? active!.design : LumaDesign.aurora;
  }

  bool get permitsDark => mode == AppThemeMode.dark || mode == AppThemeMode.system;

  @override
  BlizzardEligibility copyWith({AppThemeMode? mode, bool? applied}) =>
      BlizzardEligibility(design: design, mode: mode ?? this.mode, applied: applied ?? this.applied);

  @override
  BlizzardEligibility lerp(covariant BlizzardEligibility? other, double t) => other == null || t < 0.5 ? this : other;
}

/// Creates only local presentation data; never changes the global theme factory.
abstract final class BlizzardTheme {
  static TextStyle? brandStyle(ThemeData theme) => theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w400);

  static ThemeData from(
    ThemeData base, {
    bool highContrast = false,
    BlizzardPopupAppearance popup = BlizzardPopupAppearance.glass,
  }) {
    final design = base.extension<BlizzardEligibility>()?.design ?? LumaDesign.aurora;
    final spectrum = design == LumaDesign.spectrum;
    final fieldRadius = BorderRadius.circular(spectrum ? SpectrumSheet.fieldRadius : BlizzardRadii.field);
    final panel = highContrast ? design.background : design.panel;
    final control = highContrast ? design.panel : design.control;
    final selected = spectrum
        ? SpectrumSheet.selectedFill
        : design == LumaDesign.aurora
        ? BlizzardPalette.selected
        : Color.alphaBlend(design.accent.withValues(alpha: .14), panel);
    final material = BlizzardMaterials(highContrast: highContrast);
    final fieldEdge = spectrum ? BorderSide.none : BorderSide(color: material.edge);
    const textFont = 'Onest';
    const displayFont = 'Onest';
    TextStyle role(double size, double line, {FontWeight weight = FontWeight.w400, bool display = false}) => TextStyle(
      inherit: false,
      textBaseline: TextBaseline.alphabetic,
      fontFamily: display ? displayFont : textFont,
      fontFamilyFallback: base.textTheme.bodyLarge?.fontFamilyFallback,
      fontSize: size,
      fontWeight: weight,
      height: line / size,
      color: BlizzardPalette.primary,
    );
    final text = base.textTheme
        .apply(fontFamily: textFont, bodyColor: BlizzardPalette.primary, displayColor: BlizzardPalette.primary)
        .copyWith(
          headlineLarge: role(
            BlizzardTypeScale.status,
            BlizzardTypeScale.statusLine,
            weight: FontWeight.w600,
            display: true,
          ),
          headlineMedium: role(
            BlizzardTypeScale.status,
            BlizzardTypeScale.statusLine,
            weight: FontWeight.w600,
            display: true,
          ),
          headlineSmall: role(
            BlizzardTypeScale.title,
            BlizzardTypeScale.titleLine,
            weight: FontWeight.w600,
            display: true,
          ),
          titleLarge: role(
            BlizzardTypeScale.title,
            BlizzardTypeScale.titleLine,
            weight: FontWeight.w600,
            display: true,
          ),
          titleMedium: role(BlizzardTypeScale.body, BlizzardTypeScale.bodyLine, weight: FontWeight.w600),
          titleSmall: role(BlizzardTypeScale.body, BlizzardTypeScale.bodyLine, weight: FontWeight.w600),
          bodyLarge: role(BlizzardTypeScale.body, BlizzardTypeScale.bodyLine),
          bodyMedium: role(BlizzardTypeScale.body, BlizzardTypeScale.bodyLine),
          bodySmall: role(BlizzardTypeScale.subhead, BlizzardTypeScale.subheadLine),
          labelLarge: role(BlizzardTypeScale.label, BlizzardTypeScale.labelLine, weight: FontWeight.w500),
          labelMedium: role(BlizzardTypeScale.label, BlizzardTypeScale.labelLine, weight: FontWeight.w500),
          labelSmall: role(BlizzardTypeScale.label, BlizzardTypeScale.labelLine, weight: FontWeight.w500),
        );
    final scheme = base.colorScheme.copyWith(
      brightness: Brightness.dark,
      primary: design.accent,
      onPrimary: design.background,
      primaryContainer: selected,
      onPrimaryContainer: BlizzardPalette.primary,
      secondary: design.accent,
      onSecondary: design.background,
      secondaryContainer: selected,
      onSecondaryContainer: BlizzardPalette.primary,
      tertiary: BlizzardPalette.secondary,
      onTertiary: design.background,
      surface: panel,
      onSurface: BlizzardPalette.primary,
      onSurfaceVariant: BlizzardPalette.secondary,
      surfaceContainerLowest: design.background,
      surfaceContainerLow: panel,
      surfaceContainer: panel,
      surfaceContainerHigh: control,
      surfaceContainerHighest: control,
      surfaceTint: Colors.transparent,
      error: BlizzardPalette.error,
      onError: design.background,
      errorContainer: control,
      onErrorContainer: BlizzardPalette.error,
      outline: material.edge,
      outlineVariant: BlizzardPalette.separator,
      inverseSurface: BlizzardPalette.primary,
      onInverseSurface: design.background,
      inversePrimary: selected,
      shadow: BlizzardPalette.shadow,
      scrim: BlizzardPalette.scrim,
    );
    RoundedRectangleBorder shape(double radius) => RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius));
    final button = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(
        Size(BlizzardMetrics.minimumTarget, BlizzardMetrics.primaryButtonHeight),
      ),
      shape: WidgetStatePropertyAll(shape(BlizzardRadii.row)),
      textStyle: WidgetStatePropertyAll(text.titleMedium),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: BlizzardSpacing.s16, vertical: BlizzardSpacing.s12),
      ),
    );
    final primaryButton = button.copyWith(
      backgroundColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.disabled)
            ? control
            : states.contains(WidgetState.pressed)
            ? Color.lerp(design.accent, Colors.black, .14)!
            : design.accent,
      ),
      foregroundColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.disabled) ? BlizzardPalette.disabled : design.background,
      ),
    );
    final theme = base.copyWith(
      brightness: Brightness.dark,
      cupertinoOverrideTheme: CupertinoThemeData(
        brightness: Brightness.dark,
        primaryColor: design.accent,
        primaryContrastingColor: design.background,
      ),
      colorScheme: scheme,
      canvasColor: panel,
      cardColor: panel,
      primaryColor: design.accent,
      scaffoldBackgroundColor: design.background,
      textTheme: text,
      primaryTextTheme: text,
      iconTheme: base.iconTheme.copyWith(color: BlizzardPalette.primary),
      primaryIconTheme: base.primaryIconTheme.copyWith(color: BlizzardPalette.primary),
      disabledColor: BlizzardPalette.disabled,
      dividerColor: BlizzardPalette.separator,
      dividerTheme: const DividerThemeData(color: BlizzardPalette.separator, thickness: BlizzardMetrics.hairline),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: design.accent,
        selectionColor: design.accent.withValues(alpha: .24),
        selectionHandleColor: design.accent,
      ),
      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? design.accent : BlizzardPalette.muted,
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: const WidgetStatePropertyAll(BlizzardPalette.thumb),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? design.accent : BlizzardPalette.trackOff,
        ),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      sliderTheme: base.sliderTheme.copyWith(
        activeTrackColor: design.accent,
        inactiveTrackColor: BlizzardPalette.trackOff,
        thumbColor: design.accent,
        overlayColor: design.accent.withValues(alpha: .08),
      ),
      materialTapTargetSize: MaterialTapTargetSize.padded,
      extensions: [
        ...base.extensions.values.where((extension) => extension is! BlizzardEligibility),
        if (base.extension<BlizzardEligibility>() case final eligibility?) eligibility.copyWith(applied: true),
      ],
      appBarTheme: base.appBarTheme.copyWith(
        backgroundColor: Colors.transparent,
        foregroundColor: BlizzardPalette.primary,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        titleTextStyle: text.titleLarge,
      ),
      cardTheme: base.cardTheme.copyWith(
        color: panel,
        surfaceTintColor: Colors.transparent,
        shape: shape(BlizzardRadii.card),
      ),
      listTileTheme: base.listTileTheme.copyWith(
        textColor: BlizzardPalette.primary,
        iconColor: BlizzardPalette.secondary,
        tileColor: panel,
        selectedTileColor: selected,
        selectedColor: BlizzardPalette.primary,
        minVerticalPadding: BlizzardSpacing.s8,
        minTileHeight: BlizzardMetrics.rowMinHeight,
        titleTextStyle: text.bodyLarge,
        subtitleTextStyle: text.bodySmall?.copyWith(color: BlizzardPalette.secondary),
        shape: shape(BlizzardRadii.row),
      ),
      filledButtonTheme: FilledButtonThemeData(style: primaryButton),
      elevatedButtonTheme: ElevatedButtonThemeData(style: primaryButton),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: button.copyWith(
          side: const WidgetStatePropertyAll(BorderSide(color: BlizzardPalette.separator)),
          foregroundColor: const WidgetStatePropertyAll(BlizzardPalette.primary),
          backgroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.pressed) ? BlizzardPalette.controlPressed : Colors.transparent,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: button.copyWith(
          minimumSize: const WidgetStatePropertyAll(Size(BlizzardMetrics.minimumTarget, BlizzardMetrics.minimumTarget)),
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.disabled) ? BlizzardPalette.disabled : design.accent,
          ),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: button.copyWith(padding: const WidgetStatePropertyAll(EdgeInsets.zero)),
      ),
      searchBarTheme: base.searchBarTheme.copyWith(backgroundColor: WidgetStatePropertyAll(control)),
      inputDecorationTheme: base.inputDecorationTheme.copyWith(
        errorMaxLines: 5,
        filled: true,
        fillColor: spectrum ? control : panel,
        labelStyle: text.labelLarge?.copyWith(color: BlizzardPalette.secondary),
        floatingLabelStyle: text.labelLarge?.copyWith(color: design.accent),
        errorStyle: text.bodySmall?.copyWith(color: BlizzardPalette.error),
        hintStyle: text.bodyMedium?.copyWith(color: BlizzardPalette.muted),
        contentPadding: const EdgeInsets.symmetric(horizontal: BlizzardSpacing.s16, vertical: BlizzardSpacing.s12),
        constraints: const BoxConstraints(minHeight: BlizzardMetrics.fieldMinHeight),
        border: OutlineInputBorder(borderRadius: fieldRadius, borderSide: fieldEdge),
        enabledBorder: OutlineInputBorder(borderRadius: fieldRadius, borderSide: fieldEdge),
        focusedBorder: OutlineInputBorder(
          borderRadius: fieldRadius,
          borderSide: BorderSide(color: design.accent, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: fieldRadius,
          borderSide: const BorderSide(color: BlizzardPalette.error),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: fieldRadius,
          borderSide: const BorderSide(color: BlizzardPalette.error, width: 2),
        ),
      ),
      dialogTheme: base.dialogTheme.copyWith(
        backgroundColor: panel,
        surfaceTintColor: Colors.transparent,
        shape: shape(BlizzardRadii.dialog),
        insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        titleTextStyle: text.titleLarge,
        contentTextStyle: text.bodyLarge,
      ),
      bottomSheetTheme: base.bottomSheetTheme.copyWith(
        backgroundColor: panel,
        modalBackgroundColor: panel,
        surfaceTintColor: Colors.transparent,
        shape: shape(BlizzardRadii.sheet),
      ),
      navigationBarTheme: base.navigationBarTheme.copyWith(
        height: BlizzardMetrics.dockHeight,
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        indicatorColor: selected,
        labelTextStyle: WidgetStatePropertyAll(text.labelSmall),
      ),
    );
    return withPopupStyle(theme, popup: highContrast ? BlizzardPopupAppearance.highContrast : popup);
  }

  static ThemeData withPopupStyle(ThemeData base, {required BlizzardPopupAppearance popup}) {
    final highContrast = popup == BlizzardPopupAppearance.highContrast;
    final design = base.extension<BlizzardEligibility>()?.design ?? LumaDesign.aurora;
    final popupColor = highContrast || design == LumaDesign.aurora
        ? (popup == BlizzardPopupAppearance.glass ? BlizzardPopupGlass.denseTint : popup.background)
        : design.panel;
    RoundedRectangleBorder shape(double radius) => RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
      side: BorderSide(color: popup.border),
    );
    final menuShape = shape(BlizzardRadii.menu);
    return base.copyWith(
      dialogTheme: base.dialogTheme.copyWith(backgroundColor: popupColor, shape: shape(BlizzardRadii.dialog)),
      popupMenuTheme: base.popupMenuTheme.copyWith(
        color: popupColor,
        surfaceTintColor: Colors.transparent,
        shape: _InsetPopupMenuBorder(menuShape),
        menuPadding: const EdgeInsets.symmetric(vertical: 8, horizontal: _InsetPopupMenuBorder.inset),
        textStyle: base.textTheme.bodyLarge,
      ),
      menuTheme: MenuThemeData(
        style: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(popupColor),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          shape: WidgetStatePropertyAll(menuShape),
        ),
      ),
      tooltipTheme: tooltipStyle(base, highContrast: highContrast),
      snackBarTheme: snackBarStyle(base, highContrast: highContrast),
    );
  }

  static TooltipThemeData tooltipStyle(ThemeData base, {required bool highContrast}) {
    final material = BlizzardMaterials(highContrast: highContrast);
    return base.tooltipTheme.copyWith(
      decoration: BoxDecoration(
        color: material.sheet,
        borderRadius: BorderRadius.circular(BlizzardRadii.control),
        border: Border.all(color: highContrast ? material.edge : BlizzardPalette.separator),
      ),
      textStyle: base.textTheme.bodyMedium?.copyWith(color: BlizzardPalette.primary),
    );
  }

  static SnackBarThemeData snackBarStyle(ThemeData base, {required bool highContrast}) => base.snackBarTheme.copyWith(
    behavior: SnackBarBehavior.floating,
    backgroundColor: highContrast ? BlizzardPalette.background : BlizzardPopupGlass.denseTint,
    actionTextColor: base.colorScheme.primary,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(BlizzardRadii.menu),
      side: BorderSide(color: highContrast ? BlizzardPalette.secondary : BlizzardPalette.separator),
    ),
  );

  /// Flutter resolves monospace to the platform system fixed-width font.
  /// On iOS this requests the system fallback rather than bundling SF Mono.
  static TextStyle codeStyle(ThemeData theme) => TextStyle(
    fontFamily: 'monospace',
    fontSize: BlizzardTypeScale.label,
    height: BlizzardTypeScale.labelLine / BlizzardTypeScale.label,
    color: theme.colorScheme.onSurface,
  );
}

// PopupMenuButton's route reserves 8 points. Inset the painted card and its
// items by 4 more without replacing the route's focus, scrolling or result.
class _InsetPopupMenuBorder extends ShapeBorder {
  const _InsetPopupMenuBorder(this.border);

  static const inset = 12.0;
  static const _horizontalInset = EdgeInsets.symmetric(horizontal: inset);
  final ShapeBorder border;

  @override
  EdgeInsetsGeometry get dimensions => border.dimensions;

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      border.getOuterPath(_horizontalInset.deflateRect(rect), textDirection: textDirection);

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      border.getInnerPath(_horizontalInset.deflateRect(rect), textDirection: textDirection);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) =>
      border.paint(canvas, _horizontalInset.deflateRect(rect), textDirection: textDirection);

  @override
  ShapeBorder scale(double t) => _InsetPopupMenuBorder(border.scale(t));

  @override
  bool operator ==(Object other) => other is _InsetPopupMenuBorder && other.border == border;

  @override
  int get hashCode => border.hashCode;
}
