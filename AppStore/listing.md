# EZ BLE: App Store listing (1.0.2)

Paste these into App Store Connect. Character limits are in brackets.

## App information
- **Name** [30]: EZ BLE
- **Subtitle** [30]: Web Bluetooth browser
- **Category:** Utilities. Secondary (optional): Health & Fitness.
- **Price:** Free. No in-app purchases.
- **Privacy policy URL:** https://feherstefan.github.io/ezble/privacy
- **Support URL:** https://feherstefan.github.io/ezble/support
- **Marketing URL** (optional): https://github.com/feherstefan/ezble
- **Copyright:** 2026 feherstefan

## Promotional text [170]
Web Bluetooth on iPhone: pair your smart trainer, heart-rate strap or power meter with web apps that only worked in Chrome until now.

## Description [4000]
EZ BLE is a web browser for iPhone with Web Bluetooth built in. Websites written for Chrome's Web Bluetooth can now connect to your smart trainer, heart-rate strap, power meter, handlebar remote and other Bluetooth Low Energy devices on iPhone, unchanged.

THREE MODES
• Browse: an everyday browser. A site asks before it can use your Bluetooth devices, and you choose Allow, Allow once or Don't allow.
• Ride: the website you choose, full screen, built for indoor workouts. EZ BLE asks which one the first time. Your trainer reconnects without a tap. A stray swipe can't end a workout. When you switch apps mid-ride, a picture-in-picture card keeps showing your power, cadence and heart rate.
• Dev: tools for people building Bluetooth devices and Web Bluetooth apps:
  – a live inspector of every Bluetooth call a page makes, with bytes and timings;
  – the page's console and network requests;
  – a Bluetooth scanner with decoded advertisements, a signal graph and descriptors;
  – virtual devices for testing without hardware, which the iPhone can also advertise as a real Bluetooth device.

BUILT FOR LONG RIDES
• Each device gets an operation queue with timeouts, so a silent device can't freeze the page.
• Saved devices reconnect at launch, with no picker.
• Bluetooth stays connected when you leave the app during a workout.
• The screen stays awake while a workout runs.

HANDLEBAR REMOTES
OpenBikeControl remotes work through Web Bluetooth. Zwift Click V2 controllers connect too: EZ BLE offers them to websites as an OpenBikeControl remote.

PRIVATE BY DESIGN
No accounts, no analytics, no tracking. EZ BLE only loads the sites you open. Each mode keeps its own website data, and saved devices are kept per site.

Open source (MIT). EZ BLE isn't affiliated with Zwift or Apple. Zwift and Zwift Click are trademarks of Zwift, Inc.

## Keywords [100, comma-separated, no spaces needed]
web bluetooth,ble,browser,smart trainer,ftms,heart rate,power meter,cycling,indoor,scanner,gatt

## What's new (1.0)
First release.

## What's new (1.0.1)
Security and reliability fixes:
• "Allow once" now lasts only for that visit, and resetting a site in Settings also removes its saved devices.
• Zwift Click controllers pair with EZ BLE, so only your own controllers reconnect.
• Sites can only reach the Bluetooth services they asked for.

## What's new (1.0.2)
• Ride now opens the website you choose. It asks the first time, and you can change it in Settings. If you've paired a device on suffer.online, it stays your Ride website.
• Pages fill the screen down to the bottom edge. The white strip under them is gone.
• In Ride, only the website you chose can use Bluetooth.

## Age rating
Answer the questionnaire honestly. The one "yes" is **Unrestricted Web Access** (EZ BLE is a browser), which sets the rating the way it does for other browsers. Everything else is "None".

## App privacy (nutrition label)
**Data Not Collected.** EZ BLE itself collects nothing. Websites opened in it, including the one chosen for Ride, are third parties with their own policies (see the privacy policy).

## Screenshots
Two sets with the same seven images, in this order. Upload the one for the size App Store Connect shows:
- `AppStore/screenshots/6.9/`: 1320 × 2868, the large-display iPhones (Pro Max). Scaled up from the 6.3" captures.
- `AppStore/screenshots/6.3/`: 1206 × 2622, "iPhone with Dynamic Island, medium display". The original captures.

1. `1-ride.png`: Ride with suffer.online, full screen. [RETAKE for 1.0.2: it shows the dark bands above and below the page.]
2. `2-pair-a-device.png`: the device chooser with a real trainer.
3. `3-picture-in-picture.png`: Ride's picture-in-picture over another app.
4. `4-inspector.png`: Dev tools, the Bluetooth inspector with live notifications.
5. `5-scanner-device.png`: the Scanner, a trainer with its signal graph.
6. `6-virtual-devices.png`: virtual devices.
7. `7-modes.png`: the mode chooser. [RETAKE for 1.0.2: it still describes Ride as "suffer.online full screen".]

Taken on an iPhone 17 Pro with real devices (`EZBLEUITests/ScreenshotTests.swift`).

## Header asset
`AppStore/header-3840x1646.png` (source `AppStore/header.svg`): the icon's velodrome as a full track, with one rider on the sprinters' line. No text, so nothing breaks when the store overlays its own.

## App Review notes
EZ BLE is a WebKit browser that adds the standard Web Bluetooth API (navigator.bluetooth) to secure web pages, backed by CoreBluetooth, like Bluefy and WebBLE. It has three modes, switched from the ⋯ menu (top right).

How to try it without any Bluetooth hardware:
1. Open the ⋯ menu → Dev.
2. Tap the DEV badge (top left) to open the tools drawer, choose the Virtual tab, tap Add → Heart-rate strap, and turn on "Virtual devices only".
3. Close the drawer, open https://googlechrome.github.io/samples/web-bluetooth/notifications.html, type heart_rate and heart_rate_measurement in the two fields, and tap Start notifications. Pick "Virtual HR strap" in the device list.
4. Back in the Virtual tab, open the strap, change the heart-rate value and tap "Set & notify". The page shows the new value.

Background modes:
- bluetooth-central: keeps a smart trainer connected when the rider briefly leaves the app during a workout in Ride mode, so the trainer doesn't lose its resistance setting.
- audio: required by iOS to start picture-in-picture automatically. EZ BLE shows a silent card with live power, cadence and heart rate when the rider leaves mid-workout. It never plays audio in the background. The card can be turned off in Settings.

Ride mode opens one website full screen. The first time, it asks which: type any https address, or tap the suggestion, suffer.online, an indoor-cycling web app by another developer. The small round button at the top goes back to Browse, and Settings → Ride → Website changes the choice. In Ride, only the chosen website can use Bluetooth; choosing it replaces the per-site question Browse asks. [TO CONFIRM before submitting: the suffer.online developer's written OK to be suggested, and whether a reviewer can try it without an account, or a demo account to put here.]

Bluetooth is used only when a page requests a device and the user picks one in EZ BLE's chooser, or in Dev mode's tools. In Browse mode each site must be allowed first.
