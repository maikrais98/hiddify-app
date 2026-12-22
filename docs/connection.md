# Connection

Connecting sends the current settings to the core, starts the active profile in the core that holds
the connection (a VPN service, a tunnel, an engine process or a privileged service), and follows the
core's status until it is connected or has failed. Disconnecting stops it. The UI shows only what the
status stream says.

## Files

| File | What it holds |
|---|---|
| `lib/features/connection/notifier/connection_notifier.dart` | `ConnectionNotifier` (the button's state, connect, disconnect, reconnect, restore at startup), `serviceRunningProvider` |
| `lib/features/connection/data/connection_repository.dart` | `ConnectionRepositoryImpl`: options, the desktop admin service, start and stop through the core |
| `lib/features/connection/model/connection_status.dart` | `ConnectionStatus`: `Disconnected(failure)`, `Connecting`, `Connected`, `Disconnecting`, … |
| `lib/features/connection/model/connection_failure.dart` | `ConnectionFailure` and `present(t)`, the text the user reads |
| `lib/features/connection/model/startup_connection.dart` | the retry policy at startup and after a lost desktop service |
| `lib/hiddifycore/hiddify_core_service.dart` | `start`, `stop`, `reload`, `restart`, `watchStatus` |
| `lib/singbox/model/core_status.dart` | `CoreStatus`, `CoreAlert` |

## Connect

Every entry point (the home button, the tray, the home-screen widget, the crash dialog) calls
`ConnectionNotifier.toggleConnection()`. The Android Quick Settings tile, shortcuts and always-on
start the service natively, without Dart ([platforms.md](platforms.md)).

1. `toggleConnection` sees `Disconnected`, sets `Preferences.startedByUser` and calls `_connect`.
2. `_connect` runs one connect at a time (`SingleCall`). A start stuck for more than 25 s, or one
   still running while the state already says Disconnected, is cancelled first. `_connectEpoch`
   keeps a superseded connect from writing the state.
3. `_connectThrottled` reads the active profile, shows `Connecting` at once, and calls
   `_ensureConfig`: if `configs/<id>.json` is gone, a remote profile is downloaded again; a local
   one fails with `missingConfig`.
4. `ConnectionRepositoryImpl.connect` runs `setup()` first, then `_connectOnce`. It runs
   `_connectOnce` again when the user refused the admin prompt after choosing VPN mode:
   1. `applyConfigOption(profile)`: merges the settings with the profile's overrides
      (`ConfigOptionRepository.fullOptionsOverrided`), asks for the WARP or Psiphon license when
      the hop the chain status turns on uses them (`SingboxConfigOption.chainModeInUse`: the other
      chain's mode is sent too but does not run; `DialogNotifier.askChainConsent`), keeps the result as `configOptionsSnapshot`, and sends it with
      `HiddifyCoreService.changeOptions`.
   2. `_prepareAdminBgService` on Windows and Linux: asks the core `NeedAdminBgService` and, when
      VPN mode needs the privileged service, shows the admin prompt or offers system proxy instead.
      On an unsigned macOS build it installs the tunnel service.
   3. `HiddifyCoreService.start(path, name, disableMemoryLimit)`:
      - a core that manages its own lifecycle (desktop, macOS) → `core.startManaged`;
      - mobile → `core.setupBackground` (starts the VPN service) and then `Start` on `bgClient`,
        waited for with `_startAndWait`.
5. A failure becomes `Disconnected(failure)`, an error dialog and `startedByUser = false`. A success
   is shown by the status stream, not by the return value.

## System start on iOS

The first successful connection from Luma installs the VPN configuration. The system VPN
switch operates on the configuration selected in iOS. It does not open a Flutter page.
After an upgrade, open Luma once to prepare the current selection.

`watchSystemVpnSettings` in `ios_system_vpn.dart` prepares the committed active profile
after core initialization, on settings changes and after a failed preparation when the
foreground core returns. It resolves overrides and the chain as Connect does. It never
grants consent or initiates a connection. With no active profile, no TUN, or missing
chain consent, system start is unavailable.

`SystemVpnSelection.changing` serializes changes with a write lock in the App Group.
It atomically withdraws the selected ID before changing the profile or shared core settings.
Import validation also uses the foreground core, even for an inactive subscription.
Before publishing the ID again, `HiddifyCoreService.prepareSystemVpn` restores the
active profile's options through the foreground settings RPC. A failed preparation
leaves the ID unavailable. The extension's end of this contract is in [Platforms](platforms.md).

## Disconnect

`_disconnect` bumps the epoch, shows `Disconnecting` at once, and calls
`HiddifyCoreService.stop()`. That counts the stop, so a start still waiting gives up as cancelled.
When the platform manages the core or reports its status (mobile, macOS, Windows and Linux), it
calls `core.stop()` for at most 12 s and then publishes Stopped itself. It does not wait for the
core to report it. Otherwise `_stopAndWait` sends `Stop` to `bgClient` and waits for Stopped, for
at most 8 s for the reply and 15 s for the status. A stop is always allowed, also in the middle of
a start.

## Status

`ConnectionNotifier.build()` yields `ConnectionRepository.watchConnectionStatus()`, which maps the
core's `CoreStatus` to `ConnectionStatus`. Its source is `HiddifyCoreService.watchStatus()`:

- on mobile, macOS and desktop TUN the platform reports the status (`core.managedStatus`); while it
  says started, `_followCoreWhilePlatformStarted` follows the core's own `CoreInfoListener` for
  Waiting, NoAvailableProxies and HotReloading;
- elsewhere it is `bgClient.coreInfoListener` directly.

`serviceRunningProvider` is true for Connected, Waiting, NoAvailableProxies and HotReloading. The
server list, the stats and the settings reconnect depend on it.

## Reconnect

- **Settings changed while connected:** see [settings.md](settings.md).
- **Active profile changed:** `ConnectionNotifier` listens to `activeProfileProvider` and calls
  `reconnect`, which hot-reloads when running and disconnects when there is no profile.
- **Desktop service lost:** `CoreInterfaceDesktopTun._watchService` checks the service every 2 s;
  a loss is `Stopped(alert: serviceLost)`. The app reconnects once after 3 s, never with the kill
  switch on and not twice in 10 minutes (`shouldReconnectAfterServiceLoss`).
- **Startup on desktop:** `restoreConnectionOnStartup` connects again when the user had connected
  (`startedByUser`): three tries, 0, 3 and 6 s apart, and only the last failure is shown.
- On mobile the VPN outlives the app; on the next launch `setup` reads its status from the platform.

On iOS, `CoreInterfaceMobile` reports an unavailable VPN status when NetworkExtension cannot
read its settings. The foreground core still handles profile imports. Home shows the status and
offers **Check again**, which reads the system state without starting or stopping a tunnel.
`HiddifyCoreService.start` requires a confirmed VPN status before a start can proceed.

On compact iOS, `HomePage` chooses between `SimpleHome` and `AdvancedHome`.
Both use `ConnectionButton` for the status, primary action and protected stop control.
Simple exposes subscription statistics separately from the explicit VPN profile chooser.
An unavailable VPN status offers a status check. Advanced keeps Quick Settings, diagnostics
and access to the profile manager. All three designs share these actions.
The shader in `assets/orbit/scene.frag` animates the wave or projects a
spherical map. Reduce Motion, low power and the local motion setting pause animation.
The map is an illustration of the endpoints, not evidence that a site is reachable.
When the proxy is on, `ConnectionButton` identifies that mode and points users who want to
connect Safari and other apps to VPN in Quick Settings.
`appliedServiceModeProvider` reads the running session's configuration for Home and Route Test.
Both use the selected preference when there is no applied configuration to report.

The status card shows the service mode and opens error details or a connection check.
When the core reports `NoAvailableProxies`, `ConnectionButton` offers Open profiles and
keeps Disconnect available. This status can still have a running tunnel. The status card
omits the old delay and auto-selection shortcut, and `ActiveProxyFooter` clears the old
server card. An ordinary connection failure offers Retry connection.
`ConnectionHealthSheet` reports the selected server's measured delay when its checks pass.
The core's Connected state reports tunnel status. Route Test reports the rule selected for
an address. Checking a website requires opening it through the tunnel.
With Kill Switch hold-to-stop enabled, an instruction replaces the ordinary disconnect button.
The lens requires one continuous 1500 ms press. Leaving the lens, losing the gesture to scrolling,
covering the route, backgrounding the app, or changing VPN status cancels the hold. VoiceOver
offers an explicit Disconnect action in the lens's actions menu.

## Pitfalls

- A connect that seems to do nothing is usually waiting on `_startAndWait` or `startAndConfirm`
  for an outcome the core never sent: read the core log before adding a timeout.
- The core's alerts reach Android Dart as enum ordinals through AIDL: do not reorder
  `android/app/src/main/kotlin/com/hiddify/hiddify/constant/Alert.kt`.
- Windows TUN errors are recognised by their text in `_startFailure` (`MissingPrivilege`,
  `TunAddressInUse`).
