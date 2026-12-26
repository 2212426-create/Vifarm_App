# VF-DEFENSE-001 — Hướng dẫn bảo vệ mã nguồn ViFarm

Ngày đối chiếu: **07/12/2026 (Asia/Saigon)**. Nguồn được người dùng chọn: **D:/Vifarm_App**.

## Phạm vi đóng góp và cách sử dụng

**Theo người dùng xác nhận:** phần đề xuất video do nhóm khác xây dựng và tích hợp. Phần người dùng là một phần app, trọng tâm **bản quyền và tối ưu video**. Chương 1–6 và 8 là trọng tâm; chương 7 để hiểu tích hợp. Việc phân tích một đoạn code không chứng minh người dùng trực tiếp viết nó. Chưa đối chiếu commit cá nhân để xác nhận tác giả từng hàm.

Cách nói: “Trong phần em phụ trách về bản quyền/tối ưu video, hệ thống xử lý như sau…”. Với RecSys: “Nhóm khác xây dựng và tích hợp mô-đun đề xuất. Em hiểu hợp đồng API, bộ lọc công khai và cách app dự phòng khi API không khả dụng.”

Giải thích, sơ đồ, câu hỏi và bài tập là **nội dung học tập do AI biên soạn (gen)** từ code. Đoạn ghi “nguyên văn” được lấy trực tiếp từ tệp. Lý do lựa chọn phương pháp là diễn giải cơ chế và đánh đổi, không phải lời xác nhận về ý định tác giả.

## Kiểm kê Git

| Checkout | Trạng thái đọc được | Vai trò |
|---|---|---|
| D:/Vifarm_App | `24df31145915f47045561b0c44c0980c41aeb9fb`; nhánh `feat/copyright-firebase-integration`; commit 05/12/2026 | **Nguồn chính cả bốn tài liệu** |
| TikTok/vifarm-current | `e130927e425d58d32b204dfda1c5fa32e9963957`; nhiều sửa đổi chưa commit | Không trộn code vào nguồn chính |
| TikTok/copyright-review | `9375c45799de0e5606386550c94e01fe72dde994`; status rỗng lúc đọc | Checkout cũ, không dùng để giải thích bản chính |

Ở nguồn chính, `git diff --stat` và `git diff --cached --stat` rỗng trước biên soạn. Sáu tệp untracked có sẵn: `HANDOFF_VF_AI_006_R5.md`, `SLIDE_SUMMARY_2_SLIDES.md`, `evidence_dino_hn_combine.jpg`, `evidence_phash_fp_cnc_fountain.jpg`, `stage_b_agri_sheet.jpg`, `stage_b_non_agri_sheet.jpg`. Chúng không thuộc commit báo cáo, không dùng làm bằng chứng tác giả hoặc nghiệm thu. Remote-tracking nhánh bằng HEAD trên máy; **không fetch**, không khẳng định trạng thái mới nhất trên server.

```powershell
git -C D:/Vifarm_App rev-parse HEAD
git -C D:/Vifarm_App branch --show-current
git -C D:/Vifarm_App status --short
git -C D:/Vifarm_App diff --stat
git -C D:/Vifarm_App diff --cached --stat
```

**Đã xác minh lần này:** Git, nội dung code, file/class/hàm/dòng, sự tồn tại của test và báo cáo. **Chỉ lịch sử:** báo cáo R5 ghi deploy, test và số đo LDPlayer. **Chưa xác minh:** bản đang chạy/deploy, dữ liệu production, chất lượng nhận diện ngoài tập thử, hiệu năng hiện tại. Không chạy worker daemon, deploy, E2E/live, train, push hoặc merge trong nhiệm vụ này.

## Từ vựng

| Từ | Giải thích dễ nhớ |
|---|---|
| Fingerprint | Dấu vết số để so nội dung, không phải giấy chứng nhận quyền |
| Embedding | Dãy số mô tả hình ảnh; DINOv2 ở đây tạo 384 số mỗi khung |
| Candidate | Nguồn vượt ngưỡng để người kiểm duyệt đối chiếu |
| assetVersion | Phiên bản tệp; thay tệp phải tăng |
| analysisGeneration | Lượt phân tích; ngăn lượt cũ ghi đè |
| Lease/token/epoch | Quyền xử lý tạm thời của worker và định danh lượt giữ quyền |
| Batch / transaction | Batch nguyên tử phần ghi; transaction còn ràng buộc các bản đọc khi có cạnh tranh |
| Pool | Nhóm controller phát video được giữ và thu hồi có giới hạn |
| Fallback | Đường xử lý dự phòng |

## 1. Upload — lưu tệp và xếp hàng, chưa xuất bản

**Vào:** XFile, ID video/người đăng, mô tả, yêu cầu bảo vệ. **Ra:** media URI, video pending_review/private, analysis request theo ID/version; UI queued.

**Lý do:** tách tải và phân tích để người dùng không chờ suy luận; stream tránh giữ cả tệp trong RAM. Giữ source URI để hash byte gốc. Cloudinary và Storage là hai nhánh; coordinator demo là đường khác, không dùng kết quả demo để chứng nhận Firebase.

**Lỗi/giới hạn:** chặn tệp rỗng, media/network lỗi trả thất bại. Upload trước ghi metadata có thể để lại tệp mồ côi. Hai lần set video/request tách rời; code nuốt cả permission-denied của request nên queued chưa chứng minh request tồn tại; worker có reconcile job thiếu. ID ổn định giúp khử trùng request nhưng không làm cả upload nguyên tử. Storage chỉ báo progress cuối tải; Cloudinary quy đổi multipart progress sang byte tệp, không gọi là đo chính xác từng byte nội dung. Timeout phân tích giữ queued, không approved. Đã có code, chưa chạy E2E lần này.

### File, class và hàm thực tế

- [apps/mobile-flutter/lib/features/video_upload/layouts/video_description_screen.dart:402](D:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/layouts/video_description_screen.dart:402) — `_VideoDescriptionScreenState._handlePublish`.
- [apps/mobile-flutter/lib/features/video_upload/providers/upload_provider.dart:516–732](D:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/providers/upload_provider.dart:516) — `UploadNotifier.uploadAndSaveVideo`; nhánh coordinator tại 544–555.
- [apps/mobile-flutter/lib/features/video_upload/services/firebase_copyright_service.dart:29–175](D:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/services/firebase_copyright_service.dart:29) — `FirebaseCopyrightService.submitVideoForCopyrightAnalysis`.
- [apps/mobile-flutter/lib/features/video_upload/repositories/upload_repository.dart:104–211](D:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/repositories/upload_repository.dart:104) — `UploadRepository._runBounded/uploadVideoToCloudinary/uploadVideoToCloudinaryWithBytes`.
- [services/video-fingerprint/firebase_adapter.py:519–700](D:/Vifarm_App/services/video-fingerprint/firebase_adapter.py:519) — `FirebaseCopyrightAdapter._ensure_job_for_video_doc/reconcile_missing_jobs`.

