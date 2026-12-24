import 'dart:ui' as ui;

import 'package:hiddify/core/theme/blizzard_theme.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_environment.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_scene.dart';
import 'package:material_ui/material_ui.dart';

/// Registers the full scene viewport above the navigator and its popup routes.
class BlizzardSceneViewport extends StatefulWidget {
  const BlizzardSceneViewport({super.key, required this.child});

  final Widget child;

  @override
  State<BlizzardSceneViewport> createState() => _BlizzardSceneViewportState();
}

class _BlizzardSceneViewportState extends State<BlizzardSceneViewport> {
  final _link = LayerLink();

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => _SceneViewport(
      size: constraints.biggest,
      link: _link,
      child: CompositedTransformTarget(link: _link, child: widget.child),
    ),
  );
}

class _SceneViewport extends InheritedWidget {
  const _SceneViewport({required this.size, required this.link, required super.child});

  final Size size;
  final LayerLink link;

  @override
  bool updateShouldNotify(_SceneViewport oldWidget) => size != oldWidget.size || link != oldWidget.link;
}

/// An opaque popup backed by a fixed sample of Aurora. The follower keeps the
/// sample registered to the viewport while a sheet slides or a menu moves.
class BlizzardSceneGlass extends StatelessWidget {
  const BlizzardSceneGlass({
    super.key,
    required this.radius,
    required this.tint,
    required this.child,
    this.flushBottom = false,
  });

  final double radius;
  final Color tint;
  final bool flushBottom;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final design = BlizzardEligibility.designOf(context);
    if (design == LumaDesign.spectrum) {
      final radius = flushBottom
          ? const BorderRadius.vertical(top: Radius.circular(SpectrumSheet.radius))
          : BorderRadius.circular(this.radius);
      final blur = !BlizzardEnvironment.opaqueOf(context);
      final surface = CustomPaint(
        foregroundPainter: _PopupEdgePainter(radius),
        child: ColoredBox(
          color: blur ? SpectrumSheet.tint : SpectrumSheet.solid,
          child: BlizzardGlassPopupScope(active: blur, child: child),
        ),
      );
      return ClipRRect(
        borderRadius: radius,
        child: blur
            ? BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: SpectrumSheet.blur, sigmaY: SpectrumSheet.blur),
                child: surface,
              )
            : surface,
      );
    }
    final appearance = BlizzardEnvironment.popupAppearanceOf(context);
    final glass = appearance == BlizzardPopupAppearance.glass;
    final viewport = glass ? context.dependOnInheritedWidgetOfExactType<_SceneViewport>() : null;
    final radius = BorderRadius.circular(this.radius);

    return ClipRRect(
      borderRadius: radius,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: design == LumaDesign.aurora ? appearance.background : design.background,
          borderRadius: radius,
          border: glass ? null : Border.all(color: appearance.border),
        ),
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            if (glass)
              Positioned.fill(
                child: IgnorePointer(
                  child: ExcludeSemantics(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (viewport != null)
                          CompositedTransformFollower(
                            link: viewport.link,
                            showWhenUnlinked: false,
                            child: OverflowBox(
                              alignment: Alignment.topLeft,
                              minWidth: viewport.size.width,
                              maxWidth: viewport.size.width,
                              minHeight: viewport.size.height,
                              maxHeight: viewport.size.height,
                              child: RepaintBoundary(
                                child: Image(
                                  image: AssetImage(
                                    design == LumaDesign.aurora ? 'assets/images/luma_aurora_popup.png' : design.art,
                                  ),
                                  fit: blizzardAuroraFit,
                                  alignment: blizzardAuroraAlignment,
                                  excludeFromSemantics: true,
                                ),
                              ),
                            ),
                          ),
                        ColoredBox(
                          color: design == LumaDesign.aurora ? tint : design.background.withValues(alpha: .88),
                        ),
                        const Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          height: BlizzardPopupGlass.highlightDistance,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  BlizzardPopupGlass.highlight,
                                  BlizzardPopupGlass.highlightFade,
                                  Colors.transparent,
                                ],
                                stops: [
                                  0,
                                  BlizzardPopupGlass.highlightSoftness / BlizzardPopupGlass.highlightDistance,
                                  1,
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            CustomPaint(
              foregroundPainter: glass ? _PopupEdgePainter(radius) : null,
              child: BlizzardGlassPopupScope(active: glass, child: child),
            ),
          ],
        ),
      ),
    );
  }
}

class _PopupEdgePainter extends CustomPainter {
  const _PopupEdgePainter(this.radius);
  final BorderRadius radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = radius.toRRect((Offset.zero & size).deflate(.5));
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..shader = ui.Gradient.linear(Offset.zero, Offset(0, size.height.clamp(1, 160)), [
        BlizzardPopupGlass.edgeTop,
        BlizzardPopupGlass.edgeSide,
      ]);
    canvas.drawRRect(rect, paint);
    paint.shader!.dispose();
  }

  @override
  bool shouldRepaint(covariant _PopupEdgePainter oldDelegate) => oldDelegate.radius != radius;
}

/// Marks content that sits on a glass popup, so its plates can be a little denser than the glass.
class BlizzardGlassPopupScope extends InheritedWidget {
  const BlizzardGlassPopupScope({super.key, this.active = true, required super.child});
  final bool active;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<BlizzardGlassPopupScope>()?.active ?? false;

  @override
  bool updateShouldNotify(BlizzardGlassPopupScope oldWidget) => active != oldWidget.active;
}
