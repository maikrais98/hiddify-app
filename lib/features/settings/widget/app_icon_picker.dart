import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/features/simple/simple_label.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

enum _AppIcon {
  classic('mark', Color(0xff091321)),
  azimuth('azimuth', Color(0xff101010)),
  moon('moon', Color(0xff07121f)),
  tunnel('tunnel', Color(0xff03070a));

  const _AppIcon(this.image, this.background);
  final String image;
  final Color background;
}

const _channel = MethodChannel('luma/app_icon');

final _systemMark = FutureProvider<_AppIcon>((ref) async {
  if (defaultTargetPlatform != TargetPlatform.iOS) return _AppIcon.classic;
  try {
    final current = await _channel.invokeMethod<String>('getIcon');
    return _AppIcon.values.asNameMap()[current] ?? _AppIcon.classic;
  } on MissingPluginException {
    return _AppIcon.classic;
  } on PlatformException {
    return _AppIcon.classic;
  }
});

class LumaMark extends ConsumerWidget {
  const LumaMark({required this.size, super.key});
  final double size;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mark = ref.watch(_systemMark).value ?? _AppIcon.classic;
    return SvgPicture.asset(
      'assets/images/luma_${mark.image}.svg',
      key: ValueKey('luma_mark_${mark.name}'),
      width: size,
      height: size,
      excludeFromSemantics: true,
    );
  }
}

/// The system owns this preference. Never infer the icon from the selected theme.
class AppIconPicker extends ConsumerStatefulWidget {
  const AppIconPicker({required this.accent, super.key});
  final Color accent;
  @override
  ConsumerState<AppIconPicker> createState() => _AppIconPickerState();
}

class _AppIconPickerState extends ConsumerState<AppIconPicker> {
  _AppIcon? _current;
  _AppIcon? _pending;
  bool _readFailed = false;
  bool _changeFailed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<_AppIcon?> _readIcon() async {
    final name = await _channel.invokeMethod<String>('getIcon');
    return _AppIcon.values.asNameMap()[name];
  }

  Future<void> _load() async {
    try {
      if (await _channel.invokeMethod<bool>('supportsAlternateIcons') != true || !mounted) return;
      final icon = await _readIcon();
      if (!mounted) return;
      setState(() {
        _current = icon;
        _readFailed = icon == null;
      });
    } on MissingPluginException {
      // The platform has no alternate icon service.
      return;
    } on PlatformException {
      if (mounted) setState(() => _readFailed = true);
    }
  }

  Future<void> _select(_AppIcon icon) async {
    if (_pending != null || _current == icon) return;
    setState(() {
      _pending = icon;
      _changeFailed = false;
    });
    final scope = ProviderScope.containerOf(context, listen: false);
    String? applied;
    try {
      applied = await _channel.invokeMethod<String>('setIcon', icon.name);
    } on PlatformException {
      // Re-read after a dismissal or failure. iOS may have applied the change.
    } on MissingPluginException {
      // The host can disappear while a native confirmation is open.
    }
    scope.invalidate(_systemMark);
    if (!mounted) return;
    if (applied != icon.name) {
      await _load();
      if (!mounted) return;
    }
    setState(() {
      if (applied == icon.name) _current = icon;
      _changeFailed = _current != icon;
      _pending = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(translationsProvider).requireValue;
    final labels = t.pages.settings.general.interfaceMode;
    if (_readFailed) {
      return TextButton.icon(
        onPressed: _load,
        icon: const Icon(Icons.refresh),
        label: SimpleLabel(labels.iconReadFailed),
      );
    }
    if (_current == null) return const SizedBox.shrink();
    final names = [labels.classic, labels.azimuth, labels.moon, labels.tunnel];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 24, 8, 16),
          child: SimpleLabel(labels.iconTitle, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
        ),
        LayoutBuilder(
          builder: (context, constraints) {
            final wide = MediaQuery.textScalerOf(context).scale(12) > 15 || constraints.maxWidth < 336;
            return Wrap(
              runSpacing: 12,
              children: [
                for (final icon in _AppIcon.values)
                  SizedBox(width: constraints.maxWidth / (wide ? 2 : 4), child: _option(icon, names[icon.index])),
              ],
            );
          },
        ),
        if (_changeFailed)
          Semantics(
            liveRegion: true,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: SimpleLabel(labels.iconFailed, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
          ),
      ],
    );
  }

  Widget _option(_AppIcon icon, String name) {
    final selected = icon == _current;
    final radius = BorderRadius.circular(20);
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        key: ValueKey('app_icon_${icon.name}'),
        onTap: _pending == null ? () => _select(icon) : null,
        borderRadius: radius,
        child: Column(
          children: [
            Stack(
              children: [
                Container(
                  width: 74,
                  height: 74,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    borderRadius: radius,
                    border: Border.all(width: 2, color: selected ? widget.accent : Colors.transparent),
                  ),
                  child: Container(
                    width: 64,
                    height: 64,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: icon.background, borderRadius: BorderRadius.circular(15)),
                    child: SvgPicture.asset(
                      'assets/images/luma_${icon.image}.svg',
                      width: 44,
                      height: 44,
                      excludeFromSemantics: true,
                    ),
                  ),
                ),
                if (_pending == icon || selected)
                  PositionedDirectional(
                    end: 0,
                    bottom: 0,
                    child: CircleAvatar(
                      radius: 11,
                      backgroundColor: widget.accent,
                      child: _pending == icon
                          ? const SizedBox.square(
                              dimension: 14,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                            )
                          : const Icon(Icons.check_rounded, color: Colors.black, size: 17),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            SimpleLabel(
              name,
              center: true,
              style: TextStyle(
                fontSize: 12,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                color: selected ? widget.accent : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
