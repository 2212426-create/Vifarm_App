## Hiện hành — campaign PASS E2E5/5; storage và F30 chờ phạm vi riêng

Campaign vifarm_test_campaign_integration_a đã hoàn thành đúng5 thao tác main Admin UI, revisions1→5; năm audit đúng actor oDEFLz0xmtSE77uN4FzvoGBdWXu1/target, reload từng mốc,0 trùng/0 bù. Cuối paused, weight0, lịch đã kết thúc; không có Ads liên quan hoặc xuất hiện trong public API ở mọi mốc. Hai UI ACK đầu chậm được đối soát server/audit, không gửi lại. Không tạo Ads/click/chi phí. Gói5/5 đóng, không còn0/5 chờ baseline như các checkpoint lịch sử bên dưới.

Local adapter hiện có được giữ và sửa containment theo workspace thật, exclusive create chống race, readiness root R/W và cleanup chỉ file tự sở hữu; PASS6 regression file tạm. Logger giấy tờ không còn in nguyên exception. Chưa bật provider/chưa upload API; adapter sửa là candidate source cho cấu hình sau phê duyệt, không khẳng định runtime provider mới đã nạp. Gói đề xuất dùng draft Buyer ID n0tpxji7SQb6Bq6Lla3LyGAnO9N2 (draft/v1/0 document), đúng5 thao tác save/upload1PDF/submit/approve/suspend; không đụng Seller active. PDF TEST807 byte không PII đã chuẩn bị, chưa upload.

Raw sáu follow legacy chỉ có action/fromUsername/timestamp, không có UID alias. Current Flutter→social_events→adapter→RTDB→model/router giữ UID đầy đủ; producer Java legacy khớp schema cũ, không có producerVersion để xác nhận binary từng record. Không sửa legacy/đoán UID. Proposal F30 mới3 thao tác: Seller follow Buyer (baseline chưa follow), one-shot delivery đúng1 event mới, Seller unfollow khôi phục baseline. Không chạm hướng Buyer→Seller đã đóng. Mark-read sẽ trình riêng sau khi có ID cụ thể. Chưa tạo event/delivery/mark-read; global Outbox OFF.

Chi tiết cấu hình folder/launcher/candidate SHA, phạm vi giấy tờ và notification trong VIFARM_PHASE_A_STORAGE_NOTIFICATION_APPROVAL.md; kết quả campaign tại .tooling/chrome-acceptance/campaign5-final-results.json. A chưa đóng vì private I/O và notification delivery/target chưa được nghiệm thu theo phạm vi mới. Không lập thêm ma trận33; không chạy gói đóng, publisher/production Rules/SDK/IAM/billing/index/thuật toán/dataset/Word/Android/media/commit/push. lib/main.dart và các phiên giữ nguyên.

---

# Giai đoạn A — runtime và UI hiện hành, 25/12/2026

## Kết quả hiện tại

API runtime đã nạp source mới. Local revision và health cùng `9bd2b6ab8eb56ef5aa52ab2d7934a0e7be16bfb6884e50317399c448054a6fd0`; runtime ID `803bb932569347769fabd05fa71b5df6`, project mytiktokclone-f9789, contractVersion1, health/ready true, Outbox OFF. Agent không restart API. OPTIONS kiểm tra cả ba origin thực tế localhost3000/63686/61208 trả204 và echo đúng origin. Chế độ local-runtime cho phép dynamic loopback theo launcher hiện có; không tuyên bố chỉ ba origin được cho phép.

Ba target cũ vẫn giữ nguyên, không profile/login mới. Admin CDP ban đầu timeout, sau Target.activateTarget đã phản hồi. Vite đã phục vụ module mới nhưng tab còn component cũ; reload đúng tab giữ phiên đã nạp source mới. Không có bằng chứng để kết luận ứng dụng bị treo chỉ từ timeout. Admin hiện là oDEFLz0xmtSE77uN4FzvoGBdWXu1, role admin/status active, API session xác minh cùng UID.

