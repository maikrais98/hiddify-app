import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/widget/adaptive_menu.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_popup.dart';
import 'package:hiddify/features/profile/notifier/active_profile_notifier.dart';
import 'package:hiddify/features/proxy/keep_top/country_names.dart';
import 'package:hiddify/features/proxy/keep_top/keep_tags_dialog.dart';
import 'package:hiddify/features/proxy/keep_top/keep_top.dart';
import 'package:hiddify/features/proxy/overview/proxies_overview_notifier.dart';
import 'package:hiddify/hiddifycore/generated/v2/hcore/hcore.pb.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The proxies as dots: the running ones lit, the paused ones dim, and how many more there are.
/// The lit ones light up one after the other.
class KeepTopDots extends HookWidget {
  const KeepTopDots({super.key, required this.running, required this.total});

  final int running;
  final int total;

  static const _shown = 16;

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final controller = useAnimationController(duration: const Duration(milliseconds: 1100));
    useEffect(() {
      controller.forward();
      return null;
    }, const []);
    final shown = min(total, _shown);
    final lit = min(running, shown);
    final more = total - shown;
    return Directionality(
      // the count reads after the dots in every language
      textDirection: TextDirection.ltr,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < shown; i++)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2.5),
              child: i < lit
                  ? AnimatedBuilder(
                      animation: controller,
                      builder: (context, _) {
                        final v = Interval(
                          i / shown * 0.6,
                          i / shown * 0.6 + 0.4,
                          curve: Curves.easeOutBack,
                        ).transform(controller.value);
                        return _Dot(
                          color: Color.lerp(s.outlineVariant, s.primary, v.clamp(0, 1))!,
                          scale: 0.6 + 0.4 * v,
                          glow: s.primary.withValues(alpha: .45 * v.clamp(0, 1)),
                        );
                      },
                    )
                  : _Dot(color: s.outlineVariant.withValues(alpha: 0.6), scale: 0.8),
            ),
          if (more > 0) ...[
            const Gap(6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: s.onSurface.withValues(alpha: .07),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '+$more',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: s.onSurfaceVariant,
                  letterSpacing: .3,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// A dot; a change of its look, when how many run changes, animates.
class _Dot extends StatelessWidget {
  const _Dot({required this.color, required this.scale, this.glow});

  final Color color;
  final double scale;

  /// The halo of a running proxy.
  final Color? glow;

  static const _change = Duration(milliseconds: 220);

  @override
  Widget build(BuildContext context) => AnimatedScale(
    scale: scale,
    duration: _change,
    child: AnimatedContainer(
      duration: _change,
      width: 10,
      height: 10,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        boxShadow: [if (glow case final glow?) BoxShadow(color: glow, blurRadius: 6, spreadRadius: .5)],
      ),
    ),
  );
}

enum KeepTopStep { overview, count, region }

/// What the keep top dialog answers: how many run, the fastest (-1 for all of them, or
/// [KeepTopDialog.pickByHand]), whether they are picked by a quick test, and whether the pick ends once
/// that many answer.
typedef KeepTopChoice = ({int keep, bool quick, bool firstFound, List<String> countries});

/// Asks how many of a profile's [count] proxies run, the fastest, starting at [keep], and whether
/// a quick test picks them, starting at [quick], and whether the pick ends once that many
/// answer, starting at [firstFound]. Pops the choice: -1 to run them all,
/// [keepTopAnswering] for the ones that answer, or [pickByHand] to choose them one by one.
class KeepTopDialog extends HookConsumerWidget {
  const KeepTopDialog({
    super.key,
    required this.count,
    required this.keep,
    this.quick = true,
    this.firstFound = false,
    this.countries = const [],
    this.available = const [],
    this.initialStep = KeepTopStep.overview,
  });

  final int count;
  final int keep;
  final bool quick;
  final bool firstFound;

  /// The countries chosen to keep proxies of; none for any.
  final List<String> countries;

  /// The countries of the profile's proxies, with how many each has, in the order offered.
  final List<(String, int)> available;

  final KeepTopStep initialStep;

  /// Popped when the user chooses the proxies that run themselves.
  static const pickByHand = 0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final text = t.dialogs.keepTop;
    final theme = Theme.of(context);
    final s = theme.colorScheme;
    final step = useState(initialStep);
    final regionBack = useState(KeepTopStep.overview);
    final chosen = useState(keep);
    final quickTest = useState(quick);
    final firstFoundTest = useState(firstFound);
    final chosenCountries = useState(<String>{...countries});
    final n = chosen.value;
    // the counts the chevron offers, below the profile's proxy count
    final counts = {..._keepCounts.where((c) => c < count), if (keep > 0 && keep <= count) keep}.toList()..sort();
    final button = switch (n) {
      keepTopAnswering => text.keepAnswering,
      < 0 => text.useAll(count: count),
      _ => text.keep(keep: n),
    };
    Widget dots = KeepTopDots(key: ValueKey(n), running: n > 0 ? n : count, total: count);
    if (n == keepTopAnswering && !MediaQuery.disableAnimationsOf(context)) {
      // which ones answer is known once they are tested
      dots = dots
          .animate(onPlay: (c) => c.repeat())
          .shimmer(duration: 1400.ms, color: s.primary.withValues(alpha: .6), angle: .4);
    }
    void done(int keep) => Navigator.of(context).pop((
      keep: keep,
      quick: quickTest.value,
      firstFound: firstFoundTest.value,
      countries: chosenCountries.value.toList(),
    ));

    void back() {
      FocusScope.of(context).unfocus();
      step.value = step.value == KeepTopStep.region ? regionBack.value : KeepTopStep.overview;
    }

    void openRegion() {
      regionBack.value = step.value;
      step.value = KeepTopStep.region;
    }

    final currentStep = step.value;
    final overview = currentStep == KeepTopStep.overview;
    return PopScope<KeepTopChoice>(
      canPop: overview,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !overview) back();
      },
      child: BlizzardAlertDialog(
        key: ValueKey(currentStep),
        scrollable: true,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        contentPadding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        titlePadding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        title: overview
            ? null
            : Row(
                children: [
                  IconButton(
                    tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                    onPressed: back,
                    icon: const BackButtonIcon(),
                    constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                  ),
                  const Gap(8),
                  Expanded(child: Text(currentStep == KeepTopStep.count ? text.howMany : text.region)),
                ],
              ),
        content: SizedBox(
          width: 326,
          child: switch (currentStep) {
            KeepTopStep.count => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final (value, label) in [
                      for (final count in counts) (count, count.toString()),
                      (keepTopAnswering, text.answering),
                      (-1, text.everyOne),
                    ])
                      ChoiceChip(
                        label: Text(label),
                        selected: value == n,
                        onSelected: (_) => chosen.value = value,
                        showCheckmark: false,
                        materialTapTargetSize: MaterialTapTargetSize.padded,
                      ),
                  ],
                ),
                const Gap(8),
                _RegionButton(countries: chosenCountries.value, onPressed: openRegion),
              ],
            ),
            KeepTopStep.region => _RegionPicker(
              available: available,
              chosen: chosenCountries.value,
              onChanged: (value) => chosenCountries.value = value,
            ),
            KeepTopStep.overview => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // what this is about
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(shape: BoxShape.circle, color: s.primaryContainer),
                      child: Icon(Icons.filter_alt_rounded, size: 22, color: s.onPrimaryContainer),
                    ),
                    const Gap(14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(text.title, style: theme.textTheme.titleLarge),
                          const Gap(2),
                          Text(
                            text.subtitle(count: count),
                            style: theme.textTheme.bodySmall?.copyWith(color: s.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const Gap(24),
                // what that answer runs
                Row(
                  children: [
                    Expanded(
                      child: FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart, child: dots),
                    ),
                    const Gap(12),
                    Text(
                      n > 0 ? '$n / $count' : (n == keepTopAnswering ? '? / $count' : '$count / $count'),
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: s.primary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                // how they are picked; nothing is picked when all of them run
                AnimatedSize(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  child: n == -1
                      ? const SizedBox(width: double.infinity)
                      : Padding(
                          padding: const EdgeInsets.only(top: 16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _PickSwitch(
                                icon: Icons.speed_rounded,
                                title: text.quick,
                                hint: text.quickHint,
                                points: [
                                  (Icons.history_rounded, text.quickFirst),
                                  (Icons.flag_rounded, text.quickStop),
                                  (Icons.fiber_new_rounded, text.quickNew),
                                ],
                                value: quickTest.value,
                                onChanged: (value) => quickTest.value = value,
                              ),
                              // ending at the first ones that answer needs a number of them
                              if (n > 0) ...[
                                const Gap(8),
                                _PickSwitch(
                                  icon: Icons.bolt_rounded,
                                  title: text.firstFound,
                                  hint: text.firstFoundHint(keep: n, found: min(count, firstFoundCount(n))),
                                  points: [
                                    (
                                      Icons.check_circle_rounded,
                                      text.firstFoundStop(keep: n, found: min(count, firstFoundCount(n))),
                                    ),
                                    (Icons.savings_rounded, text.firstFoundSaves),
                                    (Icons.update_rounded, text.firstFoundLater),
                                  ],
                                  value: firstFoundTest.value,
                                  onChanged: (value) => firstFoundTest.value = value,
                                ),
                              ],
                            ],
                          ),
                        ),
                ),
                const Gap(24),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
                  onPressed: () => step.value = KeepTopStep.count,
                  child: Text(text.howMany, textAlign: TextAlign.center),
                ),
                _RegionButton(countries: chosenCountries.value, onPressed: openRegion),
                const Gap(8),
                FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(44)),
                  onPressed: () => done(n),
                  child: Text(button, textAlign: TextAlign.center),
                ),
                const Gap(4),
                TextButton.icon(
                  style: TextButton.styleFrom(minimumSize: const Size.fromHeight(44)),
                  onPressed: () => done(pickByHand),
                  icon: const Icon(Icons.checklist_rounded, size: 18),
                  label: Text(text.pickByHand),
                ),
              ],
            ),
          },
        ),
      ),
    );
  }
}

