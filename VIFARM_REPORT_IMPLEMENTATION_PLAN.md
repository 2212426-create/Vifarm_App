# ViFarm — kế hoạch triển khai theo báo cáo

Mốc: 2026-12-21. Kế hoạch cuốn chiếu, giữ nguyên 33 chức năng và kiến trúc. Đọc cùng [GAP_ANALYSIS](VIFARM_REPORT_GAP_ANALYSIS.md). **Đã chốt nguồn yêu cầu**: `ViFarm_Nhom32_ChinhSua/32_BaoCaoToanVan.docx` (SHA-256 `ee2c7d15930d6f0bd5d43dd6346a50a5d8d28fb2a335aa5fc949795716b623da`); R00 đã hoàn tất định danh/trích xuất/ánh xạ. Nghiệm thu F01–F33 vẫn phụ thuộc bằng chứng thực thi, không chỉ mapping.

Không ghi đè source Downloads, không dùng source D:, không publish Rules, thay IAM, xóa dữ liệu/migration production hoặc bật production Outbox. Kiểm thử có fixture chỉ trong project demo được guard; fixture không được coi là dữ liệu/hiệu quả production. Không sửa nghiên cứu hoặc Word để giảm phạm vi.

## Thứ tự triển khai

1. Giai đoạn 1: R01–R03, sửa lỗi người dùng và xác nhận core.
2. Giai đoạn 2: R04–R09, thương mại, giao tiếp, quản trị; chạy song song về lịch công việc khi không có dependency, không tự chia source/agent.
3. Giai đoạn 3: R10–R12, tích hợp bản quyền, gợi ý, Gemini và tiện ích; không thay giao thức nghiên cứu.
4. Giai đoạn 4: R13, tối ưu dựa trên số đo và hardening.
5. Giai đoạn 5: R14, nghiệm thu/diễn tập, tổng hợp evidence theo từng lớp.

## R00 — Chốt nguồn đối chiếu chính thức

- Giai đoạn/ưu tiên: 0/P0. Trạng thái: DONE — report identity và trace đủ 33 mã.
- Nguồn: `ViFarm_Nhom32_ChinhSua/32_BaoCaoToanVan.docx` (SHA-256 `ee2c7d15930d6f0bd5d43dd6346a50a5d8d28fb2a335aa5fc949795716b623da`).
- Đã kiểm: mục tiêu/phạm vi, Use Case, schema, NFR, phương pháp/giới hạn thực nghiệm và B/E; metadata và trace trong .tooling/report-audit/.
- Tiêu chí đạt: mapping 35 và specification 40 đủ F01–F33, report hash không đổi; không chỉnh báo cáo.
- Giới hạn riêng: workspace không có .git và remote chưa đối chiếu được; dùng filesystem manifest, không suy HEAD/uncommitted diff.

## R01 — Đóng/mở cửa hàng đúng phân quyền và render settings

- Giai đoạn/ưu tiên: 1 / P0. Trạng thái: IMPLEMENTED; unit/widget/Emulator đạt, Chrome mới chưa chạy.
- Mục tiêu/chức năng: F15, F24; đóng/mở cửa hàng đúng phân quyền và render settings.
- Nguyên nhân: Owner dùng suspended, không cho reopen closed; button full-width ở Row.
- Thành phần thay đổi: StoreModel; StoreRepository.updateStoreSettings; SellerStoreSettingsScreen.
- Triển khai: Owner active↔closed; suspended chỉ staff; kiểm UID trước commit; nút header có minimumSize hữu hạn.
- Phụ thuộc: Rules hiện tại, không publish.
- Tiêu chí nghiệm thu: Chủ đóng/mở được; outsider/đổi UID/unapproved/suspended bị chặn; render không lỗi.
- Kịch bản kiểm thử: Repository 3 test, widget 3 trạng thái, Emulator owner/staff state transitions.

## R02 — Xác nhận tương tác xã hội xuyên màn hình

- Giai đoạn/ưu tiên: 1 / P0. Trạng thái: READY.
- Mục tiêu/chức năng: F02–F04, F21, F31, F32; xác nhận tương tác xã hội xuyên màn hình.
- Nguyên nhân: Bằng chứng trước thiên về repository; chưa đủ rapid UI/rollback/counter.
- Thành phần thay đổi: Profile/Video/Comment/Saved repositories, Home/Profile/Library UI.
- Triển khai: Dùng thực giao dịch và listener hiện có; chỉ sửa khi tái hiện; account-keyed state và rollback sau lỗi.
- Phụ thuộc: Hai UID QA, Chrome mới.
- Tiêu chí nghiệm thu: Like/follow/save/comment khớp database/counter sau reload và đổi tài khoản.
- Kịch bản kiểm thử: Rapid tap, offline fail, unlike/unfollow/unsave, UID swap, comment/reply/delete.

