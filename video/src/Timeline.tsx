import React, { createContext, useContext } from "react";
import { AbsoluteFill, Audio, Sequence, interpolate, staticFile, useCurrentFrame } from "remotion";
import { C, F, FPS } from "./theme";

export type Word = { text: string; start: number; end: number };
export type GenScene = { id: string; text: string; audio: string; seconds: number; words: Word[] };
export type Gen = { voice: string; scenes: GenScene[] };

const LEAD = 8; // frames before the voice starts in each scene
const TAIL = 16; // default frames after it ends (the promo uses less, for pace)
const XFADE = 10; // crossfade between scenes
const MUSIC_END = 45; // frames of music after the last scene

export const sceneFrames = (s: GenScene, tail = TAIL) => LEAD + Math.ceil(s.seconds * FPS) + tail;
export const totalFrames = (g: Gen, tail = TAIL, music = false) =>
  g.scenes.reduce((a, s) => a + sceneFrames(s, tail), 0) + XFADE + (music ? MUSIC_END : 0);

export type Music = { src: string; volume: number; ducked: number };

type Ctx = { words: Word[]; dur: number; cue: (needle: string, fallback?: number) => number };
const SceneCtx = createContext<Ctx>({ words: [], dur: 0, cue: () => 0 });

/** Inside a scene: frame of the first spoken word starting with `needle` (case-insensitive). */
export const useScene = () => useContext(SceneCtx);

const norm = (w: string) => w.toLowerCase().replace(/[^a-z0-9.-]/g, "");

// Spoken phrases → how they read on screen.
const DISPLAY: [string, string][] = [
  ["navigator dot bluetooth", "navigator.bluetooth"],
  ["window dot ez ble", "window.EZBLE"],
  ["ez ble dot ready", "EZBLE.ready"],
  ["request device", "requestDevice()"],
  ["core bluetooth", "CoreBluetooth"],
  ["not found error", "NotFoundError"],
  ["get devices", "getDevices()"],
  ["get availability", "getAvailability()"],
  ["watch advertisements", "watchAdvertisements()"],
  ["characteristic value changed", "characteristicvaluechanged"],
  ["on log", "onLog"],
];

const displayWords = (words: Word[]) => {
  const out: Word[] = [];
  for (let i = 0; i < words.length; i++) {
    let hit = false;
    for (const [spoken, shown] of DISPLAY) {
      const parts = spoken.split(" ");
      const slice = words.slice(i, i + parts.length);
      if (slice.length === parts.length && slice.every((w, k) => norm(w.text).replace(/[.,]$/, "") === parts[k])) {
        const trail = slice[slice.length - 1].text.match(/[.,?!]$/)?.[0] ?? "";
        out.push({ text: shown + trail, start: slice[0].start, end: slice[slice.length - 1].end });
        i += parts.length - 1;
        hit = true;
        break;
      }
    }
    if (!hit) out.push(words[i]);
  }
  return out;
};

// Group words into caption lines at sentence/clause ends or ~8 words.
const chunks = (words: Word[]) => {
  const out: Word[][] = [];
  let cur: Word[] = [];
  words.forEach((w) => {
    cur.push(w);
    if (/[.?!,]$/.test(w.text) && cur.length >= 3) out.push(cur), (cur = []);
    else if (cur.length >= 8) out.push(cur), (cur = []);
  });
  if (cur.length) out.push(cur);
  return out;
};

