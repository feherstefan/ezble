import React from "react";
import { AbsoluteFill, interpolate, useCurrentFrame } from "remotion";
import { C, F } from "../theme";
import { useScene } from "../Timeline";
import { clamp, ease, enter, pop } from "../ui/anim";
import { BrowserBand, DeviceLane, LaneProps, PairingSheet } from "../ui/Lanes";
import { LaneLines, Split, Stat, Wordmark } from "../ui/Layout";
import { Phone, StatusBar } from "../ui/Phone";
import { PipCard, RideView } from "../ui/Ride";
import { CharacteristicScreen, ScannerList } from "../ui/Scanner";
import { CodeBlock } from "../ui/Code";

// 1 — Devices the web can't see.
const Hook: React.FC = () => {
  const f = useCurrentFrame();
  const { cue } = useScene();
  const devices: [string, LaneProps["kind"], string][] = [
    ["Smart trainer", "trainer", "trainer"],
    ["Heart-rate strap", "heart", "heart"],
    ["Sensors", "sensor", "sensors"],
  ];
  const gone = ease(f, cue("iphone", 90), 24);
  return (
    <AbsoluteFill style={{ background: C.ground, alignItems: "center", justifyContent: "center", ...F.body }}>
      <div style={{ display: "flex", gap: 24, marginTop: -120 }}>
        {devices.map(([name, kind, word], i) => {
          const p = pop(f, cue(word, 10 + i * 20));
          return (
            <div key={name} style={{ width: 330, zoom: 1.6, transform: `scale(${0.85 + 0.15 * p})`, opacity: p }}>
              <DeviceLane
                name={name}
                kind={kind}
                state={gone > 0.5 ? "away" : "available"}
                stateWord={gone > 0.5 ? "Not visible to the web" : "Available"}
                rssi={[-54, -62, -67][i]}
              />
            </div>
          );
        })}
      </div>
      <div style={{ position: "absolute", bottom: 210, textAlign: "center", ...enter(f, cue("safari", 150)) }}>
        <div style={{ ...F.mono, fontSize: 44, color: C.ink }}>
          navigator.bluetooth <span style={{ opacity: 0.5 }}>→</span> <span style={{ color: "#8A8A8E" }}>undefined</span>
        </div>
        <div style={{ fontSize: 28, marginTop: 14, color: C.secondary, fontWeight: 600 }}>Safari on iPhone and iPad</div>
      </div>
    </AbsoluteFill>
  );
};

// 2 — Brand reveal on côte d'azur.
const Intro: React.FC = () => {
  const f = useCurrentFrame();
  const p = pop(f, 4);
  return (
    <AbsoluteFill style={{ background: C.azur, justifyContent: "center", paddingLeft: 160, ...F.body }}>
      <div style={{ transform: `translateX(${(1 - p) * -80}px)`, opacity: p }}>
        <Wordmark size={250} />
      </div>
      <div style={{ ...F.lap, fontSize: 52, color: C.bandInk, marginTop: 30, ...enter(f, 18) }}>Web Bluetooth for iPhone and iPad</div>
      <LaneLines from={30} y={820} />
    </AbsoluteFill>
  );
};

// 3 — Chrome code, unchanged.
const Chrome: React.FC = () => {
  const f = useCurrentFrame();
  const { cue } = useScene();
  const code = `const device = await navigator.bluetooth
  .requestDevice({ filters: [{ services: ['heart_rate'] }] });
const server = await device.gatt.connect();`;
  return (
    <Split kicker="Chrome-exact" title={<>Built for Chrome.<br />Works here.</>} body="Same API, same errors. No changes to the site.">
      <div style={{ position: "relative", width: 1100, height: 900 }}>
        <CodeBlock text={code} caret={false} fontSize={20} style={{ position: "absolute", left: 0, top: 640, width: 790, zIndex: 2, ...enter(f, 6) }} />
        <div style={{ position: "absolute", right: 60, top: 0, ...enter(f, cue("works", 30), 80) }}>
          <Phone scale={0.88}>
            <BrowserBand url="your-ble-app.dev" />
            <div style={{ padding: 24 }}>
              <div style={{ ...F.lap, fontSize: 30 }}>Heart rate</div>
              <div style={{ ...F.lap, fontSize: 120, color: C.red, marginTop: 20 }}>{Math.round(128 + 6 * Math.sin(f / 14))}</div>
              <div style={{ fontSize: 20, color: C.secondary, fontWeight: 600 }}>bpm · HRM 4F2A connected</div>
            </div>
          </Phone>
        </div>
      </div>
    </Split>
  );
};

