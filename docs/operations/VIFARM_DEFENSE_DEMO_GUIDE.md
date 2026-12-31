# ViFarm — hướng dẫn trình diễn bảo vệ

## Active Chrome run - 2026-12-23

Current accepted demonstration subflows now include the deployed RTDB candidate, Buyer/Seller direct text with unread/read receipts and reload/relogin, group text with recipient seenBy, and native Admin ban/unban of only the registered test Buyer with API denial/recovery. Profile bio and private journal/entry direct-link saves were repaired and retested on primary Firebase. Use the latest matrix and evidence in VIFARM_FINAL_TEST_RESULTS.md; older permission_denied/NOT_PUBLISHED notes are historical. No Rules republish or new Owner login is required.

The same test registry contains all new message IDs and one additional private journal entry; no cleanup was done. Both accounts remain normal users and Buyer was restored active. Outbox remains OFF, so an empty notifications screen is not notification-delivery acceptance. Media-dependent and private-document-dependent demonstrations have not been unlocked or accepted.

Host Chrome is connected on loopback CDP 9222. Buyer and Seller have been created through the actual primary-Firebase Sign Up UI and have separate browser contexts. Account/object registry: [.tooling/chrome-acceptance/production-test-registry.json](.tooling/chrome-acceptance/production-test-registry.json). No password/token is in this guide. The earlier missing-email/browser-launch paragraphs below are historical and do not block this run.

The agent executes C1-C10; the user is not asked to repeat a manual checklist. Existing C1-C10 and exact F01-F33 definitions remain the reference. Current outcomes and missing subcases are in the first matrix of [VIFARM_IMPLEMENTATION_TRACKER.md](VIFARM_IMPLEMENTATION_TRACKER.md). Primary URLs stay http://127.0.0.1:8082, http://127.0.0.1:3000 and http://127.0.0.1:8081; project mytiktokclone-f9789, real Cloudinary, Outbox OFF. Do not use the historical QA-fixture section for this run.

Continue from actual resources: pending Seller Store nXddG0E0wRdufq1XFtzR08Ieyy32 (v2); private journal POejQ6Tfl0cDvwWFxprU; group KhuM1zPP6MFkoLcDjXTJ. Three owned test addresses are retained, including two from the reproduced navigation defect. Test files under .tooling/chrome-acceptance/assets contain no personal papers. Do not submit/order/message anyone outside the two test accounts or clean up without approval.

C1/C2/C3/C5/C8/C10 have actual partial/subflow evidence; C4 video publish fails at Cloudinary; C6/C7 await legitimate store approval; C9 needs a valid staff login and private storage. Direct chat and group chat are separate: direct RTDB send fails, group Firestore text works both ways and survives reload. Notification delivery is not accepted while Outbox stays OFF. Remote video upload/playback failure does not block independent journal/weather/profile testing.

Runtime reuse: API/Admin remain live. Flutter uses the official existing run_vifarm.ps1 launcher with -Target chrome -DeviceId web-server -ApiUrl http://127.0.0.1:8081 and lib/main.dart. It was hot-restarted for source fixes. Do not replace it with the release build on local HTTP, weaken the HTTPS guard, or relaunch unnecessarily. Android/Gradle/APK/dataset remain paused.

## Production blocker follow-up

Cloudinary `dbxinpidm` / preset `toptopclone` is internally consistent but the account is disabled (HTTP 401 on upload and existing media). Private documents return HTTP 503 because `VIFARM_STORE_DOCUMENT_BUCKET` is not configured; public fallback is prohibited. Direct RTDB chat receives a valid API session but its root update is denied because the available deployed Rules snapshot lacks the reviewed `chat_delivery_events` branch and ChatList timestamp index. Store `nXddG0E0wRdufq1XFtzR08Ieyy32` remains pending version 2. Owner actions, risks and verification are listed in [.tooling/chrome-acceptance/production-blocker-request.md](.tooling/chrome-acceptance/production-blocker-request.md). No Rules, IAM, bucket, Cloudinary, Outbox or store status change was made.

## Historical host launch instructions


## Bước host cần thiết để agent trực tiếp nghiệm thu Chrome

Người dùng đã cho phép tạo Buyer/Seller mới và tài nguyên riêng `[VIFARM TEST]` qua UI. Agent chưa tạo tài khoản vì còn thiếu hai email hợp lệ do nhóm quản lý và Chrome trong sandbox thoát do GPU `Access denied` trước khi CDP sẵn sàng. Không gửi mật khẩu/token. Không dùng email fixture Emulator hoặc email của người khác.

Chạy lệnh này một lần trong PowerShell của Windows host (chỉ khởi động Chrome automation; không yêu cầu người dùng tự thực hiện checklist):

```powershell
Set-Location 'C:\Users\kaito\Downloads\Vifarm_App-master\Vifarm_App-master'
powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts/start_vifarm_acceptance_chrome.ps1
```

Kỳ vọng `CHROME_ACCEPTANCE_READY port=9222 ...`. Nếu lỗi, gửi thông báo lỗi đã che thông tin riêng tư; không dùng `--no-sandbox`, không tắt firewall, không thay ACL. Script giữ runtime 8081/8082/3000 nguyên trạng, dùng Google Chrome đã cài, profile kiểm thử độc lập ngoài source/Git, chỉ mở `about:blank`, không đăng nhập tài khoản cá nhân. Nếu port đã có tiến trình, script dừng và không kill/reuse tiến trình đó.

Sau khi host Chrome sẵn sàng và có hai email nhóm, agent sẽ thử kết nối, thao tác đăng ký qua UI và dùng hai phiên độc lập. Mật khẩu ngẫu nhiên chỉ dùng trong phiên kiểm thử, không ghi vào report/source/Git. UID và object ID thực tế sẽ được thêm vào registry tracker sau khi thật sự tạo; không điền ID giả trước. Không nâng Admin/Moderator; hồ sơ cần xét duyệt sẽ xin người dùng hỗ trợ đúng bước đó. Các phần tự kiểm thử thủ công bên dưới là phương án dự phòng, không phải yêu cầu người dùng chạy lại toàn bộ ứng dụng thay agent.

## Giai đoạn đang hoạt động: chỉ nghiệm thu Chrome / Firebase chính

Phần này thay thế thứ tự thực hiện của các gói host/Android/research bên dưới. **Tạm dừng Android, Gradle, APK và khôi phục dataset** cho đến khi người dùng xác nhận hoàn tất Chrome. Không chạy host preflight/build/inventory để bắt đầu checklist này. Không restart các dịch vụ đang chạy.

- Flutter: `http://127.0.0.1:8082`; Admin: `http://127.0.0.1:3000`; API: `http://127.0.0.1:8081`.
- Chỉ dùng tài khoản thật thuộc nhóm trong project `mytiktokclone-f9789`. Không dùng email fixture Emulator ở những phần hướng dẫn lịch sử.
- Outbox giữ OFF. Không đánh dấu notification delivery PASS nếu mới thấy outbox event hoặc chưa có notification thực sự. Không bật worker để hoàn thành test.
- Chưa có UID/role/store/product production được chỉ định cho agent thực hiện thao tác ghi. Người dùng đăng nhập trực tiếp; chỉ thao tác lên tài khoản, nội dung và gian hàng đã được nhóm cho phép. Không gửi mật khẩu/token.
- Chrome điều khiển từ sandbox chưa khả dụng: hai cổng CDP lịch sử không truy cập được, không phát hiện listener Chrome thuộc process hiển thị trong sandbox. Không tạo browser runner mới. Các bước UI dưới đây cần thực hiện trong cửa sổ Chrome của người dùng; chúng chưa được đánh dấu PASS.

### Một lượt thao tác liên tục, ít đổi tài khoản

Mở hai Chrome profile/cửa sổ riêng cho Buyer và Seller; dùng profile thứ ba cho Admin/Moderator. Không dùng nhiều tab chung một profile để giả lập hai tài khoản vì Firebase Auth chia sẻ phiên. Bắt đầu bằng các bước đọc; phần ghi chỉ trên đối tượng được phép.

