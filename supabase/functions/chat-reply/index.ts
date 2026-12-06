// chat-reply: answers a Student or Visitor message from published knowledge
// using Gemini.
//   Student: POST {"message_id": "<uuid>"} with the Student's session. Saves the
//            OASSIS reply (and the unanswered inquiry, if any) and returns
//            {"message": <messages row>}.
//   Visitor: POST {"message": "<text>", "history"?: [{role, content}]}. Nothing is stored except the question
//            log; returns {"answer", "answered", "sources"}.
// Retrieval is hybrid (Gemini embeddings + keyword, see match_knowledge);
// first questions are cached per knowledge version; every reply leaves a
// reply_traces row.
// Secrets: GEMINI_API_KEY (required), GEMINI_MODEL (optional).
import { createClient } from "npm:@supabase/supabase-js@2";
import {
  buildPrompt,
  cleanHistory,
  type KnowledgeEntry,
  parseReply,
  PROMPT_VERSION,
  SYSTEM_PROMPT,
  type Turn,
} from "./reply.ts";

const ERROR_REPLY =
  "Sorry, I can't answer right now because of a technical problem. " +
  "Please try again in a moment.";
const SLOW_DOWN_REPLY =
  "You're sending messages too fast. Please wait a minute, then try again.";

// Per minute. A student is limited per conversation; visitors share one cap.
const STUDENT_PER_MINUTE = 6;
const VISITOR_PER_MINUTE = 20;

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};

const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
const admin = createClient(
  supabaseUrl,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
);
const model = Deno.env.get("GEMINI_MODEL") ?? "gemini-3.5-flash-lite";

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });
}

declare const EdgeRuntime: { waitUntil(promise: Promise<unknown>): void };

/** Runs a write after the response is sent, without failing the reply. */
function background(task: PromiseLike<{ error: unknown }>, label: string) {
  EdgeRuntime.waitUntil(
    Promise.resolve(task).then(({ error }) => {
      if (error) console.error(label, error);
    }),
  );
}

const EMBED_MODEL = "gemini-embedding-001";
const GEMINI = "https://generativelanguage.googleapis.com/v1beta/models";

type Generated = {
  answered: boolean;
  answer: string;
  sources: string[];
  sourceIds: string[];
  method: "llm" | "cache";
  retrievedIds: string[];
  inputTokens?: number;
  outputTokens?: number;
};

async function gemini(path: string, body: unknown) {
  const res = await fetch(`${GEMINI}/${path}`, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      "x-goog-api-key": Deno.env.get("GEMINI_API_KEY")!,
    },
    body: JSON.stringify(body),
  });
  if (!res.ok) throw new Error(`Gemini ${res.status}: ${await res.text()}`);
  return await res.json();
}

async function embed(texts: string[], taskType: string): Promise<number[][]> {
  const body = await gemini(`${EMBED_MODEL}:batchEmbedContents`, {
    requests: texts.map((text) => ({
      model: `models/${EMBED_MODEL}`,
      content: { parts: [{ text }] },
      taskType,
      outputDimensionality: 768,
    })),
  });
  return body.embeddings.map((e: { values: number[] }) => e.values);
}

/** Embeds published entries that are new or edited since their last embedding. */
async function refreshEmbeddings() {
  const { data, error } = await admin.rpc("entries_needing_embedding", {
    p_limit: 50,
  });
  if (error) throw error;
  const stale = data as KnowledgeEntry[];
  if (stale.length === 0) return;
  const vectors = await embed(
    stale.map((e) => [e.title, e.office, e.content].filter(Boolean).join("\n")),
    "RETRIEVAL_DOCUMENT",
  );
  const { error: saveError } = await admin.from("knowledge_embeddings").upsert(
    stale.map((e, i) => ({
      entry_id: e.entry_id,
      embedding: JSON.stringify(vectors[i]),
      embedded_at: new Date().toISOString(),
    })),
  );
  if (saveError) throw saveError;
}

/**
 * Hybrid retrieval: vector similarity plus keyword match, fused in
 * match_knowledge. Falls back to the newest published entries when the
 * embedding service is down.
 */
