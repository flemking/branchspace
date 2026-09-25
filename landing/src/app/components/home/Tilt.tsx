"use client";

import { useRef, type ReactNode } from "react";
import { useReducedMotion } from "motion/react";
import styles from "./home.module.css";

/** A glass card that leans toward the pointer and catches a soft highlight, like the app's stat tiles. */
export default function Tilt({ children, className = "", max = 6 }: { children: ReactNode; className?: string; max?: number }) {
  const ref = useRef<HTMLDivElement>(null);
  const reduceMotion = useReducedMotion();

  const move = (event: React.PointerEvent<HTMLDivElement>) => {
    const node = ref.current;
    if (!node || reduceMotion || event.pointerType !== "mouse") return;
    const rect = node.getBoundingClientRect();
    const x = (event.clientX - rect.left) / rect.width;
    const y = (event.clientY - rect.top) / rect.height;
    node.style.setProperty("--ry", `${((x - 0.5) * max * 2).toFixed(2)}deg`);
    node.style.setProperty("--rx", `${((0.5 - y) * max * 2).toFixed(2)}deg`);
    node.style.setProperty("--mx", `${(x * 100).toFixed(1)}%`);
    node.style.setProperty("--my", `${(y * 100).toFixed(1)}%`);
    node.classList.add(styles.tiltActive);
  };

  const leave = () => {
    const node = ref.current;
    if (!node) return;
    node.style.setProperty("--rx", "0deg");
    node.style.setProperty("--ry", "0deg");
    node.classList.remove(styles.tiltActive);
  };

  return (
    <div ref={ref} className={`${styles.tilt} ${className}`} onPointerMove={move} onPointerLeave={leave}>
      {children}
    </div>
  );
}
