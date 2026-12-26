# ViFarm nhóm 32 — phục hồi database và chức năng

Trạng thái: **CHƯA ĐỦ ĐIỀU KIỆN TRIỂN KHAI PRODUCTION / CHƯA NGHIỆM THU TOÀN ỨNG DỤNG**.

Source chính thức của đợt sửa là thư mục Downloads hiện tại. Không lấy source từ dự án đã sửa trên ổ D. Root không có `.git`; không reset, commit hoặc push. Snapshot trước khi sửa ở `docs/recovery-evidence/source-before.zip`, kèm SHA-256 từng file trong `baseline-manifest.json`. Đây là snapshot của source thực tế trong Downloads, không tuyên bố đã đối chiếu lại mọi entry với ZIP (3).

Đã đọc toàn bộ `ViFarm_Nhom32_Codex_Database_Recovery/CODEX_FIX_VIFARM.md`, Firestore Rules và RTDB Rules trong `production-reference`. Hai file tham chiếu được giữ nguyên. Rules là chính sách truy cập, không phải bản xuất dữ liệu. Chưa có inventory dữ liệu production và chưa xác minh Rules/indexes đang chạy thực tế bằng quyền đọc.

## 1. Nguồn cấu hình duy nhất

| Thành phần | Nguồn triển khai |
|---|---|
| Firebase project dự kiến | `mytiktokclone-f9789`, chỉ dùng khi gói production được duyệt |
| Cấu hình CLI | `firebase.json` tại root |
| Firestore Rules candidate | `firebase/firestore.rules` |
| RTDB Rules candidate | `firebase/database.rules.json` |
| Firestore indexes candidate | `firebase/firestore.indexes.json` |
| Storage Rules hiện có | `firebase/storage.rules` |
| Flutter Android/Web | `apps/mobile-flutter/lib/main.dart` |
| Web Admin | `apps/admin-web` |
| Dịch vụ đặc quyền mới | `services/application-api` |

`apps/mobile-flutter/firebase.json` trỏ về cùng các file Rules/indexes tại root. Những file tên `published`, `live`, `hotfix` cũ là dấu vết lịch sử, không phải bằng chứng về cấu hình live. Các bản `firestore.rules`, `firestore.production-candidate.rules` và indexes ở root/Flutter được đồng bộ với candidate; CLI chính thức vẫn chỉ lấy file trong `firebase/`.

RTDB candidate giữ nguyên chính sách Console, bao gồm root deny, verified membership v2, epoch, lease tối đa 60 giây và truy vấn tin nhắn có `orderByChild('timestamp')`, giới hạn tối đa 40. Bổ sung `.indexOn: timestamp` cho ChatList theo UID. Không cấp quyền client ghi `ChatMembers`, `account_access`, `security_controls` hoặc thông báo chéo UID.

Firestore candidate xuất phát từ bản Console. Phần bổ sung là quyền chủ gian hàng lưu riêng `shippingConfiguration` có kiểm tra schema/phí không âm, và cho phép cập nhật `searchPrefixes` trong hồ sơ gian hàng. Không mở quyền ghi đơn hàng/receipt cho Flutter. Có 20 composite index candidate; diff chính xác nằm trong `recovery-evidence/recovery.patch`. Emulator không chứng minh index production đã tồn tại hoặc sẵn sàng.

## 2. Hợp đồng dữ liệu v1 và nguồn dữ liệu

Không gán `contractVersion` hàng loạt cho dữ liệu cũ. `contractVersion: 1` của commerce chỉ do giao dịch server tạo cùng receipt. Các collection legacy tiếp tục được đọc qua model hiện có; dữ liệu thiếu bằng chứng không tự trở thành giao dịch đã xác thực.

