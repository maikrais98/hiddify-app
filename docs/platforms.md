# Platforms

The Dart code is the same everywhere; what differs is where the core that holds the connection
runs, how it is started, and who reports its status. Each platform has its own `CoreInterface` in
`lib/hiddifycore/core_interface/` ([core-link.md](core-link.md)) and its own native code.

| Platform | Front core (parse, settings) | Connection |
|---|---|---|
| Android | in the app process, port 17078 (`MethodHandler.kt` `setup`) | `BoxService` in `VPNService` or `ProxyService`, same process, port 17079 |
| iOS | in the app, port 17078 | the `HiddifyPacketTunnel` Network Extension, port 17079 |
| macOS | a helper process (`Hiddify Core.app`) or the dylib, port 17080 | a system extension (Developer ID), an app extension (App Store) or a root tunnel service (unsigned builds) |
| Windows, Linux | the FFI library in the app, port 17078 | proxy modes: an engine process on 17079; VPN: the privileged `HiddifyAdminBG` service on 18020; AppImage VPN: a root service on 18021 |

These are the usual ports; one another program holds is replaced by a free one ([core-link.md](core-link.md)).

The native code calls the core through bindings that hiddify-core generates with sing-ffi from its
`platform/ffi` package:

| Platform | Library | `make` target | API |
|---|---|---|---|
| Android | `android/app/libs/hiddify-core.aar` | `android-libs` | Kotlin package `com.hiddify.core`: top-level functions (`setup`, `start`, `close`, …), data classes, `PlatformInterface` |
| iOS | Swift package `ios/Frameworks/HiddifyCore` | `ios-libs` | module `HiddifyCore`: the same functions, value structs and protocols |
| macOS tunnel | Swift package `macos/Frameworks/HiddifyTunnelCore` | `macos-libs` | module `HiddifyCore`: `tunnelStart`, `tunnelStop`, `tunnelPause`, `tunnelWake`, `PlatformInterface` |

The Xcode projects link the packages as local Swift packages. Call the functions as
`HiddifyCore.close(…)`, `HiddifyCore.pause()`: unqualified, Swift picks Darwin's `close` and `pause`.
A change to the core's platform API needs the app's native code changed with it, since
`CORE_URL` takes the core of the draft or the pinned release.

Android's `preBuild` runs `checkHiddifyCore` (`android/app/build.gradle`). It stops the build when
`android/app/libs` holds a gomobile core (`com.hiddify.core.libbox`, cores before 6.1.2) or no
sing-ffi core, and says to run `make android-libs`. A release build also needs Gradle to run on
JDK 21 or newer, because the lint of AGP 9.3 calls Java 21 APIs. The app still compiles for Java 17.

`make build-android-libs` builds the AAR from the submodule with sing-ffi, which finds the NDK
only through `ANDROID_NDK_HOME`, `ANDROID_HOME` or `ANDROID_SDK_ROOT`. When none is set, the
Makefile passes the SDK that Flutter wrote in `android/local.properties` (`sdk.dir`).

## Android

- Native code: `android/app/src/main/kotlin/com/hiddify/hiddify/`.
- Channels: `com.hiddify.app/method` (`setup`, `start`, `stop`, `restart`,
  `get_grpc_server_public_key`), the event channels `com.hiddify.app/service.status` and
  `service.alerts`, and `com.hiddify.app/platform` (installed apps, battery optimization, TV, …).
- Start: the method handler stores the paths, `MainActivity` asks for the VPN (and notification)
  permission, the foreground service starts, `BoxService` sets up the background core, and Dart
  then sends `Start` over gRPC.
- The Quick Settings tile (`bg/TileService.kt`), shortcuts and always-on start the core natively with
  the last start request; Dart is not involved.
