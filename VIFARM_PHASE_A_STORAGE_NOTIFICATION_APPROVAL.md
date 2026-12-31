# Giai đoạn A — campaign đóng; đề xuất storage và notification, 25/12/2026

## 1. Campaign đã hoàn thành

Campaign duy nhất `vifarm_test_campaign_integration_a`: PASS E2E5/5. Actor Admin `oDEFLz0xmtSE77uN4FzvoGBdWXu1`. Host baseline12:44:07Z xác minh đúng project/runtime9bd2b6ab8eb56ef5aa52ab2d7934a0e7be16bfb6884e50317399c448054a6fd0, ID chưa tồn tại,0 Ads,0 audit,0 write. Ledger trước thao tác0/5, không có thao tác chưa đối soát.

| # | Thao tác main Admin UI | Revision | Trạng thái | Audit ID |
|---|---|---|---|---|
| 1 | Tạo TEST lịch tương lai | 1 | paused, weight0 | 4hG3eo1R1Nsu8hWBdV9O |
| 2 | Sửa riêng tên nhận diện | 2 | paused, weight0 | RaylMHMQbf4p2zv3kMmf |
| 3 | Active khi chưa tới lịch | 3 | active, weight0 | L0yDviMogL3SGeWgFglp |
| 4 | Paused | 4 | paused, weight0 | j9Vo68uAokvGUMzoN2KX |
| 5 | Cửa sổ đã kết thúc | 5 | paused, weight0 | RPsOPX1qvr2LaPmv5bPs |

Mỗi mốc đều đọc server/audit và reload trước thao tác kế. Hai UI ACK đầu chậm: đã đối soát revision/audit, không bấm lưu lại. Ba lần sau có UI ACK và HTTP200. Kỳ vọng createdBy ban đầu của bộ đối soát được sửa đúng contract updatedBy + audit; không thêm trường ngoài contract vào dữ liệu. So snapshot dùng canonical object-key order, không bỏ chốt concurrency.

Mọi audit đúng actor/target, beforeRevision null→1→2→3→4 và afterRevision1→5, không trùng. Public campaign API không chứa TEST tại cả5 mốc, không thay tập public ban đầu. Regions/hashtags rỗng;0 Ads liên quan; không mở ad/media/click hay gọi telemetry. Năm mutation chỉ ghi campaign và audit theo contract, không phát sinh phân phối/chi phí do gói.

Cuối: tên `[TEST ViFarm] Campaign A - Da sua thong tin`, paused, revision5, weight0, startsAt2026-12-23T12:52:00Z, endsAt2026-12-24T12:52:00Z. UI hiện Đã kết thúc. Giữ campaign và5 audit, không xóa. Gói5/5 đã hết, không thao tác bù. Evidence approved-campaign5-execution.json, integration-campaign5-*, integration-admin-campaign5-* trong .tooling/chrome-acceptance.

## 2. Local private storage — đề xuất cấu hình, CHƯA chạy

API hiện vẫn provider none/503 private-storage-unavailable. Source local adapter dùng đúng giao diện bucket mà API registration đang nhận, không cần xây hệ thống khác. Nó chỉ được phép với VIFARM_LOCAL_RUNTIME=true; không phải Firebase Storage production.

Thư mục đề xuất: `C:\Users\kaito\AppData\Local\ViFarm\private-storage`. Ngoài workspace/Git, ngoài các public web root Flutter/Vite hiện tại. API không mount static directory hoặc trả URL object. Trước bật cần host xác nhận thư mục thuộc tài khoản chạy API, ACL chỉ cho các principal cần thiết (tài khoản chạy API/SYSTEM/Administrators), không junction/symlink hoặc web-server mapping. Không tự sửa IAM/billing/Storage Rules/ACL trong lượt này.

Sau khi được duyệt, tạo thư mục và kiểm tra ACL trên host; không tự tạo lúc này:

```powershell
New-Item -ItemType Directory -Path 'C:\Users\kaito\AppData\Local\ViFarm\private-storage' -Force | Out-Null
Get-Acl -LiteralPath 'C:\Users\kaito\AppData\Local\ViFarm\private-storage' | Format-List Owner,AccessToString
```

