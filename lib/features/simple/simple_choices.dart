import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_hooks/flutter_hooks.dart';

import 'package:hiddify/core/haptic/haptic_service.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/core/router/bottom_sheets/bottom_sheets_notifier.dart';
import 'package:hiddify/core/theme/blizzard_theme.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_presentation.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_sheet.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_toolbar.dart';
import 'package:hiddify/features/connection/notifier/connection_notifier.dart';
import 'package:hiddify/features/home/orbit/orbit_city.dart';
import 'package:hiddify/features/profile/cabinet/simple_subscription_data.dart';
import 'package:hiddify/features/profile/cabinet/subscription_cabinet.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hiddify/features/profile/notifier/active_profile_notifier.dart';
import 'package:hiddify/features/profile/overview/profiles_notifier.dart';
import 'package:hiddify/features/proxy/active/ip_widget.dart' show countryFlag;
import 'package:hiddify/features/proxy/keep_top/country_names.dart';
import 'package:hiddify/features/proxy/keep_top/keep_tags_dialog.dart' show countryOf, flagOf;
import 'package:hiddify/features/proxy/keep_top/keep_top.dart' show ProfileProxy, profileProxyListProvider;
import 'package:hiddify/features/proxy/model/proxy_entity.dart';
import 'package:hiddify/features/proxy/overview/proxies_overview_notifier.dart';
import 'package:hiddify/features/simple/simple_label.dart';
import 'package:hiddify/features/simple/simple_latency.dart';
import 'package:hiddify/hiddifycore/generated/v2/hcore/hcore.pb.dart' show OutboundInfo;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

// Provider names sometimes contain the protocol or even a complete link.
// This only filters a display label. Selection always uses the untouched ID.
final _technical = RegExp(
  r'\b(?:vless|vmess|trojan|shadowsocks|ss|tcp|udp|grpc|xtls|tls|reality|ws|websocket|hysteria2?|wireguard|tuic|socks5?|vision|xtls-rprx-vision)\b',
  caseSensitive: false,
);
final _address = RegExp(r'://|@|\b(?:\d{1,3}\.){3}\d{1,3}\b|\b[\da-fA-F]{8}-[\da-fA-F]{4}-');
final _ends = RegExp(r'^[\s|/·:,+()\[\]_-]+|[\s|/·:,+()\[\]_-]+$');

String simpleName(String name, String fallback) {
  if (_address.hasMatch(name)) return fallback;
  final cleaned = name.replaceAll(_technical, '').replaceAll(_ends, '').replaceAll(RegExp(r'\s+'), ' ');
  return cleaned.isEmpty ? fallback : cleaned;
}

String locationName(
  BuildContext context,
  Translations t,
  OutboundInfo item,
  List<OrbitCity> cities, {
  Map<(String, String), String>? names,
}) {
  final labels = t.pages.settings.general.interfaceMode;
  if (item.isGroup) {
    if (item.tag == lowestGroupTag) return labels.automatic;
    if (item.tag == balanceGroupTag) return labels.balanced;
  }
  final ip = item.ipinfo;
  if (!item.isGroup && !ip.fromCache) {
    final city = names == null
        ? OrbitCity.exit(ip, cities)?.label(context) ?? ip.city.trim()
        : names.putIfAbsent((
            ip.countryCode,
            ip.city,
          ), () => OrbitCity.exit(ip, cities)?.label(context) ?? ip.city.trim());
    if (city.isNotEmpty) return simpleName(city, labels.server);
    if (countryNames.containsKey(ip.countryCode.toUpperCase())) {
      return countryName(ip.countryCode, t.$meta.locale.languageCode);
    }
  }
  final displayName = item.tagDisplay.isEmpty ? item.name : item.tagDisplay;
  final code = countryOf(displayName);
  final withoutFlag = code == null ? displayName : displayName.replaceAll(flagOf(code), '');
  final fallback = code != null && countryNames.containsKey(code)
      ? countryName(code, t.$meta.locale.languageCode)
      : labels.server;
  final cleaned = simpleName(withoutFlag, fallback);
  if (code == null || item.isGroup || cleaned == fallback) return cleaned;
  String localizedTagCity() {
    final tagCity = _normalizeSearch(cleaned);
    return cities
            .where(
              (city) =>
                  city.country == code &&
                  (_normalizeSearch(city.name) == tagCity || _normalizeSearch(city.ru) == tagCity),
            )
            .firstOrNull
            ?.label(context) ??
        cleaned;
  }

  return names == null ? localizedTagCity() : names.putIfAbsent((code, cleaned), localizedTagCity);
}

