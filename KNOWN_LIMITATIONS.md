# Giới hạn Hiện tại & Các Khoảng trống Production (`KNOWN_LIMITATIONS.md`)

> Tài liệu này ghi nhận trung thực các giới hạn kỹ thuật, phạm vi Local Demo Mode và các lỗ hổng bảo mật cần khắc phục trước khi đưa lên Firebase Production (`VF-AI-005`). Không che giấu ca thất bại hay phóng đại kết quả.

---

## 1. Phạm vi triển khai hiện tại (`Local Demo Mode biệt lập`)

- Hệ thống tích hợp `VF-AI-004` chạy hoàn toàn trên **Local Demo Coordinator (HTTP + SQLite WAL)** tại `127.0.0.1:8010` (`10.0.2.2:8010` cho Android Emulator).
- **Chưa triển khai lên Firebase Production / Cloud Functions / Cloud Run** (môi trường kiểm thử không cài `firebase` CLI, không khởi chạy Firebase Emulator Suite và không có file `firebase/storage.rules`).
- Flutter và Admin Web đọc/ghi dữ liệu demo qua HTTP Coordinator nội bộ khi bật `LOCAL_DEMO_MODE=true` hoặc đăng nhập phiên Local Demo, bảo đảm **không ghi bất kỳ bản ghi nào vào Firebase production**.

---

## 2. Lỗ hổng Firebase Production Rules cần khóa trước `VF-AI-005`

Qua đối chiếu trực tiếp file [`firebase/firestore.rules`](file:///D:/Vifarm_App/firebase/firestore.rules):

1. **`videos/{videoId}` cho phép mọi đọc và không khóa trường kiểm duyệt** ([`firestore.rules#L98-L102`](file:///D:/Vifarm_App/firebase/firestore.rules#L98-L102)):
   - `allow read: if true;` làm lộ metadata video chưa duyệt ra client nếu chỉ lọc trên UI.
   - `allow update, delete: if (isSignedIn() && resource.data.get('authorId', '') == request.auth.uid) || isAdminOrModerator();` không chặn trường nhạy cảm — tác giả có thể tự gửi request sửa `moderationStatus = 'approved'`, `isPublic = true`, `copyrightProtectionStatus = 'protected'`.
2. **`public_videos`, `video_summaries`, `profiles/{userId}/public_videos` mở quyền ghi cho mọi user đăng nhập** ([`firestore.rules#L125-L128`](file:///D:/Vifarm_App/firebase/firestore.rules#L125-L128), [`firestore.rules#L306-L313`](file:///D:/Vifarm_App/firebase/firestore.rules#L306-L313)):
   - `allow write: if isSignedIn() || isAdminOrModerator();` cho phép client tự ý chèn video chưa kiểm duyệt thẳng vào bảng tin công khai.
3. **`copyright_moderation_queue` và `video_fingerprints` cho phép client tự ghi** ([`firestore.rules#L328-L335`](file:///D:/Vifarm_App/firebase/firestore.rules#L328-L335)):
   - `copyright_moderation_queue`: `allow create: if isSignedIn();`
   - `video_fingerprints`: `allow write: if isSignedIn() || isAdminOrModerator();`
   - Chưa có rule cho `analysis_jobs` và `analysis_results`.
4. **Thiếu `storage.rules` trong thư mục `firebase/`**: chỉ có duy nhất `firestore.rules` (14,761 bytes); chưa có quy tắc Storage cô lập file thô pending so với file công khai.

> **Lưu ý:** Trong **Local Demo Mode (`server.py` + `store.py`)**, tất cả các lỗ hổng trên ĐÃ được bịt bằng HMAC Bearer token từ server, kiểm tra `author_id`/`role` trên server, khóa `is_public=0` ở tầng API/DB và trả `403 FORBIDDEN` cho mọi stream `/api/v1/media/public/{id}` của video chưa duyệt.

---

## 3. Giới hạn Thuật toán & Mô hình (giữ nguyên Baseline `VF-AI-001` / `VF-AI-002` / `VF-DATA-006-R1`)

1. **Đoạn chèn ngắn (`short insert <= 3s`) trong video nền dài bị bỏ sót**:
   - Điều kiện alignment hiện tại đòi hỏi coverage >= 80% trên toàn truy vấn và tối thiểu 3 frame.
   - Ca kiểm thử thực tế `E2E_DEMO_07_SHORT_INSERT_MISSED` / `DEMO_07_SHORT_INSERT_MISSED` không phát hiện nguồn `191943030` được ghép 3 giây vào nền dài `77136104` (chỉ bắt nguồn nền `77136104`); hệ thống gắn nhãn giới hạn `short_insert_not_supported`.
2. **Dương tính giả khi hai cảnh cùng chủ đề nhưng khác nguồn (`Hard Negative`)**:
   - Ca `E2E_DEMO_06_HARD_NEGATIVE_COMBINE` (hai cảnh máy gặt khác nguồn) vượt ngưỡng DINOv2 (`0.8021 >= 0.7463`). Hệ thống **chỉ đánh dấu `candidate_only`** để kiểm duyệt viên đối chiếu cạnh nhau trước khi quyết định, tuyệt đối không tự động block/reject.
3. **Không có Audio Fingerprint**:
   - Tín hiệu chỉ dựa trên nội dung hình ảnh (`1 FPS`) + hash file (`SHA-256`), gắn cờ hạn chế `no_audio`.
4. **Giới hạn dung lượng & thời lượng Upload**:
   - Video người dùng tải lên giới hạn `<= 60 giây` và `<= 50 MB` (`DEFAULT_UPLOAD_MAX_DURATION_SECONDS`, `DEFAULT_UPLOAD_MAX_BYTES`), trích xuất trên CPU tuần tự (tránh OOM / nghẽn Demo). Các video >60s bị Coordinator/Worker từ chối an toàn (`MEDIA_LIMIT_EXCEEDED`), không cắt âm thầm.
5. **Diễn giải kết quả**:
   - Tín hiệu khớp tương đồng **không phải** bằng chứng sở hữu bản quyền hay kết luận vi phạm pháp lý (`not_ownership_proof`).
6. **Ghi chú kỹ thuật trên Gradle / Flutter SDK**:
   - Để build Android Debug APK bằng `Flutter 3.50.1` trên máy host kiểm thử, cấu hình `apps/mobile-flutter/android/` trên nhánh `feat/vf-ai-004` đã được nâng lên `Gradle 9.3.1`, `AGP 9.1.1`, `Kotlin 2.4.10`.
   - Giao diện bảng `Kho bảo vệ động` trên Admin Web ở độ phân giải 1440px (khi mở sidebar) cần cuộn ngang nhẹ để thấy cột `Trạng thái` và `Thao tác`.
