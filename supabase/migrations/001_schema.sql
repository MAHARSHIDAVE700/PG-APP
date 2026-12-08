-- ============================================================================
-- Central PG Management System - Migration 001: Core Schema & Constraints
-- Reference: Central_PG_Management_System.xlsx (All 12 Sheets)
-- ============================================================================

CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- ----------------------------------------------------------------------------
-- 1. Enumerated Types (matching Excel Data Validation Lists exactly)
-- ----------------------------------------------------------------------------
DO $$ BEGIN
    CREATE TYPE resident_status AS ENUM ('Active', 'Notice Given', 'Vacated');
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
    CREATE TYPE bed_status AS ENUM ('Available', 'Occupied', 'Maintenance');
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
    CREATE TYPE payment_mode_enum AS ENUM ('Cash', 'UPI', 'Bank Transfer', 'Other');
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
    CREATE TYPE expense_category_enum AS ENUM (
        'Food', 'Grocery', 'Electricity', 'Water', 'Internet',
        'Repairs', 'Cleaning', 'Staff Salary', 'Laundry', 'Other'
    );
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
    CREATE TYPE meal_slot_enum AS ENUM ('Breakfast', 'Lunch', 'Evening Snacks', 'Dinner');
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
    CREATE TYPE staff_status AS ENUM ('Active', 'Inactive');
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
    CREATE TYPE attendance_status AS ENUM ('Present', 'Absent', 'Half Day', 'Leave', 'Weekly Off');
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
    CREATE TYPE complaint_status AS ENUM ('Open', 'In Progress', 'Resolved', 'Closed');
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