### Sơ đồ tuần tự

Sơ đồ do AI dựng từ đường gọi tĩnh, không phải log chạy thực tế.

```mermaid
sequenceDiagram
    actor Creator
    participant UI as UploadNotifier
    participant S as FirebaseCopyrightService
    participant Media as Cloudinary hoặc Storage
    participant DB as Firestore
    participant W as Worker
    Creator->>UI: chọn tệp và đăng
    UI->>S: submitVideoForCopyrightAnalysis
    S->>Media: upload
    Media-->>S: URI gốc
    S->>DB: set video pending_review, private
    S->>DB: set request theo version
    S-->>UI: queued
    W->>DB: reconcile và claim job
    DB-->>UI: snapshots trạng thái
```

### 1A. Trạng thái ban đầu

Nguồn nguyên văn: [apps/mobile-flutter/lib/features/video_upload/services/firebase_copyright_service.dart:124–130](D:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/services/firebase_copyright_service.dart:124). Bảng giải thích từng dòng không rỗng; dòng trống chỉ để trình bày.

```dart
      'assetVersion': assetVersion,
      'analysisGeneration': 1,
      'mediaState': 'pending_analysis',
      'analysisStatus': 'queued',
      'moderationStatus': 'pending_review',
      'appealStatus': 'none',
      'isPublic': false,
```

| Dòng | Giải thích |
|---|---|
| 124 | Phiên bản tệp để nhận diện lần thay thế. |
| 125 | Lượt phân tích đầu tiên. |
| 126 | Tệp còn chờ phân tích. |
| 127 | Job còn chờ. |
| 128 | Nội dung chờ duyệt. |
| 129 | Chưa khiếu nại. |
| 130 | Không công khai. |

### 1B. Ranh giới lỗi request

Nguồn nguyên văn: [apps/mobile-flutter/lib/features/video_upload/services/firebase_copyright_service.dart:157–161](D:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/services/firebase_copyright_service.dart:157). Bảng giải thích từng dòng không rỗng; dòng trống chỉ để trình bày.

```dart
    } on FirebaseException catch (e) {
      if (e.code != 'already-exists' && e.code != 'permission-denied') {
        rethrow;
      }
    }
```

| Dòng | Giải thích |
|---|---|
| 157 | Bắt lỗi Firebase của lần ghi request. |
| 158 | Chỉ truyền tiếp lỗi ngoài hai mã này; permission-denied cũng bị bỏ qua là giới hạn. |
| 159 | Truyền lỗi lên UI. |
| 160 | Đóng điều kiện. |
| 161 | Đóng catch. |

## 2. SHA-256, pHash và DINOv2

**Vào:** tệp gốc local, SHA kỳ vọng nếu có, model DINOv2 local. **Ra:** SHA toàn tệp, metadata, thời điểm mẫu, pHash thường/lật, embedding N×384 và thời gian xử lý.

**Lý do:** SHA tìm byte giống hệt, không hiểu ảnh; mã hóa lại có thể đổi SHA. pHash giữ cấu trúc tần số thấp, nhẹ nhưng dễ nhầm cảnh gần giống. DINOv2 cung cấp đặc trưng học sẵn bổ sung; không phải mô hình do sinh viên tự huấn luyện. Không phương pháp nào chứng minh quyền sở hữu.

Lấy mẫu 1 FPS; DINOv2 ViT-S/14 resize 224×224, chuẩn hóa ImageNet và L2. pHash loại DC còn 63 bit có nghĩa; packbits thêm bit đệm. Model CPU/eval/inference được cache. Hash trọng số được kiểm; tên thư mục revision và hubconf không tương đương hash toàn bộ source model. Extract dùng cap.set để seek, nên comment single-pass không chứng minh decoder đọc tuần tự một lần.

**Lỗi/giới hạn:** thiếu tệp, SHA sai, media quá giới hạn, frame hỏng, model thiếu/sai hash. Worker phân loại retryable và dọn tệp trong finally. Model lỗi làm cả extract lỗi, chưa có degraded mode chỉ SHA. Không có audio. Mặc định upload 60 giây/100 MiB. Chưa chạy inference hoặc benchmark lần này.

### File, class và hàm thực tế

- [services/video-fingerprint/firebase_worker.py:74–208](D:/Vifarm_App/services/video-fingerprint/firebase_worker.py:74) — `FirebaseCopyrightWorker.process_one`: claim, heartbeat, download, extract, match, commit.
- [services/video-fingerprint/pipeline.py:59–64](D:/Vifarm_App/services/video-fingerprint/pipeline.py:59) — `sha256_file` cấp mô-đun.
- [services/video-fingerprint/pipeline.py:90–148](D:/Vifarm_App/services/video-fingerprint/pipeline.py:90) — `LockedDinov2Loader.verify_artifacts/get_model`.
- [services/video-fingerprint/pipeline.py:217–345](D:/Vifarm_App/services/video-fingerprint/pipeline.py:217) — `_compute_phash_hex/extract_features/flush_batch`.
- [services/video-fingerprint/config.py:19–61](D:/Vifarm_App/services/video-fingerprint/config.py:19) — cấu hình khóa.

### Sơ đồ tuần tự

Sơ đồ do AI dựng từ đường gọi tĩnh, không phải log chạy thực tế.

```mermaid
sequenceDiagram
    participant W as FirebaseCopyrightWorker
    participant E as extract_features
    participant FS as Tệp local
    participant L as LockedDinov2Loader
    W->>FS: download_video_asset
    W->>E: path, expected SHA
    E->>FS: sha256_file và probe_video
    E->>L: kiểm trọng số, get_model
    loop Mốc 1 FPS
        E->>E: decode và pHash thường/lật
        E->>E: RGB 224, chuẩn hóa, gom batch
    end
    E->>L: inference và L2 embedding
    E-->>W: features hoặc PipelineError
```

### 2A. SHA-256 theo khối

Nguồn nguyên văn: [services/video-fingerprint/pipeline.py:59–64](D:/Vifarm_App/services/video-fingerprint/pipeline.py:59). Bảng giải thích từng dòng không rỗng; dòng trống chỉ để trình bày.

```python
def sha256_file(path: Path | str) -> str:
    h = hashlib.sha256()
    with Path(path).open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()
```

| Dòng | Giải thích |
|---|---|
| 59 | Hàm nhận đường dẫn và trả chuỗi hash. |
| 60 | Tạo bộ tính SHA-256. |
| 61 | Mở nhị phân, không biến đổi encoding. |
| 62 | Đọc mỗi lần 1 MiB; byte rỗng là kết thúc. |
| 63 | Cập nhật hash chung bằng khối vừa đọc. |
| 64 | Trả 64 ký tự hex của toàn tệp. |

### 2B. pHash 63 bit

Nguồn nguyên văn: [services/video-fingerprint/pipeline.py:217–221](D:/Vifarm_App/services/video-fingerprint/pipeline.py:217). Bảng giải thích từng dòng không rỗng; dòng trống chỉ để trình bày.

