import { generatedItems, protectedItems } from "../../content/product";
import GeneratedIllustration from "../media/GeneratedIllustration";

export default function SafetySection() {
  return (
    <section className="safety-section shell" id="safety">
      <div className="safety-copy"><span className="section-number">04 / Trust above everything</span><h2>Your project remains<br /><span>your project.</span></h2><p>BranchSpace has an immutable safety boundary. User rules can extend the generated-data allowlist, but never override protected paths.</p><a className="text-link" href="/safety/">Read the safety model <span>↗</span></a></div>
      <GeneratedIllustration
        className="safety-stage"
        src="/assets/branchspace-safety-boundary.webp"
        alt="A protected source and Git core inside an immutable boundary, with generated dependency and cache layers outside for review"
      >
        <figcaption className="safety-legend">
          <div><strong>Never touched</strong><span>{protectedItems.join(" · ")}</span></div>
          <div><strong>Reviewable</strong><span>{generatedItems.join(" · ")}</span></div>
        </figcaption>
      </GeneratedIllustration>
    </section>
  );
}
