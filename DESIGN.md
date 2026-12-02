---
name: EZ BLE
description: A Web Bluetooth browser for iOS where every device rides in a lane and the painted line under it states what it is.
colors:
  cote-dazur: "#8FCBE8"
  band-ink: "#121316"
  sprinter-red: "#D6262E"
  sprinter-red-dark: "#FF5A5F"
  stayer-blue: "#1B4FB3"
  stayer-blue-dark: "#7FA2F5"
  measurement-ink: "#121316"
  measurement-ink-dark: "#E9E7E0"
  arena-ground: "#F7F6F2"
  arena-ground-dark: "#121316"
  lane-white: "#FFFFFF"
  lane-dark: "#1C1D21"
  warm-paper: "#F6F3EC"
  espresso: "#181715"
typography:
  lap-board-numeral:
    fontFamily: "SF Pro Expanded, -apple-system, system-ui"
    fontSize: "22px"
    fontWeight: 900
    lineHeight: 1.27
    fontFeature: "tnum"
  lap-board-title:
    fontFamily: "SF Pro Expanded, -apple-system, system-ui"
    fontSize: "22px"
    fontWeight: 900
    lineHeight: 1.27
  lap-board-bar:
    fontFamily: "SF Pro Expanded, -apple-system, system-ui"
    fontSize: "17px"
    fontWeight: 900
    lineHeight: 1.29
  lap-board-label:
    fontFamily: "SF Pro Expanded, -apple-system, system-ui"
    fontSize: "15px"
    fontWeight: 900
    lineHeight: 1.33
  body:
    fontFamily: "SF Pro, -apple-system, system-ui"
    fontSize: "17px"
    fontWeight: 600
    lineHeight: 1.29
  footnote:
    fontFamily: "SF Pro, -apple-system, system-ui"
    fontSize: "13px"
    fontWeight: 400
    lineHeight: 1.38
  label:
    fontFamily: "SF Pro, -apple-system, system-ui"
    fontSize: "12px"
    fontWeight: 500
    lineHeight: 1.33
  unit:
    fontFamily: "SF Pro, -apple-system, system-ui"
    fontSize: "11px"
    fontWeight: 600
    lineHeight: 1.18
  mono:
    fontFamily: "SF Mono, ui-monospace, monospace"
    fontSize: "12px"
    fontWeight: 400
    lineHeight: 1.33
rounded:
  none: "0px"
  field: "8px"
  disc: "9999px"
spacing:
  floor-gap: "8px"
  lane-y: "14px"
  lane-x: "20px"
  band-x: "20px"
  band-bottom: "16px"
  legend-x: "24px"
  line: "4px"
  line-faint: "1px"
  touch: "44px"
components:
  lane-available:
    backgroundColor: "{colors.lane-white}"
    textColor: "{colors.measurement-ink}"
    rounded: "{rounded.none}"
    padding: "14px 20px"
    height: "64px"
  lane-live:
    backgroundColor: "{colors.lane-white}"
    textColor: "{colors.sprinter-red}"
    rounded: "{rounded.none}"
    padding: "14px 20px"
  lane-saved:
    backgroundColor: "{colors.lane-white}"
    textColor: "{colors.stayer-blue}"
    rounded: "{rounded.none}"
    padding: "14px 20px"
  track-band:
    backgroundColor: "{colors.cote-dazur}"
    textColor: "{colors.band-ink}"
    typography: "{typography.lap-board-title}"
    padding: "4px 20px 16px"
  lane-legend:
    backgroundColor: "{colors.cote-dazur}"
    textColor: "{colors.band-ink}"
    typography: "{typography.label}"
    padding: "14px 24px 10px"
  browser-band:
    backgroundColor: "{colors.measurement-ink}"
    textColor: "{colors.lane-white}"
    padding: "10px 16px"
  address-field:
    backgroundColor: "{colors.lane-white}"
    textColor: "{colors.band-ink}"
    rounded: "{rounded.field}"
    height: "36px"
    padding: "0 10px"
  exit-button:
    backgroundColor: "{colors.cote-dazur}"
    textColor: "{colors.band-ink}"
    rounded: "{rounded.disc}"
    size: "32px"
  sign-in-bar:
    backgroundColor: "{colors.cote-dazur}"
    textColor: "{colors.band-ink}"
    typography: "{typography.lap-board-label}"
    padding: "12px 16px"
  sign-in-cancel:
    backgroundColor: "{colors.lane-white}"
    textColor: "{colors.band-ink}"
---

# Design System: EZ BLE

## Overview

