// Run: node --test supabase/functions/ingest-document/
import { test } from "node:test";
import assert from "node:assert/strict";
import { MAX_ENTRIES, parseEntries, splitText, typeFor } from "./extract.ts";

test("entries are trimmed, capped and checked", () => {
  const entries = parseEntries(JSON.stringify({
    entries: [
      { title: " Registrar ", content: " Ground floor. ", category: "registrar", office: " Registrar " },
      { title: "x".repeat(300), content: "ok", category: "made-up", office: "" },
      { title: "", content: "no title", category: "general" },
      { title: "no content", content: "  ", category: "general" },
    ],
  }));
  assert.deepEqual(entries[0], {
    title: "Registrar",
    content: "Ground floor.",
    category: "registrar",
    office: "Registrar",
  });
  assert.equal(entries[1].title.length, 200);
  assert.equal(entries[1].category, "general");
  assert.equal(entries[1].office, null);
  assert.equal(entries.length, 2);
});

test("output is capped and bad JSON throws", () => {
  const many = Array.from({ length: 100 }, (_, i) => ({
    title: `t${i}`,
    content: "c",
    category: "general",
  }));
  assert.equal(parseEntries(JSON.stringify({ entries: many })).length, MAX_ENTRIES);
  assert.deepEqual(parseEntries("{}"), []);
  assert.throws(() => parseEntries("not json"));
});

test("only supported file types are accepted", () => {
  assert.equal(typeFor("Handbook.PDF"), "application/pdf");
  assert.match(typeFor("memo.docx") ?? "", /wordprocessingml/);
  assert.equal(typeFor("notes.txt"), "text/plain");
  assert.equal(typeFor("photo.png"), null);
  assert.equal(typeFor("noext"), null);
});

test("text is split at paragraph ends and never over the limit", () => {
  const para = "a".repeat(30);
  const text = Array.from({ length: 10 }, () => para).join("\n\n");
  const parts = splitText(text, 100);
  assert.ok(parts.every((p) => p.length <= 100));
  assert.equal(parts.join("").replace(/\s/g, ""), text.replace(/\s/g, ""));
  assert.ok(parts[0].endsWith("a"));
  assert.deepEqual(splitText("  short  ", 100), ["short"]);
  assert.deepEqual(splitText("", 100), []);
  assert.equal(splitText("x".repeat(250), 100).length, 3);
});
