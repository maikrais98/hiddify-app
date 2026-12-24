import 'dart:math' as math;
import 'dart:ui' as ui show BlurStyle, MaskFilter;

import 'package:flutter/services.dart';

import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hiddify/core/haptic/haptic_service.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/model/constants.dart';
import 'package:hiddify/core/model/trusted_links.dart';
import 'package:hiddify/core/router/dialog/dialog_notifier.dart';
import 'package:hiddify/core/theme/app_theme.dart';
import 'package:hiddify/core/theme/blizzard_theme.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_environment.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_presentation.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_sheet.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_toolbar.dart';
import 'package:hiddify/features/profile/cabinet/simple_subscription_data.dart';
import 'package:hiddify/features/profile/cabinet/subscription_cabinet_data.dart';
import 'package:hiddify/features/profile/cabinet/subscription_cabinet_traffic.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hiddify/features/profile/notifier/profile_notifier.dart';
import 'package:hiddify/features/profile/notifier/profiles_update_run.dart';
import 'package:hiddify/features/profile/overview/profiles_notifier.dart';
import 'package:hiddify/features/settings/overview/sections/subscription_page.dart';
import 'package:hiddify/features/simple/simple_label.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

part 'simple_subscription_art.dart';
part 'simple_subscription_picker.dart';
part 'subscription_cabinet_style.dart';

const _statsInset = 22.0;

final _serverCountProvider = FutureProvider.autoDispose.family<int?, ProfileEntity>((ref, profile) async {
  try {
    final config = await ref.read(profilesNotifierProvider.notifier).rawConfig(profile);
    return cabinetServerCount(config);
  } catch (_) {
    return null;
  }
});

class SimpleSubscriptionPage extends HookConsumerWidget {
  const SimpleSubscriptionPage({super.key, this.profileId, this.showManagement = false});

  final String? profileId;
  final bool showManagement;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final cabinet = t.pages.profiles.cabinet;
    final style = _StatsStyle(BlizzardEligibility.designOf(context));
    final source = ref.watch(profilesNotifierProvider);
    final profiles = source.value ?? const <ProfileEntity>[];
    final entries = cabinetStatsEntries(profiles, t);
    final initial = useRef(profileId);
    final picked = useState<String?>(null);
    final updateResults = useState(<String, bool>{});
    final scroll = useScrollController(keepScrollOffset: false);
    initial.value ??= (profiles.where((profile) => profile.active).firstOrNull ?? profiles.firstOrNull)?.id;
    final id = picked.value ?? initial.value;
    final entry = entries.where((entry) => entry.profile.id == id).firstOrNull;

    Future<void> pick() async {
      final selected = await _showStatsPicker(context, style: style, selected: id);
      if (!context.mounted || selected == null || selected == id) return;
      if (scroll.hasClients) scroll.jumpTo(0);
      picked.value = selected;
      ref.read(hapticServiceProvider.notifier).selectionClick();
    }

    Future<void> refresh(RemoteProfileEntity profile) async {
      final update = updateProfileNotifierProvider(profile.id);
      if (ref.read(update).isLoading || ref.read(profilesUpdateRunProvider)?.finished == false) return;
      updateResults.value = {...updateResults.value}..remove(profile.id);
      final keep = ref.listenManual(update, (_, _) {});
      try {
        await ref.read(update.notifier).updateProfile(profile, reportResult: false);
        if (context.mounted) {
          final status = ref.read(update);
          updateResults.value = {...updateResults.value, profile.id: !status.hasError && status.value != null};
        }
      } catch (_) {
        if (context.mounted) updateResults.value = {...updateResults.value, profile.id: false};
      } finally {
        keep.close();
      }
    }

