import ContentPage from "../components/content/ContentPage";
import { pageMetadata } from "../lib/metadata";
import { site, webAnalyticsToken } from "../content/site";

const title = "Local-first privacy, without an account";
const description = "BranchSpace scans and analyzes projects locally, works offline, and does not upload project data, source code, paths, or filenames for core functionality.";
export const metadata = pageMetadata(title, description, "/privacy/");

export default function PrivacyPage() {
  return <ContentPage title={title} summary={description} path="/privacy/" section="Privacy" related={[{href:"/pricing/",label:"Free and open source"},{href:"/safety/",label:"Read the safety model"},{href:"/features/developer-storage-analysis/",label:"See what storage analysis measures"}]}>
    <h2>Project analysis stays on this Mac</h2><p>Repository discovery, worktree understanding, package-manager detection, file classification, storage calculations, cleanup plans, and history are processed locally. Core functionality does not require cloud access.</p>
    <h2>No filename telemetry</h2><p>BranchSpace does not upload filenames, project paths, source code, Git metadata, or environment-file contents. There is no automatic telemetry requirement.</p>
    <h2>Local records remain under user control</h2><p>Scans, history, manifests, rules, and schedules are stored in a versioned local database. A diagnostic export, if requested by the user, is created locally with paths redacted.</p>
    <h2>The only network request</h2><p>BranchSpace goes online for one thing: it checks branchspace.flemking.com for updates, downloading a small signed feed. Nothing about your Mac or your projects is sent, and you can turn the check off in Settings. When you clean with a tool’s own command, such as brew or Docker, that tool runs as it would in Terminal.</p>
    <h2>Check it yourself</h2><p>BranchSpace is open source. The code that scans, cleans and checks for updates is <a href={site.repo}>on GitHub</a>.</p>
    <h2>No elevated privileges</h2><p>BranchSpace operates as the signed-in macOS user and never asks for administrator privileges.</p>
    <h2>This website</h2><p>{webAnalyticsToken ? "The website uses Cloudflare Web Analytics to count visits, pages and referring sites. It sets no cookies, doesn't fingerprint you and collects no personal data. " : ""}Downloads of the app are counted — the file and the country, nothing that identifies who downloaded it. The app itself sends none of this.</p>
    <h2>Contact</h2><p>Questions about privacy: <a href="mailto:jb@webxify.com">jb@webxify.com</a>.</p>
  </ContentPage>;
}
