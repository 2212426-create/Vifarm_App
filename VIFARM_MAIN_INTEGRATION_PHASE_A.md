## Hiện hành — runtime và UI giai đoạn A, 25/12/2026

API đã nạp revision9bd2b6ab8eb56ef5aa52ab2d7934a0e7be16bfb6884e50317399c448054a6fd0, health/ready true, Outbox OFF; agent không restart. Admin CDP đã khôi phục bằng kích hoạt tab; reload tab giữ phiên đã nạp frontend mới. Seller/Buyer ACK reload Success; Buyer được xác minh lại bằng page reload/semantics/UI mới cùng UID. Không còn blocker CDP toàn bộ dự án.

Đã sửa lỗi thực tế Web notification time do1<<62 làm mọi tuổi thành Vừa xong, Ads thiếu budget hiện0 giả, Admin tablet768px tràn do flex min-width; thêm timeout truy vấn form đăng ký. PASS UI chọn lọc self-role guard, role/status controls, campaign validation, danh sách gian hàng/Ads, notification unread/time, responsive390/768/1536. Không có write acceptance mới. Audit createdAt có dữ liệu; timestamp query thành công rỗng, không tuyên bố positive legacy live PASS.

Campaign được duyệt có điều kiện vẫn0/5: exact point-read baseline/Ads linkage chưa xác minh; helper host inspect_vifarm_campaign_readonly.cjs đã chuẩn bị, ngữ cảnh công cụ timeout trước ghi. Không suy ra ID không tồn tại từ list API rỗng. Sáu follow notification thật của Seller/Buyer đều thiếu fromUid, chưa có candidate đủ actor/target;0 mark-read. Private file provider thực tế chưa cấu hình (503/private-storage-unavailable), metadata Admin đọc được và Buyer ngoài owner bị403; không upload hoặc bật provider.

A chưa đóng vì campaign baseline/5 bước, private storage và notification legacy target còn mở. Chi tiết trực tiếp trong VIFARM_PHASE_A_RUNTIME_ACCEPTANCE.md và .tooling/chrome-acceptance/phase-a-runtime-results.json. Các dòng OFF/runtime-blocked/API-not-loaded bên dưới là checkpoint lịch sử đã được thay thế trong phạm vi nêu trên. Widget vẫn BLOCKED; delivery không PASS. Không chạy lại gói đóng, không publisher/Rules/IAM/billing/index/SDK/media/Android/Word/commit/push; lib/main.dart giữ nguyên.

---

# ViFarm — tích hợp ứng dụng chính, checkpoint 25/12/2026

Nhánh Rules/chuyển chủ đóng hoàn toàn, ON và PASS E2E 3/3 giữ nguyên. Không chạy publisher hoặc các gói đã đóng. Lượt này không thực hiện thao tác nghiệp vụ production, không đánh dấu thông báo đã đọc.

## Chức năng hoàn thiện thêm ở source

