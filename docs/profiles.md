# Profiles

A profile is a subscription link (remote) or a pasted config (local). The app keeps the list in its
database and one config file per profile; the core does all the parsing. Only the active profile is
connected.

## Files

| File | What it holds |
|---|---|
| `lib/features/profile/notifier/profile_notifier.dart` | `AddProfileNotifier` (`addClipboard`, `addFiles`, `addManual`, `addConfig`), `UpdateProfileNotifier` |
| `lib/features/profile/notifier/profiles_update_notifier.dart` | `ForegroundProfilesUpdateNotifier`: automatic updates |
| `lib/features/profile/notifier/active_profile_notifier.dart` | `activeProfileProvider` |
| `lib/features/profile/cabinet/subscription_cabinet.dart` | `showSubscriptionCabinet`: the subscription overview on compact iOS |
| `lib/features/profile/data/profile_repository.dart` | `ProfileRepositoryImpl`: `upsertRemote`, `addLocal`, `offlineUpdate`, `validateConfig`, `generateConfig` |
| `lib/features/profile/data/profile_parser.dart` | `ProfileParser`: download, headers, name, update interval, usage info, `profileOverride` |
| `lib/features/profile/data/profile_data_source.dart` | `ProfileDao` (drift) |
| `lib/features/profile/data/profile_path_resolver.dart` | `configs/<id>.json` and per-operation input and staging files |
| `lib/features/profile/data/subscription_identity.dart` | the User-Agent and `x-hwid` sent with a download |
| `lib/features/profile/model/profile_entity.dart` | `ProfileEntity` (`remote`, `local`), `UserOverride`, `SubscriptionInfo` |
| `lib/utils/link_parsers.dart` | `LinkParser`: which text is a subscription link |
| `lib/features/profile/add/profile_files.dart` | `addProfileFiles`: several picked or opened files, one after another |
| `lib/features/profile/add/opened_files.dart`, `opened_file_reader.dart` | files the system opens with the app (channel `com.hiddify.app/opened_files`) |
| `android/.../OpenFileActivity.kt` | Android: takes a file opened with the app (`ACTION_VIEW`, `content://`) |
| `windows/runner/opened_files.cpp` | Windows: a file path given to `Hiddify.exe`, handed to the running copy |

## Adding

On compact iOS, Home's plus button and Add in the VPN subscription picker both open
`AddProfileOptions`. The statistics picker only changes the current view. The simple manual form
checks the URL and clears a stale validation error when edited. Advanced mode also offers the
configuration editor. On a narrow screen the protocol picker uses a single column and offers a
way to clear an empty search. The wizard checks required fields and the port before advancing.

`RemoveInactiveProfilesDialog` and the bulk update dialog keep their actions reachable while the
title and list scroll. Match items by ID. Two names hidden by the URL filter can share a fallback
label, so compute the numbered labels across the full list before laying out the rows.

Every way in ends in `AddProfileNotifier.addClipboard(raw)`: the paste button, a file, a QR code,
a deep link (`hiddify://import/…`, after a confirmation dialog that names the host), and the import
from another device on the local network (below). The manual form calls `addManual`.

### From another device on the local network

A TV or a computer can receive a link from another device on the same network.
`PhoneImport` (`phone_import_notifier.dart`) runs a `PhoneImportServer` while something watches
it: the add profile sheet on Android TV, or `ReceiveLinkDialog` on desktop, opened from the
sheet's "Other device" button (so a computer listens, and its firewall may ask, only on request).
The server listens on the LAN address at a random port and a 6-digit secret path, locks after 10
wrong tries, checks `Host`, and serves a page without script. `PhoneImportPanel` shows its QR code
and the address to type; `receiverText` picks the TV texts (`fromPhone`) or the computer's
(`fromDevice`). What arrives is only offered (`PhoneEntryDialog`), never imported by itself.

