"use client";

import { useEffect, useRef } from "react";
import * as m from "motion/react-m";
import { useReducedMotion, useScroll, useTransform } from "motion/react";
import { hero } from "../../content/home";
import { site } from "../../content/site";
import { season } from "../../content/season";
import { useSeason } from "./YearEnd";
import styles from "./home.module.css";

// The entrance is plain CSS so the headline paints before hydration (it's the LCP element).
const rise = (delay: number) => ({ className: styles.rise, style: { "--d": `${delay}s` } as React.CSSProperties });

export default function Hero({ seasonal }: { seasonal: boolean }) {
  const inSeason = useSeason() && seasonal;
  const stageRef = useRef<HTMLDivElement>(null);
  const videoRef = useRef<HTMLVideoElement>(null);
  const reduceMotion = useReducedMotion();
  // The server renders autoplay; with Reduce Motion, stop on the poster instead.
  useEffect(() => {
    if (reduceMotion) videoRef.current?.pause();
  }, [reduceMotion]);
  // The app window starts leaning back and settles flat as it scrolls into place.
  const { scrollYProgress } = useScroll({ target: stageRef, offset: ["start end", "start 0.25"] });
  const rotateX = useTransform(scrollYProgress, [0, 1], [18, 0]);
  const scale = useTransform(scrollYProgress, [0, 1], [0.9, 1]);

  return (
    <section className={styles.hero} id="top">
      <div className={`${styles.shell} ${styles.heroCopy}`}>
        <div {...rise(0)}>
          <span className={styles.kicker}><span className={styles.kickerDot} aria-hidden="true" />{hero.kicker}</span>
          {inSeason && <a className={styles.kickerLink} href="#new-year">{season.link}</a>}
        </div>
        <h1 {...rise(0.06)} className={`${styles.heroTitle} ${styles.rise}`}>
          <span>{hero.titleLines[0]}</span>
          <span className={styles.heroTitleAccent}>{hero.titleLines[1]}</span>
        </h1>
        <p {...rise(0.14)} className={`${styles.heroPromise} ${styles.rise}`}>{hero.promise}</p>
        <p {...rise(0.18)} className={`${styles.heroSubtitle} ${styles.rise}`}>{hero.subtitle}</p>
        <div {...rise(0.24)} className={`${styles.buttons} ${styles.heroButtons} ${styles.rise}`}>
          <a className={`${styles.button} ${styles.buttonPrimary}`} href={site.download}>
            <img className={styles.buttonIcon} src="/assets/branchspace-icon.png" alt="" aria-hidden="true" width="1254" height="1254" />
            Download for macOS
          </a>
          <a className={`${styles.button} ${styles.buttonSecondary}`} href={site.repo}>View on GitHub</a>
        </div>
        <ul {...rise(0.3)} className={`${styles.heroMeta} ${styles.rise}`}>
          {hero.meta.map((item) => <li key={item}>{item}</li>)}
        </ul>
      </div>

      <div ref={stageRef} {...rise(0.35)} className={`${styles.shell} ${styles.stageWrap} ${styles.rise} ${styles.riseStage}`}>
        <m.div className={styles.stage} style={reduceMotion ? undefined : { rotateX, scale }}>
          <div className={styles.stageScreen}>
            <video
              ref={videoRef}
              autoPlay={!reduceMotion}
              muted
              loop
              playsInline
              preload="metadata"
              poster="/app/hero-poster.webp"
              aria-label="BranchSpace scanning a folder of projects, cleaning up 16 dormant worktrees in one click, then putting them back with Command-Z"
            >
              <source src="/app/hero.webm" type="video/webm" />
              <source src="/app/hero.mp4" type="video/mp4" />
            </video>
          </div>
        </m.div>
        <p className={styles.stageCaption}>Scan, clean up in one click, and put it all back — real app, illustrative workspace.</p>
      </div>
    </section>
  );
}