| Lượt | Tài khoản / màn hình | Thao tác chính xác | Kết quả mong đợi / bằng chứng cần giữ |
|---|---|---|---|
| C1 — tài khoản/hồ sơ | Buyer; `/auth/login`, `/profile` | Đăng nhập; reload; mở hồ sơ, followers/following; chỉ sửa tên/avatar của mình nếu được phép; thử logout/login lại | UID và hồ sơ khớp; reload giữ phiên; logout không còn dữ liệu private. Ghi fullname trước/sau đã che PII, thời điểm và lỗi thực tế. Signup dùng email kiểm thử thật do nhóm quản lý; không dùng tài khoản người khác |
| C2 — feed/tương tác | Buyer; `/home`, `/search` | Phát video đầu; thao tác bật/tắt âm; chuyển 3 video; đổi tab rồi quay lại; vào hồ sơ tác giả; trên video thuộc nhóm, like/unlike, comment/reply, follow/unfollow, save/unsave, share | Video đang hiển thị phát; video cũ dừng; âm thanh đổi theo thao tác; counter/trạng thái đồng bộ sau reload. Share mở đúng video/sản phẩm. Ghi video ID, loại tương tác, trạng thái trước/sau, screenshot và Network lỗi; không tương tác thử lên người ngoài nhóm |
| C3 — tìm kiếm/thư viện/theme/địa chỉ | Buyer; `/search`, `/saved-techniques`, `/addresses` | Tìm người/video từ một ký tự, chuỗi con, có dấu/không dấu; tìm sản phẩm qua Marketplace; mở thêm trang kết quả; mở video đã lưu; thêm/sửa/xóa địa chỉ kiểm thử của mình; đổi default; chuyển light/dark/system | Kết quả đúng dữ liệu thật; có loading/empty/error/retry; không mất focus; default address và theme giữ sau reload; nội dung private không lộ sau đổi UID. Không điền vị trí/giá/phí giả để đạt PASS |
| C4 — upload Cloudinary | Seller; chức năng Upload trong app | Chọn MP4 rồi WebM hợp lệ thuộc nhóm; preview; nhập mô tả; gắn sản phẩm mình có quyền; upload một lần; ghi video ID và metadata; mở màn hình trạng thái | Byte upload thật, tiến độ từ transfer, thumbnail hợp lệ. Video pending/private chưa bắt buộc xuất hiện trên feed; chỉ kiểm feed/playback sau khi đủ trạng thái public/approved theo nghiệp vụ. Pipeline hoặc quyết định chưa chạy thì ghi đúng bước còn thiếu, không giả kết quả |
| C5 — hồ sơ gian hàng/private PDF | Seller chưa có gian hàng được duyệt; `/store/register` | Tạo/lưu nháp; chọn PNG/JPEG/PDF kiểm thử không có PII; thử hủy picker, file sai định dạng, >5 MiB; upload; reload draft; thay/xóa lựa chọn theo UI rồi lưu; thử retry khi có lỗi thật | Tên tài liệu và trạng thái hiển thị; file sai bị từ chối; hủy không mất lựa chọn; reload đúng document IDs; private bytes chỉ owner/reviewer đọc. Nếu Flutter chỉ hướng xem PDF sang Admin, ghi hạn chế owner PDF viewer, không chốt PASS. Nếu API báo `private-storage-unavailable`, ghi mã/request ID và dừng upload, không chuyển public storage |
| C6 — xét duyệt/quản lý | Admin/Moderator rồi Seller; Admin Stores, Seller `/seller/store`, `/seller/products`, `/seller/shipping` | Chỉ hồ sơ nhóm: mở private viewer; needs changes có lý do; Seller mở kết quả và bổ sung/resubmit; staff approve hoặc reject theo nhánh riêng; Seller sửa store/sản phẩm/tồn kho/phương thức/phạm vi/pickup address | Audit/version nhất quán; stale version báo lỗi có refresh; hồ sơ chưa duyệt không công khai. Notification cần kiểm riêng C9 vì Outbox OFF. Buyer xem đúng sản phẩm/store; outsider không sửa tài nguyên của seller. Không thay trạng thái hồ sơ người ngoài |
| C7 — thương mại | Buyer/Seller; Marketplace → sản phẩm → `/cart`, `/checkout`, orders | Chọn sản phẩm thuộc seller kiểm thử đã cho phép; ghi giá/tồn trước; thêm giỏ, đổi lượng, chọn địa chỉ và shipping cấu hình thật; nhận quote; xác minh tổng; chỉ đặt đơn sau khi nhóm xác nhận không gây thanh toán/giao hàng/thông báo ngoài ý muốn; Seller xử lý đúng shipping state machine; reload cả hai | Ghi product/store ID, quote ID, order ID, receipt, giá/phí/tổng, stock delta và timeline. Không mặc định phí 0. Thiếu shipping phải có thông báo và chặn đặt. Không tự hủy/hoàn/replay cạnh tranh trên production; nhánh rủi ro vẫn cần phạm vi riêng |
| C8 — báo giá/chat | Buyer/Seller; yêu cầu báo giá, Inbox, hội thoại/nhóm | Buyer gửi request; Seller nhập giá/phí và phản hồi; Buyer accept/reject theo nhánh được phép; chat gửi hai chiều, mở lịch sử/reload, ACK/unread; share video/sản phẩm của nhóm; tạo nhóm, thêm/xóa người kiểm thử; kiểm tài khoản bị loại | Quote status/version giữ sau reload; đúng quoteId/entity route. Tin hai chiều đến đúng room; message IDs/ACK/unread đúng; thành viên bị loại không tiếp tục đọc/gửi. Chỉ liên hệ các UID tham gia nghiệm thu, không nhắn người ngoài |
| C9 — notification/quyền | Hai tài khoản nhóm; Notifications; Admin/Moderator/Viewer | Mở notification đang tồn tại; tap; mark read và reload. Với sự kiện mới, phân biệt event/outbox/delivery/notification. Staff mở Users/Stores/Content/Campaign/audit ở chế độ đọc; Viewer thử truy cập màn hình và thao tác vốn bị chặn | Đúng recipient, entity ID/route, read state; nội dung xóa/mất quyền có lỗi rõ. Chỉ ghi delivery PASS khi notification thực tế đến; Outbox OFF có thể chặn riêng bước delivery. Không đổi role, khóa tài khoản, phát campaign hoặc xóa nội dung thật |
| C10 — nông nghiệp/bản quyền | Buyer, owner, Moderator; `/near-me`, My farm/Weather/Journal, copyright screens | GPS thật hoặc vị trí nhập tay hợp lệ; thử từ chối quyền; đọc weather, lưu/sửa journal thuộc mình và reload; mở copyright status/candidate/appeal đã có theo quyền; thử luồng back/reload | Weather/GPS dùng nguồn thật, lỗi mạng/quyền có thông báo; không tạo tọa độ hay forecast. Copyright thể hiện trạng thái và giới hạn chứng cứ; không quyết định/reprocess video production chưa được phép. Nghiên cứu offline và dataset tạm dừng; không cản các bước UI đọc |

### Kiểm tra giao diện kèm từng lượt

Trong DevTools chọn desktop khoảng **1366×768** và mobile viewport **390×844**; đây là Chrome responsive, không phải Android acceptance. Kiểm cùng màn hình ở light/dark, mở bàn phím/form, cuộn đến nút cuối, bấm Back rồi reload. Ghi lỗi tràn ngang, chữ/nút bị che, loading không kết thúc, mất focus, empty/error/retry và dữ liệu không refresh. Không thay kích thước trên cửa sổ người dùng đang gõ nếu chưa kết thúc bước.

Chỉ ghi thời gian tải nếu có phép đo thực tế, kèm build mode, mạng/cache và thao tác. Chưa có đo startup/playback/search/upload/FPS/memory mới: **NOT MEASURED**. Không dùng readiness hoặc dung lượng media để suy latency.

### Mẫu lỗi và đối chiếu log

Mỗi lỗi: `Fxx / Cx | vai trò + đối tượng thuộc nhóm | URL | thời điểm | các bước | mong đợi | thực tế | request/entity ID | screenshot đã che PII`. Đọc toàn bộ danh sách trước khi sửa, gom theo source/schema/quyền/API/media/UI/network; giữ trường hợp tái nghiệm thu cạnh bản sửa.

- API: `.tooling/host-runtime/api-8081.stdout.log`, `.tooling/host-runtime/api-8081.stderr.log`; ưu tiên request ID, route, status, thời điểm. Không gửi Authorization/Cookie/request body giấy tờ.
- Flutter: terminal launcher hiện chạy; DevTools Console/Network của `8082`. Không có log file Console browser mới tự động ghi; không coi log build là log UI.
- Admin: terminal Vite hiện chạy; DevTools Console/Network của `3000`. Không restart chỉ để bật log.
- Ảnh chụp màn hình cần che email/số điện thoại/địa chỉ/chat cá nhân/giấy tờ; không gửi HAR thô chứa token. Ghi riêng lỗi source và lỗi không thể điều khiển browser.

Kết quả Chrome hiện tại của từng chức năng nằm trong phần **Chrome-first acceptance** của tracker. Chưa thao tác UI thì dùng NOT RUN, không dùng PASS/FAIL chỉ từ HTTP, build, API hoặc QA regression.

## Gói host hiện hành: inventory + APK Firebase chính

Chạy **một lần trong PowerShell của KIN/kaito trên Windows host**, từ source chính thức:

```powershell
Set-Location 'C:\Users\kaito\Downloads\Vifarm_App-master\Vifarm_App-master'
powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts/vifarm_host_preflight.ps1 -HostAcceptance -AndroidTarget Usb
```

Đây là nhánh mới của script hiện có; không dùng `-BuildAndroid` nhánh cũ cho đợt này. Nó không restart service, không cài APK, không ghi Firebase. Các bước độc lập vẫn chạy nếu inventory hoặc build thất bại. Log và `summary.json` nằm trong `.tooling/host-build/<SID>/<thời-gian>/` (đường dẫn thật được in sau chạy; không nhập nguyên văn đường dẫn mô tả này).

Quy trình script:

1. Inventory bằng ADC Windows hiện có, trước khi đổi thư mục build-local; report sanitized vẫn ở `docs/application-recovery/production-inventory/<run>/`. Không thay ADC/IAM/Rules. Project/Firestore/RTDB/Rules/indexes ghi kết quả riêng; status HTTP, mã lỗi allowlist và phase `credential-refresh`/`service-request` giúp phân biệt nguyên nhân, không xuất raw exception/token/record.
2. Xác minh Flutter SDK đúng commit `f94f4fc76b4d74543ed9b085bbd75341ef65de22`, kiểm file tracked không bị sửa. `safe.directory` giới hạn đúng `.tooling/flutter`, chỉ trong process; không chỉnh global Git config hoặc SDK owner.
3. Ghi user/SID, SDK owner, JAVA_HOME/Java executable/version và Gradle home. Dùng **cache Gradle mới dưới SID/thời gian hiện tại**, không tái sử dụng/xóa transform cache cũ. Không đổi JDK/Gradle/Flutter/dependency version. Cache mới cần mạng tới nguồn dependency chính thức đã khóa.
4. `flutter pub get --enforce-lockfile`; kiểm hash lock trước/sau. Build debug APK từ `lib/main.dart`, `USE_FIREBASE_EMULATORS=false`, không truyền QA media adapter.
5. Chỉ ghi `APK_CREATED` khi native exit code bằng 0, APK tồn tại, không rỗng, timestamp thuộc lượt build, hash/size/path đã được ghi và merged debug manifest có network security config giới hạn. APK được sao chép riêng vào thư mục log của lượt chạy. Exit 0 của native tool không đủ để bỏ qua kiểm tra artifact.
6. `adb devices -l` chạy độc lập; `connectedDevices=0` không phải device PASS. Script không tự install hoặc thao tác lên điện thoại.

