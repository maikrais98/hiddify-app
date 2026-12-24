part of 'simple_home.dart';

class _HomeAppearance {
  const _HomeAppearance(this.colors, this.design, {required this.dark, required this.showScene});

  factory _HomeAppearance.of(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final eligibility = theme.extension<BlizzardEligibility>();
    final design = BlizzardEligibility.designOf(context);
    final opaque = BlizzardEnvironment.opaqueOf(context);
    return _HomeAppearance(
      theme.colorScheme,
      design,
      dark: dark,
      showScene: dark && eligibility?.applied == true && !opaque,
    );
  }

  final ColorScheme colors;
  final LumaDesign design;
  final bool dark;
  final bool showScene;

  bool get eclipse => dark && design == LumaDesign.spectrum;

  Color get background => eclipse || showScene ? design.background : colors.surface;
  Color get ink => eclipse
      ? SpectrumSheet.ink
      : showScene
      ? BlizzardPalette.primary
      : colors.onSurface;
  Color get muted => eclipse
      ? const Color(0xFFC0BDC8)
      : showScene
      ? BlizzardPalette.secondary
      : colors.onSurfaceVariant;
  Color get accent => eclipse || showScene ? design.accent : colors.primary;
  Color get onAccent => eclipse || showScene ? design.background : colors.onPrimary;
  Color get warning => showScene ? BlizzardPalette.warning : colors.error;
  Color get panel => eclipse || showScene ? design.panel : colors.surfaceContainerHigh;
  Color get edge => showScene ? Colors.white.withValues(alpha: .17) : colors.outlineVariant;
  Color get glass => showScene ? panel.withValues(alpha: .47) : colors.surfaceContainerHigh;
}

class _HomeBackdrop extends StatelessWidget {
  const _HomeBackdrop({
    required this.look,
    required this.reduceMotion,
    required this.quiet,
    required this.wave,
    required this.origin,
    required this.destination,
  });

  final _HomeAppearance look;
  final bool reduceMotion;
  final bool quiet;
  final EclipseWave wave;
  final OrbitCity origin;
  final OrbitCity? destination;

  @override
  Widget build(BuildContext context) {
    final aurora = look.design == LumaDesign.aurora;
    final scene = aurora
        ? BlizzardScene(preset: reduceMotion ? BlizzardParticlePreset.staticHero : BlizzardParticlePreset.quiet)
        : DesignScene(design: look.design, origin: origin, destination: destination, reduceMotion: reduceMotion);
    if (look.eclipse) {
      return Stack(
        fit: StackFit.expand,
        children: [
          DesignScene(design: look.design, wave: wave, reduceMotion: reduceMotion),
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [look.background, Colors.transparent, Colors.transparent, look.background],
                  stops: const [0, .18, .82, 1],
                ),
              ),
            ),
          ),
        ],
      );
    }
    final art = Stack(
      fit: StackFit.expand,
      children: [
        scene,
        if (!aurora)
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [look.background, Colors.transparent, Colors.transparent, look.background],
                stops: const [0, .13, .78, 1],
              ),
            ),
          ),
        AnimatedContainer(
          duration: reduceMotion ? Duration.zero : _homeTransition,
          color: look.background.withValues(
            alpha: quiet
                ? .68
                : aurora
                ? .34
                : .10,
          ),
        ),
      ],
    );
    return IgnorePointer(child: ExcludeSemantics(child: art));
  }
}

const _homeTransition = Duration(milliseconds: 260);

class _HomeGlass extends StatelessWidget {
  const _HomeGlass({
    required this.look,
    required this.radius,
    required this.child,
    this.panel = false,
    this.lens = false,
  });

  final _HomeAppearance look;
  final double radius;
  final Widget child;
  final bool panel;
  final bool lens;

