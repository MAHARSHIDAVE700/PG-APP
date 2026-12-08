# Excel Workbook to Database & App Mapping

**Primary Functional Reference:** [`Central_PG_Management_System.xlsx`](../Central_PG_Management_System.xlsx)  
**Target Stack:** Flutter + Dart (Android APK) + Supabase (Auth, PostgreSQL, Realtime, Storage)

---

## 1. PG Branches & Initial Capacities (`PG શાખાઓ`)

| Branch Code | Exact Workbook Name (`A5:A7`) | Initial Bed Capacity (`B5:B7`) | Manager (`C5:C7`) |
|---|---|---|---|
| `PG1` | `Shri Ram Home PG – 1` | 23 | `Common Manager` |
| `PG2` | `Giradhar – 2` | 7 | `Common Manager` |
| `PG3` | `The girls neat– 3` | 16 | `Common Manager` |
| **Total** | **3 Branches** | **46 beds** | — |

Authorized owners can update `bed_capacity` and branch metadata in **Module 2: PG Branches**.

---

## 2. Sheet-to-Module Overview (All 12 Sheets)

| # | Excel Sheet Name | Row Range | PostgreSQL Object(s) | Flutter Module / Screen |
|---|---|---|---|---|
| 1 | `મુખ્ય ડેશબોર્ડ` | `A1:G22` | `v_dashboard_kpis`, `v_branch_dashboard_summary` | **Module 1:** Main Dashboard (`DashboardScreen`) |
| 2 | `PG શાખાઓ` | `A4:F7` | `public.branches` | **Module 2:** PG Branches (`BranchesScreen`) |
| 3 | `રહેવાસીઓ` | `A4:L204` | `public.residents` (+ `rpc_admit_resident_with_bed`, `rpc_transfer_resident_bed`, `rpc_vacate_resident`) | **Module 3:** Residents (`ResidentsScreen`) |
| 4 | `રૂમ અને બેડ` | `A4:H204` | `public.rooms_beds` | **Module 4:** Rooms and Beds (`RoomsBedsScreen`) |
| 5 | `ફી ચુકવણી` | `A4:K504` | `public.fee_payments` (append-only) + `rpc_record_fee_payment`, `get_resident_monthly_dues` | **Module 5:** Fee Payments (`FeePaymentsScreen`) |
| 6 | `ખર્ચ` | `A4:J504` | `public.expenses` (append-only) + `rpc_record_expense` | **Module 6:** Expenses (`ExpensesScreen`) |
| 7 | `ભોજન` | `A4:J204` | `public.food_meals` | **Module 7:** Food and Meals (`FoodMealsScreen`) |
| 8 | `સ્ટાફ` | `A4:I104` | `public.staff` | **Module 8:** Staff (`StaffScreen`) |
| 9 | `સ્ટાફ હાજરી` | `A4:J204` | `public.staff_attendance` | **Module 9:** Staff Attendance (`StaffAttendanceScreen`) |
| 10 | `ફરિયાદો` | `A4:K204` | `public.complaints` | **Module 10:** Complaints and Maintenance (`ComplaintsScreen`) |
| 11 | `સેટિંગ્સ` | `A4:D7` | `public.id_sequences`, `public.app_settings`, `public.activity_logs` | **Module 11:** Settings (`SettingsScreen`) |
| 12 | `એપ સેટઅપ` | `A4:D16` | `public.owners`, `rpc_export_full_backup`, `rpc_restore_backup_merge`, `get_resident_monthly_dues` | **Module 12:** App Configuration (`AppConfigScreen`) |

---

## 3. Exact Column-by-Column Mapping

### Sheet 1: `મુખ્ય ડેશબોર્ડ` -> Module 1: Main Dashboard
**Overall KPI Table (`A5:B12`):**

