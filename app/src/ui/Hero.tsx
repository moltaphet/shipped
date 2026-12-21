/** "3-day", "15-minute": the review window as an adjective. */
const span = (s: number) => (s >= 86400 ? `${Math.round(s / 86400)}-day` : s >= 3600 ? `${Math.round(s / 3600)}-hour` : `${Math.round(s / 60)}-minute`);

/** The first screen: the promise, and a real proof that backs it. */
export function Hero({ review }: { review: number }) {
  return (
    <>
      <section className="hero">
        <div>
          <h1>
            Paid on
            <br />
            merge<span className="dot">.</span>
          </h1>
          <p className="lead">
            Put money on a GitHub issue. When a pull request that fixes it is merged, the developer is paid on chain,
            with a Primus proof straight from GitHub. No platform holds the money and no one has to remember to pay.
          </p>
        </div>
        <Receipt />
      </section>
      <ol className="steps">
        <li>
          <h3>Post</h3>
          <p>A funder locks test dollars on an issue in any public repository.</p>
        </li>
        <li>
          <h3>Link</h3>
          <p>A developer puts their wallet in their GitHub bio once and proves it.</p>
        </li>
        <li>
          <h3>Merge</h3>
          <p>The maintainers merge the fix. Anyone submits a proof of the merge.</p>
        </li>
        <li>
          <h3>Paid</h3>
          <p>After a {span(review)} review window with no objection from the funder, it pays out.</p>
        </li>
      </ol>
    </>
  );
}

/** A real attestation made on 20 Dec 2026 (contracts/test/fixtures/pr-moltaphet-unbroken-6.json). */
function Receipt() {
  return (
    <figure className="receipt" style={{ margin: 0 }}>
      <div className="receipt-head">
        <span className="receipt-title">A real proof of a merge</span>
        <span className="pill paid">merged</span>
      </div>
      <dl>
        <dt>Request</dt>
        <dd>GET api.github.com/repos/moltaphet/unbroken/pulls/6</dd>
        <dt>Merged</dt>
        <dd>true, 20 Dec 2026 20:10:55 UTC</dd>
        <dt>Into</dt>
        <dd>moltaphet/unbroken, main</dd>
        <dt>Author</dt>
        <dd>GitHub user 205556403</dd>
        <dt>Signed by</dt>
        <dd>0x5Ed3…C14d, Primus production</dd>
      </dl>
      <figcaption className="receipt-foot">
        The contract checks this signature and rebuilds the URL itself, so a proof can only speak for the pull
        request it names.
      </figcaption>
    </figure>
  );
}
