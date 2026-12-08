# ViFarm — Full system stabilization checkpoint

> Latest scoped update: [VF-23/VF-26/VF-27 reopened](SOCIAL_DELIVERY_REOPEN_REPORT.md). Prior Social/Delivery and USER ACCEPTANCE PASS conclusions are withdrawn. USER ACCEPTANCE: **PENDING**. Current APK/tests/evidence are in the scoped update; earlier counts and hashes below remain historical checkpoints.

Ngày: 05/12/2026. **VIFARM SYSTEM STATUS: PARTIAL**. Đây là checkpoint có triển khai sửa mã và kiểm thử; chưa phải nghiệm thu phát hành. Follow Feed production, giao dịch, giấy tờ riêng tư và kiểm thử nhiều vai trò vẫn bị chặn. Không có ALL PASSED.

## Phạm vi và bằng chứng

- HEAD `1b6c583efc876bca4da4321e6089a10ff900ff4c`; working tree vốn có staged/unstaged/untracked changes. Không reset, commit, push, merge, deploy Rules/Indexes hoặc sửa Word.
- Đã khảo sát 24 phân hệ ở lớp source/dependency; inventory gồm **52 screen Flutter, 54 route declarations, 9 trang Admin, 8 HTTP endpoint**. Tổng 69 entry point (screen + trang + endpoint), không phải 69 chức năng đã nghiệm thu. Xem [inventory](FUNCTIONAL_INVENTORY.md), [matrix](SYSTEM_TEST_MATRIX.md).
- **36 vấn đề** được ghi nhận: P0 12, P1 20, P2 4, P3 0; 19 có thay đổi code/guard, 15 BLOCKED. Chỉ một lỗi lockfile được đóng PASS trong phạm vi tái lập dependency; các sửa khác vẫn PARTIAL hoặc BLOCKED ở lớp nghiệp vụ. Không tính 19 code changes thành 19 workflow đã hoàn thiện. [Bug register](BUG_REGISTER.md), [counts](evidence/qa-counts.json).
- Không có hành trình E2E nghiệp vụ nào được nghiệm thu đầy đủ: **0/10**. Thiếu tài khoản test được cấp quyền và phạm vi ghi dữ liệu; không dùng account đang đăng nhập để tạo Follow, đơn, báo giá, chat hoặc upload nghiệm thu.
- Đã đọc báo cáo Database/UIUX/Marketplace/Transaction/VF21. `walkthrough.artifact.md` không tìm thấy. Các PASS cũ được dùng đối chiếu, không thay thế kiểm thử phiên này.
- Legacy Android xác minh tại `apps/mobile-android`; [101 tham chiếu schema](evidence/legacy-schema-references.json). Không chuyển nguồn dữ liệu Flutter sang legacy.

## Follow Feed và ba tab

Nguồn quan hệ chính thức trong Flutter là `profiles/{uid}/following/{targetUid}`, mirror `profiles/{targetUid}/followers/{uid}`; ID document là UID đích, không lấy danh sách từ follower counter. Không thay bằng collection giả hoặc đọc toàn bộ profiles.

`followingAuthorIdsProvider` nay theo dõi stream quan hệ theo auth session; Feed cập nhật khi Follow/Unfollow, retry và refresh làm mới cả nguồn quan hệ. Repository dùng chung public-query policy, chia tập ID theo giới hạn triển khai hiện tại; tập quá 300 authors trả lỗi rõ thay vì âm thầm cắt bớt. Đây vẫn là giới hạn cần giải pháp phân trang/server khi quy mô lớn.

| Tab | Truy vấn / môi trường | Kết quả |
|---|---|---|
| Dành cho bạn | `videos`: `isPublic == true`, `moderationStatus == approved`, `status == active`, limit 50; timestamp-desc, fallback document-ID giữ cùng predicates | **PASS cho đọc/hiển thị tại thời điểm smoke**: APK cuối có video thật; log public-page count=8. Toàn bộ pagination/lifecycle vẫn PARTIAL |
| Lâm Đồng | Cùng public policy, lọc địa danh theo schema hiện có trong phạm vi bounded candidates | **PARTIAL**: baseline/query tests giữ nguyên; chưa có ảnh runtime mới hợp lệ trong phiên này |
| Follow | Đọc stream `profiles/{uid}/following`, sau đó public videos theo author IDs | **BLOCKED**: quyền Published chưa lấy được; bằng chứng VF21 đã có relation permission-denied. Lần smoke mới không xác nhận được tab Follow do thiết bị bị sử dụng đồng thời. Không kết luận FIXED |