| Luồng / dữ liệu | Field/hợp đồng bắt buộc | Writer / reader | Query, Rules, index |
|---|---|---|---|
| `users/{uid}` | UID, role, status, lifecycle; thông tin liên hệ riêng tư | Chủ tài khoản theo whitelist; staff theo role; API kiểm tra trạng thái | Chủ UID hoặc staff; không query users để tìm tài khoản công khai |
| `profiles/{uid}` | userId, username; metadata công khai | Chủ hồ sơ; aggregate like có proof | Tìm kiếm profiles, không dùng PII trong users |
| `username_keys/{name}` | UID sở hữu duy nhất | Transaction users + profiles + key | Chỉ đổi tên khi `system_contracts/username_registry.ready` đã được đối soát |
| `profiles/{uid}/following/{target}`, mirror followers | `userID`, event ID nếu tạo mới | Actor ghi hai mirror trong transaction | Không ghi counters follower chéo UID; outbox follow cùng commit |
| `videos/{id}` | authorId, status, moderationStatus, isPublic, timestamp, media URI | Creator tạo pending; hệ thống bản quyền/staff quyết định duyệt | Feed luôn ràng buộc active + approved + public; cursor 12/video page |
| `likes/{videoId}` + liked_videos | UID map, index authorId/timestamp | Actor trong transaction 4 tài liệu | Relation + index + video totalLikes + author likes/lastLikeVideoId cùng delta |
| `comments/{id}` | commentId, videoId, authorId, parentId, counters, isDeleted | Actor/role được Rules cho phép | Video lastCommentId; parent lastReplyId; soft delete, không hard delete |
| `social_events/{event}` | actorUid, targetUid, type, pending, createdAt server | Client tạo với proof; processor cập nhật delivered | Không cho tùy ý giả người gửi/người nhận; processor batch tối đa 100 |
| `stores/{id}` | ownerId, status, operatingStatus; vị trí thật nếu có | Chủ gian hàng, staff theo policy | Vị trí thiếu không tự gán; cấu hình giao hàng do chủ nhập |
| `products/{id}` | sellerId, storeId, unit, saleType, stock, quantityStep, minOrderQuantity, giá | Chủ gian hàng; server giữ/hoàn tồn | Checkout không dùng giá/phí/tồn kho client làm thẩm quyền |
| `carts/{uid}` | items; userId, updatedAt | Chủ UID; checkout server trừ dòng đã mua | Giữ nguyên dòng không mua; lỗi checkout không xóa giỏ |
| `carts/{uid}/checkouts/{requestId}` | buyerId, orderIds, fingerprint, contractVersion | Chỉ server | Receipt cùng transaction với đơn, stock và cart |
| `orders/{id}` + actions | parties, item/shipping snapshots, receiptPath, inventoryState | Chỉ API; parties/staff đọc | State machine; action idempotent; không hủy đơn legacy nếu thiếu receipt |
| `quote_requests/{id}` | parties, productId, quantity, unit, versions/currentVersion | Buyer yêu cầu; seller đưa offer; API chấp nhận | Server đối chiếu phiên bản, hạn, giá/phí, store và tồn kho |
| RTDB `Chats/{room}/{message}` | sender/receiver, message, type, timestamp | Thành viên có lease | Atomic message + hai preview; đọc trang 40; receiver seenBy ACK |
| RTDB `ChatMembers`, `account_access`, `presence_visibility` | verified v2, first/second, epoch; TTL, sequence, token cutoff | Chỉ API/trusted migration | Không suy thành viên từ tên room; legacy chưa xác minh bị chặn |
| RTDB `ChatList/{uid}/{peer}` | room/message pointers, preview, timestamp, isRead/pin | Commit gửi tin và owner ACK | Listener 100 preview mới; không ghi đè pin khi nhận tin |
| Firestore `chats/{group}/messages` | memberIds, createdBy; sender, message, type, timestamp | Thành viên theo Rules | Listener 100 tin; chủ nhóm đổi thành viên; viewer chỉ ACK UID mình |
| RTDB `Notifications/{uid}/{eventId}` | action legacy 0/1/2, actor, timestamp, isRead | Processor; owner chỉ đổi isRead | ID xác định từ event, replay giữ nguyên trạng thái đã đọc |
| Journals / entries | ownerId, privacy ở cả journal và entry | Owner | Rules riêng cho entry; không sửa nghiên cứu/benchmark |
| Saved techniques, watched history, interests | user-owned paths và video references | Owner theo Rules | Giữ chức năng hiện có; chưa nghiệm thu UI production |
| Reports, ads, moderation/audit | actor/target/status, role | Theo Rules Console | Web Admin đọc quyền Firebase thật; role revoked bị đăng xuất |

Đây là contract source/candidate, **không phải inventory đã quan sát trên database thật**. `services/application-api/inventory.cjs` đọc count và tối đa 50 mẫu/collection, chỉ xuất field/type/count, không serialize giá trị tài liệu hay UID. Chưa chạy script đó lên production.

## 3. Sửa lỗi theo yêu cầu

