part of 'simple_subscription_page.dart';

Future<String?> _showStatsPicker(BuildContext context, {required _StatsStyle style, required String? selected}) {
  Widget picker(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => ConstrainedBox(
      constraints: BoxConstraints(maxHeight: constraints.maxHeight * .93),
      child: _StatsPicker(style: style, selected: selected),
    ),
  );
  if (BlizzardPresentation.isActive(context) || BlizzardEligibility.designOf(context) == LumaDesign.spectrum) {
    return showBlizzardSheet<String>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      constraints: BottomSheetConst.boxConstraints,
      builder: picker,
    );
  }
  return showModalBottomSheet<String>(
    context: context,
    useRootNavigator: true,
    useSafeArea: true,
    isScrollControlled: true,
    backgroundColor: style.panel,
    constraints: BottomSheetConst.boxConstraints,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(30))),
    sheetAnimationStyle: BlizzardEnvironment.reduceMotionOf(context) ? AnimationStyle.noAnimation : null,
    builder: (context) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: picker(context),
    ),
  );
}

class _StatsSelector extends StatelessWidget {
  const _StatsSelector({required this.style, required this.label, this.onPressed});

  final _StatsStyle style;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(28),
      side: BorderSide(color: style.separator),
    );
    return Semantics(
      button: onPressed != null,
      label: label,
      child: Material(
        color: Color.alphaBlend(const Color(0x19000000), style.panel),
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const ValueKey('simple_subscription_picker'),
          onTap: onPressed,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              child: Row(
                children: [
                  Expanded(
                    child: ExcludeSemantics(child: Text(label, style: style.label)),
                  ),
                  if (onPressed != null)
                    const Padding(
                      padding: EdgeInsetsDirectional.only(start: 12),
                      child: Icon(Icons.keyboard_arrow_down_rounded, color: _StatsStyle.ink, size: 23),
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

class _StatsClose extends StatelessWidget {
  const _StatsClose({required this.style});

  final _StatsStyle style;

  @override
  Widget build(BuildContext context) => BlizzardPresentation.isActive(context)
      ? const BlizzardSheetCloseButton()
      : Material(
          color: Color.alphaBlend(const Color(0x19000000), style.panel),
          shape: CircleBorder(side: BorderSide(color: style.separator)),
          clipBehavior: Clip.antiAlias,
          child: const SizedBox.square(dimension: 44, child: CloseButton(color: _StatsStyle.ink)),
        );
}

class _StatsPicker extends HookConsumerWidget {
  const _StatsPicker({required this.style, required this.selected});

  final _StatsStyle style;
  final String? selected;

  static const _serviceColors = [Color(0xFF8DDED8), Color(0xFFAEC1FF), Color(0xFFFFDAA8), Color(0xFFB7C0D4)];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final stats = t.pages.profiles.cabinet.stats;
    final query = useState('');
    final profiles = ref.watch(profilesNotifierProvider).value ?? const <ProfileEntity>[];
    final entries = useMemoized(() => cabinetStatsEntries(profiles, t), [profiles, t]);
    final groups = <String, List<CabinetStatsEntry>>{};
    for (final entry in entries) {
      (groups[entry.title.toLowerCase()] ??= []).add(entry);
    }
    final searchable = query.value.trim().toLowerCase();
    final matches = [
      for (final (index, group) in groups.values.indexed)
        for (final entry in group)
          if (entry.listTitle.toLowerCase().contains(searchable))
            (entry: entry, color: _serviceColors[index % _serviceColors.length]),
    ];

    return SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (BlizzardEligibility.designOf(context) != LumaDesign.spectrum)
            Center(
              child: Container(
                width: 40,
                height: 5,
                margin: const EdgeInsets.only(top: 10, bottom: 12),
                decoration: BoxDecoration(color: const Color(0x7AB6C2CC), borderRadius: BorderRadius.circular(3)),
              ),
            )
          else
            const SizedBox(height: 6),
          Flexible(
            child: CustomScrollView(
              key: const ValueKey('simple_subscription_picker_scroll'),
              shrinkWrap: true,
              physics: const AlwaysScrollableScrollPhysics(),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                  sliver: SliverList.list(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Semantics(
                              header: true,
                              child: SimpleLabel(stats.pickerTitle, style: style.heading.copyWith(fontSize: 28)),
                            ),
                          ),
                          const SizedBox(width: 8),
                          _StatsClose(style: style),
                        ],
                      ),
                      const SizedBox(height: 22),
                      TextField(
                        key: const ValueKey('simple_subscription_search'),
                        onChanged: (value) => query.value = value,
                        style: style.label,
                        cursorColor: style.design.accent,
                        decoration: InputDecoration(
                          hintText: stats.pickerSearch,
                          hintStyle: style.caption.copyWith(fontSize: 17),
                          prefixIcon: const Icon(Icons.search_rounded, color: _StatsStyle.muted, size: 22),
                          filled: true,
                          fillColor: style.search,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(16),
                            borderSide: BorderSide.none,
                          ),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                        ),
                        textInputAction: TextInputAction.search,
                      ),
                    ],
                  ),
                ),
                if (matches.isEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 24),
                      child: Semantics(liveRegion: true, child: Text(stats.noMatches, style: style.label)),
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    sliver: SliverList.builder(
                      itemCount: matches.length,
                      itemBuilder: (context, index) {
                        final match = matches[index];
                        return _StatsPickerRow(
                          entry: match.entry,
                          color: match.color,
                          style: style,
                          selected: match.entry.profile.id == selected,
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StatsPickerRow extends StatelessWidget {
  const _StatsPickerRow({required this.entry, required this.color, required this.style, required this.selected});

  final CabinetStatsEntry entry;
  final Color color;
  final _StatsStyle style;
  final bool selected;

  static final _avatarLetter = RegExp(r'^\p{L}', unicode: true);

  @override
  Widget build(BuildContext context) {
    final enlarged = MediaQuery.textScalerOf(context).scale(16) > 21;
    final duration = entry.term;
    final expired = cabinetStatsData(entry.profile).statusAt(DateTime.now()) == SubscriptionCabinetStatus.expired;
    final durationLabel = duration == null
        ? null
        : Text(
            duration,
            style: style.caption.copyWith(
              color: expired ? _StatsStyle.warning : _StatsStyle.muted,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
            textAlign: TextAlign.end,
            maxLines: enlarged ? null : 1,
            overflow: enlarged ? null : TextOverflow.ellipsis,
          );
    // Letter-like emoji such as ℹ️ also match the Unicode letter category.
    final initial = entry.title.characters
        .firstWhere((character) => !character.contains('\uFE0F') && _avatarLetter.hasMatch(character), orElse: () => '')
        .toUpperCase();
    return Semantics(
      selected: selected,
      child: InkWell(
        key: ValueKey('simple_subscription_key_${entry.profile.id}'),
        onTap: () => Navigator.pop(context, entry.profile.id),
        borderRadius: BorderRadius.circular(16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 71),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            child: LayoutBuilder(
              builder: (context, constraints) => Row(
                children: [
                  if (!enlarged) ...[
                    ExcludeSemantics(
                      child: CircleAvatar(
                        radius: 19,
                        backgroundColor: color,
                        foregroundColor: const Color(0xFF08131A),
                        child: initial.isEmpty
                            ? const Icon(Icons.layers_outlined, size: 19)
                            : Text(
                                initial,
                                style: const TextStyle(fontWeight: FontWeight.w700),
                                textScaler: TextScaler.noScaling,
                              ),
                      ),
                    ),
                    const SizedBox(width: 13),
                  ],
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 3,
                      children: [
                        Text(entry.listTitle, style: style.label),
                        if (enlarged && durationLabel != null)
                          Align(alignment: AlignmentDirectional.centerEnd, child: durationLabel),
                      ],
                    ),
                  ),
                  if (!enlarged && durationLabel != null) ...[
                    const SizedBox(width: 8),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: constraints.maxWidth * .4),
                      child: durationLabel,
                    ),
                  ],
                  const SizedBox(width: 6),
                  Icon(
                    selected ? Icons.check_rounded : Icons.chevron_right_rounded,
                    size: 20,
                    color: selected ? style.design.accent : _StatsStyle.muted,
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