Log runtime xác nhận `signedIn=true`, Firebase `mytiktokclone-f9789`, Firestore `(default)`, RTDB `https://mytiktokclone-f9789-default-rtdb.firebaseio.com`, Cloudinary cloud `dbxinpidm`. Không ghi ID token/credential. [Diagnostics](evidence/android-final-diagnostics.log).

Public timestamp query có `failed-precondition` thật; fallback public document-ID đọc thành công, không phải mở quyền để né `permission-denied`. Không deploy index. Fallback có giới hạn không chứng minh đã có complete pagination cho mọi dữ liệu/quy mô.

## Thay đổi đã triển khai

| Phạm vi | Thay đổi / lý do | Giới hạn nghiệm thu |
|---|---|---|
| Follow | Stream quan hệ canonical, auth-scoped, retry đồng bộ | Published permission chưa giải quyết |
| Comment | Transaction comment/reply/counter; ID retry ổn định; delete idempotent; không mất draft khi lỗi; busy guard | Memory Firestore tests không chứng minh server Rules/concurrency thật |
| Video Like | Relation và counter video/profile cập nhật nguyên tử theo trạng thái cũ; retry không đếm lặp; lỗi notification sau ACK không báo thao tác chính thất bại | Rules production có thể từ chối counter cross-user; không mở rộng quyền |
| Public content | Search thêm active; hashtag dùng public query thay `approved OR public`; hồ sơ người khác public/approved/active; ID từ document; hidden/inactive bị chặn ở source card | Đây là defense-in-depth; Database vẫn phải kiểm soát quyền |
| Avatar | Mirror users dùng canonical `avatarUrl`, giữ profile aliases trong batch | Upload/Auth photoURL thật chưa nghiệm thu |
| Auth | Email login từ chối banned và signOut; Google không chép email riêng tư vào public profile | Không thay thế Rules hoặc kiểm thử refresh/restored session toàn diện |
| Xóa tài khoản | Chặn trước mọi hành động phá hủy vì quy trình cũ xóa profile trước khi Auth có thể từ chối recent-login | **Workflow BLOCKED**, cần backend xóa đồng bộ; không gọi đây là hoàn thiện chức năng |
| Upload | Bỏ gọi mock AI/fingerprint/hash giả khỏi production upload; validate HTTPS/metadata; pending mặc định; metadata batch; pending không tạo public mirrors | Kiểm duyệt thủ công/server phải nghiệm thu. Không tự approve video; Cloudinary service không đổi |
| Journal | Actor/parent-owner checks; unlink đúng `relatedJournalId`; lỗi rollback thay silent catch; kiểm tra batch limit | Private-entry Rules vẫn có lỗ hổng local, production chưa xác minh |
| Weather | Reject HTTP200 malformed; không giả 0°C/clear; cache có nhãn/place đúng | Probe thời tiết thật chỉ là một thời điểm |
| Admin | Sửa lockfile thiếu typings, không đổi version dependency đã khóa; guard banned; cấu hình Firebase thiếu hiển thị lỗi rõ thay trang trắng | Cần env thật và vai trò test để login/read/write nghiệm thu |

Danh sách chính xác 17 file `lib` thay đổi so với hash đầu phiên: [task-source-changes.json](evidence/task-source-changes.json). Thêm `test/system_stabilization_test.dart`, thay test-support transaction delete, thêm Emulator observations. Admin thay `package-lock.json`, `src/main.tsx`, `src/components/auth-provider.tsx`. Các file dirty khác có thể thuộc baseline trước, không quy toàn bộ cho phiên này.

## Kết quả kỹ thuật

