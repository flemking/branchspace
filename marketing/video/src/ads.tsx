import React from "react";
import { AbsoluteFill, Img, interpolate, Sequence, staticFile, useCurrentFrame } from "remotion";
import { claims, freeNowGB, gb, hiddenTotalGB } from "./claims";
import {
  Body, Button, Caption, color, Counter, DiskBar, EndCard, ItemRow, mono, Panel, Screenshot, Stage, Terminal, useIn, useLayout, WindowBar,
} from "./components";

const clamp = { extrapolateLeft: "clamp", extrapolateRight: "clamp" } as const;
const usedBefore = (claims.diskGB - claims.freeGB) / claims.diskGB;

/** Panel width for the format: most of a phone screen, a comfortable column on a wide one. */
const usePanelWidth = (wide = 1180) => {
  const { width, u, portrait } = useLayout();
  return portrait ? width * 0.86 : Math.min(width * 0.8, wide * u);
};

// MARK: - 1 · Zero bytes (30 s)

export const Ad1ZeroBytes: React.FC = () => (
  <Stage>
    <Sequence durationInFrames={80}><ZeroDisk /></Sequence>
    <Sequence from={80} durationInFrames={110}><BuildFails /></Sequence>
    <Sequence from={190} durationInFrames={150}><Warning /></Sequence>
    <Sequence from={340} durationInFrames={290}><FreeSpaceNow /></Sequence>
    <Sequence from={630} durationInFrames={180}><DiskBack /></Sequence>
    <EndCard from={810} />
  </Stage>
);

const ZeroDisk: React.FC = () => {
  const frame = useCurrentFrame();
  const { u } = useLayout();
  const width = usePanelWidth(1000);
  const used = interpolate(frame, [8, 58], [usedBefore, 1], clamp);
  const free = interpolate(frame, [8, 58], [claims.freeGB, 0], clamp);
  return (
    <>
      <Caption text="My Mac hit 0 bytes mid-session." from={0} to={70} />
      <Body>
        <div style={{ fontSize: 150 * u, fontWeight: 800, color: free === 0 ? color.danger : color.text, fontVariantNumeric: "tabular-nums", marginBottom: 40 * u }}>
          {free === 0 ? "0 bytes" : `${free.toFixed(1)} GB`}
        </div>
        <DiskBar used={used} width={width} label={`free of ${claims.diskGB} GB`} />
      </Body>
    </>
  );
};

const BuildFails: React.FC = () => (
  <>
    <Caption text="The build failed. I had to restart." from={0} to={100} />
    <Body>
      <Terminal
        width={usePanelWidth(1100)}
        shakeAt={52}
        lines={[
          { text: "$ npm run build", at: 4 },
          { text: "> next build", at: 18 },
          { text: "Creating an optimized production build…", at: 28 },
          { text: "Error: ENOSPC: no space left on device, write", at: 48, error: true },
        ]}
      />
    </Body>
  </>
);

const Warning: React.FC = () => {
  const { u } = useLayout();
  const enter = useIn(12, 16);
  return (
    <>
      <Caption text="Now BranchSpace warns me before it fills." from={0} to={140} />
      <Body>
        <div style={{ transform: `translateY(${(1 - enter) * -260 * u}px)`, opacity: enter }}>
          <Panel width={usePanelWidth(980)} style={{ background: "#2A2A33F2", borderRadius: 34 * u }}>
            <div style={{ display: "flex", alignItems: "center", gap: 16 * u, marginBottom: 18 * u }}>
              <Img src={staticFile("branchspace-icon.png")} style={{ width: 52 * u, height: 52 * u }} />
              <div style={{ fontSize: 24 * u, color: color.dim, flex: 1 }}>BranchSpace</div>
              <div style={{ fontSize: 22 * u, color: color.dim }}>now</div>
            </div>
            <div style={{ fontSize: 31 * u, fontWeight: 700 }}>Your disk is almost full: 6 GB left</div>
            <div style={{ fontSize: 27 * u, color: color.dim, marginTop: 8 * u, lineHeight: 1.35 }}>
              At this rate it's full in ~2 hours. BranchSpace can find space to free.
            </div>
            <div style={{ display: "flex", gap: 14 * u, marginTop: 24 * u }}>
              <Button label="Free Space…" pressAt={110} />
              <Button label="Snooze 2 h" tint={color.panelRaised} style={{ color: color.text }} />
            </div>
          </Panel>
        </div>
      </Body>
    </>
  );
};

