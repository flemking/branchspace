"use client";

import { useEffect, useState } from "react";
import { site } from "../../content/site";
import styles from "./home.module.css";

const links = [
  ["How it works", "#how-it-works"],
  ["Safety", "#safety"],
  ["Caches & Docker", "#developer-data"],
  ["Open source", "#open-source"],
  ["FAQ", "#faq"],
] as const;

export default function HomeHeader() {
  const [scrolled, setScrolled] = useState(false);

  useEffect(() => {
    const update = () => setScrolled(window.scrollY > 12);
    update();
    window.addEventListener("scroll", update, { passive: true });
    return () => window.removeEventListener("scroll", update);
  }, []);

  return (
    <header className={`${styles.header} ${scrolled ? styles.headerScrolled : ""}`}>
      <div className={`${styles.shell} ${styles.headerInner}`}>
        <a className={styles.brand} href="#top" aria-label="BranchSpace home">
          <img src="/assets/branchspace-icon.png" alt="" width="1254" height="1254" />
          <span>BranchSpace</span>
        </a>
        <nav className={styles.nav} aria-label="Primary navigation">
          {links.map(([label, href]) => (
            <a className={styles.navLink} href={href} key={href}>{label}</a>
          ))}
        </nav>
        <a className={`${styles.button} ${styles.buttonPrimary} ${styles.headerCta}`} href={site.download}>Download</a>
      </div>
    </header>
  );
}