| Cell | Gujarati Label | English Meaning | Exact Excel Formula | PostgreSQL View (`v_dashboard_kpis`) | UI Element |
|---|---|---|---|---|---|
| `B5` | કુલ PG શાખાઓ | Total PG Branches | `=COUNTA('PG શાખાઓ'!A5:A7)` | `COUNT(*) FROM branches WHERE is_active = true` (`total_branches`) | KPI Card: Total Branches |
| `B6` | કુલ બેડ ક્ષમતા | Total Bed Capacity | `=SUM('PG શાખાઓ'!B5:B7)` | `SUM(bed_capacity) FROM branches WHERE is_active = true` (`total_bed_capacity`) | KPI Card: Total Capacity |
| `B7` | ભરેલા બેડ | Occupied Beds | `=COUNTIF('રૂમ અને બેડ'!D5:D204,"Occupied")` | `COUNT(*) FROM rooms_beds WHERE status = 'Occupied'` (`occupied_beds`) | KPI Card: Occupied Beds |
| `B8` | ખાલી બેડ | Available Beds | `=COUNTIF('રૂમ અને બેડ'!D5:D204,"Available")` | `COUNT(*) FROM rooms_beds WHERE status = 'Available'` (`available_beds`) | KPI Card: Available Beds |
| `B9` | હાલના રહેવાસીઓ | Active Residents | `=COUNTIF('રહેવાસીઓ'!J5:J204,"Active")` | `COUNT(*) FROM residents WHERE status = 'Active'` (`active_residents`) | KPI Card: Active Residents |
| `B10` | આ મહિનાની વસૂલ થયેલી ફી | Current Month Collected Fees | `=SUMIFS('ફી ચુકવણી'!E5:E504,'ફી ચુકવણી'!A5:A504,">="&EOMONTH(TODAY(),-1)+1,'ફી ચુકવણી'!A5:A504,"<="&EOMONTH(TODAY(),0))` | `SUM(amount_received) FROM fee_payments` in current calendar month (`current_month_collected_fees`) | KPI Card: Month Collected Fees |
| `B11` | આ મહિનાનો કુલ ખર્ચ | Current Month Expenses | `=SUMIFS('ખર્ચ'!D5:D504,'ખર્ચ'!A5:A504,">="&EOMONTH(TODAY(),-1)+1,'ખર્ચ'!A5:A504,"<="&EOMONTH(TODAY(),0))` | `SUM(amount) FROM expenses` in current calendar month (`current_month_expenses`) | KPI Card: Month Expenses |
| `B12` | બાકી ફરિયાદો | Open Complaints | `=COUNTIF('ફરિયાદો'!G5:G204,"Open")` | `COUNT(*) FROM complaints WHERE status = 'Open'` (`open_complaints`) | KPI Card: Open Complaints |

**Branch-Wise Summary Table (`D4:G7` + financial breakdown in `v_branch_dashboard_summary`):**

| Col | Gujarati Header | Exact Excel Formula | DB Column (`v_branch_dashboard_summary`) | UI Element |
|---|---|---|---|---|
| `D` | PGનું નામ | `='PG શાખાઓ'!A5..A7` | `branch_name` | Branch Summary Row / Chart Label |
| `E` | કુલ બેડ | `='PG શાખાઓ'!B5..B7` | `total_beds` (`branches.bed_capacity`) | Total Beds Column |
| `F` | ભરેલા બેડ | `=COUNTIFS('રૂમ અને બેડ'!A$5:A$204,D5,'રૂમ અને બેડ'!D$5:D$204,"Occupied")` | `occupied_beds` | Occupied Column + Bar Chart |
| `G` | ખાલી બેડ | `=COUNTIFS('રૂમ અને બેડ'!A$5:A$204,D5,'રૂમ અને બેડ'!D$5:D$204,"Available")` | `available_beds` | Available Column + Bar Chart |

---

### Sheet 2: `PG શાખાઓ` -> `public.branches` -> Module 2: PG Branches

| Excel Col | Gujarati Header | English Field | DB Column & Type | Constraints / Notes |
|---|---|---|---|---|
| `A` | PGનું નામ | Branch Name | `name TEXT NOT NULL UNIQUE` | Seeded with exact 3 names; paired with stable `branch_code` (`PG1`, `PG2`, `PG3`) |
| `B` | બેડની સંખ્યા | Bed Capacity | `bed_capacity INTEGER NOT NULL` | `CHECK (bed_capacity >= 0)`; editable by owners |
| `C` | મેનેજર | Manager | `manager_name TEXT NOT NULL` | Default `'Common Manager'` |
| `D` | સંપર્ક નંબર | Contact Number | `contact_number TEXT` | Phone validation |
| `E` | સરનામું | Address | `address TEXT` | Branch address |
| `F` | નોંધ | Notes | `notes TEXT` | Free-form notes |
| *(App/DB)* | — | Audit & Soft Active | `is_active`, `created_by`, `created_by_name`, `created_at`, `updated_by`, `updated_by_name`, `updated_at` | Multi-owner attribution |

