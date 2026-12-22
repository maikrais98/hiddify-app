import 'package:gap/gap.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_sheet.dart';
import 'package:hiddify/features/proxy/data/proxy_data_providers.dart';
import 'package:hiddify/features/proxy/service_check/service_check_view.dart';
import 'package:hiddify/hiddifycore/generated/v2/hcore/hcore.pb.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The service check of one proxy, run by the core while something shows it: closing that stops
/// the checks, and nothing of it runs otherwise. An empty tag is the proxy in use.
final serviceCheckProvider = StreamProvider.autoDispose.family<ServiceCheckReport, String>(
  (ref, tag) => ref.watch(proxyRepositoryProvider).checkServices(tag),
  // a failed check is not run again by itself: each run asks every service once more
  retry: (_, _) => null,
);

/// Whether ChatGPT, Netflix, Google Search and the like work through [tag], and where they place
/// it, as the core finds through that proxy alone.
class ServiceCheckDialog extends ConsumerWidget {
  const ServiceCheckDialog({super.key, required this.tag, required this.name});

  final String tag;
  final String name;

  static Future<void> show(BuildContext context, {required String tag, required String name}) =>
      showBlizzardSheet<void>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        showDragHandle: true,
        useSafeArea: true,
        builder: (_) => ServiceCheckDialog(tag: tag, name: name),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final strings = t.dialogs.serviceCheck;
    final theme = Theme.of(context);
    final check = ref.watch(serviceCheckProvider(tag));
    final report = check.value;
    final running = check.isLoading || (report != null && !report.done);
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .8),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(20, 4, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text(strings.title, style: theme.textTheme.headlineSmall)),
                IconButton(
                  tooltip: t.common.close,
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      [name, if (report != null && report.ip.isNotEmpty) strings.seenAs(ip: report.ip)].join(' · '),
                      style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                    const Gap(16),
                    ServiceCheckBody(check: check, scrolls: false),
                  ],
                ),
              ),
            ),
            const Gap(12),
            OverflowBar(
              alignment: MainAxisAlignment.spaceBetween,
              spacing: 8,
              children: [
                const ServiceRequestButton(),
                FilledButton.tonalIcon(
                  onPressed: running ? null : () => ref.invalidate(serviceCheckProvider(tag)),
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: Text(strings.checkAgain),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// A check's results, or why it could not run, or a spinner before the first answer.
class ServiceCheckBody extends ConsumerWidget {
  const ServiceCheckBody({super.key, required this.check, this.scrolls = true});

  final AsyncValue<ServiceCheckReport> check;

  /// Scrolls by itself: false inside a list that scrolls already.
  final bool scrolls;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final theme = Theme.of(context);
    final report = check.value;
    if (report == null) {
      if (check.hasError) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
          child: Text(
            t.dialogs.serviceCheck.failed(error: '${check.error}'),
            style: TextStyle(color: theme.colorScheme.error),
          ),
        );
      }
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (!scrolls) return ServiceCheckResults(report);
    return SingleChildScrollView(
      child: Padding(padding: const EdgeInsets.only(bottom: 8), child: ServiceCheckResults(report)),
    );
  }
}
