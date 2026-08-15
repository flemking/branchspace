import test from "node:test";
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";

const read = (path) => readFile(new URL(path, import.meta.url), "utf8");
const [pkg, fonts, layout, css, provider, heroDemo, problem, product] = await Promise.all([
  read("../package.json"), read("../src/app/fonts.ts"), read("../src/app/layout.tsx"), read("../src/app/globals.css"),
  read("../src/app/components/motion/MotionProvider.tsx"), read("../src/app/components/hero/HeroLifecycleDemo.tsx"),
  read("../src/app/components/sections/ProblemSection.tsx"), read("../src/app/components/product/ProductDemo.tsx"),
]);

test("Liquid Aurora has a pinned motion and Geist foundation", () => {
  assert.equal(JSON.parse(pkg).dependencies.motion, "13.1.0");
  assert.match(fonts, /Geist_Mono/);
  assert.match(layout, /geistSans\.variable/);
  for (const token of ["--font-sans", "--font-mono", "--aurora-violet", "--aurora-blue", "--aurora-teal"]) assert.match(css, new RegExp(token));
});

test("motion is purposeful and respects user preferences", () => {
  assert.match(provider, /reducedMotion="user"/);
  assert.match(heroDemo, /pathLength/);
  assert.match(heroDemo, /useInView/);
  assert.match(problem, /useScroll/);
  assert.match(problem, /useSpring/);
  assert.match(product, /AnimatePresence/);
  assert.match(css, /prefers-reduced-motion:reduce/);
  assert.match(css, /prefers-contrast:more/);
});
