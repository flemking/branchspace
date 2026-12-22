"use client";

import { useRef, useState, useSyncExternalStore } from "react";
import * as m from "motion/react-m";
import { pile, season } from "../../content/season";
import { site } from "../../content/site";
import styles from "./home.module.css";

const tones = { violet: styles.toneViolet, blue: styles.toneBlue, teal: styles.toneTeal, amber: styles.toneAmber, cyan: styles.toneCyan };
const clutter = pile.flatMap((item, index) => (item.keep ? [] : [index]));
// A settled heap, not a grid: every item gets its own fixed lean and offset.
const lean = (index: number) => ({ rotate: ((index * 47) % 19) - 9, y: ((index * 31) % 23) - 11 });

const never = () => () => {};
/** False once the season is over in the visitor's own clock; the page is static and may outlive it. */
export const useSeason = () => useSyncExternalStore(never, () => Date.now() < season.ends, () => true);

/**
 * Sweep the year's clutter away with the pointer to uncover the new year. The pile is for pointers only; "Sweep it all"
 * does the same from the keyboard, and the count is announced. Reduced motion fades items instead of throwing them.
 */
export default function YearEnd() {
  const inSeason = useSeason();
  const [swept, setSwept] = useState<Record<number, { x: number; y: number }>>({});
  const [held, setHeld] = useState<{ index: number; hits: number } | null>(null);
  const last = useRef<{ x: number; y: number } | null>(null);
  if (!inSeason) return null;

  const count = Object.keys(swept).length;
  const done = count === clutter.length;

  const sweepAt = (event: React.PointerEvent) => {
    const from = last.current ?? { x: event.clientX, y: event.clientY + 1 };
    last.current = { x: event.clientX, y: event.clientY };
    // elementFromPoint, not event.target: a finger's events stay on the item it first touched.
    const node = document.elementFromPoint(event.clientX, event.clientY)?.closest<HTMLElement>("[data-pile]");
    if (!node) return;
    const index = Number(node.dataset.pile);
    if (pile[index].keep) {
      setHeld((now) => (now?.index === index ? now : { index, hits: (now?.hits ?? 0) + 1 }));
      return;
    }
    setHeld(null);
    // Thrown the way the pointer is travelling.
    const dx = event.clientX - from.x;
    const dy = event.clientY - from.y;
    const length = Math.hypot(dx, dy) || 1;
    setSwept((now) => (now[index] ? now : { ...now, [index]: { x: (dx / length) * 420, y: (dy / length) * 420 } }));
  };

  const sweepAll = () =>
    setSwept((now) => Object.fromEntries(clutter.map((index) => [index, now[index] ?? { x: index % 2 ? 420 : -420, y: -120 }])));

  return (
    <section className={`${styles.section} ${styles.centered} ${styles.yearEnd}`} id="new-year" aria-labelledby="new-year-title">
      <div className={styles.shell}>
        <h2 className={styles.sectionTitle} id="new-year-title">{season.title}</h2>
        <p className={styles.sectionLead}>{season.lead}</p>

        <div
          className={styles.pile}
          aria-hidden="true"
          onPointerDown={sweepAt}
          onPointerMove={sweepAt}
          onPointerLeave={() => { last.current = null; setHeld(null); }}
          onPointerCancel={() => { last.current = null; }}
        >
          <span className={styles.pileYear} style={{ "--clear": count / clutter.length } as React.CSSProperties}>{season.year}</span>
          <div className={styles.pileItems}>
            {pile.map((item, index) => {
              const away = swept[index];
              const isHeld = held?.index === index;
              return (
                <m.span
                  key={item.name}
                  data-pile={index}
                  className={`${styles.pileItem} ${tones[item.tone]} ${item.keep ? styles.pileKeep : ""}`}
                  initial={false}
                  animate={away
                    ? { x: away.x, y: away.y, rotate: away.x > 0 ? 70 : -70, opacity: 0 }
                    : { x: isHeld ? [0, -5, 5, -3, 0] : 0, ...lean(index), opacity: 1 }}
                  transition={isHeld ? { duration: 0.35 } : { duration: away ? 0.55 : 0.5, ease: [0.22, 1, 0.36, 1] }}
                  style={away ? { pointerEvents: "none" } : undefined}
                >
                  <i />{isHeld ? `${item.name} stays` : item.name}
                </m.span>
              );
            })}
          </div>
        </div>

        <p className={styles.pileStatus} role="status">{done ? season.done : `${count} of ${clutter.length} swept`}</p>
        <div className={styles.buttons}>
          {done
            ? <button type="button" className={`${styles.button} ${styles.buttonSecondary}`} onClick={() => setSwept({})}>Put it all back</button>
            : <button type="button" className={`${styles.button} ${styles.buttonSecondary}`} onClick={sweepAll}>Sweep it all</button>}
          {done && <a className={`${styles.button} ${styles.buttonPrimary}`} href={site.download}>Do it on your Mac</a>}
        </div>
      </div>
    </section>
  );
}
