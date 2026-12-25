import { useCallback, useEffect, useState } from "react";
import type { Address } from "viem";
import { abi, chainNow, connect, LIVE, loadDeployment, localAddress, PERSONAS, pub, short, type Actor, type Deployment, type Persona } from "./lib/chain";
import { Hero } from "./ui/Hero";
import { Board, type Bounty } from "./ui/Board";
import { You } from "./ui/You";
import { Post } from "./ui/Post";
import { Mark } from "./ui/parts";

export type Snapshot = {
  now: number;
  review: number;
  bounties: Bounty[];
  balance: bigint;
  github: { id: bigint; login: string } | null;
};

const read = (d: Deployment, functionName: string, args: readonly unknown[] = [], contract: "Shipped" | "DemoToken" = "Shipped") =>
  pub.readContract({ address: contract === "Shipped" ? d.shipped : d.token, abi: abi[contract] as never, functionName: functionName as never, args: args as never });

async function snapshot(d: Deployment, me: Address | null): Promise<Snapshot> {
  const [now, review, count] = await Promise.all([chainNow(), read(d, "review"), read(d, "count")]);
  const n = Number(count as bigint);
  const raw = await Promise.all(Array.from({ length: n }, (_, i) => read(d, "bounty", [BigInt(i)])));
  const bounties = raw.map((b, i) => ({ id: i, ...(b as Omit<Bounty, "id">) })).reverse();
  let balance = 0n;
  let github: Snapshot["github"] = null;
  if (me) {
    const [bal, gid] = await Promise.all([read(d, "balanceOf", [me], "DemoToken"), read(d, "githubOf", [me])]);
    balance = bal as bigint;
    if ((gid as bigint) > 0n) github = { id: gid as bigint, login: (await read(d, "loginOf", [gid])) as string };
  }
  return { now, review: Number(review as bigint), bounties, balance, github };
}

export function App() {
  const [dep, setDep] = useState<Deployment | null | undefined>(undefined);
  const [actor, setActor] = useState<Actor | null>(LIVE ? null : { address: localAddress("funder"), persona: "funder" });
  const [snap, setSnap] = useState<Snapshot | null>(null);
  const [connectErr, setConnectErr] = useState("");

  useEffect(() => { loadDeployment().then(setDep); }, []);

  const refresh = useCallback(async () => {
    if (!dep) return;
    try { setSnap(await snapshot(dep, actor?.address ?? null)); } catch { /* keep the last good view */ }
  }, [dep, actor]);

  useEffect(() => {
    refresh();
    const look = () => { if (!document.hidden) refresh(); };
    const t = setInterval(look, LIVE ? 10_000 : 3000);
    document.addEventListener("visibilitychange", look);
    return () => { clearInterval(t); document.removeEventListener("visibilitychange", look); };
  }, [refresh]);

  const choose = (p: Persona) => setActor({ address: localAddress(p), persona: p });

  return (
    <div className="wrap">
      <header className="bar">
        <div className="mark">
          <Mark />
          Shipped
        </div>
        <div className="bar-right">
          <span className="net">{LIVE ? "BNB Smart Chain testnet · test dollars" : "Local chain · test dollars"}</span>
          {LIVE ? (
            actor ? (
              <span className="seg"><button aria-pressed="true">{short(actor.address)}</button></span>
            ) : (
              <button className="btn" onClick={() => connect().then((a) => setActor({ address: a })).catch((e) => setConnectErr(e.message))}>
                Connect wallet
              </button>
            )
          ) : (
            <span className="seg" role="group" aria-label="Acting as">
              {PERSONAS.map((p) => (
                <button key={p} aria-pressed={actor?.persona === p} onClick={() => choose(p)}>
                  {p === "funder" ? "Funder" : "Developer"}
                </button>
              ))}
            </span>
          )}
        </div>
      </header>
      {connectErr && <div className="note err">{connectErr}</div>}

      <Hero review={snap?.review ?? 3 * 86400} />

      {dep === null ? (
        <Setup />
      ) : (
        <main className="desk">
          <section>
            <div className="section-head">
              <h2>Bounties</h2>
              <span className="muted">{snap ? `${snap.bounties.length} posted` : "Loading…"}</span>
            </div>
            {dep && snap && <Board key={actor?.address} dep={dep} snap={snap} actor={actor} refresh={refresh} />}
          </section>
          <aside className="side">
            {dep && snap && <You key={`you-${actor?.address}`} dep={dep} snap={snap} actor={actor} refresh={refresh} />}
            {dep && snap && <Post key={`post-${actor?.address}`} dep={dep} snap={snap} actor={actor} refresh={refresh} />}
          </aside>
        </main>
      )}

      <footer className="foot">
        <span>Proofs by Primus zkTLS from GitHub's public API. Test dollars only, not audited.</span>
        <span>
          {dep && (
            <>
              Contract <span className="mono">{short(dep.shipped)}</span>
            </>
          )}
        </span>
      </footer>
    </div>
  );
}

function Setup() {
  return (
    <section className="setup">
      <h2>No contract on this chain yet</h2>
      {LIVE ? (
        <p>This build has no testnet deployment.</p>
      ) : (
        <>
          <p>Start a local chain dated before the merges you want to claim, then deploy:</p>
          <pre>{`anvil --timestamp 1797000000 --port 8546
cd contracts && forge script script/Local.s.sol --rpc-url http://127.0.0.1:8546 --broadcast`}</pre>
        </>
      )}
    </section>
  );
}
