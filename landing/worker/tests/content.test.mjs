import test from "node:test";
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";

const worker = await readFile(new URL("../src/index.ts", import.meta.url), "utf8");

test("release boundary is read-only and cacheable", () => {
  assert.match(worker, /request\.method === "GET"/);
  assert.match(worker, /url\.pathname === "\/api\/release"/);
  assert.match(worker, /cache-control/);
  assert.match(worker, /github\.com\/flemking\/branchspace\/releases\/latest\/download\/BranchSpace\.dmg/);
  assert.doesNotMatch(worker, /filename|projectData|upload/i);
});
