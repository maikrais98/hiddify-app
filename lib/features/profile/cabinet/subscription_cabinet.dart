import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/model/constants.dart';
import 'package:hiddify/core/model/trusted_links.dart';
import 'package:hiddify/core/router/bottom_sheets/bottom_sheets_notifier.dart';
import 'package:hiddify/core/router/dialog/dialog_notifier.dart';
import 'package:hiddify/core/router/go_router/helper/active_breakpoint_notifier.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_environment.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_scene.dart';
import 'package:hiddify/features/profile/cabinet/simple_subscription_page.dart';
import 'package:hiddify/features/profile/cabinet/subscription_cabinet_data.dart';
import 'package:hiddify/features/profile/cabinet/subscription_cabinet_traffic.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hiddify/features/profile/notifier/profile_notifier.dart';
import 'package:hiddify/features/profile/notifier/profiles_update_run.dart';
import 'package:hiddify/features/profile/overview/profiles_notifier.dart';
import 'package:hiddify/features/settings/overview/sections/subscription_page.dart';
import 'package:hiddify/features/simple/simple_label.dart';
import 'package:hiddify/gen/fonts.gen.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

part 'subscription_cabinet_style.dart';

bool hasCompactSubscriptionCabinet(BuildContext context) =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS && Breakpoint(context).isMobile();

/// Browse subscriptions without switching the VPN. Simple mode also accepts local profiles.
Future<void> showSubscriptionCabinet(BuildContext context, {ProfileEntity? profile, bool simple = false}) async {
  final cabinet = InheritedTheme.captureAll(
    context,
    simple
        ? SimpleSubscriptionPage(profileId: profile?.id)
        : _SubscriptionCabinet(profileId: profile is RemoteProfileEntity ? profile.id : null),
  );
  final add = await Navigator.of(
    context,
    rootNavigator: true,
  ).push<bool>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => cabinet));
  if (add == true && context.mounted) {
    await ProviderScope.containerOf(
      context,
      listen: false,
    ).read(bottomSheetsNotifierProvider.notifier).showAddProfile();
  }
}

class _SubscriptionCabinet extends HookConsumerWidget {
  const _SubscriptionCabinet({this.profileId});

  final String? profileId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final text = t.pages.profiles.cabinet;
    final style = _CabinetStyle.of(context);
    // Keep the inspected ID stable across refresh, sorting and active-profile changes.
    // The local selection never calls selectActiveProfile or changes the VPN.
    final initial = useRef<String?>(profileId);
    final picked = useState<String?>(null);
    final detailsScroll = useScrollController(keepScrollOffset: false);
    final updateResults = useState(<String, bool>{});
    final source = ref.watch(profilesNotifierProvider);
    final subscriptions =
        source.asData?.value.whereType<RemoteProfileEntity>().toList() ?? const <RemoteProfileEntity>[];
    initial.value ??= (subscriptions.where((p) => p.active).firstOrNull ?? subscriptions.firstOrNull)?.id;
    final id = picked.value ?? initial.value;
    final viewed = subscriptions.where((p) => p.id == id).firstOrNull;

    Future<void> refresh(RemoteProfileEntity profile) async {
      final provider = updateProfileNotifierProvider(profile.id);
      if (ref.read(provider).isLoading || ref.read(profilesUpdateRunProvider)?.finished == false) return;
      updateResults.value = {...updateResults.value}..remove(profile.id);
      final keep = ref.listenManual(provider, (_, _) {});
      try {
        await ref.read(provider.notifier).updateProfile(profile, reportResult: false);
        if (context.mounted) {
          final status = ref.read(provider);
          updateResults.value = {...updateResults.value, profile.id: !status.hasError && status.value != null};
        }
      } catch (_) {
        if (context.mounted) updateResults.value = {...updateResults.value, profile.id: false};
      } finally {
        keep.close();
      }
    }