const Captions: React.FC<{ words: Word[] }> = ({ words }) => {
  const f = useCurrentFrame();
  const t = (f - LEAD) / FPS;
  const groups = chunks(displayWords(words));
  const g = groups.find((c, i) => t >= c[0].start - 0.05 && t < (groups[i + 1]?.[0].start ?? c[c.length - 1].end + 0.4));
  if (!g) return null;
  return (
    <div style={{ position: "absolute", bottom: 46, left: 0, right: 0, display: "flex", justifyContent: "center", pointerEvents: "none", zIndex: 10 }}>
      <div
        style={{
          ...F.body,
          background: "rgba(18,19,22,0.82)",
          color: "#fff",
          fontSize: 32,
          fontWeight: 600,
          padding: "10px 24px",
          borderRadius: 12,
          maxWidth: 1400,
          textAlign: "center",
        }}
      >
        {g.map((w, i) => (
          <span key={i} style={{ opacity: t >= w.start - 0.02 ? 1 : 0.45 }}>
            {w.text}{" "}
          </span>
        ))}
      </div>
    </div>
  );
};

/** Plays each scene's voice with its visual, crossfading between scenes. */
export const Timeline: React.FC<{
  gen: Gen;
  scenes: Record<string, React.FC>;
  captions?: boolean;
  tail?: number;
  music?: Music;
}> = ({ gen, scenes, captions = true, tail = TAIL, music }) => {
  // Where the voice plays, so the music can duck under it.
  const voice: [number, number][] = [];
  {
    let t = 0;
    for (const s of gen.scenes) {
      voice.push([t + LEAD, t + LEAD + Math.ceil(s.seconds * FPS)]);
      t += sceneFrames(s, tail);
    }
  }
  const total = totalFrames(gen, tail, !!music);
  const musicVolume = (f: number) => {
    if (!music) return 0;
    // Distance in frames to the nearest voice segment; duck within it, ease back over 12 frames.
    let d = Infinity;
    for (const [a, b] of voice) d = Math.min(d, f < a ? a - f : f > b ? f - b : 0);
    const duck = interpolate(d, [0, 12], [music.ducked, music.volume], { extrapolateRight: "clamp" });
    const fadeIn = interpolate(f, [0, 15], [0, 1], { extrapolateRight: "clamp" });
    const fadeOut = interpolate(f, [total - 40, total - 1], [1, 0], { extrapolateLeft: "clamp", extrapolateRight: "clamp" });
    return duck * fadeIn * fadeOut;
  };
  let at = 0;
  return (
    <AbsoluteFill style={{ background: C.ground }}>
      {music && <Audio src={staticFile(music.src)} volume={musicVolume} />}
      {gen.scenes.map((s, i) => {
        const dur = sceneFrames(s, tail) + (music && i === gen.scenes.length - 1 ? MUSIC_END : 0);
        const from = at;
        at += dur;
        const Scene = scenes[s.id] ?? Missing;
        const cue = (needle: string, fallback = 0) => {
          const n = needle.toLowerCase();
          const w = s.words.find((w) => norm(w.text).startsWith(n));
          return w ? LEAD + Math.round(w.start * FPS) : fallback;
        };
        return (
          <Sequence key={s.id} from={from} durationInFrames={dur + XFADE} name={s.id}>
            <SceneCtx.Provider value={{ words: s.words, dur, cue }}>
              <Fade dur={dur}>
                <Scene />
              </Fade>
              {captions && <Captions words={s.words} />}
            </SceneCtx.Provider>
            <Sequence from={LEAD} durationInFrames={Math.ceil(s.seconds * FPS) + 2}>
              <Audio src={staticFile(s.audio)} />
            </Sequence>
          </Sequence>
        );
      })}
    </AbsoluteFill>
  );
};

const Fade: React.FC<{ dur: number; children: React.ReactNode }> = ({ dur, children }) => {
  const f = useCurrentFrame();
  const o = interpolate(f, [0, XFADE, dur, dur + XFADE], [0, 1, 1, 0], { extrapolateLeft: "clamp", extrapolateRight: "clamp" });
  return <AbsoluteFill style={{ opacity: f < XFADE ? o : 1, zIndex: f < XFADE ? 2 : 1 }}>{children}</AbsoluteFill>;
};

const Missing: React.FC = () => (
  <AbsoluteFill style={{ alignItems: "center", justifyContent: "center", fontSize: 60 }}>missing scene</AbsoluteFill>
);
