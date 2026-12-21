import { useState, type ReactNode } from "react";

export type Status = { kind: "busy" | "ok" | "err"; text: string } | null;

/** Runs `fn`, showing progress and a plain-language result. */
export function useTask() {
  const [status, setStatus] = useState<Status>(null);
  const busy = status?.kind === "busy";
  /** `fn` gets `say`, to update the progress note as it goes (for example while a wallet waits). */
  async function run(label: string, fn: (say: (text: string) => void) => Promise<string | void>) {
    setStatus({ kind: "busy", text: label });
    const say = (text: string) => setStatus({ kind: "busy", text });
    try {
      const done = await fn(say);
      setStatus(done ? { kind: "ok", text: done } : null);
    } catch (e) {
      setStatus({ kind: "err", text: e instanceof Error ? e.message : String(e) });
    }
  }
  return { status, busy, run, clear: () => setStatus(null) };
}

export function Note({ status }: { status: Status }) {
  if (!status) return null;
  return (
    <div className={`note ${status.kind}`} role={status.kind === "err" ? "alert" : "status"}>
      {status.text}
    </div>
  );
}

export function Mark() {
  // Two branches meeting: the merge.
  return (
    <svg width="26" height="26" viewBox="0 0 26 26" aria-hidden="true">
      <circle cx="7" cy="5" r="3" fill="none" stroke="var(--ink)" strokeWidth="2" />
      <circle cx="7" cy="21" r="3" fill="var(--merged)" />
      <circle cx="20" cy="11" r="3" fill="none" stroke="var(--ink)" strokeWidth="2" />
      <path d="M7 8v10M20 14c0 4-4 6-10.5 6.5" fill="none" stroke="var(--ink)" strokeWidth="2" strokeLinecap="round" />
    </svg>
  );
}

export function Proven({ title, fields }: { title: ReactNode; fields: Record<string, ReactNode> }) {
  return (
    <div className="proven">
      <strong>{title}</strong>
      <dl>
        {Object.entries(fields).map(([k, v]) => (
          <div key={k} style={{ display: "contents" }}>
            <dt>{k}</dt>
            <dd>{v}</dd>
          </div>
        ))}
      </dl>
    </div>
  );
}

export function timeLeft(seconds: number) {
  if (seconds <= 0) return "now";
  const d = Math.floor(seconds / 86400), h = Math.floor((seconds % 86400) / 3600), m = Math.ceil((seconds % 3600) / 60);
  if (d) return `${d} day${d > 1 ? "s" : ""}${h ? ` ${h} h` : ""}`;
  if (h) return `${h} h ${m} min`;
  return `${m} min`;
}

export const dateOf = (s: number) =>
  new Date(s * 1000).toLocaleString("en-GB", { day: "numeric", month: "short", year: "numeric", hour: "2-digit", minute: "2-digit", timeZone: "UTC" }) + " UTC";
