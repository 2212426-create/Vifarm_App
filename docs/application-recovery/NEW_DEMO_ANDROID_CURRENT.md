# Tạo mới nghiệp vụ và chuẩn bị Android — 26/12/2026

## Kết luận và môi trường

Đã sửa sáu vấn đề ở sản phẩm, bootstrap Web Emulator và tạo nhật ký. Đã kiểm
tra **bản ghi tạo mới** bằng Firebase client SDK/Rules và HTTP API trong môi trường
cô lập. **Đã kiểm tra nhật ký và mua trực tiếp từ form trống qua Chrome Seller,
Edge Buyer trong Emulator**, tới Buyer hoàn thành và hai bên reload. Bước duyệt
product dùng Admin client SDK có Rules, chưa thao tác Admin Web; media và Android
thật chưa nghiệm thu. Không dùng dữ liệu cũ thay cho kiểm tra tạo mới.

Không ghi nghiệp vụ production, upload media, duyệt/xóa hồ sơ thật, kích hoạt
quảng cáo/Outbox, sửa ACL/Rules/credential, sửa slide/báo cáo, commit/push hoặc xuất APK/AAB.

| Thành phần | Xác minh |
|---|---|
| API | http://127.0.0.1:8081 — Health/Ready true, Outbox OFF; không restart |
| API revision | b743f32bcdc432e4219f3a0dd43ca3fcf8ed8ece2381887b0820400dacea5000 |
| API runtime | 0b6f26f653284dff9b3328ab3766ce30 |
| Capability | atomicStoreDraft=true, quoteActionPreimages=true; private storage local |
| Chrome Seller | http://localhost:63686/#/my-farm — UID occwZFk0lCSeTt2EjHOOrG8E4vG2; hồ sơ 456 |
| Edge Buyer | http://localhost:61208/#/marketplace — UID n0tpxji7SQb6Bq6Lla3LyGAnO9N2; hồ sơ 12345 |
| Admin | http://localhost:3000/ads — UID oDEFLz0xmtSE77uN4FzvoGBdWXu1; Nguyen Trung Kien |
| Flutter Web | Hai compiler trả Success cho đợt sửa product/auth. Sau ND06: Seller compiler Success; Buyer compiler RPC timeout, đã reload giữ UID và kiểm tra module đang phục vụ có query mới; không gọi timeout là Success |
| Cô lập | Project demo-vifarm-recovery; API61603 qaOnly=true, Outbox false; SDK ghi qua Rules bằng bốn vai trò |

API source không đổi trong nhiệm vụ này. Bằng chứng:
`.tooling/chrome-acceptance/new-demo-live-runtime-final.json`,
`new-demo-live-compile.log`, `new-demo-live-Seller.json`.
API revision không đại diện source Flutter; QA Web có source/artifact hash riêng
tại `.tooling/qa-environment/flutter-build.json`.

Xác minh cuối: `.tooling/chrome-acceptance/new-demo-source-served-final.json`
kiểm Health/Ready, runtime giữ nguyên, Outbox=false và cả hai cổng Flutter phục vụ
module journal có `.where("id"...)`, không còn FieldPath.documentId trong module.
Bản tổng hợp bằng chứng cuối: `.tooling/new-demo/acceptance-final.json`.

## Bảng 1 — Các lỗi/rủi ro phát hiện

