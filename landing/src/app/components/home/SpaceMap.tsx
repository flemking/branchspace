"use client";

import * as m from "motion/react-m";
import { useReducedMotion } from "motion/react";
import { developerData } from "../../content/home";
import CountUp from "./CountUp";
import styles from "./home.module.css";

const tones: Record<(typeof developerData.categories)[number]["tone"], string> = {
  violet: styles.toneViolet,
  blue: styles.toneBlue,
  teal: styles.toneTeal,
  amber: styles.toneAmber,
  cyan: styles.toneCyan,
  gray: styles.toneGray,
};

/**
 * The Developer Data map as the app draws it: one bar, one segment per category, each unveiled in turn the first time
 * it scrolls into view, like the rest of the page's reveals. With reduced motion the bar is simply there.
 */
export default function SpaceMap() {
  const reduceMotion = useReducedMotion();
  const sum = developerData.categories.reduce((total, category) => total + category.value, 0);

  return (
    <figure className={styles.mapPanel} aria-labelledby="space-map-title">
      <figcaption className={styles.mapHead}>
        <span className={styles.panelLabel}>Developer Data</span>
        <p className={styles.mapTotal} id="space-map-title">
          <span className={styles.mapUpTo}>Up to</span>
          <span className={styles.mapFigure}><CountUp value={developerData.total} /><span className={styles.statUnit}>GB</span></span>
          <span className={styles.mapSub}>could come back from outside your projects</span>
        </p>
      </figcaption>

      <div className={styles.mapBar} role="img" aria-label={developerData.categories.map((c) => `${c.label} ${c.value} GB`).join(", ")}>
        {developerData.categories.map((category, index) => (
          <m.span
            key={category.label}
            className={`${styles.mapSegment} ${tones[category.tone]}`}
            style={{ flexGrow: category.value / sum }}
            initial={reduceMotion ? false : { clipPath: "inset(0 100% 0 0 round 999px)", opacity: 0.4 }}
            whileInView={{ clipPath: "inset(0 0% 0 0 round 999px)", opacity: 1 }}
            viewport={{ once: true, margin: "0px 0px -18% 0px" }}
            transition={{ duration: 0.7, ease: [0.22, 1, 0.36, 1], delay: 0.15 + index * 0.12 }}
          />
        ))}
      </div>

      <ul className={styles.mapLegend}>
        {developerData.categories.map((category) => (
          <li className={styles.mapRow} key={category.label}>
            <span className={`${styles.mapDot} ${tones[category.tone]}`} aria-hidden="true" />
            <span className={styles.mapName}>{category.label}</span>
            <span className={styles.mapHow}>{category.how}</span>
            <span className={styles.mapValue}>{category.value.toFixed(2)} GB</span>
          </li>
        ))}
      </ul>
    </figure>
  );
}