---

### Sheet 3: `રહેવાસીઓ` -> `public.residents` -> Module 3: Residents

| Excel Col | Gujarati Header | English Field | DB Column & Type | Validation / Notes |
|---|---|---|---|---|
| `A` | રહેવાસી ID | Resident ID | `resident_code TEXT NOT NULL UNIQUE` | Auto-generated `R001`, `R002`... (`id_sequences`) |
| `B` | પૂરું નામ | Full Name | `full_name TEXT NOT NULL` | Required |
| `C` | મોબાઇલ નંબર | Mobile Number | `mobile_number TEXT NOT NULL` | 10-digit validation |
| `D` | ઇમરજન્સી સંપર્ક | Emergency Contact | `emergency_contact TEXT` | Optional contact |
| `E` | PGનું નામ | Branch | `branch_id UUID NOT NULL REFERENCES branches(id)` | Branch picker |
| `F` | રૂમ નંબર | Room Number | `room_number TEXT` | Derived from assigned bed |
| `G` | બેડ નંબર | Bed Number / ID | `bed_id UUID REFERENCES rooms_beds(id)`, `bed_code_snapshot TEXT` | Unique active bed constraint (`uq_residents_active_bed`); cleared on vacate while preserving `bed_code_snapshot` |
| `H` | પ્રવેશ તારીખ | Join Date | `join_date DATE NOT NULL` | Default `CURRENT_DATE` |
| `I` | માસિક ફી | Monthly Fee | `monthly_fee NUMERIC(12,2) NOT NULL` | `CHECK (monthly_fee >= 0)` |
| `J` | સ્થિતિ | Status | `status resident_status NOT NULL` | List: `Active`, `Notice Given`, `Vacated` |
| `K` | છોડ્યાની તારીખ | Vacated Date | `vacated_date DATE` | Required when `status = 'Vacated'` |
| `L` | નોંધ | Notes | `notes TEXT` | Free-form notes |
| *(Sheet 12 / Security)* | — | Fee Due Day & ID Proof | `fee_due_day INTEGER DEFAULT 5`, `id_proof_storage_path TEXT` | Private storage bucket `pg-documents` |

---

### Sheet 4: `રૂમ અને બેડ` -> `public.rooms_beds` -> Module 4: Rooms and Beds

| Excel Col | Gujarati Header | English Field | DB Column & Type | Validation / Notes |
|---|---|---|---|---|
| `A` | PGનું નામ | Branch | `branch_id UUID NOT NULL REFERENCES branches(id)` | Branch FK |
| `B` | રૂમ નંબર | Room Number | `room_number TEXT NOT NULL` | e.g., `R01` |
| `C` | બેડ ID | Bed ID | `bed_code TEXT NOT NULL UNIQUE` | e.g., `PG1-R01-B01` |
| `D` | સ્થિતિ | Status | `status bed_status NOT NULL` | List: `Available`, `Occupied`, `Maintenance` |
| `E` | રહેવાસી ID | Resident ID | `current_resident_id UUID REFERENCES residents(id)` | Unique index `uq_rooms_beds_active_resident` + `chk_bed_occupancy_consistency` |
| `F` | રહેવાસીનું નામ | Resident Name | Joined from `residents.full_name` via `current_resident_id` | Normalized to prevent drift |
| `G` | માસિક ભાડું | Monthly Rent | `monthly_rent NUMERIC(12,2) NOT NULL` | `CHECK (monthly_rent >= 0)` |
| `H` | નોંધ | Notes | `notes TEXT` | Free-form notes |

---

### Sheet 5: `ફી ચુકવણી` -> `public.fee_payments` -> Module 5: Fee Payments (Append-Only)

