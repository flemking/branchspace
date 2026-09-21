import test from "node:test";
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";

const read = (path) => readFile(new URL(path, import.meta.url), "utf8");
const [page, hero, product, lifecycle, content, mobileMenu, brandMark, buttonIcon, layout, manifest, styles] = await Promise.all([
  read("../src/app/page.tsx"),
  read("../src/app/components/hero/HeroSection.tsx"),
  read("../src/app/components/product/ProductDemo.tsx"),
  read("../src/app/components/sections/LifecycleSection.tsx"),
  read("../src/app/content/product.ts"),
  read("../src/app/components/MobileMenu.tsx"),
  read("../src/app/components/brand/BrandMark.tsx"),
  read("../src/app/components/brand/AppButtonIcon.tsx"),
  read("../src/app/layout.tsx"),
  read("../src/app/manifest.ts"),
  read("../src/app/globals.css"),
]);

test("landing keeps the exact BranchSpace promise and actions", () => {
  assert.match(hero, /Hibernate inactive worktrees/);
  assert.match(hero, /Recover the space they actually occupy/);
  assert.match(hero, /Download for macOS/);
  assert.match(hero, /View on GitHub/);
  assert.match(hero, /Free and open source/);
  assert.match(hero, /\$29 once/);
});

test("landing explains the complete lifecycle and protection boundary", () => {
  for (const step of ["Scan", "Understand", "Review", "Hibernate", "Restore"]) assert.match(content, new RegExp(`\\"${step}\\"`));
  for (const item of ["Source code", "Git history and branches", "Lockfiles", "Environment files", "Project configuration"]) assert.match(content, new RegExp(item));
  assert.match(lifecycle, /aria-label="Scan, Understand, Review, Hibernate, Restore"/);
});

test("product preview and mobile navigation are keyboard accessible", () => {
  assert.match(product, /role="tablist"/);
  assert.match(product, /aria-selected=\{active === id\}/);
  for (const tab of ["Overview", "Worktrees", "Review", "Restore"]) assert.match(product, new RegExp(`\\"${tab}\\"`));
  assert.match(product, /ArrowRight/);
  assert.match(mobileMenu, /aria-expanded=\{open\}/);
  assert.match(mobileMenu, /Close navigation/);
  assert.match(mobileMenu, /Escape/);
  assert.match(page, /<FaqSection/);
});

test("purple BranchSpace icon is shared by app-facing website surfaces", () => {
  assert.match(brandMark, /assets\/branchspace-icon\.png/);
  assert.match(buttonIcon, /assets\/branchspace-icon\.png/);
  assert.match(layout, /assets\/branchspace-icon\.png/);
  assert.match(manifest, /assets\/branchspace-icon\.png/);
  assert.match(styles, /button-app-icon/);
  assert.match(styles, /#35166b/);
});
