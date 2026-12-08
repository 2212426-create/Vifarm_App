# VF-23 / VF-26 / VF-27 — mở lại và tích hợp thực tế

> Follow-only update: Published Rules have now been supplied. The historical missing-Rules blocker below is resolved; see [FOLLOW_SYSTEM_HOTFIX_REPORT.md](FOLLOW_SYSTEM_HOTFIX_REPORT.md) for the complete tested candidate, pending deployment and APK reinstall incident.

**USER ACCEPTANCE STATUS: PENDING. Kết luận PASS trước đó bị hủy.** Không có nghiệm thu Follow/Delivery toàn trình trong báo cáo này. Phạm vi chỉ Social Graph và Delivery, không kiểm toán lại toàn hệ thống. Không sửa Word, deploy Rules/Indexes, nâng dịch vụ hoặc ghi giao dịch production.

## 1. Phiên bản và nguyên nhân

HEAD `1b6c583efc876bca4da4321e6089a10ff900ff4c`, working tree có nhiều thay đổi trước phiên này; không reset hoặc ghi đè. APK trước sửa ở `build/app/outputs/flutter-apk/app-debug.apk`, debug, `applicationId=com.example.toptop_flutter`, version 1.0.0+1, build 05/12/2026 13:21:43. **Hash local và APK đang cài cùng là `5EDA68A04E0F04DEC2A083CFAD91162E779C3B6AC50CA8F83D738202B8265730`**, lastUpdateTime 13:22:17. Vì vậy không quy lỗi cho APK cũ. Các thay đổi A/B chưa commit độc lập; đã đọc working-tree diff và giữ hash đầu phiên trong [evidence](evidence/reopen-delivery/before-source-hashes.json).

| Mục | Nguyên nhân có bằng chứng | Sửa / giới hạn |
|---|---|---|
| VF-23 | Android tái hiện lỗi. Server từ chối **list quan hệ Following/Followers**, trước bước hydrate hồ sơ. Auth đã có UID; query có limit 50 vẫn bị từ chối. Chưa có Published Rules nên chưa xác định được điều kiện cụ thể đang sai | Stream theo auth session, retry thật, phân biệt permission/connection/empty/deleted profile, tải thêm từng 50; diagnostic rõ path/operation/code. Production vẫn BLOCKED |
| VF-23 counter | `_setFollow` gọi `syncFollowCounts` sau transaction; hàm này đọc quan hệ rồi ghi tuần tự cả profiles/users của hai người và nuốt exception. Đây không phải atomic counter update như PASS cũ mô tả | Bỏ ghi counter chéo; quan hệ deterministic là authoritative, UI counter đọc quan hệ. Stored legacy counters cần trusted aggregator, chưa hoàn thiện |
| VF-26 visibility | Trước sửa chỉ có model/repository và picker trong một CheckoutScreen. Không có route/UI quản lý địa chỉ hoặc mục hồ sơ/seller shipping. Picker bị ẩn khi địa chỉ empty/loading/error; phương thức/phí lấy default cố định | Thêm route, màn hình thực, điểm truy cập hồ sơ/seller; lỗi địa chỉ luôn hiện. Phí/phạm vi chỉ từ cấu hình từng store, không dùng default fees để xác nhận đơn |
| VF-26 permission | APK mới mở được sổ địa chỉ nhưng Firestore từ chối `users/{UID}/addresses` | UI error + retry và form vẫn truy cập được. CRUD production BLOCKED; không thử ghi địa chỉ cá nhân/test khi chưa có scope |
| VF-27 integrity | Trước sửa buyer/seller có thể complete từ shipping; cancel sau dispatch có thể hoàn kho ngay; pickup bị ép qua shipping. Lịch sử tạo đơn tự ghi đã confirmed | Receipt chỉ buyer sau delivered; pickup preparing → ready_for_pickup → delivered → buyer completed; failed/redelivery/return tách riêng, không auto-restock returned. Đơn mới pending_seller_confirmation. Backend chưa sẵn sàng nên toàn bộ write order/stock production bị chặn |

Các file và số dòng thực tế được lưu trong [source references](evidence/reopen-delivery/source-references.json). Các phát hiện UI không được dùng để kết luận sai schema legacy hoặc sai UID khi chưa đọc được quan hệ trên server.

## 2. Bản đồ Social Graph và quyền thực tế

