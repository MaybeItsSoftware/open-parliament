// Cloudflare Workers entry. Static files are served before this runs, so it
// only sees /api/p and paths that match no file.
import { relay } from "./api/p.js";

const json = (status, body, extra = {}) =>
  new Response(body, {
    status,
    headers: {
      "content-type": "application/json; charset=utf-8",
      "x-content-type-options": "nosniff",
      ...extra,
    },
  });

export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url);
    if (url.pathname !== "/api/p") return new Response("not found", { status: 404 });
    if (request.method !== "GET") return new Response(null, { status: 405, headers: { allow: "GET" } });

    const target = url.searchParams.get("url") ?? "";
    // Keyed on the target alone, so extra query parameters cannot split the cache.
    const key = new Request(`${url.origin}/api/p?url=${encodeURIComponent(target)}`);
    const hit = await caches.default.match(key);
    if (hit) return hit;

    try {
      const { status, body } = await relay(target);
      if (status !== 200) return json(status, body);
      const res = json(200, body, { "cache-control": "public, max-age=0, s-maxage=900" });
      ctx.waitUntil(caches.default.put(key, res.clone()));
      return res;
    } catch {
      return json(502, JSON.stringify({ error: "upstream failed" }));
    }
  },
};
