import ContentPage from "../components/content/ContentPage";
import { pageMetadata } from "../lib/metadata";
import { site } from "../content/site";

const title = "BranchSpace is free and open source";
const description = "Every BranchSpace feature is free. There is no paid version, no account and no telemetry, and the source code is public under the MIT license.";
export const metadata = pageMetadata(title, description, "/pricing/");

export default function PricingPage() {
  return <ContentPage title={title} summary={description} path="/pricing/" section="Pricing" related={[{href:"/safety/",label:"Read the safety model"},{href:"/features/developer-data-and-docker/",label:"Clean caches and Docker"},{href:"/privacy/",label:"Read the privacy promise"}]}>
    <h2>What you get</h2><p>Everything. My Mac and one-click Clean Up, developer caches and Docker, idle projects and worktrees with Put Back, apps and their leftovers, the menu bar, low-disk warnings, and the weekly clean that runs by itself while your Mac is idle.</p>
    <h2>Why it is open source</h2><p>An app that removes files should show how it decides. The safety rules, the in-use checks and their tests are all in <a href={site.repo}>the repository</a>. Read them, build the app yourself, change it, or share it.</p>
    <h2>How to help</h2><p>Report a bug or a cache BranchSpace doesn’t know yet on <a href={`${site.repo}/issues`}>GitHub</a>, or write to <a href={site.feedback}>{site.feedbackEmail}</a>.</p>
  </ContentPage>;
}
