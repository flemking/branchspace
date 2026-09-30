import { agentBranches, comparison, developerData, problemStats, protectedItems, realScan, trustQuestions } from "../../content/home";
import { faqItems } from "../../content/product";
import { checkoutURL, isProOnSale, productEditions, site } from "../../content/site";
import CountUp from "./CountUp";
import Reveal from "./Reveal";
import SpaceMap from "./SpaceMap";
import Tilt from "./Tilt";
import styles from "./home.module.css";

const Check = () => (
  <svg width="14" height="14" viewBox="0 0 16 16" fill="none" aria-hidden="true">
    <path d="M3 8.5l3.2 3L13 4.5" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" />
  </svg>
);

const Plus = () => (
  <svg className={styles.faqToggle} width="18" height="18" viewBox="0 0 18 18" fill="none" aria-hidden="true">
    <path d="M9 3v12M3 9h12" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" />
  </svg>
);

const Lock = () => (
  <svg width="12" height="12" viewBox="0 0 16 16" fill="none" aria-hidden="true">
    <rect x="3" y="7" width="10" height="7" rx="2" stroke="currentColor" strokeWidth="1.6" />
    <path d="M5.5 7V5.2a2.5 2.5 0 015 0V7" stroke="currentColor" strokeWidth="1.6" strokeLinecap="round" />
  </svg>
);

const AppIcon = () => (
  <img className={styles.buttonIcon} src="/assets/branchspace-icon.png" alt="" aria-hidden="true" width="1254" height="1254" />
);

export function Problem() {
  return (
    <section className={`${styles.section} ${styles.centered}`} id="problem" aria-labelledby="problem-title">
      <div className={styles.shell}>
        <Reveal>
          <span className={styles.eyebrow}>The problem</span>
          <h2 className={styles.sectionTitle} id="problem-title">Every agent gets a worktree. Every worktree gets node_modules.</h2>
          <p className={styles.sectionLead}>
            Parallel agents are wonderful until the “disk almost full” warning lands mid-build. These aren’t our numbers — they’re developers’.
          </p>
        </Reveal>
        <div className={styles.problemGrid}>
          {problemStats.map((stat, index) => (
            <Reveal key={stat.href} delay={index * 0.08}>
              <Tilt className={styles.statCard} max={4}>
                <div className={styles.statValue}>
                  <CountUp value={stat.value} />
                  <span className={styles.statUnit}>{stat.unit}</span>
                </div>
                <p className={styles.statLabel}>{stat.label}</p>
                <p className={styles.statDetail}>{stat.detail}</p>
                <span className={styles.statSource}>Source: <a href={stat.href} rel="noopener noreferrer" target="_blank">{stat.source}</a></span>
              </Tilt>
            </Reveal>
          ))}
        </div>
      </div>
    </section>
  );
}

export function Trust() {
  return (
    <section className={styles.section} id="safety" aria-labelledby="trust-title">
      <div className={styles.shell}>
        <Reveal>
          <span className={styles.eyebrow}>Safety</span>
          <h2 className={styles.sectionTitle} id="trust-title">Your work is never the thing that moves.</h2>
          <p className={styles.sectionLead}>
            Agent cleanup scripts delete folders. BranchSpace hibernates them: only data you can rebuild, only after you’ve seen it, and always to the Trash first.
          </p>
        </Reveal>
        <div className={styles.trustLayout}>
          <div>
            <ol className={styles.questions} aria-label="Every cleanup answers four questions">
              {trustQuestions.map(([title, body], index) => (
                <Reveal as="li" className={styles.question} key={title} delay={index * 0.08}>
                  <h3 className={styles.questionTitle}><span className={styles.questionIndex}>{index + 1}</span>{title}</h3>
                  <p className={styles.questionBody}>{body}</p>
                </Reveal>
              ))}
            </ol>
            <ul className={styles.chips} aria-label="Always protected">
              {protectedItems.map((item) => <li className={styles.chip} key={item}><Check />{item}</li>)}
            </ul>
          </div>
          <Reveal delay={0.1}>
            <img
              className={styles.shot}
              src="/app/03-worktrees-inspector.webp"
              alt="The Worktrees table with the inspector open, showing a worktree's storage, why it is safe to clean, and its restore command"
              width="2000"
              height="1350"
              loading="lazy"
              decoding="async"
            />
          </Reveal>
        </div>
      </div>
    </section>
  );
}

