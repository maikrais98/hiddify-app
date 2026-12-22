import 'package:flutter/services.dart';
import 'package:hiddify/core/app_info/app_info_provider.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/notification/in_app_notification_controller.dart';
import 'package:hiddify/core/router/dialog/dialog_notifier.dart';
import 'package:hiddify/core/router/dialog/widgets/setting_input_dialog.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_page.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_system_symbol.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_toolbar.dart';
import 'package:hiddify/features/profile/data/subscription_identity.dart';
import 'package:hiddify/features/profile/protection/config_public_key_tile.dart';
import 'package:hiddify/features/settings/widget/preference_tile.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// What the app tells a provider, and what a provider needs from it: the user agent and device id
/// of subscription requests, and the public key configs are encrypted for.
class SubscriptionPage extends ConsumerWidget {
  const SubscriptionPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final userAgent = ref.watch(SubscriptionPreferences.userAgent);
    final userAgentPreferences = ref.read(SubscriptionPreferences.userAgent.notifier);
    final titleScale = MediaQuery.textScalerOf(context).scale(20) / 20;
    return BlizzardPage(
      appBar: AppBar(
        leading: blizzardToolbarLeading(context),
        toolbarHeight: 58.0 * titleScale.clamp(1.0, 2.0),
        title: Text(t.pages.settings.subscription.title, maxLines: titleScale > 1.3 ? 3 : 2),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          _DeviceGroup(
            children: [
              // what subscription requests tell the provider: the user agent a panel picks the format
              // by, and the device id a panel limits the devices of a subscription by
              ListTile(
                title: Text(t.pages.settings.general.subscriptionUserAgent),
                subtitle: Text(
                  userAgent.trim().isNotEmpty
                      ? userAgent
                      : t.pages.settings.general.subscriptionUserAgentDefault(
                          userAgent: ref.watch(appInfoProvider).requireValue.userAgent,
                        ),
                ),
                leading: const BlizzardSystemSymbol(icon: Icons.badge_rounded),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () async {
                  final value = await ref
                      .read(dialogNotifierProvider.notifier)
                      .show<String>(
                        SettingInputDialog<String>(
                          title: t.pages.settings.general.subscriptionUserAgent,
                          initialValue: userAgent,
                          validator: isValidUserAgent,
                          possibleValues: userAgentPreferences.possibleValues,
                          onReset: userAgentPreferences.reset,
                          groupSuggestions: true,
                        ),
                      );
                  if (value != null) await userAgentPreferences.update(value);
                },
              ),
            ],
          ),
          const SizedBox(height: 14),
          _DeviceGroup(
            children: [
              _DeviceSwitch(
                title: t.pages.settings.general.sendHwid,
                explanation: t.pages.settings.general.sendHwidMsg,
                icon: Icons.devices_rounded,
                value: ref.watch(SubscriptionPreferences.sendHwid),
                onChanged: ref.read(SubscriptionPreferences.sendHwid.notifier).update,
              ),
              _DeviceSwitch(
                title: t.pages.settings.general.uniqueHwid,
                explanation: t.pages.settings.general.uniqueHwidMsg,
                icon: Icons.shield_rounded,
                value: ref.watch(SubscriptionPreferences.uniqueHwid),
                onChanged: ref.watch(SubscriptionPreferences.sendHwid)
                    ? ref.read(SubscriptionPreferences.uniqueHwid.notifier).update
                    : null,
              ),
              ValuePreferenceWidget(
                value: ref.watch(SubscriptionPreferences.hwid),
                preferences: ref.watch(SubscriptionPreferences.hwid.notifier),
                enabled: ref.watch(SubscriptionPreferences.sendHwid),
                title: t.pages.settings.general.hwid,
                icon: Icons.fingerprint_rounded,
                presentValue: (value) => ref.watch(SubscriptionPreferences.uniqueHwid)
                    ? '$value\n${t.pages.settings.general.hwidMsg}'
                    : '$value\n${t.pages.settings.general.hwidAsIsMsg}',
                validateInput: (value) => isValidHwid(value.trim()),
                inputToValue: (input) => input.trim(),
                // whoever shares a config locked to this device needs the id: copying it works
                // whether or not subscription requests send it
                trailing: IconButton(
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  tooltip: t.pages.profiles.share.copy,
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: ref.read(SubscriptionPreferences.hwid)));
                    ref.read(inAppNotificationControllerProvider).showSuccessToast(t.dialogs.qrCode.copied);
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          const _DeviceGroup(children: [ConfigPublicKeyTile()]),
        ],
      ),
    );
  }
}

class _DeviceGroup extends StatelessWidget {
  const _DeviceGroup({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surfaceContainer,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      clipBehavior: Clip.antiAlias,
      child: ListTileTheme.merge(
        shape: const RoundedRectangleBorder(),
        minTileHeight: 54,
        minVerticalPadding: 11,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          children: [
            for (final (index, row) in children.indexed) ...[
              if (index > 0) const Divider(height: 1, indent: 16, endIndent: 16),
              row,
            ],
          ],
        ),
      ),
    );
  }
}

class _DeviceSwitch extends StatelessWidget {
  const _DeviceSwitch({
    required this.title,
    required this.explanation,
    required this.icon,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String explanation;
  final IconData icon;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile.adaptive(
          title: Text(title),
          secondary: BlizzardSystemSymbol(icon: icon),
          value: value,
          onChanged: onChanged,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
          child: Text(
            explanation,
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ),
      ],
    );
  }
}
