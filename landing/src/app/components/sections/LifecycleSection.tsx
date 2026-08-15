"use client";

import { useScroll, useSpring } from "motion/react";
import * as m from "motion/react-m";
import { useRef } from "react";
import { lifecycle } from "../../content/product";

export default function LifecycleSection() {
  const root = useRef<HTMLElement>(null);
  const { scrollYProgress } = useScroll({ target: root, offset: ["start 72%", "end 55%"] });
  const scaleX = useSpring(scrollYProgress, { stiffness: 95, damping: 25, mass: 0.7 });
  return (
    <section className="lifecycle-section shell" id="how-it-works" ref={root}>
      <div className="section-copy centered"><span className="section-number">03 / A reversible lifecycle</span><h2>From storage pressure<br /><span>to a calm decision.</span></h2><p>Every stage is visible. Every action remains under your control.</p></div>
      <div className="lifecycle-rail" aria-label="Scan, Understand, Review, Hibernate, Restore">
        <div className="rail-track"><m.span style={{ scaleX }} /></div>
        {lifecycle.map(([number, title, copy]) => <article key={number}><span>{number}</span><div className="rail-node" /><h3>{title}</h3><p>{copy}</p></article>)}
      </div>
    </section>
  );
}
