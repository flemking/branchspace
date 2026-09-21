"use client";

import { useEffect, useRef, useState } from "react";
import { usePathname } from "next/navigation";
import AppButtonIcon from "./brand/AppButtonIcon";

const links = [
  ["How it works", "#how-it-works"],
  ["Safety", "#safety"],
  ["Product", "#product"],
  ["Pricing", "#pricing"],
] as const;

export default function MobileMenu() {
  const [open, setOpen] = useState(false);
  const menuRef = useRef<HTMLDivElement>(null);
  const pathname = usePathname();
  const homePrefix = pathname === "/" ? "" : "/";

  useEffect(() => {
    if (!open) return;

    const closeOnEscape = (event: KeyboardEvent) => {
      if (event.key === "Escape") setOpen(false);
    };
    const closeOnOutsideClick = (event: MouseEvent) => {
      if (menuRef.current && !menuRef.current.contains(event.target as Node)) setOpen(false);
    };

    document.addEventListener("keydown", closeOnEscape);
    document.addEventListener("mousedown", closeOnOutsideClick);
    return () => {
      document.removeEventListener("keydown", closeOnEscape);
      document.removeEventListener("mousedown", closeOnOutsideClick);
    };
  }, [open]);

  return (
    <div className="mobile-menu" ref={menuRef}>
      <button
        className="mobile-menu-toggle"
        type="button"
        aria-expanded={open}
        aria-controls="mobile-navigation"
        onClick={() => setOpen((current) => !current)}
      >
        <span className="menu-icon" aria-hidden="true"><i /><i /></span>
        <span className="sr-only">{open ? "Close navigation" : "Open navigation"}</span>
      </button>
      <div className="mobile-menu-panel" id="mobile-navigation" hidden={!open}>
        <nav aria-label="Mobile navigation">
          {links.map(([label, href]) => (
            <a href={`${homePrefix}${href}`} key={href} onClick={() => setOpen(false)}>{label}</a>
          ))}
        </nav>
        <a className="button button-primary" href="https://github.com/webxify/branchspace/releases/latest" onClick={() => setOpen(false)}>
          <AppButtonIcon />Download for macOS <span>↗</span>
        </a>
      </div>
    </div>
  );
}
