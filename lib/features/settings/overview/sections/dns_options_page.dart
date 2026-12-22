import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:hiddify/core/utils/preferences_utils.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_page.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_presentation.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_toolbar.dart';
import 'package:hiddify/features/route_rules/widget/routing_presentation.dart';
import 'package:hiddify/features/settings/data/config_option_repository.dart';
import 'package:hiddify/features/settings/widget/blizzard_settings_group.dart';
import 'package:hiddify/features/settings/widget/preference_tile.dart';
import 'package:hiddify/singbox/model/singbox_config_enum.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class DnsOptionsPage extends HookConsumerWidget {
  const DnsOptionsPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dns = ref.watch(translationsProvider).requireValue.pages.settings.dns;
    final aurora = BlizzardPresentation.isActive(context);
    final remote = [
      ValuePreferenceWidget(
        value: ref.watch(ConfigOptions.remoteDnsAddress),
        icon: Icons.vpn_lock_rounded,
        preferences: ref.watch(ConfigOptions.remoteDnsAddress.notifier),
        title: dns.remoteDns,
        titleContent: _DnsTitle(dns.remoteDns),
        dialogTitle: _DnsTitle(dns.remoteDns),
        presentValue: _serverLabel,
        validateInput: _hasAddress,
      ),
      _DomainStrategyRow(
        selected: ref.watch(ConfigOptions.remoteDnsDomainStrategy),
        preference: ref.watch(ConfigOptions.remoteDnsDomainStrategy.notifier),
        title: dns.remoteDnsDomainStrategy,
      ),
    ];
    final direct = [
      ValuePreferenceWidget(
        title: dns.directDns,
        titleContent: _DnsTitle(dns.directDns),
        dialogTitle: _DnsTitle(dns.directDns),
        icon: Icons.public_rounded,
        value: ref.watch(ConfigOptions.directDnsAddress),
        preferences: ref.watch(ConfigOptions.directDnsAddress.notifier),
        presentValue: _serverLabel,
        validateInput: _hasAddress,
      ),
      _DomainStrategyRow(
        selected: ref.watch(ConfigOptions.directDnsDomainStrategy),
        preference: ref.watch(ConfigOptions.directDnsDomainStrategy.notifier),
        title: dns.directDnsDomainStrategy,
      ),
    ];
    final fakeDns = SwitchListTile.adaptive(
      title: _DnsTitle(dns.enableFakeDns),
      secondary: const Icon(Icons.private_connectivity_rounded),
      value: ref.watch(ConfigOptions.enableFakeDns),
      onChanged: ref.read(ConfigOptions.enableFakeDns.notifier).update,
    );

    return BlizzardPage(
      appBar: AppBar(leading: blizzardToolbarLeading(context), title: aurora ? null : Text(dns.title)),
      body: aurora
          ? ListView(
              padding: const EdgeInsets.fromLTRB(
                BlizzardMetrics.screenMargin,
                BlizzardSpacing.s12,
                BlizzardMetrics.screenMargin,
                BlizzardSpacing.s16,
              ),
              children: [
                RoutingHeading(dns.title),
                RoutingSection(title: dns.remoteGroup, children: remote),
                RoutingSection(title: dns.directGroup, children: direct),
                RoutingSection(children: [fakeDns]),
              ],
            )
          : BlizzardSettingsList(children: [...remote, fakeDns, ...direct]),
    );
  }

  static bool _hasAddress(String value) => value.trim().isNotEmpty;

  static String _serverLabel(String address) {
    final uri = Uri.tryParse(address);
    return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty ? uri.host : address;
  }
}

class _DomainStrategyRow extends ConsumerWidget {
  const _DomainStrategyRow({required this.selected, required this.preference, required this.title});

  final DomainStrategy selected;
  final PreferencesNotifier<DomainStrategy, dynamic> preference;
  final String title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    if (!BlizzardPresentation.isActive(context)) {
      return ChoicePreferenceWidget(
        selected: selected,
        preferences: preference,
        choices: DomainStrategy.values,
        title: title,
        titleContent: _DnsTitle(title),
        icon: Icons.sync_alt_rounded,
        presentChoice: (value) => value.present(t),
      );
    }
    return ListTile(
      leading: const Icon(Icons.sync_alt_rounded),
      title: _DnsTitle(title),
      subtitle: RoutingSecondaryText(selected.present(t)),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: () async {
        final action = await showRoutingSheet<({DomainStrategy? value, bool reset})>(
          context: context,
          title: title,
          rows: (context) => [
            for (final value in DomainStrategy.values)
              RoutingSheetRow(
                title: value.present(t),
                selected: value == selected,
                onTap: () => Navigator.of(context).pop((value: value, reset: false)),
              ),
          ],
          footer: (context) => Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: () => Navigator.of(context).pop((value: null, reset: true)),
              child: Text(t.common.reset),
            ),
          ),
        );
        if (action == null || !context.mounted) return;
        if (action.reset) {
          await preference.reset();
        } else if (action.value case final DomainStrategy value) {
          await preference.update(value);
        }
      },
    );
  }
}

/// Keeps each word readable when the accessibility font would split it across lines.
class _DnsTitle extends StatelessWidget {
  const _DnsTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    final fontSize = DefaultTextStyle.of(context).style.fontSize ?? 24;
    final space = MediaQuery.textScalerOf(context).scale(fontSize) / 4;
    return Semantics(
      label: title,
      excludeSemantics: true,
      child: Wrap(
        spacing: space,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final word in title.split(RegExp(r'[ \t\n\r]+')))
            FittedBox(fit: BoxFit.scaleDown, child: Text(word, maxLines: 1, softWrap: false)),
        ],
      ),
    );
  }
}
