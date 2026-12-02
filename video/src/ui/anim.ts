import { Easing, interpolate, spring } from "remotion";
import { FPS } from "../theme";

export const clamp = { extrapolateLeft: "clamp", extrapolateRight: "clamp" } as const;

/** 0→1 over [from, from+dur] frames, eased. */
export const ease = (frame: number, from: number, dur = 18) =>
  interpolate(frame, [from, from + dur], [0, 1], { ...clamp, easing: Easing.bezier(0.2, 0.8, 0.2, 1) });

export const pop = (frame: number, from: number) =>
  spring({ frame: frame - from, fps: FPS, config: { damping: 16, stiffness: 140, mass: 0.8 } });

/** Seconds → frames. */
export const s = (sec: number) => Math.round(sec * FPS);

/** Fade + rise for entering text/blocks. */
export const enter = (frame: number, from: number, dist = 40): React.CSSProperties => {
  const p = ease(frame, from, 20);
  return { opacity: p, transform: `translateY(${(1 - p) * dist}px)` };
};

/** Number of characters of `text` typed by `frame`, starting at `from`, cps chars/second. */
export const typed = (text: string, frame: number, from: number, cps = 38) =>
  text.slice(0, Math.max(0, Math.floor(((frame - from) / FPS) * cps)));
