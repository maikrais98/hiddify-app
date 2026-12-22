# Settings

The settings the core uses are kept as preferences in the app, built into one object,
`SingboxConfigOption`, and sent to the core as JSON with `ChangeHiddifySettings`. The core reads that
JSON into its `HiddifyOptions` (kebab-case keys, `hiddify-core/v2/config/hiddify_option.go`) and builds
the sing-box config from it. App-only preferences (window, language, intro, …) never reach the core.

## Files

| File | What it holds |
|---|---|
| `lib/features/settings/data/config_option_repository.dart` | `ConfigOptions` (one `PreferencesNotifier` per setting, the `preferences` map, `singboxConfigOptions`); `ConfigOptionRepository` (`fullOptionsOverrided`, `withKillSwitch`, `keepOwn*`) |
| `lib/singbox/model/singbox_config_option.dart` | `SingboxConfigOption`: the JSON the core gets, `FieldRename.kebab` |
| `lib/singbox/model/singbox_config_enum.dart` | the enums of those options; each has a `key`, the string in the JSON |
| `lib/features/settings/notifier/config_option/config_option_notifier.dart` | `ConfigOptionNotifier`: applies a change to a running core; options export and import |
| `lib/features/settings/overview/settings_page.dart`, `overview/sections/*` | the settings pages |
| `lib/features/settings/widget/preference_tile.dart` | the common tiles |
| `lib/core/preferences/general_preferences.dart` | `Preferences`: the app's own preferences, not sent to the core |
| `lib/core/utils/preferences_utils.dart` | `PreferencesNotifier.create`, `PreferencesEntry` (key, default, validator) |

## From preferences to the core

1. Each setting is a `PreferencesNotifier` in `ConfigOptions`, stored in SharedPreferences under its
   kebab-case key (`resolve-destination`, `mixed-port`, …).
2. `ConfigOptions.singboxConfigOptions` watches all of them and builds a `SingboxConfigOption`
   (`_singboxConfigOptions`). With the kill switch on, the result goes through `withKillSwitch`
   (VPN mode, strict route, no system proxy).
3. At connect, `ConfigOptionRepository.fullOptionsOverrided(profile.profileOverride())` puts the
   profile's overrides on top. A profile cannot change the kill switch or the user's own block-QUIC
   choice, and keeps the user's DNS behind extra security.
4. `HiddifyCoreService.changeOptions` sends the JSON. On mobile it goes to the front core and then
   to `bgClient`. Where the core manages its own lifecycle (Windows, Linux, macOS), it goes through
   `core.setOptions` instead. That call keeps the options for the start and sends them to the front
   core with `enable-tun` off when the privileged service or the extension owns the TUN. On Windows
   and Linux it also sends them to a running proxy engine. The privileged service and the macOS
   extension get the options only when they are started.
5. `unowned-tun` (`off`, `block` or `bypass`; Android only, off by default, `ConfigOptions.unownedTun`, routing options
   page): the core adds a rule after `hijack-dns` (reject, or route to direct) for TCP/UDP that enter `tun-in` with no
   owning app (an app left out of the VPN that binds its socket to the VPN network, #2927). A
   profile cannot change it.

## Inbound page

`InboundOptionsPage` shows the TUN's own settings (strict route, auto redirect on Linux, excluded
ranges, TUN implementation, the local port in VPN mode) only in VPN and router mode. The excluded
ranges (`ConfigOptions.tunExcludeRanges`, key `tun-exclude-ranges`, `TunExcludedRangesTile`) are the
user's IPs and CIDR ranges the TUN leaves out of its routes, each turned on or off; a turned off one
is stored with `!` before it (`TunExcludedRange`). Tailscale's ranges are offered, off. The turned
on ones go to the core as `route-exclude-address`, which ignores them behind the kill switch and on
a Linux TUN without auto redirect.

`LanSharingPreferenceWidget` uses the same SOCKS5 sharing explanation in Inbound and Quick
Settings. The row opens the connection details and the switch controls the local listener.
`LanSharingQrDialog` keeps the code available while editing the port or password. If the device
has no local address it describes how to reconnect to a local network. The link menu shows
the 1.4-second copied confirmation after the clipboard accepts the link.
While sharing is enabled, Check again runs a new local-address lookup in the same dialog.

## Routing and DNS editors

`RoutingOptionsPage` groups region and automatic proxy selection above traffic handling and the
ordered rules. On the Aurora presentation, region and IPv6 choices open as bottom sheets with a
checkmark on the current value. Enabling IPv6 from IPv4-only still asks for confirmation. Rules can
be reordered, toggled, or opened from their cards. Their action button and long press open the same
sheet. Deletion opens its confirmation after that sheet closes.

`RulePage` groups the editor into identity and outbound, traffic conditions, IP addresses, domains,
and app conditions. Built-in rules open read-only and their values can be expanded and copied.
`RoutingOptionsPage` and `GenericListPage` keep Add in the scrollable content so it does not cover
a switch or a row action. `GenericListPage` handles editing and validation for every text condition.

