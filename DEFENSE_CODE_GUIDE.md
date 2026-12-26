# Hướng Dẫn Bảo Vệ Mã Nguồn ViFarm (`DEFENSE_CODE_GUIDE.md`)

> Tài liệu truy vết mã nguồn thực tế phục vụ bảo vệ đồ án/khóa luận **ViFarm** (`VF-DEFENSE-001`). Mọi đường dẫn file, tên lớp, tên hàm, số dòng và đoạn mã trích xuất đều được đối chiếu trực tiếp từ mã nguồn hiện hành tại thời điểm kiểm kê; không sử dụng mã giả.

---

## 1. Kiểm Kê Phiên Bản Git & Phạm Vi Mã Nguồn Báo Cáo

- **Nhánh Git hiện tại:** `feat/copyright-firebase-integration` (đồng bộ với `origin/feat/copyright-firebase-integration`).
- **Commit chuẩn dùng để báo cáo:**
  - Full SHA: `24df31145915f47045561b0c44c0980c41aeb9fb`
  - Short SHA: `24df311`
  - Tác giả commit: `MeDoon33` (`2026-12-05 11:52:01 +0700`)
  - Thông điệp: `docs(vf-ai-006-r5): add regression test, baseline/after perf CSVs, appeal flow, and final report`
- **4 commit gần nhất trước `24df311`:**
  1. `3b42db0` — `fix(video_feed): read instead of watch pool in feedMetadataCacheProvider to prevent feed reload on pool notifications`
  2. `540126d` — `feat(flutter-upload): simplify upload UX, stream uploads, and add copyright appeals/replacement (WP2, WP4, WP8)`
  3. `4f9fc85` — `perf(video_feed): bounded controller pool, WP7 playbackUrl/thumbnailUrl, WP9 cursor pagination & bounded RecSys timeout`
  4. `57b08ef` — `feat(admin-web): add copyright_restricted, copyright_appeals, and moderation_audit_logs UI`
