# EZ BLE roadmap

What's built, what's verified on real hardware, and what's left before an App Store release.

Short requirement tags in code comments (for example `BLE-11` or `FS-04`) come from the requirements list the app was first built against. That list isn't part of this repository; the comments next to each tag say what it means.

**Where it stands:** the Web Bluetooth bridge works end to end with a real smart trainer, heart-rate source and handlebar remotes. suffer.online runs full screen in app mode with zero-tap reconnect. What remains is long-ride validation, the paid Apple Developer Program features (sign-in callbacks, TestFlight) and the App Store submission.

## Release gates
- A 60-minute ERG ride: no trainer silence and no lost command.
- Zero-tap reconnect after a force-quit, a reboot and an iOS update.
- Recovery in under 10 s after the web page's process crashes, with no data lost.
- App Review passes first time, and a clean TestFlight beta.

## Design decisions

**A browser, with a full-screen app mode for suffer.online.** EZ BLE keeps its address bar and opens any site. suffer.online gets its own web view with no browser chrome:
- During a workout (while the page holds a wake lock), the home indicator hides and edge swipes are deferred.
- Leaving app mode takes a deliberate tap, never a stray swipe.
- A setting opens suffer.online at launch (on by default).

**Web Bluetooth everywhere, locked down per site.**
- The polyfill is injected into both web views.
- Device permissions, saved devices and `getDevices()` are kept per origin, as in Chrome.
- The bridge answers only the main frame of secure (HTTPS or localhost) pages.

Trade-offs of being a browser:
- The App Store age rating becomes 16+ ("Unrestricted Web Access"), like other Web Bluetooth browsers.
- App Review notes must explain how browsing other sites stays safe.

**iOS 17.4 minimum.** Every device that runs iOS 17 can update to 17.4. It's the first version with https callbacks for `ASWebAuthenticationSession`.

**One Bluetooth core.** Both web views share one `CBCentralManager`, one scan and one link per peripheral. It's created lazily, so the Bluetooth prompt appears the first time a page asks for a device, not at launch.

**User agent token `EZBLE/<version>`**, appended to the default WKWebView user agent, so web apps can tell they're running in EZ BLE.

## Built and verified

### Web Bluetooth bridge
- CoreBluetooth runs on its own serial queue. Events reach the page in order, batched at most every ~16 ms.
- A GATT queue per device, with timeouts: discovery 5 s, notifications 3 s, everything else 10 s, and a log line when an operation takes over 3 s.
- Connect deadlines: 8 s for a device heard in the last 3 s or already connected to the iPhone, otherwise 5 s.
- CoreBluetooth and ATT errors are mapped to the Web Bluetooth exception names.
- Services are limited to filters plus `optionalServices`; anything else gives `SecurityError`.

**Verified:** ERG targets acknowledged in 57–165 ms with no stalls, timeouts or drops.

**Finding: the Van Rysel trainer never answers a read of FTMS Feature (0x2ACC).** iOS runs one ATT request at a time, so every later command queued behind it, and after 30 s iOS dropped the link. Saving device grants across launches fixed it in practice: `device.id` stays stable, so the web app's list of trainers that don't answer that read survives a relaunch. Web apps should skip that read for `VANRYSEL-HT-*` devices even on the first pairing.

### Plug and play
- `getDevices()`, `watchAdvertisements()` with `advertisementreceived`, `forget()` and `availabilitychanged`.
- Grants are saved with an advertising fingerprint. A device is looked up by its saved identifier, then among devices already connected to the iPhone, then with a 3 s scan by identifier or fingerprint. EZ BLE never guesses between two matches.
- Device chooser: trainer and heart icons, "Last used", rows that never move, tips after 5 s.

**Verified:** at launch suffer.online reconnected the trainer with zero taps, 386 ms after it was heard.

### App mode
- Status bar hidden. Theme-coloured edges inside the safe area until the page calls `EZBLE.setEdgeToEdge(true)`.
- `navigator.wakeLock` is backed by the app's idle timer.
- No zoom, bounce, link previews or long-press menus, and no white flash at launch.
- Native UI appears only as sheets, so the page keeps drawing underneath.

**Verified:** the exit button sits beside the Dynamic Island with a 44 pt touch area.

### Web platform
- **Link routing:** legal pages open in a sheet, Strava and Instagram links open their apps, and other sites open in a Safari sheet. During a workout, every link opens as a sheet.
- **Files:** `navigator.share` / `canShare` with files, `<a download>` and other non-displayable responses go through the share sheet. Workout file types (.zwo, .erg, .mrc, .fit) can be picked for import.
- **Crash recovery:** the page reloads at once when its web process crashes, never at an OAuth return URL.
- **Sign-in:** `ASWebAuthenticationSession` with an https callback is built but switched off (`EZBLEHTTPSCallbacks` = NO) until the paid account exists. Until then, sign-in pages load inside app mode with a native Cancel bar. Email sign-in works this way; Google refuses embedded web views.

