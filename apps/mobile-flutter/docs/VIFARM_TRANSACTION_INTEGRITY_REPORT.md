# ViFarm — Transaction integrity, TASK-15–TASK-20

Đợt kiểm tra: 05/12/2026. Phụ lục của [Marketplace stabilization](VIFARM_MARKETPLACE_STABILIZATION_REPORT.md). Không thay kết quả lịch sử bằng kết quả của đợt này. Giữ Spark, CloudinaryMediaService và các thay đổi VF-01–VF-14; không sửa Word, không commit/push/merge, không sửa dữ liệu production hoặc deploy Rules/Indexes.

## 1. Cơ chế thực tế (TASK-15)

Đã kiểm tra Git status/diff và source mới nhất; HEAD `1b6c583efc876bca4da4321e6089a10ff900ff4c`. Working tree chứa nhiều thay đổi có sẵn từ các đợt trước; APK không chỉ được định danh bởi HEAD. [Manifest bản mới](transaction-integrity-evidence/BUILD_MANIFEST.json) ghi hash, thời gian và kết quả kiểm tra. Các file/dòng được ghi trong [CODE_REFERENCES.md](transaction-integrity-evidence/CODE_REFERENCES.md).

| Thành phần | Thực tế trong source |
|---|---|
| Cart | Flutter `FirestoreCartRepository`, document `carts/{buyerUid}` chứa items array; cache SharedPreferences không có quyền quyết định giao dịch. Transaction edit đọc giỏ mới nhất và products trước ghi. |
| Product/variant | `products/{productId}`, variants nhúng trong array, `sellerId` là UID và `storeId` là document gian hàng. Model legacy có default/coercion để hiển thị; không phải chứng cứ dữ liệu hợp lệ về bảo mật. |
| Store | `stores/{storeId}`, ownerId UID, status approved và operatingStatus active mới canSell. Query ownerId limit 2, từ chối khi không xác định được duy nhất gian hàng. |
| Tạo đơn | **Client Flutter** `OrderRepository.createOrdersFromCart`; Firestore server thực hiện commit/kiểm tra conflict + Rules. Không có server endpoint xác minh thương mại độc lập. |
| Giá | Flutter đọc product bằng transaction và đối chiếu giá/đơn vị cart, không âm thầm mua theo giá mới. Quote lấy giá từ offer hiện tại. Rules đang deploy chưa xác minh nên chưa thể gọi đây là bảo vệ giá phía server. |
| Tồn kho | Client transaction đọc product, kiểm min/step/variant/stock và tính stockAfterPurchase; trừ kho cùng commit tạo order. Variant stock được cập nhật theo ID, không truncate đơn vị thập phân. |
| Multi-seller | Một transaction chung tạo một order mỗi seller. Tất cả thành công hoặc toàn bộ không commit; không xử lý thành công một phần. Giữ COD/phí giao hàng 30.000đ mỗi seller hiện có. |
| Document trong checkout | Đọc receipt `carts/{buyer}/checkouts/{checkoutId}`, các orders định danh ổn định, cart, store từng seller và products duy nhất. Ghi products, orders snapshots, cart còn lại và receipt trong cùng transaction; mọi transaction read trước write. Query tìm store không phải transaction query; document owner/status/storeId được kiểm tra lại khi đọc trong transaction. |
| Chống trùng | Stable checkout ID ở CheckoutScreen + order ID theo seller + receipt ghi chính xác tập order IDs. Retry cùng nội dung trả đơn cũ; đổi seller set, số lượng/giá hoặc giao hàng bị từ chối. Khóa UI chống nhấn liên tục; đây không phải chống gian lận thay thế Rules/backend. |
| Quote | `quote_requests/{id}`; tạo request/gửi offer ở client. Accept đọc quote, order deterministic `quote_<id>`, store, product; ghi accepted/version/orderId, order snapshot và kho cùng commit. |
| Hủy | Kiểm vai trò và lifecycle hiện có; hủy khi chưa terminal, kể cả shipping theo policy đã có. Reserved=true thì hoàn kho và đặt false cùng commit; hủy lần nữa không hoàn thêm. Đơn legacy thiếu reservation, product bị xóa/đổi chủ/variant mất phải đối soát, không tự tăng kho hoặc bỏ mất bằng chứng. |
| Pending/ACK | Transaction Future hoàn tất mới hiện thành công. Offline không được giả làm đơn thành công. Không xóa giỏ từ UI sau failure; server transaction xóa đúng lượng mua. Có thể có kết quả không rõ khi mất phản hồi sau commit; retry cùng key/read server để đối soát, không tự tạo key mới để né. |

