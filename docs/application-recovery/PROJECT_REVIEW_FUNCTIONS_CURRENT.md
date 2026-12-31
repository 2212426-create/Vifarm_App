# Đối chiếu chức năng và khoảng trống nghiệm thu của lượt rà soát hiện tại

> Bảng này giữ bằng chứng rà soát toàn phạm vi. Trạng thái tích hợp mới nhất của
> nhật ký/quảng bá/thương mại được cập nhật tại
> [INTEGRATION_HANDOFF_CURRENT.md](INTEGRATION_HANDOFF_CURRENT.md), thay cho các
> ô chờ API/ACL/browser cũ trong phạm vi đó.

Tài liệu làm việc, chưa phải biên bản bàn giao cuối. Mapping F01–F33 lấy từ
`FUNCTIONAL_SCOPE_33.md` và bản trích báo cáo `.tooling/report-audit/report-0.txt`.
Không sử dụng bảng F01–F20 cũ trong FUNCTIONAL_TEST_TRACKER để đổi mã chức năng.
Đối chiếu màn hình với router và source đang có. Không coi placeholder hoặc mã prototype
không được ứng dụng chính gọi là một chức năng đã hoàn thiện.

`KT` = có kiểm tra kỹ thuật liên quan trong lượt regression 158 Flutter / 25 API /
10 Admin, chỉ trong phạm vi mô tả; không phải nghiệm thu Firebase production.
`Cũ` = có bằng chứng nghiệm thu trước đây cần giữ đúng giới hạn, không yêu cầu làm lại
giao dịch/chiến dịch đã đóng. `Source` = xác định từ mã nguồn, chưa đủ bằng chứng thực tế.
`Chờ tích hợp` = công việc của agent sau khi host nạp đúng API/source, không tự chuyển
thành yêu cầu người dùng kiểm thử. Các thao tác ghi thật chưa được phép không tự chạy.

## Chức năng cụ thể và phạm vi bằng chứng

