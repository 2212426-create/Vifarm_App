# ViFarm — Marketplace stabilization, VF-11–VF-14

Ngày bàn giao: 05/12/2026. Phạm vi: Flutter Marketplace và các điểm liên kết trực tiếp, video playback, Follow trên Feed. Không sửa Word, không commit/push/reset, không deploy Rules/Indexes, không migration production. Các thay đổi có sẵn từ VF-01–VF-10 được giữ lại; working tree đã bẩn trước đợt này.

## 1. Môi trường và bằng chứng

- Git HEAD: `1b6c583efc876bca4da4321e6089a10ff900ff4c`; APK chứa cả thay đổi chưa commit, HEAD không phải định danh đầy đủ của APK. Hash/build time: [BUILD_MANIFEST.json](marketplace-stabilization-evidence/BUILD_MANIFEST.json).
- Flutter 3.44.5, Dart 3.12.2; Android app `com.example.toptop_flutter`, version `1.0.0+1`.
- Thiết bị thật Xiaomi `24069RA21C` (peridot), Android 16/API 36, arm64, kết nối ADB không dây. Có quan sát trạng thái thiết bị thay đổi giữa các thao tác; chỉ những ảnh/cây giao diện đã đối chiếu mới được dùng làm bằng chứng.
- Cấu hình Firebase `mytiktokclone-f9789`, Cloudinary cloud `dbxinpidm`. Không thay đổi project/account/billing. Cấu hình trong source không chứng minh trạng thái billing hay Rules đang deploy.
- Chưa nhận tài khoản test và phạm vi ghi được phép. Không chủ động gửi đơn, báo giá, đổi tồn kho hay Follow trên tài khoản hiện có để nghiệm thu. Việc xem ứng dụng có thể phát sinh cập nhật hiện diện/lượt xem theo logic sẵn có.
- [Bản đồ source, route, collection/node và Admin Web](marketplace-stabilization-evidence/SOURCE_MAP.md). Tên file và collection lấy từ mã nguồn thực tế.

## 2. Tổng hợp VF-11–VF-14

| Task | Nguyên nhân và triển khai | Kiểm chứng | Trạng thái |
|---|---|---|---|
| VF-11 | Nút checkout trong Row nhận minimumSize có chiều rộng vô hạn từ AppTheme; Flutter ném `BoxConstraints forces an infinite width`, ảnh hưởng layout và hit testing. Bọc nút theo constraint hữu hạn; viết lại trạng thái giỏ, tách repository, xử lý legacy/partial content, kiểm tra product/store/variant, min/step/stock, tuần tự hóa thao tác, chỉ báo lưu sau ACK. Back pop stack hoặc fallback marketplace. | Tái hiện Android body trắng và test thất bại bằng AppTheme thật; test sau sửa đạt. Android có ảnh giỏ một sản phẩm và trạng thái trống; AppBar Back về marketplace. | PARTIAL — chưa chạy ghi giỏ/nhiều cửa hàng/offline bằng tài khoản test. |
| VF-12 | Overlay đọc isPlaying khi widget rebuild, không nghe thay đổi autoplay từ controller. Dùng ValueListenableBuilder, controller là nguồn playback; ý định pause người dùng chỉ quyết định khi nào hiện Play. Thêm kiểm tra identity/mounted, lifecycle/route/tab, dừng controller cũ. | Test overlay/init/buffering/pause và ảnh Feed không có Play ở giữa. | PARTIAL — chưa hoàn tất chuỗi pause/swipe/background/shared video trên Android. |
| VF-13 | Phát hiện lỗi checkout nuốt exception và xóa giỏ sau kết quả không đầy đủ, tin giá client, mất số lẻ tồn kho, quote chấp nhận trước khi tạo đơn, cập nhật sản phẩm làm mất trường và tự approved, luồng seller không realtime. Đã sửa các phần tương ứng bên dưới. | Transaction tests, widget/provider tests, source audit và đọc Android; chưa xác nhận Rules deploy hay giao dịch thực. | PARTIAL; checkout an toàn phía server và giấy tờ riêng tư còn BLOCKED. |
| VF-14 | Badge Follow dùng trạng thái tick không phù hợp thiết kế. Thay riêng Feed bằng avatar/plus/vòng xanh dùng trạng thái quan hệ chung, animation 250ms, nét 2.5px, khoảng hở, optimistic + rollback + khóa thao tác. Avatar luôn mở profile; không unfollow qua avatar. | Widget tests gồm initial-followed, đổi tác giả, rollback, reduced motion, profile tap; ảnh Android tài khoản đã follow có vòng xanh, không tick vàng. | PARTIAL — chưa nhấn Follow/Unfollow thực với tài khoản test. |

