import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_environment.dart';
import 'package:hiddify/features/home/orbit/orbit_city.dart';
import 'package:material_ui/material_ui.dart';

/// The painter and the fragment program use the same orthographic camera.
class GlobeCamera {
  GlobeCamera(Size size, OrbitCity origin, OrbitCity? destination, double phase) {
    final a = _point(origin);
    final b = destination == null ? a : _point(destination);
    final dot = (a.x * b.x + a.y * b.y + a.z * b.z).clamp(-1.0, 1.0);
    final half = math.acos(dot) / 2;
    final middleX = a.x + b.x;
    final middleY = a.y + b.y;
    final midLat = math.atan2(a.z + b.z, math.sqrt(middleX * middleX + middleY * middleY));
    final midLon = math.atan2(middleY, middleX);
    final span = math.sin(half);
    final near = destination != null && span < .30;
    radius = destination == null
        ? size.width * .78
        : math.min(size.width * .36, size.height * .32) / span.clamp(.165, 1.0);
    final tilt = destination == null
        ? .47
        : near
        ? .84
        : .0;
    latitude = midLat - tilt;
    longitude = midLon + math.sin(phase) * (destination == null ? .38 : math.min(.045, math.pi / 2 - half));
    center = Offset(size.width * .5, size.height * .54 + radius * math.sin(tilt));
  }
  late final double radius;
  late final double latitude;
  late final double longitude;
  late final Offset center;
  static const _rad = math.pi / 180;
  static ({double x, double y, double z}) _point(OrbitCity c) {
    final lon = c.longitude * _rad;
    final lat = c.latitude * _rad;
    return (x: math.cos(lat) * math.cos(lon), y: math.cos(lat) * math.sin(lon), z: math.sin(lat));
  }

  Offset project(OrbitCity city) {
    final d = city.longitude * _rad - longitude;
    final lat = city.latitude * _rad;
    return center +
        Offset(
              math.cos(lat) * math.sin(d),
              math.sin(latitude) * math.cos(lat) * math.cos(d) - math.cos(latitude) * math.sin(lat),
            ) *
            radius;
  }
}

enum EclipseWave {
  off('assets/images/luma_eclipse_wave_off.png', Color(0xFFFF0000)),
  pending('assets/images/luma_eclipse_wave_pending.png', Color(0xFF00FF00)),
  on('assets/images/luma_eclipse_wave_on.png', Color(0xFF0000FF));

  const EclipseWave(this.asset, this.weights);
  final String asset;
  final Color weights;
}

class _SceneResources {
  _SceneResources(this.images, this.shader);
  final List<ui.Image> images;
  final ui.FragmentShader shader;

  static Future<ui.Image> _decode(String asset) async {
    final data = await rootBundle.load(asset);
    final codec = await ui.instantiateImageCodec(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  }

  static Future<_SceneResources> load(LumaDesign design) async {
    final program = await ui.FragmentProgram.fromAsset('assets/orbit/scene.frag');
    final assets = switch (design) {
      LumaDesign.spectrum => [for (final wave in EclipseWave.values) wave.asset],
      LumaDesign.orbit => ['assets/orbit/land.png'],
      LumaDesign.aurora => [design.art],
    };
    final images = await Future.wait(assets.map(_decode), cleanUp: (image) => image.dispose());
    final shader = program.fragmentShader();
    for (var i = 0; i < EclipseWave.values.length; i++) {
      shader.setImageSampler(i, images.length == 1 ? images.single : images[i]);
    }
    return _SceneResources(images, shader);
  }

  void dispose() {
    shader.dispose();
    for (final image in images) {
      image.dispose();
    }
  }
}

/// Painted independently of the connection controls and the ticker for session time.
class DesignScene extends HookWidget {
  const DesignScene({
    super.key,
    required this.design,
    required this.reduceMotion,
    this.wave = EclipseWave.on,
    this.origin = OrbitCity.moscow,
    this.destination,
  });
  final LumaDesign design;
  final EclipseWave wave;
  final OrbitCity origin;
  final OrbitCity? destination;
  final bool reduceMotion;