```python
def _compute_phash_hex(frame_bgr: np.ndarray) -> str:
    gray = cv2.cvtColor(frame_bgr, cv2.COLOR_BGR2GRAY)
    small = cv2.resize(gray, (32, 32), interpolation=cv2.INTER_AREA).astype(np.float32)
    coeff = cv2.dct(small)[:8, :8].reshape(-1)[1:]  # discard DC; 63 meaningful bits
    return np.packbits(coeff > np.median(coeff)).tobytes().hex()
```

| Dòng | Giải thích |
|---|---|
| 217 | Nhận ảnh BGR từ OpenCV. |
| 218 | Chuyển thành mức xám. |
| 219 | Thu 32×32, đổi float32 cho DCT. |
| 220 | Lấy 8×8 hệ số, trải phẳng rồi bỏ DC đầu; còn 63. |
| 221 | So với trung vị, đóng gói bit, đổi hex; bit đệm không mang thêm đặc trưng. |

### 2C. Batch DINOv2

Nguồn nguyên văn: [services/video-fingerprint/pipeline.py:276–283](D:/Vifarm_App/services/video-fingerprint/pipeline.py:276). Bảng giải thích từng dòng không rỗng; dòng trống chỉ để trình bày.

```python
    def flush_batch() -> None:
        if not batch:
            return
        tensor = torch.from_numpy(np.stack(batch))
        with torch.inference_mode():
            out = torch.nn.functional.normalize(net(tensor), dim=1)
        vectors.append(out.numpy().astype(np.float32))
        batch.clear()
```

| Dòng | Giải thích |
|---|---|
| 276 | Hàm lồng xử lý batch. |
| 277 | Kiểm batch có rỗng không. |
| 278 | Không dữ liệu thì dừng. |
| 279 | Ghép ảnh CHW thành tensor NCHW. |
| 280 | Tắt gradient khi suy luận để giảm tài nguyên. |
| 281 | Gọi mạng và chuẩn hóa L2 theo chiều vector. |
| 282 | Lưu float32 NumPy. |
| 283 | Xóa ảnh đã xử lý khỏi batch. |

## 3. Đối chiếu kho video được bảo vệ

**Vào:** features query, gallery cố định và nguồn bảo vệ động đủ điều kiện. **Ra:** candidate với score riêng, đoạn thời gian, loại nguồn/version, số nguồn quét; không phải kết luận vi phạm.

Nguồn động phải active; video tồn tại, approved, không có isPublic=false, assetVersion khớp. Xóa video dẫn tới revoke; thay asset dẫn tới stale. Cache stamp tránh trích lại nguồn không đổi. Gallery cố định phục vụ nghiên cứu khác nguồn dynamic protected.

SHA so bằng; pHash xét hướng thường/lật; DINOv2 tính tích vô hướng vector L2 (cosine). DINOv2 không phụ thuộc pHash vượt ngưỡng. Alignment thử speed 0.5/0.67/0.8/1/1.25/1.5/2 và offset; cần ít nhất 3 frame và 80% query. Tổng điểm chia toàn bộ số frame query, không chỉ frame hợp lệ.

Mỗi nhánh lấy 5 nguồn vượt ngưỡng, hợp theo ID/version, tối đa 15 trước khử trùng; ưu tiên exact → DINOv2 → pHash. Không lấy trung bình ba score. Ngưỡng config: exact=1, pHash≈0.682540, DINOv2≈0.746290; chưa chứng minh tối ưu ngoài tập thử.

**Giới hạn:** không match chỉ nghĩa không nguồn vượt ngưỡng trong kho đã quét. Dưới 3 frame thiếu alignment; đoạn chèn ngắn/biến tốc phi tuyến không được hỗ trợ đầy đủ. Quét mọi nguồn không phải ANN/vector DB. Sync quyền trước match, commit không đọc lại protected_sources trong transaction; thu hồi nguồn giữa hai bước là rủi ro cạnh tranh chưa thử lại.

### File, class và hàm thực tế

- [services/video-fingerprint/firebase_adapter.py:332–517](D:/Vifarm_App/services/video-fingerprint/firebase_adapter.py:332) — `FirebaseCopyrightAdapter.sync_dynamic_protected_sources/get_all_reference_items`.
- [services/video-fingerprint/pipeline.py:355–470](D:/Vifarm_App/services/video-fingerprint/pipeline.py:355) — `align_temporal/match_pair`.
- [services/video-fingerprint/pipeline.py:473–601](D:/Vifarm_App/services/video-fingerprint/pipeline.py:473) — `match_against_gallery`.
- [apps/admin-web/src/lib/firebaseModeration.ts:723–843](D:/Vifarm_App/apps/admin-web/src/lib/firebaseModeration.ts:723) — `activateFirebaseProtection/revokeFirebaseProtection`.

### Sơ đồ tuần tự

Sơ đồ do AI dựng từ đường gọi tĩnh, không phải log chạy thực tế.

```mermaid
sequenceDiagram
    participant W as Worker
    participant A as Adapter
    participant DB as Firestore
    participant P as Pipeline
    W->>A: get_all_reference_items
    A->>DB: nguồn active và video/version
    A->>A: loại stale, đồng bộ cache
    A-->>W: frozen + dynamic
    W->>P: match_against_gallery
    loop Mỗi nguồn trừ chính query
        P->>P: exact, pHash, DINOv2 và alignment
    end
    P->>P: top-K mỗi nhánh rồi union
    P-->>W: candidate và provenance
```

### 3A. Alignment thời gian

Nguồn nguyên văn: [services/video-fingerprint/pipeline.py:380–388](D:/Vifarm_App/services/video-fingerprint/pipeline.py:380). Bảng giải thích từng dòng không rỗng; dòng trống chỉ để trình bày.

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
```

| Dòng | Giải thích |
|---|---|
| 380 | Thử từng tốc độ đã khóa. |
| 381 | Sinh offset có thể chồng query vào nguồn. |
| 382 | Đổi thời điểm query thành chỉ số frame nguồn. |
| 383 | Đánh dấu chỉ số trong miền. |
| 384 | Đếm frame hợp lệ ở mỗi offset. |
| 385 | Tra score; clip chỉ ngăn index vượt mảng. |
| 386 | Vị trí ngoài miền tính điểm 0. |
| 387 | Chia tổng cho toàn số frame query để phạt phần không phủ. |
| 388 | Gán -1 cho offset thiếu 3 frame hoặc 80% coverage. |

### 3B. Union ba nhánh

Nguồn nguyên văn: [services/video-fingerprint/pipeline.py:517–520](D:/Vifarm_App/services/video-fingerprint/pipeline.py:517). Bảng giải thích từng dòng không rỗng; dòng trống chỉ để trình bày.

```python
    selected_map: dict[tuple[str, int], dict[str, Any]] = {}
    for item in exact_hits + dino_hits + phash_hits:
        key = (item["sourceVideoId"], item["sourceAssetVersion"])
        selected_map[key] = item
