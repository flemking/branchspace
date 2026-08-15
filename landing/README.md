# BranchSpace landing

The public BranchSpace website is a statically exported Next.js application. It explains the local-first worktree lifecycle, publishes the product safety model, and provides focused developer storage guides.

## Local development

```bash
npm install
npm run dev
```

Open `http://localhost:3000`.

## Verification

```bash
npm test
npm run typecheck
npm run build
npm run worker:typecheck
npm run worker:test
```

The production export is written to `out/`. Motion respects `prefers-reduced-motion`, essential content remains server rendered, and a `<noscript>` fallback exposes the final visual state when JavaScript is unavailable.

## Discoverability

The site publishes canonical metadata, Open Graph and Twitter images, JSON-LD, `robots.txt`, `sitemap.xml`, `manifest.webmanifest`, and `llms.txt`. Public product facts live in `src/app/content/` so visible copy and machine-readable claims stay aligned.
