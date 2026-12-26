# VF-V2-001 — BÁO CÁO KHÔI PHỤC BASELINE & KHỞI TẠO FINAL SPRINT

**Mã tác vụ:** `VF-V2-001 — Baseline Recovery & Final Sprint Initialization`  
**Dự án:** ViFarm App (`https://github.com/2212426-create/Vifarm_App`)  
**Ngày thực hiện:** `2026-12-18` (Asia/Saigon)  
**Trạng thái tái lập Baseline V1:** **`FULL_EXACT_REPRODUCTION`** *(tái lập trực tiếp 100% từ MP4 gốc + trọng số DINOv2 khóa + mã nguồn V1 không sửa đổi; khớp tuyệt đối `0.0` sai số điểm trên `10.300` cặp và khớp `TP=74, FP=9, FN=25, TN=8192` trên `8.300` cặp Stress Test)*.

---

## 1. WP1 — Kiểm kê hiện trạng hệ thống

### 1.1. Trạng thái Git, Branches, Tags và Pull Requests
- **HEAD hiện tại:** `24df31145915f47045561b0c44c0980c41aeb9fb` (`2026-12-05 11:52:01 +0700`) — `docs(vf-ai-006-r5): add regression test, baseline/after perf CSVs, appeal flow, and final report`
- **Nhánh đang checkout:** `feat/copyright-firebase-integration` (đồng bộ với `origin/feat/copyright-firebase-integration`)
- **Các nhánh liên quan:**
  - `origin/master`: `1b6c583efc876bca4da4321e6089a10ff900ff4c` (`Merge pull request #25 from 2212426-create/feat/agri-recsys`)
  - `master` (local): `65e37a131e9479da092562fe60c0040451b71130` (chưa pull/merge `origin/master` — **không tự ý merge** theo ràng buộc)
  - `feat/vf-ai-004` (`origin/feat/vf-ai-004`): `3da6ad9f9bd2bef7a3e47d6755b7f02010b210e2` (Local Demo Release Candidate v1.0)
  - `origin/copyright-validation`: `9375c45799de0e5606386550c94e01fe72dde994` (`fix(copyright): enforce moderation before publishing videos`)
  - `swarm-flutter-upload-e3d5bf7a`: `ab07f1fbc9518ec4001991d8fdd5c6e95bf26848`
- **Release Tag:** `vifarm-copyright-demo-v1.0` -> trỏ về commit `3da6ad9f9bd2bef7a3e47d6755b7f02010b210e2` (`2026-12-05 02:33:20 +0700`).
- **Pull Requests liên quan trên GitHub (`2212426-create/Vifarm_App`):**
  - PR `#26` (`closed`): `feat(copyright): integrate Copyright AI into ViFarm Firebase, Flutter & Admin Web (VF-AI-006-R1)`
  - PR `#12` (`closed`): `Copyright validation` (nhánh `copyright-validation`)
  - PR `#25`, `#27`, `#28`, `#29` (`closed`): các PR RecSys và upload/mobile cập nhật gần nhất.
- **Thay đổi chưa commit có sẵn trước tác vụ `VF-V2-001` (giữ nguyên, không tự ý hoàn tác hay deploy):**
  - `apps/mobile-flutter/lib/features/video_feed/repositories/video_repository.dart` (bổ sung `.where('isPublic', isEqualTo: true)` ngày `2026-12-08`)
  - `firebase/firestore.rules` (điều chỉnh `resource.data.isPublic == true` và `profiles/{userId}` owner write ngày `2026-12-08`)
  - 3 file generated plugin registrant Flutter (`macos/Flutter/GeneratedPluginRegistrant.swift`, `windows/flutter/generated_plugin_registrant.cc`, `windows/flutter/generated_plugins.cmake`).
  - Các tài liệu bảo vệ/slide untracked ở root (`DEFENSE_*.md/docx`, `docs/defense/`, `HANDOFF_VF_AI_006_R5.md`, `SLIDE_SUMMARY_2_SLIDES.md`).