### File và logic thay đổi

Các liên kết dòng mã hiện tại được liệt kê trong [CODE_REFERENCES.md](marketplace-stabilization-evidence/CODE_REFERENCES.md). Dòng trong stack trace trước sửa không phải dòng hiện tại.

- Cart: `cart_screen.dart`, `cart_model.dart`, `cart_validation.dart`, `cart_provider.dart`, `cart_repository.dart`. Giữ schema `carts/{uid}.items`; không ghi ngược cache lên server trong lúc tải. Transaction merge dữ liệu mới nhất, không ghi đè toàn bộ giỏ bằng snapshot cũ; giữ dữ liệu legacy lỗi đến khi người dùng chủ động xóa. Mỗi dòng được xác minh độc lập; lỗi một sản phẩm không che các dòng khác. Quote-only, sản phẩm/biến thể không hợp lệ không được checkout. Cache thất bại sau server ACK không bị báo thành thất bại giao dịch.
- Orders: `order_repository.dart`, `order_policy.dart`, `order_model.dart`, `checkout_screen.dart`, `order_detail_screen.dart`. Một transaction đọc trước toàn bộ dữ liệu rồi mới ghi: xác minh product/store, giá hiện tại, min/step/tồn kho, tạo snapshot đơn, trừ tồn kho và xóa đúng lượng đã mua khỏi giỏ. Không clamp tồn kho âm hoặc truncate đơn vị thập phân. ID ổn định chống tạo lại khi retry; nút xác nhận có khóa. COD và phí 30.000đ/mỗi người bán được giữ, giao diện hiển thị tổng phí. Lỗi giữ giỏ và không báo thành công. Order stream nghe cả buyer và seller; chuyển trạng thái theo vai trò và vòng đời hiện có.
- Quote: `quote_repository.dart`, `quote_model.dart`, `quote_card_widget.dart`. Xác thực actor, sản phẩm, số lượng; version và expiry của offer được kiểm tra trong transaction chấp nhận. ID `quote_<id>` chống đơn lặp; tạo đơn/trừ kho/accepted cùng commit. Notification dùng ChatRepository chính thức, best effort sau ACK. Modal có trạng thái busy thực và SingleChildScrollView để cuộn khi bàn phím mở; không chứng nhận đã kiểm thử bàn phím trên thiết bị.
- Product: `product_repository.dart`, `product_model.dart`, `edit_product_screen.dart`, `product_detail_screen.dart`, `marketplace_screen.dart`, `data_value.dart`. Bảo toàn trường variants và số lượng thập phân; không nhận nonfinite. Save xác minh owner/store và dữ liệu; sản phẩm tạo/sửa trở về pending thay vì tự duyệt. Seller query giữ sản phẩm ẩn để quản lý; public query giới hạn approved/active. Detail đọc lại variant từ stream mới nhất và chặn thao tác lặp. Query marketplace lọc equality trước giới hạn 200; chưa có cursor pagination hoàn chỉnh.
- Store: `store_repository.dart`, `seller_store_settings_screen.dart`, `public_store_screen.dart`, `seller_orders_screen.dart`. Kiểm tra chủ sở hữu/lifecycle khi lưu nháp, chống ghi đè quyết định xét duyệt và duplicate hồ sơ; settings whitelist. Không cho tự mở cửa hàng suspended. Public store dùng truy vấn sản phẩm công khai. Sửa Row chứa nút vô hạn trên seller orders và hiển thị số lẻ.
- Video: `video_player_widget.dart`, `video_playback_overlay.dart`. Theo dõi controller thực; init/error/retry, thay URL/ID an toàn, pause theo lifecycle/route/tab và chỉ một controller được claim phát. Không thay upload, recommendation hay moderation policy.
- Follow: `feed_author_avatar.dart`, tích hợp tại `video_action_bar.dart`; dùng relationshipStatusProvider/ProfileRepository hiện có. Plus có hit target riêng, thu nhỏ/mờ rồi vòng xanh xuất hiện, footprint cố định; tài khoản đã follow không chạy entrance animation; không lặp animation mỗi rebuild. Nút Follow Profile/Search giữ thiết kế hiện có.

