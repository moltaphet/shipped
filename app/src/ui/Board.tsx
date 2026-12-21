import { useEffect, useState } from "react";
import type { Address } from "viem";
import { LIVE, send, skip, usd, type Actor, type Deployment } from "../lib/chain";
import { issueInfo, provePull, revealed, type Issue } from "../lib/proof";
import type { Snapshot } from "../App";
import { dateOf, Note, Proven, timeLeft, useTask } from "./parts";

export type Bounty = {
  id: number;
  funder: Address;
  amount: bigint;
  postedAt: bigint;
  deadline: bigint;
  issue: bigint;
  state: number; // 1 open, 2 claimed, 3 paid, 4 refunded
  pr: bigint;
  dev: bigint;
  claimedAt: bigint;
  repo: string;
  branch: string;
};

type Props = { dep: Deployment; snap: Snapshot; actor: Actor | null; refresh: () => Promise<void> };

function status(b: Bounty, now: number) {
  if (b.state === 3) return { cls: "paid", text: "Paid" };
  if (b.state === 4) return { cls: "refunded", text: "Refunded" };
  if (b.state === 2) return { cls: "claimed", text: "In review" };
  if (now > Number(b.deadline)) return { cls: "expired", text: "Expired" };
  return { cls: "open", text: "Open" };
}

export function Board(p: Props) {
  const [open, setOpen] = useState<number | null>(null);
  if (!p.snap.bounties.length) {
    return <div className="board"><div className="empty">No bounties yet. Post the first one with the form on the right.</div></div>;
  }
  return (
    <div className="board">
      {p.snap.bounties.map((b) => (
        <Row key={b.id} b={b} {...p} expanded={open === b.id} toggle={() => setOpen(open === b.id ? null : b.id)} />
      ))}
    </div>
  );
}

function Row({ b, snap, actor, dep, refresh, expanded, toggle }: Props & { b: Bounty; expanded: boolean; toggle: () => void }) {
  const [issue, setIssue] = useState<Issue | null>(null);
  useEffect(() => { issueInfo(b.repo, Number(b.issue)).then(setIssue).catch(() => setIssue(null)); }, [b.repo, b.issue]);
  const s = status(b, snap.now);
  return (
    <article className="row">
      <button className="row-main" onClick={toggle} aria-expanded={expanded}>
        <div>
          <div className="row-where">{b.repo}#{String(b.issue)}</div>
          <div className="row-title">{issue?.title ?? `Issue #${b.issue}`}</div>
        </div>
        <span className={`pill ${s.cls}`}>{s.text}</span>
        <div className="amount">{usd(b.amount)}<small>tUSD</small></div>
      </button>
      {expanded && <Detail b={b} snap={snap} actor={actor} dep={dep} refresh={refresh} issue={issue} />}
    </article>
  );
}

function Detail({ b, snap, actor, dep, refresh, issue }: Props & { b: Bounty; issue: Issue | null }) {
  const task = useTask();
  const [pr, setPr] = useState("");
  const [proof, setProof] = useState<Record<string, string> | null>(null);
  const mine = actor?.address.toLowerCase() === b.funder.toLowerCase();
  const reviewEnds = Number(b.claimedAt) + snap.review;
  const now = snap.now;

  const claim = () =>
    task.run("Asking Primus to prove the pull request from GitHub. This takes about 15 seconds…", async (say) => {
      const n = Number(pr);
      const att = await provePull(b.repo, n, actor!.address);
      setProof(revealed(att));
      await send(actor!, dep.shipped, "Shipped", "claim", [BigInt(b.id), BigInt(n), att], say);
      await refresh();
      return `Claimed with pull request #${n}. The funder has ${timeLeft(snap.review)} to object.`;
    });
  const act = (fn: string, label: string, done: string) => () =>
    task.run(label, async (say) => {
      await send(actor!, dep.shipped, "Shipped", fn, [BigInt(b.id)], say);
      await refresh();
      return done;
    });

  return (
    <div className="row-body">
      <div className="facts">
        <span>Branch <b className="mono">{b.branch}</b></span>
        <span>Posted <b>{dateOf(Number(b.postedAt))}</b></span>
        <span>{now > Number(b.deadline) ? "Closed" : "Closes in"} <b>{now > Number(b.deadline) ? dateOf(Number(b.deadline)) : timeLeft(Number(b.deadline) - now)}</b></span>
        {issue && <a href={issue.url} target="_blank" rel="noreferrer">Open the issue on GitHub</a>}
      </div>

      {b.state === 2 && (
        <div className="facts">
          <span>Claimed by pull request <a className="mono" href={`https://github.com/${b.repo}/pull/${b.pr}`} target="_blank" rel="noreferrer">#{String(b.pr)}</a></span>
          <span>GitHub user <b className="mono">{String(b.dev)}</b></span>
          <span>{now < reviewEnds ? <>Review ends in <b>{timeLeft(reviewEnds - now)}</b></> : <b>Review window over</b>}</span>
        </div>
      )}
      {b.state === 3 && (
        <div className="facts">
          <span>Paid for pull request <a className="mono" href={`https://github.com/${b.repo}/pull/${b.pr}`} target="_blank" rel="noreferrer">#{String(b.pr)}</a> to GitHub user <b className="mono">{String(b.dev)}</b></span>
        </div>
      )}

      {!actor ? (
        <p className="muted" style={{ margin: 0 }}>Connect a wallet to act on this bounty.</p>
      ) : (
        <>
          {b.state === 1 && now <= Number(b.deadline) && (
            <div className="inline">
              <div className="field">
                <label htmlFor={`pr-${b.id}`}>Merged pull request in {b.repo}</label>
                <input id={`pr-${b.id}`} className="input mono" inputMode="numeric" placeholder="e.g. 42" value={pr} onChange={(e) => setPr(e.target.value.replace(/\D/g, ""))} />
              </div>
              <button className="btn merge" disabled={!pr || task.busy} onClick={claim}>Prove and claim</button>
            </div>
          )}
          <div className="actions">
            {b.state === 2 && mine && now < reviewEnds && (
              <>
                <button className="btn merge" disabled={task.busy} onClick={act("approve", "Paying now…", "Paid to the developer's linked wallet.")}>Approve and pay now</button>
                <button className="btn danger" disabled={task.busy} onClick={act("reject", "Rejecting…", "Rejected. The bounty is open again and that pull request cannot claim it.")}>Reject: it does not fix the issue</button>
              </>
            )}
            {b.state === 2 && now >= reviewEnds && (
              <button className="btn merge" disabled={task.busy} onClick={act("release", "Releasing…", "Paid to the developer's linked wallet.")}>Release payment</button>
            )}
            {b.state === 1 && mine && now > Number(b.deadline) && (
              <button className="btn ghost" disabled={task.busy} onClick={act("refund", "Refunding…", "Refunded to you.")}>Take the money back</button>
            )}
            {!LIVE && b.state === 2 && now < reviewEnds && (
              <button className="btn ghost" disabled={task.busy} onClick={() => task.run("Skipping time…", async () => { await skip(reviewEnds - now + 1); await refresh(); })}>
                Skip the review window (local chain)
              </button>
            )}
          </div>
        </>
      )}
      {proof && (
        <Proven
          title="What Primus proved"
          fields={{ merged: proof.merged, "merged at": proof.mergedAt, author: `GitHub user ${proof.author}`, into: `${proof.repo}, ${proof.base}` }}
        />
      )}
      <Note status={task.status} />
    </div>
  );
}