  @override
  Widget build(BuildContext context) {
    if (look.showScene && !lens && !panel) {
      return BlizzardGlass(active: true, radius: radius, child: child);
    }
    final shape = BorderRadius.circular(radius);
    final blur = lens ? BlizzardGlassMetrics.connectionBlur : BlizzardGlassMetrics.blur;
    final border = lens && look.showScene ? Colors.white.withValues(alpha: .36) : look.edge;
    final fill = panel ? look.panel.withValues(alpha: look.showScene ? .92 : 1) : look.glass;
    final content = Stack(
      children: [
        Material(
          type: MaterialType.transparency,
          child: Ink(
            decoration: BoxDecoration(
              color: fill,
              borderRadius: shape,
              gradient: look.showScene
                  ? LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Colors.white.withValues(alpha: lens ? .20 : .075),
                        Colors.transparent,
                        look.accent.withValues(alpha: lens ? .14 : .02),
                      ],
                    )
                  : null,
            ),
            child: child,
          ),
        ),
        Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: shape,
                border: Border.all(color: border),
              ),
            ),
          ),
        ),
      ],
    );
    return ClipRRect(
      borderRadius: shape,
      child: look.showScene
          ? BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
              child: content,
            )
          : content,
    );
  }
}

class _HomeHeader extends StatelessWidget {
  const _HomeHeader({required this.look, required this.importLabel, required this.onImport});

  final _HomeAppearance look;
  final String importLabel;
  final VoidCallback? onImport;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
      child: Row(
        children: [
          const ExcludeSemantics(child: LumaMark(size: 24)),
          const SizedBox(width: 7),
          Expanded(
            child: SimpleLabel(
              Constants.appName,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(color: look.ink, fontWeight: FontWeight.w700),
            ),
          ),
          if (onImport case final onPressed?)
            SizedBox.square(
              dimension: BlizzardMetrics.minimumTarget,
              child: IconButton(
                key: const ValueKey('simple_import'),
                tooltip: importLabel,
                color: look.ink,
                onPressed: onPressed,
                icon: const Icon(Icons.add_rounded, size: 24),
              ),
            ),
        ],
      ),
    );
  }
}

class _HomeStatus extends StatelessWidget {
  const _HomeStatus({super.key, required this.title, required this.indicator});

  static const _fontSize = 38.0;
  final String title;
  final Color indicator;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.headlineLarge?.copyWith(
      fontSize: MediaQuery.textScalerOf(context).scale(16) > 21 ? 28 : _fontSize,
      fontWeight: FontWeight.w600,
      height: 1.08,
      letterSpacing: -1.5,
    );
    return Semantics(
      liveRegion: true,
      header: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(shape: BoxShape.circle, color: indicator.withValues(alpha: .17)),
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Icon(Icons.circle, size: 12, color: indicator),
              ),
            ),
            const SizedBox(width: 8),
            Flexible(child: SimpleLabel(title, style: style, center: true)),
          ],
        ),
      ),
    );
  }
}

class _HomeControl extends StatelessWidget {
  const _HomeControl({
    required this.look,
    required this.diameter,
    required this.reduceMotion,
    required this.selected,
    required this.busy,
    required this.retry,
    required this.label,
    required this.showLabel,
    required this.onTap,
    required this.holdControl,
    required this.actionGap,
    required this.phase,
  });

  final _HomeAppearance look;
  final double diameter;
  final bool reduceMotion;
  final bool selected;
  final bool busy;
  final bool retry;
  final String label;
  final bool showLabel;
  final VoidCallback? onTap;
  final Widget? holdControl;
  final double actionGap;
  final _EclipsePhase phase;