## R03 — Feed, playback và upload cốt lõi

- Giai đoạn/ưu tiên: 1 / P0. Trạng thái: READY; live worker/media prerequisites pending.
- Mục tiêu/chức năng: F06, F07, F29; feed, playback và upload cốt lõi.
- Nguyên nhân: Đã có autoplay fix; chưa chứng minh đầy đủ upload→worker→playback và profile performance.
- Thành phần thay đổi: Video pool, upload_repository, Cloudinary adapter, worker integration.
- Triển khai: Giữ lifecycle/pool và moderation; đo media/status/range/codec riêng với API CORS; worker tài sản có quyền.
- Phụ thuộc: Media hợp lệ; runtime fingerprint/Cloudinary; QA.
- Tiêu chí nghiệm thu: Cold start, first/next frame, retry, sound, swipes/tabs ổn; pending không public.
- Kịch bản kiểm thử: Chrome/Android, timeout/dispose/race, failed upload/retry/replacement.

## R04 — Private store intake và đăng ký thực

- Giai đoạn/ưu tiên: 2 / P0. Trạng thái: IMPLEMENTED source/API/Flutter; unit và SDK/Rules Emulator có; UI E2E và bucket production chưa nghiệm thu.
- Mục tiêu/chức năng: F14; private store intake và đăng ký thực.
- Nguyên nhân: submitStoreRegistration đang chặn; public store document không phù hợp giấy tờ cá nhân.
- Thành phần thay đổi: Store registration UI/repo; API module intake; private storage adapter.
- Triển khai: Upload/read qua endpoint xác thực owner/staff; opaque document IDs, không public download URLs; metadata riêng tư; versioned submit; giới hạn MIME/signature/size; orphan retention có kiểm soát.
- Phụ thuộc: R00 phạm vi hồ sơ; private storage cấu hình thật; không tự sửa IAM/Rules live.
- Tiêu chí nghiệm thu: Draft→private upload→submit pending bền vững; outsider không đọc; timeout/retry không trùng.
- Kịch bản kiểm thử: Emulator/QA owner/staff/outsider, expired/replaced docs, UID swap, failed storage write.

## R05 — Xét duyệt gian hàng có transaction và audit

- Giai đoạn/ưu tiên: 2 / P0. Trạng thái: IMPLEMENTED trusted review/audit và Admin UI; fresh browser acceptance pending.
- Mục tiêu/chức năng: F14, F24; xét duyệt gian hàng có transaction và audit.
- Nguyên nhân: Admin và Flutter staff ghi approval trực tiếp trong khi Rules không cho.
- Thành phần thay đổi: StoreModeration.tsx; admin_store_review_screen; trusted API + audit.
- Triển khai: Client gọi API role-checked; expectedVersion, self-review deny, state machine, current submission/evidence, audit atomic; hiển thị lỗi có request ID.
- Phụ thuộc: R04; QA staff identities.
- Tiêu chí nghiệm thu: Duyệt/từ chối/yêu cầu bổ sung thành công đúng quyền; stale review bị từ chối; không giả approve fixture thành UI acceptance.
- Kịch bản kiểm thử: Admin/Moderator/User/Owner/Viewer, concurrent review, missing docs, resubmit và audit.

## R06 — Từ video/sản phẩm tới giỏ và shipping

- Giai đoạn/ưu tiên: 2 / P0. Trạng thái: READY cho QA store hợp lệ; production reconciliation gated.
- Mục tiêu/chức năng: F13, F15–F17, F33; từ video/sản phẩm tới giỏ và shipping.
- Nguyên nhân: Legacy product-store refs có dangling; workflow QA trước có fixture approved.
- Thành phần thay đổi: Product/store/cart/address/shipping repos và UI; outline related-products.
- Triển khai: Hoàn thiện owner CRUD/price/unit/stock/area/fee validation; canonical store lookup; fail-closed cho missing reference; chỉ chuẩn bị manifest legacy.
- Phụ thuộc: R01, R04–R05 cho store mới.
- Tiêu chí nghiệm thu: Tag → đúng sản phẩm/cửa hàng; address và shipping hợp lệ; không phí giả hoặc seller tùy ý.
- Kịch bản kiểm thử: CRUD product, decimal/min/step/variant, area reject, pickup, stale shipping revision, cart UID isolation.

## R07 — Checkout, thương lượng giá và xử lý đơn UI E2E