/// In the proxy list's action bar, of a big profile, or one that runs only some of its proxies:
/// opens the keep top dialog.
class KeepTopAction extends ConsumerWidget {
  const KeepTopAction({super.key, this.inMenu = false});

  final bool inMenu;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final profile = ref.watch(activeProfileProvider).value;
    if (profile == null) return const SizedBox.shrink();
    final total = ref.watch(profileProxyCountProvider(profile.id)).value ?? 0;
    final keepTop = profile.keepTop;
    final keeping =
        profile.keepTags.isNotEmpty ||
        profile.keepsKinds ||
        keepTop == keepTopAnswering ||
        (keepTop > 0 && total > keepTop);
    if (!keeping && !profile.offersKeepTop(total)) return const SizedBox.shrink();
    // MenuItemButton runs its callback after dismissing the menu and unmounting this item.
    final notifier = ref.read(keepTopNotifierProvider.notifier);
    void choose() => notifier.choose(profile, total);

    if (inMenu) {
      return MenuItemButton(
        leadingIcon: const Icon(Icons.filter_alt_outlined),
        trailingIcon: keeping ? const Icon(Icons.check_rounded) : null,
        onPressed: choose,
        child: Text(t.dialogs.keepTop.howMany),
      );
    }
    return IconButton(
      tooltip: t.dialogs.keepTop.howMany,
      isSelected: keeping,
      icon: const Icon(Icons.filter_alt_outlined),
      selectedIcon: const Icon(Icons.filter_alt_rounded),
      onPressed: choose,
    );
  }
}

