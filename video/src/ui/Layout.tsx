import React from "react";
import { AbsoluteFill, useCurrentFrame } from "remotion";
import { C, F } from "../theme";
import { ease, enter } from "./anim";

/** Headline on the left, visual on the right. */
export const Split: React.FC<{
  kicker?: string;
  title: React.ReactNode;
  body?: React.ReactNode;
  children: React.ReactNode;
  bg?: string;
  dark?: boolean;
  leftWidth?: number;
}> = ({ kicker, title, body, children, bg = C.ground, dark, leftWidth = 760 }) => {
  const f = useCurrentFrame();
  const fg = dark ? "#F6F3EC" : C.ink;
  return (
    <AbsoluteFill style={{ background: bg, flexDirection: "row", alignItems: "center", ...F.body }}>
      <div style={{ width: leftWidth, paddingLeft: 140, paddingRight: 40, color: fg }}>
        {kicker && (
          <div style={{ ...enter(f, 0), display: "flex", alignItems: "center", gap: 14, fontSize: 24, fontWeight: 700, letterSpacing: 2, textTransform: "uppercase", opacity: 0.7 }}>
            <div style={{ width: 40, height: 4, background: dark ? C.azur : C.ink }} />
            {kicker}
          </div>
        )}
        <div style={{ ...F.lap, fontSize: 68, lineHeight: 1.08, marginTop: 22, ...enter(f, 4) }}>{title}</div>
        {body && <div style={{ fontSize: 30, lineHeight: 1.4, marginTop: 28, fontWeight: 500, opacity: 0.75, ...enter(f, 10) }}>{body}</div>}
      </div>
      <div style={{ flex: 1, height: "100%", position: "relative", display: "flex", alignItems: "center", justifyContent: "center" }}>
        {children}
      </div>
    </AbsoluteFill>
  );
};

/** Three velodrome lines painting across the frame: live, saved, available. */
export const LaneLines: React.FC<{ from?: number; y?: number; width?: number; gap?: number }> = ({ from = 0, y = 0, width = 1920, gap = 22 }) => {
  const f = useCurrentFrame();
  return (
    <div style={{ position: "absolute", left: 0, top: y, width }}>
      {[C.red, C.blue, C.ink].map((col, i) => (
        <div key={col} style={{ height: 8, marginBottom: gap, background: col, width: `${ease(f, from + i * 5, 28) * 100}%` }} />
      ))}
    </div>
  );
};

export const Wordmark: React.FC<{ size?: number; color?: string }> = ({ size = 220, color = C.bandInk }) => (
  <div style={{ ...F.lap, fontSize: size, lineHeight: 0.95, color, letterSpacing: -2 }}>EZ BLE</div>
);

/** A big stat: lap-board numeral with a label. */
export const Stat: React.FC<{ value: string; label: string; color?: string; style?: React.CSSProperties }> = ({ value, label, color = C.ink, style }) => (
  <div style={style}>
    <div style={{ ...F.lap, fontSize: 96, lineHeight: 1, color }}>{value}</div>
    <div style={{ fontSize: 24, fontWeight: 600, marginTop: 8, opacity: 0.7, color }}>{label}</div>
  </div>
);
