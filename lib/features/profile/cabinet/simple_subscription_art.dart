part of 'simple_subscription_page.dart';

enum AuroraCardArt { curtains, horizon, prism, corona }

final auroraCardArtProvider = Provider((ref) => AuroraCardArt.curtains);

class _ExpiryCard extends ConsumerWidget {
  const _ExpiryCard({super.key, required this.style, required this.label, required this.word, this.number, this.unit});

  final _StatsStyle style;
  final String label;
  final String word;
  final String? number;
  final String? unit;

  static const _artHeight = 76.0;
  static const _artGap = 6.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final design = style.design;
    final aurora = design == LumaDesign.aurora;
    final art = aurora ? ref.watch(auroraCardArtProvider) : AuroraCardArt.curtains;
    final pearl = art == AuroraCardArt.prism;
    final opaque = BlizzardEnvironment.opaqueOf(context);
    final foreground = switch (design) {
      LumaDesign.aurora => pearl ? const Color(0xFF07121F) : _StatsStyle.ink,
      LumaDesign.spectrum => const Color(0xFF101010),
      LumaDesign.orbit => _StatsStyle.ink,
    };
    final highlight = design == LumaDesign.orbit || (aurora && !pearl) ? design.accent : foreground;
    final background = switch (design) {
      LumaDesign.aurora => pearl ? const Color(0xFFD7FFF8) : const Color(0xFF071522),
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
          gradient: !opaque && aurora && !pearl
              ? RadialGradient(
                  center: art == AuroraCardArt.corona ? Alignment.centerRight : Alignment.bottomCenter,
                  radius: 1.15,
                  colors: const [Color(0xFF174252), Color(0xFF071522)],
                )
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
                child: _ExpiryArtwork(key: const ValueKey('simple_subscription_expiry_art'), design: design, art: art),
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
  const _ExpiryArtwork({super.key, required this.design, required this.art});
  final AuroraCardArt art;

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
            LumaDesign.aurora => CustomPaint(painter: _AuroraExpiryArt(art)),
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
  const _AuroraExpiryArt(this.art);
  final AuroraCardArt art;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 350, size.height / 76);
    const mint = Color(0xFF66FFE2);
    const jade = Color(0xFF29E59C);
    const violet = Color(0xFFAEA2FF);
    const ice = Color(0xFFAEFFFA);
    void glow(Path path, Color color, double stroke, double sigma) {
      final pen = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke;
      if (sigma > 0) pen.maskFilter = ui.MaskFilter.blur(ui.BlurStyle.normal, sigma);
      canvas.drawPath(path, pen);
    }

    switch (art) {
      case AuroraCardArt.curtains:
        // The uneven luminous columns share one undulating lower edge.
        for (var i = -10; i < 366; i++) {
          final x = i.toDouble();
          final t = x / 350;
          final wave = 46 + 13 * math.sin(t * 7.8) - 9 * math.sin(t * 13);
          final peak = 24 + 28 * math.pow(math.sin(t * 6.4), 2) + 6 * math.sin(i * 1.73);
          final color = Color.lerp(jade, violet, .5 + .5 * math.sin(t * 9 - 1.6))!;
          canvas.drawLine(
            Offset(x - 12, wave - peak),
            Offset(x + 3, wave + 12),
            Paint()
              ..strokeWidth = 1.8
              ..shader = LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  color.withValues(alpha: 0),
                  color.withValues(alpha: .36),
                  color.withValues(alpha: .84),
                  color.withValues(alpha: 0),
                ],
                stops: const [0, .64, .80, 1],
              ).createShader(Rect.fromLTRB(x - 12, wave - peak, x + 3, wave + 12)),
          );
        }
        glow(
          Path()
            ..moveTo(-5, 44)
            ..cubicTo(79, 48, 110, 82, 183, 39)
            ..cubicTo(240, 6, 296, 43, 355, 49),
          mint.withValues(alpha: .38),
          13,
          13,
        );
      case AuroraCardArt.horizon:
        final edge = Path()
          ..moveTo(-35, 100)
          ..quadraticBezierTo(175, -46, 385, 100);
        glow(edge, violet, 26, 22);
        glow(edge, jade, 12, 8);
        glow(edge, ice, 2, 1);
        canvas.drawPath(
          edge..close(),
          Paint()
            ..shader = const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF237974), Color(0xFF071522)],
            ).createShader(const Rect.fromLTWH(0, 27, 350, 48)),
        );
        for (var i = 0; i < 40; i++) {
          canvas.drawCircle(
            Offset((i * 89.0) % 345, (i * 71.0) % 26),
            i % 4 == 0 ? 1 : .5,
            Paint()..color = ice.withValues(alpha: .7),
          );
        }
      case AuroraCardArt.prism:
        for (var i = 0; i < 36; i++) {
          final y = i.toDouble();
          final ribbon = Path()
            ..moveTo(-10, 12 + y * 1.6)
            ..cubicTo(130, 136 - y, 187, -40 + 2 * y, 368, 24 + 1.6 * y);
          glow(
            ribbon,
            Color.lerp(const Color(0xFF6553CD), const Color(0xFF00887B), i / 36)!,
            i == 0 ? 8 : 1.25,
            i == 0 ? 8 : 0,
          );
        }
      case AuroraCardArt.corona:
        for (var i = 0; i < 3; i++) {
          final arc = Path()
            ..addOval(
              Rect.fromCenter(center: Offset(262 - i * 25.0, 89), width: 192 + i * 36.0, height: 145 - i * 14.0),
            );
          final color = [violet, mint, jade][i];
          glow(arc, color, 10, 9);
          glow(arc, color, 1.8, 1);
        }
        glow(
          Path()
            ..moveTo(-10, 36)
            ..quadraticBezierTo(65, 80, 155, 72),
          mint,
          18,
          18,
        );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_AuroraExpiryArt oldDelegate) => oldDelegate.art != art;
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
