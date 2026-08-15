import ContentPage from "../components/content/ContentPage";
import { pageMetadata } from "../lib/metadata";

const title = "The BranchSpace safety model";
const description = "BranchSpace never removes source code, Git history, branches, lockfiles, environment files, project configuration, scan roots, or files beyond symlink boundaries.";
export const metadata = pageMetadata(title, description, "/safety/");

export default function SafetyPage() {
  return <ContentPage title={title} summary={description} path="/safety/" section="Safety" related={[{href:"/features/worktree-hibernation/",label:"How safe hibernation works"},{href:"/privacy/",label:"Local-first privacy"},{href:"/guides/clean-node-modules-safely/",label:"Clean node_modules safely"}]}>
    <h2>Protected paths are immutable</h2><p>The source tree, <code>.git</code> data, branches, lockfiles, environment files, project configuration, chosen scan roots, and symlink boundaries cannot be overridden by a user cleanup rule.</p>
    <h2>Cleanup starts with an allowlist</h2><p>BranchSpace recognizes generated data produced by npm, pnpm, Yarn, Bun, and common JavaScript frameworks. User-defined rules can extend that allowlist, but cannot convert protected content into removable content.</p>
    <h2>Every plan has a fingerprint</h2><p>Before applying a cleanup, BranchSpace verifies that planned paths still match their reviewed state. Missing files, changed project state, permission failures, or active-process locks fail closed and remain visible in history.</p>
    <h2>Recovery information is part of the action</h2><p>Each cleanup records a receipt or manifest, package manager, restore instructions, and affected paths. Partial failures are not hidden, and commands require visible confirmation.</p>
  </ContentPage>;
}
