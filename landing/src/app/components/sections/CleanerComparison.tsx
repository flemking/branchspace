const comparisons = [
  ["Generic cleaners", "BranchSpace"],
  ["Sees folders", "Understands repositories and worktrees"],
  ["Reports logical size", "Separates logical, allocated, and reclaimable space"],
  ["Deletes broadly", "Plans only approved generated paths"],
  ["Leaves you guessing", "Records exactly how to wake the project"],
] as const;

export default function CleanerComparison() {
  return (
    <section className="comparison-band">
      <div className="shell comparison-inner">
        <div className="section-copy compact"><span className="section-number">02 / Context changes everything</span><h2>Normal cleaners see files.<br /><span>BranchSpace sees development state.</span></h2></div>
        <div className="comparison-table">
          {comparisons.map(([generic, branchspace], index) => (
            <div className={index === 0 ? "comparison-head" : ""} key={generic}><span>{generic}</span><strong>{branchspace}</strong></div>
          ))}
        </div>
      </div>
    </section>
  );
}
