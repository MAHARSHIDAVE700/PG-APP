-- ============================================================================
-- Central PG Management System - Migration 003: Views & Atomic RPCs
-- Reproduces Sheet 1 (Dashboard) formulas, Rent Dues, Bed Allocation & Backup
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Sequential Business ID Generator (R001, S001, PAY-0001, EXP-0001, etc.)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.next_business_code(p_prefix TEXT, p_separator TEXT DEFAULT '')
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_val BIGINT;
    v_pad INTEGER;
BEGIN
    IF NOT public.is_active_owner() THEN
        RAISE EXCEPTION 'Unauthorized';
    END IF;

    INSERT INTO public.id_sequences (prefix, last_value, padding)
    VALUES (p_prefix, 1, 3)
    ON CONFLICT (prefix) DO UPDATE
        SET last_value = public.id_sequences.last_value + 1
    RETURNING last_value, padding INTO v_val, v_pad;

    RETURN p_prefix || p_separator || LPAD(v_val::TEXT, v_pad, '0');
END;
$$;

-- ----------------------------------------------------------------------------
-- 2. Sheet 1: મુખ્ય ડેશબોર્ડ Overall KPI View
-- ----------------------------------------------------------------------------
CREATE OR REPLACE VIEW public.v_dashboard_kpis
WITH (security_invoker = true) AS
WITH month_bounds AS (
    SELECT
        date_trunc('month', CURRENT_DATE)::DATE AS month_start,
        (date_trunc('month', CURRENT_DATE) + INTERVAL '1 month')::DATE AS next_month_start
)
SELECT
    (SELECT COUNT(*)::INT FROM public.branches WHERE is_active = true) AS total_branches,
    (SELECT COALESCE(SUM(bed_capacity), 0)::INT FROM public.branches WHERE is_active = true) AS total_bed_capacity,
    (SELECT COUNT(*)::INT FROM public.rooms_beds WHERE status = 'Occupied') AS occupied_beds,
    (SELECT COUNT(*)::INT FROM public.rooms_beds WHERE status = 'Available') AS available_beds,
    (SELECT COUNT(*)::INT FROM public.rooms_beds WHERE status = 'Maintenance') AS maintenance_beds,
    (SELECT COUNT(*)::INT FROM public.residents WHERE status = 'Active') AS active_residents,
    (SELECT COUNT(*)::INT FROM public.residents WHERE status = 'Notice Given') AS notice_given_residents,
    (SELECT COALESCE(SUM(fp.amount_received), 0)::NUMERIC(12,2)
     FROM public.fee_payments fp, month_bounds mb
     WHERE fp.payment_date >= mb.month_start AND fp.payment_date < mb.next_month_start) AS current_month_collected_fees,
    (SELECT COALESCE(SUM(ex.amount), 0)::NUMERIC(12,2)
     FROM public.expenses ex, month_bounds mb
     WHERE ex.expense_date >= mb.month_start AND ex.expense_date < mb.next_month_start) AS current_month_expenses,
    (SELECT COUNT(*)::INT FROM public.complaints WHERE status = 'Open') AS open_complaints,
    (SELECT COUNT(*)::INT FROM public.complaints WHERE status = 'In Progress') AS in_progress_complaints;

-- ----------------------------------------------------------------------------
-- 3. Sheet 1: Branch-Wise Summary View (Columns D..G + Financial Totals)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE VIEW public.v_branch_dashboard_summary
WITH (security_invoker = true) AS
WITH month_bounds AS (
    SELECT
        date_trunc('month', CURRENT_DATE)::DATE AS month_start,
        (date_trunc('month', CURRENT_DATE) + INTERVAL '1 month')::DATE AS next_month_start
)
SELECT
    b.id AS branch_id,
    b.branch_code,
    b.name AS branch_name,
    b.bed_capacity AS total_beds,
    b.manager_name,
    COALESCE(rb.occupied_beds, 0)::INT AS occupied_beds,
    COALESCE(rb.available_beds, 0)::INT AS available_beds,
    COALESCE(rb.maintenance_beds, 0)::INT AS maintenance_beds,
    COALESCE(rb.physical_beds_count, 0)::INT AS physical_beds_count,
    COALESCE(res.active_residents, 0)::INT AS active_residents,
    COALESCE(fp.month_fees, 0)::NUMERIC(12,2) AS current_month_fees,
    COALESCE(ex.month_expenses, 0)::NUMERIC(12,2) AS current_month_expenses,
    COALESCE(cmp.open_complaints, 0)::INT AS open_complaints
