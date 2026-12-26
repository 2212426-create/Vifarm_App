# ViFarm nhóm 32 — triển khai theo đề cương và nghiệm thu để sửa báo cáo

## Nhiệm vụ thực hiện trực tiếp bằng Codex

Root Windows: C:\Users\kaito\Downloads\Vifarm_App-master\Vifarm_App-master.
Repo: https://github.com/2212426-create/Vifarm_App. Baseline ZIP (2) và (3) cùng SHA-256 739d6f94f0cf499a1a9a01d97c75e4ac6a1e75b145df5fb0b65ee2d79c9ea116. Không dùng bản D:\Study\DACN\Vifarm_App đã sửa nhiều lần. Báo cáo: 32_BaoCaoToanVan_BoSungPhuLuc.docx (bản 80 trang, TC01–TC17, 28 tài liệu tham khảo); đề cương nguyên văn ở phần đầu. Firebase chính: mytiktokclone-f9789. Đối chiếu Rules live bằng quyền đọc với production-reference trong gói ViFarm_Nhom32_Codex_Database_Recovery.zip nếu có. Rules export không phải bản dump dữ liệu.

Mục tiêu: sửa app để đáp ứng đề cương, triển khai nghiệp vụ thật, chạy kiểm thử xuyên suốt và bàn giao minh chứng để cập nhật Word sau. Không chỉ lập kế hoạch, thêm health endpoint hay chạy analyzer. Giữ entrypoint lib/main.dart, cấu trúc monorepo, Flutter/React, Firebase/Cloudinary. Bổ sung backend Node.js/Express phục vụ nghiệp vụ ứng dụng. Giữ nguyên services/video-fingerprint và services/recsys (source, dataset, mô hình, benchmark, kết quả, cấu hình nghiên cứu); kiểm hash trước/sau; chỉ dùng API/queue/adapter ở app. Không thay thuật toán của thành viên khác.

## 1. Đối chiếu sơ bộ với ZIP đã đọc

| Mục đề cương | Source hiện có | Việc cần hoàn thiện |
|---|---|---|
| Flutter đa nền tảng | lib/main.dart, video_feed, video_upload, comments, profile | Khôi phục xem/đăng/tương tác, chạy Android/Web thật |
| Node/Express | ZIP có package.json của Admin Web, không có backend Node nghiệp vụ riêng; Python nghiên cứu có thật | Tạo API Node/Express và tích hợp qua Flutter; không port nghiên cứu |
| Gemini AI | gemini_service.dart:22 gọi AI với ảnh, :41 định nghĩa mockAnalyzeVideo (chưa thấy caller); video_description_screen.dart:163–210 gọi từ mô tả/ảnh bìa; Admin src/lib/gemini.ts phân tích mô tả | Phân tích video/khung hình thật, hashtag, server giữ key; phân biệt ngữ nghĩa và fingerprint |
| Chiến dịch Đà Lạt | video_repository.dart:89–105 lọc Lâm Đồng, :378–445 ưu tiên vị trí/hashtag; :921–938 ghi campaign_analytics; màn upload có _isDalatCampaign | Hoàn thiện nhánh xếp hạng, điều kiện chiến dịch và telemetry thật; nhánh shuffle/RecSys hiện có có thể bỏ qua ưu tiên |
| Video–sản phẩm | video_description_screen.dart:364 taggedProductIds, :992 nhập mã TextField; video_overlay.dart:73 hiện liên kết | Picker sản phẩm thực của gian hàng, kiểm quyền, luồng tới checkout |
| Nguồn gốc/chất lượng | ProductModel có region, description, category; chưa thấy trường riêng về nguồn gốc/chất lượng | Bổ sung thuộc tính cần thiết, phân biệt tự khai và xác minh |
| Giỏ, đơn hàng, báo giá | features/cart, orders, delivery, quote_requests, store | Khôi phục writer/Rules, giá, stock, reservation, trạng thái |
| Thời gian thực | chat_repository.dart, group_chat_repository.dart, notifications_screen.dart | Membership/session và Rules tương thích, gửi/nhận và thông báo mới |
| Admin React, thống kê | Dashboard.tsx:91–96 tính visits bằng baseline sin + registrations*6 + uploads*3; Ads.tsx đọc event quảng cáo | Bỏ số lượt truy cập ước lượng giả; thống kê event thật, Admin auth và quản trị |
| RecSys, gợi ý sản phẩm | video_repository.dart:35–85 gọi API tùy chọn, fallback sở thích | Giữ nghiên cứu; feed không phụ thuộc RecSys; gợi ý hàng liên quan theo dữ liệu |
| Cloudinary | Media/upload/playback services | Tối ưu bản phát, bảo toàn tệp nguồn |
| Thực nghiệm người dùng | Chưa đủ minh chứng trong báo cáo | UAT thật có đồng ý, ghi số người thực và nhận xét |

