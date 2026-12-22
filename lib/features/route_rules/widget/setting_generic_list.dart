import 'package:flutter/services.dart';
import 'package:gap/gap.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/notification/in_app_notification_controller.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_popup.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_presentation.dart';
import 'package:hiddify/features/route_rules/widget/routing_presentation.dart';
import 'package:hiddify/features/route_rules/widget/setting_detail_chips.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class SettingGenericList<T extends Object> extends ConsumerWidget {
  const SettingGenericList({
    super.key,
    required this.title,
    required this.values,
    required this.onTap,
    this.useEllipsis = false,
    this.isPackageName = false,
    this.showPlatformWarning = false,
    this.expandable = false,
  });

  final String title;
  final List<T> values;
  final GestureTapCallback? onTap;
  final bool useEllipsis;

  /// Offer a dialog with every value in full, opened from the count or, when there is no [onTap], from the row.
  final bool expandable;
  final bool isPackageName;
  final bool showPlatformWarning;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final theme = Theme.of(context);
    final aurora = BlizzardPresentation.isActive(context);
    final canExpand = expandable && values.isNotEmpty;
    Future<void> copyValues(BuildContext context) async {
      final notifications = ref.read(inAppNotificationControllerProvider);
      await Clipboard.setData(ClipboardData(text: values.join('\n')));
      if (context.mounted) notifications.showSuccessToast(t.common.msg.export.clipboard.success);
    }

    void showAll() {
      if (aurora) {
        showRoutingSheet<void>(
          context: context,
          title: title,
          rows: (context) => [
            for (final value in values)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: BlizzardSpacing.s16, vertical: BlizzardSpacing.s12),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: SelectableText('$value', textDirection: TextDirection.ltr, style: theme.textTheme.bodyMedium),
                ),
              ),
          ],
          footer: (context) => Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                minimumSize: const Size.square(BlizzardMetrics.minimumTarget),
              ),
              onPressed: () => copyValues(context),
              child: Text(t.pages.settings.routing.routeRule.copyAll),
            ),
          ),
        );
        return;
      }

      showBlizzardDialog<void>(
        context: context,
        builder: (context) => BlizzardDialog(
          insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          child: SizedBox(
            width: 420,
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(20, 20, 20, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Semantics(header: true, child: Text(title, style: theme.textTheme.headlineSmall)),
                  const Gap(8),
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: values.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, index) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: isPackageName
                            ? AndroidAppInfo(packageName: '${values[index]}')
                            : SelectableText(
                                '${values[index]}',
                                textDirection: TextDirection.ltr,
                                style: theme.textTheme.bodyMedium,
                              ),
                      ),
                    ),
                  ),
                  const Gap(8),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 8,
                    children: [
                      TextButton(
                        style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(48, 48)),
                        onPressed: () => copyValues(context),
                        child: Text(t.pages.settings.routing.routeRule.copyAll, textAlign: TextAlign.start),
                      ),
                      TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(t.common.close)),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final trailing = canExpand
        ? Tooltip(
            message: t.common.showMore,
            child: TextButton.icon(
              style: TextButton.styleFrom(
                minimumSize: const Size.square(BlizzardMetrics.minimumTarget),
                padding: const EdgeInsets.symmetric(horizontal: 6),
              ),
              onPressed: showAll,
              iconAlignment: IconAlignment.end,
              icon: Icon(Icons.open_in_full_rounded, size: 16, color: theme.colorScheme.onSurfaceVariant),
              label: Text('${values.length}'),
            ),
          )
        : aurora
        ? (onTap == null ? null : const Icon(Icons.chevron_right_rounded))
        : Text('${values.length}');

    if (aurora) {
      return Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              title: Text(title),
              subtitle: showPlatformWarning
                  ? Text(t.pages.settings.routing.routeRule.rule.notAvailableInThisPlatform)
                  : null,
              trailing: trailing,
              onTap: onTap ?? (canExpand ? showAll : null),
            ),
            if (values.isNotEmpty)
              SettingDetailChips<T>(values: values, useEllipsis: useEllipsis, isPackageName: isPackageName),
          ],
        ),
      );
    }
    return Material(
      child: InkWell(
        onTap: onTap ?? (canExpand ? showAll : null),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(
              title: showPlatformWarning
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(size: 16, Icons.warning_rounded, color: Colors.amber),
                            const Gap(2),
                            Flexible(
                              child: Text(
                                t.pages.settings.routing.routeRule.rule.notAvailableInThisPlatform,
                                style: theme.textTheme.labelSmall!.copyWith(color: theme.colorScheme.onSurfaceVariant),
                              ),
                            ),
                          ],
                        ),
                        Text(title),
                      ],
                    )
                  : Text(title),
              trailing: trailing,
            ),
            if (values.isNotEmpty)
              SettingDetailChips<T>(values: values, useEllipsis: useEllipsis, isPackageName: isPackageName),
          ],
        ),
      ),
    );
  }
}
