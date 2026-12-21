part of 'simple_subscription_page.dart';

class _ExpiryCard extends StatelessWidget {
  const _ExpiryCard({super.key, required this.style, required this.label, required this.word, this.number, this.unit});

  final _StatsStyle style;
  final String label;
  final String word;
  final String? number;
  final String? unit;

  static const _artHeight = 76.0;
  static const _artGap = 6.0;

  @override
  Widget build(BuildContext context) {
    final design = style.design;
    final opaque = BlizzardEnvironment.opaqueOf(context);
    final foreground = switch (design) {
      LumaDesign.aurora => const Color(0xFF07121F),
      LumaDesign.spectrum => const Color(0xFF101010),
      LumaDesign.orbit => _StatsStyle.ink,
    };
    final highlight = design == LumaDesign.orbit ? design.accent : foreground;
    final background = switch (design) {
      LumaDesign.aurora => const Color(0xFFC9F7EE),
      LumaDesign.spectrum => const Color(0xFFFFF9EF),
      LumaDesign.orbit => const Color(0xFF030A0E),
    };
    final radius = BorderRadius.circular(25);
    final amount = style.label.copyWith(color: foreground, fontWeight: FontWeight.w700, height: 1.02);

    return ClipRRect(
      borderRadius: radius,
      child: Container(
        constraints: const BoxConstraints(minHeight: 222),
        decoration: BoxDecoration(
          color: background,
          gradient: !opaque && design == LumaDesign.aurora
              ? const LinearGradient(colors: [Color(0xFFE5FFF8), Color(0xFFB7EEE6)])
              : null,
        ),
        foregroundDecoration: design == LumaDesign.spectrum
            ? null
            : BoxDecoration(
                borderRadius: radius,
                border: Border.all(color: design.accent.withValues(alpha: design == LumaDesign.aurora ? .55 : .45)),
              ),
        child: Stack(
          children: [
            if (!opaque)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: _artHeight,
                child: _ExpiryArtwork(key: const ValueKey('simple_subscription_expiry_art'), design: design),
              ),
            // Reserve the entire artwork band after layout, including at large type.
            Padding(
              padding: const EdgeInsets.only(bottom: _artHeight + _artGap),
              child: Padding(
                key: const ValueKey('simple_subscription_expiry_text'),
                padding: const EdgeInsetsDirectional.fromSTEB(20, 17, 18, 0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(label, style: style.label.copyWith(color: highlight, fontSize: 17)),
                    const SizedBox(height: 5),
                    if (number case final digits?)
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerStart,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(digits, style: amount.copyWith(fontSize: 100, letterSpacing: -3)),
                            const SizedBox(width: 12),
                            Text(unit!, style: amount.copyWith(color: highlight, fontSize: 28, letterSpacing: -.8)),
                          ],
                        ),
                      )
                    else
                      SimpleLabel(word, style: amount.copyWith(fontSize: 48, letterSpacing: -1.6)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ExpiryArtwork extends StatelessWidget {
  const _ExpiryArtwork({super.key, required this.design});

  final LumaDesign design;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(
      child: ClipRect(
        child: ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (bounds) => const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.transparent, Colors.white],
            stops: [0, .17],
          ).createShader(bounds),
          child: switch (design) {
            LumaDesign.aurora => const CustomPaint(painter: _AuroraExpiryArt()),
            LumaDesign.spectrum => const _SpectrumExpiryArt(),
            LumaDesign.orbit => const _OrbitExpiryArt(),
          },
        ),
      ),
    ),
  );
}

class _SpectrumExpiryArt extends StatelessWidget {
  const _SpectrumExpiryArt();

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final waveHeight = constraints.maxHeight * 1.65;
      return ClipRect(
        child: OverflowBox(
          minHeight: waveHeight,
          maxHeight: waveHeight,
          alignment: Alignment.bottomCenter,
          child: Image.asset('assets/images/luma_spectrum_expiry.png', fit: BoxFit.fill, excludeFromSemantics: true),
        ),
      );
    },
  );
}

