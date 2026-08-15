"use client";

import { useEffect, useState } from "react";
import { usePathname } from "next/navigation";
import { navItems } from "../../content/product";
import { site } from "../../content/site";
import MobileMenu from "../MobileMenu";

function BrandMark() {
  return (
    <span className="brand-mark" aria-hidden="true">
      <span className="brand-mark-orbit" />
      <span className="brand-mark-core" />
    </span>
  );
}

export default function SiteHeader() {
  const [active, setActive] = useState("");
  const pathname = usePathname();
  const homePrefix = pathname === "/" ? "" : "/";

  useEffect(() => {
    const sections = navItems
      .map((item) => document.querySelector(item.href))
      .filter((section): section is Element => Boolean(section));
    const observer = new IntersectionObserver(
      (entries) => {
        const visible = entries
          .filter((entry) => entry.isIntersecting)
          .sort((a, b) => b.intersectionRatio - a.intersectionRatio)[0];
        if (visible?.target.id) setActive(`#${visible.target.id}`);
      },
      { rootMargin: "-20% 0px -65%", threshold: [0.05, 0.25, 0.6] },
    );
    sections.forEach((section) => observer.observe(section));
    return () => observer.disconnect();
  }, []);

  return (
    <header className="site-header shell">
      <a className="brand" href="#top" aria-label="BranchSpace home">
        <BrandMark />
        <span>BranchSpace</span>
      </a>
      <nav className="nav-links" aria-label="Primary navigation">
        {navItems.map((item) => (
          <a className={active === item.href ? "is-active" : ""} href={`${homePrefix}${item.href}`} key={item.href}>
            {item.label}
          </a>
        ))}
      </nav>
      <div className="header-actions">
        <a className="button button-small button-quiet header-download" href={site.download}>Download</a>
        <MobileMenu />
      </div>
    </header>
  );
}
