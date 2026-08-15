import ContentPage from "../components/content/ContentPage";
import { pageMetadata } from "../lib/metadata";

const title = "BranchSpace Basic is free forever and open source";
const description = "The Basic macOS app and shared scanning, Git, storage, and safety engines are published under Apache-2.0 so the local-first safety model can be inspected.";
export const metadata = pageMetadata(title, description, "/open-source/");

export default function OpenSourcePage() {
  return <ContentPage title={title} summary={description} path="/open-source/" section="Open source" related={[{href:"/pricing/",label:"Compare Basic and Pro"},{href:"/safety/",label:"Inspect the safety guarantees"},{href:"https://github.com/webxify/branchspace",label:"Open the GitHub repository"}]}>
    <h2>A useful community edition</h2><p>Basic includes real repository and worktree discovery, package-manager intelligence, honest storage analysis, reviewable generated-data cleanup to Trash, history, and restore instructions.</p>
    <h2>Shared engines are inspectable</h2><p>The scanner, Git, storage, and safety engines are designed as local Swift packages under Apache-2.0. Contributors can test path protection and storage behavior without depending on the private Pro interface.</p>
    <h2>Pro funds advanced lifecycle work</h2><p>Pro connects through stable entitlement and engine interfaces. Its one-time license unlocks smart recommendations, bulk workflows, Wake automation, scheduled scans, notifications, and the menu-bar companion.</p>
  </ContentPage>;
}
