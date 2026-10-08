import React from "react";
import { AbsoluteFill, Easing, Img, interpolate, spring, staticFile, useCurrentFrame, useVideoConfig } from "remotion";
import { claims } from "./claims";

// The app's dark-mode tokens (BSTokens.swift).
export const color = {
  bg: "#0C0C11",
  panel: "#1C1C23",
  panelRaised: "#24242D",
  line: "#2E2E39",
  text: "#F4F3FA",
  dim: "#9B99AD",
  accent: "#9C8CFF",
  active: "#3FD6C2",
  warning: "#FFB84D",
  danger: "#FF7A6E",
};
export const font = `-apple-system, "SF Pro Display", "Helvetica Neue", Helvetica, sans-serif`;
export const mono = `"SF Mono", Menlo, monospace`;

/** Layout facts for the current format: one unit is 1/1080 of the short side. */
export const useLayout = () => {
  const { width, height } = useVideoConfig();
  const landscape = width > height * 1.2;
  // Wide frames have room to spare: everything a little bigger.
  const u = (Math.min(width, height) / 1080) * (landscape ? 1.15 : 1);
  return { width, height, u, portrait: height > width, landscape };
};

/** 0 → 1 with a soft spring, starting at `from`. */
export const useIn = (from: number, damping = 18) => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  return spring({ frame: frame - from, fps, config: { damping, mass: 0.8 } });
};

/** 1 → 0 over `dur` frames, starting at `from`. */
export const useOut = (from: number, dur = 10) => {
  const frame = useCurrentFrame();
  return interpolate(frame, [from, from + dur], [1, 0], { extrapolateLeft: "clamp", extrapolateRight: "clamp" });
};

export const Stage: React.FC<{ children: React.ReactNode; glow?: string }> = ({ children, glow = color.accent }) => {
  const frame = useCurrentFrame();
  const drift = Math.sin(frame / 60) * 4;
  return (
    <AbsoluteFill style={{ background: color.bg, fontFamily: font, color: color.text, overflow: "hidden" }}>
      <AbsoluteFill
        style={{
          background: `radial-gradient(ellipse at ${50 + drift}% 30%, ${glow}33 0%, transparent 55%), radial-gradient(ellipse at 80% 100%, ${color.active}14 0%, transparent 50%)`,
        }}
      />
      {children}
    </AbsoluteFill>
  );
};

/** A big on-screen line, in from below and out by fading. Keeps clear of platform chrome in 9:16. */
export const Caption: React.FC<{ text: string; from: number; to: number; top?: number; size?: number; tint?: string }> = ({
  text, from, to, top, size = 64, tint,
}) => {
  const frame = useCurrentFrame();
  const { u, portrait, height } = useLayout();
  const enter = useIn(from);
  const exit = useOut(to);
  if (frame < from - 2 || frame > to + 12) return null;
  return (
    <div
      style={{
        position: "absolute",
        left: 0,
        right: 0,
        top: top ?? (portrait ? 250 * (height / 1920) : 70 * u),
        padding: `0 ${70 * u}px`,
        textAlign: "center",
        fontSize: size * u,
        fontWeight: 700,
        letterSpacing: -0.5 * u,
        lineHeight: 1.12,
        color: tint ?? color.text,
        opacity: enter * exit,
        transform: `translateY(${(1 - enter) * 40 * u}px)`,
        textWrap: "balance",
      }}
    >
      {text}
    </div>
  );
};

/** The area under the caption where each scene's visual sits. */
export const Body: React.FC<{ children: React.ReactNode; top?: number }> = ({ children, top }) => {
  const { u, portrait, height } = useLayout();
  return (
    <AbsoluteFill
      style={{
        top: top ?? (portrait ? 520 * (height / 1920) : 230 * u),
        bottom: portrait ? 380 * (height / 1920) : 50 * u,
        height: "auto",
        alignItems: "center",
        justifyContent: "center",
      }}
    >
      {children}
    </AbsoluteFill>
  );
};

export const Panel: React.FC<{ children: React.ReactNode; width: number; style?: React.CSSProperties }> = ({ children, width, style }) => {
  const { u } = useLayout();
  return (
    <div
      style={{
        width,
        background: color.panel,
        border: `${1.5 * u}px solid ${color.line}`,
        borderRadius: 28 * u,
        boxShadow: `0 ${30 * u}px ${80 * u}px #00000080`,
        padding: 34 * u,
        ...style,
      }}
    >
      {children}
    </div>
  );
};