| ID | Source đã sửa | Kết quả và giới hạn |
|---|---|---|
| DB01 | `chat_repository.dart`, `chat_session.dart`, `application-api/service.cjs` | Bỏ client set membership; API kiểm tra Firebase ID token, Auth disabled/revocation và users.status/lifecycle. Lease 55s, client gia hạn 20s; lỗi gia hạn đóng listener. Tin cũ chưa được chứng minh membership không tự mở quyền. |
| DB02 | video/comment/profile repositories; API outbox; notification model/UI | Sự kiện cùng commit; processor idempotent ghi RTDB theo event ID, giữ isRead khi replay. Owner ACK ở server; badge không chỉ dựa timestamp local. |
| DB03 | `order_repository.dart`, checkout screen, API domain/service | Provider ứng dụng gọi API; tạo đơn/stock/cart/receipt nguyên tử. Giá/phí đọc server; request ID ổn định trên màn hình checkout. Hoàn tồn khi cancel/returned có receipt; không tự nâng chuẩn đơn cũ. Nhánh transaction cũ chỉ giữ cho kiểm thử local có opt-in, không được provider ứng dụng bật. |
| DB04 | `video_repository.dart` | Transaction đọc trạng thái thật, suy tác giả từ video, sửa đủ 4 tài liệu và event; no-op nếu trạng thái mong muốn đã tồn tại; khóa tap trùng; lỗi commit truyền về UI. |
| DB05 | `comment_repository.dart` | Thêm lastCommentId/lastReplyId, parent validation và outbox; soft delete theo hợp đồng, giữ attribution/thread. |
| DB06 | `near_me_screen.dart`, `nearby_distance.dart`, location/store registration | Bỏ tọa độ dựa vào index và nhãn vận tải bịa; join product.storeId với store.ownerId, lọc khoảng cách thật theo radius. Giữ tọa độ cũ khi sửa draft, từ chối GPS cũ/sai số lớn. Tìm kiếm nearby quy mô lớn vẫn cần truy vấn địa lý/phân trang đầy đủ. |
| DB07 | Firebase configs, candidate Rules/indexes, Emulator tests | Một nguồn triển khai; RTDB được khai báo. Reference không đổi. Chưa xác minh live hoặc publish. |
| DB08 | feed query/repository/providers, model/media helper, warm cache/player | Feed thường không đợi RecSys; cursor, dedup, preload tối đa 2 player sắp tới; Firestore cache 64 MiB. Không bỏ gate moderation. Tab Lâm Đồng/follow và marketplace chưa hoàn tất phân trang mọi dữ liệu. |
| DB09 | `seller_bottom_nav_shell.dart` | Nút Về ứng dụng chính đi `/home`, dùng router hiện có, giữ phiên đăng nhập; chưa duyệt đủ các tab trên thiết bị thật. |

Bổ sung sửa phần tích hợp upload: video pending_review và analysis intent cùng batch; creator không tự tạo public projection/duyệt video. FirebaseCopyrightService không nuốt permission-denied khi enqueue và không client ghi playback projection. Sửa các symbol/provider/model thiếu khiến lib không biên dịch. Không sửa source/model/data/benchmark trong `services/recsys` hoặc `services/video-fingerprint`.

Sửa cập nhật username sang registry transaction thay cho query users bị cấm; registry production chưa ready thì báo rõ cần đối soát. Birthdate mới chỉ ghi users riêng tư. Lỗi truy vấn quyền trong tìm kiếm/count không đổi thành danh sách rỗng hay counter giả.

## 4. Dịch vụ đặc quyền và cấu hình runtime

Các endpoint:

- `POST /v1/chat/session` — lease của UID đã xác thực; có `peerId` thì xác minh/cấp room v2.
- `POST /v1/checkout` — requestId, product/variant IDs, quantity, lựa chọn phương thức và liên hệ thực tế.
- `POST /v1/quotes/{id}/accept` — đúng version được xem, contact/address; server đối soát offer.
- `POST /v1/orders/{id}/status` — requestId và trạng thái, server kiểm tra party/state machine/receipt.

Mọi endpoint yêu cầu `Authorization: Bearer <Firebase ID token>` và `verifyIdToken(token, true)`. HTTP error không trả raw exception/PII. CORS chỉ origin được cấu hình. Không có endpoint cấp role, thay IAM hay chạy migration production. Outbox được poll trong tiến trình API, có khóa tránh poll chồng; ID notification ổn định cho nhiều instance/crash retry.