```

| Dòng | Giải thích |
|---|---|
| 517 | Map khóa theo ID nguồn và version. |
| 518 | Duyệt hits của ba nhánh đã lọc ngưỡng/top-K. |
| 519 | Định danh một phiên bản nguồn. |
| 520 | Ghi map để cùng nguồn/version chỉ hiện một lần. |

## 4. Auto Hold và ngăn worker cũ ghi kết quả

**Vào:** kết quả match, gallery snapshot, video hiện tại, token/epoch job. **Ra:** nếu đủ điều kiện, copyright_restricted/private, lý do, nguồn trùng, audit log. Giữ tệp, video và tài khoản. Không đủ Auto Hold thì thường pending_review, không tự approved; quyết định approved/rejected đã có được giữ ở nhánh này.

**Điều kiện:** exactByteMatch=True; sourceKind=dynamic_protected; rights_verified/allow_auto_hold không bị tắt; không miễn trừ theo video, tác giả hoặc SHA. Cùng tác giả mặc định bỏ qua, trừ khi block_same_owner_reupload bật. Miễn trừ ở video có SHA rỗng hiện áp dụng rộng hơn một tệp.

**Lý do:** exact có tín hiệu rõ hơn tương đồng thị giác, nhưng vẫn cần khiếu nại. Điểm cần nói đúng: thiếu rights_verified mặc định True; adapter coi rightsVerified is not False. Không nói bắt buộc cờ True tường minh vì code chưa làm vậy. pHash/DINOv2 đơn lẻ không kích hoạt Auto Hold.

**Lỗi/giới hạn:** transaction kiểm job processing/token/epoch, video tồn tại, assetVersion và analysisGeneration; lệch thì trả LEASE_LOST/ASSET_VERSION_STALE/ANALYSIS_SUPERSEDED thay vì ghi bản mới. Không đồng nghĩa mọi race đã được kiểm chứng. Không chạy Auto Hold production lần này.

### File, class và hàm thực tế

- [services/video-fingerprint/firebase_adapter.py:101–149](D:/Vifarm_App/services/video-fingerprint/firebase_adapter.py:101) — `evaluate_auto_hold` cấp mô-đun.
- [services/video-fingerprint/firebase_adapter.py:958–1389](D:/Vifarm_App/services/video-fingerprint/firebase_adapter.py:958) — `FirebaseCopyrightAdapter.commit_success`, hàm lồng `_commit_tx`.
- [services/video-fingerprint/firebase_worker.py:96–112](D:/Vifarm_App/services/video-fingerprint/firebase_worker.py:96) — heartbeat.

### Sơ đồ tuần tự

Sơ đồ do AI dựng từ đường gọi tĩnh, không phải log chạy thực tế.

```mermaid
sequenceDiagram
    participant W as Worker
    participant T as commit_success transaction
    participant DB as Firestore
    W->>T: token, epoch, version, features
    T->>DB: đọc job, video, queue
    alt Token hoặc version lệch
        T-->>W: LEASE_LOST hoặc superseded
    else Đúng lượt xử lý
        T->>T: evaluate_auto_hold
        alt Exact nguồn động và không miễn trừ
            T->>DB: restricted/private + audit
        else Không đủ Auto Hold
            T->>DB: pending_review hoặc giữ quyết định đã có
        end
        T-->>W: kết quả commit
    end
```

### 4A. Cửa vào Auto Hold

Nguồn nguyên văn: [services/video-fingerprint/firebase_adapter.py:120–130](D:/Vifarm_App/services/video-fingerprint/firebase_adapter.py:120). Bảng giải thích từng dòng không rỗng; dòng trống chỉ để trình bày.

```python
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
```

| Dòng | Giải thích |
|---|---|
| 120 | Duyệt candidate đã chọn. |
| 121 | Yêu cầu exactByteMatch là boolean True. |
| 122 | Bỏ candidate không exact. |
| 123 | Chỉ xét nguồn bảo vệ động. |
| 124 | Bỏ gallery nghiên cứu ở bước Auto Hold. |
| 125 | Đọc ID nguồn. |
| 126 | Tra metadata quyền nguồn đã tải. |
| 127 | Nếu rights_verified khác True thì loại; thiếu trường lại mặc định True. |
| 128 | Bỏ nguồn không đủ điều kiện này. |
| 129 | Kiểm cho phép Auto Hold, cũng mặc định True khi thiếu. |
| 130 | Bỏ nguồn đã tắt Auto Hold. |

### 4B. Fencing bằng token và epoch

Nguồn nguyên văn: [services/video-fingerprint/firebase_adapter.py:1077–1083](D:/Vifarm_App/services/video-fingerprint/firebase_adapter.py:1077). Bảng giải thích từng dòng không rỗng; dòng trống chỉ để trình bày.

```python
            jd = j_snap.to_dict() or {}
            if (
                jd.get("status") != "processing"
                or jd.get("claimToken") != claim_token
                or int(jd.get("leaseEpoch", 0)) != lease_epoch
            ):
                return {"ok": False, "code": "LEASE_LOST"}
