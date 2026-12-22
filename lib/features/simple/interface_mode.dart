import 'package:go_router/go_router.dart';
import 'package:hiddify/core/haptic/haptic_service.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/preferences/general_preferences.dart';
import 'package:hiddify/core/theme/app_theme_mode.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:hiddify/core/theme/theme_preferences.dart';
import 'package:hiddify/core/utils/preferences_utils.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_presentation.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_sheet.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_toolbar.dart';
import 'package:hiddify/features/home/orbit/orbit_city.dart';
import 'package:hiddify/features/settings/widget/app_icon_picker.dart';
import 'package:hiddify/features/settings/widget/design_picker.dart';
import 'package:hiddify/features/simple/simple_label.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Local presentation only. In particular this is independent of the service mode.
final simpleModeProvider = PreferencesNotifier.create<bool, bool>('luma_simple_interface', true);

bool simpleHomeEnabled(BuildContext context, WidgetRef ref) =>
    DesignPicker.supported(context) && ref.watch(simpleModeProvider);

class InterfaceModeTile extends ConsumerWidget {
  const InterfaceModeTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = ref.watch(translationsProvider).requireValue.pages.settings.general.interfaceMode;
    return ListTile(
      key: const ValueKey('interface_mode'),
      leading: const Icon(Icons.dashboard_customize_outlined),
      title: SimpleLabel(text.title),
      subtitle: SimpleLabel(ref.watch(simpleModeProvider) ? text.simple : text.advanced),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: () => showInterfaceModes(context, ref),
    );
  }
}

Future<void> showInterfaceModes(BuildContext context, WidgetRef ref) async {
  final current = ref.read(simpleModeProvider);
  // Changing the shell while this route is open would dismiss the picker.
  // Commit on any exit, including a swipe, just like the immediate theme changes.
  var simple = current;
  await showBlizzardSheet<void>(
    context: context,
    useRootNavigator: true,
    useSafeArea: true,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => StatefulBuilder(
      builder: (context, update) => _AppearanceSheet(simple: simple, onMode: (value) => update(() => simple = value)),
    ),
  );
  if (simple == current || !context.mounted) return;
  await ref.read(simpleModeProvider.notifier).update(simple);
  if (context.mounted && simple && ref.read(simpleModeProvider)) context.goNamed('home');
}

class _AppearanceSheet extends ConsumerWidget {
  const _AppearanceSheet({required this.simple, required this.onMode});
  final bool simple;
  final ValueChanged<bool> onMode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final settings = t.pages.settings;
    final text = settings.general.interfaceMode;
    final labels = settings.general.design;
    final design = ref.watch(Preferences.design);
    final mode = ref.watch(themePreferencesProvider);
    final dark =
        mode == AppThemeMode.dark ||
        (mode == AppThemeMode.system && MediaQuery.platformBrightnessOf(context) == Brightness.dark);
    final theme = Theme.of(context);
    final routeVisible = design == LumaDesign.orbit && dark;
    final accent = dark ? design.accent : theme.colorScheme.primary;
    final contrast = ThemeData.estimateBrightnessForColor(accent) == Brightness.light ? Colors.black : Colors.white;
    final subtle = theme.brightness == Brightness.dark ? BlizzardPalette.secondary : theme.colorScheme.onSurfaceVariant;
    void close() => Navigator.of(context).pop();
    final names = [labels.aurora, labels.spectrum, labels.orbit];

    Future<void> choose(LumaDesign selected) async {
      if (dark && selected == design) return;
      final appearance = ref.read(themePreferencesProvider.notifier);
      await ref.read(Preferences.design.notifier).update(selected);
      if (!dark) await appearance.changeThemeMode(AppThemeMode.dark);
      if (context.mounted) ref.read(hapticServiceProvider.notifier).selectionClick();
    }