On phones, `ShareProfileDialog` puts the QR code, Copy and Share first. Expand the options
to inspect the text, save or send a file, send to another device when available, or change
the sharing settings. For text over the clipboard limit, file actions appear immediately.
The same compact layout handles encrypted profiles using only the existing encrypted input.

The sender is the share dialog's "Send to another device" (`_SendToDevice` in
`qr_code_dialog.dart`, `sendLinkToTv` in `send_to_tv.dart`): a phone scans the receiver's code, a
computer types the address it shows (`parseTvImportCode` takes it without `http://`). A TV does
not send. Any browser on the network can also open the address and send through the page.

1. `_unwrapEncoded`: a text that is not a link is tried with the core's `EncodifyDecode`; a locked
   one asks for its password.
2. A link encrypted with the app key (`isEncryptedLink`, then the core's `ConfigInspect`) →
   `upsertRemote`.
3. A subscription link (`LinkParser.parse`: http(s), or `hiddify://`, `clash://`, `sing-box://`, …
   with `?url=`) → `upsertRemote`, with the name from the link's fragment.
4. Anything else is content → `addLocal`.

`ProfileRepositoryImpl.upsertRemote`:

1. Finds the existing profile: by id when an update gives `profileId` (two profiles may share a link),
   otherwise with `ProfileDao.getByUrl`, the same link in any letter case. When the user adds a link that is
   already a profile (`onDuplicate`), `DuplicateProfileDialog` asks: **Use existing** (the default; that
   profile is selected and updated) or **Add a copy** (a new profile with a new id). The answer is asked once
   per add (`AddProfileNotifier._askDuplicate`) and holds for the download again with the credentials the
   server asks for (`replaces`), so a copy stays a copy. The id is that profile's, or a new UUID.
2. `ProfileParser.addRemote` or `updateRemote` downloads into `configs/<operation>.tmp.json`:
   the core's `FetchUrl` (a Chrome TLS fingerprint), which tries its ways in turn: while connected the
   connection first (`HiddifyCoreService.connectionRoute`, see [core-link.md](core-link.md)),
   then directly, then the fallbacks; at most `downloadAttempts` (2) rounds. Lines that are themselves subscription links are fetched too.
3. Headers are read from the HTTP response and from `#key: value` lines at the top of the body
   (`populateHeaders`, only `allowedProfileHeaders`). They give the name (`profile-title`, …),
   `subscription-userinfo` (traffic and expiry), `profile-update-interval` (hours, 1–8760) and
   profile overrides (`fragment`, `keep-top`, `extra-security`, `block-quic`).
4. `validateConfig`: sends the options with this profile's overrides (`changeOptions`), then asks
   the core to `Parse` the temporary file. The core writes `configs/<id>.json` for a new profile
   and `configs/<operation>.new.tmp.json` for an update. A parse error
   becomes `ProfileFailure.invalidConfig`, shown with what was received.
5. `ProfileParser.withServerless` reads the stored config: when every outbound is `direct`, at least
   one is masked (`finalmask` or `tls_fragment`) and there is no endpoint, the profile gets the
   `serverless: true` header, and the profile tile shows a small "Serverless" mark (`ServerlessMark`);
   otherwise the header is removed. A subscription's own `serverless` header counts only when the
   stored config can not be read (an encrypted one). The same runs after a local add and an offline edit.
6. The database row is inserted (a new profile is made active; a name that is taken gets a number,
   `Name (2)`, `Name (3)`, …) or updated (`active` and `pinned`
   are kept). Each operation cleans up only its own temporary files.

`ProfilePathResolver.updateFiles` generates a fresh UUID for each download or offline edit.
Two updates of the same profile can finish validation before either commits. Each keeps its own
input and converted config until `ProfileRepositoryImpl._replaceConfig` renames that config
and saves the matching row. The iOS system VPN lock orders these commits through publication
of the selected profile. Other platforms queue the replacements in the repository. If the row
edit fails, the repository restores the previous file before the next replacement.

### From files

The File button picks one or more files (`pickProfileFiles`); `AddProfileNotifier.addFiles` adds
them one after another in one loading state (`addProfileFiles`), since an add may ask for a password or
OpenVPN credentials and the core parses one profile at a time. A text file goes the `addClipboard` way;
a `.zip` becomes one profile of all its files (`readZipText`), named after the zip. A failed file does
not stop the others: when some were added, a toast names the failed ones; when none was, the first
failure is shown. A picked image (`qrImageExtensions`: png, jpg, bmp, gif, webp) is not a file
profile: `QrImageNotifier.image` reads the QR codes in it, and each code is added as a text in the
same `addFiles` as the other picked files (the sheet closes on the first success, so a separate add
would leave the rest unadded).

### From QR codes on desktop

A desktop has no camera, so its QR button reads the codes on the screen (`QrImageNotifier.screen`,
`lib/features/qr_image/data/*_screen_capture.dart`; macOS asks for screen recording once,
`Preferences.screenRecordingAsked`). Linux uses the Screenshot portal; where there is none (Xfce, MATE,
a bare window manager) it reads the whole X11 screen through the `screen` method of the
`hiddify/clipboard` channel, and on Wayland without the portal it says the desktop cannot
(`ScreenCaptureUnsupported`). The clipboard button, and Ctrl+V / ⌘V anywhere in the app (`ShortcutWrapper` opens the add sheet with
`paste`) or in the add sheet (`addFromClipboard`), take the clipboard's text, or else the QR image on it (`QrImageNotifier.clipboard`;
on Linux through the `hiddify/clipboard` channel in `linux/my_application.cc`). An image with several
codes shows `QrCodesDialog` to pick which to add.
On iOS, `addFromClipboard` opens a text field for the system Paste action if the clipboard is empty
or unreadable. Add imports the pasted text. Cancel returns to the same add sheet.