Node 20+; tại `services/application-api`, Firebase Admin SDK `13.6.0` hiện đã cài và có trong lockfile. `npm test` hiện 10/10 PASS. Cần chạy tiếp credentialed Admin SDK Emulator/hosted smoke test trước rollout; cài đặt thành công không đồng nghĩa production đã nghiệm thu.

Biến môi trường của service:

```text
GCLOUD_PROJECT=mytiktokclone-f9789
FIREBASE_DATABASE_URL=https://mytiktokclone-f9789-default-rtdb.firebaseio.com
HOST=0.0.0.0
PORT=<port của môi trường triển khai>
ALLOWED_ORIGINS=https://<web-app>,https://<admin-app>
```

Production dùng workload/service identity ở môi trường đã duyệt. Không nhúng service account JSON vào Flutter/Admin, không dùng ADC cá nhân trên máy người dùng. Backend cần môi trường chạy chung có chi phí/quyền được duyệt; chưa chọn hoặc triển khai hạ tầng đó. Hosting tĩnh Firebase không tự chạy Express/poller.

Flutter truyền `--dart-define=VIFARM_API_URL=https://<api-host>` khi build/run main.dart. URL thiếu/HTTP production không hợp lệ thì thao tác đặc quyền báo lỗi rõ, không rơi sang client ghi đơn hoặc tự cấp ACL. Feed và các thao tác được Rules cho phép vẫn dùng Firebase trực tiếp.

## 5. Chạy và kiểm thử từ clone/ZIP mới

Không cần source dự án cũ, `localhost:8443` hoặc launcher cũ. Cần Flutter tương thích Dart 3.12, Node và Java 21+; Android cần SDK/Gradle/NDK theo project. `android/local.properties` là file sinh theo máy và không được đưa vào gói thay đổi.

```powershell
# Root: cài dependency QA/API bằng npm trong services/application-api.
cd services/application-api
npm install
npm test
cd ../..
firebase emulators:exec --project demo-vifarm-recovery --only auth,firestore,database "node services/application-api/test/emulator.cjs"

cd apps/mobile-flutter
flutter pub get
flutter analyze
flutter test
flutter run -t lib/main.dart --dart-define=VIFARM_API_URL=https://<api-host>
flutter build web -t lib/main.dart --dart-define=VIFARM_API_URL=https://<api-host>
flutter build apk --debug -t lib/main.dart --dart-define=VIFARM_API_URL=https://<api-host>
```

Emulator dùng project `demo-vifarm-recovery`: Firestore 8187, Auth 9097, RTDB 9007, Storage 9197; hub/logging 4417/4517. Chọn port riêng để không chiếm emulator khác đang chạy. Khi chạy UI Emulator từ main.dart thêm `--dart-define=USE_FIREBASE_EMULATORS=true --dart-define=EMULATOR_HOST=127.0.0.1`; Android Emulator dùng `10.0.2.2`. API local dùng URL loopback và phải trỏ cả ba biến emulator về đúng host/port, `GCLOUD_PROJECT=demo-vifarm-recovery`, database URL đúng namespace. Không trộn project production với emulator hosts.

Web Admin: copy `.env.example` thành `.env.local`, điền cấu hình **Firebase Web public config** đúng project; `npm ci`, `npm run lint`, `npm run build`. Chỉ tài khoản Firebase có users.role admin/moderator và trạng thái còn hiệu lực được vào luồng Firebase Admin. Tài khoản mới không tự được tạo quyền. Trong sandbox phiên này Vite cần `npm run build -- --configLoader runner`; config dùng import.meta.url nên chạy được cả loader này. Bản local_demo cũ là luồng nghiên cứu riêng, không chứng minh quyền Firebase production.

`scripts/run_recovery_checks.ps1` chạy các gate tuần tự và dừng khi có lỗi, không deploy. Các SDK/cache sao chép vào `.tooling/` chỉ phục vụ sandbox kiểm thử; không phân phối hay yêu cầu trong source triển khai.

## 6. Kiểm thử thực tế và bằng chứng

Log của đợt này ở `docs/recovery-evidence/`. Không dùng báo cáo PASS cũ của baseline làm nghiệm thu mới.

