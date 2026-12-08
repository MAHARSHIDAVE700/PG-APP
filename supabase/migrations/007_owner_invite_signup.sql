-- ============================================================================
-- Central PG Management System - Migration 007: Invite-Code Owner Signup
-- Allows up to 3 owners to sign up ONLY with a valid management code
-- ============================================================================

CREATE TABLE IF NOT EXISTS public.owner_invite_codes (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    label TEXT NOT NULL UNIQUE,
    code_hash TEXT NOT NULL,
    is_used BOOLEAN NOT NULL DEFAULT false,
    used_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    used_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Hide invite code hashes completely from client roles
ALTER TABLE public.owner_invite_codes ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.owner_invite_codes FROM PUBLIC, anon, authenticated;

-- Verify an unused management invite code before calling auth.signUp
CREATE OR REPLACE FUNCTION public.rpc_verify_owner_invite_code(p_invite_code TEXT)
RETURNS BOOLEAN
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
    v_clean TEXT := upper(trim(COALESCE(p_invite_code, '')));
    v_owner_count INT;
BEGIN
    IF v_clean = '' THEN
        RETURN false;
    END IF;

    SELECT COUNT(*) INTO v_owner_count FROM public.owners;
    IF v_owner_count >= 3 THEN
        RETURN false;
    END IF;

    RETURN EXISTS (
        SELECT 1
        FROM public.owner_invite_codes c
        WHERE c.is_used = false
          AND c.code_hash = extensions.crypt(v_clean, c.code_hash)
    );
END;
$$;

-- Atomically claim a management invite code and register the user in public.owners
CREATE OR REPLACE FUNCTION public.rpc_claim_owner_invite(
    p_invite_code TEXT,
    p_user_id UUID,
    p_full_name TEXT,
    p_email TEXT,
    p_phone TEXT DEFAULT NULL
)
RETURNS public.owners
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
    v_clean TEXT := upper(trim(COALESCE(p_invite_code, '')));
    v_email TEXT := lower(trim(COALESCE(p_email, '')));
    v_name TEXT := trim(COALESCE(p_full_name, ''));
    v_code public.owner_invite_codes%ROWTYPE;
    v_owner public.owners%ROWTYPE;
    v_owner_count INT;
BEGIN
    IF v_clean = '' OR v_name = '' OR v_email = '' OR p_user_id IS NULL THEN
        RAISE EXCEPTION 'Missing required registration details.';
    END IF;

    IF auth.uid() IS NOT NULL AND auth.uid() <> p_user_id THEN
        RAISE EXCEPTION 'Unauthorized user mismatch.';
    END IF;

    SELECT COUNT(*) INTO v_owner_count FROM public.owners;
    IF v_owner_count >= 3 THEN
        RAISE EXCEPTION 'Maximum of 3 owner accounts already registered.';
    END IF;

    -- Confirm the user exists in auth.users with the matching email (fresh signup)
    IF NOT EXISTS (
        SELECT 1
        FROM auth.users u
        WHERE u.id = p_user_id
          AND lower(u.email) = v_email
          AND u.created_at > now() - interval '30 minutes'
    ) THEN
        RAISE EXCEPTION 'Invalid or expired signup session.';
    END IF;

    IF EXISTS (SELECT 1 FROM public.owners o WHERE o.id = p_user_id) THEN
        RAISE EXCEPTION 'Owner profile already exists for this account.';
    END IF;

    SELECT * INTO v_code
    FROM public.owner_invite_codes c
    WHERE c.is_used = false
      AND c.code_hash = extensions.crypt(v_clean, c.code_hash)
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Invalid or already-used management verification code.';
    END IF;

    UPDATE public.owner_invite_codes
    SET is_used = true,
        used_by = p_user_id,
        used_at = now()
    WHERE id = v_code.id;

    INSERT INTO public.owners (id, full_name, email, phone, role, is_active)
    VALUES (
        p_user_id,
        v_name,
        v_email,
        NULLIF(trim(COALESCE(p_phone, '')), ''),
        'owner',
        true
    )
    RETURNING * INTO v_owner;

    INSERT INTO public.activity_logs (actor_id, actor_name, table_name, record_id, action, new_data)
    VALUES (p_user_id, v_name, 'owners', p_user_id, 'INSERT', to_jsonb(v_owner));

    RETURN v_owner;
END;
$$;

REVOKE ALL ON FUNCTION public.rpc_verify_owner_invite_code(TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.rpc_verify_owner_invite_code(TEXT) TO anon, authenticated;

REVOKE ALL ON FUNCTION public.rpc_claim_owner_invite(TEXT, UUID, TEXT, TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.rpc_claim_owner_invite(TEXT, UUID, TEXT, TEXT, TEXT) TO anon, authenticated;