- The service is sticky while it runs, also after a start that waits for a stop to end
  (`bg/StartCommand.kt`): when Android ends the process (low
  memory, a TV's memory cleaner), it starts the service again with no intent, and `BoxService`
  starts the core with the last start request, as for always-on. Android TV has no always-on
  setting, so this is what brings its VPN back. A restart after the user stopped (the
  `started_by_user` preference is false) runs nothing.
- The status goes from `BoxService` through AIDL (`IServiceCallback`) to `MainActivity` and the event
  channels. Alerts cross AIDL as enum ordinals: never reorder `constant/Alert.kt`.
- Per-app proxy: `VPNService` reads the `per_app_proxy_*` preferences itself.
- The kill switch is the app's own blocking TUN (`bg/KillSwitch.kt`), not the system's.
- Android has no `reset`, `set_kill_switch`, `set_always_on` or `setup_vpn`; those are iOS methods.
- The home screen widget (`widget/HomeWidget.kt`) draws one of its layouts in several forms (`HomeWidget.Fit`):
  the bar narrow or wide (the ping at its end), with or without the subscription's use, with or without the
  row of buttons. `HomeWidget.room` sums the dp each form needs from its layout's parts, and the largest form
  that fits is shown, so the row and then the use give way before anything is cut. The ping counts in every
  state, so the form does not change when the widget connects; the use gives way to the user's buttons, not
  to a larger layout. Change `room` with the
  layouts (`res/layout/widget_*.xml`; their `_fa` copies come from `tool/gen_widget_fa_layouts.py`). A size
  picked on the widget's settings screen is the largest one shown from Android 12.

## iOS

`PlatformUtils.usesIOSLayout` selects presentation in iPhone widget tests as well as on the
device. Keep service, permission and filesystem checks on the actual platform. `BlizzardGlass`
can use a native surface for eligible controls in all three compact designs. The popup scope
and accessibility settings can choose Flutter or opaque surfaces. Keep long forms and data on
readable backgrounds. Flutter images cannot verify UIKit compositing or the strength of feedback.

- `ios/Runner/` (app, `Handlers/`, `VPN/VPNManager.swift`), `ios/HiddifyPacketTunnel/` (the
  extension), `ios/Shared/`, `ios/HiddifyWidget/`. Channel names come from `SERVICE_IDENTIFIER` in
  `ios/Base.xcconfig`.
- `ScreenStateObserver` runs its display-on callback under the observer lock and does nothing after
  `stop()`.
- `ExtensionProvider` waits for the app's gRPC `Start` when given a valid
  `GrpcServiceModePort`. For system starts, including Settings, Control Center and On Demand,
  `SystemVPNStart` in `ios/Shared/FilePath.swift` takes a nonblocking POSIX read lock on
  `Working/system_vpn_selection.lock`. It reads `system_vpn_selection.json` in that directory
  and starts the core with the explicit path `configs/<profileId>.json`. Keep the lock until
  the call returns. A busy lock, missing selection, invalid ID or unavailable file fails
  the start. Never fall back to the last session. The app writes this record as described
  in [Connection](connection.md). This path does not change the user's On Demand rules.
- The widget extension (`ios/HiddifyWidget/HiddifyWidget.swift`) starts and stops the saved VPN
  profile itself through `WidgetVPN`: the home screen widget's Hi button (`ToggleVPNIntent`, iOS 17)
  and the Control Center toggle `HiddifyControl` (`SetVPNIntent`, iOS 18). Both need the VPN profile
  the app makes at its first connection; until then they do nothing. `WidgetShared.reload` refreshes
  the widget and the toggle whenever the app or the tunnel writes its status. CI checks that both
  intents are in the extension's App Intents metadata (`verify_ios_widget_intents.py`). The toggle's
  icon is the Hiddify mark, a template image `HiddifyMark` in the widget's `Assets.xcassets` (a
  control shows only an SF Symbol or an asset image, never a drawn view such as `HiddifyLogo`).
- `VPNManager` owns the VPN profile: the kill switch is `includeAllNetworks`, always-on is On-Demand.
- `VPNManager.preferredManager` selects profiles for this app's packet-tunnel provider and prefers
  the active session. Launch and resume read that profile's status. Start serializes profile
  selection, policy, save, reload and the system start request. Reset is limited to this provider's
  profiles. `MethodHandler` returns the failing stage to `CoreInterfaceMobile`, which presents a
  failed start through the connection status path.
- `CoreInterfaceMobile` waits for a successful VPN status read before accepting native status events.
  A failed read leaves the status unavailable until another successful read. If a selected manager
  reports `.invalid`, starting stays blocked and the next valid status from that manager can resolve it.
  The read ID ties events to that selection, including updates that arrive before the read response.
