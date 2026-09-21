import SiteHeader from "./components/navigation/SiteHeader";
import HeroSection from "./components/hero/HeroSection";
import TrustStrip from "./components/sections/TrustStrip";
import ProblemSection from "./components/sections/ProblemSection";
import CleanerComparison from "./components/sections/CleanerComparison";
import LifecycleSection from "./components/sections/LifecycleSection";
import SafetySection from "./components/sections/SafetySection";
import PricingSection from "./components/sections/PricingSection";
import FaqSection from "./components/sections/FaqSection";
import ProductDemo from "./components/product/ProductDemo";
import SectionReveal from "./components/motion/SectionReveal";
import JsonLd from "./components/seo/JsonLd";
import GeneratedIllustration from "./components/media/GeneratedIllustration";
import { faqSchema, organizationSchema, softwareSchema, websiteSchema } from "./lib/structured-data";
import { site } from "./content/site";
import BrandMark from "./components/brand/BrandMark";
import AppButtonIcon from "./components/brand/AppButtonIcon";

export default function Home() {
  return (
    <main>
      <JsonLd data={organizationSchema} />
      <JsonLd data={websiteSchema} />
      <JsonLd data={softwareSchema} />
      <JsonLd data={faqSchema} />
      <div className="page-aurora aurora-one" aria-hidden="true" />
      <div className="page-aurora aurora-two" aria-hidden="true" />
      <SiteHeader />
      <HeroSection />
      <TrustStrip />
      <ProblemSection />
      <CleanerComparison />
      <LifecycleSection />
      <SafetySection />

      <section className="product-section shell" id="product">
        <SectionReveal className="product-copy">
          <span className="section-number">05 / The whole environment</span>
          <h2>Storage intelligence<br /><span>you can inspect.</span></h2>
          <p>Repositories stay grouped. Safety states stay visible. Every reclaimable byte has a reason you can review before anything changes.</p>
          <a className="text-link" href="/features/developer-storage-analysis/">Explore storage analysis <span>↗</span></a>
        </SectionReveal>
        <SectionReveal className="product-demo-wrap" delay={0.08}><ProductDemo /></SectionReveal>
      </section>

      <PricingSection />

      <section className="open-source-section shell" id="open-source">
        <GeneratedIllustration
          className="open-source-visual"
          src="/assets/branchspace-open-source-engine.webp"
          alt="An inspectable local engine with four transparent modules connected to an open central core"
        >
          <figcaption className="open-source-license"><span>Shared engines</span><strong>Apache 2.0</strong></figcaption>
        </GeneratedIllustration>
        <SectionReveal className="section-copy" delay={0.08}>
          <span className="section-number">07 / Open source, local by design</span>
          <h2>Trust is part of<br /><span>the architecture.</span></h2>
          <p>BranchSpace Basic and the shared engines are open source. Inspect how projects are discovered, storage is measured, and protected paths remain protected.</p>
          <div className="inline-actions"><a className="button button-secondary" href={site.github}>Read the source <span>↗</span></a><a className="text-link" href="/open-source/">How the editions work <span>→</span></a></div>
        </SectionReveal>
      </section>

      <FaqSection />

      <section className="final-cta shell">
        <img className="final-cta-art" src="/assets/branchspace-sleep-wake.webp" alt="" aria-hidden="true" width="1774" height="887" loading="lazy" decoding="async" />
        <div className="final-cta-content">
          <span className="section-number">Your projects can sleep without disappearing.</span>
          <h2><span className="final-first-line">Make room for</span><span>what&apos;s next.</span></h2>
          <p>Scan locally. Review everything. Reclaim developer storage with a way back.</p>
          <div className="hero-actions"><a className="button button-primary" href={site.download}><AppButtonIcon />Download for macOS <span>↗</span></a><a className="button button-secondary" href={site.github}>View on GitHub <span>↗</span></a></div>
        </div>
      </section>

      <footer className="site-footer shell">
        <a className="brand" href="#top"><BrandMark /><span>BranchSpace</span></a>
        <span>Developer storage, with a way back.</span>
        <nav aria-label="Footer navigation"><a href="/safety/">Safety</a><a href="/privacy/">Privacy</a><a href="/guides/">Guides</a><a href={site.github}>GitHub</a><a href="#top">Top ↑</a></nav>
      </footer>
    </main>
  );
}
