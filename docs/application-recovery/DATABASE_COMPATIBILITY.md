## Latest business contract delta (2026-12-19)

See [BUSINESS_E2E_20261219.md](BUSINESS_E2E_20261219.md). New trusted-only `carts/{uid}/checkout_quotes/{id}` ledger stores requestId, termsFingerprint, createdAtMs, expiresAtMs and contractVersion=1. Confirmation revalidates current terms; legacy callers without preview remain server validated. No client permissions changed. Shipping keeps existing schema and revision; optimistic revision check prevents stale seller overwrites. Save now writes only videoId/savedAt, matching existing Rules, and reads content from the currently authorized source video. Existing saved documents are not rewritten.

Emulator schema/transaction tests and 10 compatibility tests pass; this is not verification of published production Rules/indexes. Missing legacy membership and product-store links still require reviewed reconciliation. Existing production shipping data is unchanged. Preview-ledger retention is an operational follow-up; this phase runs no cleanup/migration.

# Database compatibility review

## 2026-12-19 runtime and reconciliation update

Latest read-only browser observations: video `1794633525808` has valid public-approved MP4 media; raw/transformed delivery supports HTTP 206/Range and H.264/AAC. Its totalLikes and true Like memberships both equal 5. Product `tSFUxuc0OASmAhCxS88N` references an existing owner-matched store without `shippingConfiguration`; the buyer cannot infer free delivery. No product/store/receipt/membership data was changed. See [E2E_20261219.md](E2E_20261219.md) for current acceptance boundaries.

- Current API 8081 correctly rejects `http://localhost:52680`; canonical `http://127.0.0.1:8082`/`localhost:8082` origins pass exact CORS checks. The recent failure was a wrong Flutter runtime origin. Older reports about 8082 being rejected refer to previous stale processes and are superseded by this check.
- `start_vifarm_host.ps1` checks source revision/project/runtime identity and refuses to terminate unmanaged processes. Use a separate API port for the old process. Admin Vite now uses strictPort to prevent an automatic origin change.
- `prepare-migration.cjs` reads current document IDs, typed REST fields, owner relations, Auth disabled flags, order receipts/actions and verifiable chat evidence on the Windows host. Its output supplements the existing anonymized inventory; it has NOT run against production here. Unknown relations remain blocked.
- Private document collection excludes credential/password/token fields recursively and group message content. Direct-message bodies are compared in memory only. Shared output contains HMAC aliases and counts, not IDs/preimages or message content.
- Profile and Inbox row stream providers now dispose listeners after the last consumer closes. Share recipient widgets watch provider state rather than creating a new one-shot stream future on each rebuild; one-shot contact lookups use getProfile.

## Kết quả production đã đọc — 19/12/2026

Đã đọc toàn bộ lần chạy `production-inventory/20261218-175958-979Z` (kết thúc `2026-12-18T18:01:37Z`, `PARTIAL`), gồm inventory, metadata, pointer và Rules RTDB. Project `mytiktokclone-f9789` đã xác minh ACTIVE. Những ghi chú “chưa có inventory” ở phần lịch sử phía dưới được thay thế bởi kết quả này.

