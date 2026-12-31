# ViFarm nhóm 32 — đối chiếu và nghiệm thu theo đề cương

Cập nhật ngày 18/12/2026. Source chính thức: thư mục Downloads hiện tại, không có `.git` tại root. Đã đọc toàn bộ `VIFARM_NHOM32_KE_HOACH_SUA_APP_THEO_DE_CUONG.md`, tài liệu `ViFarm_Nhom32_Codex_Database_Recovery/CODEX_FIX_VIFARM.md` và đối chiếu hai Rules export trong `production-reference` của gói đó. Export Rules không phải dump database và chưa được xác nhận lại là Rules đang chạy production.

**Chưa đủ điều kiện nghiệm thu ứng dụng với Firebase production.** Đã sửa source, chạy kiểm thử thật trong môi trường cục bộ và ghi số đo API Emulator. Không deploy, ghi dữ liệu production, thay IAM/billing/role, commit/push hoặc chỉnh Word. Fixture trong kiểm thử được tách vào project `demo-vifarm-recovery`; không dùng chúng làm dữ liệu thật, kết quả Gemini, nghiên cứu hoặc khảo sát người dùng.

## 1. Baseline, phạm vi và bằng chứng

- Snapshot trước đợt theo đề cương: [source-before-outline.zip](report-evidence/source-before-outline.zip), 307 file source/config/test được chọn. Baseline trước đợt khôi phục: `recovery-evidence/source-before.zip` và manifest kèm theo. Đây là backup source, không thay thế backup database.
- Hash trước sửa của 318 file nghiên cứu/Rules đối chứng: [protected-before.json](report-evidence/protected-before.json). Kết quả cuối ở [preservation-check.json](report-evidence/preservation-check.json).
- Không lấy source từ `D:\Study\DACN\Vifarm_App`. Node/npm là công cụ đã cài trên máy; vị trí executable không phải nguồn mã ViFarm.
- Chi tiết DB01–DB09, schema commerce/chat, bản khôi phục trước: [VIFARM_DATABASE_AND_FUNCTIONAL_RECOVERY.md](VIFARM_DATABASE_AND_FUNCTIONAL_RECOVERY.md). Tài liệu này là đầu mối bổ sung M0–M5; không coi kết quả lịch sử là kiểm thử source cuối.

## 2. Thay đổi đã thực hiện

