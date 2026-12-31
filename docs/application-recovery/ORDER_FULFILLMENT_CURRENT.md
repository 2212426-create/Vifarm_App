# Hoàn thiện giao dịch đến giao nhận — 2026-12-26

> Cập nhật sau checkpoint: API đúng revision đã Ready; Chrome/Edge đã mở danh
> sách và chi tiết cùng đơn, đối chiếu snapshot/timeline thực lưu. Kết quả browser
> và hướng dẫn cuối ở [INTEGRATION_HANDOFF_CURRENT.md](INTEGRATION_HANDOFF_CURRENT.md).
> Giao dịch mới vẫn cần điều kiện nghiệp vụ thật; không coi việc đọc đơn cũ là E2E.

Không sửa nhật ký, Rules, thanh toán, carrier integration hoặc state machine hiện có.
Các sửa đổi journal/commerce trước đó được giữ nguyên. API hiện còn source cũ;
chưa kiểm thử browser cùng source mới, chưa có quyền ghi giao dịch production.

## Rà soát trước sửa

| Chức năng | Hiện trạng | Lỗi/thiếu sót | Nguyên nhân | Phương án | File |
|---|---|---|---|---|---|
| OF01: Đơn mua/đơn bán | Hai màn hình riêng, dùng cùng order repository | Seller không lọc theo giai đoạn; card thiếu thông tin snapshot, trạng thái delivered chưa rõ chờ Buyer | Presentation trùng nhưng không đồng nhất | Shared group/label/card, giữ route/provider và quote tab | orders_screen.dart; seller_orders_screen.dart; order presentation/widgets |
| OF02: Timeline/chi tiết | Có shipmentTimeline thật | Event thường mô tả chung; timestamp0 thành1970; thiếu mã đầy đủ/quy cách/nguồn cập nhật rõ ràng | Render thời gian/status trực tiếp, chưa xử lý thiếu dữ liệu | Render status của event đã có + timestamp thật hoặc missing; không thêm event | order_detail_screen.dart; order presentation/widgets |
| OF03: Thao tác trạng thái | Policy đúng vai trò, API idempotent | Cancel dialog chưa khóa ngay, dùng widget.order sau await; thiếu kiểm tra phiên ở feedback UI | Async intent không cố định trước dialog | Shared status action widget, capture order/UID/version, lock và kiểm phiên | order_detail_screen.dart; order action widget |
| OF04: Version/timeline API | updatedAt=now(), arrayUnion history | Hai bước cùng millisecond có thể cùng version; chu kỳ shipping/failed/shipping có thể mất mốc trùng arrayUnion | Chỉ dùng clock làm preimage; arrayUnion loại mốc giống hệt nhau | Client mới gửi expectedTimelineLength, API kiểm trong transaction và nối array; timestamp giữ thời gian thật | service.cjs; order_repository.dart; checkout-money.test.cjs |
| OF05: Legacy thiếu status | Model tự giả định confirmed khi đọc | Dữ liệu thiếu trạng thái được trình bày là đã xác nhận | Fallback đọc thành trạng thái nghiệp vụ thật | Đọc thiếu status thành giá trị rỗng chỉ ở presentation; không ghi state mới | order_model.dart; presentation test |
| OF06: Responsive chi tiết | Row phương thức giao hàng có Text không bị ràng chiều rộng | Widget test320px sáng/tối tái hiện RenderFlex overflow181px | Text non-flex trong Row | Expanded cho nhãn phương thức, giữ nguyên text thật | order_detail_screen.dart; order_fulfillment_ui_test.dart |
| OF07: Checkout/Firestore SDK | API chấp nhận method thiếu name trong khi Flutter có fallback catalogue | Firestore thật từ chối undefined trong shippingMethodName | Backend không chuẩn hóa name tương ứng frontend; test double không có Firestore serialization validation | Dùng đúng tên catalogue hiện có khi ID đã biết; unknown unnamed method lỗi shipping trước ghi; không default phí/ETA, không ignoreUndefined | service.cjs; checkout-money.test.cjs; order-fulfillment-emulator.cjs |

