# Deployment and run guide

## 2026-12-19 Windows host execution (existing ADC, no installation/login)

Run from the official Downloads root in Windows PowerShell, outside the Codex sandbox. Start the approved API on 8081 and launch Chrome at fixed origin 127.0.0.1:8082:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\start_vifarm_host.ps1 -ApiPort 8081 -Target chrome
```

The execution-policy option applies to this child process only. The launcher uses existing Windows ADC, rejects Emulator/credential overrides, checks project/readiness/exact CORS and source identity, and runs `lib/main.dart`. It writes non-secret local API settings used by shared Android Studio configurations under `apps/mobile-flutter/.run/`. Open `apps/mobile-flutter` in Android Studio. To keep only the API running, add `-ApiOnly`; then choose the shared Chrome/Android emulator run configuration. Do not stop unknown 8081 processes. Restart is allowed only for a verified launcher-owned PID (`-RestartApi`).

For Android emulator, use the same host command with `-Target android` (and `-DeviceId` if more than one Android device). Default Android config uses 10.0.2.2 and is for the Android Studio emulator; a physical device requires a reviewed USB reverse/HTTPS setup. Windows host launcher sets the actual user .android/Java home, avoiding the sandbox profile path. Native build/renderer success remains to be verified on host. No production or Emulator fallback is performed.

To collect the missing record-level migration evidence and Published Rules/indexes using the SAME read-only inventory script:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\run_production_inventory.ps1 -PrepareMigration
```

Run this in a clean Windows shell with existing ADC and no Emulator/runtime override variables. The script secures a newly created private backup directory before collecting; failure to establish ACLs stops collection. Share only sanitized `docs/application-recovery/production-inventory` output, never `.tooling/private-migration` or credentials. This prepares review artifacts; it cannot apply migration. `-ValidateOnly` parses/checks Node syntax without credentials/network and does not test real inventory or ACLs. Do not combine `-PoliciesOnly` and `-PrepareMigration`.

Default host startup disables the automatic outbox processor. Do not use `-EnableOutbox` against real pending events until rollout and approved data scope are reviewed. The launcher itself performs only readiness/CORS checks; UI actions may write and must use approved test accounts/data. Retain all historical test results below as historical, not evidence of current device or production acceptance.

## Cấu hình đã sửa sau production inventory

`ALLOW_LOCAL_API=true` chỉ cho HTTP loopback trong Flutter debug, độc lập `USE_FIREBASE_EMULATORS`. Không bật Emulator để gọi Node local với Firebase thật. Release dùng HTTPS. Admin dev dùng `VITE_ALLOW_LOCAL_API=true`; Gemini key chỉ ở Node.

`run_vifarm.ps1` đã sửa `-d`, tự chọn duy nhất một Android device hoặc nhận DeviceId, ánh xạ API Android emulator `10.0.2.2`, kiểm `/health`, `/ready`, CORS Chrome và truyền package context flutter_tools để DWDS không crash. Backend host hiện tại cần được khởi động với ALLOWED_ORIGINS chứa `http://127.0.0.1:8082` cho Flutter và origin Admin dev đã chọn; env example đã sửa, không tự restart tiến trình host chưa biết cách cấp credential. Run configurations dùng `lib/main.dart` nằm trong project Flutter; Android config dành cho Android emulator, máy vật lý cần HTTPS hoặc reverse tunnel được cấu hình rõ.

Inventory đã có dữ liệu thật; không chạy lại toàn bộ chỉ để lấy policy còn thiếu. Tham số `-PoliciesOnly` của launcher inventory đọc project/policy/indexes, không quét lại Firestore/Auth/message. Đã sửa tên release chuẩn `cloud.firestore` và HTTP RPC read-only có deadline/progress; số 400 indexes ở lần cũ vẫn là lỗi đọc chưa kết luận thiếu index. Không thay ADC/IAM/role để lấy dữ liệu.

## Production inventory from Windows host — single command

Run `scripts/run_production_inventory.ps1` through Windows PowerShell with `-NoProfile -ExecutionPolicy Bypass -File` from the official project path. It uses the existing `%APPDATA%\gcloud\application_default_credentials.json` in a child Node process; no login, installation, ADC file change, role/IAM change, Publish or migration occurs. The project is fixed to `mytiktokclone-f9789`; conflicting project/Emulator variables cause preflight refusal. OAuth refresh stays inside the SDK; neither launcher nor artifacts contain tokens or raw SDK errors.