const FreeSpaceNow: React.FC = () => {
  const frame = useCurrentFrame();
  const { u } = useLayout();
  const checked = { recordings: 60, runtime: 85, docker: 110, emptyTrash: 140 };
  // Like the app: what moves to the Trash only counts once the Trash is emptied too.
  const total =
    (frame >= checked.runtime ? claims.runtimeGB : 0) +
    (frame >= checked.docker ? claims.dockerPruneGB : 0) +
    (frame >= checked.emptyTrash && frame >= checked.recordings ? claims.recordingsGB : 0);
  return (
    <>
      <Caption text="One list of everything worth freeing." from={0} to={280} />
      <Body>
        <Panel width={usePanelWidth(1100)}>
          <WindowBar title="Free space now" subtitle="Ranked by what comes back" />
          <ItemRow name="Old Antigravity browser recordings" size={gb(claims.recordingsGB)} note="Goes to the Trash first" appearAt={10} checked={checked.recordings} />
          <ItemRow name="Docker build cache and untagged images" size={gb(claims.dockerPruneGB)} note="Containers and volumes are never touched" appearAt={18} checked={checked.docker} />
          <ItemRow name="Unused simulator runtimes (iOS 26.4.1)" size={gb(claims.runtimeGB)} note="Permanent · Xcode downloads it again" appearAt={26} checked={checked.runtime} />
          <ItemRow name="Empty BranchSpace's items in the Trash" size="" note="Put Back won't be possible afterwards" noteTint={color.warning} appearAt={34} checked={checked.emptyTrash} />
          <div style={{ display: "flex", justifyContent: "flex-end", marginTop: 22 * u }}>
            <Button label={total > 0 ? `Free ${gb(total)}` : "Free Space"} pressAt={230} />
          </div>
        </Panel>
      </Body>
    </>
  );
};

const DiskBack: React.FC = () => {
  const frame = useCurrentFrame();
  const { u } = useLayout();
  const usedAfter = (claims.diskGB - claims.freeGB - freeNowGB) / claims.diskGB;
  const used = interpolate(frame, [20, 90], [usedBefore, usedAfter], clamp);
  const check = useIn(8, 12);
  return (
    <>
      <Caption text={`${gb(freeNowGB)} back, in one click.`} from={0} to={170} />
      <Body>
        <div style={{ width: 150 * u, height: 150 * u, borderRadius: 99, background: color.active, display: "flex", alignItems: "center", justifyContent: "center", fontSize: 96 * u, color: color.bg, fontWeight: 900, transform: `scale(${check})`, marginBottom: 40 * u }}>
          ✓
        </div>
        <div style={{ fontSize: 110 * u, fontWeight: 800, marginBottom: 36 * u }}>
          <Counter fromValue={claims.freeGB} to={claims.freeGB + freeNowGB} start={20} dur={70} suffix=" GB free" />
        </div>
        <DiskBar used={used} width={usePanelWidth(1000)} />
        <div style={{ fontSize: 24 * u, color: color.dim, marginTop: 34 * u }}>Figures from a scan of my own Mac, October 2026.</div>
      </Body>
    </>
  );
};

// MARK: - 2 · Where did 45 GB go? (20 s)

const hidden = [
  { name: "Simulator runtimes", gb: claims.runtimesTotalGB, where: "/Library/Developer/CoreSimulator" },
  { name: "Antigravity browser recordings", gb: claims.recordingsGB, where: "~/.gemini/antigravity-ide" },
  { name: "Docker images & build cache", gb: claims.dockerPruneGB, where: "safe to prune" },
  { name: "Codex sessions", gb: claims.codexSessionsGB, where: "older than 30 days" },
  { name: "Playwright browsers", gb: claims.playwrightOldGB, where: "old revisions" },
];

