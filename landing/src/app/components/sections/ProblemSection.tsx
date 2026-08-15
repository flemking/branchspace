import GeneratedIllustration from "../media/GeneratedIllustration";

export default function ProblemSection() {
  return (
    <section className="story-section problem-section shell">
      <div className="section-copy">
        <span className="section-number">01 / The invisible cost</span>
        <h2>One codebase.<br /><span>Many heavy worlds.</span></h2>
        <p>Worktrees make parallel development effortless. Each branch can quietly duplicate dependencies, build outputs, framework caches, and agent artifacts.</p>
        <p className="section-note">The source is precious. The repeated environment is rebuildable.</p>
      </div>
      <GeneratedIllustration
        className="duplication-stage"
        src="/assets/branchspace-duplicate-environments.webp"
        alt="One protected source connected to three worktree environments containing repeated dependency and cache layers"
      />
    </section>
  );
}