### Rules và backend: phân biệt repo / deployed

`../../firebase.json` trỏ tới **root** `../../firestore.rules`; còn `../../firebase/firestore.rules` là file khác. Không xác nhận file nào đang deploy. Chỉ đọc hai file, không chỉnh/deploy.

- Root Rules cho product update nếu **sellerId mới** bằng UID: không khóa owner cũ, thiếu whitelist/approval protection; buyer không có quyền hợp lệ sửa riêng stock. Store cũng kiểm ownerId mới thay vì khóa owner cũ.
- Orders/quotes root Rules cho participant update rộng, không kiểm giá, item snapshot, transitions, accepted version, paired stock/order/cart. Buyer có thể tạo order tự khai báo mà thiếu kiểm tra nghiệp vụ nếu Rules này được deploy.
- Root không có rule carts hoặc receipt subcollection, nên giao dịch Flutter dự kiến bị deny nếu dùng đúng file này. `firebase/firestore.rules` có bảo vệ role/store khác nhưng không vì vậy được coi là đang deploy hoặc đảm bảo atomic commerce.
- Client guard không ngăn client đã sửa mã hoặc gọi REST trực tiếp. Test double không chạy Rules. Không dùng Admin SDK để chứng minh buyer được phép ghi.
- Backend hiện có: `services/recsys/src/api/app.py`, `auth.py`, `firebase_bridge.py`: FastAPI RecSys/weather, có Firebase ID-token verifier, hỗ trợ auth mode off cho test/gợi ý. Bridge đọc Firestore REST; chưa có marketplace transaction endpoint, privileged Firestore transaction client hoặc private asset service. `services/video-fingerprint` là xử lý video, không phải commerce API.
- Môi trường kiểm tra không có Firebase/gcloud CLI trên PATH, không có env credential Firestore/Cloudinary được cấu hình. Chỉ kiểm tra sự hiện diện, không đọc/in key. Không khẳng định credentials không tồn tại ở mọi nơi hoặc quyền dịch vụ không thể được cấp sau này.

## 2. Lựa chọn và blocker (TASK-16–17)

**Chọn hướng B cho boundary bảo mật production:** backend đáng tin cậy. Hướng A không được coi là đã giải quyết: schema giỏ/variants dạng array, multi-seller và quote có vòng đời dài cần chứng minh chặt bằng getAfter, immutable fields, paired writes và giới hạn access calls. Hiện chưa có Rules như vậy và chưa có Emulator Rules suite. Không cấp buyer quyền update stock tùy ý để chạy client transaction.

Chưa triển khai/route sang backend mới vì chưa có danh tính server có quyền, môi trường chạy bền vững được phép, quyền deploy, thông tin quota/chi phí. Tái sử dụng host/auth logic RecSys chỉ là lựa chọn sau khi kiểm tra vận hành; không dùng auth-off, guest fallback hoặc notebook/tunnel thử nghiệm như trust boundary thương mại. Không mặc định Cloud Functions chạy được Spark; không tự nâng plan.

### Lỗi đã sửa trong phạm vi khả thi

