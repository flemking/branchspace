# Safety model

## Protected by invariant

The safety engine never creates a cleanup candidate from:

- source files and source directories;
- `.git` history, worktree metadata, or branches;
- lockfiles;
- `.env` and `.env.*` files;
- project configuration;
- the selected project root;
- symlink paths, or paths that escape the project boundary;
- any path outside the selected root.

A candidate must also be a real directory (`lstat`, no symlink follow) — a file that happens to share a generated-data name (a Bazel `BUILD` file lowercasing to `build`, for example) can never qualify.

Custom generated names only extend the approved generated-data set. They cannot weaken these protections.

## Tiered, Git-aware candidate rules

Generated-data names are split into two tiers:

- **Tier A — dependencies & framework caches** (`node_modules`, `.next`, `.nuxt`, `.svelte-kit`, `.turbo`, `.parcel-cache`, `.vite`, `.angular`): eligible once the Git and directory checks below pass.
- **Tier B — build outputs** (`dist`, `build`, `out`, `coverage`, `storybook-static`, `tmp`, `.cache`): eligible only when `.gitignore` also marks the path as ignored. Outside a Git project, Tier B is never eligible — only `.gitignore` can vouch for an ambiguous name.

Before either tier can qualify, BranchSpace checks, per worktree:

- **Tracked content.** `git ls-files` for the candidate; any tracked file inside it excludes the candidate, with the count in the reason ("Contains 12 files tracked by Git").
- **Nested repository.** A `.git` directory inside the candidate excludes it, even when the candidate sits inside a larger repository that isn't itself the top level.
- **Git-ignored (Tier B only).** `git check-ignore` must mark the path ignored.

When Git's answer can't be trusted — a timeout, a failed process, an unreadable repository — the candidate is excluded as unverified, never treated as safe by default.

## Fail-closed in-use detection

Before a candidate can be trashed, BranchSpace checks whether a running process's working directory is inside the project (a libproc scan of this user's processes, canonicalized paths, ancestors of BranchSpace itself excluded). The result is `free`, `inUse(processes)`, or `unknown(reason)`. `unknown` blocks the project exactly like `inUse` — a check that could not be completed is never treated as "not in use." This check runs both when a review is built and again immediately before each item is trashed, and the CLI (`apply`) performs the same sweep the app does.

## Git execution hardening

Every Git command BranchSpace runs resolves the real `git` binary (never the Xcode Command Line Tools install-prompt shim), runs with a sanitized environment, and neutralizes config-driven code execution: `core.fsmonitor`, `core.hooksPath`, repo-local `filter.*` clean/smudge/process drivers, and submodule transports are all disabled for the duration of the call. Commands run with a timeout and their output pipes are drained concurrently, so a large or hanging repository can't stall or deadlock a scan.

## Execution-time revalidation and receipts

A review's plan expires after a fixed window; an item reached after expiry is refused rather than executed against a stale plan. Immediately before trashing, BranchSpace re-checks the same directory, symlink, boundary, Git-tracking and in-use conditions used to build the plan — the file system between review and execution is never trusted to have stayed the way the review saw it.

A receipt is inserted as "planned" before anything is moved, so a database failure after a file operation can never lose the record of what happened. Every candidate's outcome — trashed (with the Trash path, device and inode), removed, skipped, or failed — is recorded individually with its reason.

## Put Back

Restoring a trashed item verifies the Trash path's device and inode against what was recorded before moving it back, and confirms the original location doesn't already hold something else — both checks fail closed: a missing identity, a mismatch, or an existing destination refuses the restore with an explanation rather than guessing.

## Storage honesty

BranchSpace keeps logical and allocated measurements separate. Hard-linked files are counted once for physical estimates. Shared package stores are called out instead of being treated as fully reclaimable. APFS sharing or unavailable allocation metadata lowers confidence and is shown to the user.

Moving Basic candidates to Trash is not reported as immediate free space. The UI explains that the user must empty Trash for the disk blocks to be reclaimed.

## Execution

The app does not shell out for deletion; it uses `FileManager`'s Trash API. Wake uses a lockfile-compatible command preview, a fixed project working directory, direct executable arguments, and lifecycle scripts disabled by default. Users must explicitly confirm any action that changes files or enables package scripts.

## Failure behavior

Permission errors, changed files, active processes, missing candidates, failed commands, and partial operations are recorded as visible states, with the plain reason shown per item. BranchSpace never silently broadens a cleanup plan to recover from an error.
