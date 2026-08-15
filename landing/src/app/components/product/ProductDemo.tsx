"use client";

import { AnimatePresence, useReducedMotion } from "motion/react";
import * as m from "motion/react-m";
import { useRef, useState, type KeyboardEvent } from "react";

type PreviewId = "overview" | "worktrees" | "review" | "restore";

const previews: Record<PreviewId, {
  eyebrow: string;
  headline: string;
  copy: string;
  value: string;
  rows: readonly (readonly [string, string, string])[];
}> = {
  overview: {
    eyebrow: "Storage overview",
    headline: "42.8 GB ready to review",
    copy: "Reclaimable space stays distinct from logical size and allocated disk usage.",
    value: "42.8",
    rows: [["feature/payment", "Dormant", "8.4 GB"], ["agent-redesign", "Recent", "3.2 GB"]],
  },
  worktrees: {
    eyebrow: "Worktree explorer",
    headline: "Every branch, in context",
    copy: "Worktrees remain grouped by repository with activity and safety visible.",
    value: "41",
    rows: [["main", "Active", "Protected"], ["experiment-ai", "Dormant", "6.7 GB"]],
  },
  review: {
    eyebrow: "Review cleanup",
    headline: "Nothing changes yet",
    copy: "Exact generated paths, reasons, estimates, and protected files are shown first.",
    value: "3",
    rows: [["node_modules", "Rebuildable", "8.1 GB"], [".next/cache", "Rebuildable", "0.3 GB"]],
  },
  restore: {
    eyebrow: "Restore center",
    headline: "Wake with a visible plan",
    copy: "Preview the package-manager command, then follow progress and logs.",
    value: "2",
    rows: [["agent-redesign", "pnpm install", "Ready"], ["design-system", "npm ci", "Ready"]],
  },
};

const tabs: readonly (readonly [PreviewId, string])[] = [
  ["overview", "Overview"],
  ["worktrees", "Worktrees"],
  ["review", "Review"],
  ["restore", "Restore"],
];

export default function ProductDemo() {
  const [active, setActive] = useState<PreviewId>("overview");
  const refs = useRef<Array<HTMLButtonElement | null>>([]);
  const reduced = useReducedMotion();
  const preview = previews[active];

  const onKeyDown = (event: KeyboardEvent<HTMLButtonElement>, index: number) => {
    if (!["ArrowRight", "ArrowLeft", "Home", "End"].includes(event.key)) return;
    event.preventDefault();
    const next = event.key === "Home" ? 0 : event.key === "End" ? tabs.length - 1 : (index + (event.key === "ArrowRight" ? 1 : -1) + tabs.length) % tabs.length;
    setActive(tabs[next][0]);
    refs.current[next]?.focus();
  };

  return (
    <div className="product-demo glass-rim">
      <div className="demo-window-bar"><span className="traffic"><i /><i /><i /></span><b>BranchSpace</b><em><i /> Local only</em></div>
      <div className="product-tabs" role="tablist" aria-label="BranchSpace product screens">
        {tabs.map(([id, label], index) => (
          <button
            type="button"
            role="tab"
            aria-selected={active === id}
            aria-controls="product-panel"
            id={`product-tab-${id}`}
            className={active === id ? "is-active" : ""}
            ref={(node) => { refs.current[index] = node; }}
            onClick={() => setActive(id)}
            onKeyDown={(event) => onKeyDown(event, index)}
            key={id}
          >
            {label}
            {active === id && <m.span className="tab-indicator" layoutId="product-tab-indicator" />}
          </button>
        ))}
      </div>
      <div className="product-panel" id="product-panel" role="tabpanel" aria-labelledby={`product-tab-${active}`}>
        <AnimatePresence mode="wait" initial={false}>
          <m.div
            className="product-panel-inner"
            key={active}
            initial={reduced ? false : { opacity: 0, y: 10, filter: "blur(4px)" }}
            animate={{ opacity: 1, y: 0, filter: "blur(0px)" }}
            exit={reduced ? undefined : { opacity: 0, y: -6, filter: "blur(3px)" }}
            transition={{ duration: 0.28, ease: [0.22, 1, 0.36, 1] }}
          >
            <div className="panel-copy"><span>{preview.eyebrow}</span><h3>{preview.headline}</h3><p>{preview.copy}</p></div>
            <div className="panel-orbit"><svg viewBox="0 0 120 120" aria-hidden="true"><circle cx="60" cy="60" r="51" /><m.circle className="panel-orbit-value" cx="60" cy="60" r="51" initial={{ pathLength: 0 }} animate={{ pathLength: active === "review" ? 0.38 : 0.76 }} /></svg><strong>{preview.value}</strong></div>
            <div className="panel-rows">
              {preview.rows.map(([name, status, value]) => <div key={name}><span>{name}</span><b>{status}</b><em>{value}</em></div>)}
            </div>
          </m.div>
        </AnimatePresence>
      </div>
      <div className="demo-caption"><span>Illustrative product preview</span><span>Local-first by default</span></div>
    </div>
  );
}
