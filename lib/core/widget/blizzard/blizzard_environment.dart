import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:material_ui/material_ui.dart';

typedef _SystemSettings = ({bool reduceTransparency, bool lowPowerMode});

/// Supplies live iOS display and power settings to Aurora surfaces and routes.
class BlizzardEnvironment extends StatefulWidget {
  const BlizzardEnvironment({super.key, this.menuStyle = BlizzardMenuStyle.glass, required this.child});

  final BlizzardMenuStyle menuStyle;
  final Widget child;

  static bool highContrastOf(BuildContext context) => MediaQuery.highContrastOf(context);

  static bool reduceTransparencyOf(BuildContext context) => _settingsOf(context)?.reduceTransparency ?? false;

  /// Native optics obey the system. The saved menu preference only applies to popups.
  static bool opaqueOf(BuildContext context) => highContrastOf(context) || reduceTransparencyOf(context);

  static BlizzardPopupAppearance popupAppearanceOf(BuildContext context) {
    if (highContrastOf(context)) return BlizzardPopupAppearance.highContrast;
    final environment = context.dependOnInheritedWidgetOfExactType<_BlizzardSystemSettings>();
    if (reduceTransparencyOf(context) || environment?.menuStyle == BlizzardMenuStyle.solid) {
      return BlizzardPopupAppearance.solid;
    }
    return BlizzardPopupAppearance.glass;
  }

  static bool reduceMotionOf(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context) || MediaQuery.maybeOf(context)?.reduceMotion == true;

  static bool reduceDecorationOf(BuildContext context) => reduceMotionOf(context) || lowPowerModeOf(context);

  static bool lowPowerModeOf(BuildContext context) => _settingsOf(context)?.lowPowerMode ?? false;

  static _SystemSettings? _settingsOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_BlizzardSystemSettings>()?.settings;

  @override
  State<BlizzardEnvironment> createState() => _BlizzardEnvironmentState();
}

class _BlizzardEnvironmentState extends State<BlizzardEnvironment> {
  static const _methods = MethodChannel('app.blizzard/environment');
  static const _changes = EventChannel('app.blizzard/environment/changes');

  late final _settings = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS ? _watchSettings() : null;

  static _SystemSettings _decode(Object? value) {
    final map = value is Map ? value : const <Object?, Object?>{};
    return (reduceTransparency: map['reduceTransparency'] == true, lowPowerMode: map['lowPowerMode'] == true);
  }

  static Stream<_SystemSettings> _watchSettings() async* {
    // Probe first so EventChannel never reports a missing native handler in widget tests.
    try {
      yield _decode(await _methods.invokeMethod<Object?>('current'));
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
    yield* _changes.receiveBroadcastStream().map(_decode);
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<_SystemSettings>(
    stream: _settings,
    builder: (context, snapshot) =>
        _BlizzardSystemSettings(settings: snapshot.data, menuStyle: widget.menuStyle, child: widget.child),
  );
}

class _BlizzardSystemSettings extends InheritedWidget {
  const _BlizzardSystemSettings({required this.settings, required this.menuStyle, required super.child});

  final _SystemSettings? settings;
  final BlizzardMenuStyle menuStyle;

  @override
  bool updateShouldNotify(_BlizzardSystemSettings oldWidget) =>
      settings != oldWidget.settings || menuStyle != oldWidget.menuStyle;
}
