// Renders every ad in its main format, or every format with --all (--missing skips files already rendered).
import { execFileSync } from "node:child_process";
import { existsSync } from "node:fs";

const main = ["Ad1-ZeroBytes-9x16", "Ad2-Hidden-9x16", "Ad3-Agents-16x9", "Ad4-Simulators-9x16", "Ad5-PutBack-16x9", "Ad6-Docker-16x9", "Ad7-Price-1x1"];
const ids = process.argv.includes("--all")
  ? execFileSync("npx", ["remotion", "compositions", "src/index.ts", "--quiet"], { encoding: "utf8" }).trim().split("\n").pop().split(/\s+/)
  : main;
const skip = process.argv.includes("--missing");
for (const id of ids) {
  if (skip && existsSync(`out/${id}.mp4`)) continue;
  console.log(`Rendering ${id}…`);
  execFileSync("npx", ["remotion", "render", "src/index.ts", id, `out/${id}.mp4`, "--codec=h264", "--crf=20", "--log=error"], { stdio: "inherit" });
}
