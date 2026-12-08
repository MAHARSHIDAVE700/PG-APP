-- ============================================================================
-- Central PG Management System - Migration 002: RLS, Audit Triggers & Realtime
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Helper Functions for Owner Authentication
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.is_active_owner()
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM public.owners
        WHERE id = (SELECT auth.uid())
          AND is_active = true
    );
$$;

CREATE OR REPLACE FUNCTION public.current_owner_name()
RETURNS TEXT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
    SELECT COALESCE(
        (SELECT full_name FROM public.owners WHERE id = (SELECT auth.uid())),
        'System'
    );
$$;

-- ----------------------------------------------------------------------------
-- 2. Audit Field Triggers
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.trg_set_full_audit()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_name TEXT := public.current_owner_name();
BEGIN
    IF TG_OP = 'INSERT' THEN
        NEW.created_by := COALESCE(NEW.created_by, v_uid);
        NEW.created_by_name := COALESCE(NULLIF(NEW.created_by_name, ''), v_name);
        NEW.created_at := COALESCE(NEW.created_at, now());
        NEW.updated_by := COALESCE(NEW.updated_by, v_uid);
        NEW.updated_by_name := COALESCE(NULLIF(NEW.updated_by_name, ''), v_name);
        NEW.updated_at := now();
    ELSIF TG_OP = 'UPDATE' THEN
        NEW.created_by := OLD.created_by;
        NEW.created_by_name := OLD.created_by_name;
        NEW.created_at := OLD.created_at;
        NEW.updated_by := COALESCE(v_uid, NEW.updated_by);
        NEW.updated_by_name := CASE WHEN v_uid IS NOT NULL THEN v_name ELSE COALESCE(NEW.updated_by_name, OLD.updated_by_name) END;
        NEW.updated_at := now();
    END IF;
    RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.trg_set_insert_audit_only()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_name TEXT := public.current_owner_name();
BEGIN
    NEW.created_by := COALESCE(NEW.created_by, v_uid);
    NEW.created_by_name := COALESCE(NULLIF(NEW.created_by_name, ''), v_name);
    NEW.created_at := COALESCE(NEW.created_at, now());
    RETURN NEW;
END;
$$;

-- Prevent overwriting historical payments or expenses
CREATE OR REPLACE FUNCTION public.trg_prevent_ledger_overwrite()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = public
AS $$
BEGIN
    RAISE EXCEPTION 'Historical % records are immutable and cannot be updated or deleted.', TG_TABLE_NAME;
END;
$$;

-- Attach audit triggers to mutable tables
DO $$
DECLARE
    tbl TEXT;
BEGIN
    FOREACH tbl IN ARRAY ARRAY[
        'branches', 'rooms_beds', 'residents', 'food_meals',
        'staff', 'staff_attendance', 'complaints', 'app_settings'
    ] LOOP
        EXECUTE format('DROP TRIGGER IF EXISTS set_audit_%I ON public.%I;', tbl, tbl);
        EXECUTE format(
            'CREATE TRIGGER set_audit_%I BEFORE INSERT OR UPDATE ON public.%I FOR EACH ROW EXECUTE FUNCTION public.trg_set_full_audit();',
            tbl, tbl
        );
    END LOOP;
END $$;

-- Attach insert-only + immutability triggers to fee_payments & expenses
DROP TRIGGER IF EXISTS set_audit_fee_payments ON public.fee_payments;
CREATE TRIGGER set_audit_fee_payments
    BEFORE INSERT ON public.fee_payments
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_insert_audit_only();

DROP TRIGGER IF EXISTS prevent_overwrite_fee_payments ON public.fee_payments;
CREATE TRIGGER prevent_overwrite_fee_payments
    BEFORE UPDATE OR DELETE ON public.fee_payments
    FOR EACH ROW EXECUTE FUNCTION public.trg_prevent_ledger_overwrite();

DROP TRIGGER IF EXISTS set_audit_expenses ON public.expenses;
CREATE TRIGGER set_audit_expenses
    BEFORE INSERT ON public.expenses
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_insert_audit_only();

DROP TRIGGER IF EXISTS prevent_overwrite_expenses ON public.expenses;
CREATE TRIGGER prevent_overwrite_expenses
    BEFORE UPDATE OR DELETE ON public.expenses
    FOR EACH ROW EXECUTE FUNCTION public.trg_prevent_ledger_overwrite();

