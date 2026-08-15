import ContentPage from "../components/content/ContentPage";
import { guides } from "../content/guides";
import { pageMetadata } from "../lib/metadata";

export const metadata = pageMetadata("Developer storage guides", "Practical guides to Git worktree storage, safe node_modules cleanup, pnpm hard links, and AI coding-agent workspace hibernation.", "/guides/");

export default function GuidesPage() {
  return <ContentPage title="Developer storage guides" summary="Practical, conservative guidance for understanding and reclaiming storage across Git worktrees and JavaScript development environments." path="/guides/" section="Guides" related={[{href:"/features/developer-storage-analysis/",label:"BranchSpace storage analysis"},{href:"/safety/",label:"The BranchSpace safety model"}]}>
    <div className="guide-index">{guides.map((guide) => <a href={`/guides/${guide.slug}/`} key={guide.slug}><span>Guide</span><h2>{guide.title}</h2><p>{guide.description}</p><b>Read guide ↗</b></a>)}</div>
  </ContentPage>;
}
