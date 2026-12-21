import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/preferences/general_preferences.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_sheet.dart';
import 'package:hiddify/hiddifycore/generated/v2/hcore/hcore.pb.dart' show IpInfo;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

final orbitCitiesProvider = FutureProvider<List<OrbitCity>>((ref) async {
  final contents = await rootBundle.loadString('assets/orbit/cities.json');
  return (jsonDecode(contents) as List)
      .cast<List<dynamic>>()
      .map(
        (row) => OrbitCity(
          row[0] as String,
          row[1] as String,
          row[2] as String,
          (row[3] as num).toDouble(),
          (row[4] as num).toDouble(),
        ),
      )
      .toList(growable: false);
});

final orbitOriginProvider = Provider<OrbitCity>((ref) {
  final id = ref.watch(Preferences.orbitOrigin);
  return ref.watch(orbitCitiesProvider).value?.where((city) => city.id == id).firstOrNull ?? OrbitCity.moscow;
});

@immutable
class OrbitCity {
  const OrbitCity(this.name, this.ru, this.country, this.longitude, this.latitude);
  static const moscow = OrbitCity('Moscow', 'Москва', 'RU', 37.613577, 55.75411);
  final String name;
  final String ru;
  final String country;
  final double longitude;
  final double latitude;

  String get id => '$country/$name/$longitude';
  String label(BuildContext context) => Localizations.localeOf(context).languageCode == 'ru' ? ru : name;

  // Only the final hop's exit metadata is eligible. A flag, IP or country
  // centroid cannot identify a city. Ambiguous city names need coordinates.
  static OrbitCity? exit(IpInfo info, List<OrbitCity> cities) {
    final name = info.city.trim();
    if (info.fromCache || name.isEmpty) return null;
    final country = info.countryCode.toUpperCase();
    final matches = cities
        .where(
          (c) =>
              c.country == country &&
              (c.name.toLowerCase() == name.toLowerCase() || c.ru.toLowerCase() == name.toLowerCase()),
        )
        .take(2)
        .toList();
    final known = matches.length == 1 ? matches.first : null;
    if (!info.hasLatitude() || !info.hasLongitude() || (info.latitude == 0 && info.longitude == 0)) return known;
    if (!(info.latitude.abs() <= 90 && info.longitude.abs() <= 180)) return null;
    return OrbitCity(known?.name ?? name, known?.ru ?? name, country, info.longitude, info.latitude);
  }
}

class OrbitOriginTile extends ConsumerWidget {
  const OrbitOriginTile({this.compact = false, super.key});
  final bool compact;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final labels = ref.watch(translationsProvider).requireValue.pages.settings.general.design;
    final origin = ref.watch(orbitOriginProvider);
    final cities = ref.watch(orbitCitiesProvider).value;
    return ListTile(
      leading: const Icon(Icons.trip_origin_rounded),
      title: compact ? Text('${labels.origin} · ${origin.label(context)}') : Text(labels.origin),
      subtitle: compact ? null : Text(origin.label(context)),
      dense: compact ? true : null,
      minTileHeight: compact ? 48 : null,
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: cities == null
          ? null
          : () async {
              var query = '';
              final city = await showBlizzardSheet<OrbitCity>(
                context: context,
                useRootNavigator: true,
                isScrollControlled: true,
                builder: (context) => StatefulBuilder(
                  builder: (context, update) {
                    final results = cities
                        .where((c) => '${c.ru} ${c.name} ${c.country}'.toLowerCase().contains(query))
                        .toList();
                    return SizedBox(
                      height: MediaQuery.sizeOf(context).height * .72,
                      child: Column(
                        children: [
                          Padding(
                            padding: const EdgeInsets.all(16),
                            child: TextField(
                              decoration: InputDecoration(
                                labelText: labels.searchCity,
                                prefixIcon: const Icon(Icons.search),
                              ),
                              onChanged: (s) => update(() => query = s.trim().toLowerCase()),
                            ),
                          ),
                          Expanded(
                            child: ListView.builder(
                              itemCount: results.length,
                              itemBuilder: (context, index) {
                                final item = results[index];
                                return ListTile(
                                  title: Text(item.label(context)),
                                  trailing: Text(item.country),
                                  selected: item.id == origin.id,
                                  onTap: () => Navigator.pop(context, item),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              );
              if (city != null && context.mounted) await ref.read(Preferences.orbitOrigin.notifier).update(city.id);
            },
    );
  }
}
