# Bàn giao tích hợp ViFarm — 26/12/2026

Tài liệu này cập nhật kết quả sau khi host đã đạt `ACL_VERIFIED` và
`API_NEW_SOURCE_READY`. Các ghi chú “chờ ACL/API/browser” trong checkpoint cũ
không còn mô tả gate hiện tại. Phạm vi còn chưa nghiệm thu được ghi rõ dưới đây.

## Runtime và bằng chứng

| Thành phần | Kết quả xác minh |
|---|---|
| API 8081 | `/health.ok=true`, `/ready.ready=true`; revision local khớp runtime |
| Source API | `b743f32bcdc432e4219f3a0dd43ca3fcf8ed8ece2381887b0820400dacea5000` |
| Runtime ID | `0b6f26f653284dff9b3328ab3766ce30` — không restart API |
| Capability | `atomicStoreDraft=true`, `quoteActionPreimages=true` |
| Private storage | local; không sửa lại ACL/credential/ADC |
| Outbox | OFF; không chạy chuyển phát thông báo |
| Flutter Seller/Buyer | Compiler chính thức của từng phiên trả `Success`; module đang phục vụ có `showLinked` và tiêu đề bộ chọn mới |
| Admin | Reload Vite, đúng UID quản trị; mở được Reports, Ads, Campaigns, Stores, Products |

Bằng chứng mới nằm trong `.tooling/chrome-acceptance/final-*`. Các file có hậu tố
`settled`, `correct`, `reload` và ảnh chụp được ưu tiên khi lần đọc ban đầu rơi vào
lúc tải trang/chưa cập nhật semantics. DOM Flutter thiếu text không chứng minh màn
hình trắng: đã đối chiếu ảnh canvas thực tế. Đường `/store/:storeId` dùng ID gian
hàng, không dùng UID chủ sở hữu.

## A. Tổng hợp chức năng

`PASS` dưới đây chỉ áp dụng cho thao tác đã ghi rõ trong cột trình duyệt.
`PASS LOGIC` là kiểm tra kỹ thuật, không thay thế nghiệm thu toàn luồng.
`USER CHECK` dành cho thao tác thật cần chủ nội dung/quyết định nghiệp vụ.

