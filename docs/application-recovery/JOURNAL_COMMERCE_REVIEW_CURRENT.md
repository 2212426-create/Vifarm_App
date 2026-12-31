# Rà soát chuyên sâu nhật ký và mua bán — 2026-12-26

> Cập nhật sau checkpoint: gate ACL/API đã đóng thành công; đã kiểm tra browser
> source mới và quyền hồ sơ riêng tư 200/403/200. Xem kết quả và giới hạn còn lại
> ở [INTEGRATION_HANDOFF_CURRENT.md](INTEGRATION_HANDOFF_CURRENT.md).

Đối chiếu F13–F20/F22 và các contract hiện có. Kế thừa sửa đổi R02/R04 của
PROJECT_REVIEW_CURRENT.md; không coi kết quả fixture là nghiệm thu production.
API8081 vẫn đang revision cũ khi bắt đầu lượt này; host chưa gửi kết quả sửa ACL.
Không mở lại trình duyệt trước khi source và kỹ thuật sẵn sàng, API mới được xác nhận.

## Danh sách trước sửa

| ID | Phân hệ | Chức năng | Lỗi cụ thể | Bằng chứng | Nguyên nhân gốc | Ảnh hưởng | Ưu tiên |
|---|---|---|---|---|---|---|---|
| JC01 | Nhật ký | Retry sửa nhật ký/ghi chép | Commit thành công nhưng ACK lỗi: lần thử lại so với baseline cũ và báo conflict dù đúng nội dung đích đã lưu | updateJournal/updateJournalEntry kiểm expected, không kiểm desired trước | Chưa tách replay cùng intent khỏi stale edit khác nội dung | Người dùng có thể được báo chưa lưu sau khi đã lưu; parent revision không cần tăng khi replay | P1 lỗi source |
| QC01 | Báo giá | Gửi offer/từ chối và Retry | Form mở trước phiên bản mới vẫn có thể ghi offer/từ chối; mỗi retry từ chối tạo requestId mới | submitQuoteOffer đọc live rồi tăng version; rejectQuote API không có preimage; widget không chụp version lúc mở form | Decision chưa gắn snapshot người dùng đã xem; thiếu khóa intent ở client | Thương lượng/đóng nhầm revision, báo lỗi sau ACK không chắc chắn | P1 lỗi contract |
| PC01 | Sản phẩm | Chọn số lượng thập phân | 0.25 hiển thị 0.3 vì toStringAsFixed(1) ở detail và bottom sheet | Hai widget số lượng | Định dạng tách khỏi độ chính xác quantityStep | Người mua thấy số lượng khác lượng thực đưa vào giỏ/báo giá | P1 lỗi UI/nghiệp vụ |
| PC02 | Sản phẩm | Quy cách trong bottom sheet khi dữ liệu realtime đổi | Đối tượng variant cũ được giữ nguyên, không cập nhật giá/stock hoặc gỡ khi danh sách quy cách mất | _selectedVariant chỉ được gán khi null; detail screen đã rebind theo ID mỗi snapshot | State giữ object thay vì giải lại lựa chọn từ snapshot hiện tại | Hiển thị giá cũ/chọn quy cách đã mất; checkout vẫn kiểm live nhưng UI không nhất quán | P1 lỗi source |
| ENV01 | Host | Nạp API mới | ACL kho có ACE đọc nhóm sandbox ngoài trust list | ACL/SID thực tế, tài liệu PRIVATE_STORAGE_ACL_RECOVERY | Cấu hình môi trường lệch policy; launcher từ chối đúng | Chặn tích hợp source mới, API cũ vẫn còn | BLOCKED môi trường |

## So sánh phương án

