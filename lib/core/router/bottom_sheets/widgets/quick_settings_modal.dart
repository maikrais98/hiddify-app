import 'dart:async';

import 'package:hiddify/core/haptic/haptic_service.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/preferences/general_preferences.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_popup.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_presentation.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_toolbar.dart';
import 'package:hiddify/features/chain/overview/chain_quick_settings.dart';
import 'package:hiddify/features/chain/overview/chain_quick_toggles.dart';
import 'package:hiddify/features/home_widget/home_widget_actions.dart';
import 'package:hiddify/features/kill_switch/widget/kill_switch_controls.dart';
import 'package:hiddify/features/settings/data/config_option_repository.dart';
import 'package:hiddify/features/settings/widget/blizzard_settings_group.dart';
import 'package:hiddify/features/settings/widget/lan_sharing_tile.dart';
import 'package:hiddify/singbox/model/singbox_config_enum.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The chain in the quick settings: true brings back the previous App → Extra security → Main
/// profile → Unblocker → Filtering layout ([ChainQuickSettings]) in place of the two switches.
const _classicChainLayout = false;

/// The rows the user can add to or remove from the quick settings, in the order they show.
const _rowKeys = ['mode', 'lan', 'extra', 'unblocker', 'ipv6', 'apps', 'killswitch'];

class QuickSettingsModal extends HookConsumerWidget {
  const QuickSettingsModal({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    // the kill switch keeps VPN mode: the other modes can not be picked while it is on
    final killSwitch = ref.watch(ConfigOptions.killSwitch);
    final rows = ref.watch(Preferences.quickSettingsItems).toSet();
    final aurora = BlizzardPresentation.isActive(context);
    const divider = Divider(height: 2, thickness: 2);
    final verticalModes = aurora && MediaQuery.textScalerOf(context).scale(16) > 24;
    final selector = SegmentedButton(
      direction: verticalModes ? Axis.vertical : Axis.horizontal,
      // Vertical segments share an unbounded scroll axis and need their intrinsic height.
      expandedInsets: aurora && !verticalModes ? EdgeInsets.zero : null,
      style: aurora
          ? SegmentedButton.styleFrom(
              minimumSize: const Size(0, BlizzardMetrics.minimumTarget),
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
              side: BorderSide.none,
              backgroundColor: colors.surfaceContainerHigh,
              selectedBackgroundColor: colors.primaryContainer,
              selectedForegroundColor: colors.primary,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            )
          : null,
      showSelectedIcon: false,
      segments: ServiceMode.choices
          .map(
            (e) => ButtonSegment(
              value: e,
              enabled: !killSwitch || e == ServiceMode.tun || e == ServiceMode.router,
              tooltip: killSwitch && e != ServiceMode.tun && e != ServiceMode.router
                  ? t.pages.killSwitch.modeLocked
                  : null,
              label: Padding(
                padding: EdgeInsets.symmetric(vertical: aurora ? 0 : 8),
                child: Text(e.presentShort(t), textAlign: TextAlign.center),
              ),
            ),
          )
          .toList(),
      selected: {ref.watch(ConfigOptions.serviceMode)},
      onSelectionChanged: (newSet) {
        // An iOS segment here is a Flutter button, not a native selection control.
        if (theme.platform == TargetPlatform.iOS) {
          unawaited(ref.read(hapticServiceProvider.notifier).selectionClick());
        }
        ref.read(ConfigOptions.serviceMode.notifier).update(newSet.first);
      },
    );
    final shownRows = <Widget>[
      if (!aurora && rows.contains('mode')) Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), child: selector),
      if (rows.contains('lan')) const LanSharingPreferenceWidget(showLeading: false),
      if (_classicChainLayout)
        const ChainQuickSettings()
      else if (rows.contains('extra') || rows.contains('unblocker'))
        ChainQuickToggles(extraSecurity: rows.contains('extra'), unblocker: rows.contains('unblocker')),
      if (rows.contains('ipv6')) const _ToggleRow(QuickToggle.ipv6, icon: Icons.language_rounded),
      if (rows.contains('apps') && QuickToggle.bypassApps.available)
        const _ToggleRow(QuickToggle.bypassApps, icon: Icons.apps_rounded),
      if (aurora && (killSwitch || ref.watch(ConfigOptions.killSwitchInQuickSettings)))
        const KillSwitchQuickRow(divider: false),
    ];

    void customize() => showBlizzardDialog<void>(context: context, builder: (_) => const _QuickSettingsEditor());