## Lựa chọn và tương thích

- Presentation dùng chung vì cùng snapshot/order contract; không viết lại hệ thống
  checkout, quote, inventory, receipt hoặc repository. Không dựng hệ thống đơn báo giá riêng.
- Không bỏ preimage/receipt validation để legacy order có vẻ xử lý được.
- Không sửa giá, item/variant, phí, địa chỉ đã chốt khi thay đổi trạng thái.
- Không tự điền timestamp, tracking, carrier, driver, GPS hoặc kết quả hoàn tiền.
- Giữ nhánh confirmed→shipping vốn đã được contract cho phép; giao diện ưu tiên
  luồng chuẩn bị hàng trước và không hiển thị nút nhảy bước này tại confirmed.
  Không tự loại bỏ transition hợp lệ của client cũ ở API; phân biệt giới hạn này
  với việc tuyên bố mọi client đều bắt buộc qua preparing.
- OF04 không thay timestamp thành logical clock. Request thêm optional
  expectedTimelineLength, không thêm field database/state. Old client không gửi vẫn
  giữ contract cũ; cần reload để có guard bổ sung. Receipt fingerprint chỉ thêm
  preimage khi input có field mới, nên replay request cũ giữ hash cũ.
  Nối array trong transaction giữ đủ các bước cùng millisecond, không dựng mốc bù.
- Phí thiếu không hiển thị0 như đã được xác nhận. Thiếu status không gán confirmed.
- Nạp API mới và sửa ACL host là gate tích hợp; không mở browser để kết luận trên API cũ.

## Các phần đã triển khai

| ID | Thay đổi | Bằng chứng / giới hạn |
|---|---|---|
| OF01 | OrdersScreen và SellerOrdersScreen dùng chung OrderList/OrderSummaryCard, nhóm trạng thái theo dữ liệu sẵn có; giữ tab báo giá Seller, route và provider | Bộ render Buyer/Seller320/1024 sáng/tối đạt; bộ lọc đọc chỉ đơn đúng vai trò, delivered ở nhóm chờ Buyer |
| OF01 | Card có tên bên giao dịch, thời gian đặt, ảnh snapshot có fallback lỗi, tên/quy cách/đơn giá/lượng/thành tiền/tổng; nút chi tiết và hành động chính có quyền | Không đọc giá/sản phẩm hiện tại để thay snapshot; không cần ảnh trong fixtures |
| OF02 | Chi tiết có mã đầy đủ, thời gian thực/missing, quy cách, người nhận từ snapshot nếu có, ghi chú/điều kiện cũ, phí thiếu không giả0 | Dữ liệu thiếu không tạo thời gian1970 hoặc trạng thái confirmed; không sửa hồ sơ cũ |
| OF02 | OrderTimeline chỉ render shipmentTimeline đã lưu, nhãn theo status event, actor nếu có; completed là một mốc Buyer nhận hàng/hoàn thành | Không tạo created/confirmed/shipping events còn thiếu; không giả GPS/carrier/tracking/refund |
| OF03 | OrderStatusActions dùng chung danh sách/chi tiết; owner/UID/policy kiểm lại khi bấm, lock trước dialog, giữ order/version/count ban đầu | Widget double tap, snapshot đổi khi mở dialog, UID đổi, quyền Buyer/Seller/pickup/terminal được kiểm |
| OF03 | Giao diện mới dẫn Seller confirmed→preparing; Seller delivered chờ Buyer; nút xác nhận giao/bàn giao/nhận/trả có mô tả rõ tác động thật | Backend giữ nhánh tương thích confirmed→shipping cho non-pickup; không gọi đó là ràng buộc mới với mọi client |
| OF04 | API kiểm optional expectedTimelineLength trong transaction, request fingerprint gắn preimage nếu có; repository giữ/coalesce request theo cả timestamp và history count | Không thêm state/field database, giữ request cũ; client cũ không gửi count chưa có guard bổ sung |
| OF04 | API nối nguyên array history bên trong transaction thay arrayUnion, giữ now() thực cho timestamp | Hai lần shipping thật có timestamp giống nhau vẫn là hai mốc; retry receipt không append thêm |
| OF05 | fromMap thiếu status trả rỗng chỉ cho presentation; phí thiếu được đánh dấu chưa xác nhận | Không ghi trạng thái rỗng mới vào DB; không bật thao tác cho record thiếu trạng thái |