- The Kill Switch and Always-On settings keep their previous values if iOS rejects a change.
  Settings reports a failed profile reset and disables repeat requests while a reset is in progress.
  `VPNManager.setKillSwitch` publishes the accepted preference pair before a queued connect
  loads its policy. The Flutter controls complete that update even if their settings sheet closes.
- The extension has a tight memory limit. The app closes its front core when it goes to the
  background (`closeFront`) and sets it up again on return; do not open extra channels to the
  extension.

## macOS

- `macos/Runner/SystemExtensionController.swift`, `AdminBgServiceController.swift`,
  `macos/HiddifyPacketTunnel/`, `macos/scripts/`, and the xcconfig files in `macos/Runner/Configs/`
  that choose the VPN engine.
- Channel `com.hiddify.app/macos-vpn` and the event channel `macos-vpn-status`; Dart attaches
  `bgClient` to the port and secret that event gives once connected.
- A system extension activates only from `/Applications`. `make macos-run-dev` installs a dev build
  there. Debug builds use the tunnel service.
- A Network Extension VPN survives the app's exit (`persistsAfterAppExit`).
- Builds without a Developer ID run the VPN in the root tunnel service, which also holds the kill
  switch's pf rule. `CoreInterfaceMacOS` knows such a build from its bundle
  (`Contents/Resources/TunnelService/install-tunnel-service.sh`, `bundlesTunnelService`), before
  setup: an app whose own core fails to start must still remove the rule when the kill switch is
  turned off.

## Windows and Linux

- The UI never runs elevated. VPN mode goes through the privileged service: the app asks the core
  `NeedAdminBgService`, then streams `EnsureAdminBgService`, which installs or starts it with one
  admin prompt (`_prepareAdminBgService`, `CoreInterfaceDesktopTun._ensureAdminBgAndAttach`).
- The root service cannot set the user's system proxy; the app's own core does it
  (`_applyServiceSystemProxy`) and must restore it on stop, service loss and engine crash.
- The kill switch is a firewall rule held by the service (macOS too, in builds with the tunnel
  service). It stays through a crash; turning the kill switch off and stopping the service itself
  remove it. `killSwitchFirewallReconcilerProvider` releases a leftover one, and when the release
  fails `_releaseFirewall` offers to try again with the administrator prompt.
- Windows: `windows/runner/` (single instance, the `desktop_status`, `session` and `hotkeys` channels),
  `windows/launcher/` (the portable launcher), `windows/packaging/` (Inno, MSIX); see also
  [windows-code-signing.md](windows-code-signing.md) and [microsoft-store.md](microsoft-store.md).
  The Visual C++ runtime (`msvcp140.dll`, `vcruntime140*.dll`) ships next to `Hiddify.exe`, copied
  by `include(InstallRequiredSystemLibraries)` in `windows/CMakeLists.txt` from the compiler that
  built the app. Never bundle a fixed copy (a plugin such as `vclibs`): code built with MSVC 14.40 or
  later crashes on its first `std::mutex` lock with an older `msvcp140.dll`, which Windows loads from
  the app's folder before the system's.
- Linux: `linux/` (GTK runner, the `hotkeys` channel on X11, packaging). An AppImage cannot install a service, so
  `AppImageService` runs a root `core-service` with pkexec while the app runs.
  `linux/packaging/appimage/repackage.sh` writes the `X-AppImage-*` keys into the image's
  `hiddify.desktop` and the update information
  `gh-releases-zsync|hiddify|hiddify-app|latest|Hiddify-Linux-<x64|arm64>.AppImage.zsync`;
  `build-linux.yml` makes that `.zsync` after renaming the image, and the release attaches it.
  `latest` is the newest full (not pre-) release, so AppImageUpdate offers stable versions only.
- Linux needs a running `xdg-desktop-portal` with a FileChooser backend (`-gtk`, `-gnome`, `-kde`…) for
  the file picker (Add profile > File opens nothing without one) and a Screenshot backend for the
  screen QR. fastforge's .deb and .rpm configs have no Recommends, so the packages do not pull it in;
  without a Screenshot backend the screen QR reads the whole X11 screen itself (`LinuxScreenCapture`);
  on Wayland it needs the portal.

## Desktop window: tray, Dock and taskbar

- Hiding the window (close to tray, silent start) goes through `WindowNotifier.hide`, and every way
  back through `WindowNotifier.show`. On macOS `hide` normally removes the Dock icon
  (`setSkipTaskbar(true)`), so the app lives in the menu bar.