| Mã lỗi | Chức năng | Hiện tượng / điều kiện tái hiện | Nguyên nhân | Mức độ | Giải pháp đã triển khai | Trạng thái |
|---|---|---|---|---|---|---|
| ND01 | Tạo sản phẩm / Retry | Commit xong mất ACK; lưu lại có thể thêm sản phẩm khác | Form gửi ID rỗng; repository cấp doc mới mỗi lần | P1 | Giữ creation ID theo phiên form; transaction reconcile payload chính xác; không ghi đè stock/duyệt đã đổi | Đã sửa; repository/widget đạt |
| ND02 | Quy cách và số lượng | Tạo mới không nhập được min/step/decimal/quy cách | UI chỉ sao chép trường từ original khi sửa | P1 | Thêm input đúng contract cũ; thêm/sửa/xóa quy cách; validation hữu hạn/nguyên/lẻ/giá/tồn; giữ ID/dữ liệu gốc | Đã sửa; widget 390×844 đạt; Chrome thấy form mới |
| ND03 | Upload / phiên | Lưu khi upload chưa xong; picker lỗi ngoài try; ảnh trả sau đổi UID | Guard chưa bao quát upload/session | P1 | Khóa submit khi upload; bắt lỗi picker; kiểm UID trước/sau await và khi giữ form | Đã sửa; regression đạt; chưa upload thật |
| ND04 | Session Web Emulator | Auth đăng nhập được nhưng bootstrap hồ sơ bị permission error | Web session reader luôn dùng REST production | P1 | Chỉ Debug + USE_FIREBASE_EMULATORS dùng SDK Source.server; giữ REST production và injected reader | Đã sửa; browser cô lập mở được form nhật ký |
| ND05 | Gian hàng | suspended/needs_changes có thể mở form dù repository từ chối | UI so vài chuỗi thay vì canSell | P2 | Dùng StoreModel.canSell thống nhất; giữ guard tầng ghi | Đã sửa |
| ND06 | Tạo nhật ký mới | Form trống lưu báo permission-denied ở list L696; chưa tồn tại document | Retry lookup ownerId + documentId chính xác bị Rules đánh giá resource không tồn tại | P1 tái hiện browser | Query theo ownerId + field id được Rules kiểm chứng, thay documentId; không sửa/nới Rules | Đã sửa; SDK tái hiện trước/sau; Chrome tạo mới và thêm mục thành công, reload đúng |
| AND01 | USB API | Loopback điện thoại không tự trỏ về máy tính | Đặc tính kết nối Android | Vận hành | Giữ USB config + HTTP loopback giới hạn Debug; preflight rồi reverse8081 | Đã rà soát; chờ thiết bị |
| AND02 | Google Sign-In Android | Chưa xác minh SHA/OAuth package hiện tại | Client com.example.toptop_flutter trong file local chỉ có OAuth type3; chưa chứng minh console thiếu SHA | Rủi ro | Chủ Firebase kiểm chứng Debug SHA khi cần; không copy SHA package cũ | Chờ điện thoại/console |
| ENV01 | ADB | adb abort Cannot mkdir '\\.android': Permission denied | Giới hạn môi trường công cụ; ANDROID_USER_HOME không khắc phục | Blocker thiết bị | Script chạy PowerShell host thường; không tăng quyền | Chưa xác định thiết bị có kết nối; không kết luận không có điện thoại |
| MEDIA01 | Upload Android | USB config thiếu cloud name/unsigned preset | CLOUDINARY_* mặc định rỗng, chưa có giá trị được phép | Điều kiện media | Cần cloud name + preset ảnh/video công khai hợp lệ; không cần secret | Chờ thông tin; nhật ký/sản phẩm văn bản không bắt buộc media |

| File thay đổi | Nội dung |
|---|---|
| apps/mobile-flutter/lib/features/products/repositories/product_repository.dart | ID tạo ổn định; reconcile Retry; giữ dữ liệu mới hơn |
| apps/mobile-flutter/lib/features/products/layouts/edit_product_screen.dart | Input số lượng/quy cách, canSell, upload/session guards, modal cuộn |
| apps/mobile-flutter/lib/features/auth/repositories/auth_repository.dart | Session read đúng Emulator trong Debug |
| apps/mobile-flutter/lib/features/farm_journal/repositories/journal_repository.dart | ND06: reconcile ID bằng field id, tránh missing-resource read denial |
| apps/mobile-flutter/test/new_product_demo_test.dart | Form mới hẹp, quy cách/lẻ, Retry giữ intent |
| apps/mobile-flutter/test/seller_product_session_contract_test.dart | Retry chính xác và không reset stock/moderation mới |
| apps/mobile-flutter/test/new_journal_demo_test.dart | Form trống tạo mùa vụ rồi ghi chép không media qua repository và MemoryFirestore |
| apps/mobile-flutter/test/support/memory_firestore.dart | Metadata document snapshot cho test đọc repository |
| scripts/prepare_android_usb.ps1 | Preflight host và reverse8081; không cài/chạy app |
| services/application-api/test/journal-create-sdk.cjs | Hồi quy Auth/Rules Emulator cho query trước/sau sửa, tạo mới/Retry/quyền riêng tư |