Files opened with the app from outside ("Open with", a tap in a file manager or a chat, a double click
in Explorer) take the same way, after a confirmation that lists their names
(`BottomSheetsNotifier.showAddProfileFiles`):

- **Android:** `OpenFileActivity` (translucent, its own task) takes an `ACTION_VIEW` of a `content://`
  file with a profile-like MIME type (OpenVPN, zip, `text/plain`, `application/octet-stream`; no
  system type exists for `.conf`/`.ovpn`), reads it at once (up to 8 MiB) while the read grant lasts,
  keeps it in `OpenedFiles` and brings up `MainActivity` with no data, so Flutter's deep linking does
  not see a route.
- **Windows:** the installer (`inno_setup.sas`) and the MSIX manifest offer Hiddify in "Open with" for
  `.ovpn`, `.conf` and `.zip`, never as the default. `Hiddify.exe <path>` hands the path to the running
  copy with `WM_COPYDATA` (`kOpenedFileMessageId`) and leaves; with none running it starts and keeps it.
- Dart (`OpenedProfileFiles`) takes them with `take` once the intro is done and the root navigator is
  up, and again when native code says `opened`.

## Updating

- **By hand:** `UpdateProfileNotifier.updateProfile` → `upsertRemote(profile.url, profileId: profile.id)`; when the
  profile is active, the connection is reloaded.
- **Automatically:** `ForegroundProfilesUpdateNotifier` looks every 15 minutes, only while the app is
  in the foreground. A remote profile is due when its update interval has passed since its last
  update; a profile without an interval is never updated on its own. Updates run one after another,
  because the core does not parse two profiles at once. A profile that has failed for 3 days is
  skipped until it is updated by hand ("update all" ignores that).
- **In the list:** each remote profile in the profiles list (`ProfileTile`, not the home card) shows
  how long ago it last updated, short beside its name (`ProfileUpdatedAgo`: an icon and `2m`, `3h`,
  `5d`; the whole sentence of `profileUpdatedAgo` on hover), so one that keeps failing stands out.
