// node --test webapp/test
import { test } from "node:test";
import assert from "node:assert/strict";
import { checkTarget } from "../api/p.js";

test("allows the Parliament hosts that need relaying", () => {
  assert.ok(checkTarget("https://hansard-api.parliament.uk/search/contributions/Spoken.json?x=1").target);
  assert.ok(checkTarget("https://interests-api.parliament.uk/api/v1/Interests?MemberId=1").target);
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
