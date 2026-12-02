---
version: 1
slug: "ezble-browserview-swift"
primary_target: "EZBLE/BrowserView.swift"
related_targets: ["EZBLE/ScanView.swift","EZBLE/PeripheralView.swift","EZBLE/CharacteristicView.swift","EZBLE/AppModeView.swift"]
---

# EZ BLE native screens

Scope: every native surface EZ BLE draws: the device list (pairing sheet), browser mode (address bar, menu, tabs, empty and error states), the Scanner (device list, device detail, characteristic screens), and app-mode overlays (exit button, sign-in bar, "Can't reach suffer.online", launch). Visitor mode: Operate.

Audience and job: riders pairing a trainer or strap mid-setup, often at arm's length on a bike mount; Web Bluetooth users and developers inspecting devices. Constraints: app mode stays chrome-free over suffer.online; standard iOS controls (sheets, lists, toggles, gestures) restyled, never reinvented; current flows and copy unchanged. Must not read as a generic utility, fight suffer.online, be hard to read mid-ride, or be gimmicky.

## Direction contract

THESIS: Every device rides in a lane, and the painted line under it states what it is, the way velodrome lines tell a rider where they are. Refuses the grey inset-grouped utility list with a single blue tint.

OWN-WORLD: Flat painted track colour on a clean arena ground: côte d'azur #8fcbe8 bands, sprinter red #d6262e = live, stayer blue #1b4fb3 = saved and the interactive tint, measurement ink #121316 = available, board blond #e3c08a for the Scanner. SF Pro Expanded black for titles and lap-board numerals; system text styles elsewhere. No gradients, glows or custom shadows.

STORY: The rider sees at a glance which device is live, which is theirs, and how strong each is, taps once, and is riding.

FIRST VIEWPORT: Pairing sheet over the page: full-strength côte d'azur band with Cancel and "Pair with suffer.online" in expanded black, the filter note under it; lanes below, each with kind icon, name, state word plus proof ("Last used · trainer"), RSSI as a lap-board number trailing, and a 4 pt state line under the lane; a côte d'azur strip closes the sheet.

FORM: Velodrome track markings, position 3 of 7 on my ordered list. seed:80cdd8acb75ac7ef

FINISH: unreviewed and undocumented is unfinished; this build ends with the finish review, the verdict, DESIGN.md, and every shipping raster carrying its provenance

Raises kept from declined challengers: one track colour at full strength per area (Acetate Manual); every status word with its measured proof (Monochrome Product); flat colour only (Zoo Guide Map); numerals at lap-board contrast (Datamatics).

Unresolved: Browser mode's area colour (stayer blue toolbar) and Scanner's (board blond) are proposals to confirm in review.