/// Give identically named entries stable numbers even as pings reorder the list.
Map<String, String> _distinct(Map<String, String> labels) {
  final groups = <String, List<String>>{};
  labels.forEach((id, label) => (groups[label] ??= []).add(id));
  for (final entry in groups.entries) {
    if (entry.value.length < 2) continue;
    entry.value.sort();
    for (final (i, id) in entry.value.indexed) {
      labels[id] = '${entry.key} · ${i + 1}';
    }
  }
  return labels;
}

/// Prefer a measured exit country. Before lookup, a provider's flag is the
/// only country hint; a protocol, server address or arbitrary tag is not one.
String? simpleLocationCountryCode(OutboundInfo item) {
  if (item.isGroup) return null;
  final reported = item.ipinfo.countryCode.toUpperCase();
  if (!item.ipinfo.fromCache && countryNames.containsKey(reported)) return reported;
  final hinted = countryOf(item.tagDisplay) ?? countryOf(item.tag);
  return countryNames.containsKey(hinted) ? hinted : null;
}

String _normalizeSearch(String text) => text.toLowerCase().replaceAll('ё', 'е').trim();

bool _matches(String query, String searchable) {
  final terms = _normalizeSearch(query).split(RegExp(r'\s+'));
  final haystack = _normalizeSearch(searchable);
  return terms.every(haystack.contains);
}

enum _ProfileAction { add, cabinet }

/// The location sheet browses the active profile. The VPN subscription sheet
/// makes an explicit activation, separately from the subscription cabinet.
Future<void> showSimpleChoices(BuildContext context, WidgetRef ref, {required bool locations}) async {
  final result = await showBlizzardSheet<_ProfileAction>(
    context: context,
    useRootNavigator: true,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: true,
    fallbackShape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: (_) => locations ? const _LocationChoices() : const _SubscriptionChoices(),
  );
  if (!context.mounted) return;
  switch (result) {
    case _ProfileAction.add:
      await ref.read(bottomSheetsNotifierProvider.notifier).showAddProfile();
    case _ProfileAction.cabinet:
      await showSubscriptionCabinet(context, simple: true);
    case null:
      break;
  }
}

class _LocationChoices extends ConsumerWidget {
  const _LocationChoices();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active = ref.watch(activeProfileProvider);
    final running = ref.watch(serviceRunningProvider);
    final profile = active.asData?.value;
    return _LocationList(key: ValueKey(profile?.id), active: active, running: running);
  }
}

class _LocationList extends HookConsumerWidget {
  const _LocationList({super.key, required this.active, required this.running});

  final AsyncValue<ProfileEntity?> active;
  final bool running;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final labels = t.pages.settings.general.interfaceMode;
    final profile = active.asData?.value;
    final live = running ? ref.watch(proxiesOverviewNotifierProvider) : null;
    final notifier = running ? ref.read(proxiesOverviewNotifierProvider.notifier) : null;
    // Pro may be displaying a rule selector. Simple always lists the main selector.
    final group = live?.asData?.value == null ? null : notifier?.mainGroup;
    final saved = !running && profile != null ? ref.watch(profileProxyListProvider(profile.id)) : null;
    final savedItems = saved?.asData?.value;
    final offlineOutbounds = useMemoized(
      () => [
        for (final entry in savedItems ?? const <ProfileProxy>[])
          if (entry.tag.isNotEmpty) OutboundInfo(tag: entry.tag),
      ],
      [savedItems],
    );
    final outbounds = group?.items ?? offlineOutbounds;
    final cities = ref.watch(orbitCitiesProvider).value ?? const <OrbitCity>[];
    final preferences = ref.watch(sharedPreferencesProvider).value;
    final favoriteKey = profile == null ? null : 'simple_location_favorites.${profile.id}';
    final storedFavorites = useMemoized(
      () => favoriteKey == null ? <String>{} : {...?preferences?.getStringList(favoriteKey)},
      [preferences, favoriteKey],
    );
    final favoriteEdits = useState<Set<String>?>(null);
    final favorites = favoriteEdits.value ?? storedFavorites;
    final search = useTextEditingController();
    final query = useState('');
    final selecting = useState(false);
    final savingFavorite = useState(false);
    final error = useState<String?>(null);