## Sơ đồ trạng thái thực tế

```mermaid
stateDiagram-v2
    [*] --> pending_seller_confirmation: Mua trực tiếp
    [*] --> confirmed: Chấp nhận đúng báo giá
    pending_seller_confirmation --> confirmed: Seller xác nhận
    confirmed --> preparing: Seller chuẩn bị
    preparing --> shipping: Seller giao hàng
    preparing --> ready_for_pickup: Nhận tại vườn
    ready_for_pickup --> delivered: Seller bàn giao thật
    shipping --> delivered: Seller giao thành công thật
    delivered --> completed: Buyer xác nhận nhận hàng
    shipping --> delivery_failed: Seller báo giao thất bại
    delivery_failed --> shipping: Seller giao lại
    shipping --> return_requested: Buyer hoặc Seller
    delivered --> return_requested: Buyer hoặc Seller
    delivery_failed --> return_requested: Buyer hoặc Seller
    return_requested --> returned: Seller nhận lại hàng thật
    pending_seller_confirmation --> cancelled: Buyer hoặc Seller
    confirmed --> cancelled: Buyer hoặc Seller
    preparing --> cancelled: Buyer hoặc Seller
    ready_for_pickup --> cancelled: Buyer hoặc Seller
    pending_buyer_confirmation --> cancelled: Nhánh legacy có trong policy
    confirmed --> shipping: API non-pickup tương thích cũ, UI mới không hiện nút nhảy
    completed --> [*]
    returned --> [*]
    cancelled --> [*]
```

Đây là hợp của các nhánh; pickup không đi qua shipping/failed. completed chỉ từ
delivered và chỉ Buyer; Seller không xác nhận thay Buyer. returned chỉ từ yêu cầu
trả và Seller nhận lại. Không có state/phương thức hoàn tiền thực tế được bổ sung.
Same-status replay không tạo thêm bước nghiệp vụ hoặc hoàn tồn kho.

## Checklist cuối — chỉ thao tác thật còn thiếu nghiệm thu

Không tạo lại đơn/báo giá đã nghiệm thu. Chỉ áp dụng với giao dịch thật mà chủ thể
muốn thực hiện hoặc nhánh chưa có bằng chứng. Mỗi cập nhật đòi hỏi điều kiện thực tế
tương ứng, không bấm giao thành công/hoàn thành để diễn thử một đơn chưa giao.

