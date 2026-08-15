"use client";

import { useMotionValue, useReducedMotion, useSpring } from "motion/react";
import * as m from "motion/react-m";
import type { MouseEvent, ReactNode } from "react";

export default function MagneticLink({
  href,
  className,
  children,
}: {
  href: string;
  className: string;
  children: ReactNode;
}) {
  const reduceMotion = useReducedMotion();
  const rawX = useMotionValue(0);
  const rawY = useMotionValue(0);
  const x = useSpring(rawX, { stiffness: 230, damping: 22, mass: 0.5 });
  const y = useSpring(rawY, { stiffness: 230, damping: 22, mass: 0.5 });

  const move = (event: MouseEvent<HTMLAnchorElement>) => {
    if (reduceMotion || !window.matchMedia("(pointer: fine)").matches) return;
    const bounds = event.currentTarget.getBoundingClientRect();
    rawX.set((event.clientX - bounds.left - bounds.width / 2) * 0.13);
    rawY.set((event.clientY - bounds.top - bounds.height / 2) * 0.16);
  };

  const reset = () => {
    rawX.set(0);
    rawY.set(0);
  };

  return (
    <m.a
      href={href}
      className={className}
      style={{ x, y }}
      onMouseMove={move}
      onMouseLeave={reset}
      onBlur={reset}
      whileTap={{ scale: reduceMotion ? 1 : 0.98 }}
    >
      {children}
    </m.a>
  );
}
