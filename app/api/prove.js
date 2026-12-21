// Vercel function: one real Primus attestation of PUBLIC GitHub data, bound to `recipient`
// (the wallet that will submit it). The Primus app secret lives only here.
//   POST /api/prove {"kind":"link","login":"octocat","recipient":"0x…"}
//   POST /api/prove {"kind":"pr","repo":"owner/name","number":42,"recipient":"0x…"}
// Both return the attestation as Primus gives it. The contract repeats every check.
import { createRequire } from "node:module";

const ATTESTOR = "0x5ed3176045f68617b0958a61ac1868875c98c14d";
const PROXY = "wss://api2.padolabs.org";
const BASE = "https://api.padolabs.org";
const API = "https://api.github.com";
// GitHub refuses requests without a User-Agent. Headers are not part of the signed request.
const HEADER = { Accept: "application/vnd.github+json", "User-Agent": "Shipped/0.1" };
const reveal = (pairs) => pairs.map(([keyName, parsePath]) => ({ keyName, parseType: "json", parsePath }));

// The exact requests and reveals the Shipped contract accepts. Keep in step with GitHubProof.sol.
export const LOGIN = /^[A-Za-z0-9](?:[A-Za-z0-9-]{0,38})$/;
export const REPO = /^[A-Za-z0-9-]{1,39}\/[A-Za-z0-9._-]{1,100}$/;
export const requests = {
  link: ({ login }) => ({
    request: { url: `${API}/users/${login}`, method: "GET", header: HEADER, body: "" },
    resolves: reveal([["login", "$.login"], ["id", "$.id"], ["bio", "$.bio"]]),
  }),
  pr: ({ repo, number }) => ({
    request: { url: `${API}/repos/${repo}/pulls/${number}`, method: "GET", header: HEADER, body: "" },
    resolves: reveal([["merged", "$.merged"], ["mergedAt", "$.merged_at"], ["author", "$.user.id"], ["repo", "$.base.repo.full_name"], ["base", "$.base.ref"]]),
  }),
};
const ADDRESS = /^0x[0-9a-fA-F]{40}$/;

/** Returns {kind, args} or a message saying what is wrong. */
export function parse(b) {
  if (!ADDRESS.test(b?.recipient ?? "")) return "Send a recipient: the 0x wallet that will submit the proof.";
  if (b.kind === "link") return LOGIN.test(b.login ?? "") ? { kind: "link", args: { login: b.login } } : "Send a GitHub username.";
  if (b.kind === "pr") {
    if (!REPO.test(b.repo ?? "")) return "Send a repository as owner/name.";
    if (!Number.isSafeInteger(b.number) || b.number < 1) return "Send a pull request number.";
    return { kind: "pr", args: { repo: b.repo, number: b.number } };
  }
  return 'Send kind "link" or "pr".';
}

// SDK 0.3.8 shipped pointing at Primus's TEST servers. Refuse unless every endpoint is production.
const origin = (u) => { try { const x = new URL(u); return `${x.protocol}//${x.host}`; } catch { return String(u); } };
function pin(obj, keys, want) {
  for (const k of keys) if (origin(obj?.[k]) !== want) throw new Error(`${k} is not production`);
}

let ready; // one initialised SDK per warm instance
async function sdk() {
  ready ??= (async () => {
    const env = createRequire(import.meta.url)("@primuslabs/zktls-core-sdk/dist/config/env.js");
    pin(env, ["PRIMUS_PROXY_URL", "PRIMUS_MPC_URL", "PROXY_URL"], PROXY);
    pin(env, ["BASE_SERVICE_URL", "BASEAPI"], BASE);
    if (String(env.PADO_ADDRESS).toLowerCase() !== ATTESTOR) throw new Error("unexpected attestor");
    const { default: primus } = await import("@primuslabs/zktls-core-sdk");
    const z = new primus.PrimusCoreTLS();
    await z.init(process.env.PRIMUS_APP_ID, process.env.PRIMUS_APP_SECRET, "wasm");
    pin(z.algoUrls, ["primusProxyUrl", "primusMpcUrl", "proxyUrl"], PROXY); // init() may swap them
    return z;
  })().catch((e) => { ready = undefined; throw e; });
  return ready;
}

/** One attestation. Throws with a readable message. */
export async function attest(kind, args, recipient) {
  const { request, resolves } = requests[kind](args);
  const z = await sdk();
  const r = z.generateRequestParams(request, resolves, { userAddress: recipient });
  r.setAttMode({ algorithmType: "proxytls" });
  const att = await z.startAttestation(r);
  if (att?.attestors?.[0]?.attestorAddr?.toLowerCase() !== ATTESTOR || att.request?.url !== request.url) {
    throw new Error("Primus returned a proof this app does not expect.");
  }
  return att;
}

// A small brake per warm instance, so one visitor cannot spend the project's Primus quota.
const recent = new Map();
function tooSoon(key) {
  const now = Date.now(), last = recent.get(key) ?? 0;
  if (now - last < 20_000) return true;
  recent.set(key, now);
  if (recent.size > 5000) recent.clear();
  return false;
}

export default async function handler(req, res) {
  if (req.method !== "POST") return res.status(405).json({ error: "Use POST." });
  let body;
  try { body = typeof req.body === "string" ? JSON.parse(req.body || "{}") : req.body ?? {}; }
  catch { return res.status(400).json({ error: "Send JSON." }); }
  const p = parse(body);
  if (typeof p === "string") return res.status(400).json({ error: p });
  const missing = ["PRIMUS_APP_ID", "PRIMUS_APP_SECRET"].filter((k) => !process.env[k]?.trim());
  if (missing.length) {
    // Names only, never values.
    return res.status(503).json({ error: `This deployment has no Primus project configured (missing ${missing.join(", ")}).` });
  }
  if (tooSoon(`${req.headers?.["x-forwarded-for"] ?? ""}|${body.recipient.toLowerCase()}`)) {
    return res.status(429).json({ error: "One proof every 20 seconds. Try again shortly." });
  }
  try {
    return res.status(200).json(await attest(p.kind, p.args, body.recipient));
  } catch (e) {
    const m = e instanceof Error ? e.message : typeof e === "object" ? JSON.stringify(e) : String(e);
    return res.status(502).json({ error: `Primus could not make the proof: ${m}` });
  }
}