Seller occwZFk0lCSeTt2EjHOOrG8E4vG2 và Buyer n0tpxji7SQb6Bq6Lla3LyGAnO9N2 đều nhận ACK official reloadSources Success ở integration-final-source-reload.json. Buyer vẫn có một nhánh widget cũ sau ACK nên đã reload đúng trang notifications, bật lại semantics và xác minh UI mới cùng UID cũ. Không suy ra toàn bộ UI đã mới chỉ từ ACK. Cuối lượt cả hai hiển thị unread và thời gian tiếng Việt mới.

## Bản sửa mới, không có ghi nghiệp vụ

1. notification_time.dart: bỏ upper bound `1 << 62` không phù hợp bitwise Web. Trước sửa, hàm đang chạy trả Vừa xong cho cả1 phút/1 ngày/16 ngày. Sau sửa, kiểm tra trực tiếp Web hai phiên trả đúng1 phút/1 ngày/16 ngày và future clock Vừa xong. Dart VM regression cũng PASS. Lỗi của bản clamp trước đã được sửa.
2. store_registration_screen.dart: giới hạn truy vấn getStoreByOwner server15 giây để có error/retry khi đọc không kết thúc. Đây là bảo vệ loading; không kết luận mọi lần loading trước đó đều do truy vấn mạng. Source analyzer0 ERROR/0 WARNING. Form hiện đã tải và chuyển bước chỉ đọc được; không lưu/gửi/upload.
3. Ads.tsx: ba Ads hiện có thật sự thiếu trường budget. UI trước hiển thị0đ; nay hiển thị Chưa có dữ liệu. Chỉ sửa trình bày, không sửa ngân sách/billing/dữ liệu Ads. UI mới xác minh thành công.
4. App.tsx: tại768px, sidebar280px cộng main tối thiểu760px gây scrollWidth1040. Thêm min-w-0 vào flex container/main để bảng cuộn trong vùng nội dung. Sau sửa kiểm tra390/768/1536px đều không tràn ngang toàn trang. Không che/cắt bảng bằng overflow hidden.

## UI chỉ đọc đã kiểm tra

| Phạm vi | Bằng chứng | Kết luận |
|---|---|---|
| Admin tự quản trị | Lọc đúng UID Admin, mở chi tiết:0 fieldset quản trị/0 role select | PASS UI chọn lọc; không ghi |
| Admin xem Buyer | Đúng UID Buyer, có role user/viewer/moderator/admin và status active/warned/banned; nút apply khóa khi chưa đổi | PASS UI; không đổi select/apply |
| Campaign | Source mới có tải lại/tìm trong phần đã tải, API có nextCursor; form rỗng checkValidity false, weight min0/max100 | PASS UI validation/contract read; chưa có E2E ghi |
| Audit | UI tải25 bản ghi không lỗi; query createdAt có dữ liệu, query timestamp thành công và rỗng | PASS UI hiện có; legacy-positive live chưa đủ dữ liệu; regression hai schema trước giữ nguyên |
| Gian hàng | Loading/danh sách pending/phân trang hiển thị, cuộn bảng; viewport390/768/1536 không body overflow sau sửa | PASS UI chọn lọc; không duyệt/tạm ngưng/sửa |
| Ads | Chưa xác nhận metrics hiển thị dấu gạch; ngân sách thiếu hiển thị Chưa có dữ liệu | PASS UI chọn lọc; không tạo Ads hoặc phát video |
| Flutter đăng ký | Buyer mở form, chuyển bước1→2→3 rồi quay lại; không thay trường/giấy tờ/GPS | PASS UI đọc; duplicate-submit/upload failure live chưa nghiệm thu |
| Flutter thông báo | Hai phiên unread/thời gian mới; không bấm tile | PASS UI hiển thị;0 mark-read; delivery không PASS |

Tọa độ thấy trong form là dữ liệu gian hàng có sẵn, không phải phép đo GPS mới; không công nhận GPS live PASS. Lỗi removeChild ở main.dart.js được truy về loader do Flutter dev server sinh; không sửa SDK. Sau reload và semantics UI hoạt động, không dùng lỗi đó làm kết luận ứng dụng trắng/treo.

## Campaign đã được duyệt có điều kiện:0/5

ID duy nhất: `vifarm_test_campaign_integration_a`. Chưa thực hiện tạo/sửa/active/paused/kết thúc. Không tạo Ads hoặc campaign khác.

