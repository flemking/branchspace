import test from "node:test";
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";

const read = (path) => readFile(new URL(path, import.meta.url), "utf8");
const [page, hero, home, sections, howItWorks, content, mobileMenu, brandMark, buttonIcon, layout, manifest, styles] = await Promise.all([
  read("../src/app/page.tsx"),
  read("../src/app/components/home/Hero.tsx"),
  read("../src/app/content/home.ts"),
  read("../src/app/components/home/Sections.tsx"),
  read("../src/app/components/home/HowItWorks.tsx"),
  read("../src/app/content/product.ts"),
  read("../src/app/components/MobileMenu.tsx"),
  read("../src/app/components/brand/BrandMark.tsx"),
  read("../src/app/components/brand/AppButtonIcon.tsx"),
  read("../src/app/layout.tsx"),
  read("../src/app/manifest.ts"),
  read("../src/app/globals.css"),
]);

test("landing keeps the exact BranchSpace promise and actions", () => {
  assert.match(home, /Mac cleaner that knows what a developer’s disk is full of/);
  assert.match(home, /what it freed, what it left, and why/);
  assert.match(home, /Every feature free/);
  assert.match(hero, /Download for macOS/);
  assert.match(hero, /View on GitHub/);
  assert.match(sections, /Download for macOS/);
});

test("landing explains the complete lifecycle and protection boundary", () => {
  for (const step of ["Scan", "Review", "Reclaim", "Put Back"]) assert.match(home, new RegExp(`title: "${step}"`));
  for (const item of ["Source code", "Git history and branches", "Lockfiles", "Environment files", "Project configuration", "Uncommitted work"]) assert.match(home, new RegExp(item));
  assert.match(howItWorks, /aria-label="Scan, Review, Reclaim, Put Back"/);
  for (const question of ["What changes", "Why it's safe", "What stays untouched", "How to restore"]) assert.match(home, new RegExp(question));
});

test("every number on the page is measured or sourced", () => {
  const sources = [...home.matchAll(/href: "(https:[^"]+)"/g)].map((match) => match[1]);
  assert.equal(sources.length, 3, "each problem stat links its public source");
  assert.match(home, /Measured on the founder's Mac/);
  assert.match(home, /Your numbers will differ/);
  assert.match(sections, /rel="noopener noreferrer"/);
  assert.match(hero, /illustrative workspace/);
});

test("BranchSpace is presented as free and open source, with nothing left to buy", async () => {
  const [site, pricing, llms, privacy] = await Promise.all(["../src/app/content/site.ts", "../src/app/pricing/page.tsx", "../public/llms.txt", "../src/app/privacy/page.tsx"].map(read));
  for (const source of [sections, content, pricing, llms, privacy]) assert.match(source, /open source/i);
  assert.match(site, /github\.com\/flemking\/branchspace/);
  assert.match(sections, /href=\{site\.repo\}/);
  for (const source of [home, hero, sections, content, site, pricing, llms, privacy]) assert.doesNotMatch(source, /7\.99|lemon|\bPro\b|license key/i);
});

test("navigation, FAQ and the product walkthrough are keyboard accessible", () => {
  assert.match(sections, /<details/);
  assert.match(sections, /<summary>/);
  assert.match(sections, /faqItems\.map/);
  assert.match(page, /<Faq \/>/);
  assert.match(sections, /scope="row"/);
  assert.match(mobileMenu, /aria-expanded=\{open\}/);
  assert.match(mobileMenu, /Close navigation/);
  assert.match(mobileMenu, /Escape/);
  assert.match(content, /Claude Code, Cursor and Codex/);
});

test("purple BranchSpace icon is shared by app-facing website surfaces", () => {
  assert.match(brandMark, /assets\/branchspace-icon\.png/);
  assert.match(buttonIcon, /assets\/branchspace-icon\.png/);
  assert.match(hero, /assets\/branchspace-icon\.png/);
  assert.match(layout, /assets\/branchspace-icon\.png/);
  assert.match(manifest, /assets\/branchspace-icon\.png/);
  assert.match(styles, /button-app-icon/);
  assert.match(styles, /#35166b/);
});

test("download goes straight to the notarized release DMG", async () => {
  const site = await read("../src/app/content/site.ts");
  assert.match(site, /branchspace\.flemking\.com\/download\/BranchSpace\.dmg/);
  assert.match(content, /notarized by Apple/);
  for (const source of [home, hero, sections, content]) assert.doesNotMatch(source, /Open Anyway/, "the build is notarized: no Gatekeeper workaround");
});

test("the privacy copy names the only network request", async () => {
  assert.match(content, /What does BranchSpace send over the network\?/);
  assert.match(await read("../src/app/privacy/page.tsx"), /The only network request</);
});