| Giai đoạn | Source/thay đổi thực tế | Trạng thái nghiệm thu |
|---|---|---|
| M0 | Một `firebase.json` root trỏ `firebase/firestore.rules`, `firestore.indexes.json`, `database.rules.json`, `storage.rules`; snapshot/hash; giữ reference nguyên trạng | Source/candidate có; inventory production tối thiểu và live Rules/indexes còn BLOCKED |
| M1 | `services/application-api/{server,service,domain,outline,ai}.cjs`; API checkout/order/quote/chat, outbox, analytics, campaigns, search/related products, AI; Firebase token, account/role, requestId, CORS, JSON validation, rate limit, readiness deadline | Admin SDK 13.6.0 đã cài và lockfile có entry; unit/HTTP PASS; credentialed Admin SDK integration/hosted smoke test còn BLOCKED |
| M2 commerce | Flutter `features/orders/repositories/order_repository.dart` gọi API; server tính giá/phí/tồn, reservation/receipt/action atomic, revision báo giá, hoàn tồn một lần, notifications trong transaction | PASS phạm vi Emulator; UI hai phía với Firebase thật chưa chạy |
| M2 chat/social | Trusted membership v2/lease, multi-path message/preview/event; processor tạo thông báo xác định, bảo toàn ACK; follows/likes/comments coupled proof; nhóm thu hồi thành viên | PASS phạm vi Emulator; presence/typing/logout trên hai thiết bị chưa nghiệm thu |
| M2 feed | `PagedVideoFeed`: cursor, gộp trùng, hủy kết quả cũ theo generation, eviction; hai tab phân trang; `VideoControllerPool` dùng chung trong screen/player; lifecycle/TickerMode; cache tách khỏi thay đổi player | Unit/widget chạy trong suite; chưa đo first frame/jank/memory trên thiết bị |
| M2 nearby/search | Giữ sửa khôi phục tọa độ thật/lọc bán kính, debounce/searchPrefixes; API product prefix có cursor và index candidate | Kiểm thử công thức/contract có; độ phủ dữ liệu thật và geo-query còn thiếu |
| M3 AI | Key/model chỉ ở Node; validate MIME/signature/8MiB/JSON, không fetch URL tùy ý, retry hữu hạn/quota/timeout; Flutter gửi video hoặc ảnh bìa có nhãn nguồn, chọn hashtag; Admin text moderation qua Node | PASS unit với upstream được inject; Gemini thật/model/quota còn BLOCKED, không gọi đây là AI thật đã nghiệm thu |
| M3 bản quyền | Upload nối `FirebaseCopyrightService`, video + analysis intent cùng batch; queue ACK khác approval; trạng thái phân tích/kiểm duyệt, retry giữ ID; stream chi tiết ổn định; route `/my-copyright-videos`; nguồn không ghi playback projection của worker | PASS queue/Rules/unit/widget; worker thật với video được phép còn BLOCKED |
| M3 nông sản | Picker sản phẩm đang hoạt động/đã duyệt thuộc gian hàng người đăng; tối đa 5, Rules kiểm sở hữu/duy nhất; provenance version 1 tự khai; gợi ý cùng danh mục qua Node hiển thị ở chi tiết | PASS Rules ownership/provenance; chưa nghiệm thu video → hàng → đơn qua UI thật |
| M3 Admin | Loại công thức visits giả và sparkline tĩnh; aggregation/7 ngày UTC, null khi thiếu event; server role check, cô lập local demo khỏi production; viewer không có trang ghi; trang cấu hình campaign qua Node | Typecheck/build có; role backend Emulator có; tài khoản admin production chưa đăng nhập |
| M3 chiến dịch | Admin lưu trạng thái/thời hạn/vùng/hashtag/trọng số; public API chỉ trả active đúng hạn; telemetry click kiểm video thuộc chiến dịch | Backend có kiểm thử; cấu hình mới chưa thay toàn bộ nhánh xếp hạng và telemetry Flutter cũ — PARTIAL |
| M4 | Full Flutter test/analyzer/build, Node tests, Rules Emulator, workload tìm kiếm 20 phiên, gói review có manifest/diff | Xem kết quả cuối bên dưới; Android/device/performance UI và production còn BLOCKED |
| M5 | Có kịch bản và mẫu thu thập ẩn danh ở mục 8 | NOT RUN: chưa có người tham gia/đồng ý; không tự mời hoặc bịa UAT |

Sửa thêm: upload Cloudinary dùng `XFile.openRead()` theo chunk, callback byte tính trên payload file; video còn pending/restricted không được adapter RecSys đưa vào danh sách công khai. Không sửa thuật toán/model/dataset/benchmark trong hai thư mục nghiên cứu.

## 3. Hợp đồng database và quyền

| Dữ liệu canonical | Writer/reader và bất biến |
|---|---|
| `users`, `profiles`, username/follow mirrors | UID Auth là danh tính; client không đổi role/trạng thái đặc quyền; follows/social event cùng commit |
| `videos`, `analysis_requests`, likes/comments | Public cần active/approved/isPublic và mediaState cho phép; legacy thiếu mediaState chỉ đọc theo gate hiện hữu, không tự tạo approval; worker quản lý playback/kết quả; comment soft-delete và counter/proof nguyên tử |
| `stores`, `products` | storeId phải khớp owner/seller; approved/active; giá/tồn/variant/shipping canonical; `provenance` optional `{version:1, originDescription, qualityDescription, verificationStatus:self_declared}`. Không điền dữ liệu cho hàng cũ |
| `carts/{uid}`, checkout receipts, `orders`, actions, `quote_requests` | Client sửa giỏ được phép; Node tính tiền/stock, khóa idempotency bằng digest, kiểm người tham gia/state machine; đơn legacy không có receipt cần đối soát, không tự gắn inventory marker |
| RTDB `ChatMembers`, `account_access`, `Chats`, `ChatList` | Server cấp membership schemaVersion 2/verified/epoch và lease tài khoản tối đa 60s; message/preview/outbox atomic; outsider/banned không tự cấp quyền |
| Firestore `chats/{id}/messages` | Membership nhóm kiểm ở Rules; xóa thành viên thu hồi đọc |
| `social_events`, `notification_outbox`, RTDB `chat_delivery_events`, `Notifications` | Người nhận dẫn xuất từ bản ghi canonical; event client có proof, processor đặc quyền; deterministic ID và create-if-absent; client chỉ ACK trường đọc hợp lệ |
| `application_events`, `analytics_daily` | Server-only theo default deny; event source fact phải có timestamp thật; session/view dedupe UID/video/15 phút; view ≥3s do client quan sát, không chứng minh khán giả là người thật |
| `campaigns` | Admin qua Node ghi cấu hình; staff đọc quản trị; API active/period filter; không tin weight từ người đăng video |