class _AuroraExpiryArt extends CustomPainter {
  const _AuroraExpiryArt();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 346, size.height / 222);
    const bounds = Rect.fromLTWH(0, 0, 346, 222);
    canvas.drawRect(
      bounds,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFE5FFF8), Color(0xFFABECE4), Color(0xFF63DCCB), Color(0xFF082035)],
          stops: [0, .46, .63, 1],
        ).createShader(bounds),
    );
    canvas.drawRect(
      bounds,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment(-1, -.75),
          end: Alignment(1, .75),
          colors: [Color(0xE5F2FFF9), Color(0x4DA2EBDC), Color(0xDB8173F3)],
          stops: [0, .58, 1],
        ).createShader(bounds),
    );

    void ribbon(Path path, List<Color> colors, List<double> stops, double blur) {
      final gradient = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: colors,
        stops: stops,
      );
      canvas.drawPath(
        path,
        Paint()
          ..shader = gradient.createShader(path.getBounds())
          ..maskFilter = ui.MaskFilter.blur(ui.BlurStyle.normal, blur),
      );
    }

    ribbon(
      Path()
        ..moveTo(-12, 103)
        ..cubicTo(42, 160, 148, 169, 225, 112)
        ..cubicTo(282, 71, 314, 38, 362, 36)
        ..lineTo(362, 234)
        ..lineTo(-12, 234)
        ..close(),
      const [Color(0xFF9988FF), Color(0xFF8271E8), Color(0xFF4865D2), Color(0xFF043655)],
      const [0, .37, .75, 1],
      5.5,
    );
    ribbon(
      Path()
        ..moveTo(-12, 116)
        ..cubicTo(58, 194, 155, 183, 226, 127)
        ..cubicTo(279, 85, 310, 57, 361, 54)
        ..lineTo(361, 234)
        ..lineTo(-12, 234)
        ..close(),
      const [Color(0xFF80EDDF), Color(0xFF52FFD6), Color(0xFF19C8BD), Color(0xFF064F71)],
      const [0, .48, .76, 1],
      4,
    );
    ribbon(
      Path()
        ..moveTo(-12, 134)
        ..cubicTo(67, 204, 171, 199, 256, 126)
        ..cubicTo(302, 86, 322, 79, 361, 76)
        ..lineTo(361, 234)
        ..lineTo(-12, 234)
        ..close(),
      const [Color(0xFF34467B), Color(0xFF1A5868), Color(0xFF0C3F54), Color(0xFF061528)],
      const [0, .4, .69, 1],
      7.5,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _AuroraExpiryArt oldDelegate) => false;
}

class _OrbitExpiryArt extends StatelessWidget {
  const _OrbitExpiryArt();

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final scale = constraints.maxHeight / 126;
      return Stack(
        fit: StackFit.expand,
        children: [
          Positioned(
            top: -14 * scale,
            left: -6 * constraints.maxWidth / 346,
            right: -6 * constraints.maxWidth / 346,
            height: 371 * scale,
            child: Image.asset(LumaDesign.orbit.art, fit: BoxFit.fill, excludeFromSemantics: true),
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xE3061017), Color(0x1A030A0E), Color(0x0D011216), Color(0xBD020A10)],
                stops: [0, .2, .54, 1],
              ),
            ),
          ),
          const CustomPaint(painter: _OrbitTrajectory()),
        ],
      );
    },
  );
}

class _OrbitTrajectory extends CustomPainter {
  const _OrbitTrajectory();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 346, size.height / 126);
    const origin = Offset(233.8, 94.2);
    const end = Offset(299.4, 65.15);
    final trajectory = Path()
      ..moveTo(origin.dx, origin.dy)
      ..quadraticBezierTo(285, -55.45, end.dx, end.dy);
    canvas.drawPath(
      trajectory,
      Paint()
        ..color = const Color(0xFF77FAC3)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
    canvas.drawCircle(origin, 4.4, Paint()..color = const Color(0xFF072425));
    canvas.drawCircle(origin, 3.2, Paint()..color = const Color(0xFF63F5AE));
    canvas.drawCircle(end, 4, Paint()..color = const Color(0xFF10322E));
    canvas.drawCircle(end, 2.8, Paint()..color = const Color(0xFFF4FFFD));
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _OrbitTrajectory oldDelegate) => false;
}