  @override
  Widget build(BuildContext context) {
    final controller = useAnimationController(duration: Duration(seconds: design == LumaDesign.orbit ? 32 : 12));
    final lifecycle = useAppLifecycleState();
    final visible =
        (lifecycle == null || lifecycle == AppLifecycleState.resumed) &&
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.isCurrentOf(context) ?? true);
    final reduced =
        reduceMotion || BlizzardEnvironment.reduceDecorationOf(context) || MediaQuery.accessibleNavigationOf(context);
    final resources = useMemoized(() => _SceneResources.load(design), [design]);
    final result = useFuture(resources, preserveState: false);
    useEffect(() {
      return () {
        resources.then((value) => value.dispose(), onError: (Object _) {});
      };
    }, [resources]);
    useEffect(() {
      if (visible && !reduced && result.hasData) {
        controller.repeat();
      } else {
        controller.stop();
        if (reduced) controller.value = 0;
      }
      return null;
    }, [visible, reduced, result.hasData, design]);
    return RepaintBoundary(
      key: ValueKey('scene_${design.name}'),
      child: IgnorePointer(
        child: ExcludeSemantics(
          child: result.hasData
              ? TweenAnimationBuilder<Color?>(
                  duration: visible && !reduced ? const Duration(milliseconds: 420) : Duration.zero,
                  tween: ColorTween(end: wave.weights),
                  curve: Curves.easeInOut,
                  builder: (context, weights, _) => CustomPaint(
                    painter: _ScenePainter(design, controller, result.requireData, origin, destination, weights!),
                    size: Size.infinite,
                  ),
                )
              : Image.asset(
                  design == LumaDesign.spectrum ? wave.asset : design.art,
                  fit: design == LumaDesign.spectrum ? BoxFit.fill : BoxFit.cover,
                  gaplessPlayback: true,
                ),
        ),
      ),
    );
  }
}

class _ScenePainter extends CustomPainter {
  _ScenePainter(this.design, this.clock, this.resources, this.origin, this.destination, this.weights)
    : super(repaint: clock);
  final LumaDesign design;
  final Animation<double> clock;
  final _SceneResources resources;
  final Color weights;
  final OrbitCity origin;
  final OrbitCity? destination;
  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final orbit = design == LumaDesign.orbit;
    final phase = clock.value * 2 * math.pi;
    final camera = GlobeCamera(size, origin, destination, phase);
    final shader = resources.shader
      ..setFloat(0, size.width)
      ..setFloat(1, size.height)
      ..setFloat(2, phase)
      ..setFloat(3, orbit ? 1 : 0)
      ..setFloat(4, camera.longitude)
      ..setFloat(5, camera.latitude)
      ..setFloat(6, camera.center.dx)
      ..setFloat(7, camera.center.dy)
      ..setFloat(8, camera.radius)
      ..setFloat(9, weights.r)
      ..setFloat(10, weights.g)
      ..setFloat(11, weights.b);
    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
    if (!orbit) return;
    final start = camera.project(origin);
    void pin(Offset p, Color color) {
      canvas.drawCircle(p, 10, Paint()..color = color.withValues(alpha: .21));
      canvas.drawCircle(p, 5.5, Paint()..color = design.background);
      canvas.drawCircle(p, 3.8, Paint()..color = color);
    }

    pin(start, BlizzardPalette.primary);
    if (destination == null) return;
    final end = camera.project(destination!);
    if ((end - start).distance > 8) {
      final crest = Offset((start.dx + end.dx) / 2, math.max(10, math.min(start.dy, end.dy) - size.height * .39));
      final path = Path()
        ..moveTo(start.dx, start.dy)
        ..quadraticBezierTo(crest.dx, crest.dy, end.dx, end.dy);
      canvas.drawPath(
        path,
        Paint()
          ..color = design.accent.withValues(alpha: .74)
          ..strokeWidth = 1.6
          ..style = PaintingStyle.stroke,
      );
      final t = clock.value * 8 % 1;
      final p = start * ((1 - t) * (1 - t)) + crest * (2 * t * (1 - t)) + end * (t * t);
      canvas.drawCircle(p, 6, Paint()..color = design.accent.withValues(alpha: .30));
      canvas.drawCircle(p, 2.4, Paint()..color = BlizzardPalette.primary);
    }
    pin(end, design.accent);
    if (size.width < 200 || size.height < 74) return;
    final leftToRight = start.dx <= end.dx;
    // Mark both ends outside the arc; avoid pretending we know a city from a flag.
    void caption(Offset point, String code, bool left, Color color) {
      if (!RegExp(r'^[A-Z]{2}$').hasMatch(code)) return;
      final text = TextPainter(
        text: TextSpan(
          text: code,
          style: TextStyle(
            color: color,
            fontFamily: '.SF Pro Text',
            fontWeight: FontWeight.w700,
            fontSize: 12,
            letterSpacing: .6,
            height: 1.1,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final x = (point.dx + (left ? -text.width - 16 : 16)).clamp(8.0, size.width - text.width - 8);
      final y = (point.dy - text.height - 5).clamp(4.0, size.height - text.height - 6);
      final box = Rect.fromLTWH(x - 6, y - 4, text.width + 12, text.height + 8);
      canvas.drawRRect(
        RRect.fromRectAndRadius(box, const Radius.circular(7)),
        Paint()..color = const Color(0xE603121A),
      );
      text.paint(canvas, Offset(x, y));
      text.dispose();
    }

    caption(start, origin.country, leftToRight, BlizzardPalette.primary);
    caption(end, destination!.country, !leftToRight, design.accent);
  }

  @override
  bool shouldRepaint(_ScenePainter old) =>
      old.resources != resources ||
      old.origin != origin ||
      old.destination != destination ||
      old.clock != clock ||
      old.weights != weights ||
      old.design != design;
}
