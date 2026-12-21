// Makes one real attestation from the command line and saves it, for contract tests.
//   node --env-file=<file with PRIMUS_APP_ID, PRIMUS_APP_SECRET> scripts/prove.mjs pr owner/name 42 0xRecipient
//   node --env-file=… scripts/prove.mjs link octocat 0xRecipient
import { mkdirSync, writeFileSync } from "node:fs";
import { parse, attest } from "../api/prove.js";

const [kind, a, b, c] = process.argv.slice(2);
const body = kind === "pr" ? { kind, repo: a, number: Number(b), recipient: c } : { kind, login: a, recipient: b };
const p = parse(body);
if (typeof p === "string") throw new Error(p);
const t = Date.now();
const att = await attest(p.kind, p.args, body.recipient);
const name = kind === "pr" ? `pr-${a.replace("/", "-")}-${b}` : `link-${a}`;
mkdirSync(new URL("../../contracts/test/fixtures/", import.meta.url), { recursive: true });
writeFileSync(new URL(`../../contracts/test/fixtures/${name}.json`, import.meta.url), JSON.stringify(att, null, 2) + "\n");
console.log(`${(Date.now() - t) / 1000}s ${name}`);
console.log("data", att.data);
process.exit(0);