/// Under the proxies in use: the fold that shows, or hides, the [count] proxies keep top left at
/// rest. They stay in the profile; a tap on one selects it, which loads it and tests it.
class RestingProxiesHeader extends ConsumerWidget {
  const RestingProxiesHeader({super.key, required this.count, required this.shown, required this.onToggle});

  final int count;
  final bool shown;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final theme = Theme.of(context);
    final text = t.pages.proxies.keepTop;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextButton.icon(
            onPressed: onToggle,
            icon: Icon(shown ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 20),
            label: Text(shown ? text.restingHide : text.restingShow(n: count)),
          ),
          if (shown)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 12, bottom: 4),
              child: Text(
                text.restingHint,
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ),
        ],
      ),
    );
  }
}

/// At the end of the proxies in use, of a big profile: how many of its proxies run, as one big
/// figure over a bar, the facts about them as chips, and the button that changes how many run.
/// The chips change what they say: the one of how many opens the counts, the one of where the
/// countries.
/// [listed] is how many proxies are in use now (the ones keep top left at rest are not),
/// [picking] whether the core still looks for the fastest. With regions chosen, a line says when
/// proxies of other regions answered faster, and offers to keep any region.
class KeepTopFooter extends HookConsumerWidget {
  const KeepTopFooter({super.key, required this.listed, required this.picking, this.proxies = const []});

  final int listed;
  final bool picking;

  /// The profile's proxies as the core lists them, the paused ones too: they tell when proxies of
  /// other regions are faster.
  final List<OutboundInfo> proxies;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final theme = Theme.of(context);
    final s = theme.colorScheme;
    final busy = useState(false);
    final kindMenu = useMemoized(MenuController.new);
    // the protocols and transports ticked in the open menu: applied when it closes
    final tickedKinds = useState<({Set<String> protocols, Set<String> transports})?>(null);
    // "test again": each proxy asked for, with the time of its test then; it is done once that
    // time changed. One that never answers stops being waited for after _retestWait
    final retest = useState(const <String, int>{});
    useEffect(() {
      if (retest.value.isEmpty) return null;
      final timer = Timer(_retestWait, () => retest.value = const {});
      return timer.cancel;
    }, [retest.value]);
    final profile = ref.watch(activeProfileProvider).value;
    if (profile == null) return const SizedBox.shrink();
    final all = ref.watch(profileProxyListProvider(profile.id)).value ?? const <ProfileProxy>[];
    final protocols = profile.keepTopProtocols;
    final transports = profile.keepTopTransports;
    // the proxies the user chose run, and only them; the core runs them all when none is left
    final chosen = profile.keepTags.isNotEmpty && listed < all.length;
    // of the protocols and transports kept, only those are the profile's to run: the core drops
    // the others from the config (none of them left, it keeps them all)
    final total = chosen ? all.length : countOfKinds(all, protocols, transports);
    final keepTop = profile.keepTop;
    final regions = profile.userOverride?.keepTopCountries ?? const <String>[];
    // every one that answers, of the regions when there are: the count is known after the test
    final answering = keepTop == keepTopAnswering || (keepTop <= 0 && regions.isNotEmpty);
    final keeping = chosen || answering || profile.keepsKinds || (keepTop > 0 && total > keepTop);
    if (!keeping && !profile.offersKeepTop(total)) return const SizedBox.shrink();

