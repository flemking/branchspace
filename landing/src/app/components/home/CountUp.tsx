"use client";

import { useEffect, useRef, useState } from "react";
import { animate, useInView, useReducedMotion } from "motion/react";

/**
 * A figure that rolls up from zero the first time it scrolls into view. The server renders the final value, and the
 * figure always lands exactly on it — these are sourced or measured numbers, never approximations.
 */
export default function CountUp({ value, decimals }: { value: number; decimals?: number }) {
  const places = decimals ?? (Number.isInteger(value) ? 0 : 1);
  const format = (n: number) => n.toLocaleString("en-US", { minimumFractionDigits: places, maximumFractionDigits: places });
  const ref = useRef<HTMLSpanElement>(null);
  const inView = useInView(ref, { once: true, margin: "0px 0px -15% 0px" });
  const reduceMotion = useReducedMotion();
  const [text, setText] = useState(() => format(value));

  // Below the fold, start from zero so the roll-up is what the reader sees first.
  useEffect(() => {
    const node = ref.current;
    if (node && !reduceMotion && node.getBoundingClientRect().top > window.innerHeight) setText(format(0));
    // Runs once after hydration.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  useEffect(() => {
    if (!inView) return;
    if (reduceMotion) {
      setText(format(value));
      return;
    }
    const controls = animate(0, value, {
      duration: 1.6,
      ease: [0.22, 1, 0.36, 1],
      onUpdate: (latest) => setText(format(latest)),
      onComplete: () => setText(format(value)),
    });
    return () => {
      controls.stop();
      setText(format(value));
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [inView]);

  return (
    <span ref={ref}>
      <span className="sr-only">{format(value)}</span>
      <span aria-hidden="true">{text}</span>
    </span>
  );
}