export const Ad2Hidden: React.FC = () => (
  <Stage>
    <Sequence durationInFrames={80}><HiddenHook /></Sequence>
    <Sequence from={80} durationInFrames={430}><HiddenBars /></Sequence>
    <EndCard from={510} />
  </Stage>
);

const HiddenHook: React.FC = () => {
  const { u } = useLayout();
  const pop = useIn(6, 10);
  return (
    <>
      <Caption text={`${Math.floor(hiddenTotalGB)} GB I couldn't find.`} from={0} to={70} />
      <Body>
        <div style={{ fontSize: 300 * u, fontWeight: 900, color: color.accent, transform: `scale(${pop})`, lineHeight: 1 }}>?</div>
        <div style={{ marginTop: 50 * u }}>
          <DiskBar used={usedBefore} width={usePanelWidth(1000)} label={`${claims.freeGB} GB free of ${claims.diskGB} GB`} />
        </div>
      </Body>
    </>
  );
};

const HiddenBars: React.FC = () => {
  const frame = useCurrentFrame();
  const { u } = useLayout();
  const width = usePanelWidth(1150);
  const max = Math.max(...hidden.map((h) => h.gb));
  const pillIn = useIn(330);
  const barsOut = interpolate(frame, [320, 345], [1, 0.25], clamp);
  return (
    <>
      <Caption text="All of it outside my projects." from={0} to={320} />
      <Caption text="BranchSpace finds it, and says what's safe." from={335} to={425} />
      <Body>
        <div style={{ width, opacity: barsOut }}>
          {hidden.map((item, index) => {
            const start = 10 + index * 32;
            const grow = interpolate(frame, [start, start + 30], [0, item.gb / max], clamp);
            const show = interpolate(frame, [start, start + 10], [0, 1], clamp);
            return (
              <div key={item.name} style={{ marginBottom: 34 * u, opacity: show }}>
                <div style={{ display: "flex", justifyContent: "space-between", fontSize: 30 * u, fontWeight: 650, marginBottom: 10 * u }}>
                  <span>{item.name}</span>
                  <span style={{ color: color.accent, fontVariantNumeric: "tabular-nums" }}>{gb(item.gb * (grow / (item.gb / max) || 0))}</span>
                </div>
                <div style={{ height: 30 * u, borderRadius: 99, background: color.panelRaised }}>
                  <div style={{ width: `${grow * 100}%`, height: "100%", borderRadius: 99, background: `linear-gradient(90deg, ${color.accent}, ${color.active})` }} />
                </div>
                <div style={{ fontSize: 21 * u, color: color.dim, marginTop: 8 * u, fontFamily: item.where.startsWith("/") || item.where.startsWith("~") ? mono : undefined }}>{item.where}</div>
              </div>
            );
          })}
        </div>
        <AbsoluteFill style={{ alignItems: "center", justifyContent: "center", opacity: pillIn }}>
          <div style={{ padding: `${36 * u}px ${60 * u}px`, borderRadius: 99, background: color.accent, color: color.bg, fontSize: 58 * u, fontWeight: 800, transform: `scale(${0.8 + pillIn * 0.2})` }}>
            {gb(hiddenTotalGB)} found
          </div>
        </AbsoluteFill>
      </Body>
    </>
  );
};

// MARK: - 3 · Your agents leave a mess (30 s)

export const Ad3Agents: React.FC = () => (
  <Stage>
    <Sequence durationInFrames={95}><ChipPile /></Sequence>
    <Sequence from={95} durationInFrames={240}>
      <Caption text="Old worktrees, still holding node_modules." from={0} to={230} />
      <Body><ScreenshotFit src="03-worktrees-inspector.png" dur={230} focus={[0.86, 0.45]} zoom={1.45} /></Body>
    </Sequence>
    <Sequence from={335} durationInFrames={240}><RecordingsInspector /></Sequence>
    <Sequence from={575} durationInFrames={210}><MoveToTrash /></Sequence>
    <EndCard from={785} />
  </Stage>
);

