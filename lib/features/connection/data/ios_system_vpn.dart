import 'package:hiddify/core/directories/directories_provider.dart';
import 'package:hiddify/core/preferences/general_preferences.dart';
import 'package:hiddify/features/connection/data/connection_repository.dart';
import 'package:hiddify/features/connection/data/system_vpn_selection.dart';
import 'package:hiddify/features/profile/data/profile_data_mapper.dart';
import 'package:hiddify/features/profile/data/profile_data_providers.dart';
import 'package:hiddify/features/settings/data/config_option_data_providers.dart';
import 'package:hiddify/features/settings/data/config_option_repository.dart';
import 'package:hiddify/hiddifycore/hiddify_core_service_provider.dart';
import 'package:hiddify/hiddifycore/init_signal.dart';
import 'package:hiddify/singbox/model/singbox_config_enum.dart';
import 'package:hiddify/utils/platform_utils.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:logging/logging.dart';

final systemVpnSelectionProvider = Provider<SystemVpnSelection?>(
  (ref) => PlatformUtils.isIOS ? createSystemVpnSelection(ref) : null,
);

SystemVpnSelection createSystemVpnSelection(Ref ref) {
  final directory = ref.watch(appDirectoriesProvider).requireValue.workingDir;
  final log = Logger('SystemVPN');
  return SystemVpnSelection(
    directory,
    onFailure: () => log.warning('System VPN selection unavailable'),
    prepare: () async {
      // Read after commit, even if the UI has yet to receive the new row.
      final active = (await ref.read(profileDataSourceProvider).watchActiveProfile().first)?.toEntity();
      if (active == null) return null;
      final options = ref
          .read(configOptionRepositoryProvider)
          .fullOptionsOverrided(active.profileOverride())
          .getOrElse((failure) => throw failure);
      if (!options.enableTun) return null;
      // A background preparation must never display or silently accept a licence.
      final allowed = switch (options.chainModeInUse) {
        ChainMode.warp => ref.read(Preferences.warpConsentGiven),
        ChainMode.psiphon => ref.read(Preferences.psiphonConsentGiven),
        ChainMode.profile || null => true,
      };
      if (!allowed) return null;
      final resolved = await resolveChainProfile(options, ref.read(profilePathResolverProvider));
      await ref.read(hiddifyCoreServiceProvider).prepareSystemVpn(resolved);
      return active.id;
    },
  );
}

/// Installed once after foreground core setup. No auto-connect and no change
/// to the user's iOS VPN configuration or the running background session.
Future<void> watchSystemVpnSettings(ProviderContainer container) async {
  final selection = container.read(systemVpnSelectionProvider);
  if (selection == null) return;
  container.listen(ConfigOptions.singboxConfigOptions, (_, _) => selection.refresh());
  container.listen(Preferences.warpConsentGiven, (_, _) => selection.refresh());
  container.listen(Preferences.psiphonConsentGiven, (_, _) => selection.refresh());
  // A transfer can finish while the foreground core is closed. Retry only
  // a failed preparation, not every background channel replacement.
  container.listen(coreRestartSignalProvider, (_, _) => selection.restoreIfNeeded());
  await selection.refresh();
}