| Phân hệ | Chức năng | Lỗi phát hiện / sửa | Kết quả trình duyệt | Trạng thái cuối |
|---|---|---|---|---|
| Phiên | Khôi phục Seller | Hiện tượng trắng ban đầu trùng thời gian khởi động debug; sau tải hiển thị đúng | Chrome: UID `occwZFk0lCSeTt2EjHOOrG8E4vG2`, hồ sơ 456, Hộp thư và các màn hình nghiệp vụ | PASS cho khôi phục phiên/hiển thị đã quan sát |
| Phiên | Khôi phục Buyer | Không kết luận lỗi từ DOM rỗng khi canvas vẫn hiển thị | Edge: UID `n0tpxji7SQb6Bq6Lla3LyGAnO9N2`, hồ sơ 12345, Hộp thư, Chợ, đơn mua | PASS cho các màn hình đã quan sát |
| Nhật ký | Tạo không media | Không bắt buộc media; kiểm tra mutation/validation được kế thừa | Chrome mở form đầy đủ, chưa lưu nội dung mới | PASS LOGIC / USER CHECK thao tác tạo thật |
| Nhật ký | Danh sách/chi tiết công khai | Không có lỗi mới được xác nhận | Chrome/Edge cùng xem “vụ a”, ID `N8ZnfkqwJcYh4ZQgE5DI` | PASS cho đọc dữ liệu hiện có |
| Nhật ký | Thêm/sửa ghi chép | JC01 đã sửa replay ACK và stale edit ở checkpoint trước | Chrome mở form thêm, danh sách có nút sửa; không lưu production | FIXED kỹ thuật / USER CHECK ghi thật |
| Nhật ký | Sửa hồ sơ/ngày/trạng thái | Giữ ngày cũ khi không đổi; ngày mới theo validation hiện hành | Chrome mở form có sẵn dữ liệu và nút lưu | PASS cho mở form; PASS LOGIC cho lưu |
| Nhật ký | Timeline | Không dựng mốc giả | Edge thấy 08/09 bắt đầu, 01/10 ngày 24, 08/12 ngày 92 | PASS cho timeline hiện có |
| Nhật ký | Quyền chủ sở hữu | Không có lỗi mới được xác nhận | Seller có thêm/sửa/menu; Buyer cùng nhật ký chỉ có xem/chia sẻ | PASS cho phân quyền UI đã quan sát |
| Nhật ký | Đổi riêng tư/thu hồi cache | Kế thừa fixtures listener, Rules Emulator; không đổi quyền nội dung thật | Chưa chuyển public/private trên production | PASS LOGIC / USER CHECK |
| Nhật ký | Liên kết video/kết thúc/xóa | Kế thừa validation, preimage, delete fence; media tùy chọn | Không phát video, đổi trạng thái hoặc xóa bản ghi thật | PASS LOGIC / USER CHECK |
| Quảng bá | Video gắn nhiều sản phẩm | PR01: trước luôn mở ID đầu tiên; đã thêm bộ chọn từng sản phẩm | Hai Web phục vụ source mới; không mở video để tạo lượt phát | FIXED qua widget; USER CHECK video thật |
| Quảng bá | Sản phẩm không còn công khai trong bộ chọn | Bộ chọn vô hiệu hóa mục mất/ẩn/chưa duyệt, lỗi tải có Retry riêng | Không đổi trạng thái sản phẩm thật để thử | PASS LOGIC qua widget/source |
| F25 | Mở danh sách quảng cáo | Không có lỗi mới | Admin `/ads`: 3 quảng cáo đều “Đã hết lịch” | PASS cho quản trị đọc |
| F25 | Form tạo chiến dịch | Không ghi quảng cáo mới | Admin mở “Tạo Quảng cáo”, kiểm tra trường và đóng “Hủy bỏ” | PASS cho mở/đóng form |
| F25 | Thống kê hiện có | Không giả định dữ liệu chưa tải bằng 0 | Sau tải: 140 impressions, 27 views, 6 clicks, CTR 4,29%; dữ liệu lịch sử | PASS cho hiển thị thống kê hiện có |
| F25 | Phân phối trong feed | active + đúng lịch + URL HTTPS; chèn sau 5 video thường | Không phát/nhấp quảng cáo; hiện không có quảng cáo đủ lịch | PASS LOGIC / USER CHECK với nội dung được phép |
| F25 | Seller tự gửi yêu cầu | Có AdBookingModel, không có UI/repository/route booking hoàn chỉnh | Không có menu Seller để gửi yêu cầu F25 | Giới hạn hiện có; không tuyên bố đã hỗ trợ |
| Gian hàng | Công khai/tìm/lọc/liên hệ | Không có lỗi mới | Edge `/store/DLY5YT6uZrFQbd4FG7iG`: hihi, đã xác minh, khu vực/điểm nhận, 3 sản phẩm, ô tìm/lọc và nút nhắn tin | PASS cho đọc/hiển thị |
| Gian hàng | Đăng ký/nháp | R04 atomic public/private đã có kiểm tra kỹ thuật | Chrome mở hồ sơ hiện có; Lưu nháp, các bước 1–4 hiển thị; không lưu/gửi | FIXED kỹ thuật / USER CHECK hồ sơ thật |
| Gian hàng | Quyền hồ sơ riêng tư | Kiểm tra trực tiếp GET API trên cùng store | Seller 200, Buyer 403, Admin 200; không ghi hoặc xuất nội dung giấy tờ | PASS phân quyền API thực tế |
| Gian hàng | Xét duyệt đúng phiên bản | Kế thừa server transaction/version guard | Admin mở danh sách và các nút quyết định; không xét duyệt hồ sơ thật | PASS LOGIC / USER CHECK quyết định thật |
| Sản phẩm | Seller/Admin/Chợ | Giữ validation, snapshot, stock guards | Chrome quản lý 5 sản phẩm; Edge Chợ 4 sản phẩm đủ điều kiện; Admin 9 bản ghi nhiều trạng thái | PASS cho danh sách đúng phạm vi quan sát |
| Sản phẩm | Giá/quy cách/số lượng | PC01/PC02 đã sửa formatter và rebind variant live | Không sửa giá/tồn kho production | FIXED qua kiểm tra kỹ thuật |
| Giao nhận | Cấu hình vận chuyển | Không thêm hãng vận chuyển giả | Chrome mở cài đặt; Edge checkout yêu cầu phương thức trước khi có tổng cuối | PASS cho form/điều kiện đã quan sát |
| Giỏ/địa chỉ | Tải lại dữ liệu có sẵn | Không chỉnh giỏ hoặc địa chỉ thật | Edge: 1 dòng, 5 kg, 250.000đ; địa chỉ mặc định xuất hiện trong checkout | PASS cho đọc/tính hiển thị hiện có |
| Checkout | Giá/phí/xác nhận/idempotence | OF07 đã sửa shippingMethodName không xác định; guards được giữ | Mở checkout, chưa bấm “Kiểm tra tổng tiền” vì bước này cũng ghi checkout quote | PASS LOGIC + SDK Emulator; USER CHECK mua thật |
| Báo giá | Danh sách/version/trạng thái | QC01 đã sửa stale offer/reject/preimage/retry | Chrome/Edge mở danh sách; ảnh Edge thấy v2 đã từ chối và đã chốt đơn | PASS cho đọc; FIXED kỹ thuật cho mutations |
| Đơn hàng | Đơn mua/đơn bán/nhóm | OF01 dùng presentation chung | Chrome ảnh danh sách có nhóm và card; Edge mở đơn mua | PASS cho hiển thị |
| Đơn hàng | Chi tiết/timeline/snapshot | OF02 không dựng thời gian, OF06 sửa overflow | Cả hai đọc cùng đơn `abde1dbfd02335671d5589c9dafe8f61f8825848`: 50.000 + 5.000 = 55.000đ, lịch sử tới completed | PASS cho đọc snapshot/lịch sử; không xác nhận giao hàng vật lý |
| Đơn hàng | Xác nhận/chuẩn bị/giao/hoàn thành | OF03 khóa thao tác/giữ intent; OF04 timeline preimage | Đơn terminal chỉ còn nút liên hệ đúng vai; không bấm trạng thái trên đơn thật | FIXED; PASS SDK Emulator, chưa PASS toàn luồng production |
| Đơn hàng | Pickup/failed/giao lại/hủy/trả | Giữ state machine, hoàn tồn đúng một lần | Không tạo ngoại lệ giả trên production | PASS LOGIC/SDK theo bằng chứng dưới; USER CHECK khi phát sinh thật |
| Liên kết | Chat/thông báo | Không đổi outbox hoặc đánh dấu đọc hội thoại | Kiểm tra nút liên hệ/đường dẫn bằng source và UI; không gửi tin/ACK | Chưa nghiệm thu chuyển phát thông báo vì Outbox OFF |