| ID | Phương án | Ưu điểm | Nhược điểm/rủi ro | Chọn | Lý do |
|---|---|---|---|---|---|
| JC01 | So sánh exact desired mutable fields trước expected / bỏ expected / tạo receipt mới | Replay không ghi thêm / ít code / provenance mạnh hơn | Cần so đủ trường / mất chống stale / thêm schema và Rules | Exact desired trong transaction | Giữ ownership/validation, không đổi schema hay bảo mật |
| QC01 | Preimage version/status + khóa requestId / luôn dùng revision mới nhất | Gắn quyết định với bản đã xem, không ghi lặp / ít sửa | Cần cập nhật UI/API và gate capability / đóng nhầm offer | Preimage và khóa intent | Giữ state machine, kiểm tra lại trong transaction; API cũ phải fail closed |
| PC01 | Dùng formatter số lượng chung / ép 1 chữ số / đổi quantityStep | Đồng nhất giữa giỏ và sản phẩm / đơn giản / dễ hiển thị | Cần giữ chống nhiễu float / hiển thị sai / đổi nghiệp vụ | Formatter dùng chung | Không thay quantity hay giá |
| PC02 | Rebind theo variantId từ snapshot như detail / giữ object cũ / reload cả ứng dụng | Giá/stock đúng stream hiện tại / ít code / bỏ state cũ | Quy cách mất cần chọn lại theo UI hiện có / dữ liệu cũ / mất trạng thái ứng dụng | Rebind theo ID | Dùng lại hành vi đã có ở detail, không sửa dữ liệu hay Rules |

## Phạm vi đã đọc và giới hạn thiết kế

- Nhật ký: model, date/write contract, create/edit/detail/entry forms, repository,
  stream privacy/UID, video-parent fence, Rules journals/entries và test liên quan.
  Parent có startDate/status, chưa có endDate hoặc ảnh đại diện mùa vụ; ghi chép có
  attachedImageUrls và optional video link. Không tự tạo upload media riêng cho nhật ký.
- Gian hàng: draft public/private, API submit/review/operating status, preimage và
  version, tài liệu riêng tư, form chủ sở hữu, UI staff và shipping configuration.
  R04 đã có trong source, chưa nghiệm thu API mới khi runtime cũ còn hoạt động.
- Mua bán: product model/editor/repository, min/step/stock/variants, cart validation,
  checkout quote, receipt/order generation, quote versions/reject, order state machine,
  restock, ownership và Rules/API boundaries. Không sửa state machine hợp lệ.
- Phạm vi quá 500 write của xóa nhật ký đang chặn trước commit, chưa có trusted bulk
  cleanup; giữ giới hạn an toàn, không chia batch gây xóa một phần.
- Sự kiện giao dịch tạo outbox không đồng nghĩa được chuyển phát. Outbox vẫn OFF;
  scope cũ không được tự cập nhật cho source revision mới.

Danh sách xác minh và kết quả sẽ cập nhật sau sửa. Không thực hiện ghi production,
quyết định Admin, upload/phát media hoặc thay Rules trong lượt rà soát này.

QC01 còn gồm modal Buyer: callback cũ lấy widget.quote.latestVersion ở thời điểm
bấm, khác snapshot lúc mở hộp. Đã cố định snapshot/version trong modal, hiển thị
phiên bản/số lượng/phí/tổng để người dùng xác nhận đúng điều kiện đã xem.

## Các thay đổi đã triển khai

| ID | File | Nội dung | Xác minh |
|---|---|---|---|
| JC01 | `journal_repository.dart`; `journal_mutation_contract_test.dart` | Đối chiếu exact desired fields trong transaction trước khi báo stale; giữ owner/date validation; Retry không tăng fence hay đổi postDate | Hai ca Retry mới đạt; stale edit khác nội dung vẫn bị từ chối, bộ mutation/read visibility đạt |
| QC01 | `quote_repository.dart`; `quote_card_widget.dart` | Offer nhận expectedVersion chụp khi mở form; exact replay không append version/gửi lại chat notice. Reject giữ requestId theo UID/quote/version/status/reason và coalesce in-flight, kiểm capability API. Buyer modal giữ bản đã xem | Test repository stale/replay/UID/API cũ và widget đổi realtime v2→v3 đều đạt |
| QC01 | `service.cjs`; `server.cjs`; `application_api.dart`; API/Flutter tests liên quan | Reject bắt buộc expectedVersion/status, so trong transaction; fingerprint receipt chứa preimage; health capability `quoteActionPreimages`; thông báo lỗi tiếng Việt | Node API suite51 ca đạt; HTTP6 ca nằm trong51 được chạy lại sau khi bổ sung assertion capability/preimage, đều đạt |
| PC01 | `core/utils/commerce_quantity.dart`; `cart_screen.dart`; `product_detail_screen.dart`; `product_bottom_sheet.dart` | Dùng cùng định dạng lượng với giỏ; không ép một chữ số, không đổi quantityStep/giá/lượng thực | Các lượng 0.25/0.05/1.125/0.001 và widget số lượng 0.25 đạt |
| PC02 | `product_bottom_sheet.dart`; `product_picker_live_snapshot_test.dart` | Giải lại selected variant theo ID từ từng snapshot, gỡ object cũ khi không còn biến thể | Widget đang mở đổi giá 30k→35k, gỡ quy cách trở về giá cơ sở45k đều đạt; không network/media |
| ENV01 | `repair_vifarm_private_storage_acl.ps1` | Postcondition host yêu cầu thêm capability báo giá mới bên cạnh atomicStoreDraft, revision/readiness và Outbox=false | Chưa chạy Apply trên host; không thay ACL từ sandbox |

