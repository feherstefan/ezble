import React from "react";
import { AbsoluteFill, interpolate, useCurrentFrame } from "remotion";
import { C, F } from "../theme";
import { useScene } from "../Timeline";
import { clamp, ease, enter, pop, typed } from "../ui/anim";
import { CodeBlock, Console } from "../ui/Code";
import { BrowserBand, LaneProps, PairingSheet } from "../ui/Lanes";
import { LaneLines, Split, Wordmark } from "../ui/Layout";
import { Phone } from "../ui/Phone";
import { CharacteristicScreen, ScannerList } from "../ui/Scanner";

const DARK = "#0B0C0F";
const ok = "#7FD47F";
const dim = "#7C8190";

// 1 — Works everywhere except iPhone.
const Problem: React.FC = () => {
  const f = useCurrentFrame();
  const { cue } = useScene();
  const rows: [string, boolean, string][] = [
    ["Chrome · Android", true, "android"],
    ["Chrome · macOS", true, "mac"],
    ["Chrome · Windows", true, "windows"],
    ["Safari · iPhone", false, "iphone"],
  ];
  return (
    <AbsoluteFill style={{ background: DARK, color: "#fff", padding: "0 160px 80px", justifyContent: "center", ...F.body }}>
      <div style={{ ...F.lap, fontSize: 64, ...enter(f, 2) }}>You built a Web Bluetooth app.</div>
      <div style={{ marginTop: 70, display: "flex", flexDirection: "column", gap: 26 }}>
        {rows.map(([label, good, word], i) => (
          <div key={label} style={{ display: "flex", alignItems: "center", gap: 40, ...enter(f, cue(word, 30 + i * 20)) }}>
            <div style={{ width: 520, fontSize: 40, fontWeight: 600 }}>{label}</div>
            <div style={{ ...F.mono, fontSize: 36, color: good ? ok : "#F2B705" }}>
              {good ? "navigator.bluetooth ✓" : "navigator.bluetooth === undefined"}
            </div>
          </div>
        ))}
      </div>
    </AbsoluteFill>
  );
};

// 2 — Architecture: page → polyfill → bridge → CoreBluetooth.
const What: React.FC = () => {
  const f = useCurrentFrame();
  const { cue } = useScene();
  const boxes: [string, string, string][] = [
    ["Your page", "unchanged JS", "ez"],
    ["navigator.bluetooth", "injected before your first script", "injects"],
    ["WebBluetoothBridge", "WKWebView message handler", "bridges"],
    ["CoreBluetooth", "on its own queue", "core"],
  ];
  const packet = ((f - cue("bridges", 120)) % 60) / 60;
  return (
    <AbsoluteFill style={{ background: C.ground, ...F.body }}>
      <div style={{ padding: "110px 140px 0" }}>
        <Wordmark size={90} />
        <div style={{ fontSize: 34, fontWeight: 500, marginTop: 16, opacity: 0.75, ...enter(f, 6) }}>An iOS browser with Web Bluetooth built in.</div>
      </div>
      <div style={{ position: "absolute", top: 480, left: 140, right: 140, display: "flex", justifyContent: "space-between" }}>
        {boxes.map(([t, sub, word], i) => {
          const p = pop(f, cue(word, 20 + i * 25));
          return (
            <div key={t} style={{ width: 340, opacity: p, transform: `translateY(${(1 - p) * 30}px)`, zIndex: 1 }}>
              <div style={{ background: i === 1 ? C.azur : C.lane, padding: "26px 24px", position: "relative" }}>
                <div style={{ ...(i === 0 ? F.lap : F.mono), fontSize: i === 0 ? 30 : 26, fontWeight: i === 0 ? 900 : 600 }}>{t}</div>
                <div style={{ fontSize: 20, marginTop: 8, color: C.secondary }}>{sub}</div>
                <div style={{ position: "absolute", left: 0, right: 0, bottom: 0, height: 4, background: C.ink }} />
              </div>
            </div>
          );
        })}
      </div>
      {/* connecting line + packets */}
      <div style={{ position: "absolute", top: 533, left: 310, width: 1300, height: 4, background: C.ink, opacity: ease(f, cue("bridges", 120)) }} />
      {f > cue("bridges", 120) &&
        [0, 0.33, 0.66].map((o) => (
          <div key={o} style={{ position: "absolute", top: 525, left: 310 + (((packet + o) % 1) * 1300), width: 20, height: 20, borderRadius: 10, background: C.red }} />
        ))}
    </AbsoluteFill>
  );
};

