import ContentPage from "../../components/content/ContentPage";
import { pageMetadata } from "../../lib/metadata";

const title = "Developer storage analysis that understands Git and package managers";
const description = "See logical size, allocated disk usage, and conservative reclaimable space across repositories, worktrees, dependencies, caches, and build outputs.";
export const metadata = pageMetadata(title, description, "/features/developer-storage-analysis/");

export default function StorageAnalysisPage() {
  return <ContentPage title={title} summary={description} path="/features/developer-storage-analysis/" section="Storage analysis" related={[{href:"/guides/pnpm-hard-links-disk-usage/",label:"Understand pnpm hard links"},{href:"/features/worktree-hibernation/",label:"See the hibernation workflow"},{href:"/privacy/",label:"Read the local privacy promise"}]}>
    <h2>Folder size is not the same as recoverable space</h2><p>Logical size counts file content. Allocated size reflects the disk blocks currently assigned to those files. Immediately reclaimable space can be smaller because of hard links, shared stores, APFS behavior, or files moved to Trash.</p>
    <h2>Package-manager context matters</h2><p>BranchSpace detects npm, pnpm, Yarn, and Bun from project files and lockfiles. It identifies generated dependency directories without treating a shared pnpm content-addressable store as though every worktree owns a separate copy.</p>
    <h2>Estimates stay conservative</h2><p>When the filesystem cannot prove that deleting a path will release every allocated block, BranchSpace shows uncertainty rather than inflating the recovery number. Hard-link reuse and APFS sharing remain visible in the explanation.</p>
    <h2>Activity changes the recommendation, not the safety rules</h2><p>Source changes, Git metadata, merged branches, known agent markers, and active processes can explain why a worktree looks dormant or active. They never authorize BranchSpace to cross a protected path boundary.</p>
  </ContentPage>;
}