`DnsOptionsPage` groups remote and direct resolvers separately and shows the host for DoH addresses.
Each resolver has an independent domain strategy. `SettingInputDialog` keeps the full address
editable and puts matching suggestions in the scrollable content above Save, Cancel and Reset.
The DNS list and address editor wrap titles at word boundaries and fit individual words to the
available width when system text is too large to fit them whole.

## A change while connected

`ConfigOptionNotifier` listens to `singboxConfigOptions`. It acts only while the service runs, and
only when the new options differ from the previous ones and from what was last sent
(`ConnectionRepository.configOptionsSnapshot`).

- A change of `enable-tun` or `router-mode`: `ConnectionNotifier.reconnectForModeChange` starts
  once after its own confirmed Stop and uses the latest selected mode. A subsequent explicit
  Stop supersedes the restart.
- Anything else: `ConnectionNotifier.reconnect` → `HiddifyCoreService.reload`, a hot reload, with a
  restart when the core cannot hot-reload it.
- While disconnected nothing happens; the next connect sends the current options.

## Adding a setting

1. **hiddify-core first.** The field exists in `HiddifyOptions` with its JSON key and a default in
   `DefaultHiddifyOptions()`, and the builder uses it. Without that, the app's value is ignored.
2. A `PreferencesNotifier.create<T, S>("the-key", default)` in `ConfigOptions`, with a validator
   when the value is typed by the user.
3. The same key in the `ConfigOptions.preferences` map, so options import and reset know it; in
   `privatePreferencesKeys` too when it is a secret, so export leaves it out.
4. A field in `SingboxConfigOption` whose kebab-case name is the core's key, and its value in
   `_singboxConfigOptions`.
5. A tile on the right page under `lib/features/settings/overview/sections/`, with its title and
   hint in `assets/translations/en.i18n.json`.
6. If profiles may set it, add the key to `ProfileParser.allowedOverrideConfigs`.
7. `make gen translate`, and a test in `test/features/settings/`.

## Pitfalls

- Two changes within 100 ms: the second is dropped, not delayed. The next change or connect sends it.
- Native code also reads some preference keys: on Android, `service-mode`, `kill-switch`,
  `kill-switch-allow-lan`, `kill-switch-hold`, `per_app_proxy_*`, `started_by_user`,
  `disable_memory_limit`, `dynamic_notification` and others (`constant/SettingsKey.kt`); on iOS,
  `kill-switch` and `kill-switch-allow-lan` (`VPNManager.swift`). Renaming such a key breaks the
  native side.
- Export is `SingboxConfigOption.toJson()`; import walks the `preferences` map. A key in one and
  not the other does not round-trip.
- Per-app proxy on Android does not go through the core: `VPNService` reads its preference lists.
- A list setting kept as JSON (`lan-sharing-allowed-ips`, `lan-sharing-trusted-wifi`, with
  `mapFrom: decodeStringList, mapTo: jsonEncode`) does not import from an exported options file,
  whose value is a JSON list, not the stored string: the import skips it. A plain
  `List<String>` preference is stored joined by `;`, which an SSID may contain.
- The LAN sharing guard (allowed devices, trusted Wi-Fi networks) is checked by the core for each
  connection on the shared ports: a change of network needs no reconnect. The Wi-Fi network is
  known on Windows and Linux only, so the setting shows there only ([desktop control](desktop-control.md)).

## Chain hop from another subscription