| Đích | Chế độ build và endpoint | Điều kiện |
|---|---|---|
| Android Emulator | `-AndroidTarget Emulator`; debug, `http://10.0.2.2:8081` | Chỉ Android Emulator có ánh xạ host này |
| Điện thoại USB | `-AndroidTarget Usb`; debug, `http://127.0.0.1:8081` | Cần ADB reverse trên đúng điện thoại trước khi chạy |
| Release triển khai | HTTPS API thật, không `ALLOW_LOCAL_API`, không debug network config | Script hiện dừng trước build release vì chưa có endpoint/signing được duyệt; không tạo bản release giả hoặc bật HTTP toàn cục |

Sau khi summary xác nhận APK và có đúng điện thoại được phép, dùng terminal cùng biến `$apk` được đọc từ summary mới nhất. Lệnh dưới kiểm đúng một physical device, không sử dụng serial giả:

```powershell
$projectRoot=(Get-Location).Path
$hostSid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
$sidBuildRoot=Join-Path $projectRoot ".tooling/host-build/$hostSid"
$summaryFile=Get-ChildItem -LiteralPath $sidBuildRoot -Directory | Sort-Object Name -Descending | ForEach-Object {Join-Path $_.FullName 'summary.json'} | Where-Object {Test-Path -LiteralPath $_} | Select-Object -First 1
if(!$summaryFile){throw 'No host build summary.'}
$summary=Get-Content -LiteralPath $summaryFile -Raw | ConvertFrom-Json
if($summary.target -ne 'Usb' -or $summary.steps.'android-build'.status -ne 'PASS' -or !$summary.apk.path){throw 'Latest run did not produce the USB debug APK.'}
$apk=$summary.apk.path
if((Get-FileHash -LiteralPath $apk -Algorithm SHA256).Hash -ne $summary.apk.sha256){throw 'APK hash mismatch.'}
$adb='C:\Users\kaito\AppData\Local\Android\Sdk\platform-tools\adb.exe'
$physical=(& $adb -d get-serialno | Out-String).Trim()
if($LASTEXITCODE -ne 0 -or !$physical -or $physical -eq 'unknown'){throw 'Connect/select one authorized physical USB device.'}
& $adb -s $physical reverse tcp:8081 tcp:8081
if($LASTEXITCODE -ne 0){throw 'ADB reverse failed.'}
& $adb -s $physical install -r $apk
if($LASTEXITCODE -ne 0){throw 'APK install failed; do not uninstall existing app or erase its data.'}
& $adb -s $physical shell am start -n com.example.toptop_flutter/.MainActivity
if($LASTEXITCODE -ne 0){throw 'App launch failed.'}
```

Các lệnh install chỉ dành cho điện thoại kiểm thử được phép. Không mở API ra LAN/Internet. Main manifest giữ `usesCleartextTraffic=false`; debug-only XML chỉ có localhost/127.0.0.1/10.0.2.2. APK build/install vẫn không thay nghiệm thu đăng nhập/feed/PDF/GPS/chat/checkout thật.

**Kết quả mới đã có trong sandbox:** chẩn đoán inventory cho thấy `EACCES` ở `credential-refresh`, không phải HTTP 403 của Firestore/RTDB/Rules. Android lỗi thật vẫn là Java compiler không truy cập được fragment JAR; PowerShell copy thành công không chứng minh Java có quyền. Tài khoản sandbox là `kin\codexsandboxoffline`; JDK daemon log ghi JDK 21.0.13 dưới Eclipse Adoptium. Chưa xác minh được lock/owner của từng daemon qua Windows process security, vì vậy không khẳng định đã sửa ACL hoặc đã build APK. Nhánh host mới được kiểm thử parse/native exit/stderr, **chưa có kết quả build host**.

**Nghiệm thu cần tài khoản thật của nhóm, độc lập với ADC:** dùng checklist F01–F33 bên dưới. Không dùng email fixture QA. Ghi UID/tên màn hình/thời điểm/request ID đã che dữ liệu riêng tư. Các thao tác ghi cần phạm vi owner buyer/seller/store/product và reviewer được cho phép; chưa có danh sách đó để agent tự thao tác. Có thể kiểm tra đọc feed/search/store trước. Với PDF, chọn tài liệu không chứa thông tin cá nhân; ghi code/request ID nếu private API trả `private-storage-unavailable`. Source yêu cầu bucket được cấu hình rõ và public access prevention enforced; không mở bucket public. Flutter hiện hiển thị ảnh private, còn PDF viewer hướng người dùng sang Admin; chưa có nghiệm thu owner/reviewer PDF end-to-end.

## Đợt 04 — gói hỗ trợ Windows host (2026-12-22)

Các bước dưới đây dùng PowerShell trên Windows host, không cần tắt sandbox/firewall hoặc cấp ACL toàn hệ thống. Thực hiện trong source chính thức. Dừng ngay tại lệnh lỗi; không chuyển sang production. Xem kết quả mới nhất ở cuối `VIFARM_FINAL_TEST_RESULTS.md`; các đoạn hướng dẫn lịch sử bên dưới không thay thế QA identity check.

```powershell
Set-Location 'C:\Users\kaito\Downloads\Vifarm_App-master\Vifarm_App-master'
$taskRoot=(Get-Location).Path
$env:APPDATA=Join-Path $taskRoot '.tooling/appdata'
$env:LOCALAPPDATA=Join-Path $taskRoot '.tooling/localappdata'
$env:PUB_CACHE=Join-Path $taskRoot '.tooling/pub-cache'
```

**1. Python:** requests/firebase_admin đã có, không cần cài lại. Kiểm tra từ thư mục gốc:

```powershell
& .tooling/research-venv/Scripts/python.exe -c "import sys,requests,firebase_admin,torch,cv2; print(sys.version); print('IMPORT_OK')"
if($LASTEXITCODE -ne 0){throw 'Python import failed; retain the error and stop.'}
```

Kỳ vọng `IMPORT_OK`. Môi trường hiện tại là Python 3.15.0; requirements ghi Python 3.12. Smoke thành công không chứng minh tái lập môi trường nghiên cứu ban đầu. Không nâng cấp hàng loạt hoặc ghi đè venv đang chạy chỉ để đổi phiên bản. Nếu host khác thực sự thiếu dependency, lệnh cài theo hợp đồng hiện có là `& .tooling/research-venv/Scripts/python.exe -m pip install -r services/video-fingerprint/requirements.txt`; dừng khi resolver/network lỗi, không sửa requirements để lách lỗi. Lệnh cài này chưa được chạy trong đợt 04.

**2. Dataset/checksum:** cần người giữ dữ liệu khôi phục đúng hai file gốc vào `D:\ViFarm-Research\vf-data-006`: `ViFarm_Dataset_v1.0_Gallery.zip` và `CHECKSUMS.sha256`. Không có checksum archive đã xác minh trong phiên hiện tại để cung cấp giá trị thay thế. Sau khi sao chép từ nguồn nghiên cứu tin cậy, chạy kiểm tra chỉ đọc:

```powershell
$researchRoot='D:\ViFarm-Research\vf-data-006'
$galleryName='ViFarm_Dataset_v1.0_Gallery.zip'
$galleryArchive=Join-Path $researchRoot $galleryName
$checksumFile=Join-Path $researchRoot 'CHECKSUMS.sha256'
if(!(Test-Path -LiteralPath $galleryArchive) -or !(Test-Path -LiteralPath $checksumFile)){throw 'Original archive/checksum missing.'}
$checksumRows=@(Get-Content -LiteralPath $checksumFile | Where-Object {$_ -match '^[0-9a-fA-F]{64}\s+\*?ViFarm_Dataset_v1\.0_Gallery\.zip$'})
if($checksumRows.Count -ne 1){throw 'Expected exactly one original gallery checksum entry.'}
$expectedGalleryHash=($checksumRows[0] -split '\s+')[0]
$actualGalleryHash=(Get-FileHash -LiteralPath $galleryArchive -Algorithm SHA256).Hash
if($actualGalleryHash -ne $expectedGalleryHash){throw 'Gallery checksum mismatch; do not extract or evaluate.'}
'GALLERY_CHECKSUM_OK'
```

Kỳ vọng `GALLERY_CHECKSUM_OK`; xác minh nguồn/provenance của chính checksum trước khi dùng. Chưa khôi phục file thì dừng tại bước này. Không tự tạo dataset hoặc checksum. Các worker test dùng gallery và tái lập 8.300 cặp vẫn BLOCKED cho đến khi đúng dữ liệu/giao thức được khôi phục.

Checkpoint đã được xác minh lại; kiểm tra host bằng:

```powershell
$checkpointPath='D:\ViFarm-Research\vf-data-006\models\checkpoints\dinov2_vits14_pretrain.pth'
$expectedModelHash='b938bf1bc15cd2ec0feacfe3a1bb553fe8ea9ca46a7e1d8d00217f29aef60cd9'
if((Get-FileHash -LiteralPath $checkpointPath -Algorithm SHA256).Hash -ne $expectedModelHash){throw 'Model checksum mismatch.'}
& .tooling/research-venv/Scripts/python.exe -c "import sys; sys.path.insert(0,'services/video-fingerprint'); from pipeline import LockedDinov2Loader; print(LockedDinov2Loader().verify_artifacts())"
if($LASTEXITCODE -ne 0){throw 'Locked model artifacts unavailable.'}
```

Kỳ vọng đúng checkpoint và snapshot `facebookresearch_dinov2_7764ea0f912e53c92e82eb78a2a1631e92725fc8`; không tải model khác. Đợt này model load và feature extraction đã chạy thật trên clip QA tổng hợp có sẵn, chỉ một frame/embedding 1×384. Không có gallery match hoặc kết luận bản quyền từ smoke này.

