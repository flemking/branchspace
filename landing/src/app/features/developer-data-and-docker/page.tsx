import ContentPage from "../../components/content/ContentPage";
import { pageMetadata } from "../../lib/metadata";

const title = "Clean developer caches and Docker on your Mac, with each tool's own command";
const description = "BranchSpace maps what developer tools keep outside your projects — package caches, Docker images and build cache, Xcode data, AI models, agent logs — and cleans caches and Docker safely, keeping what's in use.";
export const metadata = pageMetadata(title, description, "/features/developer-data-and-docker/");

export default function DeveloperDataPage() {
  return <ContentPage title={title} summary={description} path="/features/developer-data-and-docker/" section="Developer Data & Docker" related={[{href:"/guides/docker-disk-space-mac/",label:"Why Docker takes so much disk space"},{href:"/guides/clear-developer-caches-mac/",label:"Clear npm, pnpm and uv caches"},{href:"/safety/",label:"What BranchSpace never touches"}]}>
    <h2>The space outside your projects</h2><p>Package managers, Docker, Xcode and AI tools keep data outside every project: download caches for uv, npm, pnpm, Yarn, Bun, pip, Homebrew, Go, Cargo and more; Docker images and build cache; Xcode DerivedData, archives and simulators; old Node, Python and Rust versions; Playwright browsers; Hugging Face, Whisper and Ollama models; and coding-agent session logs. BranchSpace's Developer Data map finds what exists on your Mac and measures what each could honestly give back.</p>
    <h2>Measured the way the disk sees it</h2><p>Sizes are clone-aware: blocks an APFS clone shares with a copy elsewhere don't count, because deleting one copy frees nothing. Docker's figures come from Docker itself, since its data lives in a virtual disk. Folders that hold your settings or history are shown for reference and never counted as cleanable.</p>
    <h2>Cleaned by the tool that owns it</h2><p>Caches are cleaned with each tool's own command — uv cache prune, npm cache verify, pnpm store prune, brew cleanup and so on — and keeping what's in use always comes first; cleaning everything is a separate, explicit choice. You review the exact command before it runs, watch its log, and see the space that actually came back. Nothing runs while the tool, or anything using its files, is open. Every cleanup gets a receipt in Activity.</p>
    <h2>Docker without the risk</h2><p>The Docker section lists every image with what removing it would free, plus build cache, containers and volumes. Remove the unused images you pick, or unused build cache, in one step. Images a container uses, containers and volumes are never removed, and Docker is never forced. OrbStack and Docker Desktop hand the freed space back to macOS shortly after.</p>
    <h2>Memory on your disk, explained</h2><p>When apps need more memory than your Mac has, macOS writes the overflow to swap files that rarely shrink on their own. BranchSpace shows how much, which apps use the most memory, and that a restart gives it back.</p>
    <h2>Free to see, Pro to clean</h2><p>The map, sizes, commands and locations are free. Cleaning in one click is part of BranchSpace Pro, $7.99 once (the early-adopter price).</p>
  </ContentPage>;
}
