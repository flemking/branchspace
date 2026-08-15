"use client";

import { useScroll, useSpring, useTransform } from "motion/react";
import * as m from "motion/react-m";
import { useRef } from "react";

export default function ProblemSection() {
  const root = useRef<HTMLElement>(null);
  const { scrollYProgress } = useScroll({ target: root, offset: ["start end", "end start"] });
  const smooth = useSpring(scrollYProgress, { stiffness: 80, damping: 24, mass: 0.6 });
  const left = useTransform(smooth, [0.1, 0.62], [0, -34]);
  const right = useTransform(smooth, [0.1, 0.62], [0, 38]);
  const lift = useTransform(smooth, [0.1, 0.62], [0, -20]);

  return (
    <section className="story-section problem-section shell" ref={root}>
      <div className="section-copy">
        <span className="section-number">01 / The invisible cost</span>
        <h2>One codebase.<br /><span>Many heavy worlds.</span></h2>
        <p>Worktrees make parallel development effortless. Each branch can quietly duplicate dependencies, build outputs, framework caches, and agent artifacts.</p>
        <p className="section-note">The source is precious. The repeated environment is rebuildable.</p>
      </div>
      <div className="duplication-stage" aria-label="One protected source shared by three worktrees with duplicated dependencies">
        <div className="shared-source"><span>git</span><strong>One protected source</strong></div>
        <m.div className="duplicate-card card-one" style={{ x: left }}><span>main</span><strong>node_modules</strong><b>1.8 GB</b></m.div>
        <m.div className="duplicate-card card-two" style={{ y: lift }}><span>feature/payment</span><strong>node_modules</strong><b>8.4 GB</b></m.div>
        <m.div className="duplicate-card card-three" style={{ x: right }}><span>agent-redesign</span><strong>node_modules</strong><b>3.2 GB</b></m.div>
        <div className="duplicate-total"><small>Duplicated rebuildable data</small><strong>13.4 GB</strong></div>
      </div>
    </section>
  );
}
