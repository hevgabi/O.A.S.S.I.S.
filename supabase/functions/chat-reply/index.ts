// chat-reply: answers a Student or Visitor message from published knowledge
// using Gemini.
//   Student: POST {"message_id": "<uuid>"} with the Student's session. Saves the
//            OASSIS reply (and the unanswered inquiry, if any) and returns
//            {"message": <messages row>}.
//   Visitor: POST {"message": "<text>", "history"?: [{role, content}]}. Nothing is stored except the question
//            log; returns {"answer", "answered", "sources"}.
// Secrets: GEMINI_API_KEY (required), GEMINI_MODEL (optional).
import { createClient } from "npm:@supabase/supabase-js@2";
import {
  buildPrompt,
  cleanHistory,
  type KnowledgeEntry,
  parseReply,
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

async function generate(question: string, history: Turn[] = []) {
  // ponytail: the whole published knowledge base goes into the prompt. Switch
  // to full-text or pgvector search once it grows past ~100 entries.
  const { data, error } = await admin.rpc("get_published_knowledge", {
    p_limit: 100,
  });
  if (error) throw error;
  const entries = data as KnowledgeEntry[];

  const res = await fetch(
    `https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent`,
    {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "x-goog-api-key": Deno.env.get("GEMINI_API_KEY")!,
      },
      body: JSON.stringify({
        systemInstruction: { parts: [{ text: SYSTEM_PROMPT }] },
        contents: [{
          role: "user",
          parts: [{ text: buildPrompt(question, entries, history) }],
        }],
        generationConfig: {
          responseMimeType: "application/json",
          temperature: 0.2,
        },
      }),
    },
  );
  if (!res.ok) throw new Error(`Gemini ${res.status}: ${await res.text()}`);

  const body = await res.json();
  const text = (body.candidates?.[0]?.content?.parts ?? [])
    .map((part: { text?: string }) => part.text ?? "")
    .join("");
  const reply = parseReply(text, entries);
  const sources = entries
    .filter((e) => reply.sourceIds.includes(e.entry_id))
    .map((e) => e.title);
  return { ...reply, sources };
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
  return reply.answer;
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

  let content: string;
  try {
    if ((count ?? 0) > STUDENT_PER_MINUTE) {
      content = SLOW_DOWN_REPLY;
    } else {
      content = await answerStudent(message, messageId, history);
    }
  } catch (err) {
    console.error(err);
    content = ERROR_REPLY;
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
  if ((count ?? 0) >= VISITOR_PER_MINUTE) {
    return json({ error: "rate_limited", answer: SLOW_DOWN_REPLY }, 429);
  }

  try {
    const reply = await generate(question, cleanHistory(rawHistory));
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