## 3. Marketplace Functional Audit

Trạng thái bảng là kết hợp code inspection và phần runtime đã có, không phải chứng nhận hành trình production.

| Mã | Phạm vi/chức năng đã kiểm tra | Lỗi phát hiện và đã sửa | Còn tồn tại/chưa xác minh | Trạng thái |
|---|---|---|---|---|
| MARKET-01 | Marketplace query/category/saleType/region/search/card/cart entry | Lọc equality trước limit, retry khi lỗi | Tối đa 200, chưa cursor paging; tìm kiếm/region legacy lọc trên tập giới hạn có thể thiếu kết quả; Android bộ lọc chưa đủ ca | PARTIAL |
| MARKET-02 | Detail/model/variant/fixed/quote/image/store/cart/back | Không dùng variant object cũ, busy/catch; preserve decimal | Chưa chạy toàn bộ old/new/multi-image/deleted cases trên server | PARTIAL |
| MARKET-03 | Public store/owner resolver/media/product list/back | Public-only product query | Chưa xác minh hai tài khoản nhắn tin và store trạng thái khác nhau | PARTIAL |
| MARKET-04 | Draft/owner/approval/private documents/Admin mapping | Draft transaction, chống trùng và ghi đè review; submit chặn rõ | Thiếu lưu trữ giấy tờ riêng tư hợp lệ; không bypass để duyệt | BLOCKED |
| MARKET-05 | Seller entry/settings/products/orders/ownership | Owner checks, không tự mở suspended; seller query giữ sản phẩm ẩn | Schema chưa phân biệt owner pause/admin suspend; cần quyết định thiết kế trước khi hỗ trợ tự mở lại | PARTIAL |
| MARKET-06 | Create/edit/Cloudinary URLs/variants/validation/moderation | Bảo toàn trường, giá hợp lệ, owner/store; pending khi sửa/tạo | Upload và xét duyệt thực NOT RUN; legacy dữ liệu chưa migration | PARTIAL |
| MARKET-07 | Toàn bộ VF-11, legacy/partial content/min/step/stock/cache | Constraint, merge, serialized delta, validation và trạng thái rõ | Nhiều cửa hàng/khởi động lại/offline ghi chưa nghiệm thu Android | PARTIAL |
| MARKET-08 | Checkout transaction/snapshot/fees/idempotency/cart removal | Một atomic transaction; giá/tồn kho canonical; fail giữ giỏ | Quyền buyer trừ tồn kho cần backend đáng tin cậy; không mở Rules để né | BLOCKED cho nghiệm thu giao dịch production |
| MARKET-09 | Request/offer/version/expiry/accept/order | Chấp nhận và đơn atomic, deterministic ID, đúng actor và version | Chưa giao dịch hai tài khoản/Rules thật | PARTIAL |
| MARKET-10 | Buyer/seller list/detail/status/cancel | Realtime OR query; role transitions; safe short ID; cancellation idempotent | Đơn cũ không có inventoryReserved bị chặn tự restock/cancel; cần kiểm tra dữ liệu và migration duyệt riêng | PARTIAL |
| MARKET-11 | Chat owner resolver, quote notification, canonical RTDB paths | Quote notification dùng repository thay nhánh chats legacy sai | Hai chiều/ACK/notification thực chưa chạy trong đợt này | NOT RUN runtime; đã đọc source |
| MARKET-12 | Route product/store/cart/video/profile/search/chat/Admin | Back cart pop/fallback; product/store IDs giữ nguyên | Android gesture và giữ state tại mọi điểm vào chưa chạy đủ | PARTIAL |
| MARKET-13 | User-store-product-variant-cart-quote-order/media, Rules/indexes trong repo | Guard/transaction/legacy parsing, không sửa dữ liệu thật | Rules deploy chưa truy cập; Rules repo còn lỗ hổng; index OR query cần kiểm tra triển khai | BLOCKED cho kết luận bảo mật server |
| MARKET-14 | Layout, theme, quantity/currency, error/loading/empty/retry | Cart/seller buttons bounded, partial states; quote modal cuộn; SafeArea | Light/Dark có widget checks, chỉ Dark có ảnh thiết bị; chưa chứng nhận toàn phân hệ màn hình nhỏ/keyboard | PARTIAL |

## 4. Danh sách lỗi và cách tái hiện