  @override
  Widget build(BuildContext context) {
    final fill = selected ? look.accent : look.panel;
    final foreground = selected ? look.onAccent : look.accent;
    final tap = holdControl == null ? onTap : null;
    final icon = Icon(
      retry ? Icons.refresh_rounded : Icons.power_settings_new_rounded,
      color: onTap == null ? look.muted : foreground,
      size: 52,
    );
    return Column(
      children: [
        SizedBox.square(
          key: const ValueKey('simple_connection_lens'),
          dimension: diameter,
          child: look.eclipse
              ? _EclipseDisc(
                  phase: phase,
                  busy: busy,
                  reduceMotion: reduceMotion,
                  child:
                      holdControl ??
                      Semantics(
                        label: label.isEmpty ? null : label,
                        button: true,
                        enabled: onTap != null,
                        child: Material(
                          type: MaterialType.transparency,
                          child: InkWell(
                            key: const ValueKey('home_connection_button'),
                            customBorder: const CircleBorder(),
                            onTap: onTap,
                            child: Center(
                              child: AnimatedSwitcher(
                                duration: reduceMotion ? Duration.zero : _homeTransition,
                                layoutBuilder: uniqueKeysLayout(),
                                child: Icon(phase.glyph, key: ValueKey(phase.glyph), size: 42, color: phase.glyphColor),
                              ),
                            ),
                          ),
                        ),
                      ),
                )
              : _HomeGlass(
                  look: look,
                  radius: BlizzardRadii.pill,
                  lens: true,
                  child: Center(
                    child:
                        holdControl ??
                        Padding(
                          padding: EdgeInsets.all(diameter * .098),
                          child: Semantics(
                            label: label.isEmpty ? null : label,
                            button: true,
                            enabled: onTap != null,
                            child: AnimatedContainer(
                              duration: reduceMotion ? Duration.zero : _homeTransition,
                              curve: Curves.easeOutCubic,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: fill,
                                border: Border.all(color: selected ? foreground.withValues(alpha: .14) : look.edge),
                              ),
                              child: Material(
                                type: MaterialType.transparency,
                                child: InkWell(
                                  key: const ValueKey('home_connection_button'),
                                  customBorder: const CircleBorder(),
                                  onTap: onTap,
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      Center(child: icon),
                                      if (busy && !reduceMotion)
                                        Padding(
                                          padding: const EdgeInsets.all(3),
                                          child: CircularProgressIndicator(strokeWidth: 2, color: look.accent),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                  ),
                ),
        ),
        if (showLabel && label.isNotEmpty)
          ExcludeSemantics(
            child: InkWell(
              canRequestFocus: false,
              borderRadius: BorderRadius.circular(24),
              onTap: tap,
              child: Padding(
                padding: EdgeInsets.fromLTRB(18, actionGap, 18, 6),
                child: SimpleLabel(
                  label,
                  center: true,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    fontSize: look.eclipse ? 17 : null,
                    color: look.ink,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _HomeRow extends StatelessWidget {
  const _HomeRow({
    super.key,
    required this.look,
    required this.icon,
    required this.caption,
    required this.showCaption,
    required this.value,
    required this.onTap,
    this.accessory,
    this.subtitle,
    this.phase,
  });

  final _HomeAppearance look;
  final Widget icon;
  final String caption;
  final bool showCaption;
  final String value;
  final VoidCallback? onTap;
  final Widget? accessory;
  final String? subtitle;
  final _EclipsePhase? phase;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final secondary = theme.textTheme.bodyMedium?.copyWith(color: look.muted);
    final primary = theme.textTheme.titleMedium?.copyWith(color: look.ink, fontWeight: FontWeight.w600);
    final largeText = MediaQuery.textScalerOf(context).scale(16) > 21;
    final detail = accessory;
    final content = Padding(
      key: ValueKey(phase),
      padding: EdgeInsets.symmetric(horizontal: 15, vertical: showCaption ? 16 : 12),
      child: Row(
        children: [
          ExcludeSemantics(
            child: SizedBox(
              width: 34,
              child: IconTheme.merge(
                data: IconThemeData(color: look.accent),
                child: icon,
              ),
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (showCaption) ...[Text(caption, style: secondary), const SizedBox(height: 3)],
                if (showCaption) Text(value, style: primary) else SimpleLabel(value, style: primary),
                if (subtitle case final text?) Text(text, style: secondary),
                if (detail != null && largeText) ...[const SizedBox(height: 4), detail],
              ],
            ),
          ),
          if (detail != null && !largeText) ...[
            const SizedBox(width: 8),
            ConstrainedBox(constraints: const BoxConstraints(maxWidth: 100), child: detail),
          ],
          if (onTap != null) ...[
            const SizedBox(width: 6),
            Icon(
              Directionality.of(context) == TextDirection.ltr
                  ? Icons.chevron_right_rounded
                  : Icons.chevron_left_rounded,
              size: 19,
              color: look.muted,
            ),
          ],
        ],
      ),
    );
    return MergeSemantics(
      child: Semantics(
        label: showCaption ? null : caption,
        button: onTap != null,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: phase == null
                ? content
                : AnimatedSwitcher(
                    duration: _homeTransition,
                    layoutBuilder: (current, previous) => uniqueKeysLayout()(current, [
                      for (final child in previous) ExcludeSemantics(key: child.key, child: child),
                    ]),
                    child: content,
                  ),
          ),
        ),
      ),
    );
  }
}

class _HomePrimaryAction extends StatelessWidget {
  const _HomePrimaryAction({required this.label, required this.look, required this.onPressed});

  final String label;
  final _HomeAppearance look;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => FilledButton(
    key: const ValueKey('simple_primary'),
    style: FilledButton.styleFrom(
      minimumSize: const Size.fromHeight(56),
      backgroundColor: look.accent,
      foregroundColor: look.onAccent,
      shape: look.eclipse ? const StadiumBorder() : null,
      textStyle: look.eclipse ? const TextStyle(fontWeight: FontWeight.w600) : null,
    ),
    onPressed: onPressed,
    child: Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: SimpleLabel(label, center: true)),
  );
}

class _HomeMessage extends StatelessWidget {
  const _HomeMessage({
    required this.title,
    required this.detail,
    required this.icon,
    required this.look,
    required this.gap,
    required this.primary,
    this.secondary,
  });

  final String title;
  final String detail;
  final IconData? icon;
  final _HomeAppearance look;
  final double gap;
  final Widget primary;
  final Widget? secondary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(20, gap, 20, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            liveRegion: true,
            child: SimpleLabel(
              title,
              center: true,
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: look.eclipse ? FontWeight.w700 : FontWeight.w600,
                color: look.ink,
              ),
            ),
          ),
          const SizedBox(height: 14),
          SimpleLabel(detail, center: true, style: theme.textTheme.bodyLarge?.copyWith(color: look.muted)),
          SizedBox(height: gap),
          ExcludeSemantics(
            child: Center(
              child: look.eclipse
                  ? SizedBox.square(
                      dimension: 124,
                      child: _EclipseDisc(
                        phase: _EclipsePhase.off,
                        reduceMotion: true,
                        busy: false,
                        child: Icon(icon ?? Icons.layers_outlined, size: 40, color: look.accent),
                      ),
                    )
                  : DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: look.edge),
                        gradient: RadialGradient(colors: [look.panel, look.background.withValues(alpha: .84)]),
                        boxShadow: [BoxShadow(color: look.accent.withValues(alpha: .22), blurRadius: 44)],
                      ),
                      child: SizedBox.square(
                        dimension: 108,
                        child: Center(
                          child: icon == null ? const LumaMark(size: 60) : Icon(icon, size: 48, color: look.accent),
                        ),
                      ),
                    ),
            ),
          ),
          const SizedBox(height: 24),
          const Spacer(),
          primary,
          if (secondary case final secondary?) ...[const SizedBox(height: 10), secondary],
        ],
      ),
    );
  }
}