FROM public.branches b
LEFT JOIN (
    SELECT
        branch_id,
        COUNT(*) AS physical_beds_count,
        COUNT(*) FILTER (WHERE status = 'Occupied') AS occupied_beds,
        COUNT(*) FILTER (WHERE status = 'Available') AS available_beds,
        COUNT(*) FILTER (WHERE status = 'Maintenance') AS maintenance_beds
    FROM public.rooms_beds
    GROUP BY branch_id
) rb ON rb.branch_id = b.id
LEFT JOIN (
    SELECT branch_id, COUNT(*) AS active_residents
    FROM public.residents
    WHERE status = 'Active'
    GROUP BY branch_id
) res ON res.branch_id = b.id
LEFT JOIN (
    SELECT fp.branch_id, SUM(fp.amount_received) AS month_fees
    FROM public.fee_payments fp, month_bounds mb
    WHERE fp.payment_date >= mb.month_start AND fp.payment_date < mb.next_month_start
    GROUP BY fp.branch_id
) fp ON fp.branch_id = b.id
LEFT JOIN (
    SELECT ex.branch_id, SUM(ex.amount) AS month_expenses
    FROM public.expenses ex, month_bounds mb
    WHERE ex.expense_date >= mb.month_start AND ex.expense_date < mb.next_month_start
    GROUP BY ex.branch_id
) ex ON ex.branch_id = b.id
LEFT JOIN (
    SELECT branch_id, COUNT(*) AS open_complaints
    FROM public.complaints
    WHERE status = 'Open'
    GROUP BY branch_id
) cmp ON cmp.branch_id = b.id
WHERE b.is_active = true
ORDER BY b.branch_code;

-- ----------------------------------------------------------------------------
-- 4. Resident Monthly Dues & Partial Payment Tracker (No Double Counting)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_resident_monthly_dues(p_fee_month TEXT)
RETURNS TABLE (
    resident_id UUID,
    resident_code TEXT,
    full_name TEXT,
    mobile_number TEXT,
    branch_id UUID,
    branch_name TEXT,
    room_number TEXT,
    bed_code TEXT,
    status resident_status,
    fee_due_day INTEGER,
    monthly_fee NUMERIC(12,2),
    paid_amount NUMERIC(12,2),
    pending_amount NUMERIC(12,2),
    payment_count INTEGER
)
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = public
AS $$
DECLARE
    v_month_start DATE := to_date(p_fee_month || '-01', 'YYYY-MM-DD');
    v_month_end DATE := (v_month_start + INTERVAL '1 month' - INTERVAL '1 day')::DATE;
BEGIN
    RETURN QUERY
    SELECT
        r.id AS resident_id,
        r.resident_code,
        r.full_name,
        r.mobile_number,
        r.branch_id,
        b.name AS branch_name,
        r.room_number,
        r.bed_code_snapshot AS bed_code,
        r.status,
        r.fee_due_day,
        r.monthly_fee,
        COALESCE(SUM(fp.amount_received), 0)::NUMERIC(12,2) AS paid_amount,
        GREATEST(r.monthly_fee - COALESCE(SUM(fp.amount_received), 0), 0)::NUMERIC(12,2) AS pending_amount,
        COUNT(fp.id)::INT AS payment_count
    FROM public.residents r
    JOIN public.branches b ON b.id = r.branch_id
    LEFT JOIN public.fee_payments fp
        ON fp.resident_id = r.id AND fp.fee_month = p_fee_month
    WHERE r.join_date <= v_month_end
      AND (r.vacated_date IS NULL OR r.vacated_date >= v_month_start)
    GROUP BY r.id, b.name
    ORDER BY pending_amount DESC, r.resident_code ASC;
END;
$$;