    final content = source.when(
      skipLoadingOnRefresh: !showManagement,
      data: (_) => [
        if (entries.isNotEmpty)
          _StatsSelector(
            style: style,
            label: entry?.title ?? cabinet.stats.pickerTitle,
            onPressed: entries.length > 1 || entry == null ? pick : null,
          ),
        if (entry != null) ...[
          const SizedBox(height: 18),
          _StatsDetails(key: ValueKey(entry.profile.id), profile: entry.profile, t: t, style: style),
          if (showManagement) ...[
            const SizedBox(height: 20),
            _StatsManagement(
              key: ValueKey('management_${entry.profile.id}'),
              profile: entry.profile,
              style: style,
              updateResult: updateResults.value[entry.profile.id],
              onRefresh: refresh,
            ),
          ],
        ] else
          _StatsMessage(
            style: style,
            text: id == null ? cabinet.noSubscription : cabinet.removed,
            icon: id == null ? Icons.layers_outlined : Icons.link_off_rounded,
          ),
        if (showManagement && entries.isEmpty && id == null)
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(t.pages.home.addSubscription)),
      ],
      error: (_, _) => [
        _StatsMessage(style: style, text: cabinet.loadFailed, icon: Icons.error_outline_rounded),
        if (showManagement)
          FilledButton(onPressed: () => ref.invalidate(profilesNotifierProvider), child: Text(cabinet.retry)),
      ],
      loading: () => [_StatsMessage(style: style, text: cabinet.loading)],
    );

    final scrollHeader = MediaQuery.textScalerOf(context).scale(16) > 21 || MediaQuery.sizeOf(context).height < 400;
    Widget heading(double side) => Padding(
      padding: EdgeInsets.fromLTRB(side, 10, side, 24),
      child: Row(
        children: [
          Expanded(
            child: Semantics(header: true, child: SimpleLabel(cabinet.heading, style: style.heading)),
          ),
          const SizedBox(width: 12),
          _StatsClose(style: style),
        ],
      ),
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        // Search belongs to the modal, which handles the keyboard inset itself.
        resizeToAvoidBottomInset: false,
        backgroundColor: style.design.background,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: BottomSheetConst.boxConstraints,
              child: Column(
                children: [
                  if (!scrollHeader) heading(_statsInset),
                  Expanded(
                    child: ListView(
                      key: const ValueKey('simple_subscription_scroll'),
                      controller: scroll,
                      padding: const EdgeInsets.fromLTRB(_statsInset, 0, _statsInset, 24),
                      children: [if (scrollHeader) heading(0), ...content],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StatsDetails extends ConsumerWidget {
  const _StatsDetails({super.key, required this.profile, required this.t, required this.style});

  final ProfileEntity profile;
  final Translations t;
  final _StatsStyle style;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = DateTime.now();
    final stats = t.pages.profiles.cabinet.stats;
    final cabinet = t.pages.profiles.cabinet;
    final data = cabinetStatsData(profile);
    final status = data.statusAt(now);
    final expired = status == SubscriptionCabinetStatus.expired;
    final expiration = data.expires?.toLocal();
    final days = cabinetDaysLeft(expiration, now);
    final serverCount = ref.watch(_serverCountProvider(profile)).asData?.value;
    final limit = data.limit;
    final remaining = expired ? null : data.remaining;
    final unlimited = !expired && data.unlimited;
    final ratio = remaining == null || limit == null ? null : remaining / limit;
    // Compare bytes before rounding the display. Avoid overflowing large quotas.
    final low = remaining != null && limit != null && remaining <= (limit - 1) ~/ 10;
    final color = low ? _StatsStyle.lowTraffic : _StatsStyle.available;
    final amount = switch (remaining) {
      _ when expired => stats.trafficInactive,
      _ when unlimited => stats.noLimit,
      null => stats.noData,
      final bytes => formatCabinetTraffic(bytes, t, zeroUnitFrom: limit),
    };
    final localeName = Intl.verifiedLocale(
      t.$meta.locale.flutterLocale.toLanguageTag(),
      DateFormat.localeExists,
      onFailure: (_) => 'en',
    );
    final date = DateFormat.yMMMMd(localeName);
    final updatedAt = profile.lastUpdate.toLocal();
    final material = MaterialLocalizations.of(context);
    final time = material.formatTimeOfDay(
      TimeOfDay.fromDateTime(updatedAt),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    final updated = DateUtils.isSameDay(now, updatedAt)
        ? stats.updatedToday(time: time)
        : '${date.format(updatedAt)} · $time';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ExpiryCard(
          key: ValueKey('simple_subscription_card_${style.design.name}'),
          style: style,
          label: days != null
              ? stats.timeLeft
              : expired
              ? t.pages.settings.general.interfaceMode.subscription
              : stats.validity,
          word: expired
              ? cabinet.expired
              : data.noExpiry
              ? stats.perpetual
              : stats.noData,
          number: days == null ? null : material.formatDecimal(days),
          unit: days == null ? null : stats.dayUnit(count: days),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 35, 2, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _StatsPair(
                label: expired ? t.components.stats.traffic : cabinet.trafficLeft,
                value: limit == null || expired ? null : stats.trafficLimit(amount: formatCabinetTraffic(limit, t)),
                style: style,
                mutedValue: true,
              ),
              const SizedBox(height: 10),
              OverflowBar(
                alignment: MainAxisAlignment.spaceBetween,
                spacing: 10,
                overflowSpacing: 4,
                children: [
                  Text(
                    amount,
                    key: const ValueKey('simple_subscription_traffic_amount'),
                    style: style.label.copyWith(
                      fontSize: remaining == null && !unlimited ? 24 : 38,
                      color: remaining == null && !unlimited ? _StatsStyle.muted : color,
                      letterSpacing: -.9,
                    ),
                  ),
                  if (ratio != null)
                    Text(
                      remaining == 0
                          ? cabinet.exhausted
                          : low
                          ? stats.lowTraffic
                          : NumberFormat.percentPattern(localeName).format(ratio),
                      style: style.caption.copyWith(color: low ? color : _StatsStyle.muted),
                    ),
                ],
              ),
              const SizedBox(height: 18),
              if (ratio != null)
                LinearProgressIndicator(
                  key: const ValueKey('simple_subscription_traffic_progress'),
                  value: ratio,
                  minHeight: 6,
                  borderRadius: BorderRadius.circular(3),
                  color: color,
                  backgroundColor: style.search,
                  semanticsLabel: cabinet.trafficLeft,
                  // Default whole-percent rounding can announce 10% during a low-traffic warning.
                  semanticsValue: low && ratio > 0 ? '${(ratio * 1000).floor() / 10}%' : null,
                )
              else
                Divider(color: style.separator, height: 1),
              if (expiration != null)
                _StatsDetailRow(
                  label: expired ? cabinet.expired : stats.validUntil,
                  value: date.format(expiration),
                  style: style,
                  warning: expired,
                ),
              if (serverCount != null)
                _StatsDetailRow(label: stats.servers, value: material.formatDecimal(serverCount), style: style),
              _StatsDetailRow(label: stats.updated, value: updated, style: style, last: true),
            ],
          ),
        ),
      ],
    );
  }
}

class _StatsPair extends StatelessWidget {
  const _StatsPair({
    required this.label,
    required this.style,
    this.value,
    this.mutedValue = false,
    this.warning = false,
  });

  final String label;
  final String? value;
  final _StatsStyle style;
  final bool mutedValue;
  final bool warning;

  @override
  Widget build(BuildContext context) => OverflowBar(
    alignment: MainAxisAlignment.spaceBetween,
    spacing: 10,
    overflowSpacing: 4,
    children: [
      Text(label, style: style.caption),
      if (value case final content?)
        Text(
          content,
          style: mutedValue
              ? style.caption
              : style.label.copyWith(color: warning ? _StatsStyle.warning : _StatsStyle.ink),
        ),
    ],
  );
}

class _StatsDetailRow extends StatelessWidget {
  const _StatsDetailRow({
    required this.label,
    required this.value,
    required this.style,
    this.warning = false,
    this.last = false,
  });

  final String label;
  final String value;
  final _StatsStyle style;
  final bool warning;
  final bool last;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 17),
        child: _StatsPair(label: label, value: value, style: style, warning: warning),
      ),
      if (!last) Divider(color: style.separator, height: 1),
    ],
  );
}