    Future<void> apply(Future<void> Function(KeepTopNotifier notifier) change) async {
      busy.value = true;
      try {
        await change(ref.read(keepTopNotifierProvider.notifier));
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    void choose([KeepTopStep step = KeepTopStep.overview]) =>
        apply((notifier) => notifier.choose(profile, total, initialStep: step));

    Future<void> setRegions(Set<String> value) async {
      if (!setEquals(value, regions.toSet())) {
        await apply((notifier) => notifier.set(profile, keepTop, countries: value.toList()));
      }
    }

    Future<void> setKinds(({Set<String> protocols, Set<String> transports}) value) async {
      if (!setEquals(value.protocols, protocols.toSet()) || !setEquals(value.transports, transports.toSet())) {
        await apply(
          (notifier) =>
              notifier.setKinds(profile, protocols: value.protocols.toList(), transports: value.transports.toList()),
        );
      }
      if (context.mounted) tickedKinds.value = null;
    }

    // the core goes through them a few at a time, and says while it does
    final picking = keeping && !chosen && this.picking;
    final running = keeping && !picking ? listed : total;
    final paused = max(0, total - running);
    // a count was asked for: the bar shows it behind the ones that run
    final wanted = !chosen && keepTop > 0 ? min(keepTop, total) : 0;
    // fewer than asked for: no more of them answer, of the regions when there are
    final fewer = !picking && wanted > listed;
    final text = t.pages.proxies.keepTop;
    final warn = theme.brightness == Brightness.dark ? const Color(0xFFFFB74D) : const Color(0xFFB45309);

    final enabled = !busy.value;
    // which ones run: a tap opens the counts, or the proxies picked by hand
    final Widget mode;
    if (chosen) {
      mode = _Fact(
        icon: Icons.checklist_rounded,
        label: text.modeChosen,
        onTap: enabled ? () => apply((notifier) => notifier.pick(profile)) : null,
      );
    } else {
      final onTap = enabled ? () => choose(KeepTopStep.count) : null;
      mode = fewer
          ? _Fact(
              icon: Icons.error_outline_rounded,
              label: text.onlyAnswer(keep: wanted, n: listed),
              color: warn,
              onTap: onTap,
            )
          : wanted > 0 && keeping
          ? _Fact(
              icon: Icons.bolt_rounded,
              label: text.modeTop(keep: wanted),
              onTap: onTap,
            )
          : answering
          ? _Fact(icon: Icons.check_circle_outline_rounded, label: text.modeWorking, onTap: onTap)
          : _Fact(icon: Icons.all_inclusive_rounded, label: t.dialogs.keepTop.everyOne, onTap: onTap);
    }
    // the regions keep the slower ones: proxies elsewhere answered faster
    final faster = chosen || picking ? 0 : fasterOutsideRegions(proxies, regions);
    // what the test found so far: how many answer, how many do not
    final tested = testedCounts(proxies);
    // the big figure: while testing, how many are left to test; then how many run
    final shown = picking ? max(0, total - tested.working - tested.failing) : running;
    final good = theme.brightness == Brightness.dark ? const Color(0xFF81C784) : const Color(0xFF2E7D32);
    // a full test of every proxy, the ones at rest too, which the core loads a few at a time for
    // it: not the quick one of the pick, which stops at the ones slower the last time. One at rest
    // that answers faster than the slowest one running, or while there is room, takes its place
    final times = {for (final p in proxies) p.tag: p.urlTestTime.seconds.toInt()};
    final retesting = retest.value.entries.where((e) => times[e.key] == e.value).length;
    Future<void> testAgain() async {
      final tags = [
        for (final p in proxies)
          if (!p.isGroup) p.tag,
      ];
      if (tags.isEmpty) return;
      retest.value = {for (final tag in tags) tag: times[tag]!};
      // a test the core did not take has no result to wait for; the notifier told the user why
      final started = await ref.read(proxiesOverviewNotifierProvider.notifier).urlTestProxies(tags);
      if (!started && context.mounted) retest.value = const {};
    }

    final kinds = kindsOf(all);
    final shownKinds = tickedKinds.value ?? (protocols: protocols.toSet(), transports: transports.toSet());

    // each fact on a chip of its own: which ones run, and where they are
    final facts = [
      mode,
      if (!chosen)
        _Fact(
          icon: Icons.public_rounded,
          label: [
            t.dialogs.keepTop.region,
            ...regions.map((code) => countryName(code, t.$meta.locale.languageCode)),
          ].join(' · '),
          onTap: enabled ? () => choose(KeepTopStep.region) : null,
        ),
      // of which protocols and transports: a tap opens them; the ticked ones apply when it closes
      if (!chosen && (kinds.protocols.length > 1 || kinds.transports.length > 1 || profile.keepsKinds))
        _KindPill(
          controller: kindMenu,
          kinds: kinds,
          chosen: shownKinds,
          onChanged: (value) {
            tickedKinds.value = value;
            // "any protocol" closes the menu before it says so
            if (!kindMenu.isOpen) setKinds(value);
          },
          onClose: () {
            if (tickedKinds.value case final value?) setKinds(value);
          },
          builder: (context, menu) => _Fact(
            icon: Icons.lan_outlined,
            label: shownKinds.protocols.isEmpty && shownKinds.transports.isEmpty
                ? t.dialogs.keepTop.kind
                : [...shownKinds.protocols.map(protocolName), ...shownKinds.transports.map(transportName)].join(' · '),
            onTap: enabled ? () => menu.isOpen ? menu.close() : menu.open() : null,
          ),
        ),
    ];

    const figures = [FontFeature.tabularFigures()];
    final figure = Directionality(
      // the count reads the same way in every language
      textDirection: TextDirection.ltr,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          TweenAnimationBuilder<double>(
            tween: Tween(end: shown.toDouble()),
            // while the test runs the count changes every second: it snaps, since a tween would
            // keep the page drawing frames half of the time
            duration: picking ? Duration.zero : const Duration(milliseconds: 500),
            curve: Curves.easeOutCubic,
            builder: (context, value, _) => Text(
              '${value.round()}',
              style: theme.textTheme.displaySmall?.copyWith(
                color: s.primary,
                fontWeight: FontWeight.w800,
                height: 1,
                letterSpacing: -1,
                fontFeatures: figures,
              ),
            ),
          ),
          if (shown < total) ...[
            const Gap(6),
            Text(
              '/ $total',
              style: theme.textTheme.titleMedium?.copyWith(color: s.onSurfaceVariant, fontFeatures: figures),
            ),
          ],
          const Gap(8),
          Flexible(
            child: Text(
              picking ? text.untested : text.running,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textDirection: Directionality.of(context),
              style: theme.textTheme.titleMedium?.copyWith(color: s.onSurface, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );

    return Center(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 640),
        margin: const EdgeInsets.fromLTRB(12, 16, 12, 0),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          gradient: LinearGradient(
            begin: AlignmentDirectional.topStart,
            end: AlignmentDirectional.bottomEnd,
            colors: [Color.alphaBlend(s.primary.withValues(alpha: .12), s.surfaceContainerLow), s.surfaceContainerLow],
          ),
          border: Border.all(color: s.primary.withValues(alpha: .16)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 16,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      figure,
                      if (picking || tested.working + tested.failing > 0)
                        _TestTally(working: tested.working, failing: tested.failing, good: good),
                    ],
                  ),
                ),
                const Gap(12),
                FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(visualDensity: VisualDensity.comfortable),
                  onPressed: busy.value ? null : choose,
                  icon: const Icon(Icons.tune_rounded, size: 18),
                  label: Text(keeping ? text.change : t.dialogs.keepTop.howMany),
                ),
              ],
            ),
            const Gap(14),
            _RunBar(
              running: running,
              wanted: picking ? 0 : wanted,
              total: total,
              // a pick shows how far it got, from nothing: the bar that slides to and fro is for a
              // change the user just asked for, which is over in a moment
              busy: busy.value,
              tested: picking ? (working: tested.working, failing: tested.failing, good: good) : null,
            ),
            const Gap(12),
            Wrap(spacing: 8, runSpacing: 8, children: facts),
            if (faster > 0) ...[
              const Gap(12),
              _FasterElsewhere(n: faster, onAnyRegion: enabled ? () => setRegions(const {}) : null),
            ],
            if (paused > 0 && !picking) ...[
              const Gap(12),
              _RestingNote(paused: paused, testing: retesting, onRetest: enabled ? testAgain : null),
            ],
            if (!keeping) ...[
              const Gap(10),
              Text(
                text.bigBody(keep: keepTopDefault),
                style: theme.textTheme.bodySmall?.copyWith(color: s.onSurfaceVariant),
              ),
            ],
          ],
        ),
      ).animate().fadeIn(duration: 350.ms).slideY(begin: .06, duration: 350.ms, curve: Curves.easeOutCubic),
    );
  }
}

