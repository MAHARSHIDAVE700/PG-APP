-- ============================================================================
-- Central PG Management System - Migration 006: Harden Function Execute Grants
-- Revokes PUBLIC/anon execution from SECURITY DEFINER RPCs & trigger functions
-- ============================================================================

-- Trigger functions: not directly callable via PostgREST RPC
REVOKE ALL ON FUNCTION public.trg_set_full_audit() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.trg_set_insert_audit_only() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.trg_prevent_ledger_overwrite() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.trg_sync_bed_room_to_resident() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.trg_log_activity() FROM PUBLIC, anon, authenticated;

-- RLS helper functions: callable by authenticated users (used inside RLS policies)
REVOKE ALL ON FUNCTION public.is_active_owner() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.is_active_owner() TO authenticated;

REVOKE ALL ON FUNCTION public.current_owner_name() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.current_owner_name() TO authenticated;

-- App RPCs: callable only by authenticated active owners
REVOKE ALL ON FUNCTION public.next_business_code(TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.next_business_code(TEXT, TEXT) TO authenticated;

REVOKE ALL ON FUNCTION public.get_resident_monthly_dues(TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_resident_monthly_dues(TEXT) TO authenticated;

REVOKE ALL ON FUNCTION public.rpc_admit_resident_with_bed(
    TEXT, TEXT, TEXT, TEXT, UUID, DATE, NUMERIC, INTEGER, resident_status, TEXT, TEXT
) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_admit_resident_with_bed(
    TEXT, TEXT, TEXT, TEXT, UUID, DATE, NUMERIC, INTEGER, resident_status, TEXT, TEXT
) TO authenticated;

REVOKE ALL ON FUNCTION public.rpc_transfer_resident_bed(UUID, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_transfer_resident_bed(UUID, UUID) TO authenticated;

REVOKE ALL ON FUNCTION public.rpc_vacate_resident(UUID, DATE, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_vacate_resident(UUID, DATE, TEXT) TO authenticated;

REVOKE ALL ON FUNCTION public.rpc_record_fee_payment(
    UUID, NUMERIC, payment_mode_enum, TEXT, DATE, TEXT
) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_record_fee_payment(
    UUID, NUMERIC, payment_mode_enum, TEXT, DATE, TEXT
) TO authenticated;

REVOKE ALL ON FUNCTION public.rpc_record_expense(
    UUID, expense_category_enum, NUMERIC, TEXT, payment_mode_enum, DATE, TEXT, TEXT, TEXT
) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_record_expense(
    UUID, expense_category_enum, NUMERIC, TEXT, payment_mode_enum, DATE, TEXT, TEXT, TEXT
) TO authenticated;

REVOKE ALL ON FUNCTION public.rpc_export_full_backup() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_export_full_backup() TO authenticated;

REVOKE ALL ON FUNCTION public.rpc_restore_backup_merge(JSONB) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_restore_backup_merge(JSONB) TO authenticated;
