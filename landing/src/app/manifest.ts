import type { MetadataRoute } from "next";

export const dynamic = "force-static";

export default function manifest(): MetadataRoute.Manifest {
  return {
    name: "BranchSpace",
    short_name: "BranchSpace",
    description: "Local-first storage lifecycle management for Git worktrees and developer projects on macOS.",
    start_url: "/",
    display: "standalone",
    background_color: "#f8f9ff",
    theme_color: "#f8f9ff",
    icons: [{ src: "/assets/branchspace-icon.png", sizes: "1254x1254", type: "image/png", purpose: "any" }],
  };
}