- Giai đoạn/ưu tiên: 2 / P0. Trạng thái: READY.
- Mục tiêu/chức năng: F18–F20; checkout, thương lượng giá và xử lý đơn ui e2e.
- Nguyên nhân: Success checkout đã có Chrome; negotiation và seller status UI âm còn thiếu.
- Thành phần thay đổi: QuoteRepository, OrderRepository, service.cjs, seller_orders/detail UI.
- Triển khai: Giữ server quote/receipt/reservation; chạy UI gửi báo giá, phản hồi/currentVersion, accept, trạng thái buyer/seller; sửa contract khi tái hiện.
- Phụ thuộc: R06; hai QA accounts; R04–R05 nếu test new store.
- Tiêu chí nghiệm thu: Đúng giá/phí/tồn/receipt, duplicate retry cùng order; không âm tồn; terminal transitions đúng.
- Kịch bản kiểm thử: Expiry/change-price/stock race, cancel/restock once, concurrent accept, outsider, delivery thất bại/return theo thiết kế.

## R08 — Chat và notifications bền vững

- Giai đoạn/ưu tiên: 2 / P0. Trạng thái: READY.
- Mục tiêu/chức năng: F11, F12, F30; chat và notifications bền vững.
- Nguyên nhân: Legacy membership chưa reconcile; full idle/leave/unread UI chưa đủ.
- Thành phần thay đổi: ChatSession, ChatRepository, GroupChatRepository, RTDB/Firestore Rules và outbox.
- Triển khai: QA renew lease, listeners, direct/group permissions, ACK/idempotent delivery; production outbox vẫn OFF.
- Phụ thuộc: QA demo project + worker chỉ Emulator; manifest legacy read-only.
- Tiêu chí nghiệm thu: Hai UID gửi/đọc/seen, group membership revoked đúng, notifications read/count sau reload.
- Kịch bản kiểm thử: 55s lease expiry, renew failure, logout/UID swap, remove/leave/outsider, worker restart/replay/contention.

## R09 — Admin nghiệp vụ và số liệu thật

- Giai đoạn/ưu tiên: 2 / P1. Trạng thái: READY.
- Mục tiêu/chức năng: F09, F24, F25; admin nghiệp vụ và số liệu thật.
- Nguyên nhân: Read-only smoke không chứng minh edit/review; không dùng số giả khi aggregation thiếu.
- Thành phần thay đổi: React auth-provider, Dashboard/Users/Products/Reports/Campaigns; API.
- Triển khai: Kiểm role server + UI, campaigns/telemetry thực, counters có nguồn và missing state, audit thao tác.
- Phụ thuộc: R05; moderator/admin/viewer QA; dữ liệu QA hợp lệ.
- Tiêu chí nghiệm thu: Ordinary user denied; mỗi mutation có quyền và audit, analytics khớp facts.
- Kịch bản kiểm thử: Role changes mid-session, moderation/report actions, campaign expiry, telemetry dedupe, missing metric.

## R10 — Tích hợp bản quyền đúng giao thức nghiên cứu

- Giai đoạn/ưu tiên: 3 / P1. Trạng thái: PLANNED integration; không chỉnh thuật toán.
- Mục tiêu/chức năng: F08–F10, F28; tích hợp bản quyền đúng giao thức nghiên cứu.
- Nguyên nhân: Worker/checkpoint/reference provenance chưa được xác minh live mới.
- Thành phần thay đổi: Python fingerprint worker/queue adapters; copyright UI/Admin.
- Triển khai: Đọc protocol/catalog hiện hành; chạy asset được phép; đối chiếu SHA exact/Hybrid outputs và assetVersion; moderator quyết định; giữ thuật toán/metric gốc.
- Phụ thuộc: Worker runtime/dependencies và authorized assets; R00 report; private evidence access.
- Tiêu chí nghiệm thu: UI hiển thị evidence/reference đúng version; similarity không bị trình bày thành kết luận quyền sở hữu.
- Kịch bản kiểm thử: Upload→analysis→queue→review→appeal/replacement→audit; byte/assetVersion mismatch.

## R11 — Gợi ý online và Gemini trung thực

