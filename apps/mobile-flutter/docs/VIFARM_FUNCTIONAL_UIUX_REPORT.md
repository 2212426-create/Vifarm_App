# ViFarm — bàn giao chức năng và UI/UX

Ngày thực hiện: 04–05/12/2026, Asia/Saigon. Phạm vi: VF-01 đến VF-10 trên mobile Flutter.

## 1. Mốc mã nguồn và phạm vi bảo toàn

- Git HEAD: `1b6c583efc876bca4da4321e6089a10ff900ff4c`.
- Working tree đã có nhiều thay đổi staged/unstaged trước phiên này, gồm Cloudinary và các bản sửa trước. HEAD không đại diện riêng cho bản APK vì các thay đổi chưa commit.
- Đã kiểm tra status, log, diff và các báo cáo/sửa đổi trước; không reset, commit, push hoặc merge.
- Không sửa Word, Admin Web, Firebase Project, Billing Plan, tài khoản Cloudinary hoặc deploy Rules/Indexes. Không thực hiện Database Audit toàn diện.
- Giữ nguyên `lib/core/services/cloudinary_media_service.dart`. Ảnh/video công khai tiếp tục dùng Cloudinary; không chuyển về Firebase Storage.
- Firebase Spark là baseline do người dùng cung cấp; phiên này không truy cập Billing Console để xác nhận độc lập.

## 2. Kết quả theo yêu cầu

Các đường dẫn dưới đây tương đối với thư mục ứng dụng. **PARTIAL không có nghĩa là đã nghiệm thu trên hai tài khoản hoặc đã xác minh server.**

### VF-01 — chat cửa hàng: PARTIAL / nghiệm thu hai chiều BLOCKED

- Hiện trạng/nguyên nhân có bằng chứng: PublicStoreScreen đã truyền `store.ownerId`, không có bằng chứng ở luồng này rằng Store ID được truyền thay UID. Tuy nhiên `chatProfileProvider` đọc `public_profiles`, trong khi app không có writer cho collection đó; hồ sơ được lưu ở `profiles`. Điều này giải thích tên/avatar không đồng bộ trong mã.
- File: `features/chat/{providers/chat_provider.dart,repositories/chat_repository.dart,models/chat_read_state.dart,services/open_seller_chat.dart,layouts/chat_screen.dart,layouts/inbox_screen.dart,widgets/chat_bubble.dart,widgets/chat_list_tile.dart}`, `features/store/layouts/public_store_screen.dart`, `features/products/layouts/product_detail_screen.dart` dưới `lib/`.
- Thay đổi: dùng hồ sơ chuẩn, kiểm tra người nhận tồn tại/không rỗng/không tự nhắn trước khi mở chat; không dùng Store ID dự phòng cho UID. Giữ room ID sắp xếp hai UID để mở lại hội thoại hiện có. Hiển thị pending trong lúc chờ write ACK, giữ draft khi lỗi, phân biệt permission-denied. Ghi ChatList hai bên trong cùng multipath update; truyền `isRead` đến Inbox, hiện dấu chưa đọc và sửa thao tác đánh dấu đọc của chat cá nhân sang RTDB. Transaction đọc kiểm tra messageId để tin mới đến sau snapshot không bị đánh dấu đọc nhầm.
- Phạm vi: chat cá nhân, tên/avatar thành viên dùng provider chung; không tự di trú node legacy.
- Tự động: test chat gửi thất bại/ACK/offline hiện có PASS; test mới kiểm tra race đọc và bảo toàn pin PASS.
- Runtime: chưa gửi/nhận bằng hai tài khoản A/B; chưa xác nhận message server hoặc chống trùng trong dữ liệu thực. **Không dùng Admin SDK để chứng minh quyền gửi.**
- Còn thiếu: file `../../database.rules.json` trong repo không có quyền cho `ChatMembers`, và ChatList chỉ cho chủ node ghi; multipath update sang ChatList người nhận sẽ bị từ chối nếu server dùng file này. Rules đang deploy chưa đọc được trong phiên này (không có Firebase CLI/kết nối quản trị sẵn dùng). Không nới quyền hoặc triển khai để che lỗi; cần đối chiếu Rules đang chạy và kiểm thử bằng hai tài khoản hợp lệ. Việc bỏ timeout `.info/connected` không giải quyết được điểm này.

### VF-02 — chia sẻ video nhóm: PARTIAL

