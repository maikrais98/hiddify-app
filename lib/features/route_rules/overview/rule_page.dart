import 'dart:async';

import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hiddify/core/haptic/haptic_service.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/notification/in_app_notification_controller.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_page.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_presentation.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_toolbar.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_tooltip.dart';
import 'package:hiddify/features/route_rules/notifier/rule_notifier.dart';
import 'package:hiddify/features/route_rules/notifier/rules_notifier.dart';
import 'package:hiddify/features/route_rules/widget/proxy_filter_editor.dart';
import 'package:hiddify/features/route_rules/widget/routing_presentation.dart';
import 'package:hiddify/features/route_rules/widget/setting_checkbox.dart';
import 'package:hiddify/features/route_rules/widget/setting_divider.dart';
import 'package:hiddify/features/route_rules/widget/setting_generic_list.dart';
import 'package:hiddify/features/route_rules/widget/setting_radio.dart';
import 'package:hiddify/features/route_rules/widget/setting_text.dart';
import 'package:hiddify/features/settings/data/config_option_repository.dart';
import 'package:hiddify/hiddifycore/generated/v2/config/route_rule.pb.dart';
import 'package:hiddify/utils/utils.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:protobuf/protobuf.dart';

class RulePage extends HookConsumerWidget {
  const RulePage({super.key, this.ruleListOrder});

  final int? ruleListOrder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final isRuleEdited = ref.watch(isRuleEditedProvider(ruleListOrder));
    final rule = ref.watch(ruleNotifierProvider(ruleListOrder));
    // a built-in rule is shown as it is: its content comes from the app, so nothing here can be changed
    final builtin = BuiltinRule.of(rule);
    final readOnly = builtin != null;
    // a built-in rule is saved under its key (builtin:…): show the name the list shows
    final region = ref.watch(ConfigOptions.region);
    // a tap on a read-only rule shakes a red "cannot be changed" notice in under the bar
    final locked = useState(false);
    final shakes = useState(0);
    void lock() {
      locked.value = true;
      shakes.value++;
    }

    void setChoice<T>(RuleEnum field, T previous, T value) {
      if (!context.mounted || value == previous) return;
      ref.read(ruleNotifierProvider(ruleListOrder).notifier).update<T>(field, value);
      unawaited(ref.read(hapticServiceProvider.notifier).selectionClick());
    }

    useEffect(() {
      if (!locked.value) return null;
      final hide = Timer(const Duration(milliseconds: 2500), () => locked.value = false);
      return hide.cancel;
    }, [locked.value, shakes.value]);
    Future<void> duplicate() async {
      final order = await ref
          .read(rulesNotifierProvider.notifier)
          .duplicateRule(ruleListOrder!, builtinName: builtin!.present(t, region));
      if (!context.mounted) return;
      ref.read(inAppNotificationControllerProvider).showSuccessToast(t.pages.settings.routing.routeRule.duplicated);
      context.pushReplacementNamed('rule', pathParameters: {'orderId': order.toString()});
    }

    final strings = t.pages.settings.routing.routeRule;
    final aurora = BlizzardPresentation.isActive(context);
    final title = readOnly
        ? t.pages.settings.routing.builtinRules.tag
        : ruleListOrder == null && aurora
        ? strings.add
        : strings.rule.title;
    final duplicateLabel = strings.duplicate;
    final rulePath = {'orderId': ruleListOrder?.toString() ?? 'new'};
    final notifier = ref.read(ruleNotifierProvider(ruleListOrder).notifier);

    Widget guard(Widget child) => _Guarded(locked: readOnly, onLockedTap: lock, child: child);
    Widget values(RuleEnum field, List<String> values, {bool useEllipsis = false, bool showPlatformWarning = false}) =>
        SettingGenericList<String>(
          title: field.present(t),
          values: values,
          expandable: true,
          useEllipsis: useEllipsis,
          isPackageName: field == RuleEnum.packageName,
          showPlatformWarning: showPlatformWarning,
          onTap: readOnly
              ? null
              : () => field == RuleEnum.packageName && PlatformUtils.isAndroid
                    ? context.pushNamed('packageNames', pathParameters: rulePath)
                    : context.pushNamed('genericList', pathParameters: {...rulePath, 'ruleEnum': field.name}),
        );

