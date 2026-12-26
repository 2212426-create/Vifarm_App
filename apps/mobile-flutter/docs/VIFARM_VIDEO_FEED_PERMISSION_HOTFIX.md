# VF-21 — Video Feed Firestore permission hotfix

Ngày 05/12/2026. Phạm vi chỉ Video Feed; không sửa Marketplace, Word, project/billing, Cloudinary account hoặc deploy Rules/Indexes. HEAD `1b6c583efc876bca4da4321e6089a10ff900ff4c`, working tree có thay đổi chưa commit từ các đợt trước.

## 1. Nguyên nhân đã chứng minh

**Query danh sách chưa có các điều kiện mà quyền đọc công khai production yêu cầu.** For You và Lâm Đồng dùng `videos.orderBy(timestamp DESC).limit(500/400)`, sau đó mới lọc moderation trong Flutter. Firestore Rules không lọc từng kết quả thay client: truy vấn có thể trả nội dung không được phép thì bị từ chối toàn bộ.

Bằng chứng quyền người dùng thông thường, không Admin SDK:

- Android trước sửa: `Query(videos order by -timestamp, -__name__)` → `PERMISSION_DENIED`; [cây giao diện lỗi trước sửa](video-feed-hotfix-evidence/before.xml).
- REST không token: query không điều kiện → HTTP 403 `PERMISSION_DENIED`; thêm đủ `isPublic=true`, `moderationStatus=approved`, `status=active` → đọc được 3 documents đại diện. [Query/payload và field thực tế](video-feed-hotfix-evidence/anonymous-firestore-probe.json).
- Query có đủ ba điều kiện + `orderBy(timestamp DESC)` → `FAILED_PRECONDITION` và link index do Firestore trả về. Đây là lỗi index riêng, không phải lý do permission ban đầu. [Bằng chứng](video-feed-hotfix-evidence/ordered-query-probe.json).
- APK sửa: log `project=mytiktokclone-f9789 database=(default) signedIn=true`, query bounded giữ ba điều kiện đọc server thành công, `public-page count=8`. [Log Android đã lọc](video-feed-hotfix-evidence/android-feed-diagnostics.log).

**Follow cũng bị ảnh hưởng:** đọc `profiles/{currentUid}/following` bị permission-denied. Trước sửa catch trả `[]`, làm lỗi quyền trông như chưa theo dõi ai. Sau sửa hiển thị error/retry; không tự tìm dữ liệu từ nhánh khác hoặc cấp thêm quyền.

Chưa có nội dung Rules Published nên chưa thể chỉ ra chính xác biểu thức/phiên bản Rules production. Quan hệ giữa điều kiện query và kết quả server đã được kiểm chứng bằng probe và APK; không suy ra toàn bộ chính sách quyền từ một số query. Không có bằng chứng lỗi do Cloudinary/player/mạng, hoặc auth chưa sẵn sàng trong phiên đã kiểm tra.

## 2. Truy vấn thực tế và Authentication

| Tab | Collection/path, điều kiện sau sửa | Rules liên quan và kết quả |
|---|---|---|
| Dành cho bạn | `videos`: isPublic==true, moderationStatus==approved, status==active, timestamp DESC, limit 50; khi **failed-precondition** thì cùng điều kiện/limit, bỏ orderBy, sort/rank trong trang công khai hữu hạn | Quyền công khai production chấp nhận nhánh fallback; Android có 8 video và phát video thật. Không fallback khi permission-denied. |
| Lâm Đồng | Cùng public candidate query; giữ heuristic địa danh/hashtag/caption/location hiện có. Model lấy region làm location fallback khi cần | Candidate được kiểm quyền tại server trước khi xét địa danh. Android mở video có metadata Lâm Đồng; không tuyên bố đây là tìm kiếm địa lý đầy đủ trên toàn bộ dữ liệu. |
| Follow | `profiles/{uid}/following` trước; videos cùng ba điều kiện public + authorId whereIn từng nhóm <=30; mỗi query limit50, sort/dedupe kết quả; tối đa 300 follow IDs trong lượt hiện tại | Quan hệ following bị production từ chối, nên chưa chạy đến video query thực bằng tài khoản này. **BLOCKED** quyền relationship; unit/emulator kiểm query video hợp lệ. |

Runtime dùng phiên đăng nhập đang có trên Xiaomi `24069RA21C`, Android 16/API36; UID nằm trong path chẩn đoán, không ghi token/credential. Không logout tài khoản đang dùng vì chưa có thông tin để đăng nhập lại. Guest đã kiểm bằng REST đúng Rules production; Android guest/sign-in/account switching thực **NOT RUN**.