- Nguyên nhân trong mã: VideoModel ưu tiên `videoId` trong payload hơn document ID; card gộp lỗi quyền/mạng với “không tồn tại”, chấp nhận cả URL làm ID và tự tạo player trước khi kiểm tra quyền. ChatBubble còn suy đoán room bằng độ dài UID; group message không có receiverId tương đương chat cá nhân.
- File: `features/chat/{repositories/chat_repository.dart,widgets/video_share_card.dart,widgets/video_share_bottom_sheet.dart,widgets/chat_bubble.dart}`, `features/video_feed/{models/video_model.dart,models/video_access.dart,layouts/single_video_screen.dart}`, `core/media/media_thumbnail.dart` dưới `lib/`.
- Thay đổi: document ID là định danh chính thức; kiểm tra tài liệu từ server trước chia sẻ; lưu metadata lấy từ document chuẩn, không để metadata caller ghi đè ID. Card theo dõi document, tách loading/deleted/private/moderated/network/invalid; không hiển thị thumbnail snapshot cho nội dung bị chặn. Nhấn card push đúng `/video/:id`; route phát kiểm tra quyền lại và giữ chat bên dưới. Thumbnail thật, nút phát, tác giả live; bỏ player tự phát ở từng bubble. Sheet chặn gửi trùng, giữ lỗi và bỏ các action giả; đường gửi qua UniversalShareBottomSheet tiếp tục dùng cùng repository.
- Tự động: test điều hướng gửi đúng group hiện có PASS; test canonical ID, policy truy cập và invalid URL PASS.
- Runtime: chưa nghiệm thu chia sẻ, mở/phát trong nhóm và tài khoản thứ hai; phát video feed thực tế đã quan sát được, không dùng kết quả này thay cho luồng chia sẻ.
- Còn thiếu: Rules server, tài khoản/thành viên nhóm hợp lệ và nghiệm thu sau restart. Client policy không thay thế Rules, cũng không thu hồi URL Cloudinary đã công khai trước đó.

### VF-03 — chi tiết sản phẩm: PARTIAL, lỗi render đã tái hiện và sửa

- Nguyên nhân chính đã tái hiện: Theme ViFarm đặt `OutlinedButton.minimumSize = Size(double.infinity, 52)`. Nút “Hỏi người bán” dùng ở trailing của ListTile làm trailing chiếm toàn bộ chiều rộng. Widget test với Theme ViFarm thật báo **“Trailing widget consumes the entire tile width”**. Đây là lỗi layout, không thể sửa chỉ bằng bổ sung deserialize/try-catch.
- File: `features/products/{models/product_model.dart,repositories/product_repository.dart,layouts/product_detail_screen.dart}`, `core/utils/data_value.dart`, `shared/widgets/safe_image.dart` dưới `lib/`.
- Thay đổi: giới hạn kích thước nút tại chỗ; đọc số legacy dạng chuỗi, Firestore Timestamp, list sai kiểu; không suy Store ID từ seller UID. Lưu sản phẩm thiếu storeId sẽ truy vấn cửa hàng theo owner; trang chi tiết lấy gian hàng chính thức theo chủ tài khoản. Album PageView, tồn kho, xem gian hàng, chat, giá niêm yết/giá tham khảo riêng, min quantity, loading/error/retry/not-found và SafeArea. SafeImage kiểm tra URI/host, giữ phần thông tin khi ảnh lỗi. Chặn hiển thị sản phẩm ẩn/chưa duyệt cho người không phải chủ.
- Tự động: product test với AppTheme Light/Dark, 320px, thiếu ảnh, quote, numeric variants và lỗi tải PASS. Bản test trước khi giới hạn trailing FAIL đúng lỗi gốc, giữ log làm bằng chứng.
- Runtime: đã thấy một sản phẩm “Dâu sấy” trống thân trước sửa; sau sửa đã mở được Dâu sấy niêm yết 100.000đ, ảnh thật, mô tả, thông tin cửa hàng và thanh giỏ hàng. Các lần chụp chưa đối chiếu document ID để khẳng định hai ảnh là cùng một document. Không khẳng định nguồn ảnh thực tế là Cloudinary khi chưa đối chiếu URL.
- Bằng chứng: `functional-uiux-evidence/product-before-fix.png`, `product-dau-say-after.png`, `product-layout-reproduction.log`.
- Còn thiếu: nghiệm thu runtime riêng sản phẩm báo giá 85.000đ, nhiều ảnh, variants, ảnh Cloudinary mới/URL Firebase cũ, sản phẩm không tồn tại và đủ các điểm vào. Không tạo sản phẩm giả để đánh dấu PASS.
- Tác động runtime: trong một lần điều hướng bằng tọa độ đã chạm thêm **1 đơn vị Dâu sấy vào giỏ** và nhận SnackBar thành công. Không xóa giỏ, không đặt hàng; chưa kiểm chứng độc lập dữ liệu server/restart của thao tác này.