```

| Dòng | Giải thích |
|---|---|
| 1077 | Đọc dữ liệu job trong transaction. |
| 1078 | Mở điều kiện từ chối commit. |
| 1079 | Job phải đang processing. |
| 1080 | Token phải bằng lúc worker claim. |
| 1081 | Epoch phải đúng lượt giành lease. |
| 1082 | Đóng biểu thức OR. |
| 1083 | Bất kỳ điều kiện nào sai đều trả LEASE_LOST. |

## 5. Khiếu nại và thay thế video

**Khiếu nại vào:** reason, evidenceNote hoặc evidenceUrl, video/version/creator. **Ra:** appeal pending, activeAppealId trên video và audit trong batch; không tự sửa moderationStatus thành approved. Rules kiểm chủ video và trạng thái restricted/rejected.

Admin kiểm tiêu chí/lý do. Chấp nhận ghi approved/public, appeal, queue, summary, audit; có tùy chọn miễn trừ theo SHA. Từ chối giữ restricted/private và xóa summary công khai tương ứng. Lý do dùng batch: các bản ghi liên quan cùng thành công/thất bại; quyết định vẫn thuộc con người.

**Thay thế vào:** tệp mới, videoId cũ. **Ra:** assetVersion+1, URI mới, pending_review/private, request và audit trong transaction. Version mới ngăn worker tệp cũ commit vào hiện tại; không bỏ qua kiểm duyệt.

**Lỗi/giới hạn:** service chặn thiếu reason/bằng chứng; Rules giới hạn chiều dài nhưng không bắt bằng chứng không rỗng. Thay thế kiểm video tồn tại và author. Media tải trước transaction có thể mồ côi. Tên replaceRestrictedVideo không phải điều kiện bảo mật: Rules nhánh thay thế không bắt trạng thái cũ restricted. Admin đọc video rồi writeBatch, chưa thấy guard appeal.assetVersion bằng version hiện tại; không khẳng định đã chống stale approval. Đây là điểm cần gia cố, không sửa trong nhiệm vụ này.

### File, class và hàm thực tế

- [apps/mobile-flutter/lib/features/video_upload/layouts/video_copyright_detail_sheet.dart:122–250](D:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/layouts/video_copyright_detail_sheet.dart:122) — `_VideoCopyrightDetailSheetState._submitAppeal/_replaceVideo`.
- [apps/mobile-flutter/lib/features/video_upload/services/firebase_copyright_service.dart:223–444](D:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/services/firebase_copyright_service.dart:223) — `FirebaseCopyrightService.submitCopyrightAppeal/replaceRestrictedVideo`.
- [apps/admin-web/src/pages/Moderation.tsx:359–399](D:/Vifarm_App/apps/admin-web/src/pages/Moderation.tsx:359) — `handleApproveAppeal/handleRejectAppeal`.
- [apps/admin-web/src/lib/firebaseModeration.ts:845–1135](D:/Vifarm_App/apps/admin-web/src/lib/firebaseModeration.ts:845) — hàm cấp mô-đun `approveCopyrightAppeal/rejectCopyrightAppeal`.

### Sơ đồ tuần tự

Sơ đồ do AI dựng từ đường gọi tĩnh, không phải log chạy thực tế.

```mermaid
sequenceDiagram
    actor Creator
    participant S as FirebaseCopyrightService
    participant DB as Firestore
    actor Admin
    Creator->>S: reason và evidence
    S->>DB: batch appeal pending, video, audit
    DB-->>Admin: snapshot appeals
    Admin->>DB: đọc video và đối chiếu
    alt Chấp nhận
        Admin->>DB: batch approved/public, appeal, audit
    else Từ chối
        Admin->>DB: batch restricted/private, appeal, audit
    end
    opt Thay tệp
        Creator->>S: XFile mới
        S->>S: upload media
        S->>DB: transaction version+1, request, audit
        Note over S,DB: Worker cũ bị chặn bởi assetVersion
    end
```

### 5A. Kiểm tra khiếu nại

Nguồn nguyên văn: [apps/mobile-flutter/lib/features/video_upload/services/firebase_copyright_service.dart:233–243](D:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/services/firebase_copyright_service.dart:233). Bảng giải thích từng dòng không rỗng; dòng trống chỉ để trình bày.

```dart
    final trimmedReason = reason.trim();
    if (trimmedReason.isEmpty) {
      throw ArgumentError('Vui lòng nhập lý do khiếu nại.');
    }
    final trimmedEvidenceNote = evidenceNote.trim();
    final trimmedEvidenceUrl = evidenceUrl.trim();
    if (trimmedEvidenceNote.isEmpty && trimmedEvidenceUrl.isEmpty) {
      throw ArgumentError(
        'Vui lòng cung cấp bằng chứng quyền sử dụng (mô tả hoặc đường dẫn tài liệu).',
      );
    }
```

| Dòng | Giải thích |
|---|---|
| 233 | Trim lý do. |
| 234 | Lý do rỗng thì không gửi. |
| 235 | Báo lỗi cho UI. |
| 236 | Đóng nhánh. |
| 237 | Trim mô tả bằng chứng. |
| 238 | Trim URL. |
| 239 | Cần ít nhất một trong hai mục bằng chứng. |
| 240 | Tạo lỗi tham số. |
| 241 | Thông báo người dùng bổ sung bằng chứng. |
| 242 | Đóng lệnh tạo lỗi. |
| 243 | Đóng nhánh. |

### 5B. Tăng version trong transaction

Nguồn nguyên văn: [apps/mobile-flutter/lib/features/video_upload/services/firebase_copyright_service.dart:360–371](D:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/services/firebase_copyright_service.dart:360). Bảng giải thích từng dòng không rỗng; dòng trống chỉ để trình bày.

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
```

| Dòng | Giải thích |
|---|---|
| 360 | Giao dịch trả số version mới; callback có thể chạy lại khi cạnh tranh. |
| 361 | Đọc video trong giao dịch. |
| 362 | Kiểm video tồn tại và có dữ liệu. |
| 363 | Báo lỗi nếu không còn video. |
| 364 | Đóng nhánh. |
| 365 | Lấy payload đã kiểm null. |
| 366 | Đối chiếu authorId; Rules vẫn là lớp bảo vệ bắt buộc. |
| 367 | Báo lỗi sai chủ. |
| 368 | Đóng nhánh. |
| 370 | Đọc version, mặc định 1 cho dữ liệu cũ. |
| 371 | Tăng một đơn vị từ bản đọc trong giao dịch. |

## 6. Phân quyền Firebase

**Vào:** request Auth, tài liệu trước/sau ghi. **Ra:** cho phép hoặc permission-denied. Rules không tự lọc từng document sau khi query chạy; query phải phù hợp quyền.

Staff role đọc từ users/{uid}, không chỉ nút UI. User tự tạo chỉ role user/status active; tự cập nhật không được đổi role/status. Client không ghi analysis_jobs/results/video_fingerprints. Worker Admin SDK thuộc miền server/IAM; allow write:false không chặn mọi thao tác Admin SDK. Storage pending kiểm owner, MIME video, <=100 MiB; public không cho client ghi.

**Lý do:** kiểm quyền ở nơi truy cập dữ liệu để client không tự approved/ghi score. Phân quyền UI không thay cho Rules.

**Giới hạn quan sát:** users read cho mọi user đã đăng nhập; comment bảo vệ PII không chứng minh PII riêng tư. campaign_analytics read/write true. Nhánh sửa số đếm video chỉ giới hạn trường, không giới hạn phép tăng. Public read mặc định isPublic=true khi thiếu trường. Query feed approved cần kiểm tương thích với Rules trên dữ liệu isPublic. Ẩn Firestore không tự thu hồi URL CDN đã biết. Chưa đối chiếu Rules deployed hoặc chạy emulator lần này.

### File, class và hàm thực tế

- [firebase/firestore.rules:5–46](D:/Vifarm_App/firebase/firestore.rules:5) — `isSignedIn/isOwner/hasStaffRole/isAdminOrModerator` và users.
- [firebase/firestore.rules:98–188](D:/Vifarm_App/firebase/firestore.rules:98) — quyền videos.
- [firebase/firestore.rules:440–526](D:/Vifarm_App/firebase/firestore.rules:440) — analysis, protected_sources, appeals, audit.
- [firebase/storage.rules:4–40](D:/Vifarm_App/firebase/storage.rules:4) — quyền media.
- [services/recsys/src/api/auth.py:52–84](D:/Vifarm_App/services/recsys/src/api/auth.py:52) — `FirebaseTokenVerifier.__call__` là lớp riêng cho API RecSys.

### Sơ đồ tuần tự

