import React from "react";
import { C, F } from "../theme";

export type Kind = "trainer" | "heart" | "sensor";
export type LaneState = "live" | "saved" | "available" | "away";

const stateColor = (st: LaneState) =>
  st === "live" ? C.red : st === "saved" ? C.blue : st === "available" ? C.ink : C.secondary;

export const KindIcon: React.FC<{ kind: Kind; color: string; size?: number }> = ({ kind, color, size = 26 }) => {
  const sw = 2.4;
  if (kind === "heart")
    return (
      <svg width={size} height={size} viewBox="0 0 24 24">
        <path
          d="M12 20.5s-7.5-4.6-7.5-10.2A4.3 4.3 0 0 1 12 7.6a4.3 4.3 0 0 1 7.5 2.7c0 5.6-7.5 10.2-7.5 10.2z"
          fill={color}
        />
      </svg>
    );
  if (kind === "trainer")
    return (
      <svg width={size} height={size} viewBox="0 0 24 24" fill="none" stroke={color} strokeWidth={sw} strokeLinecap="round" strokeLinejoin="round">
        <circle cx="5.5" cy="16" r="3.8" />
        <circle cx="18.5" cy="16" r="3.8" />
        <path d="M5.5 16 9.5 8h6.5l2.5 8M9.5 8 12 16h-6.5M14.5 5.5h2" />
      </svg>
    );
  return (
    <svg width={size} height={size} viewBox="0 0 24 24" fill="none" stroke={color} strokeWidth={sw} strokeLinecap="round">
      <circle cx="12" cy="12" r="2" fill={color} stroke="none" />
      <path d="M8 8a5.6 5.6 0 0 0 0 8M16 8a5.6 5.6 0 0 1 0 8M5 5a9.8 9.8 0 0 0 0 14M19 5a9.8 9.8 0 0 1 0 14" />
    </svg>
  );
};

export const LapNumber: React.FC<{ value: number | "LIVE"; dim?: boolean; size?: number }> = ({ value, dim, size = 22 }) =>
  value === "LIVE" ? (
    <div style={{ ...F.lap, fontSize: size, color: C.red }}>LIVE</div>
  ) : (
    <div style={{ textAlign: "right", opacity: dim ? 0.45 : 1 }}>
      <div style={{ ...F.lap, fontSize: size, lineHeight: 1.1, color: C.ink }}>
        {value < 0 ? `−${Math.abs(value)}` : value}
      </div>
      <div style={{ fontSize: 11, fontWeight: 600, color: C.secondary }}>dBm</div>
    </div>
  );

export type LaneProps = {
  name: string;
  kind: Kind;
  state: LaneState;
  rssi: number;
  stateWord?: string;
  icon?: boolean;
  detail?: string;
  style?: React.CSSProperties;
};

/** The signature component: one device, one lane, one painted line. */
export const DeviceLane: React.FC<LaneProps> = ({ name, kind, state, rssi, stateWord, icon = true, detail, style }) => {
  const col = stateColor(state);
  const word =
    stateWord ?? (state === "live" ? "Connected" : state === "saved" ? "Last used" : state === "available" ? "Available" : "Out of reach");
  const kindWord = kind === "trainer" ? "trainer" : kind === "heart" ? "heart rate" : "sensor";
  return (
    <div style={{ background: C.lane, position: "relative", marginBottom: 8, ...style }}>
      <div style={{ display: "flex", alignItems: "center", padding: "14px 20px", minHeight: 64, gap: 12 }}>
        {icon && (
          <div style={{ width: 30, display: "flex", justifyContent: "center" }}>
            <KindIcon kind={kind} color={state === "away" ? C.secondary : col} />
          </div>
        )}
        <div style={{ flex: 1, minWidth: 0 }}>
          <div style={{ fontSize: 17, fontWeight: 600, color: C.ink, whiteSpace: "nowrap" }}>{name}</div>
          <div style={{ fontSize: 13, marginTop: 2, whiteSpace: "nowrap" }}>
            {detail ? (
              <span style={{ color: C.secondary }}>{detail}</span>
            ) : (
              <>
                <span style={{ color: state === "away" ? C.secondary : col, fontWeight: 600 }}>{word}</span>
                <span style={{ color: C.secondary }}> · {kindWord}</span>
              </>
            )}
          </div>
        </div>
        <LapNumber value={state === "live" ? "LIVE" : rssi} dim={rssi < -80} />
      </div>
      <div
        style={{
          position: "absolute",
          left: 0,
          right: 0,
          bottom: 0,
          height: state === "away" ? 1 : 4,
          background: state === "away" ? C.ink : col,
          opacity: state === "away" ? 0.45 : 1,
        }}
      />
    </div>
  );
};

