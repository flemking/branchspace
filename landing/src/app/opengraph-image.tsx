import { ImageResponse } from "next/og";

export const alt = "BranchSpace — Hibernate inactive worktrees and recover the space they actually occupy";
export const size = { width: 1200, height: 630 };
export const contentType = "image/png";
export const dynamic = "force-static";

export default function OpenGraphImage() {
  return new ImageResponse(
    <div style={{ width:"100%", height:"100%", display:"flex", flexDirection:"column", justifyContent:"space-between", padding:"68px 76px", background:"radial-gradient(circle at 82% 20%, rgba(72,198,190,.22), transparent 32%), radial-gradient(circle at 18% 80%, rgba(128,103,244,.24), transparent 38%), #f8f9ff", color:"#151525", fontFamily:"Arial, sans-serif" }}>
      <div style={{ display:"flex", alignItems:"center", gap:18, fontSize:28, fontWeight:700 }}><div style={{ width:52, height:52, display:"flex", borderRadius:16, background:"linear-gradient(135deg,#8067f4,#5d8ef5,#49c6be)", boxShadow:"0 16px 36px rgba(89,83,196,.22)" }} />BranchSpace</div>
      <div style={{ display:"flex", flexDirection:"column", maxWidth:980 }}><div style={{ display:"flex", flexDirection:"column", fontSize:78, lineHeight:.94, letterSpacing:"-4px", fontWeight:700 }}><span>Hibernate inactive worktrees.</span><span>Recover the space they actually occupy.</span></div><div style={{ marginTop:30, fontSize:25, color:"#696a7f" }}>Local-first developer storage lifecycle management for macOS.</div></div>
    </div>, size,
  );
}
