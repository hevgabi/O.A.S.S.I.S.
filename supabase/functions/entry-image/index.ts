// entry-image: images of knowledge entries and profile photos of Students, kept
// in a private Cloudflare R2 bucket.
//   Admin:    POST the image bytes (WebP or JPEG, up to 1 MB) with the Admin's
//             session. Returns {"image_id"}. 507 storage_full past 9 GB in total.
//   Everyone: GET ?id=<image_id> redirects to a signed R2 link valid for an hour.
//             Ids are random; a Student or Visitor gets one only with an answer.
//   Student:  ?photo=me with the Student's session. POST the photo (WebP or JPEG,
//             up to 300 KB) to set it, GET its bytes, DELETE it. Nobody else can
//             open it, not even with its id.
// Deploy with --no-verify-jwt: image tags cannot send a token. Everything but
// the GET by id checks the caller itself.
// Secrets: R2_ACCOUNT_ID, R2_BUCKET, R2_ACCESS_KEY_ID, R2_SECRET_ACCESS_KEY.
import { createClient } from "npm:@supabase/supabase-js@2";
import { AwsClient } from "npm:aws4fetch@1";
import { imageType, MAX_BYTES } from "./image.ts";

const MAX_PHOTO_BYTES = 300 * 1024;

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, POST, DELETE, OPTIONS",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};

const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
const admin = createClient(
  supabaseUrl,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
);

const UUID = /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });
}

function r2() {
  const [account, bucket, accessKeyId, secretAccessKey] = [
    "R2_ACCOUNT_ID",
    "R2_BUCKET",
    "R2_ACCESS_KEY_ID",
    "R2_SECRET_ACCESS_KEY",
  ].map((name) => Deno.env.get(name)?.trim());
  if (!account || !bucket || !accessKeyId || !secretAccessKey) return null;
  return {
    client: new AwsClient({
      accessKeyId,
      secretAccessKey,
      service: "s3",
      region: "auto",
      retries: 2,
    }),
    url: (id: string) =>
      `https://${account}.r2.cloudflarestorage.com/${bucket}/${id}`,
  };
}

type R2 = NonNullable<ReturnType<typeof r2>>;

/** The caller's profile id, if signed in, active and in this role. */
async function callerId(
  req: Request,
  role: "admin" | "student",
): Promise<string | null> {
  const apikey = req.headers.get("apikey");
  const authorization = req.headers.get("Authorization");
  if (!apikey || !authorization) return null;
  const asCaller = createClient(supabaseUrl, apikey, {
    global: { headers: { Authorization: authorization } },
  });
  const { data, error } = await asCaller.rpc("get_my_profile");
  const profile = data as { profile_id?: string; role?: string } | null;
  if (error || profile?.role !== role) return null;
  return profile.profile_id ?? null;
}

/**
 * Deletes the object first and its row second, so a failure leaves the bytes
 * counted and the next upload tries again.
 */
async function remove(store: R2, id: string) {
  const res = await store.client.fetch(store.url(id), { method: "DELETE" });
  if (!res.ok) throw new Error(`R2 delete ${res.status}`);
  const { error } = await admin.from("knowledge_images").delete()
    .eq("image_id", id);
  if (error) throw error;
}

async function removeUnused(store: R2) {
  const { data, error } = await admin.rpc("unused_images");
  if (error) throw error;
  for (const { image_id } of data as { image_id: string }[]) {
    await remove(store, image_id);
  }
}