**3. PDF picker:** vẫn **NOT IMPLEMENTED**. Shell không truy cập được pub.dev, connector web lỗi xác thực; chưa có phiên bản package được xác minh tương thích. Không cung cấp số phiên bản đoán hoặc placeholder dưới dạng lệnh cài. Thao tác host cần hỗ trợ là lấy metadata chính thức; chưa thay đổi pubspec:

```powershell
$pickerMetadata=Invoke-RestMethod 'https://pub.dev/api/packages/file_selector' -TimeoutSec 30
$pickerMetadata.latest | Select-Object version,archive_sha256
$pickerMetadata.latest.pubspec.environment | Format-List
$pickerMetadata.latest.pubspec.flutter.plugin.platforms | Format-List
& .tooling/flutter/bin/flutter.bat --version
```

Kỳ vọng metadata thật có version, SDK constraints và Android/Web plugin. Flutter hiện tại 3.44.5 / Dart 3.12.2. Nếu mạng lỗi, dừng; không đổi firewall. Kết quả metadata và dependency resolution tương thích còn phải xác minh trước khi chốt lệnh cài pin phiên bản; vì chưa có bằng chứng này, yêu cầu cung cấp phiên bản đã xác minh vẫn là blocker mở. PNG/JPEG qua private API tiếp tục dùng được; không báo cáo PDF PASS.

**4. Android home/build và ADB:** SDK đã thấy tại đường dẫn dưới. Gradle `help --offline` đã thành công khi dùng Java home riêng trong workspace, không đặt đồng thời biến Android home cũ. ADB trong sandbox vẫn báo `Cannot mkdir '\.android': Permission denied`; cần kiểm tra trên host, không thay ACL hệ thống. Mở PowerShell mới rồi chạy từ source root:

```powershell
$androidTaskHome=Join-Path $taskRoot '.tooling/android-user'
New-Item -ItemType Directory -Force -Path $androidTaskHome | Out-Null
$env:ANDROID_USER_HOME=$androidTaskHome
$env:ANDROID_EMULATOR_HOME=$androidTaskHome
Remove-Item Env:ANDROID_PREFS_ROOT -ErrorAction SilentlyContinue
Remove-Item Env:ANDROID_SDK_HOME -ErrorAction SilentlyContinue
$env:JAVA_TOOL_OPTIONS="-Duser.home=$androidTaskHome"
$env:GRADLE_USER_HOME=Join-Path $taskRoot '.tooling/gradle'
$adb='C:\Users\kaito\AppData\Local\Android\Sdk\platform-tools\adb.exe'
& $adb version
if($LASTEXITCODE -ne 0){throw 'ADB environment failure; preserve output and stop.'}
& $adb devices -l
if($LASTEXITCODE -ne 0){throw 'ADB cannot enumerate devices; preserve output and stop.'}
```

Nếu vẫn lỗi, gửi output cùng `Get-ChildItem Env:USERPROFILE,Env:ANDROID_USER_HOME,Env:ANDROID_EMULATOR_HOME,Env:JAVA_TOOL_OPTIONS`; không cần thay USERPROFILE hoặc quyền cả ổ đĩa. Kỳ vọng có serial trạng thái `device` sau khi kết nối USB, bật USB debugging và chấp nhận RSA prompt trên thiết bị. `unauthorized`, `offline` hoặc danh sách trống không phải device PASS.

**5. QA isolation trước build/chạy app:** tận dụng Emulator/API đang có, không chạy bản thứ hai nếu port đang được sử dụng. Chỉ khi chưa chạy, mở hai terminal riêng và chạy lần lượt các lệnh đầy đủ sau:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts/run_vifarm_qa.ps1 -Action Emulators
```

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts/run_vifarm_qa.ps1 -Action Api
```

Xác minh runtime từ terminal làm việc:

```powershell
$qaState=Get-Content .tooling/qa-environment/runtime.json -Raw | ConvertFrom-Json
if($qaState.apiBase -ne 'http://127.0.0.1:61603'){throw 'Unexpected QA endpoint; verify current launcher output first.'}
$qaHealth=Invoke-RestMethod "$($qaState.apiBase)/health" -TimeoutSec 4
$sourceRevision=(& node services/application-api/runtime.cjs --revision | Out-String).Trim()
if(!$qaHealth.qaOnly -or $qaHealth.projectId -ne 'demo-vifarm-recovery' -or $qaHealth.outboxEnabled -or $qaHealth.runtimeId -ne $qaState.runtimeId -or $qaHealth.sourceRevision -ne $sourceRevision){throw 'QA identity/revision mismatch.'}
'QA_IDENTITY_OK'
```

Chỉ tiếp tục khi `QA_IDENTITY_OK`. Build Android QA với dependency cache hiện có, entrypoint chính thức; offline giúp nhận diện dependency cache còn thiếu:

```powershell
$androidDefines=@('USE_FIREBASE_EMULATORS=true','ALLOW_LOCAL_API=true',"VIFARM_API_URL=$($qaState.apiBase)","QA_MEDIA_API_URL=$($qaState.apiBase)") | ForEach-Object {[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($_))}
$gradleArguments=@('--offline','--no-daemon','assembleDebug','-Ptarget=lib/main.dart',"-Pdart-defines=$($androidDefines -join ',')")
Push-Location apps/mobile-flutter/android
try {
  & ./gradlew.bat @gradleArguments
  if($LASTEXITCODE -ne 0){throw 'QA Android build failed; preserve the first Gradle cause. No production fallback.'}
} finally {Pop-Location}
```

Không bỏ dấu nháy quanh `-Ptarget=lib/main.dart`: PowerShell có thể tách sai tham số. Kỳ vọng `BUILD SUCCESSFUL` và APK debug mới; nếu cache thiếu, cần dependency được tải trên host có mạng, không nâng cấp Gradle/SDK hàng loạt. Application ID hiện tại `com.example.toptop_flutter`; đây không phải bản phát hành production.

Kết quả thực tế cuối đợt: đã biên dịch Flutter và kiểm merged debug manifest, nhưng **chưa build APK thành công**. Java compiler bị `AccessDeniedException` trên JAR dưới đây. ACL đã đọc thấy quyền FullControl của host user/Modify của sandbox; chưa xác định được khóa file hay giới hạn môi trường. Trên host, kiểm tra đúng file, không đổi ACL hoặc xóa cả cache:

```powershell
$fragmentJar=Join-Path $taskRoot '.tooling/gradle/caches/9.1.0/transforms/5d9eefd3ddc92c0b9894c41f43ae9fe4/workspace/transformed/fragment-1.7.1-api.jar'
Get-Item -LiteralPath $fragmentJar | Format-List FullName,Length,Attributes
Get-Acl -LiteralPath $fragmentJar | Format-List Owner,AccessToString
Get-FileHash -LiteralPath $fragmentJar -Algorithm SHA256
```

Kỳ vọng file đọc được; nếu vẫn AccessDenied, dừng và lưu output để xử lý đúng file/quyền/tiến trình trên host. Nếu đọc được, chạy lại đúng block build ở trên một lần trong host shell. Chỉ khi build thành công mới có bằng chứng APK; không dùng APK cũ để thay thế kết quả mới. Log cuối trong `.tooling/report-audit/batch04-android-complete-env.log`.

Sau khi ADB thực sự có đúng một thiết bị `device`, reverse các port local rồi mới chạy launcher Android QA:

```powershell
$qaDevices=@(& $adb devices -l | Select-String '^\S+\s+device\b')
if($LASTEXITCODE -ne 0 -or $qaDevices.Count -ne 1){throw 'Select exactly one confirmed Android device.'}
$qaDeviceId=($qaDevices[0].ToString() -split '\s+')[0]
foreach($qaPort in @(61603,9097,8187,9007,9197)) {
  & $adb -s $qaDeviceId reverse "tcp:$qaPort" "tcp:$qaPort"
  if($LASTEXITCODE -ne 0){throw 'QA reverse failed; stop before launching app.'}
}
powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts/run_vifarm.ps1 -Target android -DeviceId $qaDeviceId -UseEmulators -ApiUrl $qaState.apiBase -EmulatorHost 127.0.0.1
```

Kỳ vọng app ViFarm kết nối duy nhất project Emulator; đăng nhập fixture QA rồi kiểm feed/video/âm thanh, tương tác, upload, tìm kiếm/profile, marketplace, checkout/quote/order, chat, notification, đăng ký gian hàng và GPS. Ghi riêng PASS/FAIL từng ca trên thiết bị, không lấy kết quả Chrome/widget thay thế. Nếu quyền GPS bị từ chối phải có trạng thái lỗi, không tự tạo tọa độ.

## Chuyển có kiểm soát sang Firebase chính

Chỉ dùng phần này trên Windows host khi được phép nghiệm thu dữ liệu chính. Không dùng tiến trình QA hoặc credential QA. Cấu hình source chính thức là project `mytiktokclone-f9789`; API hiện tại trên 8081 phải có `sourceRevision` trùng lệnh `node services/application-api/runtime.cjs --revision` và `outboxEnabled=false` trước khi mở Flutter/Admin. Không chấp nhận API revision cũ.

Đầu tiên chạy read-only policy/inventory:

```powershell
Set-Location 'C:\Users\kaito\Downloads\Vifarm_App-master\Vifarm_App-master'
powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts/production_access_check.ps1 -ProjectId mytiktokclone-f9789
powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts/run_production_inventory.ps1 -PoliciesOnly
```

Kỳ vọng ADC hiện hữu có `quotaProjectMatches=true`; inventory phải ghi `mode=READ_ONLY`, `productionWrites=0`, không lưu document value/ID/token. Nếu inventory BLOCKED ở network/SDK, dừng nghiệm thu production và giữ log sanitized; không chuyển sang đọc trực tiếp bằng SDK khác.