| Mã thao tác | Mã F | Chức năng cụ thể | Màn hình / vai trò | Kết quả kỹ thuật hoặc bằng chứng cũ | Trình duyệt bản mới / trạng thái |
|---|---|---|---|---|---|
| AUTH01 | F01 | Đăng nhập bằng email/mật khẩu | `/auth/login`, Chrome/Edge | Cũ; không đăng xuất phiên để thử lại | NOT RUN |
| AUTH02 | F01 | Đăng ký tài khoản | `/auth/signup` | Source; không tạo tài khoản giả | USER CHECK khi có nhu cầu thật |
| AUTH03 | F01 | Khởi tạo hồ sơ và phân loại lỗi tải phiên | `/session` | KT session/bootstrap; timeout/quyền không đồng nhất với missing | Chờ tích hợp |
| AUTH04 | F01 | Thử lại và trở về route ban đầu | `/session?from=…` | KT session/navigation | Chờ tích hợp |
| AUTH05 | F01 | Reload và giữ đúng UID | Chrome Seller / Edge Buyer | Runtime trước nạp source: đúng hai UID, cùng project | Chờ tích hợp bản mới |
| AUTH06 | F01 | Đăng xuất và giải phóng trạng thái theo tài khoản | Cài đặt | KT ranh giới UID; không đăng xuất phiên hiện tại | NOT RUN UI |
| AUTH07 | F01 | Đổi mật khẩu với xác thực hợp lệ | `/settings/password` | Source | USER CHECK khi có nhu cầu thật |
| AUTH08 | F01 | Xóa tài khoản có phối hợp dữ liệu | `/settings/delete-account` | Đang chặn thao tác xóa một phần | BLOCKED contract cleanup |
| PROF01 | F02 | Xem hồ sơ cá nhân | `/my-farm`, cả hai vai trò | KT provider/session; bằng chứng cũ riêng | Chờ tích hợp |
| PROF02 | F02 | Xem hồ sơ người khác | `/user/:userId` | Cũ search-follow acceptance | Chờ tích hợp |
| PROF03 | F02 | Sửa các trường công khai | `/profile/edit`, `/profile/edit/:field` | Source; không ghi hồ sơ thật | USER CHECK phần chưa nghiệm thu |
| PROF04 | F02 | Đổi ảnh đại diện | Sửa hồ sơ | Source media; KT transport không dùng Cloudinary thật | USER CHECK media |
| PROF05 | F02 | Mở nội dung và nhật ký từ hồ sơ | Cá nhân / hồ sơ người khác | Source, quyền journal có KT | Chờ tích hợp phần không phát media |
| REL01 | F03 | Mở danh sách Followers | Hồ sơ → người theo dõi | Cũ UI; KT dependency | Chờ tích hợp |
| REL02 | F03 | Mở danh sách Following | Hồ sơ → đang theo dõi | Cũ UI; KT dependency | Chờ tích hợp |
| REL03 | F03 | Mở hồ sơ thành viên từ danh sách | Danh sách kết nối | Cũ UI | Chờ tích hợp |
| REL04 | F03 | Tải tiếp danh sách kết nối | Danh sách kết nối có đủ dữ liệu | Source/các giới hạn phân trang hiện có | NOT RUN với dữ liệu dài |
| REL05 | F04 | Theo dõi | Hồ sơ người khác | Cũ repository và persistence; không tự tạo quan hệ mới | Không chạy lại ghi production |
| REL06 | F04 | Bỏ theo dõi | Hồ sơ người đang theo dõi | Cũ contract; không tự sửa quan hệ thật | USER CHECK nếu thiếu nghiệm thu UI |
| REL07 | F04 | Đồng bộ số Followers | Hồ sơ và danh sách | KT provider/count | Chờ tích hợp đọc |
| REL08 | F04 | Đồng bộ số Following | Hồ sơ và danh sách | KT provider/count | Chờ tích hợp đọc |
| SRCH01 | F05 | Tìm người dùng bằng một ký tự | `/search` → người dùng | Cũ search acceptance, KT search | Chờ tích hợp |
| SRCH02 | F05 | Tìm người dùng bằng chuỗi con | Tìm kiếm → người dùng | Cũ + KT search | Chờ tích hợp |
| SRCH03 | F05 | Tìm với dấu/không dấu | Tìm kiếm | Cũ + KT chuẩn hóa | Chờ tích hợp |
| SRCH04 | F05 | Tìm video | Tìm kiếm → video | Cũ + KT search; không mở playback | Chờ tích hợp metadata |
| SRCH05 | F05 | Tìm sản phẩm | Tìm kiếm → sản phẩm | Source/contract | Chờ tích hợp |
| SRCH06 | F05 | Tìm gian hàng | Tìm kiếm → gian hàng | Source/contract | Chờ tích hợp |
| SRCH07 | F05 | Xem, chọn và xóa lịch sử từ khóa | Tìm kiếm | Source; chỉ dữ liệu lịch sử theo cơ chế hiện có | NOT RUN UI mới |
| SRCH08 | F05 | Xóa từ khóa, đổi tab, tải tiếp, không có kết quả | Tìm kiếm | KT search/cursor, Source UI | Chờ tích hợp |
| FEED01 | F06 | Xem tab Dành cho bạn | `/home` | KT dependency; không mở lại feed để phát media | USER CHECK một lượt media cuối |
| FEED02 | F06 | Xem tab Lâm Đồng | `/home` | Cũ metadata/search; thuật toán giữ nguyên | USER CHECK media |
| FEED03 | F06 | Xem tab Đang theo dõi | `/home` | KT theo dõi/dependency; không đổi ranking | USER CHECK media |
| UP01 | F07 | Chọn/quay video | `/camera` | Source; không truy cập camera hoặc media thật | USER CHECK |
| UP02 | F07 | Nhập mô tả, hashtag và metadata | `/video/description` | Source/validation; upload transport có KT | USER CHECK |
| UP03 | F07 | Gắn liên kết được hỗ trợ với nội dung | Mô tả video | Source; cần dữ liệu chủ sở hữu phù hợp | USER CHECK |
| UP04 | F07 | Đăng video và xem trạng thái đang xử lý | Mô tả → quản lý video | KT timeout/error không auto retry; không upload thật | USER CHECK, phân tích còn BLOCKED |
| CP01 | F08 | Prototype pHash offline theo đặc tả | Prototype riêng, không phải main upload flow | Phân biệt mã prototype với pipeline đang vận hành | Không chạy nghiên cứu |
| MOD01 | F09 | Xem danh sách video chờ kiểm duyệt | Admin → Kiểm duyệt Video | Cũ UI, source; không phát video | Chờ tích hợp metadata nếu cần |
| MOD02 | F09 | Xem trạng thái phân tích/phiên bản hiện có | Admin video | Cũ UI phân biệt chưa xác nhận với không trùng | Không có kết quả phân tích mới |
| MOD03 | F09 | Duyệt/từ chối đúng phiên bản và vai trò | Admin video | Contract kỹ thuật/cũ; không ra quyết định thật | USER CHECK có nội dung thật được phép |
| APL01 | F10 | Xem video thuộc quyền chủ sở hữu và trạng thái | `/my-copyright-videos` | Source owner flow | Chờ tích hợp metadata |
| APL02 | F10 | Mở thẻ khiếu nại legacy trong chat | ChatBubble `[APPEAL:…]` | KT widget R01: marker hợp lệ/sai/không prefix, điều hướng owner flow | Chưa bấm bản ghi production |
| APL03 | F10 | Gửi khiếu nại | Quản lý video của tôi | Cũ contract, chưa chạy ghi thật lượt này | USER CHECK khi có hồ sơ phù hợp |
| APL04 | F10 | Thay thế video và theo dõi phiên bản mới | Quản lý video của tôi | KT R05 chặn quyết định dựa trên snapshot cũ; không upload | USER CHECK / phân tích BLOCKED |
| CHAT01 | F11 | Xem danh sách cuộc trò chuyện và preview hiện có | `/inbox` | Cũ; runtime phiên Seller hiện có dữ liệu Hộp thư | Chưa xác minh toàn bộ bản mới |
| CHAT02 | F11 | Mở chat cá nhân và đọc lịch sử | `/chat/:receiverId` | Cũ repository; mở phòng có thể ACK đọc nên không tự bấm | USER CHECK nếu ACK cần chấp thuận |
| CHAT03 | F11 | Chat người mua với gian hàng | Sản phẩm/gian hàng → liên hệ | Source; không tự tạo phòng/tin | Chờ kiểm tra điều hướng an toàn |
| CHAT04 | F11 | Gửi văn bản và nhận realtime | Chat cá nhân | Có bằng chứng cũ hai tài khoản; không tạo tin mới | Không chạy lại giao dịch chat |
| CHAT05 | F11 | Hiển thị đang nhập | Chat cá nhân | Source | USER CHECK với trao đổi thật |
| CHAT06 | F11 | Đã đọc/chưa đọc và số đếm | Hộp thư / phòng chat | Cũ contract; lượt này không ACK phòng | USER CHECK phần UI còn thiếu |
| CHAT07 | F11 | Ghim cuộc trò chuyện | Tùy chọn chat | Source/contract ghim hiện có | USER CHECK nếu chưa nghiệm thu |
| CHAT08 | F11 | Mute/star chat cá nhân | Tùy chọn chat | RTDB hiện tại thiếu contract được hỗ trợ, điều khiển đang khóa | BLOCKED; không ghi nhầm Firestore |
| CHAT09 | F11 | Gửi ảnh trong chat | Phòng chat | Điều khiển tạm khóa, cần lưu trữ riêng tư | BLOCKED |
| CHAT10 | F11 | Chia sẻ nội dung được hỗ trợ và mở hồ sơ người nhận | Chat / share sheet | Source; không tự gửi nội dung | USER CHECK phần chia sẻ chưa nghiệm thu |
| GRP01 | F12 | Xem nhóm và thành viên hiện có | `/groupchat/:groupId`, thông tin nhóm | Cũ repository/Rules | Không mở phòng tự ACK |
| GRP02 | F12 | Tạo nhóm | Hộp thư → Tạo nhóm mới | Cũ repository; không tạo nhóm thật | USER CHECK UI nếu thiếu bằng chứng |
| GRP03 | F12 | Gửi/nhận tin nhóm và tìm trong lịch sử | Phòng nhóm | Cũ send; phần UI tìm kiếm cần đối chiếu hành vi | USER CHECK phần chưa nghiệm thu |
| GRP04 | F12 | Thêm thành viên | `/group-management/:groupId` | Cũ repository/member gates | Không lặp ghi production |
| GRP05 | F12 | Xóa thành viên | Quản lý nhóm | Cũ repository/outsider denial | Không lặp ghi production |
| GRP06 | F12 | Đổi tên nhóm | Quản lý nhóm | Source | USER CHECK nếu có nhu cầu thật |
| GRP07 | F12 | Chuyển quyền chủ nhóm | Quản lý nhóm | Source/role guards | USER CHECK có các thành viên thật đồng ý |
| GRP08 | F12 | Ghim nhóm | Thông tin nhóm | Source | USER CHECK phần chưa nghiệm thu |
| GRP09 | F12 | Rời nhóm và kết thúc nhóm | Thông tin / quản lý nhóm | Source, phân biệt quyền chủ nhóm | USER CHECK hành động thật |
| GRP10 | F12 | Chia sẻ video, xem danh sách đã chia sẻ | Nhóm / thông tin nhóm | Cũ repository share; không phát media lại | USER CHECK UI/media |
| MKT01 | F13 | Xem danh sách Chợ | `/marketplace`, Buyer/Seller | Cũ contract/read | Chờ tích hợp |
| MKT02 | F13 | Tìm và lọc sản phẩm | Chợ | Source | Chờ tích hợp |
| MKT03 | F13 | Xem chi tiết giá, đơn vị, tồn kho, mô tả | `/marketplace/products/:productId` | Source; KT lifecycle product detail | Chờ tích hợp |
| MKT04 | F13 | Chọn số lượng và giới hạn đơn tối thiểu/tồn | Chi tiết sản phẩm | Cũ commerce contract; không bấm thêm giỏ | Chờ kiểm tra không ghi |
| MKT05 | F13 | Mở gian hàng từ sản phẩm | Chi tiết sản phẩm | Source | Chờ tích hợp |
| MKT06 | F13 | Hỏi người bán | Chi tiết sản phẩm | Source, có thể tạo/ngầm thay đổi chat khi mở | Không tự ghi production |
| REG01 | F14 | Chọn cá nhân/nhà vườn hoặc loại hình đơn vị | `/store/register` | Source form; không mở hồ sơ của Seller đã duyệt để ghi | Chờ kiểm tra form an toàn |
| REG02 | F14 | Nhập thông tin liên hệ, địa chỉ, danh mục, giao nhận | Đăng ký gian hàng | KT validation; ảnh avatar/cover tùy chọn | USER CHECK với hồ sơ thật |
| REG03 | F14 | Lưu nháp public/private đồng bộ | Đăng ký gian hàng | KT R04 atomic/preimages, failure rollback | BLOCKED API đang chạy revision cũ |
| REG04 | F14 | Mở lại nháp và tiếp tục | Đăng ký gian hàng | Source baseline/private read; KT contract | Chờ API mới; nghiệm thu ghi thật cần chủ sở hữu |
| REG05 | F14 | Upload giấy tờ xác minh riêng tư | Đăng ký → giấy tờ | Local provider đã được host xác minh; KT bytes/quyền không upload thật | USER CHECK hồ sơ thật; không còn blocker cấu hình provider cũ |
| REG06 | F14 | Gửi hồ sơ và chống stale save→submit | Đăng ký → xác nhận | KT R04 stale, version, idempotent receipt | BLOCKED API cũ / USER CHECK gửi thật |
| REG07 | F14 | Theo dõi needs_changes/rejected/approved và bổ sung | Đăng ký/quản lý gian hàng | KT API version/role; không tạo quyết định thật | USER CHECK theo hồ sơ thật |
| SELL01 | F15 | Mở tổng quan bán hàng | `/seller/overview`, Seller | Cũ/read source | Chờ tích hợp |
| SELL02 | F15 | Chuyển giao diện mua sắm/bán hàng | Cá nhân / seller shell | KT store mode/navigation | Chờ tích hợp |
| SELL03 | F15 | Chỉnh sửa thông tin công khai | `/seller/store` | KT owner preimage; không sửa dữ liệu thật | USER CHECK phần ghi chưa nghiệm thu |
| SELL04 | F15 | Đóng/mở gian hàng trong phạm vi chủ sở hữu | Quản lý gian hàng | KT owner active/closed, cấm vượt suspended | USER CHECK nếu chưa có UI acceptance |
| SELL05 | F15 | Danh sách và bộ lọc sản phẩm Seller | `/seller/products` | Source | Chờ tích hợp |
| SELL06 | F15 | Tạo sản phẩm | `/marketplace/products/create` | Cũ tạo sản phẩm thật theo phạm vi đã nghiệm thu; không tạo lại | Không lặp ghi production |
| SELL07 | F15 | Sửa giá, đơn vị, mô tả, danh mục, quy cách, tồn kho | `/marketplace/products/edit/:productId` | Source/contracts, các điều kiện quyền hiện có | USER CHECK phần ghi chưa nghiệm thu |
| SELL08 | F15 | Chọn giá niêm yết hoặc cần báo giá | Form sản phẩm | Cũ commerce/source | Không lặp tạo hàng |
| SELL09 | F15 | Ẩn/hiện sản phẩm và theo dõi xét duyệt | Quản lý sản phẩm | Source/Rules | USER CHECK thao tác thật |
| SELL10 | F15 | Xem gian hàng công khai | `/store/:storeId` | Source | Chờ tích hợp |
| SELL11 | F15 | Tìm từ khóa và lọc hình thức bán trong gian hàng | Gian hàng công khai | Source UI hiện có | Chờ tích hợp |
| SELL12 | F15 | Xem thông tin liên hệ và liên kết video quảng bá | Gian hàng / sản phẩm | Source; không phát video | Chờ tích hợp metadata |
| CART01 | F16 | Đọc giỏ đúng tài khoản | `/cart`, Buyer | Cũ isolation; session mới chờ xác minh | Chờ tích hợp |
| CART02 | F16 | Thêm sản phẩm vào giỏ | Chi tiết sản phẩm | Cũ repository | Không lặp ghi production |
| CART03 | F16 | Tăng/giảm hoặc nhập số lượng | Giỏ hàng | Cũ contract; giới hạn min/stock | USER CHECK UI nếu thiếu nghiệm thu |
| CART04 | F16 | Xóa dòng hàng | Giỏ hàng | Source/contract | USER CHECK hành động thật |
| CART05 | F16 | Chọn dòng và tính tổng tiền | Giỏ hàng | Cũ checkout/commerce | Chờ tích hợp không ghi |
| CART06 | F16 | Reload/Retry và mở checkout | Giỏ hàng | Source, đọc lỗi tách trạng thái rỗng | Chờ tích hợp |
| ADR01 | F17 | Xem sổ địa chỉ và mặc định | `/addresses`, Buyer | Cũ repository/checkout render | Chờ tích hợp |
| ADR02 | F17 | Thêm địa chỉ | `/addresses/new` | Cũ repository; không tạo địa chỉ giả | Không lặp ghi production |
| ADR03 | F17 | Sửa/xóa và đổi mặc định | `/addresses/:addressId/edit`, danh sách | Source/contract; không sửa địa chỉ thật | USER CHECK phần chưa nghiệm thu |
| CO01 | F18 | Mở checkout và chọn hàng hiện có | `/checkout`, Buyer | Cũ Chrome checkout UI | Chờ tích hợp đọc |
| CO02 | F18 | Chọn địa chỉ/phương thức giao nhận, xem phí/tổng | Checkout | Cũ UI và contracts | Chờ tích hợp không xác nhận |
| CO03 | F18 | Xác nhận một giao dịch hợp lệ, chống gửi trùng | Checkout | Cũ exact receipt/order acceptance; không tạo đơn mới | Không chạy lại giao dịch đã đóng |
| QUO01 | F19 | Xem danh sách báo giá mua/bán | `/quote-requests` | KT R02 UID/list | Chờ tích hợp |
| QUO02 | F19 | Xem chi tiết báo giá hiện có | Báo giá được chọn | KT R02 participant/detail | Chờ tích hợp |
| QUO03 | F19 | Gửi yêu cầu báo giá | Sản phẩm cần báo giá | Có gói nghiệm thu cũ; giữ receipt đã đóng | Không lặp yêu cầu thật |
| QUO04 | F19 | Phản hồi/đề xuất lại theo revision | Buyer/Seller báo giá | Cũ negotiated quote acceptance | Không lặp ghi production |
| QUO05 | F19 | Chấp nhận/từ chối/kiểm tra hết hạn và chốt đơn | Báo giá | Cũ contract + giao dịch đã nghiệm thu | Không tạo lại đơn |
| ORD01 | F20 | Danh sách đơn mua | `/orders`, Buyer | KT R02 UID boundary | Chờ tích hợp |
| ORD02 | F20 | Danh sách đơn bán | `/seller/orders`, Seller | KT R02 UID boundary | Chờ tích hợp |
| ORD03 | F20 | Chi tiết, lịch sử, địa chỉ và thông tin vận chuyển | `/orders/:orderId` | KT participant/detail; Cũ lifecycle/receipt | Chờ tích hợp |
| ORD04 | F20 | Xác nhận/chuẩn bị/giao/nhận đúng vai trò | Đơn hàng Seller/Buyer | Cũ lifecycle được nghiệm thu; giữ nguyên dữ liệu | Không lặp giao dịch |
| ORD05 | F20 | Hủy/giao thất bại/hoàn hàng theo state machine | Chi tiết đơn | Cũ contract negative cases; không tự chuyển trạng thái thật | USER CHECK chỉ nhánh chưa có nghiệm thu |
| ORD06 | F20 | Cấu hình vận chuyển, khu vực và pickup | `/seller/shipping` | Cũ persistence; Source UI | Không tự sửa phí/khu vực |
| TECH01 | F21 | Danh sách kỹ thuật đã lưu đúng UID | `/saved-techniques` | KT R02 owner/emission/listener, Cũ persistence | Chờ tích hợp |
| TECH02 | F21 | Tìm và xóa từ khóa trong kho | Kho kỹ thuật | Source | Chờ tích hợp |
| TECH03 | F21 | Lọc cây trồng và trạng thái không có kết quả | Kho kỹ thuật | Source | Chờ tích hợp |
| TECH04 | F21 | Lưu/bỏ lưu, xử lý video đã mất, Retry | Feed/kho kỹ thuật | Cũ save failure regression; R02 listener KT | Không lặp ghi; đọc/Retry chờ tích hợp |
| JRN01 | F22 | Danh sách nhật ký của tôi | Cá nhân → nhật ký | KT quyền đọc/UID | Chờ tích hợp |
| JRN02 | F22 | Xem nhật ký người khác theo public/private | Hồ sơ → nhật ký | KT server-confirmed visibility/cache revocation | Chờ tích hợp dữ liệu sẵn có |
| JRN03 | F22 | Tạo nhật ký không bắt buộc media | `/journal/create` | KT mutation/date contract | USER CHECK lần lưu thật chưa nghiệm thu |
| JRN04 | F22 | Sửa tên/cây/giống/khu vực/vườn/mô tả | `/journal/:journalId/edit` | KT expected preimage/conflict/ownership | USER CHECK lưu có chủ đích |
| JRN05 | F22 | Đổi ngày bắt đầu hợp lệ, không làm sai ghi chép | Sửa nhật ký | KT ngày/boundary và liên kết entries | USER CHECK UI lưu thật |
| JRN06 | F22 | Thêm ghi chép ngày/công việc/giai đoạn/ghi chú | `/journal/:journalId/entry/create` | KT transaction/owner/session; media tùy chọn | USER CHECK lưu thật |
| JRN07 | F22 | Sửa ghi chép | `/journal/:journalId/entry/:entryId/edit` | KT stale preimage, UID, parent | USER CHECK lưu thật |
| JRN08 | F22 | Xóa ghi chép | Sửa ghi chép / mục không hợp lệ | KT delete/preimage/owner | USER CHECK khi thực sự muốn xóa |
| JRN09 | F22 | Xem timeline và ngày thứ N | `/journal/:journalId` | KT phân loại/sort/tie-break/ngày thứ N | Chờ tích hợp |
| JRN10 | F22 | Xem/thu gọn mục ngày không hợp lệ và sửa ngày | Chi tiết nhật ký | KT classification; Source UI | Chờ tích hợp nếu dữ liệu hiện có |
| JRN11 | F22 | Đặt riêng tư/công khai cho nhật ký và mục | Form nhật ký/ghi chép | KT parent/query privacy/owner | USER CHECK thay đổi thật, không công khai nội dung riêng tự ý |
| JRN12 | F22 | Liên kết video hiện có thuộc quyền | Form ghi chép | KT video ID, quyền và public moderation gate | USER CHECK nội dung thật, không upload mới |
| JRN13 | F22 | Mở video kỹ thuật đính kèm | Chi tiết ghi chép | KT parse link; không phát lại media | USER CHECK media |
| JRN14 | F22 | Chia sẻ nhật ký | ShareButton ở chi tiết | Source share model | USER CHECK có người nhận thật |
| JRN15 | F22 | Đổi Đang canh tác/Đã kết thúc | Sửa nhật ký | KT trạng thái/mutation | USER CHECK lưu thật |
| JRN16 | F22 | Xóa nhật ký cùng dữ liệu liên quan, giữ video độc lập | Chi tiết → menu xóa | KT cleanup transaction và conflict | USER CHECK duy nhất khi muốn xóa thật |
| JRN17 | F22 | Hai phiên cùng sửa, retry sau lỗi và chống thao tác lặp | Form nhật ký/ghi chép | KT mutation/transaction trong fixture, không ghi production | Chưa nghiệm thu toàn luồng UI |
| JRN18 | F22 | Đồng bộ danh sách/chi tiết và reload | Cá nhân / chi tiết | KT stream/lifecycle; Source UI | Chờ tích hợp trên dữ liệu sẵn có |
| WTH01 | F23 | Xem thời tiết hiện tại theo vị trí | Tiện ích thời tiết/quanh đây | Source service; không giả số liệu | Chờ tích hợp |
| WTH02 | F23 | Xem dự báo và xử lý lỗi tải | Tiện ích thời tiết | Source | Chờ tích hợp |
| ADM01 | F24 | Dashboard số liệu thật hoặc thiếu dữ liệu | Admin `/` | Cũ UI/source, không thay bằng số giả | Chưa chạy lại toàn trang |
| ADM02 | F24 | Danh sách người dùng, tìm kiếm/lọc/phân trang | Admin `/users` | Cũ UI; không thực hiện khóa/phân quyền | Chưa chạy lại phần không đổi |
| ADM03 | F24 | Xem chi tiết người dùng và xuất CSV | Admin người dùng | Source; file xuất không phải ghi dữ liệu ứng dụng | NOT RUN xuất dữ liệu cá nhân |
| ADM04 | F24 | Khóa/mở tài khoản và cấp vai trò | Admin người dùng/cài đặt | Source/trusted role validation | USER CHECK quyết định thật được phép |
| ADM05 | F24 | Danh sách/chi tiết hồ sơ gian hàng và giấy tờ theo quyền | Admin `/stores` | KT registration API/access; Cũ danh sách | Chưa gửi quyết định thật |
| ADM06 | F24 | Duyệt/yêu cầu bổ sung/từ chối gian hàng | Admin chi tiết hồ sơ | KT version/self-review/storage/idempotency | USER CHECK hồ sơ thật |
| ADM07 | F24 | Tạm ngừng/mở lại gian hàng đúng quyền | Admin gian hàng | KT operating-status API và audit | Không tạo quyết định thật |
| ADM08 | F24 | Danh sách sản phẩm và trạng thái | Admin `/products` | Trực tiếp quan sát 9 sản phẩm; dữ liệu cũ được giữ | PASS PHẠM VI ĐỌC |
| ADM09 | F24 | Duyệt/từ chối sản phẩm | Admin sản phẩm | Source/Rules; không ra quyết định thật | USER CHECK nếu chưa nghiệm thu |
| ADM10 | F24 | Danh sách báo cáo và nút Làm mới | Admin `/reports` | R09 source + typecheck | FIXED; ảnh/DOM sau reload và một lần bấm |
| ADM11 | F24 | Tìm/lọc/phân trang báo cáo | Admin báo cáo | Source; trang đầu hiện 10/33 báo cáo | Chưa bấm lại toàn bộ bộ lọc |
| ADM12 | F24 | Resolve đúng snapshot hoặc dismiss báo cáo | Admin báo cáo | KT R05 replacement/missing/self-owned/counters | Không chạy quyết định production |
| ADM13 | F24 | Xem/chi tiết/làm mới/phân trang nhật ký quản trị | Admin `/settings` | Source audit read contract | Chưa chạy lại phần không đổi |
| ADM14 | F24 | Back/Forward/reload và duy trì quyền Admin | Admin shell | Cũ Back/Forward; lần này reload `/reports` giữ UID/quyền | PASS PHẠM VI RELOAD REPORTS |
| ADS01 | F25 | Danh sách/tìm kiếm/tải tiếp chiến dịch | Admin `/campaigns` | Gói nghiệm thu cũ 5/5; không lặp ghi | Kế thừa phạm vi đã đóng |
| ADS02 | F25 | Tạo/sửa/lịch chạy và active/paused chiến dịch | Admin chiến dịch | Cũ receipts; không có contract archive/delete | Không chạy lại ghi production |
| ADS03 | F25 | Xem quảng cáo và metric chưa có dữ liệu | Admin `/ads` | Cũ UI lịch kết thúc, số liệu thiếu giữ chưa biết | Không tự tạo metric hoặc playback |
| REC01 | F26 | API đề xuất có xác thực | API/Feed | Được người dùng xác nhận trước; health không thay cho model acceptance | Kế thừa phạm vi cũ |
| REC02 | F26 | Popularity fallback khi thiếu điều kiện ConAlign | API/Feed | Thiết kế hiện có, không đổi thuật toán/dataset | Fallback hợp lệ; không chứng nhận ConAlign |
| THEME01 | F27 | Sáng/Tối/Theo hệ thống và lưu lựa chọn | `/settings/appearance` | Source theme repository | Chờ tích hợp Flutter |
| THEME02 | F27 | Giao diện tối Admin | Admin Reports | Ảnh chụp trực tiếp đã xem, không overflow ngang toàn trang | PASS PHẠM VI REPORTS |
| HASH01 | F28 | Nhận Gallery/cache đúng dữ liệu nghiên cứu | Copyright runtime | Tài nguyên gốc thiếu; không dựng lại từ media | BLOCKED |
| HASH02 | F28 | Pipeline Hybrid Union/DINOv2/content hash hiện có | Copyright pipeline | Đọc contract/vận hành; không nghiên cứu hoặc đổi thuật toán | BLOCKED tài nguyên; không worker/rebuild |
| PLAY01 | F29 | Phát/dừng/âm thanh và chuyển video | Feed/video đơn | Có bằng chứng phát cũ, không chạy lại media | USER CHECK lượt media cuối |
| PLAY02 | F29 | Dừng khi rời route, lifecycle/controller disposal | Video/feed | Cũ + KT liên quan; không đo hiệu năng bằng source | Chưa có benchmark/UI mới |
| NOTI01 | F30 | Danh sách, actor, nội dung, thời gian và số chưa đọc | `/notifications`, Hộp thư | Cũ read/ACK; 6 record actor-less legacy không sửa | Chờ đọc an toàn; không ACK |
| NOTI02 | F30 | Mở target hợp lệ và xử lý target mất/quyền | Thông báo | Source/contract; click có thể ACK | USER CHECK nếu cần chấp thuận ghi |
| NOTI03 | F30 | Đánh dấu một/tất cả đã đọc | Thông báo / Hộp thư | Cũ contract; không tự ACK production | Không chạy lại ghi |
| NOTI04 | F30 | Tạo/chuyển phát sự kiện theo dõi/tương tác/chat/thương mại/kiểm duyệt được hỗ trợ | Backend/RTDB in-app | Outbox OFF; không suy in-app là FCM push | BLOCKED phê duyệt chuyển phát |
| NOTI05 | F30 | Chống trùng và đúng người nhận trong delivery scope | Notification runner | Scope cũ gắn revision API cũ, không được tự sửa/gia hạn | BLOCKED scope mới được duyệt |
| LIKE01 | F31 | Thích/bỏ thích và đồng bộ count/reload | Video | Cũ repository/counter/persistence | Không lặp tương tác production |
| CMT01 | F32 | Xem bình luận và trả lời | Video → bình luận | Source/cũ comment contract | USER CHECK gắn lượt media cuối |
| CMT02 | F32 | Gửi/sửa/xóa bình luận theo quyền | Video → bình luận | Cũ write/counter; chưa bao trọn mọi thao tác UI | USER CHECK phần chưa nghiệm thu với nội dung thật |
| CMT03 | F32 | Báo cáo tương tác vi phạm | Video/bình luận | Source; tạo report là ghi production | USER CHECK khi có tình huống thật |
| NEAR01 | F33 | Chọn vị trí thủ công | `/near-me` | R08 đổi nhãn Bến Thành, giữ tọa độ | Chờ tích hợp |
| NEAR02 | F33 | Cấp/từ chối GPS và thử lại | Nông nghiệp quanh đây | Source/platform, cần quyền thiết bị thật | USER CHECK GPS |
| NEAR03 | F33 | Chọn bán kính và xem khoảng cách | Nông nghiệp quanh đây | Source distance/coordinates, không giả vị trí gian hàng | Chờ tích hợp dữ liệu đủ tọa độ |
| NEAR04 | F33 | Tìm gian hàng/sản phẩm theo khu vực và mở chi tiết | Nông nghiệp quanh đây | Source; dữ liệu thiếu GPS phải giữ trạng thái đúng | Chờ tích hợp |