Extra Security and Unblocker offer a third mode, `ChainMode.profile` (chain options page), that takes the
hop's proxies from another subscription. The setting keeps only the profile's id
(`extra-security.profile.id`, `unblocker.profile.id`). As the options are sent to the core,
`ConnectionRepositoryImpl.withChainProfileContent` adds that profile's stored config
(`configs/<id>.json`, the output of the core's `Parse`) as `profile.content`: the desktop service and
the macOS extension cannot read the app's folders. The kept snapshot (`configOptionsSnapshot`) has no
content, so settings comparisons are not affected.

The core (`chain_profile.go`) reads that config as it reads the main profile and patches its proxies
with the same settings. It builds a group from them: a lowest-delay "auto" balancer and a selector over
it and every proxy, as in the selectable mode. The proxies dial through the main selector (extra
security) or directly (unblocker). The proxies page shows this group in its group switcher, next to
the main group and the routing rules' groups (`isChainProfileGroupTag`). An encrypted hop profile
protects the run as an encrypted main profile does. A missing or empty profile fails the start; the
core never connects without the requested hop. A subscription's own `extra-security` header cannot
choose this mode (`ProfileParser.extraSecurityMode`). Updating the hop's subscription takes effect at
the next connect or settings change.

## Keep the same Psiphon exit IP

`ConfigOptions.psiphonKeepServer` (`psiphon-keep-server`, off by default) is one switch for every
Psiphon: the Extra Security or Unblocker hop, and the profile's own Psiphon. The chain options page
shows it (`PsiphonKeepServerTile`) in the Psiphon hop's options, or under the main profile while no
hop is Psiphon. The Psiphon tunnel core already remembers the server of its last tunnel and tries it
first, but with a 1 s head start; behind the main proxy another server usually wins, and the exit IP
changes. With the switch on, the core (`psiphon_keep_server.go`) gives each Psiphon outbound a 10 s
head start (hiddify-sing-box `server_affinity_grace_period`), unless the subscription set its own.
The exit IP then stays while that server answers; when it does not, a reconnect is up to 10 s slower.
Changing the Psiphon region drops the remembered server (the tunnel core's rule).

## Compact iOS designs

In `SettingsPage`, import and export open their own sheets after the parent menu closes.
Import still requires confirmation. The chain diagram sizes each hop from its content.
The hop menu and profile action menu use the named, scrollable sheet in `AdaptiveMenu`.
On compact iOS the current auto-selection goal opens a sheet of alternatives. The interval
stays visible on the page. Rule forms group actions and conditions, and long condition
lists can scroll independently of the confirmation controls.
The auto-selection interval shows the current localized duration and preserves sub-minute
precision when confirmed without moving the slider. The TUN exclusions list can scroll above
the keyboard. Routing has a separate region row. Wait for a rule menu to close before opening
a destructive confirmation.

On iOS, `ThemePreferences` always resolves to Dark and hides the legacy mode picker.
Other platforms retain their saved theme mode.
`BlizzardPresentation` applies the saved design to the compact iOS dark theme.
`DesignPicker` in Settings and General stores `Preferences.design` locally. Aurora is the
default. Spectrum and Orbit have their own accents, cards and Home scenes.
Orbit adds a city picker under the themes in Appearance and in
General. It sets the start of the arc on the globe (Moscow by default). Changing the
origin or design sends no configuration changes to the core. `QuickSettingsModal` keeps Customize available even when
all optional rows are hidden. The service mode selector sits above the other controls and
stacks its options at large text sizes. With Kill Switch enabled the VPN mode stays locked.
Increase Contrast or Reduce Transparency selects opaque surfaces automatically. Low Power Mode pauses decorative
drift on secondary screens. The preferences and their effects on the core use the same path
described above.

## Compact menu appearance

General stores the menu appearance (Glass or Solid), with Glass as the default. Increase Contrast takes priority, followed by Reduce Transparency, followed by the stored choice. System settings do not rewrite the choice. This local preference affects the presentation of menus, sheets and dialogs in Aurora, Spectrum and Orbit. On iPhone, General also exposes the haptic feedback preference used by HapticService.

The compact Settings page groups rows under App, Connection and Diagnostics. `GeneralPage` groups
appearance, privacy and connection preferences. About shows the Luma version and build number
separately from the Hiddify core version, with source links for both projects.

On iOS and macOS, `SettingsPage` offers Reset VPN profile when the system has one.
Only confirming the warning calls `ResetTunnelNotifier.run`. Cancel and dismissal keep the profile.
The manual proxy dialog stacks its device selector and action buttons when space is limited.

## Simple interface on iPhone

On compact iOS, Settings → Interface → Simple opens a single Home screen. The gear on
Home opens the same sheet with design previews, alternate iOS icons when supported,
and the two modes. A theme or icon takes effect independently. Closing the sheet applies
the selected interface mode. Advanced restores the Home and Settings tabs. New installations and upgrades without a saved choice start in Simple. The local preference `luma_simple_interface` survives a restart. It is
independent of VPN versus proxy mode, Kill Switch, the design and the selected profile.
The simple interface is a presentation preference. Deep links and import confirmations
continue through their original routes.

### Integrating a Hiddify update

Keep the simple interface in `lib/features/simple/`. Recheck these integration points
after updating the upstream UI.

| Entry | Contract |
| --- | --- |
| `SettingsPage` | `InterfaceModeTile` in the app settings group |
| `HomePage` | `simpleHomeEnabled` selects `SimpleHome` before building the full Home |
| `MyAdaptiveLayout` | Hide the dock only at the simple mobile home path. Keep the existing navigation shell mounted |
| `ConnectionButton` | `compactBuilder` receives the existing status, action and protected stop control. Preserve the same retry, cancel and hold behavior |
| `AddProfileManual` | In Simple mode keep the subscription form and hide the individual proxy editor. Use the existing import flow |

The two sheets in `simple_choices.dart` call `ProfilesNotifier.selectActiveProfile` and
`ProxiesOverviewNotifier.changeProxy`. The location sheet uses the result of the core request.
A location is a selection in the live main group. The location list labels groups only
when it needs to distinguish favorites from other options.
Check the main group even when the last advanced list showed a routing rule. While disconnected the list supports browsing and favorites from the saved profile.
Only a running core accepts a manual selection. An offline tap never queues a change.
Home shows exit data only from the active connection.
City names and simplified provider labels only affect display. Original tags and profile
IDs go to Hiddify unchanged. The two sheets share the same selection and error behavior.

After an upstream update, regenerate translations, then run
`flutter test test/features/home/simple_home_test.dart` and the existing home, dock and
settings suites. Verify on device that both modes show the same selected subscription,
that switching modes leaves an active VPN untouched, and that holding to stop and
opening an import confirmation still work. Check all three designs at large text sizes.

The subscription row on Home opens read-only statistics for the current profile.
When there are multiple profiles the separate VPN selector asks for confirmation
before it changes the active ID. The profile manager remains available in Advanced.
