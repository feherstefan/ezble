// Generates the voiceover for each scene with ElevenLabs.
//
//   node scripts/tts.mjs            both videos
//   node scripts/tts.mjs promo      one video
//   FORCE=1 node scripts/tts.mjs    regenerate even if the text hasn't changed
//   PLACEHOLDER=1 node scripts/tts.mjs   macOS `say` stand-in voice (no key needed)
//
// Reads narration/<video>.json, writes public/vo/<video>/<scene>.mp3 and
// src/generated/<video>.json (scene durations + word timings for captions).
// The key comes from ELEVENLABS_API_KEY, or from video/.env (ELEVENLABS_API_KEY=...).
import { execFileSync } from "node:child_process";
import { createHash } from "node:crypto";
import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";

const root = new URL("..", import.meta.url).pathname;
const MODEL = "eleven_multilingual_v2";

function apiKey() {
  if (process.env.ELEVENLABS_API_KEY) return process.env.ELEVENLABS_API_KEY;
  const env = join(root, ".env");
  if (existsSync(env)) {
    const m = readFileSync(env, "utf8").match(/^\s*ELEVENLABS_API_KEY\s*=\s*"?([^"\n]+)"?/m);
    if (m) return m[1].trim();
  }
  throw new Error("Put ELEVENLABS_API_KEY=... in video/.env, or run with PLACEHOLDER=1.");
}

// Character alignment → words with start/end seconds.
function toWords(al) {
  const words = [];
  let cur = null;
  al.characters.forEach((ch, i) => {
    if (/\s/.test(ch)) {
      if (cur) words.push(cur), (cur = null);
      return;
    }
    if (!cur) cur = { text: "", start: al.character_start_times_seconds[i], end: 0 };
    cur.text += ch;
    cur.end = al.character_end_times_seconds[i];
  });
  if (cur) words.push(cur);
  return words;
}

// Stand-in voice: macOS `say`, words spread evenly over the clip.
function placeholder(text, file) {
  const aiff = file.replace(/\.mp3$/, ".aiff");
  execFileSync("say", ["-v", "Samantha", "-r", "175", "-o", aiff, text]);
  execFileSync("ffmpeg", ["-y", "-loglevel", "error", "-i", aiff, "-ar", "44100", "-b:a", "128k", file]);
  execFileSync("rm", [aiff]);
  const secs = duration(file);
  const parts = text.split(/\s+/);
  const total = parts.reduce((a, w) => a + w.length + 1, 0);
  let t = 0.05;
  return parts.map((w) => {
    const d = ((w.length + 1) / total) * (secs - 0.1);
    const word = { text: w, start: t, end: t + d * 0.9 };
    t += d;
    return word;
  });
}

// "EZ" is said "easy": captions keep the EZ spelling, the voice gets the word.
const spoken = (t) => t?.replace(/\bEZ\b/g, "Easy");

async function synth(key, voice, text, previous, next) {
  const res = await fetch(
    `https://api.elevenlabs.io/v1/text-to-speech/${voice}/with-timestamps?output_format=mp3_44100_128`,
    {
      method: "POST",
      headers: { "xi-api-key": key, "content-type": "application/json" },
      body: JSON.stringify({
        text: spoken(text),
        model_id: MODEL,
        previous_text: spoken(previous),
        next_text: spoken(next),
        voice_settings: { stability: 0.5, similarity_boost: 0.75, style: 0.15, use_speaker_boost: true },
      }),
    },
  );
  if (!res.ok) throw new Error(`ElevenLabs ${res.status}: ${await res.text()}`);
  return res.json();
}

function duration(file) {
  return Number(
    execFileSync("ffprobe", ["-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", file]).toString(),
  );
}

async function run(video, key) {
  const spec = JSON.parse(readFileSync(join(root, "narration", `${video}.json`), "utf8"));
  const outDir = join(root, "public", "vo", video);
  const genFile = join(root, "src", "generated", `${video}.json`);
  mkdirSync(outDir, { recursive: true });
  mkdirSync(join(root, "src", "generated"), { recursive: true });
  const old = existsSync(genFile) ? JSON.parse(readFileSync(genFile, "utf8")) : { scenes: [] };

  const scenes = [];
  for (const [i, s] of spec.scenes.entries()) {
    const hash = createHash("sha1").update(`${spec.voice}|${MODEL}|${s.text}`).digest("hex").slice(0, 12);
    const file = join(outDir, `${s.id}.mp3`);
    const cached = old.scenes.find((o) => o.id === s.id && o.hash === (key ? hash : `placeholder-${hash}`));
    if (cached && existsSync(file) && !process.env.FORCE) {
      scenes.push(cached);
      console.log(`  ${video}/${s.id}: unchanged`);
      continue;
    }
    let words;
    if (key) {
      const r = await synth(key, spec.voice, s.text, spec.scenes[i - 1]?.text, spec.scenes[i + 1]?.text);
      writeFileSync(file, Buffer.from(r.audio_base64, "base64"));
      words = toWords(r.alignment);
    } else {
      words = placeholder(s.text, file);
    }
    const seconds = duration(file);
    const h = key ? hash : `placeholder-${hash}`;
    scenes.push({ id: s.id, hash: h, text: s.text, audio: `vo/${video}/${s.id}.mp3`, seconds, words });
    console.log(`  ${video}/${s.id}: ${seconds.toFixed(2)} s`);
  }
  writeFileSync(genFile, JSON.stringify({ voice: key ? spec.voiceName : "placeholder", scenes }, null, 2));
  const total = scenes.reduce((a, s) => a + s.seconds, 0);
  console.log(`${video}: ${scenes.length} scenes, ${total.toFixed(1)} s of voice`);
}

const key = process.env.PLACEHOLDER ? null : apiKey();
const videos = process.argv[2] ? [process.argv[2]] : ["promo", "dev"];
for (const v of videos) await run(v, key);
