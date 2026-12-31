## Latest business phase (2026-12-19)

See [BUSINESS_E2E_20261219.md](BUSINESS_E2E_20261219.md) for current boundaries and evidence. Latest totals supersede historical entries below: Flutter 324 PASS / 6 SKIP; analyze 0 errors, 0 warnings, 186 infos; backend 14/14; compatibility 10/10; CORS 2/2; Emulator 21 scenarios; both launcher regressions PASS; Admin typecheck/build PASS. Browser QA includes checkout UI, real buyer/seller repository integration and Admin UI smoke; consult its result artifact rather than inferring full product acceptance. Store document submission and Android device acceptance remain blocked. No production rollout is accepted.

# Functional test tracker

## 2026-12-19 focused regression (latest delta)

Latest E2E status: see [E2E_20261219.md](E2E_20261219.md). BUG-01 was reproduced after correcting the origin, then fixed and verified in Chrome from a new official build: muted cold autoplay, sound gesture and next-video playback. BUG-05 is confirmed missing seller shipping data and now explains the required seller action without enabling checkout. BUG-02/03/04/06 do not yet have signed-in two-account browser acceptance; do not infer PASS from the environment fix alone. BUG-07/08 source and IDE/branding fixes have regression/build evidence.

Latest totals: **315 Flutter pass / 6 skipped; analyzer 0 errors, 0 warnings, 183 infos** (`--no-fatal-infos`); backend 13/13; compatibility 10/10; CORS 2/2; Emulator 20 scenarios; launcher and Admin build/typecheck pass. These supersede earlier totals below. Chrome coverage is guest public playback only; signed-in end-to-end features remain pending.

### Runtime/outbox investigation

- Launcher now normalizes quoted/unquoted Windows Node command lines, preserves PID/start-time/runtime/revision/service checks, and retries `/ready` for a bounded 20 seconds. A readiness 503 remains a dependency failure; it is never converted to `ready=true`.
- Outbox processing is isolated per event. Logs are structured and redacted (`event`, collection, opaque event ID, operation, type, attempt, retryability, error name/code/message/cause/short stack). Exponential backoff with jitter is in-memory and leaves exhausted events pending for manual review; no production event was deleted, reset, replayed, or bulk-updated.
- `service.processEvents()` now normalizes Firestore Timestamp versus numeric timestamps and preserves RTDB transaction idempotency. Malformed chat delivery events are diagnosed as permanent and marked invalid only when that event is explicitly proven malformed by the existing schema check.
- Unit outbox regression: **3/3 PASS** (success/idempotency, transient failure/backoff, permanent malformed event). Backend test suite is now **13/13 PASS**; production compatibility **10/10 PASS**; local runtime/CORS **2/2 PASS**.
- Firebase Emulator integration: **PASS-EMULATOR**. The CLI was run with a workspace-local `XDG_CONFIG_HOME`; all emulator scenarios completed successfully, including concurrent outbox delivery/replay, notification ACK preservation, chat delivery, checkout/order and quote idempotency. Permission-denied lines are expected negative Rules assertions.
- The currently running host process is still the pre-worker-fix revision `4f7857...` with `outboxEnabled=true`; the new source revision is `e2c77e...`. It was not killed from this sandbox. Restarting with `-RestartApi` and without `-EnableOutbox` is the safe pause/reload step because launcher metadata identifies PID, start time, runtime ID, project, and service.
- Latest existing read-only inventory evidence (2026-12-18) showed `social_events` sampled/count 1 with status `delivered`, `notification_outbox` count 0, and RTDB `chat_delivery_events` childCount 0. This is historical evidence, not a current post-restart production assertion; no new production read/write was performed during this source fix.

### 2026-12-19 Flutter host E2E environment correction

- Root cause for the reported API failures was environment selection: Chrome was served from `localhost:52680`, while the Node exact CORS allowlist and API configuration are pinned to Flutter Web `127.0.0.1:8082`/`localhost:8082`. The former origin correctly received HTTP 403; this was not a repository/API permission failure.
- The old `D:\Study\DACN\Vifarm_App` Flutter process group was identified by the supplied PID/start-time/path evidence and stopped only for PIDs `36924` and `79204` (the associated `45420` process was already gone). No Downloads Flutter process, Node process, or unknown process was stopped.
- CIM/tasklist access was denied in the sandbox, so a fresh parent-child tree could not be collected. Cleanup used the user's supplied ownership mapping and observed process start times/executable paths; no complete tree verification is claimed. Remaining 8082 processes were left intact.
- `run_vifarm.ps1` uses `lib/main.dart`, API `127.0.0.1:8081`, exact web port `8082` and `--no-pub`. It refuses to adopt an occupied server based only on an SDK executable path: that does not prove its app working directory/defines. No automatic process termination occurs.
- Added `.vscode/launch.json` for official Chrome `8082` and Android Emulator `10.0.2.2:8081` configurations. Added `scripts/test_run_vifarm.ps1`; launcher regression passed.
- Admin user-facing branding was changed from TopTop to ViFarm in HTML title/description, UI strings and export names. Internal theme storage keys were preserved. Admin lint/build passed.
- Correct-source Flutter Web server is currently responding HTTP 200 at `http://127.0.0.1:8082`; the stale `52680` endpoint is unavailable. This is an environment E2E evidence point; media/player and authenticated two-account flows still require browser interaction on the host.