Sơ đồ do AI dựng từ đường gọi tĩnh, không phải log chạy thực tế.

```mermaid
sequenceDiagram
    actor Client
    participant Auth as Firebase Auth
    participant Rules as Firestore Rules
    participant DB as Firestore
    participant W as Worker Admin SDK
    Client->>Auth: đăng nhập
    Auth-->>Client: phiên xác thực
    Client->>Rules: yêu cầu đọc/ghi
    Rules->>DB: đọc role/status hoặc owner
    alt Đủ quyền
        Rules->>DB: cho thao tác
        DB-->>Client: thành công
    else Không đủ
        Rules-->>Client: permission-denied
    end
    W->>DB: thao tác bằng quyền server/IAM
```

### 6A. Quyền staff

Nguồn nguyên văn: [firebase/firestore.rules:13–17](D:/Vifarm_App/firebase/firestore.rules:13). Bảng giải thích từng dòng không rỗng; dòng trống chỉ để trình bày.

```text
    function hasStaffRole(roles) {
      return isSignedIn() &&
        get(/databases/$(database)/documents/users/$(request.auth.uid)).data.get('status', 'active') != 'banned' &&
        get(/databases/$(database)/documents/users/$(request.auth.uid)).data.get('role', 'user') in roles;
    }
```

| Dòng | Giải thích |
|---|---|
| 13 | Nhận danh sách role được phép. |
| 14 | Phải đăng nhập. |
| 15 | Đọc status user; banned không có quyền staff. |
| 16 | Role phải thuộc tập yêu cầu, mặc định user. |
| 17 | Đóng hàm. |

### 6B. Creator không tự xuất bản khi create

Nguồn nguyên văn: [firebase/firestore.rules:104–114](D:/Vifarm_App/firebase/firestore.rules:104). Bảng giải thích từng dòng không rỗng; dòng trống chỉ để trình bày.

```text
      allow create: if isSignedIn() &&
        request.resource.data.authorId == request.auth.uid &&
        request.resource.data.videoId == videoId &&
        request.resource.data.moderationStatus in ['pending', 'pending_review'] &&
        request.resource.data.isPublic == false &&
        request.resource.data.get('mediaState', 'pending_analysis') in ['uploaded', 'pending_analysis'] &&
        request.resource.data.get('analysisStatus', 'queued') == 'queued' &&
        request.resource.data.get('copyrightProtectionStatus', 'none') in ['none', 'pending_approval'] &&
        request.resource.data.get('appealStatus', 'none') == 'none' &&
        request.resource.data.get('activeAppealId', null) == null &&
        request.resource.data.get('copyrightExemptionGranted', false) == false &&
```

| Dòng | Giải thích |
|---|---|
| 104 | Create phải có Auth và thỏa các điều kiện sau. |
| 105 | authorId bằng UID thực. |
| 106 | ID payload bằng ID tài liệu. |
| 107 | Chỉ trạng thái chờ. |
| 108 | Bắt buộc không công khai. |
| 109 | Media mới tải hoặc chờ phân tích. |
| 110 | Phân tích queued, không được tự completed. |
| 111 | Bảo vệ none/pending_approval, không tự protected. |
| 112 | Chưa được tự tạo appeal đã duyệt. |
| 113 | Không đặt activeAppealId trước. |
| 114 | Không tự miễn trừ; khối cấm trường phía sau còn bổ sung điều kiện. |

## 7. MF/iDCF — hiểu tích hợp, không nhận là phần tự xây dựng

**Phân công:** nhóm khác xây dựng và tích hợp. Bạn cần hiểu điểm nối, không nhận nghiên cứu/huấn luyện mô hình là đóng góp cá nhân.

**Online vào:** token, k, model, exclude IDs; mặc định conalign. **Ra:** recommendations, model_requested/model_used, cold-start, fallback_reason. UID lấy từ token trong mode firebase; thiếu token được phục vụ khách ở recommend. App lọc approved/public; timeout/offline/rỗng → null → repository fallback Firestore theo trang. User mới → popularity; model chưa sẵn → conalign/cdr/mf hoặc popularity. **iDCF không nằm TRAINABLE_MODELS**, không nói feed đang chạy iDCF. Comment đầu service nói ConAlign offline nhưng logic có _train_conalign và TRAINABLE_MODELS chứa conalign; ưu tiên code hơn comment.

**MF:** vector user/item, tích vô hướng cộng bias; training mặc định MSE điểm thô. Sigmoid serving đưa score về (0,1), không tự chứng minh xác suất được hiệu chỉnh.

**iDCF offline vào:** exposure và proxy user. ExposureIVAE → mean/std latent cố định → IDCFModel cộng MF với item×latent. Train 10 mẫu, inference mean; chọn checkpoint qua validation rồi test. **Ra:** checkpoint và kết quả đánh giá offline khi bật evaluate_test. Lý do latent: mô hình hóa yếu tố liên quan exposure/feedback theo giả định, không chứng minh loại hết thiên lệch nhân quả. Không chạy train/benchmark lần này.

**Giới hạn:** engine kiểm approved khi filter_rejected bật nhưng chưa kiểm isPublic trong eligible; Flutter lọc thêm không thay kiểm quyền phía API. Endpoint chuyển cờ filter_rejected từ request. Không lấy bảng điểm báo cáo cũ làm kết quả vừa tái chạy.

### File, class và hàm thực tế

- [apps/mobile-flutter/lib/features/video_feed/repositories/video_repository.dart:89–148](D:/Vifarm_App/apps/mobile-flutter/lib/features/video_feed/repositories/video_repository.dart:89) — `VideoRepository.fetchRecommendedVideosPage`.
- [apps/mobile-flutter/lib/features/video_feed/services/recsys_service.dart:275–325](D:/Vifarm_App/apps/mobile-flutter/lib/features/video_feed/services/recsys_service.dart:275) — `RecSysService.getRecommendations`.
- [services/recsys/src/api/app.py:147–154](D:/Vifarm_App/services/recsys/src/api/app.py:147) — endpoint `recommend`.
- [services/recsys/src/api/service.py:34–37](D:/Vifarm_App/services/recsys/src/api/service.py:34) — TRAINABLE_MODELS; [services/recsys/src/api/service.py:276–332](D:/Vifarm_App/services/recsys/src/api/service.py:276) — `RecEngine.resolve_model/recommend`.
- [services/recsys/src/models/mf/matrix_factorization.py:68–102](D:/Vifarm_App/services/recsys/src/models/mf/matrix_factorization.py:68) — `MatrixFactorization.forward/predict_user_all`.
- [services/recsys/src/models/idcf/train_idcf.py:151–194](D:/Vifarm_App/services/recsys/src/models/idcf/train_idcf.py:151) — `fit_idcf_pipeline`; [services/recsys/src/models/idcf/idcf_model.py:16–47](D:/Vifarm_App/services/recsys/src/models/idcf/idcf_model.py:16) — `IDCFModel.forward`.

### Sơ đồ tuần tự