- **Tệp chưa theo dõi (untracked) tại thời điểm kiểm kê:** `HANDOFF_VF_AI_006_R5.md`, `SLIDE_SUMMARY_2_SLIDES.md`, `docs/defense/`, `evidence_dino_hn_combine.jpg`, `evidence_phash_fp_cnc_fountain.jpg`, `stage_b_agri_sheet.jpg`, `stage_b_non_agri_sheet.jpg`.
- **Lưu ý minh bạch khi trả lời hội đồng:**
  - Tài liệu này không tuyên bố sinh viên tự tay viết toàn bộ từng dòng code; một số thành phần (như mô hình DINOv2 pretrained từ `facebookresearch/dinov2`, thư viện PyTorch/OpenCV/FastAPI/Flutter/Firebase SDK, và code benchmark/tích hợp) có sự kế thừa mã nguồn mở hoặc hỗ trợ công cụ. Khi trình bày, sinh viên cần nói rõ **kiến trúc, luồng dữ liệu, ngưỡng, quy tắc bảo mật và lý do kỹ thuật** đã được kiểm chứng trong repo.
  - **Phân biệt bằng chứng:** Các số liệu hiệu năng (`VIDEO_PERFORMANCE_BASELINE.csv`, `VIDEO_PERFORMANCE_AFTER.csv`) và kết quả E2E/unit test (`45/45` security rules, `114 passed / 6 skipped` Flutter test, `10/10` WP10 Live E2E) là **kết quả được ghi nhận trong báo cáo cũ** ([VF_AI_006_R5_REPORT.md](file:///d:/Vifarm_App/VF_AI_006_R5_REPORT.md)), **không phải** kết quả vừa chạy lại trong phiên kiểm kê chỉ-đọc này. Tương tự, [KNOWN_LIMITATIONS_FINAL.md](file:///d:/Vifarm_App/KNOWN_LIMITATIONS_FINAL.md) phản ánh giai đoạn `VF-AI-005` (Local Demo Mode) trước khi `VF-AI-006` hoàn thiện `firestore.rules` và `storage.rules`.

---

## 2. Tổng Quan Kiến Trúc 4 Lớp Của ViFarm

| Thành phần | Thư mục chính | Vai trò |
|---|---|---|
| Mobile App (Flutter) | `apps/mobile-flutter/lib/` | Quay/chọn video, upload streaming, xem Feed tối ưu pool, khiếu nại & thay thế video |
| Admin Web (React + TS) | `apps/admin-web/src/` | Kiểm duyệt `pending_review`, `copyright_restricted`, duyệt/từ chối `copyright_appeals`, bảo vệ gốc |
| Copyright Worker (Python) | `services/video-fingerprint/` | Poll job từ Firestore, tải video, chạy SHA-256 + pHash + DINOv2, đối chiếu gallery, Auto Hold |
| Firebase Security | `firebase/` | `firestore.rules`, `storage.rules`, `firestore.indexes.json`, `tests/test_security_rules.py` |

*(Ghi chú phạm vi: Module gợi ý video `services/recsys/` do nhóm khác tích hợp nên không nằm trong phạm vi bảo vệ của tài liệu này.)*

---

## Luồng 1: Upload Video

### 1.1 Sơ đồ tuần tự
```mermaid
sequenceDiagram
    actor Creator
    participant UI as VideoDescriptionScreen
    participant Notifier as UploadNotifier
    participant Service as FirebaseCopyrightService
    participant Repo as UploadRepository
    participant Cloud as Cloudinary_or_Storage
    participant FS as Firestore

    Creator->>UI: Chọn video, nhập mô tả, bấm Đăng
    UI->>Notifier: uploadAndSaveVideo(waitForAnalysis=false)
    Notifier->>Notifier: Kiểm tra _isUploading và _generateDeterministicVideoId()
    Notifier->>Notifier: Lưu PendingUploadRecovery vào SharedPreferences
    Notifier->>Service: submitVideoForCopyrightAnalysis(...)
    alt useFirebaseStorage == false (mặc định Spark)
        Service->>Repo: uploadVideoToCloudinary(file, onProgress)
        Repo->>Repo: _runBounded() khóa concurrency = 1
        Repo->>Cloud: POST MultipartRequestWithProgress (stream file.openRead)
        Cloud-->>Repo: HTTP 200 + secure_url
    else useFirebaseStorage == true
        Service->>Cloud: PlatformMedia.uploadToFirebaseStorage()
        Cloud-->>Service: downloadURL
    end
    Service->>Service: CloudinaryMediaUrlBuilder.buildPlaybackUrl / buildThumbnailUrl
    Service->>FS: videos/{videoId}.set(moderationStatus='pending_review', isPublic=false)
    Service->>FS: analysis_requests/{videoId}_v{assetVersion}.set(status='requested')
    Service-->>Notifier: CoordinatorUploadCompleteResult
    Notifier->>Notifier: Xóa PendingUploadRecovery & UploadDraft
    Notifier->>FS: Lắng nghe watchVideoStatus(videoId) ở nền
    Notifier-->>UI: Trả về true (chuyển UI sang uploadedProcessing)
```

### 1.2 File, Class, Tên Hàm và Dòng Code Thực Tế
- [app_constants.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/core/constants/app_constants.dart#L24-L64): `AppConstants.cloudinaryCloudName`, `cloudinaryUploadPreset`, `enableClientPreCompression = false`, `useFirebaseStorage = false`.
- [video_description_screen.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/layouts/video_description_screen.dart#L473): Gọi `uploadNotifier.uploadAndSaveVideo(...)`.
- [upload_provider.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/providers/upload_provider.dart#L20-L28): `enum SimpleUploadStage` (7 giá trị gồm `idle` + 6 trạng thái hiển thị).
- [upload_provider.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/providers/upload_provider.dart#L447-L733): `UploadNotifier`, `_generateDeterministicVideoId` (dòng 483–495), `uploadAndSaveVideo` (dòng 516–733).
- [upload_repository.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/repositories/upload_repository.dart#L11-L36): `MultipartRequestWithProgress` stream chunk và đếm byte.
- [upload_repository.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/repositories/upload_repository.dart#L40-L86): `CloudinaryMediaUrlBuilder` tạo `playbackUrl` và `thumbnailUrl`.
- [upload_repository.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/repositories/upload_repository.dart#L104-L209): `_runBounded` và `uploadVideoToCloudinaryWithBytes`.
- [firebase_copyright_service.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/services/firebase_copyright_service.dart#L29-L176): `FirebaseCopyrightService.submitVideoForCopyrightAnalysis`.

### 1.3 Đoạn Mã Quan Trọng & Giải Thích Từng Dòng
Trích từ [upload_repository.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/repositories/upload_repository.dart#L173-L188):
```dart
      // Stream trực tiếp từ XFile.openRead() thay vì đọc toàn bộ vào bộ nhớ RAM.
      final safeName = file.name.isNotEmpty ? file.name : 'video.mp4';
      final multipartFile = http.MultipartFile(
        'file',
        file.openRead(),
        fileLength,
        filename: safeName,
      );
      request.files.add(multipartFile);

      final ownsClient = _injectedClient == null;
      final client = _injectedClient ?? http.Client();
      try {
        final streamedResponse = await client.send(request);
        final response = await http.Response.fromStream(streamedResponse);
```
- **Dòng 174:** Lấy tên file an toàn; nếu rỗng thì gán mặc định `'video.mp4'`.
- **Dòng 175–180:** Tạo `http.MultipartFile` nhận `Stream<List<int>>` từ `file.openRead()` kèm tổng kích thước `fileLength`. Nhờ truyền stream thay vì `readAsBytes()`, RAM không phải chứa toàn bộ file video (có thể tới 100 MB).
- **Dòng 181:** Gắn file vào `MultipartRequestWithProgress` (lớp con ghi đè `finalize()` ở dòng 21–35 để gắn `StreamTransformer` đếm `bytesUploaded` theo từng chunk thực tế gửi đi).
- **Dòng 183–184:** Dùng `_injectedClient` nếu có (phục vụ unit test mock HTTP), ngược lại tự tạo `http.Client()` và đóng trong `finally`.
- **Dòng 186–187:** Gửi request dạng streaming và gom phản hồi JSON từ Cloudinary để trích `secure_url`.

Trích từ [firebase_copyright_service.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/services/firebase_copyright_service.dart#L126-L157):
```dart
      'mediaState': 'pending_analysis',
      'analysisStatus': 'queued',
      'moderationStatus': 'pending_review',
      'appealStatus': 'none',
      'isPublic': false,
...
    await videoRef.set(videoPayload);

    // Idempotent analysis request: call create directly (Firestore Rules disallow
    // `get` on non-existent docs because `resource == null`, and disallow updates).
    try {
      await reqRef.set({
        'requestId': '${videoId}_v$assetVersion',
        'videoId': videoId,
        'authorId': authorId,
        'assetVersion': assetVersion,
        'status': 'requested',
        'createdAtMs': nowMs,
      });
    } on FirebaseException catch (e) {
```
- **Dòng 126–130:** Khóa chặt trạng thái ban đầu: `moderationStatus: 'pending_review'`, `isPublic: false`, `analysisStatus: 'queued'`. Client không bao giờ được tự đặt `approved` hay `isPublic: true` (Firestore Rules sẽ chặn).
- **Dòng 144:** Ghi document `videos/{videoId}` trước.
- **Dòng 148–156:** Ghi `analysis_requests/{videoId}_v{assetVersion}` với `status: 'requested'`. Bắt `already-exists` hoặc `permission-denied` (dòng 158) để đảm bảo tính lũy đẳng (idempotent) khi người dùng bấm thử lại cùng `videoId`.

### 1.4 Đầu vào, Đầu ra và Trường hợp lỗi
- **Đầu vào:** `XFile file`, `authorId`, `username`, `description`, `hashtags`, `isCopyrightProtected`, `topic`, các metadata nông nghiệp (`crop`, `growthStage`, `region`, `relatedJournalId`, `taggedProductIds`).
- **Đầu ra:** File video lưu trên Cloudinary/Storage (`sourceVideoUri`), document `videos/{videoId}` (`pending_review`, `isPublic: false`), document `analysis_requests/{videoId}_v1` (`status: 'requested'`), và `UploadState` chuyển sang `queued` / `uploadedProcessing`.
- **Trường hợp lỗi:**
  - File rỗng (`fileLength <= 0`): `UploadStatus.error`, `safeErrorCode: 'EMPTY_MEDIA'`.
  - Lỗi mạng/Cloudinary HTTP khác 200/201: ném `Exception`, `UploadNotifier` giữ `_inFlightVideoId` và `PendingUploadRecovery` trong `SharedPreferences` để thử lại không tạo video trùng.
  - Chống double-submit: cờ `_isUploading` (dòng 538–541) trả về `false` ngay nếu đang upload.

### 1.5 Lý do lựa chọn phương pháp
- **Streaming `file.openRead()` + `_activeUploadSlot` (concurrency = 1):** Tránh Out-Of-Memory trên máy Android cấu hình thấp và tránh chiếm hết băng thông của Feed video đang phát.
- **Tắt `enableClientPreCompression` (`false` mặc định):** Nén trên client làm thay đổi byte gốc -> phá vỡ khớp `SHA-256` với `protected_sources` và gây nóng máy/tốn pin. Tối ưu phát lại được giao cho Cloudinary CDN (`playbackUrl`) mà vẫn giữ nguyên `sourceVideoUri`.
- **Upload qua Cloudinary trên Firebase Spark:** Dự án Firebase ở gói Spark (`billingEnabled: false`), nên dùng Cloudinary unsigned preset (`toptopclone`) cho media và dùng Firestore làm nguồn chân lý kiểm duyệt.

### 1.6 Đã triển khai vs Chưa hoàn thiện
- **Đã triển khai:** Streaming upload đếm byte thực, khóa concurrency = 1, lưu bản nháp `SharedPreferences`, recovery khi gián đoạn, idempotent `videoId` & `analysis_requests`, 6 trạng thái UX tối giản.
- **Chưa hoàn thiện / Giới hạn:** Chưa hỗ trợ upload tiếp nối (resumable chunked upload) ở cấp giao thức nếu rớt mạng ở 90% — khi lỗi phải upload lại từ đầu với cùng `videoId`. Luồng Local Demo (`_uploadViaCoordinator`) vẫn tồn tại song song cho môi trường offline demo.

---

## Luồng 2: Phân Tích SHA-256, pHash, DINOv2

### 2.1 Sơ đồ tuần tự
```mermaid
sequenceDiagram
    participant Worker as FirebaseCopyrightWorker
    participant Adapter as FirebaseCopyrightAdapter
    participant Pipe as pipeline.py
    participant Loader as LockedDinov2Loader

    Worker->>Adapter: claim_next_job(worker_id, lease_seconds=120)
    Adapter-->>Worker: job (jobId, claimToken, leaseEpoch, videoUri)
    Worker->>Worker: Khởi chạy thread _hb_loop() (mỗi 30s)
    Worker->>Adapter: download_video_asset(job)
    Adapter-->>Worker: downloaded_path (file tạm)
    Worker->>Pipe: extract_features(downloaded_path, model_loader, expected_sha256)
    Pipe->>Pipe: sha256_file(p) -> actual_sha256
    alt expected_sha256 != actual_sha256
        Pipe-->>Worker: raise PipelineError("SHA256_MISMATCH")
    end
    Pipe->>Pipe: probe_video(p) -> kiểm tra size <= 100MB, duration <= 60s, res <= 1920
    Pipe->>Loader: get_model() -> verify_artifacts() kiểm tra SHA-256 weights
    Loader-->>Pipe: DINOv2 ViT-S/14 (eval, CPU)
    loop Mỗi giây (1 FPS)
        Pipe->>Pipe: Đọc frame tại round(t * source_fps)
        Pipe->>Pipe: _compute_phash_hex(frame) và _compute_phash_hex(flip(frame, 1))
        Pipe->>Pipe: Resize 224x224 INTER_AREA, ImageNet norm, gom batch 16
        opt Đủ 16 frames hoặc cuối video
            Pipe->>Loader: net(tensor) -> L2 normalize -> vector 384 chiều
        end
    end
    Pipe-->>Worker: Dict (sha256, media, times, phash, dinov2 embeddings Nx384)
```

### 2.2 File, Class, Tên Hàm và Dòng Code Thực Tế
- [config.py](file:///d:/Vifarm_App/services/video-fingerprint/config.py#L18-L37): Các hằng số khóa: `PIPELINE_VERSION = "vf-hybrid-union-1fps-v1"`, `SAMPLE_FPS = 1.0`, `PHASH_VERSION = "phash-dct63-v2"`, `DINOV2_REVISION`, `DINOV2_WEIGHTS_SHA256`, `THRESHOLDS`.
- [pipeline.py](file:///d:/Vifarm_App/services/video-fingerprint/pipeline.py#L40-L56): `PipelineError` (lỗi có cấu trúc `code`, `retryable`, `phase`, `safe_message`).
- [pipeline.py](file:///d:/Vifarm_App/services/video-fingerprint/pipeline.py#L59-L64): `sha256_file(path)`.
- [pipeline.py](file:///d:/Vifarm_App/services/video-fingerprint/pipeline.py#L77-L148): `LockedDinov2Loader` (`verify_artifacts`, `get_model`).
- [pipeline.py](file:///d:/Vifarm_App/services/video-fingerprint/pipeline.py#L151-L214): `probe_video(...)`.
- [pipeline.py](file:///d:/Vifarm_App/services/video-fingerprint/pipeline.py#L217-L221): `_compute_phash_hex(frame_bgr)`.
- [pipeline.py](file:///d:/Vifarm_App/services/video-fingerprint/pipeline.py#L224-L346): `extract_features(...)`.
- [firebase_worker.py](file:///d:/Vifarm_App/services/video-fingerprint/firebase_worker.py#L74-L209): `FirebaseCopyrightWorker.process_one(...)`.

### 2.3 Đoạn Mã Quan Trọng & Giải Thích Từng Dòng
Trích từ [pipeline.py](file:///d:/Vifarm_App/services/video-fingerprint/pipeline.py#L217-L221):
```python
def _compute_phash_hex(frame_bgr: np.ndarray) -> str:
    gray = cv2.cvtColor(frame_bgr, cv2.COLOR_BGR2GRAY)
    small = cv2.resize(gray, (32, 32), interpolation=cv2.INTER_AREA).astype(np.float32)
    coeff = cv2.dct(small)[:8, :8].reshape(-1)[1:]  # discard DC; 63 meaningful bits
    return np.packbits(coeff > np.median(coeff)).tobytes().hex()
```
- **Dòng 218:** Chuyển khung hình BGR sang ảnh xám (grayscale).
- **Dòng 219:** Thu nhỏ về `32x32` bằng nội suy `INTER_AREA` (giảm nhiễu răng cưa) và ép kiểu `float32`.
- **Dòng 220:** Tính biến đổi cosin rời rạc 2D (`cv2.dct`), lấy khối tần số thấp `8x8` ở góc trên-trái, trải phẳng và **bỏ phần tử đầu tiên (hệ số DC)** — giữ lại đúng **63 bit có ý nghĩa** (vì DC chỉ phản ánh độ sáng trung bình toàn ảnh).
- **Dòng 221:** So sánh từng hệ số AC với trung vị (`np.median(coeff)`) để tạo mảng nhị phân 63 bit, đóng gói thành bytes (`np.packbits`) và xuất chuỗi hex.

Trích từ [pipeline.py](file:///d:/Vifarm_App/services/video-fingerprint/pipeline.py#L276-L306):
```python
    def flush_batch() -> None:
        if not batch:
            return
        tensor = torch.from_numpy(np.stack(batch))
        with torch.inference_mode():
            out = torch.nn.functional.normalize(net(tensor), dim=1)
        vectors.append(out.numpy().astype(np.float32))
        batch.clear()

    try:
        for t in np.arange(0, probe.duration_seconds, 1.0 / sample_fps):
            frame_index = min(int(round(t * probe.source_fps)), probe.frame_count - 1)
            cap.set(cv2.CAP_PROP_POS_FRAMES, frame_index)
            ok, frame = cap.read()
...
            times.append(float(frame_index / probe.source_fps))
            hashes.append(_compute_phash_hex(frame))
            mirrored_hashes.append(_compute_phash_hex(cv2.flip(frame, 1)))

            rgb = cv2.cvtColor(cv2.resize(frame, (224, 224), interpolation=cv2.INTER_AREA), cv2.COLOR_BGR2RGB)
            tensor = ((rgb.astype(np.float32) / 255.0 - mean) / std).transpose(2, 0, 1)
            batch.append(tensor)
            if len(batch) == 16:
                flush_batch()
        flush_batch()
```
- **Dòng 276–283:** Hàm gom tối đa 16 khung hình thành một batch tensor, chạy DINOv2 trong `torch.inference_mode()` (tắt autograd để tiết kiệm RAM/CPU) và chuẩn hóa L2 (`normalize(..., dim=1)`) để phép nhân ma trận sau này chính là cosine similarity.
- **Dòng 286–289:** Lấy mẫu đều `1.0 FPS` (`1.0 / sample_fps`), nhảy tới đúng `frame_index` và đọc frame; nếu giải mã lỗi thì fail-closed (`NO_DECODABLE_FRAMES`).
- **Dòng 298–299:** Tính pHash cho cả frame gốc và **frame lật ngang** (`cv2.flip(frame, 1)`) để phát hiện video bị mirror/flip.
- **Dòng 301–303:** Resize về `224x224`, chuyển BGR->RGB, chuẩn hóa ImageNet (`mean`, `std`), chuyển kênh `(H,W,C) -> (C,H,W)`.

### 2.4 Đầu vào, Đầu ra và Trường hợp lỗi
- **Đầu vào:** File video cục bộ (`downloaded_path`), `LockedDinov2Loader`, `expected_sha256` (tùy chọn).
- **Đầu ra:** Dictionary chứa `sha256`, `media` (kích thước, thời lượng, độ phân giải, `sampledFrameCount`), `times`, `phash` (`hashes` + `mirrored_hashes`), `dinov2` (`embeddings` shape `(N, 384)` float32), `timings_ms`.
- **Trường hợp lỗi (`PipelineError` fail-closed):**
  - `SHA256_MISMATCH`: Byte tải về khác `expected_sha256` (`retryable=False`).
  - `MEDIA_LIMIT_EXCEEDED`: Vượt quá `100 MiB`, `60s` hoặc `1920x1920` (không cắt âm thầm).
  - `NO_DECODABLE_FRAMES` / `INVALID_MEDIA`: File rỗng, hỏng container, FPS <= 0, hoặc không giải mã được frame.
  - `MODEL_VERSION_MISMATCH`: Trọng số DINOv2 bị sai SHA-256 so với `DINOV2_WEIGHTS_SHA256` (`retryable=False`).

### 2.5 Lý do lựa chọn phương pháp
- **Kết hợp 3 tầng (SHA-256 + pHash + DINOv2):**
  - `SHA-256`: Bắt trùng lặp byte tuyệt đối trong vài mili-giây.
  - `pHash-DCT63`: Nhẹ, nhanh, bắt được re-encode/resize/flip ngang (nhờ tính thêm `mirrored_hashes`).
  - `DINOv2 ViT-S/14` (384 chiều): Đặc trưng ngữ nghĩa thị giác mạnh, chịu được crop/thay đổi màu/chèn chữ nhẹ mà pHash bỏ sót — và **không dùng pHash làm cổng chặn cứng** trước DINOv2 (dòng 439 `pipeline.py`: `NO pHash hard gate!`).
- **Khóa phiên bản & SHA-256 trọng số:** Đảm bảo chạy offline hoàn toàn và kết quả tái lập 100%, không bị trôi phiên bản từ `torch.hub`.

### 2.6 Đã triển khai vs Chưa hoàn thiện
- **Đã triển khai:** Toàn bộ pipeline 3 tầng, kiểm tra toàn vẹn model, giới hạn tài nguyên fail-closed, batch inference CPU.
- **Chưa hoàn thiện / Giới hạn (ghi trong `REQUIRED_LIMITATIONS` ở `config.py:45-51`):**
  - `no_audio`: Chưa phân tích dấu vân tay âm thanh.
  - `short_insert_not_supported` & `whole_query_affine_80pct`: Chỉ lấy mẫu 1 FPS và yêu cầu khớp >= 80% thời lượng query, nên đoạn chèn ngắn <= 3s trong nền dài có thể bị bỏ sót.
  - `min_3_sampled_frames`: Video quá ngắn (< 3 frame mẫu, ~< 3s) không đủ điều kiện căn chỉnh thời gian.

---

## Luồng 3: Đối Chiếu Với Kho Video Được Bảo Vệ

### 3.1 Sơ đồ tuần tự
```mermaid
sequenceDiagram
    participant Worker as FirebaseCopyrightWorker
    participant Adapter as FirebaseCopyrightAdapter
    participant FS as Firestore
    participant Blobs as PrivateBlobStore
    participant Pipe as pipeline.py

    Worker->>Adapter: get_all_reference_items(model_loader)
    Adapter->>Adapter: load_frozen_gallery() (100 nguồn Dataset v1.0)
    Adapter->>FS: Query protected_sources where status == 'active'
    FS-->>Adapter: Danh sách nguồn bảo vệ động
    loop Mỗi nguồn bảo vệ động
        Adapter->>FS: Kiểm tra videos/{vid} (còn tồn tại, approved, assetVersion khớp)
        alt Video bị xóa hoặc thay thế assetVersion
            Adapter->>FS: Cập nhật status = 'revoked' hoặc 'stale_asset_replaced'
        else Hợp lệ & cache local thiếu/cũ
            Adapter->>Adapter: download_video_asset() + extract_features()
            Adapter->>Blobs: save_features() (.npz pHash + .npy DINOv2)
            Adapter->>FS: protected_sources/{vid}.set(featureSyncStatus='synced')
        end
    end
    Adapter-->>Worker: gallery_items = frozen + dynamic
    Worker->>Pipe: match_against_gallery(query_video_id, query_feat, gallery_items)
    loop Mỗi nguồn ref (bỏ qua nếu ref_vid == query_video_id)
        Pipe->>Pipe: match_pair() -> Exact, pHash (normal+mirrored), DINOv2 + align_temporal()
    end
    Pipe->>Pipe: Lấy Top-5 mỗi nhánh, hợp nhất (max 15 ứng viên), sắp xếp Exact > DINOv2 > pHash
    Pipe-->>Worker: candidates, scanned_source_count, query_ms
```

### 3.2 File, Class, Tên Hàm và Dòng Code Thực Tế
- [config.py](file:///d:/Vifarm_App/services/video-fingerprint/config.py#L33-L43): `THRESHOLDS` (`exact=1.0`, `phash=0.6825396825396827`, `dinov2=0.7462902665138245`), `ALIGN_SPEEDS`, `MIN_MATCHED_FRAMES=3`, `MIN_QUERY_COVERAGE=0.80`, `TOP_K_PER_METHOD=5`.
- [firebase_adapter.py](file:///d:/Vifarm_App/services/video-fingerprint/firebase_adapter.py#L332-L517): `sync_dynamic_protected_sources` và `get_all_reference_items`.
- [pipeline.py](file:///d:/Vifarm_App/services/video-fingerprint/pipeline.py#L349-L352): `_phash_distance_matrix`.
- [pipeline.py](file:///d:/Vifarm_App/services/video-fingerprint/pipeline.py#L355-L407): `align_temporal`.
- [pipeline.py](file:///d:/Vifarm_App/services/video-fingerprint/pipeline.py#L410-L470): `match_pair`.
- [pipeline.py](file:///d:/Vifarm_App/services/video-fingerprint/pipeline.py#L473-L605): `match_against_gallery`.

### 3.3 Đoạn Mã Quan Trọng & Giải Thích Từng Dòng
Trích từ [pipeline.py](file:///d:/Vifarm_App/services/video-fingerprint/pipeline.py#L380-L397):
```python
    for speed in ALIGN_SPEEDS:
        offsets = np.arange(-int(q_times[-1] * speed * r_fps), r_len)
        index = np.rint(offsets[:, None] + q_times[None, :] * speed * r_fps).astype(int)
        valid = (index >= 0) & (index < r_len)
        counts = valid.sum(axis=1)
        scores = similarity[q_idx_range, np.clip(index, 0, r_len - 1)]
        scores = np.where(valid, scores, 0.0)
        means = scores.sum(axis=1) / q_len
        means[(counts < MIN_MATCHED_FRAMES) | (counts < MIN_QUERY_COVERAGE * q_len)] = -1.0
        k = int(np.argmax(means))
        if means[k] > best["score"]:
```
- **Dòng 380:** Duyệt 7 mức tốc độ phát (`0.5x, 0.67x, 0.8x, 1.0x, 1.25x, 1.5x, 2.0x`) để bắt video bị tua nhanh/chậm.
- **Dòng 381–382:** Vector hóa toàn bộ các độ lệch thời gian `offset` theo mô hình affine `t_source = offset + speed * t_query`, quy đổi ra chỉ số frame nguồn `index`.
- **Dòng 383–384:** Đánh dấu các frame rơi vào bên trong chiều dài video nguồn (`valid`) và đếm số frame hợp lệ (`counts`).
- **Dòng 385–387:** Tra ma trận tương đồng `similarity` (được tính trước bằng Hamming hoặc dot product DINOv2), gán `0.0` cho vị trí ngoài biên rồi tính điểm trung bình trên toàn bộ độ dài query (`q_len`).
- **Dòng 388:** Loại bỏ mọi căn chỉnh có ít hơn `3` frame khớp hoặc độ phủ `< 80%` tổng số frame query.
- **Dòng 389–390:** Chọn `offset` tốt nhất cho tốc độ hiện tại và cập nhật kỷ lục `best`.

### 3.4 Đầu vào, Đầu ra và Trường hợp lỗi
- **Đầu vào:** `query_video_id`, `query_feat` (SHA-256, times, pHash, DINOv2), `gallery_items` (từ `frozen` + `dynamic_protected`).
- **Đầu ra:** Danh sách `candidates` (tối đa 15 ứng viên hợp nhất từ Top-5 mỗi nhánh, gắn `reviewSignal: "candidate_only"`, `segments`, `scores`), `scanned_source_count`, `excluded_query_video_id`, `query_ms`.
- **Trường hợp lỗi:**
  - Nếu `ref_vid == query_video_id`: Tự động loại trừ (`excluded_self = True`) để không tự khớp với chính mình khi re-analyze.
  - Nếu video trong `protected_sources` đã bị xóa hoặc bị thay thế `assetVersion`, `sync_dynamic_protected_sources` tự động chuyển trạng thái sang `revoked` hoặc `stale_asset_replaced` và xóa khỏi cache local.

### 3.5 Lý do lựa chọn phương pháp
- **Hybrid Union (hợp nhất độc lập 3 nhánh) thay vì Weighted Sum hay Cascade:** Nếu pHash thất bại do crop/color-jitter, nhánh DINOv2 vẫn cứu được; giữ Top-5 mỗi nhánh đảm bảo không bỏ sót nguồn gốc.
- **Cache vector cục bộ (`PrivateBlobStore` `.npy`/`.npz` + manifest):** Firestore có giới hạn kích thước document 1 MB và tính phí đọc; lưu vector 384 chiều ở local disk kèm kiểm tra SHA-256 giúp truy vấn nhanh và tiết kiệm chi phí Spark.

### 3.6 Đã triển khai vs Chưa hoàn thiện
- **Đã triển khai:** Đồng bộ tự động `protected_sources`, loại bỏ nguồn stale/deleted, đối chiếu 3 nhánh + căn chỉnh tốc độ 7 mức + đảo ngược ngang pHash.
- **Chưa hoàn thiện / Giới hạn:** Hiện quét tuyến tính (`for ref in gallery_items`) trên CPU; với quy mô vài trăm video thì rất nhanh (mili-giây), nhưng nếu kho tăng lên hàng trăm nghìn video sẽ cần chỉ mục ANN (như FAISS/HNSW).

---

## Luồng 4: Auto Hold

### 4.1 Sơ đồ tuần tự
```mermaid
sequenceDiagram
    participant Worker as FirebaseCopyrightWorker
    participant Adapter as FirebaseCopyrightAdapter
    participant Eval as evaluate_auto_hold
    participant FS as Firestore
    participant Admin as AdminWeb

    Worker->>Adapter: commit_success(job, extracted, match_out, gallery_items)
    Adapter->>Adapter: Làm giàu candidates với sourceAuthorId, sourceTitle, sourceVideoUri
    Adapter->>FS: Transaction _commit_tx()
    Adapter->>Adapter: Kiểm tra lease (claimToken, leaseEpoch), assetVersion, analysisGeneration
    alt prev_mod not in ('approved', 'rejected')
        Adapter->>Eval: evaluate_auto_hold(...)
        alt Trùng SHA-256 + dynamic_protected + rights_verified + allow_auto_hold + khác tác giả + không miễn trừ
            Eval-->>Adapter: Trả về candidate kích hoạt Auto Hold
            Adapter->>FS: videos/{videoId} -> moderationStatus='copyright_restricted', isPublic=false, decisionSource='backend_auto_hold'
            Adapter->>FS: copyright_moderation_queue/{videoId} -> status='copyright_restricted'
            Adapter->>FS: moderation_audit_logs/{log_id} -> action='AUTO_HOLD_COPYRIGHT_RESTRICTED'
            Adapter->>FS: Xóa video_summaries/{videoId} & profiles/{uid}/public_videos/{videoId}
        else Không đủ điều kiện Auto Hold (ví dụ chỉ khớp pHash/DINOv2 hoặc cùng tác giả)
            Eval-->>Adapter: None
            Adapter->>FS: videos/{videoId} -> moderationStatus='pending_review', isPublic=false
            Adapter->>FS: copyright_moderation_queue/{videoId} -> status='pending', reviewSignal='candidate_only'
        end
    end
    FS-->>Admin: Realtime listener cập nhật tab Tạm khóa bản quyền
```

### 4.2 File, Class, Tên Hàm và Dòng Code Thực Tế
- [firebase_adapter.py](file:///d:/Vifarm_App/services/video-fingerprint/firebase_adapter.py#L101-L149): `evaluate_auto_hold(...)`.
- [firebase_adapter.py](file:///d:/Vifarm_App/services/video-fingerprint/firebase_adapter.py#L958-L1388): `FirebaseCopyrightAdapter.commit_success(...)` và `_commit_tx(...)` (trong đó đoạn Auto Hold ở dòng 1149–1314, xóa summary công khai ở dòng 1369–1377).

### 4.3 Đoạn Mã Quan Trọng & Giải Thích Từng Dòng
Trích từ [firebase_adapter.py](file:///d:/Vifarm_App/services/video-fingerprint/firebase_adapter.py#L115-L149):
```python
    if bool(video_doc.get("copyrightExemptionGranted")):
        exempt_sha = str(video_doc.get("copyrightExemptionSha256") or "").strip()
        if not exempt_sha or exempt_sha == upload_sha256:
            return None

    for cand in enriched_candidates:
        if cand.get("exactByteMatch") is not True:
            continue
        if cand.get("sourceKind") != "dynamic_protected":
            continue
        src_id = str(cand.get("sourceVideoId") or "")
        ref = ref_lookup.get(src_id, {})
        if ref.get("rights_verified", True) is not True:
            continue
        if ref.get("allow_auto_hold", True) is not True:
            continue

        src_author_id = str(ref.get("author_id") or cand.get("sourceAuthorId") or "").strip()
        if (
            upload_author_id
            and src_author_id
            and upload_author_id == src_author_id
            and not bool(ref.get("block_same_owner_reupload", False))
        ):
            continue

        if upload_author_id and upload_author_id in (ref.get("exempt_author_ids") or ()):
            continue
        if video_id in (ref.get("exempt_video_ids") or ()):
            continue
        if upload_sha256 and upload_sha256 in (ref.get("exempt_sha256s") or ()):
            continue

        return cand
    return None
```
- **Dòng 115–118:** Nếu video đã được Admin cấp miễn trừ (`copyrightExemptionGranted`) cho đúng SHA-256 hiện tại thì bỏ qua Auto Hold ngay.
- **Dòng 121–122:** **Điều kiện tiên quyết:** Bắt buộc `exactByteMatch == True` (khớp từng byte SHA-256). Tuyệt đối không Auto Hold chỉ vì điểm pHash hay DINOv2 cao.
- **Dòng 123–124:** Chỉ áp dụng với `dynamic_protected` (nguồn được bảo vệ trên hệ thống ViFarm), không tự động khóa theo kho benchmark tĩnh `gallery_v1`.
- **Dòng 127–130:** Nguồn gốc phải đang bật `rights_verified` và `allow_auto_hold`.
- **Dòng 133–139:** Nếu người upload chính là tác giả gốc (`upload_author_id == src_author_id`) và nguồn không bật `block_same_owner_reupload`, không tự khóa (chỉ đưa vào hàng đợi kiểm duyệt).
- **Dòng 141–146:** Kiểm tra 3 danh sách miễn trừ trên nguồn gốc: theo `author_id`, `video_id`, hoặc `sha256`.

### 4.4 Đầu vào, Đầu ra và Trường hợp lỗi
- **Đầu vào:** Kết quả đối chiếu `enriched_candidates`, `upload_sha256`, `upload_author_id`, document `videos/{videoId}`, `ref_lookup`.
- **Đầu ra:** Nếu kích hoạt Auto Hold: `moderationStatus = 'copyright_restricted'`, `isPublic = false`, `decisionSource = 'backend_auto_hold'`, ghi nhận `autoMatchedSource*`, tạo audit log `AUTO_HOLD_COPYRIGHT_RESTRICTED` bất biến, xóa khỏi `video_summaries` và `public_videos`.
- **Trường hợp lỗi:**
  - Nếu mất lease (`LEASE_LOST`) hoặc video đã bị người dùng thay thế (`ASSET_VERSION_STALE`), transaction `_commit_tx` (dòng 1078–1132) đánh dấu job `superseded` và **không** ghi đè trạng thái mới.

### 4.5 Lý do lựa chọn phương pháp
- **Chỉ Auto Hold khi khớp SHA-256 tuyệt đối:** Khớp SHA-256 có xác suất trùng ngẫu nhiên gần như bằng 0, tránh oan sai do cảnh quay nông nghiệp giống nhau (Hard Negative ở DINOv2/pHash).
- **Tạm giữ (`copyright_restricted`) chứ không xóa:** Bảo vệ dữ liệu gốc và quyền khiếu nại/thay thế của Creator; lý do hiển thị luôn ghi rõ *"trùng khớp SHA-256 không phải bằng chứng sở hữu pháp lý"*.

### 4.6 Đã triển khai vs Chưa hoàn thiện
- **Đã triển khai:** Đầy đủ logic `evaluate_auto_hold`, transaction nguyên tử, ghi audit log, xóa cache công khai, miễn trừ sau khi duyệt khiếu nại.
- **Chưa hoàn thiện / Giới hạn:** Với video re-encode/cắt ghép (chỉ khớp pHash/DINOv2), hệ thống chỉ gắn cờ `candidate_only` chờ Admin Web duyệt thủ công, chưa có cơ chế tự động giữ trung gian.

---

## Luồng 5: Khiếu Nại và Thay Thế Video

### 5.1 Sơ đồ tuần tự
```mermaid
sequenceDiagram
    actor Creator
    participant Sheet as VideoCopyrightDetailSheet
    participant FBC as FirebaseCopyrightService
    participant FS as Firestore
    participant AdminMod as firebaseModeration.ts
    participant Worker as FirebaseCopyrightWorker

    alt Nhánh A: Gửi khiếu nại (Appeal)
        Creator->>Sheet: Nhập lý do + bằng chứng, bấm Gửi khiếu nại
        Sheet->>FBC: submitCopyrightAppeal(...)
        FBC->>FS: Batch write: copyright_appeals/{appealId} (status='pending') + videos.appealStatus='pending' + audit_log APPEAL_SUBMITTED
        AdminMod->>FS: approveCopyrightAppeal() (sau khi tick 3 tiêu chí)
        AdminMod->>FS: Batch: videos -> approved, isPublic=true, copyrightExemptionGranted=true/false + appeal='approved' + video_summaries + audit_log
    else Nhánh B: Thay thế video mới (Replace)
        Creator->>Sheet: Chọn file MP4 mới (<= 100MB)
        Sheet->>FBC: replaceRestrictedVideo(...)
        FBC->>FBC: Upload file mới lên Cloudinary/Storage -> newVideoUri
        FBC->>FS: runTransaction: tăng assetVersion + 1, reset moderationStatus='pending_review', isPublic=false, xóa autoDecisionReason
        FBC->>FS: Tạo analysis_requests/{videoId}_v{nextVersion} + audit_log VIDEO_REPLACED
        Worker->>FS: Nhận job mới v{nextVersion}, phân tích lại từ đầu
    end
```

### 5.2 File, Class, Tên Hàm và Dòng Code Thực Tế
- [copyright_appeal_model.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/models/copyright_appeal_model.dart): Model `CopyrightAppealModel`.
- [video_copyright_detail_sheet.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/layouts/video_copyright_detail_sheet.dart#L122-L277): `_submitAppeal` và `_replaceVideo`.
- [firebase_copyright_service.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/services/firebase_copyright_service.dart#L223-L304): `submitCopyrightAppeal`.
- [firebase_copyright_service.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/services/firebase_copyright_service.dart#L309-L445): `replaceRestrictedVideo`.
- [firebaseModeration.ts](file:///d:/Vifarm_App/apps/admin-web/src/lib/firebaseModeration.ts#L845-L1080): `approveCopyrightAppeal` và `rejectCopyrightAppeal`.

### 5.3 Đoạn Mã Quan Trọng & Giải Thích Từng Dòng
Trích từ [firebase_copyright_service.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/services/firebase_copyright_service.dart#L360-L414):
```dart
    final newVersion = await _firestore.runTransaction<int>((tx) async {
      final snap = await tx.get(videoRef);
      if (!snap.exists || snap.data() == null) {
        throw StateError('Video không tồn tại để thay thế.');
      }
      final data = snap.data()!;
      if ((data['authorId'] ?? '').toString() != authorId) {
        throw StateError('Bạn không có quyền thay thế video này.');
      }

      final currentVersion = (data['assetVersion'] as num?)?.toInt() ?? 1;
      final nextVersion = currentVersion + 1;
      final prevModStatus =
          (data['moderationStatus'] ?? 'pending_review').toString();

      tx.update(videoRef, {
        'assetVersion': nextVersion,
        'replacedFromVersion': currentVersion,
        'videoUri': newVideoUri,
        'sourceVideoUri': newVideoUri,
...
        'mediaState': 'pending_analysis',
        'analysisStatus': 'queued',
        'moderationStatus': 'pending_review',
        'isPublic': false,
        'activeJobId': null,
...
      });

      final reqId = '${videoId}_v$nextVersion';
      tx.set(
        _firestore
            .collection(AppConstants.analysisRequestsCollection)
            .doc(reqId),
        {
          'requestId': reqId,
          'videoId': videoId,
          'authorId': authorId,
          'assetVersion': nextVersion,
          'status': 'requested',
          'createdAtMs': nowMs,
        },
      );
```
- **Dòng 360–368:** Dùng `runTransaction` đọc trạng thái mới nhất của `videos/{videoId}` và xác minh quyền sở hữu `authorId`.
- **Dòng 370–371:** Tăng `assetVersion` lên `currentVersion + 1`. Con số này là chìa khóa để Worker phát hiện job cũ bị lỗi thời (`ASSET_VERSION_STALE`).
- **Dòng 375–399:** Ghi đè URI mới, đưa `moderationStatus` về `'pending_review'`, `isPublic: false`, và xóa sạch các trường Auto Hold cũ (`activeJobId: null`, `autoDecisionReason: null`, `decisionSource: null`).
- **Dòng 401–414:** Tạo `analysis_requests/{videoId}_v{nextVersion}` trong cùng transaction để Worker chắc chắn nhận được yêu cầu phân tích phiên bản mới.

### 5.4 Đầu vào, Đầu ra và Trường hợp lỗi
- **Đầu vào:**
  - Khiếu nại: `videoId`, `reason` (bắt buộc > 0, <= 2000 ký tự), `evidenceNote` hoặc `evidenceUrl` (ít nhất một trường không rỗng).
  - Thay thế: file MP4 mới (> 0 byte và <= 100 MB).
- **Đầu ra:**
  - Khiếu nại: `copyright_appeals/{appealId}` (`pending`), `videos.appealStatus = 'pending'`, log `APPEAL_SUBMITTED`. Khi Admin duyệt: `videos.moderationStatus = 'approved'`, `isPublic = true`, có thể bật `copyrightExemptionGranted = true`.
  - Thay thế: `assetVersion` tăng 1, tạo `analysis_requests/{videoId}_v{nextVersion}`, log `VIDEO_REPLACED`.
- **Trường hợp lỗi:**
  - Nộp khiếu nại khi đang ở `isLocalDemo == true`: UI chặn và báo chỉ hỗ trợ phiên Firebase chính thức.
  - Gửi khiếu nại khi video không thuộc trạng thái `copyright_restricted`/`rejected`: Firestore Rules từ chối (`permission-denied`).
  - Thay thế file > 100 MB hoặc rỗng: UI chặn trước khi upload (`fileLen > 100 * 1024 * 1024`).

### 5.5 Lý do lựa chọn phương pháp
- **Tăng nguyên tử `assetVersion` + `analysis_requests/{videoId}_v{nextVersion}`:** Tránh xung đột (race condition) nếu Worker đang xử lý dở phiên bản cũ `v1` trong lúc Creator thay thế sang `v2` — Worker khi commit `v1` sẽ bị chặn bởi kiểm tra `int(vd.get("assetVersion", 1)) != av`.
- **Ghi `moderation_audit_logs` bất biến:** Đảm bảo mọi hành động của Creator (`APPEAL_SUBMITTED`, `VIDEO_REPLACED`), Worker (`AUTO_HOLD_COPYRIGHT_RESTRICTED`), và Admin (`APPEAL_APPROVED`, `APPEAL_REJECTED`) đều truy vết được.

### 5.6 Đã triển khai vs Chưa hoàn thiện
- **Đã triển khai:** Toàn bộ UI Creator, Transaction thay thế `assetVersion`, Batch gửi/duyệt/từ chối khiếu nại trên Admin Web, Rules bảo vệ trên Firestore.
- **Chưa hoàn thiện / Ghi chú từ báo cáo cũ:** [VF_AI_006_R5_REPORT.md](file:///d:/Vifarm_App/VF_AI_006_R5_REPORT.md#L67) ghi nhận lỗi tương phản nhẹ trên form nhập khiếu nại dark mode ở `video_copyright_detail_sheet.dart` (nền trắng theme sáng với chữ gợi ý xám nhạt trên bottom sheet tối `#141414`).

---

## Luồng 6: Phân Quyền Firebase

### 6.1 Sơ đồ tuần tự
```mermaid
sequenceDiagram
    actor Client as Flutter_or_AdminWeb
    participant Rules as firestore.rules
    participant Users as users/{uid}
    participant Videos as videos/{videoId}
    participant Appeals as copyright_appeals
    participant Storage as storage.rules

    Client->>Rules: Yêu cầu đọc/ghi collection
    Rules->>Rules: isSignedIn() -> request.auth != null
    Rules->>Users: get(users/uid).data.role & status
    alt status == 'banned'
        Rules-->>Client: DENY (kể cả khi role là admin/moderator)
    else role in ['admin', 'moderator']
        Rules-->>Client: ALLOW thao tác kiểm duyệt & bảo vệ
    else role == 'user' (Creator)
        Client->>Videos: create -> bắt buộc moderationStatus in ['pending','pending_review'], isPublic==false
        Client->>Videos: update -> chỉ được sửa metadata thường, hoặc appealStatus, hoặc replace assetVersion+1
        Client->>Appeals: create -> chỉ khi video là của mình & đang copyright_restricted/rejected
        Client->>Storage: write /videos/pending/{uid}/... (<= 100MB, video/*)
        Client->>Storage: write /videos/public/... -> DENY (chỉ Server/Admin SDK)
    end
```

### 6.2 File, Class, Tên Hàm và Dòng Code Thực Tế
- [firestore.rules](file:///d:/Vifarm_App/firebase/firestore.rules#L5-L25): Các hàm helper `isSignedIn()`, `isOwner(userId)`, `hasStaffRole(roles)`, `isAdmin()`, `isAdminOrModerator()`.
- [firestore.rules](file:///d:/Vifarm_App/firebase/firestore.rules#L28-L55): Collection `users/{userId}` (chống tự nâng `role` lên `admin`).
- [firestore.rules](file:///d:/Vifarm_App/firebase/firestore.rules#L98-L189): Collection `videos/{videoId}` (cô lập pending/restricted, khóa trường hệ thống, cho phép tăng `watchCount`/`totalLikes`/`totalComments` trên video đã `approved` + `isPublic == true`, cho phép thay thế `assetVersion + 1`).
- [firestore.rules](file:///d:/Vifarm_App/firebase/firestore.rules#L440-L527): `analysis_requests`, `analysis_jobs`, `analysis_results`, `copyright_moderation_queue`, `protected_sources`, `video_fingerprints`, `copyright_appeals`, `moderation_audit_logs`.
- [storage.rules](file:///d:/Vifarm_App/firebase/storage.rules#L13-L41): Tách `/videos/pending/{uid}/...` và `/videos/public/...`.
- [test_security_rules.py](file:///d:/Vifarm_App/firebase/tests/test_security_rules.py#L1-L564): Bộ kiểm thử tự động Security Rules trên Firebase Emulator.

### 6.3 Đoạn Mã Quan Trọng & Giải Thích Từng Dòng
Trích từ [firestore.rules](file:///d:/Vifarm_App/firebase/firestore.rules#L13-L25) và [firestore.rules](file:///d:/Vifarm_App/firebase/firestore.rules#L98-L116):
```javascript
    function hasStaffRole(roles) {
      return isSignedIn() &&
        get(/databases/$(database)/documents/users/$(request.auth.uid)).data.get('status', 'active') != 'banned' &&
        get(/databases/$(database)/documents/users/$(request.auth.uid)).data.get('role', 'user') in roles;
    }
```
```javascript
    match /videos/{videoId} {
      allow read: if
        (resource.data.moderationStatus == 'approved' && resource.data.get('isPublic', true) == true) ||
        isOwner(resource.data.authorId) ||
        isAdminOrModerator();

      allow create: if isSignedIn() &&
        request.resource.data.authorId == request.auth.uid &&
        request.resource.data.videoId == videoId &&
        request.resource.data.moderationStatus in ['pending', 'pending_review'] &&
        request.resource.data.isPublic == false &&
...
        !request.resource.data.keys().hasAny([
          'activeJobId', 'analysisSummary', 'reviewedBy', 'reviewedByUid',
```
- **Dòng 13–17:** Xác thực nhân sự dựa trên document `users/{uid}` trên server và **chặn luôn nếu `status == 'banned'`** (dù trước đó từng có `role == 'admin'`).
- **Dòng 99–102:** Chỉ cho phép người lạ đọc video khi `moderationStatus == 'approved'` VÀ `isPublic == true`. Video đang chờ duyệt hoặc `copyright_restricted` chỉ chủ sở hữu hoặc Admin/Moderator mới đọc được.
- **Dòng 104–115:** Khi Creator tạo video mới, bắt buộc `authorId == request.auth.uid`, `isPublic == false`, `moderationStatus` phải là pending, và cấm chèn các trường nhạy cảm do Worker/Admin quản lý (`activeJobId`, `analysisSummary`, `reviewedBy`, `sha256`, `autoMatched*`).

### 6.4 Đầu vào, Đầu ra và Trường hợp lỗi
- **Đầu vào:** Ngữ cảnh `request.auth`, `request.resource.data`, `resource.data` tại Firestore/Storage.
- **Đầu ra:** `ALLOW` hoặc `PERMISSION_DENIED`.
- **Trường hợp lỗi:**
  - Client tự sửa `role: 'admin'` trên `users/{uid}`: bị chặn (chỉ `isAdmin() && !isOwner(userId)` mới được sửa `role`).
  - Client tự sửa `moderationStatus: 'approved'` hoặc `isPublic: true` trên `videos/{videoId}`: bị chặn.
  - Client sửa/xóa `moderation_audit_logs`, `analysis_jobs`, `analysis_results`, `video_fingerprints`: bị chặn (`allow update, delete: if false` hoặc `allow write: if false`).

### 6.5 Lý do lựa chọn phương pháp
- **Defense-in-Depth ở tầng Rules:** Không tin tưởng UI Flutter hay Admin Web — ngay cả khi kẻ tấn công gọi thẳng REST API Firestore với Firebase ID Token của mình, Rules vẫn chặn leo thang đặc quyền và rò rỉ video chưa duyệt.
- **Admin SDK cho Python Worker:** Worker dùng Service Account / ADC (IAM) nên vượt qua client rules để ghi `analysis_jobs`, `analysis_results`, `video_fingerprints` và cập nhật kết quả.

### 6.6 Đã triển khai vs Chưa hoàn thiện
- **Đã triển khai:** Rules đầy đủ cho cả 21 nhóm collection và Storage; có suite `test_security_rules.py` kiểm chứng trên Emulator (báo cáo `VF_AI_006_R5_REPORT.md` ghi 45/45 PASS).
- **Chưa hoàn thiện / Lưu ý:** Theo `firestore.rules` dòng 356–358, collection `campaign_analytics/{id}` hiện vẫn để `allow read, write: if true;` (từ code cũ chưa siết lại) — đây là điểm sinh viên nên chủ động thừa nhận nếu hội đồng hỏi về phạm vi ngoài luồng bản quyền.

---

## Luồng 7: Tối Ưu Phát Video

### 7.1 Sơ đồ tuần tự
```mermaid
sequenceDiagram
    actor User
    participant Screen as VideoFeedScreen
    participant Pool as VideoControllerPool
    participant Media as VideoMediaUrl
    participant Player as VideoPlayerWidget
    participant Cache as FeedMetadataCache

    User->>Screen: Mở Feed hoặc vuốt sang trang index
    Screen->>Pool: updateFeedPosition(items, currentIndex)
    Pool->>Pool: Tăng _generation++, hủy _preloadTimer cũ
    Pool->>Pool: _evictOutsideWindow() (giải phóng controller ngoài [index-1, index+ahead])
    Pool->>Pool: _ensureEntry(index) -> Media.resolvePlaybackUrl(video, dataSaver)
    alt Có playbackUrl / Cloudinary
        Media-->>Pool: URL H.264 720p (1500kbps) hoặc 480p (Data Saver)
    else Lỗi init URL tối ưu
        Pool->>Pool: Fallback 1 lần sang sourceVideoUri / videoUri gốc
    end
    Pool->>Pool: _initializeEntry(index, isPriorityActive=true)
    Pool->>Pool: _enforcePlaybackAndAudioExclusivity() (chỉ 1 video phát & có tiếng)
    Pool->>Pool: _schedulePreload() (debounce 60ms, preload tuần tự index+1, index+2)
    Player->>Media: resolveThumbnailUrl(video) -> hiển thị poster JPG trong lúc đợi frame đầu
    opt Video bị khóa bản quyền
        Cache->>Pool: onVideoRevoked -> evictVideo(videoId) (dừng, tắt tiếng, dispose ngay)
    end
```

### 7.2 File, Class, Tên Hàm và Dòng Code Thực Tế
- [video_feed_constants.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_feed/constants/video_feed_constants.dart#L7-L52): Giới hạn pool (`maxPoolControllers = 4`, `preloadAheadGoodNetwork = 2`, `preloadAheadConstrained = 1`, `preloadAheadDataSaver = 0`, `keepBehindCount = 1`, `disposeOutsideRadius = 2`, `slowInitThreshold = 2000ms`), transform Cloudinary, pagination (`12` / `10`).
- [video_media_url.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_feed/utils/video_media_url.dart#L7-L175): `VideoMediaUrl` (`isPubliclyPlayable`, `resolvePlaybackUrl`, `resolveFallbackPlaybackUrl`, `resolveThumbnailUrl`).
- [video_controller_pool.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_feed/services/video_controller_pool.dart#L138-L700): `VideoControllerPool` (`evictVideo`, `pauseAll`, `_ensureEntry`, `_initializeEntry`, `_isGenerationStillRelevant`, `_runNextPreload`, `_evictOutsideWindow`).
- [feed_metadata_cache.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_feed/services/feed_metadata_cache.dart#L24-L100): `FeedMetadataCache` (TTL 5 phút, khử lặp query profile tác giả, thu hồi tức thì `evictVideo`).
- [video_provider.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_feed/providers/video_provider.dart#L61-L85): `videoControllerPoolProvider`, `feedMetadataCacheProvider` (dùng `ref.read(videoControllerPoolProvider)` để không rebuild feed).
- [video_player_widget.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_feed/widgets/video_player_widget.dart#L281-L308): Hiển thị poster `resolveThumbnailUrl` và lấy controller từ pool.

### 7.3 Đoạn Mã Quan Trọng & Giải Thích Từng Dòng
Trích từ [video_controller_pool.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_feed/services/video_controller_pool.dart#L559-L577):
```dart
    try {
      await entry.controller.initialize();
      stopwatch.stop();

      // Cancellation check: if disposed or generation moved out of active window, discard!
      if (entry.isDisposed || !_isGenerationStillRelevant(entry, initGeneration)) {
        totalCancelledInits++;
        if (!entry.isDisposed) {
          _entries.remove(entry.video.videoId);
          _disposeEntry(entry, cancelledInit: false);
        }
        return;
      }

      if (stopwatch.elapsed > slowInitThreshold) {
        _adaptiveThrottled = true;
        _cooldownPagesRemaining = VideoFeedConstants.slowInitCooldownPages;
      }
```
- **Dòng 560–561:** Khởi tạo bộ giải mã ExoPlayer/VideoPlayer và đo thời gian khởi tạo thực tế.
- **Dòng 564–571:** Nếu người dùng đã vuốt nhanh đi chỗ khác khiến `entry` rơi ra ngoài cửa sổ giữ (`_isGenerationStillRelevant == false`), hủy kết quả vừa khởi tạo và `dispose()` ngay để không rò rỉ bộ nhớ/MediaCodec.
- **Dòng 573–576:** Nếu thời gian khởi tạo vượt `2000ms` (`slowInitThreshold`), tự động bật chế độ `_adaptiveThrottled` hạ preload-ahead từ `2` xuống `1` trong `5` trang tiếp theo.

Trích từ [video_provider.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_feed/providers/video_provider.dart#L78-L85):
```dart
final feedMetadataCacheProvider = Provider<FeedMetadataCache>((ref) {
  final pool = ref.read(videoControllerPoolProvider);
  final cache = FeedMetadataCache(
    onVideoRevoked: pool.evictVideo,
  );
  ref.onDispose(cache.clearAll);
  return cache;
});
```
- **Dòng 79:** Dùng `ref.read` thay vì `ref.watch` (được sửa tại commit `3b42db0`). Trước khi sửa, mỗi lần `pool.notifyListeners()` chạy (khi video khởi tạo hoặc đổi trang) làm `feedMetadataCacheProvider` -> `videoRepositoryProvider` -> `recommendedFeedProvider` rebuild, khiến Feed bị reset về `ShimmerVideoFeed` sau lần vuốt thứ 9.

### 7.4 Đầu vào, Đầu ra và Trường hợp lỗi
- **Đầu vào:** Danh sách `FeedItem`, `currentIndex`, cờ `_isMuted`, `_dataSaverEnabled`, `_isFeedVisible`, `_isAppResumed`.
- **Đầu ra:** Tối đa 4 `FeedVideoController` sống đồng thời, đúng 1 video phát và phát tiếng, poster thumbnail hiển thị trước frame đầu.
- **Trường hợp lỗi:**
  - `playbackUrl` Cloudinary lỗi (ví dụ HTTP 4xx/codec): Tự động fallback 1 lần sang `videoUri` gốc (`usedFallback = true`, dòng 604–618).
  - Video không ở trạng thái `approved` hoặc `isPublic == false`: `VideoMediaUrl.isPubliclyPlayable` trả `false`, không tạo controller và gọi `evictVideo`.

### 7.5 Lý do lựa chọn phương pháp
- **Bounded Pool (`maxControllers = 4`) + Preload tuần tự:** Android giới hạn số lượng `MediaCodec` phần cứng đồng thời; giới hạn 4 controller (1 hiện tại, 1 phía sau, tối đa 2 phía trước) và preload tuần tự tránh tranh chấp băng thông với video đang xem.
- **Cloudinary Transformation URL (`f_mp4,vc_h264,q_auto:good,br_1500k,h_720,c_limit`):** Chuyển các video `.mov` HEVC (`hvc1`) 4K nặng thành H.264 720p tương thích mọi thiết bị Android mà không làm thay đổi byte của `sourceVideoUri` dùng cho SHA-256.

### 7.6 Đã triển khai vs Chưa hoàn thiện
- **Đã triển khai:** Pool giới hạn 4 controller, adaptive throttling, Data Saver, fallback URL gốc, poster thumbnail, phân trang con trỏ, sửa lỗi `ref.read` ở `feedMetadataCacheProvider`.
- **Chưa hoàn thiện / Ghi chú từ báo cáo cũ:** Theo [VF_AI_006_R5_REPORT.md](file:///d:/Vifarm_App/VF_AI_006_R5_REPORT.md#L66), khi kiểm thử tự động `adb input swipe` ở chế độ `--profile`, ranh giới `AdPlayerWidget` (index 5 dùng video Mixkit không có audio track) làm `input swipe 180ms` dừng lại; ở `--debug` vẫn vuốt xuyên suốt.

---

## 3. Top 10 Đoạn Code Quan Trọng Nhất Cần Học Trước Khi Bảo Vệ

1. **`evaluate_auto_hold()`** — [firebase_adapter.py#L101-L149](file:///d:/Vifarm_App/services/video-fingerprint/firebase_adapter.py#L101-L149): Chứng minh Auto Hold chỉ kích hoạt khi trùng SHA-256 tuyệt đối trên nguồn `dynamic_protected` hợp lệ, tôn trọng cùng tác giả và miễn trừ.
2. **`_commit_tx()` trong `commit_success()`** — [firebase_adapter.py#L1070-L1378](file:///d:/Vifarm_App/services/video-fingerprint/firebase_adapter.py#L1070-L1378): Kiểm tra `leaseEpoch`, `assetVersion`, `analysisGeneration` để chống ghi đè kết quả cũ (race condition) và xóa cache công khai khi bị hold.
3. **`extract_features()` & `_compute_phash_hex()`** — [pipeline.py#L217-L346](file:///d:/Vifarm_App/services/video-fingerprint/pipeline.py#L217-L346): Cách trích xuất 3 dấu vân tay (SHA-256, pHash DCT 63-bit + lật ngang, DINOv2 ViT-S/14 384 chiều chuẩn hóa L2) ở `1 FPS`.
4. **`align_temporal()` & `match_against_gallery()`** — [pipeline.py#L355-L605](file:///d:/Vifarm_App/services/video-fingerprint/pipeline.py#L355-L605): Căn chỉnh thời gian affine 7 tốc độ (`>= 80%` độ phủ, `>= 3` frame) và hợp nhất Top-5 mỗi nhánh không dùng pHash làm cổng chặn DINOv2.
5. **`uploadVideoToCloudinaryWithBytes()` & `MultipartRequestWithProgress`** — [upload_repository.dart#L11-L209](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/repositories/upload_repository.dart#L11-L209): Streaming upload bằng `file.openRead()`, khóa concurrency = 1, không nạp cả file vào RAM.
6. **`submitVideoForCopyrightAnalysis()`** — [firebase_copyright_service.dart#L29-L176](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/services/firebase_copyright_service.dart#L29-L176): Khởi tạo video ở trạng thái cô lập (`pending_review`, `isPublic: false`) và tạo `analysis_requests` lũy đẳng.
7. **`replaceRestrictedVideo()`** — [firebase_copyright_service.dart#L309-L445](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/services/firebase_copyright_service.dart#L309-L445): Giao dịch tăng nguyên tử `assetVersion + 1`, xóa lý do khóa cũ và kích hoạt phân tích lại.
8. **`firestore.rules` (hàm `hasStaffRole` & quy tắc `/videos/{videoId}` + `/copyright_appeals/{appealId}`)** — [firestore.rules#L13-L189](file:///d:/Vifarm_App/firebase/firestore.rules#L13-L189) & [firestore.rules#L471-L527](file:///d:/Vifarm_App/firebase/firestore.rules#L471-L527): Chống tự nâng quyền, cô lập video chưa duyệt, bảo vệ audit log bất biến.
9. **`VideoControllerPool._initializeEntry()` & `feedMetadataCacheProvider`** — [video_controller_pool.dart#L549-L624](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_feed/services/video_controller_pool.dart#L549-L624) & [video_provider.dart#L78-L85](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_feed/providers/video_provider.dart#L78-L85): Pool tối đa 4 controller, hủy preload lỗi thời, fallback URL gốc và sửa lỗi `ref.read` chống reset feed.
10. **`approveCopyrightAppeal()`** — [firebaseModeration.ts#L845-L1021](file:///d:/Vifarm_App/apps/admin-web/src/lib/firebaseModeration.ts#L845-L1021): Quy trình duyệt khiếu nại human-in-the-loop (bắt buộc xác nhận tiêu chí, khôi phục `approved`/`isPublic: true`, cấp miễn trừ SHA-256 có điều kiện, và ghi `moderation_audit_logs`).