Outputs are created in `docs/application-recovery/production-inventory/<UTC-run-id>/`, with a `latest.json` pointer. Read `inventory.json` and `run-metadata.json` first. Published policy files are sanitized and carry hashes of their sanitized content; **do not deploy these files**. All document values/IDs, dynamic schema keys, Auth identities, private message text and credentials are omitted. Auth returns aggregate counts/providers, Firestore returns collection counts and type/relation summaries, RTDB returns shallow counts and bounded type samples. Private payloads needed for type checks are kept only in process memory. No source media is downloaded.

`PARTIAL` means some reads lacked permission, timed out or reached a bound. `COMPLETE_WITH_SAMPLED_DATA` means planned reads succeeded, **not** that every document was checked. Firestore samples 30 records per known collection, up to three parent documents/five nested records per known subcollection; RTDB samples five children/five messages per known branch. Relationship reads are capped at 500; Auth scanning is capped at 100 pages of 1,000 users. Unknown collection/field names are counted/redacted. Do not treat missing optional/legacy fields as automatic migration approval. The process stops after 15 minutes with partial artifacts retained. This is a schema inventory, not a backup or a performance benchmark.

Launcher syntax and six targeted offline inventory tests passed; no production access or existing platform test suite was rerun for this validation. After the host run, Codex can read the sanitized files directly and consolidate data changes into the existing single migration plan.

## Local source

Official root: `C:\Users\kaito\Downloads\Vifarm_App-master\Vifarm_App-master`. Do not use the historical D-drive project as source. Flutter entrypoint is `apps/mobile-flutter/lib/main.dart`; Admin is `apps/admin-web`; API is `services/application-api`.

## API

`services/application-api/.env.example` documents non-secret variables. Keep `GCLOUD_PROJECT`, `FIREBASE_DATABASE_URL`, `ALLOWED_ORIGINS`, `GEMINI_API_KEY` and `GEMINI_MODEL` in a private runtime secret store. Use the approved workload identity/Application Default Credentials; never put credentials in Flutter or Vite. Start with `node server.cjs` from the API directory. The current local process answers `http://127.0.0.1:8081/health` and `/ready`; do not infer that it is a production deployment.

## Emulator QA

From the repository root:

```powershell
$env:FIREBASE_CLI_DISABLE_UPDATE_CHECK='true'
$env:CI='true'
$env:XDG_CONFIG_HOME=(Resolve-Path .tooling).Path + '/firebase-config'
node C:/Users/kaito/AppData/Roaming/npm/node_modules/firebase-tools/lib/bin/firebase.js emulators:exec --project demo-vifarm-recovery --only auth,firestore,database 'node services/application-api/test/emulator.cjs'
```

Ports are Auth 9097, Firestore 8187, RTDB 9007, Storage 9197. The RTDB namespace is `demo-vifarm-recovery-default-rtdb`. Emulator fixtures are disposable QA data and must not be pointed at production.

## Flutter and Admin

Use the repository Flutter SDK/cache and `PUB_CACHE` documented in the existing recovery report. Run `flutter pub get`, `flutter analyze`, `flutter test`, `flutter build web --target lib/main.dart`; Android requires a working Android SDK/Gradle environment and is currently blocked in this sandbox. Configure `VIFARM_API_URL`/Firebase public config per environment; an emulator URL is accepted only with an explicit emulator flag.

For a single checked startup command after the backend is available, use `scripts/run_vifarm.ps1 -Target chrome -ApiUrl http://127.0.0.1:8081` or `-Target android`. Add `-UseEmulators` only for the demo project. The script checks `/health`, keeps `lib/main.dart` as the entrypoint, and does not switch to production when emulator startup fails.

For Admin, set `VITE_VIFARM_API_URL` to the approved HTTPS API and Firebase public configuration. `VITE_ENABLE_LOCAL_DEMO=true` is development-only; production must use Firebase Auth and server `/v1/admin/session`. Run `npm ci`, `npm run lint`, `npm run build` in `apps/admin-web`.

## Production rollout sequence

After acceptance approval: backup and inventory → validate Rules/indexes → deploy backend compatible with current schema → verify `/ready` and outbox age → publish Rules/indexes → release Flutter/Admin config → smoke-test two approved accounts → monitor errors, latency, pending outbox and stock invariants. Roll back using the approved migration plan; do not mix emulator and production variables. No production command is executed by this guide.
