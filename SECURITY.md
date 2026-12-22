# Security policy

BranchSpace operates on developer source trees, so security and safety are product requirements.

## Reporting a vulnerability

Please report security issues privately: on GitHub, open the **Security** tab and choose **Report a vulnerability**, or email jb@webxify.com. Do not publish exploit details or attach real project data to a public issue.

Include:

- affected version or commit;
- macOS version;
- reproducible steps using a synthetic fixture;
- expected and observed behavior;
- whether a path outside the selected root, source file, Git metadata, or command execution was involved.

## Security boundaries

- Core scanning is local-first and does not upload project data or filenames; there is no telemetry.
- BranchSpace ships Developer ID–signed and notarized, with the hardened runtime, and without the App Sandbox — it can read what the signed-in user can read, so the checks below carry more weight than they would in a sandboxed app. It does not request administrator privileges as part of normal operation.
- Every Git command runs with config-driven code execution neutralized (filter drivers, `core.fsmonitor`, `core.hooksPath`, submodule transports disabled) and a sanitized environment — see `docs/SAFETY.md`.
- A process working inside a project blocks cleanup of that project; a check that can't be completed blocks it too (fail-closed), never assumes "not in use."
- Cleanup candidates are Git-aware and tiered (see `docs/SAFETY.md`); tracked files, nested repositories, and anything outside the selected root are never candidates, and protected paths cannot be overridden by custom rules.
- Cleanup uses `FileManager` APIs, not shell deletion. Restoring an item from the Trash verifies its identity (device and inode) before moving it back, and refuses rather than guesses when that identity can't be confirmed.
- Opening a project's folder in a terminal uses `NSWorkspace`, never AppleScript or shell string interpolation, so a folder name can't inject a command.
- Wake commands show the executable, arguments, working directory, and script policy before execution.
- Lifecycle scripts are disabled by default during restore.

- Background work (menu bar, login item, weekly clean) runs as the signed-in user. The weekly clean and low-disk prunes run only each tool's own prune command, never while that tool is running.
- The only network request is the signed update check (Sparkle), which can be turned off in Settings.

## Diagnostics

Diagnostics should be local and path-redacted. BranchSpace must not automatically upload crash reports, project contents, filenames, or command output.