Dòng source theo ZIP, tìm symbol nếu đã đổi. Đây là kiểm tra tĩnh, chưa phải nghiệm thu.

## 2. Kiến trúc đích đề xuất

Flutter Android/Web và React Admin dùng Firebase Auth, đọc/listen trực tiếp dữ liệu được Rules cho phép. Node.js/Express (apps/api hoặc tên tương đương) + Firebase Admin SDK đảm nhận thao tác đặc quyền: commerce, chat membership/session, notification processor, Gemini, analytics. Firestore và RTDB tiếp tục là cơ sở dữ liệu chính; Cloudinary lưu media. Python fingerprint (SHA-256, pHash, DINOv2, Hybrid Union) và RecSys tiếp tục độc lập. Gemini phân tích ngữ nghĩa, không thay kết quả đối sánh bản quyền. Một URL HTTPS backend ổn định theo môi trường, không phụ thuộc localhost:8443, ADC cá nhân người dùng cuối hoặc thư mục máy cũ. Không nâng billing Firebase tự động; xác minh hosting/quota/chi phí trước khi chọn triển khai.

## 3. Thứ tự triển khai

### M0 — Baseline và database

- Xác định root, snapshot/hash, công cụ, branch nếu có .git; nếu ZIP không có git thì ghi nhận. Không reset/ghi đè dự án khác. Sao lưu Rules/index/source. Chỉ đọc dữ liệu production tối thiểu: field/type/count, không dump PII.
- Truy từng chức năng UI -> provider -> repository -> database path -> rule/query/index -> dữ liệu thật. Lập schema contract version hóa cho users/profiles, video/social, stores/products, cart/receipt/order/quote, membership/messages/notification/outbox. Chốt một firebase.json, Firestore Rules/indexes, RTDB Rules, Storage Rules; QA demo tách production.
- Duy nhất docs/VIFARM_OUTLINE_ACCEPTANCE.md ghi lỗi, file:dòng, nguyên nhân, thay đổi, test expected/actual, evidence, trạng thái và rollback. Không tạo hàng loạt báo cáo trùng lặp.

### M1 — Backend Node/Express làm việc thật

- Tạo package, lockfile, env example, hướng dẫn chạy, OpenAPI/contract, tests. Health/ready có ích nhưng chưa đủ. Verify Firebase ID token bằng Admin SDK, nguồn UID từ token; kiểm token thu hồi, trạng thái account, role, ownership, membership server-side; không tin request body tự khai UID/role. Validate input, 401/403/409/422/503, timeout, rate limit, CORS allowlist, requestId, log không PII/token.
- Đề xuất API: POST /v1/checkouts, POST /v1/orders/:id/actions, POST /v1/quotes/:id/accept, POST /v1/chat/rooms, POST /v1/chat/session nếu giữ trusted lease, POST /v1/ai/video-analysis, GET /v1/admin/analytics; tên cụ thể đối chiếu hợp đồng hiện hữu. Notification processor idempotent/retry/ACK; không cho caller tùy ý chọn người nhận.
- Firestore transaction và RTDB multi-path update đúng nghiệp vụ. Admin SDK có đặc quyền nên backend phải tự kiểm quyền và test outsider/revoked. Dùng một client API chung cho Flutter; auth refresh phù hợp; hủy khi đổi tài khoản. Kiểm checkout/chat thực sự gọi Node, không chỉ chạy route health. Không cần microservice riêng mỗi module.

### M2 — Sửa chức năng bị bất tương thích Firebase