**Creative North Star: "Velodrome Lines"**

Every device rides in a lane, and the painted line under it states what it is, the way the lines on a velodrome tell a rider where they are. The native layer of EZ BLE is a clean arena floor with white lanes laid on it; a 4 pt line along each lane's foot carries the device's state in flat track paint. A rider at arm's length on a bike mount reads which device is live, which is theirs, and how strong each one is from colour, line weight and a lap-board numeral, without reading a sentence.

The paint is flat: no gradients, no glows, no custom shadows. Each area of the app gets one track colour at full strength (côte d'azur for the pairing sheet, the Scanner and app-mode overlays; measurement ink for the browser), and everything else is ground, lane and ink. Colour is reserved for state. Titles and numbers speak in SF Pro Expanded Black, the lap board; everything else uses the system text styles so Dynamic Type and the standard iOS controls stay intact. Controls are the standard ones (sheets, lists, toggles, menus, search, tab bar), restyled with paint, never rebuilt.

App mode is the exception that proves the rule: over suffer.online the native layer is chrome-free, painted only in suffer.online's own warm paper or espresso, and the côte d'azur appears only as small overlays (the exit disc and the sign-in bar).

**Key Characteristics:**
- White lanes on a warm-grey arena floor, separated by an 8 pt floor gap rather than hairline separators.
- A 4 pt state line under every lane: red live, blue saved, ink available, a thin 1 pt line out of reach.
- One full-strength band colour per area, edge to edge under the status bar or home indicator.
- Lap-board numerals (SF Pro Expanded Black, tabular) for signal strength and titles.
- A legend on a côte d'azur strip closes every device list, so the line language is learnable in one look.
- Every status word carries its proof: "Last used · trainer", "−58 dBm", "Connected to this iPhone".

## Colors

Flat track paint on a clean arena: one pale band colour, three state lines, and quiet neutrals.

### Primary
- **Côte d'Azur** (`cote-dazur`): the pale-blue band at the foot of a track. The full-strength area colour of the pairing sheet (title band, navigation bar, legend strip), the Scanner (navigation bars, legend strip) and the app-mode overlays (exit disc, sign-in bar). Identical in light and dark appearance.
- **Band Ink** (`band-ink`): all text, icons and controls drawn on côte d'azur, in both appearances (contrast above 9:1). Also the browser's band colour at full strength.

### Secondary: the state lines
- **Sprinter's Red** (`sprinter-red`, dark `sprinter-red-dark`): live. A device connected to this iPhone with data flowing: its lane line, its icon, its state word, the "LIVE" lap-board word, and the "Connected" status in the device detail.
- **Stayer's Blue** (`stayer-blue`, dark `stayer-blue-dark`): saved. A device this site used before: its lane line, icon and "Last used" word. The same value is the app's interactive tint (AccentColor asset), so system controls (tab selection, Try again, Reconnect) take it.
- **Measurement Ink** (`measurement-ink`, dark `measurement-ink-dark`): available. The 4 pt line under a reachable device and its state word; at 1 pt and 45% opacity it is the out-of-reach line.

### Neutral
- **Arena Ground** (`arena-ground`, dark `arena-ground-dark`): the floor behind every list, showing between lanes as the 8 pt gap. Replaces the system grouped grey.
- **Lane** (`lane-white`, dark `lane-dark`): a lane's surface and the cards of grouped detail lists.
- **Warm Paper / Espresso** (`warm-paper`, `espresso`): suffer.online's own theme colours, kept for the launch screen, the app-mode frame and the "Can't reach suffer.online" state. Not part of the track palette; they belong to the site the app frames.
- Secondary text uses the system secondary label colour; on côte d'azur it is band ink at 72–80%.

### Named Rules
**The Paint Means State Rule.** Red means live, blue means saved, ink means available, a thin line means out of reach. No other use of red or blue paint in lanes, labels, icons or log entries; operation kinds and secondary facts are told apart by their word, in ink or secondary grey.

**The Red Is Reserved Rule.** Errors and warnings never use red. They carry a yellow multicolour warning triangle and plain text, so an error can never read as "live".

**The One Band Rule.** Each area has exactly one full-strength track colour: côte d'azur for the pairing sheet, the Scanner and app-mode overlays; measurement ink for the browser. Blue is never an area colour, because blue means "saved".

**The Dim, Don't Recolour Rule.** A weak signal (below −80 dBm) dims its numeral to 45%; it never turns orange or red.

## Typography

**Display Font:** SF Pro Expanded, Black (`.system(weight: .black).width(.expanded)`)
**Body Font:** SF Pro (system text styles)
**Label/Mono Font:** SF Mono for UUIDs, hex values and manufacturer data

**Character:** The lap board against plain system text: a wide, heavy, tabular voice for the few things read at arm's length mid-ride, and quiet system styles for everything read up close.

### Hierarchy
- **Lap-board numeral** (Expanded Black, title2, tabular digits): signal strength in every lane, with a true minus sign ("−58") over a "dBm" unit; "LIVE" in sprinter's red when connected.
- **Lap-board title** (Expanded Black, title2, up to 2 lines, scales to 80%): the pairing sheet's band title ("Pair with suffer.online").
- **Lap-board bar** (Expanded Black, headline, one line): navigation-bar titles in the Scanner, drawn in band ink as a principal toolbar item.
- **Lap-board label** (Expanded Black, subheadline): the sign-in bar label and the "Can't see your device?" header.
- **Body** (semibold, body): a device's name in a lane; secondary colour when the device is unnamed. The browser's band controls are body semibold.
- **Footnote** (regular, footnote): the state line under a name ("Last used" semibold in the state colour, then " · trainer" in secondary), the Scanner's detail line, the band subtitle.
- **Label** (medium, caption): the legend.
- **Unit** (semibold, caption2, secondary): "dBm" under a numeral; log kind words (bold caption2).
- **Mono** (caption monospaced): UUIDs, hex payloads, manufacturer data, always selectable.

### Named Rules
**The Lap Board Rule.** Expanded Black is only for titles and numbers a rider reads from the bars. Body copy, rows' secondary lines, form fields and system controls keep the system text styles and respond to Dynamic Type.

**The Proof Rule.** Every status word carries its measured proof where one exists: a state word is followed by the device kind, a signal by its numeral and unit, a connection by "Connected to this iPhone".

## Layout

Lists are full-bleed stacks of lanes on the arena ground, plain list style with hidden separators and hidden scroll-content background. Each lane is at least 64 pt tall with 20 pt horizontal and 14 pt vertical padding; an 8 pt floor gap sits under every lane (bottom padding in the pairing sheet, `listRowSpacing(8)` in the Scanner). A lane reads leading to trailing: kind icon (30 pt column, title3), name over state line, flexible space, lap-board numeral.

Bands run edge to edge and through the safe area: the browser band ignores the top safe area so the ink runs under the status bar; legend strips ignore the bottom safe area on the pairing sheet. Band content sits on a 20 pt side margin (24 pt for the sheet's legend), 4 pt above and 16 pt below the band title.

The pairing sheet opens at medium detent and expands to large; the device order is live, then saved, then by signal strength. After 5 seconds with no devices, "Can't see your device?" tips appear in lanes.

Detail screens (device, characteristic) use the system grouped list on arena ground with côte d'azur bars; their status row is itself a lane with a state line.

App mode keeps the page inside the safe area with the edges painted in warm paper or espresso until the page declares it pads itself, then goes edge to edge. The exit disc sits in the unused inset band beside the Dynamic Island, about a fifth of the way across in portrait, in the side band in landscape, and just inside the top-leading corner on devices without a band.

**The Safe Band Rule.** Native overlays in app mode live only in the screen's unused inset band or a full-width band at the top edge; they never cover the page's content area.

**The 44 Point Rule.** Every touch target is at least 44 × 44 pt, even when its visible mark is smaller (the 32 pt exit disc has a 44 pt hit area).

## Elevation & Depth

Flat. There are no custom shadows, gradients, glows or blur materials anywhere in the app's own paint. Depth is conveyed by paint alone: white lanes on a darker floor, a full-strength band above or below, and the system's own sheet presentation. The system tab bar and sheets keep their native appearance.

**The Flat Paint Rule.** If it needs a shadow to be seen, it needs a different paint. The exit disc is flat côte d'azur, not glass.

## Shapes

Lanes are square-cornered and full-bleed: track markings are straight lines, so lanes and bands have no radius. The state line is a flat rectangle along the lane's bottom edge, 4 pt (1 pt out of reach). Rounded forms appear only where iOS draws them (sheets, grouped detail cards, the tab bar, prominent buttons), plus the browser's white address field (8 pt) and the exit disc (a full circle).

## Components

### Device lane (signature)
- **Character:** one device, one lane, one painted line.
- **Surface:** lane colour, square, min 64 pt, 20 / 14 pt padding, 8 pt floor gap below.
- **Content:** kind icon (bicycle, heart, radio waves) in the state colour (secondary when out of reach); name in body semibold; state word in the state colour plus " · kind" in secondary; trailing lap-board numeral, or "LIVE" in sprinter's red when connected.
- **State line:** live red, saved blue, available ink at 4 pt; out of reach ink at 1 pt and 45%. Out of reach means below −80 dBm or not connectable.
- **Interaction:** the whole lane is the button (plain style, rectangular hit shape); accessibility combines it into one element with the hint "Pairs this device".

### Scanner lane
A lane without the kind icon or state colour: name in headline, a secondary detail line (maker · services · "Not connectable", or the first 8 UUID characters), the lap-board numeral and the system disclosure chevron. Lines are ink (available) or thin (out of reach); the Scanner shows no live or saved state.

### Track band
The pairing sheet's title band: côte d'azur, lap-board title in band ink with a footnote subtitle at 72%. The navigation bar above it is côte d'azur too, forced to light appearance so Cancel draws in band ink in both appearances.

### Lane legend
The key to the lines, on a côte d'azur strip closing every device list: four 18 pt swatches (Live, Saved, Available at 4 pt; Out of reach at 1 pt) with caption labels. On côte d'azur the swatches use the fixed light-appearance red and blue and band ink, in both appearances. Read by VoiceOver as one sentence.

### Lap number
A value over a unit, trailing-aligned: Expanded Black title2 tabular digits with a true minus sign, unit in caption2 semibold secondary. Dims to 45% below −80 dBm.

### Navigation
- **Browser band:** measurement ink at full strength under the status bar; back, forward, reload or stop, and a menu, all white body-semibold symbols; a white address field (8 pt radius, min 36 pt tall, band-ink text, stayer-blue caret, forced light). A côte d'azur linear progress bar runs under the band while loading.
- **Scanner bars:** côte d'azur, inline title in lap-board bar type and band ink, standard toolbar buttons (filter menu, Scan / Stop). The search field is restyled for the band: white at 85% with band-ink text and a band-ink placeholder at 70%.
- **Tab bar:** the system tab bar (Browser, Scanner), tinted stayer blue.

### Buttons
Standard iOS buttons and menus, tinted by the AccentColor (stayer blue). Destructive menu actions keep the system role. On côte d'azur, controls are band ink; on the browser band, white.

### Exit button (app mode)
A flat côte d'azur disc, 32 pt visible, 44 pt touch, with a band-ink bold chevron down. Fades to 40% after 4 seconds (ease-out, 0.6 s). Hidden during a workout and while a sign-in is in progress.

### Sign-in bar (app mode)
A côte d'azur band across the top, through the status bar: "Signing in with [provider]" in lap-board label with a person-key symbol, and a white prominent Cancel with band-ink text.

### Warning text
A yellow multicolour warning triangle and plain text on a first-text baseline. Used for "Device no longer in range" and connection failures.

### Empty and error states
System `ContentUnavailableView` with an SF Symbol, title, description and one action ("Try again"). In app mode it sits on warm paper or espresso with a prominent button.

## Do's and Don'ts

### Do:
- **Do** paint state with the lane line first (4 pt live, saved, available; 1 pt at 45% out of reach) and repeat it in the icon and state word.
- **Do** give each area one full-strength band colour: côte d'azur for the pairing sheet, Scanner and app-mode overlays; measurement ink for the browser.
- **Do** draw everything on côte d'azur in band ink, in both appearances, and force light appearance on côte d'azur navigation bars.
- **Do** set signal values as lap-board numerals with a true minus sign and a "dBm" unit, dimming weak signals to 45%.
- **Do** close every device list with the lane legend on a côte d'azur strip.
- **Do** order the pairing list live, then saved, then by signal.
- **Do** follow every status word with its proof ("Last used · trainer", "Connected to this iPhone").
- **Do** keep touch targets at 44 pt or more, and keep app-mode overlays in the inset band.
- **Do** use standard iOS controls (sheets, lists, menus, toggles, search, tab bar) and restyle them with paint.

### Don't:
- **Don't** use red or blue for anything other than live and saved: not errors, not log kinds, not decorative icons.
- **Don't** colour an error red; use the yellow warning triangle and plain text.
- **Don't** make blue an area colour.
- **Don't** recolour weak signals orange or red; dim them.
- **Don't** add gradients, glows, custom shadows, blur or glass to the app's own paint.
- **Don't** use hairline separators or the system grouped grey between lanes; the arena floor shows through the 8 pt gap.
- **Don't** add chrome to app mode beyond the exit disc and the sign-in bar.
- **Don't** set body copy, secondary lines or form fields in Expanded Black.
