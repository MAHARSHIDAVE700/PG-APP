# Permanent APK Signing & Owner Registration Guide — Shree Ram Home PG

## 1. Permanent Android Release Signing (`com.centralpg.app`)

### Keystore Identity
- **Keystore file (kept private, never committed):** `android/release-keystore.jks`
- **Local properties (kept private, never committed):** `android/key.properties`
- **Key Alias:** `shreeram_pg_release`
- **Certificate SHA-256 Fingerprint:**
  `A7:D0:E9:E5:73:A9:87:DA:62:B7:3F:7B:F2:26:02:4A:1F:24:75:04:A5:65:6E:4C:0C:CF:3E:86:D9:5F:56:D4`

### Required GitHub Actions Secrets
Add these 4 repository secrets under **GitHub Repo -> Settings -> Secrets and variables -> Actions**:
1. `ANDROID_KEYSTORE_BASE64` — Base64 string of `android/release-keystore.jks`
2. `ANDROID_KEYSTORE_PASSWORD` — Keystore store password
3. `ANDROID_KEY_ALIAS` — `shreeram_pg_release`
4. `ANDROID_KEY_PASSWORD` — Key password

`android/app/build.gradle` and `.github/workflows/build_apk.yml` refuse to fall back to `signingConfigs.debug` and fail cleanly if any signing secret is missing.

### Keystore Backup Instructions
1. Copy `android/release-keystore.jks` and `android/key.properties` to at least **two** offline/private encrypted backups (e.g., encrypted password manager vault + private cloud/USB backup).
2. **Warning:** Never lose `release-keystore.jks` or its passwords. Android requires the exact same signing certificate for all future in-place APK updates.
3. For every future APK release:
   - Bump `version:` in `pubspec.yaml` (e.g., `1.0.0+1` -> `1.0.1+2` -> `1.1.0+3` -> `2.0.0+4`).
   - Push to `main`; GitHub Actions signs the APK with the same permanent keystore.

---

## 2. One-Time Migration From Old Debug-Signed APK
Earlier test APKs (`central-pg-manager.apk` before permanent signing) used an ephemeral CI debug keystore (`CN=Android Debug`, SHA-256 `F7:FF:31:7C:...`), whose private key does not persist across runners.

1. **Before uninstalling the old APK:** Open the old app and verify all recent changes (residents, beds, payments, expenses) are visible in Supabase / synced across owners. Note that uninstalling an app clears local theme/Gujarati UI preferences stored in `SharedPreferences` (all PG business records remain safely in Supabase).
2. **One-time clean install:** Uninstall the old debug-signed app, download and install the new release-signed `central-pg-manager.apk`.
3. **Sign in:** Log in with your existing owner email and password (`davemaharshi269@gmail.com` continues working with all existing data intact).
4. **Future updates:** Every release from this point forward uses the same permanent keystore and updates **in-place** without uninstalling.

---

## 3. Common-Code Owner Registration (`register-owner` Edge Function)

### Architecture & Security
- **Edge Function:** `supabase/functions/register-owner/index.ts` (deployed to project `tlnyposobolegvswpwgi`).
- **Server-Side Secret:** `OWNER_REGISTRATION_CODE` stored in **Supabase Dashboard -> Edge Functions -> Secrets** (never stored in Flutter, Dart, Git, or public JSON).
- **Rate Limiting:** `public.registration_rate_limits` (RLS enabled, `service_role` only) tracks failed attempts by hashed IP and hashed email; 5 failed attempts within 15 minutes trigger a 15-minute `429` lockout.
- **Bypass Protection:** Direct `supabase.auth.signUp()` calls outside `register-owner` do not create a row in `public.owners`; `public.is_active_owner()` RLS blocks all tables and private storage (`pg-documents`).
- **Equal Access:** All verified rows in `public.owners` (`is_active = true`) share full equal access to all 3 PG branches (`Shri Ram Home PG – 1`, `Giradhar – 2`, `The girls neat– 3`), with `created_by(_name)` / `updated_by(_name)` and `activity_logs` tracking who performed each action.

### Rotating the Verification Code (No APK Rebuild Needed)
1. Open **Supabase Dashboard -> Edge Functions -> Secrets** (or run `supabase secrets set OWNER_REGISTRATION_CODE=NEW_CODE`).
2. Update `OWNER_REGISTRATION_CODE` to the new code.
3. Existing owner accounts and active login sessions remain completely unaffected.

---

## 4. Release Build Checklist
1. Ensure `version: <name>+<code_int>` in `pubspec.yaml` increments `versionCode` for every release.
2. Push to `main` to build, verify signing certificate (`SHA256: A7:D0:E9:E5:...`), publish `central-pg-manager.apk` to GitHub Releases, and keep `version.json` synced.
3. Missing or invalid signing secrets fail the workflow immediately without falling back to debug signing.

---

## 5. Smart App Update Management (`version.json`)
- **Remote URL:** `https://raw.githubusercontent.com/MAHARSHIDAVE700/PG-APP/main/version.json`
- **APK Asset URL:** `https://github.com/MAHARSHIDAVE700/PG-APP/releases/download/latest/central-pg-manager.apk`
- **How to push an Optional Update (e.g., `1.2.0+4`):**
  1. Bump `pubspec.yaml` to `version: 1.2.0+4`.
  2. Set `latest_version: "1.2.0"`, `latest_version_code: 4`, keep `minimum_required_version_code: 3` (or lower), and set `force_update: false` in `version.json`.
  3. Push to `main`. Owners see **Update Now** and **Later**.
- **How to push or enforce a Mandatory Update (e.g., `2.0.0+5`):**
  1. Bump `pubspec.yaml` to `version: 2.0.0+5`.
  2. Set `latest_version: "2.0.0"`, `latest_version_code: 5`, `minimum_required_version: "2.0.0"`, `minimum_required_version_code: 5`, and `force_update: true` in `version.json`.
  3. Push to `main`. Owners below `versionCode 5` see the blocking **Mandatory Update Screen** until the signed update completes.
- **Toggling Mandatory Requirement Without Rebuilding:** Edit `version.json` directly on GitHub (`minimum_required_version` / `minimum_required_version_code` / `force_update` / `update_message`). Note that editing `version.json` alone skips rebuilding the APK via `paths-ignore`.
- **Android Permissions:** Uses `REQUEST_INSTALL_PACKAGES` and private `FileProvider` (`com.centralpg.app.update.fileprovider`) over HTTPS-only GitHub URLs with native signing certificate verification before launching the system package installer.
