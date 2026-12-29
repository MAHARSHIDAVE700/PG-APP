# Shree Ram Home PG — Flutter Android App

A multi-owner Android application (`com.centralpg.app`) built with **Flutter**, **Dart**, and **Supabase (PostgreSQL + Auth + Edge Functions + Realtime + Storage)**, faithfully reproducing the complete management structure, data columns, validations, and dashboard calculations of `Central_PG_Management_System.xlsx`.

## Managed Branches (46 Initial Beds)
1. **Shri Ram Home PG – 1** (23 beds)
2. **Giradhar – 2** (7 beds)
3. **The girls neat– 3** (16 beds)

## All 12 Implemented Modules
1. **Main Dashboard (`મુખ્ય ડેશબોર્ડ`)** — Live DB calculations matching all 8 Excel KPIs + 3-branch comparison chart & summary table.
2. **PG Branches (`PG શાખાઓ`)** — Branch management & editable bed capacities.
3. **Residents (`રહેવાસીઓ`)** — Unique Resident IDs (`R001...`), admission with atomic bed lock, bed transfer, KYC ID upload, and safe vacating without deleting history.
4. **Rooms and Beds (`રૂમ અને બેડ`)** — Unique physical Bed IDs (`PG1-R01-B01`), `Available` / `Occupied` / `Maintenance` statuses, double-occupancy prevention.
5. **Fee Payments (`ફી ચુકવણી`)** — Append-only payment register, partial payments, per-month pending rent calculator, PDF receipts, CSV & PDF exports.
6. **Expenses (`ખર્ચ`)** — Append-only expense register across all 10 Excel categories, bill photo uploads, CSV & PDF exports.
7. **Food and Meals (`ભોજન`)** — Daily meal slot tracking (`Breakfast`, `Lunch`, `Evening Snacks`, `Dinner`), menus, plates required vs served, and cost.
8. **Staff (`સ્ટાફ`)** — Unique Staff IDs (`S001...`), Common Manager (`All Branches`) and branch-assigned staff.
9. **Staff Attendance (`સ્ટાફ હાજરી`)** — Daily shifts, in/out times, and status tracking (`Present`, `Absent`, `Half Day`, `Leave`, `Weekly Off`).
10. **Complaints and Maintenance (`ફરિયાદો`)** — Unique Complaint IDs (`CMP-0001...`), status workflow (`Open`, `In Progress`, `Resolved`, `Closed`), due date & overdue alerts.
11. **Settings (`સેટિંગ્સ`)** — Light/Dark theme, Gujarati bilingual label toggle, ID sequence counters, owner password update, and multi-owner Activity Audit Logs.
12. **App Configuration (`એપ સેટઅપ`)** — Health checks, authorized 3-owner overview, fee reminders, daily PDF report generator, and JSON database backup & restore.

## Setup Instructions

### 1. Supabase Setup
Follow [supabase/README.md](supabase/README.md) to run migrations `001` through `005` in your free-tier Supabase project and disable public signups.

### 2. Run Locally or Build Release APK
Ensure Flutter SDK and Android SDK are installed, then run:
```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release \
  --dart-define=SUPABASE_URL=https://YOUR_PROJECT.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=YOUR_ANON_KEY
```

### 3. Build & Download Permanently Signed APK on GitHub
See [docs/SIGNING_AND_OWNER_SETUP.md](docs/SIGNING_AND_OWNER_SETUP.md) for permanent release keystore setup, GitHub signing secrets, one-time debug-to-release APK migration, and owner verification code rotation.

Push updates to `https://github.com/MAHARSHIDAVE700/PG-APP.git` (`main`). The **Build & Publish Android APK** workflow (`.github/workflows/build_apk.yml`) automatically runs `flutter analyze`, `flutter test`, signs `central-pg-manager.apk` with the permanent release keystore, and publishes it to **GitHub Releases**:
- Direct download link: `https://github.com/MAHARSHIDAVE700/PG-APP/releases/latest/download/central-pg-manager.apk`
- Remote app update manifest: `https://raw.githubusercontent.com/MAHARSHIDAVE700/PG-APP/main/version.json`
