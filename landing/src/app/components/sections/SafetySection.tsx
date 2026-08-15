"use client";

import * as m from "motion/react-m";
import { generatedItems, protectedItems } from "../../content/product";

export default function SafetySection() {
  return (
    <section className="safety-section shell" id="safety">
      <div className="safety-copy"><span className="section-number">04 / Trust above everything</span><h2>Your project remains<br /><span>your project.</span></h2><p>BranchSpace has an immutable safety boundary. User rules can extend the generated-data allowlist, but never override protected paths.</p><a className="text-link" href="/safety/">Read the safety model <span>↗</span></a></div>
      <div className="safety-stage">
        <div className="protected-core"><span className="lock-icon">◇</span><small>Always protected</small><strong>Source + Git</strong></div>
        <div className="protected-list">
          {protectedItems.map((item) => <div key={item}><span>✓</span>{item}</div>)}
        </div>
        <div className="generated-list">
          <small>Reviewable generated data</small>
          {generatedItems.map((item, index) => <m.div key={item} whileHover={{ x: 8, opacity: 0.82 }} transition={{ type: "spring", stiffness: 220, damping: 18 }}><span>↗</span>{item}<em>rebuildable</em></m.div>)}
        </div>
      </div>
    </section>
  );
}
