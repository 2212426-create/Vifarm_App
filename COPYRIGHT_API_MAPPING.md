# ViFarm Copyright Integration — API & State Mapping (`VF-AI-004`)

> Tham chiếu mã nguồn thực tế trên nhánh `feat/vf-ai-004`:
> - Coordinator HTTP & Auth: `services/video-fingerprint/server.py`, `services/video-fingerprint/store.py`
> - CPU Worker & Pipeline: `services/video-fingerprint/worker.py`, `services/video-fingerprint/pipeline.py`
> - Flutter Client: `apps/mobile-flutter/lib/features/video_upload/services/copyright_coordinator_service.dart`, `apps/mobile-flutter/lib/features/video_upload/providers/upload_provider.dart`
> - Admin Web Client: `apps/admin-web/src/lib/copyrightCoordinator.ts`, `apps/admin-web/src/pages/Moderation.tsx`

---

## 1. Endpoints HTTP Coordinator (`http://127.0.0.1:8010` / Android Emulator `http://10.0.2.2:8010`)

| Endpoint | Method | Auth | Consumer | Mô tả thực tế |
|---|---|---|---|---|
| `/health` | `GET` | Public | Flutter, Admin Web, `start_demo_local.ps1` | Trả về `status`, `mode`, `pipelineVersion`, `dinov2Revision`, `weightsVerified`, `thresholds`, `activeIndexVersion`, `dynamicIndexVersion`, `maxUploadDurationSeconds`, `maxUploadBytes`. |
| `/api/v1/auth/login` | `POST` | Public (username + password) | Flutter, Admin Web | Xác thực PBKDF2-HMAC-SHA256 đối chiếu bảng `test_users`; cấp HMAC Bearer token (TTL 43200s); role/status luôn đọc từ DB server. |
| `/api/v1/auth/me` | `GET` | Bearer token | Flutter, Admin Web | Xác thực lại session khi khởi động app. |
| `/api/v1/media/upload` | `POST` | Creator/Admin Bearer | Flutter Upload | Nhận raw `video/mp4` bytes (`<= 50MB`), ghi file cục bộ, tính **SHA-256 toàn bộ file** phía server (`serverSha256`), trả `{storageObject, objectGeneration, serverSha256, sizeBytes}`. |
| `/api/v1/videos/upload-complete` | `POST` | Creator/Admin Bearer | Flutter Upload | Validate `authorId` từ token, ghi `videos` (`is_public=0`, `moderation_status='pending_review'`), tạo `analysis_jobs` (`status='queued'`), thiết lập `copyright_protection_status='pending_approval'` nếu `isCopyrightProtected=true`. Idempotent theo `(videoId, assetVersion)`. |
| `/api/v1/videos/{videoId}/status` | `GET` | Owner / Admin Bearer | Flutter Upload Polling | Trả trạng thái job/phân tích/kiểm duyệt riêng tư của creator (`403` nếu không phải tác giả hoặc admin/moderator). |
| `/api/v1/videos/mine` | `GET` | Authenticated Bearer | Flutter `MyCopyrightVideosScreen` | Danh sách video do chính creator sở hữu (`media_state != 'deleted'`). |
| `/api/v1/feed/public` | `GET` | Public | Flutter `VideoFeedScreen` | Chỉ trả video thỏa `is_public=1 AND moderation_status='approved' AND media_state='validated'`. Không rò rỉ video pending/rejected. |
| `/api/v1/media/public/{videoId}` | `GET` | Public (guard chặt) | Flutter `VideoPlayerWidget` | Stream MP4 (hỗ trợ HTTP Range `206`). Trả `403` nếu video chưa được duyệt công khai. |
| `/api/v1/admin/moderation/queue` | `GET` | Admin/Moderator Bearer | Admin Web `Moderation.tsx` | Danh sách hàng đợi kiểm duyệt kèm ứng viên tương đồng, điểm Exact/pHash/DINOv2, phân đoạn thời gian, `limitations`, `sourcePreviewUrl`, `previewUrl`. |
| `/api/v1/admin/moderation/{videoId}/decide` | `POST` | Admin/Moderator Bearer | Admin Web `Moderation.tsx` | Nhận `decision: 'approved' | 'rejected'`, `note`, `registerProtection`. Nếu `approved`: mở `is_public=1`, thêm vào `public_videos`, và nếu cấp bảo vệ thì trích feature vào `vf-protected-dynamic-v1`. |
| `/api/v1/admin/protected-sources` | `GET` | Admin/Moderator Bearer | Admin Web `Moderation.tsx` | Liệt kê danh sách video bảo vệ bản quyền động (`vf-protected-dynamic-v1`). |
| `/api/v1/admin/copyright/{videoId}/revoke` | `POST` | Admin/Moderator Bearer | Admin Web `Moderation.tsx` | Thu hồi bảo vệ bản quyền động (`status='revoked'`), Worker tự động reload cache và ngừng gắn cờ cho các upload sau. |
| `/api/v1/admin/media/video/{videoId}` | `GET` | Admin/Moderator (`Bearer` hoặc `?token=...`) | Admin Web Side-by-Side Player | Stream video người dùng tải lên để đối chiếu trước khi công khai. |
| `/api/v1/admin/media/source/{sourceId}` | `GET` | Admin/Moderator (`Bearer` hoặc `?token=...`) | Admin Web Side-by-Side Player | Stream video nguồn (từ `Gallery v1.0 ZIP` hoặc `dynamic_protected_sources`). |