-- ----------------------------------------------------------------------------
-- 5. Atomic Bed Assignment, Transfer & Vacate RPCs
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.rpc_admit_resident_with_bed(
    p_resident_code TEXT,
    p_full_name TEXT,
    p_mobile_number TEXT,
    p_emergency_contact TEXT,
    p_bed_id UUID,
    p_join_date DATE,
    p_monthly_fee NUMERIC,
    p_fee_due_day INTEGER DEFAULT 5,
    p_status resident_status DEFAULT 'Active',
    p_id_proof_path TEXT DEFAULT NULL,
    p_notes TEXT DEFAULT NULL
)
RETURNS public.residents
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_bed public.rooms_beds%ROWTYPE;
    v_resident public.residents%ROWTYPE;
    v_code TEXT;
BEGIN
    IF NOT public.is_active_owner() THEN
        RAISE EXCEPTION 'Unauthorized';
    END IF;

    IF p_status = 'Vacated' THEN
        RAISE EXCEPTION 'Cannot admit a new resident with Vacated status';
    END IF;

    -- Lock bed row to prevent concurrent double assignment across 3 owners
    SELECT * INTO v_bed
    FROM public.rooms_beds
    WHERE id = p_bed_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Bed not found';
    END IF;

    IF v_bed.status <> 'Available' OR v_bed.current_resident_id IS NOT NULL THEN
        RAISE EXCEPTION 'Bed % is currently % and cannot be assigned', v_bed.bed_code, v_bed.status;
    END IF;

    v_code := COALESCE(NULLIF(trim(p_resident_code), ''), public.next_business_code('R', ''));

    INSERT INTO public.residents (
        resident_code, full_name, mobile_number, emergency_contact,
        branch_id, room_number, bed_id, bed_code_snapshot,
        join_date, monthly_fee, fee_due_day, status,
        id_proof_storage_path, notes
    ) VALUES (
        v_code, trim(p_full_name), trim(p_mobile_number), NULLIF(trim(p_emergency_contact), ''),
        v_bed.branch_id, v_bed.room_number, v_bed.id, v_bed.bed_code,
        p_join_date, p_monthly_fee, COALESCE(p_fee_due_day, 5), p_status,
        p_id_proof_path, p_notes
    )
    RETURNING * INTO v_resident;

    UPDATE public.rooms_beds
    SET status = 'Occupied',
        current_resident_id = v_resident.id
    WHERE id = v_bed.id;

    RETURN v_resident;
END;
$$;

CREATE OR REPLACE FUNCTION public.rpc_transfer_resident_bed(
    p_resident_id UUID,
    p_new_bed_id UUID
)
RETURNS public.residents
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_res public.residents%ROWTYPE;
    v_new_bed public.rooms_beds%ROWTYPE;
BEGIN
    IF NOT public.is_active_owner() THEN
        RAISE EXCEPTION 'Unauthorized';
    END IF;

    SELECT * INTO v_res FROM public.residents WHERE id = p_resident_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Resident not found';
    END IF;
    IF v_res.status = 'Vacated' THEN
        RAISE EXCEPTION 'Cannot assign a bed to a vacated resident';
    END IF;

    SELECT * INTO v_new_bed FROM public.rooms_beds WHERE id = p_new_bed_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Target bed not found';
    END IF;
    IF v_new_bed.status <> 'Available' OR v_new_bed.current_resident_id IS NOT NULL THEN
        RAISE EXCEPTION 'Target bed % is not available', v_new_bed.bed_code;
    END IF;

    -- Free previous bed if assigned
    IF v_res.bed_id IS NOT NULL THEN
        UPDATE public.rooms_beds
        SET status = 'Available',
            current_resident_id = NULL
        WHERE id = v_res.bed_id AND current_resident_id = v_res.id;
    END IF;

    -- Occupy new bed and update resident
    UPDATE public.rooms_beds
    SET status = 'Occupied',
        current_resident_id = v_res.id
    WHERE id = v_new_bed.id;

    UPDATE public.residents
    SET branch_id = v_new_bed.branch_id,
        room_number = v_new_bed.room_number,
        bed_id = v_new_bed.id,
        bed_code_snapshot = v_new_bed.bed_code
    WHERE id = v_res.id
    RETURNING * INTO v_res;

    RETURN v_res;
END;
$$;