/// In the keep top card, with regions chosen: [n] proxies of other regions answered faster than
/// the ones running, and a button that keeps the fastest of any region ([onAnyRegion]).
class _FasterElsewhere extends ConsumerWidget {
  const _FasterElsewhere({required this.n, required this.onAnyRegion});

  final int n;
  final VoidCallback? onAnyRegion;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = ref.watch(translationsProvider).requireValue.pages.proxies.keepTop;
    final theme = Theme.of(context);
    final s = theme.colorScheme;
    return Container(
      padding: const EdgeInsetsDirectional.fromSTEB(12, 6, 6, 6),
      decoration: BoxDecoration(
        color: s.primary.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: s.primary.withValues(alpha: .2)),
      ),
      child: Row(
        children: [
          Icon(Icons.bolt_rounded, size: 20, color: s.primary),
          const Gap(8),
          Expanded(
            child: Text(text.fasterElsewhere(n: n), style: theme.textTheme.bodyMedium),
          ),
          const Gap(8),
          TextButton(onPressed: onAnyRegion, child: Text(text.anyRegion)),
        ],
      ),
    );
  }
}

/// How long "test again" waits for the proxies' results before it is offered again.
const _retestWait = Duration(minutes: 2);

/// Under the keep top card's chips: why [paused] proxies rest, in plain words, and that any of them
/// wakes with a tap. Its button tests every proxy again, a full test ([onRetest]); [testing] of
/// them are still being tested.
class _RestingNote extends ConsumerWidget {
  const _RestingNote({required this.paused, required this.testing, required this.onRetest});

