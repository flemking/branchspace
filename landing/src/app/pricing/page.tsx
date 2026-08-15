import ContentPage from "../components/content/ContentPage";
import { pageMetadata } from "../lib/metadata";

const title = "BranchSpace pricing: free Basic, $29 lifetime Pro";
const description = "BranchSpace Basic is free forever and open source. BranchSpace Pro costs $29 once, with no subscription or recurring fee.";
export const metadata = pageMetadata(title, description, "/pricing/");

export default function PricingPage() {
  return <ContentPage title={title} summary={description} path="/pricing/" section="Pricing" related={[{href:"/open-source/",label:"What is open source"},{href:"/features/worktree-hibernation/",label:"Explore worktree hibernation"},{href:"/privacy/",label:"Read the privacy promise"}]}>
    <h2>Basic: free forever</h2><p>Basic includes local project scanning, repository and worktree discovery, storage analysis, safe generated-data cleanup to Trash, cleanup history, and restore information. An account is not required.</p>
    <h2>Pro: $29 one time</h2><p>Pro unlocks smart recommendations, bulk hibernation, one-click Wake with visible logs, scheduled scans, storage limits, notifications, menu-bar access, agent markers, and active-process checks.</p>
    <h2>No recurring fees</h2><p>The Pro license is a lifetime license for the purchased product edition. BranchSpace does not use subscription pricing for Pro.</p>
  </ContentPage>;
}