| Excel Col | Gujarati Header | English Field | DB Column & Type | Validation / Notes |
|---|---|---|---|---|
| `A` | ચુકવણી તારીખ | Payment Date | `payment_date DATE NOT NULL` | Indexed for monthly KPI sums |
| `B` | રહેવાસી ID | Resident ID | `resident_id UUID NOT NULL REFERENCES residents(id)` | Links to resident |
| `C` | રહેવાસીનું નામ | Resident Name | `resident_name_snapshot TEXT NOT NULL` | Immutable historical snapshot |
| `D` | PGનું નામ | Branch | `branch_id UUID NOT NULL REFERENCES branches(id)` | Branch FK |
| `E` | મળેલી રકમ | Amount Received | `amount_received NUMERIC(12,2) NOT NULL` | `CHECK (amount_received > 0)` |
| `F` | ચુકવણીનો પ્રકાર | Payment Mode | `payment_mode payment_mode_enum NOT NULL` | List: `Cash`, `UPI`, `Bank Transfer`, `Other` |
| `G` | કયા મહિનાની ફી | Fee Month | `fee_month TEXT NOT NULL` | `YYYY-MM` format for partial-payment dues math |
| `H` | રસીદ નંબર | Receipt Number | `receipt_number TEXT NOT NULL UNIQUE` | Auto-generated `RCP-YYYYMM-XXXX` + PDF receipt |
| `I` | રકમ સ્વીકારનાર | Received By | `received_by_owner_id UUID`, `received_by_name TEXT NOT NULL` | Auto-populated from authenticated owner |
| `J` | નોંધ | Notes | `notes TEXT` | Free-form notes |
| `K` | ચુકવણી ID | Payment ID | `payment_code TEXT NOT NULL UNIQUE` | Auto-generated `PAY-0001`...; `UPDATE`/`DELETE` blocked by trigger |

---

### Sheet 6: `ખર્ચ` -> `public.expenses` -> Module 6: Expenses (Append-Only)

| Excel Col | Gujarati Header | English Field | DB Column & Type | Validation / Notes |
|---|---|---|---|---|
| `A` | તારીખ | Expense Date | `expense_date DATE NOT NULL` | Indexed for monthly KPI sums |
| `B` | PGનું નામ | Branch | `branch_id UUID NOT NULL REFERENCES branches(id)` | Branch FK |
| `C` | ખર્ચનો પ્રકાર | Category | `category expense_category_enum NOT NULL` | List: `Food`, `Grocery`, `Electricity`, `Water`, `Internet`, `Repairs`, `Cleaning`, `Staff Salary`, `Laundry`, `Other` |
| `D` | રકમ | Amount | `amount NUMERIC(12,2) NOT NULL` | `CHECK (amount > 0)` |
| `E` | કોને ચૂકવ્યું | Paid To | `paid_to TEXT NOT NULL` | Vendor / payee |
| `F` | ચુકવણીનો પ્રકાર | Payment Mode | `payment_mode payment_mode_enum NOT NULL` | `Cash`, `UPI`, `Bank Transfer`, `Other` |
| `G` | બિલ / રેફરન્સ નંબર | Bill / Reference | `bill_reference TEXT` (+ `bill_attachment_path TEXT`) | Reference text + private receipt upload |
| `H` | એન્ટ્રી કરનાર | Entered By | `entered_by_owner_id UUID`, `entered_by_name TEXT NOT NULL` | Auto-populated from authenticated owner |
| `I` | નોંધ | Notes | `notes TEXT` | Free-form notes |
| `J` | ખર્ચ ID | Expense ID | `expense_code TEXT NOT NULL UNIQUE` | Auto-generated `EXP-0001`...; `UPDATE`/`DELETE` blocked by trigger |

---

### Sheet 7: `ભોજન` -> `public.food_meals` -> Module 7: Food and Meals