  final int paused;
  final int testing;
  final VoidCallback? onRetest;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = ref.watch(translationsProvider).requireValue.pages.proxies.keepTop;
    final theme = Theme.of(context);
    final s = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
      decoration: BoxDecoration(
        color: s.tertiary.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: s.tertiary.withValues(alpha: .18)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(color: s.tertiary.withValues(alpha: .16), shape: BoxShape.circle),
            child: Icon(Icons.bedtime_rounded, size: 18, color: s.tertiary),
          ),
          const Gap(12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  text.restingTitle(n: paused),
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
                const Gap(2),
                Text(
                  text.restingWhy,
                  style: theme.textTheme.bodySmall?.copyWith(color: s.onSurfaceVariant, height: 1.35),
                ),
                const Gap(6),
                TextButton.icon(
                  style: TextButton.styleFrom(
                    foregroundColor: s.tertiary,
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  onPressed: testing > 0 ? null : onRetest,
                  icon: testing > 0
                      ? SizedBox.square(
                          dimension: 14,
                          child: CircularProgressIndicator(strokeWidth: 2, color: s.onSurfaceVariant),
                        )
                      : const Icon(Icons.refresh_rounded, size: 18),
                  label: Text(testing > 0 ? text.retesting(n: testing) : text.retest),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The share of the proxies that run, as a bar: the ones asked for faint behind the ones that run.
/// It moves on its own while they are being tested.
/// In the keep top card, by the big figure: what the test found, as two quiet figures, each after
/// a glowing dot: how many proxies answer, in [good], and how many do not. Not a button.
class _TestTally extends ConsumerWidget {
  const _TestTally({required this.working, required this.failing, required this.good});

  final int working;
  final int failing;
  final Color good;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = ref.watch(translationsProvider).requireValue.pages.proxies.keepTop;
    final theme = Theme.of(context);
    final s = theme.colorScheme;
    Widget one(int n, String label, Color color) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            boxShadow: [BoxShadow(color: color.withValues(alpha: .6), blurRadius: 6, spreadRadius: .5)],
          ),
        ),
        const Gap(7),
        Text(
          '$n',
          style: theme.textTheme.titleSmall?.copyWith(
            color: color,
            fontWeight: FontWeight.w800,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        const Gap(4),
        Text(label, style: theme.textTheme.bodySmall?.copyWith(color: s.onSurfaceVariant)),
      ],
    );
    return Semantics(
      container: true,
      child: Wrap(
        spacing: 14,
        runSpacing: 4,
        children: [one(working, text.working, good), if (failing > 0) one(failing, text.failing, s.error)],
      ),
    );
  }
}

class _RunBar extends StatelessWidget {
  const _RunBar({required this.running, required this.wanted, required this.total, required this.busy, this.tested});

  final int running;
  final int wanted;
  final int total;
  final bool busy;

  /// While the test runs: how far it got, the working ones in [good] then the failing ones.
  final ({int working, int failing, Color good})? tested;

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final track = s.onSurface.withValues(alpha: .08);
    // a few of many still show
    double share(int n) => n <= 0 || total <= 0 ? 0 : max(n / total, .025).clamp(0, 1).toDouble();
    Widget part(int n, Color color) => TweenAnimationBuilder<double>(
      tween: Tween(end: share(n)),
      // the test's progress snaps: it moves every second
      duration: tested != null ? Duration.zero : const Duration(milliseconds: 500),
      curve: Curves.easeOutCubic,
      builder: (context, value, _) => FractionallySizedBox(
        alignment: AlignmentDirectional.centerStart,
        widthFactor: value,
        child: DecoratedBox(
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(4)),
        ),
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: SizedBox(
        height: 8,
        child: busy
            ? LinearProgressIndicator(backgroundColor: track, color: s.primary)
            : Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(color: track),
                  if (tested case final tested?) ...[
                    // the failing ones after the working ones: one bar of how far the test got
                    part(tested.working + tested.failing, s.error.withValues(alpha: .55)),
                    part(tested.working, tested.good),
                  ] else ...[
                    part(wanted, s.primary.withValues(alpha: .28)),
                    part(running, s.primary),
                  ],
                ],
              ),
      ),
    );
  }
}

