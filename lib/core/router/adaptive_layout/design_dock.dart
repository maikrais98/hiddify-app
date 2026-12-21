import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

/// Paints one capsule under the live tab buttons. On a new selection, its
/// leading edge moves sooner than its trailing edge to stretch across the gap.
class DockSelectionMotion extends StatefulWidget {
  const DockSelectionMotion({
    super.key,
    required this.selectedIndex,
    required this.tabRects,
    required this.color,
    required this.radius,
    required this.reduceMotion,
    required this.tabBuilder,
  });

  final int selectedIndex;
  final List<Rect> tabRects;
  final Color color;
  final double radius;
  final bool reduceMotion;
  final Widget Function(BuildContext, int, Rect, Rect) tabBuilder;

  @override
  State<DockSelectionMotion> createState() => _DockSelectionMotionState();
}

class _DockSelectionMotionState extends State<DockSelectionMotion> with SingleTickerProviderStateMixin {
  static const _duration = Duration(milliseconds: 360);
  static const _leadingCurve = Cubic(0.18, 0.63, 0.35, 1);
  static const _trailingCurve = Interval(0.14, 1, curve: Curves.easeInOutCubic);

  late final _animation = AnimationController(vsync: this, duration: _duration, value: 1);
  late Rect _fromIndicator = widget.tabRects[widget.selectedIndex];
  late List<Rect> _fromTabs = widget.tabRects;

  @override
  void didUpdateWidget(DockSelectionMotion oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.reduceMotion || oldWidget.tabRects.length != widget.tabRects.length) {
      if (_animation.value != 1) _animation.value = 1;
    } else if (oldWidget.selectedIndex != widget.selectedIndex) {
      // Retarget from the current geometry, including the stretched shape.
      _fromIndicator = _indicatorFor(oldWidget, _animation.value);
      _fromTabs = _tabsFor(oldWidget, _animation.value);
      _animation.forward(from: 0);
    }
  }

  Rect _indicatorFor(DockSelectionMotion dock, double progress) {
    final target = dock.tabRects[dock.selectedIndex];
    if (progress == 1) return target;
    final leading = _leadingCurve.transform(progress);
    final trailing = _trailingCurve.transform(progress);
    final movesRight = target.center.dx >= _fromIndicator.center.dx;
    return Rect.fromLTRB(
      lerpDouble(_fromIndicator.left, target.left, movesRight ? trailing : leading)!,
      target.top,
      lerpDouble(_fromIndicator.right, target.right, movesRight ? leading : trailing)!,
      target.bottom,
    );
  }

  List<Rect> _tabsFor(DockSelectionMotion dock, double progress) => progress == 1
      ? dock.tabRects
      : List.generate(
          dock.tabRects.length,
          (index) => Rect.lerp(_fromTabs[index], dock.tabRects[index], Curves.easeInOutCubic.transform(progress))!,
        );

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _animation,
    builder: (context, _) {
      final indicator = _indicatorFor(widget, _animation.value);
      final tabs = _tabsFor(widget, _animation.value);
      return Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fromRect(
            rect: indicator,
            child: IgnorePointer(
              key: const ValueKey('dock_selection_indicator'),
              child: DecoratedBox(
                decoration: BoxDecoration(color: widget.color, borderRadius: BorderRadius.circular(widget.radius)),
              ),
            ),
          ),
          for (final (index, rect) in tabs.indexed)
            Positioned.fromRect(rect: rect, child: widget.tabBuilder(context, index, rect, indicator)),
        ],
      );
    },
  );
}