// 3 — requestDevice → native chooser.
const Request: React.FC = () => {
  const f = useCurrentFrame();
  const { cue } = useScene();
  const code = `const device = await navigator.bluetooth.requestDevice({
  filters: [{ services: ['heart_rate'] }],
});
console.log(device.name);`;
  const sheetAt = cue("native", 90);
  const tapAt = cue("taps", 170);
  const lanes: LaneProps[] = [
    { name: "HRM 4F2A", kind: "heart", state: f > tapAt + 6 ? "live" : "available", rssi: -58 },
    { name: "Garmin Fenix 7", kind: "heart", state: "available", rssi: -71 },
    { name: "HRM 91C0", kind: "heart", state: "away", rssi: -89 },
  ];
  return (
    <AbsoluteFill style={{ background: C.ground, flexDirection: "row", alignItems: "center", gap: 80, padding: "0 120px", ...F.body }}>
      <div style={{ flex: 1 }}>
        <CodeBlock text={typed(code, f, cue("call", 40), 50)} fontSize={24} />
        <Console
          style={{ marginTop: 30, ...enter(f, tapAt + 10) }}
          lines={f > tapAt + 10 ? [{ text: "› BluetoothDevice { id: 'k3Qd…', name: 'HRM 4F2A' }", color: ok }, { text: "HRM 4F2A" }] : []}
        />
      </div>
      <Phone scale={0.95}>
        <BrowserBand url="your-ble-app.dev" />
        <div style={{ padding: 24 }}>
          <div style={{ ...F.lap, fontSize: 28 }}>Heart rate monitor</div>
          {f > tapAt + 20 && (
            <div style={{ ...enter(f, tapAt + 20) }}>
              <div style={{ ...F.lap, fontSize: 120, color: C.red, marginTop: 30 }}>{Math.round(126 + 5 * Math.sin(f / 13))}</div>
              <div style={{ fontSize: 20, color: C.secondary, fontWeight: 600 }}>bpm · HRM 4F2A</div>
            </div>
          )}
        </div>
        <div style={{ position: "absolute", inset: 0, background: `rgba(0,0,0,${0.3 * ease(f, sheetAt) * (1 - ease(f, tapAt + 20, 16))})` }} />
        <PairingSheet site="your-ble-app.dev" lanes={lanes} rise={ease(f, sheetAt, 22) * (1 - ease(f, tapAt + 20, 16))} />
      </Phone>
    </AbsoluteFill>
  );
};

// 4 — GATT + notifications.
const Gatt: React.FC = () => {
  const f = useCurrentFrame();
  const { cue } = useScene();
  const code = `const server = await device.gatt.connect();
const service = await server.getPrimaryService('heart_rate');
const ch = await service.getCharacteristic('heart_rate_measurement');
await ch.startNotifications();
ch.addEventListener('characteristicvaluechanged', (e) => {
  console.log(e.target.value.getUint8(1), 'bpm');
});`;
  const listenAt = cue("listen", 150);
  const n = Math.max(0, Math.floor((f - listenAt) / 12));
  const lines = Array.from({ length: Math.min(n, 8) }, (_, i) => ({ text: `${126 + ((i * 7) % 9)} bpm` }));
  return (
    <AbsoluteFill style={{ background: C.ground, padding: "110px 120px", ...F.body }}>
      <div style={{ ...F.lap, fontSize: 56, ...enter(f, 2) }}>The GATT API you already know</div>
      <div style={{ display: "flex", gap: 40, marginTop: 50 }}>
        <CodeBlock text={typed(code, f, 20, 45)} fontSize={23} style={{ flex: 1 }} />
        <Console title="Console" lines={lines} style={{ width: 360 }} />
      </div>
      <div style={{ display: "flex", gap: 20, marginTop: 36, ...enter(f, cue("writes", 260)) }}>
        {["writeValueWithResponse()", "writeValueWithoutResponse()"].map((t) => (
          <div key={t} style={{ ...F.mono, fontSize: 24, background: C.lane, padding: "12px 20px", borderBottom: `4px solid ${C.ink}` }}>
            {t}
          </div>
        ))}
      </div>
    </AbsoluteFill>
  );
};