Đã đủ: API revision hiện hành, Admin UID/role, UI source mới, validation/status contract, public campaign filter theo cửa sổ thời gian. Chưa đủ: point-read chứng minh ID chưa tồn tại và đối soát liên kết Ads/audit trước ghi. Client Firestore đọc campaigns bị từ chối theo Rules API-only; không sửa Rules. Danh sách API trả rỗng thành công nhưng không thay point-read baseline.

Đã chuẩn bị và thử script chỉ đọc đúng project/campaign/Admin/Ads/audit; trong ngữ cảnh công cụ hết15 giây,0 ghi. Cần kết quả host:

```powershell
node .\scripts\inspect_vifarm_campaign_readonly.cjs mytiktokclone-f9789
```

Nếu READ_ONLY_VERIFIED, campaignExists=false, associatedAdsCount=0, audit rỗng, actor/runtime hợp lệ thì mới tiếp tục đúng5 thao tác đã duyệt qua UI. Không xin lại quyền gói; chưa có thao tác bù. Nếu baseline khác hoặc mất ACK thì dừng và đối soát, không retry mù.

## Thông báo follow

Đọc đúng instance RTDB đang tồn tại trong hai phiên, không khởi tạo instance thứ hai. Seller:49 thông báo trong window,4 follow; Buyer:9 thông báo,2 follow. Tất cả6 follow đều unread và thiếu fromUid.

Ví dụ bản ghi không đủ điều kiện:

| Recipient | ID | Loại/read | Actor/target |
|---|---|---|---|
| Seller | -P7lv0NoLhzchIt8k9T4 | follow / unread | fromUsername12345, thiếu fromUid |
| Buyer | -P2MKAnHROdqdYhBM7yH | follow / unread | fromUsernameminhan, thiếu fromUid |

Không suy đoán actor UID từ tên hiển thị, không chọn hồ sơ đích chưa xác minh. Hiện chưa có candidate đủ điều kiện trình tối đa1 mark-read;0 mark-read, không mark-all, migration, replay hoặc bật Outbox. Đây là blocker dữ liệu legacy, không phải bằng chứng danh sách rỗng hay chưa triển khai notification UI.

## Private storage

GET authenticated Seller tới endpoint tài liệu với ID probe không tồn tại trả503/private-storage-unavailable, thông điệp Private document storage is not configured. Không có provider file đang cấu hình trong API runtime này; health/ready không kiểm tra private file I/O. Không upload/tải tài liệu probe.

Admin đọc metadata đăng ký Seller thành công,0 document reference/0 audit ở hồ sơ đó; Buyer đọc metadata đăng ký của Seller bị403/forbidden. Owner/reviewer access, role-revocation recheck, MIME PNG/JPEG/PDF,5 MiB, signature và opaque document IDs có source. Moderator file I/O chưa live vì provider chưa cấu hình/không có phiên Moderator mới.

Source hỗ trợ hai adapter được cấu hình rõ ràng: Firebase Storage bucket với kiểm tra privacy hiện hữu, hoặc local private storage chỉ khi bật local runtime và chỉ định thư mục ngoài workspace. Local adapter không phải Firebase Storage production và không chứng minh IAM/PAP của bucket production. Không tự bật provider, tạo thư mục, provisioning bucket hoặc thay billing/IAM/Storage Rules. Đăng ký/upload tài liệu TEST cần phạm vi cấu hình và nghiệm thu riêng.

## Trạng thái kết thúc A

Runtime đồng bộ và một phần lớn UI mới đã xác minh. A chưa đóng: campaign còn0/5 chờ baseline host; private file storage chưa cấu hình; chưa có follow notification đủ UID/target cho mark-read/navigation. Widget regression vẫn BLOCKED SDK cache lockfile, không chạy lại/đổi SDK. Analyzer hiện0 ERROR/0 WARNING,18 INFO; telemetry ngoài workspace vẫn khiến CLI exit1.

Không có PASS E2E campaign/mark-read/private upload hoặc PASS delivery giả. Không bắt đầu Android/APK/media. Giữ nguyên các gói đã đóng và mọi dữ liệu được bảo toàn; Outbox OFF; không publisher/production Rules/SDK/IAM/billing/index/thuật toán/dataset/Word/commit/push. Giữ lib/main.dart.