    final content = source.when(
      skipLoadingOnRefresh: false,
      data: (_) => switch (viewed) {
        final RemoteProfileEntity profile => _SubscriptionDetails(
          key: ValueKey(profile.id),
          profile: profile,
          t: t,
          updateResult: updateResults.value[profile.id],
          onRefresh: () => refresh(profile),
        ),
        _ when id != null => _CabinetMessage(style: style, icon: Icons.link_off_rounded, title: text.removed),
        _ => _CabinetMessage(
          style: style,
          icon: Icons.subscriptions_outlined,
          title: text.noSubscription,
          detail: text.emptyHelp,
          action: _CabinetButton(
            cabinetStyle: style,
            onPressed: () => Navigator.pop(context, true),
            label: t.pages.home.addSubscription,
            primary: true,
          ),
        ),
      },
      error: (_, _) => _CabinetMessage(
        style: style,
        icon: Icons.refresh_rounded,
        title: text.loadFailed,
        detail: text.loadHelp,
        action: _CabinetButton(
          cabinetStyle: style,
          onPressed: () => ref.invalidate(profilesNotifierProvider),
          label: text.retry,
          primary: true,
        ),
      ),
      loading: () => _CabinetMessage(style: style, title: text.loading),
    );
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: style.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: style.background,
        body: Stack(
          fit: StackFit.expand,
          children: [
            if (style.dark && !style.opaque) const _CabinetBackdrop(),
            SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: BottomSheetConst.boxConstraints,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _CabinetHeader(style: style, label: text.account),
                      if (subscriptions.length > 1 || (viewed == null && subscriptions.isNotEmpty))
                        _Services(
                          subscriptions: subscriptions,
                          selected: id,
                          fallback: t.pages.settings.general.interfaceMode.subscription,
                          onSelected: (value) {
                            if (value == id) return;
                            if (detailsScroll.hasClients) detailsScroll.jumpTo(0);
                            picked.value = value;
                          },
                        ),
                      Expanded(
                        child: SingleChildScrollView(
                          key: const ValueKey('subscription_cabinet_scroll'),
                          controller: detailsScroll,
                          padding: const EdgeInsets.fromLTRB(_cabinetInset, 16, _cabinetInset, 24),
                          child: content,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Services extends HookWidget {
  const _Services({
    required this.subscriptions,
    required this.selected,
    required this.fallback,
    required this.onSelected,
  });

  final List<RemoteProfileEntity> subscriptions;
  final String? selected;
  final String fallback;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final style = _CabinetStyle.of(context);
    final scroll = useScrollController();
    final selectedAnchor = useMemoized(GlobalKey.new, [selected]);
    final textScaler = MediaQuery.textScalerOf(context);
    final viewportWidth = MediaQuery.sizeOf(context).width.clamp(0, BottomSheetConst.maxWidth);
    final names = <String, List<String>>{};
    final labels = <String, String>{};
    for (final profile in subscriptions) {
      final label = cabinetProfileName(profile) ?? fallback;
      labels[profile.id] = label;
      (names[label] ??= []).add(profile.id);
    }
    for (final entry in names.entries.where((e) => e.value.length > 1)) {
      entry.value.sort();
      for (final (index, id) in entry.value.indexed) {
        labels[id] = '${index + 1} · ${entry.key}';
      }
    }

    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted || !scroll.hasClients) return;
        if (selectedAnchor.currentContext?.findRenderObject() case final target?) {
          scroll.position.ensureVisible(target, alignment: .5);
        }
      });
      return null;
    }, [selected, viewportWidth, textScaler, Object.hashAll(subscriptions.map((p) => (p.id, labels[p.id])))]);

    return SingleChildScrollView(
      controller: scroll,
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsetsDirectional.fromSTEB(_cabinetInset, 0, 16, 8),
      child: Row(
        children: [
          for (final profile in subscriptions)
            Padding(
              key: profile.id == selected ? selectedAnchor : null,
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: ChoiceChip(
                key: ValueKey('cabinet_service_${profile.id}'),
                selected: profile.id == selected,
                tooltip: labels[profile.id],
                labelStyle: style.caption.copyWith(color: style.foreground),
                checkmarkColor: style.accent,
                backgroundColor: style.control,
                selectedColor: style.accent.withValues(alpha: style.dark ? .24 : .13),
                side: BorderSide(color: profile.id == selected ? style.accent : style.outline),
                shape: const StadiumBorder(),
                label: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: viewportWidth * .66),
                  child: Text(labels[profile.id]!, maxLines: 2, overflow: TextOverflow.ellipsis),
                ),
                onSelected: (_) => onSelected(profile.id),
              ),
            ),
        ],
      ),
    );
  }
}

class _SubscriptionDetails extends HookConsumerWidget {
  const _SubscriptionDetails({
    super.key,
    required this.profile,
    required this.t,
    required this.updateResult,
    required this.onRefresh,
  });

  final RemoteProfileEntity profile;
  final TranslationsEn t;
  final bool? updateResult;
  final VoidCallback onRefresh;

