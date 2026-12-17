// Local preview: serves the static files and the /api/p relay. No dependencies.
// node webapp/dev-server.mjs  →  http://localhost:5178
import { createServer } from "node:http";
import { readFile } from "node:fs/promises";
import { extname, join, normalize } from "node:path";
import { fileURLToPath } from "node:url";
import handler from "./api/p.js";

const root = fileURLToPath(new URL(".", import.meta.url));
const port = Number(process.env.PORT ?? 5178);
const types = {
  ".html": "text/html; charset=utf-8",
  ".js": "text/javascript; charset=utf-8",
  ".css": "text/css; charset=utf-8",
  ".svg": "image/svg+xml",
  ".png": "image/png",
  ".json": "application/json",
};

createServer(async (req, res) => {
  const path = new URL(req.url, "http://x").pathname;
  if (path === "/api/p") return handler(req, res);
  const rel = normalize(path === "/" ? "/index.html" : path).replace(/^(\.\.[/\\])+/, "");
  if (rel.startsWith("/api/") || rel.endsWith(".mjs")) {
    res.statusCode = 404;
    return res.end();
  }
  try {
    const file = await readFile(join(root, rel));
    res.setHeader("content-type", types[extname(rel)] ?? "application/octet-stream");
    res.end(file);
  } catch {
    res.statusCode = 404;
    res.end("not found");
  }
}).listen(port, "127.0.0.1", () => console.log(`Open Parliament web: http://localhost:${port}`));
