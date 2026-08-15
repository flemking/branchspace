"use client";

import { useInView, useReducedMotion } from "motion/react";
import * as m from "motion/react-m";
import { useRef } from "react";

const branches = [
  { label: "main", y: 112, color: "var(--aurora-violet)", delay: 0.2 },
  { label: "feature/payment", y: 174, color: "var(--aurora-blue)", delay: 0.42 },
  { label: "agent-redesign", y: 236, color: "var(--aurora-teal)", delay: 0.64 },
] as const;

export default function HeroLifecycleDemo() {
  const root = useRef<HTMLDivElement>(null);
  const visible = useInView(root, { once: false, amount: 0.3 });
  const reduced = useReducedMotion();
  const animate = visible || reduced;

  return (
    <div ref={root} className="lifecycle-demo" aria-label="BranchSpace separates rebuildable dependencies from protected source across Git worktrees">
      <div className="demo-aurora" aria-hidden="true" />
      <div className="source-core">
        <m.div
          className="source-orbit"
          animate={reduced ? undefined : { rotate: animate ? 360 : 0 }}
          transition={{ duration: 18, ease: "linear", repeat: Infinity }}
        />
        <span className="source-icon" aria-hidden="true">⌘</span>
        <strong>source</strong>
        <small>protected</small>
      </div>

      <svg className="branch-lines" viewBox="0 0 680 330" role="img" aria-label="Three worktree paths branching from one protected repository">
        {branches.map((branch) => (
          <g key={branch.label}>
            <m.path
              d={`M 154 166 C 230 166, 230 ${branch.y}, 322 ${branch.y}`}
              fill="none"
              stroke={branch.color}
              strokeWidth="2"
              strokeLinecap="round"
              initial={{ pathLength: 0, opacity: 0 }}
              animate={animate ? { pathLength: 1, opacity: 1 } : {}}
              transition={{ duration: 0.9, delay: branch.delay, ease: [0.22, 1, 0.36, 1] }}
            />
            <m.circle
              cx="322"
              cy={branch.y}
              r="4"
              fill={branch.color}
              initial={{ scale: 0 }}
              animate={animate ? { scale: 1 } : {}}
              transition={{ type: "spring", delay: branch.delay + 0.65 }}
            />
          </g>
        ))}
      </svg>

      <div className="branch-stack" aria-hidden="true">
        {branches.map((branch, index) => (
          <m.div
            className="branch-row"
            key={branch.label}
            initial={{ opacity: 0, x: -16 }}
            animate={animate ? { opacity: 1, x: 0 } : {}}
            transition={{ delay: branch.delay + 0.45, duration: 0.55 }}
            style={{ "--branch-color": branch.color } as React.CSSProperties}
          >
            <span className="branch-name">{branch.label}</span>
            <span className="dependency-layer">node_modules</span>
            <span className="branch-size">{[1.8, 8.4, 3.2][index]} GB</span>
          </m.div>
        ))}
      </div>

      <m.div
        className="reclaim-orbit"
        initial={{ opacity: 0, scale: 0.8 }}
        animate={animate ? { opacity: 1, scale: 1 } : {}}
        transition={{ type: "spring", delay: 1.3, stiffness: 90, damping: 16 }}
      >
        <svg viewBox="0 0 120 120" aria-hidden="true">
          <circle cx="60" cy="60" r="51" className="orbit-track" />
          <m.circle
            cx="60"
            cy="60"
            r="51"
            className="orbit-value"
            initial={{ pathLength: 0 }}
            animate={animate ? { pathLength: 0.74 } : {}}
            transition={{ duration: 1.2, delay: 1.1, ease: [0.22, 1, 0.36, 1] }}
          />
        </svg>
        <span><strong>13.4 GB</strong><small>rebuildable</small></span>
      </m.div>

      <m.div
        className="app-frame"
        initial={{ opacity: 0, y: 32, scale: 0.96 }}
        animate={animate ? { opacity: 1, y: 0, scale: 1 } : {}}
        transition={{ type: "spring", delay: 1.05, stiffness: 82, damping: 17 }}
      >
        <div className="app-frame-bar"><i /><i /><i /><span>BranchSpace</span><b>Local only</b></div>
        <picture><source srcSet="/assets/branchspace-dashboard.webp" type="image/webp" /><img src="/assets/branchspace-dashboard.png" width="1280" height="853" alt="BranchSpace overview showing recoverable developer storage" /></picture>
      </m.div>
    </div>
  );
}
