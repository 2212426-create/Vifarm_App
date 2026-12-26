# Giới Hạn Kỹ Thuật & Khoảng Trống Sản Phẩm (`KNOWN_LIMITATIONS_FINAL.md`)

> Tài liệu tổng kết trung thực sau khi hoàn tất kiểm định độc lập `VF-AI-005` trên nhánh `feat/vf-ai-004` (trước demo 06/12/2026). Không che giấu ca lỗi, không phóng đại phạm vi demo.

---

## 1. Giới Hạn Phạm Vi Local Demo Mode

- Toàn bộ hệ thống trình diễn chạy trên **Local Demo Coordinator (HTTP + SQLite WAL)** tại `127.0.0.1:8010` và Admin Web tại `127.0.0.1:3000`.
- **Chưa triển khai lên Firebase Production / Cloud Functions / Cloud Run** (theo đúng phạm vi Task `VF-AI-005`).
- Các dịch vụ phụ bên ngoài tính năng bản quyền (như Google Sign-In thực, Firebase Realtime/Firestore production, RecSys API server bên ngoài hoặc widget thời tiết Open-Meteo trong tab `Quanh đây`) cần kết nối mạng hoặc server tương ứng khi không chạy ở Local Demo Mode; 6 integration test RecSys hiện ở trạng thái `SKIP` do không cấu hình `--dart-define=RECSYS_API_URL`.

## 2. Lỗ Hổng Firebase Production Rules Vẫn Chưa Sửa Trên Cloud Repo

Đúng theo quy tắc nhiệm vụ `VF-AI-005` ("không triển khai Cloud hoặc Firebase Production trước demo"), tệp [`firebase/firestore.rules`](file:///D:/Vifarm_App/firebase/firestore.rules) chưa được chỉnh sửa và còn nguyên các khoảng trống cần vá ở giai đoạn Production:
1. `videos/{videoId}` chưa chặn client sửa các trường kiểm duyệt/bản quyền (`moderationStatus`, `isPublic`, `copyrightProtectionStatus`, `activeJobId`).
2. `public_videos`, `video_summaries`, `profiles/{userId}/public_videos`, `copyright_moderation_queue`, `video_fingerprints` vẫn mở quyền ghi rộng (`isSignedIn()`).
3. Chưa có rule bảo vệ cho `analysis_jobs` và `analysis_results`.
4. Chưa có `firebase/storage.rules` phân tách tệp pending và public.

*(Lưu ý: Trong Local Demo Coordinator `server.py` / `store.py`, tất cả quyền truy cập và cô lập video pending đã được khóa bằng Bearer token phía server và trả `HTTP 403` cho media chưa công khai.)*

## 3. Giới Hạn Thuật Toán & Xử Lý Video (Baseline Đóng Băng)

1. **Đoạn chèn ngắn (`short insert <= 3s`) trong nền dài bị bỏ sót:**
   - Pipeline giữ nguyên tiêu chí baseline `VF-AI-002`: toàn truy vấn căn chỉnh affine đạt `coverage >= 80%`, tối thiểu `3` frame (`1 FPS`).
   - Thực nghiệm `E2E_DEMO_07_SHORT_INSERT_MISSED`: đoạn chèn 3s từ `191943030` ghép vào nền `77136104` chỉ phát hiện nguồn nền `77136104`, bỏ sót đoạn 3s (`short_insert_not_supported`).
2. **Dương tính giả trên cảnh quay cùng chủ đề nông nghiệp (`Hard Negative`):**
   - Thực nghiệm `E2E_DEMO_06_HARD_NEGATIVE_COMBINE` (hai cảnh máy gặt khác nguồn) vượt ngưỡng DINOv2 (`>= 0.7463`). Hệ thống **không bao giờ tự động từ chối** mà gắn nhãn `candidate_only` để người kiểm duyệt xem đối chiếu 2 bên.
3. **Chưa có đối chiếu âm thanh (`no_audio`):** chỉ phân tích hình ảnh (`1 FPS`) và hash byte (`SHA-256`).
4. **Giới hạn dung lượng & thời lượng demo:** tối đa `<= 60s` (`maxUploadDurationSeconds`) và `<= 50 MB` / `100 MB` giới hạn cấu hình API (`MEDIA_LIMIT_EXCEEDED`, `E2E-15` fail an toàn không cắt âm thầm).
5. **Giá trị pháp lý:** điểm tương đồng chỉ mang tính hỗ trợ cảnh báo kiểm duyệt, không phải bằng chứng sở hữu bản quyền (`not_ownership_proof`).

## 4. Lưu Ý Môi Trường & Giao Diện Đã Ghi Nhận Khi Kiểm Thử Thực Tế

1. **Định tuyến `10.0.2.2:8010` khi ngắt toàn bộ mạng trên Android Emulator (`WP6`):**
   - Khi chạy `adb shell svc wifi disable` đồng thời `svc data disable` trực tiếp bên trong Android Emulator, giao diện mạng ảo của Emulator bị ngắt tuyến khiến `http://10.0.2.2:8010` báo `SocketException: Network is unreachable (errno = 101)`. App đã xử lý an toàn (không đăng công khai, giữ `Retry same Video ID`).
   - Để demo offline chuẩn: tắt Wi-Fi trên **PC host** (giữ nguyên Wi-Fi ảo của Emulator ở trạng thái *No Internet*), hoặc dùng `adb reverse tcp:8010 tcp:8010` kèm APK build với `--dart-define=COPYRIGHT_API_URL=http://127.0.0.1:8010`.
2. **Thứ tự sắp xếp Android Photo Picker:** Android `MediaStore` sắp xếp video theo thời gian sửa đổi (`mtime`) mới nhất trước và quét mọi video trong `/sdcard/`. Khi quay màn hình diễn tập trên emulator, cần ghi file vào `/data/local/tmp/` để không làm xáo trộn lưới chọn video trong `/sdcard/Movies/`.
3. **Thông báo phân tích mã Flutter 3.50.1 (`flutter analyze`):**
   - `0 errors`. Có `164` thông báo `info`/`warning` có sẵn của dự án trên Flutter SDK `3.50.1` (`163 info` chủ yếu do `package:flutter/material.dart` deprecated after `v3.47.0-0.0.pre` + `1 warning` `unused_local_variable` có sẵn trong `test/features/firebase/firebase_core_operations_test.dart:246`).
4. **Admin Web `Kho bảo vệ động` ở màn hình hẹp (`1440px` khi mở sidebar):** cần cuộn ngang nhẹ để xem hai cột cuối (`Trạng thái`, `Thao tác`).
