import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

typedef _SystemSettings = ({bool reduceTransparency, bool lowPowerMode});

/// Supplies live iOS display and power settings to Aurora surfaces and routes.
class BlizzardEnvironment extends StatefulWidget {
  const BlizzardEnvironment({super.key, required this.child});

  final Widget child;

  static bool opaqueOf(BuildContext context) =>
      MediaQuery.highContrastOf(context) || (_settingsOf(context)?.reduceTransparency ?? false);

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
    builder: (context, snapshot) => _BlizzardSystemSettings(settings: snapshot.data, child: widget.child),
  );
}

class _BlizzardSystemSettings extends InheritedWidget {
  const _BlizzardSystemSettings({required this.settings, required super.child});

  final _SystemSettings? settings;

  @override
  bool updateShouldNotify(_BlizzardSystemSettings oldWidget) => settings != oldWidget.settings;
}