// 5 — Same errors as Chrome.
const Errors: React.FC = () => {
  const f = useCurrentFrame();
  const { cue } = useScene();
  const msg = "NotFoundError: User cancelled the requestDevice() chooser.";
  const at = cue("cancels", 60);
  return (
    <AbsoluteFill style={{ background: C.ground, padding: "0 140px 80px", justifyContent: "center", ...F.body }}>
      <div style={{ ...F.lap, fontSize: 72, ...enter(f, 2) }}>Chrome's errors, exactly.</div>
      <div style={{ display: "flex", gap: 40, marginTop: 80 }}>
        {["Chrome", "EZ BLE"].map((who, i) => (
          <Console
            key={who}
            title={who}
            fontSize={28}
            style={{ flex: 1, ...enter(f, at + i * 14) }}
            lines={[
              { text: "› await navigator.bluetooth.requestDevice({…})", color: dim },
              { text: `✕ ${msg}`, color: "#F2B705" },
            ]}
          />
        ))}
      </div>
      <div style={{ fontSize: 32, fontWeight: 600, marginTop: 50, opacity: 0.75, ...enter(f, cue("handling", 200)) }}>
        Same name, same message shape. Your error handling just works.
      </div>
    </AbsoluteFill>
  );
};

// 6 — Per-site grants.
const Grants: React.FC = () => {
  const f = useCurrentFrame();
  const { cue } = useScene();
  const code = `const devices = await navigator.bluetooth.getDevices();
// → only devices granted to this origin, stable ids`;
  const rows: [string, string][] = [
    ["your-ble-app.dev", "HRM 4F2A · id k3Qd…"],
    ["suffer.online", "VANRYSEL-HT-f695 · id 9xTb…"],
    ["some-other.site", "—"],
  ];
  return (
    <Split kicker="Per-site permissions" title={<>Each origin sees only its own devices.</>} leftWidth={820}>
      <div style={{ width: 950 }}>
        <CodeBlock text={code} caret={false} fontSize={22} style={enter(f, 6)} />
        <div style={{ marginTop: 30 }}>
          {rows.map(([o, d], i) => (
            <div key={o} style={{ background: C.lane, marginBottom: 8, padding: "18px 24px", display: "flex", justifyContent: "space-between", position: "relative", ...enter(f, cue("origin", 60) + i * 10) }}>
              <span style={{ ...F.mono, fontSize: 24 }}>{o}</span>
              <span style={{ fontSize: 24, fontWeight: 600, color: d === "—" ? C.secondary : C.blue }}>{d}</span>
              <div style={{ position: "absolute", left: 0, right: 0, bottom: 0, height: d === "—" ? 1 : 4, background: d === "—" ? C.ink : C.blue, opacity: d === "—" ? 0.45 : 1 }} />
            </div>
          ))}
        </div>
        <div style={{ display: "flex", gap: 16, marginTop: 24, flexWrap: "wrap", ...enter(f, cue("watch", 200)) }}>
          {["watchAdvertisements()", "forget()", "getAvailability()"].map((t) => (
            <div key={t} style={{ ...F.mono, fontSize: 22, background: C.lane, padding: "10px 18px", borderBottom: `4px solid ${C.ink}` }}>
              {t}
            </div>
          ))}
        </div>
      </div>
    </Split>
  );
};

// 7 — Native log.
const Log: React.FC = () => {
  const f = useCurrentFrame();
  const { cue } = useScene();
  const code = `EZBLE.onLog((entry) => console.log(entry));`;
  const start = cue("streams", 90);
  const entries = [
    `{ ev: 'ezble.manager.state', t: 12, state: 'poweredOn' }`,
    `{ ev: 'ezble.scan.start', t: 40, consumers: 1 }`,
    `{ ev: 'ezble.connect', t: 1204, device: 'VANRYSEL-HT-f695' }`,
    `{ ev: 'ezble.connected', t: 1517, device: 'VANRYSEL-HT-f695', ms: 313 }`,
    `{ ev: 'ezble.att', t: 1688, device: 'VANRYSEL-HT-f695', op: 'write 2AD9', ms: 57 }`,
    `{ ev: 'ezble.att', t: 1990, device: 'VANRYSEL-HT-f695', op: 'read 2ACC', ms: 41 }`,
    `{ ev: 'ezble.disconnected', t: 9031, device: 'HRM 4F2A', error: 'NetworkError: …' }`,
  ];
  const n = Math.max(0, Math.floor((f - start) / 14));
  return (
    <AbsoluteFill style={{ background: DARK, padding: "100px 120px", color: "#fff", ...F.body }}>
      <div style={{ ...F.lap, fontSize: 56, ...enter(f, 2) }}>window.EZBLE</div>
      <div style={{ fontSize: 30, opacity: 0.7, marginTop: 12, ...enter(f, 8) }}>The native Bluetooth log, in your page. Real codes, real timings, with backlog.</div>
      <CodeBlock text={typed(code, f, 20, 40)} fontSize={26} style={{ marginTop: 40 }} />
      <Console
        style={{ marginTop: 24 }}
        fontSize={21}
        lines={entries.slice(0, n).map((e) => ({ text: e, color: e.includes("disconnected") ? "#F2B705" : e.includes("att") ? ok : "#D7DAE0" }))}
      />
    </AbsoluteFill>
  );
};