---

## 2. Ánh xạ Trạng thái Backend (`store.py`) -> Flutter (`UploadStatus`) -> UI

| Backend `mediaState` / `jobStatus` / `conclusion` / `moderationStatus` | Flutter `UploadStatus` | Thông điệp hiển thị cho Creator (trung lập, không kết luận sai phạm) |
|---|---|---|
| Đang POST bytes lên `/api/v1/media/upload` | `UploadStatus.uploading` | `"Đang tải tệp video gốc lên máy chủ đối chiếu..."` |
| `jobStatus = queued` / `mediaState = pending_analysis` | `UploadStatus.queued` | `"Đang chờ Copyright Worker xử lý..."` |
| `jobStatus = processing` / `mediaState = analyzing` | `UploadStatus.analyzing` | `"Đang phân tích bản quyền (SHA-256 / pHash / DINOv2)..."` |
| `analysisStatus = completed`, `conclusion = similarity_candidates_found`, `moderationStatus = pending_review` | `UploadStatus.matchedPendingReview` | `"Phát hiện video có nội dung tương đồng (N ứng viên). Video của bạn sẽ được kiểm duyệt viên xem xét trước khi công khai."` |
| `analysisStatus = completed`, `conclusion = no_match_above_threshold`, `moderationStatus = pending_review` | `UploadStatus.noMatchPendingReview` | `"Không phát hiện video tương đồng trong phạm vi dữ liệu đối chiếu. Video đang chờ kiểm duyệt viên phê duyệt trước khi lên bảng tin công khai."` |
| `moderationStatus = approved`, `isPublic = true` | `UploadStatus.approved` | `"Được duyệt & đã công khai"` (+ trạng thái `copyrightProtectionStatus`: `protected` / `none`) |
| `moderationStatus = rejected` | `UploadStatus.rejected` | `"Video bị từ chối công khai. Lý do: <reviewNote>"` |
| `jobStatus in (failed, dead_letter)` hoặc `mediaState in (invalid, analysis_failed)` | `UploadStatus.error` | Thông báo `safeError.safeMessage`; video giữ `isPublic=false`, tuyệt đối không tự động lọt vào bảng tin công khai. |

---

## 3. Ánh xạ Bảo vệ Bản quyền Động (`WP3`)

| Hành động | Giá trị `copyrightProtectionRequested` | Giá trị `copyrightProtectionStatus` | Ghi chú |
|---|---|---|---|
| Creator bật switch *Bảo vệ bản quyền* lúc đăng | `true` | `pending_approval` | Chưa chèn vào `vf-protected-dynamic-v1` khi video chưa được Admin duyệt. |
| Admin chọn *Duyệt & Công khai* + tick *Cấp bảo vệ bản quyền* | `true` | `protected` | Thêm vào `dynamic_protected_sources` (`index_version = vf-protected-dynamic-v1`). Giữ nguyên 100 nguồn `vf-gallery-v1.0-521bfa20896f`. |
| Admin chọn *Duyệt & Công khai* nhưng bỏ tick cấp bảo vệ | `true` | `none` / không kích hoạt | Video được công khai nhưng không bảo vệ động. |
| Admin *Từ chối* video | `true` | `rejected` | Không công khai, mọi bản ghi bảo vệ động (nếu có) chuyển `revoked`. |
| Admin *Thu hồi bảo vệ* tại tab `Kho bảo vệ động` | `true` | `revoked` | `dynamic_protected_sources.status = 'revoked'`, Worker cache tự động làm mới ngay ở chu kỳ xử lý kế tiếp. |
