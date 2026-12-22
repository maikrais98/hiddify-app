import 'dart:convert';
import 'dart:math' as math;

import 'package:hiddify/features/profile/data/profile_parser.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';

enum SubscriptionCabinetStatus { active, expired, exhausted }

class SubscriptionCabinetData {
  const SubscriptionCabinetData({this.used, this.limit, this.expires, this.unlimited = false, this.noExpiry = false});

  // Used by older versions for unknown or unbounded traffic.
  static const _legacyUnlimitedTraffic = 920_233_720_368;
  static const _maxInt = 9_223_372_036_854_775_807;

  factory SubscriptionCabinetData.fromProfile(RemoteProfileEntity profile) {
    final raw = profile.populatedHeaders?['subscription-userinfo'];
    if (raw is String) {
      final fields = ProfileParser.subscriptionUserInfoFields(raw);
      final total = fields['total'];
      final expire = fields['expire']?.toInt();
      return SubscriptionCabinetData(
        used: _used(fields['upload']?.toInt(), fields['download']?.toInt()),
        limit: total != null && total >= 1 && total <= _maxInt ? total.toInt() : null,
        unlimited: total == 0,
        expires:
            expire != null &&
                expire >= ProfileParser.minimumExpireTimestamp &&
                expire < ProfileParser.infiniteTimeThreshold
            ? DateTime.fromMillisecondsSinceEpoch(expire * Duration.millisecondsPerSecond)
            : null,
        noExpiry: fields['expire'] == 0,
      );
    }

    // Older rows can have only the parsed summary. Its sentinels do not distinguish missing
    // values from a provider explicitly reporting unlimited data.
    final info = profile.subInfo;
    if (info == null) return const SubscriptionCabinetData();
    final total = info.total;
    return SubscriptionCabinetData(
      used: _used(info.upload, info.download),
      limit: total <= 0 || total == _legacyUnlimitedTraffic || total == ProfileParser.infiniteTrafficThreshold + 1
          ? null
          : total,
      expires: info.hasNoExpiry ? null : info.expire,
    );
  }

  final int? used;
  final int? limit;
  final DateTime? expires;
  final bool unlimited;
  final bool noExpiry;

  static int? _used(int? upload, int? download) =>
      upload == null || download == null || upload < 0 || download < 0 || upload > _maxInt - download
      ? null
      : upload + download;

  int? get remaining => limit != null && used != null ? math.max(0, limit! - used!) : null;

  double? get usageRatio => limit != null && used != null ? (used! / limit!).clamp(0, 1) : null;

  SubscriptionCabinetStatus? statusAt(DateTime now) {
    if (expires?.isAfter(now) == false) return SubscriptionCabinetStatus.expired;
    if (remaining == 0) return SubscriptionCabinetStatus.exhausted;
    if ((expires != null || noExpiry) && (remaining != null || unlimited)) return SubscriptionCabinetStatus.active;
    return null;
  }
}

final _addressInName = RegExp(
  r':\s*/\s*/|\?\s*\S|[?&#][\w.%~-]+=|\S@\S|'
  r'\b(?:[a-z0-9][a-z0-9-]*\.)+[a-z]{2,}\b|\b(?:\d{1,3}\.){3}\d{1,3}\b|'
  r'\b[\da-f]{8}-[\da-f]{4}-|\b(?:data|file|javascript|mailto):|'
  r'::[\da-f]|[\da-f]::|\b(?:[\da-f]{1,4}:){7}[\da-f]{1,4}\b',
  caseSensitive: false,
);
final _protocolInName = RegExp(
  r'\b(?:vless|vmess|trojan|shadowsocks|ss|hysteria2?|wireguard|tuic|socks5?|tcp|udp|grpc|xtls-rprx-vision|xtls|tls|ws|websocket|(?:reality|vision)(?!\s+vpn\b))\b',
  caseSensitive: false,
);
final _nameEdges = RegExp(r'^[\s|/·:,+_-]+|[\s|/·:,+_-]+$');
final _duplicateSuffix = RegExp(r'\s+\(\d+\)$');
final _legacyFilenameExtension = RegExp(r'\.(json|yaml|yml|txt)[\s\S]*');
final _spacesInName = RegExp(r'\s+');
final _percentEncoded = RegExp(r'(?:%[\da-fA-F]{2})+');
// Keep ZWNJ and ZWJ for natural writing and emoji. Drop invisible formatting and bidi directives.
final _controlsInName = RegExp(
  r'[\x00-\x08\x0e-\x1f\x7f-\x84\x86-\x9f\u00ad\u061c\u200b\u200e\u200f\u202a-\u202e\u2060-\u206f\ufeff]',
);

String profileDisplayName(ProfileEntity profile, {required String fallback}) => cabinetProfileName(profile) ?? fallback;

/// Assign identical labels by ID across the full list, before filtering it for display.
Map<String, String> profileDisplayNames(Iterable<ProfileEntity> profiles, {required String fallback}) {
  final names = <String, String>{};
  final groups = <String, List<String>>{};
  for (final profile in profiles) {
    final name = profileDisplayName(profile, fallback: fallback);
    names[profile.id] = name;
    (groups[name] ??= []).add(profile.id);
  }
  final used = groups.keys.toSet();
  for (final entry in groups.entries) {
    if (entry.value.length < 2) continue;
    var number = 1;
    for (final id in entry.value..sort()) {
      var label = '${number++} · ${entry.key}';
      while (!used.add(label)) {
        label = '${number++} · ${entry.key}';
      }
      names[id] = label;
    }
  }
  return names;
}

