// Imports voice clips made with the ElevenLabs MCP connector (creative_generate_speech).
//   node scripts/import-elevenlabs.mjs [promo|dev]
// Reads narration/elevenlabs/<video>.txt: one line per scene, "id|mp3 url|word start times".
// Downloads each clip to public/vo/<video>/<id>.mp3 and rewrites src/generated/<video>.json.
// A url of "-" keeps the mp3 already in public/vo (the signed links expire, so committed files use "-").
import { execFileSync } from "node:child_process";
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";

const root = new URL("..", import.meta.url).pathname;
const dur = (f) => Number(execFileSync("ffprobe", ["-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", f]).toString());

async function run(video) {
  const spec = JSON.parse(readFileSync(join(root, "narration", `${video}.json`), "utf8"));
  const lines = readFileSync(join(root, "narration", "elevenlabs", `${video}.txt`), "utf8").trim().split("\n");
  mkdirSync(join(root, "public", "vo", video), { recursive: true });
  const scenes = [];
  for (const s of spec.scenes) {
    const line = lines.find((l) => l.startsWith(`${s.id}|`));
    if (!line) throw new Error(`${video}/${s.id}: no clip`);
    const [, url, starts] = line.split("|");
    const file = join(root, "public", "vo", video, `${s.id}.mp3`);
    if (url !== "-") {
      const res = await fetch(url);
      if (!res.ok) throw new Error(`${video}/${s.id}: download ${res.status}`);
      writeFileSync(file, Buffer.from(await res.arrayBuffer()));
    }
    const seconds = dur(file);
    const t = starts.split(",").map(Number);
    const texts = s.text.split(/\s+/);
    if (t.length !== texts.length) throw new Error(`${video}/${s.id}: ${t.length} timings for ${texts.length} words`);
    const words = texts.map((text, i) => ({ text, start: t[i], end: i + 1 < t.length ? t[i + 1] - 0.02 : seconds }));
    scenes.push({ id: s.id, hash: "elevenlabs-mcp", text: s.text, audio: `vo/${video}/${s.id}.mp3`, seconds, words });
    console.log(`  ${video}/${s.id}: ${seconds.toFixed(2)} s`);
  }
  writeFileSync(join(root, "src", "generated", `${video}.json`), JSON.stringify({ voice: spec.voiceName, scenes }, null, 2));
  console.log(`${video}: ${scenes.reduce((a, s) => a + s.seconds, 0).toFixed(1)} s of voice`);
}

for (const v of process.argv[2] ? [process.argv[2]] : ["promo", "dev"]) await run(v);
