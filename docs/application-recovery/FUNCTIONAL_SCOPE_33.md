# Functional scope F01-F33

Source: canonical F01-F33 mapping table in `32_BaoCao.docx`. The report is read-only. Repository/integration coverage is separate from full UI acceptance.

| ID | Report function | Acceptance boundary |
|---|---|---|
| F01 | Đăng nhập và khởi tạo phiên | QA SDK login/reload/logout and React Admin login; full consumer Auth UI pending |
| F02 | Hồ sơ và chỉnh sửa thông tin công khai | Full UI acceptance pending; refer to phase-2 evidence and functional tracker |
| F03 | Danh sách Followers / Following | Relation persistence QA; full followers/following list UI pending |
| F04 | Theo dõi/bỏ theo dõi và số đếm | Real repository follow and reload persistence QA; rapid UI toggle/unfollow pending |
| F05 | Tìm người dùng và video bằng chuỗi con | Full UI acceptance pending; refer to phase-2 evidence and functional tracker |
| F06 | Ba Feed video và vòng Follow | Full UI acceptance pending; refer to phase-2 evidence and functional tracker |
| F07 | Tải video và lưu metadata | Full UI acceptance pending; refer to phase-2 evidence and functional tracker |
| F08 | Prototype fingerprint pHash offline | Full UI acceptance pending; refer to phase-2 evidence and functional tracker |
| F09 | Kiểm duyệt video trên Admin | Admin video page read-only UI smoke; review decisions pending |
| F10 | Khiếu nại và thay thế video | Existing Emulator contracts; appeals/replacement UI pending |
| F11 | Chat cá nhân và chat người bán | Two-account Chrome repository send + Inbox render; full conversation UI/idle expiry pending |
| F12 | Nhóm và chia sẻ video trong nhóm | Chrome repository group send/add/remove/share; outsider denial Emulator; full UI pending |
| F13 | Chợ và chi tiết sản phẩm | Full UI acceptance pending; refer to phase-2 evidence and functional tracker |
| F14 | Đăng ký gian hàng | BLOCKED: secure verification-document intake is not configured; approved QA fixture is not registration acceptance |
| F15 | Quản lý gian hàng và sản phẩm | Seller product creation and shipping persistence QA; complete management UI pending |
| F16 | Giỏ hàng theo tài khoản | QA real cart repository + checkout render; full cart UI gestures pending |
| F17 | Sổ địa chỉ và mặc định | QA real address repository + checkout address render; full address editor UI pending |
| F18 | Checkout và xác nhận giao dịch | Chrome checkout selection/quote/confirm UI and exact replay; negative cases Emulator |
| F19 | Yêu cầu và thương lượng báo giá | Negotiated-quote contract Emulator; full buyer/seller negotiation UI pending |
| F20 | Đơn hàng và giao hàng hiện có | Chrome real repository seller/buyer lifecycle + stock/receipt reconciliation; full status UI pending |
| F21 | Kho kỹ thuật cá nhân | Save payload fix + commit failure regression; Chrome reload/account isolation; full library UI pending |
| F22 | Nhật ký mùa vụ | Full UI acceptance pending; refer to phase-2 evidence and functional tracker |
| F23 | Thời tiết nông nghiệp | Full UI acceptance pending; refer to phase-2 evidence and functional tracker |
| F24 | Quản trị người dùng / gian hàng | Admin login/regular-user denial + users/stores UI smoke; privileged edits pending |
| F25 | Chiến dịch quảng cáo | Full UI acceptance pending; refer to phase-2 evidence and functional tracker |
| F26 | Recommendation API và mô hình thực nghiệm | Full UI acceptance pending; refer to phase-2 evidence and functional tracker |
| F27 | Giao diện sáng/tối | Full UI acceptance pending; refer to phase-2 evidence and functional tracker |
| F28 | Hybrid Union / DINOv2 / SHA-256 nội dung | Full UI acceptance pending; refer to phase-2 evidence and functional tracker |
| F29 | Phát video và độ ổn định bộ nhớ | Inherited Chrome first-video playback evidence; no repeated performance acceptance |
| F30 | Thông báo hoạt động | Chrome real notification read/ACK and demo delivery; production Outbox OFF; full notification UI gestures pending |
| F31 | Thích và bỏ thích video | Chrome real Like write/counter/reload QA; rapid toggle and cross-screen UI pending |
| F32 | Bình luận và tương tác bình luận | Chrome real Comment write/counter QA; complete reply/moderation UI pending |
| F33 | Nông nghiệp quanh đây | Full UI acceptance pending; refer to phase-2 evidence and functional tracker |
