"use client";

import { useScroll, useSpring, useTransform } from "motion/react";
import * as m from "motion/react-m";
import { useRef } from "react";
import { lifecycle } from "../../content/product";

export default function LifecycleSection() {
  const root = useRef<HTMLElement>(null);
  const { scrollYProgress } = useScroll({ target: root, offset: ["start end", "end start"] });
  const smooth = useSpring(scrollYProgress, { stiffness: 95, damping: 25, mass: 0.7 });
  const imageX = useTransform(smooth, [0, 1], [-12, 12]);
  const imageScale = useTransform(smooth, [0, 0.5, 1], [0.985, 1.015, 0.995]);
  return (
    <section className="lifecycle-section shell" id="how-it-works" ref={root}>
      <div className="section-copy centered"><span className="section-number">03 / A reversible lifecycle</span><h2>From storage pressure<br /><span>to a calm decision.</span></h2><p>Every stage is visible. Every action remains under your control.</p></div>
      <m.div className="lifecycle-art-frame" initial={{ opacity: 0, y: 34 }} whileInView={{ opacity: 1, y: 0 }} viewport={{ once: true, amount: 0.25 }} transition={{ duration: 0.85, ease: [0.22, 1, 0.36, 1] }}>
        <m.img
          src="/assets/branchspace-lifecycle.webp"
          alt="Five stages showing local scan, worktree understanding, safety review, hibernation, and restoration"
          width="1942"
          height="809"
          loading="lazy"
          decoding="async"
          style={{ x: imageX, scale: imageScale }}
        />
      </m.div>
      <div className="lifecycle-steps" aria-label="Scan, Understand, Review, Hibernate, Restore">
        {lifecycle.map(([number, title, copy]) => <article key={number}><span>{number}</span><h3>{title}</h3><p>{copy}</p></article>)}
      </div>
    </section>
  );
}