class _HomeSessionTime extends HookWidget {
  const _HomeSessionTime({required this.label, this.inline = false});

  final String label;
  final bool inline;

  Future<DateTime?> _readStart() async {
    try {
      final time = await CoreInterfaceMobile.methodChannel.invokeMethod<int>('vpn_connected_since');
      return time == null ? null : DateTime.fromMillisecondsSinceEpoch(time);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final lifecycle = useAppLifecycleState();
    final live =
        (lifecycle == null || lifecycle == AppLifecycleState.resumed) &&
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.isCurrentOf(context) ?? true);
    final start = useFuture(useMemoized(() => live ? _readStart() : null, [live]), preserveState: false).data;
    final tick = useState(0);
    useEffect(() {
      if (!live || start == null) return null;
      final timer = Timer.periodic(const Duration(seconds: 1), (_) => tick.value++);
      return timer.cancel;
    }, [live, start]);
    if (start == null) return const SizedBox.shrink();
    final elapsed = DateTime.now().difference(start);
    if (elapsed.isNegative) return const SizedBox.shrink();
    String two(int value) => value.toString().padLeft(2, '0');
    final time =
        '${two(elapsed.inHours)}:${two(elapsed.inMinutes.remainder(60))}:${two(elapsed.inSeconds.remainder(60))}';
    if (inline) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(width: 9),
          const SizedBox(height: 13, width: 1, child: ColoredBox(color: Color(0x52FFFFFF))),
          const SizedBox(width: 9),
          Text(
            time,
            key: const ValueKey('eclipse_session_time'),
            semanticsLabel: '$label $time',
            style: const TextStyle(
              color: Color(0xFFC0BDC8),
              fontSize: 16,
              fontFeatures: [ui.FontFeature.tabularFigures()],
            ),
          ),
        ],
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
      child: SimpleLabel(
        '$label  $time',
        center: true,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
          fontFeatures: const [ui.FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

enum _EclipsePhase {
  off(Color(0xFFAAA4B6), EclipseWave.off),
  connecting(Color(0xFFFFB89F), EclipseWave.pending),
  connected(Color(0xFFFF78BA), EclipseWave.on),
  disconnecting(Color(0xFFFFB89F), EclipseWave.pending),
  error(BlizzardPalette.error, EclipseWave.off),
  noServers(BlizzardPalette.warning, EclipseWave.off);

  const _EclipsePhase(this.indicator, this.wave);
  final Color indicator;
  final EclipseWave wave;

  IconData get glyph => switch (this) {
    connecting => Icons.close_rounded,
    error => Icons.refresh_rounded,
    _ => Icons.power_settings_new_rounded,
  };

  Color get glyphColor => switch (this) {
    connected => Colors.white,
    error || noServers => indicator,
    _ => LumaDesign.spectrum.accent,
  };
}

class _EclipseStatus extends StatelessWidget {
  const _EclipseStatus({
    required super.key,
    required this.title,
    required this.subtitle,
    required this.phase,
    required this.reduceMotion,
    required this.timerLabel,
  });

  final String title;
  final String subtitle;
  final _EclipsePhase phase;
  final bool reduceMotion;
  final String? timerLabel;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final duration = reduceMotion ? Duration.zero : _homeTransition;
    final dot = DecoratedBox(
      decoration: BoxDecoration(color: phase.indicator, shape: BoxShape.circle),
      child: const SizedBox.square(dimension: 7),
    );
    final status = Semantics(
      liveRegion: true,
      child: Text(
        subtitle,
        textAlign: TextAlign.center,
        style: text.bodyMedium?.copyWith(color: SpectrumSheet.secondary, fontSize: 16, fontWeight: FontWeight.w500),
      ),
    );
    final timer = timerLabel == null ? null : _HomeSessionTime(label: timerLabel!, inline: true);
    final largerText = MediaQuery.textScalerOf(context).scale(16) > 21;
    return Column(
      children: [
        Semantics(
          header: true,
          child: AnimatedSwitcher(
            duration: duration,
            layoutBuilder: uniqueKeysLayout(),
            child: FittedBox(
              key: ValueKey(title),
              fit: BoxFit.scaleDown,
              child: Text(
                title,
                maxLines: 1,
                style: text.headlineLarge?.copyWith(
                  color: SpectrumSheet.ink,
                  fontSize: 64,
                  letterSpacing: -2.4,
                  height: 1.08,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        AnimatedSwitcher(
          duration: duration,
          layoutBuilder: uniqueKeysLayout(),
          child: largerText
              ? Wrap(
                  key: ValueKey(phase),
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        dot,
                        const SizedBox(width: 8),
                        Flexible(child: status),
                      ],
                    ),
                    if (timer != null) timer,
                  ],
                )
              : FittedBox(
                  key: ValueKey(phase),
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [dot, const SizedBox(width: 8), status, if (timer != null) timer],
                  ),
                ),
        ),
      ],
    );
  }
}

/// The dark face and rim stay in place while the light and glyph change.
class _EclipseDisc extends HookWidget {
  const _EclipseDisc({required this.phase, required this.busy, required this.reduceMotion, required this.child});

  final _EclipsePhase phase;
  final bool busy;
  final bool reduceMotion;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final clock = useAnimationController(duration: const Duration(milliseconds: 1550));
    final lifecycle = useAppLifecycleState();
    final moving =
        busy &&
        !reduceMotion &&
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.isCurrentOf(context) ?? true) &&
        (lifecycle == null || lifecycle == AppLifecycleState.resumed);
    useEffect(() {
      if (moving) {
        clock.repeat();
      } else {
        clock.stop();
      }
      return null;
    }, [moving]);
    final lightTarget = switch (phase) {
      _EclipsePhase.connected => 1.0,
      _EclipsePhase.error => 0.45,
      _ => 0.0,
    };
    return TweenAnimationBuilder<double>(
      tween: Tween(end: lightTarget),
      duration: reduceMotion ? Duration.zero : _homeTransition,
      child: child,
      builder: (context, light, child) => CustomPaint(
        painter: _EclipseFace(light: light, busy: busy, clock: clock),
        child: child,
      ),
    );
  }
}

class _EclipseFace extends CustomPainter {
  _EclipseFace({required this.light, required this.busy, required this.clock}) : super(repaint: clock);