/** A macOS window's traffic lights and title. */
export const WindowBar: React.FC<{ title: string; subtitle?: string }> = ({ title, subtitle }) => {
  const { u } = useLayout();
  return (
    <div style={{ display: "flex", alignItems: "center", gap: 14 * u, marginBottom: 26 * u }}>
      {["#FF5F57", "#FEBC2E", "#28C840"].map((c) => (
        <div key={c} style={{ width: 16 * u, height: 16 * u, borderRadius: 99, background: c }} />
      ))}
      <div style={{ marginLeft: 14 * u }}>
        <div style={{ fontSize: 26 * u, fontWeight: 700 }}>{title}</div>
        {subtitle && <div style={{ fontSize: 19 * u, color: color.dim }}>{subtitle}</div>}
      </div>
    </div>
  );
};

/** A count-up figure ("14.8 GB"). */
export const Counter: React.FC<{ to: number; fromValue?: number; start: number; dur?: number; suffix?: string; decimals?: number; style?: React.CSSProperties }> = ({
  to, fromValue = 0, start, dur = 40, suffix = " GB", decimals = 1, style,
}) => {
  const frame = useCurrentFrame();
  const value = interpolate(frame, [start, start + dur], [fromValue, to], {
    extrapolateLeft: "clamp", extrapolateRight: "clamp", easing: Easing.out(Easing.cubic),
  });
  return <span style={{ fontVariantNumeric: "tabular-nums", ...style }}>{value.toFixed(decimals)}{suffix}</span>;
};

/** A disk usage bar: `used` is 0…1. */
export const DiskBar: React.FC<{ used: number; width: number; label?: string }> = ({ used, width, label }) => {
  const { u } = useLayout();
  const tint = used > 0.97 ? color.danger : used > 0.9 ? color.warning : color.active;
  return (
    <div style={{ width }}>
      <div style={{ height: 34 * u, borderRadius: 99, background: color.panelRaised, overflow: "hidden", border: `${1.5 * u}px solid ${color.line}` }}>
        <div style={{ width: `${Math.min(used, 1) * 100}%`, height: "100%", background: tint, borderRadius: 99 }} />
      </div>
      {label && <div style={{ marginTop: 16 * u, fontSize: 30 * u, color: color.dim, textAlign: "center", fontVariantNumeric: "tabular-nums" }}>{label}</div>}
    </div>
  );
};

/** A terminal that types its lines. `error` lines show in red. */
export const Terminal: React.FC<{ lines: { text: string; error?: boolean; at: number }[]; width: number; shakeAt?: number }> = ({ lines, width, shakeAt }) => {
  const frame = useCurrentFrame();
  const { u } = useLayout();
  const shake = shakeAt !== undefined && frame > shakeAt && frame < shakeAt + 14 ? Math.sin(frame * 2.4) * 10 * u : 0;
  return (
    <Panel width={width} style={{ background: "#111116", transform: `translateX(${shake}px)`, fontFamily: mono }}>
      <div style={{ display: "flex", gap: 12 * u, marginBottom: 22 * u }}>
        {["#FF5F57", "#FEBC2E", "#28C840"].map((c) => (
          <div key={c} style={{ width: 14 * u, height: 14 * u, borderRadius: 99, background: c }} />
        ))}
      </div>
      {lines.map((line, index) => {
        const shown = Math.max(0, Math.floor((frame - line.at) * 1.6));
        if (frame < line.at) return null;
        return (
          <div key={index} style={{ fontSize: 26 * u, lineHeight: 1.5, color: line.error ? color.danger : index === 0 ? color.text : color.dim, whiteSpace: "pre-wrap", wordBreak: "break-all" }}>
            {line.text.slice(0, shown)}
          </div>
        );
      })}
    </Panel>
  );
};

