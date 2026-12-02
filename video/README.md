# EZ BLE videos (Remotion + ElevenLabs)

Two 1920×1080 videos built from the app's design system (DESIGN.md):

| Composition | Output | Voice |
| --- | --- | --- |
| `EZBLEPromo` | `out/ezble-promo.mp4` (~75 s) | Liam (eleven_v3), music bed |
| `EZBLEDev` | `out/ezble-dev-demo.mp4` (~125 s) | Matilda (eleven_multilingual_v2) |

"EZ" is always voiced as "Easy" (send "Easy BLE" to the voice; captions keep "EZ BLE").
The promo music is `public/music/promo.mp3` (ElevenLabs Music, instrumental); it ducks under the voice
(levels in `src/Root.tsx`, `PROMO_MUSIC`).

## Workflow
1. Edit the narration in `narration/promo.json` / `narration/dev.json` (one entry per scene; `voice` is an ElevenLabs voice id).
2. Generate the voice: put `ELEVENLABS_API_KEY=...` in `video/.env` (git-ignored), then `npm run voice`.
   Only scenes whose text changed are regenerated (`FORCE=1` redoes all; `PLACEHOLDER=1` uses macOS `say`, no key).
   Or, with the ElevenLabs MCP connector: generate each scene with `creative_generate_speech`, record
   "id|mp3 url|word start times" per scene in `narration/elevenlabs/<video>.txt`, then `node scripts/import-elevenlabs.mjs`.
   (The current clips were made this way. The links are signed and expire, so don't commit them: replace each url with `-`
   once the mp3s are in `public/vo/`, and the import script keeps the files it already has.)
3. Preview: `npm run studio`. Scene lengths follow the voice; animations key off spoken words via `useScene().cue("word")`.
4. Render: `npm run render:promo`, `npm run render:dev`. Captions are on by default (`--props='{"captions":false}'` to hide).

Scenes live in `src/scenes/Promo.tsx` and `src/scenes/Dev.tsx`; app UI pieces (lanes, pairing sheet, phone, ride view, Scanner) in `src/ui/`.
All figures shown come from PRODUCT.md and PLAN.md (460 ms cold start, 57–165 ms ERG acks, log fields from BluetoothCore.swift).