-- ----------------------------------------------------------------------------
-- 2. Owners Table (Strictly 3 pre-provisioned Owner accounts; no public signup)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.owners (
    id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
    full_name TEXT NOT NULL,
    email TEXT NOT NULL UNIQUE,
    phone TEXT,
    role TEXT NOT NULL DEFAULT 'owner' CHECK (role = 'owner'),
    is_active BOOLEAN NOT NULL DEFAULT true,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ----------------------------------------------------------------------------
-- 3. Sheet 2: PG શાખાઓ -> branches
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.branches (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    branch_code TEXT NOT NULL UNIQUE,
    name TEXT NOT NULL UNIQUE,
    bed_capacity INTEGER NOT NULL CHECK (bed_capacity >= 0),
    manager_name TEXT NOT NULL DEFAULT 'Common Manager',
    contact_number TEXT,
    address TEXT,
    notes TEXT,
    is_active BOOLEAN NOT NULL DEFAULT true,
    created_by UUID REFERENCES public.owners(id),
    created_by_name TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by UUID REFERENCES public.owners(id),
    updated_by_name TEXT,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ----------------------------------------------------------------------------
-- 4. Sheet 4: રૂમ અને બેડ -> rooms_beds
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.rooms_beds (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    branch_id UUID NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
    room_number TEXT NOT NULL,
    bed_code TEXT NOT NULL UNIQUE, -- e.g. PG1-R01-B01
    status bed_status NOT NULL DEFAULT 'Available',
    current_resident_id UUID, -- FK added after residents table
    monthly_rent NUMERIC(12, 2) NOT NULL DEFAULT 0 CHECK (monthly_rent >= 0),
    notes TEXT,
    created_by UUID REFERENCES public.owners(id),
    created_by_name TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by UUID REFERENCES public.owners(id),
    updated_by_name TEXT,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT chk_bed_occupancy_consistency CHECK (
        (status = 'Occupied' AND current_resident_id IS NOT NULL) OR
        (status <> 'Occupied' AND current_resident_id IS NULL)
    )
);

-- ----------------------------------------------------------------------------
-- 5. Sheet 3: રહેવાસીઓ -> residents
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.residents (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    resident_code TEXT NOT NULL UNIQUE, -- e.g. R001
    full_name TEXT NOT NULL,
    mobile_number TEXT NOT NULL,
    emergency_contact TEXT,
    branch_id UUID NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
    room_number TEXT,
    bed_id UUID REFERENCES public.rooms_beds(id) ON DELETE SET NULL,
    bed_code_snapshot TEXT,
    join_date DATE NOT NULL DEFAULT CURRENT_DATE,
    monthly_fee NUMERIC(12, 2) NOT NULL CHECK (monthly_fee >= 0),
    fee_due_day INTEGER NOT NULL DEFAULT 5 CHECK (fee_due_day BETWEEN 1 AND 28),
    status resident_status NOT NULL DEFAULT 'Active',
    vacated_date DATE,
    id_proof_storage_path TEXT,
    notes TEXT,
    created_by UUID REFERENCES public.owners(id),
    created_by_name TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by UUID REFERENCES public.owners(id),
    updated_by_name TEXT,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT chk_resident_vacated_date CHECK (
        (status = 'Vacated' AND vacated_date IS NOT NULL) OR
        (status <> 'Vacated')
    )
);

-- Add FK & partial unique index preventing a resident from occupying multiple beds
ALTER TABLE public.rooms_beds
    DROP CONSTRAINT IF EXISTS fk_rooms_beds_current_resident;
ALTER TABLE public.rooms_beds
    ADD CONSTRAINT fk_rooms_beds_current_resident
    FOREIGN KEY (current_resident_id) REFERENCES public.residents(id) ON DELETE SET NULL;

CREATE UNIQUE INDEX IF NOT EXISTS uq_rooms_beds_active_resident
    ON public.rooms_beds (current_resident_id)
    WHERE current_resident_id IS NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS uq_residents_active_bed
    ON public.residents (bed_id)
    WHERE bed_id IS NOT NULL AND status <> 'Vacated';

-- ----------------------------------------------------------------------------
-- 6. Sheet 5: ફી ચુકવણી -> fee_payments (Append-Only Ledger)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.fee_payments (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    payment_code TEXT NOT NULL UNIQUE, -- e.g. PAY-0001
    payment_date DATE NOT NULL DEFAULT CURRENT_DATE,
    resident_id UUID NOT NULL REFERENCES public.residents(id) ON DELETE RESTRICT,
    resident_name_snapshot TEXT NOT NULL,
    branch_id UUID NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
    amount_received NUMERIC(12, 2) NOT NULL CHECK (amount_received > 0),
    payment_mode payment_mode_enum NOT NULL DEFAULT 'Cash',
    fee_month TEXT NOT NULL CHECK (fee_month ~ '^\d{4}-(0[1-9]|1[0-2])$'), -- YYYY-MM
    receipt_number TEXT NOT NULL UNIQUE,
    received_by_owner_id UUID REFERENCES public.owners(id),
    received_by_name TEXT NOT NULL,
    notes TEXT,
    created_by UUID REFERENCES public.owners(id),
    created_by_name TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ----------------------------------------------------------------------------
-- 7. Sheet 6: ખર્ચ -> expenses (Append-Only Ledger)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.expenses (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    expense_code TEXT NOT NULL UNIQUE, -- e.g. EXP-0001
    expense_date DATE NOT NULL DEFAULT CURRENT_DATE,
    branch_id UUID NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
    category expense_category_enum NOT NULL DEFAULT 'Other',
    amount NUMERIC(12, 2) NOT NULL CHECK (amount > 0),
    paid_to TEXT NOT NULL,
    payment_mode payment_mode_enum NOT NULL DEFAULT 'Cash',
    bill_reference TEXT,
    bill_attachment_path TEXT,
    entered_by_owner_id UUID REFERENCES public.owners(id),
    entered_by_name TEXT NOT NULL,
    notes TEXT,
    created_by UUID REFERENCES public.owners(id),
    created_by_name TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ----------------------------------------------------------------------------
-- 8. Sheet 7: ભોજન -> food_meals
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.food_meals (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    meal_entry_code TEXT NOT NULL UNIQUE, -- e.g. MEAL-0001
    meal_date DATE NOT NULL DEFAULT CURRENT_DATE,
    branch_id UUID NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
    meal_slot meal_slot_enum NOT NULL,
    menu_items TEXT NOT NULL,
    plates_required INTEGER NOT NULL DEFAULT 0 CHECK (plates_required >= 0),
    plates_served INTEGER NOT NULL DEFAULT 0 CHECK (plates_served >= 0),
    meal_cost NUMERIC(12, 2) NOT NULL DEFAULT 0 CHECK (meal_cost >= 0),
    cook_or_supplier TEXT,
    notes TEXT,
    created_by UUID REFERENCES public.owners(id),
    created_by_name TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by UUID REFERENCES public.owners(id),
    updated_by_name TEXT,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_food_meals_slot_per_day UNIQUE (meal_date, branch_id, meal_slot)
);

-- ----------------------------------------------------------------------------
-- 9. Sheet 8: સ્ટાફ -> staff
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.staff (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    staff_code TEXT NOT NULL UNIQUE, -- e.g. S001
    full_name TEXT NOT NULL,
    role TEXT NOT NULL,
    mobile_number TEXT NOT NULL,
    branch_id UUID REFERENCES public.branches(id) ON DELETE SET NULL,
    is_all_branches BOOLEAN NOT NULL DEFAULT false,
    join_date DATE NOT NULL DEFAULT CURRENT_DATE,
    monthly_salary NUMERIC(12, 2) NOT NULL DEFAULT 0 CHECK (monthly_salary >= 0),
    status staff_status NOT NULL DEFAULT 'Active',
    notes TEXT,
    created_by UUID REFERENCES public.owners(id),
    created_by_name TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by UUID REFERENCES public.owners(id),
    updated_by_name TEXT,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT chk_staff_branch_assignment CHECK (
        (is_all_branches = true) OR (branch_id IS NOT NULL)
    )
);

-- ----------------------------------------------------------------------------
-- 10. Sheet 9: સ્ટાફ હાજરી -> staff_attendance
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.staff_attendance (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    attendance_code TEXT NOT NULL UNIQUE, -- e.g. ATT-0001
    attendance_date DATE NOT NULL DEFAULT CURRENT_DATE,
    staff_id UUID NOT NULL REFERENCES public.staff(id) ON DELETE RESTRICT,
    staff_name_snapshot TEXT NOT NULL,
    branch_id UUID REFERENCES public.branches(id) ON DELETE SET NULL,
    shift TEXT NOT NULL DEFAULT 'Full Day',
    in_time TIME,
    out_time TIME,
    status attendance_status NOT NULL DEFAULT 'Present',
    notes TEXT,
    created_by UUID REFERENCES public.owners(id),
    created_by_name TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by UUID REFERENCES public.owners(id),
    updated_by_name TEXT,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_staff_attendance_per_day UNIQUE (attendance_date, staff_id)
);

-- ----------------------------------------------------------------------------
-- 11. Sheet 10: ફરિયાદો -> complaints
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.complaints (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    complaint_code TEXT NOT NULL UNIQUE, -- e.g. CMP-0001
    reported_date DATE NOT NULL DEFAULT CURRENT_DATE,
    branch_id UUID NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
    resident_id UUID REFERENCES public.residents(id) ON DELETE SET NULL,
    complaint_type TEXT NOT NULL,
    description TEXT NOT NULL,
    status complaint_status NOT NULL DEFAULT 'Open',
    assigned_to TEXT,
    assigned_staff_id UUID REFERENCES public.staff(id) ON DELETE SET NULL,
    due_date DATE,
    resolved_date DATE,
    resolution_notes TEXT,
    created_by UUID REFERENCES public.owners(id),
    created_by_name TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by UUID REFERENCES public.owners(id),
    updated_by_name TEXT,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ----------------------------------------------------------------------------
-- 12. Sheet 11 & 12: સેટિંગ્સ & એપ સેટઅપ -> id_sequences, app_settings, activity_logs
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.id_sequences (
    prefix TEXT PRIMARY KEY,
    last_value BIGINT NOT NULL DEFAULT 0,
    padding INTEGER NOT NULL DEFAULT 3 CHECK (padding BETWEEN 2 AND 8)
);

CREATE TABLE IF NOT EXISTS public.app_settings (
    id INTEGER PRIMARY KEY DEFAULT 1 CHECK (id = 1),
    config JSONB NOT NULL DEFAULT '{
        "default_fee_due_day": 5,
        "currency_symbol": "₹",
        "date_format": "dd-MMM-yyyy",
        "enable_gujarati_labels": true,
        "daily_report_hour": 21,
        "complaint_types": ["Plumbing", "Electrical", "Cleaning", "Food", "Wi-Fi/Internet", "Furniture", "Security", "Other"],
        "shifts": ["Full Day", "Morning", "Evening", "Night"]
    }'::jsonb,
    created_by UUID REFERENCES public.owners(id),
    created_by_name TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by UUID REFERENCES public.owners(id),
    updated_by_name TEXT,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.activity_logs (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    actor_id UUID REFERENCES public.owners(id),
    actor_name TEXT NOT NULL,
    table_name TEXT NOT NULL,
    record_id UUID,
    record_code TEXT,
    action TEXT NOT NULL CHECK (action IN ('INSERT', 'UPDATE', 'DELETE', 'RESTORE')),
    old_data JSONB,
    new_data JSONB,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ----------------------------------------------------------------------------
-- 13. Performance Indexes
-- ----------------------------------------------------------------------------
CREATE INDEX IF NOT EXISTS idx_rooms_beds_branch_status ON public.rooms_beds (branch_id, status);
CREATE INDEX IF NOT EXISTS idx_residents_branch_status ON public.residents (branch_id, status);
CREATE INDEX IF NOT EXISTS idx_fee_payments_date ON public.fee_payments (payment_date DESC);
CREATE INDEX IF NOT EXISTS idx_fee_payments_resident_month ON public.fee_payments (resident_id, fee_month);
CREATE INDEX IF NOT EXISTS idx_fee_payments_branch_date ON public.fee_payments (branch_id, payment_date DESC);
CREATE INDEX IF NOT EXISTS idx_expenses_date ON public.expenses (expense_date DESC);
CREATE INDEX IF NOT EXISTS idx_expenses_branch_date ON public.expenses (branch_id, expense_date DESC);
CREATE INDEX IF NOT EXISTS idx_food_meals_branch_date ON public.food_meals (branch_id, meal_date DESC);
CREATE INDEX IF NOT EXISTS idx_staff_attendance_date ON public.staff_attendance (attendance_date DESC);
CREATE INDEX IF NOT EXISTS idx_complaints_branch_status ON public.complaints (branch_id, status);
CREATE INDEX IF NOT EXISTS idx_activity_logs_created_at ON public.activity_logs (created_at DESC);