| Dữ liệu / thao tác | Đường dẫn và query thực tế | Quyền / kết quả |
|---|---|---|
| Hồ sơ | `profiles/{uid}`, document ID là UID; hydrate bằng individual `get`, inject `doc.id` làm userId | Không dùng username, UID đăng nhập thay UID hồ sơ đang xem, hoặc `users` list để thay public profile |
| A theo dõi B | `profiles/A/following/B` → `{userID: B}`; `profiles/B/followers/A` → `{userID: A}` | Hai mirror trong cùng transaction; idempotent ID, actor guard, busy lock; lỗi commit không báo thành công |
| Following list của A | `profiles/A/following`, listener list, limit 50, không where, document-ID ordering mặc định; giới hạn tăng 50 khi Tải thêm | **permission-denied** trên Android mới |
| Followers list của A | `profiles/A/followers`, cùng kiểu query | **permission-denied** trên Android mới |
| Count | Stream cùng subcollection; loại sentinel `dump` | Không ghi tùy ý hồ sơ người khác. Count không đọc được hiển thị chưa xác định, không giả 0 |
| Follow Feed | Stream `profiles/A/following` → IDs → `videos` public=true, approved, active, author in chunks, limit 50, index fallback giữ predicates | Quan hệ bị từ chối làm Feed error; không thay bằng empty hoặc feed giả |
| Trạng thái vòng Follow | Document listener `profiles/A/following/B` (get), theo UID hiện tại và tác giả | Native Android log cũng ghi permission-denied cho một document quan hệ; chưa thể nghiệm thu vòng xanh production |
| Địa chỉ | `users/A/addresses/{addressId}`; list listener không where/order explicit; private actor check | **permission-denied** cho list trên Android |

Runtime: Firebase `mytiktokclone-f9789`, Firestore `(default)`, signedIn=true; RTDB URL và Cloudinary cloud giữ nguyên. Vai trò backend/Admin và quyền tài khoản test **chưa xác minh**, không coi tài khoản hiện tại là test được phép ghi. UID trong ảnh/log bàn giao được che; `{UID}` là UID của tài khoản đang đăng nhập trong Firebase Authentication, không phải username. [Diagnostic đã lọc](evidence/reopen-delivery/android-diagnostics.log).

**Phân biệt Rules:** root `firestore.rules` local cho read Following/Followers rộng hơn kết quả Android đang thấy; root cũng chưa có policy addresses tương ứng. Alternate `firebase/firestore.rules` là nguồn khác, không đồng nhất. Fixture `test/firestore/feed_contract.rules` và `social_delivery_contract.rules` chỉ chạy local. Không nguồn nào chứng minh nội dung Published. Không deploy nguyên bộ local Rules.

Admin cần cung cấp **Firebase Console → mytiktokclone-f9789 → Firestore Database → (default) → Rules → Published**, kèm version/timestamp. Đối chiếu auth UID, `allow get` và `allow list` riêng, match lồng subcollection, required query limit, owner/role/blocked-account conditions và mirror writes. Đường dẫn bị từ chối là `profiles/{UID}/following`, `profiles/{UID}/followers`, `users/{UID}/addresses`; operation **list**, code **permission-denied**, không phải failed-precondition/mạng. Không ghi token hoặc giấy tờ vào log.

Đã chuẩn bị [fragment/contract tối thiểu](../../test/firestore/social_delivery_contract.rules): owner-only đọc quan hệ, create/delete mirror ràng buộc getAfter/existsAfter, private addresses owner-only, parent update chỉ address pointer/version, seller-only shipping configuration, không cấp order write. **22 Emulator PASS**, gồm từ chối impersonation, đọc/sửa địa chỉ người khác, nâng role, sửa shipping của người khác và forged order. Fragment không thay thế production diff: cần Published backup → merge review → Emulator allow/deny → Admin approval → deploy/rollback do Admin thực hiện. Không mở read tất cả quan hệ, không cấp quyền sửa counters cross-user. Trusted aggregate cho stored counters vẫn thiếu.

## 3. Điểm truy cập Delivery và dữ liệu

