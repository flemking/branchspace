import ContentPage from "../components/content/ContentPage";
import { pageMetadata } from "../lib/metadata";

const title = "Local-first privacy, without an account";
const description = "BranchSpace scans and analyzes projects locally, works offline, and does not upload project data, source code, paths, or filenames for core functionality.";
export const metadata = pageMetadata(title, description, "/privacy/");

export default function PrivacyPage() {
  return <ContentPage title={title} summary={description} path="/privacy/" section="Privacy" related={[{href:"/pricing/",label:"Compare Free and Pro"},{href:"/safety/",label:"Read the safety model"},{href:"/features/developer-storage-analysis/",label:"See what storage analysis measures"}]}>
    <h2>Project analysis stays on this Mac</h2><p>Repository discovery, worktree understanding, package-manager detection, file classification, storage calculations, cleanup plans, and history are processed locally. Core functionality does not require cloud access.</p>
    <h2>No filename telemetry</h2><p>BranchSpace does not upload filenames, project paths, source code, Git metadata, or environment-file contents. There is no automatic telemetry requirement for Basic or Pro.</p>
    <h2>Local records remain under user control</h2><p>Scans, history, manifests, rules, schedules, and offline entitlements are stored in a versioned local database. A diagnostic export, if requested by the user, is created locally with paths redacted.</p>
    <h2>The only network requests</h2><p>BranchSpace goes online for two things. It checks branchspace.flemking.com for updates, downloading a small signed feed; nothing about your Mac or your projects is sent. With BranchSpace Pro, it sends your license key and this Mac's name to Lemon Squeezy, our payment provider, to activate the key, re-checks it about once a month, and contacts it again if you deactivate this Mac. Purchases are handled by Lemon Squeezy as merchant of record under its own privacy policy.</p>
    <h2>No elevated privileges</h2><p>BranchSpace operates as the signed-in macOS user. Scheduled scans use a per-user LaunchAgent and do not require administrator privileges.</p>
  </ContentPage>;
}
