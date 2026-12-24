// node --test webapp/test
import { test } from "node:test";
import assert from "node:assert/strict";
import { checkTarget, relay } from "../api/p.js";

test("allows the Parliament hosts that need relaying", () => {
  assert.ok(checkTarget("https://hansard-api.parliament.uk/search/contributions/Spoken.json?x=1").target);
  assert.ok(checkTarget("https://interests-api.parliament.uk/api/v1/Interests?MemberId=1").target);
  assert.ok(checkTarget("https://members-api.parliament.uk/api/Members/172").target);
});

test("refuses anything else", () => {
  for (const bad of [
    "",
    "not a url",
    "http://hansard-api.parliament.uk/x",
    "https://evil.example.com/x",
    "https://hansard-api.parliament.uk.evil.com/x",
    "https://user:pw@hansard-api.parliament.uk/x",
    "https://hansard-api.parliament.uk:8443/x",
    "file:///etc/passwd",
  ]) {
    assert.ok(checkTarget(bad).error, bad);
  }
});

test("refuses a redirect from an allowed host", async (t) => {
  t.mock.method(globalThis, "fetch", async (_url, init) => {
    assert.equal(init.redirect, "manual");
    return new Response(null, { status: 302, headers: { location: "https://evil.example.com/" } });
  });
  const { status, body } = await relay("https://hansard-api.parliament.uk/x");
  assert.equal(status, 502);
  assert.match(body, /redirect/);
});
