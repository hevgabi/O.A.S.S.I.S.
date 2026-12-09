// ingest-document: turns an official file an Admin uploaded into draft
// knowledge entries. The file is read ONCE, in parts; Admins review and
// publish the drafts, and OASSIS never rereads the file.
//   Admin:  POST {"storage_path", "file_name"} with the Admin's session, after
//           uploading the file to the knowledge-files bucket. Returns
//           {"document"} at once with status 'processing'.
//   Itself: POST {"document_id"} with the service-role key reads the next part.
// Each run reads one part (15 PDF pages, or one block of text) and then calls
// itself for the next, so a large file never hits the run time limit.
// Secrets: GEMINI_API_KEY (required), GEMINI_MODEL (optional).
import { createClient } from "npm:@supabase/supabase-js@2";
import { Buffer } from "node:buffer";
import mammoth from "npm:mammoth@1";
import { PDFDocument } from "npm:pdf-lib@1";
import { fetchGemini } from "../_shared/retry.ts";
import {
  decodeText,
  EXTRACT_PROMPT,
  EXTRACT_SCHEMA,
  PAGES_PER_PART,
  parseEntries,
  splitCsv,
  splitHtml,
  splitText,
  tidyHtml,
  typeFor,
} from "./extract.ts";

declare const EdgeRuntime: { waitUntil(promise: Promise<unknown>): void };

const MAX_BYTES = 20 * 1024 * 1024;
const BUCKET = "knowledge-files";
const GEMINI = "https://generativelanguage.googleapis.com";
const PDF = "application/pdf";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};

const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const geminiKey = Deno.env.get("GEMINI_API_KEY")!;
const admin = createClient(supabaseUrl, serviceKey);
const model = Deno.env.get("GEMINI_MODEL") ?? "gemini-3.5-flash-lite";

type Document = {
  document_id: string;
  storage_path: string;
  mime_type: string;
  status: string;
  entry_count: number;
  total_parts: number | null;
  parts_done: number;
  gemini_file: string | null;
  uploaded_by_profile_id: string;
};

/** A problem with the file itself; its message is shown to the Admin. */
class FileError extends Error {}

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });
}

async function callerAdminId(req: Request): Promise<string | null> {
  const asCaller = createClient(supabaseUrl, req.headers.get("apikey") ?? "", {
    global: {
      headers: { Authorization: req.headers.get("Authorization") ?? "" },
    },
  });
  const { data, error } = await asCaller.rpc("get_my_profile");
  const profile = data as { profile_id?: string; role?: string } | null;
  if (error || profile?.role !== "admin") return null;
  return profile.profile_id ?? null;
}

/** Uploads a PDF to the Gemini File API once; returns its name (files/...). */
async function uploadToGemini(bytes: Uint8Array): Promise<string> {
  const start = await fetch(`${GEMINI}/upload/v1beta/files`, {
    method: "POST",
    headers: {
      "x-goog-api-key": geminiKey,
      "X-Goog-Upload-Protocol": "resumable",
      "X-Goog-Upload-Command": "start",
      "X-Goog-Upload-Header-Content-Length": String(bytes.length),
      "X-Goog-Upload-Header-Content-Type": PDF,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({ file: { display_name: "oassis-document.pdf" } }),
  });
  const uploadUrl = start.headers.get("x-goog-upload-url");
  if (!start.ok || !uploadUrl) throw new Error(`Gemini upload ${start.status}`);
  const done = await fetch(uploadUrl, {
    method: "POST",
    headers: {
      "X-Goog-Upload-Offset": "0",
      "X-Goog-Upload-Command": "upload, finalize",
    },
    body: bytes,
  });
  const file = (await done.json()).file;
  if (!file?.name) throw new Error(`Gemini upload ${done.status}`);

  let state = file.state;
  for (let i = 0; i < 30 && state === "PROCESSING"; i++) {
    await new Promise((r) => setTimeout(r, 2000));
    const res = await fetch(`${GEMINI}/v1beta/${file.name}`, {
      headers: { "x-goog-api-key": geminiKey },
    });
    state = (await res.json()).state;
  }
  if (state !== "ACTIVE") throw new FileError("OASSIS could not open this PDF.");
  return file.name;
}

async function deleteGeminiFile(name: string | null) {
  if (!name) return;
  await fetch(`${GEMINI}/v1beta/${name}`, {
    method: "DELETE",
    headers: { "x-goog-api-key": geminiKey },
  }).catch(() => {});
}

/** The text of a file that is not a PDF, in parts. Tables keep their rows. */
async function fileParts(bytes: Uint8Array, type: string) {
  let parts: string[];
  if (type === "text/csv") {
    parts = splitCsv(decodeText(bytes));
  } else if (type.startsWith("text/")) {
    parts = splitText(decodeText(bytes));
  } else {
    const { value } = await mammoth.convertToHtml(
      { buffer: Buffer.from(bytes) },
      { convertImage: mammoth.images.imgElement(() => Promise.resolve({ src: "" })) },
    );
    const html = tidyHtml(value);
    parts = html.replace(/<[^>]*>/g, "").trim() ? splitHtml(html) : [];
  }
  if (parts.length === 0) throw new FileError("The file has no readable text.");
  return parts;
}

// Runs in the background, so a retry can wait out a per-minute quota.
async function extract(parts: unknown[]) {
  const res = await fetchGemini(
    `${GEMINI}/v1beta/models/${model}:generateContent`,
    {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "x-goog-api-key": geminiKey,
      },
      body: JSON.stringify({
        systemInstruction: { parts: [{ text: EXTRACT_PROMPT }] },
        contents: [{ role: "user", parts }],
        generationConfig: {
          responseMimeType: "application/json",
          responseSchema: EXTRACT_SCHEMA,
          temperature: 0,
          maxOutputTokens: 32768,
        },
      }),
    },
    30_000,
  );
  const body = await res.json();
  const text = (body.candidates?.[0]?.content?.parts ?? [])
    .map((part: { text?: string }) => part.text ?? "")
    .join("");
  return parseEntries(text);
}