Nếu API 8081 đang chạy revision cũ, kiểm tra PID/launcher metadata trước. Không dùng `Stop-Process` thủ công. Với tiến trình được launcher quản lý, Windows host owner chạy:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts/start_vifarm_host.ps1 -ApiOnly -RestartApi
```

Lệnh này giữ Outbox OFF, chỉ restart API ViFarm đã ghi trong `.tooling/host-runtime/api-8081.json`, rồi kiểm tra CORS/readiness. Nếu Windows trả `Access is denied`, tiến hành từ terminal người dùng sở hữu tiến trình hoặc dừng tại đó; không tắt firewall, không kill PID bằng công cụ khác và không đánh dấu production acceptance.

Sau khi restart thành công, xác minh trước khi mở UI:

```powershell
$h=Invoke-RestMethod http://127.0.0.1:8081/health
$r=Invoke-RestMethod http://127.0.0.1:8081/ready
$rev=(& node services/application-api/runtime.cjs --revision | Out-String).Trim()
if($h.projectId -ne 'mytiktokclone-f9789' -or $h.outboxEnabled -or $h.sourceRevision -ne $rev -or !$r.ready){throw 'Production API identity/revision/readiness mismatch.'}
'PRODUCTION_API_IDENTITY_OK'
```

Chỉ khi có `PRODUCTION_API_IDENTITY_OK` mới chạy Flutter/Admin bằng cấu hình production hiện có (`local-chrome.json`, Admin `.env.local`) và bắt đầu các ca **read-only**. Không tạo order, quote, message, review, role change, campaign hoặc upload production nếu chưa có tài khoản kiểm thử và phê duyệt phạm vi ghi riêng.

**6. Chrome thủ công và bằng chứng:** dùng launcher đầy đủ `powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts/run_vifarm_qa.ps1 -Action Flutter` và `powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts/run_vifarm_qa.ps1 -Action Admin`, sau QA identity check ở trên. URL tương ứng `http://127.0.0.1:8082` và `http://127.0.0.1:3000`; URL đơn thuần không chứng minh build QA. Không dừng/reuse tiến trình chiếm port khi chưa biết nguồn/args. Fixture email `qa-buyer@emulator.invalid`, `qa-seller@emulator.invalid`, `qa-admin@emulator.invalid`, `qa-moderator@emulator.invalid`, `qa-viewer@emulator.invalid`; mật khẩu chỉ QA `emulator-only-password`.

Buyer dùng qa-product, 2 kg, giá hàng 20.000đ, QA pickup phí 0 theo cấu hình; chọn phương thức thủ công, nhận quote rồi xác minh tổng tiền/TTL trước đặt. Ghi order ID/receipt từ giao diện, tồn kho trước/sau, reload và replay cùng request không tạo đơn thứ hai. Chat kiểm hai chiều và nhóm, lưu message ID, unread/ACK/reload/quyền thành viên. Gian hàng kiểm PNG/JPEG riêng tư → draft → submit → staff review → notification → màn hình trạng thái owner. Lưu screenshot/time/request ID đã che token; không biến API test thành UI PASS.

Đo hiệu năng sau khi có thiết bị/profile build, dùng cùng media, số lần chạy, kịch bản và mạng trước/sau. Hiện latency/FPS/P95/memory **NOT MEASURED**. Không thay kết quả hoặc hash báo cáo Word.

## Bảng kiểm thử trực tiếp F01–F33

Sử dụng đúng fixture QA, không dùng production. Mật khẩu chung là `emulator-only-password`; mọi ô **Kết quả thực tế** để trống trước khi người kiểm thử thao tác. Ghi screenshot, thời gian, request/entity ID và dữ liệu sau reload; không ghi token hoặc giấy tờ riêng tư.

| ID và tên theo báo cáo | Tài khoản | Màn hình / bước chính | Dữ liệu đầu vào và xác minh | Kết quả thực tế |
|---|---|---|---|---|
| F01 – Đăng nhập và khởi tạo phiên | Buyer, Seller, Outsider | Login, logout, đổi UID | Email fixture; kiểm UID, profile, session reload và lỗi sai mật khẩu | |
| F02 – Hồ sơ và chỉnh sửa thông tin công khai | Buyer | Profile, Edit profile | Đổi fullname/avatar hợp lệ; reload và kiểm quyền hồ sơ người khác | |
| F03 – Danh sách Followers / Following | Buyer, Seller | Profile → Followers/Following | Mở danh sách sau follow; kiểm relation document, empty/error và phân trang | |
| F04 – Theo dõi/bỏ theo dõi và số đếm | Buyer, Seller | Video/Profile → Follow/Unfollow | Bấm follow, reload, unfollow; kiểm hai relation và counter authoritative | |
| F05 – Tìm người dùng và video bằng chuỗi con | Guest, Buyer | Search | Từ khóa một ký tự, tiếng Việt không dấu/có dấu; kiểm user/video, pagination, empty/error | |
| F06 – Ba Feed video và vòng Follow | Guest, Buyer, Seller | Home/Following feed | Phát video đầu, swipe/chuyển tab; kiểm visibility và video của tài khoản đang follow | |
| F07 – Tải video và lưu siêu dữ liệu | Seller | Upload video | MP4/WebM thật, mô tả, thumbnail, sản phẩm tùy chọn; kiểm byte, metadata, pending status | |
| F08 – Prototype fingerprint pHash offline | Operator/host | Worker/research evidence | Chạy tài sản được phép; ghi hash, sampled frames, protocol; không dùng clip QA thay dataset | |
| F09 – Kiểm duyệt video trên Admin | Moderator, Admin, Viewer | Admin → Moderation | Mở queue, approve/reject theo quyền; kiểm audit, public projection và denied action | |
| F10 – Khiếu nại và thay thế video | Seller, Moderator | Copyright detail/appeal | Gửi appeal hoặc asset replacement với version; kiểm review, audit và notification | |
| F11 – Chat cá nhân và chat người bán | Buyer, Seller, Outsider | `/chat/<uid>` | Gửi hai chiều, reload, ACK/unread, outsider denial và session renewal | |
| F12 – Nhóm và chia sẻ video trong nhóm | Buyer, Seller, Outsider | Inbox → Create group | Tạo nhóm, add/remove member, gửi tin và video share; kiểm quyền sau removal | |
| F13 – Chợ và chi tiết sản phẩm | Guest, Buyer | Marketplace → product → store | Mở `qa-product`, kiểm giá/đơn vị/store link và sản phẩm public hợp lệ | |
| F14 – Đăng ký gian hàng | Seller, Admin/Moderator | Store registration/review | Draft, PNG/JPEG private document, submit, needs changes, resubmit, approve; kiểm version/audit | |
| F15 – Quản lý gian hàng và sản phẩm | Seller, Buyer | Store management/product editor | Sửa store, tạo/sửa sản phẩm, tồn kho, trạng thái, shipping; kiểm ownership và marketplace | |
| F16 – Giỏ hàng theo tài khoản | Buyer, Seller | Product → Cart | Thêm qa-product, đổi quantity, logout/login UID khác; kiểm cart isolation và persisted data | |
| F17 – Sổ địa chỉ và mặc định | Buyer | Addresses | Địa chỉ `QA Buyer / 0900000001 / QA delivery address, QA Ward, QA District, QA Province`; chọn mặc định/reload | |
| F18 – Checkout và xác nhận giao dịch | Buyer, Seller | Cart → Checkout | 2 kg qa-product, `QA pickup`, phí 0 theo cấu hình; ghi quote/order/receipt, stock delta, replay | |
| F19 – Yêu cầu và thương lượng báo giá | Buyer, Seller | Product/quote screens | Buyer gửi request, Seller gửi giá/phí, Buyer accept/reject; kiểm quoteId, state, notification, reload | |
| F20 – Đơn hàng và giao hàng hiện có | Buyer, Seller | Orders/detail | Seller nhận và xử lý farm pickup đúng state; buyer reload; kiểm timeline, receipt, restock/cancel | |
| F21 – Kho kỹ thuật cá nhân | Buyer | Video → Save/library | Save/unsave kỹ thuật, mở library/profile, source private/deleted; kiểm UID isolation | |
| F22 – Nhật ký mùa vụ | Buyer | Farm journal | Tạo/sửa/xóa journal entry, private/public; reload và kiểm owner permission | |
| F23 – Thời tiết nông nghiệp | Buyer | Weather/near-me | Vị trí hợp lệ hoặc nhập tay; kiểm Open-Meteo response, cache, timeout/error; không dùng dữ liệu giả | |
| F24 – Quản trị người dùng / gian hàng | Admin, Moderator, Viewer, Buyer | Admin users/stores | Đăng nhập từng role; review store, role denial, stale version, audit và private viewer | |
| F25 – Chiến dịch quảng cáo | Admin, Viewer | Admin → Campaigns | Tạo/sửa campaign theo quyền; kiểm expiry/region và analytics từ nguồn thật, không hardcode | |
| F26 – Recommendation API và mô hình thực nghiệm | Buyer/operator | Feed/recsys evidence | Ghi service/checkpoint/catalog/protocol; fallback phải được phân biệt với online model | |
| F27 – Giao diện sáng/tối | Buyer | Settings/theme | Chọn system/light/dark, đổi tab/reload/đổi UID; kiểm persistence và contrast | |
| F28 – Hybrid Union / DINOv2 / SHA-256 nội dung | Operator, Moderator | Research worker/admin evidence | Job → extraction → candidate → moderator evidence; chỉ kết luận theo policy, không coi similarity là quyền sở hữu | |
| F29 – Phát video và độ ổn định bộ nhớ | Guest, Buyer | Feed/video detail | Cold/warm/play/pause/swipe/tab/retry; ghi controller lifecycle; FPS/memory chỉ ghi khi đo được | |
| F30 – Thông báo hoạt động | Buyer, Seller, Admin | Notifications | Phát sinh like/chat/quote/order/store-review; tap route, mark read, reload, kiểm recipient/no duplicate | |
| F31 – Thích và bỏ thích video | Buyer, Seller | Feed/video detail | Like/unlike nhanh, reload, offline failure nếu có; kiểm transaction, counter và profile liked list | |
| F32 – Bình luận và tương tác bình luận | Buyer, Seller | Video comments | Post/reply/like/delete theo quyền; kiểm counter, notification, soft-delete và outsider denial | |
| F33 – Nông nghiệp quanh đây | Guest, Buyer | Near-me/agriculture | Cho phép/từ chối GPS, nhập vị trí hợp lệ; kiểm radius 10/20/50 km, store/product ngoài vùng và error | |

