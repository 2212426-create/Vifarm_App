## Latest phase-2 disposition (2026-12-19)

No production migration was executed or newly authorized. The reviewed inventory/manifest under `production-inventory/20261218-191535-176Z/` remains read-only. Reference-only Save, optional API quote ledger and seller-entered shipping require no bulk rewrite. QA fixture resets in the browser host apply only after exact demo-project and Emulator-host assertions, never to production.

Legacy chat v1 reconciliation and dangling product-store references retain the existing manifest/backup/dry-run/conditional rollback gates. Do not invent seller identity, membership, fees, stock or receipts. Missing shipping must be entered by the real owner through validated settings. See [BUSINESS_E2E_20261219.md](BUSINESS_E2E_20261219.md).

# Database migration, backup, dry-run and rollback

## 2026-12-19 implementation status for the SAME batch INV-20261218

No production changes applied. The original inventory identifies counts, not record IDs; it cannot establish the correct store for each of the five products or invent receipt/inventory history for two orders.

Implemented the host-only read collector `prepare-migration.cjs`, evidence planner `migration-batch.cjs`, secret filter `migration-private-document.cjs`, and pure in-memory rehearsal `migration-rehearsal.cjs`. Run the existing inventory entrypoint with `-PrepareMigration` to prepare the actual batch. No apply/publish executor is enabled.

Private output is `.tooling/private-migration/<run>/`, secured to the current Windows SID before collection: `preimages.json`, `review-manifest.json`, `backup-integrity.json`, `offline-rehearsal.json`. Keep this directory private and out of source archives. Typed field preimages, updateTime, proposed values and reference hashes support field-scoped rollback; embedded credentials are excluded. No message body is backed up because proposed patches never alter bodies.

- Product storeId: complete store coverage, one ownerId=sellerId match and verified user/Auth; missing/ambiguous ownership is blocked. No price, stock or moderation changes.
- Legacy chat: explicit old pair, canonical room identity, active users/Auth, complete pair-only transcript, both latest previews, valid security epoch. Propose v2 INACTIVE with zero expiry; authenticated backend renews a short lease later. Preview patches add only missing roomId/messageId; retain isRead/body. Never replay historical notifications.
- Reports: createdAt only from a positive safe-integer timestamp. Video public/status/mediaState and upload-time gaps require evidence; never auto-approve.
- Orders: collect authentic receipt and action history. Legacy contract/inventory conversion remains blocked, even if a receipt is found, pending inventory/terminal-action reconciliation. No generated receipt or stock correction.
- Review carts, group members/senders, nested follows/saved/liked references and notification targets; findings do not create relationships. Coverage limits are reported and cause partial status.
- Re-read proposed Firestore records/references before finalizing. Offline rehearsal checks repeat application and rollback of recorded preimages, with ChatList field projections identified separately. This is NOT an Emulator execution or proof of a production concurrency-safe executor. Final apply must revalidate all ownership/Auth/epoch/absence predicates against current data after approval.
- The same host run completes missing Published Rules/index evidence with the corrected release filter. Incomplete policies remain PARTIAL, never treated as an empty deployed configuration.

Shared output: `docs/application-recovery/production-inventory/<run>/migration-summary.json`, sanitized inventory/coverage and policies. A real-ID manifest does not yet exist until this host run succeeds. Production approval remains pending for ONE consolidated manifest, Rules/index diff, blocked list and rehearsal evidence.

## Một đợt thay đổi thống nhất đề nghị duyệt — INV-20261218

Nguồn: inventory production `20261218-175958-979Z`, đã đọc hết. **Chưa áp dụng bất kỳ thay đổi production nào.** Bảng dưới là phạm vi/phương pháp duyệt theo đợt; chưa phải manifest có đủ document IDs/preimages để chạy production. Inventory ẩn ID không thể thay thế backup hoặc scoped dry-run.

