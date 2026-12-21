// Real Primus proofs from /api/prove, shaped for the contract, plus the public GitHub reads
// the page uses for display. Nothing shown from GitHub here is trusted by the contract.
import type { Address, Hex } from "viem";

export type Attestation = ReturnType<typeof shape>;

function shape(j: any) {
  type Resolve = { keyName: string; parseType: string; parsePath: string };
  return {
    recipient: j.recipient as Address,
    request: { url: j.request.url as string, header: j.request.header as string, method: j.request.method as string, body: j.request.body as string },
    reponseResolve: (j.reponseResolve as Resolve[]).map((x) => ({ keyName: x.keyName, parseType: x.parseType, parsePath: x.parsePath })),
    data: j.data as string,
    attConditions: j.attConditions as string,
    timestamp: BigInt(j.timestamp),
    additionParams: j.additionParams as string,
    attestors: (j.attestors as { attestorAddr: Address; url: string }[]).map((a) => ({ attestorAddr: a.attestorAddr, url: a.url })),
    signatures: j.signatures as Hex[],
  };
}

async function prove(body: object): Promise<Attestation> {
  const r = await fetch("/api/prove", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(body) });
  const j = await r.json().catch(() => ({ error: `The proof service answered ${r.status}.` }));
  if (!r.ok) throw new Error(j.error ?? `The proof service answered ${r.status}.`);
  return shape(j);
}

/** About 10 to 20 seconds each. */
export const proveLink = (login: string, recipient: Address) => prove({ kind: "link", login, recipient });
export const provePull = (repo: string, number: number, recipient: Address) => prove({ kind: "pr", repo, number, recipient });

/** The revealed fields of a proof, for showing what was proven. */
export const revealed = (a: { data: string }): Record<string, string> => {
  try { return JSON.parse(a.data); } catch { return {}; }
};

// ---- display-only reads from GitHub's public API ---------------------------------------------

const gh = async (path: string) => {
  const r = await fetch(`https://api.github.com/${path}`, { headers: { Accept: "application/vnd.github+json" } });
  if (r.status === 404) throw new Error("GitHub has no such repository, issue or user.");
  if (r.status === 403 || r.status === 429) throw new Error("GitHub's public rate limit is used up for now. Try again later.");
  if (!r.ok) throw new Error(`GitHub answered ${r.status}.`);
  return r.json();
};

export type Repo = { fullName: string; defaultBranch: string };
export async function repoInfo(repo: string): Promise<Repo> {
  const j = await gh(`repos/${repo}`);
  return { fullName: j.full_name, defaultBranch: j.default_branch };
}

export type Issue = { title: string; state: string; url: string };
const issues = new Map<string, Promise<Issue>>();
export function issueInfo(repo: string, n: number): Promise<Issue> {
  const k = `${repo}#${n}`;
  if (!issues.has(k)) {
    const p = gh(`repos/${repo}/issues/${n}`).then((j) => ({ title: j.title as string, state: j.state as string, url: j.html_url as string }));
    p.catch(() => issues.delete(k));
    issues.set(k, p);
  }
  return issues.get(k)!;
}

export async function userId(login: string): Promise<{ id: number; login: string; bio: string | null }> {
  const j = await gh(`users/${login}`);
  return { id: j.id, login: j.login, bio: j.bio };
}

export const LOGIN = /^[A-Za-z0-9](?:[A-Za-z0-9-]{0,38})$/;
export const REPO = /^[A-Za-z0-9-]{1,39}\/[A-Za-z0-9._-]{1,100}$/;
