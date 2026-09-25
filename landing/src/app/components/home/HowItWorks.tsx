"use client";

import { useEffect, useRef, useState } from "react";
import { AnimatePresence } from "motion/react";
import * as m from "motion/react-m";
import { steps } from "../../content/home";
import Reveal from "./Reveal";
import styles from "./home.module.css";

/** Four steps on the left; the app window on the right stays pinned and swaps to the step being read. */
export default function HowItWorks() {
  const [active, setActive] = useState(0);
  const stepRefs = useRef<(HTMLElement | null)[]>([]);

  useEffect(() => {
    const observer = new IntersectionObserver(
      (entries) => {
        for (const entry of entries) {
          if (entry.isIntersecting) setActive(Number((entry.target as HTMLElement).dataset.index));
        }
      },
      { rootMargin: "-45% 0px -45% 0px" },
    );
    stepRefs.current.forEach((node) => node && observer.observe(node));
    return () => observer.disconnect();
  }, []);

  const step = steps[active];

  return (
    <section className={styles.section} id="how-it-works" aria-labelledby="how-title">
      <div className={styles.shell}>
        <Reveal>
          <span className={styles.eyebrow}>How it works</span>
          <h2 className={styles.sectionTitle} id="how-title">Scan. Review. Reclaim. Put&nbsp;back.</h2>
          <p className={styles.sectionLead}>
            One pass finds every worktree. One button gathers the safe space. One shortcut undoes it.
          </p>
        </Reveal>

        <div className={styles.how}>
          <ol className={styles.steps} aria-label="Scan, Review, Reclaim, Put Back">
            {steps.map((item, index) => (
              <li
                key={item.id}
                data-index={index}
                ref={(node) => { stepRefs.current[index] = node; }}
                className={`${styles.step} ${index === active ? styles.stepActive : ""}`}
              >
                <span className={styles.stepNumber} aria-hidden="true">{index + 1}</span>
                <h3 className={styles.stepTitle}>{item.headline}</h3>
                <p className={styles.stepBody}>{item.body}</p>
                <img className={styles.stepImageMobile} src={item.image} alt={item.alt} width="2000" height="1350" loading="lazy" decoding="async" />
              </li>
            ))}
          </ol>

          <div className={styles.howStage} aria-hidden="true">
            <div className={styles.howFrame}>
              <AnimatePresence initial={false}>
                <m.img
                  key={step.id}
                  src={step.image}
                  alt=""
                  width="2000"
                  height="1350"
                  initial={{ opacity: 0, scale: 0.985, filter: "blur(6px)" }}
                  animate={{ opacity: 1, scale: 1, filter: "blur(0px)" }}
                  exit={{ opacity: 0, scale: 1.01, filter: "blur(6px)" }}
                  transition={{ duration: 0.55, ease: [0.22, 1, 0.36, 1] }}
                />
              </AnimatePresence>
            </div>
            <div className={styles.howProgress}>
              {steps.map((item, index) => (
                <span key={item.id} className={`${styles.howDot} ${index === active ? styles.howDotActive : ""}`} />
              ))}
            </div>
          </div>
        </div>
      </div>
    </section>
  );
}