| Mã | Bản sửa có bằng chứng | Mức xác minh hiện tại |
|---|---|---|
| F24 | Users có error/retry riêng, không báo rỗng giả; khóa thao tác trùng, chặn tự sửa tài khoản quản trị, callback transaction kiểm tra actor. Bổ sung UI role/status trong chi tiết tài khoản, nối helper transaction/audit hiện có. Nút trên thiết bị cảm ứng không còn phụ thuộc hover. Ngày tạo thiếu không giả thành hôm nay. | TypeScript PASS; transaction/audit regression chọn lọc PASS; UI mới chưa xác minh |
| F24/F15 | StoreModeration có loading/empty/error/retry, phân trang hiển thị20, cuộn ngang, khóa thao tác, xử lý lỗi tạm ngưng/mở lại, chặn tự quản trị và callback tài liệu muộn. Hiển thị actor trong audit riêng tư. | TypeScript PASS; UI chưa xác minh |
| F24 | Audit reader hợp nhất createdAt/adminId và timestamp/adminUid; cursor riêng từng nguồn, không trùng bản ghi, không bỏ nguồn legacy chỉ vì một trang toàn bản ghi hiện đại. Lỗi nguồn/session không thành empty success. | Regression bằng adapter bộ nhớ PASS; chưa có query/UI live mới |
| F15/F24 | API operating-status yêu cầu expectedOperatingStatus + expectedUpdatedAt cùng expectedVersion. So preimage trong transaction; timestamp cập nhật tăng đơn điệu chống ABA. Audit cùng transaction là receipt ràng buộc actor/payload; cùng request trả receipt; khác payload/actor bị chặn; no-op không ghi; kiểm tra role lại trong transaction. | Regression transaction doubles PASS; SOURCE ONLY, chưa deploy API |
| F25 | Campaign form khóa bản nháp khi lưu; validation ngày/tên/trọng số/vùng/hashtag; ID bất biến khi sửa; giữ revision; phân biệt POST đã ACK với GET tải lại lỗi. Kết quả POST chưa rõ buộc tải lại/chọn lại trước thao tác tiếp. Không thêm enum ended: kết thúc suy ra từ thời gian. | TypeScript/validation regression PASS; UI/live chưa nghiệm thu |
| F25 | Admin campaign list có cursor50, stable document-ID tie-break, tiếp tục khi boundary bị xóa; ID trả về lấy document ID. UI tải tiếp và tìm tiếng Việt trong phần đã tải, không khẳng định hết tập dữ liệu khi còn cursor. Public campaign ranking/limit/algorithm giữ nguyên. | Backend adapter regression PASS; SOURCE ONLY, API cần triển khai đồng bộ |
| F25 | Ads phân biệt metric chưa xác nhận với0 thật; lỗi có retry, tổng/CTR chưa đủ dữ liệu hiển thị dấu gạch, lỗi danh sách không thành không có quảng cáo. Xóa hiển thị CPC suy ra từ giả định500đ/impression vì không có nguồn chi phí thực tế. Không sửa billing. | TypeScript và regression source liên quan PASS; UI mới chưa xác minh |
| F14/F15 | Đăng ký gian hàng bảo vệ UID form sau các bước lưu; không tiếp tục private draft hoặc submit bằng callback phiên cũ. Khóa submit/save trùng và form khi gửi; chặn thoát lúc đang xử lý, upload/GPS chưa xong. Giữ bản nháp khi API lỗi. | Dart analyzer0 ERROR/0 WARNING; chưa chạy widget hoặc live write |
| F30/F27 | Dấu chưa đọc/nền theo theme; thời gian tiếng Việt, clamp đồng hồ tương lai; thông báo thiếu liên kết có phản hồi; callback kháng cáo kiểm tra phiên trước khi mở/gửi; badge lỗi không dùng dữ liệu refresh cũ như thành công. | Regression thời gian PASS; analyzer0 ERROR/0 WARNING; UI mới chưa xác minh |

Store registration vẫn dùng opaque document IDs và API/private bucket. Giấy tờ PNG/JPEG/PDF, giới hạn5 MiB, signature, quyền owner/reviewer và lỗi private-storage-unavailable đã có source. Đăng ký business yêu cầu taxCode/representative/tài liệu; việc upload/private-storage live chưa được nghiệm thu trong lượt này. Không sửa gian hàng đang hoạt động, không đưa giấy tờ lên URL công khai, không đổi Storage Rules/IAM/billing.

Nearby được kiểm tra source: hasMore và cursor lấy từ số document server trước khi lọc vị trí. Trang toàn sản phẩm ngoài bán kính hoặc thiếu tọa độ vẫn giữ nút tải tiếp khi còn cursor. Chỉ query hết dữ liệu mới kết luận hết. Không có source defect mới được chứng minh ở nhánh này nên không sửa thêm và không tạo fixture/GPS giả. Positive-radius/page2 live vẫn chưa nghiệm thu.

## Kết quả xác minh và giới hạn

- TypeScript tsc --noEmit đã chạy thành công cho source Admin.
- Audit/campaign validation/Ads/role source regression chọn lọc:10 PASS bằng Node hiện có. tsx loader từng lỗi uv_os_get_passwd/ENOMEM trước khi chạy; đã dùng Node24 native TypeScript, không cài môi trường khác.
- Operating-status API:5 regression chọn lọc PASS. Admin campaign cursor:2 regression PASS. Tất cả dùng transaction/query doubles, không Firestore production/emulator migration.
- Notification time boundaries/future-clock regression thực thi bằng Dart VM hiện có PASS.
- Flutter source đã format; analyzer0 ERROR/0 WARNING,18 INFO style/deprecation ở lần kiểm tra form cuối. CLI exit1 vì file telemetry ngoài workspace bị từ chối, không ghi clean CLI PASS.
- Widget regression vẫn BLOCKED bởi SDK cache lockfile, không chạy lại hoặc đổi SDK.
- Admin CDP Network.enable và direct Runtime.evaluate timeout trên đúng tab cũ53BB5CA53284FA94C52110DD08C80EB3. Không mở tab/session khác, không restart hoặc logout. Official Seller reloadSources timeout; không khẳng định hot reload mới đã nạp. Buyer reload không được helper chạy tiếp sau lỗi Seller.
- Đọc candidate thông báo từ phiên Buyer chỉ nhận object rỗng, không xác minh được ID/read state/target. Đây không phải bằng chứng danh sách thông báo rỗng. Chưa có target đủ bằng chứng để trình gói mark-read hoàn chỉnh;0 lần mark-read.
- Thay đổi API mới chưa triển khai. Không công nhận contract production operating-status/campaign pagination đã được nâng cấp chỉ từ regression source.

