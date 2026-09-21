# Security policy

BranchSpace operates on developer source trees, so security and safety are product requirements.

## Reporting a vulnerability

Please report security issues privately through the repository’s security advisory mechanism when available. Do not publish exploit details or attach real project data to a public issue.

Include:

- affected version or commit;
- macOS version;
- reproducible steps using a synthetic fixture;
- expected and observed behavior;
- whether a path outside the selected root, source file, Git metadata, or command execution was involved.

## Security boundaries

- Core scanning is local-first and does not upload project data or filenames.
- The app uses user-selected folders and security-scoped access; it does not request administrator privileges as part of normal operation.
- Cleanup candidates are allowlisted generated paths. Protected paths cannot be overridden by custom rules.
- Cleanup uses `FileManager` APIs, not shell deletion.
- Wake commands show the executable, arguments, working directory, and script policy before execution.
- Lifecycle scripts are disabled by default during restore.
- Pro lifetime licenses are verified locally with signed payloads.
- Automation uses a per-user LaunchAgent rather than a privileged system daemon.

## Diagnostics

Diagnostics should be local and path-redacted. BranchSpace must not automatically upload crash reports, project contents, filenames, or command output.