**Verified:** sheets, app links, .fit export to the share sheet, email sign-in and Cancel.

### Workout robustness
- **Background modes:** `bluetooth-central`, plus `audio`, which iOS needs to start picture-in-picture automatically. EZ BLE plays no sound in the background.
- **Background events:** page events are held while in the background and delivered on return in one batch, keeping only the latest value per characteristic.
- **Freeing devices:** without a workout, devices are released after 10 min in the background. A few seconds of background time let the page finish saving.
- **Audio:** the session uses `.playback` + `.mixWithOthers`, so workout beeps play on silent and over music.
- **Keyboard:** the web view takes keyboard focus after every native sheet, and Cmd+. sends Escape.

**Verified:** cold start to suffer.online loaded in **460 ms** (signposted as "Launch" for Instruments); beeps play over Spotify and on silent.

### Ride picture-in-picture
- A floating card shows power, cadence, heart rate, ride time and the last ERG target.
- The numbers are decoded natively from Indoor Bike Data (0x2AD2), Cycling Power (0x2A63), Heart Rate (0x2A37) and control-point writes (0x2AD9).
- The card says honestly that the web app is paused in the background and the trainer holds its last target.

**Verified:** the card starts when you go Home mid-ride, with the real trainer and heart-rate source connected.

### Handlebar remotes
- **OpenBikeControl remotes** work through Web Bluetooth with no native code. All 7 suffer.online actions were verified with `Tools/MockButtons`.
- **Zwift Click V2:** EZ BLE talks to the pods natively and offers pages a virtual OpenBikeControl remote, "Zwift Click V2". Protocol notes come from zwiftboard (MIT); see `ZwiftClick.swift`.
- The right pod needs no Zwift account. The left pod's buttons only stream while an unlock from Zwift's servers is valid, so they work only while an earlier Zwift unlock lasts.
- An idle right pod sends nothing while the left one streams status every few seconds, so silence is judged for the pair. Rebooting an idle right pod while the left one was talking made it drop every minute.

**Verified with a real Click V2:**
- Both pods connect and every button works.
- A dropped pod reconnects in about 1 s without the page noticing.
- There were no drops through a 90 s idle gap.

## Test hardware
| Device | Acts as | Notes |
|---|---|---|
| Decathlon Van Rysel trainer | FTMS (0x1826) + Cycling Power (0x1818) | Sends no cadence in Indoor Bike Data. Never answers a 0x2ACC read (see above). |
| Garmin Fenix 7 | Heart rate (0x180D) | Needs **Broadcast Heart Rate** on. Stops when you leave that screen, which makes a good drop and reconnect test. |
| Zwift Click V2 | Handlebar remote (via the virtual OpenBikeControl remote) | Close Zwift first: one app at a time. |
| Mac fakes (`Tools/MockButtons`, `Tools/MockClick`) | OpenBikeControl remote, Click V2 pod | Drive them by appending commands to a file. |

Not covered yet: FE-C trainers (Tacx), a power-meter-only setup, a second heart-rate strap, iPad, and older iPhones and iOS versions. A Mac emulator for FTMS, FE-C, Cycling Power and Heart Rate with fault modes would cover the protocols; `ReplayTrainer` (`-replay`) is the start of it.

## Still to do

### Validation
- [ ] A 60-minute ERG ride with zero control-point timeouts or trainer silence.
- [ ] Reconnect after a force-quit, after an iPhone reboot, and after a trainer drop mid-ride.
- [ ] The background ride test: Control Center for 30 s, another app for 60 s, no reconnect, targets back in under 1 s.
- [ ] The 10-minute release, and a 2-hour soak (debug builds log the memory footprint every minute).
- [ ] An ERG ride with the PiP card up; the Click V2 through long idle gaps, with PiP, and once the left pod's unlock expires.
- [ ] In app mode: the home indicator and edge swipes during a workout, no zoom or long-press menu, landscape layout, and an iPad with a keyboard.

### Needs the paid Apple Developer Program (US$99/year)
- [ ] Switch on the https sign-in callback. This needs the `webcredentials` entitlement and the site listing EZ BLE's app ID in its `apple-app-site-association` file. Google sign-in depends on it.
- [ ] TestFlight beta, then the App Store.
- [ ] Optionally, Apple's default-browser entitlement. It would allow service workers, and so offline start, on every site.

### Offline start: decided to skip for now
A WKWebView runs service workers only for App-Bound Domains, or with the default-browser entitlement. App-Bound Domains would switch off script injection, and with it Web Bluetooth, on every other site. So suffer.online works online only for now; a cold start without network shows a native retry screen. Revisit with the default-browser entitlement.

### App Store submission
- [ ] Permissions: Bluetooth and Add to Photos only. Privacy manifest and privacy label.
- [ ] App Review notes: why the `audio` background mode is there (automatic PiP, no sound); how browsing other sites stays safe; how to try it without hardware.
- [ ] App icon, listing, age rating 16+.
- [ ] TestFlight beta: 20+ riders, 100+ workouts, zero native crashes in the final week.