export function Agents() {
  const rows = [agentBranches.slice(0, 5), agentBranches.slice(5)];
  return (
    <section className={`${styles.section} ${styles.centered}`} id="agents" aria-labelledby="agents-title">
      <div className={styles.shell}>
        <Reveal>
          <span className={styles.eyebrow}>Built for agents</span>
          <h2 className={styles.sectionTitle} id="agents-title">Claude, Cursor and Codex branches, first-class.</h2>
          <p className={styles.sectionLead}>
            BranchSpace reads Git’s own worktree list, so every checkout your agents create shows up by branch, with how long it’s been idle and what it holds.
          </p>
        </Reveal>
      </div>
      <div className={styles.marquee} aria-label="Example agent branches">
        {rows.map((row, rowIndex) => (
          <div className={styles.marqueeRow} key={rowIndex}>
            <ul className={styles.marqueeTrack}>
              {[...row, ...row].map((branch, index) => (
                <li className={styles.branch} key={`${branch}-${index}`} aria-hidden={index >= row.length ? true : undefined}>
                  {branch}
                  {index % 3 === 0
                    ? <span className={`${styles.branchState} ${styles.branchActive}`}>Active</span>
                    : <span className={styles.branchState}>Dormant</span>}
                </li>
              ))}
            </ul>
          </div>
        ))}
      </div>
    </section>
  );
}

export function RealNumbers() {
  return (
    <section className={`${styles.section} ${styles.centered}`} id="real-numbers" aria-labelledby="numbers-title">
      <div className={styles.shell}>
        <Reveal>
          <span className={styles.eyebrow}>Real numbers</span>
          <h2 className={styles.sectionTitle} id="numbers-title">On our own Mac, 37% was rebuildable.</h2>
          <p className={styles.sectionLead}>
            We pointed BranchSpace at a real home folder with a nearly full disk. This is what one read-only scan found.
          </p>
        </Reveal>
        <div className={styles.realGrid}>
          {realScan.stats.map((stat, index) => (
            <Reveal key={stat.label} delay={index * 0.06}>
              <Tilt className={styles.realCard}>
                <div className={styles.statValue}>
                  <CountUp value={stat.value} />
                  {stat.unit && <span className={styles.statUnit}>{stat.unit}</span>}
                </div>
                <p className={styles.statLabel}>{stat.label}</p>
                <p className={styles.realNote}>{stat.note}</p>
              </Tilt>
            </Reveal>
          ))}
        </div>
        <p className={styles.caption}>{realScan.caption}</p>
      </div>
    </section>
  );
}

export function DeveloperData() {
  return (
    <section className={styles.section} id="developer-data" aria-labelledby="devdata-title">
      <div className={styles.shell}>
        <div className={styles.devIntro}>
          <Reveal>
            <span className={styles.eyebrow}>Beyond your projects · New in 0.11</span>
            <h2 className={styles.sectionTitle} id="devdata-title">Caches, models, Docker. The rest of your disk, explained.</h2>
            <p className={styles.sectionLead}>
              Package caches, Xcode data, AI models, agent logs and Docker images pile up outside every project. BranchSpace
              measures what each could honestly give back, then cleans it with the tool’s own command, keeping what’s in use.
            </p>
          </Reveal>
          <Reveal className={styles.proof} delay={0.1}>
            <p className={styles.proofFigures} aria-label={`${developerData.freeBefore} GB free before, ${developerData.freeAfter} GB free after`}>
              <span className={styles.proofBefore} aria-hidden="true">{developerData.freeBefore}<span className={styles.statUnit}>GB</span></span>
              <svg className={styles.proofArrow} width="40" height="16" viewBox="0 0 40 16" fill="none" aria-hidden="true">
                <path d="M1 8h36m0 0l-6-6m6 6l-6 6" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" />
              </svg>
              <span className={styles.proofAfter} aria-hidden="true"><CountUp value={developerData.freeAfter} /><span className={styles.statUnit}>GB free</span></span>
            </p>
            <p className={styles.proofNote}>{developerData.proof}</p>
          </Reveal>
        </div>

        <div className={styles.devGrid}>
          <Reveal>
            <SpaceMap />
          </Reveal>
          <Reveal delay={0.08}>
            <section className={styles.dockerPanel} aria-labelledby="docker-title">
              <div className={styles.dockerHead}>
                <h3 className={styles.panelLabel} id="docker-title">Docker</h3>
                <span className={styles.dockerSource}>Figures from Docker itself</span>
              </div>
              <ul className={styles.dockerRows}>
                {developerData.docker.map((row) => (
                  <li className={styles.dockerRow} key={row.label}>
                    <span className={styles.dockerName}>{row.label}<small>{row.detail}</small></span>
                    {row.removable
                      ? <span className={styles.dockerValue}>{row.value}</span>
                      : <span className={styles.dockerKept}><Lock />{row.value}</span>}
                  </li>
                ))}
              </ul>
              <code className={styles.dockerCommand}>docker builder prune -f</code>
              <p className={styles.dockerNote}>Only images no container uses and unused build cache. Containers and volumes hold your data, so they’re never touched, and Docker is never forced.</p>
            </section>
          </Reveal>
        </div>

        <ul className={styles.chips} aria-label="How Developer Data is cleaned">
          {developerData.principles.map((item) => <li className={styles.chip} key={item}><Check />{item}</li>)}
        </ul>
        <p className={styles.caption}>{developerData.caption}</p>
        <p className={styles.devMore}><a className={styles.textLink} href="/features/developer-data-and-docker/">How Developer Data and Docker cleaning work →</a></p>
      </div>
    </section>
  );
}