async function retrieve(question: string, history: Turn[]) {
  try {
    await refreshEmbeddings();
  } catch (err) {
    console.error("embedding refresh failed", err);
  }
  const lastUser = [...history].reverse().find((t) => t.role === "user");
  let embedding: number[] | null = null;
  try {
    [embedding] = await embed(
      [[lastUser?.content, question].filter(Boolean).join("\n")],
      "RETRIEVAL_QUERY",
    );
  } catch (err) {
    console.error("query embedding failed", err);
  }
  const { data, error } = embedding
    ? await admin.rpc("match_knowledge", {
      p_query: question,
      p_embedding: JSON.stringify(embedding),
      p_limit: 12,
    })
    : await admin.rpc("get_published_knowledge", { p_limit: 100 });
  if (error) throw error;
  return data as KnowledgeEntry[];
}

/** Lowercase, single spaces, no trailing punctuation. */
function questionKey(question: string) {
  return question.toLowerCase().replace(/\s+/g, " ").replace(/[?.!\s]+$/, "")
    .trim();
}

async function generate(
  question: string,
  history: Turn[] = [],
): Promise<Generated> {
  // Only first questions are cached: a follow-up depends on the conversation.
  const key = history.length === 0 ? questionKey(question) : null;
  let version: string | null = null;
  if (key) {
    const { data: v } = await admin.rpc("knowledge_version");
    version = v ? `${v}:${PROMPT_VERSION}` : null;
    const { data: hit } = await admin
      .from("response_cache")
      .select("answer, answered, source_ids, hit_count")
      .eq("question_key", key)
      .eq("knowledge_version", version)
      .gt("expires_at", new Date().toISOString())
      .maybeSingle();
    if (hit) {
      background(
        admin.from("response_cache")
          .update({ hit_count: hit.hit_count + 1 })
          .eq("question_key", key),
        "cache hit count",
      );
      return {
        answered: hit.answered,
        answer: hit.answer,
        sources: [],
        sourceIds: hit.source_ids,
        method: "cache",
        retrievedIds: [],
      };
    }
  }

  const entries = await retrieve(question, history);
  const body = await gemini(`${model}:generateContent`, {
    systemInstruction: { parts: [{ text: SYSTEM_PROMPT }] },
    contents: [{
      role: "user",
      parts: [{ text: buildPrompt(question, entries, history) }],
    }],
    generationConfig: {
      responseMimeType: "application/json",
      temperature: 0.2,
    },
  });
  const text = (body.candidates?.[0]?.content?.parts ?? [])
    .map((part: { text?: string }) => part.text ?? "")
    .join("");
  const reply = parseReply(text, entries);

  if (key && version) {
    const { error } = await admin.from("response_cache").upsert({
      question_key: key,
      knowledge_version: version,
      answer: reply.answer,
      answered: reply.answered,
      source_ids: reply.sourceIds,
      created_at: new Date().toISOString(),
      expires_at: new Date(Date.now() + 7 * 86_400_000).toISOString(),
      hit_count: 0,
    });
    if (error) console.error(error);
  }

  return {
    ...reply,
    sources: entries
      .filter((e) => reply.sourceIds.includes(e.entry_id))
      .map((e) => e.title),
    method: "llm",
    retrievedIds: entries.map((e) => e.entry_id),
    inputTokens: body.usageMetadata?.promptTokenCount,
    outputTokens: body.usageMetadata?.candidatesTokenCount,
  };
}

/** Records how a reply was produced. Never blocks or fails the reply. */
function trace(
  channel: "student" | "visitor",
  started: number,
  reply: Generated | null,
  method?: "rate_limited" | "error",
) {
  background(admin.from("reply_traces").insert({
    channel,
    method: method ?? reply?.method ?? "error",
    answered: reply?.answered ?? null,
    retrieved_ids: reply?.retrievedIds ?? [],
    source_ids: reply?.sourceIds ?? [],
    model: reply?.method === "llm" ? `${model} p${PROMPT_VERSION}` : null,
    latency_ms: Date.now() - started,
    input_tokens: reply?.inputTokens ?? null,
    output_tokens: reply?.outputTokens ?? null,
  }), "trace");
}