API và cấu hình chạy: [application-api/README.md](../services/application-api/README.md). Index mới gồm products theo status/moderation/category và status/moderation/searchPrefixes/document ID. Firestore Emulator không chứng minh index production đã được tạo hoặc ready.

Sơ đồ source: [architecture.mmd](report-evidence/architecture.mmd). Sơ đồ thể hiện kiến trúc đích của source; đường Admin SDK/Gemini/worker không có nghĩa đã triển khai hoặc đã chạy thật.

```mermaid
flowchart LR
  F[Flutter main.dart] --> A[Firebase Auth]
  W[React Admin] --> A
  F -->|ID token| N[Node Express v1]
  W -->|ID token và role| N
  F -->|Rules| D[(Firestore và RTDB)]
  W -->|Rules| D
  N -->|Admin SDK| D
  N --> G[Gemini ngữ nghĩa]
  F --> C[Cloudinary]
  D --> Q[analysis_requests và adapter worker]
  Q --> P[Fingerprint Python giữ nguyên]
  P --> D
  F -. tùy chọn có deadline .-> R[RecSys Python giữ nguyên]
  N --> O[Outbox processor]
  O --> D
```

## 4. Kết quả kiểm thử thực tế

Kết quả tự động cuối, thời điểm và số lượng được tổng hợp trong [validation-summary.json](report-evidence/validation-summary.json); log gốc đi cùng. Không đổi nhãn unit/widget/Emulator thành production E2E.

| Ca/phạm vi | Expected / actual | Evidence và giới hạn |
|---|---|---|
| Node domain/migration/AI/HTTP | Giá/tồn/state/idem; AI validation/quota không giả success; token/CORS/429/readiness fail closed | `node-unit.log`; upstream Gemini unit được inject |
| Firestore/RTDB/Auth Emulator | Checkout đồng thời một đơn; oversell/forgery bị chặn; quote revision; confirm/cancel/finish; lease/group revoke; social counters; notification dedupe/ACK | `emulator-current.log`, `emulator-results.json`; compat service suite plus direct Admin SDK Auth/Firestore/RTDB smoke (`admin-sdk-emulator-smoke.log`); production credentials remain untested |
| HTTP trên Emulator | ID token thật từ Auth Emulator; UID caller; user bị chặn staff API; viewer đọc/admin ghi; campaign expiry; telemetry sum/dedupe | Trong cùng suite; verifier QA là Auth REST lookup, chưa test revoked production token bằng Admin SDK |
| Flutter | Phân trang/eviction, pool/lifecycle, upload stream/queue/status/appeal/replacement, commerce/social/nearby/search và hồi quy toàn app | `flutter-test-current.log`, `flutter-analyze-current.log`; test có tên TC-PROD vẫn là test cục bộ, không phải production |
| Flutter Web | Dựng từ `lib/main.dart` | `flutter-build-web.log`; build không thay thế browser E2E |
| Android | Dựng debug từ `lib/main.dart` | `flutter-build-android.log` nếu có; lỗi quyền/cache/toolchain phải được giữ nguyên trong kết quả, chưa coi là PASS |
| Admin | TypeScript và Vite build | `admin-lint.log`, `admin-build.log`; dùng `--configLoader runner` để tránh esbuild không đọc được thư mục cha trong sandbox |