| STT | Vai trò | Màn hình | Thao tác | Kết quả cần thấy |
|---|---|---|---|---|
| 1 | Buyer Edge | Chợ → sản phẩm → giỏ | Với nhu cầu mua thật, chọn đúng quy cách/lượng; kiểm tra địa chỉ/phương thức/phí/tổng trước xác nhận | Một lần đặt tạo đúng đơn cho từng Seller, snapshot chốt đúng, cart/stock đúng; chỉ thực hiện nếu được phép giao dịch |
| 2 | Seller Chrome | Quản lý → Đơn bán → Chờ xác nhận | Mở đúng đơn thật mới, kiểm tra rồi Xác nhận | Chuyển confirmed, Buyer thấy cập nhật; đơn báo giá đã confirmed không cần bước này |
| 3 | Seller Chrome | Chi tiết đơn confirmed | Chuẩn bị hàng khi thực sự bắt đầu xử lý | preparing; giá/địa chỉ/sản phẩm đã chốt giữ nguyên |
| 4 | Seller Chrome | Đơn đã chuẩn bị | Nếu giao hàng, bấm Bắt đầu giao khi thực sự giao; nếu pickup, bấm Sẵn sàng nhận tại vườn | shipping hoặc ready_for_pickup theo phương thức, không có carrier/GPS giả |
| 5 | Seller Chrome | Đơn đang giao hoặc chờ nhận tại vườn | Chỉ xác nhận Đã giao/Bàn giao khi đã giao thực tế | delivered; nhóm chờ người mua xác nhận, chưa completed |
| 6 | Buyer Edge | Đơn mua → Chờ xác nhận nhận hàng | Nhận/kiểm tra hàng thật, bấm Tôi đã nhận hàng và xác nhận | completed một lần; Seller không có nút này, timeline giữ đúng actor/thời gian |
| 7 | Buyer/Seller | Báo giá thật → đơn liên kết | Khi có nhu cầu thương lượng thật, xác nhận đúng version/giá/phí/tổng; tiếp tục từ preparing | Đơn dùng cùng màn hình và lifecycle; không tạo hệ thống quote-order riêng |
| 8 | Buyer/Seller | Đơn thật còn hủy được | Chỉ hủy khi thật sự cần và đồng ý xác nhận | cancelled, hoàn đúng tồn kho đã giữ một lần, không tạo refund giả |
| 9 | Seller | Đơn thực tế giao thất bại | Ghi failed; giao lại khi thực sự giao lại hoặc xử lý yêu cầu trả theo contract | Không tự completed/restock ở failed; timeline giữ đủ từng lần giao |
| 10 | Buyer/Seller | Yêu cầu trả hàng thật | Gửi yêu cầu đúng tình huống; Seller chỉ nhận lại khi đã có hàng thực tế | returned, hoàn stock một lần; không tuyên bố tiền đã hoàn |

## Giới hạn vận hành vẫn còn

- Chưa có output host sửa ACL/nạp API. Không restart sandbox để chiếm quyền host,
  đổi ADC/ACL cha hoặc bật Outbox. Browser integration A/B/C đang NOT RUN cho source này.
- Thông báo in-app chuyển phát còn chờ scope phù hợp được duyệt. Order snapshot
  realtime và thông báo chuyển phát là hai bằng chứng khác nhau, không đánh đồng.
- Mã tracking chỉ hiển thị nếu có trong dữ liệu; không tạo tracking/driver/location.
- Unknown/malformed legacy order hoặc thiếu reservation receipt vẫn chặn xử lý;
  cần đối soát được phép, không bỏ qua quyền/preconditions để bấm nút thành công.
- Không thay nội dung snapshot của đơn khi sản phẩm/gian hàng về sau thay đổi.
- Sửa date/version/SDK logic không chứng nhận giao hàng thật. Giao nhận và xác nhận
  cuối cùng cần chủ thể thực hiện đúng sự kiện thực tế.

## Kết quả kỹ thuật cuối của lượt này

- Nhóm Flutter regression ban đầu: 92 bài không ẩn đạt, gồm UI Buyer/Seller,
  transaction integrity, commerce, ranh giới UID và notification order target.
- File UI chuyên sâu cuối: 14/14 đạt. Có phần trùng nhóm trên, không cộng số lượt
  chạy thành số ca nghiệm thu riêng. Lỗi overflow181px ở320 sáng/tối được tái hiện
  trong log red, đã sửa Expanded và kiểm tra lại xanh.
