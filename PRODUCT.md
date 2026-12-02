# Product

<!-- impeccable:product-schema 1 -->

## Platform

ios

## Users

Anyone on iPhone or iPad who needs Web Bluetooth, which Safari doesn't provide: people using sites that talk to
Bluetooth devices (fitness trainers, heart-rate straps, sensors, maker hardware) and developers building those
sites. The flagship case is indoor cyclists riding suffer.online with a smart trainer and heart-rate strap, often
with the phone or iPad mounted on the bike, sweating, mid-interval, and not wanting to touch the screen.

## Product Purpose

EZ BLE is a Web Bluetooth browser for iOS. It opens any site and gives it `navigator.bluetooth`, bridged to the
device's Bluetooth, behaving like Chrome on the API surface sites use. For suffer.online it runs a dedicated
full-screen app mode so the web app feels like a native app. Success: a site written for Chrome's Web Bluetooth
works unchanged, and a rider opens the app and is riding with trainer and strap connected without tapping anything.

## Positioning

Against Bluefy and WebBLE, the current iOS options, EZ BLE's difference is the combination of:
- a full-screen suffer.online mode with no browser chrome and no stray swipe out mid-workout;
- zero-tap reconnect of saved devices on every launch;
- trainers fully controlled in ERG, including Decathlon Van Rysel, which Bluefy can't control;
- Chrome-exact Web Bluetooth (spec-faithful API and errors, per-site device permissions, a native Bluetooth log
  sites can read through `window.EZBLE`).

## Operating Context

- Riding: device on a bike mount or stand, landscape or portrait, often at arm's length; sessions of 20 min to 2 h;
  music playing alongside; short trips to Control Center or another app mid-ride.
- Browsing: a normal browser tab with an address bar for other Web Bluetooth sites.
- Scanner: a native BLE inspector (scan, connect, read, write, notify) for checking devices directly.
- Pairing happens in a native device list sheet over the page, picked with one tap; after that devices reconnect
  on their own.
- The web app (suffer.online) is a separate product by another developer, updated independently; EZ BLE talks to it
  only through standard web APIs plus the `window.EZBLE` hooks.

## Capabilities and Constraints

- Native SwiftUI app; web content in WKWebView (WebKit, required on iOS); Bluetooth through CoreBluetooth on its own
  queue; iOS 17.4 minimum; iPhone and iPad, single window.
- Two web views: a full-screen app-mode view for suffer.online and a browsing view for other sites. suffer.online
  links always open in app mode.
- Implemented: Web Bluetooth (requestDevice, getDevices, GATT, notifications, writes, watchAdvertisements, forget,
  availability), native device chooser, saved per-site devices with stable ids and advertising fingerprints,
  screen wake lock, file sharing and downloads through the share sheet, link routing to sheets/apps, crash reload,
  background Bluetooth (bluetooth-central only), beeps over music, workout file import types.
- Terminology: "app mode" (full-screen suffer.online), "browser" (address-bar view), "Scanner" (native BLE tool),
  "device list"/"chooser" (pairing sheet), "grant" (a device a site may use).
- Undecided or blocked: offline start (App-Bound Domains would disable Web Bluetooth on other sites; revisit with
  Apple's default-browser entitlement); Google and https Strava sign-in (need the paid Apple Developer Program and
  suffer.online's AASA entry); App Store listing, icon and age rating.
- Status and open work: PLAN.md.

## Brand Commitments

- Name: EZ BLE (display name "EZ BLE", user agent token `EZBLE/<version>`).
- Its own brand, openly built for suffer.online: the best way to ride suffer.online on iOS, while remaining a
  general Web Bluetooth browser.
- No logo or icon exists yet.

## Evidence on Hand

- Verified on an iPhone 17 Pro with a Decathlon Van Rysel (VANRYSEL-HT-f695) and a Garmin Fenix 7: ERG targets
  acknowledged in 57–165 ms with no stalls after the read-quirk fix; zero-tap reconnect at launch; cold start to
  suffer.online loaded in 460 ms.
- Ride logs and the Van Rysel 0x2ACC finding are summarised in PLAN.md.
- No users, testimonials, ratings or press yet; none may be invented.

## Product Principles

1. Sites written for Chrome must work unchanged; match Chrome's behaviour before adding anything of our own.
2. During a ride, nothing native may get in the way: no browser chrome, no stray exits, no prompts that block the
   screen.
3. Native UI appears only where the web can't do the job (pairing, sign-in, sharing, links), and always as a sheet
   over the page.
4. Never guess on the rider's behalf with hardware: one tap to pick a device, never auto-pick between look-alikes.
5. Be honest in logs and errors: real CoreBluetooth codes and timings, available to the site's developer.

## Accessibility & Inclusion

- Glanceable at a distance and usable with sweaty hands while riding: large touch targets (44 pt minimum),
  nothing that needs precise taps near screen edges or corners.
- Respect system light/dark appearance (suffer.online's theme follows the phone).