/** Reads the next part of a document, then hands over to the next run. */
async function readNextPart(documentId: string) {
  const { data } = await admin.from("knowledge_documents").select()
    .eq("document_id", documentId).maybeSingle();
  const doc = data as Document | null;
  if (!doc || doc.status !== "processing") return;

  let geminiFile = doc.gemini_file;
  try {
    const { data: blob, error } = await admin.storage.from(BUCKET)
      .download(doc.storage_path);
    if (error || !blob) throw new FileError("The uploaded file was not found.");
    const bytes = new Uint8Array(await blob.arrayBuffer());
    if (bytes.length > MAX_BYTES) throw new FileError("The file is over 20 MB.");

    const part = doc.parts_done;
    let total = doc.total_parts;
    let parts: unknown[];
    if (doc.mime_type === PDF) {
      if (total === null) {
        const pages = (await PDFDocument.load(bytes, { ignoreEncryption: true }))
          .getPageCount();
        total = Math.max(1, Math.ceil(pages / PAGES_PER_PART));
      }
      // A retry starts without the Gemini copy, which a failure deletes.
      geminiFile ??= await uploadToGemini(bytes);
      const from = part * PAGES_PER_PART + 1;
      parts = [
        { fileData: { mimeType: PDF, fileUri: `${GEMINI}/v1beta/${geminiFile}` } },
        {
          text: `Cover ONLY pages ${from} to ${from + PAGES_PER_PART - 1} ` +
            "of this PDF. Turn them into knowledge entries.",
        },
      ];
    } else {
      const blocks = await fileParts(bytes, doc.mime_type);
      total ??= blocks.length;
      parts = [{
        text: `<document part="${part + 1} of ${total}">\n${blocks[part]}\n` +
          "</document>\nTurn this part into knowledge entries.",
      }];
    }
    if (total !== doc.total_parts || geminiFile !== doc.gemini_file) {
      await admin.from("knowledge_documents")
        .update({ total_parts: total, gemini_file: geminiFile })
        .eq("document_id", documentId);
    }

    const entries = await extract(parts);
    if (entries.length > 0) {
      const { error: insertError } = await admin.from("knowledge_entries")
        .insert(entries.map((e) => ({
          ...e,
          created_by_profile_id: doc.uploaded_by_profile_id,
          publication_status: "draft",
          source_document_id: documentId,
        })));
      if (insertError) throw insertError;
    }

    const done = part + 1;
    const finished = done >= total;
    await admin.from("knowledge_documents").update({
      parts_done: done,
      entry_count: doc.entry_count + entries.length,
      ...(finished
        ? { status: "ready", processed_at: new Date().toISOString() }
        : {}),
    }).eq("document_id", documentId);

    if (finished) {
      await deleteGeminiFile(geminiFile);
    } else {
      const next = await fetch(`${supabaseUrl}/functions/v1/ingest-document`, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${serviceKey}`,
          apikey: serviceKey,
        },
        body: JSON.stringify({ document_id: documentId }),
      });
      if (!next.ok) throw new Error(`next part ${next.status}`);
    }
  } catch (e) {
    console.error("ingest failed", documentId, e);
    await deleteGeminiFile(geminiFile);
    await admin.from("knowledge_documents").update({
      status: "failed",
      error_message: e instanceof FileError
        ? e.message
        : "OASSIS could not finish reading this file. Tap Retry.",
      processed_at: new Date().toISOString(),
    }).eq("document_id", documentId);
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

  // Next part, called by this function itself.
  if (req.headers.get("Authorization") === `Bearer ${serviceKey}`) {
    if (typeof body.document_id !== "string") {
      return json({ error: "invalid_input" }, 400);
    }
    EdgeRuntime.waitUntil(readNextPart(body.document_id));
    return json({ ok: true }, 202);
  }

  const adminId = await callerAdminId(req);
  if (!adminId) return json({ error: "forbidden" }, 403);

  // Retry a failed file from the part where it stopped. Entries already made
  // from earlier parts are kept.
  if (typeof body.retry_document_id === "string") {
    const { data: retried, error } = await admin.from("knowledge_documents")
      .update({
        status: "processing",
        error_message: null,
        processed_at: null,
        gemini_file: null,
      })
      .eq("document_id", body.retry_document_id)
      .eq("status", "failed")
      .select()
      .maybeSingle();
    if (error) {
      console.error(error);
      return json({ error: "save_failed" }, 500);
    }
    if (!retried) return json({ error: "not_found" }, 404);
    EdgeRuntime.waitUntil(readNextPart(retried.document_id));
    return json({ document: retried });
  }

  const fileName = typeof body.file_name === "string"
    ? body.file_name.trim().slice(0, 255)
    : "";
  const path = typeof body.storage_path === "string" ? body.storage_path : "";
  const type = typeFor(fileName);
  if (!fileName || !path || path.includes("..")) {
    return json({ error: "invalid_input" }, 400);
  }
  if (!type) return json({ error: "unsupported_type" }, 400);

  const { data: document, error } = await admin
    .from("knowledge_documents")
    .insert({
      file_name: fileName,
      mime_type: type,
      storage_path: path,
      uploaded_by_profile_id: adminId,
    })
    .select()
    .single();
  if (error) {
    console.error(error);
    return json({ error: "save_failed" }, error.code === "23505" ? 409 : 500);
  }

  EdgeRuntime.waitUntil(readNextPart(document.document_id));
  return json({ document });
});