| Yêu cầu | Screen / route | Provider → repository → dữ liệu | Kết quả runtime |
|---|---|---|---|
| Địa chỉ nhận hàng | `AddressesScreen` `/addresses` | current user → userAddressesStreamProvider → DeliveryRepository → users/{uid}/addresses | Mở từ mục hồ sơ thật; list bị Rules chặn, error/retry hiện rõ |
| Thêm / sửa | `AddressFormScreen` `/addresses/new`; `AddressEditScreen` `/addresses/:addressId/edit` | Repository kiểm actor/field; transaction địa chỉ + parent defaultDeliveryAddressId/addressBookUpdatedAt | Form mới mở được; không ghi production. Edit route khôi phục từ stream, không phụ thuộc `extra` sau restart |
| Chọn khi checkout | `/checkout` → `/addresses?select=true` → trở về Checkout với address ID | Chọn lại từ stream owner, không dựa snapshot hết hạn trong widget | Picker/form đã nối route; lưu/chọn địa chỉ thật BLOCKED bởi permission |
| Cấu hình người bán | `ShippingSettingsScreen` `/seller/shipping`, từ Seller Overview | userStoreStreamProvider → shippingConfigurationProvider → DeliveryRepository → stores/{storeId}.shippingConfiguration | Form mở được, store hiện chưa có cấu hình; chưa lưu |
| Phí/phương thức | Checkout hiện có `/checkout`, đi từ Cart | sellerShippingProvider → store ownerId + status approved → config của từng store | Sản phẩm thật có trong Checkout; seller của sản phẩm chưa cấu hình nên không hiển thị phí giả |
| Đơn mua / theo dõi | `OrdersScreen` `/orders`; chi tiết `/orders/:orderId` | userOrdersStreamProvider → OrderRepository → orders (lọc buyer ở UI; server Rules vẫn bắt buộc) | Danh sách thật empty. Không tạo đơn để dựng timeline |
| Người bán quản lý | `/seller/orders` → cùng `/orders/:orderId` | Cùng order-detail repository/state machine, không tạo màn hình quản lý trùng | Danh sách thật empty; chưa có test order để nghiệm thu transition |

Sổ địa chỉ có thêm/sửa/xóa/default/select, validation trước write, default-pointer và các địa chỉ liên quan trong một transaction; commit lỗi giữ default cũ. Form dùng các field luôn mounted khi cuộn để không bỏ qua validation. Tỉnh/thành và phường/xã nhập theo địa danh hiện hành; quận/huyện legacy tùy chọn, không dùng danh mục hành chính cũ như dữ liệu chuẩn mới. Đây không phải dịch vụ chuẩn hóa địa chỉ/bản đồ đã tích hợp.

Seller chỉ bật phương thức thực sự hỗ trợ, tự nhập phí VND nguyên, tỉnh/thành phục vụ (`*` nếu thực sự toàn quốc), địa chỉ pickup, điều kiện và thời gian chuẩn bị. Không preset hãng, tracking, GPS, phí hoặc SLA để giả lập vận chuyển. Cấu hình không tồn tại/không phục vụ địa chỉ/lỗi quyền đều có trạng thái rõ; không tự nhận mọi store hỗ trợ bốn phương thức.

Snapshot mới gồm address, shipping method/fee, total, điều kiện + revision config, ghi chú; quote giữ điều kiện đã chấp nhận. Transaction test local đọc config store trong cùng callback và giữ snapshot; đổi address book/config sau đó không sửa đơn cũ. Không có discount mới. **Backend xác minh giao dịch chưa có:** production provider mặc định chặn cart/quote create và order mutations; checkout giải thích blocker và giữ cart. Nhánh `localTransactionTesting` chỉ được bật trong test fixtures và bị chặn ở release, không phải mock backend/production authorization.

Các transition mới chưa rollout production: ready_for_pickup, delivery_failed, return_requested, returned cần backend/Rules thống nhất trước khi mở write. Hủy chỉ trước dispatch; hàng đã giao/đang giao đi qua quy trình hoàn, không tự cộng tồn kho. Hàng returned chưa tự restock, phải đối soát server. Không sửa tình trạng đơn production để tạo minh chứng.

### Hướng dẫn sử dụng hiện tại

1. **Người mua thêm địa chỉ:** Trang chủ → Cá nhân → Địa chỉ nhận hàng → Thêm địa chỉ. Điền tên, điện thoại, tỉnh/thành, phường/xã và chi tiết → Lưu. Hiện server chưa cấp quyền list; write chưa nghiệm thu, không thông báo đã lưu nếu lỗi.
2. **Người mua chọn giao hàng:** Chợ → sản phẩm giá niêm yết → thêm giỏ → chọn sản phẩm → Mua hàng → Xác nhận đặt hàng → Thêm/thay đổi địa chỉ. Mỗi cửa hàng chỉ hiện phương thức được cấu hình và phục vụ tỉnh/thành đã chọn. Cửa hàng chưa cấu hình sẽ hiện thông báo, tổng phí/total chưa xác định. Đặt hàng còn BLOCKED bởi backend.
3. **Theo dõi:** Cá nhân → Đơn mua của tôi / Theo dõi đơn hàng → Chi tiết/Theo dõi. Timeline chỉ hiện sự kiện đã lưu. Hiện không có đơn test được phép để nghiệm thu timeline Android.
4. **Người bán cấu hình:** Cá nhân → Vào gian hàng/Seller Mode → Tổng quan → Cài đặt vận chuyển. Nhập cấu hình thực → Lưu. Quyền ghi và đồng bộ sang checkout cần test account/scope trước khi nghiệm thu.
5. **Người bán cập nhật giao hàng:** Seller Mode → Đơn hàng → Chi tiết. Các thao tác hợp lệ được xác định bởi state machine, nhưng write đang khóa khi thiếu trusted transaction service; không coi các nút disabled là giao dịch đã hoạt động.

