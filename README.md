# Shipped

Bounties on GitHub issues, paid on chain when the pull request is merged. Proofs come from
GitHub's public API through Primus zkTLS, so no platform holds the money or decides who is paid.

**Try it:** https://shipped-vert.vercel.app (BNB Smart Chain testnet, test dollars).

1. **Post.** A funder locks test dollars on an issue in any public repository.
2. **Link.** A developer puts their wallet address in their GitHub bio and submits a Primus proof
   of their profile. The contract checks that the bio contains the caller's address and records
   the account's numeric id (it survives a rename).
3. **Merge.** Once a pull request by a linked account is merged, anyone submits a Primus proof of
   `GET api.github.com/repos/{repo}/pulls/{n}`. The contract rebuilds that URL itself and checks
   merged, merge time (after the bounty was posted), base repository, base branch and author id.
4. **Paid.** The funder has a review window to reject a merge that does not fix the issue. If
   they don't, anyone releases the payment to the author's linked wallet.

## What is proven and what is not

- Proven: who authored the pull request, that it was merged, when, and into which repository and
  branch, signed by Primus's production attestor. A real attestation of
  `moltaphet/unbroken` PR #6 is in `contracts/test/fixtures` and drives a full claim in the tests.
- Not proven: that the pull request fixes the issue. The review window covers that, which means a
  funder who rejects every claim can refund after the deadline. Rejections are public on chain.
- GitHub allows 60 unauthenticated API requests an hour per IP. Proofs go out through Primus, so
  heavy use could hit that limit.
- Not audited. Test dollars only.

## On BNB Smart Chain testnet

| Contract | Address |
|---|---|
| Shipped | `0x2a5801bb0272aa0233fb9b3138bd8104437a4152` |
| tUSD (test dollars) | `0xfba5684b88117ed9b01e18f58fcfdb5870d94742` |

Trusts the Primus production attestor `0x5Ed3176045F68617B0958a61ac1868875C98C14d`. The review
window is 15 minutes on testnet so a whole bounty can be seen through; the design uses days.
Deployed from a browser wallet with `app/deploy.html` (served by the dev server only), which reads
the settings back from chain before saving `app/src/deployments/97.json`.

## Layout

| Path | What |
|---|---|
| `contracts/src/GitHubProof.sol` | checks Primus attestations of the two GitHub reads |
| `contracts/src/Shipped.sol` | linking, bounties, claims, review, payment, refunds |
| `contracts/src/demo/` | a test dollar, and `LocalShipped` (local only: links without a proof) |
| `app/api/prove.js` | the proof service: holds the Primus secret, pins production endpoints |
| `app/` | the web app |

## Run it locally

```bash
cd contracts && forge test
```

The local chain is dated before the merge you want to claim, because a merge only counts for a
bounty posted before it:

```bash
anvil --timestamp 1797700000 --port 8546
```

```bash
cd contracts && forge script script/Local.s.sol --rpc-url http://127.0.0.1:8546 --broadcast
```

```bash
cd app && npm install && node --env-file=<file with PRIMUS_APP_ID and PRIMUS_APP_SECRET> node_modules/vite/bin/vite.js --port 5180
```

Proofs are real Primus proofs even locally. Only linking has a local shortcut.

MIT licensed.