-- Keep resident room_number synced if an occupied bed's room_number is edited
CREATE OR REPLACE FUNCTION public.trg_sync_bed_room_to_resident()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
    IF NEW.current_resident_id IS NOT NULL AND NEW.room_number IS DISTINCT FROM OLD.room_number THEN
        UPDATE public.residents
        SET room_number = NEW.room_number
        WHERE id = NEW.current_resident_id;
    END IF;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS sync_bed_room_to_resident ON public.rooms_beds;
CREATE TRIGGER sync_bed_room_to_resident
    AFTER UPDATE OF room_number ON public.rooms_beds
    FOR EACH ROW EXECUTE FUNCTION public.trg_sync_bed_room_to_resident();

-- ----------------------------------------------------------------------------
-- 3. Activity Logs Trigger
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.trg_log_activity()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_new JSONB := CASE WHEN TG_OP IN ('INSERT', 'UPDATE') THEN to_jsonb(NEW) ELSE NULL END;
    v_old JSONB := CASE WHEN TG_OP IN ('UPDATE', 'DELETE') THEN to_jsonb(OLD) ELSE NULL END;
    v_rec JSONB := COALESCE(v_new, v_old);
    v_rec_id UUID;
    v_rec_code TEXT;
BEGIN
    BEGIN
        v_rec_id := (v_rec ->> 'id')::UUID;
    EXCEPTION WHEN OTHERS THEN
        v_rec_id := NULL;
    END;

    v_rec_code := COALESCE(
        v_rec ->> 'resident_code',
        v_rec ->> 'bed_code',
        v_rec ->> 'payment_code',
        v_rec ->> 'expense_code',
        v_rec ->> 'meal_entry_code',
        v_rec ->> 'staff_code',
        v_rec ->> 'attendance_code',
        v_rec ->> 'complaint_code',
        v_rec ->> 'branch_code'
    );

    INSERT INTO public.activity_logs (
        actor_id, actor_name, table_name, record_id, record_code, action, old_data, new_data
    ) VALUES (
        auth.uid(),
        public.current_owner_name(),
        TG_TABLE_NAME,
        v_rec_id,
        v_rec_code,
        TG_OP,
        v_old,
        v_new
    );

    RETURN COALESCE(NEW, OLD);
END;
$$;

DO $$
DECLARE
    tbl TEXT;
BEGIN
    FOREACH tbl IN ARRAY ARRAY[
        'branches', 'rooms_beds', 'residents', 'fee_payments', 'expenses',
        'food_meals', 'staff', 'staff_attendance', 'complaints', 'app_settings'
    ] LOOP
        EXECUTE format('DROP TRIGGER IF EXISTS log_activity_%I ON public.%I;', tbl, tbl);
        EXECUTE format(
            'CREATE TRIGGER log_activity_%I AFTER INSERT OR UPDATE OR DELETE ON public.%I FOR EACH ROW EXECUTE FUNCTION public.trg_log_activity();',
            tbl, tbl
        );
    END LOOP;
END $$;

-- ----------------------------------------------------------------------------
-- 4. Enable Row Level Security (Owner-Only Access on ALL Tables)
-- ----------------------------------------------------------------------------
ALTER TABLE public.owners ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.branches ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.rooms_beds ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.residents ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.fee_payments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.expenses ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.food_meals ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.staff ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.staff_attendance ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.complaints ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.id_sequences ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.app_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.activity_logs ENABLE ROW LEVEL SECURITY;

-- Owners: active owners can view all 3 owners and update only their own profile name/phone
DROP POLICY IF EXISTS owners_select ON public.owners;
CREATE POLICY owners_select ON public.owners
    FOR SELECT TO authenticated USING (public.is_active_owner());

DROP POLICY IF EXISTS owners_update_self ON public.owners;
CREATE POLICY owners_update_self ON public.owners
    FOR UPDATE TO authenticated USING (public.is_active_owner() AND id = (SELECT auth.uid()))
    WITH CHECK (public.is_active_owner() AND id = (SELECT auth.uid()));

-- Mutable operational tables: owner-only SELECT, INSERT, UPDATE (no hard DELETE of historical records)
DO $$
DECLARE
    tbl TEXT;
