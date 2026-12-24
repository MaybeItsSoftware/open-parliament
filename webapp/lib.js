// Shared by every view: fetching, escaping, dates.
import { withGlossary } from "./glossary.js";

export const MEMBERS = "https://members-api.parliament.uk/api";
export const VOTES = "https://commonsvotes-api.parliament.uk/data";
export const QUESTIONS = "https://questions-statements-api.parliament.uk/api";
export const HANSARD = "https://hansard-api.parliament.uk";
export const INTERESTS = "https://interests-api.parliament.uk/api/v1";
export const EDMS = "https://oralquestionsandmotions-api.parliament.uk";
// These hosts send no CORS headers, so the browser goes through our relay.
const RELAYED = ["hansard-api.", "interests-api.", "oralquestionsandmotions-api.", "bills-api.", "lordsvotes-api."];

const cache = new Map();

export const esc = (s) =>
  String(s ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c]);
export const gloss = (s) => withGlossary(String(s ?? ""), esc);
export const fmtDate = (iso) =>
  iso ? new Date(iso).toLocaleDateString("en-GB", { day: "numeric", month: "short", year: "numeric" }) : "";
export const fmtMoney = (n) =>
  n.toLocaleString("en-GB", { style: "currency", currency: "GBP", minimumFractionDigits: Number.isInteger(n) ? 0 : 2 });
export const count = (n, one, many = `${one}s`) => `${n.toLocaleString("en-GB")} ${n === 1 ? one : many}`;
export const qs = (o) =>
  new URLSearchParams(Object.entries(o).filter(([, v]) => v !== undefined && v !== null && v !== "")).toString();
export const stripTags = (s) => new DOMParser().parseFromString(String(s ?? ""), "text/html").body.textContent ?? "";

export async function getJson(url) {
  if (cache.has(url)) return cache.get(url);
  const relayed = RELAYED.some((h) => url.includes(`//${h}`));
  const p = fetch(relayed ? `/api/p?url=${encodeURIComponent(url)}` : url, { headers: { accept: "application/json" } })
    .then((r) => {
      if (!r.ok) throw new Error(`HTTP ${r.status}`);
      return r.json();
    })
    .catch((e) => {
      cache.delete(url);
      throw e;
    });
  cache.set(url, p);
  return p;
}

/** Fetches every URL, a few at a time, trying each twice. Any failure fails the lot. */
export async function getAll(urls, onProgress = () => {}, limit = 6) {
  const out = new Array(urls.length);
  let next = 0;
  let done = 0;
  const worker = async () => {
    while (next < urls.length) {
      const i = next++;
      out[i] = await getJson(urls[i]).catch(() => getJson(urls[i]));
      onProgress(++done, urls.length);
    }
  };
  await Promise.all(Array.from({ length: Math.min(limit, urls.length) }, worker));
  return out;
}

export function setTitle(t) {
  document.title = t ? `${t} · Open Parliament` : "Open Parliament";
}

export const loading = `<p class="muted loading">Loading…</p>`;
export const failed = (what) => `<p class="error">Couldn't load ${esc(what)}. Try again in a moment.</p>`;