### 1.2. Phiên bản APK hiện có
| Tệp APK | Thời gian build | Kích thước | SHA-256 | Ghi chú |
|---|---|---:|---|---|
| [app-release.apk](file:///d:/Vifarm_App/apps/mobile-flutter/build/app/outputs/flutter-apk/app-release.apk) | `2026-12-08 17:46:32` | `69.76 MB` (`69,756,410` B) | `b6309a39d6b9d712a9d8e76732730cf628fe6891c29f9326fcf85fde973af7ba` | **Bản APK mới nhất** (Release, `versionName=1.0.0`, `applicationId=com.example.toptop_flutter`, build từ HEAD `24df311` + bản sửa `isPublic` feed). |
| [app-profile.apk](file:///d:/Vifarm_App/apps/mobile-flutter/build/app/outputs/flutter-apk/app-profile.apk) | `2026-12-05 11:33:38` | `126.53 MB` (`126,525,311` B) | `8caf248b5ae1dcb6219be57fb8c202c01e252c9c1d01933c28208cc98e5ade68` | Bản Profile đo hiệu năng `VF-AI-006-R5`. |
| [app-debug.apk](file:///d:/Vifarm_App/apps/mobile-flutter/build/app/outputs/flutter-apk/app-debug.apk) | `2026-12-05 11:27:47` | `203.61 MB` (`203,610,572` B) | `b8164e7ab0685d4e12c2cae240c39d7fcee0ae39b39a00e8421a330049d87702` | Bản Debug `VF-AI-006-R5`. |
| [vifarm_local.apk](file:///d:/Vifarm_App/vifarm_local.apk) | `2026-11-07 23:55:38` | `176.82 MB` (`176,820,480` B) | `3db0f177dc24e07a5db880836afc9466a539ab6e102ae46a9296ca20ac0457ad` | Bản APK cũ trước khi tích hợp Copyright AI. |

### 1.3. Trạng thái tích hợp Copyright Worker & vị trí mã nguồn V1
- **Vị trí mã nguồn thuật toán V1 (locked):** Thư mục [services/video-fingerprint/](file:///d:/Vifarm_App/services/video-fingerprint/)
  - Cấu hình khóa: [config.py](file:///d:/Vifarm_App/services/video-fingerprint/config.py)
  - Thuật toán trích xuất & đối chiếu V1 (`SHA-256 + pHash-DCT63 + DINOv2 ViT-S/14 + Global Affine Temporal Alignment`): [pipeline.py](file:///d:/Vifarm_App/services/video-fingerprint/pipeline.py)
  - Kho feature blob & SQLite Coordinator (Local Demo Mode): [store.py](file:///d:/Vifarm_App/services/video-fingerprint/store.py), [worker.py](file:///d:/Vifarm_App/services/video-fingerprint/worker.py), [server.py](file:///d:/Vifarm_App/services/video-fingerprint/server.py)
  - Tích hợp Firebase Production (`mytiktokclone-f9789`): [firebase_worker.py](file:///d:/Vifarm_App/services/video-fingerprint/firebase_worker.py), [firebase_adapter.py](file:///d:/Vifarm_App/services/video-fingerprint/firebase_adapter.py), [gallery_indexer.py](file:///d:/Vifarm_App/services/video-fingerprint/gallery_indexer.py)
  - Script benchmark tương thích gốc: [run_demo_and_benchmark.py](file:///d:/Vifarm_App/services/video-fingerprint/run_demo_and_benchmark.py)
- **Kiểm tra sức khỏe hiện tại (`scripts/check_firebase_worker.ps1`):**
  - `Credentials`: `[OK]` Google Cloud ADC (`C:\Users\Phamm\AppData\Roaming\gcloud\application_default_credentials.json`)
  - `DINOv2 Weights`: `[OK]` Verified (`b938bf1bc15cd2ec0feacfe3a1bb553fe8ea9ca46a7e1d8d00217f29aef60cd9`)
  - `Worker Process`: `[WARN] STOPPED` (không có tiến trình daemon đang chạy; heartbeat cuối `2026-12-05T04:40:59.165772Z`; chỉ mục `Gallery=100`, `DynamicProtected=1`).
- **Trạng thái tích hợp toàn stack:** Đã tích hợp đủ 3 lớp (Python Copyright Worker + Firebase Adapter, Flutter Upload/Appeal/Replace UI tại `apps/mobile-flutter/lib/features/video_upload/`, Admin Web Moderation/Appeals/Audit UI tại `apps/admin-web/src/pages/Moderation.tsx`).

### 1.4. Kiểm kê Artifact & Khoảng trống còn thiếu
Chi tiết toàn bộ đường dẫn, dung lượng và SHA-256 được ghi nhận trong [BASELINE_ARTIFACT_MANIFEST.json](file:///d:/Vifarm_App/BASELINE_ARTIFACT_MANIFEST.json).

- **Đã có sẵn & xác minh 100% checksum trên máy local:**
  - Trọng số DINOv2 ViT-S/14 (`dinov2_vits14_pretrain.pth`, `88.26 MB`) & local TorchHub snapshot revision `7764ea0f912e53c92e82eb78a2a1631e92725fc8` tại `D:\ViFarm-Research\vf-data-006\models\`.
  - 5 gói ZIP Dataset v1.0 (`Gallery`, `StressTest`, `OpenSet`, `Research_Results`, `DEMO_KIT`) và `CHECKSUMS.sha256` tại `D:\ViFarm-Research\vf-data-006\`.
  - Bộ giải nén đã xác minh từng file tại `services/video-fingerprint/runtime/datasets/{gallery_v1, stress_v1, openset_v1, demo_kit}`.
  - Cache đặc trưng mức khung hình: `100` nguồn trong `services/video-fingerprint/runtime/blobs/` (`4.30 MB`) và `203` video trong `D:\ViFarm-Research\vf-data-006\cache\` (`35.0 MB`).
  - Lịch sử raw logs & benchmark: `D:\ViFarm-Research\vf-data-006\logs\raw_*_pairs.json`, `EXTENDED_TEST_RESULTS.json`, `FAILURE_CASES.json`, và `services/video-fingerprint/WORKER_BENCHMARK_RESULTS.json` (được giữ nguyên, không ghi đè).
- **Các artifact còn thiếu / khoảng trống ghi nhận trung thực:**
  1. `physical_screen_recording_dataset` (`MISSING`): Chưa có dữ liệu quay màn hình bằng camera vật lý thật (`NOT_RUN`).
  2. `v2_dedicated_validation_localization_split` (`NOT_YET_CREATED`): Chưa tạo tập validation cục bộ tách rời hoàn toàn để chọn siêu tham số cho V2 (bắt buộc tạo trước khi tune ngưỡng V2).
  3. `google_drive_v1_release_zip_upload` (`LOCAL_ONLY`): 5 file ZIP v1.0 chỉ mới ở local (`D:\ViFarm-Research\vf-data-006\`), chưa upload tự động lên Google Drive.
  4. `dataset_inside_git_repository` (`EXTERNAL_LOCAL_STORAGE`): Dataset MP4 và trọng số model nằm ngoài Git; máy khác cần bản sao gói dataset + weights mới tái lập được.
  5. `firebase_copyright_worker_live_process` (`STOPPED_ON_LOCAL_HOST`): Daemon worker đang dừng trên máy local.

---

## 2. WP2 — Khóa Baseline V1 & Kết quả Tái lập Trực tiếp

### 2.1. Cấu hình V1 đã khóa ([BASELINE_CONFIG.json](file:///d:/Vifarm_App/BASELINE_CONFIG.json))
- **Pipeline version:** `vf-hybrid-union-1fps-v1` | **Index version:** `vf-gallery-v1.0-521bfa20896f`
- **Sampling:** `1.0 FPS` (`frame_index = min(round(t * source_fps), frame_count - 1)`)
- **Nhánh A (`exact`):** `SHA-256`, ngưỡng `>= 1.0`
- **Nhánh B (`phash`):** `phash-dct63-v2` (32×32 `INTER_AREA`, bỏ hệ số DC, 63 bit, có `mirrored_hashes`), ngưỡng `>= 0.6825396825396827`
- **Nhánh C (`dinov2`):** `dinov2_vits14` (`revision 7764ea0f...`, `224×224 INTER_AREA`, ImageNet norm, L2 CLS 384-d, **không có** `mirrored` query), ngưỡng `>= 0.7462902665138245`
- **Temporal Alignment:** Global affine $t_{\text{source}} = \text{offset} + \text{speed} \cdot t_{\text{query}}$, `ALIGN_SPEEDS = (0.5, 0.67, 0.8, 1.0, 1.25, 1.5, 2.0)`, `MIN_MATCHED_FRAMES = 3`, `MIN_QUERY_COVERAGE = 0.80`, chia trung bình trên toàn bộ `len(q_times)`.
- **Nguồn gốc khóa ngưỡng:** Đã khóa ngày `2026-12-03` chỉ dựa trên tập validation (`D:\ViFarm-Research\VF-AI-001\FROZEN_SELECTION.md`), không dùng tập test.

### 2.2. Đối chiếu kết quả Tái lập Trực tiếp (18/12/2026) vs Báo cáo lịch sử
Chạy trực tiếp lại bằng mã nguồn V1 nguyên bản (`pipeline.extract_features` trên toàn bộ `103` file MP4 truy vấn + `pipeline.match_pair` trên `100` nguồn gallery + `76` cặp hard-negative = **`10.376` cặp**, thời gian thực thi `384.60s` trên CPU; không ghi đè file benchmark V1 cũ). Toàn bộ dự đoán cấp từng cặp được xuất ra [BASELINE_RAW_PREDICTIONS.csv](file:///d:/Vifarm_App/BASELINE_RAW_PREDICTIONS.csv) (`SHA-256` ghi nhận trong `BASELINE_CONFIG.json`).

| Chỉ số (Stress Test `8.300` cặp — Hybrid Union V1) | Báo cáo lịch sử | Tái lập trực tiếp (`2026-12-18`) | Sai lệch ($\Delta$) | Kết luận |
|---|---:|---:|---:|---|
| **Số cặp đối chiếu** | `8,300` | `8,300` | `0` | **KHỚP TUYỆT ĐỐI** |
| **TP** | `74` | `74` | `0` | **KHỚP TUYỆT ĐỐI** |
| **FP** | `9` | `9` | `0` | **KHỚP TUYỆT ĐỐI** |
| **FN** | `25` | `25` | `0` | **KHỚP TUYỆT ĐỐI** |
| **TN** | `8,192` | `8,192` | `0` | **KHỚP TUYỆT ĐỐI** |
| **Precision** | `89.16%` | `89.1566%` (`74/83`) | `0.0000` | **KHỚP TUYỆT ĐỐI** |
| **Recall** | `74.75%` | `74.7475%` (`74/99`) | `0.0000` | **KHỚP TUYỆT ĐỐI** |
| **F1-score** | `81.32%` | `81.3187%` | `0.0000` | **KHỚP TUYỆT ĐỐI** |

### 2.3. Tổng hợp đủ 4 phương pháp & kiểm tra tính khớp điểm thô (Bit-Exact Parity)

| Phương pháp | Stress `8.300` (`TP / FP / FN / TN`) | Precision | Recall | F1-score | Open-Set `2.000` (FP) | Hard-Neg `76` (FP) | Max $|\Delta\text{score}|$ vs `VF-DATA-006-R1` (`10.300` cặp) |
|---|---|---:|---:|---:|---:|---:|---:|
| **SHA-256 (`exact`)** | `0 / 0 / 99 / 8201` | N/A | `0.00%` | `0.00%` | `0` | `0` | `0.0` |
| **pHash (`phash-dct63-v2`)** | `56 / 9 / 43 / 8192` | `86.15%` | `56.57%` | `68.29%` | `0` | `0` | `0.0` |
| **DINOv2 ViT-S/14** | `63 / 0 / 36 / 8201` | **`100.00%`** | `63.64%` | `77.78%` | `0` | `2` | `0.0` |
| **Hybrid Union V1** | **`74 / 9 / 25 / 8192`** | `89.16%` | **`74.75%`** | **`81.32%`** | **`0` (`0/20` queries)** | `2` | `0.0` |

---

## 3. WP3 — Phân tích sai số có bằng chứng ([FAILURE_ANALYSIS.csv](file:///d:/Vifarm_App/FAILURE_ANALYSIS.csv))

Toàn bộ **`36` trường hợp lỗi của Hybrid V1** (`9` FP + `25` FN trên Stress Test `8.300` cặp, cộng `2` FP trên `76` cặp Hard-Negative) đã được xuất chi tiết từng cặp kèm chẩn đoán khung hình cục bộ trong [FAILURE_ANALYSIS.csv](file:///d:/Vifarm_App/FAILURE_ANALYSIS.csv).

### 3.1. Hiệu năng & Temporal IoU theo từng nhóm biến đổi (`8.300` cặp Stress Test)

| Nhóm biến đổi (`kind`) | Số cặp dương | Hybrid (`TP / FP / FN`) | pHash (`TP / FP / FN`) | DINOv2 (`TP / FP / FN`) | Focal Detected (Hybrid) | DINOv2 `mean tIoU` (TP) | pHash `mean tIoU` (TP) |
|---|---:|---|---|---|---|---:|---:|
| `short_insert` | `22` (`11` focal + `11` nền) | `10 / 0 / 12` | `9 / 0 / 13` | `8 / 0 / 14` | **`0 / 11` (`0.0%`)** | `0.9987` *(chỉ nền)* | `0.9988` *(chỉ nền)* |
| `multi_segment` | `15` | `13 / 0 / 2` | `13 / 0 / 2` | `5 / 0 / 10` | `10 / 10` | `1.0000` *(chỉ 1-src)* | **`0.6920`** |
| `heavy_crop` | `11` | `4 / 1 / 7` | `0 / 1 / 11` | `4 / 0 / 7` | `4 / 11` (`36.4%`) | `0.9995` | `0.0000` |
| `aspect_change` | `11` | `8 / 5 / 3` | `5 / 5 / 6` | `7 / 0 / 4` | `8 / 11` (`72.7%`) | `0.9992` | `0.9993` |
| `mirror_crop` | `10` | `9 / 0 / 1` | `0 / 0 / 10` | `9 / 0 / 1` | `9 / 10` (`90.0%`) | `1.0000` | `0.0000` |
| `reencode` | `10` | `10 / 1 / 0` | `10 / 1 / 0` | `10 / 0 / 0` | `10 / 10` (`100%`) | `0.9997` | `0.9997` |
| `speed_change` | `10` | `10 / 1 / 0` | `9 / 1 / 1` | `10 / 0 / 0` | `10 / 10` (`100%`) | `0.9997` | `0.9997` |
| `watermark` | `10` | `10 / 1 / 0` | `10 / 1 / 0` | `10 / 0 / 0` | `10 / 10` (`100%`) | `0.9997` | `0.9997` |

### 3.2. Phân nhóm 36 ca lỗi theo đúng 8 hạng mục WP3

| # | Nhóm nguyên nhân WP3 | FP | FN | Bằng chứng định lượng trực tiếp |
|---|---|---:|---:|---|
| 1 | **Chèn đoạn sao chép ngắn** | `0` | **`12`** | `11/11` đoạn chèn ngắn (`2.0s–4.5s`) bị bỏ sót 100% dù **max frame DINOv2 bên trong đoạn chèn đạt `0.9189–0.9965`**; cộng `1` ca nền `161087167` bị cắt đôi lệch pha bởi đoạn chèn 2s (`b06_19409755_161087167_insert2s`). |
| 2 | **Ghép nhiều nguồn** | `0` | **`2`** | `s_170025886_15850315_multi_2src` (ref `15850315`) và `s_18663049_123585137_multi_2src` (ref `123585137`): đoạn sao chép `[6s, 12s]` có **mean DINOv2 cục bộ `0.9863` và `0.9902`**, nhưng V1 chia cho cả `12s` nên tụt xuống `0.5139` và `0.5967`. Ngoài ra DINOv2 đơn nhánh trượt tới `10/15` cặp `multi_segment`. |
| 3 | **Crop mạnh** | `1` | **`7`** | Crop `40%` phá hủy hoàn toàn `pHash` (`0/11`), kéo DINOv2 CLS xuống `0.5063–0.6747` (`< 0.7463`). Ca FP `b06_49374604_crop40` vs `98197543` do `pHash=0.6984` nhưng `DINOv2=0.0000`. |
| 4 | **Lật ngang** | `0` | **`1`** | `s_147697554_mirror_crop` (`DINOv2=0.7283`, thiếu `0.018` so với `0.7463`, `pHash=0.5450`): DINOv2 V1 không tính embedding cho khung hình lật ngang như pHash. |
| 5 | **Nén và chuyển mã** | `1` | `0` | Hybrid đạt `10/10` Recall (`0` FN); `1` FP (`s_15850315_reencode` vs `98197543`, `pHash=0.6871`, `DINOv2=0.1625`). |
| 6 | **Thay đổi tốc độ** | `1` | `0` | Hybrid đạt `10/10` Recall (`0` FN; ghi chú riêng nhánh đơn `pHash` trượt `1` ca `s_191943030_speed` vì `1.35x` nằm giữa `1.25x` và `1.5x`, được DINOv2 cứu với `0.9312`); `1` FP (`s_15850315_speed` vs `98197543`, `pHash=0.6999`, `DINOv2=0.1573`). |
| 7 | **Video khác nguồn nhưng tương đồng về chủ đề** | **`2`** | `0` | Trên `76` cặp Hard-Negative: `51833130` vs `106640528` (`DINOv2=0.8021`, `pHash=0.6226`) và `51833130` vs `new_45479793` (`DINOv2=0.7757`, `pHash=0.6120`) — đều là cảnh flycam máy gặt Claas khác nguồn. |
| 8 | **Các nguyên nhân khác có bằng chứng** | **`6`** | **`3`** | **`aspect_change` (viền đen letterbox/pillarbox):** gây **`5` FP pHash** (`DINOv2 = 0.0439–0.2572`) và **`3` FN** (`b06_49374604`, `106640528`, `15377270` `portrait_border`). **`watermark`:** `1` FP pHash vs `98197543` (`pHash=0.6848`, `DINOv2=0.1396`). |

### 3.3. Chứng minh trực tiếp hạn chế Global Coverage `80%`
Kiểm tra trực tiếp mã nguồn [pipeline.py](file:///d:/Vifarm_App/services/video-fingerprint/pipeline.py#L387-L388) và ma trận tương đồng khung hình cho thấy hai lỗi thiết kế nối tiếp nhau đối với sao chép cục bộ:
1. **Ràng buộc `counts < 0.80 * q_len`** loại bỏ mọi giả thuyết căn chỉnh có độ phủ dưới `80%` chiều dài video truy vấn.
2. **Công thức `means = scores.sum(axis=1) / q_len`** ép chia tổng điểm của đoạn sao chép (ví dụ `3` khung hình với điểm `~0.98`) cho toàn bộ số khung hình của video (ví dụ `16` khung hình -> `~2.94 / 16 ≈ 0.184`), biến một đoạn sao chép gần như nguyên bản thành **False Negative** chắc chắn (`0.184 << 0.7463`).
3. Trên các cặp `multi_segment` (`50%` query), ngay cả khi `pHash` vẫn vượt ngưỡng, khoảng đầu ra của V1 bao trùm toàn video `[0, 12s]` cho đoạn GT `[6, 12s]` -> `tIoU = 0.50`, không đủ năng lực định vị đoạn sao chép cho kiểm duyệt viên.

---

## 4. WP4 — Tóm tắt định hướng nghiên cứu V2

Chi tiết kiến trúc, khảo sát tái sử dụng cache, thuật toán và kế hoạch chống rò rỉ dữ liệu được trình bày đầy đủ tại [V2_TECHNICAL_PROPOSAL.md](file:///d:/Vifarm_App/V2_TECHNICAL_PROPOSAL.md):
- **Tái sử dụng Feature Cache:** `100%` feature cache hiện có (`runtime/blobs` và `D:\ViFarm-Research\vf-data-006\cache`) đã lưu sẵn `times[]`, `hashes[]`, `mirrored_hashes[]`, và `embeddings (N, 384)` theo từng khung hình `1 FPS` -> có thể phát triển và đánh giá ngay các thuật toán cục bộ V2 ở `1 FPS` mà không cần decode lại video hay chạy lại DINOv2.
- **4 trụ cột thuật toán:** (1) Sliding Window, (2) Local Temporal Alignment (Diagonal Clustering / Constrained Local DP), (3) Hybrid Local-Global Matching (kèm DINOv2 sanity floor để loại bỏ `9/9` pHash FP mà không dùng pHash hard-gate), (4) Temporal Localization (Segment Merging + Temporal NMS + đánh giá `tIoU@0.5`/`tIoU@0.7`).
- **Schema chuẩn V2:** Chuẩn hóa đủ 8 trường bắt buộc (`reference_video_id`, `query_start`, `query_end`, `reference_start`, `reference_end`, `similarity_score`, `method`, `model_version`).

---

## 5. WP5 — Chuẩn bị phần lập trình cá nhân sinh viên

Đã tạo thư mục bài tập nghiên cứu độc lập tại [research/vf_v2_practice/](file:///d:/Vifarm_App/research/vf_v2_practice/) cùng tài liệu hướng dẫn [PERSONAL_PRACTICE_GUIDE.md](file:///d:/Vifarm_App/PERSONAL_PRACTICE_GUIDE.md):
- **Khung bài tập (không viết lời giải):** [student_tasks.py](file:///d:/Vifarm_App/research/vf_v2_practice/student_tasks.py) định nghĩa chữ ký, đặc tả toán học, điều kiện biên và `# TODO` cho 2 hàm `compute_temporal_iou` và `sliding_window_best_match` (đều ném `NotImplementedError`).
- **Dữ liệu đầu vào mẫu & Expected Outputs (đã kiểm chứng toán học 100%):**
  - [temporal_iou_samples.json](file:///d:/Vifarm_App/research/vf_v2_practice/sample_data/temporal_iou_samples.json) (`8` ca hợp lệ + `2` ca báo lỗi `ValueError`)
  - [sliding_window_samples.json](file:///d:/Vifarm_App/research/vf_v2_practice/sample_data/sliding_window_samples.json) (`5` ma trận mẫu gồm short insert 3s, stride=2, speed=2x, âm tính dưới ngưỡng, query ngắn hơn cửa sổ)
- **Bộ Unit Test tự động:** [test_temporal_iou.py](file:///d:/Vifarm_App/research/vf_v2_practice/tests/test_temporal_iou.py) và [test_sliding_window.py](file:///d:/Vifarm_App/research/vf_v2_practice/tests/test_sliding_window.py). Đã kiểm thử `unittest discover` xác nhận nạp test không lỗi cú pháp và chỉ dừng tại `NotImplementedError` đúng kỳ vọng.

---

## 6. Phân định đóng góp & Kiểm tra tuân thủ ràng buộc

### 6.1. Phân định rõ đóng góp Sinh viên vs Agent
| Hạng mục | Đóng góp của Agent | Đóng góp của Sinh viên |
|---|---|---|
| **WP1–WP2 (Kiểm kê & Tái lập V1)** | Thực thi kiểm kê Git/APK/Worker, kiểm tra checksum SHA-256, chạy lại trực tiếp benchmark `10.376` cặp không ghi đè V1, xuất `BASELINE_CONFIG.json`, `BASELINE_ARTIFACT_MANIFEST.json`, `BASELINE_RAW_PREDICTIONS.csv`. | Rà soát, đối chiếu hiện trạng nhánh/APK/dữ liệu trên máy local và xác nhận phạm vi Final Sprint. |
| **WP3 (Phân tích sai số)** | Trích xuất tự động `36` ca FP/FN + đo cục bộ bên trong cửa sổ GT & `tIoU`, tổng hợp `FAILURE_ANALYSIS.csv`. | Đọc phân tích định tính các ca lỗi (đặc biệt `short_insert`, `multi_segment`, `hard_negative`) để chuẩn bị lập luận bảo vệ. |
| **WP4 (Đề xuất V2)** | Khảo sát cấu trúc cache hiện có, viết đề xuất kiến trúc & schema chuẩn tại `V2_TECHNICAL_PROPOSAL.md`. | Phê duyệt phương án và tham gia lựa chọn thí nghiệm ưu tiên cho Sprint `18/12–24/12`. |
| **WP5 (Lập trình cá nhân)** | Tạo khung bài tập (`student_tasks.py` chưa có lời giải), dữ liệu mẫu, expected outputs, unit tests và `PERSONAL_PRACTICE_GUIDE.md`. | **Tự lập trình hoàn chỉnh** `compute_temporal_iou` và `sliding_window_best_match`, tự chạy unit test, tự sửa lỗi và tự trả lời các câu hỏi bảo vệ. |

### 6.2. Checklist tuân thủ 9 ràng buộc (Section 9)
- [x] Không phá vỡ bản ứng dụng hiện tại (không sửa code Flutter/Admin Web/Worker V1).
- [x] Không tự ý merge `master`.
- [x] Không deploy Firebase Rules mới trong task này.
- [x] Không thay đổi dữ liệu production.
- [x] Không phát sinh chi phí mới (chạy 100% CPU local).
- [x] Không ghi đè benchmark V1 (`WORKER_BENCHMARK_RESULTS.json`, `EXTENDED_TEST_RESULTS.json`, `logs/benchmark_compat.log` giữ nguyên timestamp/hash gốc).
- [x] Không sử dụng tập test cuối để lựa chọn threshold (giữ nguyên threshold khóa V1; thiết kế tập validation riêng cho V2).
- [x] Không tuyên bố kết quả chưa thực nghiệm (mọi số liệu trong báo cáo đều lấy từ tái lập trực tiếp ngày `2026-12-18`; các mẫu WP5 ghi rõ là dữ liệu mẫu phục vụ thực hành).
- [x] Ghi rõ đóng góp của sinh viên và phần Agent thực hiện.
