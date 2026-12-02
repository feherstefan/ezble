// EZ BLE "Velodrome Lines" palette and type, from DESIGN.md.
export const C = {
  azur: "#8FCBE8",
  bandInk: "#121316",
  red: "#D6262E",
  blue: "#1B4FB3",
  ink: "#121316",
  ground: "#F7F6F2",
  lane: "#FFFFFF",
  paper: "#F6F3EC",
  espresso: "#181715",
  secondary: "rgba(60,60,67,0.6)",
  warn: "#F2B705",
  // Dark code surfaces (dev video)
  code: "#16171B",
  codeLine: "#24262C",
};

export const FPS = 30;

// SF Pro is the system font in Chrome on macOS; `font-stretch` picks the Expanded width.
export const F = {
  lap: {
    fontFamily: "-apple-system, 'SF Pro Display', system-ui, sans-serif",
    fontWeight: 900,
    fontStretch: "expanded",
    fontVariantNumeric: "tabular-nums",
  } as React.CSSProperties,
  body: {
    fontFamily: "-apple-system, 'SF Pro Text', system-ui, sans-serif",
  } as React.CSSProperties,
  mono: {
    fontFamily: "'SF Mono', ui-monospace, Menlo, monospace",
  } as React.CSSProperties,
};
