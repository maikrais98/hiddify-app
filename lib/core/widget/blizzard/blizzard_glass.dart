import 'dart:io' show Platform;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:hiddify/core/theme/blizzard_theme.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_environment.dart';
import 'package:material_ui/material_ui.dart';

/// Modal sheets are composited by Flutter above the Home screen's native views
/// (connection control, tab bar). A further UiKitView inside the sheet makes the
/// engine split the sheet into per-platform-view overlay layers, and on device
/// everything the sheet draws after that view (cards, segmented control, panels)
/// was cut off at ~60pt from the left edge. Sheets therefore declare that no
/// platform view may be created beneath them; [BlizzardGlass] then draws its
/// Flutter-only glass instead of the UIKit material.
class BlizzardSheetScope extends InheritedWidget {
  const BlizzardSheetScope({super.key, required super.child});

  /// Also false in any route that does not cover the screen (dialogs, menus, sheets opened
  /// elsewhere): the same compositing applies to every popup above Home.
  static bool platformViewsAllowed(BuildContext context) =>
      context.getInheritedWidgetOfExactType<BlizzardSheetScope>() == null && (ModalRoute.opaqueOf(context) ?? true);

  @override
  bool updateShouldNotify(BlizzardSheetScope oldWidget) => false;
}

/// Uses Apple's material on iOS and the existing optical treatment elsewhere.
/// The material owns no gestures or clock; the child remains the action.
class BlizzardGlass extends StatelessWidget {
  const BlizzardGlass({
    super.key,
    required this.child,
    required this.active,
    required this.radius,
    this.lens = false,
    this.contentSurface = false,
  });
  final Widget child;
  final bool active;
  final double radius;
  final bool lens;
  final bool contentSurface;

  @override
  Widget build(BuildContext context) {
    final opaque = BlizzardEnvironment.opaqueOf(context);
    final design = BlizzardEligibility.designOf(context);
    if (active && design != LumaDesign.aurora && (opaque || contentSurface)) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: ColoredBox(color: opaque ? design.control : design.panel, child: child),
      );
    }
    if (active && contentSurface) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: ColoredBox(
          color: BlizzardMaterials(highContrast: opaque).content,
          child: child,
        ),
      );
    }
    final onPopup = !BlizzardSheetScope.platformViewsAllowed(context);
    // A preview can use iOS layout on a non-iOS host without UIKit.
    final native = !kIsWeb && Platform.isIOS && !onPopup;
    final nativeGlass = native && active && !opaque;
    final content = Stack(
      fit: StackFit.passthrough,
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: ExcludeSemantics(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  if (!active) return const SizedBox.shrink();
                  if (opaque) return const ColoredBox(color: BlizzardPalette.elevated);
                  if (native) {
                    return UiKitView(
                      key: ValueKey((radius, lens, contentSurface)),
                      viewType: 'app.blizzard/native-liquid-glass',
                      creationParams: {'radius': radius, 'lens': lens, if (contentSurface) 'contentSurface': true},
                      creationParamsCodec: const StandardMessageCodec(),
                    );
                  }
                  final optics = DecoratedBox(
                    decoration: BoxDecoration(
                      color: contentSurface
                          ? BlizzardPalette.contentGlass
                          : lens
                          ? BlizzardPalette.connectionGlass
                          : BlizzardPalette.glass,
                      gradient: lens || contentSurface
                          ? null
                          : const LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [BlizzardPalette.glassHighlight, Colors.transparent, BlizzardPalette.glassShade],
                              stops: [0, 0.38, 1],
                            ),
                    ),
                    child: lens
                        ? const DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [
                                  BlizzardPalette.connectionHighlight,
                                  Colors.transparent,
                                  BlizzardPalette.glassShade,
                                ],
                                stops: [0, 0.5, 1],
                              ),
                            ),
                          )
                        : null,
                  );
                  if (onPopup) return optics;
                  final size = constraints.biggest;
                  final transform = Matrix4.identity()
                    ..translateByDouble(size.width / 2, size.height / 2, 0, 1)
                    ..scaleByDouble(BlizzardGlassMetrics.lensScale, BlizzardGlassMetrics.lensScale, 1, 1)
                    ..translateByDouble(-size.width / 2, -size.height / 2, 0, 1);
                  final blur = ui.ImageFilter.blur(
                    sigmaX: lens ? BlizzardGlassMetrics.connectionBlur : BlizzardGlassMetrics.blur,
                    sigmaY: lens ? BlizzardGlassMetrics.connectionBlur : BlizzardGlassMetrics.blur,
                  );
                  return BackdropFilter(
                    filter: lens
                        ? ui.ImageFilter.compose(outer: ui.ImageFilter.matrix(transform.storage), inner: blur)
                        : blur,
                    child: optics,
                  );
                },
              ),
            ),
          ),
        ),
        if (nativeGlass) ClipRRect(borderRadius: BorderRadius.circular(radius), child: child) else child,
        if (active && (!native || opaque))
          Positioned.fill(
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _GlassEdgePainter(radius, opaque, soft: lens, nativeDock: native && !lens),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
    // UIKit owns its rounded material. A Flutter mask above it breaks backdrop sampling.
    return nativeGlass ? content : ClipRRect(borderRadius: BorderRadius.circular(radius), child: content);
  }
}