export function Comparison() {
  const [first, ...others] = comparison.columns;
  return (
    <section className={`${styles.section} ${styles.centered}`} id="compare" aria-labelledby="compare-title">
      <div className={styles.shell}>
        <Reveal>
          <span className={styles.eyebrow}>Why not just…</span>
          <h2 className={styles.sectionTitle} id="compare-title">Delete the folder? Let the agent clean up?</h2>
          <p className={styles.sectionLead}>
            Good tools, different jobs. BranchSpace is the one that knows what a worktree is and keeps a way back.
          </p>
        </Reveal>
        <Reveal delay={0.08}>
          <div className={styles.tableWrap}>
            <table className={styles.table}>
              <thead>
                <tr>
                  <th scope="col"><span className="sr-only">Capability</span></th>
                  <th scope="col">{first}</th>
                  {others.map((column) => <th scope="col" key={column}>{column}</th>)}
                </tr>
              </thead>
              <tbody>
                {comparison.rows.map(([label, ...values]) => (
                  <tr key={label}>
                    <th scope="row" style={{ fontWeight: 500 }}>{label}</th>
                    {values.map((value, index) => (
                      <td key={index} className={value ? styles.yes : styles.no}>
                        {value ? <Check /> : "—"}
                        <span className="sr-only">{value ? "Yes" : "No"}</span>
                      </td>
                    ))}
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </Reveal>
      </div>
    </section>
  );
}

export function Pricing() {
  const basic = [
    "Scan a project folder as often as you like",
    "Every repository and worktree, measured honestly",
    "Pick worktrees and clean them — no size limit",
    "Trash first, Put Back with ⌘Z, receipts",
    "Reinstall commands for every cleanup",
    "Map every cache, model and Docker image",
    "Low-disk warnings before the disk fills, with how long it will last",
    "Rust, Python, Swift and Gradle build folders found too, even inside sub-projects",
  ];
  const pro = [
    "One-click Clean Up of every dormant worktree",
    "Clean caches and Docker with each tool’s own command",
    "Unlimited folders, scanned together",
    "One-click Wake: reinstall with visible logs",
    "Merged-branch and agent-workspace detection",
    "“Free space now”: one click frees the safe caches, unused Docker images and the Trash",
    "Safe cache prunes that run by themselves when the disk is almost full",
    "Menu bar extra with free space and the recoverable total",
    "Every 1.x update, including the ones still coming",
  ];
  return (
    <section className={`${styles.section} ${styles.centered}`} id="pricing" aria-labelledby="pricing-title">
      <div className={styles.shell}>
        <Reveal>
          <span className={styles.eyebrow}>Pricing</span>
          <h2 className={styles.sectionTitle} id="pricing-title">Free forever. Pro once, if you want it.</h2>
          {!isProOnSale && <p className={styles.sectionLead}>Early access: every feature is free until Pro launches.</p>}
        </Reveal>
        <div className={styles.pricing}>
          <Reveal>
            <article className={styles.priceCard}>
              <span className={styles.priceName}>Basic</span>
              <p className={styles.price}>Free<small>forever</small></p>
              <p className={styles.priceSummary}>Everything you need to find the space and take it back safely.</p>
              <ul className={styles.features}>{basic.map((item) => <li key={item}><Check />{item}</li>)}</ul>
              <a className={`${styles.button} ${styles.buttonPrimary}`} href={site.download}><AppIcon />Download for macOS</a>
            </article>
          </Reveal>
          <Reveal delay={0.08}>
            <article className={`${styles.priceCard} ${styles.priceCardFeatured}`}>
              <span className={styles.priceName}>Pro {isProOnSale ? <span className={styles.soon}>Early-adopter price</span> : <span className={styles.soon}>Coming soon</span>}</span>
              <p className={styles.price}>$7.99<small>once</small></p>
              <p className={styles.priceSummary}>{productEditions.pro.summary}</p>
              <ul className={styles.features}>{pro.map((item) => <li key={item}><Check />{item}</li>)}</ul>
              {isProOnSale
                ? <a className={`${styles.button} ${styles.buttonPrimary}`} href={checkoutURL}>Buy Pro — $7.99</a>
                : <a className={`${styles.button} ${styles.buttonSecondary}`} href="/pricing/">What's in Pro</a>}
            </article>
          </Reveal>
        </div>
        {isProOnSale && <p className={styles.priceFootnote}>$7.99 is the early-adopter price. It may go up later, and everyone who buys now keeps every 1.x update.</p>}
        <p className={styles.priceFootnote}>No subscription. No account. Nothing leaves your Mac.</p>
      </div>
    </section>
  );
}

export function Faq() {
  return (
    <section className={`${styles.section} ${styles.centered}`} id="faq" aria-labelledby="faq-title">
      <div className={styles.shell}>
        <Reveal>
          <span className={styles.eyebrow}>Questions</span>
          <h2 className={styles.sectionTitle} id="faq-title">Asked before you download.</h2>
        </Reveal>
        <div className={styles.faq}>
          {faqItems.map(([question, answer]) => (
            <details className={styles.faqItem} key={question}>
              <summary>{question}<Plus /></summary>
              <p>{answer}</p>
            </details>
          ))}
        </div>
      </div>
    </section>
  );
}

export function FinalCta() {
  return (
    <section className={`${styles.section} ${styles.final}`} aria-labelledby="final-title">
      <div className={`${styles.shell} ${styles.centered}`}>
        <Reveal>
          <h2 className={styles.sectionTitle} id="final-title">Get your space back.</h2>
          <p className={styles.sectionLead}>Scan locally. Review everything. Put it back anytime.</p>
          <div className={styles.buttons} style={{ marginTop: 34 }}>
            <a className={`${styles.button} ${styles.buttonPrimary}`} href={site.download}><AppIcon />Download for macOS</a>
            <a className={`${styles.button} ${styles.buttonSecondary}`} href="#how-it-works">See how it works</a>
          </div>
          <p className={styles.caption}>{site.platform} · Free forever · No account</p>
        </Reveal>
        <Reveal delay={0.1}>
          <img
            className={styles.finalShot}
            src="/app/00-onboarding.webp"
            alt="BranchSpace's welcome screen asking which folders to scan"
            width="2000"
            height="1350"
            loading="lazy"
            decoding="async"
          />
        </Reveal>
      </div>
    </section>
  );
}

export function Footer() {
  return (
    <footer className={styles.footer}>
      <div className={`${styles.shell} ${styles.footerInner}`}>
        <span>© {new Date().getFullYear()} Webxify. BranchSpace runs entirely on your Mac.</span>
        <nav className={styles.footerNav} aria-label="Footer navigation">
          <a href="/safety/">Safety</a>
          <a href="/privacy/">Privacy</a>
          <a href="/guides/">Guides</a>
          <a href="/pricing/">Pricing</a>
          <a href={site.feedback}>Feedback</a>
        </nav>
        <p className={styles.footerCredit}>
          Built with <span className={styles.heart} aria-label="love" role="img">♥</span> by <a href={site.maker.url}>{site.maker.name}</a>
        </p>
      </div>
    </footer>
  );
}