### Thông tin fixture và dữ liệu dùng chung

| Vai trò | Email | UID |
|---|---|---|
| Buyer | `qa-buyer@emulator.invalid` | `qa_buyer` |
| Seller | `qa-seller@emulator.invalid` | `qa_seller` |
| Outsider | `qa-outsider@emulator.invalid` | `qa_outsider` |
| Admin | `qa-admin@emulator.invalid` | `qa_admin` |
| Moderator | `qa-moderator@emulator.invalid` | `qa_moderator` |
| Viewer | `qa-viewer@emulator.invalid` | `qa_viewer` |

Đăng nhập các tài khoản này bằng mật khẩu QA-only `emulator-only-password`. Dữ liệu thương mại đã xác minh gồm `qa-product`, store `qa-store`, seller `qa_seller`, cart Buyer 2 kg, giá hàng 20.000đ, `farm_pickup`/`QA pickup`, phí cơ bản 0 và pickup address `QA fixture pickup`. Không tạo order mới trước khi người kiểm thử thực hiện F18.

### Vị trí log khi báo lỗi

- Flutter launcher/debug: terminal chạy `scripts/run_vifarm_qa.ps1 -Action Flutter`; build/log QA bổ sung trong `.tooling/report-audit/` và `.tooling/qa-environment/`.
- Admin Web: terminal chạy `scripts/run_vifarm_qa.ps1 -Action Admin`; Vite output ở terminal đó.
- API: `.tooling/report-audit/batch04-api.log`, `runtime-health.json`, và terminal tiến trình API; kiểm `/health` và `/ready` trước khi ghi.
- Firebase Emulator: `.tooling/report-audit/batch04-emulators.log`, `final-emulator-qa.log`.
- Research worker/contracts: `.tooling/report-audit/batch04-store-contracts.log`, `batch04-adapter-final.log`, `batch04-inference-smoke.log`.
- Host preflight: `.tooling/report-audit/host-preflight/`, mỗi bước có log riêng và JSON summary.

Khi gửi lỗi, kèm ID chức năng, tài khoản, URL, bước cuối cùng, thời gian, screenshot đã che dữ liệu riêng tư và entity/request ID nếu có. Không gửi token, mật khẩu hoặc tài liệu xác minh.

## Bổ sung media/private/delivery QA (mốc mới nhất)

Không khởi động lại các Emulator đang hợp lệ. Phiên này đã bổ sung Storage 9197 bằng action `StorageEmulator` riêng (hub 4418, không trùng hub 4417 đang phục vụ Auth/Firestore/RTDB). Cảnh báo nhiều instance chỉ do hai hub điều phối cùng project demo; các cổng dịch vụ không trùng. Khi khởi động mới toàn bộ từ đầu, action `Emulators` nay chạy cả bốn dịch vụ.

```powershell
# Chỉ khi bộ ba đang chạy nhưng Storage 9197 chưa có:
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/run_vifarm_qa.ps1 -Action StorageEmulator
# Các action ngắn, chạy lần lượt từ root:
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/run_vifarm_qa.ps1 -Action PrivateAcceptance
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/run_vifarm_qa.ps1 -Action Delivery
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/run_vifarm_qa.ps1 -Action MediaAcceptance -CdpPort 60248
```

CDP 60248 chỉ là port được xác minh trong phiên hiện tại, phải xác minh lại trước khi dùng ở phiên mới. PrivateAcceptance dùng SDK Storage thật tới 9197 và Rules local, không chứng nhận GCS IAM/PAP. Fixture cửa hàng mỗi lượt có ID riêng; tài khoản reg_* chỉ ở Emulator được tái sử dụng, không xóa dữ liệu cũ. API QA hiện có cũng hỗ trợ private documents qua bucket demo tường minh; chỉ QA factory có privacy boundary thay thế vì Emulator không triển khai GCS PAP. Production factory không đổi.

Delivery là lệnh one-shot hữu hạn gọi worker trên project demo và endpoint loopback đã guard. Không bật outbox daemon, không đổi mặc định launcher. Acceptance tạo các event nghiệp vụ; Delivery kiểm event đơn/chat, replay và mô phỏng gián đoạn sau ghi notification trước ACK. Sau lệnh có notification QA thực sự; không suy ra UI/production delivery PASS. Ghi chú này thay thế giới hạn trước đó “chưa chạy bất kỳ delivery nào”.

Media QA lưu byte vào Storage Emulator qua `/qa/media/upload`, hỗ trợ public GET/Range và DELETE chỉ owner trên namespace `qa_public_media`. Không dùng adapter này cho giấy tờ. Flutter chỉ sử dụng khi `USE_FIREBASE_EMULATORS=true` cùng `QA_MEDIA_API_URL` trỏ API QA đã xác minh; nếu thiếu cấu hình vẫn chặn Cloudinary. Giới hạn QA 10 MiB; báo tiến độ bắt đầu/kết thúc ACK, chưa có phần trăm truyền từng chunk. MIME/signature server kiểm PNG/JPEG/MP4/WebM. Chưa tạo thumbnail tự động; Admin Ads giữ upload chặn cho tới khi nối adapter QA riêng. Không dùng URL giả.

MediaAcceptance tạo canvas WebM/PNG gốc phục vụ phần mềm QA, không phải gallery hoặc dữ liệu nghiên cứu. Hiện byte round-trip, upload replay, Range 206, quyền xóa và 404 sau xóa đã đạt; Chrome native player vẫn timeout readyState=0/networkState=2. JSON media-acceptance ghi PARTIAL; lệnh trả exit 2 nếu playback bị BLOCKED. Không coi exit 2 hoặc fixture tồn tại là playback PASS.

Runner Browser đã sửa allowlist cho phép GET chính xác các module tĩnh `https://www.gstatic.com/firebasejs/12.15.0/firebase-*.js` mà FlutterFire cần khởi tạo. Chỉ tải mã SDK; mọi data endpoint production vẫn bị chặn. Nhờ đó có ảnh Flutter QA guest thật và semantics. Login form automation tiếp theo vẫn timeout, chưa nghiệm thu đăng nhập/luồng cá nhân. Không dùng sự hiện diện flutter-view làm PASS toàn UI.

Android: thử adb với ANDROID_USER_HOME trong workspace vẫn lỗi Cannot mkdir '\.android': Permission denied. Trên host, mở PowerShell mới tại root, đặt `$env:ANDROID_USER_HOME="$PWD\.tooling\android-user"` rồi chạy `& "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe" devices -l`. Không dùng kill-server hoặc đổi PATH toàn hệ thống trong bộ lệnh này. Chưa chạy ứng dụng lên thiết bị. Khi có Android Emulator hợp lệ, dùng host QA `10.0.2.2` qua cấu hình emulator hiện có; QA media adapter hiện chỉ chấp nhận 127.0.0.1 nên media Android còn cần cấu hình/kiểm chứng riêng, không trỏ production để thay thế.

## QA độc lập có thể chạy lại (mốc mới)

Dùng `scripts/run_vifarm_qa.ps1` từ source Downloads. Firebase project bắt buộc `demo-vifarm-recovery`; Auth 9097, Firestore 8187, RTDB 9007. API QA bind loopback ở port riêng ghi trong `.tooling/qa-environment/runtime.json`, không thay API host 8081. Port QA được giữ qua restart, nếu bị chiếm thì báo lỗi, không tự dừng/adopt tiến trình. Không có outbox timer; Outbox OFF cả QA và production.

Trên Windows host, mở các PowerShell mới tại root, không đặt credential override. Mỗi dòng dịch vụ chạy trong một terminal riêng:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/run_vifarm_qa.ps1 -Action Emulators
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/run_vifarm_qa.ps1 -Action Api
```

Khi hai dịch vụ đã READY, chạy các bước ngắn tuần tự:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/run_vifarm_qa.ps1 -Action Acceptance
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/run_vifarm_qa.ps1 -Action BuildFlutter
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/run_vifarm_qa.ps1 -Action BuildAdmin
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/run_vifarm_qa.ps1 -Action Browser -CdpPort 60248
```

60248 là CDP được xác minh trong phiên này; nếu Chrome đổi port, dùng port CDP mới đã xác minh, không đoán hoặc dùng phiên không rõ chủ sở hữu. Browser runner tạo context QA riêng, phục vụ build QA bằng interception ở origin 8082/3000 và chỉ cho HTTP tới Emulator/API QA. Context của người dùng không bị điều hướng/đóng; production Firebase, API 8081 và các dịch vụ ngoài bị chặn trong context QA. Sandbox Chrome giữ nguyên. Browser runner kiểm source/artifact hash, backend revision và API endpoint bằng manifest trước khi chạy; source hoặc API thay đổi phải build lại.

Muốn thao tác tay với QA: `-Action Flutter` và `-Action Admin` dùng đúng 8082/3000 và config QA trong tiến trình; không sửa .env.local. Nếu port đang phục vụ phiên live, không chạy chồng. Trước tiên đóng đúng phiên của mình từ terminal sở hữu; nếu chưa xác minh ownership thì dùng Browser runner cách ly thay vì dừng tiến trình.