| Mã | Nguyên nhân | File/triển khai | Kiểm chứng |
|---|---|---|---|
| TX-I01 | Stable ID theo seller chưa ghi toàn bộ request: retry với subset/superset có thể nhận kết quả sai tập đơn | order_repository: receipt owner-scoped dưới cart, ghi atomic; đối chiếu toàn tập order IDs và giao hàng. Existing orders thiếu receipt không tự nhận là giao dịch mới; yêu cầu xem Đơn hàng/đối soát. | Test subset/superset, receipt rollback, retry sau store suspension |
| TX-I02 | Order product chỉ đối chiếu seller mà chưa kiểm storeId | Checkout/quote kiểm product.storeId nếu có phải khớp store đã xác minh; legacy thiếu storeId chỉ chấp nhận khi duy nhất store của seller | Test unrelated store |
| TX-I03 | Không chặn buyer=seller | Từ chối tự mua qua cart hoặc quote | Test hai đường |
| TX-I04 | Hủy bỏ qua product bị xóa, vẫn xóa reservation evidence | Chặn hủy tự động khi product mất/đổi owner/variant không xác định; giữ nguyên order/reservation | Test từng nhánh và baseline idempotent cancellation |
| TX-I05 | Variant ID trùng/thiếu hoặc stock âm có thể cho kết quả không xác định | order_policy từ chối schema inventory hỏng và variant không khớp | Test corrupt variant và baseline decimal inventory |
| TX-I06 | Accepted quote retry trả order ID mà chưa đối chiếu buyer/seller/quoteId/orderId/version | Đối chiếu các liên kết trước trả đơn cũ; latestVersion khớp currentVersion; expiry dùng >= | Test order buyer/link/acceptedVersion khác, baseline expired/replaced |
| TX-I07 | Snapshot order chưa lưu ghi chú và điều kiện offer | Lưu `acceptedQuote` với version, tiền, phí, tổng, deadline, notes, createdAt cùng order | Test nguyên snapshot |
| TX-I08 | Gửi offer chỉ kiểm sellerId trên quote, chưa đọc lại owner/status/product | QuoteRepository kiểm chủ store, trạng thái store/product, storeId, unit, variant, quantity; request dùng metadata live. Accept yêu cầu expectedVersion đã xem. | Test outsider/suspended/hidden/wrong store, valid offer và rejected ACK, missing reviewed version |
| TX-I09 | Seller lưu form cũ ghi đè kho đã bị trừ bởi đơn mới | ProductRepository.saveProduct nhận expectedProduct; transaction so stock và map variant stocks với baseline lúc mở. EditProductScreen truyền _originalProduct. Nếu thay đổi phải reload, không phục hồi kho cũ. | Test stock và variant-stock đổi sau khi mở form |

Các kiểm tra bổ sung này giảm lỗi client hợp lệ; **không nâng kết luận bảo mật thành PASS**. Thời gian expiry hiện dựa đồng hồ client; actor/account-ban và giá/kho phải được kiểm lại trên server ở hướng B. Receipt mới cũng cần Rules/backend hỗ trợ, không tự thêm allow-write rộng.

### Đề xuất backend/Rules cho Admin duyệt (chưa triển khai)

1. Dịch vụ HTTPS riêng hoặc module tách biệt trên host đáng tin cậy hiện có; xác minh Firebase token đúng project/issuer/expiry, revocation/disabled account và quyền authoritative. Không tin buyerId/sellerId/price/status/role gửi từ client. Không dùng role trong document mà người dùng tự sửa được. Dùng server identity/ADC/secret manager, không đặt key ở mobile/Admin Web/repo.
2. API checkout nhận idempotency key, product+variant IDs, quantities và giá người mua đã xem; đọc giá/kho/store thật. Transaction viết receipt/stock/orders/cart; response chỉ sau commit. Receipt gắn UID và fingerprint toàn request; request khác cùng key trả conflict. Quote create/offer/accept và order transition/cancel cũng qua server, dùng giờ server. Không để một nửa lifecycle trên client với quyền quá rộng.
3. Rules đề xuất: client orders/quotes **deny create/update/delete**, chỉ participant read; receipts client chỉ owner get/read và deny write; cart owner-only với field/type/size validation, cart không phải nguồn giá; product ownership immutable, moderation backend/staff, inventory điều chỉnh qua backend với reason/audit. Seller metadata edit có version/stock-conflict guard, không overwrite reserved stock. Public store doc tách private verification metadata. Bảo vệ role/claims và private-doc metadata. Không ghép fragment deny vào rule allow cũ: Firestore allow được OR, phải thay các match liên quan và review quyền Admin Web.
4. Cần test Emulator **bằng client Auth**: forged price, owner reassignment, direct stock write, order snapshot/status tamper, quote substitution, receipt tamper, outsider read; negative tests song song với backend endpoint tests. Sau đó staging buyer/seller E2E mới đề nghị Admin review/deploy. Không có bản Rules đã kiểm chứng để tự deploy trong phiên này.
5. Tồn kho cần reservation/audit record bền vững và kiểm soát xóa/đổi variant khi có đơn mở; legacy phải backup, dry-run đối chiếu, kế hoạch rollback và Admin duyệt. Không tự suy đoán reservation cho đơn cũ hoặc chạy migration.