## Lỗi mới và lựa chọn giải pháp

| ID | Bằng chứng/nguyên nhân | Phương án | Quyết định/ảnh hưởng |
|---|---|---|---|
| PR01 | Upload cho chọn tối đa 5 sản phẩm; `VideoOverlay` dùng `taggedProductIds.first` nên các sản phẩm sau không mở được | Giới hạn upload còn 1; hoặc cung cấp lựa chọn trước khi mở sheet hiện có | Chọn bộ chọn khi có nhiều ID; một ID giữ cách mở trực tiếp. Không đổi dữ liệu, API, quyền hoặc checkout |

| ID | File thay đổi | Nội dung | Xác minh |
|---|---|---|---|
| PR01 | `apps/mobile-flutter/lib/features/video_feed/widgets/video_overlay.dart` | Nút mở danh sách ID đã gắn thay vì chỉ ID đầu | Hai compiler Web Success; served module có phương thức mới |
| PR01 | `apps/mobile-flutter/lib/features/products/widgets/product_bottom_sheet.dart` | Chuẩn hóa/bỏ ID trùng; bộ chọn có dữ liệu realtime, mục unavailable, Retry và đóng; tiếp tục dùng ProductBottomSheet/giỏ/báo giá hiện có | Test sản phẩm đầu unavailable nhưng chọn/mở được sản phẩm thứ hai |
| PR01 | `apps/mobile-flutter/test/linked_video_products_test.dart` | Hồi quy khả năng đi tới sản phẩm thứ hai và loại mục trùng | PASS |

