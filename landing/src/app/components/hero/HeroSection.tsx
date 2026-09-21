import { site } from "../../content/site";
import AppButtonIcon from "../brand/AppButtonIcon";
import MagneticLink from "../motion/MagneticLink";
import HeroLifecycleDemo from "./HeroLifecycleDemo";

export default function HeroSection() {
  return (
    <section className="hero shell" id="top">
      <div className="hero-copy">
        <h1>Hibernate inactive worktrees.<span>Recover the space they actually occupy.</span></h1>
        <p className="hero-lede">
          BranchSpace understands Git worktrees, dependencies, and generated data—so you can reclaim storage without touching source code.
        </p>
        <div className="hero-actions" id="download">
          <MagneticLink className="button button-primary" href={site.download}>
            <AppButtonIcon />Download for macOS <span aria-hidden="true">↗</span>
          </MagneticLink>
          <MagneticLink className="button button-secondary" href={site.github}>
            View on GitHub <span aria-hidden="true">↗</span>
          </MagneticLink>
        </div>
        <p className="hero-proof">Free and open source · Pro is $29 once · Fully local</p>
      </div>
      <HeroLifecycleDemo />
    </section>
  );
}
