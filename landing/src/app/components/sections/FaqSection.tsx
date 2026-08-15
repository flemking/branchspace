import { faqItems } from "../../content/product";

export default function FaqSection() {
  return (
    <section className="faq-section shell" id="faq">
      <div className="section-copy"><span className="section-number">08 / Clear answers</span><h2>Questions worth<br /><span>asking first.</span></h2></div>
      <div className="faq-list">{faqItems.map(([question, answer], index) => <details key={question} open={index === 0}><summary>{question}<span aria-hidden="true" /></summary><div className="faq-answer"><p>{answer}</p></div></details>)}</div>
    </section>
  );
}
