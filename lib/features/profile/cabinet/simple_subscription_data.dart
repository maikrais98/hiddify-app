import 'dart:convert';

import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/features/profile/cabinet/subscription_cabinet_data.dart';
import 'package:hiddify/features/profile/data/profile_parser.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';

typedef CabinetStatsEntry = ({ProfileEntity profile, String title, String? keyName});

List<CabinetStatsEntry> cabinetStatsEntries(List<ProfileEntity> profiles, Translations t) {
  final stats = t.pages.profiles.cabinet.stats;
  final names = {
    for (final profile in profiles)
      profile.id: switch (profile) {
        RemoteProfileEntity() => cabinetProfileName(profile),
        LocalProfileEntity() => cabinetLocalProfileName(profile),
      },
  };
  final remoteNames = profiles.whereType<RemoteProfileEntity>().map((p) => names[p.id]?.toLowerCase()).toSet();
  final titles = <String, String>{};
  final keyNames = <String, String>{};
  final groups = <String, List<ProfileEntity>>{};
  for (final profile in profiles) {
    final name = names[profile.id];
    final title = switch (profile) {
      RemoteProfileEntity() =>
        _providerTitle(profile) ??
            _withoutDuplicateSuffix(name, remoteNames) ??
            t.pages.settings.general.interfaceMode.subscription,
      LocalProfileEntity() => name ?? stats.localKey,
    };
    titles[profile.id] = title;
    if (name != null && name.toLowerCase() != title.toLowerCase()) keyNames[profile.id] = name;
    (groups[title.toLowerCase()] ??= []).add(profile);
  }
  for (final group in groups.values) {
    if (group.length == 1) continue;
    final keyGroups = <String?, List<ProfileEntity>>{};
    for (final profile in group) {
      (keyGroups[keyNames[profile.id]?.toLowerCase()] ??= []).add(profile);
    }
    group.sort((a, b) => a.id.compareTo(b.id));
    for (final (index, profile) in group.indexed) {
      final label = keyNames[profile.id];
      if (label == null || keyGroups[label.toLowerCase()]!.length > 1) {
        keyNames[profile.id] = stats.keyNumber(number: '${index + 1}');
      }
    }
  }
  return [
    for (final profile in profiles) (profile: profile, title: titles[profile.id]!, keyName: keyNames[profile.id]),
  ];
}

String? _providerTitle(RemoteProfileEntity profile) {
  final header = profile.populatedHeaders?['profile-title'];
  if (header is! String) return null;
  final title = header.startsWith('base64:') ? ProfileParser.decodeBase64Title(header.substring(7)) : header;
  return cabinetProfileName(profile.copyWith(name: title));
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