- The setting "Keep in the Dock / taskbar" (`Preferences.keepInDock`, key `keep_in_dock`, off by
  default) keeps the icon: macOS only orders the window out and keeps the Dock icon, and a click on
  it reopens the window (`AppDelegate.applicationShouldHandleReopen`). Windows and Linux minimize
  instead of hiding, since a hidden window has no taskbar button; `show` restores a minimized
  window and `showOrHide` treats a minimized window as hidden.
- The app does not pin itself. Windows forbids it, and macOS and most Linux desktops have no
  supported way; the user pins with the system's own menu.

## Rules

- A behaviour that differs by platform goes in that platform's `CoreInterface` or native code, not
  in `if (Platform.isX)` branches spread through features. `lib/utils/platform_utils.dart` has the
  checks for the rest.
- Channel names, status strings, `CoreAlert` names, preference keys read natively and ports must
  match between Dart, Kotlin, Swift and Go.
- A platform change is verified on that platform, and on Android plus one desktop platform when it
  touches shared code.

### Aurora UIKit views

`AppDelegate.didInitializeImplicitFlutterEngine` registers the Aurora glass, tab bar, connection
control and symbol bindings alongside Hiddify's platform handlers. The
`app.blizzard/environment` method channel supplies the initial Reduce Transparency and Low Power
Mode values, and its `/changes` event channel updates them while the engine is running.

`BlizzardDock` uses `BlizzardNativeTabBar` across all three compact iOS designs and sends the selected destination,
text size, motion preference and layout direction to `BlizzardNativeTabBarControl`. The UIKit
buttons have independent tap targets and the active destination shows a theme-colored capsule with its
label. One indicator stretches between destinations while the icons travel with it. An interrupted
transition starts from the capsule and icons currently on screen. The selected button and route
update immediately. Increase Contrast or Reduce Transparency uses the opaque Flutter dock, which
animates a single indicator as well.

### Luma iOS baseline delivery

Run `scripts/prepare_ios_baseline_core.sh --archive PATH --destination ios/Frameworks` with the
Hiddify Core 6.1.0 release archive. It verifies the pinned archive before unpacking and prints
`framework_manifest_sha256`. Check the package files with
`(cd ios/Frameworks && shasum -a 256 -c HiddifyCore/framework_manifest.sha256)`.

`Base.xcconfig` defines the Luma bundle ID. Runner and the tunnel derive the shared App Group
from that ID. Profile and Release use automatic signing for the Luma team. Supply the same
version and build number to Runner and the tunnel when archiving. The local IPA verifier
(`scripts/verify_ios_baseline_ipa.rb`) checks `Payload/Luma.app`, its packet tunnel, the shared
App Group and the signatures against their provisioning profiles.

The iOS Runner product is Luma.app. `LaunchScreen.storyboard` uses the 72-point vector mark
in `LaunchImage.imageset` on a dark background. The app icon is a separate asset.
New VPN configurations take their display name from the app display name. The existing
bundle and tunnel identifiers still identify the same app and extension.

## Spectrum and Orbit on iOS

In Advanced mode all three designs share the Home and Settings shell. Servers and
subscription statistics open directly from Home. The separate Profiles action still opens
the profile manager. `DockSelectionMotion` in `design_dock.dart` handles interrupted
transitions in the Flutter fallback. It follows text direction and respects Reduce Motion.

### Alternate Home Screen icons

Runner includes AppIconAzimuth, AppIconMoon and AppIconTunnel in Debug, Profile and
Release. `AppIconChannel` handles `luma/app_icon` on the main thread. `getIcon` reads
the system selection, and `setIcon` returns the actual selection after UIKit responds.
Classic maps to the primary icon via a nil alternate name. The picker is hidden on
unsupported hosts. Changing the design or mode never calls `setIcon`.
`LumaMark` reads the same system selection for in-app branding, including the first-run
screen. The picker invalidates the cached mark after the native call returns, including
a user dismissal. The primary mark is the fallback on unsupported hosts.
The early database recovery prompt runs before preferences are available. On iOS it
uses a dark local theme and requires confirmation before the destructive reset.

The read-only `vpn_connected_since`
channel method supplies the owned connected NetworkExtension session start in milliseconds.
When iOS has no date the session clock shows a dash.
