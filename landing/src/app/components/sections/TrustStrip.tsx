import { trustPoints } from "../../content/product";

export default function TrustStrip() {
  return (
    <section className="trust-strip shell" aria-label="BranchSpace principles">
      {trustPoints.map(([title, copy], index) => (
        <div key={title}><span className="trust-index">0{index + 1}</span><p><strong>{title}</strong><small>{copy}</small></p></div>
      ))}
    </section>
  );
}
