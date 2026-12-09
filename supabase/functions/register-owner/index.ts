import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "jsr:@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const MAX_FAILED_ATTEMPTS = 5;
const WINDOW_MS = 15 * 60 * 1000; // 15 minutes

function jsonResponse(
  body: Record<string, unknown>,
  status = 200,
): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

function timingSafeEqualText(a: string, b: string): boolean {
  const enc = new TextEncoder();
  const ab = enc.encode(a);
  const bb = enc.encode(b);
  const maxLen = Math.max(ab.length, bb.length);
  let diff = ab.length ^ bb.length;
  for (let i = 0; i < maxLen; i++) {
    diff |= (ab[i] ?? 0) ^ (bb[i] ?? 0);
  }
  return diff === 0;
}

async function sha256Hex(value: string): Promise<string> {
  const bytes = new TextEncoder().encode(value);
  const digest = await crypto.subtle.digest("SHA-256", bytes);
  return Array.from(new Uint8Array(digest))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

function getClientIp(req: Request): string {
  const fwd = req.headers.get("x-forwarded-for");
  if (fwd) {
    return fwd.split(",")[0].trim();
  }
  return req.headers.get("cf-connecting-ip")?.trim() || "unknown";
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  if (req.method !== "POST") {
    return jsonResponse({ error: "Method not allowed." }, 405);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
  const expectedCode = (Deno.env.get("OWNER_REGISTRATION_CODE") ?? "").trim();

  if (!supabaseUrl || !serviceRoleKey || !anonKey || !expectedCode) {
    return jsonResponse(
      { error: "Owner registration service is not configured on the server." },
      503,
    );
  }

  let payload: Record<string, unknown>;
  try {
    payload = await req.json();
  } catch {
    return jsonResponse({ error: "Invalid JSON request body." }, 400);
  }

  const fullName = String(payload.full_name ?? "").trim();
  const email = String(payload.email ?? "").trim().toLowerCase();
  const password = String(payload.password ?? "");
  const confirmPassword = String(payload.confirm_password ?? "");
  const verificationCode = String(payload.verification_code ?? "").trim();

  if (fullName.length < 2) {
    return jsonResponse({ error: "Full name is required." }, 400);
  }
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
    return jsonResponse({ error: "Please enter a valid email address." }, 400);
  }
  if (password.length < 8) {
    return jsonResponse(
      { error: "Password must be at least 8 characters long." },
      400,
    );
  }
  if (password !== confirmPassword) {
    return jsonResponse({ error: "Passwords do not match." }, 400);
  }
  if (!verificationCode) {
    return jsonResponse(
      { error: "Owner verification code is required." },
      400,
    );
  }

  const adminClient = createClient(supabaseUrl, serviceRoleKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  const ipKey = `ip:${await sha256Hex(getClientIp(req))}`;
  const emailKey = `email:${await sha256Hex(email)}`;
  const nowMs = Date.now();
  const nowIso = new Date(nowMs).toISOString();

  // 1. Check rate limits before validating code
  const { data: limitRows, error: limitReadErr } = await adminClient
    .from("registration_rate_limits")
    .select("*")
    .in("rate_key", [ipKey, emailKey]);

  if (limitReadErr) {
    return jsonResponse(
      { error: "Unable to verify registration limits right now." },
      500,
    );
  }

  for (const row of limitRows ?? []) {
    if (row.locked_until && new Date(row.locked_until).getTime() > nowMs) {
      return jsonResponse(
        {
          error:
            "Too many failed verification attempts. Please wait 15 minutes and try again.",
        },
        429,
      );
    }
  }

  // 2. Constant-time comparison against server-side secret
  const codeValid = timingSafeEqualText(verificationCode, expectedCode);
  if (!codeValid) {
    for (const rateKey of [ipKey, emailKey]) {
      const existing = (limitRows ?? []).find((r) => r.rate_key === rateKey);
      const windowExpired =
        !existing ||
        nowMs - new Date(existing.window_start).getTime() > WINDOW_MS;
      const nextAttempts = windowExpired ? 1 : Number(existing.attempts ?? 0) + 1;
      const lockedUntil =
        nextAttempts >= MAX_FAILED_ATTEMPTS
          ? new Date(nowMs + WINDOW_MS).toISOString()
          : null;

      await adminClient.from("registration_rate_limits").upsert({
        rate_key: rateKey,
        attempts: nextAttempts,
        window_start: windowExpired ? nowIso : existing.window_start,
        locked_until: lockedUntil,
        updated_at: nowIso,
      });
    }

    return jsonResponse(
      { error: "Invalid owner verification code. Access denied." },
      403,
    );
  }

  // Clear rate limit records on valid code
  await adminClient
    .from("registration_rate_limits")
    .delete()
    .in("rate_key", [ipKey, emailKey]);

  // 3. Check if owner or auth account already exists
  const { data: existingOwner } = await adminClient
    .from("owners")
    .select("id")
    .eq("email", email)
    .maybeSingle();

  if (existingOwner) {
    return jsonResponse(
      { error: "An owner account with this email already exists. Please sign in." },
      409,
    );
  }

  const { data: authExists, error: authCheckErr } = await adminClient.rpc(
    "srv_auth_email_exists",
    { p_email: email },
  );
  if (authCheckErr) {
    return jsonResponse(
      { error: "Unable to verify existing authentication accounts." },
      500,
    );
  }
  if (authExists === true) {
    return jsonResponse(
      {
        error:
          "This email already exists in authentication without verified owner membership. Contact management or use another email.",
      },
      409,
    );
  }

  // 4. Register user via standard Supabase Auth signUp (honors email confirmation config)
  const anonClient = createClient(supabaseUrl, anonKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  const { data: signUpData, error: signUpErr } = await anonClient.auth.signUp({
    email,
    password,
    options: {
      data: { full_name: fullName },
    },
  });

  if (signUpErr || !signUpData.user) {
    return jsonResponse(
      { error: signUpErr?.message || "Failed to create authentication account." },
      400,
    );
  }

  const createdUser = signUpData.user;

  // 5. Grant equal owner membership in public.owners
  const { data: ownerRow, error: ownerInsertErr } = await adminClient
    .from("owners")
    .insert({
      id: createdUser.id,
      full_name: fullName,
      email,
      role: "owner",
      is_active: true,
    })
    .select()
    .single();

  if (ownerInsertErr) {
    await adminClient.auth.admin.deleteUser(createdUser.id);
    return jsonResponse(
      { error: "Failed to create verified owner membership." },
      500,
    );
  }

  await adminClient.from("activity_logs").insert({
    actor_id: createdUser.id,
    actor_name: fullName,
    table_name: "owners",
    record_id: createdUser.id,
    action: "INSERT",
    new_data: ownerRow,
  });

  if (signUpData.session) {
    return jsonResponse(
      {
        status: "signed_in",
        refresh_token: signUpData.session.refresh_token,
        message: "Owner account verified and created.",
      },
      201,
    );
  }

  return jsonResponse(
    {
      status: "confirmation_required",
      message:
        "Owner account created! Please verify your email from your inbox, then sign in.",
    },
    201,
  );
});