## 3. TX-01–TX-22: nghiệm thu thực (TASK-18)

Thiết bị thật có kết nối, nhưng chưa được cung cấp Account A/B test và scope dữ liệu được phép ghi. Câu hỏi đã gửi, chưa có trả lời tại thời điểm báo cáo. Không dùng tài khoản production hiện có để tạo hàng/đơn/báo giá hoặc thử phá quyền. Mọi hàng dưới đây là kết quả **runtime thực**, tách khỏi unit tests.

| Ca | Kịch bản | Kết quả thực / bằng chứng |
|---|---|---|
| TX-01 | Seller đăng sản phẩm/ảnh Cloudinary | BLOCKED — thiếu seller test được phép ghi |
| TX-02 | Buyer tìm/mở sản phẩm test | BLOCKED — chưa có sản phẩm/Account A trong fixture thực |
| TX-03 | Buyer nhắn seller | BLOCKED — thiếu cặp test |
| TX-04 | Seller nhận/trả lời | BLOCKED — thiếu cặp test |
| TX-05 | Thêm giỏ | BLOCKED — thiếu Account A/scope ghi |
| TX-06 | Sửa lượng/tổng | BLOCKED — thiếu Account A/scope ghi |
| TX-07 | Tạo COD | BLOCKED — scope test và server commerce boundary chưa sẵn sàng |
| TX-08 | Seller nhận đơn | BLOCKED — phụ thuộc TX-07 |
| TX-09 | Tồn kho sau mua | BLOCKED — chưa có commit server test |
| TX-10 | Nhấn xác nhận lặp | BLOCKED runtime — automated retry không thay ca này |
| TX-11 | Vượt tồn kho | BLOCKED runtime — automated rejection không thay ca này |
| TX-12 | Hai phiên mua đồng thời | BLOCKED — chưa có phiên test; memory double không chứng minh conflict thực |
| TX-13 | Giá đổi sau add | BLOCKED runtime — chưa phép sửa dữ liệu test |
| TX-14 | Product ẩn sau add | BLOCKED runtime — chưa phép sửa dữ liệu test |
| TX-15 | Báo giá toàn trình | BLOCKED — thiếu cặp test/backend permissions |
| TX-16 | Accept quote lặp | BLOCKED runtime |
| TX-17 | Quote hết hạn | BLOCKED runtime — local-clock test không thay giờ server |
| TX-18 | Order transitions đúng quyền | BLOCKED runtime |
| TX-19 | Hủy và hoàn kho | BLOCKED runtime |
| TX-20 | Unauthorized sửa giá/kho/order khác | BLOCKED — không tấn công dữ liệu người khác; cần test scope + deployed Rules/emulator |
| TX-21 | Offline lúc xác nhận | BLOCKED runtime — không toggle mạng thiết bị cá nhân để thử đơn chưa được phép |
| TX-22 | Restart/đơn bền vững | BLOCKED — chưa có đơn test được tạo |

Không có ảnh/video đơn thành công hay console xác minh stock mới trong đợt này. Ảnh từ đợt VF-11–VF-14 vẫn là bằng chứng lịch sử về UI, không được gán sang giao dịch lần này. Chi tiết Android/checks hiện tại nằm trong manifest và log đợt này.

## 4. Private documents (TASK-19)