String? cabinetProfileName(ProfileEntity profile) {
  final alias = userProfileDisplayName(profile);
  if (alias != null) return alias;
  final stored = _safeProfileName(profile, profile.name);
  // The importer used this English placeholder when no name was provided.
  if (profile is RemoteProfileEntity && stored?.replaceFirst(_duplicateSuffix, '') == 'Remote Profile') {
    return providerProfileDisplayName(profile);
  }
  return stored ?? providerProfileDisplayName(profile);
}

String? userProfileDisplayName(ProfileEntity profile) {
  final name = _safeProfileName(profile, profile.userOverride?.name, stripProtocols: false);
  if (name == null) return null;
  // Keep the existing copy number when the saved name was derived from this alias.
  final stored = _safeProfileName(profile, profile.name, stripProtocols: false);
  return stored?.replaceFirst(_duplicateSuffix, '') == name ? stored : name;
}

String? providerProfileDisplayName(ProfileEntity profile) {
  final header = profile.populatedHeaders?['profile-title'];
  if (header is! String) return null;
  final title = header.startsWith('base64:') ? ProfileParser.decodeBase64Title(header.substring(7)) : header;
  return _safeProfileName(profile, title);
}

String _singleLine(String value) => value.replaceAll(_controlsInName, '').replaceAll(_spacesInName, ' ').trim();

String _decodedName(String value) {
  if (!value.contains('%')) return value;
  // Decode byte runs only. A title can mix Unicode, escaped URL text and a literal percent sign.
  return _singleLine(
    value.replaceAllMapped(_percentEncoded, (match) {
      final escaped = match[0]!;
      final bytes = [
        for (var index = 0; index < escaped.length; index += 3)
          int.parse(escaped.substring(index + 1, index + 3), radix: 16),
      ];
      return utf8.decode(bytes, allowMalformed: true);
    }),
  );
}

String? _safeProfileName(ProfileEntity profile, String? raw, {bool stripProtocols = true}) {
  if (raw == null) return null;
  final name = _singleLine(raw);
  final decoded = _decodedName(name);
  if (name.isEmpty || _addressInName.hasMatch(decoded)) return null;
  final label = stripProtocols && _protocolInName.hasMatch(name)
      ? _singleLine(name.replaceAll(_protocolInName, '').replaceAll(_nameEdges, ''))
      : name;
  if (label.isEmpty || _addressInName.hasMatch(_decodedName(label))) return null;

  if (profile case RemoteProfileEntity(:final url)) {
    final titles = {
      for (final value in [decoded, _decodedName(label)]) ...[value, value.replaceFirst(_duplicateSuffix, '')],
    };
    if (titles.contains(_decodedName(url.trim()))) return null;
    final uri = Uri.tryParse(url.trim());
    if (uri != null) {
      try {
        // ProfileParser.parse can save the last part of the URL with its extension removed.
        final legacySource = uri.userInfo.isEmpty ? url : uri.replace(userInfo: '').toString();
        final legacyTail = legacySource.substring(legacySource.lastIndexOf('/') + 1);
        final legacyName = _decodedName(_singleLine(legacyTail.replaceFirst(_legacyFilenameExtension, '')));
        if (titles.contains(uri.host) ||
            titles.contains(legacyName) ||
            uri.pathSegments.map(_singleLine).any(titles.contains) ||
            uri.queryParametersAll.values.expand((values) => values).map(_singleLine).any(titles.contains) ||
            uri.userInfo.split(':').map(_decodedName).any(titles.contains) ||
            titles.contains(_decodedName(uri.fragment))) {
          return null;
        }
      } on FormatException {
        return null;
      }
    }
  }
  return label;
}

final _hostLabel = RegExp(r'^[a-z0-9](?:[a-z0-9-]*[a-z0-9])?$');
final _dnsSuffix = RegExp(r'^[a-z][a-z0-9-]*$');

/// Links are supplemental headers, never the download URL. Accept public-facing HTTPS
/// destinations without credentials or URL parameters. Only the host is shown to the user.
Uri? cabinetProviderDestination(String? header, {required String subscriptionUrl}) {
  final raw = header?.trim();
  if (raw == null || raw.isEmpty || raw.contains(RegExp(r'[\s\x00-\x1f\x7f\\]'))) return null;
  final uri = Uri.tryParse(raw);
  if (uri == null || !uri.isScheme('https') || !uri.hasAuthority || uri.hasQuery || uri.hasFragment) return null;
  if (uri.authority.contains('@') || uri.port != 443) return null;

  final host = uri.host;
  final labels = host.split('.');
  if (labels.length < 2 ||
      labels.any((label) => !_hostLabel.hasMatch(label)) ||
      !_dnsSuffix.hasMatch(labels.last) ||
      const {'local', 'localhost', 'internal', 'lan'}.contains(labels.last)) {
    return null;
  }

  final source = Uri.tryParse(subscriptionUrl.trim());
  if (source != null &&
      _withoutWww(host) == _withoutWww(source.host) &&
      _withoutTrailingSlash(uri.normalizePath().path) == _withoutTrailingSlash(source.normalizePath().path)) {
    return null;
  }
  return uri;
}

String _withoutWww(String host) => host.startsWith('www.') ? host.substring(4) : host;
String _withoutTrailingSlash(String path) => path.endsWith('/') ? path.substring(0, path.length - 1) : path;