/// One fact about the proxies that run, as a small chip: an icon and a word or two. With [onTap]
/// it is a button, and says so with an arrow at its end.
class _Fact extends StatelessWidget {
  const _Fact({required this.icon, required this.label, this.color, this.onTap});

  final IconData icon;
  final String label;

  /// Its tint, when it says something is off.
  final Color? color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = theme.colorScheme;
    final on = color ?? s.onSurfaceVariant;
    final radius = BorderRadius.circular(10);
    final chip = Material(
      color: (color ?? s.onSurface).withValues(alpha: color == null ? .06 : .14),
      borderRadius: radius,
      child: InkWell(
        borderRadius: radius,
        onTap: onTap,
        child: Padding(
          padding: EdgeInsetsDirectional.fromSTEB(8, 5, onTap == null ? 10 : 4, 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: on),
              const Gap(6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: color ?? s.onSurface,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              if (onTap != null) Icon(Icons.arrow_drop_down_rounded, size: 18, color: on),
            ],
          ),
        ),
      ),
    );
    return chip;
  }
}

/// The counts the keep top dialog offers, those below the profile's proxy count.
const _keepCounts = [3, 5, 10, 20, 50, 100];

/// How many run of how many, as the app's chips show a count.
class KeepTopCountPill extends StatelessWidget {
  const KeepTopCountPill({super.key, required this.running, required this.total});

  final int running;
  final int total;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = theme.colorScheme;
    const figures = [FontFeature.tabularFigures()];
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: s.primary.withValues(alpha: .16), borderRadius: BorderRadius.circular(12)),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '$running',
              style: theme.textTheme.labelLarge?.copyWith(
                color: s.primary,
                fontWeight: FontWeight.w700,
                fontFeatures: figures,
              ),
            ),
            TextSpan(
              text: ' / $total',
              style: theme.textTheme.labelMedium?.copyWith(
                color: s.onSurfaceVariant,
                letterSpacing: .3,
                fontFeatures: figures,
              ),
            ),
          ],
        ),
        textDirection: TextDirection.ltr,
      ),
    );
  }
}

/// A way the pick runs, on or off: a row of the choice card. Its help button unfolds what it does,
/// under it.
class _PickSwitch extends HookConsumerWidget {
  const _PickSwitch({
    required this.icon,
    required this.title,
    required this.hint,
    required this.points,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String hint;

  /// What it does, a line each, unfolded by the help button.
  final List<(IconData, String)> points;

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final theme = Theme.of(context);
    final s = theme.colorScheme;
    final help = useState(false);
    const duration = Duration(milliseconds: 200);
    // a plain row: a small icon, the name with its help, the line under it, and the switch
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => onChanged(!value),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(4, 2, 0, 2),
            child: Row(
              children: [
                Icon(icon, size: 18, color: value ? s.primary : s.onSurfaceVariant),
                const Gap(10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(child: Text(title, style: theme.textTheme.labelLarge)),
                          IconButton(
                            tooltip: t.dialogs.keepTop.quickHelp,
                            onPressed: () => help.value = !help.value,
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints.tightFor(width: 44, height: 44),
                            iconSize: 15,
                            color: help.value ? s.primary : s.onSurfaceVariant,
                            icon: Icon(help.value ? Icons.help_rounded : Icons.help_outline_rounded),
                          ),
                        ],
                      ),
                      Text(hint, style: theme.textTheme.bodySmall?.copyWith(color: s.onSurfaceVariant)),
                    ],
                  ),
                ),
                Transform.scale(
                  scale: .75,
                  child: Switch(value: value, onChanged: onChanged),
                ),
              ],
            ),
          ),
        ),
        AnimatedSize(
          duration: duration,
          curve: Curves.easeOutCubic,
          alignment: AlignmentDirectional.topStart,
          child: help.value
              ? Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(top: 8),
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                  decoration: BoxDecoration(
                    color: s.primary.withValues(alpha: .08),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    children: [
                      for (final (i, (pointIcon, point)) in points.indexed) ...[
                        if (i > 0) const Gap(8),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(pointIcon, size: 16, color: s.primary),
                            const Gap(10),
                            Expanded(child: Text(point, style: theme.textTheme.bodySmall)),
                          ],
                        ),
                      ],
                    ],
                  ),
                )
              : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }
}

/// The protocols and transports of the profile's proxies, to tick the ones that run: [kinds]
/// with how many proxies each has, and [chosen] ticked; none ticked is any.
class _KindPill extends ConsumerWidget {
  const _KindPill({
    required this.kinds,
    required this.chosen,
    required this.onChanged,
    required this.controller,
    required this.onClose,
    required this.builder,
  });

