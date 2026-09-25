import type { ReactNode } from "react";
import SiteHeader from "../navigation/SiteHeader";
import JsonLd from "../seo/JsonLd";
import { breadcrumbSchema } from "../../lib/structured-data";
import { site } from "../../content/site";
import BrandMark from "../brand/BrandMark";

export default function ContentPage({
  title,
  summary,
  path,
  section,
  children,
  related,
}: {
  title: string;
  summary: string;
  path: string;
  section: string;
  children: ReactNode;
  related: readonly { href: string; label: string }[];
}) {
  return (
    <main className="content-site">
      <JsonLd data={breadcrumbSchema([{ name: "BranchSpace", path: "/" }, { name: title, path }])} />
      <SiteHeader />
      <article className="content-article shell">
        <nav className="breadcrumbs" aria-label="Breadcrumb"><a href="/">BranchSpace</a><span>/</span><span>{section}</span></nav>
        <header className="content-hero"><span className="section-number">{section}</span><h1>{title}</h1><p>{summary}</p></header>
        <div className="answer-summary"><strong>In short</strong><p>{summary}</p></div>
        <div className="article-body">{children}</div>
        <aside className="related-links"><span className="section-number">Continue exploring</span><div>{related.map((item) => <a href={item.href} key={item.href}>{item.label}<span>↗</span></a>)}</div></aside>
      </article>
      <footer className="content-footer shell"><a className="brand" href="/"><BrandMark /><span>BranchSpace</span></a><p>Built with <span className="heart" aria-label="love" role="img">♥</span> by <a href={site.maker.url}>{site.maker.name}</a> · <a href={site.feedback}>Feedback</a></p><a href={site.download}>Download ↗</a></footer>
    </main>
  );
}
