export interface Env {
  BRANCHSPACE_DOWNLOAD_CHANNEL: string;
}

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    const url = new URL(request.url);
    if (request.method === "GET" && url.pathname === "/api/release") {
      return Response.json({
        channel: env.BRANCHSPACE_DOWNLOAD_CHANNEL || "stable",
        platform: "macos",
        minimumSystemVersion: "26.0",
        download: "https://github.com/flemking/branchspace/releases/latest/download/BranchSpace.dmg",
      }, {
        headers: {
          "cache-control": "public, max-age=300, s-maxage=300",
          vary: "accept",
        },
      });
    }
    return new Response("Not found", { status: 404 });
  },
};