| Kiểm tra | Đã chạy / bằng chứng |
|---|---|
| Domain/backend + migration planner | `backend-unit.log`: 5 test qua; thực thi code domain, không phải Firebase production |
| Firestore + RTDB + Auth Emulator | `emulator-results.json`, `emulator-run.log`: kiểm tra quyền và nghiệp vụ bằng database emulator thật; fixtures chỉ thuộc demo project |
| Adapter backend trong Emulator | Dùng Firebase compat SDK có quyền test bypass để thực thi transaction của cùng service; Auth lookup gọi Auth Emulator thật. **Chưa kiểm thử adapter firebase-admin hoặc middleware verifyIdToken production** |
| Flutter kiểm tra phục hồi | `flutter-recovery-tests.log`: 32 test qua; thêm `flutter-feed-regression.log`: 15 test qua. Đây là unit/widget, không phải UI production |
| Toàn bộ Flutter suite | `flutter-test.log`: 278 qua, 6 bỏ qua, 6 suite không biên dịch do API tích hợp cũ. Không bỏ qua/xóa những suite thất bại để ghi PASS |
| Analyze lib | `flutter-analyze-lib.log`: 0 error, 0 warning; 153 lint info ở lần cuối, dùng `--no-fatal-infos`. Analyze toàn project vẫn còn lỗi API cũ trong test, xem `flutter-analyze.log` |
| Flutter Web | `flutter-build-web.log`: đã build main.dart; phải build lại sau thay đổi cuối trước release |
| Android | `flutter-build-android.log` và `android-gradle-offline.log`; đã qua compile Flutter bằng SDK/cache trong workspace, nhưng build dừng ở firebase_core javac do AccessDeniedException trên transformed fragment JAR. Chưa có APK nghiệm thu, chưa coi là PASS |
| Admin | `admin-build.log`, `admin-typecheck.log`: build/lint đã thực thi; chưa đăng nhập UI với tài khoản quản trị thật |
| UI Chrome/Android hai tài khoản | CHƯA THỰC HIỆN trong đợt này |
| Đọc Rules/indexes/schema live | CHƯA THỰC HIỆN; CLI config cá nhân bị chặn đọc trong sandbox |

Nhóm Emulator gồm checkout đồng thời và retry, payload conflict, không âm stock/giữ nguyên cart khi lỗi, cancel/restore đúng một lần, chuỗi pickup/confirm/deliver/buyer complete, quote version/price/shipping/accept retry, legacy membership deny, staff/outsider/banned, shipping owner/negative fee, follow/outbox, like/proof/counter forgery, comment/reply/soft delete, direct message + atomic previews + ACK, revoke lease và group member removal. Negative tests in ra permission-denied là kết quả mong đợi, không được suy cả lượt chạy thành PASS nếu script exit khác 0.

## 7. Migration, backup và rollback

`migration.cjs` mặc định chỉ đọc JSON export **được giới hạn phạm vi**, tạo plan file mới bằng cờ không ghi đè. Không tự export toàn database. Ví dụ:

```powershell
node services/application-api/migration.cjs <private-scoped-export.json> <private-reviewed-plan.json>
```

Input: `{ "collections": { "stores": { "docId": {} }, "products": {}, "profiles": {}, "videos": {} }, "rtdb": { "Chats": {}, "ChatMembers": {}, "ChatList": {} } }`.

Planner sinh searchPrefixes từ text có sẵn; map product.storeId chỉ khi seller có đúng một store. Trường giá, stock, step, minimum thiếu được đưa vào blocked. Không tự chế fee, location, address, quantity, message, notification. Chat attestation đối chiếu transcript đủ phạm vi, membership và hai preview; chỉ xuất đề nghị để người vận hành đối chiếu, không tự bật verified/epoch/ready. Tên room không phải bằng chứng thành viên.

Plan giữ preimage hash chống ghi đè thay đổi đồng thời; emulator apply hỗ trợ hai field searchPrefixes/storeId, không xóa tài liệu. Apply production bị khóa trong package hiện tại. Cần hoàn thiện runner áp dụng/rollback sau khi có dry-run production và duyệt plan cụ thể. Không dùng script này để đặt marker tồn kho cho đơn legacy; chỉ receipt giao dịch có thật mới chứng minh được giữ tồn.

Trước bất kỳ rollout nào: export Rules/indexes live bằng quyền đọc, sao lưu có giới hạn các tài liệu bị tác động và trạng thái preimage vào nơi riêng có kiểm soát truy cập. Snapshot source không thay thế backup database. Không đưa scoped export, địa chỉ, điện thoại hay nội dung chat vào evidence công khai.

Rollback phải dùng bản Rules/indexes/backend đang chạy **đã đọc lại tại thời điểm rollout**, không mặc định bản Console gửi là live. Rollback source về snapshot; phục hồi field migration chỉ khi hash hiện tại còn khớp postimage đã áp dụng. Không hạ epoch/khôi phục lease cũ để mở lại tài khoản bị thu hồi; không hoàn tồn thêm lần nữa cho action đã có receipt. Giữ nguyên đơn, message, notification đã được ghi hợp lệ.

