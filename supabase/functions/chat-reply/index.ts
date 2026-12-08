// chat-reply: answers a Student or Visitor message from published knowledge
// using Gemini.
//   Student: POST {"message_id": "<uuid>"} with the Student's session. Saves the
//            OASSIS reply (and the unanswered inquiry, if any) and returns
//            {"message": <messages row plus "mood">}.
//   Visitor: POST {"message": "<text>", "history"?: [{role, content}]}. Nothing is stored except the question
//            log (personal messages are not logged); returns {"answer", "answered", "mood", "sources", "image_id"}.
// Retrieval is hybrid (Gemini embeddings + keyword, see match_knowledge);
// first questions are cached per knowledge version; every reply leaves a
// reply_traces row. Personal messages (venting, crisis) are not logged for the
// Admin and not cached.
// Memories belong to one Student: they are read with that Student's session and
// saved for the owner of the message. Visitors have none.
// Secrets: GEMINI_API_KEY (required), GEMINI_MODEL (optional).
import { createClient } from "npm:@supabase/supabase-js@2";
import {
  adminCopy,
  buildPrompt,
  cachedMood,
  cleanHistory,
  CRISIS_REPLY,
  ERROR_REPLY,
  guessLanguage,
  isCrisis,
  isExamScheduleQuestion,
  isPrivate,
  type Kind,
  type KnowledgeEntry,
  MAX_HISTORY,
  type Memory,
  type Mood,
  type NewMemory,
  parseMemories,
  parseMood,
  parseReply,
  PROMPT_VERSION,
  REPLY_SCHEMA,
  SLOW_DOWN_REPLY,
  SECTION_REQUIRED_REPLY,
  SECTION_SCHEDULE_NOT_FOUND_REPLY,
  type StudentProfile,
  SYSTEM_PROMPT,
  type Turn,
} from "./reply.ts";

// Per minute. A student is limited per conversation; visitors share one cap.
const STUDENT_PER_MINUTE = 6;
const VISITOR_PER_MINUTE = 20;

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};

const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const admin = createClient(supabaseUrl, serviceKey);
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
  kind: Kind;
  mood: Mood;
  remember: NewMemory[];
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

function sectionKey(value: string) {
  return value.toLowerCase().replace(/[^a-z0-9]/g, "");
}

/** The section is matched locally and never sent to Gemini. */
async function retrieveExamSchedule(section: string): Promise<KnowledgeEntry[]> {
  const { data, error } = await admin.rpc("get_published_knowledge", {
    p_search: section,
    p_limit: 100,
  });
  if (error) throw error;
  const key = sectionKey(section);
  return (data as KnowledgeEntry[]).filter((entry) =>
    entry.category === "schedules" &&
    sectionKey(`${entry.title}\n${entry.content}`).includes(key)
  );
}

/** Lowercase, single spaces, no trailing punctuation. */
function questionKey(question: string) {
  return question.toLowerCase().replace(/\s+/g, " ").replace(/[?.!\s]+$/, "")
    .trim();
}

function crisisReply(question: string): Generated {
  return {
    answered: true,
    answer: CRISIS_REPLY[guessLanguage(question)],
    sources: [],
    sourceIds: [],
    kind: "crisis",
    mood: "concerned",
    remember: [],
    method: "llm",
    retrievedIds: [],
  };
}

