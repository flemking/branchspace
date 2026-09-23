import ContentPage from "../components/content/ContentPage";
import { pageMetadata } from "../lib/metadata";

const title = "BranchSpace pricing: free forever, Pro $7.99 once";
const description = "BranchSpace is free forever for finding and reclaiming developer storage. BranchSpace Pro will cost $7.99 once, with every 1.x update and no subscription. During early access, every feature is free.";
export const metadata = pageMetadata(title, description, "/pricing/");

export default function PricingPage() {
  return <ContentPage title={title} summary={description} path="/pricing/" section="Pricing" related={[{href:"/safety/",label:"Read the safety model"},{href:"/features/worktree-hibernation/",label:"Explore worktree hibernation"},{href:"/privacy/",label:"Read the privacy promise"}]}>
    <h2>Free, forever</h2><p>Scan a project folder as often as you like, see every repository and worktree with honest storage numbers, pick the worktrees to clean, and review exactly what moves. Cleanups go to the Trash with Put Back, receipts, and reinstall commands. There is no size limit and no account.</p>
    <h2>Pro: $7.99 once</h2><p>Pro is for keeping a busy Mac clean without thinking about it: one-click Clean Up of every dormant worktree, unlimited folders scanned together, one-click Wake that reinstalls dependencies with visible logs, merged-branch and agent-workspace detection, a menu bar extra with disk-space alerts, and scheduled scans with automatic rules. Your first one-click Clean Up is free.</p>
    <h2>Safety is never a paid feature</h2><p>The review before every cleanup, Trash-first moves, Put Back, receipts, and the rules that protect source code, Git history, lockfiles, environment files and uncommitted work are the same in both versions.</p>
    <h2>Early access</h2><p>Pro is coming soon. Until it launches, every feature in BranchSpace is free.</p>
  </ContentPage>;
}