### VF-04 — avatar: PARTIAL

- File: `features/profile/{repositories/profile_repository.dart,layouts/edit_profile_screen.dart}`, các provider/profile consumers liên quan, `features/auth/models/profile_model.dart` dưới `lib/`.
- Thay đổi: chọn → xem trước/xác nhận → Cloudinary → kiểm tra HTTPS → batch cập nhật avatar/avatarUrl của profiles và users, giữ các trường khác. Upload hoặc batch thất bại không ghi đè ảnh cũ. Auth photoURL chỉ đồng bộ cho đúng UID; lỗi Auth mirror vẫn là best effort và cần kiểm thử. Không xóa ảnh cũ bằng secret.
- Đồng bộ: chat cá nhân/nhóm/thành viên đọc hồ sơ chuẩn; feed và bình luận dùng profile stream sẵn có; tìm kiếm và follow list đọc avatar live thay snapshot. Hồ sơ dùng document ID làm userId khi trường payload thiếu. NotificationModel hiện chỉ có fromUsername, không có author UID/avatar; không tự suy danh tính từ username hoặc backfill production.
- Tự động: toàn bộ Cloudinary upload tests hiện có PASS; chưa có test tích hợp upload avatar thật + batch/Auth.
- Runtime/còn thiếu: chưa thay avatar tài khoản thật, chưa kiểm chứng secure_url server, restart, tài khoản khác và lỗi upload thật. Upload thành công trên HTTP test không phải chứng nhận Cloudinary production. Notification identity cần schema/backend bổ sung nếu muốn avatar tác giả.

### VF-05 — giao diện nhóm: PARTIAL; private media BLOCKED

- File: `features/chat/{layouts/group_chat_screen.dart,layouts/group_settings_screen.dart,widgets/video_share_card.dart,providers/chat_provider.dart,widgets/chat_bubble.dart}` dưới `lib/`.
- Thay đổi: AppBar có avatar/tên/số thành viên, tên và avatar người gửi live; input nhiều dòng, SafeArea, spinner/pending; icon theo theme. Tab video chia sẻ có query thật và card kiểm tra truy cập; album giữ query media hiện có. Ẩn mời bằng link/chức năng giả và quick action “tìm” chỉ quay lại thay vì kích hoạt tìm kiếm. Tìm tin trong group chat hiện tại vẫn hoạt động trên lịch sử đã tải; không thêm hệ thống nhắn tin mới.
- Quyền: giữ kiểm tra chủ nhóm/member/closed tại UI và repository hiện có; quyền thực thi cuối cùng vẫn phải do server Rules xác nhận.
- Bảo mật: tạm vô hiệu hóa gửi **ảnh chat cá nhân và chat nhóm** vì luồng cũ upload URL công khai. Cloudinary folder không phân quyền; Rules Firebase không bảo vệ URL CDN. Không mở rộng upload riêng tư ra CDN công khai. Ảnh đã gửi trước đây có thể vẫn là public URL; không tự xóa hoặc đổi dữ liệu đó.
- Tự động: các test chat/group cũ PASS; test policy video PASS. Chưa có golden/runtime nhóm Light/Dark hoặc bàn phím.
- Runtime/còn thiếu: nhóm thực, quản lý thành viên, overflow, keyboard và ảnh nhóm chưa nghiệm thu trên máy. Cần lưu trữ riêng tư/signed delivery do backend kiểm soát để bật lại gửi ảnh riêng tư. Upload avatar nhóm công khai hiện có cũng chưa được chứng nhận là lưu trữ riêng tư.

### VF-06 — kho kỹ thuật: PARTIAL