## 4. Kiểm thử và bằng chứng

| Kiểm tra | Kết quả | Bằng chứng |
|---|---|---|
| Flutter full test | **228 PASS, 6 SKIP**; baseline 213/6 bảo toàn, thêm 15 test có mục tiêu | [log](evidence/reopen-delivery/flutter-test.log), `test/social_delivery_integration_test.dart` |
| Analyze | **0 error, 0 warning, 94 info**; exit 1 do info, không báo clean exit | [log](evidence/reopen-delivery/flutter-analyze.log) |
| Debug APK | PASS build/cài; APK/installed hash và version trong manifest bên dưới | [build](evidence/reopen-delivery/flutter-build.log), [install](evidence/reopen-delivery/android-install.log), [manifest](evidence/reopen-delivery/apk-manifest.json) |
| Feed contract | **21 PASS**, fixture local | [log](evidence/reopen-delivery/feed-emulator.log) |
| Social/Delivery contract | **22 PASS**, fixture local, không phải Published Rules | [log](evidence/reopen-delivery/social-delivery-emulator.log) |
| Test mới | Actor/atomic default rollback, missing address, fee/region validation, snapshot, Follow mirrors/rollback/missing profile, pickup/receipt/cancel policy, actual address route/form, permission retry, production transaction gate | Local I/O doubles; không thay Android/server concurrency |
| Test hiện có được cập nhật | Transaction fixtures opt-in nhánh local, bổ sung cấu hình store và snapshot; expected initial state đổi sang pending_seller_confirmation. Checkout test kiểm gate không gọi repository/không mất cart thay vì kỳ vọng phí cố định. Không bỏ assertion inventory/quote/idempotency hoặc skip test | Các file test vẫn chạy trong full suite |
| Sáu skip | RecSys integration thiếu URL/mode; không thuộc nghiệm thu Social/Delivery và không thêm skip | Source `recsys_api_integration_test.dart` |
| Android regression | Mở profile, hai list, Feed, addresses/form, checkout có sản phẩm thật, buyer orders, seller overview/config/orders; auth/config đúng project | [read smoke](evidence/reopen-delivery/android-read-smoke.json), diagnostics, ảnh dưới |
| Ghi dữ liệu / E2E A-B-Seller | **BLOCKED**: chưa có test accounts/scope và backend; không dùng Admin SDK hoặc thao tác tài khoản cá nhân làm bằng chứng client permission | Không tạo Follow/order/address/config production nghiệm thu |

Ảnh được chụp từ APK mới, che thông tin cá nhân. **Ảnh lỗi không được ghi thành bằng chứng dữ liệu thành công.**

| Evidence | Kết quả thực tế / ảnh | Trạng thái |
|---|---|---|
| 01 Following có dữ liệu | [Ảnh](evidence/reopen-delivery/E01-following.png) ghi lỗi permission; không có dữ liệu thành công | BLOCKED |
| 02 Followers có dữ liệu | [Ảnh](evidence/reopen-delivery/E02-followers.png) ghi lỗi permission | BLOCKED |
| 03 Follow Feed phát thật | [Ảnh](evidence/reopen-delivery/E03-follow-feed.png) là error state | BLOCKED |
| 04 Hồ sơ có mục mới | [Ảnh](evidence/reopen-delivery/E04-profile-entry.png) | PASS — visibility |
| 05 Sổ địa chỉ | [Ảnh](evidence/reopen-delivery/E05-addresses.png), đã mở từ mục hồ sơ nhưng query denied | PARTIAL |
| 06 Form thêm địa chỉ | [Ảnh](evidence/reopen-delivery/E06-address-form.png), chưa lưu production | PARTIAL |
| 07 Checkout có địa chỉ | [Ảnh](evidence/reopen-delivery/E07-checkout.png), có sản phẩm thật và phần địa chỉ; query địa chỉ denied | BLOCKED |
| 08 Chọn phương thức | Seller của sản phẩm chưa cấu hình; không dựng lựa chọn mặc định | BLOCKED |
| 09 Phí và total | Checkout giữ chưa xác định, không giả phí; calculation mới có local test | PARTIAL |
| 10 Đơn mua | [Ảnh](evidence/reopen-delivery/E10-buyer-orders.png), empty thật | PARTIAL |
| 11 Chi tiết/timeline | Chưa có test order được phép | BLOCKED |
| 12 Cài đặt seller | [Ảnh](evidence/reopen-delivery/E12-seller-shipping.png), từ [Tổng quan](evidence/reopen-delivery/seller-overview.png); chưa lưu cấu hình | PARTIAL |
| 13 Seller quản lý giao | [Ảnh](evidence/reopen-delivery/E13-seller-orders.png), empty thật | PARTIAL |
| 14 Đồng bộ buyer/seller | Chưa có hai phiên/tài khoản và giao dịch test | BLOCKED |

