import { useState } from "react";
import { abi, pub, send, toUnits, usd, type Actor, type Deployment } from "../lib/chain";
import { issueInfo, REPO, repoInfo } from "../lib/proof";
import type { Snapshot } from "../App";
import { Note, useTask } from "./parts";

type Props = { dep: Deployment; snap: Snapshot; actor: Actor | null; refresh: () => Promise<void> };

/** Accepts owner/name, a repository URL or an issue URL. */
function parseTarget(s: string): { repo: string; issue?: number } | null {
  const m = /github\.com\/([^/\s]+\/[^/\s#?]+)(?:\/(?:issues|pull)\/(\d+))?/.exec(s);
  const repo = m ? m[1].replace(/\.git$/, "") : s.trim();
  return REPO.test(repo) ? { repo, issue: m?.[2] ? Number(m[2]) : undefined } : null;
}

export function Post({ dep, snap, actor, refresh }: Props) {
  const task = useTask();
  const [target, setTarget] = useState("");
  const [issue, setIssue] = useState("");
  const [amount, setAmount] = useState("250");
  const [days, setDays] = useState("30");
  if (!actor) return null;

  const t = parseTarget(target);
  const issueNo = Number(issue || t?.issue || 0);
  const value = toUnits(amount || "0");
  const minDays = Math.ceil((2 * snap.review) / 86400) || 1;
  const ok = t && issueNo > 0 && value > 0n && Number(days) >= minDays && value <= snap.balance;

  const post = () =>
    task.run("Checking the issue on GitHub…", async (say) => {
      const r = await repoInfo(t!.repo);
      const i = await issueInfo(r.fullName, issueNo);
      if (i.state !== "open") throw new Error(`Issue #${issueNo} in ${r.fullName} is ${i.state}. Pick an open issue.`);
      const allowance = (await pub.readContract({ address: dep.token, abi: abi.DemoToken as never, functionName: "allowance" as never, args: [actor.address, dep.shipped] as never })) as bigint;
      if (allowance < value) await send(actor, dep.token, "DemoToken", "approve", [dep.shipped, value], (m) => say(`Step 1 of 2, allow Shipped to hold ${usd(value)} tUSD. ${m}`));
      const deadline = BigInt(snap.now + Number(days) * 86400);
      // Stored exactly as GitHub spells the repository, and its default branch.
      await send(actor, dep.shipped, "Shipped", "post", [r.fullName, r.defaultBranch, BigInt(issueNo), value, deadline], (m) =>
        say(allowance < value ? `Step 2 of 2, lock the bounty. ${m}` : m),
      );
      await refresh();
      setTarget("");
      setIssue("");
      return `Posted ${usd(value)} tUSD on ${r.fullName}#${issueNo}: “${i.title}”.`;
    });

  return (
    <div className="panel">
      <h3>Post a bounty</h3>
      <div className="field">
        <label htmlFor="target">Repository or issue link</label>
        <input id="target" className="input" placeholder="owner/name or a GitHub issue URL" value={target} onChange={(e) => setTarget(e.target.value)} />
      </div>
      {!t?.issue && (
        <div className="field">
          <label htmlFor="issue">Issue number</label>
          <input id="issue" className="input mono" inputMode="numeric" value={issue} onChange={(e) => setIssue(e.target.value.replace(/\D/g, ""))} />
        </div>
      )}
      <div className="inline" style={{ marginBottom: 12 }}>
        <div className="field">
          <label htmlFor="amount">Amount (tUSD)</label>
          <input id="amount" className="input" inputMode="decimal" value={amount} onChange={(e) => setAmount(e.target.value.replace(/[^\d.]/g, ""))} />
        </div>
        <div className="field">
          <label htmlFor="days">Open for (days)</label>
          <input id="days" className="input" inputMode="numeric" value={days} onChange={(e) => setDays(e.target.value.replace(/\D/g, ""))} />
        </div>
      </div>
      <p>
        Paid for a pull request merged into the default branch after you post. You get {snap.review >= 86400 ? `${snap.review / 86400} days` : `${snap.review / 60} minutes`} to
        reject a merge that does not fix the issue.
      </p>
      {value > snap.balance && <p style={{ color: "var(--reject)" }}>You have {usd(snap.balance)} tUSD. Get test dollars above first.</p>}
      <button className="btn wide" disabled={!ok || task.busy} onClick={post}>Lock {usd(value)} tUSD on this issue</button>
      <div style={{ marginTop: 12 }}><Note status={task.status} /></div>
    </div>
  );
}
