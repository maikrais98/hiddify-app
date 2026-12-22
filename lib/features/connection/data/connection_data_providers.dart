import 'package:hiddify/core/directories/directories_provider.dart';
import 'package:hiddify/features/connection/data/connection_repository.dart';
import 'package:hiddify/features/connection/data/ios_system_vpn.dart';
import 'package:hiddify/features/connection/notifier/connection_notifier.dart';
import 'package:hiddify/features/profile/data/profile_data_providers.dart';
import 'package:hiddify/features/settings/data/config_option_data_providers.dart';
import 'package:hiddify/hiddifycore/hiddify_core_service_provider.dart';
import 'package:hiddify/singbox/model/singbox_config_enum.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'connection_data_providers.g.dart';

/// Mode of the running session, which can differ from a pending settings change.
final appliedServiceModeProvider = Provider<ServiceMode?>((ref) {
  if (!ref.watch(serviceRunningProvider)) return null;
  final options = ref.watch(connectionRepositoryProvider).configOptionsSnapshot;
  if (options == null) return null;
  if (options.routerMode) return ServiceMode.router;
  if (options.enableTun) return ServiceMode.tun;
  return options.setSystemProxy ? ServiceMode.systemProxy : ServiceMode.proxy;
});

@Riverpod(keepAlive: true)
ConnectionRepository connectionRepository(Ref ref) {
  return ConnectionRepositoryImpl(
    ref: ref,
    systemVpn: ref.watch(systemVpnSelectionProvider),
    directories: ref.watch(appDirectoriesProvider).requireValue,
    configOptionRepository: ref.watch(configOptionRepositoryProvider),
    singbox: ref.watch(hiddifyCoreServiceProvider),
    profilePathResolver: ref.watch(profilePathResolverProvider),
  );
}