Feed dùng `idTokenChanges` riêng và await khôi phục phiên trước đọc theo user; sign-in/out/đổi tài khoản/token refresh làm provider tải lại. Không dùng session cũ để hiển thị Follow sau khi đổi account. Public feed vẫn cho khách sau khi xác định session là null. Author/follow/likes/comments và ads là query phụ; lỗi của chúng không bị gán thành lỗi danh sách video. Follow relationship phụ trên avatar vẫn có thể bị deny dù video công khai phát được.

## 3. Quan hệ với các đợt trước và dữ liệu thật

- Trước VF-21, VideoRepository/VideoFeedProvider/AuthProvider không có diff so với HEAD. Đợt Transaction Integrity không sửa các query Feed này. Firebase provider chỉ đổi comment Storage; project/database vẫn giữ nguyên. Không có bằng chứng source của đợt Transaction Integrity tạo ra query hồi quy.
- Root `firebase.json` trỏ root `firestore.rules`; repo còn `firebase/firestore.rules`. **Cả hai cho đọc videos rộng hơn hành vi server đã quan sát**, nên không coi file repo là Published Rules. Không có lịch sử deploy/quyền console để xác định thời điểm production policy đổi. Cần Admin cung cấp bản Published/version để kết luận phần đó.
- Mốc hoạt động gần nhất có ảnh được lưu ở đợt VF-11–VF-14 (`marketplace-stabilization-evidence/feed-follow-existing-green.png`); không có commit sạch hoặc exported Rules tại mốc đó để tái tạo đầy đủ môi trường. Không reset/revert dự án để thử.
- Mẫu Firestore công khai có `isPublic` boolean, `moderationStatus` approved, `status` active, `timestamp` integer, `authorId`; có document thiếu region/location null, document khác có region Lâm Đồng và location Đà Lạt. Thumbnail có thể thiếu, Model có cơ chế Cloudinary thumbnail hiện có.
- Upload hiện ghi status active/isPublic true/moderationStatus; Admin Web thực tế là `src/pages/Moderation.tsx`, cập nhật moderationStatus. Admin có legacy default hiển thị approved khi field thiếu; hotfix **không** dùng default đó để cấp quyền hoặc tự duyệt video cũ. Chưa kiểm tra được tài liệu private/pending thật ngoài phạm vi được server cho đọc.
- Record thiếu một trong ba điều kiện public sẽ không tự được đưa vào feed. Nếu cần phục hồi legacy: Admin backup, dry-run phân loại theo bằng chứng trạng thái/quyền, duyệt từng nhóm và chuẩn bị rollback. Không chạy migration hoặc cập nhật hàng loạt approved.

## 4. File và logic sửa

[File/dòng hiện tại](video-feed-hotfix-evidence/CODE_REFERENCES.md), [hash trước sửa](video-feed-hotfix-evidence/before-source-hashes.json), [kiểm tra bảo toàn](video-feed-hotfix-evidence/preservation-checks.json).

- `repositories/video_feed_query.dart`: builder dùng chung cho mọi public query, ba predicate bắt buộc và limit50.
- `repositories/video_repository.dart`: áp dụng builder; fallback index giữ đầy đủ quyền và limit; history/interests là tín hiệu tùy chọn, lỗi được log riêng và không chặn public feed. Follow giữ lỗi thật. Recommendation payload chỉ là gợi ý ID; đọc từng canonical document bằng quyền client và server source, kiểm public/approved/active trước phát; bỏ ID bị xóa/deny mà không tin URL/metadata API. Không thay Recommendation algorithm/backend.
- `providers/video_provider.dart`: await phiên auth khôi phục, phản ứng token/account lifecycle, loading khi reload để không giữ nội dung của session cũ.
- `layouts/video_feed_screen.dart`: thông báo tiếng Việt, nút Thử lại đúng tab, empty riêng Follow/Lâm Đồng; header/navigation vẫn hoạt động khi một tab lỗi. Không tự retry vòng lặp.
- `widgets/video_player_widget.dart`: chỉ bắt/log lỗi side-effect telemetry không được ACK để không phát sinh unhandled future khi xem video; không đổi controller, autoplay, pause, overlay hoặc Follow ring.
- Tests: `video_feed_permission_test.dart` thêm 12 ca query, fallback, private/legacy, recommendation canonical, auth lifecycle, error/retry và tab độc lập. `test/firestore/` là emulator contract fixture/test runner, không phải Rules deploy.

Giới hạn: Feed vẫn là tập kết quả hữu hạn, không có cursor pagination hoàn chỉnh trước/sau hotfix. Khi thiếu index, trang chọn theo document ID rồi sort/rank trong trang; không đảm bảo newest trên toàn collection. Lâm Đồng heuristic chỉ xét trang public này nên có thể bỏ sót video cũ. Đây là fallback giảm chức năng được ghi rõ, không tải toàn collection để né Rules.

