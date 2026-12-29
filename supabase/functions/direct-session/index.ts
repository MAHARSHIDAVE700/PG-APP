import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "jsr:@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function jsonResponse(
  body: Record<string, unknown>,
  status = 200,
): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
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

  if (!supabaseUrl || !serviceRoleKey || !anonKey) {
    return jsonResponse(
      { error: "Direct session service is not configured on the server." },
      503,
    );
  }

  const adminClient = createClient(supabaseUrl, serviceRoleKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  const { data: owner, error: ownerErr } = await adminClient
    .from("owners")
    .select("id, email, full_name")
    .eq("is_active", true)
    .order("created_at", { ascending: true })
    .limit(1)
    .maybeSingle();

  if (ownerErr || !owner?.email) {
    return jsonResponse(
      { error: "No active PG owner profile found for direct access." },
      404,
    );
  }

  const { data: linkData, error: linkErr } =
    await adminClient.auth.admin.generateLink({
      type: "magiclink",
      email: owner.email,
    });

  const hashedToken = linkData?.properties?.hashed_token;
  if (linkErr || !hashedToken) {
    return jsonResponse(
      { error: "Unable to create authentication session." },
      500,
    );
  }

  const anonClient = createClient(supabaseUrl, anonKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  const { data: verifyData, error: verifyErr } = await anonClient.auth.verifyOtp(
    {
      token_hash: hashedToken,
      type: "magiclink",
    },
  );

  if (verifyErr || !verifyData?.session?.refresh_token) {
    return jsonResponse(
      { error: "Unable to establish active owner session." },
      500,
    );
  }

  return jsonResponse({
    access_token: verifyData.session.access_token,
    refresh_token: verifyData.session.refresh_token,
    owner: {
      id: owner.id,
      full_name: owner.full_name,
      email: owner.email,
    },
  });
});