- **Editing the config:** the details page saves with `offlineUpdate`, which validates the new
  text the same way.
- **Adding proxies to a profile:** "Add proxy" in the config editor (`ConfigEditor`) takes proxy
  links from a QR code (not on desktop or a TV) or the clipboard, or opens the protocol picker. The
  links go to the core's `Parse` as content (`HiddifyCoreService.parseContent`, nothing is saved;
  a protected profile is refused, since its sealed fields only open in that profile);
  `ConfigDocument.importFrom` appends its proxies and endpoints, leaving out groups and the
  built-in outbounds (`isEditableOutbound`), with a number on a tag that is taken. The profile
  changes when it is saved. On a remote profile the next update from the subscription replaces
  these edits, as it does every edit.
- **The protocol picker** offers every outbound and endpoint type in
  `assets/config_editor/config_schema.json` (made by `make config-editor-assets` from
  hiddify-sing-box's `docs/schema.json`), except `hiddenProtocols` (groups and server-side
  endpoints). The picker groups types by `protocolCatalog`, and the wizard asks for the fields in
  `essentialFields`. A type only works if the core is built with its tag in hiddify-core's
  `Makefile` (e.g. `with_ikev2` for `ikev2-client`).
- **SSTP:** `sstp-client` (Microsoft SSTP VPN over TLS, `with_sstp`) is a core endpoint like `ikev2-client`: the
  core imports an `sstp://user:pass@host:port?sni=&insecure=1&auth=mschapv2&mppe=1#name` link, and the app only
  lists it (`protocolCatalog` leaves it in "other", `essentialFields` asks for username, password, host and TLS,
  `sstp-server` is hidden). The picker shows it once `assets/config_editor/config_schema.json` is regenerated.

On compact iOS with Aurora, the profile sheet, details, config editor and protection dialogs
use the same surfaces as Settings. Manual ordering still uses the drag handle. The profile
deletion dialog labels its confirmation button Delete.

## Rules and pitfalls

- The app never parses proxy links. A profile that fails to import is a hiddify-core question
  (`Parse`), unless the download itself failed.
- `validateConfig` changes the running core's options to the validated profile's. A later reconnect
  puts the active profile's options back; two parses must not run at once.
- `getByUrl` matches the whole link, in any letter case: a link that is part of another profile's link is
  another profile. An update of a known profile goes by its id, never by its link.
- The update interval is in hours in `UserOverride`, and in seconds in the database column.
- A profile override is allowed only for the keys in `ProfileParser.allowedOverrideConfigs`;
  it is merged into the settings by `ConfigOptionRepository.fullOptionsOverrided`
  ([settings.md](settings.md)).
- The schema and its migrations: [lib/core/db/README.md](../lib/core/db/README.md).

## Subscription cabinet on iPhone

Both entry points use `SimpleSubscriptionPage`. It opens on the active profile or a specific one from the profile
actions menu. It follows the stored profile by ID when it opens from the list. Viewing another
profile's subscription keeps the VPN's current profile selected.

The Home subscription row opens `SimpleSubscriptionPage` through
`showSubscriptionCabinet(simple: true)`. The read-only page accepts local and remote profiles.
Its searchable list groups service labels and distinguishes keys by profile ID. Browsing
only changes the ID held by the page. Dismissing it restores the original screen and VPN.
The Home rows show the country and subscription name without secondary captions when
connected. The closed statistics selector and the location sheet use just the service
name. In both subscription lists, `cabinetStatsEntries` pairs it with the term at the
trailing edge, stacking at large text sizes. Profile aliases stay in profile management.
When a service name and term are both identical, the lists add numbers in ID order
before search. The separate VPN chooser shows search from five profiles. A single check
marks the pending choice, and only confirmation activates a different profile.