CREATE OR REPLACE FUNCTION public.rpc_vacate_resident(
    p_resident_id UUID,
    p_vacated_date DATE DEFAULT CURRENT_DATE,
    p_notes TEXT DEFAULT NULL
)
RETURNS public.residents
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_res public.residents%ROWTYPE;
BEGIN
    IF NOT public.is_active_owner() THEN
        RAISE EXCEPTION 'Unauthorized';
    END IF;

    SELECT * INTO v_res FROM public.residents WHERE id = p_resident_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Resident not found';
    END IF;

    -- Release bed without deleting historical resident or payment records
    IF v_res.bed_id IS NOT NULL THEN
        UPDATE public.rooms_beds
        SET status = 'Available',
            current_resident_id = NULL
        WHERE id = v_res.bed_id AND current_resident_id = v_res.id;
    END IF;

    UPDATE public.residents
    SET status = 'Vacated',
        vacated_date = COALESCE(p_vacated_date, CURRENT_DATE),
        bed_id = NULL,
        notes = COALESCE(NULLIF(p_notes, ''), notes)
    WHERE id = v_res.id
    RETURNING * INTO v_res;

    RETURN v_res;
END;
$$;

-- ----------------------------------------------------------------------------
-- 6. Atomic Payment & Expense Insert RPCs (Auto-ID + Receipt Number)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.rpc_record_fee_payment(
    p_resident_id UUID,
    p_amount_received NUMERIC,
    p_payment_mode payment_mode_enum,
    p_fee_month TEXT,
    p_payment_date DATE DEFAULT CURRENT_DATE,
    p_notes TEXT DEFAULT NULL
)
RETURNS public.fee_payments
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_res public.residents%ROWTYPE;
    v_pay_code TEXT;
    v_receipt TEXT;
    v_payment public.fee_payments%ROWTYPE;
BEGIN
    IF NOT public.is_active_owner() THEN
        RAISE EXCEPTION 'Unauthorized';
    END IF;

    SELECT * INTO v_res FROM public.residents WHERE id = p_resident_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Resident not found';
    END IF;

    v_pay_code := public.next_business_code('PAY', '-');
    v_receipt := 'RCP-' || replace(p_fee_month, '-', '') || '-' || substring(v_pay_code FROM 5);

    INSERT INTO public.fee_payments (
        payment_code, payment_date, resident_id, resident_name_snapshot,
        branch_id, amount_received, payment_mode, fee_month,
        receipt_number, received_by_owner_id, received_by_name, notes
    ) VALUES (
        v_pay_code, COALESCE(p_payment_date, CURRENT_DATE), v_res.id, v_res.full_name,
        v_res.branch_id, p_amount_received, p_payment_mode, p_fee_month,
        v_receipt, auth.uid(), public.current_owner_name(), p_notes
    )
    RETURNING * INTO v_payment;

    RETURN v_payment;
END;
$$;

CREATE OR REPLACE FUNCTION public.rpc_record_expense(
    p_branch_id UUID,
    p_category expense_category_enum,
    p_amount NUMERIC,
    p_paid_to TEXT,
    p_payment_mode payment_mode_enum,
    p_expense_date DATE DEFAULT CURRENT_DATE,
    p_bill_reference TEXT DEFAULT NULL,
    p_bill_attachment_path TEXT DEFAULT NULL,
    p_notes TEXT DEFAULT NULL
)
RETURNS public.expenses
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_exp_code TEXT;
    v_expense public.expenses%ROWTYPE;
BEGIN
    IF NOT public.is_active_owner() THEN
        RAISE EXCEPTION 'Unauthorized';
    END IF;

    v_exp_code := public.next_business_code('EXP', '-');

    INSERT INTO public.expenses (
        expense_code, expense_date, branch_id, category, amount,
        paid_to, payment_mode, bill_reference, bill_attachment_path,
        entered_by_owner_id, entered_by_name, notes
    ) VALUES (
        v_exp_code, COALESCE(p_expense_date, CURRENT_DATE), p_branch_id, p_category, p_amount,
        trim(p_paid_to), p_payment_mode, NULLIF(trim(p_bill_reference), ''), p_bill_attachment_path,
        auth.uid(), public.current_owner_name(), p_notes
    )
    RETURNING * INTO v_expense;

    RETURN v_expense;
END;
$$;