// 8 — Detection.
const Detect: React.FC = () => {
  const f = useCurrentFrame();
  const { cue } = useScene();
  const ua = "Mozilla/5.0 (iPhone; CPU iPhone OS 26_1 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148 ";
  const hi = ease(f, cue("token", 40), 14);
  const code = `if (/EZBLE\\//.test(navigator.userAgent)) {
  const { app, bridge } = await EZBLE.ready;
  // app: '0.1', bridge: '0.3'
}`;
  return (
    <AbsoluteFill style={{ background: C.ground, padding: "0 140px 80px", justifyContent: "center", ...F.body }}>
      <div style={{ ...F.lap, fontSize: 60, ...enter(f, 2) }}>Know you're in EZ BLE</div>
      <div style={{ ...F.mono, fontSize: 28, lineHeight: 1.6, marginTop: 60, background: C.lane, padding: "24px 30px", ...enter(f, 10) }}>
        {ua}
        <span style={{ background: `rgba(143,203,232,${hi})`, fontWeight: 700, padding: "2px 6px" }}>EZBLE/0.1</span>
      </div>
      <CodeBlock text={code} caret={false} fontSize={26} style={{ marginTop: 40, width: 1000, ...enter(f, cue("await", 120)) }} />
    </AbsoluteFill>
  );
};

// 9 — Scanner.
const Scanner: React.FC = () => {
  const f = useCurrentFrame();
  const { cue } = useScene();
  const swap = cue("read", 150);
  const log = Array.from({ length: Math.max(0, Math.min(7, Math.floor((f - swap) / 8))) }, (_, i) => ({
    t: `14:02:${(11 + i).toString().padStart(2, "0")}.${(120 + i * 37) % 1000}`,
    kind: "NOTIFY",
    hex: `00 ${(128 + ((i * 3) % 7)).toString(16).toUpperCase()}`,
  }));
  return (
    <Split kicker="Scanner tab" title={<>A native BLE inspector.</>} body="Scan, connect, read, write and subscribe. No web code needed.">
      <Phone scale={0.98}>{f < swap ? <ScannerList visible={Math.min(4, Math.floor(f / 10))} /> : <CharacteristicScreen log={log} />}</Phone>
    </Split>
  );
};

// 10 — Outro.
const Outro: React.FC = () => {
  const f = useCurrentFrame();
  const { cue } = useScene();
  return (
    <AbsoluteFill style={{ background: C.azur, alignItems: "center", justifyContent: "center", ...F.body }}>
      <div style={{ ...F.lap, fontSize: 70, color: C.bandInk, ...enter(f, 2) }}>Write it once for Chrome.</div>
      <div style={{ display: "flex", alignItems: "baseline", gap: 30, marginTop: 30, opacity: interpolate(f, [cue("run", 40), cue("run", 40) + 12], [0, 1], clamp) }}>
        <div style={{ ...F.lap, fontSize: 70, color: C.bandInk }}>Run it on iPhone with</div>
        <Wordmark size={110} />
      </div>
      <LaneLines from={cue("run", 40)} y={860} />
    </AbsoluteFill>
  );
};

export const devScenes: Record<string, React.FC> = {
  problem: Problem,
  what: What,
  request: Request,
  gatt: Gatt,
  errors: Errors,
  grants: Grants,
  log: Log,
  detect: Detect,
  scanner: Scanner,
  outro: Outro,
};
