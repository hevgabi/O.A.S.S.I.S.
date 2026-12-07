// Run: node --test supabase/functions/ingest-document/
import { test } from "node:test";
import assert from "node:assert/strict";
import {
  decodeText,
  MAX_ENTRIES,
  parseEntries,
  splitCsv,
  splitHtml,
  splitText,
  tidyHtml,
  typeFor,
} from "./extract.ts";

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
  assert.equal(typeFor("Schedule.CSV"), "text/csv");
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

test("a CSV is split between rows and repeats its top rows", () => {
  const rows = Array.from({ length: 40 }, (_, i) => `BSIT-${i},Mon,"Room\n${i}"`);
  const parts = splitCsv(["Section,Day,Room", ",,", ...rows].join("\r\n"), 200);
  assert.ok(parts.length > 1);
  assert.ok(parts.every((p) => p.includes("Section,Day,Room")));
  assert.ok(!parts[0].includes(",,"));
  const body = parts.map((p) => p.split("[The table continues here.]\n").pop());
  assert.equal(body.join("\n"), ["Section,Day,Room", ...rows].join("\n"));
  assert.deepEqual(splitCsv('a,5" pipe\nb,c'), ['a,5" pipe\nb,c']);
  assert.deepEqual(splitCsv(",,\n,,"), []);
});

test("text saved by Excel keeps its letters", () => {
  assert.equal(decodeText(new TextEncoder().encode("Piña")), "Piña");
  assert.equal(decodeText(new Uint8Array([0x50, 0xf1])), "Pñ");
});

test("DOCX tables keep rows and repeat the header when cut", () => {
  const row = (a: string, b: string) =>
    `<tr><td><p>${a}</p></td><td><p>${b}</p><p>x</p></td></tr>`;
  const html = tidyHtml(
    `<p>Intro</p><table>${row("Day", "Room")}` +
      Array.from({ length: 20 }, (_, i) => row(`D${i}`, `R${i}`)).join("") +
      "</table><p>" + "End ".repeat(100) + "</p>",
  );
  assert.ok(html.includes("<tr><td>D3</td><td>R3<br />x</td></tr>\n"));
  const parts = splitHtml(html, 400);
  for (const p of parts.filter((p) => /<td>D\d/.test(p))) {
    assert.ok(p.includes("<td>Day</td>"));
  }
  assert.ok(!parts[parts.length - 1].includes("<td>Day</td>"));
});

test("a group cut in two keeps its own label", () => {
  const csv = "Section,Day\nA,Mon\nB,Tue\n,Wed\n,Thu\n,Fri\n,Sat";
  const last = splitCsv(csv, 30).pop() ?? "";
  assert.match(last, /label of their own\.\]\nB,Tue\n/);
  const row = (s: string, d: string) => `<tr>${s}<td>${d}</td></tr>`;
  const html = tidyHtml(
    `<table>${row("<td>Section</td>", "Day")}${row("<td>A</td>", "Mon")}` +
      row('<td rowspan="9">B</td>', "Tue") +
      Array.from({ length: 8 }, (_, i) => row("", `D${i}`)).join("") + "</table>",
  );
  const parts = splitHtml(html, 130);
  assert.ok(parts.length > 2);
  assert.match(parts[parts.length - 1], /own\.\]\n<tr><td rowspan="9">B</);
});