Các file test trong bảng chỉ tạo fixture trong bộ nhớ/local test process, không ghi vào ứng dụng.
Không đổi schema offer/Rules/state machine đơn hàng, thuật toán hoặc cấu hình production.
Client cũ thiếu preimage reject sẽ bị API mới từ chối an toàn; reload client trước dùng luồng mới.

## Kết quả kiểm tra kỹ thuật

- Flutter lượt nhóm chính: 89 bài thực thi đạt; file test mới ban đầu không compile
  vì thiếu named argument timeout trong override test double, đã sửa. Log ban đầu
  vẫn giữ nguyên lỗi lịch sử, không xóa/đánh dấu nó thành lượt xanh.
- Chạy riêng file mới sau sửa: 4/4 đạt (`journal-commerce-quote-green.jsonl`).
- Widget modal: 3/3 đạt, gồm 2 bài layout đã nằm trong nhóm chính và 1 tình huống mới.
- Widget product picker: 1/1 đạt. Không cộng số lượt lặp thành số ca nghiệp vụ riêng.
- Analyzer cuối toàn lib/test: exit0, 0 error, 0 warning, 303 info.
- Node: 51/51 trong checkout-money/domain/http/store-registration; 6 HTTP thuộc
  nhóm này được chạy lại sau khi bổ sung assertion health/forward preimage: 6/6.
- Web debug build main.dart cuối: exit0, `build/source-review-web`, biên dịch88.9 giây.
  Chỉ xác minh compile, không triển khai bundle thay phiên đang dùng, không chứng nhận media.
- Bằng chứng đều ở `.tooling/chrome-acceptance/journal-commerce-*`.
- Transaction memory doubles kiểm callback/preimages/idempotence, không mô phỏng
  đầy đủ SDK retry/locking hay chứng nhận Rules. Bằng chứng journal-privacy Emulator
  cũ4 nhóm được kế thừa vì Rules không đổi; không gọi là lượt Emulator mới cho các mutation.

API source revision hiện cần nạp:
`15a08c6f0b091e62f8ef9ba25d6d303d50cc8882a1023bc9b08fe56df8774c20`.
Health sau sửa vẫn là revision75d2…/runtime670fd…/Outbox=false.
Chưa có output host `ACL_VERIFIED`/`API_NEW_SOURCE_READY`; chưa chuyển sang browser.
Scope chuyển phát thông báo cũ không khớp revision này; không tự sửa/gia hạn hoặc kích hoạt.

## Kết quả nghiệp vụ theo thao tác

`Chờ` dưới đây là lượt tích hợp agent còn phải thực hiện sau host gate, không phải
chuyển các kiểm tra đọc sang người dùng. `Cũ` giữ nguyên giới hạn nghiệm thu cũ.

