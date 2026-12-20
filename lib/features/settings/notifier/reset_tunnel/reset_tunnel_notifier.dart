import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/notification/in_app_notification_controller.dart';
import 'package:hiddify/hiddifycore/hiddify_core_service_provider.dart';
import 'package:hiddify/utils/custom_loggers.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'reset_tunnel_notifier.g.dart';

@riverpod
class ResetTunnelNotifier extends _$ResetTunnelNotifier with AppLogger {
  @override
  Future<void> build() async {}

  Future<void> run() async {
    if (state.isLoading) return;
    final service = ref.read(hiddifyCoreServiceProvider);
    final t = ref.read(translationsProvider).requireValue;
    final notifications = ref.read(inAppNotificationControllerProvider);
    state = const AsyncLoading();
    final result = await AsyncValue.guard(() => service.resetTunnel().getOrElse((err) => throw err).run());
    if (result case AsyncError(:final error)) {
      loggy.warning('error resetting tunnel', error);
      notifications.showErrorToast(t.pages.settings.resetTunnelFailed);
    }
    if (ref.mounted) state = result.whenData<void>((_) {});
  }
}