Giữ nguyên contract tồn kho: có quy cách thì trừ/hoàn **stock của quy cách được
chọn**; root stock dùng khi không có quy cách. Không cộng hai nguồn hoặc bắt root
stock giảm theo variant. Giữ nguyên state machine và contract API đã đúng.

## Kiểm thử và bằng chứng

Các log dưới đây ở `.tooling/chrome-acceptance/` trừ đường dẫn ghi riêng.

| Tầng | Bằng chứng | Kết quả / giới hạn |
|---|---|---|
| Flutter regression | new-demo-regression-final.log | 85/85 đạt: product/session/auth/private cache/video-linked/API endpoint/transaction; trước chỉnh cuối chỉ về câu hướng dẫn tồn kho |
| Form mới + journal regression | new-demo-blank-forms-final.log | 23/23 đạt: nhật ký/ghi chép từ trống và product hẹp, journal mutation/read; có giao bộ85, không cộng gộp |
| Analyzer toàn workspace | new-demo-analyzer-final.log | Exit0 --no-fatal-infos; 0 error, 0 warning, 325 info; không tuyên bố sạch lint |
| Analyzer phần journal sửa cuối | new-demo-journal-analyze.log | Exit0 --no-fatal-infos; 0 error/warning, 18 info của repository và test double |
| Flutter Web | new-demo-web-build-final.log | Build Debug QA thành công; source/artifact manifest cuối đã stamp; không phải Release |
| Admin | new-demo-admin-typecheck.log | TypeScript --noEmit đạt; source không đổi, không lặp build/lint không liên quan |
| Android | new-demo-android-manifest.log | processDebugMainManifest --offline BUILD SUCCESSFUL, 62 tasks up-to-date; chưa full build Debug/device run |
| Host script | PowerShell Parser.ParseFile | Không lỗi cú pháp; chưa thực thi reverse với thiết bị thật |
| SDK/Rules/HTTP API | .tooling/new-demo/sdk-journey-results.json và sdk-journey.log | 7 nhóm tạo mới đạt; Auth/client SDK/Rules thật trong Emulator, không Admin SDK ghi lách Rules; chưa Flutter gesture E2E |
| SDK hồi quy ND06 | new-demo-journal-query-sdk.log | JOURNAL_CREATE_QUERY_SDK_PASS: query cũ thiếu document bị chặn; field-id query rỗng được phép; tạo/Retry đúng; Buyer private denied |
| Browser production | new-demo-live-*.json/png, new-demo-live-Buyer-diagnostic.json | UID đúng, Chrome form mới; Admin /ads đọc được. Sau focus emulation, Edge Chợ hiển thị4 sản phẩm; không ghi production, chưa chứng nhận tạo mới qua UI |
| Chrome form mới | .tooling/new-demo/gesture-journal-result.json, gesture-product-result.json, gesture-shipping-result.json | Tạo journal/entry/product từ form trống, cấu hình giao hàng bằng input và nút thật; đối chiếu SDK và ảnh canvas, journal reload đúng |
| Edge checkout mới | gesture-checkout-result.json, gesture-checkout-quote-52500.png | Tìm product vừa tạo, mở, thêm giỏ, địa chỉ mới, chọn Nhà vườn tự giao, kiểm tổng rồi đặt đơn mới qua UI/API |
| Hai vai trò hoàn thành | gesture-fulfillment-result.json; gesture-order-completed-buyer.png, gesture-order-completed-seller-reloaded.png | Seller confirmed→preparing→shipping→delivered bằng nút; Buyer completed bằng nút/hộp xác nhận; hai bên reload đúng, stock9 |
| Privacy/timeline | gesture-privacy-result.json; gesture-private-cache-revoked-buyer.png, gesture-finished-public-buyer.png | Sửa nội dung, private thu hồi listener Edge đang xem, SDK private denied; public lại và finished qua form; Buyer reload đọc được |
| Duyệt product | Authenticated Admin client SDK trong demo project | Duyệt đúng product UI mới qua Rules; chưa thao tác Admin Web; không duyệt product thật |

