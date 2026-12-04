# HANDOFF_TO_FLUTTER_AGENT — Hợp Đồng Tích Hợp Copyright Worker (VF-AI-003-R1)

**Từ:** Backend / AI Worker Agent (`VF-AI-003-R1`)  
**Tới:** Flutter Mobile & Admin Web Integration Agent  
**Commit nền:** `65e37a131e9479da092562fe60c0040451b71130` (`master`)  
**Service nguồn:** [services/video-fingerprint/](file:///D:/Vifarm_App/services/video-fingerprint/) (`config.py`, `pipeline.py`, `store.py`, `worker.py`, `server.py`, `video_fingerprint_worker.py`)  
**Trạng thái:** **`READY_FOR_FLUTTER_INTEGRATION`** (Backend Coordinator + Worker + 100-source Gallery Index + HTTP API đã chạy thật và nghiệm thu trên local/test; Mobile & Admin Web chưa đấu nối)

---

## 1. Kiến trúc & Nguyên tắc bắt buộc

1. **Tuyệt đối không tự kết luận bản quyền ở Client hay Worker:** Mọi điểm số chỉ là **tín hiệu tương đồng (`candidate_only`)**. Không auto-block upload hay auto-approve dựa trên mô tả/score.
2. **Luồng chuẩn:** `Client upload media xong -> Backend/Coordinator xác minh object -> tạo analysis_job -> Worker claim/lease -> trích xuất 1 FPS SHA-256 + phash-dct63-v2 + DINOv2 ViT-S/14 -> đối chiếu Gallery 100 nguồn -> commit atomic vào analysis_results + copyright_moderation_queue (isPublic=false, moderationStatus=pending_review) -> Admin duyệt thủ công mới ghi public_videos`.
3. **Không nhét pHash/DINOv2 blob lên client hoặc `videos` public:** Private feature blobs nằm trong `private://blobs/...`, bị API chặn `403 FORBIDDEN` với role `client`.

---

## 2. Schema `analysis_jobs` và `analysis_results` thực tế

### 2.1. Bảng/Document `analysis_jobs` ([store.py](file:///D:/Vifarm_App/services/video-fingerprint/store.py#L229-L250))

| Field | Kiểu | Bắt buộc | Quy tắc / Nguồn ghi |
|---|---|---|---|
| `job_id` | `string` (64 hex) | Có | `SHA256(compact JSON [videoId, assetVersion, pipelineVersion, analysisGeneration])`. Khóa chống trùng (idempotent PK). |
| `video_id` | `string` | Có | ID video nội bộ |
| `asset_version` | `integer >= 1` | Có | Server tăng khi thay storage object / generation |
| `analysis_generation` | `integer >= 1` | Có | Server tăng khi yêu cầu phân tích lại |
| `pipeline_version` | `string` | Có | Cố định `"vf-hybrid-union-1fps-v1"` |
| `reference_index_version` | `string` | Có | Snapshot bất biến hiện tại `"vf-gallery-v1.0-521bfa20896f"` |
| `storage_object` | `string` | Có | Đường dẫn hợp lệ thuộc `storage_root` (backend allowlist; không nhận URL ngoài) |
| `object_generation` | `string` | Có | Phiên bản object lưu trữ |
| `expected_sha256` | `string \| null` | Tùy chọn | Nếu có, Worker đối chiếu SHA-256 byte thực; lệch trả `SHA256_MISMATCH` |
| `max_duration_seconds` | `float` | Có | Giới hạn upload sản phẩm `60.0`s (`MEDIA_LIMIT_EXCEEDED`); Gallery v1.0 dùng `90.0`s |
| `status` | `enum` | Có | Xem Mục 3 |
| `attempt` / `max_attempts` | `integer` | Có | Bắt đầu `0`, mặc định `max_attempts = 3` |
| `claim_token` | `string \| null` | Backend | UUID nonce mới mỗi lần claim |
| `lease_epoch` | `integer` | Backend | Tăng mỗi lần claim, chống stale worker |
| `lease_expires_at` / `next_attempt_at` | `float \| null` | Backend | Epoch trusted backend; backoff `5s / 20s / 60s` |
| `last_error_json` | `string \| null` | Worker | JSON lỗi `{code, retryable, phase, safeMessage}` |
| `created_at` / `updated_at` | `string` | Backend | RFC3339 UTC |

### 2.2. Kết quả `analysis_results` ([worker.py](file:///D:/Vifarm_App/services/video-fingerprint/worker.py#L140-L176))

- `resultId` (`= jobId`), `jobId`, `videoId`, `assetVersion`, `analysisGeneration`, `pipelineVersion`
- `analysisStatus`: `"completed" | "failed" | "obsolete"`
- `sha256`: `string (64 hex) | null`
- `media`: `{sizeBytes, durationSeconds, width, height, sourceFps, sampledFrameCount, sampleFps}` | `null`
- `featureArtifacts`: mảng descriptor private blob (chỉ Backend/Admin đọc metadata, URI dạng `private://blobs/...`)
- `referenceSnapshot`: `{indexVersion, manifestSha256, eligibleSourceCount, scannedSourceCount, excludedQueryVideoId, policyVersion}`
- `candidates`: tối đa `15` ứng viên (Top-`5`/nhánh hợp lại, dedup theo `(sourceVideoId, sourceAssetVersion)`)
- `conclusion`: `"similarity_candidates_found" | "no_match_above_threshold" | "analysis_unavailable"`
- `limitations`: **bắt buộc có đủ 5 cờ:** `["whole_query_affine_80pct", "min_3_sampled_frames", "short_insert_not_supported", "no_audio", "not_ownership_proof"]`
- `timingsMs`: `{download, hash, decodeAndFeatures, query, total, modelLoad}`
- `error`: `null` hoặc `{code, retryable, phase, safeMessage}`
- `createdAt`: RFC3339 UTC

---

## 3. Enum trạng thái thực tế

| Nhóm | Giá trị hợp lệ | Ý nghĩa / Luồng chuyển |
|---|---|---|
| `videos.media_state` | `uploaded` → `validated` \| `invalid` \| `deleted` | Tách biệt media state khỏi moderation state |
| `analysis_jobs.status` | `queued` \| `leased` \| `retry_wait` \| `completed` \| `obsolete` \| `dead_letter` | `queued` → `leased` → `completed` / `retry_wait` / `dead_letter` / `obsolete` |
| `analysis_results.analysisStatus` | `completed` \| `failed` \| `obsolete` | Kết quả từ Worker |
| `analysis_results.conclusion` | `similarity_candidates_found` \| `no_match_above_threshold` \| `analysis_unavailable` | `no_match_above_threshold` **KHÔNG** có nghĩa "không sao chép" với đoạn chèn ngắn `< 5s` |
| `copyright_moderation_queue.review_signal` | `candidate_only` \| `clear_to_human_review` | Tín hiệu gợi ý cho Admin |
| `videos.moderation_status` & `queue.status` | `pending_review` (video) / `pending` (queue) → `approved` \| `rejected` | **Chỉ `admin` / `moderator` chuyển được.** Chỉ `approved` + `validated` mới ghi `public_videos` |

---

## 4. Payload `candidate` thực tế (lấy nguyên văn từ kết quả chạy Demo Kit)

Ví dụ thật từ `DEMO_01_EXACT_COPY` ([logs/demo_kit_runs.json](file:///D:/Vifarm_App/services/video-fingerprint/logs/demo_kit_runs.json#L124-L170)):

```json
{
  "sourceVideoId": "147697554",
  "sourceAssetVersion": 1,
  "sourceSha256": "a64ff7bb9a36ca301689509c126fb57dcc31d221fdc8b66cd112fe2a94300c06",
  "referenceFeatureVersion": "dinov2-vits14-7764ea0f912e53c92e82eb78a2a1631e92725fc8-resize224-v2",
  "matchedBy": ["exact", "dinov2", "phash"],
  "exactByteMatch": true,
  "scores": {
    "exact": 1.0,
    "phash": 1.0,
    "dinov2": 1.0
  },
  "thresholdsApplied": {
    "exact": 1.0,
    "phash": 0.6825396825396827,
    "dinov2": 0.7462902665138245
  },
  "policyVersion": "vf-copyright-policy-v1-candidate-only",
  "segments": [
    {
      "method": "exact",
      "queryStartSeconds": 0.0,
      "queryEndSeconds": 29.2997,
      "sourceStartSeconds": 0.0,
      "sourceEndSeconds": 29.2997,
      "speed": 1.0,
      "orientation": "normal",
      "queryCoverage": 1.0,
      "matchedFrames": 30
    }
  ],
  "reviewSignal": "candidate_only"
}
```

> [!NOTE]
> Thứ tự ưu tiên trả trong `candidates` đã được sắp chuẩn: **`exact` > `dinov2 >= 0.74629` > `phash-only >= 0.68254`**, giữ nguyên điểm float gốc từng nhánh (không trộn điểm thành xác suất vi phạm).

---

## 5. Quyền truy cập dữ liệu & Hợp đồng HTTP API ([server.py](file:///D:/Vifarm_App/services/video-fingerprint/server.py))

| Endpoint | Actor hợp lệ | Hành vi | Chặn role sai |
|---|---|---|---|
| `POST /api/v1/videos/upload-complete` | Trusted Upload Callback / Backend | Tạo `videos` (`pending_review`, `isPublic=false`) + `analysis_job` idempotent | Check allowlist `storageObject` (`403` / `404`) |
| `GET /api/v1/videos/{videoId}/status` | Client / Author | Trả `{videoId, assetVersion, analysisGeneration, mediaState, moderationStatus, isPublic, jobStatus, analysisStatus, safeError}` | Không trả `candidates`, `blobs`, hay URL nội bộ |
| `GET /api/v1/feed/public` | Public / Guest / Client | Chỉ trả `public_videos` đã `approved` & `validated` | Video `pending_review` hoặc `rejected` = `0` |
| `GET /api/v1/admin/moderation/queue` | `admin` / `moderator` + `X-Admin-Secret` | Trả hàng đợi kiểm duyệt kèm `candidates` & `limitations` | `client` / `worker` → `403 FORBIDDEN` |
| `GET /api/v1/admin/results/{jobId}` | `admin` / `moderator` | Trả full `analysis_results` JSON | `client` → `403 FORBIDDEN` |
| `POST /api/v1/admin/moderation/{videoId}/decide` | `admin` / `moderator` | `{decision: "approved" \| "rejected", note}` + ghi `audit_logs` + publish/unpublish `public_videos` | `client` → `403 FORBIDDEN` |
| `POST /api/v1/worker/*` | Trusted Worker (`X-Worker-Secret`) | `claim`, `heartbeat`, `commit` | `client` → `403 FORBIDDEN` |
| `GET /api/v1/internal/blobs/*` | Internal Worker filesystem only | Đọc đặc trưng nội bộ | Mọi HTTP client → `403 FORBIDDEN` |
| `POST /api/v1/analysis_jobs` / `analysis_results` | Bị cấm qua HTTP client | Bảo vệ hàng đợi | Mọi client → `403 FORBIDDEN` |

---

## 6. Cách Mobile (Flutter) tích hợp & theo dõi tiến trình

1. **Các điểm Flutter cũ cần thay thế khi đấu nối:**
   - Gỡ bỏ băm header 2048 byte giả lập, bỏ `getAllVideosForCopyrightCheck()` (tải 200 video về RAM), bỏ `evaluateCopyrightRisk` tự chặn và `_geminiService.mockAnalyzeVideo()` tại [upload_provider.dart:99-136](file:///D:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/providers/upload_provider.dart#L99-L136) và [video_copyright_service.dart](file:///D:/Vifarm_App/apps/mobile-flutter/lib/features/upload/services/video_copyright_service.dart).
   - Ngưng ghi ngay vào `video_summaries` và `profiles/{authorId}/public_videos` trong [upload_repository.dart:196-209](file:///D:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/repositories/upload_repository.dart#L196-L209) khi `moderationStatus != 'approved'`.
   - Ngưng cho client tự ghi `copyright_moderation_queue` hoặc đọc trực tiếp `video_fingerprints` (cần đồng bộ cập nhật [firestore.rules](file:///D:/Vifarm_App/firebase/firestore.rules#L97-L130) trong task Flutter/Firebase riêng).
2. **Luồng theo dõi tiến trình trên App Creator:**
   - Sau khi upload media xong, gọi endpoint upload-complete (`isPublic: false`, `moderationStatus: 'pending_review'`).
   - Hiển thị thông báo cho tác giả: *"Video đã tải lên và đang chờ phân tích kỹ thuật & kiểm duyệt trước khi xuất bản."*
   - Poll `GET /api/v1/videos/{videoId}/status` mỗi `3–5s` (hoặc lắng nghe summary doc chỉ tác giả đọc được):
     - `jobStatus in ('queued', 'leased', 'retry_wait')`: hiện trạng thái **Đang kiểm tra video...**
     - `analysisStatus == 'completed'` & `moderationStatus == 'pending_review'`: hiện **Đã hoàn tất phân tích, đang chờ Quản trị viên duyệt**.
     - `moderationStatus == 'approved'` & `isPublic == true`: hiện **Đã xuất bản**.
     - `moderationStatus == 'rejected'`: hiện lý do từ chối đã được duyệt.

### Bảng mã lỗi UI cần hiển thị cho người dùng (Flutter)

| Mã lỗi (`safeError.code`) | Hành vi UI đề xuất | Cho phép thử lại? |
|---|---|---|
| `MEDIA_LIMIT_EXCEEDED` | Báo rõ *"Video vượt giới hạn thời lượng (tối đa 60 giây) hoặc dung lượng/độ phân giải cho phép. Vui lòng chọn clip ngắn hơn."* | Không tự retry cùng file; chọn video khác |
| `INVALID_MEDIA`, `NO_DECODABLE_FRAMES` | *"Tệp video bị hỏng hoặc không đọc được khung hình. Vui lòng xuất lại định dạng MP4 H.264."* | Chọn / re-export video khác |
| `SHA256_MISMATCH` | *"Tệp tải lên bị lỗi toàn vẹn dữ liệu trong lúc truyền. Vui lòng tải lên lại."* | Tải lên lại |
| `STORAGE_UNAVAILABLE`, `DOWNLOAD_TIMEOUT`, `INDEX_STALE` (đang `retry_wait`) | Hiển thị trạng thái trung tính *"Hệ thống đang xử lý, vui lòng chờ..."* (không báo lỗi cho user khi đang retry ngầm) | Worker tự retry 3 lần (`5/20/60s`) |
| `dead_letter` (`MODEL_LOAD_FAILED`, `RESOURCE_EXHAUSTED`, hết retry) | *"Chưa thể tự động kiểm tra video lúc này; video đã được chuyển hàng đợi kiểm duyệt thủ công."* | Không mất video; chuyển Admin xử lý |

---

## 7. Cách Web Admin xem bằng chứng, xử lý cảnh báo & các ca bắt buộc duyệt tay

1. **Điểm Web Admin cũ cần tắt khi đấu nối:** Trong [Moderation.tsx:100-118](file:///D:/Vifarm_App/apps/admin-web/src/pages/Moderation.tsx#L100-L118), **bắt buộc tắt** `useEffect` auto-approve theo Gemini text (`runAutoModeration`), thay bằng đọc `GET /api/v1/admin/moderation/queue?status=pending`.
2. **Hiển thị bằng chứng trên Web Admin:**
   - Hiển thị `conclusion`, `review_signal` (`candidate_only` vs `clear_to_human_review`), và danh sách `candidates`:
     - Nhãn **Trùng byte tuyệt đối (`exact = 1.0`)**: hiện ID video nguồn + `sourceSha256`.
     - Nhãn **Tương đồng thị giác (`dinov2`)**: hiện cosine score, khoảng thời gian `queryStartSeconds..End` ↔ `sourceStartSeconds..End` và `speed` (ví dụ tua nhanh `1.25x`).
     - Nhãn cảnh báo riêng **`pHash-only`** (khi `matchedBy == ["phash"]` và `dinov2 < 0.74629`): **gắn tag cảnh báo "Độ tin cậy thấp hơn — dễ nhầm với viền đen hoặc cảnh tối"**, nhắc moderator kiểm tra bằng mắt.
   - Luôn hiển thị banner giới hạn chuẩn từ `limitations`: *"Tín hiệu chỉ hỗ trợ đối chiếu, không thay thế bằng chứng quyền sở hữu và không tự phát hiện đoạn chèn ngắn 2–4.5 giây."*
3. **Các trường hợp BẮT BUỘC duyệt thủ công (Human-in-the-loop):**
   - **100% video mới** trong trạng thái `pending_review` (không có chế độ auto-approve/auto-reject).
   - **Ca tương đồng cao (`exact = 1.0` hoặc `dinov2 >= 0.7463`):** Vẫn bắt buộc người duyệt kiểm tra xem có phải chính chủ đăng lại, clip cấp phép/CC, hoặc **cảnh quay khác nguồn nhưng trùng chủ đề** (ví dụ `DEMO_06_HARD_NEGATIVE_COMBINE`: hai máy gặt khác tác giả đạt `DINOv2 = 0.8021`).
   - **Ca `pHash-only`:** Dễ dương tính giả ở video có viền đen (`aspect_change`) hoặc cảnh tối (`CNC` vs đài phun nước = `0.7354` pHash nhưng `0.15` DINOv2).
   - **Ca `no_match_above_threshold` / `clear_to_human_review`:** Moderator vẫn cần xem nhanh video vì hệ thống hiện chưa phát hiện được đoạn chèn ngắn 2–4.5s (`short_insert_not_supported`, minh họa bởi `DEMO_07_SHORT_INSERT_MISSED`).
   - **Ca `analysis_unavailable` (`dead_letter`):** Worker lỗi kỹ thuật -> moderator xem video trực tiếp trước khi duyệt/gỡ.