  final double light;
  final bool busy;
  final Animation<double> clock;
  static const _sweepColor = Color(0xFFFF99C7);

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2;
    final face = Rect.fromCircle(center: center, radius: radius);
    final haloRadius = radius * (1.28 + 0.34 * light);
    final haloCenter = center + const Offset(0, 12);
    final ambient = ui.Gradient.radial(
      haloCenter,
      haloRadius,
      [
        Color.lerp(const Color(0x55010119), const Color(0x66FA428A), light)!,
        Color.lerp(const Color(0x22010119), const Color(0x28FA428A), light)!,
        const Color(0x00000000),
      ],
      const [0.0, 0.55, 1.0],
    );
    canvas.drawCircle(haloCenter, haloRadius, Paint()..shader = ambient);
    ambient.dispose();
    final faceGradient = const LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [Color(0xFF191622), Color(0xFF100C17), Color(0xFF1B1020)],
    ).createShader(face);
    canvas.drawCircle(center, radius, Paint()..shader = faceGradient);
    faceGradient.dispose();

    final glow = ui.Gradient.radial(
      center + Offset(-radius * .33, radius * 1.25),
      radius * 2.13,
      [
        const Color(0xFFFF9D96).withValues(alpha: .10 + .73 * light),
        const Color(0x50EF5590).withValues(alpha: .03 + .23 * light),
        const Color(0x00FF64AC),
      ],
      [0, .5, 1],
    );
    canvas.drawCircle(center, radius, Paint()..shader = glow);
    glow.dispose();