SDK/API đã tạo mới và kiểm tra: journal hai ghi chép, sửa, public→private chặn
Buyer cả parent/entry, outsider bị chặn, kết thúc; product pending→Admin client
duyệt, Seller tự duyệt bị chặn; checkout chống replay/bỏ bước/trái quyền; pickup;
hủy; giao thất bại→giao lại; trả hàng và hoàn tồn một lần; quote v2/stale v1/
từ chối/replay và đơn dùng chung fulfillment.

Đơn mới trực tiếp `b73e9970cb67ae753664f4fe22d9e1c4d75b860c`: 0,5 × 55.000 + 2.500
= **30.000đ**, variant stock8→7,5, root stock10 không đổi. Buyer/Seller cùng history
pending_seller_confirmation→confirmed→preparing→shipping→delivered→completed.
Đơn báo giá chốt **33.000đ**. ID đầy đủ: `.tooling/new-demo/sdk-journey-ids.json`.

`sdk-journey-failure.json` là lịch sử harness trước khi sửa fixture/query; kết quả
cuối có `FRESH_JOURNEY_SDK_API_PASS`. Sai query privacy, atomic default-address,
giả định root/variant stock và tên field fixture đã sửa ở harness, không gọi là
lỗi ứng dụng. Mọi bản ghi đó chỉ ở Emulator.

Các file `buyer-new-*-verified.json` có matched=false thuộc lượt driver trước khi
khắc phục focus/activation, không là bằng chứng PASS hay kết luận lỗi app. Kết quả
cuối ưu tiên **gesture-*** kể trên: đã đối chiếu canvas và dữ liệu server. Driver
dùng CDP input, click nút accessibility và pointer cho dropdown; đăng nhập dùng
Auth SDK, không đánh dấu màn login UI đã đạt. Một số Text của timeline không có
trong semantics dù canvas đã hiện: lần chờ đó timeout, sau đó xác minh ghi chép
đã lưu/reload bằng ảnh và SDK, không bấm tạo lại. Các lỗi regex assertion của
harness đã đối chiếu bằng mã Firebase permission-denied, không nới Rules.

ID của lượt **UI mới**: journal `08r5oclmo40Qfydys09z`, product
`lV0DThh6CQja8cl6Yic9`, order `f7b9ae478f7ba9f57aceac3146731e6c136106a3`.
1kg × 50.000 + 2.500 = **52.500đ**; root stock10→9, không có variant.
Địa chỉ và shipping cũng được lưu từ UI. Store approved là precondition seed.
Không giả video/media được duyệt. Các giao dịch SDK7 nhóm và UI này là hai lớp
bằng chứng, không cộng thành số testcase duy nhất hoặc gán PASS production.

## Bảng 2 — Quy trình demo chính từ dữ liệu mới

Checklist ghi production dành cho chủ nội dung khi quyết định thực hiện; agent
chưa thực hiện các giao dịch thật này. Dùng tên thật riêng của buổi demo để tìm
đúng product mới, không mở đơn hoàn thành cũ thay cho đặt đơn.