Sơ đồ do AI dựng từ đường gọi tĩnh, không phải log chạy thực tế.

```mermaid
sequenceDiagram
    participant App as Repository và RecSysService
    participant API as API recommend
    participant E as RecEngine
    participant DB as Firestore fallback
    App->>API: token, k, model, exclude IDs
    API->>API: xác định UID
    API->>E: recommend
    E->>E: resolve model, score, rank
    E-->>API: items, model_used, reason
    API-->>App: response
    alt Có item hợp lệ
        App->>App: lọc public và cache
    else Timeout hoặc rỗng
        App->>DB: query approved, cursor, limit
        DB-->>App: trang video
    end
```

### Sơ đồ iDCF offline (khác serving)

```mermaid
sequenceDiagram
    participant D as Dataset
    participant T as fit_idcf_pipeline
    participant V as train_exposure_ivae
    participant I as train_idcf và IDCFModel
    D->>T: exposure, proxy, feedback, validation/test
    T->>V: exposure và proxy user
    V-->>T: mean/std latent
    T->>I: feedback và latent cố định
    I->>I: 10 mẫu, MSE, chọn checkpoint bằng validation
    I-->>T: checkpoint và test nếu bật
    Note over T,I: Không tự đưa iDCF vào API serving
```

### 7A. MF trong code

Nguồn nguyên văn: [services/recsys/src/models/mf/matrix_factorization.py:73–82](D:/Vifarm_App/services/recsys/src/models/mf/matrix_factorization.py:73). Bảng giải thích từng dòng không rỗng; dòng trống chỉ để trình bày.

```python
        p_u = self.user_embedding(user_indices)  # (B, D)
        q_i = self.item_embedding(item_indices)  # (B, D)
        logits = torch.sum(p_u * q_i, dim=-1)    # (B,)

        if self.use_bias:
            b_u = self.user_bias(user_indices).squeeze(-1)
            b_i = self.item_bias(item_indices).squeeze(-1)
            logits = logits + b_u + b_i + self.global_bias

        return logits
```

| Dòng | Giải thích |
|---|---|
| 73 | Tra vector user. |
| 74 | Tra vector item. |
| 75 | Nhân từng chiều rồi cộng thành điểm từng cặp. |
| 77 | Nếu bật bias. |
| 78 | Tra bias user, bỏ chiều 1. |
| 79 | Tra bias item. |
| 80 | Cộng các bias và intercept. |
| 82 | Trả điểm thô; chưa sigmoid ở đây. |

### 7B. iDCF thêm latent

Nguồn nguyên văn: [services/recsys/src/models/idcf/idcf_model.py:33–41](D:/Vifarm_App/services/recsys/src/models/idcf/idcf_model.py:33). Bảng giải thích từng dòng không rỗng; dòng trống chỉ để trình bày.

```python
    def forward(self, users, items, sample=False):
        e = self.item_c(items)
        mean = self.c_mean[users]
        if sample:
            z = mean + self.c_std[users] * torch.randn((self.sample_size, *mean.shape), device=mean.device)
            latent = (e * z).sum(-1).mean(0)
        else:
            latent = (e * mean).sum(-1)
        return self.mf(users, items) + latent
```

| Dòng | Giải thích |
|---|---|
| 33 | Hàm chấm cặp; mặc định không lấy mẫu. |
| 34 | Tra vector item ở không gian latent. |
| 35 | Lấy mean user từ giai đoạn 1. |
| 36 | Nhánh training sample=True. |
| 37 | Sinh Gaussian từ mean/std với số mẫu đã cấu hình. |
| 38 | Chấm từng mẫu và trung bình. |
| 39 | Nhánh suy luận. |
| 40 | Dùng mean trực tiếp để chấm ổn định. |
| 41 | Cộng thành phần latent vào MF. |

## 8. Tối ưu phát video

**Vào:** vị trí trang/feed, app foreground, mute, Data Saver, trạng thái public. **Ra:** controller trang hiện tại, preload trang kế, pause/mute/thu hồi khi cần.

**Cơ chế và lý do:** pool cấu hình 4 controller để giới hạn tài nguyên; preload thường 2, constrained 1, Data Saver 0, giữ 1 trang trước. Init chậm trên 2s giảm preload có cooldown. Generation loại kết quả initialize cũ khi vuốt nhanh; không tự hủy vật lý Future đang chạy. Chỉ active/resumed/visible/không pause/không ad mới phát. Play/pause/volume unawaited nên vẫn cần kiểm chồng âm runtime.

PlaybackUrl ưu tiên, Cloudinary H.264/720p với bitrate mục tiêu; Data Saver 480p. Source URI giữ để hash, raw URL có thể fallback khi bản tối ưu lỗi. Thumbnail hiển thị trước frame đầu. Đây không phải adaptive HLS/DASH, thông số URL không phải bitrate đo được.

Trang đầu 12, trang tiếp 10; metadata TTL 5 phút, context user 3 phút. Resolve deadline 1.6s và recommend timeout 2.2s là giới hạn từng tầng, không phải cam kết first-frame. Cache có callback evict khi phát hiện revoke; không suy ra client offline biết tức thì. ref.read pool ở cache tránh mỗi notify khiến repository/feed tạo lại.

**Giới hạn:** hard cap break nếu không tìm entry thu hồi do pinned/active; dispose bất đồng bộ nên số entry không bằng decoder vật lý ở mọi thời điểm. Chưa đo lại RAM/network/frame/jank. Số R5 chỉ lịch sử, có giới hạn ad boundary; không kết luận hết memory leak trên mọi thiết bị.

### File, class và hàm thực tế

- [apps/mobile-flutter/lib/features/video_feed/services/video_controller_pool.dart:138](D:/Vifarm_App/apps/mobile-flutter/lib/features/video_feed/services/video_controller_pool.dart:138) — `VideoControllerPool`; `updateFeedPosition` 302, `_initializeEntry` 549, `_schedulePreload` 636, `_runNextPreload` 653, `_enforcePoolHardCap` 712, `_enforcePlaybackAndAudioExclusivity` 746.
- [apps/mobile-flutter/lib/features/video_feed/utils/video_media_url.dart:7–70](D:/Vifarm_App/apps/mobile-flutter/lib/features/video_feed/utils/video_media_url.dart:7) — `VideoMediaUrl.isPubliclyPlayable/resolvePlaybackUrl/resolveFallbackPlaybackUrl`.
- [apps/mobile-flutter/lib/features/video_feed/providers/video_provider.dart:77–84](D:/Vifarm_App/apps/mobile-flutter/lib/features/video_feed/providers/video_provider.dart:77) — `feedMetadataCacheProvider` dùng ref.read.
- [apps/mobile-flutter/lib/features/video_feed/constants/video_feed_constants.dart:1–57](D:/Vifarm_App/apps/mobile-flutter/lib/features/video_feed/constants/video_feed_constants.dart:1) — pool/page/timeout/URL.
- [apps/mobile-flutter/lib/features/video_feed/widgets/video_player_widget.dart:47–221](D:/Vifarm_App/apps/mobile-flutter/lib/features/video_feed/widgets/video_player_widget.dart:47) — widget mượn pool, timer, dọn listener.

