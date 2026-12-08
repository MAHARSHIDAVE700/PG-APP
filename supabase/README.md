# Supabase Setup Guide — Central PG Management System

1. Create a free-tier project at [supabase.com](https://supabase.com).
2. **Disable Public Registration (Mandatory):**
   - Go to **Authentication -> Sign In / Providers -> Email** (or **Authentication -> Settings**).
   - Turn **OFF** `Allow new users to sign up` (`Enable signups = false`).
3. Run the SQL migrations in order in the **Supabase SQL Editor**:
   1. `migrations/001_schema.sql` — Tables, enums, constraints, and indexes for all 12 Excel modules.
   2. `migrations/002_rls_and_audit.sql` — Owner-only Row Level Security, immutable ledger triggers (`fee_payments`, `expenses`), `activity_logs`, private `pg-documents` storage bucket, and Realtime publication.
   3. `migrations/003_views_and_rpcs.sql` — Dashboard formula views, monthly rent dues calculator, atomic bed allocation/transfer/vacate RPCs, and backup/restore RPCs.
   4. `migrations/004_seed_branches_and_beds.sql` — Seeds the 3 PG branches (`23 + 7 + 16 = 46` beds), physical bed slots, ID sequences, and app settings.
   5. `migrations/005_seed_owners_template.sql` — Edit the 3 owner emails, names, and temporary passwords first, then execute to provision the 3 owner accounts.
   6. `migrations/006_harden_grants.sql` — Revokes `PUBLIC`/`anon` execute grants from `SECURITY DEFINER` RPCs and trigger functions.
4. Copy your Project URL and `anon` public key from **Project Settings -> API** and pass them to Flutter when running or building:
   ```bash
   flutter run --dart-define=SUPABASE_URL=https://YOUR_PROJECT.supabase.co --dart-define=SUPABASE_ANON_KEY=YOUR_ANON_KEY
   ```