/** One item of a list: name, size, and whether it goes or stays. */
export const ItemRow: React.FC<{ name: string; size: string; note?: string; noteTint?: string; appearAt?: number; checked?: boolean | number }> = ({
  name, size, note, noteTint, appearAt = 0, checked,
}) => {
  const frame = useCurrentFrame();
  const { u } = useLayout();
  const enter = useIn(appearAt);
  const isChecked = typeof checked === "number" ? frame >= checked : checked;
  return (
    <div
      style={{
        display: "flex", alignItems: "center", gap: 20 * u, padding: `${18 * u}px ${22 * u}px`,
        borderRadius: 18 * u, background: color.panelRaised, marginBottom: 12 * u,
        opacity: enter, transform: `translateY(${(1 - enter) * 20 * u}px)`,
      }}
    >
      {checked !== undefined && (
        <div
          style={{
            width: 34 * u, height: 34 * u, borderRadius: 9 * u, flexShrink: 0,
            border: `${2.5 * u}px solid ${isChecked ? color.accent : color.dim}`, background: isChecked ? color.accent : "transparent",
            display: "flex", alignItems: "center", justifyContent: "center", color: color.bg, fontSize: 24 * u, fontWeight: 900,
          }}
        >
          {isChecked ? "✓" : ""}
        </div>
      )}
      <div style={{ flex: 1, minWidth: 0 }}>
        <div style={{ fontSize: 30 * u, fontWeight: 600, whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis" }}>{name}</div>
        {note && <div style={{ fontSize: 23 * u, color: noteTint ?? color.dim, marginTop: 4 * u }}>{note}</div>}
      </div>
      <div style={{ fontSize: 30 * u, fontWeight: 700, color: color.accent, fontVariantNumeric: "tabular-nums" }}>{size}</div>
    </div>
  );
};

export const Button: React.FC<{ label: string; pressAt?: number; tint?: string; style?: React.CSSProperties }> = ({ label, pressAt, tint = color.accent, style }) => {
  const frame = useCurrentFrame();
  const { u } = useLayout();
  const pressed = pressAt !== undefined && frame >= pressAt && frame < pressAt + 8;
  return (
    <div
      style={{
        display: "inline-block", padding: `${18 * u}px ${34 * u}px`, borderRadius: 18 * u, background: tint, color: "#0C0C11",
        fontSize: 27 * u, fontWeight: 700, transform: `scale(${pressed ? 0.94 : 1})`, ...style,
      }}
    >
      {label}
    </div>
  );
};

/** A screenshot in a soft frame that slowly zooms toward a point (fractions of the image). */
export const Screenshot: React.FC<{ src: string; width: number; start: number; dur: number; focus?: [number, number]; zoom?: number }> = ({
  src, width, start, dur, focus = [0.5, 0.5], zoom = 1.35,
}) => {
  const frame = useCurrentFrame();
  const enter = useIn(start);
  const progress = interpolate(frame, [start, start + dur], [0, 1], { extrapolateLeft: "clamp", extrapolateRight: "clamp", easing: Easing.inOut(Easing.quad) });
  const scale = 1 + (zoom - 1) * progress;
  return (
    <div style={{ width, aspectRatio: "2000 / 1350", overflow: "hidden", borderRadius: width * 0.02, opacity: enter, transform: `scale(${0.94 + enter * 0.06})`, boxShadow: "0 40px 120px #000000a0" }}>
      <Img
        src={staticFile(src)}
        style={{ width: "100%", height: "100%", transform: `scale(${scale})`, transformOrigin: `${focus[0] * 100}% ${focus[1] * 100}%` }}
      />
    </div>
  );
};

/** The shared last three seconds. */
export const EndCard: React.FC<{ from: number }> = ({ from }) => {
  const frame = useCurrentFrame();
  const { u } = useLayout();
  const enter = useIn(from, 14);
  const line = useIn(from + 10);
  if (frame < from) return null;
  return (
    <AbsoluteFill style={{ background: color.bg, alignItems: "center", justifyContent: "center", opacity: Math.min(1, (frame - from) / 6) }}>
      <AbsoluteFill style={{ background: `radial-gradient(circle at 50% 42%, ${color.accent}40 0%, transparent 45%)` }} />
      <Img src={staticFile("branchspace-icon.png")} style={{ width: 240 * u, height: 240 * u, transform: `scale(${0.6 + enter * 0.4})` }} />
      <div style={{ fontSize: 86 * u, fontWeight: 800, marginTop: 24 * u, letterSpacing: -1.5 * u, opacity: enter }}>BranchSpace</div>
      <div style={{ fontSize: 40 * u, color: color.dim, marginTop: 14 * u, opacity: line, transform: `translateY(${(1 - line) * 16 * u}px)` }}>
        Free to find. <span style={{ color: color.text, fontWeight: 700 }}>{claims.price} once</span> to clean.
      </div>
      <div style={{ fontSize: 34 * u, color: color.accent, marginTop: 30 * u, fontWeight: 600, opacity: line }}>{claims.url}</div>
      <div style={{ fontSize: 24 * u, color: color.dim, marginTop: 14 * u, opacity: line }}>For macOS 26 · local only · no account</div>
    </AbsoluteFill>
  );
};