- Commerce P0: writer trực tiếp order_repository.dart không khớp Rules hiện hành chặn write order/checkout receipt. Server tính giá, phí và tồn kho từ product/variant/shipping config, địa chỉ hợp lệ; xác định buyer/seller đúng UID; requestId idempotent; transaction reserve stock, order, receipt, cart; không trừ hai lần. State machine xác nhận/đóng gói/giao/hoàn thành/hủy, hoàn kho đúng một lần. Legacy thiếu receipt phải đối soát bằng dry-run, không tự set contractVersion hoặc inventoryState. Quote revision/expiry/accept atomic. Seller back về home, shipping lưu được.
- Chat P0: ChatMembers writer cũ first/second không khớp Rules yêu cầu schemaVersion, verified, epoch và account_access lease. Dùng backend đáng tin cậy bảo vệ membership/privacy, migration room cũ có chứng cứ. Không cho client cấp trusted membership hay mở root read/write. Test cá nhân, nhóm, seller, preview, ACK, unread/read, presence/typing, logout, người lạ, bị khóa. Giữ dữ liệu cũ.
- Notifications: outbox/event xác thực cùng giao dịch; processor idempotent tạo đúng người nhận. Client chỉ cập nhật trạng thái đọc hợp lệ. Kiểm like/comment/follow/chat/order sinh thông báo đúng một lần.
- Like/comment/follow: đối chiếu proof Rules và transaction relation/index/counter/author. Optimistic pending rollback nếu lỗi; chống tap trùng, soft-delete/reply đúng quyền, logout hủy listener. Không bỏ guard để nhanh.
- Feed: kiểm public/approved/active và mediaState, playbackUrl/videoUri; không tự duyệt pending_analysis. Nếu thiếu request/job thì dùng queue canonical thật qua adapter hiện hữu và quyền được duyệt, không tạo kết quả AI giả. Cursor/index, cache thumbnail, preload giới hạn, lifecycle controller; RecSys offline không chặn feed.
- Nearby: vị trí thật của store, ghép storeId, lọc bán kính chính xác; bỏ tọa độ giả; owner cập nhật vị trí. Kiểm permission/error/empty/retry.
- Rà toàn app: auth, profile, search, follow, saved, nhật ký, thời tiết, share, upload, marketplace, đăng ký gian hàng, sổ địa chỉ, đơn bán/mua, Admin. Chỉ sửa lỗi có chứng cứ, không đập bỏ giao diện.

### M3 — Hoàn thiện đề cương

**Gemini thật và tích hợp bản quyền**
- Soát GeminiService, video_description_screen, admin gemini.ts. Chuyển AI về Node, server env GEMINI_API_KEY/GEMINI_MODEL; SDK/model có hỗ trợ video hoặc trích khung hình và text theo tài liệu chính thức, kiểm quota. Không ship key Flutter/VITE, không log key; nếu đã nhúng key thật đề xuất owner rotate, không tự thay.
- Chọn video hoặc khung hình hợp lệ, phân tích summary/category/hashtags; trả JSON đã validate, người dùng chọn hashtag. Bảo vệ MIME/size, timeout, retry hữu hạn, rate limit, input không đáng tin, chống SSRF; không gửi video trái quyền. Lỗi API không gắn nhãn thành công; cho nhập hashtag thủ công và tuân thủ luồng kiểm duyệt hiện tại. Nếu chỉ gửi ảnh bìa phải mô tả đúng là ảnh bìa. Không dùng mockAnalyzeVideo production.
- Dùng request/assetVersion đúng contract fingerprint đã có; worker nhận job và ghi kết quả thật, Admin xử lý và khiếu nại. Không thay ngưỡng, mô hình, benchmark hay tự bỏ gate. Nếu worker chưa có runtime, nêu blocker/kết nối; test video nhóm có quyền sử dụng.

**Chiến dịch địa phương**
- Tái sử dụng _calculateLamDongScore/_sortVideos/_calculateVideoScore, recordCampaignView/Click, tab Lâm Đồng và _isDalatCampaign. Sửa ưu tiên trong tập đã qua quyền/kiểm duyệt, không ghi đè thuật toán RecSys. Chuẩn hóa vùng/hashtag/campaign ID; nếu cần bổ sung cấu hình thời hạn, region, trạng thái, weight do Admin quản lý, user không tự đặt weight. Nhãn chiến dịch/link hàng thật.
- Test active/expired, local/nonlocal, guest/auth, offline/online RecSys, video private/pending. Đếm view/click thật, không spam event.