export const Legend: React.FC<{ style?: React.CSSProperties }> = ({ style }) => (
  <div style={{ background: C.azur, padding: "14px 24px 30px", display: "flex", gap: 16, ...style }}>
    {(
      [
        ["Live", C.red, 4],
        ["Saved", C.blue, 4],
        ["Available", C.bandInk, 4],
        ["Out of reach", C.bandInk, 1],
      ] as const
    ).map(([label, col, h]) => (
      <div key={label} style={{ display: "flex", alignItems: "center", gap: 6, fontSize: 12, fontWeight: 500, color: C.bandInk }}>
        <div style={{ width: 18, height: h, background: col }} />
        {label}
      </div>
    ))}
  </div>
);

/** The native device chooser sheet: côte d'azur band, lanes, legend. */
export const PairingSheet: React.FC<{
  site: string;
  lanes: LaneProps[];
  rise: number; // 0..1
}> = ({ site, lanes, rise }) => (
  <div
    style={{
      position: "absolute",
      left: 0,
      right: 0,
      bottom: 0,
      height: 640,
      transform: `translateY(${(1 - rise) * 660}px)`,
      borderRadius: "38px 38px 0 0",
      overflow: "hidden",
      background: C.ground,
      display: "flex",
      flexDirection: "column",
    }}
  >
    <div style={{ background: C.azur, padding: "12px 20px 16px" }}>
      <div style={{ width: 36, height: 5, borderRadius: 3, background: "rgba(18,19,22,0.3)", margin: "0 auto 14px" }} />
      <div style={{ display: "flex", justifyContent: "space-between", fontSize: 17, color: C.bandInk, marginBottom: 14 }}>
        <span>Cancel</span>
      </div>
      <div style={{ ...F.lap, fontSize: 24, lineHeight: 1.2, color: C.bandInk }}>Pair with {site}</div>
      <div style={{ fontSize: 13, color: "rgba(18,19,22,0.75)", marginTop: 4 }}>Tap a device to give this site access.</div>
    </div>
    <div style={{ paddingTop: 8, flex: 1 }}>
      {lanes.map((l) => (
        <DeviceLane key={l.name} {...l} />
      ))}
    </div>
    <Legend />
  </div>
);

/** Browser band: measurement ink under the status bar, white address field. */
export const BrowserBand: React.FC<{ url: string; progress?: number }> = ({ url, progress = 1 }) => (
  <div style={{ background: C.ink, paddingTop: 54, position: "relative" }}>
    <div style={{ display: "flex", alignItems: "center", gap: 14, padding: "8px 16px 12px", color: "#fff", fontSize: 20, fontWeight: 600 }}>
      <span>‹</span>
      <span style={{ opacity: 0.4 }}>›</span>
      <div
        style={{
          flex: 1,
          height: 36,
          background: "#fff",
          borderRadius: 8,
          display: "flex",
          alignItems: "center",
          padding: "0 10px",
          fontSize: 15,
          fontWeight: 500,
          color: C.bandInk,
        }}
      >
        {url}
      </div>
      <span style={{ fontSize: 18 }}>↻</span>
    </div>
    {progress < 1 && (
      <div style={{ position: "absolute", left: 0, bottom: 0, height: 3, width: `${progress * 100}%`, background: C.azur }} />
    )}
  </div>
);