  final ProxyKinds kinds;
  final ({Set<String> protocols, Set<String> transports}) chosen;
  final ValueChanged<({Set<String> protocols, Set<String> transports})> onChanged;
  final MenuController controller;
  final VoidCallback onClose;
  final Widget Function(BuildContext context, MenuController menu) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final theme = Theme.of(context);
    final s = theme.colorScheme;
    final none = chosen.protocols.isEmpty && chosen.transports.isEmpty;
    Set<String> flip(Set<String> set, String value, bool? checked) =>
        checked ?? false ? {...set, value} : ({...set}..remove(value));
    Widget count(int n) => Text(
      '$n',
      style: TextStyle(color: s.onSurfaceVariant, fontFeatures: const [FontFeature.tabularFigures()]),
    );
    Widget heading(String label) => Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(14, 10, 14, 4),
      child: Text(label, style: theme.textTheme.labelMedium?.copyWith(color: s.primary)),
    );
    // a value the profile no longer has, still ticked, stays listed so it can be unticked
    List<(String, int)> listed(List<(String, int)> available, Set<String> ticked) => [
      ...available,
      for (final value in ticked)
        if (!available.any((e) => e.$1 == value)) (value, 0),
    ];

    return BlizzardMenuAnchor(
      controller: controller,
      onClose: onClose,
      alignmentOffset: const Offset(0, 4),
      style: const MenuStyle(maximumSize: WidgetStatePropertyAll(Size(300, 420))),
      menuChildren: [
        MenuItemButton(
          leadingIcon: Icon(Icons.lan_outlined, size: 20, color: none ? s.primary : null),
          onPressed: () => onChanged((protocols: const {}, transports: const {})),
          child: Text(t.dialogs.keepTop.anyKind),
        ),
        const Divider(height: 1),
        heading(t.dialogs.keepTop.protocols),
        for (final (protocol, n) in listed(kinds.protocols, chosen.protocols))
          CheckboxMenuButton(
            value: chosen.protocols.contains(protocol),
            closeOnActivate: false,
            onChanged: (checked) =>
                onChanged((protocols: flip(chosen.protocols, protocol, checked), transports: chosen.transports)),
            trailingIcon: count(n),
            child: Text(protocolName(protocol)),
          ),
        if (kinds.transports.isNotEmpty || chosen.transports.isNotEmpty) ...[
          const Divider(height: 1),
          heading(t.dialogs.keepTop.transports),
          for (final (transport, n) in listed(kinds.transports, chosen.transports))
            CheckboxMenuButton(
              value: chosen.transports.contains(transport),
              closeOnActivate: false,
              onChanged: (checked) =>
                  onChanged((protocols: chosen.protocols, transports: flip(chosen.transports, transport, checked))),
              trailingIcon: count(n),
              child: Text(transportName(transport)),
            ),
        ],
      ],
      builder: (context, controller, _) => builder(context, controller),
    );
  }
}

class _RegionButton extends ConsumerWidget {
  const _RegionButton({required this.countries, required this.onPressed});

  final Set<String> countries;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final language = t.$meta.locale.languageCode;
    return TextButton.icon(
      style: TextButton.styleFrom(minimumSize: const Size.fromHeight(44)),
      onPressed: onPressed,
      icon: const Icon(Icons.public_rounded, size: 18),
      label: Text(
        [t.dialogs.keepTop.region, ...countries.map((code) => countryName(code, language))].join(' · '),
        textAlign: TextAlign.center,
      ),
    );
  }
}

class _RegionPicker extends HookConsumerWidget {
  const _RegionPicker({required this.available, required this.chosen, required this.onChanged});

  final List<(String, int)> available;
  final Set<String> chosen;
  final ValueChanged<Set<String>> onChanged;

  static const _resultLimit = 30;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final text = t.dialogs.keepTop;
    final language = t.$meta.locale.languageCode;
    final search = useTextEditingController();
    useListenable(search);
    final counts = {for (final (code, count) in available) code: count};
    final query = search.text.trim().toLowerCase();
    final initial = {...chosen, ...counts.keys, ...preferredCountries};
    final remaining = countryNames.keys.where((code) => !initial.contains(code)).toList()
      ..sort((a, b) => countryName(a, language).compareTo(countryName(b, language)));
    final exact = query == 'uk' ? 'GB' : query.toUpperCase();
    final order = {...initial, ...remaining};
    final listed = query.isEmpty
        ? initial
        : {if (order.contains(exact)) exact, ...order.where((code) => countryMatches(code, query))}.take(_resultLimit);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: search,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            labelText: t.dialogs.keepTags.search,
            prefixIcon: const Icon(Icons.search_rounded),
            border: const OutlineInputBorder(),
          ),
        ),
        const Gap(8),
        CheckboxListTile(
          value: chosen.isEmpty,
          onChanged: (_) => onChanged({}),
          title: Text(text.anyRegion),
          contentPadding: EdgeInsets.zero,
        ),
        const Divider(height: 1),
        for (final code in listed)
          CheckboxListTile(
            key: ValueKey(code),
            value: chosen.contains(code),
            onChanged: (checked) => onChanged(checked == true ? {...chosen, code} : ({...chosen}..remove(code))),
            title: Text('${flagOf(code)}  ${countryName(code, language)}'),
            subtitle: counts.containsKey(code) ? Text('${counts[code]}') : null,
            contentPadding: EdgeInsets.zero,
          ),
      ],
    );
  }
}
