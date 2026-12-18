# VF-V2-006 — BÁO CÁO TÍCH HỢP COPYRIGHT V2 VÀO FIREBASE & WORKER

**Dự án:** ViFarm App (`mytiktokclone-f9789`)  
**Nhánh tích hợp:** `feat/copyright-v2-integration` (tách cô lập từ `24df311`, không merge `master`, không chạm RecSys, không deploy production rules khi chưa phê duyệt)  
**Ngày hoàn thành:** `2026-12-18` (Deadline mục tiêu: `21/12/2026`)  
**Thuật toán khóa:** `vf-hybrid-local-v2.0-frozen-rc1` (`SW2s_086_082_floor_035` + `Frame-Peak Top-15 Retrieval`, `configHash: 0f999393581233f14a80b1192c9692d12dcd5535dd102befde37ef7e3b516f90`)

---

## 1. WP0 & WP1 — Đối Soát Liêm Chính Nghiên Cứu & Preflight

Toàn bộ đối soát WP0 (`R01`, `R02`) và Preflight WP1 được lập hồ sơ tại [V2_RESEARCH_INTEGRITY_RECONCILIATION.md](file:///d:/Vifarm_App/V2_RESEARCH_INTEGRITY_RECONCILIATION.md):
- **R01:** Đính chính nhãn Final Benchmark sang `LOCKED_CONFIG_FINAL_TEST_AFTER_DATA_BUGFIX` (rút tuyên bố "single-shot tuyệt đối"), nêu rõ 4 tệp MP4 lệch nhãn đã tái sinh và công khai giới hạn không lưu tách riêng log Lần chạy 1; xác minh thuật toán/ngưỡng không thay đổi.
- **R02:** Bảo toàn nguyên vẹn [V2_FREEZE_CHECKSUMS.sha256](file:///d:/Vifarm_App/V2_FREEZE_CHECKSUMS.sha256), xác minh trực tiếp trọng số DINOv2 local (`88,283,115` bytes, SHA-256 `b938bf1bc15cd2ec0feacfe3a1bb553fe8ea9ca46a7e1d8d00217f29aef60cd9`), xuất tách riêng [V2_POST_R1_CHECKSUMS.sha256](file:///d:/Vifarm_App/V2_POST_R1_CHECKSUMS.sha256) và changelog cho `V2_SOURCE_MANIFEST.csv` & `V2_LEAKAGE_AUDIT.json`.
- **WP1 Preflight:** Xác nhận ADC hoạt động trên `mytiktokclone-f9789` (`videos=23`, `protected_sources=3`, `copyright_moderation_queue=20`, `moderation_audit_logs=4`), tách nhánh `feat/copyright-v2-integration` và giữ nguyên 5 tệp chưa commit có sẵn.

---

## 2. WP2 — Port Thuật Toán Khóa & Kiểm Chứng Parity `100.0%`

- Tách riêng cấu hình V2 vào [v2_config.py](file:///d:/Vifarm_App/services/video-fingerprint/v2_config.py) và mã nguồn so khớp vào [v2_matcher.py](file:///d:/Vifarm_App/services/video-fingerprint/v2_matcher.py) — **0 phụ thuộc vào `research/`**, không phụ thuộc đường dẫn tuyệt đối máy nghiên cứu, đồng thời giữ [config.py](file:///d:/Vifarm_App/services/video-fingerprint/config.py) & [pipeline.py](file:///d:/Vifarm_App/services/video-fingerprint/pipeline.py) V1 bất biến 100%.
- **Kết quả kiểm chứng Parity ([V2_MATCHER_PARITY_RESULTS.csv](file:///d:/Vifarm_App/V2_MATCHER_PARITY_RESULTS.csv)):**
  - Chạy đối chiếu toàn bộ **`86` truy vấn Final Test × `116` nguồn Gallery (`9,976` cặp)** trên cùng feature cache giữa `research/vf_v2_local_matching` + `extended_eval.py` và `services/video-fingerprint/v2_matcher.py`.
  - **Kết quả:** **`86 / 86` truy vấn PASS (`0` sai lệch)**; `GLOBAL_MAX_SCORE_DIFF = 0.0000000000`; `GLOBAL_MAX_TIME_DIFF = 0.0000000000s`; khớp `100%` candidate ID, số đoạn, phương pháp, điểm tương đồng và `algorithmVersion`.

---

## 3. WP3, WP4 & WP6 — Feature Flag, Shadow Mode, Evidence Versioned & Bảo Toàn Auto-Hold

- **Chế độ vận hành ([V2_FEATURE_FLAG_GUIDE.md](file:///d:/Vifarm_App/V2_FEATURE_FLAG_GUIDE.md) & [V2_ROLLBACK_GUIDE.md](file:///d:/Vifarm_App/V2_ROLLBACK_GUIDE.md)):** `V1_ONLY`, `V2_SHADOW` (mặc định kiểm thử), `V2_ASSISTED_REVIEW`; hỗ trợ override trực tiếp qua Firestore `system_config/copyright_worker.processingMode` để rollback về `V1_ONLY` với **0 dòng code**.
- **Cô lập ngoại lệ (Fault Isolation):** Mọi lỗi V2 được chặn trong `try/except` tại [firebase_worker.py](file:///d:/Vifarm_App/services/video-fingerprint/firebase_worker.py), ghi safe error vào `copyright_evidence_v2/{jobId}` và không ảnh hưởng quyết định V1 (đã kiểm chứng ca `T12`).
- **Schema Firestore có version ([V2_FIRESTORE_SCHEMA.md](file:///d:/Vifarm_App/V2_FIRESTORE_SCHEMA.md)):** Collection riêng `copyright_evidence_v2/{jobId}` (liên kết `analysisRequestId`, `videoId`, `assetVersion`, `algorithmVersion`, `configHash`, `processingMode`, `analysisStatus`, `candidateSources[]`, `segments[]`, `processingLatency`, `createdAt`); không lưu embedding 384-D; kiểm tra nguyên tử `assetVersion` & `leaseEpoch` trong Transaction trước khi commit (đã kiểm chứng ca `T09`, `T10`, `T11`).
- **Bảo toàn chính sách Auto-Hold (WP6):** `evaluate_auto_hold()` chỉ kích hoạt `copyright_restricted` cho **Exact SHA-256** đủ mọi điều kiện bảo vệ; V2 tuyệt đối không Auto-Hold theo pHash/DINOv2 (`T02`, `T03`, `T04`, `T05`, `T06`, `T08`).

---

## 4. WP7 & WP8 — Mobile App & Firestore Security Rules

- **WP7 Mobile App (`apps/mobile-flutter/`):** Schema V2 không sửa trường quyết định của `videos/{videoId}`; kiểm tra hồi quy trực tiếp:
  - `flutter analyze --no-pub`: **`0` errors**.
  - `flutter test --no-pub`: **`115 passed, 6 skipped (RecSys env-gated), 0 failed`** (bao gồm `wp2_wp4_wp8_upload_appeal_test.dart`, `T17`, `T18`).
- **WP8 Firestore Security Rules ([firebase/firestore.rules](file:///d:/Vifarm_App/firebase/firestore.rules)):**
  - Thêm quy tắc bảo vệ chặt cho `copyright_evidence_v2/{evidenceId}` (`allow read: if isAdminOrModerator(); allow write: if false;`) và `system_config/{docId}` (`allow read: if isAdminOrModerator(); allow write: if isAdmin();`).
  - Chạy kiểm thử trên **Firebase Emulator thật** (`firebase/tests/test_security_rules.py`): **toàn bộ `7/7` cổng bảo mật V2 mới (`SEC-V2-01`..`SEC-V2-07`) PASS 100%** (`50/52` tổng; 2 ca fail là `SEC-08D` do thay đổi uncommitted siết chặt `isPublic == true` có sẵn từ trước và `SEC-23` của Storage emulator cũ không liên quan V2). **Chưa deploy rules lên production** theo đúng ràng buộc WP8.

---

## 5. WP9 — Ma Trận Kiểm Thử E2E (`T01`–`T18`) & Hiệu Năng Thực Tế

- **Kết quả E2E Matrix ([V2_E2E_TEST_RESULTS.csv](file:///d:/Vifarm_App/V2_E2E_TEST_RESULTS.csv)):** **`18 / 18` PASS (`100%`)** trên Firebase Emulator thật + MP4 thật + Admin Web thực tế + Flutter test suite.
- **Tương thích ngược Worker V1:** `test_worker_contracts.py` (**`9/9` PASS**), `test_firebase_adapter.py` (chạy trên Firestore Emulator thật).
- **Hiệu năng đo thực tế theo từng giai đoạn ([V2_WORKER_PERFORMANCE.csv](file:///d:/Vifarm_App/V2_WORKER_PERFORMANCE.csv), `n = 10` job MP4 thật trên CPU + Firestore Emulator):**
  - `upload_and_seed_ms`: mean `9.1 ms` | `worker_queue_delay_ms`: mean `26.4 ms`
  - `download_ms`: mean `24.2 ms` | **`feature_extraction_ms` (1 FPS DINOv2+pHash): mean `2,479.6 ms`**
  - **`candidate_retrieval_ms` (Frame-Peak Top-15): mean `3.94 ms`**
  - **`matching_ms` (V2 Local-Global): mean `44.48 ms`** | **`localization_ms`: mean `2.01 ms`**
  - `firestore_rw_ms`: mean `43.0 ms`
  - **Tổng thời gian phân tích (`total_analysis_ms`):** **`P50 = 2,101.8 ms`**, **`P95 = 4,051.5 ms`** (chi phí V2 retrieval+matching+localization chỉ `< 2.5%` tổng thời gian!)
  - **Peak Process RSS (64-bit Win32 `K32GetProcessMemoryInfo`):** **`495.89 MB`**.

---

## 6. WP10 — Shadow Evaluation Trên Video Nông Nghiệp Đa Dạng

Nguồn thực đo trực tiếp tại [V2_SHADOW_EVALUATION.csv](file:///d:/Vifarm_App/V2_SHADOW_EVALUATION.csv) (`20` video nông nghiệp thật trên đa chủ đề: cà phê, gà, chè, dê, ong mật, cánh đồng nông nghiệp, tưới nhỏ giọt, lò gạch Việt Nam, lúa gạo, dâu tây; đối chiếu trên `114` nguồn gồm `100` Gallery v1.0 + `14` nguồn nông nghiệp unseen):
- **V1/V2 Disagreements:** `10 / 20` ca (9 ca V2 phát hiện đúng đoạn chèn ngắn / đa nguồn / crop cục bộ mà V1 bỏ sót; 1 ca `sh_agri_12` V2 loại sạch dương tính giả `194583323` của V1 pHash-only nhờ sanity floor `0.35`).
- **False Positive trên nhóm âm tính nông nghiệp hoàn toàn mới (`5` nguồn độc lập):** **`0 / 5` (`0.0%`)**.
- **Đoạn bị bỏ sót:** `1 / 15` ca dương (`sh_agri_02`, video dọc `110895519` ghép viền đen pillarbox — hạn chế đã biết `letterbox_portrait_sensitivity`).
- **Latency & RAM:** Extraction `1.06–6.28s` tùy độ dài video (`10–45s`), V2 Retrieval `3.0–18.9 ms`, V2 Matching `32.1–53.1 ms`, Peak RSS `480.4 MB`; xác minh rollback `V1_ONLY` hoạt động tức thì.
- **Khuyến nghị vận hành:** Duy trì mặc định **`V2_SHADOW`** (hoặc **`V2_ASSISTED_REVIEW`** sau khi đội ngũ duyệt quy trình) và tiếp tục thu thập thêm mẫu thực tế trên production trước khi mở rộng thêm.

---

## 7. Hướng Dẫn Chạy Worker V2 & Demo

```powershell
# 1. Kiểm tra sức khỏe Firebase + Trọng số DINOv2 + Gallery
& "D:\ViFarm-Research\VF-AI-001\.venv\Scripts\python.exe" services/video-fingerprint/video_fingerprint_worker.py firebase-doctor --mode V2_SHADOW

# 2. Chạy Firebase Copyright Worker ở chế độ V2_SHADOW (mặc định an toàn)
& "D:\ViFarm-Research\VF-AI-001\.venv\Scripts\python.exe" services/video-fingerprint/video_fingerprint_worker.py firebase-worker --mode V2_SHADOW

# 3. Rollback tức thì về V1_ONLY (hoặc đổi qua Admin Web -> system_config/copyright_worker)
& "D:\ViFarm-Research\VF-AI-001\.venv\Scripts\python.exe" services/video-fingerprint/video_fingerprint_worker.py firebase-worker --mode V1_ONLY
```
