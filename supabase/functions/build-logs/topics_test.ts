// Run: deno test supabase/functions/build-logs/   or   node --test supabase/functions/build-logs/topics_test.ts
import { test } from "node:test";
import assert from "node:assert/strict";
import { buildTopicsPrompt, parseTopics } from "./topics.ts";

const candidates = {
  topics: [{ suggestion_id: "t1", title: "Gym hours" }],
  questions: ["Where is the registrar?", "Saan ang registrar?", "Is the gym open?"]
    .map((question, i) => ({ inquiry_id: `q${i + 1}`, question })),
};
const parse = (topics: unknown) =>
  parseTopics(JSON.stringify({ topics }), candidates);

test("two matching questions become a new topic", () => {
  assert.deepEqual(
    parse([{ title: " Registrar  location ", open_topic: 0, items: [1, 2] }]),
    [{ suggestion_id: null, title: "Registrar location", inquiry_ids: ["q1", "q2"] }],
  );
});

test("one question is enough only for an open topic, which keeps its title", () => {
  assert.deepEqual(parse([{ title: "Gym", open_topic: 0, items: [3] }]), []);
  assert.deepEqual(parse([{ title: "Other", open_topic: 1, items: [3] }]), [
    { suggestion_id: "t1", title: "Gym hours", inquiry_ids: ["q3"] },
  ]);
});

test("a question is used once, and unknown numbers are ignored", () => {
  const out = parse([
    { title: "A", open_topic: 9, items: [1, 1, 2, 99] },
    { title: "B", open_topic: 0, items: [2, 3] },
  ]);
  assert.deepEqual(out.map((t) => t.inquiry_ids), [["q1", "q2"]]);
});

test("a refused or odd reply gives no topics", () => {
  assert.deepEqual(parseTopics("{}", candidates), []);
  assert.deepEqual(parse([null, { items: "x" }]), []);
});

test("prompt numbers the open topics and the questions", () => {
  const prompt = buildTopicsPrompt(candidates);
  assert.match(prompt, /1\. Gym hours/);
  assert.match(prompt, /2\. Saan ang registrar\?/);
});
