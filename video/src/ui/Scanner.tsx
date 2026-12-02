import React from "react";
import { C, F } from "../theme";
import { DeviceLane, Legend } from "./Lanes";
import { StatusBar } from "./Phone";

const NavBar: React.FC<{ title: string; back?: string; right?: string }> = ({ title, back, right }) => (
  <div style={{ background: C.azur }}>
    <StatusBar />
    <div style={{ display: "flex", alignItems: "center", justifyContent: "space-between", padding: "6px 18px 14px", color: C.bandInk, fontSize: 17 }}>
      <span style={{ width: 90 }}>{back ? `‹ ${back}` : ""}</span>
      <span style={{ ...F.lap, fontSize: 17 }}>{title}</span>
      <span style={{ width: 90, textAlign: "right" }}>{right ?? ""}</span>
    </div>
  </div>
);

export const ScannerList: React.FC<{ visible: number }> = ({ visible }) => {
  const rows = [
    { name: "VANRYSEL-HT-f695", detail: "Fitness Machine · Cycling Power", rssi: -52 },
    { name: "HRM 4F2A", detail: "Heart Rate · Battery", rssi: -61 },
    { name: "Click V2 R", detail: "Not connectable", rssi: -70 },
    { name: "Unnamed", detail: "3F8A12C0", rssi: -88 },
  ];
  return (
    <div style={{ position: "absolute", inset: 0, display: "flex", flexDirection: "column" }}>
      <NavBar title="Scanner" right="Stop" />
      <div style={{ flex: 1, paddingTop: 8 }}>
        {rows.slice(0, visible).map((r) => (
          <DeviceLane key={r.name} name={r.name} kind="sensor" icon={false} state={r.rssi < -80 ? "away" : "available"} rssi={r.rssi} detail={r.detail} />
        ))}
      </div>
      <Legend />
    </div>
  );
};

export const CharacteristicScreen: React.FC<{ log: { t: string; kind: string; hex: string }[] }> = ({ log }) => (
  <div style={{ position: "absolute", inset: 0, display: "flex", flexDirection: "column", background: C.ground }}>
    <NavBar title="Heart Rate Measurement" back="HRM" />
    <div style={{ padding: "14px 16px", display: "flex", flexDirection: "column", gap: 12 }}>
      <div style={{ background: C.lane, borderRadius: 12, padding: "12px 16px" }}>
        <div style={{ ...F.mono, fontSize: 12, color: C.secondary }}>00002A37-0000-1000-8000-00805F9B34FB</div>
        <div style={{ fontSize: 15, marginTop: 6, fontWeight: 600 }}>Properties: Notify</div>
      </div>
      <div style={{ display: "flex", gap: 10 }}>
        {["Read", "Write", "Notify ●"].map((b, i) => (
          <div
            key={b}
            style={{
              flex: 1,
              textAlign: "center",
              padding: "11px 0",
              borderRadius: 12,
              fontWeight: 600,
              fontSize: 16,
              background: i === 2 ? C.blue : C.lane,
              color: i === 2 ? "#fff" : i === 0 ? C.blue : C.secondary,
            }}
          >
            {b}
          </div>
        ))}
      </div>
      <div style={{ background: C.lane, borderRadius: 12, padding: "8px 16px" }}>
        {log.map((l, i) => (
          <div key={i} style={{ display: "flex", gap: 10, padding: "7px 0", borderBottom: i < log.length - 1 ? "1px solid #eee" : "none", fontSize: 13 }}>
            <span style={{ ...F.mono, color: C.secondary, width: 86 }}>{l.t}</span>
            <span style={{ fontWeight: 700, fontSize: 11, width: 56, paddingTop: 1 }}>{l.kind}</span>
            <span style={{ ...F.mono }}>{l.hex}</span>
          </div>
        ))}
      </div>
    </div>
  </div>
);
