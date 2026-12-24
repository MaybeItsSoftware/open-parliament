import { test } from "node:test";
import assert from "node:assert/strict";
import { getAll, getJson } from "../lib.js";

const ok = (v) => new Response(JSON.stringify(v), { status: 200 });

test("falls back to the relay when a Parliament reply is blocked for lacking CORS", async (t) => {
  const calls = [];
  t.mock.method(globalThis, "fetch", async (url) => {
    calls.push(url);
    if (url.startsWith("https:")) throw new TypeError("Failed to fetch");
    return ok({ via: "relay" });
  });
  assert.deepEqual(await getJson("https://members-api.parliament.uk/api/Members/1"), { via: "relay" });
  assert.equal(calls[1], `/api/p?url=${encodeURIComponent("https://members-api.parliament.uk/api/Members/1")}`);
});

test("does not relay other sites, or retry a real HTTP error through the relay", async (t) => {
  let n = 0;
  t.mock.method(globalThis, "fetch", async (url) => {
    n++;
    if (url.includes("postcodes")) throw new TypeError("Failed to fetch");
    return new Response("", { status: 404 });
  });
  await assert.rejects(getJson("https://api.postcodes.io/postcodes/X"), TypeError);
  await assert.rejects(getJson("https://members-api.parliament.uk/api/Members/2"), /HTTP 404/);
  assert.equal(n, 2);
});

test("getAll keeps order, retries once, and fails whole if a page can't be had", async (t) => {
  const tries = {};
  t.mock.method(globalThis, "fetch", async (url) => {
    tries[url] = (tries[url] ?? 0) + 1;
    if (url === "b" && tries.b === 1) return new Response("", { status: 503 });
    if (url === "dead") return new Response("", { status: 503 });
    return ok(url);
  });
  assert.deepEqual(await getAll(["a", "b", "c"]), ["a", "b", "c"]);
  await assert.rejects(getAll(["a", "dead"]), /HTTP 503/);
  assert.equal(tries.dead, 2);
});