`Đã sửa` dưới đây nghĩa là code + kiểm thử nêu tại cột bằng chứng; không tự suy ra production PASS.

| Bug / mức | Bước tái hiện hoặc đường dẫn chứng minh | Nguyên nhân/file | Sửa/trạng thái và bằng chứng |
|---|---|---|---|
| CART-001 P0 | Mở cart có item bằng AppTheme thật | checkout ElevatedButton trong Row nhận minWidth infinity, cart_screen | Đã sửa constraint; cart-layout-reproduction.log và test marketplace_stabilization; ảnh cart-before/cart-after-content |
| ORDER-001 P0 | Một seller transaction thất bại khi checkout | Catch per-seller nuốt lỗi, checkout vẫn xóa selected rows | Atomic transaction và không clear từ client; transaction tests kiểm tra rollback |
| ORDER-002 P0 | Thay giá/hết kho hoặc qty số lẻ trước checkout | Tin snapshot client, read/write xen kẽ, toInt/clamp | Đọc canonical trước mọi write; reject thay giá/hết kho; giữ số lẻ; order_policy/transaction tests |
| QUOTE-001 P0 | Chấp nhận offer cũ/hết hạn/lặp hoặc tạo đơn lỗi | Accepted trước order, không kiểm version/actor/stock atomic | Accept + order + inventory cùng transaction, deterministic ID; transaction tests |
| RULES-001 P0 | Đọc firestore.rules trong repo cho carts/orders/quotes/product stock | Không có cart rule; buyer không thể update stock hợp lệ; quyền order/quote rộng, owner reassignment loopholes | Chưa sửa/deploy. BLOCKED xác minh server; client checks không đủ bảo mật. Không dùng Admin SDK chứng minh quyền client |
| CART-002 P1 | Load legacy cart hoặc thao tác số lượng liên tục | Parse cứng/cache writeback/race/unsafe short seller ID | Tolerant parser, server read không write, serialized delta transaction, partial states; cart_state tests |
| PRODUCT-001 P1 | Seller sửa product có variants/min/step | Form reset field và tự approved; variant map mất trường lạ | Preserve fields, owner check, pending; transaction/model tests |
| PRODUCT-002 P1 | Seller tìm sản phẩm đã ẩn | Query seller loại hidden | Seller/public query tách đúng nghiệp vụ; code review |
| STREAM-001 P1 | Seller chờ đơn/quote mới khi màn hình đang mở | Stream buyer + seller fetch một lần | OR buyer/seller realtime; source verified, index/runtime chưa nghiệm thu |
| STORE-001 P1 | Save draft khi pending/approved, tạo trùng, update bằng actor khác | Write thiếu kiểm lifecycle/ownership và ghi đè review | Transaction guard, owner query/deterministic new ID, settings whitelist; repository tests |
| STORE-002 P1 | Owner tự mở store suspended | Schema conflates self-pause/admin suspend | Chặn tự mở suspended; PARTIAL: cần schema/approval hợp lệ cho tự mở self-paused |
| LEGACY-ORDER-001 P1 | Hủy order cũ không rõ đã reserve kho | Không có bằng chứng reservation; restock có thể tăng kho sai | Chặn automatic cancellation/restock thiếu inventoryReserved; migration BLOCKED |
| SELLER-UI-001 P1 | Mở seller orders với AppTheme/ID ngắn | Nút Row vô hạn, substring ID, overflow | Bounded button, safe ID, Wrap; source/widget regression |
| VIDEO-001 P1 | Swipe sang autoplay video | Không listener playback cho Play overlay | ValueListenableBuilder, user pause intent/lifecycle; video_hotfix_follow tests và ảnh Feed |
| FOLLOW-001 P2 | Xem avatar đã follow/nhấn plus | Tick/badge vàng và thiết kế không đúng yêu cầu | Green ring/plus animation, shared state rollback; widget tests + existing-follow Android image |
| MARKET-PAGE-001 P2 | Kết quả vượt 200 hoặc match nằm ngoài tập tải | Bounded query chưa cursor/text index | Chưa hoàn thiện pagination/search backend; PARTIAL, không tải toàn DB |
| QUOTE-UI-001 P2 | Mở quote modal trên màn hình nhỏ có bàn phím | Column không cuộn | Đổi hai modal sang SingleChildScrollView; analyze/tests/build; keyboard runtime NOT RUN |