class _StatsMessage extends StatelessWidget {
  const _StatsMessage({required this.style, required this.text, this.icon});

  final _StatsStyle style;
  final String text;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 12),
    child: Semantics(
      liveRegion: true,
      child: Column(
        children: [
          if (icon case final symbol?)
            Icon(symbol, color: style.design.accent, size: 32)
          else
            CircularProgressIndicator(color: style.design.accent),
          const SizedBox(height: 14),
          Text(text, style: style.label, textAlign: TextAlign.center),
        ],
      ),
    ),
  );
}

class _StatsStyle {
  const _StatsStyle(this.design);

  final LumaDesign design;
  static const ink = Color(0xFFF7F9FA);
  static const muted = Color(0xFFB6C2CC);
  static const available = Color(0xFF63DFAB);
  static const lowTraffic = Color(0xFFFF797F);
  static const warning = Color(0xFFFFC782);

  Color get panel => switch (design) {
    LumaDesign.aurora => const Color(0xFF142331),
    LumaDesign.spectrum => LumaDesign.spectrum.panel,
    LumaDesign.orbit => const Color(0xFF121B21),
  };
  Color get search => switch (design) {
    LumaDesign.aurora => const Color(0xFF20313F),
    LumaDesign.spectrum => LumaDesign.spectrum.control,
    LumaDesign.orbit => const Color(0xFF1E3034),
  };
  Color get separator => const Color(0x24FFFFFF);
  TextStyle get heading => const TextStyle(
    fontFamily: 'Onest',
    fontFamilyFallback: AppTheme.fontFamilyFallback,
    color: ink,
    fontSize: 32,
    fontWeight: FontWeight.w600,
    height: 1.18,
    letterSpacing: -1,
  );
  TextStyle get label => const TextStyle(
    fontFamily: 'Onest',
    fontFamilyFallback: AppTheme.fontFamilyFallback,
    color: ink,
    fontSize: 17,
    fontWeight: FontWeight.w600,
    height: 1.28,
  );
  TextStyle get caption => const TextStyle(
    fontFamily: 'Onest',
    fontFamilyFallback: AppTheme.fontFamilyFallback,
    color: muted,
    fontSize: 15,
    height: 1.3,
  );
}