const ScreenshotFit: React.FC<{ src: string; dur: number; focus: [number, number]; zoom: number }> = ({ src, dur, focus, zoom }) => {
  const { width, height, u, portrait } = useLayout();
  const bodyHeight = portrait ? height * 0.55 : height - 300 * u;
  return <Screenshot src={src} width={Math.min(width * 0.9, bodyHeight * (2000 / 1350))} start={0} dur={dur} focus={focus} zoom={zoom} />;
};

const ChipPile: React.FC = () => {
  const frame = useCurrentFrame();
  const { u, width } = useLayout();
  const chips = ["worktrees", "node_modules", "Codex sessions", "browser recordings", ".next", "build caches", "Rust target", "agent logs"];
  return (
    <>
      <Caption text="AI coding agents don't clean up after themselves." from={0} to={85} />
      <Body>
        <div style={{ position: "relative", width: Math.min(width * 0.86, 1100 * u), height: 520 * u }}>
          {chips.map((chip, index) => {
            const start = index * 6;
            const t = interpolate(frame, [start, start + 22], [0, 1], { ...clamp, easing: (x) => 1 - Math.pow(1 - x, 3) });
            const column = index % 4;
            const row = Math.floor(index / 4);
            const x = column * 25 + (row % 2) * 8;
            const y = 18 + row * 38 + (column % 2) * 10;
            return (
              <div
                key={chip}
                style={{
                  position: "absolute", left: `${x}%`, top: `${y}%`, padding: `${16 * u}px ${26 * u}px`, borderRadius: 99,
                  background: color.panelRaised, border: `${2 * u}px solid ${index % 3 === 0 ? color.accent : color.line}`,
                  fontSize: 30 * u, fontWeight: 650, whiteSpace: "nowrap", opacity: t,
                  transform: `translateY(${(1 - t) * -300 * u}px) rotate(${(index % 2 ? 1 : -1) * (4 - t * 2)}deg)`,
                }}
              >
                {chip}
              </div>
            );
          })}
        </div>
      </Body>
    </>
  );
};

const RecordingsInspector: React.FC = () => {
  const { u, portrait } = useLayout();
  const rows = claims.recordingFolders.slice(0, portrait ? 5 : 3);
  const conversations = ["fe05f769", "473f599c", "6d3f2e2b", "82caab7d", "11a67a51"];
  return (
    <>
      <Caption text={`${gb(claims.recordingsGB)} of old browser screenshots.`} from={0} to={230} />
      <Body>
        <Panel width={usePanelWidth(1150)}>
          <div style={{ fontSize: 22 * u, color: color.dim }}>AI agent data</div>
          <div style={{ display: "flex", alignItems: "baseline", justifyContent: "space-between", margin: `${6 * u}px 0 ${18 * u}px` }}>
            <div style={{ fontSize: 36 * u, fontWeight: 750 }}>Antigravity browser recordings</div>
            <div style={{ fontSize: 34 * u, fontWeight: 800, color: color.accent }}><Counter to={claims.recordingsGB} start={8} dur={36} /></div>
          </div>
          <div style={{ display: "flex", alignItems: "center", justifyContent: "space-between", padding: `${16 * u}px 0`, borderTop: `${1.5 * u}px solid ${color.line}`, borderBottom: `${1.5 * u}px solid ${color.line}`, marginBottom: 18 * u }}>
            <div>
              <div style={{ fontSize: 26 * u, fontWeight: 650 }}>Keep what's in use</div>
              <div style={{ fontSize: 21 * u, color: color.dim }}>{claims.recordingFolders.length} items · {gb(claims.recordingsGB)}</div>
            </div>
            <Button label="Run…" />
          </div>
          <div style={{ fontSize: 22 * u, color: color.dim, marginBottom: 12 * u }}>What's inside ({claims.recordingFolders.length})</div>
          {rows.map((size, index) => (
            <ItemRow key={index} name={`Conversation ${conversations[index]}…`} size={gb(size)} note="Goes · untouched for 4 months" noteTint={color.accent} appearAt={30 + index * 10} />
          ))}
        </Panel>
      </Body>
    </>
  );
};

