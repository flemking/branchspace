import test from "node:test";
import assert from "node:assert/strict";
import { access, readFile } from "node:fs/promises";

const read = (path) => readFile(new URL(path, import.meta.url), "utf8");
const [pkg, fonts, layout, css, home, page, provider, hero, countUp, tilt, reveal, howItWorks] = await Promise.all([
  read("../package.json"), read("../src/app/fonts.ts"), read("../src/app/layout.tsx"), read("../src/app/globals.css"),
  read("../src/app/components/home/home.module.css"), read("../src/app/page.tsx"),
  read("../src/app/components/motion/MotionProvider.tsx"), read("../src/app/components/home/Hero.tsx"),
  read("../src/app/components/home/CountUp.tsx"), read("../src/app/components/home/Tilt.tsx"),
  read("../src/app/components/home/Reveal.tsx"), read("../src/app/components/home/HowItWorks.tsx"),
]);

test("the site has a pinned motion and Geist foundation", () => {
  assert.equal(JSON.parse(pkg).dependencies.motion, "13.1.0");
  assert.match(fonts, /Geist_Mono/);
  assert.match(layout, /geistSans\.variable/);
  for (const token of ["--font-sans", "--font-mono"]) assert.match(css, new RegExp(token));
});

test("the homepage mirrors the app: dark, rounded figures, one purple accent", () => {
  assert.match(page, /colorScheme: "dark"/);
  assert.match(home, /ui-rounded/);
  assert.match(home, /--accent: #9c8cff/);
  assert.match(home, /backdrop-filter/);
  for (const token of ["--glass-fill", "--glass-specular", "--glass-rim"]) assert.match(css, new RegExp(`${token}:`), "subpages keep their glass tokens");
  assert.match(css, /prefers-reduced-transparency:reduce/);
});

test("motion is purposeful and respects user preferences", () => {
  assert.match(provider, /reducedMotion="user"/);
  for (const source of [hero, reveal, howItWorks]) assert.match(source, /motion\/react-m/, "LazyMotion strict needs m components");
  assert.match(hero, /useScroll/);
  assert.match(hero, /useTransform/);
  assert.match(hero, /useReducedMotion/);
  assert.match(countUp, /useInView/);
  assert.match(countUp, /useReducedMotion/);
  assert.match(tilt, /useReducedMotion/);
  assert.match(howItWorks, /AnimatePresence/);
  assert.match(home, /prefers-reduced-motion: reduce/);
  assert.match(css, /prefers-contrast:more/);
});

test("the hero recording and product shots ship with the site", async () => {
  for (const file of ["hero.mp4", "hero.webm", "hero-poster.webp", "01-scanning.webp", "03-worktrees-inspector.webp", "04-review.webp", "05-reclaimed.webp", "06-activity.webp", "00-onboarding.webp"]) {
    await access(new URL(`../public/app/${file}`, import.meta.url));
  }
  assert.match(hero, /playsInline/);
  assert.match(hero, /muted/);
  assert.match(hero, /poster="\/app\/hero-poster\.webp"/);
});

test("the end-of-year piece hides itself, works without a pointer and never sweeps your work", async () => {
  const [yearEnd, { season, pile }] = await Promise.all([
    read("../src/app/components/home/YearEnd.tsx"), import("../src/app/content/season.ts"),
  ]);
  assert.ok(season.ends > Date.UTC(2026, 11, 31) && season.ends < Date.UTC(2027, 1, 1));
  assert.match(yearEnd, /if \(!inSeason\) return null/);
  assert.match(yearEnd, /Sweep it all/);
  assert.match(yearEnd, /role="status"/);
  for (const name of ["src", ".git", "uncommitted work", ".env.local"]) assert.ok(pile.find((item) => item.name === name)?.keep, `${name} stays`);
});
