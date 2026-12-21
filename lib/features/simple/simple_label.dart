import 'package:material_ui/material_ui.dart';

/// Keep short interface labels legible at accessibility sizes. Wrap words before
/// scaling a single oversized word. Never shrink an entire user-provided name.
class SimpleLabel extends StatelessWidget {
  const SimpleLabel(this.text, {super.key, this.style, this.center = false});
  final String text;
  final TextStyle? style;
  final bool center;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    // Let the paragraph's bidi layout keep words in order on RTL screens.
    if (scaler.scale(16) <= 21 || text.isEmpty || Directionality.of(context) == TextDirection.rtl) {
      return Text(text, style: style, textAlign: center ? TextAlign.center : null);
    }
    final font = style?.fontSize ?? DefaultTextStyle.of(context).style.fontSize ?? 16;
    final size = scaler.scale(font);
    return Semantics(
      label: text,
      excludeSemantics: true,
      child: Wrap(
        alignment: center ? WrapAlignment.center : WrapAlignment.start,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: size * .25,
        children: [
          for (final word in text.split(RegExp(r'[ \t\n\r]+')).where((word) => word.isNotEmpty))
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(word, style: style, maxLines: 1, softWrap: false),
            ),
        ],
      ),
    );
  }
}