const MoveToTrash: React.FC = () => {
  const { u } = useLayout();
  const toast = useIn(95, 16);
  return (
    <>
      <Caption text="Old ones go to the Trash. Put Back anytime." from={0} to={200} />
      <Body>
        <Panel width={usePanelWidth(1100)}>
          <div style={{ fontSize: 34 * u, fontWeight: 750, lineHeight: 1.2 }}>Move 10 items of Antigravity browser recordings to the Trash</div>
          <div style={{ fontSize: 24 * u, color: color.dim, margin: `${12 * u}px 0 ${22 * u}px` }}>
            {gb(claims.recordingsGB)} moves to the Trash. The space comes back once it's deleted from there.
          </div>
          <div style={{ fontSize: 24 * u, color: color.active, marginBottom: 10 * u }}>✓ Only recordings of conversations not touched in 14 days</div>
          <div style={{ fontSize: 24 * u, color: color.active, marginBottom: 10 * u }}>✓ Nothing that uses it is running right now</div>
          <div style={{ fontSize: 24 * u, color: color.dim, marginBottom: 26 * u }}>🗑 Goes to the Trash, with Put Back.</div>
          <div style={{ display: "flex", justifyContent: "flex-end", gap: 14 * u }}>
            <Button label="Cancel" tint={color.panelRaised} style={{ color: color.text }} />
            <Button label="Move to Trash" pressAt={70} />
          </div>
        </Panel>
        <div
          style={{
            position: "absolute", bottom: -36 * u, opacity: toast, transform: `translateY(${(1 - toast) * 120 * u}px)`,
            display: "flex", alignItems: "center", gap: 26 * u, padding: `${24 * u}px ${32 * u}px`, borderRadius: 24 * u,
            background: color.panelRaised, border: `${1.5 * u}px solid ${color.line}`, boxShadow: `0 ${20 * u}px ${60 * u}px #000000a0`,
          }}
        >
          <div>
            <div style={{ fontSize: 28 * u, fontWeight: 750 }}>Moved {gb(claims.recordingsGB)} to the Trash</div>
            <div style={{ fontSize: 21 * u, color: color.dim }}>The space comes back when you empty the Trash.</div>
          </div>
          <Button label="Put Back" />
        </div>
      </Body>
    </>
  );
};

// MARK: - 4 · 8.5 GB per simulator (15 s)

export const Ad4Simulators: React.FC = () => (
  <Stage>
    <Sequence durationInFrames={80}><RuntimePath /></Sequence>
    <Sequence from={80} durationInFrames={280}><Runtimes /></Sequence>
    <EndCard from={360} />
  </Stage>
);

const RuntimePath: React.FC = () => {
  const frame = useCurrentFrame();
  const { u } = useLayout();
  const path = "/Library/Developer/CoreSimulator/Volumes";
  const shown = path.slice(0, Math.floor(Math.max(0, frame - 8) * 1.4));
  return (
    <>
      <Caption text={`Each iOS simulator runtime: ${gb(claims.runtimeGB)}.`} from={0} to={70} />
      <Body>
        <div style={{ fontFamily: mono, fontSize: 40 * u, color: color.accent, padding: `${30 * u}px ${36 * u}px`, borderRadius: 22 * u, background: color.panel, border: `${1.5 * u}px solid ${color.line}`, maxWidth: "88%", wordBreak: "break-all" }}>
          {shown}<span style={{ opacity: frame % 20 < 10 ? 1 : 0 }}>▍</span>
        </div>
        <div style={{ fontSize: 28 * u, color: color.dim, marginTop: 30 * u }}>Outside your home folder, so most tools never look.</div>
      </Body>
    </>
  );
};

