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

  Color get background => showScene ? design.background : colors.surface;
  Color get ink => showScene ? BlizzardPalette.primary : colors.onSurface;
  Color get muted => showScene ? BlizzardPalette.secondary : colors.onSurfaceVariant;
  Color get accent => showScene ? design.accent : colors.primary;
  Color get onAccent => showScene ? design.background : colors.onPrimary;
  Color get warning => showScene ? BlizzardPalette.warning : colors.error;
  Color get panel => showScene ? design.panel : colors.surfaceContainerHigh;
  Color get edge => showScene ? Colors.white.withValues(alpha: .17) : colors.outlineVariant;
  Color get glass => showScene ? panel.withValues(alpha: .47) : colors.surfaceContainerHigh;
}

class _HomeBackdrop extends StatelessWidget {
  const _HomeBackdrop({
    required this.look,
    required this.reduceMotion,
    required this.quiet,
    required this.origin,
    required this.destination,
  });

  final _HomeAppearance look;
  final bool reduceMotion;
  final bool quiet;
  final OrbitCity origin;
  final OrbitCity? destination;

  @override
  Widget build(BuildContext context) {
    final aurora = look.design == LumaDesign.aurora;
    final scene = aurora
        ? BlizzardScene(preset: reduceMotion ? BlizzardParticlePreset.staticHero : BlizzardParticlePreset.quiet)
        : DesignScene(design: look.design, origin: origin, destination: destination, reduceMotion: reduceMotion);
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
  const _HomeHeader({
    required this.look,
    required this.importLabel,
    required this.settingsLabel,
    required this.onImport,
    required this.onSettings,
  });

  final _HomeAppearance look;
  final String importLabel;
  final String settingsLabel;
  final VoidCallback? onImport;
  final VoidCallback onSettings;

  Widget _action(Key key, String label, IconData icon, VoidCallback onPressed) => _HomeGlass(
    look: look,
    radius: BlizzardRadii.pill,
    child: SizedBox.square(
      dimension: BlizzardMetrics.minimumTarget,
      child: IconButton(
        key: key,
        tooltip: label,
        iconSize: 22,
        color: look.ink,
        onPressed: onPressed,
        icon: Icon(icon),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
      child: Row(
        children: [
          const ExcludeSemantics(child: LumaMark(size: 26)),
          const SizedBox(width: 7),
          Expanded(
            child: SimpleLabel(
              Constants.appName,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(color: look.ink, fontWeight: FontWeight.w700),
            ),
          ),
          if (onImport case final onPressed?) ...[
            _action(const ValueKey('simple_import'), importLabel, Icons.add_rounded, onPressed),
            const SizedBox(width: 12),
          ],
          _action(const ValueKey('simple_settings'), settingsLabel, Icons.settings_outlined, onSettings),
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
          child: _HomeGlass(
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
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 6),
                child: SimpleLabel(
                  label,
                  center: true,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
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
  });

  final _HomeAppearance look;
  final Widget icon;
  final String caption;
  final bool showCaption;
  final String value;
  final VoidCallback? onTap;
  final Widget? accessory;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final secondary = theme.textTheme.bodyMedium?.copyWith(color: look.muted);
    final primary = theme.textTheme.titleMedium?.copyWith(color: look.ink, fontWeight: FontWeight.w600);
    final largeText = MediaQuery.textScalerOf(context).scale(16) > 21;
    final detail = accessory;
    return MergeSemantics(
      child: Semantics(
        label: showCaption ? null : caption,
        button: onTap != null,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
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
              style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w600, color: look.ink),
            ),
          ),
          const SizedBox(height: 14),
          SimpleLabel(detail, center: true, style: theme.textTheme.bodyLarge?.copyWith(color: look.muted)),
          SizedBox(height: gap),
          ExcludeSemantics(
            child: Center(
              child: DecoratedBox(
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
  const _HomeSessionTime({required this.label});

  final String label;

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