| Bước | Vai trò | Màn hình | Thao tác chính xác | Kết quả mong đợi | Kết quả kiểm tra |
|---|---|---|---|---|---|
| 1 | Seller Chrome | + → Ghi nhật ký mùa vụ; /journal/create | Nhập tên/cây/tỉnh/vườn; ngày trong 3 tháng gần nhất đến hôm nay; Tạo Nhật Ký Mùa Vụ | Một nhật ký mới; không cần media; reload còn | PASS UI Emulator sau ND06; production chưa ghi |
| 2 | Seller | Nhật ký mới → Thêm ghi chép | Ngày từ bắt đầu đến hôm nay; tiêu đề/giai đoạn/ghi chú; bỏ video nếu chưa có; Lưu Mục Nhật Ký; thêm mục thứ hai | Timeline đúng, giữ sau reload | PASS UI một mục mới; SDK hai mục và widget đạt |
| 3 | Seller/Buyer | Menu → Chỉnh sửa nhật ký | Sửa nội dung; Lưu Thay Đổi; Riêng tư; Buyer thử link; Công khai lại nếu phù hợp | Không mất nội dung; riêng tư bị chặn | PASS UI Emulator, listener Edge bị thu hồi; production chưa đổi |
| 4 | Seller | /seller/store; /seller/shipping | Kiểm canSell, khu vực/phí/điểm nhận; chỉ lưu thay đổi thật cần thiết | Gian hàng đã duyệt không đăng ký lại | PASS UI lưu shipping Emulator từ null; store approved là precondition |
| 5 | Seller | /seller/products → tạo; /marketplace/products/create | Tên/danh mục/mô tả/đơn vị/giá/tồn/min/step; Thêm quy cách nếu cần; ảnh được phép nếu có; Đăng Bán Sản Phẩm | Một product pending; giá/tồn đúng quy cách | PASS Chrome UI tạo product mới pending; min/step/variant/lẻ qua widget/repository |
| 6 | Admin | /products → Kiểm duyệt Sản phẩm | Xác định đúng product mới; quyết định hợp lệ | Approved cùng store hoạt động mới đủ công khai | SDK Rules đạt; quyết định thật cần Admin |
| 7 | Seller | + → đăng video | Media có quyền; gắn tối đa5 product; liên kết nhật ký nếu phù hợp; chờ pipeline/duyệt thật | Video public hợp lệ, không giả approved | Widget liên kết đạt; upload/play live chưa chạy |
| 8 | Buyer Edge | Video → Xem sản phẩm (n); hoặc Chợ | Chọn từng product; hoặc tìm tên product vừa tạo | Đúng product ID; unavailable không vượt điều kiện bán | PASS Edge tìm/mở product mới ở Chợ; video liên kết mới chỉ widget |
| 9 | Buyer | Product → /cart | Chọn variant/lượng theo min/step; Thêm vào giỏ; chọn dòng; Đặt hàng | Đúng variant/lượng/giá | PASS Edge UI giỏ mới, 1kg; quy cách/lẻ qua widget/SDK |
| 10 | Buyer | /checkout | Địa chỉ thật; phương thức từng store và thanh toán form hỗ trợ; Kiểm tra tổng tiền; xem giá/phí/tổng; xác nhận | Một đơn mới; snapshot chính xác; không bỏ lỗi tồn/giá | PASS Edge UI Emulator 52.500đ; production chưa ghi |
| 11 | Seller | /seller/orders → đúng mã đơn | Xác nhận đơn hàng → Chuẩn bị hàng → Bắt đầu giao hàng | pending→confirmed→preparing→shipping | PASS Chrome UI đúng đơn mới trong Emulator |
| 12 | Seller/Buyer | Chi tiết cùng mã đơn | Seller Xác nhận đã giao hàng khi giao thật; Buyer /orders → Tôi đã nhận hàng sau nhận thật | delivered→completed; actor/timeline đúng; hai bên reload thống nhất | PASS Chrome/Edge UI cô lập, hai bên reload; chưa giao nhận thương mại thật |
| 13 | Seller | Nhật ký → Chỉnh sửa | Đã kết thúc → Lưu Thay Đổi khi mùa vụ kết thúc thật | finished; giữ ghi chép | PASS Chrome nút/radio, Edge reload finished trong Emulator |

