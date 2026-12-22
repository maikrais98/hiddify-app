import 'package:flutter/services.dart';
import 'package:gap/gap.dart';
import 'package:hiddify/core/app_info/app_info_provider.dart';
import 'package:hiddify/core/directories/directories_provider.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/model/constants.dart';
import 'package:hiddify/core/model/failures.dart';
import 'package:hiddify/core/notification/in_app_notification_controller.dart';
import 'package:hiddify/core/preferences/general_preferences.dart';
import 'package:hiddify/core/router/dialog/dialog_notifier.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:hiddify/core/widget/adaptive_icon.dart';
import 'package:hiddify/core/widget/adaptive_menu.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_page.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_presentation.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_toolbar.dart';
import 'package:hiddify/features/about/widget/build_versions.dart';
import 'package:hiddify/features/app_update/notifier/app_update_notifier.dart';
import 'package:hiddify/features/app_update/notifier/app_update_state.dart';
import 'package:hiddify/features/settings/widget/app_icon_picker.dart';
import 'package:hiddify/features/settings/widget/blizzard_settings_group.dart';
import 'package:hiddify/utils/utils.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class AboutPage extends HookConsumerWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final appInfo = ref.watch(appInfoProvider).requireValue;
    final appUpdate = ref.watch(appUpdateNotifierProvider);

    ref.listen(appUpdateNotifierProvider, (_, next) async {
      if (!context.mounted) return;
      switch (next) {
        case AppUpdateStateAvailable(:final versionInfo) || AppUpdateStateIgnored(:final versionInfo):
          return await ref
              .read(dialogNotifierProvider.notifier)
              .showNewVersion(currentVersion: appInfo.presentVersion, newVersion: versionInfo, canIgnore: false);
        case AppUpdateStateError(:final error):
          return ref.read(inAppNotificationControllerProvider).showErrorToast(t.presentShortError(error));
        case AppUpdateStateNotAvailable():
          return ref.read(inAppNotificationControllerProvider).showSuccessToast(t.pages.about.notAvailableMsg);
        default:
          break;
      }
    });

    final conditionalTiles = [
      if (appInfo.release.allowCustomUpdateChecker)
        ListTile(
          title: Text(t.pages.about.checkForUpdate),
          trailing: switch (appUpdate) {
            AppUpdateStateChecking() => const SizedBox(width: 24, height: 24, child: CircularProgressIndicator()),
            _ => const Icon(Icons.sync_rounded),
          },
          onTap: () async {
            await ref.read(appUpdateNotifierProvider.notifier).check();
          },
        ),
      if (appInfo.release.allowCustomUpdateChecker)
        SwitchListTile.adaptive(
          title: Text(t.pages.about.betaUpdates),
          subtitle: Text(t.pages.about.betaUpdatesMsg),
          value: ref.watch(Preferences.betaUpdates),
          onChanged: ref.read(Preferences.betaUpdates.notifier).update,
        ),
      if (appInfo.release.allowCustomUpdateChecker)
        SwitchListTile.adaptive(
          title: Text(t.pages.about.autoCheckUpdates),
          subtitle: Text(t.pages.about.autoCheckUpdatesMsg),
          value: ref.watch(Preferences.autoCheckUpdates),
          onChanged: ref.read(Preferences.autoCheckUpdates.notifier).update,
        ),
      if (PlatformUtils.isDesktop && !PlatformUtils.usesIOSLayout)
        ListTile(
          title: Text(t.pages.about.openWorkingDir),
          trailing: const Icon(Icons.folder_open_rounded),
          onTap: () async {
            final path = ref.watch(appDirectoriesProvider).requireValue.workingDir.uri;
            await UriUtils.tryLaunch(path);
          },
        ),
    ];

    final aurora = BlizzardPresentation.isActive(context);
    final links = <Widget>[
      ListTile(
        title: Text(t.pages.about.reportProblem),
        subtitle: Text(t.pages.about.reportProblemMsg),
        trailing: const Icon(Icons.feedback_outlined),
        onTap: () async {
          await ref.read(dialogNotifierProvider.notifier).showReportProblem();
        },
      ),
      ListTile(
        title: Text(t.pages.about.sourceCode),
        trailing: const Icon(Icons.open_in_new_rounded),
        onTap: () async {
          await UriUtils.tryLaunch(Uri.parse(Constants.lumaRepo));
        },
      ),
      ListTile(
        title: Text(t.pages.about.upstreamSourceCode),
        trailing: const Icon(Icons.open_in_new_rounded),
        onTap: () async {
          await UriUtils.tryLaunch(Uri.parse('https://github.com/hiddify/hiddify-app'));
        },
      ),
      ListTile(
        title: Text(t.pages.about.telegramChannel),
        trailing: const Icon(Icons.open_in_new_rounded),
        onTap: () async {
          await UriUtils.tryLaunchAppOrWeb(
            Uri.parse(Constants.telegramChannelAppUrl),
            Uri.parse(Constants.telegramChannelUrl),
          );
        },
      ),
      ListTile(
        title: Text(t.pages.about.termsAndConditions),
        trailing: const Icon(Icons.open_in_new_rounded),
        onTap: () async {
          await UriUtils.tryLaunch(Uri.parse(Constants.termsAndConditionsUrl));
        },
      ),
      ListTile(
        title: Text(t.pages.about.privacyPolicy),
        trailing: const Icon(Icons.open_in_new_rounded),
        onTap: () async {
          await UriUtils.tryLaunch(Uri.parse(Constants.privacyPolicyUrl));
        },
      ),
    ];
    return BlizzardPage(
      appBar: AppBar(
        leading: blizzardToolbarLeading(context),
        title: Text(t.pages.about.title),
        actions: [
          BlizzardMenuAnchor(
            menuChildren: [
              MenuItemButton(
                leadingIcon: const Icon(Icons.copy_rounded),
                onPressed: () => Clipboard.setData(ClipboardData(text: appInfo.format())),
                child: Text(t.common.addToClipboard),
              ),
            ],
            builder: (context, controller, _) => IconButton(
              icon: Icon(AdaptiveIcon(context).more),
              tooltip: MaterialLocalizations.of(context).showMenuTooltip,
              onPressed: () => controller.isOpen ? controller.close() : controller.open(),
            ),
          ),
          const Gap(8),
        ],
      ),
      body: ListView(
        padding: aurora ? const EdgeInsets.all(BlizzardMetrics.screenMargin) : null,
        children: [
          Padding(
            padding: aurora ? const EdgeInsets.only(bottom: 20) : const EdgeInsets.all(16),
            child: Row(
              mainAxisAlignment: aurora ? MainAxisAlignment.start : MainAxisAlignment.center,
              children: [
                LumaMark(size: aurora ? 36 : 64),
                const Gap(16),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(Constants.appName, style: Theme.of(context).textTheme.titleLarge),
                      const Gap(4),
                      Text(
                        aurora
                            ? "${t.common.version} ${appInfo.presentVersion} (${appInfo.buildNumber})"
                            : "${t.common.version} ${appInfo.presentVersion}",
                      ),
                      const Gap(2),
                      const BuildVersions(),
                    ],
                  ),
                ),
              ],
            ),
          ),
          ...conditionalTiles,
          if (conditionalTiles.isNotEmpty) const Gap(8),
          if (aurora) BlizzardSettingsPanel(children: links) else ...links,
        ],
      ),
    );
  }
}