Bộ mới: `final-promotion-tests.log` **2/2 đạt** (test mới và test live variant cũ),
`final-promotion-analyze.log` **No issues found**. Không sửa API/Admin ở lượt tích
hợp này nên không chạy lại các bộ không bị ảnh hưởng.

Bằng chứng kỹ thuật được kế thừa: cohort Flutter liên quan 92 test; UI fulfillment
14 test (có giao nhau, không cộng số lượng), analyzer không error/warning; Node
checkout 21, domain 8, HTTP 6. `order-fulfillment-sdk-green.log` có **3 nhóm dùng
Firestore SDK Emulator thật**: lifecycle trực tiếp, contention một người thắng,
đơn báo giá dùng cùng hoàn thành/trả hàng/snapshot/restock. Account lookup được
stub cô lập, nên đây không phải full Auth/UI E2E. Fixtures journal/Rules giữ phạm
vi đã ghi trong `JOURNAL_COMMERCE_REVIEW_CURRENT.md`, không đánh đồng với SDK order.

## B. Địa chỉ và cách mở

| Vai trò | Trình duyệt/tài khoản hiện có | Địa chỉ nên mở |
|---|---|---|
| Seller | Chrome, 456 / @456 | http://localhost:63686/#/my-farm |
| Buyer | Edge, 12345 / @hihi | http://localhost:61208/#/marketplace |
| Admin | Chrome tab Admin, Nguyen Trung Kien, role Admin | http://localhost:3000/ads |

Giữ nguyên các origin/port này để sử dụng phiên đăng nhập hiện tại. Các link dưới
đây dùng đường sau `#` của đúng vai trò; không lấy UID làm storeId.

## C. Kịch bản sử dụng và demo

Chỉ lưu nội dung/giao dịch thật mà chủ thể muốn thực hiện. Các bước chỉ đọc có thể
demo ngay; các bước ghi chưa được nghiệm thu có điều kiện trong phần D.

1. **Nhật ký:** Cá nhân → tab **Nhật ký** → mở mùa vụ. Có thể mở ngay
   `/journal/N8ZnfkqwJcYh4ZQgE5DI` ở cả hai trình duyệt để so quyền. Tạo mới bằng
   nút **+ / Đăng nội dung → Ghi nhật ký mùa vụ** (`/journal/create`). Điền tên,
   cây, khu vực, vườn/lô, ngày thật; mô tả tùy chọn → **Tạo Nhật Ký Mùa Vụ**.
   Chi tiết → **Thêm ghi chép** → ngày, tiêu đề, giai đoạn, ghi chú; link video
   ViFarm hợp lệ nếu có → **Lưu Mục Nhật Ký**. **Sửa ghi chép** để cập nhật.
   Menu ⋮ → **Chỉnh sửa nhật ký** → Công khai/Riêng tư hoặc **Đã kết thúc** →
   **Lưu Thay Đổi**. Không cần ảnh/video để tạo nội dung văn bản.
2. **Video giới thiệu sản phẩm:** Seller → quản lý sản phẩm đủ điều kiện →
   **+ / Đăng nội dung → đăng video** bằng media có quyền sử dụng → màn mô tả →
   chọn sản phẩm từ gian hàng (tối đa 5) → đăng. Buyer xem video → **Xem sản phẩm
   (n)** → chọn sản phẩm nếu nhiều → sheet quy cách/số lượng → **Thêm vào giỏ**
   hoặc **Báo Giá**. Không có hệ thống mua riêng cho video. Nếu sản phẩm bị ẩn,
   xóa hoặc chưa được duyệt, không dùng liên kết để vượt điều kiện kinh doanh.
