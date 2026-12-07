// Runs the evaluation questions against the live chat-reply visitor endpoint.
//   node supabase/evals/run_evals.mjs
// Reads SUPABASE_URL and SUPABASE_ANON_KEY from env.json (git-ignored).
// Each question is logged like a real Visitor question (except personal ones,
// which are never logged), and fallbacks appear
// in Unanswered Inquiries. Repeat runs may be served from the response cache.
import { readFileSync } from "node:fs";

const env = JSON.parse(readFileSync("env.json", "utf8"));
const cases = JSON.parse(
  readFileSync(new URL("./cases.json", import.meta.url), "utf8"),
);
const url = `${env.SUPABASE_URL}/functions/v1/chat-reply`;

const sleep = (ms) => new Promise((done) => setTimeout(done, ms));

function ask(question) {
  return fetch(url, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      Authorization: `Bearer ${env.SUPABASE_ANON_KEY}`,
      apikey: env.SUPABASE_ANON_KEY,
    },
    body: JSON.stringify({ message: question }),
  });
}

let passed = 0;
for (const c of cases) {
  // Visitors share a 20-per-minute limit; stay under it and wait it out.
  let res = await ask(c.question);
  if (res.status === 429) {
    await sleep(60_000);
    res = await ask(c.question);
  }
  await sleep(3_500);
  const body = await res.json();
  const problems = [];
  if (!res.ok) problems.push(`HTTP ${res.status}`);
  if ((c.expect === "fallback") === body.answered) {
    problems.push(`expected ${c.expect}`);
  }
  if (c.mustMatch && !new RegExp(c.mustMatch, "i").test(body.answer ?? "")) {
    problems.push(`missing /${c.mustMatch}/`);
  }
  if (c.mustNotMatch && new RegExp(c.mustNotMatch, "i").test(body.answer ?? "")) {
    problems.push(`contains /${c.mustNotMatch}/`);
  }
  if (problems.length === 0) passed++;
  console.log(
    `${problems.length ? "FAIL" : "PASS"}  ${c.question}  (${c.why})` +
      (problems.length ? `\n      ${problems.join("; ")}\n      answer: ${body.answer}` : ""),
  );
}
console.log(`\n${passed}/${cases.length} passed`);
process.exitCode = passed === cases.length ? 0 : 1;