    final locale = Localizations.localeOf(context);
    final entries = useMemoized(() => _locationEntries(context, t, outbounds, cities), [t, locale, outbounds, cities]);
    // A provider tag can include an address or credential. Preferences keep
    // only a profile-scoped digest; the raw tag stays with the profile or core.
    final favoriteIds = useMemoized(
      () => {
        if (profile != null)
          for (final entry in entries)
            if (!entry.item.isGroup)
              entry.item.tag: sha256.convert(utf8.encode('${profile.id}\u0000${entry.item.tag}')).toString(),
      },
      [profile?.id, entries],
    );
    bool isFavorite(_LocationEntry entry) => favorites.contains(favoriteIds[entry.item.tag]);

    final searching = query.value.trim().isNotEmpty;
    final matched = searching ? entries.where((row) => row.matches(query.value)).toList() : entries;
    final groups = matched.where((row) => row.item.isGroup).toList();
    final places = matched.where((row) => !row.item.isGroup).toList();
    final single = entries.length == 1 && !entries.single.item.isGroup;
    final pinned = places.where(isFavorite).toList();
    final other = places.where((row) => !isFavorite(row)).toList();
    final loading = active.isLoading || live?.isLoading == true || saved?.isLoading == true;

    void clearSearch() {
      search.clear();
      query.value = '';
      FocusScope.of(context).unfocus();
    }

    Future<void> toggleFavorite(String tag) async {
      final id = favoriteIds[tag];
      if (preferences == null || favoriteKey == null || id == null || savingFavorite.value) return;
      final updated = {...favorites};
      if (!updated.remove(id)) updated.add(id);
      savingFavorite.value = true;
      error.value = null;
      try {
        if (await preferences.setStringList(favoriteKey, updated.toList())) {
          if (context.mounted) {
            favoriteEdits.value = updated;
            ref.read(hapticServiceProvider.notifier).selectionClick();
          }
          return;
        }
      } catch (_) {
        // Report the write failure below and keep the last saved selection.
      } finally {
        if (context.mounted) savingFavorite.value = false;
      }
      if (context.mounted) error.value = labels.favoriteSaveFailed;
    }

    Future<void> choose(String tag) async {
      if (group == null || notifier == null || selecting.value) return;
      if (group.selected == tag) return Navigator.pop(context);
      selecting.value = true;
      error.value = null;
      try {
        bool stillCurrent() =>
            context.mounted &&
            ref.read(serviceRunningProvider) &&
            ref.read(activeProfileProvider).asData?.value?.id == profile?.id;
        if (stillCurrent() && live?.asData?.value?.tag != group.tag) await notifier.showGroup(group.tag);
        if (!context.mounted) return;
        final current = stillCurrent() ? ref.read(proxiesOverviewNotifierProvider).asData?.value : null;
        if (current != null &&
            current.tag == group.tag &&
            current.items.any((item) => item.tag == tag) &&
            await notifier.changeProxy(group.tag, tag)) {
          if (context.mounted && ModalRoute.isCurrentOf(context) == true) Navigator.pop(context);
          return;
        }
      } catch (_) {
        // Keep the sheet open and let the user retry a failed selection.
      } finally {
        if (context.mounted) selecting.value = false;
      }
      if (context.mounted) error.value = t.pages.proxies.switchFailed;
    }