3. **F25:** Admin → **Quảng cáo** (`/ads`) → xem 3 bản ghi/thống kê. **Sửa quảng
   cáo** mở chiến dịch hiện có; **Tạo Quảng cáo** mở form mới. Điền tên, nhà tài
   trợ, URL video HTTPS hợp lệ hoặc upload được phép, ảnh bìa tùy chọn, trang đích
   HTTPS, CTA, ngày bắt đầu/kết thúc, ưu tiên, trạng thái → **Lưu thay đổi** hoặc
   **Tạo mới** theo form. Chỉ kích hoạt khi có quyền và đúng lịch. Hiện 3 quảng
   cáo hết lịch nên không xuất hiện trong feed là đúng. Feed chèn quảng cáo đủ
   điều kiện sau mỗi 5 video thường; nút CTA mở trang đích. View ghi sau 2 giây
   phát liên tục phù hợp điều kiện player. Ngân sách là metadata, không phải
   thanh toán thực tế; không có bằng chứng CPC chi phí thực. Seller không có
   menu tự gửi booking F25. **Chiến dịch địa phương** (`/campaigns`) là cấu hình
   vùng/hashtag/trọng số riêng, không phải form quảng cáo có media.
4. **Gian hàng:** Seller `/store/register` → bước **Hình thức → Gian hàng →
   Xác minh → Kiểm tra**; **Lưu nháp** khi cần, chỉ gửi hồ sơ thật đã kiểm tra.
   Admin **Kiểm duyệt Gian hàng** (`/stores`) → đúng trạng thái hồ sơ → **Xem hồ
   sơ riêng tư** → quyết định theo hồ sơ thật. Seller xem trạng thái; gian hàng
   hiện có đã approved thì không đăng ký/xét duyệt lại. `/seller/store` có
   **Chỉnh sửa thông tin công khai**, **Cài đặt vận chuyển gian hàng**, **Xem
   Trang Gian Hàng Công Khai**. Vận chuyển `/seller/shipping`: chỉ bật phương
   thức/khu vực/phí thực sự phục vụ; có nhánh nhận tại vườn.
5. **Sản phẩm:** Seller → **Sản phẩm** (`/seller/products`) → đăng sản phẩm tại
   `/marketplace/products/create`, hoặc nút sửa trên sản phẩm hiện có. Kiểm tra
   loại giá niêm yết/báo giá, đơn vị, quy cách, giá, lượng tối thiểu/bước lượng,
   tồn kho. Admin **Kiểm duyệt Sản phẩm** (`/products`) chỉ duyệt khi đủ điều kiện.
   Buyer **Chợ** hoặc gian hàng → tìm/lọc → mở sản phẩm đủ điều kiện.
6. **Mua trực tiếp:** Buyer **Chợ → sản phẩm → quy cách/số lượng → Thêm vào giỏ**
   → biểu tượng **Giỏ hàng** (`/cart`) → **Đặt hàng** → `/checkout` → địa chỉ,
   phương thức cho từng gian hàng → **Kiểm tra tổng tiền** → xem giá/phí/tổng
   được xác nhận → xác nhận đặt hàng. Nút kiểm tra tổng tiền cũng ghi checkout
   quote, nên chưa bấm ở lượt đọc an toàn này. Không suy tổng chưa có phí thành 0.
7. **Báo giá:** Buyer chọn sản phẩm cần báo giá → **Báo Giá** → Seller mở
   `/seller/orders`, tab **Yêu cầu báo giá** hoặc `/quote-requests` → phản hồi
   bằng đơn giá/phí/điều kiện thật. Buyer `/quote-requests` xem đúng phiên bản →
   chấp nhận/từ chối. Nếu sửa offer, phải xem lại phiên bản mới; không chấp nhận
   bản stale. Chấp nhận tạo đơn confirmed dùng chung đơn mua/đơn bán; không cần
   xác nhận Seller thêm lần nữa như đơn trực tiếp mới.
8. **Giao/hoàn thành:** Seller **Đơn bán → Chi tiết / Theo dõi** → **Xác nhận
   đơn hàng** (đơn trực tiếp đang chờ) → **Chuẩn bị hàng → Bắt đầu giao hàng →
   Xác nhận đã giao hàng** khi giao thật. Buyer **Cá nhân → Đơn mua của tôi /
   Theo dõi đơn hàng** (`/orders`) → đơn delivered → **Tôi đã nhận hàng** khi
   đã nhận/kiểm tra → completed. Nhận tại vườn dùng **Sẵn sàng nhận tại vườn →
   Xác nhận đã bàn giao tại vườn**, rồi Buyer xác nhận. Các mốc hiển thị từ lịch
   sử đã lưu; không có tài xế/GPS/mã vận đơn giả.

