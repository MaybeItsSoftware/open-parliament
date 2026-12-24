// Read-only relay for the UK Parliament APIs that send no CORS headers.
// GET /api/p?url=<encoded https URL>. The default export is the Node handler
// (Vercel, dev-server.mjs); worker.js uses relay() on Cloudflare.
// Only GET, only the hosts below, only JSON back. Everything else is refused.

export const ALLOWED_HOSTS = new Set([
  "hansard-api.parliament.uk",
  "interests-api.parliament.uk",
  "oralquestionsandmotions-api.parliament.uk",
  "bills-api.parliament.uk",
  "lordsvotes-api.parliament.uk",
  // These normally allow direct calls; relayed only when a reply lacks its CORS header.
  "members-api.parliament.uk",
  "commonsvotes-api.parliament.uk",
  "questions-statements-api.parliament.uk",
]);

const MAX_BYTES = 2_000_000;

export function checkTarget(raw) {
  let target;
  try {
    target = new URL(raw);
  } catch {
    return { error: "bad url" };
  }
  if (target.protocol !== "https:") return { error: "https only" };
  if (!ALLOWED_HOSTS.has(target.hostname)) return { error: "host not allowed" };
  if (target.username || target.password || target.port) return { error: "bad url" };
  return { target };
}

export async function relay(raw) {
  const { target, error } = checkTarget(raw);
  if (error) return { status: 400, body: JSON.stringify({ error }) };
  const upstream = await fetch(target, {
    headers: {
      accept: "application/json",
      "user-agent": "OpenParliamentWeb/0.1 (+https://github.com/MaybeItsSoftware/open-parliament)",
    },
    // Cloudflare Workers has no redirect: "error", so redirects are refused below.
    redirect: "manual",
    signal: AbortSignal.timeout(20_000),
  });
  if (upstream.type === "opaqueredirect" || (upstream.status >= 300 && upstream.status < 400)) {
    return { status: 502, body: JSON.stringify({ error: "unexpected redirect" }) };
  }
  const text = await upstream.text();
  if (text.length > MAX_BYTES) return { status: 502, body: JSON.stringify({ error: "too large" }) };
  return { status: upstream.status, body: text };
}

export default async function handler(req, res) {
  if (req.method !== "GET") {
    res.statusCode = 405;
    return res.end();
  }
  const raw = new URL(req.url, "http://x").searchParams.get("url") ?? "";
  try {
    const { status, body } = await relay(raw);
    res.statusCode = status;
    res.setHeader("content-type", "application/json; charset=utf-8");
    if (status === 200) res.setHeader("cache-control", "public, s-maxage=900, stale-while-revalidate=3600");
    res.end(body);
  } catch {
    res.statusCode = 502;
    res.setHeader("content-type", "application/json; charset=utf-8");
    res.end(JSON.stringify({ error: "upstream failed" }));
  }
}