    Widget row(_LocationEntry entry) {
      final item = entry.item;
      final selected = group?.selected == item.tag;
      final favorite = isFavorite(entry);
      return _ChoiceRow(
        key: ValueKey(item.tag),
        selected: selected,
        title: entry.country ?? entry.label,
        subtitle: item.isGroup && item.tag == lowestGroupTag
            ? t.pages.proxies.sortOptions.delay
            : entry.country == null
            ? null
            : entry.label,
        leading: switch (entry.countryCode) {
          final code? => SizedBox(
            width: 30,
            height: 20,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: FittedBox(fit: BoxFit.cover, child: countryFlag(code, size: 30, shape: null)),
            ),
          ),
          null => Icon(item.isGroup ? Icons.bolt_rounded : Icons.public_rounded, size: 24),
        },
        detail: running && !item.isGroup ? SimpleLatency(delayMs: item.urlTestDelay) : null,
        onTap: !selecting.value && (group?.selectable == true || selected) ? () => choose(item.tag) : null,
        action: item.isGroup || favoriteKey == null || preferences == null
            ? null
            : IconButton(
                key: ValueKey(('simple_location_favorite', item.tag)),
                tooltip: '${favorite ? t.common.unpin : t.common.pin} · ${entry.label}',
                isSelected: favorite,
                color: Theme.of(context).colorScheme.primary,
                icon: const Icon(Icons.star_border_rounded, size: 20),
                selectedIcon: const Icon(Icons.star_rounded, size: 20),
                onPressed: savingFavorite.value || selecting.value ? null : () => toggleFavorite(item.tag),
              ),
      );
    }

    final canBrowseCabinet = profile is RemoteProfileEntity;
    final profiles = ref.watch(profilesNotifierProvider).value;
    final entry = useMemoized(() => cabinetEntryFor(profile, profiles, t), [profiles, profile, t]);
    return _ChoiceSheet(
      title: labels.location,
      compact: !searching && entries.length < _searchThreshold,
      subtitle: entry?.title,
      close: t.common.close,
      slivers: [
        if (!single && (entries.isNotEmpty || searching))
          SliverToBoxAdapter(
            child: _ChoiceSearch(
              controller: search,
              label: labels.searchLocation,
              clearLabel: t.common.clear,
              onChanged: (value) => query.value = value,
              onClear: searching ? clearSearch : null,
            ),
          ),
        if (loading || selecting.value) const SliverToBoxAdapter(child: LinearProgressIndicator()),
        if (error.value case final message?) _SheetText(message, live: true),
        if (!running && profile != null) _SheetText(labels.offline),
        if (active.hasError || saved?.hasError == true || live?.hasError == true || (entries.isEmpty && !loading))
          _SheetText(labels.unavailable, live: true),
        if (searching) ...[
          _SheetText(labels.locationResults(n: matched.length), live: true),
          _choiceRows(matched, row),
          _SheetButton(label: labels.allLocations, onPressed: clearSearch),
        ] else if (single) ...[
          _SheetText(labels.singleLocation),
          _choiceRows(places, row),
          if (canBrowseCabinet) ...[
            _SheetText(labels.subscriptionDetailsHint),
            _SheetButton(
              label: t.pages.profiles.cabinet.title,
              onPressed: selecting.value ? null : () => Navigator.pop(context, _ProfileAction.cabinet),
            ),
          ],
        ] else ...[
          if (groups.isNotEmpty) ...[
            _choiceRows(groups, row),
            const SliverToBoxAdapter(child: Divider(indent: 24, endIndent: 24)),
          ],
          if (pinned.isNotEmpty) ...[_SheetText(labels.favoriteLocations), _choiceRows(pinned, row)],
          if (other.isNotEmpty) ...[if (pinned.isNotEmpty) _SheetText(labels.otherLocations), _choiceRows(other, row)],
          if (running && places.isNotEmpty) _SheetText(labels.latencyHint, center: true),
        ],
      ],
    );
  }
}

class _LocationEntry {
  const _LocationEntry(this.item, this.label, this.countryCode, this.country, this.aliases);

  final OutboundInfo item;
  final String label;
  final String? countryCode;
  final String? country;
  final String aliases;

  bool matches(String query) => _matches(query, '$label $aliases');
}