### Ideas
- Remember per device which reads timed out, and fail them immediately next time.
- Standalone cadence sensors (Speed & Cadence, 0x1816), if web apps want them.
- A native "Show all devices" option in the chooser.

## Three modes (Stage 1, December 2026)

EZ BLE has three modes: Browse, Dev and Ride, picked from the ⋯ menu. The full plan is in the "EZ BLE three modes plan" doc.
- **Data:** each mode has its own website data store. Ride keeps the default store, so existing suffer.online logins stay. Saved devices are scoped per mode; Ride uses the bare origin as before, so existing grants carry over.
- **Browse:** asks per site before Bluetooth (Allow, Allow once, Don't allow), managed in Settings. Dev and Ride don't ask.
- **Web views:** each mode's web view is created on first use and released when you switch away, except Ride during a workout.
- **Launch:** a first-launch chooser for new installs, then the default from Settings → Open in. Existing installs default to Ride, or to Browse if suffer.online at launch was turned off.
- **Ride's website:** chosen by the rider the first time Ride opens (suffer.online is a suggestion, not the default) and changed in Settings. People who already rode suffer.online keep it. Only that website gets Bluetooth in Ride.
- **Ride's website in Browse and Dev:** loads normally, with an "Open in Ride" banner.
- **Scope:** Ride PiP is Ride only; the Zwift Click V2 virtual remote is offered in every mode.
- Leaving Ride (the round exit button) goes straight back to Browse.
- [x] Verified on the iPhone 17 Pro with UI tests: the chooser, switching every way, Dev's Scanner, leaving Ride to Browse, Settings, the Browse prompt with Allow once (nothing saved), Ride still logged in with the trainer connected, Ride PiP, and the text-field crash regression.
- [x] Stage 2, the Dev tools drawer: the DEV badge opens a half-height drawer.
  - **Inspector:** every page call with names, bytes, timings and errors, plus notifications and native events.
  - **Scanner:** a drawer tab, no longer a full page.
  - **Console:** console output, errors and a JS command line, from a native script; no third-party code.
  - **Network:** fetch and XHR requests.
  - **Site:** user agent, saved devices with Forget, clearing the site's data.
  - Logs export through the share sheet. Recording runs only in Dev.
  - Verified with DevToolsTests on the iPhone.
- [x] Stage 3, the better Scanner. It runs on the shared `BluetoothCore`; the separate `CBCentralManager` is gone.
  - **Core additions:** descriptors, live RSSI, connectable and service data in advertisements, and link queries.
  - **Shared links:** a link a page opened is never closed by the Scanner, and devices a page holds show as Live.
  - **Features:** search by service, a minimum-signal filter, decoded advertisements, the RSSI graph, plain readings of standard characteristics, descriptors, numeric write formats with a write-type choice, and session export.
  - Verified with ScannerTests against a real device.
- [ ] Not yet checked with hardware: opening the trainer in the Scanner while a page is riding with it (the page must stay connected).
- [x] Stage 4a, virtual devices (fake adapter): a Virtual tab in the drawer and a "virtual devices only" switch for Dev.
  - **Devices:** presets (HR strap, FTMS trainer with control-point answers, power meter, battery) or JSON; values change only when set.
  - **Faults:** fail the next connect, read or write; latency; disconnect.
  - **Page API:** `EZBLE.virtual` (enable, add, list, setValue, fault, remove), Dev only.
  - Verified end to end on the iPhone with Google's notifications sample: the page paired with a virtual strap and got a pushed value.
- [x] Stage 4b, the iPhone as a real peripheral: "Advertise from this iPhone" on any virtual device.
  - **How it works:** a CBPeripheralManager GATT server answers reads from the device's current values, takes writes (an FTMS control point replies), notifies subscribers when a value changes, and applies faults.
  - **What iOS leaves out:** reserved services (Device Information, Battery, GAP, GATT) aren't published, because iOS serves its own. It advertises only in the foreground.
  - **Verified with `Tools/CentralProbe` on a Mac:** it found "Virtual HR strap", connected and subscribed, got 140 bpm, then 99 bpm when it was set on the iPhone.

## App Store 1.0 (December 2026)

Decided: free, Utilities, iPhone only, bundle ID `com.stevonko.ezble`, TestFlight first. Privacy and support pages are on GitHub Pages (`docs/`). The icon is the Velodrome (source `AppStore/icon.svg`). The listing and review notes are in `AppStore/listing.md`.
- [x] Version 1.0, iPhone only, privacy manifest (UserDefaults CA92.1, no tracking, no data collected), `ITSAppUsesNonExemptEncryption` = NO, Utilities category, app icon.
- [ ] The paid Developer Program team in Xcode; switch `DEVELOPMENT_TEAM` to it.
- [ ] App record in App Store Connect; GitHub Pages on (main, /docs).
- [ ] The suffer.online developer's written OK, and a reviewer account if suffer.online needs one.
- [ ] Archive, upload, TestFlight on the iPhone; 6.9" screenshots; submit.