## 5. Security Rules và việc Admin cần làm

| Nguồn | Trạng thái |
|---|---|
| Root Rules và `firebase/firestore.rules` | Đã đọc, giữ nguyên hash. Không phù hợp để suy ra hành vi Published. |
| Published production Rules | **BLOCKED** quyền đọc console/export; đã hỏi người dùng cung cấp nội dung. Không deploy thay thế. |
| Rules của tests cũ | Dart doubles không chạy Security Rules; 177 PASS baseline không chứng minh quyền server. |
| Emulator VF-21 | Contract fixture tối thiểu: public active approved, owner/staff get theo quyền, owner following read; 21 ca PASS. Không dùng kết quả này gán cho Published Rules. |

**WAITING FOR ADMIN APPROVAL** cho thay đổi server nếu cần:

1. Export bản Rules Published và version/time, giữ backup nguyên vẹn; đối chiếu đúng database `(default)`. Bổ sung quyền **chỉ đọc quan hệ Follow của chính người dùng** nếu phù hợp với policy Published. Fragment tối thiểu cần xem xét bên trong match database:

```text
match /profiles/{userId}/following/{targetId} {
  allow get, list: if request.auth != null && request.auth.uid == userId;
}
```

Không thay quyền write hiện hành hoặc mở follower/following của mọi tài khoản. Cần merge với Published thật, chạy emulator lại với **toàn ruleset** và kiểm account test; fixture không phải bản production diff đã duyệt. Firestore allow được OR: không thêm deny rồi tưởng đã thu hẹp rule allow khác. Rollback bằng nguyên bản Published/version đã backup.

2. Index duy nhất cần bởi query triển khai đã có bằng chứng: videos COLLECTION, `isPublic ASC, moderationStatus ASC, status ASC, timestamp DESC`. [JSON đề xuất](VIFARM_VIDEO_FEED_INDEX_PROPOSAL.json), link tạo index nguyên gốc nằm trong log/ordered-query-probe. **Chưa tạo/deploy index**. Không đề xuất hàng loạt index Follow khi query thực chưa chạy tới đó. Probe region+order cũng thiếu index nhưng không phải query triển khai hiện tại nên không đưa vào JSON.
3. Sau khi index READY, retry Feed để kiểm nhánh ordered. Sau khi quyền Follow được duyệt, kiểm cả quan hệ và video query bằng client bình thường, bao gồm các ca từ chối. Nếu cần index Follow, chỉ chuẩn bị khi có failed-precondition cụ thể. Không dùng Admin SDK chứng minh client đọc được.

