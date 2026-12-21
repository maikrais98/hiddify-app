import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/model/constants.dart';
import 'package:hiddify/features/simple/simple_label.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart' show Intl, NumberFormat;
import 'package:material_ui/material_ui.dart';

enum SimpleLatencyBand { unmeasured, fast, moderate, slow, timeout }

SimpleLatencyBand simpleLatencyBand(int? delayMs) => switch (delayMs) {
  null || 0 => SimpleLatencyBand.unmeasured,
  final delay when !ConnectionConst.isValidDelay(delay) => SimpleLatencyBand.timeout,
  < 800 => SimpleLatencyBand.fast,
  < 1500 => SimpleLatencyBand.moderate,
  _ => SimpleLatencyBand.slow,
};

int simpleLatencyBarCount(int? delayMs) => switch (simpleLatencyBand(delayMs)) {
  SimpleLatencyBand.unmeasured || SimpleLatencyBand.timeout => 0,
  SimpleLatencyBand.fast => delayMs! < 300 ? 3 : 2,
  _ => 1,
};

/// The core's most recent URL test in milliseconds. Use null or zero before a
/// measurement. Negative values and the core's timeout sentinel show a timeout.
class SimpleLatency extends ConsumerWidget {
  const SimpleLatency({super.key, required this.delayMs, this.showBars = true});

  final int? delayMs;
  final bool showBars;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final theme = Theme.of(context);
    final light = theme.brightness == Brightness.light;
    final muted = theme.colorScheme.onSurfaceVariant;
    final band = simpleLatencyBand(delayMs);
    final color = switch (band) {
      SimpleLatencyBand.fast => light ? const Color(0xFF426F14) : const Color(0xFF91CA4F),
      SimpleLatencyBand.moderate => light ? const Color(0xFF985000) : const Color(0xFFFFA226),
      SimpleLatencyBand.slow || SimpleLatencyBand.timeout => light ? const Color(0xFFAB282D) : const Color(0xFFFF7A7A),
      SimpleLatencyBand.unmeasured => muted,
    };
    final locale = Intl.verifiedLocale(t.$meta.locale.languageCode, NumberFormat.localeExists, onFailure: (_) => 'en');
    final visual = switch (band) {
      SimpleLatencyBand.unmeasured => '—',
      SimpleLatencyBand.timeout => t.common.timeout,
      _ => t.pages.proxies.delay.value(delay: NumberFormat.decimalPattern(locale).format(delayMs)),
    };
    final spoken = switch (band) {
      SimpleLatencyBand.unmeasured => t.pages.settings.general.interfaceMode.latencyUnmeasured,
      SimpleLatencyBand.timeout => t.pages.proxies.delay.timeout,
      _ => visual,
    };
    final litBars = simpleLatencyBarCount(delayMs);
    return Semantics(
      label: spoken,
      excludeSemantics: true,
      child: Wrap(
        spacing: 7,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          SimpleLabel(visual.replaceAll(' ', '\u00A0'), style: theme.textTheme.labelLarge?.copyWith(color: color)),
          if (showBars)
            Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              textDirection: TextDirection.ltr,
              spacing: 2,
              children: [
                for (final (index, height) in const [5.0, 9.0, 13.0].indexed)
                  Container(
                    width: 3,
                    height: height,
                    decoration: BoxDecoration(
                      color: index < litBars ? color : muted.withValues(alpha: .38),
                      borderRadius: BorderRadius.circular(1.5),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