**BLOCKED**, chưa mở upload giấy tờ. Cloudinary public unsigned preset `toptopclone` và CloudinaryMediaService chỉ phục vụ media công khai, không có backend cấp quyền truy cập tài liệu. Không sửa service này, không coi folder là ACL, không bypass xác minh store.

| Lựa chọn | Điều kiện an toàn cần có | Khả dụng thực tế |
|---|---|---|
| Cloudinary authenticated asset + signed upload | Backend buộc authenticated delivery type/preset, xác minh owner, giới hạn định dạng/kích thước; không cho client đổi type/public access. Signed upload chỉ xác thực upload, tự nó không bảo vệ delivery. | Chưa có Cloudinary console/API credential được cấp để xác minh plan, preset hoặc thử authenticated assets. BLOCKED |
| Signed/token URL hoặc backend proxy | Backend kiểm owner hồ sơ hoặc reviewer được cấp quyền trước mỗi lần cấp; token/expiry thực được account hỗ trợ. Không coi URL có chữ ký mặc định là có TTL. Proxy có thể kiểm quyền mỗi request; URL bearer có thể bị chia sẻ trong thời hạn còn hiệu lực. | Chưa có endpoint/secret/quota/capability xác minh. BLOCKED |
| Private object store khác | Host, IAM, signed GET/proxy, encryption, backup/deletion policy, quota và chi phí được duyệt; Spark vẫn giữ nguyên | Không có hạ tầng đã được xác nhận; không tự đăng ký/nâng cấp dịch vụ |

Thiết kế cần phê duyệt: metadata private tách khỏi public `stores` (owner UID, reviewer grants, asset ID, delivery type, checksum và lifecycle; không lưu URL truy cập ký ngắn hạn). Upload/finalize kiểm MIME thực, kích thước, loại giấy tờ, quarantine/scanning phù hợp; signed payload không cho sửa tham số bảo vệ. Chỉ dùng tài liệu tổng hợp ghi rõ TEST khi được phép thử. Flutter/Admin không giữ API secret; backend không log token/URL nhạy cảm, trả Cache-Control phù hợp và audit truy cập bằng IDs. Retention duration, cơ sở giữ sau từ chối, xóa originals/derived/cache/backups và trách nhiệm purge phải được nhóm phê duyệt trước launch; không tự đặt thời hạn rồi gọi compliant.