## Checklist chỉ dành cho thao tác cần chủ sở hữu hoặc điều kiện bên ngoài

Không đề nghị thực hiện lại giao dịch đã được nghiệm thu, không tạo dữ liệu giả.
Các hành động ghi dưới đây chỉ thực hiện với nội dung thật, có chủ đích; không phải
quyền cho agent tự ghi. Các lượt đọc còn chờ host/debugger ở bảng trên vẫn do agent tiếp tục.

| STT | Chức năng | Tài khoản | Màn hình | Các bước cụ thể | Kết quả mong đợi / điều kiện |
|---|---|---|---|---|---|
| 1 | [ ] Tạo nhật ký không có media | Chrome Seller hoặc tài khoản sở hữu mùa vụ thật | Cá nhân → nhật ký → thêm | Nhập tên/cây/khu vực/vườn thật; chọn ngày bắt đầu hợp lệ; bỏ trống giống/mô tả tùy chọn/media; bấm tạo một lần | Chỉ báo thành công sau lưu; có trong danh sách và sau reload; cần mùa vụ thực sự muốn ghi |
| 2 | [ ] Sửa nhật ký | Cùng tài khoản | Mở nhật ký → menu → chỉnh sửa | Sửa thông tin thật cần cập nhật; lưu; mở lại | Giá trị mới giữ nguyên; không yêu cầu ảnh/video |
| 3 | [ ] Thêm ghi chép | Chủ nhật ký | Nhật ký → Thêm ghi chép | Chọn ngày từ ngày bắt đầu đến hôm nay; nhập công việc/giai đoạn/ghi chú thật; không chọn video; lưu | Xuất hiện đúng vị trí timeline và sau reload |
| 4 | [ ] Sửa ghi chép | Chủ nhật ký | Nhật ký → biểu tượng sửa trên ghi chép | Sửa nội dung/ngày thật; lưu; quay lại | Không tạo bản sao; ngày thứ N và thứ tự đúng |
| 5 | [ ] Xung đột hai form nhật ký | Chủ sở hữu, hai tab cùng tài khoản nếu thực sự cần chỉnh sửa | Cùng bản ghi mở ở hai tab | Mở trước ở cả hai; tab A lưu thay đổi thật; tab B lưu nội dung cũ | Tab B báo xung đột, không ghi đè bản A; kiểm tra kỹ thuật fixture đã đạt |
| 6 | [ ] Quyền riêng tư | Chủ nhật ký + tài khoản còn lại | Sửa nhật ký/ghi chép → hồ sơ người kia | Chỉ với nội dung được phép công khai: đặt public rồi mở bằng tài khoản kia; khi muốn thu hồi, đổi private và kiểm tra lại | Người khác chỉ thấy nội dung còn quyền xem; không tự công khai dữ liệu nhạy cảm |
| 7 | [ ] Liên kết video hợp lệ | Chủ nhật ký/video | Thêm/sửa ghi chép → link video | Dùng video hiện có thuộc tài khoản; public entry cần video public/approved/active; lưu | Liên kết đúng video; video không thuộc quyền/không hợp lệ bị từ chối; không cần upload |
| 8 | [ ] Chia sẻ nhật ký | Chủ sở hữu | Chi tiết → Chia sẻ | Chọn người nhận thực sự cần nội dung; gửi khi có chủ đích | Nội dung chia sẻ đúng nhật ký, người nhận vẫn chịu kiểm tra quyền |
| 9 | [ ] Kết thúc mùa vụ | Chủ nhật ký | Chỉnh sửa → Đã kết thúc | Chỉ chọn khi mùa vụ thực sự kết thúc; lưu/mở lại | Trạng thái nhất quán danh sách/chi tiết |
| 10 | [ ] Xóa ghi chép | Chủ nhật ký | Sửa mục / mục ngày sai → Xóa | Chỉ chọn mục thật muốn xóa; đọc xác nhận; xác nhận một lần | Mục mất sau reload; không xóa nhầm mục khác |
| 11 | [ ] Xóa nhật ký | Chủ nhật ký | Chi tiết → menu → Xóa | Chỉ khi thật sự muốn xóa nhật ký và ghi chép; xác nhận | Không còn nhật ký/entries; video độc lập còn tồn tại và được gỡ liên kết; không dùng dữ liệu cần giữ để thử |
| 12 | [ ] Nháp đăng ký gian hàng đồng bộ | Tài khoản có hồ sơ thật đang draft/needs_changes/rejected | Cá nhân → Đăng ký gian hàng | Sau khi API capability mới được xác minh: chọn loại hình, nhập thông tin thật, Lưu nháp, mở lại | Public/private cùng phiên chỉnh sửa; không báo thành công nếu thiếu ACK; ảnh đại diện/cover tùy chọn |
| 13 | [ ] Giấy tờ xác minh thật | Chủ hồ sơ + Admin được quyền xem | Đăng ký → giấy tờ | Chọn đúng giấy tờ PNG/JPEG/PDF hợp lệ; đợi trạng thái thành công; mở lại hồ sơ | Chỉ chủ sở hữu/staff đúng quyền đọc được; private local provider sẵn sàng, cần giấy tờ thật được phép |
| 14 | [ ] Gửi hồ sơ và xét duyệt thật | Chủ hồ sơ rồi Admin | Đăng ký → xác nhận; Admin → Gian hàng | Chủ hồ sơ gửi phiên bản đã kiểm tra; Admin đọc giấy tờ rồi chọn quyết định thực sự phù hợp | Cùng version; không tự duyệt; trạng thái phản ánh về chủ hồ sơ; không yêu cầu tạo hồ sơ giả |
| 15 | [ ] Bổ sung theo yêu cầu | Chủ hồ sơ | Đăng ký có needs_changes | Đọc lý do; sửa đúng thông tin/giấy tờ thực sự thiếu; gửi lại | Phiên bản mới, không ghi đè snapshot đã duyệt |
| 16 | [ ] Sửa thông tin gian hàng đã duyệt | Chrome Seller | Quản lý → Gian hàng → chỉnh sửa công khai | Chỉ sửa trường thật cần cập nhật; lưu; Buyer mở gian hàng | Nội dung đồng bộ; không mở lại gian hàng bị Admin đình chỉ |
| 17 | [ ] Thay đổi sản phẩm/tồn kho/vận chuyển chưa có nghiệm thu UI | Chrome Seller | Quản lý sản phẩm hoặc Cài đặt vận chuyển | Chỉ thực hiện cập nhật kinh doanh thật; kiểm tra bên Buyer sau lưu | Giá/đơn vị/tồn kho/phí đúng; không tạo sản phẩm/đơn giả; không lặp nghiệp vụ đã nghiệm thu |
| 18 | [ ] Hồ sơ công khai và ảnh đại diện | Tài khoản chủ hồ sơ | Cá nhân → Sửa hồ sơ | Chỉ sửa thông tin thật; ảnh chỉ khi người dùng muốn upload | Dữ liệu giữ sau reload, tài khoản kia chỉ thấy trường công khai |
| 19 | [ ] Follow/unfollow UI còn thiếu bằng chứng | Seller/Buyer | Hồ sơ người kia | Chỉ thay đổi quan hệ khi có chủ đích; quan sát hai bộ đếm/danh sách | Không đếm đôi; reload giữ quan hệ; sự kiện không được tự chuyển phát |
| 20 | [ ] Chat realtime/typing/read còn thiếu bằng chứng UI | Chrome Seller và Edge Buyer | Hộp thư → cuộc trò chuyện hiện có | Mở phòng khi đồng ý ACK đọc; trao đổi một nội dung thật cần gửi; quan sát bên kia | Đúng người/phòng, lịch sử/realtime/typing/read phù hợp; không gửi chuỗi thử |
| 21 | [ ] Quản lý nhóm chưa nghiệm thu UI | Chủ nhóm/thành viên thật | Nhóm → thông tin → quản lý | Chỉ thực hiện hành động thực sự cần: đổi tên/thành viên/chuyển chủ/rời/kết thúc | Đúng quyền, kết thúc chỉ đọc lịch sử, không lập nhóm giả |
| 22 | [ ] Notification target/ACK | Tài khoản nhận thông báo | Hộp thư → Thông báo | Chọn thông báo thật có target hợp lệ, đồng ý đánh dấu đọc; mở và quay lại | Đúng nội dung và quyền; số chưa đọc giảm đúng; target mất không làm trắng màn hình |
| 23 | [ ] Đăng/phát media và tương tác còn thiếu nghiệm thu | Chủ nội dung/người xem | Camera → Mô tả; feed/video; bình luận | Thực hiện một lượt với nội dung thật được phép, kiểm tra âm thanh/chuyển video và tương tác cần thiết | Không coi pending analysis là approved/no-match; chưa chạy khi Gallery/cache cần thiết còn thiếu; giữ quota |
| 24 | [ ] Khiếu nại/thay thế | Chủ video thật có trạng thái phù hợp | Quản lý video của tôi → chi tiết | Đọc lý do; gửi khiếu nại/thay thế khi có nội dung và quyền hợp lệ | Trạng thái/version đúng, quyết định cũ không tác động nhầm bản thay thế |
| 25 | [ ] GPS thực trên thiết bị | Chrome/Edge theo vị trí thật | Nông nghiệp quanh đây | Cho phép hoặc từ chối định vị; khi cần chọn thủ công; đổi bán kính | Quyền bị từ chối có lối tiếp tục; vị trí/khoảng cách không bị giả lập |

