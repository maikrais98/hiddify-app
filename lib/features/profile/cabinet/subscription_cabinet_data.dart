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

final _addressInName = RegExp(r'://|\b(?:\d{1,3}\.){3}\d{1,3}\b|\b[\da-f]{8}-[\da-f]{4}-', caseSensitive: false);
final _protocolInName = RegExp(
  r'\b(?:vless|vmess|trojan|shadowsocks|ss|hysteria2?|wireguard|tuic|socks5?|tcp|udp|grpc|xtls-rprx-vision|xtls|tls|reality|ws|websocket|vision)\b',
  caseSensitive: false,
);
final _inlineLink = RegExp(r'\bwww\.|[^\s]+@[^\s]+|\b[^\s/]+\.[a-z]{2,}/\S', caseSensitive: false);
final _nameEdges = RegExp(r'^[\s|/·:,+()\[\]_-]+|[\s|/·:,+()\[\]_-]+$');
final _duplicateSuffix = RegExp(r'\s+\(\d+\)$');

String? cabinetProfileName(RemoteProfileEntity profile) {
  final name = profile.name.trim();
  final source = profile.url.trim();
  final label = _cabinetName(name);
  if (label == null || name == source || label == source) return null;
  if (Uri.tryParse(source) case final uri?) {
    try {
      final titles = {
        for (final value in [name, label]) value.replaceFirst(_duplicateSuffix, ''),
      };
      if (uri.pathSegments.any(titles.contains) ||
          uri.queryParametersAll.values.expand((values) => values).any(titles.contains) ||
          uri.userInfo.split(':').map(Uri.decodeComponent).any(titles.contains) ||
          titles.contains(Uri.decodeComponent(uri.fragment))) {
        return null;
      }
    } on FormatException {
      return null;
    }
  }
  return label;
}

String? cabinetLocalProfileName(LocalProfileEntity profile) => _cabinetName(profile.name.trim());

String? _cabinetName(String name) {
  if (name.isEmpty || _addressInName.hasMatch(name) || _inlineLink.hasMatch(name)) return null;
  final label = name.replaceAll(_protocolInName, '').replaceAll(_nameEdges, '').replaceAll(RegExp(r'\s+'), ' ');
  return label.isEmpty ? null : label;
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
