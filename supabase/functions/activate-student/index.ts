// activate-student: a provisioned Student activates their account with the
// one-time code an Admin issued (migration 12).
//   POST {"email", "code", "password"} with the anon key. Creates the Auth
//   account (or sets the password of an existing one), marks the profile
//   active and deletes the code. Returns {"ok": true}; the app then signs in.
// Every bad email/code combination gets the same 400 so the reply does not
// reveal which emails are provisioned.
import { createClient } from "npm:@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};

const admin = createClient(
  Deno.env.get("SUPABASE_URL")!,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
);

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });
}

async function findUserId(email: string): Promise<string | null> {
  // ponytail: pages through all Auth users; fine for a single campus.
  for (let page = 1; ; page++) {
    const { data, error } = await admin.auth.admin.listUsers({
      page,
      perPage: 1000,
    });
    if (error) throw error;
    const user = data.users.find((u) => u.email?.toLowerCase() === email);
    if (user) return user.id;
    if (data.users.length < 1000) return null;
  }
}

async function setPassword(email: string, password: string) {
  const { error } = await admin.auth.admin.createUser({
    email,
    password,
    email_confirm: true,
  });
  if (!error) return;
  if (error.code !== "email_exists") throw error;

  const id = await findUserId(email);
  if (!id) throw error;
  const { error: updateError } = await admin.auth.admin.updateUserById(id, {
    password,
    email_confirm: true,
  });
  if (updateError) throw updateError;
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

  const email = typeof body.email === "string"
    ? body.email.trim().toLowerCase()
    : "";
  const code = typeof body.code === "string" ? body.code : "";
  const password = typeof body.password === "string" ? body.password : "";
  if (!email || !code) return json({ error: "invalid_activation" }, 400);
  if (password.length < 8 || password.length > 72) {
    return json({ error: "weak_password" }, 400);
  }

  try {
    const { data: matches, error } = await admin.rpc(
      "activation_code_matches",
      { p_email: email, p_code: code },
    );
    if (error) throw error;
    if (matches !== true) return json({ error: "invalid_activation" }, 400);

    await setPassword(email, password);

    const { error: completeError } = await admin.rpc("complete_activation", {
      p_email: email,
    });
    if (completeError) throw completeError;
    return json({ ok: true });
  } catch (e) {
    console.error("activate-student failed", e);
    return json({ error: "server_error" }, 500);
  }
});