const Runtimes: React.FC = () => {
  const frame = useCurrentFrame();
  const { u, portrait } = useLayout();
  const width = usePanelWidth(1100);
  const gone = interpolate(frame, [190, 215], [1, 0], clamp);
  return (
    <>
      <Caption text="BranchSpace keeps the newest and removes the rest." from={0} to={165} />
      <Caption text="Xcode downloads it again if you need it." from={175} to={270} />
      <Body>
        <div style={{ width, display: "flex", flexDirection: portrait ? "column" : "row", gap: 24 * u }}>
          <RuntimeCard name="iOS 26.5" note="The newest one is kept" tint={color.active} appearAt={8} />
          <div style={{ flex: 1, opacity: gone, transform: `translateX(${(1 - gone) * 200 * u}px)` }}>
            <RuntimeCard name="iOS 26.4.1" note="No simulator uses it · goes" tint={color.accent} appearAt={20} />
          </div>
        </div>
        <div style={{ marginTop: 36 * u, width }}>
          <Terminal width={width} lines={[{ text: "$ xcrun simctl runtime delete 2960666A…", at: 150 }]} />
        </div>
        <div style={{ fontSize: 56 * u, fontWeight: 800, color: color.active, marginTop: 30 * u, opacity: interpolate(frame, [205, 220], [0, 1], clamp) }}>
          +<Counter to={claims.runtimeGB} start={205} dur={30} /> free
        </div>
      </Body>
    </>
  );
};

const RuntimeCard: React.FC<{ name: string; note: string; tint: string; appearAt: number }> = ({ name, note, tint, appearAt }) => {
  const { u } = useLayout();
  const enter = useIn(appearAt);
  return (
    <div style={{ flex: 1, padding: 30 * u, borderRadius: 26 * u, background: color.panel, border: `${2.5 * u}px solid ${tint}`, opacity: enter, transform: `scale(${0.9 + enter * 0.1})` }}>
      <div style={{ display: "flex", justifyContent: "space-between", alignItems: "baseline" }}>
        <div style={{ fontSize: 40 * u, fontWeight: 800 }}>{name}</div>
        <div style={{ fontSize: 34 * u, fontWeight: 700, color: color.dim }}>{gb(claims.runtimeGB)}</div>
      </div>
      <div style={{ fontSize: 25 * u, color: tint, marginTop: 10 * u, fontWeight: 600 }}>{note}</div>
    </div>
  );
};

// MARK: - 5 · Put Back (30 s)

export const Ad5PutBack: React.FC = () => (
  <Stage>
    <Sequence durationInFrames={110}><NotDelete /></Sequence>
    <Sequence from={110} durationInFrames={250}>
      <Caption text="Every cleanup is reviewed before anything moves." from={0} to={240} />
      <Body><ScreenshotFit src="04-review.png" dur={240} focus={[0.5, 0.62]} zoom={1.3} /></Body>
    </Sequence>
    <Sequence from={360} durationInFrames={250}>
      <Caption text="Every cleanup has a receipt. Put Back anytime." from={0} to={240} />
      <Body><ScreenshotFit src="06-activity.png" dur={240} focus={[0.92, 0.44]} zoom={1.6} /></Body>
    </Sequence>
    <Sequence from={610} durationInFrames={180}><NeverTouches /></Sequence>
    <EndCard from={790} />
  </Stage>
);

const NotDelete: React.FC = () => {
  const frame = useCurrentFrame();
  const { u } = useLayout();
  const strike = interpolate(frame, [30, 48], [0, 1], clamp);
  const swap = useIn(55);
  return (
    <>
      <Caption text="Deleting is forever. BranchSpace uses the Trash." from={0} to={100} />
      <Body>
        <div style={{ display: "flex", alignItems: "center", gap: 50 * u }}>
          <div style={{ position: "relative", opacity: 1 - swap * 0.6 }}>
            <Button label="Delete permanently" tint={color.danger} style={{ fontSize: 40 * u, padding: `${28 * u}px ${46 * u}px` }} />
            <div style={{ position: "absolute", left: -10 * u, top: "50%", height: 8 * u, width: `calc(${strike * 100}% + ${20 * u}px)`, background: color.text, borderRadius: 99, transform: "rotate(-6deg)" }} />
          </div>
          <div style={{ opacity: swap, transform: `translateX(${(1 - swap) * 60 * u}px)` }}>
            <Button label="Move to Trash" style={{ fontSize: 40 * u, padding: `${28 * u}px ${46 * u}px` }} />
          </div>
        </div>
      </Body>
    </>
  );
};