    final identity = [
      guard(
        SettingText(
          title: RuleEnum.name.present(t),
          value: builtin?.present(t, region) ?? rule.name,
          setValue: (value) => notifier.update<String>(RuleEnum.name, value),
        ),
      ),
      guard(
        SettingRadio<Outbound>(
          title: RuleEnum.outbound.present(t),
          values: Outbound.values,
          value: rule.outbound,
          setValue: (value) => setChoice(RuleEnum.outbound, rule.outbound, value),
          defaultValue: Outbound.direct,
          t: strings.rule.outbound,
        ),
      ),
      if (rule.outbound == Outbound.proxy)
        guard(
          ProxyFilterEditor(
            value: rule.proxyFilter,
            onChanged: (value) => notifier.update<String>(RuleEnum.proxyFilter, value),
          ),
        ),
    ];
    final ruleSet = values(RuleEnum.ruleSet, rule.ruleSets, useEllipsis: true);
    final apps = [
      values(
        RuleEnum.packageName,
        rule.packageNames,
        showPlatformWarning: !PlatformUtils.isAndroid && !PlatformUtils.isLinux,
      ),
      values(RuleEnum.processName, rule.processNames, showPlatformWarning: !PlatformUtils.isDesktop),
      values(RuleEnum.processPath, rule.processPaths, showPlatformWarning: !PlatformUtils.isDesktop),
    ];
    final traffic = [
      guard(
        SettingRadio<Network>(
          title: RuleEnum.network.present(t),
          values: Network.values,
          value: rule.network,
          setValue: (value) => setChoice(RuleEnum.network, rule.network, value),
          defaultValue: Network.all,
          t: strings.rule.network,
        ),
      ),
      values(RuleEnum.portRange, rule.portRanges),
      values(RuleEnum.sourcePortRange, rule.sourcePortRanges),
      guard(
        SettingCheckbox(
          title: RuleEnum.protocol.present(t),
          values: Protocol.values,
          selectedValues: rule.protocols,
          setValue: (value) => notifier.update<List<ProtobufEnum>>(RuleEnum.protocol, value),
          t: strings.rule.protocol,
        ),
      ),
    ];
    final addresses = [values(RuleEnum.ipCidr, rule.ipCidrs), values(RuleEnum.sourceIpCidr, rule.sourceIpCidrs)];
    final domains = [
      values(RuleEnum.domain, rule.domains),
      values(RuleEnum.domainSuffix, rule.domainSuffixes),
      values(RuleEnum.domainKeyword, rule.domainKeywords),
      values(RuleEnum.domainRegex, rule.domainRegexes),
    ];
    return BlizzardPage(
      appBar: AppBar(
        leading: blizzardToolbarLeading(context),
        title: aurora ? null : Text(title),
        actions: [
          ...blizzardToolbarActions(context, [
            if (readOnly)
              IconButton(
                tooltip: duplicateLabel,
                onPressed: duplicate,
                icon: const Icon(Icons.copy_rounded),
              ).withBlizzardTooltip()
            else
              IconButton(
                tooltip: t.common.save,
                onPressed: isRuleEdited
                    ? () async {
                        await ref.read(ruleNotifierProvider(ruleListOrder).notifier).save();
                        if (context.mounted) context.pop();
                      }
                    : null,
                icon: const Icon(Icons.check),
              ).withBlizzardTooltip(),
          ]),
          const Gap(8),
        ],
      ),
      body: Column(
        children: [
          if (readOnly)
            _LockedNotice(
              visible: locked.value,
              shake: shakes.value,
              text: t.pages.settings.routing.routeRule.rule.builtinReadOnly,
            ),
          Expanded(
            child: SingleChildScrollView(
              padding: aurora
                  ? const EdgeInsets.fromLTRB(BlizzardMetrics.screenMargin, 12, BlizzardMetrics.screenMargin, 16)
                  : null,
              child: Column(
                children: [
                  if (aurora) ...[
                    RoutingHeading(title),
                    RoutingSection(children: identity),
                    RoutingSection(title: strings.rule.conditions, children: [ruleSet, ...traffic]),
                    RoutingSection(title: strings.rule.addresses, children: addresses),
                    RoutingSection(title: strings.rule.domains, children: domains),
                    RoutingSection(title: strings.rule.onlyTunMode, children: apps),
                  ] else ...[
                    ...identity,
                    const SettingDivider(),
                    ruleSet,
                    SettingDivider(title: strings.rule.onlyTunMode),
                    ...apps,
                    const SettingDivider(),
                    ...traffic,
                    const SettingDivider(),
                    ...addresses,
                    const SettingDivider(),
                    ...domains,
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The red notice that a built-in rule cannot be changed: slides in and shakes on each tap, then fades.
class _LockedNotice extends HookWidget {
  const _LockedNotice({required this.visible, required this.shake, required this.text});

  final bool visible;
  final int shake;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final controller = useAnimationController(duration: const Duration(milliseconds: 400));
    useEffect(() {
      if (visible) controller.forward(from: 0);
      return null;
    }, [shake, visible]);
    // made once: useAnimation rebuilds on every frame of the shake, and a CurvedAnimation made in
    // build listens to the controller until it is disposed, one more on every frame
    final shakeAnimation = useMemoized(
      () => controller.drive(
        TweenSequence<double>([
          TweenSequenceItem(tween: Tween(begin: 0, end: -8), weight: 1),
          TweenSequenceItem(tween: Tween(begin: -8, end: 8), weight: 2),
          TweenSequenceItem(tween: Tween(begin: 8, end: -4), weight: 2),
          TweenSequenceItem(tween: Tween(begin: -4, end: 0), weight: 1),
        ]).chain(CurveTween(curve: Curves.easeOut)),
      ),
      [controller],
    );
    final offset = useAnimation(shakeAnimation);
    return AnimatedSize(
      duration: const Duration(milliseconds: 200),
      child: AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: const Duration(milliseconds: 200),
        child: visible
            ? Transform.translate(
                offset: Offset(offset, 0),
                child: Container(
                  width: double.infinity,
                  margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.lock_rounded, size: 18, color: theme.colorScheme.onErrorContainer),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          text,
                          style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onErrorContainer),
                        ),
                      ),
                    ],
                  ),
                ),
              )
            : const SizedBox.shrink(),
      ),
    );
  }
}

class _Guarded extends StatelessWidget {
  const _Guarded({required this.locked, required this.onLockedTap, required this.child});

  final bool locked;
  final VoidCallback onLockedTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!locked) return child;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onLockedTap,
      child: AbsorbPointer(child: child),
    );
  }
}