**Video–nông sản–gian hàng**
- Thay nhập mã sản phẩm thủ công bằng picker hình/tên/giá từ gian hàng đã duyệt của người đăng. Giữ taggedProductIds, server/Rules kiểm quyền và trạng thái. Chạm video -> chi tiết -> giỏ -> đặt hàng -> seller xác nhận.
- Nguồn gốc/chất lượng: field mô tả do chủ shop cung cấp, có trạng thái tự khai/xác minh nếu phù hợp; không tạo chứng nhận giả. Field mới optional và versioned, không điền giả cho hàng cũ. Tìm/lọc danh mục, địa phương, giá; gợi ý hàng phù hợp dựa vào dữ liệu thực. Không mở rộng thanh toán online tùy tiện.

**Admin và dữ liệu thực**
- auth-provider.tsx: local_demo cô lập production; kiểm role qua server, chặn user thường, viewer chỉ đọc, moderator đúng nghiệp vụ, admin quản trị; không whitelist email/UID hoặc đổi IAM/role.
- Dashboard.tsx: bỏ công thức sin + registrations*6 + uploads*3, không Date.now() thay timestamp thiếu. Dùng event thật (view đủ điều kiện, session/account, đăng ký/upload/report) theo ngày, định nghĩa chỉ số, idempotency/rate limit; không query toàn collection. Không có evidence thì hiện chưa có dữ liệu, không ước lượng rồi gọi là lượt truy cập. Tách ad impressions/views/clicks và campaign.
- Test quản lý user, gian hàng, sản phẩm, video, reports/moderation, chiến dịch. Chụp Admin thật, không local demo thay production.

### M4 — Tối ưu và nghiệm thu

- Mục tiêu kỹ thuật đề xuất: phản hồi UI <=100 ms, P95 tìm kiếm <=3s, 20 phiên đồng thời (đúng mục tiêu báo cáo), P95 nội dung đầu <=2s, first-frame cache hit <=0,5s. Đo cùng thiết bị/mạng/dataset/chế độ/workload; cold/warm, P50/P95, errors, memory, jank, RX. Chỉ báo kết quả đo thực, không khẳng định ngang TikTok/Reels/Shorts khi không benchmark cùng điều kiện. Giảm N+1, đọc bounded, cache UID, lazy load. Không flood production.
- Node unit/integration, Rules emulator Firestore/RTDB, Flutter analyze/test, Android/Web build/run, Admin npm ci/build. End-to-end UI Android/Chrome bằng hai user thường, seller, admin, outsider và dữ liệu test riêng. Phân biệt PASS unit/emulator/QA E2E/production.
- Trước rollout: gói duyệt một lần gồm Rules/index diff, migration dry-run từng path, backup, tác động, chi phí, rollback, version API và dữ liệu thử. Không Publish, deploy, đổi billing/ADC/IAM/role, commit/push hoặc ghi/xóa dữ liệu ngoài phê duyệt. Không reset DB. Sau duyệt, kiểm thử thật bằng tài khoản/test product cho phép.
- README từ clone mới: Node API, main.dart Android/Web, Web Admin, env không secret, một quy trình startup dev dễ dùng và URL backend deploy phù hợp; không cần tài khoản ADC cá nhân của người dùng cuối.

### M5 — Thực nghiệm nhóm người dùng thật

Mời tình nguyện người mua, nhà vườn/người bán, người tạo nội dung nếu có. Ghi số người thực, nhóm đối tượng, thiết bị, nhiệm vụ, thời gian, tỷ lệ hoàn thành, số lỗi, chấm dễ sử dụng 1–5 và phản hồi. Kịch bản: xem video -> chọn hàng -> giỏ -> đặt đơn thử -> seller xác nhận -> chat/notification -> tìm kiếm/địa phương; creator đăng video, AI hashtag; admin xem thống kê. Có đồng ý sử dụng dữ liệu ẩn danh, không bịa người tham gia/doanh thu, không dùng fixture/benchmark thay khảo sát. Nếu chưa tuyển đủ, ghi phạm vi thật.

## 4. Ma trận evidence để chỉnh báo cáo

Giữ TC01–TC17, cập nhật từng kết quả bằng bằng chứng mới, thêm các ca:

| Mã | Kỳ vọng | Minh chứng |
|---|---|---|
| TC12 | Checkout và seller xác nhận | Ảnh hai phía, receipt/audit ẩn PII, stock trước/sau |
| TC13 | Chat cá nhân gửi/nhận | Hai phiên, ACK, outsider bị chặn |
| TC14 | Chat nhóm | Hai thành viên và outsider, read/unread |
| TC15 | Thông báo mới | Event thật, đúng người nhận, dedupe/read |
| TC16 | Báo giá | Gửi/phản hồi/chấp nhận đúng revision |
| TC17 | Admin login | Firebase admin hợp lệ, user thường bị từ chối |
| TC18 | Gemini video và hashtag | Request thật, response JSON ẩn secret, UI và lỗi quota |
| TC19 | Chiến dịch địa phương | Active/expired, xếp hạng đúng, private/pending bị chặn, event |
| TC20 | Video gắn hàng | Picker quyền đúng, mở sản phẩm, giỏ |
| TC21 | Nguồn gốc/chất lượng | Owner nhập dữ liệu, buyer xem, phân biệt xác minh |
| TC22 | Thống kê Admin | Event gốc -> tổng đúng, không visits giả |
| TC23 | Bản quyền | Worker thật, kết quả/version/moderation |
| TC24 | Gợi ý video/sản phẩm | API online và fallback, tách Coat với ViFarm |
| TC25 | P95 tìm kiếm/20 phiên | Điều kiện, log, số lần, latency/error |
| TC26 | Playback | First frame, jank, memory theo cùng workload |
| TC27 | Thử người dùng | Số người thực, nhiệm vụ, phản hồi ẩn danh |

Không chuyển TC12–TC17 sang PASS chỉ bằng compile.

## 5. Bàn giao để chỉnh Word sau khi thực hiện

Duy trì docs/VIFARM_OUTLINE_ACCEPTANCE.md; tạo docs/report-evidence/ (ảnh thật ẩn PII, CSV/JSON kết quả kiểm thử và đo, contract API/schema/kiến trúc), docs/REPORT_UPDATE_FACTS.md có mục báo cáo -> dữ kiện mới -> bằng chứng -> trạng thái. Đối chiếu:

- Tóm tắt và Chương I: phạm vi, kết quả, phương pháp thực nghiệm thật.
- 2.1, 2.4.4: Node/Express nghiệp vụ + Python nghiên cứu; Gemini và Firebase. Không xóa FastAPI nếu RecSys vẫn dùng.
- Chương III: sơ đồ kiến trúc, checkout, chat/outbox, video/Gemini/fingerprint, schema/API đúng source; chỉ sửa các sơ đồ bị tác động.
- 4.1–4.2: môi trường chạy thật, ảnh video -> đơn, Admin, campaign, nguồn gốc, hashtag.
- 4.3: Bảng 13/14, Bảng 22 đối chiếu đề cương, P95/20 phiên, UAT. Không gộp số đo khác workload hoặc đổi kết quả thuật toán của thành viên khác.
- Chương V: kết luận dựa trên kết quả thật và giới hạn còn lại.
- Phụ lục A–E: cập nhật source/triển khai/case mới, giữ tuyên bố AI, prompt riêng; giữ bìa, đề cương gốc, năm chương, văn phong Nhóm 32; nguồn ngoài, số trích dẫn liên tục, render Word cập nhật mục lục.
- Không tự sửa Word trước khi có dữ kiện; gửi REPORT_UPDATE_FACTS.md, test matrix và ảnh cho người dùng chỉnh bản Word.

## 6. Tài liệu kỹ thuật chính thức

- Firebase Admin verify ID token: https://firebase.google.com/docs/auth/admin/verify-id-tokens
- Firebase session revocation: https://firebase.google.com/docs/auth/admin/manage-sessions
- RTDB Security: https://firebase.google.com/docs/database/security
- Firebase pricing: https://firebase.google.com/docs/projects/billing/firebase-pricing-plans
- Gemini API: https://ai.google.dev/gemini-api/docs (kiểm model, SDK, video understanding, structured output và quota trước tích hợp).

Bắt đầu M0 rồi M1/M2 ngay; tiếp tục M3–M5 khi đủ điều kiện. Nếu thiếu SDK, credential, mạng hoặc quyền, ghi blocker cụ thể và tiếp tục phần an toàn còn làm được. Bàn giao code/test thật, không dừng ở đề xuất, không bịa PASS hoặc kết quả nghiên cứu.