-- ----------------------------------------------------------------------------
-- 7. Full Database Backup Export & Non-Destructive Restore RPCs
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.rpc_export_full_backup()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
    IF NOT public.is_active_owner() THEN
        RAISE EXCEPTION 'Unauthorized';
    END IF;

    RETURN jsonb_build_object(
        'exported_at', now(),
        'exported_by', public.current_owner_name(),
        'schema_version', '1.0.0',
        'branches', COALESCE((SELECT jsonb_agg(t ORDER BY t.branch_code) FROM public.branches t), '[]'::jsonb),
        'rooms_beds', COALESCE((SELECT jsonb_agg(t ORDER BY t.bed_code) FROM public.rooms_beds t), '[]'::jsonb),
        'residents', COALESCE((SELECT jsonb_agg(t ORDER BY t.resident_code) FROM public.residents t), '[]'::jsonb),
        'fee_payments', COALESCE((SELECT jsonb_agg(t ORDER BY t.payment_date, t.payment_code) FROM public.fee_payments t), '[]'::jsonb),
        'expenses', COALESCE((SELECT jsonb_agg(t ORDER BY t.expense_date, t.expense_code) FROM public.expenses t), '[]'::jsonb),
        'food_meals', COALESCE((SELECT jsonb_agg(t ORDER BY t.meal_date, t.meal_entry_code) FROM public.food_meals t), '[]'::jsonb),
        'staff', COALESCE((SELECT jsonb_agg(t ORDER BY t.staff_code) FROM public.staff t), '[]'::jsonb),
        'staff_attendance', COALESCE((SELECT jsonb_agg(t ORDER BY t.attendance_date, t.attendance_code) FROM public.staff_attendance t), '[]'::jsonb),
        'complaints', COALESCE((SELECT jsonb_agg(t ORDER BY t.reported_date, t.complaint_code) FROM public.complaints t), '[]'::jsonb),
        'id_sequences', COALESCE((SELECT jsonb_agg(t ORDER BY t.prefix) FROM public.id_sequences t), '[]'::jsonb),
        'app_settings', COALESCE((SELECT jsonb_agg(t) FROM public.app_settings t), '[]'::jsonb)
    );
END;
$$;

-- Non-destructive restore: inserts missing records from a JSON backup snapshot
-- without overwriting immutable financial ledger records.
CREATE OR REPLACE FUNCTION public.rpc_restore_backup_merge(p_backup JSONB)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_inserted JSONB := '{}'::jsonb;
    v_count INT;