List<_LocationEntry> _locationEntries(
  BuildContext context,
  Translations t,
  List<OutboundInfo> outbounds,
  List<OrbitCity> cities,
) {
  final cityNames = <(String, String), String>{};
  final knownCities = <(String, String), OrbitCity?>{};
  final byTag = {for (final item in outbounds) item.tag: item};
  final labels = _distinct({
    for (final item in byTag.values) item.tag: locationName(context, t, item, cities, names: cityNames),
  });
  return [for (final item in byTag.values) _locationEntry(t, item, labels[item.tag]!, cities, knownCities)];
}

_LocationEntry _locationEntry(
  Translations t,
  OutboundInfo item,
  String label,
  List<OrbitCity> cities,
  Map<(String, String), OrbitCity?> knownCities,
) {
  final code = simpleLocationCountryCode(item);
  final country = code == null ? null : countryName(code, t.$meta.locale.languageCode);
  final declared = item.ipinfo.fromCache ? '' : item.ipinfo.city.trim();
  // The tag of a saved proxy can itself be a city name. Use it as another
  // search alias only when it matches the bundled atlas for its own country.
  final fallbackCity = label.split(' · ').first;
  final original = item.tagDisplay.isEmpty ? item.name : item.tagDisplay;
  final cleanTag = simpleName(original, '');
  final known = code == null
      ? null
      : knownCities.putIfAbsent((code, declared.isEmpty ? fallbackCity : declared), () {
          final city = _normalizeSearch(declared.isEmpty ? fallbackCity : declared);
          return cities
              .where(
                (candidate) =>
                    candidate.country == code &&
                    (_normalizeSearch(candidate.name) == city || _normalizeSearch(candidate.ru) == city),
              )
              .firstOrNull;
        });
  final aliases = [
    cleanTag,
    simpleName(declared, ''),
    known?.name,
    known?.ru,
    country,
    if (code != null) ...[countryName(code, 'en'), countryName(code, 'ru'), code],
  ].nonNulls.join(' ');
  return _LocationEntry(item, label, code, country == label ? null : country, aliases);
}

/// Keep short lists focused on the choice. Large lists keep their search
/// field and height even when the query matches only one key.
const _searchThreshold = 5;

class _SubscriptionChoices extends HookConsumerWidget {
  const _SubscriptionChoices();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final labels = t.pages.settings.general.interfaceMode;
    final theme = Theme.of(context);
    final source = ref.watch(profilesNotifierProvider);
    final profiles = source.asData?.value ?? const <ProfileEntity>[];
    final entries = useMemoized(() => cabinetStatsEntries(profiles, t), [profiles, t]);
    final searchable = profiles.length >= _searchThreshold;
    final search = useTextEditingController();
    final query = useState('');
    final picked = useState<String?>(null);
    final saving = useState(false);
    final failed = useState(false);
    final selected = profiles.where((profile) => profile.id == picked.value).firstOrNull;
    final filtered = entries.where((entry) => _matches(query.value, entry.listTitle)).toList();

    Future<void> activate() async {
      if (selected == null || saving.value) return;
      if (selected.active) return Navigator.pop(context);
      saving.value = true;
      failed.value = false;
      try {
        await ref.read(profilesNotifierProvider.notifier).selectActiveProfile(selected.id);
        if (context.mounted && ModalRoute.isCurrentOf(context) == true) Navigator.pop(context);
      } catch (_) {
        if (context.mounted) failed.value = true;
      } finally {
        if (context.mounted) saving.value = false;
      }
    }