const NeverTouches: React.FC = () => {
  const { u } = useLayout();
  const items = ["Source code and uncommitted work", ".git and your history", ".env files and lockfiles", "Docker containers and volumes"];
  return (
    <>
      <Caption text="What it never touches." from={0} to={170} />
      <Body>
        <div>
          {items.map((item, index) => (
            <CheckLine key={item} text={item} at={12 + index * 18} size={44 * u} />
          ))}
        </div>
      </Body>
    </>
  );
};

const CheckLine: React.FC<{ text: string; at: number; size: number; tint?: string }> = ({ text, at, size, tint = color.active }) => {
  const enter = useIn(at);
  return (
    <div style={{ fontSize: size, fontWeight: 650, marginBottom: size * 0.55, opacity: enter, transform: `translateX(${(1 - enter) * -40}px)`, display: "flex", gap: size * 0.45 }}>
      <span style={{ color: tint, fontWeight: 900 }}>✓</span>
      <span>{text}</span>
    </div>
  );
};

// MARK: - 6 · Docker, carefully (20 s)

export const Ad6Docker: React.FC = () => (
  <Stage glow={color.active}>
    <Sequence durationInFrames={300}><DockerBlocks /></Sequence>
    <Sequence from={300} durationInFrames={180}><Locked /></Sequence>
    <EndCard from={480} />
  </Stage>
);

const DockerBlocks: React.FC = () => {
  const frame = useCurrentFrame();
  const { u, portrait } = useLayout();
  const columns = portrait ? 10 : 14;
  const size = (usePanelWidth(1150) - (columns - 1) * 12 * u) / columns;
  // Which images are unused: a fixed scatter, 64 of 98.
  const unused = Array.from({ length: claims.dockerImages }, (_, index) => (index * 37) % claims.dockerImages < claims.dockerUnused);
  return (
    <>
      <Caption text={`${claims.dockerUnused} of my ${claims.dockerImages} Docker images were unused.`} from={0} to={110} />
      <Caption text="BranchSpace removes unused images and build cache." from={120} to={290} />
      <Body>
        <div style={{ display: "grid", gridTemplateColumns: `repeat(${columns}, ${size}px)`, gap: 12 * u }}>
          {unused.map((isUnused, index) => {
            const show = interpolate(frame, [index * 0.6, index * 0.6 + 8], [0, 1], clamp);
            const glow = isUnused ? interpolate(frame, [50, 70], [0, 1], clamp) : 0;
            const leave = isUnused ? interpolate(frame, [150 + (index % 14) * 3, 170 + (index % 14) * 3], [1, 0], clamp) : 1;
            return (
              <div
                key={index}
                style={{
                  width: size, height: size, borderRadius: size * 0.2, opacity: show * leave, transform: `scale(${0.6 + 0.4 * leave})`,
                  background: isUnused ? `rgba(156,140,255,${0.15 + glow * 0.6})` : color.panelRaised,
                  border: `${2 * u}px solid ${isUnused ? color.accent : color.active}`,
                }}
              />
            );
          })}
        </div>
        <div style={{ display: "flex", gap: 40 * u, marginTop: 40 * u, fontSize: 26 * u }}>
          <span><span style={{ color: color.active }}>■</span> used by a container: kept</span>
          <span><span style={{ color: color.accent }}>■</span> unused: removed</span>
        </div>
      </Body>
    </>
  );
};

const Locked: React.FC = () => {
  const { u, portrait } = useLayout();
  return (
    <>
      <Caption text="Containers and volumes: never touched." from={0} to={170} />
      <Body>
        <div style={{ display: "flex", flexDirection: portrait ? "column" : "row", gap: 40 * u }}>
          {["Containers", "Volumes"].map((name, index) => (
            <LockBox key={name} name={name} at={10 + index * 14} />
          ))}
        </div>
        <div style={{ fontSize: 28 * u, color: color.dim, marginTop: 44 * u }}>And Docker is never forced.</div>
      </Body>
    </>
  );
};

