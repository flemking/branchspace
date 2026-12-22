import ContentPage from "../../components/content/ContentPage";
import { pageMetadata } from "../../lib/metadata";

const title = "Git worktree hibernation without deleting your work";
const description = "Hibernate the rebuildable parts of inactive Git worktrees while source code, branches, Git history, lockfiles, and project configuration stay protected.";
export const metadata = pageMetadata(title, description, "/features/worktree-hibernation/");

export default function WorktreeHibernationPage() {
  return <ContentPage title={title} summary={description} path="/features/worktree-hibernation/" section="Worktree hibernation" related={[{href:"/safety/",label:"How BranchSpace protects source code"},{href:"/guides/git-worktree-disk-space/",label:"Why Git worktrees consume disk space"},{href:"/pricing/",label:"Free and open source"}]}>
    <h2>Hibernation is a lifecycle state, not project deletion</h2><p>A hibernated worktree keeps the files that define the project: source, Git metadata, branches, lockfiles, environment files, and configuration. BranchSpace removes only generated directories approved by its safety engine, such as dependencies and build caches that can be recreated.</p>
    <h2>Review comes before action</h2><p>The cleanup plan lists exact paths, reasons, allocated-size estimates, uncertainty, and protected data. If the project changes after the plan is created, the plan becomes stale and BranchSpace fails closed instead of applying it.</p>
    <h2>Basic uses the macOS Trash</h2><p>BranchSpace Basic moves approved generated data to Trash. The storage becomes immediately available only after Trash is emptied. The cleanup receipt records what moved and how to rebuild the environment.</p>
    <h2>Wake restores the development environment</h2><p>BranchSpace selects a lockfile-compatible package-manager command, previews it, and records the wake plan. BranchSpace can run the command with scripts disabled by default, stream logs, and support cancellation. Commands never run silently.</p>
  </ContentPage>;
}