| Kiểm tra | Kết quả thực tế | Bằng chứng |
|---|---|---|
| `flutter test --no-pub` | **PASS: 209 PASS, 6 SKIP**, baseline 189/6 được bảo toàn; 20 test mới bảo vệ lỗi cụ thể | [log](evidence/flutter-test.log), `test/system_stabilization_test.dart` |
| `flutter analyze --no-pub` | **PARTIAL: 0 error, 0 warning, 64 info**; CLI exit 1 vì info, không báo clean exit | [log](evidence/flutter-analyze.log) |
| `flutter build apk --debug --no-pub` | **PASS**, assembleDebug 15.6s | [log](evidence/flutter-build.log) |
| Feed Emulator contract | **PASS: 21 cases**, fixture policy riêng | [log](evidence/feed-contract-emulator.log) |
| Repository Rules Emulator | **FAIL security**: 8 quan sát xác nhận, gồm 7 quyền sai và 1 từ chối thao tác chat hợp lệ; không phải 8 security PASS | [observations](evidence/repository-rules-observations.json), [log](evidence/system-emulator.log) |
| Admin `npm ci` | Ban đầu FAIL do lock thiếu typings; sau repair PASS, version cũ không đổi | [lock repair](evidence/admin-lock-repair.log) |
| Admin `npm run lint` | PASS; script thực tế là TypeScript `tsc --noEmit`, không phải ESLint | [log](evidence/admin-typecheck.log) |
| Admin build | PASS; bundle-size warning còn; output QA tại `.dart_tool/admin-qa-dist` | [log](evidence/admin-build.log) |
| Admin browser | PARTIAL: trước trang trắng/invalid-api-key; sau lỗi cấu hình rõ, không uncaught page error; login/role actions BLOCKED | [browser evidence](evidence/admin-browser.json), [ảnh](evidence/admin-config-error.png) |
| Admin tests | NOT RUN: package không có test script | Inventory/package source |
| Python official tests | **FAIL: Ran 20, errors 35**, chủ yếu thiếu torch; chỉ Python 3.15 khả dụng | [log](evidence/python-tests.log) |
| RecSys health thật | BLOCKED engine: `recsys_disabled`, missing torch; không seed/mock engine để PASS | [health](evidence/recsys-health.json) |
| Flutter RecSys integration với server local thật | **FAIL: 1 PASS, 3 FAIL, 2 SKIP**. Gợi ý rỗng do engine disabled; fake-token expected401 nhưng503 khi verifier không lấy được public key. Fail-closed, không phải token được chấp nhận | [log](evidence/recsys-flutter-integration.log) |
| Public production read-only probes | PASS trong phạm vi constrained guest reads videos/products/stores/ads; journals public ACK empty; không chứng minh private/write policy | [reads](evidence/public-production-reads.json) |
| Cloudinary public media HEAD | PASS cho 2 video + 1 ảnh sản phẩm HTTP200; upload mới NOT RUN | [media](evidence/public-media-head.json) |
| Weather API | PASS cho probe Open-Meteo thật tại preset Lâm Đồng, không giả định GPS đã hoạt động | [probe](evidence/weather-live-probe.json) |

Sáu skipped tests mặc định thuộc `recsys_api_integration_test.dart`: cần `RECSYS_API_URL` và `IT_MODE`; auth-off còn cần user có lịch sử. Đã thử server thật riêng và giữ nguyên kết quả FAIL nói trên; không xóa/skip thêm test để giữ baseline. Unit/widget tests dùng I/O doubles, không thay thế E2E/Rules; RTDB interception trong API test chỉ ngăn truy cập tunnel production, HTTP RecSys vẫn thật.

## Security và những phần chưa thể triển khai an toàn

Phân biệt bốn nguồn: root repository Rules; alternate `firebase/firestore.rules`; Emulator feed fixture; **Published production chưa được cung cấp**. Local Emulator phát hiện guest đọc private video, self-role escalation, forged order, takeover sellerId, RTDB room không kiểm membership, group outsider message access, private journal-entry leak và recipient ChatList write bị từ chối. Không chứng minh production có cùng policy, cũng không được bỏ qua các lỗi local này.

Alternate Rules có UTF-8 BOM khiến compile raw FAIL; chỉ strip trong memory khi khảo sát policy, không sửa nguồn lén. Không đề nghị deploy nguyên bộ Rules hiện tại. [Permission matrix](FIREBASE_PERMISSION_MATRIX.md) ghi path/query/get-list-create-update-delete, vai trò, đề xuất tối thiểu và rollback. Feed fixture có owner-only Following read nhưng không phải diff sẵn sàng deploy lên Published chưa biết.

Commerce vẫn cần trusted backend xác minh token/role/price/quantity/stock/idempotency/cancellation. Không cho buyer sửa stock để chạy thử. TX-01–22 **BLOCKED runtime**; giữ nguyên báo cáo transaction trước. Private documents/chat media cần authenticated asset gateway, signed upload/access, retention/delete; public URL không được bảo vệ bởi folder hay Firestore ACL. Không upload giấy tờ thật. Worker fingerprint audio dựa file size vẫn là prototype, không phải nhận dạng âm thanh production.

## Android và APK cuối