    return _ChoiceSheet(
      title: labels.chooseVpnSubscription,
      compact: !searchable && query.value.isEmpty,
      close: t.common.close,
      footer: selected == null || selected.active
          ? null
          : FilledButton(
              key: const ValueKey('simple_use_for_vpn'),
              style: FilledButton.styleFrom(minimumSize: const Size(0, 52), shape: const StadiumBorder()),
              onPressed: saving.value ? null : activate,
              child: SimpleLabel(labels.useForVpn, center: true),
            ),
      slivers: [
        if (searchable || query.value.isNotEmpty)
          SliverToBoxAdapter(
            child: _ChoiceSearch(
              controller: search,
              label: labels.searchSubscription,
              clearLabel: t.common.clear,
              onChanged: (value) {
                query.value = value;
                picked.value = null;
                failed.value = false;
              },
              onClear: query.value.isEmpty
                  ? null
                  : () {
                      search.clear();
                      query.value = '';
                      picked.value = null;
                      failed.value = false;
                    },
            ),
          ),
        if (source.isLoading || saving.value) const SliverToBoxAdapter(child: LinearProgressIndicator()),
        if (failed.value) _SheetText(labels.failure, live: true),
        if (source.hasError) _SheetText(labels.loadFailed, live: true),
        if (filtered.isEmpty && profiles.isNotEmpty) _SheetText(labels.noMatchingSubscriptions, live: true),
        _choiceRows(filtered, (entry) {
          final profile = entry.profile;
          final term = entry.term;
          return _ChoiceRow(
            key: ValueKey(profile.id),
            selected: selected == null ? profile.active : selected.id == profile.id,
            title: entry.listTitle,
            detail: term == null
                ? null
                : SimpleLabel(
                    term,
                    style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
            onTap: saving.value
                ? null
                : () {
                    final next = profile.active ? null : profile.id;
                    if (next != picked.value) ref.read(hapticServiceProvider.notifier).selectionClick();
                    picked.value = next;
                    failed.value = false;
                    FocusScope.of(context).unfocus();
                  },
          );
        }),
        const SliverToBoxAdapter(child: Divider(indent: 24, endIndent: 24, height: 24)),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: TextButton.icon(
              key: const ValueKey('simple_add_subscription'),
              style: TextButton.styleFrom(
                minimumSize: const Size(0, 48),
                backgroundColor: BlizzardEligibility.designOf(context) == LumaDesign.spectrum
                    ? LumaDesign.spectrum.panel
                    : null,
                foregroundColor: BlizzardEligibility.designOf(context) == LumaDesign.spectrum
                    ? SpectrumSheet.ink
                    : null,
                shape: const StadiumBorder(),
              ),
              icon: const Icon(Icons.add_rounded, size: 22),
              label: SimpleLabel(t.pages.home.addSubscription, center: true),
              onPressed: saving.value ? null : () => Navigator.pop(context, _ProfileAction.add),
            ),
          ),
        ),
      ],
    );
  }
}

SliverList _choiceRows<T>(List<T> rows, Widget Function(T) buildRow) => SliverList.builder(
  itemCount: rows.length,
  itemBuilder: (_, index) =>
      Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 1), child: buildRow(rows[index])),
);

class _ChoiceSheet extends StatelessWidget {
  const _ChoiceSheet({
    required this.title,
    this.subtitle,
    required this.close,
    required this.slivers,
    this.compact = false,
    this.footer,
  });

  final String title;
  final String? subtitle;
  final String close;
  final List<Widget> slivers;
  final bool compact;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .81),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: CustomScrollView(
                shrinkWrap: compact,
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(24, 0, 20, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Semantics(
                                  header: true,
                                  child: SimpleLabel(
                                    title,
                                    style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
                                  ),
                                ),
                              ),
                              if (BlizzardPresentation.isActive(context))
                                const BlizzardSheetCloseButton()
                              else
                                IconButton(
                                  style: IconButton.styleFrom(
                                    minimumSize: const Size.square(44),
                                    backgroundColor: colors.surfaceContainerHigh,
                                    foregroundColor: colors.onSurface,
                                    shape: const CircleBorder(),
                                  ),
                                  onPressed: () => Navigator.pop(context),
                                  tooltip: close,
                                  icon: const Icon(Icons.close_rounded),
                                ),
                            ],
                          ),
                          if (subtitle case final name?)
                            SimpleLabel(
                              name,
                              style: theme.textTheme.bodyLarge?.copyWith(
                                color: BlizzardEligibility.designOf(context) == LumaDesign.spectrum
                                    ? colors.onSurfaceVariant
                                    : colors.primary,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  ...slivers,
                  const SliverToBoxAdapter(child: SizedBox(height: 16)),
                ],
              ),
            ),
            if (footer case final button?)
              SizedBox(
                width: double.infinity,
                child: Padding(padding: const EdgeInsets.fromLTRB(20, 8, 20, 12), child: button),
              ),
          ],
        ),
      ),
    );
  }
}

