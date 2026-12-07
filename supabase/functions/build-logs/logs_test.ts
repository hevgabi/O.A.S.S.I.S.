// Run: deno test supabase/functions/build-logs/   or   node --test supabase/functions/build-logs/logs_test.ts
import { test } from "node:test";
import assert from "node:assert/strict";
import { buildLogsPrompt, parseContexts, type Previous } from "./logs.ts";

const logs = [
  { log_id: "a", question: "When is the class schedule out?", answer: "Monday." },
  { log_id: "b", question: "Where do I see it?", answer: null },
  { log_id: "c", question: "How do I enroll?", answer: "Go to the Registrar." },
];
const previous: Previous = {
  session_id: "s",
  title: "Class schedule",
  summary: null,
  keywords: ["schedule"],
};
const context = (title: string, items: number[], continues = false) => ({
  title,
  summary: "S",
  keywords: ["Schedule", "schedule", " "],
  items,
  continues,
});
const parse = (contexts: unknown, before: Previous | null = null) =>
  parseContexts(JSON.stringify({ contexts }), logs, before);

test("two topics become two logs", () => {
  const out = parse([context("Class schedule", [1, 2]), context("Enrollment", [3])]);
  assert.deepEqual(out.map((c) => c.log_ids), [["a", "b"], ["c"]]);
  assert.deepEqual(out[0].keywords, ["schedule"]);
});

test("every question is used once", () => {
  const out = parse([context("Class schedule", [1, 9]), context("Enrollment", [1, 3])]);
  assert.deepEqual(out.map((c) => c.log_ids), [["a", "b"], ["c"]]);
});

test("a left out first question joins the next topic", () => {
  const out = parse([context("Enrollment", [3]), context("Class schedule", [2])]);
  assert.deepEqual(out.map((c) => c.log_ids), [["c"], ["a", "b"]]);
});

test("only one log continues, and only when there is a previous one", () => {
  const raw = [context("A", [1], true), context("B", [2, 3], true)];
  assert.deepEqual(parse(raw).map((c) => c.continues), [false, false]);
  assert.deepEqual(parse(raw, previous).map((c) => c.continues), [true, false]);
});

test("no usable output keeps the questions in one log", () => {
  const out = parse([]);
  assert.equal(out.length, 1);
  assert.equal(out[0].title, "When is the class schedule out?");
  assert.deepEqual(out[0].log_ids, ["a", "b", "c"]);
});

test("long text is cut to fit the database", () => {
  const [c] = parse([{ ...context("x".repeat(300), [1, 2, 3]), summary: "y".repeat(900) }]);
  assert.ok(c.title.length <= 120 && c.summary.length <= 500);
});

test("prompt numbers the questions and shows the previous log", () => {
  const prompt = buildLogsPrompt(logs, previous);
  assert.match(prompt, /title: Class schedule/);
  assert.match(prompt, /2\. Student: Where do I see it\?\n {3}OASSIS: \(reply not kept\)/);
});