- Giai đoạn/ưu tiên: 3 / P1. Trạng thái: PLANNED integration; giữ protocol offline.
- Mục tiêu/chức năng: F05, F07, F25, F26; gợi ý online và gemini trung thực.
- Nguyên nhân: Offline metrics không chứng minh adapter online; fallback/disabled engine có thể gây hiểu nhầm.
- Thành phần thay đổi: RecSysService; Python API service/checkpoint metadata; Node ai.cjs.
- Triển khai: Xác minh health/models/provenance, authenticated interactions và public-approved filtering; tách fallback khỏi model; Gemini thật chỉ với key/quota được cấu hình.
- Phụ thuộc: R00; RecSys runtime/checkpoint/catalog; Gemini credentials có sẵn, không in log.
- Tiêu chí nghiệm thu: Có bằng chứng model phục vụ real request hoặc ghi rõ fallback; không metric/schema/hashtag giả.
- Kịch bản kiểm thử: Timeout/empty/UID spoof/token revoke, no model, real-model request; Gemini MIME/schema/quota failure.

## R12 — Tiện ích nông nghiệp và khám phá

- Giai đoạn/ưu tiên: 3 / P2. Trạng thái: READY.
- Mục tiêu/chức năng: F22, F23, F33; tiện ích nông nghiệp và khám phá.
- Nguyên nhân: Chưa có UI acceptance journal/location/weather mới.
- Thành phần thay đổi: JournalRepository; NearMe; WeatherRepository(Open-Meteo); geocoding.
- Triển khai: Hoàn thiện theo nguồn hiện tại; permission/privacy, real coords, TTL/cache/offline; không đổi sang proxy cũ chỉ vì có Python weather route.
- Phụ thuộc: Location/network permissions; QA location hợp lệ; R00 scope.
- Tiêu chí nghiệm thu: Journal ownership/shared đúng, weather từ nguồn thật, location denied có empty/error hữu ích.
- Kịch bản kiểm thử: CRUD entries/privacy, lat/lon boundary, network failure/cache/refresh, denied location.

## R13 — Tối ưu UI, ổn định và bảo mật theo số đo

- Giai đoạn/ưu tiên: 4 / P1. Trạng thái: READY theo từng lỗi tái hiện.
- Mục tiêu/chức năng: F01–F33, đặc biệt F27/F29; tối ưu ui, ổn định và bảo mật theo số đo.
- Nguyên nhân: Style tests khác device; chưa có bộ đo cùng workload; nhiều config cũ cùng tồn tại.
- Thành phần thay đổi: AppTheme/layout; launcher/IDE configs; Rules tests; telemetry/profiling.
- Triển khai: Chỉ sửa regression đo được; exact CORS, UID guards, không widen Rules; ghi môi trường và phân biệt debug/profile/release.
- Phụ thuộc: Các luồng P0 ổn; Android/device truy cập được.
- Tiêu chí nghiệm thu: Không overflow ở kích thước mục tiêu; error/permission states rõ; có raw profile evidence.
- Kịch bản kiểm thử: Cold/warm first frame, swipe/memory/network, keyboard/resize/theme, role/UID transitions.

## R14 — Nghiệm thu và chuẩn bị bảo vệ

- Giai đoạn/ưu tiên: 5 / P0. Trạng thái: BLOCKED tổng thể; tiếp tục theo từng workstream.
- Mục tiêu/chức năng: F01–F33; nghiệm thu và chuẩn bị bảo vệ.
- Nguyên nhân: Chưa nghiệm thu toàn bộ sản phẩm; Android và đúng report còn gate.
- Thành phần thay đổi: FINAL_TEST_RESULTS; IMPLEMENTATION_TRACKER; DEFENSE_DEMO_GUIDE.
- Triển khai: Liên kết từng F→scenario→test log/screenshot/QA diff; rehearsal buyer/seller/staff; đóng gaps bằng bằng chứng, không sửa báo cáo giảm scope.
- Phụ thuộc: R00–R13; QA accounts/runtime/assets; thiết bị.
- Tiêu chí nghiệm thu: Không còn P0 chưa giải quyết; mỗi chức năng có trạng thái và evidence thật; trình diễn theo vai trò.
- Kịch bản kiểm thử: Fresh Chrome + Android, negative authorization, database before/after, user acceptance và rollback walkthrough.

## Điều kiện đóng nhiệm vụ

“Code xong”, unit, widget, HTTP, Emulator, browser repository integration, UI E2E, thiết bị và production smoke là các cột độc lập. Một lớp PASS không lấp chỗ NOT RUN của lớp khác. Chỉ đóng một F-code sau khi đáp ứng các tiêu chí thật của báo cáo đúng phiên bản; không nâng chức năng lên “hoàn thiện” chỉ dựa vào màn hình/API tồn tại.

Production migration hoặc Rules rollout, nếu cần, phải là bước tách biệt với manifest, backup scope, dry-run, preimage check và rollback đã chuẩn bị để người dùng xem xét. Bước chuẩn bị và kiểm Emulator được tiếp tục trong phạm vi hiện tại; không tự triển khai live.
