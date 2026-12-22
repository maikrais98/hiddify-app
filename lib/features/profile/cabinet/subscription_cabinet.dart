import 'package:flutter/foundation.dart';
import 'package:hiddify/core/router/bottom_sheets/bottom_sheets_notifier.dart';
import 'package:hiddify/core/router/go_router/helper/active_breakpoint_notifier.dart';
import 'package:hiddify/features/profile/cabinet/simple_subscription_page.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

bool hasCompactSubscriptionCabinet(BuildContext context) =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS && Breakpoint(context).isMobile();

/// Browse profiles without changing the profile used by the VPN.
Future<void> showSubscriptionCabinet(BuildContext context, {ProfileEntity? profile, bool simple = false}) async {
  final cabinet = InheritedTheme.captureAll(
    context,
    SimpleSubscriptionPage(profileId: profile?.id, showManagement: !simple),
  );
  final add = await Navigator.of(
    context,
    rootNavigator: true,
  ).push<bool>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => cabinet));
  if (add == true && context.mounted) {
    await ProviderScope.containerOf(
      context,
      listen: false,
    ).read(bottomSheetsNotifierProvider.notifier).showAddProfile();
  }
}
