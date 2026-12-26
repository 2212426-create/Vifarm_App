# BÁO CÁO NGHIỆM THU VF-AI-003-R1
## Tích hợp Dataset v1.0 & Nghiệm thu Copyright Worker ViFarm

- **Trạng thái nghiệm thu:** **`READY_FOR_FLUTTER_INTEGRATION`**
- **Thời điểm hoàn tất:** `2026-12-04T23:52+07:00` (`2026-12-04T16:52Z`)
- **Repository / Commit / Branch:** `D:\Vifarm_App` — Commit [`65e37a131e9479da092562fe60c0040451b71130`](file:///D:/Vifarm_App/.git/HEAD) (`master`)
- **Môi trường chạy thực nghiệm:** Windows 11, CPU `12th Gen Intel(R) Core(TM) i5-12450H`, RAM `15.71 GB` (CPU-only, chi phí `0`), Python `3.12.15` (`D:\ViFarm-Research\VF-AI-001\.venv\Scripts\python.exe`), `torch==2.15.0+cpu`, `torchvision==0.29.2+cpu`, `opencv-python-headless==5.1.0.95`, `numpy==2.5.5`, SQLite WAL + HTTP `ThreadingHTTPServer`.

---

## 1. Kiểm kê hiện trạng trước khi sửa & Phạm vi triển khai

1. **Hiện trạng phát hiện được trước khi sửa:**
   - [services/video-fingerprint/video_fingerprint_worker.py](file:///D:/Vifarm_App/services/video-fingerprint/video_fingerprint_worker.py): chỉ mới là prototype 115 dòng dùng 5 keyframe % cố định, DCT pHash cũ và hàm `audio_mock_hash = hashlib.sha256(str(file_size))` giả lập; chưa có DINOv2, SHA-256 matching, alignment theo thời gian, Gallery Index, queue/lease/transaction hay HTTP API.
   - Tài liệu thiết kế nền đã đối chiếu đầy đủ: [HANDOFF_TO_WORKER_AGENT.md](file:///D:/ViFarm-Research/vf-data-006/HANDOFF_TO_WORKER_AGENT.md), [DATASET_RELEASE_v1.0.md](file:///D:/ViFarm-Research/vf-data-006/DATASET_RELEASE_v1.0.md), [COPYRIGHT_WORKER_CONTRACT.md](file:///D:/ViFarm-Research/VF-AI-002/COPYRIGHT_WORKER_CONTRACT.md), [VF-AI-002_REPORT.md](file:///D:/ViFarm-Research/VF-AI-002/VF-AI-002_REPORT.md).
   - Mã Flutter/Admin hiện tại (`apps/mobile-flutter/lib/features/video_upload/providers/upload_provider.dart`, `upload_repository.dart`, `apps/admin-web/src/pages/Moderation.tsx`, `firebase/firestore.rules`) vẫn thuộc luồng cũ và chưa có thư mục Firebase Emulator (`java`/CLI không cài trên máy).
2. **Phạm vi chỉnh sửa (giữ nguyên toàn bộ code Flutter, Admin Web, RecSys và Firestore Rules production theo nguyên tắc không đè việc Agent khác):**
   - Toàn bộ phần bổ sung được hoàn thiện gọn trong [services/video-fingerprint/](file:///D:/Vifarm_App/services/video-fingerprint/) — nâng cấp `video_fingerprint_worker.py` (gỡ bỏ hoàn toàn `audio_mock_hash`) và bổ sung các module đồng bộ pipeline khóa, Coordinator SQLite ACID, Private Blob Store, Gallery Indexer, HTTP API và test thật.

### Danh sách file đã tạo / sửa trong `services/video-fingerprint/`

| File | Vai trò |
|---|---|
| [config.py](file:///D:/Vifarm_App/services/video-fingerprint/config.py) | Khóa phiên bản thuật toán, ngưỡng VF-AI-001/002, SHA weights, giới hạn lease/retry/media |
| [pipeline.py](file:///D:/Vifarm_App/services/video-fingerprint/pipeline.py) | Nạp offline DINOv2 ViT-S/14 (fail-closed nếu sai SHA), decode 1 FPS, `phash-dct63-v2`, affine matcher `>=80%`/`>=3f`, Hybrid Union không dùng pHash gate |
| [store.py](file:///D:/Vifarm_App/services/video-fingerprint/store.py) | SQLite WAL `BEGIN IMMEDIATE` Coordinator (`videos`, `public_videos`, `gallery_index`, `analysis_jobs`, `analysis_results`, `copyright_moderation_queue`, `audit_logs`, `staged_blobs`) + `PrivateBlobStore` |
| [worker.py](file:///D:/Vifarm_App/services/video-fingerprint/worker.py) | CPU Worker thật: preload model, claim lease, heartbeat nền, kiểm SHA/media limit, ghi private blob, đối chiếu Gallery, commit nguyên tử |
| [server.py](file:///D:/Vifarm_App/services/video-fingerprint/server.py) | HTTP JSON API kiểm soát quyền theo Actor (`client` / `worker` / `admin`/`moderator`), chặn đọc blob & tự duyệt, cô lập `feed/public` |
| [gallery_indexer.py](file:///D:/Vifarm_App/services/video-fingerprint/gallery_indexer.py) | Giải nén kiểm checksum `ViFarm_Dataset_v1.0_Gallery.zip`, index 100 nguồn, test idempotent 2 vòng, xuất `GALLERY_INDEX_REPORT.json` |
| [video_fingerprint_worker.py](file:///D:/Vifarm_App/services/video-fingerprint/video_fingerprint_worker.py) | CLI chính (`index-gallery`, `serve`, `worker`, `inspect-video`), giữ helper tương thích & xóa `audio_mock_hash` |
| [tests/test_worker_contracts.py](file:///D:/Vifarm_App/services/video-fingerprint/tests/test_worker_contracts.py) | 8 test case E2E/concurrency/error dùng 100% file MP4 thật (0 mock) |
| [run_demo_and_benchmark.py](file:///D:/Vifarm_App/services/video-fingerprint/run_demo_and_benchmark.py) | Runner chạy 7 ca Demo Kit qua Worker+HTTP & đối chiếu benchmark 103 truy vấn + 76 cặp Hard-Negative |
| [requirements.txt](file:///D:/Vifarm_App/services/video-fingerprint/requirements.txt) & [.gitignore](file:///D:/Vifarm_App/services/video-fingerprint/.gitignore) | Khai báo dependency CPU-only & ignore `runtime/` (`*.db`, blobs, unpacked MP4) khỏi Git |

---

## 2. Nghiệm thu A — Xây dựng & Kiểm định Gallery Index (100 nguồn)

Bằng chứng chi tiết: [GALLERY_INDEX_REPORT.json](file:///D:/Vifarm_App/services/video-fingerprint/GALLERY_INDEX_REPORT.json) và [logs/gallery_index.log](file:///D:/Vifarm_App/services/video-fingerprint/logs/gallery_index.log).

- **Xác minh đầu vào trước khi nạp:** `CHECKSUMS.sha256` tại `D:\ViFarm-Research\vf-data-006\` PASS (`QA VERIFICATION PASS: 5 groups; 81 checksums verified`). Toàn bộ 100 MP4 trong `ViFarm_Dataset_v1.0_Gallery.zip` (`SHA-256: 317db53eead25ca2ba96c581a548b0bb7ff277653572142e3bdc850bbb6b38b5`) khớp checksum từng file.
- **Phiên bản khóa:** `index_version = vf-gallery-v1.0-521bfa20896f`, `pipeline_version = vf-hybrid-union-1fps-v1`, `phash-dct63-v2`, DINOv2 ViT-S/14 revision `7764ea0f912e53c92e82eb78a2a1631e92725fc8`, weights SHA-256 `b938bf1bc15cd2ec0feacfe3a1bb553fe8ea9ca46a7e1d8d00217f29aef60cd9`.
- **Kết quả nạp:** **`100 / 100` nguồn thành công (`0` thất bại)** — `50` `agriculture` + `50` `non_agriculture`. Xác minh **`0` nguồn Open-Set** và **`0` biến thể Stress Test** lọt vào `gallery_index`. *(Lưu ý chính sách: 10/100 nguồn Gallery có thời lượng `60.48s–82.08s`, nên `gallery_ingestion` dùng trần `90.0s` để giữ đủ 100/100 nguồn không cắt clip; luồng user upload giữ trần `60.0s` và từ chối minh bạch bằng `MEDIA_LIMIT_EXCEEDED`.)*
- **Idempotency (chạy lại index 2 lần):** Pass 1 `inserted = 100`, Pass 2 `inserted = 0`, `updated = 100`, tổng số bản ghi sau Pass 1 và Pass 2 đều là **`100`** (`duplicate_rows_detected = 0`).
- **Dung lượng & hiệu năng:** `308.879 MiB` MP4 gốc (`2,650` sampled frames ở 1 FPS) → chỉ chiếm **`4.031 MiB`** Private Feature Blobs (`144,109` bytes pHash JSON + `4,083,200` bytes DINOv2 float32 `.npy`) + `208,896` bytes SQLite DB. Thời gian nạp model `0.6499s`; tổng thời gian index 100 video là `465.17s` (`mean = 4.6507s/video`, `p95 = 11.253s/video`).

---

## 3. Nghiệm thu B — Luồng E2E thực tế & Bộ Kiểm Thử Hợp Đồng (`8 / 8 PASS`)

Chạy thật qua `python -m unittest -v tests/test_worker_contracts.py` (89.231s — `OK`, 0 lỗi, 0 skip). Log: [logs/contract_tests.log](file:///D:/Vifarm_App/services/video-fingerprint/logs/contract_tests.log).

| Test Case | Kịch bản kiểm chứng trên MP4 thật & SQLite/HTTP | Kết quả |
|---|---|---|
| `test_01_idempotency_and_reconciliation` | Gửi lặp `upload_complete` giữ nguyên `job_id`; `reconcile_missing_jobs()` khôi phục job bị thiếu mà không trùng | **PASS** |
| `test_02_concurrent_claim_and_stale_worker_lease_lost` | 2 luồng `worker-A`/`worker-B` đua claim chỉ `1` thắng; hết lease chuyển giao cho worker mới; `heartbeat` & `commit_success` trễ từ worker cũ bị từ chối `LEASE_LOST` | **PASS** |
| `test_03_asset_version_and_analysis_generation_rejection` | Thay file (`assetVersion` 1→2), tăng `analysisGeneration` (1→2) và `soft_delete_video` giữa claim–commit → từ chối `ASSET_VERSION_STALE`, `ANALYSIS_SUPERSEDED`, `ASSET_NOT_FOUND` | **PASS** |
| `test_04_crash_before_and_after_commit_recovery` | Worker crash trước commit (ghi `staged_blobs`, `analysis_results=0`, retry thành công) & crash sau commit trước ack (`idempotentAck=True`, `1` result duy nhất) | **PASS** |
| `test_05_index_stale_self_match_and_duplicate_other_id` | Video `147697554` tự quét loại chính mình (`excludedQueryVideoId=True`); cùng byte ở ID khác khớp `147697554`; thu hồi nguồn trước commit trả `INDEX_STALE` | **PASS** |
| `test_06_http_flow_pending_privacy_role_guards_and_no_autoblock` | HTTP API full flow: `pending_review` không lộ ra `/api/v1/feed/public`; `client` bị `403` trên blobs/jobs/admin; `DEMO_06` hard-negative không bị tự chặn; Admin approve → hiện feed, reject → ẩn | **PASS** |
| `test_07_media_limit_corrupt_sha_mismatch_and_weights_tamper` | Clip `67.6s` vượt trần `60.0s` trả `MEDIA_LIMIT_EXCEEDED` (không cắt ngầm); MP4 hỏng → `INVALID_MEDIA`/`NO_DECODABLE_FRAMES`; lệch SHA → `SHA256_MISMATCH`; sửa weights → `MODEL_VERSION_MISMATCH` | **PASS** |
| `test_08_retry_backoff_and_dead_letter_exhaustion` | Lỗi tạm thời `STORAGE_UNAVAILABLE` backoff `5s/20s/60s`, quá `max_attempts=3` chuyển `dead_letter` + ghi result `failed`/`analysis_unavailable` | **PASS** |

---

## 4. Nghiệm thu C — Chạy 7 ca Demo Kit qua Worker + HTTP Coordinator thật

Bảng đầy đủ: [DEMO_CASE_RESULTS.csv](file:///D:/Vifarm_App/services/video-fingerprint/DEMO_CASE_RESULTS.csv) & JSON từng job: [logs/demo_kit_runs.json](file:///D:/Vifarm_App/services/video-fingerprint/logs/demo_kit_runs.json).

| Demo ID | Query Video ID -> Ref | Job Status / Moderation / Public | Exact / pHash / DINOv2 (Ref) | Candidates trả về | Thực tế (không giấu lỗi) | Time (ms) |
|---|---|---|---|---|---|---:|
| `DEMO_01_EXACT_COPY` | `q_demo_01_exact_copy` -> `147697554` | `completed` / `pending_review` / `0` | `1.0` / `1.0` / `1.0` | `['147697554']` | **PASS_DETECTED** (`exact\|dinov2\|phash`) | 8,911.75 |
| `DEMO_02_REENCODE` | `q_demo_02_reencode` -> `191943030` | `completed` / `pending_review` / `0` | `0.0` / `0.936508` / `0.887431` | `['191943030']` | **PASS_DETECTED** (`dinov2\|phash`) | 3,146.78 |
| `DEMO_03_WATERMARK` | `q_demo_03_watermark` -> `147697554` | `completed` / `pending_review` / `0` | `0.0` / `0.870899` / `0.961382` | `['147697554']` | **PASS_DETECTED** (`dinov2\|phash`) | 4,197.79 |
| `DEMO_04_SPEED_CHANGE` | `q_demo_04_speed_change` -> `191943030` | `completed` / `pending_review` / `0` | `0.0` / `0.636364` / `0.931193` | `['191943030']` | **PASS_DETECTED** (`dinov2` @ speed `1.25x`) | 2,418.67 |
| `DEMO_05_MIRROR_CROP` | `q_demo_05_mirror_crop` -> `191943030` | `completed` / `pending_review` / `0` | `0.0` / `0.539683` / `0.863565` | `['191943030']` | **PASS_DETECTED** (`dinov2`, chứng minh 0 có pHash Gate) | 2,802.91 |
| `DEMO_06_HARD_NEGATIVE_COMBINE` | `q_demo_06_hard_negative_combine` -> `106640528` | `completed` / `pending_review` / `0` | `0.0` / `0.622575` / `0.802105` | `['51833130', '106640528', 'new_45479793']`* | **FP_CANDIDATE_WARNING** (`reviewSignal=candidate_only`, không tự chặn) | 2,355.72 |
| `DEMO_07_SHORT_INSERT_MISSED` | `q_demo_07_short_insert_missed` -> `191943030` (nền `77136104`) | `completed` / `pending_review` / `0` | `0.0` / `0.559524` / `0.218339` | `['77136104']` | **FN_FOCAL_MISSED_BG_DETECTED** (bỏ sót đoạn chèn 3s, gắn `short_insert_not_supported`) | 3,351.11 |

*\*Ghi chú minh bạch cho `DEMO_06`: Vì query được nạp bằng `videoId` mới `q_demo_06_hard_negative_combine` (khác ID `51833130` trong Gallery) nên nhánh Exact khớp thêm `51833130` (`1.0`) và DINOv2 cảnh báo nhầm cả 2 máy gặt độc lập `106640528` (`0.802105`) và `new_45479793` (`0.775724`). Kể cả khi quét dưới ID `51833130` để loại self-match, `106640528` & `new_45479793` vẫn vượt ngưỡng DINOv2.*

---

## 5. Nghiệm thu D — Đối chiếu tương thích Benchmark 103 truy vấn & 76 cặp Hard-Negative

Bằng chứng chi tiết: [WORKER_BENCHMARK_RESULTS.json](file:///D:/Vifarm_App/services/video-fingerprint/WORKER_BENCHMARK_RESULTS.json) và [logs/benchmark_compat.log](file:///D:/Vifarm_App/services/video-fingerprint/logs/benchmark_compat.log).

### 5.1. Khớp tuyệt đối giữa Worker Production Pipeline & Nghiên cứu Offline (`VF-DATA-006-R1`)

Chạy trực tiếp trích xuất mới + so khớp 100 nguồn cho **83 truy vấn Stress (`8.300` cặp)** + **20 truy vấn Open-Set (`2.000` cặp)** = **`10.300` cặp** + **`76` cặp Hard-Negative có hướng**:

| Chỉ số trên 8.300 cặp Stress | Nghiên cứu Offline `VF-DATA-006-R1` | Thực thi qua Worker `VF-AI-003-R1` (Pre & Post Top-K=5) | Sai lệch tối đa |
|---|---:|---:|---:|
| **Hybrid Confusion (`TP/FP/FN/TN`)** | `74 / 9 / 25 / 8192` | **`74 / 9 / 25 / 8192`** | **`0` cặp lệch** |
| **Hybrid Precision / Recall / F1** | `89.16%` / `74.75%` / `81.32%` | **`89.1566%` / `74.7475%` / `81.3187%`** | **`0.0000`** |
| **DINOv2 (`TP/FP/FN/TN`)** | `63 / 0 / 36 / 8201` | **`63 / 0 / 36 / 8201`** | **`0.0` score delta** |
| **pHash (`TP/FP/FN/TN`)** | `56 / 9 / 43 / 8192` | **`56 / 9 / 43 / 8192`** | **`0.0` score delta** |
| **Open-Set False Accept (`20` queries / `2.000` cặp)** | `0 / 20` | **`0 / 20`** (`0` cặp FP) | Khớp 100% |
| **Hard-Negative FP (`76` cặp có hướng)** | `2 / 76` | **`2 / 76`** (`51833130 -> 106640528` `0.8021`; `51833130 -> new_45479793` `0.7757`) | Khớp 100% |

- **Độ chính xác số học:** `max_abs_score_delta_across_10300_pairs = {"exact": 0.0, "phash": 0.0, "dinov2": 0.0}`.
- **Hiệu năng đo được:** Trích xuất `mean = 2,085.6 ms`, `p95 = 3,545.39 ms`; đối chiếu 100 Gallery `mean = 203.46 ms`, `p95 = 284.39 ms`; tổng thời gian quét 103 truy vấn + 76 HN = `237.09s`.

### 5.2. Tách biệt Ranking Recall và Thresholded Detection Recall (Không tự đổi ngưỡng)

- **Thresholded Candidate Detection `Recall@1` / `Recall@5`:** `85.5422%` (`71 / 83` truy vấn có ít nhất 1 nguồn đúng lọt vào danh sách candidate trên ngưỡng ở vị trí #1/#5; `12` ca còn lại là `heavy_crop`, `aspect_change`, `short_insert` nằm dưới ngưỡng khóa).
- **Unfiltered Retrieval Ranking `Recall@1`:** `DINOv2 = 100.00%` (`83 / 83`), `pHash = 69.8795%` (`58 / 83`), và nếu xếp hạng ưu tiên không gate `Exact > DINOv2 > pHash` đạt `100.00%` (`83 / 83`). Production **giữ nguyên threshold gating** khi sinh `candidates` (`71/83` trên ngưỡng; tổng hợp cặp `74/99 TP`) và dùng ưu tiên `Exact > DINOv2 >= thr > pHash-only >= thr` chỉ để xếp thứ tự hiển thị các ứng viên đã vượt ngưỡng.

---

## 6. Lệnh chạy lại kiểm chứng độc lập

Mọi lệnh chạy từ `D:\Vifarm_App\services\video-fingerprint`:

```powershell
# 1. Xác minh bộ dataset nguồn VF-DATA-006 v1.0 (81 checksums)
& "D:\ViFarm-Research\VF-AI-001\.venv\Scripts\python.exe" D:\ViFarm-Research\vf-data-006\scripts\verify_all_deliverables.py

# 2. Tạo / kiểm chứng idempotency Gallery Index 100 nguồn -> GALLERY_INDEX_REPORT.json
& "D:\ViFarm-Research\VF-AI-001\.venv\Scripts\python.exe" gallery_indexer.py

# 3. Chạy 8 Contract Tests E2E trên MP4 thật (idempotency, lease/heartbeat, stale asset, crash recovery, HTTP/public isolation)
& "D:\ViFarm-Research\VF-AI-001\.venv\Scripts\python.exe" -m unittest -v tests/test_worker_contracts.py

# 4. Chạy 7 ca Demo Kit + Benchmark tương thích 103 truy vấn + 76 Hard-Negative -> DEMO_CASE_RESULTS.csv, WORKER_BENCHMARK_RESULTS.json
& "D:\ViFarm-Research\VF-AI-001\.venv\Scripts\python.exe" run_demo_and_benchmark.py

# 5. Khởi chạy Coordinator HTTP Server + Worker nền phục vụ Flutter/Admin local integration
& "D:\ViFarm-Research\VF-AI-001\.venv\Scripts\python.exe" video_fingerprint_worker.py serve --port 8010
& "D:\ViFarm-Research\VF-AI-001\.venv\Scripts\python.exe" video_fingerprint_worker.py worker
```

---

## 7. Tài liệu bàn giao & Các giới hạn / Việc tiếp theo (Flutter & Admin Web)

- Tài liệu hợp đồng đầy đủ cho team Mobile & Web Admin: [HANDOFF_TO_FLUTTER_AGENT.md](file:///D:/Vifarm_App/services/video-fingerprint/HANDOFF_TO_FLUTTER_AGENT.md).
- **Giới hạn ghi nhận trung thực (không sửa dữ liệu hay thuật toán):**
  1. Đoạn chèn ngắn 2–4.5s (`short_insert_not_supported`) vẫn trượt khi alignment đòi `>=80%` query coverage — đã được công bố bắt buộc trong mọi response `limitations`.
  2. Video quay màn hình bằng camera vật lý vẫn ở trạng thái `NOT_RUN`.
  3. Hệ thống local dùng SQLite WAL + HTTP Coordinator thay cho Firebase Emulator do máy hiện chưa cài `java` / `firebase-tools`.
  4. Việc thay code client trong `apps/mobile-flutter` (`upload_provider.dart`, `upload_repository.dart`), tắt auto-approve trong `apps/admin-web/src/pages/Moderation.tsx` và siết `firebase/firestore.rules` thuộc phạm vi task tích hợp tiếp theo của Flutter/Admin Agent sử dụng `HANDOFF_TO_FLUTTER_AGENT.md`.
