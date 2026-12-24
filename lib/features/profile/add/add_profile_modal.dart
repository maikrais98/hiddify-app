import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hiddify/core/haptic/haptic_service.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/model/constants.dart';
import 'package:hiddify/core/router/go_router/go_router_notifier.dart';
import 'package:hiddify/core/theme/blizzard_theme.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_glass.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_presentation.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_toolbar.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_tooltip.dart';
import 'package:hiddify/features/profile/add/phone_import/phone_import_notifier.dart';
import 'package:hiddify/features/profile/add/phone_import/phone_import_panel.dart';
import 'package:hiddify/features/profile/add/phone_import/phone_import_server.dart';
import 'package:hiddify/features/profile/add/profile_files.dart';
import 'package:hiddify/features/profile/add/widgets/widgets.dart';
import 'package:hiddify/features/profile/config_editor/pages/manual_profile_page.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hiddify/features/profile/notifier/profile_notifier.dart';
import 'package:hiddify/features/settings/widget/design_picker.dart';
import 'package:hiddify/features/simple/interface_mode.dart';
import 'package:hiddify/features/simple/simple_label.dart';
import 'package:hiddify/utils/utils.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class AddProfileModal extends HookConsumerWidget {
  const AddProfileModal({super.key, this.url, this.files, this.paste = false});
  final String? url;

  /// Files the system opened with the app, which the user agreed to add.
  final List<ProfileFile>? files;

  /// Whether to add what the clipboard holds as the sheet opens, as its clipboard button does: a link,
  /// a config, or on desktop the image of a QR code (the app's paste shortcut).
  final bool paste;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isLoading = ref.watch(addProfileNotifierProvider).isLoading;
    final currentWidget = ref.watch(addProfilePageNotifierProvider);
    // On Android TV the sheet serves the page a phone sends a link to, while it is open; each
    // link waits for the user to import it here.
    if (ref.watch(isAndroidTvProvider).value ?? false) {
      ref.listen(phoneImportProvider, (previous, next) {
        final seen = previous?.value?.entries ?? const [];
        for (final entry in next.value?.entries ?? const <PhoneEntry>[]) {
          if (!seen.contains(entry)) _reviewPhoneEntry(context, ref, entry);
        }
      });
    }
    ref.listen(addProfileNotifierProvider, (previous, next) {
      if (next case AsyncData(value: final _?)) {
        if (previous?.isLoading == true && DesignPicker.supported(context)) {
          ref.read(hapticServiceProvider.notifier).lightImpact();
        }
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted && context.canPop()) context.pop();
        });
      }
    });

    useMemoized(() async {
      await Future.delayed(const Duration(milliseconds: 200));
      if (paste && context.mounted) {
        if (isLoading) return;
        await addFromClipboard(ref);
      } else if (url != null && context.mounted) {
        if (isLoading) return;
        ref.read(addProfileNotifierProvider.notifier).addClipboard(url!);
      } else if (files != null && context.mounted) {
        if (isLoading) return;
        ref.read(addProfileNotifierProvider.notifier).addFiles(files!);
      }
    });
    return SafeArea(
      child: isLoading
          ? const ProfileLoading()
          : switch (currentWidget) {
              AddProfilePages.options => const AddProfileOptions(),
              AddProfilePages.manual => const AddProfileManual(),
            },
    );
  }

  Future<void> _reviewPhoneEntry(BuildContext context, WidgetRef ref, PhoneEntry entry) async {
    final import = await showDialog<bool>(
      context: context,
      builder: (_) => PhoneEntryDialog(entry: entry),
    );
    if (!context.mounted) return;
    ref.read(phoneImportProvider.notifier).handled(entry);
    if (import ?? false) await ref.read(addProfileNotifierProvider.notifier).addClipboard(entry.text);
  }
}

/// The add profile sheet's sizes as fractions of [height]. [initial], [min]
/// and [fullHeight] are in pixels, [max] is already a fraction.
///
/// On a low screen (a TV in landscape) the buttons alone can be taller than
/// 85% of it, or than all of it, while DraggableScrollableSheet asserts
/// min <= initial <= max <= 1. So the sheet may grow as far as the buttons
/// need, and the other two sizes are kept inside that.
@visibleForTesting
({double initial, double min, double max}) addProfileSheetSizes({
  required double initial,
  required double min,
  required double max,
  required double fullHeight,
  required double height,
}) {
  final maxSize = math.min(1.0, math.max(max, fullHeight / height));
  final initialSize = math.min(initial / height, maxSize);
  return (initial: initialSize, min: math.min(min / height, initialSize), max: maxSize);
}

