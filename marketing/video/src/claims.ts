// Every number and string the ads show. Change them here only, so all seven ads stay in sync.
// Measured on the maker's Mac on 2026-10-08 by a read-only scan of the 1.2 build, unless noted.
// Re-read them after a real cleanup before posting: nothing below was freed yet, only measured.

export const claims = {
  diskGB: 494, // disk size
  freeGB: 14.0, // free space at the time of the scan
  recordingsGB: 14.8, // ~/.gemini/antigravity-ide/browser_recordings, all older than 14 days
  recordingFolders: [10.79, 1.48, 1.1, 0.43, 0.41, 0.32, 0.29, 0.19, 0.07, 0.06], // per conversation, GB
  runtimesTotalGB: 17.0, // iOS 26.5 + iOS 26.4.1, from simctl
  runtimeGB: 8.5, // iOS 26.4.1, used by no simulator
  dockerPruneGB: 8.9, // untagged images + unused build cache (what the safe prune removes)
  codexSessionsGB: 3.9, // Codex sessions older than 30 days
  playwrightOldGB: 1.1, // Playwright browser revisions older than the newest of each
  // The 1.0 launch numbers (MARKETING_PROMPT.md), September 2026.
  dockerImages: 98,
  dockerUnused: 64,
  price: "$7.99",
  url: "branchspace.flemking.com",
};

// What "Free space now" would select on that Mac: Docker prune + old recordings + the unused runtime.
export const freeNowGB = +(claims.dockerPruneGB + claims.recordingsGB + claims.runtimeGB).toFixed(1);
export const hiddenTotalGB =
  claims.runtimesTotalGB + claims.recordingsGB + claims.dockerPruneGB + claims.codexSessionsGB + claims.playwrightOldGB;

export const gb = (value: number) => (value < 1 ? `${Math.round(value * 1000)} MB` : `${value.toFixed(1).replace(/\.0$/, "")} GB`);
