# Buy Me a Coffee posts: EZ BLE

Six posts, one feature each, ready to paste into **Buy Me a Coffee → Posts → New post**. Each post has a title, a body and an image from `images/` (1600 × 900). Upload the image at the top of the post so it also becomes the preview when the post is shared.

Suggested schedule: post 1 first, then one every few days. Keep them **Public**: they're there to bring people in.

Replace `[your Buy Me a Coffee link]` before posting.

Every claim below comes from the README, PRODUCT.md or the App Store listing. PRODUCT.md says nothing may be invented: there are no user counts, quotes or ratings in these posts, and there shouldn't be any until they're real.

---

## Post 1: Web Bluetooth on iPhone, finally

**Image:** `images/1-web-bluetooth-on-iphone.png`

**Title:** EZ BLE: Web Bluetooth on iPhone, finally

**Body:**

Safari on iPhone and iPad has no Web Bluetooth. So every web app that talks to a smart trainer, a heart-rate strap or a power meter just… doesn't work on iOS.

I built **EZ BLE** to fix that. It's a small, native iOS browser that gives every secure page `navigator.bluetooth`, backed by Apple's CoreBluetooth. Web apps written for Chrome's Web Bluetooth run unchanged.

It has three modes, and each keeps its own logins, history and saved devices:

- **Browse:** an everyday browser. Sites ask before they can use your Bluetooth devices: Allow, Allow once or Don't allow.
- **Ride:** suffer.online full screen, built for indoor workouts.
- **Dev:** the browser plus Bluetooth tools for people building devices and Web Bluetooth apps.

It's free, open source (MIT), and has no accounts, no analytics and no tracking.

Over the next few posts I'll go through each feature with screenshots from a real iPhone and a real trainer. If you'd like to help it reach the App Store, a coffee goes straight into that ☕

---

## Post 2: Ride mode, suffer.online full screen

**Image:** `images/2-ride-mode.png`

**Title:** Ride mode: no browser in the way of your workout

**Body:**

EZ BLE was built alongside [suffer.online](https://suffer.online), an indoor-cycling workout app. **Ride mode** opens it full screen, edge to edge, so it feels like a native app.

What that means mid-interval, with your phone on the handlebars:

- **No browser chrome.** No address bar, no tabs, just the workout.
- **No accidental exits.** During a workout the home indicator hides and edge swipes are deferred, so a stray swipe with a sweaty hand can't end your ride.
- **The screen stays awake** for the whole session.
- **Your trainer stays connected** if you pop out to another app.
- **Handlebar remotes work.** OpenBikeControl remotes connect through Web Bluetooth, and Zwift Click V2 controllers are offered to web pages as an OpenBikeControl remote.
- If the page's web process ever crashes, it reloads itself.

Tested on an iPhone 17 Pro with a Decathlon Van Rysel trainer: cold start to suffer.online loaded in 460 ms, and ERG targets acknowledged by the trainer in 57–165 ms.

---

## Post 3: Pair once, ride forever

**Image:** `images/3-pair-once.png`

**Title:** Pair once. After that, it just reconnects.

**Body:**

When a site asks for a Bluetooth device, EZ BLE shows a **native device list** over the page. You pick your trainer with one tap. It never guesses between two devices that look alike: you choose.

The list shows what each device is at a glance, using colour lines: **live**, **saved**, **available** or **out of reach**, with signal strength next to each.

After that first time:

- **Saved devices reconnect at launch, with no picker and no taps.** Open the app and you're ready to ride.
- Each site keeps its own devices, as in Chrome. A site only sees the devices you gave it.
- A device keeps the same ID across launches, so a web app can find "the trainer I used last time" without asking again.
- If iOS changes a device's identifier after a reboot, EZ BLE finds it again on its own.

Getting on the bike should be about the ride, not about Bluetooth menus.

---

## Post 4: Picture-in-picture

**Image:** `images/4-picture-in-picture.png`

**Title:** Leave the app mid-ride, keep your numbers

**Body:**

Need to change the music or answer a message in the middle of a workout? Switch apps and EZ BLE shows a **floating picture-in-picture card** with your:

- power (watts)
- cadence (RPM)
- heart rate (BPM)
- ride time and the last ERG target

The numbers aren't a frozen snapshot. EZ BLE decodes them **natively** from your trainer's FTMS Indoor Bike Data, Cycling Power and Heart Rate signals, so they stay live even while the web app is paused in the background. The card says so: *"suffer.online paused · sensors live"*.

Bluetooth stays connected the whole time, so your trainer keeps its resistance. Come back to the app and the workout carries on.

You can turn the card off in Settings if you don't want it.

---

## Post 5: Dev mode, for web developers

**Image:** `images/5-dev-tools.png`

**Title:** For developers: see every Bluetooth byte on iPhone

**Body:**

If you build Web Bluetooth apps or BLE hardware, debugging on iPhone has always meant guessing. **Dev mode** gives you a tools drawer right inside the browser:

- **Inspector:** every Bluetooth call the page makes, live, with the bytes and timings.
- **Scanner:** nearby devices with decoded advertisements, a signal-strength graph, services, characteristics and descriptors. Connect, read, write and subscribe directly.
- **Console and Network:** the page's console and network requests.
- **Web Inspector** works in release builds too.

EZ BLE matches Chrome closely: errors use the same `DOMException` names (`NotFoundError`, `NetworkError`…), so your existing error handling keeps working. Pages can also detect EZ BLE and read its native Bluetooth log through `window.EZBLE`.

There's a 2-minute developer video in the repo that walks through the bridge, grants, errors and the native log: github.com/feherstefan/ezble

---

## Post 6: Virtual devices

**Image:** `images/6-virtual-devices.png`

**Title:** No trainer on your desk? Use a virtual one

**Body:**

You shouldn't need a smart trainer next to your laptop to test a cycling web app. Dev mode has **virtual devices**:

- Add a **virtual heart-rate strap** or a **virtual trainer** (Fitness Machine and Cycling Power) in a couple of taps.
- Change a value, tap **Set & notify**, and the page receives it, exactly as it would from real hardware.
- Turn on **"Virtual devices only"** to make sure your page only ever sees the virtual ones.
- Drive them from JavaScript with `EZBLE.virtual` for automated tests.
- Your iPhone can also **advertise a virtual device over Bluetooth**, so other apps and devices can connect to it like real hardware.

Try it: open Dev → Virtual → Add → Heart-rate strap, then open Google's Web Bluetooth notifications sample and pick "Virtual HR strap".

---

## Optional: a supporter ask to pin or reuse

**Title:** Help EZ BLE get to the App Store

**Body:**

EZ BLE is free and open source, and it'll stay that way. Right now you install it from Xcode. Putting it on the App Store needs a paid Apple Developer Program membership, and so does Google and Strava sign-in in Ride mode.

Every coffee goes toward that. Thank you ☕

[your Buy Me a Coffee link]
