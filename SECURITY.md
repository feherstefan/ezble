# Security Policy

## Supported versions

EZ BLE is one app, released through the App Store and TestFlight. Security fixes go into the latest version only.

| Version | Supported |
| ------- | --------- |
| 1.0.x (latest) | ✅ |
| Older TestFlight builds and development builds | ❌ (update to the latest) |

## Reporting a vulnerability

**Please report security problems privately, not in a public issue.**

Use GitHub's private reporting: [Report a vulnerability](https://github.com/feherstefan/ezble/security/advisories/new) (the **Security** tab of this repository). Please include:

- what an attacker can do, and in which mode (Browse, Dev or Ride);
- the steps or a page that shows it, and the iOS and EZ BLE versions (the App Store or TestFlight shows EZ BLE's);
- whether a real Bluetooth device is needed, and which.

### What to expect

EZ BLE is maintained by one person in their own time, so these are goals, not promises:

- **Within 7 days:** an answer saying the report arrived, and whether it's accepted as a security problem.
- **If accepted:** updates in the advisory at least every two weeks until it's fixed. Fixes ship in a new App Store version. The advisory is published after the fix is out, crediting you unless you'd rather not be named.
- **If declined:** an explanation why, for example that it's a problem in a website, in iOS or in a device's firmware rather than in EZ BLE. You're free to discuss it publicly after that.

There is no bug bounty.

## What counts

Examples of what we want to hear about:

- A page getting Bluetooth access it shouldn't: from an insecure (HTTP) page or an iframe, without a Browse-mode permission, after "Don't allow", or to a device the user didn't pick.
- A site reading another site's saved devices, or data leaking between modes (Browse, Dev and Ride keep separate website data).
- `EZBLE.virtual` (virtual devices) or the Dev tools reachable outside Dev mode.
- Ways to run code in the app or its native bridge, or to crash it from a web page.
- The iPhone's virtual-device advertising (Dev) starting or exposing data without the user turning it on.

Out of scope: bugs in websites opened in EZ BLE (suffer.online included, which has its own developer), in iOS, WebKit or CoreBluetooth, and in Bluetooth devices themselves. Bluetooth Low Energy pairing and link-layer security are handled by iOS and the device.
