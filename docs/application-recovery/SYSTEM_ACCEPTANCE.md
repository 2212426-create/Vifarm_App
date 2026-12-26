## Latest business phase gate (2026-12-19)

**IN PROGRESS ? scoped QA evidence, not full F01?F33 / production acceptance.** See [BUSINESS_E2E_20261219.md](BUSINESS_E2E_20261219.md) and [F01?F33 mapping](FUNCTIONAL_SCOPE_33.md). Flutter 320/6 skipped, backend 14/14, compatibility 10/10, CORS 2/2 and Emulator 21 pass; analyze has no errors/warnings. Checkout, shipping, Save and Admin identity/branding have direct source changes and regression evidence. The current Windows-host API still needs a verified source restart with Outbox OFF to load the new preview route.

Two-account Chrome QA is scoped: actual checkout UI and Admin UI smoke plus repository/SDK integration for other actions. Full social UI permutations, secure store registration submission, negotiation UI, Admin decisions/appeals, remaining report features and Android device tests are outstanding. SDK exists; actual adb fails its profile-directory permission check. No production Rules/IAM/data changes, migrations, production Outbox enablement or research changes occurred. Historical claims below are superseded only where this section and the linked evidence explicitly provide newer results.

# System acceptance

## 2026-12-19 acceptance delta

Status: IN PROGRESS / NOT ACCEPTED FOR PRODUCTION. Direct source fixes and focused regressions completed; the four requested phases are not all accepted.

CORS configuration/launcher, stable ports, private read-only migration preparation and profile listener lifecycle are implemented. Current results: Node focused checks 17/17 across HTTP/inventory/store/planner/privacy/rehearsal, Flutter focused 21/21, Admin typecheck PASS; launchers parse/ValidateOnly PASS. No installation or unrelated baseline suite rerun. Protected baseline: 318 files checked, zero changes.

Still required: successful host launch of updated API/Chrome/Android, rendered and authenticated UI E2E with approved users, host record-level reconciliation/policy export, review of one consolidated production manifest, staged Emulator execution of that exact approved migration, and comparable device performance measurements. No production migration, Rules publication or synthetic receipt/member/stock data was created. Outbox is OFF by default in the host launcher to avoid automatically processing production events during setup; notification delivery is not accepted until reviewed rollout/approved-account testing.

## Trạng thái mới sau inventory production

Đã xác minh project ACTIVE và đọc inventory thật `20261218-175958-979Z`: Firestore counts/type/relation samples, Auth aggregate và RTDB data/rules. Không có thao tác ghi production. Các gate cũ “chưa có inventory” chỉ còn áp dụng cho Firestore published Rules/indexes chưa thu đầy đủ; không cần đăng nhập Firebase/ADC lại.

Source đã sửa những lỗi xác minh được; migration thống nhất nằm trong `DATABASE_MIGRATION_PLAN.md`. Chưa nghiệm thu toàn ứng dụng: 5 product-store links dangling, đơn legacy thiếu receipt, chat membership v1/Rules cần đồng bộ, legacy video cần review; CORS runtime hiện tại chưa cho Chrome. Chrome renderer/Android chưa có UI E2E thành công. Không đề nghị deploy/publish hoặc biến các lượt test cục bộ thành PASS production.

## Current gate

**CONDITIONAL / NOT ACCEPTED FOR PRODUCTION.** The source implementation and local contracts are substantially restored. Acceptance of Firebase production requires the blockers below to be closed with evidence.

## Evidence already available

- Node/HTTP: 10/10 PASS.
- Firebase Emulator: commerce, chat, group membership, notifications, Rules, campaign expiry, telemetry, provenance and tagged-product ownership PASS.
- Flutter: 308 tests pass, 6 skipped; analyzer 0 errors; Web build from `lib/main.dart` pass.
- Admin typecheck/build pass.
- Firebase Admin SDK `13.6.0` is installed; an Admin SDK Auth/Firestore/RTDB Emulator smoke test passed, scoped to demo data. This is not a live credential test.
- Review artifacts: `docs/report-evidence/`, `docs/recovery-evidence/`, `docs/VIFARM_OUTLINE_ACCEPTANCE.md` and `docs/REPORT_UPDATE_FACTS.md`.

