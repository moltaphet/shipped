// LOCAL ONLY (served by the dev server, not part of the hosted build): deploys Shipped to BNB Smart
// Chain testnet from the visitor's browser wallet, so no private key is typed anywhere.
// Saves the addresses to src/deployments/97.json through the dev server.
import { StrictMode, useState } from "react";
import { createRoot } from "react-dom/client";
import { createPublicClient, createWalletClient, custom, encodeDeployData, http, type Address, type Hex } from "viem";
import { bscTestnet } from "viem/chains";
import abis from "./abi.json";
import "./styles.css";

const PRIMUS: Address = "0x5Ed3176045F68617B0958a61ac1868875C98C14d";
const REVIEW = 900; // 15 minutes on testnet, so a visitor can see a whole bounty through
const RPC = "https://bsc-testnet.nodereal.io/v1/e9a36765eb8a40b9bd12e680a1fd2bc5";
const abi = abis as unknown as Record<string, readonly unknown[]>;
const found = import.meta.glob<{ default: Record<string, Hex> }>("./bytecode.json", { eager: true });
const bytecode: Record<string, Hex> = Object.values(found)[0]?.default ?? {};
// Measured on a local chain (360k and 3.57M) plus a margin; some public RPCs refuse eth_estimateGas.
const GAS: Record<string, bigint> = { DemoToken: 500_000n, Shipped: 4_200_000n };
const STEPS = ["Test dollars (tUSD)", "Shipped, trusting the Primus attestor"];

type Eip1193 = { request(a: { method: string; params?: unknown[] }): Promise<unknown> };
const eth = () => (globalThis as { ethereum?: Eip1193 }).ethereum;

function Deploy() {
  const [me, setMe] = useState<Address | null>(null);
  const [done, setDone] = useState(0);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [saved, setSaved] = useState<Record<string, unknown> | null>(null);

  async function connect() {
    setError("");
    const e = eth();
    if (!e) return setError("No browser wallet found. Open this page in the browser that has your wallet.");
    try {
      const [a] = (await e.request({ method: "eth_requestAccounts" })) as Address[];
      try {
        await e.request({ method: "wallet_switchEthereumChain", params: [{ chainId: "0x61" }] });
      } catch (x) {
        if ((x as { code?: number }).code !== 4902) throw x;
        await e.request({
          method: "wallet_addEthereumChain",
          params: [{ chainId: "0x61", chainName: "BNB Smart Chain Testnet", nativeCurrency: { name: "tBNB", symbol: "tBNB", decimals: 18 }, rpcUrls: [RPC], blockExplorerUrls: ["https://testnet.bscscan.com"] }],
        });
      }
      setMe(a);
    } catch (x) {
      setError(x instanceof Error ? x.message : String(x));
    }
  }

  async function deploy() {
    if (!me) return;
    if (!bytecode.Shipped) return setError("No contract bytecode. Run forge build in contracts, then npm run abi in app.");
    setBusy(true);
    setError("");
    setDone(0);
    try {
      const w = createWalletClient({ account: me, chain: bscTestnet, transport: custom(eth()!) });
      const p = createPublicClient({ chain: bscTestnet, transport: http(RPC) });
      if ((await w.getChainId()) !== 97) throw new Error("Your wallet is not on BNB Smart Chain testnet.");
      // Price and nonce come from our RPC, so the wallet's own RPC only has to broadcast.
      const gasPrice = await p.getGasPrice();
      let nonce = await p.getTransactionCount({ address: me, blockTag: "pending" });
      // Progress is kept per wallet, so a cancelled step resumes instead of deploying again.
      const KEY = `shipped-deploy-${me.toLowerCase()}`;
      const got: Record<string, string> = JSON.parse(localStorage.getItem(KEY) ?? "{}");
      const make = async (name: string, args: unknown[], step: number) => {
        if (got[name]) {
          setDone(step + 1);
          return { address: got[name] as Address, block: Number(got[`${name}Block`] ?? 0) };
        }
        const data = encodeDeployData({ abi: abi[name], bytecode: bytecode[name], args } as never);
        const hash = await w.sendTransaction({ data, gas: GAS[name], gasPrice, nonce: nonce++, type: "legacy" } as never);
        const r = await p.waitForTransactionReceipt({ hash });
        if (!r.contractAddress || r.status !== "success") throw new Error(`${STEPS[step]} failed in ${hash}`);
        got[name] = r.contractAddress;
        got[`${name}Block`] = String(r.blockNumber);
        localStorage.setItem(KEY, JSON.stringify(got));
        setDone(step + 1);
        return { address: r.contractAddress, block: Number(r.blockNumber) };
      };
      const token = (await make("DemoToken", [], 0)).address;
      const shipped = await make("Shipped", [token, PRIMUS, BigInt(REVIEW)], 1);

      // Read back what matters before saving.
      const read = (fn: string) => p.readContract({ address: shipped.address, abi: abi.Shipped as never, functionName: fn as never });
      const [att, tok, rev] = (await Promise.all([read("attestor"), read("token"), read("review")])) as [Address, Address, bigint];
      if (att.toLowerCase() !== PRIMUS.toLowerCase() || tok.toLowerCase() !== token.toLowerCase() || Number(rev) !== REVIEW) {
        throw new Error("Deployed, but the contract's settings read back wrong. Do not use it.");
      }
      const out = { block: shipped.block, chainId: 97, shipped: shipped.address, token };
      const r = await fetch("/api/save-deployment", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(out) });
      if (!r.ok) throw new Error(`Deployed, but saving the addresses failed: ${await r.text()}`);
      localStorage.removeItem(KEY);
      setSaved(out);
    } catch (x) {
      const m = x instanceof Error ? x.message : String(x);
      setError(/User (rejected|denied)/.test(m) ? "You cancelled it in your wallet. Start again when ready." : m);
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="wrap setup">
      <h2>Deploy Shipped to BNB Chain testnet</h2>
      <p>Two transactions from your wallet, each approved in the wallet. Under 0.01 tBNB in gas. No key is typed on this page.</p>
      <ol>
        {STEPS.map((s, i) => (
          <li key={s} style={{ fontWeight: done > i ? 400 : busy && done === i ? 700 : 400, color: done > i ? "var(--open)" : undefined }}>
            {s} {done > i ? "· done" : busy && done === i ? "· waiting for your wallet" : ""}
          </li>
        ))}
      </ol>
      {!me ? (
        <button className="btn" onClick={connect}>Connect wallet</button>
      ) : saved ? (
        <div className="note ok">
          Deployed, checked and saved to app/src/deployments/97.json. Tell Claude it is done.
          <pre>{JSON.stringify(saved, null, 2)}</pre>
        </div>
      ) : (
        <button className="btn merge" disabled={busy} onClick={deploy}>
          {busy ? "Approve each transaction in your wallet…" : `Deploy from ${me.slice(0, 6)}…${me.slice(-4)}`}
        </button>
      )}
      {error && <p className="note err" role="alert" style={{ marginTop: 16 }}>{error}</p>}
    </div>
  );
}

createRoot(document.getElementById("root")!).render(
  <StrictMode>
    <Deploy />
  </StrictMode>,
);
