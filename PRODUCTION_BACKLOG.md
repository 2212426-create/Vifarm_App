# Backlog Chuyển Tiếp Lên Production (`PRODUCTION_BACKLOG.md`)

> Danh sách công việc bắt buộc để nâng cấp ViFarm Copyright Protection từ bản `Local Demo (VF-AI-004/005)` lên môi trường Production sau ngày demo `06/12/2026`.

| Ưu tiên | Hạng mục | Thành phần | Mô tả kỹ thuật & Tiêu chí hoàn thành |
|---|---|---|---|
| **P0** | Khóa `firebase/firestore.rules` | Firebase / Backend | Cấm client đọc `videos` chưa `approved`; chặn author sửa `moderationStatus`, `isPublic`, `copyrightProtectionStatus`, `activeJobId`; khóa ghi `public_videos`, `video_summaries`, `copyright_moderation_queue`, `video_fingerprints`, `analysis_jobs`, `analysis_results` chỉ cho Service Account / Cloud Functions. |
| **P0** | Bổ sung `firebase/storage.rules` | Firebase Storage | Tách bucket/prefix `raw_pending/{uid}/` (chỉ owner + service account đọc) và `public_approved/` (đọc công khai sau khi Admin duyệt). |
| **P0** | Thay Demo Auth bằng Firebase ID Token | Coordinator / Admin Web | Bỏ bảng `test_users` & demo credentials; xác thực Firebase ID Token + Custom Claims (`admin`, `moderator`, `creator`) ở mọi endpoint Coordinator. |
| **P0** | Tắt `LOCAL_DEMO_MODE` trên bản Release | Flutter App | Build production với `--dart-define=LOCAL_DEMO_MODE=false` và HTTPS endpoint thật; ẩn `LocalDemoLoginSheet`. |
| **P1** | Di chuyển persistence sang Cloud SQL / Firestore + GCS + Cloud Tasks | Backend Infrastructure | Thay SQLite WAL và ổ đĩa local bằng Firestore/PostgreSQL + Google Cloud Storage + Cloud Tasks/PubSub; giữ nguyên state machine (`queued` → `processing` → `completed`, `candidate_only`, `pending_approval` → `protected` → `revoked`). |
| **P1** | Triển khai Worker GPU / Autoscaling trên Cloud Run / GKE | AI Worker | Đóng gói DINOv2 + FFmpeg container hóa với model baked-in & SHA-256 verification; hỗ trợ hàng đợi đồng thời nhiều creator. |
| **P1** | Xử lý video dài (`> 60s`) & kích thước lớn | Worker / Pipeline | Nâng giới hạn upload production với chunked upload + streaming decode theo cửa sổ thời gian thay vì giới hạn demo 60s. |
| **P2** | Nghiên cứu Window/Segment Localization cho đoạn chèn ngắn (`<= 3s`) | AI Research (`VF-AI-006+`) | Khắc phục giới hạn `short_insert_not_supported` bằng đối chiếu cục bộ thay vì ngưỡng phủ toàn truy vấn 80%. |
| **P2** | Thêm nhánh Audio Fingerprint (Chromaprint / Audio Embeddings) | AI Research (`VF-AI-006+`) | Bổ sung tín hiệu âm thanh độc lập vào cơ chế Union hỗ trợ kiểm duyệt viên. |
| **P2** | Dọn cảnh báo Flutter SDK 3.50 & Code-splitting Admin Web | Frontend Maintenance | Cập nhật import `material_ui` khi nâng cấp ổn định và tách chunk JS Admin Web (`index.js` hiện `1,198.56 kB`). |
