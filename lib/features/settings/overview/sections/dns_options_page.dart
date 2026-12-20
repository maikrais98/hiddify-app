import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_page.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_toolbar.dart';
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
    final t = ref.watch(translationsProvider).requireValue;
    return BlizzardPage(
      appBar: AppBar(leading: blizzardToolbarLeading(context), title: Text(t.pages.settings.dns.title)),
      body: BlizzardSettingsList(
        children: [
          ValuePreferenceWidget(
            value: ref.watch(ConfigOptions.remoteDnsAddress),
            icon: Icons.vpn_lock_rounded,
            preferences: ref.watch(ConfigOptions.remoteDnsAddress.notifier),
            title: t.pages.settings.dns.remoteDns,
            titleContent: _DnsTitle(t.pages.settings.dns.remoteDns),
            dialogTitle: _DnsTitle(t.pages.settings.dns.remoteDns),
            presentValue: _serverLabel,
            validateInput: _hasAddress,
          ),
          ChoicePreferenceWidget(
            selected: ref.watch(ConfigOptions.remoteDnsDomainStrategy),
            preferences: ref.watch(ConfigOptions.remoteDnsDomainStrategy.notifier),
            choices: DomainStrategy.values,
            title: t.pages.settings.dns.remoteDnsDomainStrategy,
            titleContent: _DnsTitle(t.pages.settings.dns.remoteDnsDomainStrategy),
            icon: Icons.sync_alt_rounded,
            presentChoice: (value) => value.present(t),
          ),
          SwitchListTile.adaptive(
            title: _DnsTitle(t.pages.settings.dns.enableFakeDns),
            secondary: const Icon(Icons.private_connectivity_rounded),
            value: ref.watch(ConfigOptions.enableFakeDns),
            onChanged: ref.read(ConfigOptions.enableFakeDns.notifier).update,
          ),
          ValuePreferenceWidget(
            title: t.pages.settings.dns.directDns,
            titleContent: _DnsTitle(t.pages.settings.dns.directDns),
            dialogTitle: _DnsTitle(t.pages.settings.dns.directDns),
            icon: Icons.public_rounded,
            value: ref.watch(ConfigOptions.directDnsAddress),
            preferences: ref.watch(ConfigOptions.directDnsAddress.notifier),
            presentValue: _serverLabel,
            validateInput: _hasAddress,
          ),
          ChoicePreferenceWidget(
            selected: ref.watch(ConfigOptions.directDnsDomainStrategy),
            preferences: ref.watch(ConfigOptions.directDnsDomainStrategy.notifier),
            choices: DomainStrategy.values,
            title: t.pages.settings.dns.directDnsDomainStrategy,
            titleContent: _DnsTitle(t.pages.settings.dns.directDnsDomainStrategy),
            icon: Icons.sync_alt_rounded,
            presentChoice: (value) => value.present(t),
          ),
          // SwitchListTile.adaptive(
          //   title: Text(t.pages.settings.dns.enableDnsRouting),
          //   secondary: const Icon(Icons.private_connectivity_rounded),
          //   value: ref.watch(ConfigOptions.enableDnsRouting),
          //   onChanged: ref.read(ConfigOptions.enableDnsRouting.notifier).update,
          // ),
        ],
      ),
    );
  }

  static bool _hasAddress(String value) => value.trim().isNotEmpty;

  static String _serverLabel(String address) {
    final uri = Uri.tryParse(address);
    return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty ? uri.host : address;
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
          for (final word in title.split(RegExp(r'\s+')))
            FittedBox(fit: BoxFit.scaleDown, child: Text(word, maxLines: 1, softWrap: false)),
        ],
      ),
    );
  }
}
