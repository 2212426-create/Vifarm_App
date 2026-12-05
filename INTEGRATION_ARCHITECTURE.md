# Kiến trúc Tích hợp Copyright Worker vào ViFarm (`INTEGRATION_ARCHITECTURE.md`)

> Tài liệu mô tả kiến trúc thực tế đã triển khai trên nhánh `feat/vf-ai-004` ở chế độ **Local Demo Mode biệt lập** (`SQLite WAL + HTTP Coordinator + CPU Worker + Admin Web + Flutter Mobile App`).

---

## 1. Sơ đồ Luồng Tổng thể (Upload -> Worker -> Admin -> Public Feed & Dynamic Protection)

```
+-----------------------+        POST /api/v1/auth/login        +------------------------------------+
| Flutter App (Android) | ------------------------------------> | Copyright Coordinator API (:8010)   |
|  - Creator A (Goc)    |                                       |  - Auth HMAC Bearer + DB Roles      |
|  - Creator B (Reup)   | ---- POST /api/v1/media/upload -----> |  - Server computes full SHA-256     |
|  - COPYRIGHT_API_URL  | ---- POST /api/v1/videos/             |  - Enforces is_public=0, pending    |
|    = 10.0.2.2:8010    |      upload-complete ---------------> |  - Idempotent analysis_jobs queue   |
+-----------------------+                                       +------------------------------------+
           ^                                                               |              ^
           | GET /api/v1/videos/{id}/status                                | claim/heart  | commit_success
           | GET /api/v1/videos/mine                                       v beat         |
           | GET /api/v1/feed/public (CHI video approved)       +------------------------------------+
           | GET /api/v1/media/public/{id} (403 neu pending)    | CPU Copyright Worker               |
           +----------------------------------------------------+  - Verify DINOv2 weights SHA-256   |
                                                                |  - OpenCV <= 60s validation         |
+-----------------------+    GET /admin/moderation/queue        |  - Branch 1: SHA-256 exact match   |
| Admin Web (React/TS)  | <-----------------------------------> |  - Branch 2: pHash (>= 0.6825)     |
|  http://127.0.0.1:3000|    GET /admin/media/{video|source}    |  - Branch 3: DINOv2 (>= 0.7463)    |
|  - admin_demo         |    POST /admin/moderation/{id}/decide |  - Hybrid Union (NO pHash gate)    |
|  - Compare 2 videos   |    POST /admin/copyright/{id}/revoke  |  - Gallery v1.0 (100) + Dynamic v1 |
+-----------------------+                                       +------------------------------------+
```

---

## 2. Nguyên tắc Bất biến đã Khóa

1. **Loại bỏ hoàn toàn Fake/Client Copyright Logic**:
   - Đã gỡ bỏ hoàn toàn khỏi luồng `UploadNotifier.uploadAndSaveVideo` cơ chế băm giả 2048-byte header, tải 200 record về RAM Flutter, tự động chặn `VideoCopyrightService.evaluateCopyrightRisk()` và giả duyệt bằng `_geminiService.mockAnalyzeVideo()`.
   - Đã gỡ bỏ hoàn toàn `useEffect` tự động duyệt bài trên [`Moderation.tsx`](file:///D:/Vifarm_App/apps/admin-web/src/pages/Moderation.tsx).
2. **Bảo vệ Kho Đóng băng (`vf-gallery-v1.0-521bfa20896f`) & Tách Kho Động (`vf-protected-dynamic-v1`)**:
   - Kho 100 nguồn chuẩn `vf-gallery-v1.0-521bfa20896f` (50 agriculture, 50 non_agriculture) không bao giờ bị ghi đè bởi video người dùng.
   - Video do Creator tải lên với công tắc *Bảo vệ bản quyền* chỉ được đưa vào bảng `dynamic_protected_sources` (`index_version = vf-protected-dynamic-v1`) **sau khi** Worker phân tích thành công và Admin phê duyệt công khai kèm xác nhận cấp bảo vệ.
   - Worker tự động kiểm tra thay đổi bảng `dynamic_protected_sources` (`_dynamic_stamp`) để cập nhật bộ nhớ ngay lập tức cho các lượt kiểm tra tiếp theo, không cần khởi động lại Worker.
3. **Chặn rò rỉ nội dung chưa kiểm duyệt (`Pending Isolation`)**:
   - Mọi video sau upload đều mang `is_public = 0`, `moderation_status = 'pending_review'`.
   - `GET /api/v1/feed/public` chỉ lọc `WHERE is_public=1 AND moderation_status='approved' AND media_state='validated'`.
   - `GET /api/v1/media/public/{videoId}` trả HTTP `403` cho video chưa duyệt.
   - Lỗi kỹ thuật hoặc quá 60s chuyển về `media_state='invalid'` / `dead_letter`, tuyệt đối không rơi vào feed công khai.
4. **Xác thực & Cô lập quyền ở Backend (`WP5`)**:
   - Toàn bộ route private/admin đều bắt buộc Bearer HMAC token ký bởi server Coordinator và truy xuất `role` thật từ bảng `test_users`.
   - Header giả mạo từ client (`X-Actor-Role`, `X-Actor-Id`) bị từ chối bằng `401` / `403`.