| Dữ kiện thật | Nguyên nhân/ảnh hưởng đối chiếu source | Xử lý |
|---|---|---|
| 34 users, 29 profiles; mẫu 30 users đều có Auth; Auth tổng 33 | Chênh lệch tổng không xác định được UID nào thiếu/orphan. Mẫu có 7 thiếu status, 4 thiếu role; không được tự cấp admin hoặc kết luận toàn bộ account hỏng | Đối soát theo UID trong dry-run riêng, giữ default role user và gate account hiện hữu |
| 32 videos; mẫu 30: 9 thiếu status/isPublic, 8 thiếu timestamp số, 21 thiếu mediaState, 4 public gate conflict | Query yêu cầu active/approved/isPublic loại legacy; gate share trước đó chưa kiểm active/mediaState thống nhất với feed | Đã sửa `video_access.dart`; cần kế hoạch chuẩn hóa có chứng cứ, không tự public/approve |
| 8 products, cả 8 được đọc; 5 storeId dangling; 4 stores, chỉ 1 có tọa độ | Checkout kiểm gian hàng canonical nên từ chối hàng lỗi; nearby phải loại shop không có GPS. Không được tự ghép theo vị trí/mặc định | Dry-run bổ sung sửa liên kết chỉ khi export stores hoàn chỉnh và seller có đúng một store; GPS do owner nhập |
| 2 orders, cả 2 thiếu receiptPath/contract v1 phù hợp; một có inventoryState reserved | Backend từ chối chuyển trạng thái đơn legacy để tránh hoàn/trừ tồn hai lần | Cần đối soát receipt/stock trước migration; không tự tạo receipt cho qua kiểm tra |
| 30 report mẫu đều có timestamp, không có createdAt | Node Dashboard orderBy(createdAt) bỏ sót report. Admin report page tải cả collection và giả Date.now khi thiếu thời gian | Đã sửa Node đọc hai query giới hạn 5, gộp ID; Admin hai listener giới hạn 50 mỗi trường và bỏ thời gian giả |
| 7 chats nhóm; 8 messages trong 3 nhóm mẫu | Có dữ liệu nhóm thật; inventory không phải thử gửi/nhận hoặc kiểm tất cả membership | Giữ kiểm quyền nhóm; chưa gán PASS UI E2E |
| RTDB: 19 Chats, 5 ChatMembers đều v1 trong mẫu, 15 ChatList, 20 Notifications | Server chủ động chặn membership chưa attested. Rules publish thiếu nhánh chat_delivery_events trong multi-path writer mới | Cần một đợt migration/Rules đồng bộ, không bỏ event hoặc mở ACL client |
| account_access.securityEpoch có kiểu string trong mẫu | Source chỉ nhận số cho controls epoch; đây là bất tương thích kiểu có thể xảy ra, chưa biết giá trị/type thực của controls | Backend nhận epoch opaque string/safe integer và giữ nguyên kiểu; không ép chuỗi thành số, vẫn kiểm account/lease/membership |
| analytics_daily/application_events/campaigns đều 0 | Không có thống kê/campaign để hiển thị; không phải lý do tạo visits hoặc campaign giả | Giữ null/empty đúng dữ kiện |
| Published RTDB JSON khớp hoàn toàn production-reference | So với candidate chỉ khác ChatList và nhánh chat_delivery_events | Đã có diff rõ phạm vi; chưa publish |

Các blocker **khác** với lỗi quyền truy cập dữ liệu: Flutter/Admin chặn API HTTP local trừ khi bật Emulator, launcher truyền thiết bị sai và thiếu package context DWDS, backend runtime trả CORS 403 cho Chrome `127.0.0.1:8082`. Đã sửa source transport debug có cờ `ALLOW_LOCAL_API`, launcher/device, run configurations và env example; backend đang chạy chưa tự nạp cấu hình mới.

Giới hạn của lần inventory: RTDB instance discovery trả 403 nhưng các nhánh/rules được đọc bằng endpoint canonical; Firestore Rules export bỏ sót release `cloud.firestore` do bộ lọc script (đã sửa); index/field-list API trả 400 nên **không được hiểu là không có index**. Cần lấy bổ sung các policy/index còn thiếu bằng chế độ `-PoliciesOnly` của script hiện tại; chế độ này không đọc lại collection/Auth/message. 19 collection khác bị ẩn tên theo chính sách redaction nên chưa thể kết luận bao phủ toàn bộ schema.

Ngày kiểm tra: 19/12/2026. Nguồn chính là thư mục Downloads hiện tại. Firebase Admin SDK `13.6.0` hiện có trong `services/application-api/node_modules` và `package.json`; không dùng source ở ổ D. Backend đang trả `/health` 200 và `/ready` 200.

Package smoke evidence: `docs/report-evidence/admin-sdk-install.json`; direct Auth/Firestore/RTDB Admin SDK Emulator evidence: `docs/report-evidence/admin-sdk-emulator-smoke.log`. These do not grant production data access.

## Phạm vi và giới hạn dữ liệu

Đã đọc source Flutter, Node/Express, React Admin, Rules, indexes, `firebase.json`, các migration/test và hai file đối chứng trong `ViFarm_Nhom32_Codex_Database_Recovery/production-reference`. Không có quyền Firebase Console hợp lệ trong phiên kiểm tra này: `firebase projects:list` trả `Failed to authenticate, have you run firebase login?`. Vì vậy không khẳng định Rules đang Publish giống file local và không đọc/dump dữ liệu production.

## Canonical paths

