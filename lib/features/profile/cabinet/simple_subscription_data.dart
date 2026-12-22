import 'dart:convert';

import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/features/profile/cabinet/subscription_cabinet_data.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';

typedef CabinetStatsEntry = ({ProfileEntity profile, String title, String listTitle, String? term});

/// Keep the same service name on Home, in locations and in the cabinet.
/// The active-profile stream can deliver a new row before the full list.
CabinetStatsEntry? cabinetEntryFor(ProfileEntity? profile, List<ProfileEntity>? profiles, Translations t) {
  if (profile == null) return null;
  final entries = cabinetStatsEntries(profiles ?? const [], t);
  return entries.where((entry) => entry.profile.id == profile.id).firstOrNull ??
      cabinetStatsEntries([profile], t).single;
}

/// Aliases remain available in profile management. Only indistinguishable rows
/// need a number here. Assign it before filtering, using the stored ID order.
List<CabinetStatsEntry> cabinetStatsEntries(List<ProfileEntity> profiles, Translations t) {
  final now = DateTime.now();
  final names = {for (final profile in profiles) profile.id: cabinetProfileName(profile)};
  final remoteNames = profiles.whereType<RemoteProfileEntity>().map((p) => names[p.id]?.toLowerCase()).toSet();
  final titles = <String, String>{};
  final terms = <String, String?>{};
  final groups = <(String, String?), List<String>>{};
  for (final profile in profiles) {
    final name = names[profile.id];
    final title = switch (profile) {
      RemoteProfileEntity() =>
        providerProfileDisplayName(profile) ??
            _withoutDuplicateSuffix(name, remoteNames) ??
            t.pages.settings.general.interfaceMode.subscription,
      LocalProfileEntity() => name ?? t.pages.profiles.cabinet.stats.localKey,
    };
    final term = simpleSubscriptionTerm(profile, t, now);
    titles[profile.id] = title;
    terms[profile.id] = term;
    (groups[(title.toLowerCase(), term)] ??= []).add(profile.id);
  }
  final used = groups.keys.toSet();
  final numbered = <String, String>{};
  for (final ids in groups.values) {
    if (ids.length < 2) continue;
    var number = 1;
    for (final id in ids..sort()) {
      String label;
      do {
        label = '${titles[id]} · ${number++}';
      } while (!used.add((label.toLowerCase(), terms[id])));
      numbered[id] = label;
    }
  }
  return [
    for (final profile in profiles)
      (
        profile: profile,
        title: titles[profile.id]!,
        listTitle: numbered[profile.id] ?? titles[profile.id]!,
        term: terms[profile.id],
      ),
  ];
}

String? simpleSubscriptionTerm(ProfileEntity profile, Translations t, DateTime now) {
  final data = cabinetStatsData(profile);
  final cabinet = t.pages.profiles.cabinet;
  final days = cabinetDaysLeft(data.expires, now);
  return switch (data.statusAt(now)) {
    SubscriptionCabinetStatus.expired => cabinet.expired,
    SubscriptionCabinetStatus.exhausted => cabinet.exhausted,
    _ when days != null => t.common.interval.day(n: days),
    _ when data.noExpiry => cabinet.stats.perpetual,
    _ => null,
  };
}

final _numberedName = RegExp(r' \(\d+\)$');

String? _withoutDuplicateSuffix(String? name, Set<String?> names) {
  if (name == null) return null;
  final base = name.replaceFirst(_numberedName, '');
  return names.contains(base.toLowerCase()) ? base : name;
}

SubscriptionCabinetData cabinetStatsData(ProfileEntity profile) => switch (profile) {
  RemoteProfileEntity() => SubscriptionCabinetData.fromProfile(profile),
  LocalProfileEntity() => const SubscriptionCabinetData(noExpiry: true),
};

int? cabinetDaysLeft(DateTime? expires, DateTime now) {
  if (expires == null || !expires.isAfter(now)) return null;
  final duration = expires.difference(now);
  return (duration.inMicroseconds / Duration.microsecondsPerDay).ceil();
}

/// Count servers in the selected profile's stored config. Native or opaque formats
/// cannot be counted here, and selector groups and direct outbounds are not servers.
const _nonServerOutboundTypes = {'direct', 'block', 'dns', 'selector', 'urltest'};

int? cabinetServerCount(String content) {
  try {
    final data = jsonDecode(content);
    if (data is! Map<String, dynamic>) return null;
    final outbounds = data['outbounds'];
    final endpoints = data['endpoints'];
    if ((outbounds != null && outbounds is! List) || (endpoints != null && endpoints is! List)) return null;
    if (outbounds is! List && endpoints is! List) return null;
    final proxyCount = outbounds is List
        ? outbounds.whereType<Map<String, dynamic>>().where((item) {
            final type = item['type'];
            return type is String && type.isNotEmpty && !_nonServerOutboundTypes.contains(type);
          }).length
        : 0;
    final endpointCount = endpoints is List
        ? endpoints.whereType<Map<String, dynamic>>().where((item) {
            final type = item['type'];
            return type is String && type.isNotEmpty;
          }).length
        : 0;
    return proxyCount + endpointCount;
  } on FormatException {
    return null;
  }
}