BEGIN
    FOREACH tbl IN ARRAY ARRAY[
        'branches', 'rooms_beds', 'residents', 'food_meals',
        'staff', 'staff_attendance', 'complaints', 'id_sequences', 'app_settings'
    ] LOOP
        EXECUTE format('DROP POLICY IF EXISTS %I_owner_select ON public.%I;', tbl, tbl);
        EXECUTE format('CREATE POLICY %I_owner_select ON public.%I FOR SELECT TO authenticated USING (public.is_active_owner());', tbl, tbl);

        EXECUTE format('DROP POLICY IF EXISTS %I_owner_insert ON public.%I;', tbl, tbl);
        EXECUTE format('CREATE POLICY %I_owner_insert ON public.%I FOR INSERT TO authenticated WITH CHECK (public.is_active_owner());', tbl, tbl);

        EXECUTE format('DROP POLICY IF EXISTS %I_owner_update ON public.%I;', tbl, tbl);
        EXECUTE format('CREATE POLICY %I_owner_update ON public.%I FOR UPDATE TO authenticated USING (public.is_active_owner()) WITH CHECK (public.is_active_owner());', tbl, tbl);
    END LOOP;
END $$;

-- Allow deletion only on food_meals or staff_attendance corrections if needed? Keep delete restricted or owner-only on non-financial tables:
DROP POLICY IF EXISTS food_meals_owner_delete ON public.food_meals;
CREATE POLICY food_meals_owner_delete ON public.food_meals
    FOR DELETE TO authenticated USING (public.is_active_owner());

-- Append-only ledgers (fee_payments, expenses): SELECT & INSERT only
DROP POLICY IF EXISTS fee_payments_owner_select ON public.fee_payments;
CREATE POLICY fee_payments_owner_select ON public.fee_payments
    FOR SELECT TO authenticated USING (public.is_active_owner());

DROP POLICY IF EXISTS fee_payments_owner_insert ON public.fee_payments;
CREATE POLICY fee_payments_owner_insert ON public.fee_payments
    FOR INSERT TO authenticated WITH CHECK (public.is_active_owner());

DROP POLICY IF EXISTS expenses_owner_select ON public.expenses;
CREATE POLICY expenses_owner_select ON public.expenses
    FOR SELECT TO authenticated USING (public.is_active_owner());

DROP POLICY IF EXISTS expenses_owner_insert ON public.expenses;
CREATE POLICY expenses_owner_insert ON public.expenses
    FOR INSERT TO authenticated WITH CHECK (public.is_active_owner());

-- Activity logs: SELECT only (written by SECURITY DEFINER trigger)
DROP POLICY IF EXISTS activity_logs_owner_select ON public.activity_logs;
CREATE POLICY activity_logs_owner_select ON public.activity_logs
    FOR SELECT TO authenticated USING (public.is_active_owner());

-- ----------------------------------------------------------------------------
-- 5. Secure Document Storage Bucket (KYC ID Proofs & Expense Bills)
-- ----------------------------------------------------------------------------
INSERT INTO storage.buckets (id, name, public)
VALUES ('pg-documents', 'pg-documents', false)
ON CONFLICT (id) DO NOTHING;

DROP POLICY IF EXISTS pg_docs_owner_select ON storage.objects;
CREATE POLICY pg_docs_owner_select ON storage.objects
    FOR SELECT TO authenticated USING (bucket_id = 'pg-documents' AND public.is_active_owner());

DROP POLICY IF EXISTS pg_docs_owner_insert ON storage.objects;
CREATE POLICY pg_docs_owner_insert ON storage.objects
    FOR INSERT TO authenticated WITH CHECK (bucket_id = 'pg-documents' AND public.is_active_owner());

DROP POLICY IF EXISTS pg_docs_owner_update ON storage.objects;
CREATE POLICY pg_docs_owner_update ON storage.objects
    FOR UPDATE TO authenticated USING (bucket_id = 'pg-documents' AND public.is_active_owner());

DROP POLICY IF EXISTS pg_docs_owner_delete ON storage.objects;
CREATE POLICY pg_docs_owner_delete ON storage.objects
    FOR DELETE TO authenticated USING (bucket_id = 'pg-documents' AND public.is_active_owner());

-- ----------------------------------------------------------------------------
-- 6. Enable Supabase Realtime Replication
-- ----------------------------------------------------------------------------
DO $$
DECLARE
    tbl TEXT;
BEGIN
    FOREACH tbl IN ARRAY ARRAY[
        'branches', 'rooms_beds', 'residents', 'fee_payments', 'expenses',
        'food_meals', 'staff', 'staff_attendance', 'complaints', 'activity_logs'
    ] LOOP
        BEGIN
            EXECUTE format('ALTER PUBLICATION supabase_realtime ADD TABLE public.%I;', tbl);
        EXCEPTION WHEN duplicate_object THEN
            NULL;
        END;
    END LOOP;
END $$;
