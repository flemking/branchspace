/**
 * The end-of-year piece: a pile of clutter to sweep off 2027. It hides itself after `ends`, even without a redeploy.
 * ponytail: one hard-coded season. Next December, change the years; to drop it, delete this file, YearEnd.tsx and
 * their two uses in page.tsx and Hero.tsx.
 */
export const season = {
  ends: Date.UTC(2027, 0, 16),
  year: "2027",
  link: "Sweep out 2026",
  title: "Sweep 2026 off your disk.",
  lead: "Run your cursor or finger through the pile. What your tools can rebuild flies off. Your work doesn’t move.",
  done: "2027 starts clean, and your work is right where you left it.",
} as const;

/** What the pile holds: names BranchSpace really cleans, and (`keep`) things it never touches. */
export const pile: readonly { name: string; tone: "violet" | "blue" | "teal" | "amber" | "cyan"; keep?: true }[] = [
  { name: "node_modules", tone: "violet" },
  { name: "Docker build cache", tone: "blue" },
  { name: ".next", tone: "teal" },
  { name: "src", tone: "violet", keep: true },
  { name: "DerivedData", tone: "amber" },
  { name: "target", tone: "cyan" },
  { name: "node_modules, again", tone: "violet" },
  { name: ".venv", tone: "teal" },
  { name: ".git", tone: "violet", keep: true },
  { name: "npm cache", tone: "blue" },
  { name: ".turbo", tone: "amber" },
  { name: "Homebrew downloads", tone: "cyan" },
  { name: "uncommitted work", tone: "violet", keep: true },
  { name: "dist", tone: "teal" },
  { name: "uv cache", tone: "blue" },
  { name: "node_modules, from March", tone: "violet" },
  { name: ".env.local", tone: "violet", keep: true },
  { name: "coverage", tone: "amber" },
];
