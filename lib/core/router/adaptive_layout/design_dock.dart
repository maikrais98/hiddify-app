import 'package:go_router/go_router.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// Two extra compact destinations reuse the existing Home navigator. No
/// navigator replacement (and no lost form state) when the design changes.
class DesignDock extends StatelessWidget {
  const DesignDock({
    super.key,
    required this.design,
    required this.labels,
    required this.path,
    required this.switchBranch,
  });
  final LumaDesign design;
  final Translations labels;
  final String path;
  final ValueChanged<int> switchBranch;

  @override
  Widget build(BuildContext context) {
    final tabs = [
      (labels.pages.home.title, Icons.home_outlined),
      (labels.pages.settings.general.design.servers, Icons.language_rounded),
      (labels.pages.profiles.title, Icons.layers_outlined),
      (labels.pages.settings.title, Icons.settings_outlined),
    ];
    final selected = path.startsWith('/settings')
        ? 3
        : path.startsWith('/home/proxies')
        ? 1
        : path.startsWith('/home/profiles') || path.startsWith('/home/profile-details')
        ? 2
        : 0;
    final showTitle = MediaQuery.textScalerOf(context).scale(14) <= 20;
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(14, 8, 14, 10),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Material(
            color: design.panel,
            shape: const StadiumBorder(side: BorderSide(color: BlizzardPalette.separator)),
            child: Padding(
              padding: const EdgeInsets.all(5),
              child: Row(
                children: [
                  for (final (i, tab) in tabs.indexed)
                    Expanded(
                      flex: showTitle && i == selected ? 3 : 1,
                      child: Semantics(
                        selected: i == selected,
                        button: true,
                        label: tab.$1,
                        child: Tooltip(
                          message: tab.$1,
                          excludeFromSemantics: true,
                          child: Material(
                            color: i == selected ? design.accent : Colors.transparent,
                            shape: const StadiumBorder(),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              key: ValueKey('design_tab_$i'),
                              onTap: () {
                                switch (i) {
                                  case 0:
                                    context.goNamed('home');
                                  case 1:
                                    context.goNamed('proxies');
                                  case 2:
                                    context.goNamed('mobileProfiles');
                                  case 3:
                                    switchBranch(1);
                                }
                              },
                              child: ExcludeSemantics(
                                child: SizedBox(
                                  height: 52,
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        tab.$2,
                                        size: 22,
                                        color: i == selected ? design.background : BlizzardPalette.secondary,
                                      ),
                                      if (i == selected && showTitle) ...[
                                        const SizedBox(width: 5),
                                        Flexible(
                                          child: Text(
                                            tab.$1,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: Theme.of(context).textTheme.labelLarge?.copyWith(
                                              color: design.background,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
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
        ),
      ),
    );
  }
}
