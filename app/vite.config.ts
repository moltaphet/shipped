import { defineConfig, type Plugin } from "vite";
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

export default defineConfig({ plugins: [react(), api()], server: { port: 5173 } });