Khảo sát tài liệu: plugin tìm kiếm lỗi xác thực HTTP 401. Truy cập trang chính thức [Cloudinary access control](https://cloudinary.com/documentation/control_access_to_media) và [upload/authenticated](https://cloudinary.com/documentation/upload_images#authenticated_images) bị HTTP 403, nên không xác nhận entitlement/giá hiện hành từ đó. [Firebase Rules conditions](https://firebase.google.com/docs/firestore/security/rules-conditions#access_call_limits) đọc được; giới hạn access calls là một yếu tố cần chứng minh cho hướng A. Không coi tài liệu chung hoặc public cloud name là bằng chứng tài khoản hỗ trợ private delivery miễn phí.

Admin cần cung cấp phiên console read-only/capability export đã lọc secret, xác nhận authenticated type, token expiry/proxy, quota và chính sách account; cấp secret chỉ vào server và scope test riêng. Nếu dùng host hiện có không thể mặc định phí bằng 0: cần xác nhận compute, bandwidth, Cloudinary storage/delivery và giới hạn miễn phí. Chưa phát sinh đăng ký dịch vụ hoặc chi phí do phiên này.

## 5. Regression và bàn giao (TASK-20)

Kết quả cuối và build identity: [BUILD_MANIFEST.json](transaction-integrity-evidence/BUILD_MANIFEST.json). [Tests](transaction-integrity-evidence/flutter-test.log), [analyze](transaction-integrity-evidence/flutter-analyze.log), [build](transaction-integrity-evidence/flutter-build.log). **Flutter test: 177 PASS, 6 SKIP** (baseline 148 PASS/6 SKIP, thêm 29 test). **Analyze: 0 error, 0 warning, 64 info**, exit 1 do lint info, không gọi analyze sạch. Giữ toàn bộ tests cũ và thêm `test/transaction_integrity_test.dart`; chỉnh test double hỗ trợ collection con của receipt. Double chỉ kiểm callback/read-before-write/rollback hợp đồng; không chạy Firestore Rules hay mô phỏng serializability mạng thực.

Sáu test skip vẫn ở `test/recsys_api_integration_test.dart`: 4 ca firebase-mode và 2 ca auth-off, cần `RECSYS_API_URL` và đúng `IT_MODE` (auth-off còn cần dữ liệu user phù hợp). Env hiện không có URL server test; không dùng auth-off để nghiệm thu thương mại, không sửa skip/test cũ để đạt PASS.

VF-01–VF-14, Cloudinary media, chat, profile navigation, cart/detail, overlay/Follow, search/technique được chạy regression tự động trong suite hiện có. Upload/video/avatar/chat hai chiều và toàn bộ UI trên APK mới chưa được nghiệm thu lại đầy đủ; runtime nào chưa có minh chứng được ghi NOT RUN. Chưa có nghiệm thu Cloudinary thật hoặc Firebase permissions trong đợt này.

Debug APK **PASS**, assembleDebug 57.1 giây, version `1.0.0+1`, appId `com.example.toptop_flutter`. SHA256: `4DB9B168EAD3745259235C9C2F1CC27A1391D63407BF0C56025445850C979954`. CloudinaryMediaService giữ nguyên SHA256 `C6CF8524C5B012F4AB3001CE5541911740B7CF12571E3844FA2020140630C87A`.

## 6. Kết luận

| Hạng mục | Trạng thái | Phần còn thiếu |
|---|---|---|
| CART STATUS | PARTIAL | UI/state giữ baseline; receipt mới cần server/Rules và test tài khoản thật |
| ORDER TRANSACTION STATUS | PARTIAL | Logic client được củng cố; backend/Rules enforcement BLOCKED |
| INVENTORY INTEGRITY STATUS | PARTIAL | Kiểm stock/variant/retry/cancel/stale edit; chưa chứng minh chống client gian lận và concurrency thật |
| QUOTE STATUS | PARTIAL | Actor/store/version/snapshot/atomic order; server clock/permissions/E2E BLOCKED |
| BUYER-SELLER E2E STATUS | BLOCKED | Thiếu tài khoản và scope test |
| PRIVATE DOCUMENT STORAGE STATUS | BLOCKED | Thiếu verified account capability và backend riêng tư |
| MARKETPLACE STATUS | PARTIAL | Không đủ điều kiện nghiệm thu giao dịch production |
| USER ACCEPTANCE | NOT RUN | Cần người dùng nghiệm thu bản APK mới và hành trình được phép |

### Android smoke test trên APK mới

- Cài `adb install -r`: **PASS**, giữ dữ liệu. [Install log](transaction-integrity-evidence/android-install.log), [launch log](transaction-integrity-evidence/android-launch.log).
- Giỏ trống Dark Mode: **PASS** cho ca quan sát này; [ảnh thật](transaction-integrity-evidence/android-cart.png) đã đối chiếu [cây giao diện](transaction-integrity-evidence/android-cart.xml). Không sửa/xóa giỏ để tạo dữ liệu test.
- AppBar Back từ /cart: **PASS** về Marketplace; [XML đích](transaction-integrity-evidence/android-back.xml).
- Android navigation_mode=2 (gesture). Mở cart từ nút Marketplace, xác minh [trước gesture](transaction-integrity-evidence/android-before-gesture.xml) là Giỏ hàng (0), vuốt mép trái qua ADB input, xác minh [sau gesture](transaction-integrity-evidence/android-after-gesture.xml) là Chợ Nông Nghiệp: **PASS** cho đúng đường dẫn này. Không mở rộng kết luận sang mọi nested route, loading/error/offline hoặc giao dịch.
- Không có lỗi/crash quan sát trong các ca trên; không thu log giao dịch hoặc chứng nhận permissions từ các ảnh UI.