class AddProfileOptions extends HookConsumerWidget {
  const AddProfileOptions({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // final isLoadingProfile = ref.watch(addProfileNotifierProvider).isLoading;
    final isTv = ref.watch(isAndroidTvProvider).value ?? false;
    if (DesignPicker.supported(context) && !isTv) {
      final simple = simpleHomeEnabled(context, ref);
      final t = ref.watch(translationsProvider).requireValue;
      return LayoutBuilder(
        builder: (context, constraints) => ConstrainedBox(
          constraints: BoxConstraints(maxHeight: constraints.maxHeight * .94),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(BlizzardSpacing.s16),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: SimpleLabel(
                        simple ? t.pages.home.addSubscription : t.pages.profiles.add,
                        style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                  if (BlizzardPresentation.isActive(context)) const BlizzardSheetCloseButton() else const CloseButton(),
                ],
              ),
              const Gap(20),
              const FixBtns(height: BlizzardMetrics.rowMinHeight, asRows: true),
            ],
          ),
        ),
      );
    }
    // a TV has no camera to scan with, so it has three buttons; a desktop scans its screen, and
    // has "Other device" too, which a TV does not need since it shows that panel itself
    final threeButtons = isTv;
    final isDesktop = PlatformUtils.isDesktop;
    final gapCount = threeButtons
        ? AddProfileModalConst.fixBtnsGapCountTv
        : isDesktop
        ? AddProfileModalConst.fixBtnsGapCountDesktop
        : AddProfileModalConst.fixBtnsGapCount;
    final itemCount = threeButtons
        ? AddProfileModalConst.fixBtnsItemCountTv
        : isDesktop
        ? AddProfileModalConst.fixBtnsItemCountDesktop
        : AddProfileModalConst.fixBtnsItemCount;
    return LayoutBuilder(
      builder: (context, constraints) {
        final fixBtnsHeight = (constraints.maxWidth - AddProfileModalConst.fixBtnsGap * gapCount) / itemCount;
        final phoneHeight = isTv ? PhoneImportPanel.heightOf(context) + AddProfileModalConst.fixBtnsGap : 0;
        final fullHeight = fixBtnsHeight + phoneHeight + 32;
        final sizes = addProfileSheetSizes(
          initial: fullHeight,
          min: fullHeight,
          max: fullHeight / constraints.maxHeight,
          fullHeight: fullHeight,
          height: constraints.maxHeight,
        );
        return DraggableScrollableSheet(
          initialChildSize: sizes.initial,
          minChildSize: sizes.min,
          maxChildSize: sizes.max,
          expand: false,
          // the desktop's paste shortcut does what the clipboard button does
          builder: (context, scrollController) => CallbackShortcuts(
            bindings: {
              if (isDesktop)
                SingleActivator(LogicalKeyboardKey.keyV, control: !Platform.isMacOS, meta: Platform.isMacOS): () =>
                    addFromClipboard(ref),
            },
            // takes the keys only: a screen reader reads the buttons as before
            child: Focus(
              autofocus: true,
              includeSemantics: false,
              child: Column(
                children: [
                  const Gap(AddProfileModalConst.fixBtnsGap),
                  FixBtns(height: fixBtnsHeight, canScan: !isTv),
                  if (isTv) ...[const Gap(AddProfileModalConst.fixBtnsGap), const PhoneImportPanel()],
                  const Spacer(),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class AddProfileManual extends HookConsumerWidget {
  const AddProfileManual({super.key});

  String _genSliderText(Translations t, int sliderValue) {
    if (sliderValue == 0) {
      return t.common.auto;
    } else if (sliderValue < 24) {
      return t.common.interval.hour(n: sliderValue);
    }
    final day = t.common.interval.day(n: sliderValue ~/ 24);
    final hour = t.common.interval.hour(n: sliderValue % 24);
    return '$day $hour';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final t = ref.watch(translationsProvider).requireValue;
    final simple = simpleHomeEnabled(context, ref);
    final mobile = DesignPicker.supported(context);
    final spectrum = BlizzardEligibility.designOf(context) == LumaDesign.spectrum;
    void goBack() => ref.read(addProfilePageNotifierProvider.notifier).goOptions();
    final formKey = useMemoized(() => GlobalKey<FormState>());
    final formScroll = useScrollController();
    final nameTextController = useTextEditingController();
    final urlTextController = useTextEditingController();
    final isAutoUpdateDisable = useState<bool>(false);
    final updateInterval = useState(.0);
    final sliderFocusNode = useFocusNode(
      onKeyEvent: (node, event) {
        if (KeyboardConst.verticalArrows.contains(event.logicalKey) && event is KeyDownEvent) {
          if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
            node.previousFocus();
          } else {
            node.nextFocus();
          }
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
    );
    return Form(
      key: formKey,
      autovalidateMode: AutovalidateMode.onUserInteractionIfError,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 8, 12),
            child: Row(
              children: [
                if (mobile) ...[
                  if (spectrum)
                    SpectrumSheetControl(child: BackButton(onPressed: goBack))
                  else
                    BlizzardGlass(
                      active: BlizzardPresentation.isActive(context),
                      radius: BlizzardRadii.pill,
                      child: BackButton(onPressed: goBack),
                    ),
                  const Gap(12),
                ],
                Expanded(
                  child: Semantics(
                    header: true,
                    child: SimpleLabel(
                      simple ? t.pages.configEditor.manual.subscriptionTitle : t.common.manually,
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                ),
                if (spectrum) const BlizzardSheetCloseButton(),
                if (!mobile)
                  IconButton(
                    tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                    icon: const Icon(Icons.close),
                    onPressed: () => ref.read(addProfilePageNotifierProvider.notifier).goOptions(),
                  ).withBlizzardTooltip(),
              ],
            ),
          ),
          Flexible(
            child: Scrollbar(
              controller: formScroll,
              thumbVisibility: MediaQuery.textScalerOf(context).scale(16) > 20,
              child: SingleChildScrollView(
                controller: formScroll,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!simple)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                        child: _BuildProfileCard(
                          title: t.pages.configEditor.manual.entry,
                          subtitle: t.pages.configEditor.manual.entryHint,
                          onTap: () {
                            // the sheet closes and the editor opens as a page of its own
                            Navigator.of(context).pop();
                            rootNavKey.currentState?.push(
                              MaterialPageRoute<void>(builder: (_) => const ManualProfilePage()),
                            );
                          },
                        ),
                      ),
                    if (!simple)
                      Padding(
                        padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 8),
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: Text(
                            t.pages.configEditor.manual.subscriptionTitle,
                            style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.primary),
                          ),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: CustomTextFormField(
                        maxLines: 1,
                        controller: nameTextController,
                        validator: (value) =>
                            (value?.trim().isEmpty ?? true) ? t.pages.profileDetails.form.emptyName : null,
                        label: t.common.name,
                        hint: t.pages.profileDetails.form.nameHint,
                      ),
                    ),
                    const Gap(16),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: TextFormField(
                        controller: urlTextController,
                        keyboardType: TextInputType.url,
                        textDirection: TextDirection.ltr,
                        textInputAction: TextInputAction.done,
                        autocorrect: false,
                        enableSuggestions: false,
                        enableIMEPersonalizedLearning: false,
                        smartDashesType: SmartDashesType.disabled,
                        smartQuotesType: SmartQuotesType.disabled,
                        decoration: InputDecoration(
                          isDense: true,
                          labelText: t.common.url,
                          hintText: t.pages.profileDetails.form.urlHint,
                          errorMaxLines: 5,
                        ),
                        validator: (value) =>
                            isUrl(value?.trim() ?? '') ? null : t.pages.profileDetails.form.subscriptionUrlError,
                      ),
                    ),
                    const Gap(16),
                    if (mobile)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Material(
                          color: theme.inputDecorationTheme.fillColor,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(
                              spectrum ? SpectrumSheet.fieldRadius : BlizzardRadii.field,
                            ),
                            side: theme.inputDecorationTheme.enabledBorder?.borderSide ?? BorderSide.none,
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: ListTileTheme.merge(
                            tileColor: Colors.transparent,
                            child: SwitchListTile.adaptive(
                              title: SimpleLabel(
                                t.pages.profileDetails.form.disableAutoUpdate,
                                style: theme.textTheme.bodyLarge,
                              ),
                              value: isAutoUpdateDisable.value,
                              onChanged: (value) => isAutoUpdateDisable.value = value,
                            ),
                          ),
                        ),
                      )
                    else
                      SwitchListTile.adaptive(
                        title: Text(
                          t.pages.profileDetails.form.disableAutoUpdate,
                          style: theme.textTheme.titleSmall!.copyWith(color: theme.colorScheme.onSurface),
                        ),
                        value: isAutoUpdateDisable.value,
                        onChanged: (value) => isAutoUpdateDisable.value = value,
                      ),
                    AnimatedSize(
                      alignment: Alignment.topCenter,
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 300),
                      curve: Curves.easeInOut,
                      child: !isAutoUpdateDisable.value
                          ? Container(
                              margin: spectrum ? const EdgeInsets.fromLTRB(16, 10, 16, 4) : null,
                              decoration: spectrum
                                  ? BoxDecoration(
                                      color: LumaDesign.spectrum.control,
                                      borderRadius: BorderRadius.circular(SpectrumSheet.fieldRadius),
                                    )
                                  : null,
                              child: Column(
                                children: [
                                  Gap(spectrum ? 10 : 22),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 16),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: SimpleLabel(
                                            t.pages.profileDetails.form.autoUpdateInterval,
                                            style: theme.textTheme.titleSmall!.copyWith(
                                              color: theme.colorScheme.onSurface,
                                            ),
                                          ),
                                        ),
                                        Text(
                                          _genSliderText(t, updateInterval.value.round()),
                                          style: theme.textTheme.bodyMedium!.copyWith(
                                            color: theme.colorScheme.onSurfaceVariant,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const Gap(4),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 10),
                                    child: Slider(
                                      focusNode: sliderFocusNode,
                                      value: updateInterval.value,
                                      max: 96,
                                      divisions: 96,
                                      label: updateInterval.value.round().toString(),
                                      onChanged: (double value) => updateInterval.value = value,
                                    ),
                                  ),
                                ],
                              ),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],
                ),
              ),
            ),
          ),

          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: Row(
              children: [
                Expanded(
                  child: FilledButton(
                    style: mobile
                        ? FilledButton.styleFrom(minimumSize: const Size(0, 52), shape: const StadiumBorder())
                        : null,
                    child: Text(t.common.add),
                    onPressed: () async {
                      final errors = formKey.currentState!.validateGranularly();
                      if (errors.isNotEmpty) {
                        final field = errors.first;
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (field.mounted) Scrollable.ensureVisible(field.context, alignment: 0.5);
                        });
                        return;
                      }
                      final i = updateInterval.value.toInt();
                      final interval = i > 0 ? i : null;
                      await ref
                          .read(addProfileNotifierProvider.notifier)
                          .addManual(
                            url: urlTextController.text.trim(),
                            userOverride: UserOverride(
                              name: nameTextController.text.trim(),
                              isAutoUpdateDisable: isAutoUpdateDisable.value,
                              updateInterval: interval,
                            ),
                          );
                    },
                  ),
                ),
              ],
            ),
          ),
          // const Gap(16),
        ],
      ),
    );
  }
}

/// The way into the config editor for a profile made by hand: a card above the subscription link's form.
class _BuildProfileCard extends StatelessWidget {
  const _BuildProfileCard({required this.title, required this.subtitle, required this.onTap});

  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final aurora = BlizzardPresentation.isActive(context);
    return Material(
      color: aurora ? scheme.surfaceContainerHigh : scheme.primaryContainer.withValues(alpha: .55),
      borderRadius: BorderRadius.circular(aurora ? BlizzardRadii.card : 16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(color: scheme.primary, borderRadius: BorderRadius.circular(14)),
                child: Icon(Icons.tune_rounded, color: scheme.onPrimary),
              ),
              const Gap(14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: theme.textTheme.titleSmall?.copyWith(color: scheme.onPrimaryContainer)),
                    const Gap(2),
                    Text(
                      subtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onPrimaryContainer.withValues(alpha: .8),
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: scheme.onPrimaryContainer),
            ],
          ),
        ),
      ),
    );
  }
}
