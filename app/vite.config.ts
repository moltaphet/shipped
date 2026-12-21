import { defineConfig, type Plugin } from "vite";
import { writeFileSync } from "node:fs";
import react from "@vitejs/plugin-react";

/** Dev only: serves api/prove.js the way Vercel does, with PRIMUS_* taken from the shell. */
const api = (): Plugin => ({
  name: "local-api",
  configureServer(server) {
    server.middlewares.use("/api/prove", async (req, res) => {
      let raw = "";
      for await (const c of req) raw += c;
      const { default: handler } = await import("./api/prove.js");
      const out = {
        status(c: number) { res.statusCode = c; return out; },
        json(b: unknown) { res.setHeader("Content-Type", "application/json"); res.end(JSON.stringify(b)); },
      };
      await handler({ method: req.method, headers: req.headers, body: raw }, out);
    });
  },
});

/** Dev only: the /deploy.html page saves the testnet addresses here. Accepts nothing but addresses. */
const save = (): Plugin => ({
  name: "save-deployment",
  configureServer(server) {
    server.middlewares.use("/api/save-deployment", async (req, res) => {
      let raw = "";
      for await (const c of req) raw += c;
      try {
        const j = JSON.parse(raw);
        const addr = /^0x[0-9a-fA-F]{40}$/;
        if (j.chainId !== 97 || !Number.isInteger(j.block) || !addr.test(j.shipped) || !addr.test(j.token)) throw new Error("bad deployment");
        const out = { block: j.block, chainId: 97, shipped: j.shipped, token: j.token };
        writeFileSync(new URL("./src/deployments/97.json", import.meta.url), JSON.stringify(out, null, 2) + "\n");
        res.end("saved");
      } catch (e) {
        res.statusCode = 400;
        res.end(String(e));
      }
    });
  },
});

export default defineConfig({ plugins: [react(), api(), save()], server: { port: 5173 } });