**Báo giá:** tạo product Báo giá theo bước5–6; Buyer → Báo Giá; Seller
`/quote-requests` hoặc Đơn bán → Yêu cầu báo giá → nhập đơn giá/phí/điều kiện;
Buyer xem phiên bản mới → chấp nhận/từ chối. Chấp nhận hợp lệ tạo đơn **confirmed**
dùng chung `/orders/:id`, tiếp tục Chuẩn bị hàng; không xác nhận Seller thêm lần nữa.
Giữ snapshot giá/phí phiên bản chấp nhận, không lấy giá product mới để thay.

**Nhận tại vườn:** preparing → Sẵn sàng nhận tại vườn → ready_for_pickup →
Xác nhận đã bàn giao tại vườn → delivered → Buyer Tôi đã nhận hàng → completed.
Không ép shipping. Giao lại: shipping→delivery_failed→shipping. Trả hàng:
return_requested→returned; hoàn tồn một lần, không tuyên bố đã hoàn tiền thực.
Nhánh ngoại lệ chỉ dùng tình huống thật hoặc cô lập, không đổi đơn thật để giả lập.

## Bảng 3 — Android

| Chức năng | Rà soát | Kiểm thử | Cần xác minh điện thoại thật |
|---|---|---|---|
| Toolchain | Flutter3.44.5/Dart3.12.2; SDK36.1.0/build-tools36.1.0; Java21; Gradle9.1/AGP8.11.1/Kotlin2.2.20 | Doctor nhận toolchain/licenses; network hạn chế; thiếu Visual Studio desktop không chặn Android | Android Studio chọn workspace SDK; thiết bị authorized |
| App | com.example.toptop_flutter; minSdk24/targetSdk36; lib/main.dart | Manifest Debug offline đạt; chưa full build/run | Android>=7/API24; Run Debug thành công |
| USB API | config/local-android-usb.json; 127.0.0.1:8081; HTTP loopback Debug; Release cleartext=false | Endpoint test + script parse đạt | reverse8081; phone /health,/ready; app gọi mutation |
| Firebase/Auth | Project giữ nguyên; SHA/OAuth cần xác minh | UID Web đúng; chưa native Sign-In | Đăng nhập Google/phương thức đã cấu hình, resume giữ phiên |
| Nhật ký | ScrollView, validation, optional media | Widget trống390×844 + SDK Rules đạt | Bàn phím/Lưu/Back/nhập dấu, mất mạng/Retry, privacy qua tài khoản khác |
| Product/checkout | Min/step/variant, guards upload/session/intent | Widget/repository/SDK/API đạt | Picker/quyền, giỏ/địa chỉ/phí, đặt mới và completed |
| Permissions | Internet/location/camera; READ_MEDIA_IMAGES/VIDEO; READ_EXTERNAL_STORAGE max32; adjustResize | Manifest rà soát | Cấp/từ chối/hủy picker; Android13+ media; không crash/loading vô hạn |
| Video/lifecycle | Player/picker liên kết hiện có | Widget picker đạt | Play/audio/đổi video/background/resume; trạng thái duyệt thật |
| GPS/weather | Giữ quyền và fallback hiện có | Source/manifest; không giả tọa độ | Cấp/từ chối GPS, khu vực/khoảng cách đúng dữ liệu |
| Responsive/theme | Modal quy cách cuộn; guards dispose/session | Widget hẹp đạt | SafeArea/gesture Back/dialog/keyboard, dark/light/text scale |

Lệnh và hướng dẫn: [ANDROID_USB_RUN_CURRENT.md](ANDROID_USB_RUN_CURRENT.md).

## Bảng 4 — Vấn đề còn lại