| Chức năng cụ thể | Kỹ thuật / bằng chứng kế thừa | Chrome | Edge | Admin | Kết luận hiện tại |
|---|---|---|---|---|---|
| Danh sách nhật ký đúng owner/UID | Read visibility/session fixtures đạt | Chờ | Chờ | — | Chưa chứng nhận UI mới |
| Tạo nhật ký text-only và Retry cùng ID | Mutation/date fixtures đạt | Chưa ghi | Chưa ghi | — | Cần thao tác mùa vụ thật nếu chưa nghiệm thu |
| Sửa thông tin nhật ký, giữ immutable fields | Mutation + stale/replay mới đạt | Chưa ghi | Chưa ghi | — | JC01 sửa và xác minh kỹ thuật |
| Ngày bắt đầu và ràng buộc ngày ghi chép | Date/mutation fixtures đạt | Chờ đọc | Chờ đọc | — | Không thêm endDate ngoài contract |
| Thêm ghi chép không media | Parent/child mutation fixtures đạt | Chưa ghi | Chưa ghi | — | Cần nội dung thật khi nghiệm thu ghi |
| Sửa ghi chép/Retry, giữ postDate và attachments | JC01 fixtures đạt | Chưa ghi | Chưa ghi | — | Không nhân bản hoặc tăng revision khi replay |
| Xóa ghi chép có preimage | Mutation fixture đạt | Không xóa | Không xóa | — | Chỉ owner quyết định xóa thật |
| Timeline/ngày thứN/phân loại ngày sai | Unit fixtures hiện có đạt | Chờ | Chờ | — | Chưa chứng nhận render bản mới |
| Parent và entry public/private | Read fixtures mới, Rules Emulator cũ4 nhóm | Chờ | Chờ | — | Không công khai nội dung thật tự ý |
| Thu hồi quyền xem/cached result và đổi UID | Listener/read boundary fixtures đạt | Chờ | Chờ | — | Không suy test thành production isolation PASS |
| Link video đúng chủ/quyền public | Mutation/video contract fixtures | Không phát | Không phát | — | Media optional, không upload |
| Kết thúc mùa vụ qua status | Validation/model fixtures | Không đổi | Không đổi | — | Chưa ghi trạng thái thật |
| Xóa nhật ký/entries, gỡ liên kết video | Delete/preimage/fence fixtures | Không xóa | Không xóa | — | Quá500writes vẫn chặn an toàn |
| Lưu nháp gian hàng public/private | R04 Node/Flutter transaction fixtures đạt | Chờ API | Chờ API | — | Chưa nghiệm thu ghi mới |
| Mở lại nháp/submit và stale save→submit | R04 fixtures đạt | Chờ API | Chờ API | — | Cần hồ sơ thật cho submit |
| Xem giấy tờ xác minh đúng quyền | Private adapter/registration fixtures; provider host đã có bằng chứng cũ | Không tải | Không tải | Không tải | ACL drift hiện tại chặn nạp API |
| Duyệt/từ chối/yêu cầu bổ sung đúng version | Node version/role/self-review/idempotence đạt | — | — | Chưa quyết định | Không tạo hồ sơ giả |
| Công khai gian hàng, owner active/closed, cấm vượt suspended | Store fixtures và bằng chứng cũ | Chờ | Chờ | Chờ đọc | Không tự đổi trạng thái thật |
| Sửa sản phẩm có original preimage | Kế thừa transaction integrity, không ghi đè stock/version mới | Chưa ghi | — | — | Không tạo lại sản phẩm nghiệm thu |
| Giá/stock/quy cách/ẩn/xét duyệt | Live validation + domain + product fixtures | Chờ đọc | Chờ đọc | Chờ đọc | Không cho checkout hàng không hợp lệ |
| Số lượng thập phân hiển thị | Formatter + product picker widget đạt | Chờ | Chờ | — | PC01 sửa kỹ thuật, chưa UI live |
| Quy cách cập nhật/xóa khi picker còn mở | PC02 widget đạt | Chờ | Chờ | — | Không sửa giá/stock production để thử |
| Giỏ: thêm/sửa/xóa/chọn/tổng | Cart/commerce fixtures; giữ nghiệm thu cũ | Chờ đọc | Chờ đọc | — | Không lặp ghi giỏ thật |
| Địa chỉ mặc định và khu vực vận chuyển | Delivery fixtures; giữ nghiệm thu cũ | Chờ đọc | Chờ đọc | — | Không sửa địa chỉ/phí thật |
| Checkout preview/giá-phí đổi/hết hạn | Node fixtures đạt, preview không reserve stock nhưng có ghi checkout quote | Không gọi preview production | Không gọi preview production | — | Không coi preview là thao tác hoàn toàn read-only |
| Checkout confirm/receipt/cart/stock một lần | Node lifecycle/idempotence; giữ giao dịch nghiệm thu cũ | Không tạo đơn | Không tạo đơn | — | Không nghiệm thu lại giao dịch đã đóng |
| Gửi yêu cầu và danh sách báo giá | Kế thừa scope cũ; UID/detail boundary đã kiểm | Chờ đọc | Chờ đọc | — | Không tạo yêu cầu giả |
| Gửi/phản hồi offer từ đúng revision | QC01 repository fixtures đạt | Chưa ghi | — | — | Form cũ không âm thầm append offer khác |
| Chấp nhận đúng revision đã xem | Widget realtime + repository/server guards đạt | — | Chưa tạo đơn | — | Không tự nâng version trong modal |
| Từ chối đúng revision, Retry và đúng recipient | QC01 API/Flutter fixtures đạt | Chưa ghi | Chưa ghi | — | Capability gate chặn API cũ |
| Đơn mua/bán/chi tiết/timeline/vận chuyển | Participant boundary + Cũ lifecycle | Chờ | Chờ | — | Chưa certify browser bản mới |
| Xác nhận/chuẩn bị/giao/nhận tại vườn/hoàn thành | Domain/Node lifecycle fixtures; giữ state machine | Không đổi | Không đổi | — | Không lặp giao dịch đã nghiệm thu |
| Hủy/failed/return/terminal và hoàn stock một lần | Node negative/idempotence/restock fixtures | Không đổi | Không đổi | — | Giữ nguyên quyền và terminal states |
| Chat liên hệ/notification giao dịch | Không đổi outbox delivery hoặc quyền chat | Không gửi | Không gửi | Không quyết định | Outbox OFF; chưa phát sự kiện mới |