async function generate(
  question: string,
  history: Turn[] = [],
  about: StudentProfile | null = null,
  memories: Memory[] | null = null,
): Promise<Generated> {
  const personal = about !== null || (memories?.length ?? 0) > 0;
  // Answered without the model, so it works when Gemini is down.
  if (isCrisis(question)) return crisisReply(question);

  // Exam schedules are section-specific. They bypass the shared response
  // cache, so two Students cannot receive each other's schedule.
  if (isExamScheduleQuestion(question)) {
    const language = guessLanguage(question);
    const section = about?.exam_section?.trim();
    if (!section) {
      return {
        answered: true,
        answer: SECTION_REQUIRED_REPLY[language],
        sources: [], sourceIds: [], kind: "clarify", mood: "neutral",
        remember: [], method: "llm", retrievedIds: [],
      };
    }
    const entries = await retrieveExamSchedule(section);
    if (entries.length === 0) {
      return {
        answered: false,
        answer: SECTION_SCHEDULE_NOT_FOUND_REPLY[language],
        sources: [], sourceIds: [], kind: "campus", mood: "concerned",
        remember: [], method: "llm", retrievedIds: [],
      };
    }
    const body = await gemini(`${model}:generateContent`, {
      systemInstruction: { parts: [{ text: SYSTEM_PROMPT }] },
      contents: [{
        role: "user",
        parts: [{ text: buildPrompt(question, entries, history, about, memories) }],
      }],
      generationConfig: {
        responseMimeType: "application/json",
        responseSchema: REPLY_SCHEMA,
        temperature: 0.2,
      },
    });
    const text = (body.candidates?.[0]?.content?.parts ?? [])
      .map((part: { text?: string }) => part.text ?? "").join("");
    const reply = parseReply(text, entries, question);
    return {
      ...reply,
      mood: parseMood(text, reply),
      remember: parseMemories(text, reply.kind, memories),
      sources: entries.filter((e) => reply.sourceIds.includes(e.entry_id))
        .map((e) => e.title),
      method: "llm",
      retrievedIds: entries.map((e) => e.entry_id),
      inputTokens: body.usageMetadata?.promptTokenCount,
      outputTokens: body.usageMetadata?.candidatesTokenCount,
    };
  }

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
    // A Student with a profile or memories shares only campus answers; a cached greeting
    // would not know their name.
    if (hit && (!personal || !hit.answered || hit.source_ids.length > 0)) {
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
        kind: "campus", // personal replies are never cached
        mood: cachedMood(question, hit),
        remember: [],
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
      parts: [{ text: buildPrompt(question, entries, history, about, memories) }],
    }],
    generationConfig: {
      responseMimeType: "application/json",
      responseSchema: REPLY_SCHEMA,
      temperature: 0.2,
    },
  });
  // Gemini refused to read or answer it. That can be a message about self-harm
  // or abuse, so point to people who can help instead of showing an error.
  if (
    body.promptFeedback?.blockReason ||
    body.candidates?.[0]?.finishReason === "SAFETY"
  ) {
    return crisisReply(question);
  }
  const text = (body.candidates?.[0]?.content?.parts ?? [])
    .map((part: { text?: string }) => part.text ?? "")
    .join("");
  const reply = parseReply(text, entries, question);
  const remember = parseMemories(text, reply.kind, memories);

  // Never cache a reply that may contain something about one Student.
  if (
    key && version && !personal && remember.length === 0 &&
    !isPrivate(reply.kind) && reply.kind !== "study"
  ) {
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
    mood: parseMood(text, reply),
    remember,
    sources: entries
      .filter((e) => reply.sourceIds.includes(e.entry_id))
      .map((e) => e.title),
    method: "llm",
    retrievedIds: entries.map((e) => e.entry_id),
    inputTokens: body.usageMetadata?.promptTokenCount,
    outputTokens: body.usageMetadata?.candidatesTokenCount,
  };
}

/**
 * The image of the first cited entry that has one, or null.
 * ponytail: one image per reply; return a list if answers need several.
 */
