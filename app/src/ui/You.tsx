import { useState } from "react";
import { getAddress } from "viem";
import { LIVE, send, toUnits, usd, type Actor, type Deployment } from "../lib/chain";
import { LOGIN, proveLink, userId } from "../lib/proof";
import type { Snapshot } from "../App";
import { Note, useTask } from "./parts";

type Props = { dep: Deployment; snap: Snapshot; actor: Actor | null; refresh: () => Promise<void> };

export function You({ dep, snap, actor, refresh }: Props) {
  const task = useTask();
  const link = useTask();
  const [login, setLogin] = useState("");
  const [copied, setCopied] = useState(false);

  if (!actor) {
    return (
      <div className="panel">
        <h3>You</h3>
        <p>Connect a wallet on BNB Smart Chain testnet to post or claim. You need a little free tBNB for gas.</p>
      </div>
    );
  }
  const address = getAddress(actor.address).toLowerCase();

  const mint = () =>
    task.run("Minting test dollars…", async (say) => {
      await send(actor, dep.token, "DemoToken", "mint", [actor.address, toUnits("1000")], say);
      await refresh();
      return "1,000 test dollars added.";
    });

  const proveAndLink = () =>
    link.run("Asking Primus to prove your GitHub profile. This takes about 15 seconds…", async (say) => {
      const att = await proveLink(login, actor.address);
      await send(actor, dep.shipped, "Shipped", "link", [att], say);
      await refresh();
      return `Linked. Bounties for pull requests by ${login} now pay this wallet. You can remove the address from your bio.`;
    });

  const localLink = () =>
    link.run("Looking up the GitHub account…", async () => {
      const u = await userId(login);
      await send(actor, dep.shipped, "LocalShipped", "setLink", [BigInt(u.id), actor.address, u.login]);
      await refresh();
      return `Linked ${u.login} (user ${u.id}) without a proof. Only the local contract allows this.`;
    });

  return (
    <div className="panel">
      <h3>You</h3>
      <div className="kv"><span>Wallet</span><span className="mono">{address.slice(0, 8)}…{address.slice(-6)}</span></div>
      <div className="kv"><span>Test dollars</span><span>{usd(snap.balance)} tUSD</span></div>
      <div className="kv">
        <span>GitHub</span>
        <span>{snap.github ? (snap.github.login ? <a href={`https://github.com/${snap.github.login}`} target="_blank" rel="noreferrer">{snap.github.login}</a> : `user ${snap.github.id}`) : "not linked"}</span>
      </div>
      <div className="actions" style={{ margin: "12px 0" }}>
        <button className="btn ghost" disabled={task.busy} onClick={mint}>Get 1,000 test dollars</button>
      </div>
      <Note status={task.status} />

      {!snap.github && (
        <div style={{ marginTop: 16 }}>
          <p>To be paid, link your GitHub account. Put this address anywhere in your GitHub bio, save, then prove it:</p>
          <div className="copy">
            <code>{address}</code>
            <button className="btn ghost" style={{ padding: "4px 10px", fontSize: 13 }} onClick={() => navigator.clipboard.writeText(address).then(() => setCopied(true))}>
              {copied ? "Copied" : "Copy"}
            </button>
          </div>
          <div className="field">
            <label htmlFor="login">GitHub username</label>
            <input id="login" className="input" value={login} placeholder="octocat" onChange={(e) => setLogin(e.target.value.trim())} />
          </div>
          <div className="actions">
            <button className="btn merge" disabled={!LOGIN.test(login) || link.busy} onClick={proveAndLink}>Prove and link</button>
            {!LIVE && <button className="btn ghost" disabled={!LOGIN.test(login) || link.busy} onClick={localLink}>Link without a proof (local)</button>}
          </div>
        </div>
      )}
      <div style={{ marginTop: 12 }}><Note status={link.status} /></div>
    </div>
  );
}
