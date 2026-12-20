import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/preferences/general_preferences.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:hiddify/features/home/orbit/design_scene.dart';
import 'package:hiddify/features/home/orbit/orbit_city.dart';
import 'package:hiddify/features/proxy/active/active_proxy_delay_indicator.dart';
import 'package:hiddify/features/proxy/active/active_proxy_notifier.dart';
import 'package:hiddify/features/proxy/model/proxy_entity.dart';
import 'package:hiddify/features/stats/notifier/stats_notifier.dart';
import 'package:hiddify/hiddifycore/core_interface/core_interface_mobile.dart';
import 'package:hiddify/utils/number_formatters.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Both designs use the same connection actions (including the guarded hold)
/// and live outbound as the original Home screen.
class DesignConnection extends ConsumerWidget {
  const DesignConnection({
    super.key,
    required this.design,
    required this.status,
    required this.connected,
    required this.action,
    required this.details,
  });
  final LumaDesign design;
  final String status;
  final bool connected;
  final Widget action;
  final Widget details;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final orbit = design == LumaDesign.orbit;
    final labels = ref.watch(translationsProvider).requireValue.pages.settings.general.design;
    final origin = ref.watch(orbitOriginProvider);
    final card = connected ? ref.watch(activeProxyCardProvider) : null;
    final lastHop = card?.chain.isExtraSecurity() == true ? card?.hop : card?.server;
    final destination = lastHop == null
        ? null
        : OrbitCity.exit(lastHop.ipinfo, ref.watch(orbitCitiesProvider).value ?? const []);
    final target = destination?.label(context) ?? card?.server.name;
    final theme = Theme.of(context);
    final scene = DesignScene(
      design: design,
      origin: origin,
      destination: destination,
      reduceMotion: ref.watch(Preferences.reduceAnimations),
    );
    final compact = MediaQuery.textScalerOf(context).scale(16) > 20;
    final alignment = orbit ? CrossAxisAlignment.center : CrossAxisAlignment.start;
    final indicator = connected ? design.accent : theme.colorScheme.onSurfaceVariant;
    final statusLine = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.circle, size: 10, color: indicator),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            status,
            style: theme.textTheme.titleSmall?.copyWith(color: orbit ? indicator : BlizzardPalette.primary),
          ),
        ),
      ],
    );
    return Column(
      crossAxisAlignment: alignment,
      children: [
        Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: statusLine),
        if (!orbit && target != null && target.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
            child: Text(
              target,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.headlineLarge?.copyWith(
                color: const Color(0xFFFFF8EE),
                fontSize: compact
                    ? 26
                    : target.length <= 9
                    ? 56
                    : 34,
                height: 1.04,
                letterSpacing: -1.3,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        if (orbit && connected) ...[const _SessionTime(large: true), const _Rates()],
        if (orbit) ...[
          AspectRatio(aspectRatio: 1.56, child: scene),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Column(
              children: [
                Tooltip(
                  message: labels.routeHint,
                  child: Semantics(
                    hint: labels.routeHint,
                    child: Text(
                      destination == null
                          ? '${labels.origin} · ${origin.label(context)}'
                          : '${origin.label(context)} → ${destination.label(context)}',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleSmall,
                    ),
                  ),
                ),
                if (connected && destination == null)
                  Text(labels.unknownExit, style: theme.textTheme.bodySmall, textAlign: TextAlign.center),
                if (connected) const ActiveProxyDelayIndicator(),
                const SizedBox(height: 12),
                action,
              ],
            ),
          ),
        ] else ...[
          ConstrainedBox(
            constraints: BoxConstraints(
              minWidth: double.infinity,
              minHeight: MediaQuery.sizeOf(context).width.clamp(280, 480) * .56,
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned.fill(child: scene),
                Padding(padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32), child: action),
              ],
            ),
          ),
          if (connected)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Wrap(
                spacing: 36,
                runSpacing: 10,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(labels.session, style: theme.textTheme.bodySmall),
                      ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 44),
                        child: const Center(widthFactor: 1, child: _SessionTime()),
                      ),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(labels.latency, style: theme.textTheme.bodySmall),
                      const ActiveProxyDelayIndicator(inline: true),
                    ],
                  ),
                ],
              ),
            ),
        ],
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Center(child: details),
        ),
      ],
    );
  }
}

class _Rates extends ConsumerWidget {
  const _Rates();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref.watch(statsNotifierProvider).value;
    if (info == null || !info.trafficAvailable) return const SizedBox.shrink();
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 18,
      children: [Text('↓ ${info.downlink.toInt().speed()}'), Text('↑ ${info.uplink.toInt().speed()}')],
    );
  }
}

Future<DateTime?> _sessionStart() async {
  try {
    final time = await CoreInterfaceMobile.methodChannel.invokeMethod<int>('vpn_connected_since');
    return time == null ? null : DateTime.fromMillisecondsSinceEpoch(time);
  } on MissingPluginException {
    return null;
  } on PlatformException {
    return null;
  }
}

class _SessionTime extends HookWidget {
  const _SessionTime({this.large = false});
  final bool large;
  @override
  Widget build(BuildContext context) {
    final active = TickerMode.valuesOf(context).enabled && ModalRoute.isCurrentOf(context) != false;
    final lifecycle = useAppLifecycleState();
    final live = active && (lifecycle == null || lifecycle == AppLifecycleState.resumed);
    final start = useFuture(
      useMemoized(() => live ? _sessionStart() : Future<DateTime?>.value(), [live]),
      preserveState: false,
    ).data;
    final now = useState(DateTime.now());
    useEffect(() {
      if (start == null) return null;
      final timer = Timer.periodic(const Duration(seconds: 1), (_) => now.value = DateTime.now());
      return timer.cancel;
    }, [start]);
    final elapsed = start == null ? null : now.value.difference(start);
    String two(int n) => n.toString().padLeft(2, '0');
    final value = elapsed == null || elapsed.isNegative
        ? '—'
        : '${two(elapsed.inHours)}:${two(elapsed.inMinutes % 60)}:${two(elapsed.inSeconds % 60)}';
    return Text(
      value,
      style: Theme.of(context).textTheme.headlineMedium?.copyWith(
        fontSize: large ? 40 : 26,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}
