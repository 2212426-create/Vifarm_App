# Bàn giao sang Giai đoạn Tiếp theo (`HANDOFF_TO_VF_AI_005.md`)

> Trạng thái bàn giao từ `VF-AI-004` (nhánh `feat/vf-ai-004`, Local Demo Mode biệt lập đạt kiểm thử thực tế trước demo 06/12/2026) sang `VF-AI-005` (triển khai Cloud / Firebase Production).

---

## 1. Những gì `VF-AI-004` đã Hoàn thiện & Nghiệm thu

- **Backend Coordinator + Worker (`services/video-fingerprint/`)**:
  - Auth HMAC Bearer + phân quyền `test_users` từ DB server (`creator_a`, `creator_b`, `admin_demo`, `mod_demo`, `viewer_demo`).
  - Bảo vệ bản quyền động `vf-protected-dynamic-v1` (cấp khi Admin duyệt, hỗ trợ Revoke, tự reload cache Worker).
  - HTTP upload + streaming có Range `206` & guard `403` cho media chưa công khai.
- **Admin Web (`apps/admin-web/`)**:
  - Đăng nhập `admin_demo`, thanh trạng thái Coordinator, danh sách hàng đợi kiểm duyệt, modal đối chiếu video 2 bên cạnh nhau (Query vs Matched Source + điểm Exact/pHash/DINOv2 + segments), duyệt + tick cấp bảo vệ bản quyền, từ chối có lý do, và tab `Kho bảo vệ động` + nút thu hồi bảo vệ.
- **Flutter Mobile (`apps/mobile-flutter/`)**:
  - `LocalDemoAuthNotifier` + `local_demo_login_sheet.dart` chuyển nhanh giữa `Creator A` và `Creator B` ở `10.0.2.2:8010`.
  - `CopyrightCoordinatorService` & `UploadNotifier` upload byte MP4 thật, idempotent `videoId` khi thử lại, polling trạng thái Worker, thông điệp trung lập, lưu danh sách theo dõi.
  - Màn hình [`my_copyright_videos_screen.dart`](file:///D:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/layouts/my_copyright_videos_screen.dart) và Public Feed lọc chỉ video đã duyệt công khai.
- **Kịch bản khởi chạy demo**: [`scripts/start_demo_local.ps1`](file:///D:/Vifarm_App/scripts/start_demo_local.ps1) và [`DEMO_RUNBOOK.md`](file:///D:/Vifarm_App/DEMO_RUNBOOK.md).

---

## 2. Việc bắt buộc phải làm khi chuyển sang Production (`VF-AI-005`)

1. **Thay Local Demo Auth bằng Firebase Auth Custom Claims + Server Verification**:
   - Sử dụng Firebase ID Token xác thực trên Cloud Coordinator/Cloud Run thay vì `test_users` SQLite.
2. **Khóa chặt `firebase/firestore.rules` & bổ sung `firebase/storage.rules`**:
   - Khóa `videos/{videoId}` không cho client tự sửa `moderationStatus`, `isPublic`, `copyrightProtectionStatus`, `activeJobId`.
   - Khóa `public_videos`, `video_summaries`, `profiles/{uid}/public_videos`, `copyright_moderation_queue`, `video_fingerprints` chỉ cho Admin/Backend service account ghi.
   - Bổ sung `storage.rules` tách bucket/prefix `raw_pending/` (private) và `public_approved/`.
3. **Di chuyển Persistence từ SQLite WAL sang Firestore / PostgreSQL + GCS + Cloud Tasks / Pub/Sub**:
   - Giữ nguyên contract trạng thái (`queued`, `processing`, `completed`, `similarity_candidates_found` / `no_match_above_threshold`, `pending_review`, `approved`, `rejected`, `protected`, `revoked`).
4. **Mở rộng Thuật toán tương lai (nếu cần)**:
   - Nghiên cứu segment-level / temporal window localization cho đoạn chèn ngắn (`<= 3s` trên nền dài) — đây là hạn chế đã ghi nhận từ `VF-AI-002` và `DEMO_07`.
   - Bổ sung Audio Fingerprint độc lập ở phiên bản sau nếu sản phẩm yêu cầu đối chiếu âm thanh.
5. **Tắt cờ `LOCAL_DEMO_MODE`** trên build release (`--dart-define=LOCAL_DEMO_MODE=false`, HTTPS endpoint thật).