- Khảo sát: dữ liệu thực của app là tham chiếu video đã lưu trong `users/{uid}/saved_techniques`; chưa có model/repository bài viết độc lập. Không tạo CMS hoặc nội dung nông nghiệp mới.
- File: `features/saved_techniques/{repositories/saved_techniques_repository.dart,layouts/saved_techniques_screen.dart}`, VideoModel/thumbnail helper dưới `lib/`.
- Thay đổi: thẻ ngang có thumbnail nguồn, play, mô tả, crop/topic, tác giả live, trạng thái đã lưu và bỏ lưu. Theo dõi source realtime; phân biệt unavailable/deleted/denied/moderated/network mà không lộ metadata riêng tư. Có thể bỏ lưu cả tham chiếu nguồn đã mất; không tự xóa dữ liệu. Không dùng ảnh ngẫu nhiên hoặc dùng URL video không liên quan làm ảnh.
- Tự động: hai test 320px với AppTheme Light/Dark, nguồn mất/thiếu ảnh và bỏ lưu có giao diện thật PASS; policy video PASS.
- Runtime/còn thiếu: chưa nghiệm thu kho của tài khoản thật, mở đúng nguồn và source permission changes trên server. Không có screenshot kho thực để thay bằng mockup.

### VF-07 — tìm kiếm: PARTIAL; chuẩn bị index/legacy data BLOCKED

- Nguyên nhân: bản cũ tải một tập video/profile không theo từ khóa rồi lọc client; điều kiện approved **OR** public cho phép kết quả chưa duyệt/riêng tư; có hashtag trending hardcode, tab kỹ thuật dùng nguyên truy vấn video và UI trắng trên nền tối cố định.
- File: `features/search/{repositories/search_repository.dart,providers/search_provider.dart,layouts/search_screen.dart}`, `core/utils/text_utils.dart`; writer/index fields tại ProductModel, StoreModel, VideoModel, ProfileModel và UploadRepository dưới `lib/`.
- Thay đổi: UI theo theme, Back đúng stack, placeholder ViFarm, xóa từng lịch sử/xóa hết, lối tắt chợ/kho thật; năm tab có query thật. Kỹ thuật chỉ query farming_experience. Bỏ trending giả. Debounce 350ms, family autoDispose, kết quả theo query riêng; xóa kết quả cũ trong lúc nhập. Query prefix server, mỗi nhánh limit 20, gộp tối đa 20 và báo người dùng thu hẹp từ khóa; không tải toàn collection để tìm. Public/moderation/status filters phía query; policy kiểm tra lại video. Tìm có dấu/không dấu cho index normalized được ghi theo thao tác lưu thông thường; có prefix legacy trên field gốc.
- Index proposal: `VIFARM_SEARCH_INDEXES_PROPOSAL.json` (9 composite indexes), **chưa merge vào cấu hình gốc, chưa deploy**. Cần so với index đang chạy; index tự động một field của profiles vẫn cần được bật.
- Tự động: chuẩn hóa/prefix tiếng Việt và giới hạn index PASS. Không giả lập rằng Firestore đã có index.
- Runtime/còn thiếu: chưa nghiệm thu cả năm tab trên server; query có thể failed-precondition nếu chưa có index. Không dấu trên dữ liệu legacy thiếu searchPrefixes chưa đầy đủ; cần backfill được chủ dự án phê duyệt hoặc dịch vụ search phù hợp, không tự cập nhật production. Chưa có pagination vượt 20, tìm substring toàn văn hoặc màn hình All; các mục này không được gắn nhãn đã hỗ trợ.

### VF-08 — hồ sơ từ bình luận: PARTIAL, automated navigation PASS

- File: `features/comments/widgets/comment_tile.dart`, `features/profile/repositories/profile_repository.dart` dưới `lib/`; `test/comment_profile_navigation_test.dart`.
- Thay đổi: avatar/tên dùng cùng callback theo authorId, push route chính thức; tự mở /profile cho chính mình; xử lý author rỗng/hồ sơ đã xóa. Giữ route/video bên dưới; không đóng sheet hay xóa draft; không đổi Like/Reply/Delete.
- Tự động: bình luận chính và reply, avatar/tên mở đúng UID, Back giữ TextField draft PASS. Đây là widget/router test, chưa thay thế sheet/runtime thật.
- Runtime/còn thiếu: Android Back Gesture, sheet mở thật, vị trí cuộn và tài khoản bị xóa chưa nghiệm thu trên điện thoại.

### VF-09 — Back gian hàng: PARTIAL