| Domain | Canonical path | Client operation | Privileged operation | Compatibility result |
|---|---|---|---|---|
| Accounts | `users/{uid}`, `profiles/{uid}` | Auth UID scoped profile/status reads | Node account/role check | PASS in Rules Emulator; live inventory BLOCKED |
| Videos | `videos/{videoId}`, `analysis_requests/{videoId}_v{assetVersion}` | Public approved reads; owner metadata | Worker/moderation writes | PASS pending/public gate; legacy missing media state requires review |
| Products | `stores/{storeId}`, `products/{productId}` | Approved catalog and owner edits | Checkout price/stock; related search | PASS contract/Rules Emulator; legacy stock/store links require dry-run |
| Cart/commerce | `carts/{uid}`, `carts/{uid}/checkouts/{requestId}`, `orders/{id}`, `orders/{id}/actions/{requestId}` | Cart only; order read | Node checkout/status/receipt transaction | PASS Emulator; production legacy receipts not inventoried |
| Quotes | `quote_requests/{id}` | Participant reads | Node revision/expiry acceptance | PASS Emulator |
| Chat | RTDB `ChatMembers`, `account_access`, `Chats`, `ChatList`, `chat_delivery_events`; Firestore groups | Membership scoped reads | Node trusted membership/outbox | PASS Emulator; v1 legacy rooms require attestation |
| Notifications | RTDB `Notifications/{uid}`; Firestore social/outbox | Read and valid `isRead` ACK | Processor creates recipient | PASS Emulator/dedupe |
| Analytics | `application_events/{id}`, `analytics_daily/{YYYY-MM-DD}` | No direct client write | Node telemetry aggregation | Server-only Rules; no production counts read |
| Campaigns | `campaigns/{id}` | Active period read | Admin Node write | PASS Emulator; live records unknown |

## Rules/index observations

The canonical `firebase/firebase.json` references Firestore, RTDB, Storage Rules and Firestore indexes. Candidate copies were synchronized with `scripts/sync_firebase_candidates.py`; `production-reference` remains unchanged. Rules enforce tagged product ownership, unique IDs, active approved stores, self-declared provenance, public media state, coupled likes/comments/follows, order write denial, chat lease/membership and server-only analytics/outbox. Indexes cover bounded product status/moderation/category/search queries. Firebase Emulator validated these contracts; index readiness in the real project remains unverified.

## Compatibility risks requiring production read-only inventory

1. Videos without `assetVersion`, `analysisGeneration`, trustworthy timestamp or media state. Do not auto-approve or publish.
2. Products with missing/ambiguous `storeId`, `stock`, variant IDs, quantity step or price. Do not invent values.
3. Orders without a matching checkout receipt or canonical inventory state. Do not restore stock twice.
4. Chat v1 membership lacking schemaVersion/verified/epoch/lease or previews inconsistent with transcript. Keep blocked; migration requires human review.
5. User/profile records with role/status/lifecycle values outside the active contract.
6. Legacy search data without `searchPrefixes`; migration script only proposes patches with preimage hashes.

The required live inventory is field/type/count only, scoped to the paths above, with PII omitted. It needs an authenticated Firebase read session and must be captured before any Rules or migration approval.

Host handoff: use the single `scripts/run_production_inventory.ps1` launcher; do not run the former direct command. It verifies the fixed project with a read-only Resource Manager request before data reads, uses the existing Windows ADC only in a child process, and excludes Emulator configuration. Its helper `services/application-api/inventory.cjs` collects bounded type/relation summaries, Auth counts, published Rules and indexes. See the existing deployment guide for output limits and `PARTIAL` semantics. No production inventory result is asserted before the host run.
## Store operating contract — 2026-12-21

Client đã đồng bộ với Rules canonical hiện có: owner chỉ active↔closed; suspended chỉ staff và owner không tự mở lại. Emulator kiểm cả owner/staff transitions, outsider/account guards có repository tests. Không sửa schema, Rules, IAM hoặc bản ghi production. Xem [kết quả mới](../../VIFARM_FINAL_TEST_RESULTS.md). Private document intake và approval qua trusted API vẫn là gate riêng, chưa hoàn tất bởi việc sửa operating status.

## Private registration contract — 2026-12-21

Đã bổ sung API/private adapter cho F14/F24. Public stores không nhận thêm taxCode/representative/verificationDocs từ Flutter draft. Private metadata/selected IDs/submission fingerprint/version, request receipts và audit lưu dưới `store_registration_private/{id}`; default Rules deny direct clients. Storage objects nằm trong private bucket cấu hình riêng, không có public/signed URL hoặc Firebase download token. Không có Rules/IAM/schema migration production được thực hiện. Legacy public verification fields được giữ nguyên và bị yêu cầu reviewed reconciliation trước khi qua submit/review mới.

SDK/Rules Emulator có 5 scenario mới, tổng bộ hiện tại 27; GCS PAP/IAM không được Emulator mô phỏng. Runtime revision đã bao gồm `store-registration.cjs`; endpoint/contract cũ được giữ. Private bucket là dependency tùy chọn: health/ready hiện hữu không chứng minh bucket đã được cấu hình. Xem [kết quả mới](../../VIFARM_FINAL_TEST_RESULTS.md) và API README.
