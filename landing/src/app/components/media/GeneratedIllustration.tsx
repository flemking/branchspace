"use client";

import { useMotionValue, useReducedMotion, useSpring } from "motion/react";
import * as m from "motion/react-m";
import type { PointerEvent, ReactNode } from "react";

type GeneratedIllustrationProps = {
  src: string;
  alt: string;
  className?: string;
  children?: ReactNode;
  eager?: boolean;
};

export default function GeneratedIllustration({
  src,
  alt,
  className = "",
  children,
  eager = false,
}: GeneratedIllustrationProps) {
  const reduced = useReducedMotion();
  const rotateX = useSpring(useMotionValue(0), { stiffness: 150, damping: 22, mass: 0.65 });
  const rotateY = useSpring(useMotionValue(0), { stiffness: 150, damping: 22, mass: 0.65 });

  function handlePointerMove(event: PointerEvent<HTMLElement>) {
    if (reduced || event.pointerType === "touch") return;
    const bounds = event.currentTarget.getBoundingClientRect();
    const x = (event.clientX - bounds.left) / bounds.width - 0.5;
    const y = (event.clientY - bounds.top) / bounds.height - 0.5;
    rotateX.set(y * -2.4);
    rotateY.set(x * 2.8);
  }

  function resetTilt() {
    rotateX.set(0);
    rotateY.set(0);
  }

  return (
    <m.figure
      className={`generated-illustration glass-rim ${className}`.trim()}
      initial={{ opacity: 0, y: 34, scale: 0.975 }}
      whileInView={{ opacity: 1, y: 0, scale: 1 }}
      viewport={{ once: true, amount: 0.2 }}
      transition={{ duration: 0.85, ease: [0.22, 1, 0.36, 1] }}
      onPointerMove={handlePointerMove}
      onPointerLeave={resetTilt}
    >
      <m.div
        className="generated-illustration-inner"
        style={{ rotateX, rotateY }}
        whileHover={reduced ? undefined : { scale: 1.012 }}
        transition={{ type: "spring", stiffness: 150, damping: 20 }}
      >
        <img
          src={src}
          alt={alt}
          loading={eager ? "eager" : "lazy"}
          fetchPriority={eager ? "high" : "auto"}
          decoding="async"
        />
        <span className="generated-illustration-sheen" aria-hidden="true" />
      </m.div>
      {children}
    </m.figure>
  );
}
