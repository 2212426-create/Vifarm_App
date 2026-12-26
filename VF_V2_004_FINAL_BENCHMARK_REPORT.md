# VF-V2-004 — BÁO CÁO FINAL BENCHMARK ĐỘC LẬP (V1 vs V2 FROZEN)

> **NHÃN KẾT QUẢ CHÍNH THỨC: `FINAL_TEST_LOCKED_SINGLE_SHOT`**  
> Cấu hình V2 được lựa chọn **duy nhất trên `V2_VAL_MANIFEST.json`** và khóa mật mã tại [V2_FROZEN_CONFIG.json](file:///d:/Vifarm_App/V2_FROZEN_CONFIG.json) & [V2_FREEZE_CHECKSUMS.sha256](file:///d:/Vifarm_App/V2_FREEZE_CHECKSUMS.sha256) **trước khi chạy Final Test**. Không có bất kỳ siêu tham số hay ngưỡng nào bị chỉnh sửa sau khi xem kết quả Final Test.

**Mã tác vụ:** `VF-V2-003 / VF-V2-004 — Independent Dataset, Validation & Final Benchmark`  
**Ngày thực hiện:** `2026-12-18` (Deadline mục tiêu: `20/12/2026`)  
**Nhánh cô lập:** `research/vf-v2-002` (V1 tại `services/video-fingerprint/` và bài tập sinh viên `research/vf_v2_practice/` giữ nguyên bất biến 100%).  
**Cấu hình khóa:** `SW2s_086_082_floor_035` (`Sliding Window 2s`, `1 FPS`, `frame_floor = 0.82`, `local_score_threshold = 0.86`, `dino_sanity_floor = 0.35`, `Frame-Peak Top-15 Retrieval`, `global_score_hard_gate = False`).

---

## 1. WP1 — Kết quả Kiểm toán Bằng chứng VF-V2-002

Kiểm toán độc lập từ tệp thô tại [wp1_evidence_audit.py](file:///d:/Vifarm_App/research/vf_v2_local_matching/wp1_evidence_audit.py) đạt **`PASS_EXACT_MATCH`** (`0` sai lệch):
- Toàn bộ SHA-256 của `config.py`, `pipeline.py`, trọng số DINOv2 và `BASELINE_RAW_PREDICTIONS.csv` khớp 100%.
- Tính lại trực tiếp từ `V2_DEVELOPMENT_PREDICTIONS.csv` (`10.376` dòng): V1 = `TP=74, FP=9, FN=25, TN=8192 (F1=81.32%)`; V2-C Dev = `TP=87, FP=0, FN=12, TN=8201 (F1=93.55%)`; `74/74` TP V1 bảo toàn; `11/11` focal short insert; `9/9` Stress FP bị loại; `120` đoạn GT hợp lệ; `0` biên âm/lỗi; `13/13` unit tests PASS; bài tập sinh viên tại `research/vf_v2_practice/student_tasks.py` vẫn giữ nguyên `NotImplementedError`.

---

## 2. WP5 & WP6 — Tóm tắt Lựa chọn trên Validation & Khóa Cấu hình

Toàn bộ kết quả 11 ứng viên trên `V2_VAL_MANIFEST.json` (`86` truy vấn × `115` Gallery + `44` cặp Hard-Negative unseen) nằm tại [V2_VALIDATION_RESULTS.csv](file:///d:/Vifarm_App/V2_VALIDATION_RESULTS.csv) và [V2_FROZEN_SELECTION.md](file:///d:/Vifarm_App/V2_FROZEN_SELECTION.md):

| Ứng viên trên Validation (`V2_VAL_MANIFEST.json`) | Pair `TP/FP/FN` | Precision | Recall | F1 (All) | Unseen F1 | Held-Out F1 | `SI 3–10s` | `Loc R@0.5` | `Joint R@0.5` | OS `(q/p)` | HN `(/44)` | `pH-only TP mất` |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `V1_baseline` | `49 / 1 / 67` | `98.00%` | `42.24%` | `59.04%` | `67.92%` | `43.33%` | `0 / 15` | `4.7%` | `4.7%` | `4 / 4` | `0` | `0 / 14` |
| `SW2s_088_085_no_floor` | `93 / 6 / 23` | `93.94%` | `80.17%` | `86.51%` | `97.22%` | `64.79%` | `12 / 15` | `76.4%` | `68.5%` | `4 / 4` | `0` | `0 / 14` |
| **`SW2s_086_082_floor_035` (LOCKED)** | **`93 / 6 / 23`** | **`93.94%`** | **`80.17%`** | **`86.51%`** | **`97.22%`** | **`64.79%`** | **`12 / 15`** | **`78.7%`** | **`74.0%`** | **`0 / 0`** | **`0`** | **`0 / 14`** |
| `SW3s_082_074_floor_035` | `91 / 6 / 25` | `93.81%` | `78.45%` | `85.45%` | `95.04%` | `66.67%` | `13 / 15` | `74.0%` | `67.7%` | `0 / 0` | `0` | `0 / 14` |
| `Diag_floor_035` | `97 / 11 / 19` | `89.81%` | `83.62%` | `86.61%` | `94.59%` | `71.05%` | `13 / 15` | `75.6%` | `66.9%` | `0 / 0` | `0` | `0 / 14` |
| `LocalDP_floor_035` | `96 / 10 / 20` | `90.57%` | `82.76%` | `86.49%` | `94.59%` | `70.27%` | `12 / 15` | `48.0%` | `47.2%` | `0 / 0` | `0` | `0 / 14` |

- **Lý do chọn `SW2s_086_082_floor_035`:** Giảm gần một nửa số FP so với `Diagonal Clustering` (`6` vs `11`, Precision `93.94%` vs `89.81%`), đạt `Unseen F1 = 97.22%` cao nhất, `Joint Localization Recall@0.5 = 74.0%` cao nhất (`+7.1%` so với Diagonal), loại sạch `4/4` Open-Set FP của V1 mà không mất bất kỳ `pHash-only TP` nào (`0/14`).
- **Quyết định `1 FPS` vs `2 FPS` trên Validation (`5` ca `short_insert_2s`):** `2 FPS` tốn `x1.931` thời gian trích xuất (`2.803 ms` vs `1.451 ms`) và `x2.0` dung lượng cache nhưng giữ nguyên Recall `0.80` (`4/5`) so với `1 FPS` (chỉ tăng mean `tIoU` từ `0.64` lên `0.80`) -> **khóa mặc định `1 FPS`**.

---

## 3. WP7 & WP8 — Kết quả Final Benchmark Độc lập (`V2_TEST_MANIFEST.json`)

> **Công khai minh bạch sửa lỗi dữ liệu trước khi chốt số liệu:** Ở lần chạy WP7 đầu tiên, kiểm toán [V2_FINAL_FAILURE_ANALYSIS.csv](file:///d:/Vifarm_App/V2_FINAL_FAILURE_ANALYSIS.csv) phát hiện 4 tệp `v2_test_h_multi*.mp4` cũ trên đĩa không bị ghi đè sau vòng sửa Leakage Gate (loại tác giả `André Götzmann`) nên lệch nhãn nguồn với `V2_TEST_MANIFEST.json`. Đã bổ sung kiểm tra hash công thức FFmpeg (`.recipe.sha256`) trong [wp3_generate_datasets.py](file:///d:/Vifarm_App/research/vf_v2_benchmark/wp3_generate_datasets.py#L86-L100), tái sinh đúng các file MP4 bị lệch nhãn, xác minh lại `PASS_ZERO_LEAKAGE`, đồng bộ hash manifest và chạy lại WP7 **mà KHÔNG thay đổi bất kỳ ngưỡng hay tham số nào của `SW2s_086_082_floor_035`**.

### 3.1. Bảng tách riêng **Unseen-Source** vs **Held-Out Transformation** (`V2_FINAL_METRICS.json`)

| Hệ thống & Chế độ (`eval_regime`) | Pair `TP/FP/FN` *(mẫu số dương)* | Precision | Recall | **F1** | `SI 2s` | `SI 3–10s` | `Multi-Src` | `Multi-Seg` | `Local+Tr` | `Std Tr` | `Exact` | `OS FAR (q / p)` | `HN FP` |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| **`V1 Original` — Unseen-Source** | `32 / 4 / 38` *(70)* | `88.89%` | `45.71%` | `60.38%` | `0/3` | `0/9` | `1/15` | `5/7` | `0/4` | `14/15` | `1/1` | `0/15 (0%)` / `0/1740` | `0/34` |
| **`V2 Frozen (Exh = Ret)` — Unseen-Source** | **`66 / 2 / 4`** *(70)* | **`97.06%`** | **`94.29%`** | **`95.65%`** | **`3/3`** | **`7/9`** *(77.8%)* | **`15/15`** | **`6/7`** | **`3/4`** | **`15/15`** | **`1/1`** | **`0/15 (0%)` / `0/1740`** | **`0/34`** |
| **`V1 Original` — Held-Out Transform** | `23 / 5 / 23` *(46)* | `82.14%` | `50.00%` | `62.16%` | `0/2` | `0/6` | `1/10` | `5/5` | `0/2` | `9/10` | `1/1` | N/A | N/A |
| **`V2 Frozen (Exh = Ret)` — Held-Out Transform** | **`41 / 2 / 5`** *(46)* | **`95.35%`** | **`89.13%`** | **`92.13%`** | **`2/2`** | **`5/6`** *(83.3%)* | **`9/10`** | **`5/5`** | **`2/2`** | **`9/10`** | **`1/1`** | N/A | N/A |
| **`V1 Original` — All Combined** | `55 / 9 / 61` *(116)* | `85.94%` | `47.41%` | `61.11%` | `0/5` | `0/15` | `2/25` | `10/12` | `0/6` | `23/25` | `2/2` | `0/15 (0%)` / `0/1740` | `0/34` |
| **`V2 Frozen (Exh = Ret)` — All Combined** | **`107 / 4 / 9`** *(116)* | **`96.40%`** | **`92.24%`** | **`94.27%`** | **`5/5`** | **`12/15`** *(80.0%)* | **`24/25`** | **`11/12`** | **`5/6`** | **`24/25`** | **`2/2`** | **`0/15 (0%)` / `0/1740`** | **`0/34`** |

- **Bảo toàn Global V1:** `55 / 55` (**`100.0%`**) cặp TP của V1 được bảo toàn hoàn toàn trên cả `V2 Exhaustive` lẫn `V2 Full Retrieval`.
- **Nguồn gốc `4` ca FP còn lại trên Final Test ([V2_FINAL_FAILURE_ANALYSIS.csv](file:///d:/Vifarm_App/V2_FINAL_FAILURE_ANALYSIS.csv)):** Cả **`4/4` ca FP** đều bắt nguồn từ nhánh **V1 Global** (`v2_local_dinov2_score = 0.0` trên cả 4 ca: 2 ca V1 Global DINOv2 `0.773–0.776` và 2 ca V1 Global pHash có DINOv2 `0.362–0.392` ngay trên ngưỡng `0.35`). **Nhánh Local Matching V2 không gây ra bất kỳ FP nào (`0` FP) trên toàn bộ `9.976` cặp Final Test và `34` cặp Hard-Negative!**

### 3.2. Thước đo định vị mở rộng WP8 (Ghép 1-1 nghiêm ngặt, đoạn bỏ sót = `0.0`)

| Chế độ (`V2 Frozen Full Retrieval`) | Mẫu số đoạn GT | `Mean Query tIoU` *(strict / matched)* | `Mean Ref tIoU` *(strict / matched)* | `Query R@0.5` / `R@0.7` | `Joint R@0.5` / `R@0.7` | `Seg P / R / F1 (@q0.5)` | `Unmatched` / `Duplicate` Segs | Query Start/End Err `(s)` | Ref Start/End Err `(s)` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| **Unseen-Source — All GT** | `94` | `0.839` / `0.907` | `0.724` / `0.782` | `89.4%` / `81.9%` | `77.7%` / `68.1%` | `84.0% / 89.4% / 86.6%` | `16` / `10` | `0.47 / 0.13` | `0.76 / 0.50` |
| **Unseen-Source — Local GT** | `78` | `0.814` / `0.895` | `0.688` / `0.756` | **`88.5%`** / `79.5%` | **`74.4%`** / `64.1%` | — | — | `0.44 / 0.15` | `0.73 / 0.56` |
| **Held-Out — All GT** | `60` | `0.787` / `0.908` | `0.688` / `0.794` | `85.0%` / `80.0%` | `75.0%` / `61.7%` | `81.0% / 85.0% / 82.9%` | `12` / `6` | `0.23 / 0.32` | `0.52 / 1.07` |
| **Held-Out — Local GT** | `49` | `0.786` / `0.917` | `0.707` / `0.825` | **`85.7%`** / `79.6%` | **`79.6%`** / `65.3%` | — | — | `0.19 / 0.22` | `0.33 / 0.81` |
| **All Combined — All GT** | `154` | `0.819` / `0.907` | `0.710` / `0.786` | `87.7%` / `81.2%` | `76.6%` / `65.6%` | `82.8% / 87.7% / 85.2%` | `28` / `16` | `0.38 / 0.20` | `0.67 / 0.71` |
| **All Combined — Local GT** | `127` | `0.804` / `0.903` | `0.696` / `0.782` | **`87.4%`** / `79.5%` | **`76.4%`** / `64.6%` | — | — | `0.35 / 0.18` | `0.58 / 0.65` |
| **All Combined — Focal Short-Insert GT** | `20` | `0.737` / `0.867` | `0.673` / `0.791` | **`85.0%`** / `70.0%` | **`70.0%`** / `55.0%` | — | — | `0.29 / 0.24` | `0.47 / 0.71` |

*(So sánh V1 trên cùng `127` đoạn Local GT: V1 chỉ đạt `Query R@0.5 = 6.3%` và `Joint R@0.5 = 4.7%` -> V2 cải thiện **`+81.1%`** Query Localization Recall và **`+71.7%`** Joint Localization Recall!)*

### 3.3. Kiểm chứng Full 7-Stage Retrieval Pipeline vs Exhaustive & Chứng minh không dùng Global Hard-Gate

| Phương pháp Truy hồi Ứng viên (trên `116` Gallery) | All Pos (`116`) `R@1 / R@5 / R@10 / R@15` | Focal Short-Insert (`20`) `R@1 / R@5 / R@10 / R@15` | Kết quả Pair F1 sau toàn pipeline |
|---|---|---|---|
| **Local-Aware Frame-Peak Top-2 (`Top-15`, khóa V2)** | `61.2% / 100.0% / 100.0% / 100.0%` | `40.0% / 100.0% / 100.0% / 100.0%` | **`94.27%` (khớp 100% Exhaustive, `0` ca bị rơi)** |
| **Naive Global-Mean Retrieval (Đối chứng cảnh báo)** | `61.2% / 87.9% / 94.0% / 95.7%` | `10.0% / 60.0% / 80.0% / 80.0%` | **Làm rơi `20%` (`4/20`) focal short inserts trước khi chạy Local Matching!** |

-> **Khẳng định WP7:** Chọn ứng viên theo đỉnh khung hình cục bộ (`Frame-Peak Top-2`) đạt **`100.0%` Recall@5/10/15** trên cả toàn bộ cặp dương lẫn `20/20` đoạn chèn ngắn, bảo đảm tuyệt đối tầng truy hồi **không biến điểm global thành hard-gate cản trở Local Matching**.

---

## 4. WP9 — Kiểm chứng Hiệu năng, Bộ nhớ Thực (RSS) & Khả năng Mở rộng

Nguồn đo trực tiếp tại [V2_PERFORMANCE_RESULTS.csv](file:///d:/Vifarm_App/V2_PERFORMANCE_RESULTS.csv) (`Win32 K32GetProcessMemoryInfo` 64-bit, CPU-only):

### 4.1. Phân rã độ trễ theo 5 giai đoạn (Gallery `100` nguồn thật)
| Giai đoạn | Mean `(ms)` | P50 `(ms)` | P95 `(ms)` | Ghi chú |
|---|---:|---:|---:|---|
| **A. Feature Extraction (`1 FPS`, decode + pHash + DINOv2)** | `1,701.6` | `1,605.7` | `2,295.3` | Đo trên `20` video thật Final Test |
| **B. Candidate Retrieval (`Frame-Peak Top-15`)** | `7.68` | `7.45` | `11.59` | Một phép nhân BLAS `(Q,384)@(384,M)` |
| **C. Matching (`Top-15` ứng viên, gồm ma trận + Global + Local)** | `110.92` *(un-instrumented `26.5`)* | `100.02` | `169.00` | Bật `tracemalloc` khi đo C+D; bản không `tracemalloc` chỉ `35.74 ms` cho cả `B+C`! |
| **D. Temporal Localization (`Merge + t-NMS`)** | `0.052` | `0.037` | `0.109` | Không đáng kể (`< 0.2 ms`) |
| **E. Tổng thời gian phân tích 1 video (`A + B + C + D`, Top-15)** | **`1,719.6`** | **`1,613.5`** | **`2,398.2`** | Chi phí Local+Retrieval chỉ chiếm `< 7%` tổng thời gian |

### 4.2. Đo RAM thực (Không dùng Python heap `tracemalloc` đại diện cho tổng RAM)
- **Process RSS khởi động Python:** `37.99 MB`
- **Process RSS sau khi nạp PyTorch + DINOv2 ViT-S/14:** **`372.38 MB`** (**riêng mô hình DINOv2 chiếm `+333.26 MB` RSS**)
- **Peak Process RSS toàn phiên (trích xuất + đối chiếu `100` nguồn):** **`445.81 MB`** (tăng lên `455.36 MB` ở bài tải `1.000` nguồn)
- **Python `tracemalloc` incremental matching heap peak:** `0.267 MB` *(chỉ là bộ nhớ cấp phát Python gia tăng lúc đối chiếu, KHÔNG phải tổng RAM tiến trình)*
- **Dung lượng Cache trên đĩa:** V1 runtime blobs (`100` nguồn) = `4.11 MB`; V1 research JSON (`203` video) = `33.36 MB`; V2 isolated JSON (`215` video) = `37.23 MB`.

### 4.3. Khảo sát mở rộng quy mô Gallery (`25 .. 1.000` nguồn, un-instrumented latency)
| Kích thước Gallery | Loại dữ liệu | Retrieval Mean `(ms)` | **Ret + Match (`Top-15`) Mean / P95 `(ms)`** | Exhaustive Mean `(ms)` | Process RSS `(MB)` |
|---:|---|---:|---:|---:|---:|
| `25` | `real_valid_gallery` | `2.87` | `30.35` / `52.60` | `40.95` | `353.2` |
| `50` | `real_valid_gallery` | `3.04` | `29.08` / `40.88` | `83.01` | `355.0` |
| **`100`** | `real_valid_gallery` | `9.27` | **`35.74` / `68.33`** | `149.26` | **`357.1`** |
| `116` | `real_valid_gallery` | `4.56` | `50.55` / `66.53` | `212.96` | `358.5` |
| `250` | **`LOAD_STRESS_CLONED_ONLY`** *(không dùng đo accuracy)* | `6.92` | `62.00` / `86.27` | `389.36` | `363.5` |
| `500` | **`LOAD_STRESS_CLONED_ONLY`** *(không dùng đo accuracy)* | `12.76` | `102.86` / `124.37` | — | `376.0` |
| `1,000` | **`LOAD_STRESS_CLONED_ONLY`** *(không dùng đo accuracy)* | `23.28` | **`142.46` / `170.04`** | — | `398.6` |

---

## 5. Phân tích `9` ca False Negative còn lại trên Final Test ([V2_FINAL_FAILURE_ANALYSIS.csv](file:///d:/Vifarm_App/V2_FINAL_FAILURE_ANALYSIS.csv))

- **`5 / 9` FN** tập trung trên đúng **1 nguồn dọc (portrait) có viền đen lớn khi ghép `480×270`** (`155137190` trong nhóm `held_out_transformation`: `max_frame_dino = 0.717–0.804 < 0.82`) — cùng cơ chế lỗi `letterbox/pillarbox` đã nhận diện từ V1.
- **`3 / 9` FN** tập trung trên **1 nguồn unseen có chuyển động mạnh & góc quay tối** (`wm_203730290`: `max_frame_dino = 0.612–0.739` sau nén/watermark).
- **`1 / 9` FN** trên `v2_test_u_ins3s_02_wm_39334710` (`max_frame_dino = 0.8273`, thiếu biên ở khung thứ 2 dưới `frame_floor = 0.82`).
- **Nhắc lại quan trọng:** Điểm `similarity_score` tuyệt đối **không được diễn giải thành xác suất vi phạm bản quyền**; mọi kết quả chỉ là tín hiệu ứng viên (`candidate_only`) cho kiểm duyệt viên.