    if (aurora) {
      final stacked = MediaQuery.textScalerOf(context).scale(16) > 20 || MediaQuery.sizeOf(context).width < 360;
      final edit = TextButton(
        onPressed: customize,
        style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
        child: Text(t.pages.home.quickSettingsCustomize),
      );
      return ConstrainedBox(
        constraints: const BoxConstraints(minHeight: BlizzardMetrics.quickSettingsMinHeight),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(BlizzardSpacing.s16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: Text(t.pages.home.quickSettings, style: theme.textTheme.titleMedium)),
                  if (!stacked) edit,
                  const SizedBox(width: 4),
                  const BlizzardSheetCloseButton(),
                ],
              ),
              if (stacked) Align(alignment: AlignmentDirectional.centerStart, child: edit),
              const SizedBox(height: BlizzardSpacing.s12),
              if (rows.contains('mode')) ...[
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Padding(padding: const EdgeInsets.all(4), child: selector),
                ),
                const SizedBox(height: BlizzardSpacing.s16),
              ],
              if (shownRows.isNotEmpty) BlizzardSettingsPanel(children: shownRows),
            ],
          ),
        ),
      );
    }
    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 8),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(t.pages.home.quickSettings, style: Theme.of(context).textTheme.titleMedium),
              ),
            ),
            for (final (i, row) in shownRows.indexed) ...[if (i > 0) divider, row],
            KillSwitchQuickRow(divider: shownRows.isNotEmpty),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: TextButton.icon(
                icon: const Icon(Icons.edit_rounded, size: 18),
                label: Text(t.pages.home.quickSettingsCustomize),
                onPressed: customize,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A setting the user added to the quick settings, as a row with a switch.
class _ToggleRow extends ConsumerWidget {
  const _ToggleRow(this.toggle, {required this.icon});

  final QuickToggle toggle;
  final IconData icon;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final on = quickToggleOn(ref.watch, toggle);
    return ListTile(
      leading: Icon(icon),
      title: Text(_label(t, toggle.key)),
      onTap: () => flipQuickToggle(ref.read, toggle),
      trailing: Switch.adaptive(value: on, onChanged: (_) => flipQuickToggle(ref.read, toggle)),
    );
  }
}

String _label(Translations t, String key) {
  final a = t.pages.homeWidget.actions;
  return switch (key) {
    'mode' => t.pages.settings.inbound.serviceMode,
    'lan' => t.pages.settings.inbound.connectionSharing,
    'extra' => a.extra,
    'unblocker' => a.unblocker,
    'ipv6' => a.ipv6,
    'apps' => a.apps,
    'killswitch' => a.killswitch,
    _ => key,
  };
}

IconData _icon(String key) => switch (key) {
  'mode' => Icons.alt_route_rounded,
  'lan' => Icons.share_rounded,
  'extra' => Icons.security_rounded,
  'unblocker' => Icons.vpn_lock_rounded,
  'ipv6' => Icons.language_rounded,
  'apps' => Icons.apps_rounded,
  'killswitch' => Icons.public_off_rounded,
  _ => Icons.tune_rounded,
};

/// Picks the rows the quick settings show.
class _QuickSettingsEditor extends ConsumerWidget {
  const _QuickSettingsEditor();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final rows = ref.watch(Preferences.quickSettingsItems);
    final killSwitchRow = ref.watch(ConfigOptions.killSwitchInQuickSettings);

    bool shown(String key) => key == 'killswitch' ? killSwitchRow : rows.contains(key);

    Future<void> set(String key, bool show) async {
      if (key == 'killswitch') {
        await ref.read(ConfigOptions.killSwitchInQuickSettings.notifier).update(show);
        return;
      }
      // kept in the sheet's own order, whatever order they were picked in; read now, so a second
      // tap before the dialog is built again does not undo the first
      final next = ref.read(Preferences.quickSettingsItems).where(_rowKeys.contains).toSet();
      if (show) {
        next.add(key);
      } else {
        next.remove(key);
      }
      await ref.read(Preferences.quickSettingsItems.notifier).update(_rowKeys.where(next.contains).toList());
    }

    final theme = Theme.of(context);
    return BlizzardAlertDialog(
      scrollable: true,
      icon: const Icon(Icons.dashboard_customize_rounded),
      title: Text(t.pages.home.quickSettings, style: theme.textTheme.titleMedium),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      contentPadding: const EdgeInsets.fromLTRB(0, 8, 0, 8),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text(
              t.pages.home.quickSettingsEdit,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
          for (final key in _rowKeys)
            if (key != 'apps' || QuickToggle.bypassApps.available)
              SwitchListTile.adaptive(
                contentPadding: const EdgeInsetsDirectional.only(start: 24, end: 16),
                secondary: MediaQuery.textScalerOf(context).scale(16) > 20
                    ? null
                    : Icon(_icon(key), color: shown(key) ? theme.colorScheme.primary : null),
                activeTrackColor: BlizzardPresentation.isActive(context) ? theme.colorScheme.primary : null,
                value: shown(key),
                title: Text(_label(t, key)),
                onChanged: (value) => set(key, value),
              ),
        ],
      ),
      actions: [
        FilledButton.tonal(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(t.pages.home.quickSettingsEditDone),
        ),
      ],
    );
  }
}
