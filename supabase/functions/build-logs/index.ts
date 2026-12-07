// build-logs: turns the logged questions of quiet conversations into context
// logs (title, summary, keywords) for the Admin.
//   POST {} as an Admin (when Logs is opened) or with the service-role key
//   (chat-reply, after a reply). Returns {"built": <number of context logs>}.
//   POST {"topics": true} as an Admin (when Unanswered is opened) groups the
//   unanswered questions into suggested topics. Returns {"topics": <number of
//   topics added or extended>}. It writes no answers.
// A conversation is quiet after 10 minutes without a message. Only rows of
// interaction_logs are read, so personal messages never reach this function.
// Secrets: GEMINI_API_KEY (required), GEMINI_MODEL (optional).
import { createClient } from "npm:@supabase/supabase-js@2";
import {
  buildLogsPrompt,
  type LogItem,
  LOGS_PROMPT,
  LOGS_SCHEMA,
  parseContexts,
  type Previous,
} from "./logs.ts";
import {
  buildTopicsPrompt,
  type Candidates,
  parseTopics,
  TOPICS_PROMPT,
  TOPICS_SCHEMA,
} from "./topics.ts";

// Conversations per call; the rest wait for the next call.
const MAX_PER_CALL = 5;

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};

const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const admin = createClient(supabaseUrl, serviceKey);
const model = Deno.env.get("GEMINI_MODEL") ?? "gemini-3.5-flash-lite";

type Claim = {
  conversation_id: string;
  previous: Previous | null;
  logs: LogItem[];
};

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });
}

async function isAllowed(req: Request): Promise<boolean> {
  const authorization = req.headers.get("Authorization") ?? "";
  if (authorization === `Bearer ${serviceKey}`) return true;
  const asCaller = createClient(supabaseUrl, req.headers.get("apikey") ?? "", {
    global: { headers: { Authorization: authorization } },
  });
  const { data, error } = await asCaller.rpc("get_my_profile");
  return !error && (data as { role?: string } | null)?.role === "admin";
}

/** The JSON text Gemini returns, or "{}" when it refuses the content. */
async function ask(system: string, prompt: string, schema: unknown) {
  const res = await fetch(
    `https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent`,
    {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "x-goog-api-key": Deno.env.get("GEMINI_API_KEY")!,
      },
      body: JSON.stringify({
        systemInstruction: { parts: [{ text: system }] },
        contents: [{
          role: "user",
          parts: [{ text: prompt }],
        }],
        generationConfig: {
          responseMimeType: "application/json",
          responseSchema: schema,
          temperature: 0.2,
        },
      }),
    },
  );
  if (!res.ok) throw new Error(`Gemini ${res.status}: ${await res.text()}`);
  const body = await res.json();
  // Gemini will refuse it every time, so do not try again.
  const blocked = body.promptFeedback?.blockReason ||
    body.candidates?.[0]?.finishReason === "SAFETY";
  return blocked ? "{}" : (body.candidates?.[0]?.content?.parts ?? [])
    .map((part: { text?: string }) => part.text ?? "")
    .join("");
}

async function contextsFor({ logs, previous }: Claim) {
  const text = await ask(
    LOGS_PROMPT,
    buildLogsPrompt(logs, previous),
    LOGS_SCHEMA,
  );
  return parseContexts(text, logs, previous);
}

async function suggestTopics(): Promise<number> {
  const { data, error } = await admin.rpc("get_topic_candidates");
  if (error) throw error;
  const candidates = data as Candidates | null;
  if (!candidates) return 0;
  const text = await ask(
    TOPICS_PROMPT,
    buildTopicsPrompt(candidates),
    TOPICS_SCHEMA,
  );
  const { data: saved, error: saveError } = await admin.rpc(
    "save_topic_suggestions",
    {
      p_checked_ids: candidates.questions.map((q) => q.inquiry_id),
      p_topics: parseTopics(text, candidates),
    },
  );
  if (saveError) throw saveError;
  return saved;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  if (!await isAllowed(req)) return json({ error: "forbidden" }, 403);

  const request = await req.json().catch(() => null);
  if (request?.topics === true) {
    try {
      return json({ topics: await suggestTopics() });
    } catch (err) {
      console.error(err);
      return json({ error: "topics_failed" }, 502);
    }
  }

  let built = 0;
  try {
    for (let i = 0; i < MAX_PER_CALL; i++) {
      const { data, error } = await admin.rpc("claim_quiet_conversation");
      if (error) throw error;
      const claim = data as Claim | null;
      if (!claim) break;
      const { data: saved, error: saveError } = await admin.rpc(
        "save_context_logs",
        {
          p_conversation_id: claim.conversation_id,
          p_previous_id: claim.previous?.session_id ?? null,
          p_contexts: await contextsFor(claim),
        },
      );
      if (saveError) throw saveError;
      built += saved;
    }
  } catch (err) {
    // The claimed conversation is tried again after 10 minutes.
    console.error(err);
    return json({ error: "build_failed", built }, 502);
  }
  return json({ built });
});