| Vấn đề | Nguyên nhân | Ảnh hưởng demo | Điều kiện / phương án |
|---|---|---|---|
| Chưa full production/Admin UI/media | Luồng chính Chrome/Edge cô lập đã đạt; approval qua Admin client SDK, Auth login SDK; không tự ghi production/media | Không tuyên bố toàn bộ nghiệp vụ thực tế PASS | Chủ nội dung quyết định tạo dữ liệu thật/duyệt/giao nhận; giữ các bằng chứng UI tạo mới cô lập, không yêu cầu làm lại bộ test kỹ thuật |
| Báo giá/ngoại lệ chưa chạy toàn UI | Đã đạt7 nhóm SDK/Rules/API, không lặp bộ đã đạt; browser mới ưu tiên luồng trực tiếp và privacy | Không gọi toàn bộ báo giá/hủy/giao lại/trả hàng là browser PASS | Nghiệm thu UI các nhánh với tình huống hợp lệ hoặc cô lập khi cần; giữ phân biệt tầng bằng chứng |
| Focus/throttling khi tự động hóa Edge | document.hidden=true; sau focus emulation đã render Chợ; đã restore override | Những ảnh spinner/stale trước không là bằng chứng lỗi nghiệp vụ hoặc PASS | Dùng bằng chứng diagnostic mới cho đọc danh sách; chưa xác nhận đơn mới qua thao tác Edge |
| Android thật chưa chạy | ADB sandbox lỗi thư mục; cần USB/ủy quyền vật lý | Chưa xác minh Sign-In/picker/player/lifecycle/API phone | Chạy preflight host, Android Studio Debug và checklist |
| Media config còn thiếu | CLOUDINARY_* chưa được cung cấp cho USB | Chưa upload video mới từ phone | Chủ dịch vụ cung cấp cloud name/preset unsigned hợp lệ; chủ nội dung chọn media được phép; không secret |
| Video mới chờ pipeline/duyệt | Điều kiện vận hành/media/quyền thật | Không đảm bảo public ngay trong demo | Chuẩn bị tài nguyên/dịch vụ được phép; chờ trạng thái thật; không lách duyệt |
| F25 hết lịch | Admin /ads có3 chiến dịch hết hạn | Không phân phối quảng cáo hiện tại | Demo quản trị đọc; chỉ chủ chiến dịch quyết định lịch thật |
| Outbox OFF | Yêu cầu vận hành | Chưa nghiệm thu chuyển phát thông báo | Kiểm đơn/trạng thái qua API/listener; không bật delivery runner |
| Google Android OAuth | SHA chưa kiểm chứng trên thiết bị | Có thể lỗi native Sign-In | Chủ Firebase kiểm tra signing/SHA nếu lỗi; không đổi project/package |
| F01–F33 khác | Source không đổi trực tiếp; nhiều mục cần GPS/media/trao đổi thật | Không thể tuyên bố toàn app PASS | Kế thừa inventory và handoff trước, không lặp giao dịch đã đạt |

Inventory: `PROJECT_REVIEW_FUNCTIONS_CURRENT.md`; kết quả đọc/source gần nhất:
`INTEGRATION_HANDOFF_CURRENT.md`. Các ghi chú API cũ/ACL trong inventory lịch sử
đã được runtime ở đầu tài liệu này thay thế. Giới hạn chat ảnh/mute/star, coordinated
delete account, copyright worker/gallery và thực nghiệm RecSys vẫn giữ; không mở
contract/đổi thuật toán chỉ để demo hoặc tăng số test. Checkpoint trước sửa giữ tại
`NEW_DEMO_ANDROID_CHECKPOINT_20261226.md`.

Sau kiểm tra đã đóng các browser context QA và dừng đúng ba tiến trình QA do
lượt này mở (static8082, API61603, Emulator). Bằng chứng JSON/log/ảnh được giữ;
bản ghi Emulator là tạm thời, không phải dữ liệu còn trong production. Không
dừng/restart API8081, Flutter Seller/Buyer, Admin hoặc RecSys. Focus/network
override trên các tab production đã được khôi phục.
