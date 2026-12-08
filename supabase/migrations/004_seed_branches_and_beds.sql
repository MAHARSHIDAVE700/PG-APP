-- ============================================================================
-- Central PG Management System - Migration 004: Seed Branches, 46 Beds & Config
-- Matches Central_PG_Management_System.xlsx (PG શાખાઓ, રૂમ અને બેડ, સેટિંગ્સ)
-- ============================================================================

-- 1. Seed ID Sequences (from Sheet 11: સેટિંગ્સ & App Setup)
INSERT INTO public.id_sequences (prefix, last_value, padding) VALUES
    ('R', 0, 3),      -- R001, R002...
    ('S', 0, 3),      -- S001, S002...
    ('PAY', 0, 4),    -- PAY-0001...
    ('EXP', 0, 4),    -- EXP-0001...
    ('MEAL', 0, 4),   -- MEAL-0001...
    ('ATT', 0, 4),    -- ATT-0001...
    ('CMP', 0, 4)     -- CMP-0001...
ON CONFLICT (prefix) DO NOTHING;

-- 2. Seed Singleton App Settings
INSERT INTO public.app_settings (id) VALUES (1)
ON CONFLICT (id) DO NOTHING;

-- 3. Seed 3 PG Branches (Total Capacity = 46 beds)
INSERT INTO public.branches (branch_code, name, bed_capacity, manager_name, notes) VALUES
    ('PG1', 'Shri Ram Home PG – 1', 23, 'Common Manager', 'Seeded from Central_PG_Management_System.xlsx'),
    ('PG2', 'Giradhar – 2', 7, 'Common Manager', 'Seeded from Central_PG_Management_System.xlsx'),
    ('PG3', 'The girls neat– 3', 16, 'Common Manager', 'Seeded from Central_PG_Management_System.xlsx')
ON CONFLICT (branch_code) DO NOTHING;

-- 4. Seed 46 Physical Beds (PG1: 23, PG2: 7, PG3: 16)
DO $$
DECLARE
    v_pg1 UUID;
    v_pg2 UUID;
    v_pg3 UUID;
    r INT;
    b INT;
    v_room TEXT;
    v_bed_code TEXT;
BEGIN
    SELECT id INTO v_pg1 FROM public.branches WHERE branch_code = 'PG1';
    SELECT id INTO v_pg2 FROM public.branches WHERE branch_code = 'PG2';
    SELECT id INTO v_pg3 FROM public.branches WHERE branch_code = 'PG3';

    -- PG1: 23 beds (R01: 3 beds, R02..R06: 4 beds each)
    FOR r IN 1..6 LOOP
        v_room := 'R' || LPAD(r::TEXT, 2, '0');
        FOR b IN 1..(CASE WHEN r = 1 THEN 3 ELSE 4 END) LOOP
            v_bed_code := 'PG1-' || v_room || '-B' || LPAD(b::TEXT, 2, '0');
            INSERT INTO public.rooms_beds (branch_id, room_number, bed_code, status, monthly_rent)
            VALUES (v_pg1, v_room, v_bed_code, 'Available', 0)
            ON CONFLICT (bed_code) DO NOTHING;
        END LOOP;
    END LOOP;

    -- PG2: 7 beds (R01: 3 beds, R02: 4 beds)
    FOR r IN 1..2 LOOP
        v_room := 'R' || LPAD(r::TEXT, 2, '0');
        FOR b IN 1..(CASE WHEN r = 1 THEN 3 ELSE 4 END) LOOP
            v_bed_code := 'PG2-' || v_room || '-B' || LPAD(b::TEXT, 2, '0');
            INSERT INTO public.rooms_beds (branch_id, room_number, bed_code, status, monthly_rent)
            VALUES (v_pg2, v_room, v_bed_code, 'Available', 0)
            ON CONFLICT (bed_code) DO NOTHING;
        END LOOP;
    END LOOP;

    -- PG3: 16 beds (R01..R04: 4 beds each)
    FOR r IN 1..4 LOOP
        v_room := 'R' || LPAD(r::TEXT, 2, '0');
        FOR b IN 1..4 LOOP
            v_bed_code := 'PG3-' || v_room || '-B' || LPAD(b::TEXT, 2, '0');
            INSERT INTO public.rooms_beds (branch_id, room_number, bed_code, status, monthly_rent)
            VALUES (v_pg3, v_room, v_bed_code, 'Available', 0)
            ON CONFLICT (bed_code) DO NOTHING;
        END LOOP;
    END LOOP;
END $$;
