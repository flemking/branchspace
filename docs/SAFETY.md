# Safety model

## Protected by invariant

The safety engine does not create candidates from:

- source files and source directories;
- `.git` history, worktree metadata, or branches;
- lockfiles;
- `.env` and `.env.*` files;
- project configuration;
- the selected project root;
- symlink paths that escape the project boundary;
- any path outside the selected root.

Custom generated names only extend the approved generated-data set. They cannot weaken these protections.

## Storage honesty

BranchSpace keeps logical and allocated measurements separate. Hard-linked files are counted once for physical estimates. Shared package stores are called out instead of being treated as fully reclaimable. APFS sharing or unavailable allocation metadata lowers confidence and is shown to the user.

Moving Basic candidates to Trash is not reported as immediate free space. The UI explains that the user must empty Trash for the disk blocks to be reclaimed.

## Execution

The app does not shell out for deletion. Wake uses a lockfile-compatible command preview, a fixed project working directory, direct executable arguments, and lifecycle scripts disabled by default. Users must explicitly confirm any action that changes files or enables package scripts.

## Failure behavior

Permission errors, changed files, active processes, missing candidates, failed commands, and partial operations are recorded as visible states. BranchSpace never silently broadens a cleanup plan to recover from an error.