  Future<bool> _confirmAndOpen(WidgetRef ref, Uri uri) async {
    final dialogs = ref.read(dialogNotifierProvider.notifier);
    final text = t.components.subscriptionInfo;
    final confirmed = TrustedLinks.isTrusted(uri.toString())
        ? await dialogs.showConfirmation(
            title: text.openLinkTitle,
            message: uri.host,
            positiveBtnTxt: text.openLinkAction,
          )
        : await dialogs.showUnknownDomainsWarning(url: uri.host);
    if (!confirmed) return true;
    try {
      // UriUtils.tryLaunch logs the full target, whose path may be private.
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } on Exception {
      return false;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = _CabinetStyle.of(context);
    final text = t.pages.profiles.cabinet;
    final downloadLink = profile.url.trim();
    final site = cabinetProviderDestination(profile.webPageUrl, subscriptionUrl: downloadLink);
    final support = cabinetProviderDestination(profile.supportUrl, subscriptionUrl: downloadLink);
    final locale = MaterialLocalizations.of(context);
    final updatedAt = profile.lastUpdate.toLocal();
    final updatedTime = locale.formatTimeOfDay(
      TimeOfDay.fromDateTime(updatedAt),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    final updateLabel = '${locale.formatShortDate(updatedAt)} · $updatedTime';
    final updateProvider = updateProfileNotifierProvider(profile.id);
    final update = ref.watch(updateProvider);
    final bulkRunning = ref.watch(profilesUpdateRunProvider.select((run) => run?.finished == false));
    final openingLink = useState(false);
    final linkFailed = useState(false);

    Future<void> open(Uri uri) async {
      if (openingLink.value) return;
      openingLink.value = true;
      linkFailed.value = false;
      try {
        final opened = await _confirmAndOpen(ref, uri);
        if (context.mounted) linkFailed.value = !opened;
      } finally {
        if (context.mounted) openingLink.value = false;
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SubscriptionSummary(profile: profile, t: t, style: style),
        const SizedBox(height: 24),
        Material(
          color: style.control,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: style.outline),
          ),
          child: ListTile(
            tileColor: Colors.transparent,
            minTileHeight: 64,
            contentPadding: const EdgeInsets.symmetric(horizontal: 16),
            title: Text(text.deviceSettings, style: style.body.copyWith(fontWeight: FontWeight.w600)),
            trailing: Icon(Icons.chevron_right_rounded, color: style.foreground, size: 20),
            onTap: () {
              final page = InheritedTheme.captureAll(context, const SubscriptionPage());
              Navigator.of(context, rootNavigator: true).push<void>(MaterialPageRoute(builder: (_) => page));
            },
          ),
        ),
        const SizedBox(height: 24),
        if (updateResult == false && !update.isLoading) ...[
          _CabinetNotice(style: style, title: text.refreshFailedTitle, detail: text.updateFailed, live: true),
          const SizedBox(height: 24),
        ],
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            Text(text.lastUpdate, style: style.caption),
            Text(updateLabel, style: style.caption),
          ],
        ),
        if (downloadLink.isNotEmpty) ...[
          const SizedBox(height: 12),
          _CabinetButton(
            cabinetStyle: style,
            onPressed: update.isLoading || bulkRunning ? null : onRefresh,
            leading: update.isLoading
                ? SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2, color: style.accent))
                : const Icon(Icons.refresh_rounded, size: 22),
            label: update.isLoading ? text.updating : text.update,
            live: true,
          ),
        ],
        if (updateResult == true && !update.isLoading) ...[
          const SizedBox(height: 12),
          Semantics(
            liveRegion: true,
            child: Text(text.updated, style: style.caption.copyWith(color: style.accent)),
          ),
        ],
        if (site != null || support != null) ...[
          const SizedBox(height: 12),
          for (final (label, destination) in [
            if (site != null) (text.providerSite, site),
            if (support != null) (t.components.subscriptionInfo.support, support),
          ])
            ListTile(
              title: Text(
                label,
                textAlign: TextAlign.center,
                style: style.body.copyWith(color: style.accent),
              ),
              subtitle: Text(destination.host, textAlign: TextAlign.center, style: style.caption),
              onTap: openingLink.value ? null : () => open(destination),
            ),
          if (linkFailed.value)
            Semantics(
              liveRegion: true,
              child: Text(text.openFailed, textAlign: TextAlign.center, style: style.caption),
            ),
        ],
      ],
    );
  }
}

class _SubscriptionSummary extends StatelessWidget {
  const _SubscriptionSummary({required this.profile, required this.t, required this.style});

  final RemoteProfileEntity profile;
  final TranslationsEn t;
  final _CabinetStyle style;