class _GlassEdgePainter extends CustomPainter {
  const _GlassEdgePainter(this.radius, this.opaque, {required this.soft, this.nativeDock = false});
  final double radius;
  final bool opaque;
  final bool soft;
  final bool nativeDock;

  @override
  void paint(Canvas canvas, Size size) {
    final shape = RRect.fromRectAndRadius(
      (Offset.zero & size).deflate(BlizzardGlassMetrics.edgeInset),
      Radius.circular(radius),
    );
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = BlizzardGlassMetrics.edgeWidth;
    if (opaque) {
      paint.color = BlizzardPalette.secondary;
      canvas.drawRRect(shape, paint);
      return;
    }
    if (nativeDock) {
      paint.shader = ui.Gradient.linear(Offset(size.width / 2, 0), Offset(size.width / 2, size.height), [
        BlizzardPalette.nativeEdgeStart,
        BlizzardPalette.nativeEdgeEnd,
      ]);
      canvas.drawRRect(shape, paint);
      paint.shader!.dispose();
      return;
    }
    if (soft) {
      paint
        ..strokeWidth = BlizzardGlassMetrics.lensEdgeWidth
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(size.width, size.height),
          [
            BlizzardPalette.lensEdgeStart,
            BlizzardPalette.lensEdgeMiddle,
            BlizzardPalette.lensEdgeClear,
            BlizzardPalette.lensEdgeEnd,
          ],
          [0, 0.3, 0.65, 1],
        );
      canvas.drawRRect(shape, paint);
      paint.shader!.dispose();
      return;
    }
    paint.shader = ui.Gradient.linear(
      Offset.zero,
      Offset(size.width, size.height),
      [
        BlizzardPalette.glassEdge,
        BlizzardPalette.separator,
        BlizzardPalette.controlEdgeAccent,
        BlizzardPalette.controlEdgeFade,
      ],
      [0, 0.3, 0.63, 1],
    );
    canvas.drawRRect(shape, paint);
    paint.shader!.dispose();
    paint
      ..strokeWidth = BlizzardGlassMetrics.innerEdgeWidth
      ..shader = ui.Gradient.linear(
        Offset(size.width, 0),
        Offset(0, size.height),
        [BlizzardPalette.innerEdgeStart, BlizzardPalette.innerEdgeClear, BlizzardPalette.innerEdgeAccent],
        [0, 0.48, 1],
      );
    canvas.drawRRect(shape.deflate(BlizzardGlassMetrics.innerEdgeInset), paint);
    paint.shader!.dispose();
  }

  @override
  bool shouldRepaint(covariant _GlassEdgePainter oldDelegate) =>
      oldDelegate.radius != radius ||
      oldDelegate.opaque != opaque ||
      oldDelegate.soft != soft ||
      oldDelegate.nativeDock != nativeDock;
}