## Checklist chủ sở hữu — chỉ phần còn thiếu bằng chứng hoặc cần dữ liệu thật

Không dùng các dòng này để yêu cầu làm lại toàn bộ giao dịch/đơn/báo giá đã có
nghiệm thu. Các bước đọc an toàn sau host gate vẫn do agent đảm nhiệm.

| STT | Chức năng | Tài khoản | Màn hình | Thao tác cụ thể | Mong đợi / điều kiện |
|---|---|---|---|---|---|
| 1 | [ ] Nhật ký text-only | Chủ mùa vụ thật, Chrome hoặc Edge | Cá nhân → Nhật ký → Thêm | Nhập tên/cây/vườn/khu vực/ngày thật, không media, tạo một lần; mở lại sau reload | Có đúng nhật ký, không yêu cầu media tùy chọn |
| 2 | [ ] Ghi chép text-only | Chủ nhật ký | Chi tiết → Thêm ghi chép | Chọn ngày từ bắt đầu đến hôm nay, nhập công việc/giai đoạn/ghi chú thật, lưu | Đúng timeline/ngày thứN, tồn tại sau reload |
| 3 | [ ] Sửa nhật ký/ghi chép | Chủ sở hữu | Menu chỉnh sửa | Chỉ sửa thông tin thực sự cần cập nhật; lưu và mở lại | Nội dung đích đúng; không tạo bản sao hoặc mất attachments |
| 4 | [ ] Quyền xem giữa hai tài khoản | Chủ sở hữu và tài khoản kia | Sửa quyền riêng tư → hồ sơ người kia | Chỉ với nội dung được phép công khai: đổi public/private và kiểm tra bên kia | Private không xem được từ link trực tiếp hoặc dữ liệu cũ; không tự công khai nội dung nhạy cảm |
| 5 | [ ] Link video có sẵn và chia sẻ nhật ký | Chủ sở hữu | Form ghi chép / nút Chia sẻ | Chọn video hiện có đúng quyền, liên kết; chỉ chia sẻ đến người nhận thật nếu muốn | Link hợp lệ, quyền viewer vẫn được kiểm; không upload mới |
| 6 | [ ] Kết thúc/xóa nội dung | Chủ sở hữu | Sửa trạng thái / menu Xóa | Chỉ kết thúc mùa vụ đã xong hoặc xóa bản ghi thực sự muốn bỏ | Trạng thái lưu đúng; xóa entry/parent nhất quán, video độc lập không bị xóa |
| 7 | [ ] Nháp hồ sơ gian hàng thật | Chủ hồ sơ đang draft/needs_changes/rejected | Đăng ký gian hàng | Sau API mới: nhập thông tin thật, lưu nháp, mở lại; ảnh avatar/cover tùy chọn | Public/private cùng nội dung đã xác nhận, không mất giấy tờ đã có |
| 8 | [ ] Giấy tờ/submit/review thật | Chủ hồ sơ rồi Admin | Hồ sơ → giấy tờ → gửi; Admin gian hàng | Dùng giấy tờ được phép; gửi đúng hồ sơ; Admin ra quyết định thực sự phù hợp | Đúng quyền/version, chống tự duyệt và xử lý trùng; trạng thái về đúng owner |
| 9 | [ ] Sản phẩm và vận chuyển chưa nghiệm thu UI | Chrome Seller | Quản lý sản phẩm / vận chuyển | Chỉ thực hiện cập nhật kinh doanh thật còn cần thiết; Buyer xem lại | Giá/đơn vị/stock/phương thức/phí đúng; không tạo hàng/đơn giả |
| 10 | [ ] Báo giá nhiều phiên | Seller và Buyer | Danh sách báo giá thật cần thương lượng | Khi có trao đổi thật: mở form, bên kia cập nhật; thử thao tác trên bản đã xem cũ | Chặn quyết định stale; xem lại bản mới trước xác nhận; không tái tạo báo giá nghiệm thu |
| 11 | [ ] Modal xác nhận Buyer giữ snapshot | Edge Buyer | Báo giá → Xác nhận & Đặt hàng | Với giao dịch thật được phép: kiểm version/số lượng/phí/tổng trong modal; nếu seller sửa offer, không xác nhận bản mới tự động | Bản cũ bị từ chối an toàn; không có đơn hoặc trừ stock từ bản stale |
| 12 | [ ] Nhánh đơn hàng thực sự chưa nghiệm thu | Đúng Buyer/Seller | Đơn hiện có → chi tiết | Chỉ chuyển trạng thái hợp lệ thực sự cần cho đơn thật | Đúng vai trò/timeline, một lần reserve/release, không chạy lại nhánh đã nghiệm thu |