/** Saves the request body in R2. Returns the new image id, or the error. */
async function save(
  req: Request,
  store: R2,
  profileId: string,
  isPhoto: boolean,
): Promise<string | Response> {
  const limit = isPhoto ? MAX_PHOTO_BYTES : MAX_BYTES;
  if (Number(req.headers.get("content-length") ?? 0) > limit) {
    return json({ error: "too_large" }, 413);
  }
  const bytes = new Uint8Array(await req.arrayBuffer());
  if (bytes.length > limit) return json({ error: "too_large" }, 413);
  const type = imageType(bytes);
  if (!type) return json({ error: "unsupported_type" }, 400);

  try {
    await removeUnused(store);
  } catch (err) {
    console.error("cleanup failed", err);
  }

  const id = crypto.randomUUID();
  const { data: reserved, error } = await admin.rpc("reserve_image", {
    p_image_id: id,
    p_profile_id: profileId,
    p_size_bytes: bytes.length,
    p_private: isPhoto,
  });
  if (error) {
    console.error(error);
    return json({ error: "save_failed" }, 500);
  }
  if (!reserved) return json({ error: "storage_full" }, 507);

  try {
    const res = await store.client.fetch(store.url(id), {
      method: "PUT",
      headers: { "Content-Type": type },
      body: bytes,
    });
    if (!res.ok) throw new Error(`R2 put ${res.status}: ${await res.text()}`);
  } catch (err) {
    console.error(err);
    // If this fails too, removeUnused clears the row after an hour.
    await remove(store, id).catch((e) => console.error(e));
    return json({ error: "upload_failed" }, 502);
  }
  return id;
}

async function upload(req: Request) {
  const adminId = await callerId(req, "admin");
  if (!adminId) return json({ error: "forbidden" }, 403);
  const store = r2();
  if (!store) return json({ error: "storage_not_configured" }, 503);
  const saved = await save(req, store, adminId, false);
  return typeof saved === "string" ? json({ image_id: saved }) : saved;
}

async function photo(req: Request) {
  const studentId = await callerId(req, "student");
  if (!studentId) return json({ error: "forbidden" }, 403);
  const store = r2();
  if (!store) return json({ error: "storage_not_configured" }, 503);

  const { data, error } = await admin.from("student_details")
    .select("photo_id").eq("profile_id", studentId).maybeSingle();
  if (error) {
    console.error(error);
    return json({ error: "load_failed" }, 500);
  }
  const current = data?.photo_id as string | null | undefined;

  if (req.method === "GET") {
    if (!current) return json({ error: "not_found" }, 404);
    const res = await store.client.fetch(store.url(current));
    if (!res.ok) return json({ error: "load_failed" }, 502);
    return new Response(res.body, {
      headers: {
        ...cors,
        // The Flutter client returns bytes only for this type.
        "Content-Type": "application/octet-stream",
        "Cache-Control": "no-store",
      },
    });
  }

  if (req.method === "DELETE") {
    try {
      if (current) await remove(store, current); // also clears photo_id
      return json({ ok: true });
    } catch (err) {
      console.error(err);
      return json({ error: "delete_failed" }, 502);
    }
  }

  const saved = await save(req, store, studentId, true);
  if (typeof saved !== "string") return saved;
  const { error: linkError } = await admin.from("student_details").upsert({
    profile_id: studentId,
    photo_id: saved,
    updated_at: new Date().toISOString(),
  });
  if (linkError) {
    console.error(linkError);
    await remove(store, saved).catch((e) => console.error(e));
    return json({ error: "save_failed" }, 500);
  }
  // If this fails, removeUnused deletes the old photo later.
  if (current) await remove(store, current).catch((e) => console.error(e));
  return json({ ok: true });
}

async function view(id: string) {
  const store = r2();
  if (!store || !UUID.test(id)) return json({ error: "not_found" }, 404);
  const { data } = await admin.from("knowledge_images").select("image_id")
    .eq("image_id", id).eq("is_private", false).maybeSingle();
  if (!data) return json({ error: "not_found" }, 404);
  const signed = await store.client.sign(
    `${store.url(data.image_id)}?X-Amz-Expires=3600`,
    { aws: { signQuery: true } },
  );
  return new Response(null, {
    status: 302,
    headers: {
      ...cors,
      Location: signed.url,
      "Cache-Control": "private, max-age=3000",
    },
  });
}

Deno.serve((req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  const query = new URL(req.url).searchParams;
  if (query.has("photo") && ["GET", "POST", "DELETE"].includes(req.method)) {
    return photo(req);
  }
  if (req.method === "POST") return upload(req);
  if (req.method === "GET") return view(query.get("id") ?? "");
  return json({ error: "method_not_allowed" }, 405);
});