| Nhóm trong cùng đợt | Phạm vi đã quan sát | Đề xuất và điều kiện trước khi ghi |
|---|---|---|
| A. Store/product | 5/8 product.storeId trỏ tới tài liệu không tồn tại | Đọc đủ 4 store và 8 product vào vùng backup riêng; map theo sellerId=ownerId chỉ khi duy nhất một store, không đổi giá/tồn/moderation. Planner đã hỗ trợ dangling khi `coverage.storesComplete=true`, thêm preimage của store đích; trường hợp mơ hồ chờ chủ shop |
| B. Search | Mẫu chỉ 2/29 profiles, 4/30 videos, 3/8 products có searchPrefixes; username_keys 0 | Sinh prefix từ text hiện có; kiểm trùng username trước khi tạo registry, không chiếm username/đổi danh tính. Registry cần manifest riêng trong cùng đợt, không tự chạy qua planner hiện tại |
| C. Video | Thiếu status/public/timestamp/mediaState và 4 conflict trong 30 mẫu | Copy timestamp từ createdAt chỉ khi hợp lệ và chứng minh cùng sự kiện. Thiếu public/status giữ fail-closed; quyết định public/approval phải có moderation/worker evidence. Không dùng default true, không đổi fingerprint, thuật toán hoặc kết quả nghiên cứu |
| D. User/profile | 34 user docs, 29 profile docs, 33 Auth accounts | Đối soát UID trong backup kín. Chỉ bổ sung trường ordinary/default khi có quy định/chứng cứ owner/Auth; không thay role, IAM hoặc nâng quyền. Không tự xóa orphan |
| E. Chat/notification | 5 membership mẫu v1; nhiều preview thiếu roomId/messageId/isRead; Rules publish chưa có delivery event | Attestation từ transcript đầy đủ + member + cả hai preview và Auth/account hiện tại, không tin roomId. Giữ transcript, dựng membership v2 chỉ sau review, không tạo lease lâu dài hoặc hạ epoch. Bổ sung Rules event/ChatList và deploy processor cùng client trong một cửa sổ. ACK cũ giữ nguyên; không replay gửi thông báo lịch sử |
| F. Legacy orders | Cả 2 đơn chưa có receipt hợp lệ | Đối soát người mua/người bán, ledger tồn và trạng thái hiện tại. Không tạo receipt/reserved/contractVersion nếu không chứng minh được, không hoàn kho hai lần. Đơn chưa đủ chứng cứ giữ read-only và báo cần hỗ trợ |
| G. Reports | Mẫu dùng timestamp, không có createdAt | Adapter hiện đã đọc legacy được. Có thể backfill createdAt=timestamp theo preimage, không Date.now, không đổi nội dung/trạng thái xử lý |
| H. Shipping/GPS | Mẫu 4 store chưa có shippingConfiguration; 3 thiếu tọa độ | Chủ shop cung cấp phí/phương thức/địa điểm thật và GPS. Không suy đoán miễn phí, farm pickup, địa chỉ, tọa độ hoặc tồn kho |
| I. Rules/indexes | RTDB live đã có đối chứng; Firestore live/index export còn thiếu | Lấy `cloud.firestore` và indexes đầy đủ trước chốt diff. Không đề nghị publish toàn bộ Firestore candidate khi chưa có live diff. Thêm đúng indexes cho query đã chọn và đợi READY |

Thứ tự **trong cùng một đợt duyệt**: hoàn tất policy/index read-only → backup scoped và lưu hash → xuất dry-run với ID/preimage/postimage, reference hashes và blocked list → diễn tập Emulator → duyệt manifest duy nhất → triển khai backend/CORS/runtime tương thích → indexes READY → Rules/data/client canary. Rollback dùng backup + kiểm postimage; giữ message/order mới và ACK, không xóa dữ liệu hoặc hạ bảo vệ. Mọi quyết định owner/moderation chưa đủ chứng cứ được loại khỏi phần apply, không giả lập để vượt gate.

Planner hiện tại vẫn **khóa apply production**. `migration.cjs` chỉ lập đề nghị searchPrefixes/storeId; các nhóm C–I không được gán là đã có executor production hoặc đã có dry-run trên ID thật. Sau khi có backup/manifest kín đủ chứng cứ mới chốt hành động áp dụng.

No production migration has been applied. Approval is required before any write.

## Phase 0 — read-only inventory and backup

1. Authenticate to the approved Firebase project `mytiktokclone-f9789` with a named least-privilege operator account.
2. Export only field/type/count summaries and hashes for users/profiles, videos/analysis requests, stores/products, carts/checkouts/orders/quotes, chat membership/previews, campaigns and analytics. Exclude PII, media, message bodies and tokens from shared evidence.
3. Create an access-controlled backup of only records selected for migration. Record project, timestamp, Rules/index versions, operator, export digest and retention.
4. Stop if Rules differ from the reviewed candidate or if production/backend version is mixed.

## Phase 1 — offline dry-run

`node services/application-api/migration.cjs scoped-private-export.json reviewed-plan.json` produces patches with preimage hashes and blocked ambiguous records. It can derive bounded `searchPrefixes` and an unambiguous product→store relation. It deliberately refuses orders, stock markers, roles, chat ACL grants, prices, coordinates, receipts and notifications. Review every patch and blocked record with the owner.

## Phase 2 — staged emulator rehearsal

Load a sanitized export into a fresh Emulator project, publish candidate Rules/indexes, run `services/application-api/test/emulator.cjs`, migration idempotency checks and all Flutter/API regression tests. Compare pre/post counts, hashes, permissions, checkout stock, chat access and notification IDs. Preserve the rehearsal artifacts separately from production evidence.

## Phase 3 — production canary after approval

Apply only a reviewed manifest with expected preimage hashes, one bounded collection/path at a time. Use Firestore transactions/batches and a migration marker written by the approved operator. Do not alter legacy order inventory unless a matching receipt proves the state. Keep the backend compatible with both old and new optional fields during the canary.

## Rollback

Stop immediately on hash mismatch, Rules denial, permission expansion, duplicate order/notification, negative stock or chat access anomaly. Restore Rules/backend to the versions captured immediately before rollout. Revert only fields whose current value still matches the recorded postimage; never overwrite a newer user/order/message change. Do not delete records, roll back security epochs, re-open revoked accounts or refund inventory twice. Re-run read-only counts and Rules smoke tests after rollback.

Current status: Phase 0 is **BLOCKED** by missing authenticated Firebase CLI/Console read session. Phases 1–2 are available locally and have been exercised with sanitized Emulator fixtures. No production write occurred.