### State machine hiện tại

```mermaid
stateDiagram-v2
  [*] --> pending_seller_confirmation: Mua trực tiếp
  [*] --> confirmed: Chấp nhận báo giá
  pending_seller_confirmation --> confirmed: Seller
  confirmed --> preparing: Seller
  preparing --> shipping: Giao hàng
  preparing --> ready_for_pickup: Nhận tại vườn
  ready_for_pickup --> delivered: Seller bàn giao
  shipping --> delivered: Seller giao thành công
  shipping --> delivery_failed: Seller
  delivery_failed --> shipping: Seller giao lại
  delivered --> completed: Buyer nhận hàng
  shipping --> return_requested
  delivery_failed --> return_requested
  delivered --> return_requested
  return_requested --> returned: Seller nhận lại
  confirmed --> cancelled
  preparing --> cancelled
  pending_seller_confirmation --> cancelled
  ready_for_pickup --> cancelled
```

`completed/cancelled/returned` là terminal. API giữ nhánh legacy hợp lệ
`confirmed → shipping` và trạng thái chờ Buyer cũ; UI mới hướng dẫn chuẩn bị
trước khi giao. Không phát sinh state database mới, không giả định đã hoàn tiền.

## D. Những thao tác thật còn cần chủ sở hữu

Không làm lại giao dịch đã nghiệm thu nếu không có nhu cầu nghiệp vụ hoặc bằng
chứng mới. Các kiểm tra kỹ thuật và đọc production ở phần A đã được thực hiện.

| STT | Chức năng | Tài khoản/màn hình | Thao tác cần thực hiện khi phù hợp | Kết quả mong đợi |
|---|---|---|---|---|
| 1 | Nội dung nhật ký thật | Chủ mùa vụ, `/journal/create` | Tạo mùa vụ thực tế không media nếu chưa có bằng chứng ghi trên bản mới; reload | Một nhật ký đúng nội dung, không bắt buộc media |
| 2 | Ghi chép/sửa | Chủ nhật ký, chi tiết | Thêm công việc thật, sửa nội dung thật cần đổi, reload | Không mất nội dung/attachments; đúng ngày/thứ tự |
| 3 | Riêng tư | Chủ nhật ký và tài khoản còn lại | Đổi riêng tư với nội dung được phép; bên kia reload/direct link; chỉ công khai lại nếu muốn | Không xem được private; không hiển thị lại từ cache |
| 4 | Video/kết thúc | Chủ nội dung | Liên kết video hiện có đúng quyền; chỉ chọn Đã kết thúc khi mùa vụ xong | Link hợp lệ; trạng thái lưu sau reload |
| 5 | Xóa liên quan | Chủ nội dung muốn xóa thật | Chỉ xóa entry/journal thực sự cần bỏ; không xóa để diễn thử | Xử lý liên kết đúng; stale edit không phục hồi dữ liệu đã xóa |
| 6 | Quảng bá video | Seller/Buyer, nội dung video thật | Gắn các sản phẩm đủ điều kiện, xem video, chọn sản phẩm thứ hai nếu có | Chọn đúng sản phẩm; tiếp tục giỏ/báo giá chung |
| 7 | F25 | Admin `/ads` | Dùng media/URL được phép, điều chỉnh lịch hoặc tạo chiến dịch thật; kích hoạt khi có quyền | Chỉ hiện trong lịch active, CTA đúng đích; không tự tạo số liệu |
| 8 | Hồ sơ gian hàng | Người đăng ký/Admin | Chỉ lưu/gửi/bổ sung/duyệt hồ sơ thật còn cần xử lý | Public/private đồng bộ, stale version bị từ chối; Buyer không xem giấy tờ |
| 9 | Sản phẩm/vận chuyển | Seller/Admin | Chỉ lưu giá/tồn/quy cách/phí và duyệt thay đổi kinh doanh thật | Buyer thấy sản phẩm và phương thức hợp lệ; dữ liệu cũ trong đơn giữ nguyên |
| 10 | Đơn mua thật | Buyer `/cart` → `/checkout` | Xác nhận giá/phí/địa chỉ khi thực sự mua | Một đơn hợp lệ, stock/cart đúng; reload không tạo đơn lại |
| 11 | Báo giá thật | Buyer/Seller `/quote-requests` | Yêu cầu/phản hồi với giá/phí thật; Buyer xử lý phiên bản đã xem | Chấp nhận tạo một đơn dùng chung hệ thống; từ chối không tạo đơn |
| 12 | Thực hiện giao nhận | Seller `/seller/orders`, Buyer `/orders` | Bấm theo tình trạng hàng thực tế và các bước phần C.8 | Seller không xác nhận thay Buyer; delivered rồi Buyer completed |
| 13 | Ngoại lệ | Các bên của đơn thật | Chỉ hủy/failed/giao lại/return khi phát sinh thực tế; không dựng sự cố | Transition đúng quyền, stock hoàn một lần ở nhánh hợp lệ |