- File: `features/store/layouts/public_store_screen.dart` và route gọi từ product/search/profile hiện có dưới `lib/`.
- Thay đổi: giữ một Back trên AppBar, pop nếu có stack; fallback marketplace chỉ khi không có màn trước. Loading/error có AppBar và retry; ảnh bìa/sản phẩm lỗi dùng SafeImage. Product route dùng store document thực, không seller UID dự phòng.
- Tự động: build/analyze không có error/warning; chưa có test route store đa điểm vào.
- Runtime/còn thiếu: chưa có ảnh hợp lệ chứng minh store Back. Một lần capture dự định store thực tế là feed và UI dump bị stale do uiautomator không idle; đã đổi tên và **không dùng làm bằng chứng store**. Chưa xác nhận Back/button/gesture ở từng điểm vào và fallback.

### VF-10 — Follow: PARTIAL, UI automated PASS

- Nguyên nhân: logic cũ ghi hai relation rời rạc rồi ghi counter hồ sơ người khác và notification; lỗi phần sau có thể báo thất bại dù relation đã ghi. Rollback gọi unfollow khi lock còn giữ nên không chạy. AnimatedSwitcher đặt key ở icon con thay vì child thực sự, do đó chuyển trạng thái không đúng như dự kiến.
- File: `shared/widgets/follow_button.dart`, `features/profile/{repositories/profile_repository.dart,providers/profile_provider.dart,layouts/profile_screen.dart,layouts/follow_list_screen.dart}`, `features/search/layouts/search_screen.dart`, `features/video_feed/widgets/video_action_bar.dart` dưới `lib/`.
- Thay đổi: transaction hai relation ID xác định, khóa theo cặp UID, từ chối tự follow/missing target; không ghi counter của người khác hoặc notification bằng client. Mobile profile đếm từ relation stream, tự cập nhật/rollback theo Firestore. Button dùng chung ở feed/profile/search/follow lists, scale nhẹ và switch 200ms, icon cộng/tick, label/màu, trạng thái bận, lỗi và reduced motion. Provider mới nhận record hai UID, không tách UID bằng dấu gạch dưới.
- Tự động: bốn test nút trên AppTheme Light/Dark, chống nhấn trùng, khôi phục sau lỗi, stream đồng bộ/tick, reduced motion và tự follow PASS. Không dùng test boundary để chứng minh transaction production.
- Runtime/còn thiếu: chưa chủ động follow/unfollow bằng tài khoản nghiệm thu. Cần kiểm tra Rules thật, follower count trên hai máy và khi mất mạng. Counter lưu trong profile dùng bởi Admin/consumer khác và notification cần backend tin cậy; phiên này không deploy backend hoặc cập nhật hàng loạt các counters cũ. Danh sách relation đọc trên mobile còn tải IDs để đếm realtime, cần cân nhắc backend aggregate khi số follower lớn.

## 3. Kiểm thử tự động và hồi quy

| Kiểm tra | Kết quả |
| --- | --- |
| Lần chạy bộ test hiện có trước khi thêm test phiên này | 83 PASS, 6 SKIP |
| Bộ test bàn giao | 104 PASS, 6 SKIP, không xóa/thay thế test cũ |
| Test mới | 21: functional/model/policy/product/read race 13; Follow 4; comment navigation 2; library Light/Dark 2 |
| Lý do 6 SKIP | Các test RecSys yêu cầu `--dart-define=RECSYS_API_URL`; không có endpoint tích hợp trong phiên này |
| `flutter analyze` | 0 error, 0 warning, 64 info; exit code 1, không coi là analyze sạch |
| `flutter build apk --debug` | PASS, exit code 0; assembleDebug 23,9 giây |
| Cloudinary regressions | Các test service/flow cũ PASS; CloudinaryMediaService không sửa. Các test HTTP có kiểm soát không phải upload production |
| Auth/cart/order/quote/store/journal/group/video | Bộ test hiện có PASS; runtime toàn bộ nghiệp vụ NOT RUN, không suy diễn từ test/build |
| Admin Web | Không sửa; kiểm tra/build web NOT RUN |

Log trong `functional-uiux-evidence/`: `flutter-analyze.log`, `flutter-test.log`, `flutter-build.log`, `product-layout-reproduction.log`. Bằng chứng runtime không dùng mockup.

## 4. Android runtime và APK