  @override
  Widget build(BuildContext context) {
    final text = t.pages.profiles.cabinet;
    final metadata = SubscriptionCabinetData.fromProfile(profile);
    final status = metadata.statusAt(DateTime.now());
    final statusText = switch (status) {
      SubscriptionCabinetStatus.active => text.active,
      SubscriptionCabinetStatus.expired => text.expired,
      SubscriptionCabinetStatus.exhausted => text.exhausted,
      null => null,
    };
    final expiry = metadata.expires?.toLocal();
    final expiryText = switch (expiry) {
      null => metadata.noExpiry ? text.noExpiry : null,
      final DateTime date =>
        status == SubscriptionCabinetStatus.expired
            ? text.expiredOn(date: MaterialLocalizations.of(context).formatShortDate(date))
            : text.expiresOn(date: MaterialLocalizations.of(context).formatShortDate(date)),
    };
    final remainingBytes = metadata.remaining;
    final usedBytes = metadata.used;
    final limitBytes = metadata.limit;
    final remaining = remainingBytes == null ? null : formatCabinetTraffic(remainingBytes, t, zeroUnitFrom: limitBytes);
    final used = usedBytes == null ? null : formatCabinetTraffic(usedBytes, t);
    final limit = limitBytes == null ? null : formatCabinetTraffic(limitBytes, t);
    final progress = metadata.usageRatio;
    final planQuota = metadata.unlimited ? text.unlimited : limit;
    final name = cabinetProfileName(profile) ?? t.common.profile;
    final hasTraffic = metadata.unlimited || remaining != null || used != null || limit != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OverflowBar(
          alignment: MainAxisAlignment.spaceBetween,
          overflowSpacing: 8,
          spacing: 12,
          children: [
            Semantics(header: true, child: SimpleLabel(text.heading, style: style.heading)),
            if (statusText != null)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.circle, size: 6, color: style.muted),
                  const SizedBox(width: 8),
                  Flexible(child: Text(statusText, style: style.caption)),
                ],
              ),
          ],
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            Text(name, style: style.plan),
            if (planQuota != null) Text('· $planQuota', style: style.plan),
          ],
        ),
        if (expiryText != null) ...[const SizedBox(height: 4), Text(expiryText, style: style.caption)],
        if (status == SubscriptionCabinetStatus.expired) ...[
          const SizedBox(height: 24),
          _CabinetNotice(style: style, title: text.expiredNotice),
        ],
        if (hasTraffic) ...[
          const SizedBox(height: 48),
          if (metadata.unlimited || remaining != null) ...[
            Text(
              metadata.unlimited ? text.unlimitedTraffic : text.trafficLeft,
              style: style.body.copyWith(color: style.muted),
            ),
            const SizedBox(height: 8),
            if (remaining != null)
              _TrafficBalance(value: remaining, style: style)
            else
              SimpleLabel(text.unlimited, style: style.unlimited),
          ],
          if (used != null || (!metadata.unlimited && limit != null)) ...[
            SizedBox(height: remaining != null ? 26 : 12),
            OverflowBar(
              alignment: MainAxisAlignment.spaceBetween,
              overflowSpacing: 4,
              spacing: 12,
              children: [
                if (used != null) Text(text.trafficUsed(used: used), style: style.caption),
                if (limit != null)
                  Text(
                    used == null ? '${t.components.subscriptionInfo.total} · $limit' : text.trafficLimit(limit: limit),
                    style: style.caption,
                  ),
              ],
            ),
          ],
          if (progress != null) ...[
            const SizedBox(height: 18),
            LinearProgressIndicator(
              minHeight: 6,
              borderRadius: BorderRadius.circular(3),
              value: progress,
              color: style.accent,
              backgroundColor: style.track,
              semanticsLabel: t.components.subscriptionInfo.remainingTrafficSemanticLabel(
                consumed: used!,
                total: limit!,
              ),
            ),
          ],
        ],
        if (status == SubscriptionCabinetStatus.exhausted) ...[
          const SizedBox(height: 24),
          _CabinetNotice(style: style, title: text.exhaustedNotice),
        ],
      ],
    );
  }
}

class _TrafficBalance extends StatelessWidget {
  const _TrafficBalance({required this.value, required this.style});

  final String value;
  final _CabinetStyle style;

  @override
  Widget build(BuildContext context) {
    final unitStart = value.lastIndexOf(' ');
    return Text.rich(
      TextSpan(
        text: unitStart < 0 ? value : value.substring(0, unitStart),
        children: [if (unitStart >= 0) TextSpan(text: value.substring(unitStart), style: style.unit)],
      ),
      style: style.balance,
    );
  }
}
