import { readFile } from "node:fs/promises";
import { join } from "node:path";
import { ImageResponse } from "next/og";

export const alt = "BranchSpace — Your agents clone. Your disk pays. The free, open source Mac cleaner for developers.";
export const size = { width: 1200, height: 630 };
export const contentType = "image/png";
export const dynamic = "force-static";

// The link card mirrors the homepage: dark, the headline, and the real app window.
export default async function OpenGraphImage() {
  const [overview, icon] = await Promise.all([
    readFile(join(process.cwd(), "src/app/og/overview.png")),
    readFile(join(process.cwd(), "public/assets/branchspace-icon.png")),
  ]);
  const overviewSrc = `data:image/png;base64,${overview.toString("base64")}`;
  const iconSrc = `data:image/png;base64,${icon.toString("base64")}`;

  return new ImageResponse(
    <div style={{ width: "100%", height: "100%", display: "flex", position: "relative", overflow: "hidden", background: "radial-gradient(ellipse 60% 70% at 78% 60%, rgba(110,91,234,.38), transparent 70%), #212121", color: "#f5f5f7", fontFamily: "Arial, sans-serif" }}>
      <div style={{ display: "flex", flexDirection: "column", justifyContent: "space-between", padding: "64px 0 64px 72px", width: 560 }}>
        <div style={{ display: "flex", alignItems: "center", gap: 16, fontSize: 30, fontWeight: 700 }}>
          <img src={iconSrc} width={52} height={52} style={{ borderRadius: 12 }} alt="" />
          BranchSpace
        </div>
        <div style={{ display: "flex", flexDirection: "column" }}>
          <div style={{ display: "flex", flexDirection: "column", fontSize: 70, lineHeight: 1.02, letterSpacing: "-3px", fontWeight: 700 }}>
            <span>Your agents clone.</span>
            <span style={{ color: "#9c8cff" }}>Your disk pays.</span>
          </div>
          <div style={{ marginTop: 26, fontSize: 25, lineHeight: 1.4, color: "rgba(235,235,245,.66)" }}>
            The free, open source Mac cleaner for developers: caches, Docker, old builds and idle worktrees.
          </div>
        </div>
        <div style={{ display: "flex", fontSize: 21, color: "rgba(235,235,245,.5)" }}>Free and open source · macOS 26</div>
      </div>
      <img src={overviewSrc} width={900} height={607} style={{ position: "absolute", left: 620, top: 90, borderRadius: 18 }} alt="" />
    </div>,
    size,
  );
}