BEGIN
    IF NOT public.is_active_owner() THEN
        RAISE EXCEPTION 'Unauthorized';
    END IF;

    IF p_backup IS NULL OR jsonb_typeof(p_backup) <> 'object' THEN
        RAISE EXCEPTION 'Invalid backup JSON payload';
    END IF;

    -- 1. Branches
    INSERT INTO public.branches (id, branch_code, name, bed_capacity, manager_name, contact_number, address, notes, is_active)
    SELECT (x->>'id')::UUID, x->>'branch_code', x->>'name', (x->>'bed_capacity')::INT,
           COALESCE(x->>'manager_name', 'Common Manager'), x->>'contact_number', x->>'address', x->>'notes',
           COALESCE((x->>'is_active')::BOOLEAN, true)
    FROM jsonb_array_elements(COALESCE(p_backup->'branches', '[]'::jsonb)) AS x
    ON CONFLICT (id) DO NOTHING;
    GET DIAGNOSTICS v_count = ROW_COUNT;
    v_inserted := v_inserted || jsonb_build_object('branches', v_count);

    -- 2. Staff
    INSERT INTO public.staff (id, staff_code, full_name, role, mobile_number, branch_id, is_all_branches, join_date, monthly_salary, status, notes)
    SELECT (x->>'id')::UUID, x->>'staff_code', x->>'full_name', x->>'role', x->>'mobile_number',
           NULLIF(x->>'branch_id', '')::UUID, COALESCE((x->>'is_all_branches')::BOOLEAN, false),
           (x->>'join_date')::DATE, COALESCE((x->>'monthly_salary')::NUMERIC, 0),
           COALESCE((x->>'status')::staff_status, 'Active'), x->>'notes'
    FROM jsonb_array_elements(COALESCE(p_backup->'staff', '[]'::jsonb)) AS x
    ON CONFLICT (id) DO NOTHING;
    GET DIAGNOSTICS v_count = ROW_COUNT;
    v_inserted := v_inserted || jsonb_build_object('staff', v_count);

    -- 3. Rooms & Beds (initially insert as Available/Maintenance if Occupied, then link residents)
    INSERT INTO public.rooms_beds (id, branch_id, room_number, bed_code, status, current_resident_id, monthly_rent, notes)
    SELECT (x->>'id')::UUID, (x->>'branch_id')::UUID, x->>'room_number', x->>'bed_code',
           CASE WHEN (x->>'status') = 'Maintenance' THEN 'Maintenance'::bed_status ELSE 'Available'::bed_status END,
           NULL, COALESCE((x->>'monthly_rent')::NUMERIC, 0), x->>'notes'
    FROM jsonb_array_elements(COALESCE(p_backup->'rooms_beds', '[]'::jsonb)) AS x
    ON CONFLICT (id) DO NOTHING;
    GET DIAGNOSTICS v_count = ROW_COUNT;
    v_inserted := v_inserted || jsonb_build_object('rooms_beds', v_count);

    -- 4. Residents
    INSERT INTO public.residents (id, resident_code, full_name, mobile_number, emergency_contact, branch_id, room_number, bed_id, bed_code_snapshot, join_date, monthly_fee, fee_due_day, status, vacated_date, id_proof_storage_path, notes)
    SELECT (x->>'id')::UUID, x->>'resident_code', x->>'full_name', x->>'mobile_number', x->>'emergency_contact',
           (x->>'branch_id')::UUID, x->>'room_number', NULLIF(x->>'bed_id', '')::UUID, x->>'bed_code_snapshot',
           (x->>'join_date')::DATE, (x->>'monthly_fee')::NUMERIC, COALESCE((x->>'fee_due_day')::INT, 5),
           (x->>'status')::resident_status, NULLIF(x->>'vacated_date', '')::DATE, x->>'id_proof_storage_path', x->>'notes'
    FROM jsonb_array_elements(COALESCE(p_backup->'residents', '[]'::jsonb)) AS x
    ON CONFLICT (id) DO NOTHING;
    GET DIAGNOSTICS v_count = ROW_COUNT;
    v_inserted := v_inserted || jsonb_build_object('residents', v_count);

    -- Re-link occupied beds from backup
    UPDATE public.rooms_beds rb
    SET status = 'Occupied',
        current_resident_id = (x->>'current_resident_id')::UUID
    FROM jsonb_array_elements(COALESCE(p_backup->'rooms_beds', '[]'::jsonb)) AS x
    WHERE rb.id = (x->>'id')::UUID
      AND x->>'status' = 'Occupied'
      AND NULLIF(x->>'current_resident_id', '') IS NOT NULL
      AND rb.current_resident_id IS NULL
      AND EXISTS (SELECT 1 FROM public.residents r WHERE r.id = (x->>'current_resident_id')::UUID AND r.status <> 'Vacated');

    -- 5. Fee Payments (append-only)
    INSERT INTO public.fee_payments (id, payment_code, payment_date, resident_id, resident_name_snapshot, branch_id, amount_received, payment_mode, fee_month, receipt_number, received_by_owner_id, received_by_name, notes)
    SELECT (x->>'id')::UUID, x->>'payment_code', (x->>'payment_date')::DATE, (x->>'resident_id')::UUID,
           x->>'resident_name_snapshot', (x->>'branch_id')::UUID, (x->>'amount_received')::NUMERIC,
           (x->>'payment_mode')::payment_mode_enum, x->>'fee_month', x->>'receipt_number',
           NULLIF(x->>'received_by_owner_id', '')::UUID, COALESCE(x->>'received_by_name', 'Restored'), x->>'notes'
    FROM jsonb_array_elements(COALESCE(p_backup->'fee_payments', '[]'::jsonb)) AS x
    ON CONFLICT (id) DO NOTHING;
    GET DIAGNOSTICS v_count = ROW_COUNT;
    v_inserted := v_inserted || jsonb_build_object('fee_payments', v_count);

    -- 6. Expenses (append-only)
    INSERT INTO public.expenses (id, expense_code, expense_date, branch_id, category, amount, paid_to, payment_mode, bill_reference, bill_attachment_path, entered_by_owner_id, entered_by_name, notes)
    SELECT (x->>'id')::UUID, x->>'expense_code', (x->>'expense_date')::DATE, (x->>'branch_id')::UUID,
           (x->>'category')::expense_category_enum, (x->>'amount')::NUMERIC, x->>'paid_to',
           (x->>'payment_mode')::payment_mode_enum, x->>'bill_reference', x->>'bill_attachment_path',
           NULLIF(x->>'entered_by_owner_id', '')::UUID, COALESCE(x->>'entered_by_name', 'Restored'), x->>'notes'
    FROM jsonb_array_elements(COALESCE(p_backup->'expenses', '[]'::jsonb)) AS x
    ON CONFLICT (id) DO NOTHING;
    GET DIAGNOSTICS v_count = ROW_COUNT;
    v_inserted := v_inserted || jsonb_build_object('expenses', v_count);

    -- 7. Food Meals
    INSERT INTO public.food_meals (id, meal_entry_code, meal_date, branch_id, meal_slot, menu_items, plates_required, plates_served, meal_cost, cook_or_supplier, notes)
    SELECT (x->>'id')::UUID, x->>'meal_entry_code', (x->>'meal_date')::DATE, (x->>'branch_id')::UUID,
           (x->>'meal_slot')::meal_slot_enum, x->>'menu_items', (x->>'plates_required')::INT,
           (x->>'plates_served')::INT, (x->>'meal_cost')::NUMERIC, x->>'cook_or_supplier', x->>'notes'
    FROM jsonb_array_elements(COALESCE(p_backup->'food_meals', '[]'::jsonb)) AS x
    ON CONFLICT (id) DO NOTHING;
    GET DIAGNOSTICS v_count = ROW_COUNT;
    v_inserted := v_inserted || jsonb_build_object('food_meals', v_count);

    -- 8. Staff Attendance
    INSERT INTO public.staff_attendance (id, attendance_code, attendance_date, staff_id, staff_name_snapshot, branch_id, shift, in_time, out_time, status, notes)
    SELECT (x->>'id')::UUID, x->>'attendance_code', (x->>'attendance_date')::DATE, (x->>'staff_id')::UUID,
           x->>'staff_name_snapshot', NULLIF(x->>'branch_id', '')::UUID, COALESCE(x->>'shift', 'Full Day'),
           NULLIF(x->>'in_time', '')::TIME, NULLIF(x->>'out_time', '')::TIME,
           (x->>'status')::attendance_status, x->>'notes'
    FROM jsonb_array_elements(COALESCE(p_backup->'staff_attendance', '[]'::jsonb)) AS x
    ON CONFLICT (id) DO NOTHING;
    GET DIAGNOSTICS v_count = ROW_COUNT;
    v_inserted := v_inserted || jsonb_build_object('staff_attendance', v_count);

    -- 9. Complaints
    INSERT INTO public.complaints (id, complaint_code, reported_date, branch_id, resident_id, complaint_type, description, status, assigned_to, assigned_staff_id, due_date, resolved_date, resolution_notes)
    SELECT (x->>'id')::UUID, x->>'complaint_code', (x->>'reported_date')::DATE, (x->>'branch_id')::UUID,
           NULLIF(x->>'resident_id', '')::UUID, x->>'complaint_type', x->>'description',
           (x->>'status')::complaint_status, x->>'assigned_to', NULLIF(x->>'assigned_staff_id', '')::UUID,
           NULLIF(x->>'due_date', '')::DATE, NULLIF(x->>'resolved_date', '')::DATE, x->>'resolution_notes'
    FROM jsonb_array_elements(COALESCE(p_backup->'complaints', '[]'::jsonb)) AS x
    ON CONFLICT (id) DO NOTHING;
    GET DIAGNOSTICS v_count = ROW_COUNT;
    v_inserted := v_inserted || jsonb_build_object('complaints', v_count);

    -- 10. Advance ID sequences to at least restored max
    INSERT INTO public.id_sequences (prefix, last_value, padding)
    SELECT x->>'prefix', (x->>'last_value')::BIGINT, (x->>'padding')::INT
    FROM jsonb_array_elements(COALESCE(p_backup->'id_sequences', '[]'::jsonb)) AS x
    ON CONFLICT (prefix) DO UPDATE
        SET last_value = GREATEST(public.id_sequences.last_value, EXCLUDED.last_value);

    INSERT INTO public.activity_logs (actor_id, actor_name, table_name, action, new_data)
    VALUES (auth.uid(), public.current_owner_name(), 'system_backup', 'RESTORE', v_inserted);

    RETURN v_inserted;
END;
$$;