Không dùng test count làm tỷ lệ hoàn thiện. Không có PASS E2E mới cho các bản sửa độc lập trên.

## Phạm vi nghiệm thu tiếp theo — dự thảo, chưa thực hiện

Ưu tiên xác minh runtime/API chỉ đọc trước. Một gói campaign tối thiểu dự kiến5 thao tác, chỉ trên một cấu hình mới có mã `vifarm_test_campaign_integration_a` sau khi xác minh mã chưa tồn tại:

1. Tạo paused, weight0, startsAt=T0+1 ngày, endsAt=T0+2 ngày.
2. Sửa riêng tên/vùng/hashtag của TEST, không đổi ID.
3. Active nhưng vẫn nằm trong tương lai nên không đủ điều kiện xuất hiện công khai.
4. Paused.
5. Chuyển cửa sổ thời gian về quá khứ hợp lệ, giữ paused; kết quả UI đã kết thúc, giữ cấu hình và audit.

Baseline cần đọc thật trước khi gói có thể thực hiện: document chưa tồn tại; actor Admin hợp lệ; contract revision/pagination mới đã active. Cho phép audit/revision/updatedAt tự động đúng contract; không ad/media/billing/delivery. Đây chưa phải gói đã duyệt và chưa có dữ liệu production mới.

Thông báo: chưa đề xuất ID đoán. Sau khi đọc được một thông báo follow chưa đọc và target profile còn truy cập được, trình đúng ID và tối đa1 mark-read; reload hai phía dữ liệu phù hợp không thêm ghi. Chưa được làm mark-read trong phạm vi hiện tại. Không mở video để nghiệm thu notification.

Không đề xuất khóa/đổi role tài khoản thật hoặc tạm ngưng gian hàng Seller đang hoạt động. Các luồng đó cần đối tượng TEST được phê duyệt riêng. Đăng ký business/tài liệu cần xác minh private storage hiện hữu và phạm vi upload tài liệu TEST riêng trước.

## Điều kiện chuyển giai đoạn

**A — Hoàn thiện tích hợp ứng dụng chính:** đồng bộ bản API/Admin mới rồi xác minh chỉ đọc; runtime hiện có phản hồi và xác nhận source mới; hoàn thành phạm vi ghi độc lập được duyệt trên TEST/candidate ID thật; xác minh private storage qua contract hiện có; đóng lỗi quyền/session/stale quan trọng và ghi rõ các phần media hoãn. A chưa đóng hoàn toàn.

**B — Android và hiệu năng:** cần phê duyệt riêng, thiết bị/build configuration hợp lệ và môi trường SDK hiện hữu hoạt động; kiểm tra lifecycle, back, permission, responsive và hiệu năng thực đo. Chưa bắt đầu Android/APK, không tạo SDK khác để vượt blocker.

**C — Media/bản quyền/tương tác:** cần phê duyệt nguồn media có quyền sử dụng, upload/job/worker và hạn mức riêng; readiness/analysis/fingerprint thật nhất quán trước playback, like/comment/share/save. Không gán completed, sửa legacy hoặc đổi thuật toán/threshold/dataset. Chưa bắt đầu C.

## Bảo toàn và hạn mức

Lượt này0 thao tác nghiệp vụ production,0 mark-read,0 publisher/policy write. Gói21 đã đóng; social/journal8/13 không tái sử dụng; hồ sơ2/2; chuyển chủ3/3; video2/2 hết. Các kết quả đã nghiệm thu được bảo toàn theo phạm vi ghi, không chạy lại để tạo bằng chứng mới.

Outbox OFF, không delivery PASS. Không thay production Rules, SDK, IAM, billing, index, thuật toán, dataset, nghiên cứu hoặc Word; không upload, worker/replay, Android/APK, commit/push. Giữ lib/main.dart và ba phiên hiện có.