Đã sửa test adapter để xử lý `FieldValue.delete()` thật về mặt contract; test upload không còn đòi client ghi playbackUrl bị Rules cấm. Demo tests bật mode rõ ràng và dùng đúng key prefs; test visibility chạy callback ngay để không để timer của plugin tồn sau dispose. Không xóa hoặc skip test lỗi để lấy PASS.

## 5. Ma trận TC01–TC27 cho báo cáo

Không có nội dung nguyên văn TC01–TC11 trong tài liệu kế hoạch; giữ mã đó trong Word, chưa gán tên/kết quả mới suy đoán.

| Mã | Kết quả có thể đưa vào báo cáo |
|---|---|
| TC01–TC11 | Chưa đối chiếu từng ca nguyên văn với Word; dùng kết quả tự động theo tên test, chưa gán PASS nghiệm thu |
| TC12 | PASS commerce Emulator; thiếu ảnh hai phía/đơn test được duyệt trên Firebase thật |
| TC13 | PASS DM/preview/ACK/outsider Emulator; thiếu hai phiên UI thật |
| TC14 | PASS membership nhóm/thu hồi đọc Emulator; unread/read UI chưa đủ |
| TC15 | PASS event → notification/dedupe/read ACK Emulator; group notification/UI còn phải kiểm |
| TC16 | PASS quote revision/acceptance Emulator; chưa nghiệm thu giao diện gửi/phản hồi thật |
| TC17 | PASS phân quyền API Emulator, Admin typecheck/build; đăng nhập Firebase admin thật chưa chạy |
| TC18 | PARTIAL: media/JSON/quota/error unit và UI tích hợp; chưa có request Gemini thật |
| TC19 | PARTIAL: campaign backend/time window/role/event; nhánh ranking/config mới Flutter chưa đầy đủ |
| TC20 | PARTIAL: picker và Rules quyền đúng; chưa có UI E2E video–giỏ–checkout thật |
| TC21 | PASS Rules self-declared/không tự verified; UI đã có, chưa nghiệm thu người bán/người mua thật |
| TC22 | PASS telemetry sum/dedupe/null và endpoint Emulator; chưa có số truy cập production |
| TC23 | PASS queue/version/gate theo phạm vi kiểm thử; worker/model thật chưa chạy, không sửa kết quả nghiên cứu |
| TC24 | PASS adapter timeout/filter/fallback và phân trang theo suite; related products mới tích hợp; API nghiên cứu online thật chưa chứng nhận |
| TC25 | Đã đo API tìm kiếm với 20 UID Emulator; xem điều kiện dưới đây |
| TC26 | Chưa đo first frame/cache-hit/jank/memory/RX cùng thiết bị/mạng |
| TC27 | NOT RUN, 0 người tham gia được ghi nhận; không phải kết quả khảo sát |

## 6. Hiệu năng và ảnh

[search-20-sessions.json](report-evidence/search-20-sessions.json) và [CSV](report-evidence/search-20-sessions.csv): 5 đợt × 20 UID Auth Emulator riêng, 100 HTTP request tìm prefix, một sản phẩm fixture khớp. Máy Windows, Ryzen 5 7535HS, 12 logical CPU, khoảng 16GB RAM; thông tin OS/memory tại thời điểm đo nằm trong JSON. Bao gồm HTTP, Auth REST lookup và query Firestore Emulator qua compat QA adapter; không bao gồm Flutter, internet, media hoặc Admin SDK. Chạy lẫn cold/warm, chưa có benchmark baseline cùng workload nên không báo phần trăm tăng tốc. P50/P95 và errors cuối nằm trong JSON/validation summary; mục tiêu tìm kiếm P95 ≤3s chỉ được so trong phạm vi workload này, không suy ra production.

Ảnh `flutter-*-widget.png` nếu có là raster thật từ Flutter widget test với fixture, không phải ảnh Firebase thật hoặc UAT. `capture-admin.cjs` chuẩn bị luồng Chrome + Auth/Firestore Emulator; lần chụp Chrome trong sandbox bị timeout, không có ảnh đăng nhập Admin thật để nghiệm thu. Không tạo ảnh giao diện giả để lấp phần thiếu. Mỗi ảnh bàn giao phải có nhãn môi trường trong evidence manifest.