Tài liệu đã đọc: [Rules and queries](https://firebase.google.com/docs/firestore/security/rules-query), [Rules conditions](https://firebase.google.com/docs/firestore/security/rules-conditions). Không mở Firestore, bỏ kiểm duyệt, đổi project hoặc nâng Spark.

## 6. Kết quả kiểm thử

**Flutter: 189 PASS, 6 SKIP**, tăng 12 so với 177; giữ toàn bộ tests cũ. Sáu skip vẫn là integration RecSys thiếu `RECSYS_API_URL`/IT_MODE phù hợp. **Analyze: 0 error, 0 warning, 64 info**, exit1 do info. **Debug APK PASS**, 19.7s, đã cài và khởi động lại trên thiết bị thật. [Manifest/hash/version](video-feed-hotfix-evidence/BUILD_MANIFEST.json), [test log](video-feed-hotfix-evidence/flutter-test.log), [analyze](video-feed-hotfix-evidence/flutter-analyze.log), [build](video-feed-hotfix-evidence/flutter-build.log).

**Emulator: 21 PASS** gồm cho phép/từ chối bằng SDK client auth context. `withSecurityRulesDisabled` chỉ seed dữ liệu tổng hợp trong project demo Emulator; các assertions đều chạy qua Rules, không truy cập production. [Log](video-feed-hotfix-evidence/emulator-tests.log). Chạy lại: cài tooling vào `.dart_tool/vf21-tools`, đặt NODE_PATH tới node_modules, chạy Firebase CLI `emulators:exec --only firestore --project demo-vifarm-feed --config test/firestore/firebase.json "node test/firestore/feed_rules_test.cjs"`. Chỉ cho phép host `127.0.0.1:8185`; emulator không chứng minh composite index có ở production.

| Ca | Kết quả / phạm vi bằng chứng |
|---|---|
| FEED-01 | PASS cơ bản: For You tải server và phát thật; [ảnh](video-feed-hotfix-evidence/for-you.png), [video 8s](video-feed-hotfix-evidence/for-you-playback.mp4). |
| FEED-02 | PASS cơ bản: Lâm Đồng hiển thị/phát video có metadata khu vực; [ảnh](video-feed-hotfix-evidence/lamdong.png), [video 8s](video-feed-hotfix-evidence/lamdong-playback.mp4). Không chứng nhận recall toàn khu vực. |
| FEED-03 | BLOCKED: following permission-denied; [ảnh error/retry](video-feed-hotfix-evidence/follow.png), [XML](video-feed-hotfix-evidence/follow.xml), log runtime. |
| FEED-04 | PASS cho đường đã chạy For You → Lâm Đồng → Follow → For You; lỗi Follow không khóa hai tab khác. |
| FEED-05 | PARTIAL: đã vuốt sang video tiếp theo, từ loading đến ảnh nội dung mới; [ảnh sau tải](video-feed-hotfix-evidence/for-you-next-loaded.png). Chưa kiểm toàn bộ URL và lướt dài. |
| FEED-06 | PARTIAL: bounded page/limit đã test; chưa có cursor load-more hoàn chỉnh. |
| FEED-07 | PASS cho force-stop/start APK mới, auth được khôi phục và Feed tải lại. |
| FEED-08 | NOT RUN Android logout/login; auth stream lifecycle có unit test. |
| FEED-09 | NOT RUN account thật chưa Follow ai; unit test empty Follow PASS. |
| FEED-10 | NOT RUN empty dataset thật; widget/unit empty Lâm Đồng/Follow PASS. |
| FEED-11 | NOT RUN fault-inject mạng thiết bị; error/retry và phân biệt permission/index có unit test. |
| FEED-12 | PARTIAL: runtime dùng Firestore fallback, không có recommendation success log; unit kiểm canonical IDs và không có API. Chưa fault-inject service production. |
| SEC-01/07/09 | Public read và query mới đã được production chấp nhận (guest REST + signed-in Android); Follow vẫn BLOCKED. |
| SEC-02–06/08 | Emulator contract PASS cho private/hidden/pending/rejected/owner/staff và không tự duyệt. Đối chiếu toàn Published Rules và negative test production bằng account test còn BLOCKED. |
| REG-01/02 | Cloudinary service/upload flow tests PASS và hash nguyên; upload thật mới NOT RUN. |
| REG-03/04 | Overlay/green ring tests PASS. Android: [pause có Play](video-feed-hotfix-evidence/player-paused.png), [resume bỏ Play](video-feed-hotfix-evidence/player-resumed.png); ảnh/video autoplay không có overlay sai. Không thực hiện Follow write. |
| REG-05–09 | Suite regression Like/Comment/share/profile/technique/product-link liên quan giữ nguyên; hành trình ghi thực NOT RUN trong đợt này. |
| REG-10/11 | Cart/Marketplace regression automated PASS, source hashes đợt transaction giữ nguyên; không làm lại Marketplace. |
| REG-12 | NOT RUN lại Back Gesture trong đợt VF-21; bằng chứng trước ở transaction report, không gán thành nghiệm thu mới. |

Không có mock feed trong ứng dụng hoặc dữ liệu giả để nghiệm thu. UIAutomator không lấy được idle khi video chạy ở một số lần; không dùng XML cũ thay ảnh mới. Hai video quay màn hình và ảnh được lưu độc lập; ảnh tĩnh tự nó không thay bằng chứng phát.

## 7. Kết luận

| Hạng mục | Trạng thái | Giới hạn |
|---|---|---|
| FOR YOU FEED STATUS | PASS | Đã truy xuất server/phát thật ở phiên kiểm tra; recency toàn tập cần index. |
| LAM DONG FEED STATUS | PASS | Đã truy xuất/phát thật; heuristic trên bounded public page. |
| FOLLOW FEED STATUS | BLOCKED | Production từ chối quan hệ Following; cần Published Rules/Admin. |
| FIRESTORE PERMISSION STATUS | PARTIAL | Hai query công khai sửa được ở client; chưa đối chiếu toàn Rules Published. |
| SECURITY REGRESSION | PARTIAL | 21 contract tests PASS, chưa chứng nhận toàn policy production. |
| VIDEO PLAYER REGRESSION | PARTIAL | Play/overlay/ring hoạt động trong ca quan sát và suite; chưa hết lifecycle/error URL matrix. |
| MARKETPLACE REGRESSION | PARTIAL | Source bảo toàn và automated suite PASS; trạng thái Marketplace trước vẫn PARTIAL. |
| ANDROID RUNTIME | PARTIAL | Có video thật cho hai tab, Follow lỗi quyền; guest/logout/network matrix chưa chạy hết. |
| USER ACCEPTANCE | NOT RUN | Chờ người dùng nghiệm thu APK và Admin xử lý phần Follow/index. |