| Excel Col | Gujarati Header | English Field | DB Column & Type | Validation / Notes |
|---|---|---|---|---|
| `A` | તારીખ | Meal Date | `meal_date DATE NOT NULL` | Default `CURRENT_DATE` |
| `B` | PGનું નામ | Branch | `branch_id UUID NOT NULL REFERENCES branches(id)` | Branch FK |
| `C` | ભોજનનો સમય | Meal Slot | `meal_slot meal_slot_enum NOT NULL` | List: `Breakfast`, `Lunch`, `Evening Snacks`, `Dinner` |
| `D` | મેનુ | Menu Items | `menu_items TEXT NOT NULL` | Menu description |
| `E` | જરૂરી થાળીઓ | Plates Required | `plates_required INTEGER NOT NULL` | `>= 0` |
| `F` | આપેલી થાળીઓ | Plates Served | `plates_served INTEGER NOT NULL` | `>= 0` |
| `G` | ભોજન ખર્ચ | Meal Cost | `meal_cost NUMERIC(12,2) NOT NULL` | `>= 0` |
| `H` | રસોઇયા / સપ્લાયર | Cook / Supplier | `cook_or_supplier TEXT` | Cook or tiffin supplier |
| `I` | નોંધ | Notes | `notes TEXT` | Free-form notes |
| `J` | ભોજન એન્ટ્રી ID | Meal Entry ID | `meal_entry_code TEXT NOT NULL UNIQUE` | Auto-generated `MEAL-0001`...; unique `(meal_date, branch_id, meal_slot)` |

---

### Sheet 8: `સ્ટાફ` -> `public.staff` -> Module 8: Staff

| Excel Col | Gujarati Header | English Field | DB Column & Type | Validation / Notes |
|---|---|---|---|---|
| `A` | સ્ટાફ ID | Staff ID | `staff_code TEXT NOT NULL UNIQUE` | Auto-generated `S001`, `S002`... |
| `B` | નામ | Full Name | `full_name TEXT NOT NULL` | Required |
| `C` | જવાબદારી | Role | `role TEXT NOT NULL` | Manager, Cook, Cleaner, Guard, etc. |
| `D` | મોબાઇલ નંબર | Mobile Number | `mobile_number TEXT NOT NULL` | 10-digit validation |
| `E` | ફાળવેલ PG | Assigned Branch | `branch_id UUID`, `is_all_branches BOOLEAN` | Supports single PG or Common Manager (`All Branches`) |
| `F` | જોડાયા તારીખ | Join Date | `join_date DATE NOT NULL` | Default `CURRENT_DATE` |
| `G` | માસિક પગાર | Monthly Salary | `monthly_salary NUMERIC(12,2) NOT NULL` | `>= 0` |
| `H` | સ્થિતિ | Status | `status staff_status NOT NULL` | List: `Active`, `Inactive` |
| `I` | નોંધ | Notes | `notes TEXT` | Free-form notes |

---

### Sheet 9: `સ્ટાફ હાજરી` -> `public.staff_attendance` -> Module 9: Staff Attendance

| Excel Col | Gujarati Header | English Field | DB Column & Type | Validation / Notes |
|---|---|---|---|---|
| `A` | તારીખ | Date | `attendance_date DATE NOT NULL` | Unique `(attendance_date, staff_id)` |
| `B` | સ્ટાફ ID | Staff ID | `staff_id UUID NOT NULL REFERENCES staff(id)` | Staff FK |
| `C` | સ્ટાફનું નામ | Staff Name | `staff_name_snapshot TEXT NOT NULL` | Snapshot at entry |
| `D` | PGનું નામ | Branch | `branch_id UUID REFERENCES branches(id)` | Nullable for All-Branches staff |
| `E` | શિફ્ટ | Shift | `shift TEXT NOT NULL` | `Full Day`, `Morning`, `Evening`, `Night` |
| `F` | આવવાનો સમય | In Time | `in_time TIME` | Time picker |
| `G` | જવાનો સમય | Out Time | `out_time TIME` | Time picker |
| `H` | હાજરી | Attendance Status | `status attendance_status NOT NULL` | List: `Present`, `Absent`, `Half Day`, `Leave`, `Weekly Off` |
| `I` | નોંધ | Notes | `notes TEXT` | Free-form notes |
| `J` | હાજરી ID | Attendance ID | `attendance_code TEXT NOT NULL UNIQUE` | Auto-generated `ATT-0001`... |