## 2026-12-19 source recovery delta

| Change | Result | Boundary |
|---|---|---|
| Checkout/order status backend gate | Fixed `OrderRepository`: normal repositories now use the authenticated Node API; direct Firestore is limited to explicit local transaction tests | Requires a running API, Firebase Auth session and valid cart/store data |
| Group management screen | Added the existing member-add flow to the management screen; removed the misleading “unsupported” add-members state | Ownership transfer still requires a server contract; no production membership writes were made |
| Direct `main.dart` Debug launch | Canonical fallback is `127.0.0.1:8081` / `10.0.2.2:8081`, matching `local-runtime.json` and the host launcher | Host API must be started first; physical Android devices need an explicit `VIFARM_API_URL` |
| Like preflight | Client now checks canonical `isPublic`, `moderationStatus`, `status` and `authorId` before submitting the Rules-coupled transaction | No Rules relaxation; legacy/noncanonical videos remain unlikable until reconciled |
| Production symptom handoff | Added `docs/application-recovery/firebase-manual-fix-plan.json` with evidence-gated video, like, Admin and commerce checks | Review-only; no production write or Rules publish |
| Admin Web Firebase runtime | Added `apps/admin-web/.env.local` for project `mytiktokclone-f9789`; `npm run lint` and `npm run build` pass | Restart the Vite process so it reloads the new environment |
| Host API readiness | Codex host log records OAuth token request blocked by sandbox `EACCES` to `oauth2.googleapis.com`; no ADC/IAM change made | Run the launcher from the normal Windows host session |

| Check | Actual result | Boundary |
|---|---|---|
| CORS exact Flutter/Admin origins | PASS, real local HTTP; outsiders 403, unauthenticated POST 401 | New source, ephemeral test server; old 8081 still 403 |
| Store mapping/chat evidence/backup filtering/offline rollback | 6/6 PASS | Pure unit tests; no production migration |
| Existing HTTP + inventory + product migration regression | 11/11 PASS | No external Firebase writes |
| Flutter profile listener lifecycle, chat send/ACK, follow/avatar, share/group routing, comment navigation | 21/21 PASS | Flutter test runner, not Chrome/Android E2E |
| Host launchers | PowerShell parsing and ValidateOnly PASS | Does not prove host credentials, private ACL creation or native renderer work |
| Admin TypeScript | PASS | Typecheck; no staff login/UI claim |
| Chrome renderer and Android | Still BLOCKED in Codex context | Prior DWDS package context fix retained; renderer timeout and .android/Gradle require Windows host |

Actual product data: inventory read all 8 products and 4 stores; five store references dangle and only one store has GPS. These are not production shopping/nearby PASS results. Published Firestore Rules/index evidence and record-level reconciliation remain incomplete. No new account/production UI writes were executed.

## Delta sau inventory production — 19/12/2026

- Đã đọc lần `20261218-175958-979Z` hoàn tất PARTIAL; không còn coi production inventory là chưa chạy. Findings và phạm vi migration nằm trong hai tài liệu database hiện có.
- Sửa client API local HTTP độc lập Emulator, URL credentials/query/fragment bị chặn; release dùng HTTPS. Sửa launcher `-d`, Android loopback, DWDS package context, readiness/CORS; thêm run configs `main.dart` và Android debug network policy.
- Sửa shared-video gate active/mediaState; sửa latest-report timestamp legacy và bounded queries; epoch chat giữ kiểu string/integer, không coercion hoặc bỏ membership review. Planner store dangling thêm coverage/reference hash.
- Kiểm thử **chỉ phần vừa đổi**: Node 10/10 (production compatibility/migration/inventory), Flutter 16/16 (endpoint + UI regression), Admin TypeScript PASS. Đây là regression cục bộ, không phải thao tác production.
- Trực tiếp chạy `main.dart` với Chrome headless: debug server HTTP 200, renderer CDP timeout; chưa có screenshot/GUI hoặc E2E thành công. Backend hiện tại trả `/ready` true nhưng CORS origin `http://127.0.0.1:8082` trả 403; cần runtime ALLOWED_ORIGINS mới trước Chrome authenticated API.
- Android: đã thử ADB và build debug trên source đổi manifest. ADB không tạo được `\\.android`; Gradle AndroidLocationsBuildService/AndroidDirectoryCreator thất bại dù đã đặt user-home trong workspace. Chưa có Android UI run.
- Chưa đăng nhập tài khoản thật hoặc gửi tin/đơn/comment production: không có danh sách tài khoản/dữ liệu thử được duyệt cho các thao tác ghi. Không tự biến quyền đọc inventory thành quyền ghi production.
- SHA-256 kiểm 318 file nghiên cứu/reference: **0 thay đổi**.