## 8. Hiệu năng

| Chỉ số | Trước | Sau |
|---|---|---|
| Tương tác UI P50/P95 | Chưa đo cùng workload | Chưa đo |
| Nội dung đầu tiên P50/P95 | Chưa đo cùng workload | Chưa đo |
| Backend ACK P50/P95 | Chưa đo với backend production | Chưa đo |
| Video cache-hit first frame P50/P95 | Chưa đo | Chưa đo |

Không tái sử dụng CSV benchmark cũ làm kết quả sau sửa và không tạo số liệu giả. Đã thay đổi cơ chế: feed không đợi tác vụ tùy chọn, trang 12, warm cache tối đa 2, cache Firestore giới hạn, search/marketplace debounce, chat truy vấn 40. Chưa chứng minh đạt P95 <=2s/first-frame <=0.5s trên thiết bị và mạng mục tiêu.

## 9. Các chặn nghiệm thu còn lại

1. Hoàn tất toàn bộ suite Flutter còn lỗi API không khớp trong phần tích hợp feed/upload; chạy lại analyzer, toàn bộ tests/build trên source cuối. Không sửa hoặc giả mô hình nghiên cứu để vượt kiểm thử.
2. Cài và khóa Firebase Admin SDK, kiểm thử HTTP ID token/revoked token/CORS thực với API và Flutter. Hiện bằng chứng Emulator chưa bao gồm adapter production.
3. Lấy inventory tối thiểu và Rules/indexes live bằng quyền đọc hợp lệ. Chưa có thông tin dữ liệu cũ để quyết định migration membership, username registry hoặc reservation ledger.
4. Hoàn thiện/apply dry-run migration production có precondition/backup/rollback; đối soát riêng đơn cũ và chat v1. Dịch vụ hiện chủ động chặn các trường hợp thiếu bằng chứng.
5. Marketplace, nearby, tab Lâm Đồng/follow và lịch sử chat/thông báo cần hoàn thiện phân trang/cursor đến hết dữ liệu; giới hạn trang hiện tại không được coi là tìm kiếm đầy đủ. Nearby chưa có geo-query/index trên dữ liệu thật.
6. Xác minh luồng đăng ký/duyệt gian hàng với tài liệu riêng tư. Baseline chủ động chặn submit khi chưa có kho giấy tờ an toàn; đợt này không đổi bằng URL public hoặc bỏ kiểm duyệt.
7. UI thật Chrome/Android với hai tài khoản được phép, một staff, banned/outsider; đăng nhập Web Admin thực, nhật ký, thời tiết, share, report, upload/appeal, mọi tab seller và phiên đăng xuất. Chưa có bằng chứng nghiệm thu end-to-end.
8. Đo performance cùng thiết bị/mạng/data/workload và chốt môi trường chạy backend/chi phí. Chưa deploy service hoặc thay IAM.

Gói `VIFARM_NHOM32_REVIEW_ONLY.zip` là gói đối chiếu source/candidate/evidence để tiếp tục sửa và review, **không phải gói đề nghị publish**. Chỉ lập yêu cầu duyệt production một lần sau khi các gate trên được giải quyết, có diff Rules/indexes/data/backend/runtime cụ thể và bằng chứng từ source cuối.

## 10. Source locations

| ID | File:line |
|---|---|
| DB01 | `apps/mobile-flutter/lib/features/chat/repositories/chat_repository.dart:32` |
| DB01 API | `services/application-api/service.cjs:10` |
| DB02 | `services/application-api/service.cjs:156` |
| DB03 | `services/application-api/service.cjs:43` |
| DB03 status | `services/application-api/service.cjs:128` |
| DB04 | `apps/mobile-flutter/lib/features/video_feed/repositories/video_repository.dart:599` |
| DB05 | `apps/mobile-flutter/lib/features/comments/repositories/comment_repository.dart:37` |
| DB06 | `apps/mobile-flutter/lib/features/near_me/services/nearby_distance.dart:11` |
| DB07 | `firebase/firestore.rules:303` |
| DB08 | `apps/mobile-flutter/lib/features/video_feed/repositories/video_repository.dart:54` |
| DB09 | `apps/mobile-flutter/lib/shared/widgets/seller_bottom_nav_shell.dart:25` |