## 7. Chạy từ source mới và rollout

1. Cài Flutter theo pubspec lock và Node 22+. `flutter pub get` tại `apps/mobile-flutter`; cấu hình Firebase tương ứng ứng dụng đã đăng ký. Chạy `flutter run --target lib/main.dart --dart-define=VIFARM_API_URL=https://<backend-duoc-duyet>`; không cần source local cũ. Backend chưa được deploy thì checkout/chat/AI cần dịch vụ sẽ báo chưa sẵn sàng.
2. QA Emulator: project demo, ba host/ports trong README API; Flutter thêm `USE_FIREBASE_EMULATORS=true` theo adapter và API URL phù hợp máy chạy. Kiểm tra Android emulator loopback `10.0.2.2`; Chrome dùng `127.0.0.1`. Không trộn project thật với emulator.
3. Admin: env Firebase public config + `VITE_VIFARM_API_URL`; server giữ secret. `npm ci`, `npm run lint`, `npm run build`. QA email login chỉ hiện khi bật Emulator và project phải bắt đầu `demo-`; local coordinator chỉ bật trong dev với flag riêng.
4. Migration `node services/application-api/migration.cjs scoped-private-export.json reviewed-plan.json` chỉ dry-run; preimage hash, searchPrefixes, liên kết store rõ ràng; quan hệ chat cần transcript/member/hai preview cùng chứng cứ. Không tự điền stock/địa chỉ/fee/toạ độ/provenance/receipt. Production apply đang khóa; chưa có plan live để duyệt.
5. Gói review `recovery-evidence/VIFARM_NHOM32_REVIEW_ONLY.zip` kèm manifest/diff/source/rules/indexes/evidence. **Không phải gói đề nghị publish.** Trước duyệt production cần lock SDK hoàn chỉnh, kiểm Admin SDK Emulator, live Rules/index inventory, backup scoped preimage, hosting/chi phí/HTTPS, worker/Gemini, Android/browser E2E và plan migration cụ thể.
6. Khi đủ điều kiện mới gom một yêu cầu duyệt rollout thống nhất. Thứ tự dự kiến: backup → indexes ready → backend tương thích → Rules/data đã duyệt → client config → smoke test tài khoản được phép. Không hạ epoch/khôi phục lease cũ khi rollback. Rollback Rules/backend về phiên bản live đã chụp lúc rollout; field migration chỉ phục hồi nếu postimage hash còn khớp, không xóa message/order mới hoặc hoàn tồn lần nữa.

Blocker cụ thể: chưa có credential Firebase CLI/Console để inventory live; chưa chạy credentialed Admin SDK integration/hosted smoke test; chưa có Gemini key/model/quota đã xác minh; worker thật chưa được chạy cùng asset được phép; chưa có hosting được duyệt; Android cache/toolchain cần kiểm lại; browser capture timeout; chưa có UAT thật. Các phần này không thể chuyển PASS bằng fixture hoặc build.

## 8. M5 — dữ kiện phải thu thật

Hiện có **0 người tham gia được xác nhận**, không có tỷ lệ hoàn thành hoặc điểm hài lòng hợp lệ. Không dùng 20 tài khoản Emulator thay 20 người dùng. Khi nhóm tuyển được tình nguyện viên và có đồng ý ẩn danh, ghi mỗi dòng: mã người tham gia, nhóm vai trò, thiết bị/mạng, nhiệm vụ, thời gian, hoàn thành/không, lỗi, dễ dùng 1–5, phản hồi, bằng chứng đồng ý được lưu riêng. Không ghi tên/điện thoại/token trong báo cáo.

Nhiệm vụ: xem video → hàng → giỏ → đơn thử → seller xác nhận → chat/thông báo → tìm kiếm/địa phương; creator đăng video/hashtag; staff xem thống kê và xử lý nội dung. M5 đang NOT RUN; chưa kết luận ứng dụng hoàn chỉnh hoặc sẵn sàng production.