## 5. Kiểm thử và minh chứng

- `flutter test`: **148 PASS, 6 SKIP**. [Log cuối](marketplace-stabilization-evidence/flutter-test.log). Giữ toàn bộ test cũ. Baseline báo cáo ban đầu 83 không được dùng như chứng minh runtime; trước đợt này bộ test đã tăng thành 104 PASS/6 SKIP. Đợt này thêm 44: marketplace_stabilization 2, marketplace_transactions 18, video_hotfix_follow 10, cart_state 8, cart_navigation_checkout 6. Sáu skip RecSys cần `RECSYS_API_URL`, không mới skip để đạt PASS.
- `flutter analyze`: **0 error, 0 warning, 64 info**, exit 1 do lint info; không gọi analyze sạch. [Log](marketplace-stabilization-evidence/flutter-analyze.log).
- `flutter build apk --debug`: **PASS**, [log](marketplace-stabilization-evidence/flutter-build.log). APK: `build/app/outputs/flutter-apk/app-debug.apk`. Cài bản cuối bằng `adb install -r`: Success; giữ dữ liệu, chưa nghiệm thu lại toàn hành trình sau lần cài cuối. [Log cài](marketplace-stabilization-evidence/final-install.log).
- MemoryFirestore/test doubles chỉ dùng trong test; kiểm tra repository transaction callback, read-before-write và rollback atomic. Chúng không xác nhận Firebase Rules/index/network/Cloudinary thực và không được dùng giả lập production success.
- Regression suite bao gồm model, Cloudinary service/media flow, chat/navigation/Follow/techniques từ đợt trước. Upload video/ảnh/avatar/Cloudinary thực, đăng nhập mới và chat hai chiều: **NOT RUN trong đợt này**. Admin Web chỉ đọc source, không sửa nên không chạy build Admin.
- Hash CloudinaryMediaService giữ nguyên: `C6CF8524C5B012F4AB3001CE5541911740B7CF12571E3844FA2020140630C87A`. Không đưa giấy tờ riêng tư lên Cloudinary; không mở rộng private chat upload công khai.

| Minh chứng thực tế | Nội dung được xác nhận | Giới hạn |
|---|---|---|
| [cart-before.png](marketplace-stabilization-evidence/cart-before.png), [trace](marketplace-stabilization-evidence/cart-layout-reproduction.log) | Cart blank và exception constraint trước sửa | APK trước bản sửa |
| [cart-after-content.png](marketplace-stabilization-evidence/cart-after-content.png) | Dâu sấy 3kg ×100.000đ, nhóm seller, checkbox, ảnh, +/-/xóa, tổng 300.000đ và CTA | Ảnh sau sửa trước chỉnh cuộn quote modal cuối; không chứng minh ghi/tồn kho server; không có ảnh nhiều seller |
| [cart-controlled.png](marketplace-stabilization-evidence/cart-controlled.png), [XML](marketplace-stabilization-evidence/cart-controlled.xml) | Giỏ trống Dark Mode hiển thị rõ và nút Back | Dữ liệu thiết bị đã đổi; không do chủ động xóa giỏ để test |
| [back-controlled.xml](marketplace-stabilization-evidence/back-controlled.xml) | Sau nhấn AppBar Back, đích là Chợ Nông Nghiệp | Đã mở qua deep link /cart; gesture/hardware Back toàn bộ nguồn chưa nghiệm thu |
| [marketplace-observed.png](marketplace-stabilization-evidence/marketplace-observed.png) | Marketplace thực tế | Không phải ảnh Checkout; không dùng chứng minh đơn thành công |
| [feed-follow-existing-green.png](marketplace-stabilization-evidence/feed-follow-existing-green.png) | Feed, không Play giữa màn hình, avatar đã follow có vòng xanh | Ảnh tĩnh không chứng minh mọi lifecycle/animation/network; không có video trước/sau Follow |
| market-final.xml | Có quan sát checkout chỉ đọc với hàng 300.000đ + phí 30.000đ =330.000đ | Không có ảnh checkout khớp cùng thời điểm; không xác nhận đã tạo đơn |

Ảnh trên là chụp ứng dụng thật, không mockup. Thiếu ảnh đơn hàng, báo giá, nhiều seller, hiệu ứng Follow mới: **NOT RUN**, không thay bằng test fixture. Bản APK build cuối chỉ bổ sung cuộn quote modal so với phiên chụp; không gán ảnh cũ thành nghiệm thu đầy đủ APK cuối.

