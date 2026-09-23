import { canonicalUrl, productEditions, site } from "../content/site";
import { faqItems } from "../content/product";

export const organizationSchema = {
  "@context": "https://schema.org",
  "@type": "Organization",
  name: site.name,
  url: site.origin,
  sameAs: [site.github],
};

export const websiteSchema = {
  "@context": "https://schema.org",
  "@type": "WebSite",
  name: site.name,
  url: site.origin,
  description: site.description,
};

export const softwareSchema = {
  "@context": "https://schema.org",
  "@type": "SoftwareApplication",
  name: site.name,
  applicationCategory: "DeveloperApplication",
  operatingSystem: "macOS 26+",
  description: site.description,
  url: site.origin,
  downloadUrl: site.download,
  offers: [
    {
      "@type": "Offer",
      name: productEditions.basic.name,
      price: productEditions.basic.price,
      priceCurrency: productEditions.basic.currency,
    },
    {
      "@type": "Offer",
      name: productEditions.pro.name,
      price: productEditions.pro.price,
      priceCurrency: productEditions.pro.currency,
      description: productEditions.pro.summary,
    },
  ],
};

export const faqSchema = {
  "@context": "https://schema.org",
  "@type": "FAQPage",
  mainEntity: faqItems.map(([question, answer]) => ({
    "@type": "Question",
    name: question,
    acceptedAnswer: { "@type": "Answer", text: answer },
  })),
};

export function breadcrumbSchema(items: readonly { name: string; path: string }[]) {
  return {
    "@context": "https://schema.org",
    "@type": "BreadcrumbList",
    itemListElement: items.map((item, index) => ({
      "@type": "ListItem",
      position: index + 1,
      name: item.name,
      item: canonicalUrl(item.path),
    })),
  };
}
