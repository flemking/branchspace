import { site } from "../../content/site";
import AppButtonIcon from "../brand/AppButtonIcon";

export default function PricingSection() {
  return (
    <section className="pricing-section" id="pricing">
      <div className="shell">
        <div className="section-copy centered"><span className="section-number">06 / Choose your lifecycle</span><h2>Useful for free.<br /><span>Powerful forever.</span></h2><p>Start with the complete local analysis and safe cleanup workflow. Upgrade once when automation becomes valuable.</p></div>
        <div className="pricing-grid">
          <article className="price-card"><span className="price-label">Basic</span><h3>Free <small>forever</small></h3><p>Real project discovery, storage analysis, and Trash-backed cleanup.</p><ul><li>Git repository and worktree discovery</li><li>Honest storage calculations</li><li>Safe generated-data cleanup</li><li>History and restore instructions</li></ul><a className="button button-secondary" href={site.download}><AppButtonIcon />Download Basic <span>↗</span></a></article>
          <article className="price-card featured"><span className="price-label">Pro</span><h3>$29 <small>one time</small></h3><p>Advanced lifecycle management for developers with many parallel environments.</p><ul><li>Smart recommendations and bulk review</li><li>One-click Wake with visible logs</li><li>Scheduled scans and storage limits</li><li>Menu bar and active-process intelligence</li></ul><a className="button button-primary" href={site.download}><AppButtonIcon />Own Pro forever <span>↗</span></a><em>No subscription. No recurring fees.</em></article>
        </div>
      </div>
    </section>
  );
}