Tài khoản chỉ có trong Auth Emulator: `qa-buyer@emulator.invalid`, `qa-seller@emulator.invalid`, `qa-outsider@emulator.invalid`, `qa-admin@emulator.invalid`, `qa-moderator@emulator.invalid`, `qa-viewer@emulator.invalid`. Mật khẩu fixture chung: `emulator-only-password` (không phải credential production). UID dùng dấu gạch dưới, ví dụ `qa_buyer`. Fixture được seed khi thiếu, không reset lại khi API restart. Checkout test thay giỏ của qa_buyer; chỉ chạy khi không có người đang nghiệm thu giỏ đó. Emulator hiện dùng bộ nhớ, dừng Emulator sẽ mất trạng thái; seed tạo lại dữ liệu nền cho lượt mới. Ctrl+C trong đúng terminal QA để dừng; không dùng kill hàng loạt.

Phạm vi chứng cứ mới: API/SDK 9 nhóm gồm role, campaign, chat/group Rules, checkout/receipt/stock; Admin UI login/authorization bốn vai trò. Flutter build dùng lib/main.dart nhưng UI mới chỉ bootstrap; không coi là đủ nghiệm thu social/checkout Flutter. Video fixture chỉ là metadata, thiếu media có chủ đích; pickup miễn phí là cấu hình fixture được khai báo, không áp cho production. Cloudinary upload bị chặn trong QA, AI API trả 503, private bucket chưa cấu hình, Research Worker vẫn BLOCKED. Notification event pending không đồng nghĩa delivery. Không chạy worker/outbox để đổi pending thành delivered trong bộ lệnh này.

Evidence: `.tooling/qa-environment/acceptance.json`, `browser-acceptance.json`, `admin-qa-authenticated.png`, các build manifest và `.tooling/report-audit/qa-*`.

## Nhóm nghiệm thu đầu tiên sau lượt sửa ChatSession

1. Trước QA backend mới: mở PowerShell mới trên Windows host tại source Downloads và chạy `powershell -NoProfile -ExecutionPolicy Bypass -File scripts/start_vifarm_host.ps1 -ApiOnly -RestartApi`. Không thêm EnableOutbox. Phiên AI đã gặp Access denied khi launcher dừng đúng API quản lý; không dùng taskkill hoặc đổi port. So sánh `/health.sourceRevision` với `node services/application-api/runtime.cjs --revision`; phải bằng nhau, Outbox false, Ready true. Nếu launcher không xác minh được ownership, dừng và giữ nguyên tiến trình.
2. Phiên Flutter hiện đã phục vụ `http://127.0.0.1:8082/#/home` bằng lib/main.dart. Không mở launcher thứ hai khi 8082 đang có listener. CDP chụp ảnh bị timeout; HTTP 200 và flutter-view hiện diện chưa đủ để chứng minh render.
3. Nhóm A (TC-01/02/05/06/29), chỉ làm trên QA/Emulator đã xác nhận: dùng tài khoản QA thường, đăng nhập → hồ sơ → Home → ba tab feed → tìm kiếm một ký tự và chuỗi không dấu → reload → đăng xuất. Mong đợi: đúng UID, đúng hồ sơ, player không treo feed, error/retry rõ ràng, không hiện dữ liệu riêng của tài khoản cũ. Chưa sửa hồ sơ hoặc bấm tương tác trong nhóm này. Không yêu cầu gửi mật khẩu/token.
4. Gửi lại kết quả từng bước, URL/origin, ảnh đã che dữ liệu riêng tư và HTTP status/mã lỗi của request thất bại; không gửi Authorization, cookie, ID token hoặc HAR chưa che dữ liệu. Nếu chỉ có production, chưa làm nhóm đăng nhập/ghi dữ liệu cho đến khi phạm vi được duyệt và QA được tách đúng môi trường.
5. Nhóm B tiếp theo (TC-11/12/30), sau khi nhóm A đạt và có hai tài khoản QA: mở chat hai phía → nhắn/ACK/read → đổi UID lúc màn hình chat còn mở → tạo nhóm/add/remove/leave → xác nhận outsider/removed member bị từ chối. So sánh database trước/sau chỉ trong QA. Không tự chạy production migration để mở legacy membership.

Các bước trên đều NOT RUN ở mức nghiệm thu mới cho tới khi có ảnh/log/thao tác thực tế. Không chuyển bằng chứng Chrome ngày 19/12 thành PASS của source hiện tại.

## Đối chiếu báo cáo đã được xác nhận

Người dùng đã chỉ định thư mục có `ViFarm_Nhom32_ChinhSua/32_BaoCaoToanVan.docx` (SHA-256 `ee2c7d15930d6f0bd5d43dd6346a50a5d8d28fb2a335aa5fc949795716b623da`). Gate thiếu báo cáo ở bản trước đã đóng; mọi dòng “thiếu đúng Word” phía dưới là ghi nhận lịch sử trước khi nhận đường dẫn và không còn là blocker hiện tại. Không dùng việc có tài liệu để nâng các test/thiết bị chưa chạy lên PASS. Xem GAP_ANALYSIS và kế hoạch đã cập nhật.

Mốc 2026-12-21. Đây là runbook có gate, không phải chứng nhận mọi chức năng đã hoàn tất. Đọc [kết quả kiểm thử](VIFARM_FINAL_TEST_RESULTS.md), [tracker](VIFARM_IMPLEMENTATION_TRACKER.md) và [kế hoạch](VIFARM_REPORT_IMPLEMENTATION_PLAN.md). Báo cáo đã được chốt theo thư mục người dùng chỉ định; giữ nguyên Word, đối chiếu Phụ lục B/E và giới hạn thực nghiệm. Không đánh dấu đủ 33 chức năng chỉ từ việc có tài liệu/source.

## Trước buổi trình diễn

- Dùng duy nhất source Downloads này, entrypoint Flutter `lib/main.dart`; Flutter 8082, API 8081, Admin 3000. Không dùng source D:, Python commerce URL 8443 hoặc origin ngẫu nhiên.
- Kiểm tra `/health`, `/ready`, projectId, revision/runtime identity và Outbox; ready thật phải PASS, không bỏ probe. Launcher kiểm ownership/PID/start time; không kill Node/Dart/Chrome hàng loạt.
- Demo có ghi dữ liệu chỉ dùng Emulator/QA được tách biệt, có buyer/seller/staff/outsider và dữ liệu hợp lệ. Production Outbox vẫn OFF. Không dùng tài khoản demo để nâng quyền trên production hoặc tự tạo store/receipt/shipping giả.
- Với production host hiện hữu, chỉ smoke read-only trong phạm vi đã cho phép. Để chạy Emulator trên các port chuẩn, phải dùng môi trường demo riêng hoặc dừng phiên đã xác minh ownership bằng đúng terminal/quy trình của nó; không đổi port để che lỗi.
- Android SDK có tại `C:/Users/kaito/AppData/Local/Android/Sdk`; hiện adb bị chặn quyền tạo profile. Khắc phục quyền truy cập môi trường trước rehearsal; không tự cài SDK/đổi PATH toàn hệ thống. Chưa có Android acceptance để trình bày là đã chạy.
- Chuẩn bị video/sản phẩm thuộc quyền sử dụng, kiểm media URL/Range/codec trước buổi bảo vệ; không thay URL một bài đăng bằng video không thuộc bài đó. Chuẩn bị dữ liệu store/shipping thật của QA seller.

## Chạy source host đã đồng bộ

Từ root chính thức trong terminal Windows. Chỉ restart API khi cần nạp source mới và ownership đã được launcher xác minh; các lệnh này không phải cấu hình Emulator và không cho phép giao dịch ghi production:

~~~powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\start_vifarm_host.ps1 -ApiPort 8081 -ApiOnly
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\run_vifarm.ps1 -Target chrome -ApiUrl http://127.0.0.1:8081
npm.cmd --prefix apps/admin-web run dev
~~~

Nếu revision API khác source và cần restart, dùng thêm `-RestartApi` cho lệnh API sau khi xác minh. Nếu 8082 đang bị chiếm, kết thúc đúng phiên Flutter đã xác minh bằng `q` trong terminal của phiên đó; launcher không tự adopt/kill. Không thêm `-EnableOutbox` cho production.

## Chạy demo tích hợp tự động đã có

Luồng private registration mới có test riêng `services/application-api/test/store-registration-emulator.cjs`, chạy với **Storage Emulator 9197** ngoài Auth/Firestore/RTDB. Test dùng SDK/Roles/Rules thật nhưng không chứng nhận GCS IAM/PAP. Production adapter chỉ dùng bucket tường minh qua `VIFARM_STORE_DOCUMENT_BUCKET`, đọc metadata và yêu cầu public access prevention `enforced`; không có bucket/quyền thì báo lỗi rõ để lưu nháp, không upload sang public Cloudinary. Không tự cấu hình bucket, đổi IAM/billing hoặc cấp quyền để hoàn tất buổi demo. Individual có thể nộp profile không giấy tờ theo form; business cần private documents + tax/representative. Approved store fixture không thay cho luồng đăng ký mới này.

Staff xem/nộp quyết định qua trusted API, kiểm pending version/profile, không tự duyệt chính mình, không mở lại suspension quản trị và ghi audit; xem lịch sử trong private viewer. Các hồ sơ cũ có private fields/public document URL cần manifest/reconciliation được phê duyệt; không tự chuyển/xóa khi chạy demo. Phiên bản source API đã đổi: dùng launcher xác minh revision và restart đúng tiến trình nếu cần, không bỏ health/ready/ownership hoặc bật production Outbox.

`services/application-api/test/qa-browser-host.cjs` chỉ nhận project `demo-vifarm-recovery` và Auth 9097 / Firestore 8187 / RTDB 9007; runner Chrome dùng context riêng, API demo ephemeral được xác minh rồi intercept tại URL chuẩn của đúng context. Không gửi Emulator token tới API production 8081. Worker chỉ bật trong demo host.