- Analyzer toàn lib/test cuối: exit0, 0 error, 0 warning, 321 info.
- API: 21/21 checkout-money, 8/8 domain, 6/6 HTTP đạt. Một fixture lifecycle cũ dùng
  ID delivery không có tên; đã chuyển về seller_delivery đúng catalogue ứng dụng.
  Không sửa state machine hoặc bỏ assertion quyền/stock để làm bài test đạt.
- Web build main.dart cuối: exit0, build/source-review-web,101.7 giây; Wasm dry-run
  thành công. Đây là compile check, không phải bundle đã nạp vào Seller/Buyer.

### Firestore SDK Emulator thật

Đã dùng JAR cache1.22.0 và Java hiện có, không download/cài dependency. Khởi chạy
Firestore riêng ở loopback8217, project demo-vifarm-fulfillment; không dùng ADC,
không tạo Auth accounts hoặc dùng project production, không gọi API8081/RTDB runner.
Auth lookup là stub có ghi rõ, còn đọc/ghi/transaction/retry là Firebase Admin SDK
với Firestore Emulator thật. Không coi đó là nghiệm thu Auth hoặc browser.

Lượt đầu phát hiện OF07: Firestore từ chối shippingMethodName=undefined trong config
thiếu name, trong khi Flutter cho fallback catalogue. Đã sửa tại API, không bật
ignoreUndefinedProperties. Lượt sau cả3 nhóm đạt:

1. Direct lifecycle, stale intent và2 lần shipping trong cùng clock được giữ đủ;
   retry cùng receipt không tạo thêm lịch sử hoặc reserve.
2. Tranh chấp Seller xác nhận và Buyer hủy trên cùng snapshot: SDK retry làm đúng
   một intent commit; bên kia nhận order-version; tồn kho đúng kết quả thắng.
3. Đơn báo giá dùng cùng API đến completed hoặc returned; snapshot bất biến sau
   thay đổi listing, hoàn tồn kho đúng một lần.

Sau kiểm tra chỉ dừng đúng process Emulator do lượt này tạo; loopback8217 được
kiểm tra đã đóng. API8081/RecSys/browser/Outbox không được restart hoặc thay đổi.
Bằng chứng:

- `.tooling/chrome-acceptance/order-fulfillment-sdk-green.log`
- `.tooling/chrome-acceptance/order-fulfillment-detail-green.jsonl`
- `.tooling/chrome-acceptance/order-fulfillment-regression.jsonl`
- `.tooling/chrome-acceptance/order-fulfillment-analyzer-green.log`
- `.tooling/chrome-acceptance/order-fulfillment-web-final.log`

Source API cần nạp hiện tại:
`b743f32bcdc432e4219f3a0dd43ca3fcf8ed8ece2381887b0820400dacea5000`.
Health cuối vẫn revision75d2…/runtime670fd…/Outbox=false. Chưa có output host áp dụng
ACL và nạp API mới. Kịch bản browser A/B/C: **NOT RUN cho bản source này**, không gán
PASS/FAIL ứng dụng hoặc chuyển các lượt đọc an toàn sang người dùng.

Lệnh host đã chuẩn bị vẫn dùng script repair cố định target và đọc revision source
hiện tại, không hardcode hash cũ:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\repair_vifarm_private_storage_acl.ps1 -Apply -RestartApi
```

Chờ host KIN\kaito gửi ACL_VERIFIED/API_NEW_SOURCE_READY. Không cần chạy lại configure,
I/O giấy tờ hoặc giao dịch nghiệm thu cũ để nạp revision này. Scope thông báo cũ không
khớp hash mới; không tự sửa scope/hash hoặc chạy chuyển phát.

Sau gate API, cần nạp lại Web và reload cùng origin để khởi tạo các provider/repository
mới (kiểu khóa request đã thêm history count). Không dùng hot-reload ACK hoặc các
instance còn giữ state cũ làm bằng chứng nghiệm thu; phải đọc lại UID, màn hình,
điều hướng và dữ liệu sau reload. Không xóa cache toàn cục/đăng xuất để làm bước này.
