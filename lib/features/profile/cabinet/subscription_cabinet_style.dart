part of 'subscription_cabinet.dart';

const _cabinetInset = 24.0;

class _CabinetStyle {
  const _CabinetStyle({required this.dark, required this.opaque});

  factory _CabinetStyle.of(BuildContext context) => _CabinetStyle(
    dark: Theme.of(context).brightness == Brightness.dark,
    opaque: BlizzardEnvironment.opaqueOf(context),
  );

  final bool dark;
  final bool opaque;

  Color get background => dark ? const Color(0xFF07121F) : const Color(0xFFF3F8F8);
  Color get foreground => dark ? const Color(0xFFF2F6F5) : const Color(0xFF10232B);
  Color get muted => dark ? const Color(0xFFDCE7EB) : const Color(0xFF435963);
  Color get accent => dark ? const Color(0xFF8DDED8) : const Color(0xFF086962);
  Color get outline => dark ? const Color(0x94C8F1ED) : const Color(0xFF678984);
  Color get control => dark ? const Color(0x3336505E) : const Color(0xFFFDFEFE);
  Color get notice => dark ? const Color(0xFF122936) : const Color(0xFFE0EEEC);
  Color get track => dark ? const Color(0x52FFFFFF) : const Color(0xFFD3E4E3);

  TextStyle get heading =>
      TextStyle(color: foreground, fontSize: 32, fontWeight: FontWeight.w500, height: 1.18, letterSpacing: -.64);
  TextStyle get plan => TextStyle(color: foreground, fontSize: 20, fontWeight: FontWeight.w500, height: 1.2);
  TextStyle get body => TextStyle(color: foreground, fontSize: 16, height: 1.4);
  TextStyle get caption => TextStyle(color: muted, fontSize: 13, height: 1.35);
  TextStyle get unlimited => heading.copyWith(fontSize: 40);
  TextStyle get balance => heading.copyWith(fontSize: 63, letterSpacing: -1.9);
  TextStyle get unit => plan.copyWith(fontSize: 24, letterSpacing: 0);
}

class _CabinetBackdrop extends StatelessWidget {
  const _CabinetBackdrop();

  // The reference places the aurora art in a tall layer behind the viewport.
  static const _artRatio = 1193 / 393;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Center(
      child: ConstrainedBox(
        constraints: BottomSheetConst.boxConstraints,
        child: LayoutBuilder(
          builder: (context, constraints) => Stack(
            fit: StackFit.expand,
            children: [
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: constraints.maxWidth * _artRatio,
                child: Image.asset('assets/images/luma_aurora_popup.png', fit: BoxFit.fill),
              ),
              // Keep small text legible over the brightest part of the art.
              const ColoredBox(color: Color(0x6307121F)),
              SvgPicture.asset(blizzardAuroraStarsAsset, fit: BoxFit.cover, alignment: Alignment.topCenter),
            ],
          ),
        ),
      ),
    ),
  );
}

class _CabinetHeader extends StatelessWidget {
  const _CabinetHeader({required this.style, required this.label});

  final _CabinetStyle style;
  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.fromSTEB(_cabinetInset, 5, 12, 8),
    child: Row(
      children: [
        Text('luma', style: style.heading.copyWith(fontSize: 28), textScaler: TextScaler.noScaling),
        const SizedBox(width: 12),
        Expanded(
          child: Text(label, style: style.caption, textAlign: TextAlign.end),
        ),
        const SizedBox(width: 4),
        CloseButton(color: style.foreground),
      ],
    ),
  );
}

class _CabinetButton extends StatelessWidget {
  const _CabinetButton({
    required this.cabinetStyle,
    required this.label,
    required this.onPressed,
    this.leading,
    this.primary = false,
    this.live = false,
  });

  final _CabinetStyle cabinetStyle;
  final String label;
  final VoidCallback? onPressed;
  final Widget? leading;
  final bool primary;
  final bool live;

  @override
  Widget build(BuildContext context) {
    final style = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size.fromHeight(52)),
      padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 20, vertical: 12)),
      textStyle: WidgetStatePropertyAll(cabinetStyle.body.copyWith(fontWeight: FontWeight.w600)),
      foregroundColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.disabled)
            ? cabinetStyle.muted
            : primary
            ? (cabinetStyle.dark ? cabinetStyle.background : Colors.white)
            : cabinetStyle.foreground,
      ),
      backgroundColor: WidgetStatePropertyAll(primary ? cabinetStyle.accent : cabinetStyle.control),
      side: primary ? null : WidgetStatePropertyAll(BorderSide(color: cabinetStyle.outline)),
      shape: const WidgetStatePropertyAll(StadiumBorder()),
    );
    final text = Text(label, textAlign: TextAlign.center, style: const TextStyle(fontFamily: FontFamily.hiddify));
    final child = leading == null
        ? text
        : Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              leading!,
              const SizedBox(width: 8),
              Flexible(child: text),
            ],
          );
    return Semantics(
      liveRegion: live,
      child: primary
          ? FilledButton(onPressed: onPressed, style: style, child: child)
          : OutlinedButton(onPressed: onPressed, style: style, child: child),
    );
  }
}

class _CabinetNotice extends StatelessWidget {
  const _CabinetNotice({required this.style, required this.title, this.detail, this.live = false});

  final _CabinetStyle style;
  final String title;
  final String? detail;
  final bool live;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: live,
    child: DecoratedBox(
      decoration: BoxDecoration(color: style.notice, borderRadius: BorderRadius.circular(18)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: style.body.copyWith(fontWeight: FontWeight.w600)),
            if (detail case final description?) ...[const SizedBox(height: 8), Text(description, style: style.caption)],
          ],
        ),
      ),
    ),
  );
}

class _CabinetMessage extends StatelessWidget {
  const _CabinetMessage({required this.style, required this.title, this.icon, this.detail, this.action});

  final _CabinetStyle style;
  final String title;
  final IconData? icon;
  final String? detail;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 42),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: DecoratedBox(
            decoration: BoxDecoration(color: style.control, borderRadius: BorderRadius.circular(24)),
            child: SizedBox.square(
              dimension: 64,
              child: Center(
                child: icon == null
                    ? SizedBox.square(
                        dimension: 28,
                        child: CircularProgressIndicator(color: style.accent, strokeWidth: 2),
                      )
                    : Icon(icon, size: 28, color: style.accent),
              ),
            ),
          ),
        ),
        const SizedBox(height: 18),
        Semantics(header: true, liveRegion: true, child: SimpleLabel(title, style: style.heading)),
        if (detail case final description?) ...[
          const SizedBox(height: 16),
          Text(description, style: style.body.copyWith(color: style.muted)),
        ],
        if (action case final button?) ...[const SizedBox(height: 24), button],
      ],
    ),
  );
}
