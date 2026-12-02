import React from "react";
import { C, F } from "../theme";

/** An illustrative indoor-ride screen (app mode: no browser chrome). */
export const RideView: React.FC<{
  frame: number;
  power: number;
  target: number;
  hr: number;
  cadence: number;
  landscape?: boolean;
  exitOpacity?: number;
}> = ({ frame, power, target, hr, cadence, landscape, exitOpacity = 1 }) => {
  const W = landscape ? 874 : 402;
  const H = landscape ? 402 : 874;
  // A simple interval profile: blocks of target watts.
  const blocks = [140, 140, 220, 220, 160, 260, 260, 160, 300, 160, 140, 140];
  const bw = (W - 120) / blocks.length;
  const progress = (frame % 600) / 600;
  return (
    <div style={{ position: "absolute", inset: 0, background: C.paper, color: C.espresso }}>
      {/* exit disc in the inset band */}
      <div
        style={{
          position: "absolute",
          ...(landscape ? { left: 16, top: 40 } : { top: 14, left: 70 }),
          width: 32,
          height: 32,
          borderRadius: 16,
          background: C.azur,
          opacity: exitOpacity,
          display: "flex",
          alignItems: "center",
          justifyContent: "center",
          fontWeight: 800,
          fontSize: 14,
          color: C.bandInk,
        }}
      >
        ⌄
      </div>
      <div
        style={{
          position: "absolute",
          left: landscape ? 70 : 24,
          right: landscape ? 50 : 24,
          top: landscape ? 28 : 90,
          display: "grid",
          gridTemplateColumns: landscape ? "1.3fr 1fr 1fr 1fr" : "1fr 1fr",
          gap: landscape ? 12 : 14,
        }}
      >
        {(
          [
            ["POWER", `${Math.round(power)}`, "W", true],
            ["TARGET", `${target}`, "W", false],
            ["HEART", `${Math.round(hr)}`, "bpm", false],
            ["CADENCE", `${Math.round(cadence)}`, "rpm", false],
          ] as const
        ).map(([label, v, unit, big]) => (
          <div key={label} style={{ background: "#fff", borderRadius: 14, padding: landscape ? "10px 14px" : "14px 16px" }}>
            <div style={{ fontSize: 12, fontWeight: 700, letterSpacing: 1, opacity: 0.55 }}>{label}</div>
            <div style={{ ...F.lap, fontSize: big && landscape ? 64 : landscape ? 46 : 52, lineHeight: 1.05 }}>
              {v}
              <span style={{ fontSize: 15, fontWeight: 700, marginLeft: 4, opacity: 0.5 }}>{unit}</span>
            </div>
          </div>
        ))}
      </div>
      {/* Interval chart */}
      <svg
        width={W - 120}
        height={landscape ? 150 : 200}
        style={{ position: "absolute", left: landscape ? 70 : 24, bottom: landscape ? 36 : 120 }}
      >
        {blocks.map((b, i) => (
          <rect
            key={i}
            x={i * bw + 1}
            y={(landscape ? 150 : 200) * (1 - b / 320)}
            width={bw - 2}
            height={(landscape ? 150 : 200) * (b / 320)}
            fill={i / blocks.length < progress ? "#E8743B" : "#E9DFCF"}
            rx="3"
          />
        ))}
        <rect x={progress * (W - 120)} y="0" width="3" height={landscape ? 150 : 200} fill={C.espresso} />
      </svg>
    </div>
  );
};

/** The Ride picture-in-picture card. */
export const PipCard: React.FC<{ power: number; cadence: number; hr: number; target: number; time: string; style?: React.CSSProperties }> = ({
  power,
  cadence,
  hr,
  target,
  time,
  style,
}) => (
  <div
    style={{
      width: 300,
      height: 170,
      borderRadius: 18,
      background: C.espresso,
      color: "#F6F3EC",
      padding: "16px 20px",
      boxShadow: "0 20px 50px rgba(0,0,0,0.45)",
      display: "grid",
      gridTemplateColumns: "1fr 1fr 1fr",
      columnGap: 12,
      rowGap: 8,
      ...style,
    }}
  >
    {(
      [
        ["W", Math.round(power)],
        ["rpm", Math.round(cadence)],
        ["bpm", Math.round(hr)],
      ] as const
    ).map(([u, v]) => (
      <div key={u}>
        <div style={{ ...F.lap, fontSize: 30, lineHeight: 1 }}>{v}</div>
        <div style={{ fontSize: 13, fontWeight: 600, opacity: 0.6 }}>{u}</div>
      </div>
    ))}
    <div style={{ gridColumn: "1 / 4", display: "flex", justifyContent: "space-between", fontSize: 15, fontWeight: 600, opacity: 0.8, alignSelf: "end" }}>
      <span>{time}</span>
      <span>ERG {target} W</span>
    </div>
  </div>
);
