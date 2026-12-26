# EZ BLE

**A fast, native iOS browser with Web Bluetooth, built for indoor cycling web apps.**

Safari on iPhone and iPad has no Web Bluetooth, so web apps that talk to smart trainers, heart-rate straps and power meters don't work on iOS. EZ BLE is a small SwiftUI browser that adds `navigator.bluetooth` to every secure page, backed by CoreBluetooth. Web apps written for Chrome's Web Bluetooth run unchanged.

It was built alongside [suffer.online](https://suffer.online), an indoor-cycling workout app, and gives it a full-screen "app mode". Any other HTTPS site gets Web Bluetooth too.

- iOS 17.4 or later, iPhone and iPad
- Swift and SwiftUI, no third-party dependencies
- Status: beta, installed from Xcode. Not on the App Store yet.

## Videos

| Promo (75 s) | For web developers (2 min) |
|---|---|
| [![EZ BLE promo video](docs/media/ezble-promo.jpg)](docs/media/ezble-promo.mp4) | [![EZ BLE developer demo video](docs/media/ezble-dev-demo.jpg)](docs/media/ezble-dev-demo.mp4) |
| ▶ [Watch the promo](docs/media/ezble-promo.mp4): app mode, pairing, ERG, reconnect, picture-in-picture | ▶ [Watch the developer demo](docs/media/ezble-dev-demo.mp4): how the bridge works, detecting EZ BLE, grants, errors, the native log |

Both are 1080p with captions. They're built in code from the app's design system; see [`video/`](video/README.md).

---

## Contents

- [Videos](#videos)
- [Features](#features)
- [Build and run](#build-and-run)
- [Using EZ BLE](#using-ez-ble)
- [For web developers](#for-web-developers)
- [How it works](#how-it-works)
- [Privacy and security](#privacy-and-security)
- [Debugging and testing](#debugging-and-testing)
- [Project layout](#project-layout)
- [Documentation](#documentation)
- [Acknowledgements](#acknowledgements)
- [Trademarks](#trademarks)
- [License](#license)

---

## Features

**Three modes**, picked from the ⋯ menu. Each keeps its own logins, cookies, history and saved devices:

| Mode | For | Web Bluetooth |
|---|---|---|
| **Browse** | Everyday browsing | Asks once per site: Allow, Allow once or Don't allow (change it in Settings) |
| **Dev** | Building BLE devices and Web Bluetooth apps: the browser plus a tools drawer (Bluetooth inspector, Scanner, console, network, site), and Web Inspector in release builds | Allowed without asking |
| **Ride** | One website you choose, full screen | Allowed without asking, for that website only |

A new install opens on a chooser with the three modes; after that, EZ BLE opens in the mode set in **Settings → Open in**.

**Web Bluetooth for any secure site**
- `requestDevice()` with filters, `optionalServices` and `acceptAllDevices`, shown as a native device chooser.
- GATT: services, characteristics, `readValue`, `writeValueWithResponse` / `WithoutResponse`, notifications and indications.
- `getDevices()`, `watchAdvertisements()`, `forget()`, `getAvailability()` and the `availabilitychanged` event.
- Per-site permissions, as in Chrome: a site only sees the devices it was given, and `device.id` stays the same across launches. That lets a web app reconnect to the trainer it used last time without asking again.
- Errors are raised as the same `DOMException` names Chrome uses (`NotFoundError`, `NetworkError`, `NotSupportedError`…), so existing error handling keeps working.

**Built for long rides**
- A GATT queue per device, with timeouts: discovery 5 s, notifications 3 s, everything else 10 s. A device that stops answering can't stall the page.
- Connect deadlines (5–8 s) and automatic re-discovery when a device's iOS identifier changes after a reboot.
- Background Bluetooth: links stay up when you leave the app mid-workout. Events received in the background are held and delivered on return, keeping only the latest value per characteristic.
- Screen Wake Lock (`navigator.wakeLock`) backed by the app, so the screen stays on during a workout.

**Ride: one website in app mode**
- The first time you open Ride, it asks which website to use. suffer.online is suggested; any HTTPS site works. Change it in **Settings → Ride → Website**.
- Full screen and edge to edge, with no browser chrome. During a workout the home indicator hides and edge swipes are deferred, so a stray swipe can't end the ride.
- Opening that website in Browse or Dev shows an "Open in Ride" banner.
- Sign-in pages, files, the share sheet and external links each open in the right native UI.
- The page reloads itself if its web process crashes.

**Ride picture-in-picture**
- Leave EZ BLE mid-ride and a floating card keeps showing power, cadence, heart rate, ride time and the last ERG target.
- The card's numbers are decoded natively from FTMS Indoor Bike Data, Cycling Power and Heart Rate, so they stay live while the web app is paused in the background. The card says so.

**Handlebar remotes**
- [OpenBikeControl](https://github.com/OpenBikeControl/openbikecontrol-protocol) remotes work through Web Bluetooth like any other device.
- **Zwift Click V2:** EZ BLE talks to the Click natively and offers web pages a virtual OpenBikeControl remote called "Zwift Click V2". Any OpenBikeControl-aware web app can use it, including suffer.online's Handlebar buttons.

**Native Scanner**
- A Bluetooth scanner for debugging devices: advertisements, RSSI, services, characteristics, read / write (hex or text) and notifications, with a value log.

---

## Build and run

You need a Mac with Xcode 16 or later and an iPhone or iPad. The Simulator has no Bluetooth.

1. Clone the repository and open `EZBLE.xcodeproj`.
2. Select the **EZBLE** target → **Signing & Capabilities**:
   - Choose your own **Team**. A free Apple ID works for running on your own device.
   - Change the **Bundle Identifier** (`com.stevonko.ezble`) to one of your own, for example `com.yourname.ezble`.
3. Connect your device, select it as the run destination and press **⌘R**.
4. The first time, trust the developer certificate on the device: **Settings → General → VPN & Device Management**. Developer Mode must also be on (**Settings → Privacy & Security → Developer Mode**).

From the command line:

```bash
xcodebuild -project EZBLE.xcodeproj -scheme EZBLE -destination 'id=<device-udid>' -allowProvisioningUpdates build
```

Apps signed with a free Apple ID stop launching after 7 days; rebuild to refresh.

---

## Using EZ BLE

**Modes.** The ⋯ menu lists Browse, Dev and Ride (the current one ticked) and Settings. In Ride, the small round button in the safe area goes straight back to Browse. Switching away from a mode closes its page; it reloads when you come back. Ride stays open during a workout.

**Browse and Dev.** Type an address or a search in the address bar. In Dev, the **DEV** badge beside the address bar opens the **tools drawer** for the page you're on. It opens at half height, so the page stays usable above it, and drags up to full height:
- **Inspector:** a live log of every Web Bluetooth call the page makes (`requestDevice`, connect, discovery, reads, writes, notifications), with device and characteristic names, bytes in hex, timings and errors, plus native events such as scans and ATT operations.
- **Scanner:** nearby BLE devices, on the same Bluetooth core pages use, so opening a device never drops a page's connection; devices a page is connected to show as Live.
  - **Finding devices:** search by name, UUID, maker or advertised service, and filter by signal strength or connectable only.
  - **Device screen:** decoded advertisement (manufacturer payload, service data, TX power), a live signal graph for the last minute, max write size, and export of the whole session.
  - **Characteristics:** plain readings of standard ones (battery, heart rate, power, cadence), descriptors, notifications, and writes as hex, text or little-endian numbers (UInt8 to Float32), with or without response.
- **Virtual:** fake Bluetooth devices for testing web apps without hardware. With **Virtual devices only** on, pages in Dev see only these devices (no radio, the same every time).
  - **Adding devices:** presets (heart-rate strap, smart trainer with an FTMS control point that answers commands, power meter, battery sensor) or a JSON description.
  - **Controlling them:** set any value, and notify if the page subscribed. Inject faults (fail the next connect, read or write; add latency; drop the connection) to test error handling.
  - **In the Inspector:** virtual traffic is marked.
  - **Advertise from this iPhone:** any virtual device can be served over real Bluetooth, so other phones, computers and apps can find it, connect, read, write and subscribe. Values you set reach subscribers, and faults apply. iOS limits it:
    - only the name and service UUIDs are advertised, with no manufacturer data;
    - it advertises only while EZ BLE is on screen;
    - Device Information and Battery are left out, because iOS serves its own.
- **Console:** the page's console output, uncaught errors and unhandled rejections, and a command line that runs JavaScript in the page.
- **Network:** the page's `fetch` and XHR requests, with status and duration.
- **Site:** the address, the user agent, the devices this site may use in Dev (Forget), and clearing the site's Dev data.

Each log can be cleared or exported through the share sheet.

**Settings.** Where EZ BLE opens, which sites may use Bluetooth in Browse (swipe a site to reset it), the website Ride opens, and Ride picture-in-picture.

**Pairing.** When a page asks for a device, EZ BLE shows a chooser. Live devices are listed first, then the ones you used most recently, then the strongest signals; rows never jump while you're choosing.

**Ride.** The website you picked opens full screen. If it sends you to another site, for example to sign in, a bar at the top brings you back; that other site can't use Bluetooth. The round button that goes back to Browse is hidden while a workout runs (while the page holds a wake lock).

**Ride PiP.** Start a workout, then go to the Home Screen: the card floats out on its own. Return to EZ BLE and it goes away.

**Zwift Click V2.** Close Zwift and Zwift Companion first, because the Click accepts one app at a time. Switch both controllers on, then pair **Zwift Click V2** in the web app (in suffer.online: Handlebar buttons → Pair). The LEDs go dark once connected; that's normal.

| Click V2 button | OpenBikeControl action |
|---|---|
| B, or ↑ (left) | Harder |
| +, or ↓ (left) | Easier |
| A, or → (left) | Next |
| Z, or ← (left) | Previous |
| Y | Pause / resume |
| − (left) | ERG on / off |

The right controller always works. The left controller's buttons only send presses while an unlock granted by Zwift's servers is valid (renewed when the Zwift app uses the Click). EZ BLE doesn't sign in to Zwift, so the left buttons stop working once that unlock expires. The left controller still has to be on, because it carries the pair's connection.

---

## For web developers

EZ BLE implements the standard [Web Bluetooth API](https://webbluetoothcg.github.io/web-bluetooth/). Code written for Chrome needs no changes. A few EZ BLE specifics:

### Detecting EZ BLE

The user agent ends with `EZBLE/<version>`. For more detail, use `window.EZBLE`:

```js
if (window.EZBLE) {
  await EZBLE.ready;                 // resolves once the native side has answered
  console.log(EZBLE.app, EZBLE.bridge); // app version, bridge protocol version
}
```

| Member | What it does |
|---|---|
| `EZBLE.app`, `EZBLE.bridge` | App version and bridge protocol version (`null` until `ready` resolves) |
| `EZBLE.ready` | A promise that resolves once the versions are known |
| `EZBLE.onLog(fn)` | Subscribes to the native Bluetooth log (connects, GATT timings, errors), with backlog; returns an unsubscribe function |
| `EZBLE.logs()` | The log entries received so far |
| `EZBLE.setEdgeToEdge(true)` | Draws the page edge to edge in app mode. Call it once your layout pads with `env(safe-area-inset-*)` |
| `EZBLE.openSettings()` | Opens EZ BLE's page in iOS Settings while Bluetooth permission is denied (otherwise it rejects with `NotAllowedError`) |
| `EZBLE.virtual` | Dev mode only: drive virtual devices from a test script (below) |

### Virtual devices from JavaScript (Dev mode)

Automated tests can run against virtual devices instead of hardware:

```js
await EZBLE.virtual.enable(true); // this page now sees only virtual devices, until it navigates
const id = await EZBLE.virtual.add({
  name: 'Test HR',
  services: [{ uuid: '180d', characteristics: [
    { uuid: '2a37', properties: ['notify'], value: '00 50' } // 80 bpm
  ]}]
});
// …the page pairs with "Test HR" through requestDevice() as usual…
await EZBLE.virtual.setValue(id, 'heart_rate', 'heart_rate_measurement', [0, 99]); // notifies 99 bpm
await EZBLE.virtual.fault(id, { failNextRead: true, latencyMs: 200 });
await EZBLE.virtual.fault(id, { disconnect: true });
await EZBLE.virtual.remove(id);
await EZBLE.virtual.enable(false);
```

| Method | What it does |
|---|---|
| `enable(on)` | Turns "virtual devices only" on or off for this page until it navigates. The saved setting is the switch in the Virtual tab, which pages can't change |
| `add(description)` | Adds a device and resolves with its id. Up to 16 per site, 64 KB each. The description takes UUIDs (16-bit, 32-bit or 128-bit) and hex values. Properties: `read`, `write`, `writeWithoutResponse`, `notify`, `indicate` |
| `list()` | Lists the devices this site added and those made in the Virtual tab, with `id`, `name` and `connected` |
| `setValue(id, service, characteristic, value)` | Sets a value, given as bytes, a typed array, an `ArrayBuffer` or hex, and notifies if subscribed |
| `fault(id, options)` | `failNextConnect`, `failNextRead`, `failNextWrite` (once each), `latencyMs`, `disconnect: true` |
| `remove(id)` | Removes a device |

Virtual devices are saved between launches; their values reset to the description. A site can only see and control the devices it added and the ones made in the Virtual tab. Outside Dev, these calls reject with `NotSupportedError`.

### Differences from Chrome
- Only **secure top-level pages** get Bluetooth: HTTPS, or `http://localhost`. Iframes don't get `navigator.bluetooth`, and plain-HTTP pages are refused with `SecurityError`.
- `requestDevice()` doesn't need a user gesture.
- In Browse mode, the first `requestDevice()` from a site asks the rider first. "Don't allow" rejects with `NotAllowedError`, and `getDevices()` then returns an empty list. A device picked after "Allow once" is only available for that visit; resetting a site in Settings also removes its saved devices.
- Descriptors aren't supported (`getDescriptor()` rejects with `NotSupportedError`).
- `navigator.wakeLock` is provided by the app and works without a gesture. It's released when the page is hidden, as the spec requires.
- `navigator.share()` / `canShare()` accept files and open the iOS share sheet.
- While the app is in the background, notifications are held and only the latest value per characteristic is delivered on return.
- A device that needs pairing (encryption) triggers the iOS pairing prompt on first access.

---

## How it works

```
 web page ──► WebBluetoothPolyfill (JS, injected at document start)
                 │  window.webkit.messageHandlers.ezble  (request / reply)
                 ▼
          WebBluetoothBridge  ── per-site grants, device chooser, wake lock, share
                 │
                 ▼
           BluetoothCore  ── one CBCentralManager, shared scan, GATT queue per device,
                 │            timeouts, error mapping, background event holding
                 ├──► CoreBluetooth ──► trainers, straps, remotes
                 ├──► LiveTelemetry ──► RidePiP (sample-buffer picture-in-picture)
                 └──► VirtualRemote ──► Zwift Click V2 pods (ZwiftClick.swift)
```

- **Polyfill → bridge.** Each call is a message to a `WKScriptMessageHandlerWithReply`. Events going the other way (notifications, disconnects, advertisements) are batched to the page at most every ~16 ms.
- **One core for all web views.** The browser and app mode share one `CBCentralManager` and one link per peripheral.
- **Grants.** A grant gives a site an opaque device id that maps to a CoreBluetooth identifier and a fingerprint: name, services and company ID. Grants are saved in `UserDefaults`. When iOS changes a device's identifier, the fingerprint finds the device again.
- **Virtual remote.** `BluetoothCore` routes one fixed identifier to `VirtualRemote`. It shows up in the chooser whenever a Click pod advertises, and answers GATT calls as an OpenBikeControl remote. The Click session itself handles the handshake, keepalives, the idle reboot and decoding the button bitmap.

---

## Privacy and security

- **No accounts, analytics or servers of its own.** EZ BLE only loads the sites you open. Device lists and logs stay on the device.
- **Permissions:** Bluetooth (asked the first time a page requests a device, not at launch) and Add to Photos (only when a page saves an image).
- **Background modes:**
  - `bluetooth-central` keeps workout links up when you leave the app.
  - `audio` is needed by iOS to start picture-in-picture automatically. EZ BLE plays no sound in the background; turn the card off in ⋯ → Ride picture-in-picture.
- **Bridge hardening:** every message is checked to come from this web view's main frame, with an HTTPS (or localhost) origin. Devices are granted per origin and never shared between sites.
- **Debug-only code:** Web Inspector, the console mirror and the demo modes are compiled into Debug builds only (`#if DEBUG`).

Found a security problem? Please report it privately through GitHub's **Report a vulnerability** (Security tab) rather than in a public issue.

---

## Debugging and testing

**Native log.** Debug builds write a line for every Bluetooth event to stderr:

```bash
xcrun devicectl device process launch --console --terminate-existing --device <udid> com.stevonko.ezble
```

The same log is available to the page through `EZBLE.onLog()`.

**Launch arguments** (all but `-startMode` exist in Debug builds only):

| Argument | Effect |
|---|---|
| `-design-demo` | Walks the native screens in light and dark, saving screenshots to the app's Documents/design |
| `-replay` | Replaces Bluetooth in app mode with a simulated FTMS trainer |
| `-pip-demo` | Feeds a synthetic ride into the PiP card |
| `-startMode browse\|dev\|ride` | Starts in that mode, without changing the saved default |
| `-firstLaunch` | Shows the first-launch mode chooser; the pick isn't saved |
| `-openURL <url>` | Opens that page in Browse or Dev |

**UI tests** (`EZBLEUITests`) run on a real device. `BrowserSearchCrashTests` covers a regression from tapping a page's text fields; `RidePiPTests` checks that the card floats when you go to the Home Screen.

```bash
xcodebuild test -project EZBLE.xcodeproj -scheme EZBLE -destination 'id=<device-udid>'
```

**Fake devices on a Mac.** Two small Mac apps act as Bluetooth peripherals, so features can be tested without hardware:

- `Tools/MockButtons`: an OpenBikeControl handlebar remote.
- `Tools/MockClick`: a Zwift Click V2 pod (found by name, since macOS can't advertise Zwift's company ID).
- `Tools/CentralProbe`: the other side of **Advertise from this iPhone**. It finds a device by name, connects, reads every characteristic, subscribes and logs what arrives: `open Tools/CentralProbe/build/CentralProbe.app --stdout /tmp/probe.log --args "Virtual HR strap" 300`.

Each has a README. You drive them by appending commands to a file, for example `echo "tap B" >> /tmp/mockclick.cmd`.

---

## Project layout

| Path | What's there |
|---|---|
| `EZBLE/EZBLEApp.swift` | App entry; audio session, launch timing |
| `EZBLE/VirtualPeripheral.swift` | Dev: the iPhone advertises a virtual device as a real Bluetooth peripheral |
| `EZBLE/VirtualDevices.swift` | Dev's fake adapter: virtual devices, presets, JSON, faults, the Virtual tab |
| `EZBLE/DevTools.swift` | Dev's tools drawer: the Bluetooth inspector, console and network capture, site tools |
| `EZBLE/Modes.swift` | The three modes, the mode controller, first-launch chooser, Settings, site permissions |
| `EZBLE/BrowserView.swift` | The browser of Browse and Dev: address bar, ⋯ menu, device chooser UI |
| `EZBLE/RideSite.swift` | The website Ride opens: the setting and the screen that asks for it |
| `EZBLE/AppModeView.swift` | Ride's app mode, web view factory, root view |
| `EZBLE/WebBluetoothPolyfill.swift` | The injected JavaScript: `navigator.bluetooth`, `wakeLock`, `share`, `window.EZBLE` |
| `EZBLE/WebBluetoothBridge.swift` | Message handler, per-site grants, device chooser model |
| `EZBLE/BluetoothCore.swift` | CoreBluetooth: scanning, connections, GATT queue, timeouts, errors |
| `EZBLE/WebPlatform.swift` | Link routing, sign-in, downloads, share sheet, legal pages |
| `EZBLE/Lifecycle.swift` | Background and foreground handling, launch timeline, memory monitor |
| `EZBLE/Telemetry.swift` | Native decoding of power, cadence, heart rate and ERG targets |
| `EZBLE/RidePiP.swift` | The picture-in-picture ride card |
| `EZBLE/ZwiftClick.swift` | Zwift Click V2 session and the virtual OpenBikeControl remote |
| `EZBLE/ScanView.swift`, `PeripheralView.swift`, `CharacteristicView.swift`, `BLEManager.swift`, `PeripheralSession.swift` | The Scanner, a tab of Dev's tools drawer |
| `EZBLE/Track.swift` | Design tokens and shared components ("Velodrome Lines") |
| `EZBLE/ReplayTrainer.swift`, `DesignDemo.swift` | Debug-only test modes |
| `EZBLEUITests/` | UI tests that run on a real device |
| `Tools/` | Mac fake devices for testing |
| `video/` | Promo and developer videos (Remotion), see `video/README.md` |

---

## Documentation

- [`PLAN.md`](PLAN.md): the roadmap and status, phase by phase, with what was verified on real hardware.
- [`PRODUCT.md`](PRODUCT.md): who EZ BLE is for, and the product principles.
- [`DESIGN.md`](DESIGN.md): the "Velodrome Lines" design system: colour as state, lap-board numerals, components.
- [`video/README.md`](video/README.md): how the videos are built and rendered.

---

## Acknowledgements

- [zwiftboard](https://github.com/thomaschampagne/zwiftboard) (MIT): its documented Zwift Click V2 protocol notes (handshake, keepalive, idle reboot, button bitmap) are the basis of `ZwiftClick.swift`.
- [OpenBikeControl](https://github.com/OpenBikeControl/openbikecontrol-protocol) (MIT): the open handlebar-remote protocol EZ BLE speaks to web pages.
- [suffer.online](https://suffer.online): the web app EZ BLE was built with and for.

## Trademarks

EZ BLE is an independent project. It isn't affiliated with, endorsed or sponsored by Zwift, Apple, Garmin, Decathlon or suffer.online. Zwift and Zwift Click are trademarks of Zwift, Inc. Other names are trademarks of their respective owners and are used only to describe compatibility.

## License

EZ BLE is released under the [MIT License](LICENSE).

The trademarks above aren't covered by the license.
