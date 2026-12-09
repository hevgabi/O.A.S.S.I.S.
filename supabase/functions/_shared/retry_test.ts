// Run: node --experimental-strip-types --test supabase/functions/_shared/retry_test.ts
import { test } from "node:test";
import assert from "node:assert/strict";
import { fetchGemini, retryDelayMs } from "./retry.ts";

test("a busy Gemini is retried with growing waits, then given up", () => {
  assert.equal(retryDelayMs(503, 0, "", 4000), 1000);
  assert.equal(retryDelayMs(503, 1, "", 4000), 2000);
  assert.equal(retryDelayMs(500, 2, "", 3000), null); // 4 s is over the limit
  assert.equal(retryDelayMs(503, 2, "", 30_000), 4000);
  assert.equal(retryDelayMs(503, 3, "", 30_000), null);
});

test("a quota error waits as long as Gemini says, within the limit", () => {
  const body = "Quota exceeded. Please retry in 28.98s.";
  assert.equal(retryDelayMs(429, 0, body, 30_000), 28_980);
  assert.equal(retryDelayMs(429, 0, body, 4000), null);
  assert.equal(retryDelayMs(429, 0, "no hint", 4000), 1000);
});

test("other errors are not retried", () => {
  assert.equal(retryDelayMs(400, 0, "", 30_000), null);
  assert.equal(retryDelayMs(403, 0, "", 30_000), null);
});

test("fetchGemini retries a 503 and returns the next good response", async () => {
  const replies = [new Response("busy", { status: 503 }), new Response("{}")];
  const original = globalThis.fetch;
  globalThis.fetch = () => Promise.resolve(replies.shift()!);
  try {
    const res = await fetchGemini("https://x", { method: "POST" }, 4000);
    assert.equal(res.status, 200);
    assert.equal(replies.length, 0);
  } finally {
    globalThis.fetch = original;
  }
});

test("fetchGemini throws the error text when it gives up", async () => {
  const original = globalThis.fetch;
  globalThis.fetch = () => Promise.resolve(new Response("bad", { status: 400 }));
  try {
    await assert.rejects(
      fetchGemini("https://x", { method: "POST" }, 4000),
      /Gemini 400: bad/,
    );
  } finally {
    globalThis.fetch = original;
  }
});