Cần build mới target test-only `test_driver/qa_browser_main.dart` với USE_FIREBASE_EMULATORS=true, VIFARM_API_URL=http://127.0.0.1:8081 và ALLOW_LOCAL_API=true; build Admin QA với project demo và VITE_USE_FIREBASE_EMULATORS=true. Target test này không thay entrypoint production. Không dùng bundle QA cũ để đánh dấu source mới PASS.

Trước chạy, tìm/kiểm Chrome CDP endpoint hiện hành và đặt `VIFARM_QA_CDP_PORT`; endpoint cũ 49678 hiện không phản hồi. Không hardcode lại port cũ như một kết quả mới. Sau đó dùng Firebase `emulators:exec --project demo-vifarm-recovery --only auth,firestore,database` để chạy demo host với các biến Emulator đúng như guard. Host reset duy nhất namespace demo để cách ly fixture; không bao giờ chạy reset với production.

## Kịch bản trình diễn theo vai trò

| Bước | Vai trò/thao tác | Chứng minh | Đối chiếu dữ liệu | Gate hiện tại |
|---|---|---|---|---|
| 1 | Guest → buyer login, profile, ba feed, first video, sound/swipe | F01/F02/F06/F29; session và lifecycle | UID đúng; video public/approved; không lộ private | Autoplay Chrome lịch sử có; fresh browser/device cần chạy |
| 2 | Buyer Like/Comment/Follow/Save, reload và đổi UID | F03/F04/F21/F31/F32; persistence, counter, rollback | Relation/reference docs theo UID; video counter khớp | Repository/QA lịch sử; full UI permutations pending |
| 3 | Seller mở settings, đóng/mở lại gian hàng; thử admin suspension | F15/F24; owner closed khác suspended | Owner active↔closed; suspended không tự mở | Unit/widget/Emulator mới PASS; Chrome mới chưa chạy |
| 4 | Seller đăng ký + nộp giấy tờ, staff xét duyệt, tạo sản phẩm | F14/F15/F24; quyền riêng tư và review | Private API intake, submission version/audit, product pending→approved | Source mới/API/SDK/Rules Emulator có; cần cấu hình private QA bucket hợp lệ và browser E2E; không gọi fixture approved là registration acceptance |
| 5 | Buyer từ video vào sản phẩm/cart/address, chọn shipping, quote và đặt hàng; seller xử lý; buyer hoàn tất | F13/F16–F20; giao dịch, receipt, stock | Canonical total; một request→một receipt/order; stock giảm đúng; outbox không trùng | Chrome delivery success lịch sử; negotiated quote/status UI đầy đủ pending |
| 6 | Hai UID chat, group add/remove/share; đọc notifications và mark read | F11/F12/F30; realtime, membership/lease/ACK | Room member đúng; outsider denied; unread sau ACK; deterministic notification IDs | Demo repository integration có; legacy migration và toàn UI/idle pending |
| 7 | Upload asset được phép → analysis → moderation evidence → appeal/replacement | F07–F10/F28; similarity hỗ trợ con người | AssetVersion/job/reference/source khớp; audit quyết định | Cần live worker và evidence mới; không thay bằng fixture similarity |
| 8 | Recommendation request và interaction, Gemini; journal/weather/nearby/campaign | F05/F22/F23/F25/F26/F33 | Online model/provenance hoặc fallback rõ; weather thật; location/owner đúng | Chưa nghiệm thu end-to-end mới; không gọi fallback là model nghiên cứu |
| 9 | Admin và ordinary-user denial, users/products/reports/campaigns/audit | F09/F24/F25; role và dữ liệu thật | Server 403 cho user; metrics lấy facts/null khi thiếu | Admin read-only UI lịch sử có; mutation/appeal decisions pending |

## Giải thích kiến trúc khi bảo vệ

Flutter và React Admin cùng dùng Firebase Auth. Node/Express 8081 là biên xác thực UID/role cho checkout, stock/receipt và chat lease. Firestore giữ canonical business records/transactions; RTDB giữ direct messages/presence/notifications; group chat dùng Firestore. Outbox tách giao dịch thành công khỏi delivery notification và dùng ID/ACK để tránh xử lý trùng. Cloudinary giữ media; không dùng public media URL cho giấy tờ riêng tư.

SHA-256 dùng đối chiếu byte chính xác; pHash/DINOv2/Hybrid Union hỗ trợ tìm dấu hiệu tương đồng theo giao thức nghiên cứu hiện có. Similarity không tự chứng minh quyền sở hữu; moderator xem reference/evidence rồi quyết định, có version và audit/appeal. Không chỉnh ngưỡng/metric khi đang diễn thử để tạo một kết quả thuận lợi.

RecSys có nghiên cứu ngoại tuyến và adapter/API online riêng. Chỉ trình bày checkpoint/protocol/metric đúng artifact được xác minh. Nếu engine disabled/timeout/fallback, trình bày đúng trạng thái đó; feed vẫn mở được không chứng minh mô hình nghiên cứu đang phục vụ. Gemini cần server config/quota thật; không tạo hashtag/kết quả phân tích giả khi API lỗi.

## Thu thập bằng chứng và xử lý lỗi

Mỗi scenario ghi source hash, môi trường, vai trò, thời gian, test layer, request ID/status đã che thông tin riêng tư, ảnh thật và QA database trước/sau. Fixture screenshot, repository bridge và UI click phải ghi nhãn khác nhau. Không in credential/token/chat riêng tư. Lượt fail không bị thay nhãn PASS; quay lại tracker ghi root cause, test hồi quy và gate còn thiếu.

Nếu thiếu shipping, không đặt fee=0 để mở checkout. Nếu media mất, không thay bài bằng video khác. Nếu membership legacy thiếu, dùng manifest/dry-run, không tự cấp ACL. Nếu Rules từ chối review, sửa client→trusted API, không mở Rules. Nếu live dependency chưa có, ghi BLOCKED và giải thích kiến trúc/giới hạn thay vì mô phỏng thành sản phẩm đã hoàn thiện.



## H??ng d?n nghi?m thu th? c?ng QA hi?n t?i

M?i tr??ng ch? d?ng Emulator QA: Flutter `http://127.0.0.1:8082`, Admin `http://127.0.0.1:3000`, API QA `http://127.0.0.1:61603`, Auth `9097`, Firestore `8187`, RTDB `9007`, Storage `9197`. X?c minh `/health` tr? `qaOnly=true`, project `demo-vifarm-recovery`, Outbox `false` tr??c khi thao t?c.

T?i kho?n QA d?ng m?t kh?u QA-only `emulator-only-password`: `qa-buyer`, `qa-seller`, `qa-outsider`, `qa-admin`, `qa-moderator`, `qa-viewer` theo email `qa-<role>@emulator.invalid`.

**Checkout:** ??ng nh?p Buyer ? Ch? N?ng Nghi?p ? `QA crop` ? th?m v?o gi? ? checkout. Ch?n ??a ch? `QA Buyer / 0900000001 / QA delivery address, QA Ward, QA District, QA Province`. Ch?n `QA pickup` trong dropdown c? semantics `checkout-shipping-method-qa_seller`; x?c minh `QA fixture pickup`, quote t?ng ti?n, r?i ??t h?ng. Ghi l?i order ID/receipt t? UI v? ??i chi?u `orders/<orderId>`, `carts/qa_buyer/checkouts/<requestId>`, stock tr??c/sau. B?m ??t l?i c?ng request kh?ng ???c t?o order th? hai.

**Chat:** m? hai Chrome context, Buyer v?o `/chat/qa_seller`, Seller v?o `/chat/qa_buyer`. G?i tin nh?n c? m? th?i gian, ghi message ID t? RTDB `Chats/qa_buyer_qa_seller`, x?c minh n?i dung/participant/unread/seenBy ? c? hai c?a s?. Reload hai c?a s? v? ki?m tra l?ch s?; d?ng Outsider m? c?ng room ?? x?c minh b? t? ch?i.

**Gian h?ng:** Seller m? ??ng k?, ?i?n bi?u m?u, l?u nh?p, upload t?i li?u ri?ng t?, submit. Admin/Moderator m? `Ki?m duy?t Gian h?ng`, xem h? s? v? t?i li?u qua trusted API, ph? duy?t/t? ch?i; Viewer/Buyer/Outsider ph?i b? t? ch?i. Ghi store ID, version, document ID v? audit log; kh?ng m? public URL t?i li?u.

Ch?p ?nh m?n h?nh v? ghi th?i gian/request ID, kh?ng ghi token ho?c m?t kh?u. Kh?ng th?c hi?n b?t k? b??c n?o tr?n production.


Admin avatar follow-up: direct URL failures now fall back to initials in Admin Users/UserModal/TopHeader and Flutter Profile/Follow/Store/Chat avatar surfaces. Original URLs remain unchanged. The automation context is not the authenticated C?c C?c Admin window; visually verify the fallback after the next Admin Web reload.


### Current Chrome handoff: no infrastructure writes yet

Use [.tooling/chrome-acceptance/production-blocker-request.md](.tooling/chrome-acceptance/production-blocker-request.md) as the single Owner procedure. It supplies one read-only Windows command, exact consoles, costs, minimum bucket permissions, tested minimal RTDB diff and rollback. Existing headed Admin session and production test registry remain the authorized context; do not recreate accounts or approve a document-free store.

F11 now has 17 real isolated RTDB checks, with a Rules-loaded sentinel and unique namespace; old default-rtdb namespace test claims are superseded. F14 has private bytes/role/retry/PAP QA and a new Web PDF viewer; actual bucket upload/rendering remains unaccepted until infrastructure is configured and Chrome retested. Avatar component recovery has 4 Chrome checks; compilation is not whole-page acceptance. Isolated Flutter browser suite stalled at load and was stopped, not marked PASS. No production notification delivery is implied by pending events with Outbox OFF.
