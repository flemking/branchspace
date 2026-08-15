"use client";

import { useInView, useReducedMotion } from "motion/react";
import * as m from "motion/react-m";
import { useRef } from "react";

export default function HeroLifecycleDemo() {
  const root = useRef<HTMLDivElement>(null);
  const visible = useInView(root, { once: false, amount: 0.3 });
  const reduced = useReducedMotion();
  const animate = visible || reduced;

  return (
    <div ref={root} className="lifecycle-demo" aria-label="BranchSpace separates rebuildable dependencies from protected source across Git worktrees">
      <m.img
        className="hero-lifecycle-art"
        src="/assets/branchspace-hero-lifecycle.webp"
        alt=""
        aria-hidden="true"
        width="1586"
        height="992"
        loading="eager"
        fetchPriority="high"
        initial={{ opacity: 0, scale: 0.96, y: 18 }}
        animate={animate ? reduced ? { opacity: 1, scale: 1, y: 0 } : { opacity: 1, scale: [1, 1.012, 1], y: [0, -7, 0] } : {}}
        transition={reduced ? { duration: 0.5 } : { opacity: { duration: 0.75 }, scale: { duration: 8, repeat: Infinity, ease: "easeInOut" }, y: { duration: 8, repeat: Infinity, ease: "easeInOut" } }}
      />

      <m.div
        className="app-frame"
        initial={{ opacity: 0, y: 32, scale: 0.96 }}
        animate={animate ? { opacity: 1, y: 0, scale: 1 } : {}}
        transition={{ type: "spring", delay: 0.45, stiffness: 82, damping: 17 }}
      >
        <div className="app-frame-bar"><i /><i /><i /><span>BranchSpace</span><b>Local only</b></div>
        <picture><source srcSet="/assets/branchspace-dashboard.webp" type="image/webp" /><img src="/assets/branchspace-dashboard.png" width="1280" height="853" alt="BranchSpace overview showing recoverable developer storage" /></picture>
      </m.div>
    </div>
  );
}