const LockBox: React.FC<{ name: string; at: number }> = ({ name, at }) => {
  const { u } = useLayout();
  const enter = useIn(at);
  return (
    <div style={{ width: 420 * u, padding: 40 * u, borderRadius: 30 * u, background: color.panel, border: `${2.5 * u}px solid ${color.active}`, textAlign: "center", opacity: enter, transform: `scale(${0.85 + enter * 0.15})` }}>
      <svg width={90 * u} height={100 * u} viewBox="0 0 90 100">
        <path d="M22 44 V30 a23 23 0 0 1 46 0 V44" fill="none" stroke={color.active} strokeWidth={9} />
        <rect x={10} y={44} width={70} height={52} rx={10} fill={color.active} />
      </svg>
      <div style={{ fontSize: 42 * u, fontWeight: 800, marginTop: 18 * u }}>{name}</div>
    </div>
  );
};

// MARK: - 7 · $7.99 once (15 s)

export const Ad7Price: React.FC = () => (
  <Stage>
    <Sequence durationInFrames={130}><Editions /></Sequence>
    <Sequence from={130} durationInFrames={240}><PriceDrop /></Sequence>
    <EndCard from={370} />
  </Stage>
);

const Editions: React.FC = () => {
  const { u, portrait } = useLayout();
  const panelWidth = usePanelWidth();
  const free = ["Finds worktrees, caches and Docker", "Measures what's safe", "Warns before the disk fills", "Reviewed cleanup to the Trash"];
  const pro = ["One-click Clean Up", "Free space now", "Safe prunes on their own", "Developer Data and Docker cleaning"];
  const column = (title: string, items: string[], tint: string, at: number) => (
    <Panel width={portrait ? panelWidth : 490 * u} style={{ padding: 30 * u, borderColor: tint }}>
      <div style={{ fontSize: 40 * u, fontWeight: 800, color: tint, marginBottom: 18 * u }}>{title}</div>
      {items.map((item, index) => (
        <CheckLine key={item} text={item} at={at + index * 8} size={30 * u} tint={tint} />
      ))}
    </Panel>
  );
  return (
    <>
      <Caption text="Free to find. Pro to clean." from={0} to={120} />
      <Body>
        <div style={{ display: "flex", flexDirection: portrait ? "column" : "row", gap: 30 * u }}>
          {column("Free", free, color.active, 10)}
          {column("Pro", pro, color.accent, 30)}
        </div>
      </Body>
    </>
  );
};

const PriceDrop: React.FC = () => {
  const { u } = useLayout();
  const drop = useIn(8, 10);
  const badges = useIn(110);
  return (
    <>
      <Caption text="No subscription. Every 1.x update." from={0} to={230} />
      <Body>
        <div style={{ transform: `translateY(${(1 - drop) * -500 * u}px) rotate(${(1 - drop) * -8}deg)`, padding: `${40 * u}px ${70 * u}px`, borderRadius: 40 * u, background: color.accent, color: color.bg, textAlign: "center" }}>
          <div style={{ fontSize: 150 * u, fontWeight: 900, lineHeight: 1 }}>{claims.price}</div>
          <div style={{ fontSize: 44 * u, fontWeight: 800 }}>once</div>
        </div>
        <div style={{ fontSize: 28 * u, color: color.dim, marginTop: 28 * u, opacity: drop }}>Early-adopter price · one Mac per key</div>
        <div style={{ display: "flex", gap: 16 * u, marginTop: 40 * u, opacity: badges, flexWrap: "wrap", justifyContent: "center" }}>
          {["Signed and notarized by Apple", "Local only", "No account"].map((badge) => (
            <div key={badge} style={{ padding: `${12 * u}px ${22 * u}px`, borderRadius: 99, border: `${2 * u}px solid ${color.line}`, fontSize: 24 * u }}>{badge}</div>
          ))}
        </div>
      </Body>
    </>
  );
};
