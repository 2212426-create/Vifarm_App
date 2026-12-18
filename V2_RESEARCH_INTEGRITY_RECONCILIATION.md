# V2 RESEARCH INTEGRITY RECONCILIATION (WP0 — VF-V2-006/007)

**Ngày đối soát:** `2026-12-18`  
**Nhánh tích hợp:** `feat/copyright-v2-integration` (tách từ `24df311`, không sửa thuật toán, không sửa threshold, không chạy lại benchmark).  
**Phạm vi:** Giải quyết trung thực 2 finding kiểm toán nghiên cứu (`R01`, `R02`) trước khi tích hợp vào ứng dụng ViFarm, đồng thời lưu hồ sơ Preflight WP1.

---

## 1. Finding R01 — Chuẩn Hóa Thuật Ngữ Final Test (Không Tuyên Bố "Single-Shot Tuyệt Đối")

### 1.1. Sự thật lịch sử thực nghiệm WP7
- Trong phiên `VF-V2-004`, WP7 (`wp7_final_benchmark.py`) đã chạy **2 lần** trên tập `V2_TEST_MANIFEST.json`:
  - **Lần chạy 1 (trước sửa lỗi dữ liệu):** Khi kiểm toán [V2_FINAL_FAILURE_ANALYSIS.csv](file:///d:/Vifarm_App/V2_FINAL_FAILURE_ANALYSIS.csv), phát hiện **4 tệp MP4** thuộc nhóm `held_out_transformation / multi_source` tồn dư trên đĩa từ lần sinh dữ liệu trước khi loại tác giả `André Götzmann`:
    1. `v2_test_h_multi2src_07.mp4`
    2. `v2_test_h_multi3src_08.mp4`
    3. `v2_test_h_multi2src_09.mp4`
    4. `v2_test_h_multi3src_10.mp4`
    Do `wp3_generate_datasets.py` lúc đầu bỏ qua ghi đè khi tệp đích đã tồn tại, 4 tệp MP4 trên chứa khung hình của bộ nguồn cũ thay vì bộ nguồn ghi trong `V2_TEST_MANIFEST.json`.
  - **Hành động sửa lỗi dữ liệu (Data Bugfix):** Bổ sung cơ chế kiểm tra hash công thức FFmpeg (`.recipe.sha256`) vào [wp3_generate_datasets.py](file:///d:/Vifarm_App/research/vf_v2_benchmark/wp3_generate_datasets.py), tái sinh đúng 4 tệp MP4 bị lệch nhãn, trích xuất lại feature cache cho 4 tệp đó, đồng bộ lại SHA-256 trong `V2_TEST_MANIFEST.json` và chạy lại WP7 (**Lần chạy 2**).

### 1.2. Đính chính thuật ngữ & Công khai giới hạn log
1. **Rút lại thuật ngữ "Single-Shot tuyệt đối":** Từ thời điểm này, toàn bộ báo cáo tích hợp và bảo vệ gọi kết quả Final Benchmark là **`LOCKED_CONFIG_FINAL_TEST_AFTER_DATA_BUGFIX`** (đánh giá Final Test với cấu hình đã khóa sau khi sửa lỗi 4 tệp MP4 lệch nhãn), **không tuyên bố "single-shot tuyệt đối"**.
2. **Xác minh bất biến thuật toán & ngưỡng:** Không có bất kỳ tham số, ngưỡng, tốc độ, cửa sổ, hay mã nguồn matcher nào bị thay đổi giữa Lần chạy 1 và Lần chạy 2:
   - `V2_FROZEN_CONFIG.json`: SHA-256 `374cbd4a50091171c23c4e4ca872fcaf5687b41e413f6a62cd2d63d2841cf3e4` (khớp `100%` `V2_FREEZE_CHECKSUMS.sha256`).
   - Toàn bộ 6 mô-đun mã nguồn đánh giá/so khớp (`metrics.py`, `extended_eval.py`, `hybrid_matcher.py`, `sliding_window.py`, `local_alignment.py`, `localization.py`): khớp `100%` `V2_FREEZE_CHECKSUMS.sha256`.
   - Trọng số `dinov2_vits14_pretrain.pth`: khớp `100%` (`b938bf1bc15cd2ec0feacfe3a1bb553fe8ea9ca46a7e1d8d00217f29aef60cd9`).
3. **Công khai trung thực giới hạn lịch sử log:** Các tệp output thô của Lần chạy 1 (`V2_FINAL_PAIR_PREDICTIONS.csv`, `V2_FINAL_METRICS.json`) đã bị ghi đè trực tiếp khi chạy lại WP7 và không có bản sao lưu tách riêng trên đĩa hay trong lịch sử Git (do các artifact nghiên cứu chưa được commit). Giới hạn này được ghi nhận công khai và **không chạy lại thêm bất kỳ lượt Final Benchmark nào** để tránh làm nhiễu bằng chứng.

---

## 2. Finding R02 — Đối Soát Checksum Trước & Sau R1

### 2.1. Giữ nguyên bằng chứng lịch sử & Xác minh trọng số DINOv2 local
- Tệp [V2_FREEZE_CHECKSUMS.sha256](file:///d:/Vifarm_App/V2_FREEZE_CHECKSUMS.sha256) (`47e0ec5862b1af3a03647d4a3086c20844fc0fb006b5de1a95ffe87339f6580d`) được **giữ nguyên bất biến 100%** làm bản ghi lịch sử thời điểm WP6 Freeze (`2026-12-18 22:08:59 +07:00`).
- **Xác minh trực tiếp trọng số DINOv2 trên máy local:**
  - Đường dẫn: `D:\ViFarm-Research\vf-data-006\models\checkpoints\dinov2_vits14_pretrain.pth`
  - Dung lượng: `88,283,115` bytes
  - SHA-256 thực đo: `b938bf1bc15cd2ec0feacfe3a1bb553fe8ea9ca46a7e1d8d00217f29aef60cd9` (**KHỚP 100%** với `V2_FREEZE_CHECKSUMS.sha256` và `services/video-fingerprint/config.py`).
- **12 / 14** mục trong `V2_FREEZE_CHECKSUMS.sha256` khớp bit-exact 100% (bao gồm `V2_FROZEN_CONFIG.json`, `dinov2_vits14_pretrain.pth`, `V2_VAL_MANIFEST.json`, `V2_TEST_MANIFEST.json`, `V2_GROUND_TRUTH.csv`, `V2_VALIDATION_RESULTS.csv`, và cả `6` mô-đun `.py`).

### 2.2. Changelog 2 Artifact Kiểm Toán Thay Đổi Sau `VF-V2-003-R1`
Trong đợt kiểm toán `VF-V2-003-R1` (`wp4_reconcile_r1.py`), chỉ có **2 tệp siêu dữ liệu kiểm toán** được cập nhật (không chạm bất kỳ manifest dữ liệu hay kết quả benchmark nào):

| Artifact | Pre-R1 SHA-256 (lưu trong `V2_FREEZE_CHECKSUMS.sha256`) | Post-R1 SHA-256 (lưu trong `V2_POST_R1_CHECKSUMS.sha256`) | Lý do thay đổi (Changelog R1) | Khôi phục bản pre-R1 |
|---|---|---|---|---|
| [V2_SOURCE_MANIFEST.csv](file:///d:/Vifarm_App/V2_SOURCE_MANIFEST.csv) | `962d95046f1d26a9090a22e92264c4bb7cab12a8d109a041cd728b87a9911df0` | `885d30ef565ef8de14788d9f7ab0d431d661ef62358ea5206006b52cb499832f` | Bổ sung 4 cột đối soát (`normalized_author`, `selected_in_v2_val`, `selected_in_v2_test`, `selected_split`) và sửa nhãn 3 nguồn trùng tác giả Dev (`98197543`, `46927553`, `106642893`, vốn đã bị loại khi chọn query) sang `dev_author_excluded_from_held_out`. | Không có bản sao lưu trên đĩa/Git (file untracked bị ghi đè tại chỗ trong R1); hash pre-R1 được bảo toàn bất biến trong `V2_FREEZE_CHECKSUMS.sha256` & `V2_LEAKAGE_AUDIT.json`. |
| [V2_LEAKAGE_AUDIT.json](file:///d:/Vifarm_App/V2_LEAKAGE_AUDIT.json) | `27a4b84507d3b5e59429651fee1f2dd9ab5733d1e7692f22e9bfa6846f96769b` | `bb7eed818402eada448433347672682b18ca71c6c69c5b0f9bd563800756c860` | Nâng cấp schema kiểm toán R1 (`vf-v2-003-r1-leakage-audit-v2`), bổ sung kiểm tra `normalized_author`, `source_group`, `in_hard_negative_v1`, quét intra-split near-duplicate và cập nhật trạng thái thành `PASS_ZERO_LEAKAGE_WITH_HELD_OUT_DISCLOSURE`. | Không có bản sao lưu trên đĩa/Git (file untracked bị ghi đè tại chỗ trong R1); hash pre-R1 được bảo toàn bất biến trong `V2_FREEZE_CHECKSUMS.sha256`. |

- **Checksum chính thức sau R1:** Đã xuất tách riêng tại [V2_POST_R1_CHECKSUMS.sha256](file:///d:/Vifarm_App/V2_POST_R1_CHECKSUMS.sha256) (gồm cả `V2_SELECTED_SOURCES.csv`, `V2_FINAL_METRICS.json`, `V2_FINAL_PAIR_PREDICTIONS.csv`, `V2_FINAL_SEGMENT_PREDICTIONS.csv`) mà **không sửa `V2_FREEZE_CHECKSUMS.sha256`**.

---

## 3. WP1 — Hồ Sơ Preflight Trước Tích Hợp

| Hạng mục kiểm tra | Trạng thái thực tế đã xác minh |
|---|---|
| **Git HEAD & Branches** | `origin/master` = `1b6c583` (Merge PR #25 `feat/agri-recsys`); `feat/copyright-firebase-integration` = `origin/feat/copyright-firebase-integration` = `research/vf-v2-002` = `24df311`. |
| **PR #26** | Mở sẵn từ `feat/copyright-firebase-integration` → `master` (VF-AI-006-R1..R5). Không chạm `master` hay phần RecSys. |
| **Nhánh tích hợp V2** | Tạo mới **`feat/copyright-v2-integration`** từ `24df311` (cô lập hoàn toàn khỏi `master` và `research/vf-v2-002`). |
| **Thay đổi chưa commit có sẵn** | 5 file (`video_repository.dart`, `firebase/firestore.rules`, 3 file Flutter generated) được bảo toàn nguyên vẹn. |
| **APK Release hiện tại** | `apps/mobile-flutter/build/app/outputs/flutter-apk/app-release.apk` (`69,756,410` bytes, `2026-12-08 17:46`). |
| **Firebase Worker Status** | `services/video-fingerprint/runtime/firebase_worker_status.json`: `status = stopped`, `projectId = mytiktokclone-f9789`, `galleryCount = 100`, `dynamicProtectedCount = 1`, `modelVerified = true`. |
| **ADC & Firestore Live** | `ADC_TOKEN_PRESENT (len=254)`; kết nối thành công `mytiktokclone-f9789` (Spark plan, `storage_available = false`): `videos=23`, `protected_sources=3`, `analysis_requests=5`, `analysis_jobs=1`, `analysis_results=1`, `copyright_moderation_queue=20`, `copyright_appeals=0`, `moderation_audit_logs=4`, `copyright_evidence_v2=0`. |
| **Công cụ local** | Python venv `D:\ViFarm-Research\VF-AI-001\.venv\Scripts\python.exe`, Node `v24.21.0`, Flutter `D:\Tools\flutter\bin\flutter.bat`, Java 21 `D:\java21\jdk-21.0.8+9\bin\java.exe`. |