- Thiết bị: Xiaomi `24069RA21C` (peridot), Android 16 / API 36, arm64, ADB Wi-Fi.
- Môi trường cấu hình: Firebase `mytiktokclone-f9789`, RTDB `mytiktokclone-f9789-default-rtdb`; Cloudinary cloud `dbxinpidm`. Không thay tài khoản hoặc dự án; không chứng nhận Rules/Billing/Cloudinary access policy đang chạy từ các giá trị cấu hình này.
- Flutter 3.44.5; Dart 3.12.2. APK version `1.0.0+1`, applicationId `com.example.toptop_flutter`.
- Đã cài bằng `adb install -r`, giữ dữ liệu. Build UI thực tế tại 00:26:57 ngày 05/12/2026 có SHA256 `6066EEC40B38860AE371932934514F7709A173217526889F50F096A2D7680365`; screenshot Dâu sấy sau sửa thuộc build này. Bản này chưa bao gồm các chỉnh sửa unread cuối phiên.
- APK bàn giao mới nhất: `build/app/outputs/flutter-apk/app-debug.apk`; thông tin hash/build time ghi riêng trong `functional-uiux-evidence/APK_MANIFEST.json`. Không tự coi runtime của build trước là nghiệm thu APK cuối.
- APK cuối build lúc **00:38:09 +07:00, 05/12/2026**, SHA256 `74EAAF38D9057C9DC1E6A296FAEB47F64260E02681EE703F60B6F2B6E3FDD317`, 199.591.419 bytes. Đã cài đè thành công và mở lại, process 7484 còn chạy; screenshot `functional-uiux-evidence/final-apk-startup.png` cho thấy feed/video hiển thị. Bộ lọc log riêng process tại thời điểm kiểm tra không tìm thấy Exception/Error/assertion/overflow/PERMISSION_DENIED; không dùng quan sát ngắn này để kết luận toàn bộ runtime không có lỗi. Chưa chạy lại ma trận chức năng trên APK cuối.
- Kịch bản đã quan sát: khởi động app; dữ liệu Marketplace thực có sản phẩm; Dâu sấy trống thân trước sửa; Dâu sấy niêm yết hiển thị sau sửa; feed phát video thật; một thao tác thêm 1 đơn vị vào giỏ có SnackBar. Không tạo đơn/báo giá, không gửi tin, không đổi avatar hay giấy tờ.
- Có thời điểm trạng thái màn hình đổi giữa các lần đọc; đã gửi câu hỏi về sử dụng thiết bị song song. Không suy đoán người dùng đã nghiệm thu. Chưa có hai tài khoản A/B được xác định để thực hiện gửi/nhận hai chiều.

## 5. Hạn chế và công việc cần tiếp tục

1. Đối chiếu Rules đang deploy với node `ChatMembers/Chats/ChatList/typing/status` và Firestore group membership. Kiểm thử người dùng thông thường với hai tài khoản; không dùng Admin write bypass. Không tự deploy Rules.
2. Duyệt/index các query tìm kiếm, xác định kế hoạch bổ sung searchPrefixes cho dữ liệu legacy; không deploy hoặc backfill tự động.
3. Cần backend/storage riêng tư cho media tin nhắn và giấy tờ xác minh. Việc chặn upload public **không hoàn tất đăng ký cửa hàng**. Không upload CCCD/giấy phép lên Cloudinary công khai.
4. Cần backend counter/notification Follow nếu tiếp tục dùng các trường số đếm lưu sẵn trên Admin/consumer khác. Mobile hiện đọc relation thực; không giả báo rằng các consumer khác đã đồng bộ.
5. Chạy lại đầy đủ ma trận F trên APK cuối, hai tài khoản, Light/Dark và Android gesture; bổ sung ảnh chat, group share, group UI, library, search, Follow trước/sau, profile từ comment, avatar mới và store Back còn thiếu.

## 6. Kết luận riêng

| Hạng mục | Trạng thái |
| --- | --- |
| CODE IMPLEMENTATION | PARTIAL — có bản sửa cụ thể cho cả 10 mục; còn phụ thuộc Rules/index/private storage/backend và dữ liệu legacy |
| FUNCTIONAL VERIFICATION | PARTIAL — tự động PASS; chat hai chiều, share nhóm, avatar thật chưa nghiệm thu |
| UI/UX VERIFICATION | PARTIAL — test AppTheme Light/Dark và một số ảnh Android thật; chưa hoàn tất ma trận |
| CLOUDINARY REGRESSION | PARTIAL — test PASS, service bảo toàn; upload production NOT RUN |
| ANDROID RUNTIME | PARTIAL — đã chạy trên thiết bị thật; APK cuối chưa được nghiệm thu đầy đủ |
| USER ACCEPTANCE | NOT RUN — chưa có xác nhận người dùng |

Không kết luận toàn bộ yêu cầu đã hoàn thành hoặc được người dùng nghiệm thu.