## Blocker vận hành cần tách riêng

| Vấn đề | Trạng thái / ảnh hưởng | Điều kiện tiếp tục |
|---|---|---|
| API source đang chạy cũ | R04 chưa thể nghiệm thu hợp đồng lưu mới trên phiên đang chạy; capability gate chặn lưu không tương thích | Host KIN\kaito nạp API-only bằng launcher hiện có, health đúng revision/capability, Outbox false |
| Edge phiên cũ tại session route; Seller có báo cáo màn hình trắng | Đúng UID chưa chứng minh hồ sơ/render bình thường; chưa đóng P0 chỉ bằng test/source | Nạp cùng source, kiểm tra session/reload/render bằng phiên đang giữ; cần host foreground nếu debugger vẫn hạn chế |
| Copyright worker | Không chạy trong lượt này; không giả phân tích | Gallery/cache đúng dữ liệu và phê duyệt vận hành thích hợp |
| Gallery/cache | Thiếu tài nguyên nghiên cứu gốc | ZIP có SHA256 đã xác định trong hồ sơ vận hành, chuẩn bị runtime ngoài workspace; không tự rebuild |
| ConAlign | Không chứng nhận mô hình khi dữ liệu chỉ có tương tác positive; không phải lỗi Popularity | Đủ điều kiện nghiên cứu hợp lệ, giữ nguyên thuật toán; ứng dụng vẫn có fallback đúng thiết kế |
| Chuyển phát thông báo | Outbox OFF, scope cũ khóa revision cũ, không được sửa/hash lại hoặc replay | Scope mới khớp API revision được người dùng phê duyệt riêng |
| Mute/star chat cá nhân, ảnh chat | Thiếu contract RTDB/private media; điều khiển được khóa | Thiết kế lưu/quyền được phê duyệt, không dùng public Cloudinary cho nội dung chat riêng |
| Xóa tài khoản | Không cho xóa một phần khiến còn dữ liệu/quan hệ mồ côi | Trusted coordinated cleanup được xác lập và cho phép hành động hủy thật |
| Dữ liệu cũ có nhãn TEST | Quan sát thấy sản phẩm tên cũ chứa TEST trên Admin, không phải lượt này tạo; không che bằng bộ lọc source | Chỉ xử lý khi chủ dữ liệu phê duyệt phạm vi thay đổi cụ thể; không tự đổi/xóa chứng từ hoặc dữ liệu nghiệm thu |

Danh sách này không chuyển các kiểm tra đọc thông thường sang người dùng. Báo cáo
cuối sẽ cập nhật cột trình duyệt sau tích hợp cùng source, giữ riêng PASS thực tế,
kiểm tra kỹ thuật, bằng chứng cũ, thao tác chưa chạy và blocker.
