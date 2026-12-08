-- ============================================================================
-- Central PG Management System - Migration 005: Provision 3 Owner Accounts
-- IMPORTANT: Disable public signups in Supabase Auth -> Providers -> Email!
-- Step 1: Create the 3 users in Supabase Auth Dashboard (Authentication -> Users -> Add User)
--         OR run this script with their real emails/passwords in Supabase SQL Editor.
-- ============================================================================

-- Replace these 3 owner emails, names, and temporary passwords before running in Supabase SQL Editor.
DO $$
DECLARE
    v_owners JSONB := '[
        {"email": "owner1@centralpg.com", "name": "Owner 1", "phone": "", "password": "ChangeMeOwner1!2026"},
        {"email": "owner2@centralpg.com", "name": "Owner 2", "phone": "", "password": "ChangeMeOwner2!2026"},
        {"email": "owner3@centralpg.com", "name": "Owner 3", "phone": "", "password": "ChangeMeOwner3!2026"}
    ]'::jsonb;
    v_item JSONB;
    v_user_id UUID;
    v_email TEXT;
BEGIN
    FOR v_item IN SELECT * FROM jsonb_array_elements(v_owners) LOOP
        v_email := lower(v_item->>'email');

        SELECT id INTO v_user_id FROM auth.users WHERE lower(email) = v_email;

        IF v_user_id IS NULL THEN
            v_user_id := gen_random_uuid();
            INSERT INTO auth.users (
                instance_id,
                id,
                aud,
                role,
                email,
                encrypted_password,
                email_confirmed_at,
                raw_app_meta_data,
                raw_user_meta_data,
                created_at,
                updated_at,
                confirmation_token,
                email_change,
                email_change_token_new,
                recovery_token
            ) VALUES (
                '00000000-0000-0000-0000-000000000000',
                v_user_id,
                'authenticated',
                'authenticated',
                v_email,
                crypt(v_item->>'password', gen_salt('bf')),
                now(),
                '{"provider":"email","providers":["email"]}'::jsonb,
                jsonb_build_object('full_name', v_item->>'name'),
                now(),
                now(),
                '', '', '', ''
            );

            INSERT INTO auth.identities (
                id, user_id, identity_data, provider, provider_id, last_sign_in_at, created_at, updated_at
            ) VALUES (
                gen_random_uuid(),
                v_user_id,
                jsonb_build_object('sub', v_user_id::TEXT, 'email', v_email),
                'email',
                v_user_id::TEXT,
                now(),
                now(),
                now()
            );
        END IF;

        INSERT INTO public.owners (id, full_name, email, phone, role, is_active)
        VALUES (
            v_user_id,
            v_item->>'name',
            v_email,
            NULLIF(v_item->>'phone', ''),
            'owner',
            true
        )
        ON CONFLICT (id) DO UPDATE
            SET full_name = EXCLUDED.full_name,
                email = EXCLUDED.email,
                is_active = true;
    END LOOP;
END $$;