### Hành trình chưa hoàn tất

- Buyer: đã quan sát Marketplace, cart có hàng/trống và checkout chỉ đọc; chưa chạy trọn search/filter/store/chat/add/edit/confirm/order bằng tài khoản test.
- Seller: source audit và tests; đăng ảnh, duyệt, nhận đơn, tồn kho, status thực **NOT RUN**.
- Quote: test version/expiry/idempotency/rollback; hai tài khoản thực **NOT RUN**.
- Video: autoplay được quan sát; swipe nhanh/pause/resume/tab/comment/profile/shared/background/error-loop chưa hoàn tất chuỗi runtime có log khớp từng bước.
- Follow: trạng thái đã follow quan sát được; lần nhấn, animation, unfollow/profile sync/restart/network rollback runtime **NOT RUN**.
- Mất mạng, permission-denied, Cloudinary failure và database failure: có automated coverage tương ứng cho một số nhánh, chưa fault-inject trên thiết bị/production.

## 6. Các phụ thuộc cần xử lý tiếp

1. **Rules/backend giao dịch:** kiểm tra Rules đang deploy bằng quyền quản trị read-only được cấp. Repo Rules không phải Rules production. Không nới quyền buyer sửa product stock. Đề xuất endpoint/backend đáng tin cậy xác thực buyer/seller, đọc giá/kho canonical, transaction/idempotency và giới hạn write của client. Đây là thay đổi kiến trúc cần duyệt thiết kế/chi phí phù hợp Spark trước triển khai; hiện chưa xây dựng hoặc deploy backend mới.
2. **Đơn legacy:** trước migration reservation phải backup collections liên quan và inventory, dry-run phân loại theo bằng chứng tạo đơn, xuất diff để quản trị duyệt; không suy đoán reserved cho mọi order. Có checkpoint và rollback theo backup, đối chiếu giao dịch phát sinh sau snapshot. Hiện không chạy script/migration production.
3. **Store:** cần giải pháp riêng tư cho giấy tờ và phân biệt admin suspension với owner pause. Không coi việc chặn upload công khai là hoàn tất đăng ký. Không tự bypass xét duyệt.
4. **Truy vấn:** kiểm tra index thực sự cần cho query buyer/seller OR và equality; chuẩn bị index đề xuất sau khi thấy failed-precondition, không tự deploy. Bổ sung cursor paging/search strategy khi được chốt, không coi limit 200 là phân trang.
5. **Nghiệm thu:** cần hai tài khoản test buyer/seller và phạm vi write được phép; chạy toàn bộ hành trình ở trên, Light/Dark, Android Back Gesture, lưu ảnh/video và server ACK theo từng ca. Không tạo đơn thật của người khác để thử.

## 7. Kết luận

| Hạng mục | Trạng thái | Căn cứ |
|---|---|---|
| CART STATUS | PARTIAL | Root cause tái hiện và sửa; layout tests + ảnh có hàng/trống + AppBar Back; thiếu ghi/e2e/nhiều seller |
| MARKETPLACE STATUS | PARTIAL | Đã sửa transaction/model/UI/repository; backend permissions/private verification còn BLOCKED |
| VIDEO PLAYER STATUS | PARTIAL | Controller-driven overlay đã sửa và tests PASS; thiếu ma trận runtime đầy đủ |
| FOLLOW UI STATUS | PARTIAL | Vòng xanh implemented/tests/ảnh existing-follow; chưa nghiệm thu nhấn Follow thực |
| CLOUDINARY REGRESSION | PARTIAL | Service giữ nguyên, automated regression PASS; upload thực NOT RUN |
| ANDROID RUNTIME | PARTIAL | Đã chạy thiết bị thật có minh chứng giới hạn; chưa hoàn tất hành trình |
| USER ACCEPTANCE | NOT RUN | Chưa được người dùng nghiệm thu APK cuối |

Code đã triển khai và debug APK đã build; không kết luận toàn bộ Marketplace hoạt động trên production từ unit tests hoặc build thành công.

Đợt TASK-15–TASK-20 có báo cáo riêng: [Transaction integrity](VIFARM_TRANSACTION_INTEGRITY_REPORT.md). Các số liệu/ảnh ở trên giữ nguyên mốc VF-11–VF-14; xem phụ lục cho APK, tests và blocker mới nhất.