// 4 — One-tap pairing.
const Pair: React.FC = () => {
  const f = useCurrentFrame();
  const { cue } = useScene();
  const tap = cue("tap", 70);
  const tapped = f > tap + 6;
  const lanes: LaneProps[] = [
    { name: "VANRYSEL-HT-f695", kind: "trainer", state: tapped ? "live" : "saved", rssi: -52 },
    { name: "HRM 4F2A", kind: "heart", state: "available", rssi: -61 },
    { name: "Cadence 22B7", kind: "sensor", state: "available", rssi: -74 },
    { name: "Garmin Fenix 7", kind: "heart", state: "away", rssi: -86 },
  ];
  const ring = interpolate(f, [tap, tap + 14], [0, 1], clamp);
  return (
    <Split kicker="Pairing" title={<>One tap.<br />Then it's yours.</>} body={<><b style={{ color: C.red }}>Red</b> is live. <b style={{ color: C.blue }}>Blue</b> is saved. Signal you can read from the bars.</>}>
      <Phone scale={0.98}>
        <div style={{ position: "absolute", inset: 0, background: C.paper }} />
        <div style={{ position: "absolute", inset: 0, background: `rgba(0,0,0,${0.3 * ease(f, 2)})` }} />
        <PairingSheet site="suffer.online" lanes={lanes} rise={ease(f, 2, 22)} />
        {ring > 0 && ring < 1 && (
          <div style={{ position: "absolute", left: 180 - 60 * ring, top: 336 - 60 * ring, width: 120 * ring, height: 120 * ring, borderRadius: "50%", border: `4px solid ${C.ink}`, opacity: 1 - ring }} />
        )}
      </Phone>
    </Split>
  );
};

// 5 — Zero-tap reconnect.
const Reconnect: React.FC = () => {
  const f = useCurrentFrame();
  const { cue } = useScene();
  const t0 = cue("reconnect", 50);
  const lanes: [string, LaneProps["kind"], number][] = [
    ["VANRYSEL-HT-f695", "trainer", -52],
    ["HRM 4F2A", "heart", -60],
  ];
  return (
    <Split kicker="Every launch" title={<>Nothing<br />to tap.</>} body="Saved devices reconnect on their own when you open the app.">
      <div style={{ display: "flex", alignItems: "center", gap: 90 }}>
        <Phone scale={0.95}>
          <StatusBar />
          <div style={{ padding: "20px 0" }}>
            {lanes.map(([n, k, r], i) => (
              <DeviceLane key={n} name={n} kind={k} rssi={r} state={f > t0 + i * 10 ? "live" : "saved"} stateWord={f > t0 + i * 10 ? "Connected to this iPhone" : "Reconnecting…"} />
            ))}
          </div>
        </Phone>
        <div>
          <Stat value="0" label="taps to reconnect" style={enter(f, t0)} />
          <Stat value="460 ms" label="cold start to suffer.online" style={{ marginTop: 60, ...enter(f, t0 + 12) }} />
        </div>
      </div>
    </Split>
  );
};

const ride = (f: number) => {
  const target = f < 90 ? 160 : 260;
  const k = interpolate(f, [90, 130], [0, 1], clamp);
  return { target, power: 160 + 100 * k + 4 * Math.sin(f / 5), hr: 132 + 20 * k + Math.sin(f / 20), cadence: 88 + 3 * Math.sin(f / 11) };
};

// 6 — Full-screen app mode.
const AppMode: React.FC = () => {
  const f = useCurrentFrame();
  const r = ride(f);
  return (
    <AbsoluteFill style={{ background: C.ground, alignItems: "center", ...F.body }}>
      <div style={{ marginTop: 90, textAlign: "center" }}>
        <div style={{ ...F.lap, fontSize: 64, ...enter(f, 2) }}>App mode for suffer.online</div>
        <div style={{ fontSize: 30, fontWeight: 500, opacity: 0.7, marginTop: 14, ...enter(f, 10) }}>Full screen. No browser chrome. No stray swipes mid-interval.</div>
      </div>
      <div style={{ marginTop: 60, ...enter(f, 8, 80) }}>
        <Phone landscape scale={1.18}>
          <RideView frame={f} {...r} landscape exitOpacity={interpolate(f, [120, 138], [1, 0.4], clamp)} />
        </Phone>
      </div>
    </AbsoluteFill>
  );
};

// 7 — ERG control.
const Erg: React.FC = () => {
  const f = useCurrentFrame();
  const { cue } = useScene();
  const W = 900, H = 420;
  const steps = [150, 150, 250, 250, 180, 300, 300, 200];
  const sx = (i: number) => (i / steps.length) * W;
  const sy = (w: number) => H - (w / 340) * H;
  const draw = ease(f, 6, 120);
  const pts = Array.from({ length: 160 }, (_, i) => {
    const x = (i / 159) * W;
    const idx = Math.min(steps.length - 1, Math.floor((x / W) * steps.length));
    const prev = steps[Math.max(0, idx - 1)];
    const local = ((x / W) * steps.length) % 1;
    const w = prev + (steps[idx] - prev) * Math.min(1, local * 6) + 3 * Math.sin(i);
    return `${x},${sy(w)}`;
  });
  return (
    <Split kicker="ERG" title={<>Full trainer control.</>} body={<>Decathlon Van Rysel included.</>}>
      <div>
        <svg width={W} height={H + 20} style={{ overflow: "visible" }}>
          {steps.map((w, i) => (
            <rect key={i} x={sx(i) + 2} y={sy(w)} width={W / steps.length - 4} height={H - sy(w)} fill="#E4EEF4" />
          ))}
          <clipPath id="erg">
            <rect width={W * draw} height={H + 20} />
          </clipPath>
          <polyline points={pts.join(" ")} fill="none" stroke={C.red} strokeWidth={6} strokeLinejoin="round" clipPath="url(#erg)" />
          <line x1={0} x2={W} y1={H} y2={H} stroke={C.ink} strokeWidth={4} />
        </svg>
        <div style={{ display: "flex", gap: 80, marginTop: 50 }}>
          <Stat value="57–165 ms" label="power target acknowledged" style={enter(f, cue("fifth", 120))} />
        </div>
      </div>
    </Split>
  );
};

// 8 — Ride picture-in-picture.
const Pip: React.FC = () => {
  const f = useCurrentFrame();
  const { cue } = useScene();
  const r = ride(f + 150);
  const p = pop(f, cue("picture", 40));
  return (
    <Split kicker="Ride PiP" title={<>Step out.<br />Keep riding.</>} body="Power, cadence and heart rate stay in view while you use another app.">
      <Phone scale={0.98} dark>
        <div style={{ position: "absolute", inset: 0, background: "#2A2C33" }}>
          <StatusBar light />
          <div style={{ display: "grid", gridTemplateColumns: "repeat(4, 62px)", gap: "28px 30px", padding: "40px 32px" }}>
            {Array.from({ length: 16 }, (_, i) => (
              <div key={i} style={{ width: 62, height: 62, borderRadius: 16, background: ["#4A5060", "#5B6274", "#3E4452"][i % 3] }} />
            ))}
          </div>
        </div>
        <PipCard {...r} time="24:18" style={{ position: "absolute", left: 51, top: 560, transform: `scale(${0.4 + 0.6 * p})`, opacity: p, transformOrigin: "center" }} />
      </Phone>
    </Split>
  );
};

// 9 — Scanner.
const Scanner: React.FC = () => {
  const f = useCurrentFrame();
  const { cue } = useScene();
  const swap = cue("reads", 80);
  const n = Math.min(4, Math.floor(f / 10));
  const log = Array.from({ length: Math.max(0, Math.min(7, Math.floor((f - swap) / 8))) }, (_, i) => ({
    t: `14:02:${(11 + i).toString().padStart(2, "0")}.${(120 + i * 37) % 1000}`,
    kind: "NOTIFY",
    hex: `00 ${(128 + ((i * 3) % 7)).toString(16).toUpperCase()}`,
  }));
  return (
    <Split kicker="Scanner" title={<>Look under<br />the hood.</>} body="Read, write and listen to any device, natively.">
      <Phone scale={0.98}>{f < swap ? <ScannerList visible={n} /> : <CharacteristicScreen log={log} />}</Phone>
    </Split>
  );
};

// 10 — Outro.
const Outro: React.FC = () => {
  const f = useCurrentFrame();
  return (
    <AbsoluteFill style={{ background: C.azur, alignItems: "center", justifyContent: "center", ...F.body }}>
      <div style={{ transform: `scale(${0.9 + 0.1 * pop(f, 2)})` }}>
        <Wordmark size={240} />
      </div>
      <div style={{ ...F.lap, fontSize: 50, color: C.bandInk, marginTop: 30, ...enter(f, 14) }}>Web Bluetooth on iPhone, done right.</div>
      <LaneLines from={20} y={880} />
    </AbsoluteFill>
  );
};

export const promoScenes: Record<string, React.FC> = {
  hook: Hook,
  intro: Intro,
  chrome: Chrome,
  pair: Pair,
  reconnect: Reconnect,
  appmode: AppMode,
  erg: Erg,
  pip: Pip,
  scanner: Scanner,
  outro: Outro,
};