---

### Sheet 10: `ફરિયાદો` -> `public.complaints` -> Module 10: Complaints and Maintenance

| Excel Col | Gujarati Header | English Field | DB Column & Type | Validation / Notes |
|---|---|---|---|---|
| `A` | ફરિયાદ ID | Complaint ID | `complaint_code TEXT NOT NULL UNIQUE` | Auto-generated `CMP-0001`... |
| `B` | તારીખ | Reported Date | `reported_date DATE NOT NULL` | Default `CURRENT_DATE` |
| `C` | PGનું નામ | Branch | `branch_id UUID NOT NULL REFERENCES branches(id)` | Branch FK |
| `D` | રહેવાસી ID | Resident ID | `resident_id UUID REFERENCES residents(id)` | Optional resident link |
| `E` | ફરિયાદનો પ્રકાર | Complaint Type | `complaint_type TEXT NOT NULL` | Plumbing, Electrical, Cleaning, Food, Wi-Fi/Internet, Furniture, Security, Other |
| `F` | વિગત | Description | `description TEXT NOT NULL` | Issue details |
| `G` | સ્થિતિ | Status | `status complaint_status NOT NULL` | List: `Open`, `In Progress`, `Resolved`, `Closed` |
| `H` | જવાબદારી સોંપેલ | Assigned To | `assigned_to TEXT`, `assigned_staff_id UUID` | Staff or vendor |
| `I` | પૂર્ણ કરવાની તારીખ | Due Date | `due_date DATE` | Used for overdue complaint alerts |
| `J` | ઉકેલ તારીખ | Resolved Date | `resolved_date DATE` | Closure date |
| `K` | ઉકેલ | Resolution Notes | `resolution_notes TEXT` | Closure remarks |

---

### Sheet 11: `સેટિંગ્સ` -> `id_sequences`, `app_settings`, `activity_logs` -> Module 11: Settings

| Excel Ref | Gujarati Concept | DB Table / Column | Module 11 Feature |
|---|---|---|---|
| `A4:A7` | PGનાં નામ (consistent branch list) | `branches` | Canonical branch dropdowns |
| `C4:D7` | મહત્વપૂર્ણ ID (`R001`, `S001`, `PG1-R01-B01`, etc.) | `id_sequences` (`prefix`, `last_value`, `padding`) | Sequential Business ID Viewer |
| App Preferences | Theme, Gujarati labels, complaint types, shifts | `app_settings.config` (JSONB) + `SharedPreferences` | Light/Dark theme, Gujarati toggle, owner profile & password, multi-owner `activity_logs` |

---

### Sheet 12: `એપ સેટઅપ` -> `owners`, RPCs & Alerts -> Module 12: App Configuration

| Excel Row | Gujarati Task | Flutter / Supabase Equivalent |
|---|---|---|
| 1–2 | Google Drive + AppSheet setup | Replaced by Supabase Auth + PostgreSQL + Realtime + Android APK |
| 3 | Key columns (`Resident ID`, `Bed ID`, `Payment ID`, etc.) | Unique business codes + UUID PKs (`next_business_code`) |
| 4 | Branch Ref relationships | `branch_id` Foreign Keys across all operational tables |
| 5 | Mobile views per branch | Global branch filter + 12 dedicated Flutter screens |
| 6 | Fee Reminders (`Due Date` + `Monthly Fee`) | `get_resident_monthly_dues(p_fee_month)` overdue/pending fee list |
| 7 | Daily Report (fees, expenses, attendance, meals, open complaints) | Daily Summary PDF Generator (`ExportService.shareDailyReportPdf`) |
| 8 | Complaint Alerts (`Open` / `In Progress` + overdue `Due Date`) | Open & Overdue Complaints Alert Panel |
| 9 | Bed Availability (`46 = 23 + 7 + 16`) | `rooms_beds` physical bed registry + `uq_rooms_beds_active_resident` |
| 10 | Data Security (Owner sign-in & access filters) | 3 pre-provisioned `owners`, public signup disabled, RLS on all tables & private storage, JSON backup/restore (`rpc_export_full_backup`, `rpc_restore_backup_merge`) |
