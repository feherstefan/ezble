import React from "react";
import { C, F } from "../theme";

export const SCREEN = { w: 402, h: 874 };

/** An iPhone-shaped frame. Children draw into a 402×874 pt screen. */
export const Phone: React.FC<{
  children: React.ReactNode;
  scale?: number;
  landscape?: boolean;
  dark?: boolean;
  style?: React.CSSProperties;
}> = ({ children, scale = 1, landscape = false, dark = false, style }) => {
  const w = landscape ? SCREEN.h : SCREEN.w;
  const h = landscape ? SCREEN.w : SCREEN.h;
  const bezel = 14;
  return (
    <div
      style={{
        width: w + bezel * 2,
        height: h + bezel * 2,
        borderRadius: 68,
        background: "#1d1e22",
        padding: bezel,
        boxShadow: "0 0 0 3px #3a3b40, 0 40px 80px rgba(18,19,22,0.25)",
        transform: `scale(${scale})`,
        transformOrigin: "center center",
        flexShrink: 0,
        ...style,
      }}
    >
      <div
        style={{
          width: w,
          height: h,
          borderRadius: 54,
          overflow: "hidden",
          position: "relative",
          background: dark ? C.espresso : C.ground,
          ...F.body,
        }}
      >
        {children}
        {/* Dynamic Island */}
        <div
          style={{
            position: "absolute",
            background: "#000",
            borderRadius: 20,
            ...(landscape
              ? { left: 11, top: (h - 126) / 2, width: 37, height: 126 }
              : { top: 11, left: (w - 126) / 2, width: 126, height: 37 }),
          }}
        />
      </div>
    </div>
  );
};

export const StatusBar: React.FC<{ light?: boolean }> = ({ light }) => {
  const col = light ? "#fff" : C.bandInk;
  return (
    <div
      style={{
        height: 54,
        display: "flex",
        alignItems: "center",
        justifyContent: "space-between",
        padding: "6px 34px 0 44px",
        color: col,
        fontWeight: 600,
        fontSize: 17,
      }}
    >
      <span>9:41</span>
      <span style={{ display: "flex", gap: 6, alignItems: "center" }}>
        <svg width="18" height="12" viewBox="0 0 18 12">
          {[0, 1, 2, 3].map((i) => (
            <rect key={i} x={i * 5} y={9 - i * 3} width="3" height={3 + i * 3} rx="1" fill={col} />
          ))}
        </svg>
        <svg width="27" height="13" viewBox="0 0 27 13">
          <rect x="0.5" y="0.5" width="23" height="12" rx="3.5" fill="none" stroke={col} opacity="0.4" />
          <rect x="2" y="2" width="18" height="9" rx="2" fill={col} />
          <rect x="24.5" y="4.5" width="1.5" height="4" rx="0.75" fill={col} opacity="0.4" />
        </svg>
      </span>
    </div>
  );
};
