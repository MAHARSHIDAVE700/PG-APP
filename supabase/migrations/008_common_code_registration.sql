-- ============================================================================
-- Shree Ram Home PG - Migration 008: Common-Code Owner Registration Security
-- Adds server-side rate limiting table & removes legacy one-time invite RPCs
-- Preserves all existing owners, branches, beds, and PG records.
-- ============================================================================

-- Remove legacy client-callable invite-code RPCs so registration goes strictly
-- through the verified register-owner Edge Function.
DROP FUNCTION IF EXISTS public.rpc_verify_owner_invite_code(TEXT);
DROP FUNCTION IF EXISTS public.rpc_claim_owner_invite(TEXT, UUID, TEXT, TEXT, TEXT);

-- Rate-limiting table for failed owner verification attempts (service_role only)
CREATE TABLE IF NOT EXISTS public.registration_rate_limits (
    rate_key TEXT PRIMARY KEY,
    attempts INTEGER NOT NULL DEFAULT 0,
    window_start TIMESTAMPTZ NOT NULL DEFAULT now(),
    locked_until TIMESTAMPTZ,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

ALTER TABLE public.registration_rate_limits ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.registration_rate_limits FROM PUBLIC, anon, authenticated;

-- Service-role-only helper to check if an email already exists in auth.users
CREATE OR REPLACE FUNCTION public.srv_auth_email_exists(p_email TEXT)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, auth
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM auth.users u
        WHERE lower(u.email) = lower(trim(p_email))
    );
$$;

REVOKE ALL ON FUNCTION public.srv_auth_email_exists(TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.srv_auth_email_exists(TEXT) TO service_role;