Status vocabulary: **PASS-UNIT**, **PASS-EMULATOR**, **PASS-BUILD**, **NOT RUN**, **BLOCKED**. A local fixture never becomes a Firebase production or UAT PASS.

Production inventory handoff: `scripts/run_production_inventory.ps1` is ready for a host-side read-only run using the existing Windows ADC. PowerShell/Node syntax, environment guards and six privacy/contract tests passed. Real inventory remains **NOT RUN** until `production-inventory/latest.json` points to a completed host run; this does not change any application acceptance result.

| ID | Function | Source/contract checked | Result | Evidence/remaining work |
|---|---|---|---|---|
| F01 | Register/login/logout/profile | Auth providers, session/status, profile repository | PASS-UNIT / PASS-EMULATOR | Full Firebase account/browser flow not run |
| F02 | For You/Lâm Đồng/following feed | `PagedVideoFeed`, cursor, public gate, pool | PASS-UNIT | Device first frame/jank not measured |
| F03 | Upload/manage video | Firebase copyright service, queue batch, owner edit | PASS-UNIT | Real Cloudinary/worker asset not run |
| F04 | Play video | `VideoMediaUrl`, public media state and pool | PASS-UNIT | Android/browser playback not run |
| F05 | Like/comment/reply/share/save | coupled Rules/proofs and repository transactions | PASS-EMULATOR/UNIT | Two-user UI E2E not run |
| F06 | Follow/follower list | mirrored relation and social outbox | PASS-EMULATOR | UI E2E not run |
| F07 | Search video/account/product | bounded queries, prefixes, cursor | PASS-EMULATOR | Production index not verified |
| F08 | Direct chat | trusted session, room lease, message preview | PASS-EMULATOR | Two real accounts not run |
| F09 | Group chat | member checks and removal revocation | PASS-EMULATOR | UI share-to-group not run |
| F10 | Notifications/read navigation | deterministic outbox, ACK preservation | PASS-EMULATOR | Device notification presentation not run |
| F11 | Nearby agriculture | real coordinates and distance helper | PASS-UNIT | Inventory: 1/4 stores has GPS; real UI pending |
| F12 | Marketplace/product details | approved seller/store/product Rules | PASS-UNIT/EMULATOR | Inventory: 8 products read, 5 dangling store links; real UI pending |
| F13 | Store registration/management | seller screens and moderation Rules | NOT RUN | Needs approved account/documents; no fake evidence |
| F14 | Cart/address/shipping | cart contract and server shipping config | PASS-EMULATOR | UI checkout with approved account not run |
| F15 | Checkout/order/stock | Node transaction, idempotency, state machine | PASS-EMULATOR; Node 10/10 | Production data/receipt migration BLOCKED |
| F16 | Quotes/contact seller | quote revision/expiry and order accept | PASS-EMULATOR | UI two-party flow not run |
| F17 | Agriculture journal/utilities | existing repositories/routes | PASS-UNIT subset | Full utility regression has no production data |
| F18 | Admin authentication/roles | server role check, viewer read-only, demo isolation | PASS-BUILD/EMULATOR | Firebase Admin account login not run |
| F19 | Admin moderation/campaigns/analytics | API Dashboard/Campaigns | PASS-BUILD/EMULATOR | Live analytics absent by design |
| F20 | Main entrypoint/runtime | `lib/main.dart`, Web build | PASS-BUILD | Android Gradle environment BLOCKED |

Automated totals: Node unit/HTTP **10/10 PASS**; Emulator integration **PASS**; Flutter last full suite **308 pass, 6 skipped**; analyzer **0 errors**; Web build **PASS**. See `docs/report-evidence/` for raw logs. `flutter-build-android.log` is a real environment failure, not hidden.
## Rà soát báo cáo mới ngày 2026-12-21

Xem [tracker hiện hành](../../VIFARM_IMPLEMENTATION_TRACKER.md) và [kết quả mới](../../VIFARM_FINAL_TEST_RESULTS.md). Lượt mới: Flutter 330 PASS/6 SKIP; analyze 0 error/0 warning/186 info; backend 14 + CORS 2; compatibility 10; Emulator 22. Sửa owner store active↔closed, chặn vượt suspended và lỗi render header seller settings; không đổi Rules. Chrome 44 bước bên dưới là lịch sử ngày 19/12, không phải lượt mới. Đúng file Word được yêu cầu chưa tìm thấy nên đối chiếu F01–F33 mới vẫn DRAFT. Không nghiệm thu toàn sản phẩm hoặc production.
