"use client";

import * as m from "motion/react-m";
import type { ReactNode } from "react";

const reveal = {
  initial: { opacity: 0, y: 28 },
  whileInView: { opacity: 1, y: 0 },
  viewport: { once: true, margin: "0px 0px -12% 0px" },
};

/** Fades and lifts content once as it enters the viewport. Motion's reducedMotion="user" turns this into a fade. */
export default function Reveal({ children, className, delay = 0, as = "div" }: { children: ReactNode; className?: string; delay?: number; as?: "div" | "li" }) {
  const transition = { duration: 0.5, ease: [0.22, 1, 0.36, 1] as const, delay };
  if (as === "li") return <m.li className={className} {...reveal} transition={transition}>{children}</m.li>;
  return <m.div className={className} {...reveal} transition={transition}>{children}</m.div>;
}
