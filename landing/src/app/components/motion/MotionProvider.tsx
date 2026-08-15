"use client";

import { LazyMotion, MotionConfig, domAnimation } from "motion/react";

export default function MotionProvider({ children }: { children: React.ReactNode }) {
  return (
    <LazyMotion features={domAnimation} strict>
      <MotionConfig reducedMotion="user" transition={{ type: "spring", stiffness: 110, damping: 24, mass: 0.85 }}>
        {children}
      </MotionConfig>
    </LazyMotion>
  );
}