    Widget heading(String label) => Padding(
      padding: routeVisible ? const EdgeInsets.fromLTRB(8, 10, 8, 8) : const EdgeInsets.fromLTRB(8, 20, 8, 12),
      child: SimpleLabel(label, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
    );

    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: SimpleLabel(
                            settings.title,
                            style: const TextStyle(fontSize: 28, letterSpacing: -.8, fontWeight: FontWeight.w600),
                          ),
                        ),
                        if (BlizzardPresentation.isActive(context))
                          const BlizzardSheetCloseButton()
                        else
                          IconButton.outlined(
                            tooltip: t.common.close,
                            style: IconButton.styleFrom(
                              shape: const CircleBorder(),
                              minimumSize: const Size.square(44),
                              side: BorderSide(color: subtle.withValues(alpha: .4)),
                            ),
                            onPressed: close,
                            icon: const Icon(Icons.close_rounded, size: 20),
                          ),
                      ],
                    ),
                  ),
                  heading(text.appearance),
                  if (!dark)
                    Padding(padding: const EdgeInsets.fromLTRB(8, 0, 8, 12), child: SimpleLabel(labels.darkNote)),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final item in LumaDesign.values)
                        Expanded(
                          child: _ThemeChoice(
                            design: item,
                            compact: routeVisible && MediaQuery.sizeOf(context).height < 890,
                            name: names[item.index],
                            selected: dark && design == item,
                            onTap: () => choose(item),
                          ),
                        ),
                    ],
                  ),
                  if (routeVisible)
                    const Padding(
                      padding: EdgeInsets.only(top: 10),
                      child: Material(type: MaterialType.transparency, child: OrbitOriginTile(compact: true)),
                    ),
                  AppIconPicker(accent: accent),
                  heading(text.title),
                  for (final value in [true, false])
                    Semantics(
                      selected: simple == value,
                      button: true,
                      child: Material(
                        color: simple == value ? accent.withValues(alpha: .08) : Colors.transparent,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(20),
                          side: BorderSide(color: simple == value ? accent.withValues(alpha: .55) : Colors.transparent),
                        ),
                        child: InkWell(
                          key: ValueKey(value ? 'pick_simple' : 'pick_advanced'),
                          borderRadius: BorderRadius.circular(20),
                          onTap: () {
                            if (simple == value) return;
                            onMode(value);
                            ref.read(hapticServiceProvider.notifier).selectionClick();
                          },
                          child: Padding(
                            padding: EdgeInsets.symmetric(vertical: routeVisible ? 8 : 12, horizontal: 14),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      SimpleLabel(
                                        value ? text.simple : text.advanced,
                                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
                                      ),
                                      const SizedBox(height: 4),
                                      SimpleLabel(
                                        value ? text.brief : text.full,
                                        style: TextStyle(fontSize: 14, color: subtle),
                                      ),
                                    ],
                                  ),
                                ),
                                if (simple == value) Icon(Icons.check_rounded, color: accent, size: 22),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 14),
            child: FilledButton(
              key: const ValueKey('appearance_done'),
              onPressed: close,
              style: FilledButton.styleFrom(
                backgroundColor: accent,
                foregroundColor: contrast,
                minimumSize: const Size(0, 56),
                shape: const StadiumBorder(),
              ),
              child: SimpleLabel(
                t.common.done,
                center: true,
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ThemeChoice extends StatelessWidget {
  const _ThemeChoice({
    required this.design,
    required this.compact,
    required this.name,
    required this.selected,
    required this.onTap,
  });
  final LumaDesign design;
  final bool compact;
  final String name;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = design.accent;
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        key: ValueKey('design_${design.name}'),
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Column(
          children: [
            ExcludeSemantics(
              child: Container(
                width: 85,
                height: compact ? 112 : 142,
                clipBehavior: Clip.antiAlias,
                foregroundDecoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(15),
                  border: Border.all(width: 1.75, color: selected ? accent : Colors.transparent),
                ),
                decoration: BoxDecoration(color: design.background, borderRadius: BorderRadius.circular(15)),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Positioned.fill(child: Image.asset(design.art, cacheWidth: 256, fit: BoxFit.cover)),
                    Positioned(
                      top: compact ? 10 : 16,
                      child: Column(
                        children: [_Line(24, accent), const SizedBox(height: 4), const _Line(40, Colors.white)],
                      ),
                    ),
                    DecoratedBox(
                      decoration: BoxDecoration(shape: BoxShape.circle, color: accent.withValues(alpha: .35)),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: CircleAvatar(
                          radius: 15,
                          backgroundColor: accent,
                          child: const Icon(Icons.power_settings_new_rounded, color: Colors.black, size: 14),
                        ),
                      ),
                    ),
                    Positioned(
                      bottom: compact ? 6 : 10,
                      left: 7,
                      right: 7,
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(color: design.control, borderRadius: BorderRadius.circular(6)),
                        child: Column(
                          spacing: 6,
                          children: [
                            for (var i = 0; i < 2; i++)
                              Row(
                                children: [
                                  _Line(4, accent),
                                  const SizedBox(width: 4),
                                  const _Line(30, BlizzardPalette.secondary),
                                ],
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 9),
            SimpleLabel(
              name,
              center: true,
              style: TextStyle(
                fontSize: 15,
                color: selected ? accent : null,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
            const SizedBox(height: 6),
            _Line(20, selected ? accent : Colors.transparent),
          ],
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.width, this.color);
  final double width;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: 3,
    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2)),
  );
}
