import 'package:flutter/foundation.dart';
import 'package:hiddify/core/haptic/haptic_service.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/preferences/general_preferences.dart';
import 'package:hiddify/core/router/go_router/helper/active_breakpoint_notifier.dart';
import 'package:hiddify/core/theme/app_theme_mode.dart';
import 'package:hiddify/core/theme/blizzard_theme.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:hiddify/core/theme/theme_preferences.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_sheet.dart';
import 'package:hiddify/core/widget/blizzard/design_banner.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class DesignPicker extends ConsumerWidget {
  const DesignPicker({super.key, this.featured = false, this.onOpen});
  final bool featured;
  final VoidCallback? onOpen;

  static bool supported(BuildContext context) =>
      blizzardVisuals && !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS && Breakpoint(context).isMobile();

  static LumaDesign effectiveDesign(BuildContext context, LumaDesign saved) =>
      supported(context) ? LumaDesign.spectrum : saved;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final labels = t.pages.settings.general.design;
    final current = ref.watch(Preferences.design);
    final mode = ref.watch(themePreferencesProvider);
    final dark =
        mode == AppThemeMode.dark ||
        (mode == AppThemeMode.system && MediaQuery.platformBrightnessOf(context) == Brightness.dark);
    String name(LumaDesign design) => switch (design) {
      LumaDesign.aurora => labels.aurora,
      LumaDesign.spectrum => labels.spectrum,
      LumaDesign.orbit => labels.orbit,
    };
    Future<void> choose() async {
      final chosen = await showBlizzardSheet<LumaDesign>(
        context: context,
        isScrollControlled: true,
        useRootNavigator: true,
        builder: (context) => SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    children: [
                      Expanded(child: Text(labels.title, style: Theme.of(context).textTheme.headlineSmall)),
                      IconButton(
                        tooltip: t.common.cancel,
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                ),
                if (!dark) Padding(padding: const EdgeInsets.all(8), child: Text(labels.darkNote)),
                for (final design in LumaDesign.values)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Semantics(
                      selected: dark && current == design,
                      child: Material(
                        color: design.background,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(20),
                          side: BorderSide(
                            color: dark && current == design ? design.accent : BlizzardPalette.separator,
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          key: ValueKey('design_${design.name}'),
                          onTap: () => Navigator.pop(context, design),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Row(
                              children: [
                                _Art(design: design, width: 76),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Text(
                                    name(design),
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleMedium?.copyWith(color: BlizzardPalette.primary),
                                  ),
                                ),
                                if (dark && current == design) Icon(Icons.check_circle, color: design.accent),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
      if (chosen == null || !context.mounted) return;
      final appearance = ref.read(themePreferencesProvider.notifier);
      await ref.read(Preferences.design.notifier).update(chosen);
      if (!dark) await appearance.changeThemeMode(AppThemeMode.dark);
      if (context.mounted && (!dark || current != chosen)) ref.read(hapticServiceProvider.notifier).selectionClick();
    }

    const key = ValueKey('design_picker');
    if (featured && dark) {
      return DesignBanner(key: key, caption: labels.title, title: name(current), onTap: onOpen ?? choose);
    }
    return ListTile(
      key: key,
      leading: _Art(design: current, width: 44),
      title: Text(labels.title),
      subtitle: Text(dark ? name(current) : mode.present(t)),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: onOpen ?? choose,
    );
  }
}

class _Art extends StatelessWidget {
  const _Art({required this.design, required this.width});
  final LumaDesign design;
  final double width;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(12),
    child: ColoredBox(
      color: design.background,
      child: Image.asset(
        design.art,
        width: width,
        height: width * .8,
        fit: BoxFit.cover,
        cacheWidth: 288,
        excludeFromSemantics: true,
      ),
    ),
  );
}