    const dim = [Color(0xFF524E60), Color(0xFF64566B), Color(0xFF64566B), Color(0xFF99748A), Color(0xFF99748A)];
    const bright = [Color(0xFF817EA5), Color(0x84897FE0), Color(0xFFB4A5FF), Color(0xFFFF85C4), Color(0xFFFFEBCE)];
    final rim = ui.Gradient.linear(
      center + Offset(radius * .60, -radius * .91),
      center + Offset(-radius * .54, radius * .90),
      [for (var i = 0; i < dim.length; i++) Color.lerp(dim[i], bright[i], light)!],
      [0, .25, .5, .75, 1],
    );
    canvas.drawCircle(
      center,
      radius - .8,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2 + .45 * light
        ..shader = rim,
    );
    rim.dispose();
    if (busy) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius + 7),
        -math.pi / 2 + clock.value * 2 * math.pi,
        3.67,
        false,
        Paint()
          ..color = _sweepColor
          ..strokeCap = StrokeCap.round
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.7,
      );
    }
  }

  @override
  bool shouldRepaint(_EclipseFace oldDelegate) =>
      light != oldDelegate.light || busy != oldDelegate.busy || clock != oldDelegate.clock;
}

class _HomeCards extends StatelessWidget {
  const _HomeCards({required this.look, required this.location, required this.subscription});

  final _HomeAppearance look;
  final Widget location;
  final Widget subscription;

  @override
  Widget build(BuildContext context) {
    if (look.eclipse) {
      Widget card(Widget child) => Material(
        color: look.panel,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: const BorderSide(color: Color(0x18FFFFFF)),
        ),
        clipBehavior: Clip.antiAlias,
        child: child,
      );
      return Column(children: [card(location), const SizedBox(height: 10), card(subscription)]);
    }
    return _HomeGlass(
      look: look,
      radius: 32,
      panel: true,
      child: Column(
        children: [
          location,
          Divider(height: 1, indent: 58, endIndent: 19, color: look.edge),
          subscription,
        ],
      ),
    );
  }
}
