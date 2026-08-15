import { notFound } from "next/navigation";
import type { Metadata } from "next";
import ContentPage from "../../components/content/ContentPage";
import JsonLd from "../../components/seo/JsonLd";
import { guideBySlug, guides } from "../../content/guides";
import { canonicalUrl, site } from "../../content/site";
import { pageMetadata } from "../../lib/metadata";

export function generateStaticParams() { return guides.map((guide) => ({ slug: guide.slug })); }

export async function generateMetadata({ params }: { params: Promise<{ slug: string }> }): Promise<Metadata> {
  const guide = guideBySlug((await params).slug);
  if (!guide) return {};
  return pageMetadata(guide.title, guide.description, `/guides/${guide.slug}/`);
}

export default async function GuidePage({ params }: { params: Promise<{ slug: string }> }) {
  const guide = guideBySlug((await params).slug);
  if (!guide) notFound();
  const schema = { "@context":"https://schema.org", "@type":"TechArticle", headline:guide.title, description:guide.description, dateModified:guide.updated, datePublished:guide.updated, author:{"@type":"Organization",name:"Webxify",url:site.origin}, publisher:{"@type":"Organization",name:"Webxify",url:site.origin}, mainEntityOfPage:canonicalUrl(`/guides/${guide.slug}/`) };
  return <><JsonLd data={schema}/><ContentPage title={guide.title} summary={guide.answer} path={`/guides/${guide.slug}/`} section="Developer guide" related={guide.related}>
    <p className="article-meta">Published by Webxify · Updated {guide.updated}</p>
    {guide.sections.map((section) => <section key={section.heading}><h2>{section.heading}</h2>{section.paragraphs.map((paragraph) => <p key={paragraph}>{paragraph}</p>)}</section>)}
  </ContentPage></>;
}