- Xiaomi 24069RA21C/peridot, Android 16/API36, wireless ADB; application ID `com.example.toptop_flutter`, version 1.0.0+1. Cài cuối thành công; package `lastUpdateTime=2026-12-05 12:31:05`.
- APK: [app-debug.apk](../../build/app/outputs/flutter-apk/app-debug.apk). SHA256 `9B43E10B90E7E6C65A79FC4B379FF26AA855B640EC476571D1693A6CB51805FB`. [Manifest](evidence/apk-manifest.json).
- [Ảnh Home mới](evidence/android-final-home.png) xác nhận video hiển thị trên APK vừa cài. Cart empty, Marketplace cards, profile, inbox, notification, orders/quotes empty có ảnh smoke nhưng chỉ chứng minh render tại thời điểm chụp; chưa chứng minh hành động hoặc hai vai trò.
- Chuỗi kiểm thử tab bị nhiễu do điện thoại được dùng đồng thời; ảnh ngoài ViFarm đã xóa. Các file mang tên `follow`/`foryou-return` không chứng minh đúng tab, không dùng làm PASS. Đã dừng automation, không tiếp tục điều khiển khi chưa xác nhận thiết bị rảnh. [Route launch records](evidence/android-final-routes.json) chỉ là intent ACK, **không phải route acceptance**.
- Diagnostic có một `Unhandled Exception: permission-denied` lúc 12:33:48; stack chưa thu hồi được trước khi log buffer thay đổi. Chưa gán nguyên nhân cho Follow hoặc màn hình nào khi không có bằng chứng. Đây là phát hiện runtime cần tái hiện trên thiết bị dành riêng; không che giấu bằng empty state.
- Back Gesture, offline recovery, upload, Follow transition, Like/Comment ACK, role writes và complete journeys trên APK cuối: NOT RUN/BLOCKED; không dùng unit test hay ảnh baseline thay bằng chứng mới.

## Kết luận theo phân hệ

| Kết luận | Trạng thái |
|---|---|
| AUTH STATUS | PARTIAL |
| VIDEO FEED STATUS | PARTIAL |
| FOLLOW FEED STATUS | BLOCKED |
| VIDEO PLAYER STATUS | PARTIAL |
| SOCIAL INTERACTION STATUS | PARTIAL |
| PROFILE STATUS | PARTIAL |
| SEARCH STATUS | PARTIAL |
| CHAT STATUS | PARTIAL |
| GROUP CHAT STATUS | PARTIAL |
| MARKETPLACE STATUS | PARTIAL |
| CART STATUS | PARTIAL |
| ORDER STATUS | BLOCKED |
| QUOTE STATUS | BLOCKED |
| INVENTORY STATUS | BLOCKED |
| JOURNAL STATUS | PARTIAL |
| TECHNIQUE LIBRARY STATUS | PARTIAL |
| LOCATION AND WEATHER STATUS | PARTIAL |
| AI AND RECSYS STATUS | BLOCKED |
| ADMIN WEB STATUS | PARTIAL |
| FIREBASE SECURITY STATUS | FAIL — local policy; Published BLOCKED |
| CLOUDINARY STATUS | PARTIAL |
| PRIVATE DOCUMENT STORAGE STATUS | BLOCKED |
| ANDROID RUNTIME STATUS | PARTIAL |
| FULL SYSTEM REGRESSION STATUS | PARTIAL |
| USER ACCEPTANCE STATUS | NOT RUN |

## Đầu vào cần để tiếp tục checkpoint

1. Admin cung cấp nội dung và version/timestamp **Firebase Console → mytiktokclone-f9789 → Firestore Database → (default) → Rules → Published**, cùng Realtime Database → Rules của URL runtime. Chỉ sau khi so sánh mới tạo production diff, thử cả allow/deny bằng Emulator và xin phê duyệt deploy. Không tự deploy.
2. Cấp Account A/B, Seller có gian hàng test, Moderator/Admin và phạm vi collection/document được phép ghi; ưu tiên project/emulator test phù hợp. Không cần gửi token/service-account key vào chat hoặc client. Dành thiết bị Android riêng trong phiên nghiệm thu.
3. Admin Web cần cấu hình Firebase hợp lệ từ hạ tầng hiện có; không dùng env giả để nghiệm thu login. RecSys cần Python/runtime tương thích torch và khả năng xác minh public keys; không nâng phí hay dependency hàng loạt.
4. Chốt backend giao dịch và private-media gateway theo Spark/hạ tầng được phép; chưa có triển khai đáng tin cậy thì giữ blocker. Account deletion cần quy trình coordinated cleanup/retry trước khi mở lại thao tác.
5. Sau reviewed Rules/backend rollout: Follow-01–14, TX-01–22, role denial, E2E-01–10 và Android offline/back/player regression. Kiểm tra lỗi runtime permission chưa có stack và các index có exception thực tế. Không yêu cầu migration/autoapprove hàng loạt.

Không có chi phí/dịch vụ trả phí mới được kích hoạt. `CloudinaryMediaService` SHA256 giữ nguyên `C6CF8524C5B012F4AB3001CE5541911740B7CF12571E3844FA2020140630C87A`. Firebase Spark, project và tài khoản Cloudinary không đổi. Tiến độ và blocker tiếp tục từ [CHECKPOINT.json](CHECKPOINT.json).