async function imageFor(sourceIds: string[]): Promise<string | null> {
  if (sourceIds.length === 0) return null;
  const { data, error } = await admin
    .from("knowledge_entries")
    .select("entry_id, image_id")
    .in("entry_id", sourceIds)
    .not("image_id", "is", null);
  if (error) {
    console.error("image lookup failed", error);
    return null;
  }
  const images = new Map(data.map((e) => [e.entry_id, e.image_id]));
  const cited = sourceIds.find((id) => images.has(id));
  return cited ? images.get(cited) : null;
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

/**
 * True when every one of these Student messages is in the Admin logs. One that
 * is not may be personal, and the reply may refer to it.
 */
async function allLogged(messageIds: string[]): Promise<boolean> {
  if (messageIds.length === 0) return true;
  const { data, error } = await admin.from("interaction_logs")
    .select("message_id").in("message_id", messageIds);
  if (error) {
    console.error(error);
    return false;
  }
  const logged = new Set(data.map((l) => l.message_id));
  return messageIds.every((id) => logged.has(id));
}

/** Other conversations may have gone quiet; build their context logs. */
async function buildLogs() {
  try {
    const res = await fetch(`${supabaseUrl}/functions/v1/build-logs`, {
      method: "POST",
      headers: {
        Authorization: `Bearer ${serviceKey}`,
        "Content-Type": "application/json",
      },
      body: "{}",
    });
    return { error: res.ok ? null : `${res.status} ${await res.text()}` };
  } catch (error) {
    return { error };
  }
}

async function answerStudent(
  message: Record<string, string>,
  messageId: string,
  history: Turn[],
  earlierIds: string[],
  about: AboutUser | null,
  memories: Memory[] | null,
) {
  const reply = await generate(message.content, history, about, memories);
  if (reply.remember.length > 0) {
    background(
      admin.rpc("save_student_memories", {
        p_message_id: messageId,
        p_items: reply.remember,
      }),
      "save memories",
    );
  }
  if (!isPrivate(reply.kind)) {
    const { error } = await admin.rpc("log_student_question", {
      p_message_id: messageId,
      p_answered: reply.answered,
      p_answer: adminCopy(
        reply,
        about?.nickname ?? null,
        await allLogged(earlierIds),
      ),
    });
    // The fallback says the question was sent to the Admin, so it must be true.
    if (error && !reply.answered) throw error;
    if (error) console.error(error);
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

  const earlier = rows.slice(index + 1, index + 1 + MAX_HISTORY);
  const history = cleanHistory(
    earlier.toReversed().map((m) => ({
      role: m.sender_type === "student" ? "user" : "oassis",
      content: m.content,
    })),
  );

  const { data: about, error: aboutError } = await asCaller
    .from("student_details").select("nickname, about_me, exam_section, memory_on")
    .maybeSingle();
  if (aboutError) console.error(aboutError);

  // Null means off. Also off when the setting or the list cannot be read.
  let memories: Memory[] | null = null;
  if (!aboutError && about?.memory_on !== false) {
    const { data, error: memoryError } = await asCaller
      .from("student_memories").select("memory_id, content").order("saved_at");
    if (memoryError) console.error(memoryError);
    else memories = data;
  }

  const started = Date.now();
  let content: string;
  let mood: Mood = "concerned"; // for the error and slow-down replies
  let imageId: string | null = null;
  try {
    if ((count ?? 0) > STUDENT_PER_MINUTE && !isCrisis(message.content)) {
      content = SLOW_DOWN_REPLY[guessLanguage(message.content)];
      trace("student", started, null, "rate_limited");
    } else {
      const reply = await answerStudent(
        message,
        messageId,
        history,
        earlier.filter((m) => m.sender_type === "student")
          .map((m) => m.message_id),
        about?.nickname || about?.about_me || about?.exam_section ? about : null,
        memories,
      );
      content = reply.answer;
      mood = reply.mood;
      imageId = await imageFor(reply.sourceIds);
      trace("student", started, reply);
    }
  } catch (err) {
    console.error(err);
    content = ERROR_REPLY[guessLanguage(message.content)];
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
  if (imageId) {
    const { error: imageError } = await admin.from("messages")
      .update({ image_id: imageId }).eq("message_id", saved.message_id);
    if (imageError) console.error(imageError);
    else saved.image_id = imageId;
  }
  background(buildLogs(), "build logs");
  return json({ message: { ...saved, mood } });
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
    .from("reply_traces")
    .select("trace_id", { count: "exact", head: true })
    .eq("channel", "visitor")
    .neq("method", "rate_limited")
    .gte("created_at", since);
  if (countError) console.error(countError);
  const started = Date.now();
  if ((count ?? 0) >= VISITOR_PER_MINUTE && !isCrisis(question)) {
    trace("visitor", started, null, "rate_limited");
    return json({
      error: "rate_limited",
      answer: SLOW_DOWN_REPLY[guessLanguage(question)],
    }, 429);
  }

  try {
    const reply = await generate(question, cleanHistory(rawHistory));
    trace("visitor", started, reply);
    if (!isPrivate(reply.kind)) {
      const { error } = await admin.rpc("log_visitor_question", {
        p_question: question,
        p_answered: reply.answered,
      });
      if (error) console.error(error);
    }
    return json({
      answer: reply.answer,
      answered: reply.answered,
      mood: reply.mood,
      sources: reply.sources,
      image_id: await imageFor(reply.sourceIds),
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