### Sơ đồ tuần tự

Sơ đồ do AI dựng từ đường gọi tĩnh, không phải log chạy thực tế.

```mermaid
sequenceDiagram
    actor User
    participant Feed as Feed screen
    participant Pool as VideoControllerPool
    participant URL as VideoMediaUrl
    participant C as FeedVideoController
    User->>Feed: vuốt trang
    Feed->>Pool: updateFeedPosition
    Pool->>Pool: tăng generation, thu hồi ngoài cửa sổ
    Pool->>URL: kiểm public, resolve URL
    URL-->>Pool: URL phát
    Pool->>C: initialize
    C-->>Pool: hoàn tất bất đồng bộ
    alt Generation còn phù hợp
        Pool->>C: play active, mute/pause phần còn lại
        Pool->>Pool: preload tuần tự
    else Lỗi thời
        Pool->>C: dispose
    end
    User->>Feed: app background
    Feed->>Pool: setAppResumed(false)
    Pool->>C: pause và mute
```

### 8A. Bỏ initialize lỗi thời

Nguồn nguyên văn: [apps/mobile-flutter/lib/features/video_feed/services/video_controller_pool.dart:563–571](D:/Vifarm_App/apps/mobile-flutter/lib/features/video_feed/services/video_controller_pool.dart:563). Bảng giải thích từng dòng không rỗng; dòng trống chỉ để trình bày.

```dart
      // Cancellation check: if disposed or generation moved out of active window, discard!
      if (entry.isDisposed || !_isGenerationStillRelevant(entry, initGeneration)) {
        totalCancelledInits++;
        if (!entry.isDisposed) {
          _entries.remove(entry.video.videoId);
          _disposeEntry(entry, cancelledInit: false);
        }
        return;
      }
```

| Dòng | Giải thích |
|---|---|
| 563 | Comment nhắc kiểm lại sau await. |
| 564 | Entry dispose hoặc generation hết liên quan thì bỏ. |
| 565 | Tăng bộ đếm init bị bỏ. |
| 566 | Tránh dispose lại entry đã dọn. |
| 567 | Xóa entry khỏi map. |
| 568 | Dọn controller; không tăng lại cancelledInit. |
| 569 | Đóng nhánh chưa dispose. |
| 570 | Dừng, không cho phát entry lỗi thời. |
| 571 | Đóng nhánh stale. |

### 8B. Cache không rebuild theo mọi notify pool

Nguồn nguyên văn: [apps/mobile-flutter/lib/features/video_feed/providers/video_provider.dart:78–85](D:/Vifarm_App/apps/mobile-flutter/lib/features/video_feed/providers/video_provider.dart:78). Bảng giải thích từng dòng không rỗng; dòng trống chỉ để trình bày.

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

| Dòng | Giải thích |
|---|---|
| 78 | Provider cấp cache metadata dùng chung. |
| 79 | read lấy pool mà không theo dõi mọi thay đổi ChangeNotifier. |
| 80 | Tạo cache. |
| 81 | Callback thu hồi video gọi evictVideo. |
| 82 | Đóng constructor. |
| 83 | Dọn cache khi provider dispose. |
| 84 | Trả cache. |
| 85 | Đóng khai báo provider. |

## 9. Nói đúng giới hạn bằng chứng

| Tránh nói | Nên nói |
|---|---|
| AI xác định chủ sở hữu | AI tìm tương đồng, con người xét quyền sử dụng |
| Không match là hợp pháp | Không nguồn vượt ngưỡng trong snapshot đã quét |
| Em tự làm MF/iDCF | Nhóm khác xây dựng/tích hợp; em hiểu hợp đồng với app |
| Upload xong là công khai | Tệp được nhận nhưng video còn chờ duyệt |
| Batch chống mọi tranh chấp | Batch nguyên tử phần ghi; transaction ràng buộc phần đọc trong phạm vi giao dịch |
| Bắt buộc rightsVerified=True | Code hiện cho thiếu trường mặc định có hiệu lực |
| Đã kiểm production hôm nay | Lần này kiểm code/tài liệu, R5 là báo cáo lịch sử |
| Luôn chỉ có 4 decoder | Pool có cap=4, nhưng pinned/dispose bất đồng bộ cần đo runtime |

## 10. Báo cáo cũ và kiểm thử

Nguồn lịch sử: [VF_AI_006_R5_REPORT.md](D:/Vifarm_App/VF_AI_006_R5_REPORT.md), [VIDEO_PERFORMANCE_BASELINE.csv](D:/Vifarm_App/VIDEO_PERFORMANCE_BASELINE.csv), [VIDEO_PERFORMANCE_AFTER.csv](D:/Vifarm_App/VIDEO_PERFORMANCE_AFTER.csv). Chúng ghi deploy/test/số đo trước–sau; **không tính là lượt kiểm thử mới**. Không dùng 30 swipe so 16 swipe để kết luận mức giảm chuẩn hóa mỗi thao tác; không bỏ qua ad boundary ghi trong R5. Không trích điểm benchmark RecSys khi chưa đối chiếu protocol và metadata kết quả.

Test có sẵn để đọc, chưa chạy lần này:

- [test_firebase_adapter.py](D:/Vifarm_App/services/video-fingerprint/tests/test_firebase_adapter.py), [test_worker_contracts.py](D:/Vifarm_App/services/video-fingerprint/tests/test_worker_contracts.py).
- [test_security_rules.py](D:/Vifarm_App/firebase/tests/test_security_rules.py).
- [wp2_wp4_wp8_upload_appeal_test.dart](D:/Vifarm_App/apps/mobile-flutter/test/features/video_upload/wp2_wp4_wp8_upload_appeal_test.dart).
- [video_controller_pool_test.dart](D:/Vifarm_App/apps/mobile-flutter/test/features/video_feed/video_controller_pool_test.dart), [feed_pagination_test.dart](D:/Vifarm_App/apps/mobile-flutter/test/features/video_feed/feed_pagination_test.dart).

## 11. Bàn giao

Bốn tệp trong `D:/Vifarm_App/docs/defense/`: GUIDE giải thích tám luồng; QA có 30 câu; PRACTICE có năm bài và đáp án riêng; QUICK_REFERENCE có mười đoạn ưu tiên. Không sửa code để che giới hạn phát hiện. Kiểm tra tài liệu không phải nghiệm thu sản phẩm. Đợt kiểm tra ngày 07/12/2026 đã đối chiếu 17 trích đoạn nguyên văn và kiểm tra 120 đường dẫn cục bộ cùng số dòng mở đầu nếu có. Cả 1.075 tệp đã được băm trước và sau khi soạn đều giữ nguyên nội dung. Chưa chạy lại kiểm thử sản phẩm.
