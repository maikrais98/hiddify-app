import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/features/profile/cabinet/simple_subscription_data.dart';
import 'package:hiddify/features/profile/cabinet/subscription_cabinet_data.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';

const _fallback = 'Subscription';
const _source = 'https://reader:password@example.test/sub/pathToken?key=queryToken#fragmentToken';

RemoteProfileEntity _remote(String name, {String id = 'a', String? alias, String? provider, String url = _source}) =>
    RemoteProfileEntity(
      id: id,
      name: name,
      active: false,
      url: url,
      lastUpdate: DateTime.utc(2026),
      userOverride: alias == null ? null : UserOverride(name: alias),
      populatedHeaders: provider == null ? null : {'profile-title': provider},
    );

void main() {
  test('prefers a safe alias and keeps the stored number of a copied alias', () {
    expect(profileDisplayName(_remote('Service', alias: 'Reality (Home)'), fallback: _fallback), 'Reality (Home)');
    expect(profileDisplayName(_remote('Plan (2)', alias: 'Plan'), fallback: _fallback), 'Plan (2)');
    expect(profileDisplayName(_remote('Plan (2026)'), fallback: _fallback), 'Plan (2026)');
    expect(profileDisplayName(_remote('Reality VPN'), fallback: _fallback), 'Reality VPN');
    expect(profileDisplayName(_remote('Remote Profile (2)'), fallback: _fallback), _fallback);
    expect(
      profileDisplayName(_remote('Remote Profile', alias: 'Remote Profile'), fallback: _fallback),
      'Remote Profile',
    );
  });

  test('rejects links, URL components, URL-like fallbacks and addresses', () {
    for (final name in [
      _source,
      'sub?key=queryToken',
      'sub%3Fkey%3DqueryToken',
      'План 💻 https%3A%2F%2Fexample%2Etest',
      'Скидка 50% https%3A%2F%2Fexample%2Etest',
      'https\u202e://example.test',
      'example.test',
      'http:\r\n//example.test',
      '[2001:db8::1]',
      'password',
      'fragmen\u200btToken',
      'pathToken (2)',
      'queryToken · VLESS',
    ]) {
      final profile = _remote(name);
      expect(profileDisplayName(profile, fallback: _fallback), _fallback, reason: name);
      expect(profile.name, name);
      expect(profile.url, _source);
    }
    final profile = _remote('sub?key=queryToken', alias: 'queryToken', provider: 'base64:U2FmZSBQbGFu');
    expect(profileDisplayName(profile, fallback: _fallback), 'Safe Plan');
    expect(profile.userOverride?.name, 'queryToken');
  });

  test('normalizes controls and whitespace while preserving meaningful Unicode', () {
    final local = LocalProfileEntity(
      id: 'local',
      name: '\u202eنمونه\u200cها\r\n (۲) 👩\u200d💻\u0000',
      active: false,
      lastUpdate: DateTime.utc(2026),
    );
    expect(profileDisplayName(local, fallback: _fallback), 'نمونه\u200cها (۲) 👩\u200d💻');
    expect(profileDisplayName(_remote('Скидка 50% 💻'), fallback: _fallback), 'Скидка 50% 💻');
    expect(profileDisplayName(_remote('Plan · VLESS TCP'), fallback: _fallback), 'Plan');
  });

  test('hides saved names derived from the last URL component during import', () {
    final file = _remote('DemoOpaqueKey', url: 'https://example.test/sub/DemoOpaqueKey.yaml');
    final query = _remote('DemoOpaqueKey', url: 'https://example.test/sub?key=/DemoOpaqueKey');
    expect(profileDisplayName(file, fallback: _fallback), _fallback);
    expect(profileDisplayName(query, fallback: _fallback), _fallback);
  });

  test('duplicate display labels are deterministic and avoid taking a literal label', () {
    final profiles = [_remote('Plan', id: 'z'), _remote('Plan'), _remote('1 · Plan', id: 'b')];
    final expected = {'a': '2 · Plan', 'z': '3 · Plan', 'b': '1 · Plan'};
    expect(profileDisplayNames(profiles, fallback: _fallback), expected);
    expect(profileDisplayNames(profiles.reversed, fallback: _fallback), expected);
  });

  test('lists number only matching names and terms without leaking aliases', () async {
    final t = await AppLocale.en.build();
    final profiles = [
      _remote('Stored A', alias: 'My key', provider: 'Example Plan'),
      _remote('Stored B', id: 'b', alias: 'Other key', provider: 'Example Plan'),
      _remote(
        'Example Plan',
        id: 'c',
        provider: 'Example Plan',
      ).copyWith(populatedHeaders: {'profile-title': 'Example Plan', 'subscription-userinfo': 'expire=0'}),
    ];
    final entries = cabinetStatsEntries(profiles.reversed.toList(), t);
    expect(cabinetEntryFor(profiles.first, profiles, t)?.title, 'Example Plan');
    expect(cabinetEntryFor(profiles.first, null, t)?.title, 'Example Plan');
    expect(entries.map((entry) => entry.title).toSet(), {'Example Plan'});
    expect(
      {for (final entry in entries) entry.profile.id: entry.listTitle},
      {'a': 'Example Plan · 1', 'b': 'Example Plan · 2', 'c': 'Example Plan'},
    );
  });
}
