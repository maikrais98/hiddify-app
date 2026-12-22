import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoLocalizations, GlobalCupertinoLocalizations;
import 'package:hiddify/core/haptic/haptic_service.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/router/dialog/dialog_notifier.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_page.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_sheet.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_toolbar.dart';
import 'package:hiddify/features/proxy/active/active_proxy_notifier.dart';
import 'package:hiddify/features/settings/data/config_option_repository.dart';
import 'package:hiddify/features/settings/widget/blizzard_settings_group.dart';
import 'package:hiddify/features/settings/widget/preference_tile.dart';
import 'package:hiddify/singbox/model/singbox_config_enum.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// Auto select: the goal the server is picked for, and how often the servers are tested, on one
/// page (#2522). It replaces the default proxy and balancer strategy settings of the routing page
/// and the URL test interval of the general page.
class AutoSelectPage extends ConsumerWidget {
  const AutoSelectPage({super.key, this.inlineGoals = false});

  /// Displays all goals on the page for comparison in the design gallery.
  final bool inlineGoals;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final a = t.pages.settings.autoSelect;
    final theme = Theme.of(context);
    final mode = ref.watch(ConfigOptions.defaultProxy);
    Widget note(String text) => Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 12, 24),
      child: Text(text, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
    );

    return BlizzardPage(
      appBar: AppBar(leading: blizzardToolbarLeading(context), title: Text(a.title)),
      body: ListView(
        padding: const EdgeInsetsDirectional.fromSTEB(20, 12, 20, 20),
        children: [
          if (inlineGoals)
            const _AutoSelectGoals()
          else
            BlizzardSettingsGroup(
              groupKey: const ValueKey('auto_select_summary'),
              title: a.goal,
              children: [
                ListTile(
                  leading: Icon(mode.icon, color: theme.colorScheme.primary),
                  title: Text(mode.present(t)),
                  subtitle: Text(mode.describe(t)),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () async {
                    final choice = await showBlizzardSheet<DefaultProxy>(
                      context: context,
                      useRootNavigator: true,
                      isScrollControlled: true,
                      useSafeArea: true,
                      showDragHandle: true,
                      builder: (context) => ConstrainedBox(
                        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .78),
                        child: SingleChildScrollView(
                          padding: const EdgeInsetsDirectional.fromSTEB(20, 4, 20, 24),
                          child: _AutoSelectGoals(onChoose: (value) => Navigator.of(context).pop(value)),
                        ),
                      ),
                    );
                    if (choice != null && context.mounted) {
                      await ref.read(mainOutboundsNotifierProvider.notifier).chooseAutoMode(choice);
                    }
                  },
                ),
              ],
            ),
          note(a.manualNote),
          const BlizzardSettingsPanel(legacySurface: true, children: [_CheckIntervalTile()]),
          note(a.jitterNote),
          const _RealSpeedTest(),
        ],
      ),
    );
  }
}

class _AutoSelectGoals extends ConsumerWidget {
  const _AutoSelectGoals({this.onChoose});

  final ValueChanged<DefaultProxy>? onChoose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final mode = ref.watch(ConfigOptions.defaultProxy);
    return RadioGroup<DefaultProxy>(
      groupValue: mode,
      onChanged: (value) async {
        if (onChoose case final choose?) {
          choose(value ?? mode);
        } else if (value != null) {
          await ref.read(mainOutboundsNotifierProvider.notifier).chooseAutoMode(value);
        }
      },
      child: BlizzardSettingsGroup(
        groupKey: const ValueKey('auto_select_goals'),
        title: t.pages.settings.autoSelect.goal,
        children: [
          for (final choice in DefaultProxy.values)
            RadioListTile<DefaultProxy>.adaptive(
              value: choice,
              toggleable: onChoose != null,
              activeColor: Theme.of(context).colorScheme.primary,
              controlAffinity: ListTileControlAffinity.trailing,
              secondary: Icon(choice.icon),
              title: Text(choice.present(t)),
              subtitle: Text(choice.describe(t)),
            ),
        ],
      ),
    );
  }
}