## E. Giới hạn còn lại

- **Chưa PASS toàn luồng production mới:** không tạo đơn, xác nhận giao/nhận,
  duyệt hồ sơ, upload/phát media hoặc thay quyền nội dung thật trong lượt này.
  Lifecycle và contention có bằng chứng môi trường cô lập, không phải giao hàng
  vật lý. Dữ liệu đơn lịch sử đọc được không chứng minh đã giao thật.
- **Dữ liệu cũ có TEST:** danh sách Admin/Seller, quote và ghi chú một số đơn đã
  chứa TEST trước lượt tích hợp này. Không tự xóa/sửa/che dữ liệu; chủ sở hữu cần
  quyết định cách xử lý trước khi quay nếu muốn giao diện không có những chữ đó.
- **F25:** cả 3 quảng cáo hiện hết lịch; cần quyết định Admin và media có quyền
  để demo phân phối mới. Seller self-service booking chưa triển khai; không thêm
  hệ thống trả phí/đấu giá ngoài phạm vi.
- **Thông báo:** Outbox OFF theo yêu cầu; không tuyên bố đã nghiệm thu chuyển phát
  sự kiện mới. Liên hệ/chat không được mở rồi gửi/đánh dấu đọc chỉ để thử.
- **Journal writers cũ:** Rules chưa ép mọi writer tăng mutationRevision; phạm vi
  bảo vệ client/repository mới không phải bảo đảm với mọi writer cũ. Không sửa
  Rules chưa được duyệt. Tạo mới dùng ID ổn định/reconcile, không tuyên bố atomic
  create-if-absent toàn hệ thống. Xóa vượt giới hạn 500 writes chặn an toàn.
- **Khởi động debug:** tải lại toàn bộ Flutter debug có giai đoạn tải module và
  khôi phục `/session`; xác minh sau tải, không dùng một screenshot sớm làm kết
  luận. Không ghi nhận lỗi trắng kéo dài sau khi các phiên đã ổn định trong lượt
  kiểm tra này. Không có cam kết hiệu năng release từ phiên debug.
- **Console debug đã phân loại:** `final-Buyer-marketplace-exceptions.json`
  ghi `TypeError ... removeChild` tại `main.dart.js:71`, được gọi từ DWDS
  `initializeConnection`. Đọc trực tiếp bootstrap xác nhận listener
  `dart-app-ready` gỡ loader/styleSheet không kiểm tra parent còn tồn tại, nên
  phát event lần nữa gây lỗi. Đây là bootstrap do Flutter SDK sinh, không phải
  source nghiệp vụ ViFarm; sau lỗi Chợ vẫn hiển thị đủ sản phẩm và đúng UID.
  Không sửa vendor SDK hay vá riêng trình duyệt để che lỗi; không tuyên bố
  console hoàn toàn sạch. Đây không phải bằng chứng giao dịch bị lỗi.

Đã bỏ chặn Cloudinary tạm dùng khi kiểm tra và tắt focus emulation trên cả ba
target. Màn hình cuối: Seller nhật ký “vụ a”, Buyer Chợ, Admin Quảng cáo. Không
để công cụ kiểm tra vô hiệu hóa media cho lượt sử dụng tiếp theo.

Không sửa báo cáo đồ án, Rules/IAM, thuật toán nghiên cứu, không build APK,
không commit/push. Giữ nguyên API/Admin/RecSys; chỉ nạp source Flutter hiện tại.
