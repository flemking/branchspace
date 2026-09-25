// Counts app downloads. Only /download/* reaches this Worker (assets.run_worker_first); every other request is
// served straight from the static assets. Each DMG request is logged as one line in Workers Logs — the file and the
// visitor's country, nothing that identifies a person: "download" for the site's button, "update" for Sparkle's
// versioned files. See them in Cloudflare → Workers & Pages → branchspace → Logs.
export default {
  async fetch(request, env) {
    const response = await env.ASSETS.fetch(request);
    const url = new URL(request.url);
    if (request.method === "GET" && response.ok && url.pathname.endsWith(".dmg")) {
      const file = url.pathname.split("/").pop();
      console.log(JSON.stringify({
        event: file === "BranchSpace.dmg" ? "download" : "update",
        file,
        country: request.cf?.country ?? null,
        partial: response.status === 206,
      }));
    }
    return response;
  },
};
