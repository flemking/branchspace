import ContentPage from "../components/content/ContentPage";
import { pageMetadata } from "../lib/metadata";
import { checkoutURL, site } from "../content/site";

const title = "BranchSpace pricing: free forever, Pro $7.99 once";
const description = "BranchSpace is free forever for finding and reclaiming developer storage. BranchSpace Pro is $7.99 once — no subscription — with every 1.x update included.";
export const metadata = pageMetadata(title, description, "/pricing/");

export default function PricingPage() {
  return <ContentPage title={title} summary={description} path="/pricing/" section="Pricing" related={[{href:"/safety/",label:"Read the safety model"},{href:"/features/worktree-hibernation/",label:"Explore worktree hibernation"},{href:"/privacy/",label:"Read the privacy promise"}]}>
    <h2>Free, forever</h2><p>Scan a project folder as often as you like, see every repository and worktree with honest storage numbers, pick the worktrees to clean, and review exactly what moves. Cleanups go to the Trash with Put Back, receipts, and reinstall commands. There is no size limit and no account.</p>
    <h2>Pro: $7.99 once</h2><p>Pro is for keeping a busy Mac clean without thinking about it: one-click Clean Up of every dormant worktree, one-click cleaning of developer caches and Docker with each tool's own command, unlimited folders scanned together, one-click Wake that reinstalls dependencies with the log in view, automatic scanning of AI-agent worktree folders, and a menu bar extra with the recoverable total. Scheduled scans and automatic rules are coming in 1.x updates, which Pro includes. Your first one-click Clean Up is free.</p>
    <h2>Safety is never a paid feature</h2><p>The review before every cleanup, Trash-first moves, Put Back, receipts, and the rules that protect source code, Git history, lockfiles, environment files and uncommitted work are the same in both versions.</p>
    <h2>Buying and activating</h2><p><a href={checkoutURL}>Buy BranchSpace Pro</a> through Lemon Squeezy, our payment provider and merchant of record. Your license key arrives by email; paste it in BranchSpace → Settings → License. Each key activates one Mac. To move it, choose Deactivate on the old Mac and activate it on the new one. Questions: <a href={site.feedback}>{site.feedbackEmail}</a>.</p>
  </ContentPage>;
}