async function answerStudent(
  message: Record<string, string>,
  messageId: string,
  history: Turn[],
) {
  const reply = await generate(message.content, history);
  if (!reply.answered) {
    const { error } = await admin.rpc("record_unanswered_for_message", {
      p_message_id: messageId,
    });
    if (error) throw error;
  }
  return reply;
}

async function studentReply(req: Request, messageId: string) {
  // Acts as the caller, so get_my_messages only sees the caller's own
  // messages. That is the ownership check.
  const asCaller = createClient(supabaseUrl, req.headers.get("apikey") ?? "", {
    global: {
      headers: { Authorization: req.headers.get("Authorization") ?? "" },
    },
  });
  const { data: recent, error } = await asCaller.rpc("get_my_messages", {
    p_limit: 10,
  });
  if (error) return json({ error: "forbidden" }, 403);
  const rows = recent as Record<string, string>[]; // newest first
  const index = rows.findIndex((m) =>
    m.message_id === messageId && m.sender_type === "student"
  );
  if (index < 0) return json({ error: "not_found" }, 404);
  const message = rows[index];

  // Replay guard: already answered, so return the saved reply.
  // ponytail: checks only the next message; two parallel calls can still both
  // reach Gemini. Add a unique reply_to column if that shows up.
  const next = rows[index - 1];
  if (next?.sender_type === "oassis") return json({ message: next });

  const since = new Date(Date.now() - 60_000).toISOString();
  const { count, error: countError } = await admin
    .from("messages")
    .select("message_id", { count: "exact", head: true })
    .eq("conversation_id", message.conversation_id)
    .eq("sender_type", "student")
    .gte("sent_at", since);
  if (countError) console.error(countError);

  const history = cleanHistory(
    rows.slice(index + 1).reverse().map((m) => ({
      role: m.sender_type === "student" ? "user" : "oassis",
      content: m.content,
    })),
  );

  const started = Date.now();
  let content: string;
  try {
    if ((count ?? 0) > STUDENT_PER_MINUTE) {
      content = SLOW_DOWN_REPLY;
      trace("student", started, null, "rate_limited");
    } else {
      const reply = await answerStudent(message, messageId, history);
      content = reply.answer;
      trace("student", started, reply);
    }
  } catch (err) {
    console.error(err);
    content = ERROR_REPLY;
    trace("student", started, null, "error");
  }
  const { data: saved, error: saveError } = await admin.rpc(
    "record_oassis_response",
    { p_conversation_id: message.conversation_id, p_content: content },
  );
  if (saveError) {
    console.error(saveError);
    return json({ error: "save_failed" }, 500);
  }
  return json({ message: saved });
}

async function visitorReply(text: string, rawHistory: unknown) {
  const question = text.trim();
  if (question === "" || question.length > 2000) {
    return json({ error: "invalid_input" }, 400);
  }

  // ponytail: one global cap for all visitors, so a flood blocks everyone.
  // Move to a per-IP counter if that happens.
  const since = new Date(Date.now() - 60_000).toISOString();
  const { count, error: countError } = await admin
    .from("interaction_logs")
    .select("log_id", { count: "exact", head: true })
    .is("message_id", null)
    .gte("recorded_at", since);
  if (countError) console.error(countError);
  const started = Date.now();
  if ((count ?? 0) >= VISITOR_PER_MINUTE) {
    trace("visitor", started, null, "rate_limited");
    return json({ error: "rate_limited", answer: SLOW_DOWN_REPLY }, 429);
  }

  try {
    const reply = await generate(question, cleanHistory(rawHistory));
    trace("visitor", started, reply);
    const { error } = await admin.rpc("log_visitor_question", {
      p_question: question,
      p_answered: reply.answered,
    });
    if (error) console.error(error);
    return json({
      answer: reply.answer,
      answered: reply.answered,
      sources: reply.sources,
    });
  } catch (err) {
    console.error(err);
    trace("visitor", started, null, "error");
    return json({ error: "reply_failed" }, 502);
  }
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405);

  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    return json({ error: "invalid_json" }, 400);
  }

  if (typeof body.message_id === "string") {
    return studentReply(req, body.message_id);
  }
  if (typeof body.message === "string") {
    return visitorReply(body.message, body.history);
  }
  return json({ error: "message_id or message is required" }, 400);
});