## Điểm chưa đóng

- ENV01: chưa có quyền host để áp dụng ACL/nạp API. Script sẵn có tiếp tục chỉ gỡ
  ACE đã xác định tại root rỗng; không truy cập lại kho từ sandbox sau host sửa.
- R04/QC01: code/test đạt nhưng chưa nghiệm thu backend/live client cùng revision.
- Toàn bộ bảy luồng tích hợp live chưa chạy trong lượt này vì API gate chưa đóng.
  Không gán PASS hoặc FAIL ứng dụng do thiếu output host.
- Chưa có bảo đảm chống mọi writer cũ/khác ứng dụng bỏ parent fence trong nhật ký;
  Rules hiện hành không ép tăng mutationRevision. Không đổi Rules khi chưa duyệt.
- Tạo journal mới dùng owner query reconcile rồi set, chưa phải create-if-absent
  atomic trên tất cả client; ID form ổn định/random và UI khóa thao tác nhưng không
  tuyên bố chống mọi writer sử dụng cùng ID. Không bỏ kiểm tra quyền để đọc document thiếu.
- Xóa nhật ký quá500writes chặn an toàn; không có bulk cleanup được phép.
- Upload/phát media, giấy tờ thật, quyết định Admin và giao dịch chưa được phép không chạy.
- Thông báo chuyển phát vẫn chặn phê duyệt scope mới; chat phụ thuộc contract phiên hiện có.

Đây là checkpoint kỹ thuật, chưa phải xác nhận ứng dụng đã sẵn sàng quay demo.