## Blocking acceptance conditions

1. Authenticated read-only inventory confirms live Rules/indexes and production schema.
2. Firebase Admin SDK 13.6.0 is reproducibly installed from the committed lockfile on the approved runtime (met locally); a hosted/credentialed production smoke test remains required.
3. Backend is hosted behind approved HTTPS/CORS/runtime identity; `/health` and `/ready` are smoke-tested there.
4. Gemini model/key/quota and the real copyright worker are configured server-side with an approved media asset; no client secret is shipped.
5. Migration dry-run, scoped backup, reviewed manifest and rollback rehearsal are approved.
6. Chrome and Android E2E with two approved users, seller and staff account cover chat, group, notifications, likes/comments, checkout/order and Admin permissions.
7. Performance measurements use the agreed device/network/data workload.
8. M5 UAT records real participants and consent; current participant count is zero.

No production publish, migration, account role change or data deletion is authorized by this document.
# 2026-12-19 environment correction evidence

Current scope and evidence: [E2E_20261219.md](E2E_20261219.md). Chrome playback now has a before/after reproduction and a new-build smoke test at canonical origin (guest, write endpoints blocked), covering first frame/autoplay, unmute and next-video playback. This is not full signed-in product acceptance. Inbox, notification read/ACK and Save persistence still need two-account QA browser journeys. Checkout is correctly blocked by missing seller shipping configuration; the new explanation/disabled-submit behavior has a widget regression test.

- Canonical Flutter Web source: `apps/mobile-flutter`, entrypoint `lib/main.dart`, host `127.0.0.1`, port `8082`, API `http://127.0.0.1:8081`.
- `http://127.0.0.1:8082` responds HTTP 200 and is served by the Downloads-source Flutter SDK. `localhost:52680` is not an accepted ViFarm origin and is unavailable after stale-session cleanup.
- A prior HTTP 403 from `localhost:52680` is classified as environment misconfiguration. BUG-01 through BUG-06 require a fresh authenticated browser run on the canonical origin before any repository-level behavior is changed.
- Flutter `analyze --no-pub` completes with no analyzer errors; it reports existing style/deprecation infos only. Admin lint/build and backend/emulator suites remain passing.

## Current gate — 2026-12-21

IN PROGRESS. [Gap analysis mới](../../VIFARM_REPORT_GAP_ANALYSIS.md) và [kế hoạch](../../VIFARM_REPORT_IMPLEMENTATION_PLAN.md) là DRAFT do thiếu đúng Word yêu cầu. Source fixes/store regressions có Flutter 330/6 skipped, analyze 0 error/warning, backend 14+CORS 2, compatibility 10 và Emulator 22 PASS; Web main.dart build PASS. Fresh Chrome chưa chạy (CDP cũ unavailable), Android vẫn bị adb profile permission. Không nâng kết quả lịch sử thành nghiệm thu mới; không production changes hoặc nghiên cứu thay đổi. Xem [final test results](../../VIFARM_FINAL_TEST_RESULTS.md) để phân biệt lớp kiểm thử.

## Latest private registration gate — 2026-12-21

Đã xác nhận báo cáo `ViFarm_Nhom32_ChinhSua/32_BaoCaoToanVan.docx`, đủ F01–F33; gate thiếu report ở lịch sử đã đóng. Mốc source mới: Flutter 338/6 skipped, analyze 0 error/warning (196 info), backend 22, compatibility+CORS 12, Emulator 27 và Admin/Web build PASS. Private intake/trusted review/audit đã được implement và kiểm SDK/Rules; chưa là fresh Chrome/Android registration journey hoặc chứng nhận private bucket/IAM production. Chrome riêng có sandbox bị OS/GPU chặn; Flutter launcher health/ready runtime probe không đạt vì host dependency không khả dụng, không được đổi gate thành PASS. Toàn sản phẩm vẫn IN PROGRESS. Không production writes/Rules/IAM/migration/Outbox enable hoặc research changes. Xem [final results](../../VIFARM_FINAL_TEST_RESULTS.md).