Playback/audio/profile-video, Play overlay, vòng Follow, chat, upload và Android gesture không được tự nâng thành Android PASS từ unit tests. Full Flutter suite bảo vệ regression source; phần runtime đã thực hiện được ghi riêng trong smoke records. CloudinaryMediaService không đổi (hash trong manifest), không upload công khai địa chỉ hoặc tài liệu.

Kiểm tra bổ sung trên đúng APK cuối: [Dành cho bạn](evidence/reopen-delivery/reg-for-you.png) và [khung hình sau đó](evidence/reopen-delivery/reg-for-you-later.png) cho thấy video thật chuyển động, không Play overlay giữa màn hình; [Lâm Đồng](evidence/reopen-delivery/reg-lam-dong.png) hiển thị nội dung địa phương; [Back Gesture](evidence/reopen-delivery/reg-back-gesture.png) từ Addresses quay về Profile. Đây là PASS cho các bước hẹp đó; chưa nghiệm thu âm thanh nghe thực tế, profile playback, offline/restart toàn trình hoặc mọi gesture. Ảnh chỉ chỉnh che thông tin cá nhân, hash gốc và hash đã che nằm trong [redaction manifest](evidence/reopen-delivery/screenshot-redactions.json).

**APK cuối:** [app-debug.apk](../../build/app/outputs/flutter-apk/app-debug.apk), SHA256 `78E1B3FEAE487F52897B6F19AF41E3FCF1809746320B5F447DDE3C9940E9B737`. Hash đọc trực tiếp từ APK trên thiết bị trùng hash bản build; lastUpdateTime `2026-12-05 14:29:24`. Ảnh E01–E13 đã được chụp lại sau lần cài này; các ảnh `*-before` chỉ là chẩn đoán phiên bản/lỗi trước sửa.

## 5. Kết luận và bước Admin

| Kết luận | Trạng thái |
|---|---|
| FOLLOW STATUS | BLOCKED |
| FOLLOWERS LIST STATUS | BLOCKED |
| FOLLOWING LIST STATUS | BLOCKED |
| FOLLOW FEED STATUS | BLOCKED |
| DELIVERY FEATURE VISIBILITY | PASS — điểm truy cập/màn hình thật đã mở |
| DELIVERY ADDRESS STATUS | BLOCKED — server permission/ghi chưa nghiệm thu |
| SHIPPING CONFIGURATION STATUS | PARTIAL |
| SHIPPING FEE STATUS | PARTIAL |
| DELIVERY CHECKOUT STATUS | BLOCKED |
| ORDER TRACKING STATUS | PARTIAL |
| SELLER DELIVERY STATUS | BLOCKED |
| FIREBASE SECURITY STATUS | BLOCKED — Published chưa cung cấp |
| ANDROID RUNTIME STATUS | PARTIAL |
| USER ACCEPTANCE STATUS | PENDING |

Cần Admin cung cấp Published Rules/version, tài khoản A/B–Seller và phạm vi dữ liệu test được phép. Sau merge/review/approval Rules: kiểm thử Follow/Unfollow và list/feed/counter hai tài khoản, địa chỉ CRUD/private denial, seller config → checkout phí, trusted order/stock backend, timeline/receipt/return/stock reconciliation. Không deploy hoặc mở gate giao dịch chỉ vì 228 unit/widget tests và 43 fixture contract đã qua. Không kết luận giao hàng hoàn thành trước khi người dùng truy cập và sử dụng được toàn trình.
