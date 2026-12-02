import React from "react";
import { C, F } from "../theme";

const KW = /\b(const|let|await|async|function|return|if|new|of|for|try|catch|typeof|undefined|null|true|false)\b/;

// Tiny JS highlighter: strings, comments, keywords, numbers, calls.
const highlight = (line: string) => {
  const out: React.ReactNode[] = [];
  const re = /(\/\/.*$)|('[^']*'?|"[^"]*"?|`[^`]*`?)|(\b\d+\b)|([A-Za-z_$][\w$]*)(?=\()|([A-Za-z_$][\w$]*)|(\s+)|(.)/g;
  let m: RegExpExecArray | null;
  let i = 0;
  while ((m = re.exec(line))) {
    const [t, com, str, num, call, word] = m;
    let color = "#D7DAE0";
    if (com) color = "#6B7280";
    else if (str) color = "#9BD58A";
    else if (num) color = "#F5B36B";
    else if (call) color = C.azur;
    else if (word && KW.test(word)) color = "#E58FB6";
    out.push(
      <span key={i++} style={{ color, fontStyle: com ? "italic" : undefined }}>
        {t}
      </span>,
    );
  }
  return out;
};

/** A code editor card. `text` may be partially typed; a caret follows the last char. */
export const CodeBlock: React.FC<{
  text: string;
  title?: string;
  fontSize?: number;
  caret?: boolean;
  highlightLines?: number[];
  style?: React.CSSProperties;
}> = ({ text, title = "app.js", fontSize = 26, caret = true, highlightLines = [], style }) => {
  const lines = text.split("\n");
  return (
    <div style={{ background: C.code, borderRadius: 18, overflow: "hidden", boxShadow: "0 30px 70px rgba(0,0,0,0.25)", ...style }}>
      <div style={{ display: "flex", alignItems: "center", gap: 8, padding: "14px 20px", background: C.codeLine }}>
        {["#FF5F57", "#FEBC2E", "#28C840"].map((c) => (
          <div key={c} style={{ width: 13, height: 13, borderRadius: 7, background: c }} />
        ))}
        <span style={{ ...F.mono, color: "#9CA3AF", fontSize: 17, marginLeft: 12 }}>{title}</span>
      </div>
      <div style={{ ...F.mono, fontSize, lineHeight: 1.55, padding: "20px 28px", whiteSpace: "pre" }}>
        {lines.map((l, i) => (
          <div key={i} style={{ background: highlightLines.includes(i) ? "rgba(143,203,232,0.12)" : undefined, margin: "0 -28px", padding: "0 28px" }}>
            {highlight(l)}
            {caret && i === lines.length - 1 && <span style={{ background: C.azur, display: "inline-block", width: fontSize * 0.55, height: fontSize * 1.1, verticalAlign: "text-bottom" }} />}
            {l === "" && "​"}
          </div>
        ))}
      </div>
    </div>
  );
};

/** A dev-tools style console. */
export const Console: React.FC<{ lines: { text: string; color?: string }[]; title?: string; style?: React.CSSProperties; fontSize?: number }> = ({
  lines,
  title = "Console",
  style,
  fontSize = 21,
}) => (
  <div style={{ background: "#0E0F12", borderRadius: 18, overflow: "hidden", ...style }}>
    <div style={{ padding: "12px 20px", background: "#1A1B20", ...F.mono, color: "#9CA3AF", fontSize: 16 }}>{title}</div>
    <div style={{ ...F.mono, fontSize, lineHeight: 1.6, padding: "14px 22px", whiteSpace: "pre-wrap" }}>
      {lines.map((l, i) => (
        <div key={i} style={{ color: l.color ?? "#D7DAE0" }}>
          {l.text}
        </div>
      ))}
    </div>
  </div>
);