/// Select by real speed test (hiddify-core `transfer-check`): the switch, which asks first as it
/// uses a lot of internet bandwidth, and the sizes moved each way, none by default.
class _RealSpeedTest extends ConsumerWidget {
  const _RealSpeedTest();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final a = t.pages.settings.autoSelect;
    final theme = Theme.of(context);
    final enabled = ref.watch(ConfigOptions.realSpeedTest);
    final upload = ref.watch(ConfigOptions.realSpeedTestUploadBytes);
    final download = ref.watch(ConfigOptions.realSpeedTestDownloadBytes);
    String present(int bytes) => bytes == 0 ? a.realSpeedTestNone : a.realSpeedTestKb(size: bytes >> 10);
    return BlizzardSettingsPanel(
      legacySurface: true,
      children: [
        SwitchListTile.adaptive(
          title: Text(a.realSpeedTest),
          secondary: const Icon(Icons.speed_rounded),
          value: enabled,
          onChanged: (value) async {
            if (value) {
              final accepted = await ref
                  .read(dialogNotifierProvider.notifier)
                  .showConfirmation(
                    title: a.realSpeedTest,
                    message: a.realSpeedTestWarning,
                    icon: Icons.warning_amber_rounded,
                  );
              if (!accepted) return;
            }
            await ref.read(ConfigOptions.realSpeedTest.notifier).update(value);
          },
        ),
        if (enabled)
          ChoicePreferenceWidget<int>(
            selected: upload,
            preferences: ref.watch(ConfigOptions.realSpeedTestUploadBytes.notifier),
            choices: ConfigOptions.realSpeedTestSizes,
            title: a.realSpeedTestUpload,
            icon: Icons.upload_rounded,
            presentChoice: present,
          ),
        if (enabled)
          ChoicePreferenceWidget<int>(
            selected: download,
            preferences: ref.watch(ConfigOptions.realSpeedTestDownloadBytes.notifier),
            choices: ConfigOptions.realSpeedTestSizes,
            title: a.realSpeedTestDownload,
            icon: Icons.download_rounded,
            presentChoice: present,
          ),
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 10),
          child: Text(
            a.realSpeedTestDescription,
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ),
        if (enabled)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Text(
              upload == 0 && download == 0 ? a.realSpeedTestNoSize : a.realSpeedTestWarning,
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error),
            ),
          ),
      ],
    );
  }
}

/// How often the servers are tested: the user's choice, else the goal's default, which the
/// subtitle says.
class _CheckIntervalTile extends ConsumerWidget {
  const _CheckIntervalTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final a = t.pages.settings.autoSelect;
    final interval = ref.watch(ConfigOptions.checkInterval);
    final mode = ref.watch(ConfigOptions.defaultProxy);
    final locale = Intl.verifiedLocale(t.$meta.locale.languageCode, NumberFormat.localeExists, onFailure: (_) => 'en');
    final number = NumberFormat.decimalPattern(locale);
    final cupertino = GlobalCupertinoLocalizations.delegate.isSupported(t.$meta.locale.flutterLocale)
        ? CupertinoLocalizations.of(context)
        : null;
    String present(Duration value) {
      final formatted = number.format(value.inSeconds / Duration.secondsPerMinute);
      final unit = cupertino?.timerPickerMinuteLabel(value.inMinutes);
      return unit == null || unit.isEmpty
          ? t.components.subscriptionInfo.updatedShort.minutes(n: formatted)
          : '$formatted $unit';
    }

    final initialValue = (interval.inSeconds / Duration.secondsPerMinute).clamp(1.0, 60.0);
    final isDefault = interval == mode.defaultCheckInterval;
    return ListTile(
      title: Text(a.checkInterval),
      subtitle: Text(isDefault ? a.checkIntervalDefault(interval: present(interval)) : present(interval)),
      leading: const Icon(Icons.timer_rounded),
      onTap: () async {
        var changed = false;
        final value = await ref
            .read(dialogNotifierProvider.notifier)
            .showSettingSlider(
              title: a.checkInterval,
              initialValue: initialValue,
              // Back to the goal's default.
              onReset: ref.read(ConfigOptions.urlTestInterval.notifier).reset,
              min: 1,
              max: 60,
              divisions: 59,
              labelGen: (value) =>
                  changed || value != initialValue ? present(Duration(minutes: value.round())) : present(interval),
              onChanged: (_) {
                changed = true;
              },
            );
        if (value == null || !changed || !context.mounted) return;
        final selected = Duration(minutes: value.round());
        final haptics = ref.read(hapticServiceProvider.notifier);
        await ref.read(ConfigOptions.urlTestInterval.notifier).update(selected);
        if (selected != interval) await haptics.selectionClick();
      },
    );
  }
}

extension DefaultProxyIcon on DefaultProxy {
  IconData get icon => switch (this) {
    DefaultProxy.lowest => Icons.bolt_rounded,
    DefaultProxy.stable => Icons.anchor_rounded,
    DefaultProxy.spread => Icons.call_split_rounded,
    DefaultProxy.firstAlive => Icons.looks_one_rounded,
    DefaultProxy.gaming => Icons.sports_esports_rounded,
    DefaultProxy.streaming => Icons.live_tv_rounded,
    DefaultProxy.speed => Icons.speed_rounded,
  };
}