Lệnh launcher chính xác sau khi cấu hình được duyệt:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\start_vifarm_host.ps1 -ApiPort 8081 -ApiOnly -RestartApi -PrivateStorageProvider local -LocalPrivateStorageDir 'C:\Users\kaito\AppData\Local\ViFarm\private-storage'
```

Không thêm EnableOutbox. Restart này chỉ là phương án cho lần cấu hình đã được duyệt, chưa chạy. API hiện tại không bị restart vì gói campaign. Launcher cấp env cho tiến trình API con; cấu hình không được tự lưu global. Khi khởi động lại luôn dùng đủ hai flag storage. Android Studio/Terminal tiếp tục dùng lib/main.dart và các define hiện có VIFARM_API_URL, ALLOW_LOCAL_API=true; không đưa đường dẫn storage vào Flutter/Admin. API chạy độc lập bằng ApiOnly, không phải đổi phiên browser.

Kiểm tra sau cấu hình: health/ready và Outbox OFF; dùng Admin/owner hiện tại gọi GET tài liệu probe không tồn tại trong store Buyer n0tpxji7SQb6Bq6Lla3LyGAnO9N2. Kết quả mong đợi404/not-found sau khi qua access và provider/root checks, thay cho503. Không upload để kiểm tra bước này, không đưa token ra console. API ready chung không đủ chứng minh file provider sẵn sàng.

Local storage nằm trên một PC, phụ thuộc NTFS ACL/disk/backup và tiến trình API. Không có cloud availability/replication; API loopback không tự phục vụ thiết bị LAN khác. Thiết bị thật cần kết nối tới API hợp lệ theo phạm vi Android được duyệt sau này; không truy cập folder trực tiếp hoặc tự mở HOST/firewall. Chưa bắt đầu Android/APK.

## 3. Adapter đã sửa và xác minh source

- Thay kiểm tra containment dựa process.cwd bằng workspace root cố định từ vị trí module; chặn cả đường dẫn thực resolve vào workspace. Không phụ thuộc Android Studio/Terminal chọn working directory nào.
- getMetadata kiểm tra root tồn tại, directory thật và R/W access trước khi báo adapter sẵn sàng. Các cờ privacy của adapter là tương thích giao diện local, không phải chứng nhận IAM/PAP Firebase.
- Thay stat rồi rename bằng open wx độc quyền. Hai upload đồng thời không được thay thế object đã có hoặc trộn bytes/metadata.
- Khi ghi lỗi, chỉ dọn data/metadata do lần ghi đó mới sở hữu, giữ object có sẵn. Không xóa dữ liệu ứng dụng hoặc tài liệu thật.
- Store registration logger chỉ ghi loại exception, không in nguyên lỗi có thể chứa tên/đường dẫn giấy tờ.

Adapter SHA256 `58eace4d727e044647e9ce18ea7cf710faae204a4981e66c632840687f9fa6c3`. API đang chạy chưa nạp adapter sửa vì provider vẫn none; cần restart cấu hình được duyệt trước kiểm tra upload. Core API revision hiện tại9bd... không đổi; fingerprint runtime hiện có không bao gồm module local adapter, nên không lấy hash đó làm bằng chứng adapter mới đã nạp.

PASS6 regression trực tiếp adapter bằng fixture thư mục tạm: round-trip bytes/metadata, traversal/overwrite, cwd khác, concurrent create, cleanup khi metadata lỗi và missing root. Không upload qua API, không bật provider. Flutter analyzer0 ERROR/0 WARNING; INFO style/deprecation và lỗi telemetry ngoài workspace vẫn giữ nguyên. Widget regression vẫn BLOCKED, không chạy lại SDK.

## 4. Gói giấy tờ TEST tối thiểu đề xuất —0/5

Đã đọc baseline: Buyer có draft store ID `n0tpxji7SQb6Bq6Lla3LyGAnO9N2`, owner cùng UID, status draft, version1, không có legacy public private-fields và0 private document reference. Không cần tài khoản mới. Chưa sửa draft; cần duyệt riêng vì đây là gói mới. Gian hàng Seller DLY5YT6uZrFQbd4FG7iG không bị chạm.

1. Buyer lưu riêng draft TEST hiện có, chỉ sửa tên/mô tả nhận diện TEST; giữ loại hình hiện có, tọa độ/địa chỉ và cấu hình không thuộc phạm vi duyệt. Không dùng giấy tờ hoặc thông tin pháp lý thật.
2. Buyer upload đúng1 PDF TEST đã chuẩn bị,807 bytes, SHA256 `1da4618553614e5f93e569b4a768c17e99bf6fdbc75f8306de0f61bcc3030498`.
3. Buyer submit; version1→2, pending, private metadata/document IDs theo contract.
4. Admin duyệt đúng hồ sơ; approved, giữ version2; audit actor đúng và một sự kiện notification_outbox loại store ở pending theo contract, không delivery.
5. Admin tạm ngưng đúng TEST store; cuối approved+suspended, giữ PDF/private metadata/receipt/audit.

PDF .tooling/chrome-acceptance/private-storage-proposal/VIFARM_TEST_PRIVATE_DOCUMENT.pdf là fixture text tổng hợp không PII/không phải giấy tờ pháp lý, đã tạo để review và chưa upload. Không ảnh/Cloudinary, SKU, order, shipping change hoặc sửa giấy tờ cũ. Không xóa sau nghiệm thu. Cho phép private metadata/receipt/version/audit/outbox đúng contract phát sinh từ5 thao tác. Không có bù hoặc retry tạo dữ liệu mới được duyệt trước.

Owner/Admin xem bytes qua API có xác thực; Seller là outsider dùng kiểm tra403 chỉ đọc. Moderator hiện không có phiên live riêng nên không tự nâng role/đổi phiên để thử; source quyền moderator đã có. MIME PNG/JPEG/PDF/signature/5 MiB/digest có source, gói live tối thiểu chỉ dùng1 PDF; không tuyên bố live PNG/JPEG PASS từ gói đó.

## 5. fromUid thiếu ở đâu

Đã đọc raw đúng6 record: tất cả chỉ có action/fromUsername/timestamp; không fromUid/actorUid/senderId/fromUserId. Vì vậy UID thiếu ngay ở dữ liệu lưu, không bị parser Flutter làm mất. Java legacy Notification.pushNotification tạo đúng schema3 trường qua push(); đây là producer cũ phù hợp với dữ liệu, nhưng bản ghi không có producerVersion để quy chính xác từng record cho một binary.

Đường hiện hành đã đối chiếu: ProfileRepository follow transaction → social_events.actorUid/targetUid → eventPayload kiểm tra UID và chuẩn hóa action0 → deliverNotification ghi fromUid=actorUid vào Notifications/recipient → NotificationModel.fromUid → repository giữ nguyên model → Tile route /user/UID. Không tìm thấy producer follow hiện hành bỏ UID, hoặc alias UID được contract xác nhận trong sáu record để đọc tương thích.

List/watch không mark-read; chỉ onTap gọi markNotificationRead và kiểm tra UID trước/sau renew. Thiếu target vẫn hiển thị nội dung; Tile thông báo không xác định được đối tượng và không đoán profile từ tên/avatar. Không bấm sáu record để thử vì chưa được duyệt mark-read. Không sửa legacy, không tạo delivery/worker trong lượt này.

## 6. Gói thông báo mới đề xuất —0/3, mark-read duyệt sau ID

Baseline chỉ đọc mới: Seller hiện không follow Buyer. Giữ nguyên hướng Buyer→Seller đã nghiệm thu F04.

1. Seller follow Buyer đúng một lần qua app: tạo đúng1 social_event mới và hai edge follow.
2. Chuyển phát một lần duy nhất đúng event vừa tạo bằng service scope rõ selection/social_events/eventId, actor allowlist chỉ Seller, recipient allowlist chỉ Buyer. Giữ global Outbox OFF, không daemon/backlog/replay. Manifest khóa ID/thời điểm/UID; trước apply chỉ đọc/dry-run, sau apply chỉ đọc receipt/notification. Không dùng runner Chat cũ có account/room/replay khác phạm vi này.
3. Seller unfollow Buyer để khôi phục baseline không-follow và counter. Giữ event delivered và notification mới unread; không xóa.

Expected notification ID `social_<newEventId>`, fromUid Seller, recipient Buyer, action0, isRead=false. Nhận diện TEST bằng manifest/ID/thời điểm, không đổi tên tài khoản hoặc template follow để gắn nhãn. Không thay các event/notification cũ. Hai follow transitions là scope F30 mới, không tái sử dụng hạn mức cũ.

Sau khi có ID cụ thể và xác minh target Seller còn truy cập được, trình riêng tối đa1 mark-read và mở profile Seller. Chưa xin/chưa dùng mark-read trên ID chưa được tạo. Không gửi Chat, mở video, bật Outbox hoặc chạy gói đề xuất này trong lượt hiện tại.

## 7. Điều kiện đóng A

- Campaign: đã đóng5/5, không chạy lại.
- Cần duyệt cấu hình local provider và gói giấy tờ5 thao tác; sau đó xác minh demo private file I/O thực tế.
- Cần duyệt gói tạo/delivery notification3 thao tác; sau đó duyệt đúng ID cho1 mark-read/navigation.
- Chỉ khi demo storage và target notification hoạt động mới đánh giá đóng A. Android/hiệu năng cần phê duyệt riêng; media chưa bắt đầu.

Các quyền ghi mới trong tài liệu này đều chưa được phê duyệt/chưa thực hiện. Lượt hiện tại chỉ dùng campaign5/5; không bù, không mark-read, không provider activation/upload. Các gói đã đóng và dữ liệu bảo toàn khác không được thay đổi. Không SDK/IAM/billing/index/production Rules/thuật toán/dataset/Word/commit/push; giữ lib/main.dart.