`profileDisplayName` in `subscription_cabinet_data.dart` prefers a safe user alias.
It rejects addresses and saved labels derived from subscription URL components, including
legacy filenames and escaped query strings. Tiles, accessibility labels and update dialogs
use display text. Filtering leaves the stored name, URL, credentials and profile ID intact.

The expiry artwork follows the design. Server counts come from the selected profile's
stored configuration when available. No placeholder quota, server count or expiry is invented.
In `SimpleSubscriptionPage` the traffic amount and bar both describe the remaining allowance.
Below 10% of the byte limit they turn red and show a text warning. Exactly 10% is green.
An explicit unlimited allowance appears as unlimited. A missing balance is unknown and an
expired plan is unavailable. None of these three states shows a percentage or a usage counter.

Settings and profile actions enable the expandable management section on the same page.
It keeps refresh, device settings and provider links separate from the read-only statistics. The close button returns to the opening screen.

The profile name, expiry, usage and last successful refresh come from the stored profile.
`SubscriptionCabinetData` reads the saved `subscription-userinfo` to distinguish an explicit
unlimited quota or expiry from missing data. Older profiles may have only the parsed summary.
A finite quota with known usage has a remaining balance and a usage bar. Traffic uses binary
units and the app language's decimal separator. Missing expiry and traffic values are omitted.
Expiry and exhausted traffic get separate notices. A failed manual
refresh adds a notice to the last saved details. Refresh uses
`UpdateProfileNotifier.updateProfile`, including credential prompts and reconnect when applicable.
The refresh action appears when the profile has a download URL.

Provider website and support are optional HTTPS links from subscription headers. The cabinet
shows an action and its domain for each accepted link and asks before opening it. The download
link, embedded credentials, and URL parameters are excluded from cabinet actions. The regular
cabinet's This Device row opens the existing settings for this app's identifier and subscription
requests. Simple mode omits that row.

The shared switcher shows local keys and remote services.
It defaults to the requested ID, then the active ID or the first one. Browsing
does not activate a profile. Separate subscriptions retain their own update state, site,
support, expiry and counters. Duplicate display labels receive stable numbers within the list.
An external removal shows an explicit message until another service is chosen.

On iOS, Luma registers both the luma:// and hiddify:// profile links. Both use the same import confirmation and source handling.
The first-run redirect in `RoutingConfigNotifier` carries the complete import link through
Intro as one encoded parameter and passes it to the same confirmation after onboarding.

The compact Aurora profile sheet places sorting beside the title and subscription refresh below
the list. All entry points offer Clipboard, File, QR and Manual. An empty clipboard
opens an editable field with the prompt inside. When there is no active profile, confirming the prompt opens Add Subscription.
Cancel or dismissal leaves the user on Home. The mobile `ImportConfirmation` sheet shows
the file names or link host and waits for explicit approval. Dismissal cancels the import.
Download errors keep copy and close actions below the scrolling explanation. Profile
sharing uses the filtered display name in the header and keeps advanced options collapsed.
The Manual
row describes both subscription links and proxy setup. `AddProfileManual` keeps the submit
button outside the scrolling fields, shows a scroll indicator with large text, and explains
how to correct an incomplete subscription link. After validation it scrolls to the first
invalid field once the error text has been laid out, including when the keyboard is open.

`ProfilesModal` keeps its list open under the mobile profile editor and delete confirmation.
If the last profile is deleted, it offers Add profile in the empty list.

The compact editor uses a searchable single-column protocol list. Proxy actions and JSON view switching keep search and validation available. Update progress and the duplicate, invalid and remove-inactive confirmations use the Aurora modal surface when available.

## Spectrum and Orbit on iOS

`ProfilesPage` on the mobile `mobileProfiles` route keeps an empty list accessible for adding a
profile in Spectrum and Orbit. The header uses the active profile and existing subscription
summary. Reordering still uses the original profile indices.
