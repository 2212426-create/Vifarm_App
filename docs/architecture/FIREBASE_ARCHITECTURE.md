# Kiến Trúc Tích Hợp ViFarm Copyright AI Trên Firebase (`FIREBASE_ARCHITECTURE.md`)

> Phiên bản triển khai chính thức (`VF-AI-006-R1`) cho dự án Firebase `mytiktokclone-f9789` (trên nền baseline `VF-AI-005` commit `3da6ad9f9bd2bef7a3e47d6755b7f02010b210e2`).

---

## 1. Sơ đồ Luồng Tổng thể (Flutter -> Firebase -> Python Worker -> Admin Web -> Public Feed)

```
+----------------------------+       Firebase Auth + Firestore        +----------------------------------+
| ViFarm Mobile (Flutter)    | -------------------------------------> | Cloud Firestore (mytiktokclone)  |
|  - LOCAL_DEMO_MODE=false   |   1. Upload MP4 -> Media Storage       |  - videos/{videoId} (isPublic=0) |
|  - Creator A / Creator B   |   2. Create videos/{id} (pending)      |  - analysis_requests/{id}_v1     |
|  - MyCopyrightVideosScreen |   3. Create analysis_requests         |  - analysis_jobs/{jobId}         |
|  - Feed (approved only)    | <----- Stream status / rejection ------|  - analysis_results/{jobId}      |
+----------------------------+                                        |  - copyright_moderation_queue    |
                                                                      |  - protected_sources (dynamic)   |
+----------------------------+       Firebase Auth (Google Admin)     |  - video_summaries / public_vids |
| ViFarm Admin Web (React)   | <------------------------------------> +----------------------------------+
|  - Moderation.tsx          |   - Đọc queue + candidates + scores                     ^
|  - Side-by-side Compare    |   - Duyệt -> video_summaries + public_videos            |
|  - Dynamic Protect/Revoke  |   - Từ chối + lý do -> ẩn khỏi feed                     | Firebase Admin SDK
+----------------------------+                                                         | (ADC / Service Account)
                                                                                       v
                                                                      +----------------------------------+
                                                                      | Python Copyright Worker (Laptop) |
                                                                      |  - firebase_adapter.py           |
                                                                      |  - Claim + Heartbeat + Retry     |
                                                                      |  - Download MP4 (Storage / HTTPS)|
                                                                      |  - SHA-256 + pHash + DINOv2      |
                                                                      |  - Cache: Gallery v1.0 (100)     |
                                                                      |         + Dynamic v1             |
                                                                      +----------------------------------+
```

---

## 2. Nguồn Dữ liệu Có Thẩm Quyền & Vai Trò Lưu Trữ

1. **Cloud Firestore (`mytiktokclone-f9789`) là nguồn dữ liệu có thẩm quyền:**
   - `videos/{videoId}`: trạng thái video (`moderationStatus`: `pending_review | approved | rejected`, `isPublic`: `false | true`, `mediaState`, `analysisStatus`, `activeJobId`, `analysisSummary`, `copyrightProtectionRequested`, `copyrightProtectionStatus`, `rejectedReason`).
   - `analysis_requests/{videoId}_v{assetVersion}`: yêu cầu phân tích idempotent do client tạo; Worker tự phục hồi job bị thiếu từ `videos` nếu client mất mạng giữa chừng.
   - `analysis_jobs/{jobId}`: hàng đợi job xử lý phía server (`jobId = sha256([videoId, assetVersion, pipelineVersion, analysisGeneration])`), quản lý `status` (`queued | processing | completed | failed | dead_letter`), `claimToken`, `leaseEpoch`, `leaseExpiresAt`, `heartbeatAt`, `attempt`.
   - `analysis_results/{jobId}`: kết quả chi tiết từng ứng viên (`exact`, `phash`, `dinov2`, `matchedBy`, `segments`, `limitations`, `timingsMs`).
   - `copyright_moderation_queue/{videoId}`: hàng đợi cho Admin Web, **chỉ Worker (Admin SDK) và Admin/Moderator được ghi**.
   - `protected_sources/{videoId}`: kho bảo vệ động (`vf-protected-dynamic-v1`), **chỉ Admin/Moderator kích hoạt/thu hồi** sau khi duyệt video.
   - `video_summaries/{videoId}` & `profiles/{uid}/public_videos/{videoId}`: **chỉ được tạo khi Admin duyệt công khai**.
2. **Media Binary Storage trên `mytiktokclone-f9789` (Spark Free Plan):**
   - Kiểm tra thực tế tại dự án `mytiktokclone-f9789` cho thấy `billingEnabled = false`, `firebasestorage.googleapis.com = DISABLED`, và chưa có bucket Cloud Storage (`404`). Do ràng buộc không nâng cấp Blaze, Flutter dùng bộ adapter kép (`USE_FIREBASE_STORAGE=true` cho bucket Firebase Storage khi bật Blaze, và mặc định Cloudinary `dbxinpidm` hiện hành trên Spark), trong khi `firestore.rules` khóa chặt quyền đọc URL của mọi video `pending_review`/`rejected` chỉ cho tác giả và Admin/Moderator.
   - File `firebase/storage.rules` đã được viết và kiểm thử sẵn sàng trên Emulator để deploy ngay khi dự án bật Firebase Storage.
3. **Cache cục bộ trên máy Worker (`services/video-fingerprint/runtime/`):**
   - `coordinator.db` giữ bản chỉ đọc của **100 video Gallery v1.0** (`vf-gallery-v1.0-521bfa20896f`).
   - `firebase_cache/` lưu vector pHash/DINOv2 cục bộ của `protected_sources` (`vf-protected-dynamic-v1`), tự động đồng bộ/thu hồi/xóa khi Firestore thay đổi.
   - SQLite/disk cục bộ **không bao giờ tự quyết định trạng thái công khai** của video.

---

## 3. Thuật toán Khóa Nguyên Baseline (`WP7`)

| Tham số | Giá trị khóa |
|---|---|
| Exact match | SHA-256 toàn tệp (`threshold = 1.0`) |
| Perceptual Hash | `phash-dct63-v2`, `threshold = 0.6825396825396827` |
| Deep Visual Embedding | `DINOv2 ViT-S/14` (`7764ea0f912e53c92e82eb78a2a1631e92725fc8`), `threshold = 0.7462902665138245` |
| Sampling & Alignment | `1 FPS`, temporal affine coverage `>= 80%`, tối thiểu `3` frame |
| Fusion | Hybrid Union 3 nhánh độc lập (**không dùng pHash hard gate**, **không audio mock**) |
| Quyết định công khai | Human-in-the-loop qua Admin Web (không auto-approve/auto-reject) |