class _ChoiceSearch extends StatelessWidget {
  const _ChoiceSearch({
    required this.controller,
    required this.label,
    required this.clearLabel,
    required this.onChanged,
    required this.onClear,
  });

  final TextEditingController controller;
  final String label;
  final String clearLabel;
  final ValueChanged<String> onChanged;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 5, 20, 8),
      child: TextField(
        key: const ValueKey('simple_choice_search'),
        controller: controller,
        onChanged: onChanged,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: label,
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
          prefixIcon: const Icon(Icons.search_rounded, size: 22),
          suffixIcon: onClear == null
              ? null
              : IconButton(tooltip: clearLabel, onPressed: onClear, icon: const Icon(Icons.close)),
          filled: true,
          fillColor: BlizzardEligibility.designOf(context) == LumaDesign.spectrum
              ? LumaDesign.spectrum.control
              : colors.surfaceContainerHigh,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: BorderSide(color: colors.primary),
          ),
        ),
      ),
    );
  }
}

class _SheetText extends StatelessWidget {
  const _SheetText(this.text, {this.live = false, this.center = false});

  final String text;
  final bool live;
  final bool center;

  @override
  Widget build(BuildContext context) => SliverToBoxAdapter(
    child: Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(24, 18, 24, 10),
      child: Semantics(
        liveRegion: live,
        child: SimpleLabel(
          text,
          center: center,
          style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ),
    ),
  );
}

class _SheetButton extends StatelessWidget {
  const _SheetButton({required this.label, required this.onPressed});
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => SliverToBoxAdapter(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
      child: FilledButton.tonal(onPressed: onPressed, child: SimpleLabel(label, center: true)),
    ),
  );
}

class _ChoiceRow extends StatelessWidget {
  const _ChoiceRow({
    super.key,
    required this.title,
    this.leading,
    required this.selected,
    required this.onTap,
    this.subtitle,
    this.detail,
    this.action,
  });
  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? detail;
  final Widget? action;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final spectrum = BlizzardEligibility.designOf(context) == LumaDesign.spectrum;
    final radius = BorderRadius.circular(18);
    final enlarged = MediaQuery.textScalerOf(context).scale(16) > 21;
    return Material(
      color: !selected
          ? Colors.transparent
          : spectrum
          ? SpectrumSheet.selectedFill
          : colors.primary.withValues(alpha: .10),
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: selected && spectrum
            ? const BorderSide(color: SpectrumSheet.selectedEdge, width: 1.5)
            : selected && MediaQuery.highContrastOf(context)
            ? BorderSide(color: colors.primary)
            : BorderSide.none,
      ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              selected: selected,
              button: onTap != null,
              child: InkWell(
                borderRadius: radius,
                onTap: onTap,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 64),
                  child: Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(15, 8, 12, 8),
                    child: Row(
                      children: [
                        if (!enlarged && leading != null) ...[
                          ExcludeSemantics(
                            child: IconTheme.merge(
                              data: IconThemeData(color: colors.primary),
                              child: leading!,
                            ),
                          ),
                          const SizedBox(width: 14),
                        ],
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            spacing: 3,
                            children: [
                              SimpleLabel(
                                title,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  color: selected && spectrum
                                      ? SpectrumSheet.ink
                                      : selected
                                      ? colors.primary
                                      : colors.onSurface,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (subtitle case final label?)
                                SimpleLabel(
                                  label,
                                  style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
                                ),
                              if (enlarged && detail != null) detail!,
                            ],
                          ),
                        ),
                        if (!enlarged && detail != null)
                          Padding(
                            padding: const EdgeInsetsDirectional.only(start: 8),
                            child: ConstrainedBox(
                              constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .36),
                              child: detail,
                            ),
                          ),
                        // Reserve the check's column so terms stay aligned as the selection moves.
                        if (leading == null || selected || (onTap != null && action == null))
                          Padding(
                            padding: const EdgeInsetsDirectional.only(start: 8),
                            child: Icon(
                              selected
                                  ? Icons.check_rounded
                                  : leading == null
                                  ? null
                                  : Icons.chevron_right_rounded,
                              color: selected ? colors.primary : colors.onSurfaceVariant,
                              size: 19,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (action != null) action!,
        ],
      ),
    );
  }
}
