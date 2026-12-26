# VF-V2-002 — BÁO CÁO PROTOTYPE LOCAL-GLOBAL COPYRIGHT MATCHING

> **NHÃN KẾT QUẢ BẮT BUỘC: `DEVELOPMENT` (`DEVELOPMENT_ONLY_NOT_FINAL_TEST`)**  
> Mọi số liệu đánh giá trong báo cáo này được đo trên dữ liệu V1 đã phân tích (`8.300` cặp Stress Test + `2.000` cặp Open-Set + `76` cặp Hard-Negative = `10.376` cặp). **Đây KHÔNG phải kết quả Final Test**; cấu hình V2 chưa được khóa cho production và bắt buộc phải qua vòng Validation độc lập + Final Test mù một lần trong `VF-V2-003`.

**Mã tác vụ:** `VF-V2-002 — Local-Global Copyright Matching`  
**Dự án:** ViFarm App (`https://github.com/2212426-create/Vifarm_App`)  
**Ngày thực hiện:** `2026-12-18` (Deadline mục tiêu: `19/12/2026`)  
**Nhánh nghiên cứu cô lập:** `research/vf-v2-002` (khởi tạo từ `feat/copyright-firebase-integration` commit `24df311`, bảo toàn nguyên vẹn mọi thay đổi chưa commit trước đó, không sửa pipeline V1, không ghi đè benchmark V1, không merge `master`, không deploy Firebase).  
**Trạng thái nghiệm thu:** **`PASS` (trên phạm vi Development Prototype & Handoff cho VF-V2-003)**.

---

## 1. WP1 — Cô lập Nghiên cứu & Xác minh Feature Cache

- **Cô lập Git:** Tạo nhánh `research/vf-v2-002`; `5` tệp sửa đổi chưa commit từ `2026-12-08` (`video_repository.dart`, `firestore.rules`, `3` tệp Flutter generated) được bảo toàn nguyên vẹn. Toàn bộ mã nguồn prototype nằm gọn trong [research/vf_v2_local_matching/](file:///d:/Vifarm_App/research/vf_v2_local_matching/).
- **Bất biến V1 & Bài tập sinh viên:**
  - `services/video-fingerprint/config.py` và `pipeline.py` khớp tuyệt đối SHA-256 trong [BASELINE_CONFIG.json](file:///d:/Vifarm_App/BASELINE_CONFIG.json).
  - Trọng số DINOv2 ViT-S/14 (`b938bf1b...`) xác minh 100%, không huấn luyện lại.
  - Thư mục [research/vf_v2_practice/](file:///d:/Vifarm_App/research/vf_v2_practice/) không bị sửa đổi (`student_tasks.py` vẫn ném `NotImplementedError`).
- **Xác minh Feature Cache (`1 FPS`):** Script [cache_loader.py](file:///d:/Vifarm_App/research/vf_v2_local_matching/cache_loader.py) kiểm định thành công:
  - `203 / 203` video cache (`100` Gallery + `83` Stress + `20` Open-Set) đầy đủ `times[]`, `hashes[]`, `mirrored_hashes[]`, `embeddings[N, 384]` L2-normalized, đúng phiên bản `phash-dct63-v2` và `dinov2-vits14-7764ea0f...`.
  - Đối chiếu chéo `100 / 100` nguồn Gallery với `services/video-fingerprint/runtime/blobs/{phash,dinov2}/`: khớp `100/100` chuỗi pHash và `max_embedding_abs_diff = 0.0`.

---

## 2. WP2 — Khảo sát Sliding Window (`2s, 3s, 5s, 8s, 10s`) & Phân tích `1 FPS` vs `2 FPS`

### 2.1. Bảng khảo sát không gian độ dài cửa sổ trên `10.376` cặp (`DEVELOPMENT`, đơn nhánh cục bộ)

*(Lưu ý: Đây là không gian khảo sát trên từng nhánh cục bộ đơn lẻ, chưa gộp Global V1; nguồn: [V2_DEVELOPMENT_METRICS.json](file:///d:/Vifarm_App/V2_DEVELOPMENT_METRICS.json)).*

| Cửa sổ $W$ (`1 FPS`) | DINOv2 Local (`TP / FP / FN`) | DINOv2 F1 | DINOv2 Focal Short-Insert (`/11`, mean tIoU) | DINOv2 Multi-Seg V1 FN (`/2`) | DINOv2 OS FP / HN FP | pHash Local (`TP / FP`) | pHash Focal (`/11`) | Thời gian 2 nhánh (`10.376` cặp) |
|---:|---|---:|---|---:|---:|---|---:|---:|
| **`2s` (`2f`)** *(floor `0.85`, thr `0.88`)* | `75 / 0 / 24` | `86.21%` | **`11 / 11` (`0.854`)** | **`2 / 2`** | **`0 / 0`** | `63 / 0` | `8 / 11` | `1.59s` |
| **`3s` (`3f`)** *(floor `0.74`, thr `0.82`)* | `79 / 0 / 20` | `88.76%` | `6 / 11` (`0.424`) | **`2 / 2`** | `0 / 2` | `60 / 1` | `4 / 11` | `2.05s` |
| **`5s` (`5f`)** *(floor `0.74`, thr `0.82`)* | `66 / 0 / 33` | `80.00%` | `0 / 11` (`0.000`) | **`2 / 2`** | `0 / 2` | `57 / 0` | `2 / 11` | `1.39s` |
| **`8s` (`8f`)** *(floor `0.74`, thr `0.82`)* | `52 / 0 / 47` | `68.87%` | `0 / 11` (`0.000`) | `0 / 2` | `0 / 0` | `40 / 0` | `0 / 11` | `1.49s` |
| **`10s` (`10f`)** *(floor `0.74`, thr `0.82`)* | `44 / 0 / 55` | `61.54%` | `0 / 11` (`0.000`) | `0 / 2` | `0 / 0` | `31 / 0` | `0 / 11` | `1.35s` |

**Nhận xét chính từ khảo sát WP2:**
1. Cửa sổ lớn (`8s`, `10s`) không bắt được bất kỳ đoạn chèn ngắn (`0/11`) hay đoạn ghép nửa video `6s` (`0/2`) nào — hành xử tương tự hạn chế toàn cục của V1.
2. Cửa sổ `5s` cứu được `2/2` ca `multi_segment` (`6s`) nhưng vẫn bỏ sót `11/11` đoạn chèn ngắn (`2.0s–4.5s`).
3. Cửa sổ `3s` bắt được `6/6` đoạn chèn `>= 3.0s` (`3.0s–4.5s`), nhưng bỏ sót toàn bộ `5` ca `2.0s–2.5s` (`4` ca `insert2s` + `1` ca `insert_2.5s` lệch pha nửa giây `[6.5s, 9.0s]`).
4. Cửa sổ `2s` (yêu cầu chặt **cả `2/2` khung hình liên tiếp `>= 0.85`**, không dùng 1 khung hình đơn lẻ) bắt **`11/11` (`100%`)** đoạn chèn ngắn (`mean tIoU = 0.854`), **`2/2`** ca `multi_segment` V1 FN, với **`0` FP trên Stress, `0` FP trên Open-Set và `0` FP trên Hard-Negative**.
5. So sánh `DINOv2` vs `pHash` cục bộ: trên cửa sổ ngắn `2s–3s`, `pHash` vừa bỏ sót các ca nén/chuyển mã (`s_191943030_77136104_insert_3.0s`) vừa có độ sát biên âm tính cao (`StressNeg max = 0.8889` ở `W=2s`), trong khi `DINOv2` có khoảng cách an toàn rõ rệt (`focal min = 0.9040` vs `StressNeg max = 0.8286`, `OpenSet max = 0.0`).

### 2.2. Giới hạn `1 FPS` trên đoạn ngắn `2.0s–2.5s` & Thực nghiệm `2 FPS` cô lập

Chạy [experiment_2fps.py](file:///d:/Vifarm_App/research/vf_v2_local_matching/experiment_2fps.py) trên `10` video thật (`5` truy vấn `2.0s–2.5s` + `5` nguồn focal tương ứng), **tách riêng hoàn toàn chi phí trích xuất** ([results_2fps_dev.json](file:///d:/Vifarm_App/research/vf_v2_local_matching/results_2fps_dev.json)):

| Hạng mục đo (trên `5` ca `2.0s–2.5s` với yêu cầu cứng `min_matched_frames >= 3`) | `1 FPS` | `2 FPS` | Tỷ lệ / Chênh lệch |
|---|---:|---:|---:|
| Số khung hình khớp trong đoạn chèn | `2` frames | **`4–5` frames** | `2.0x–2.5x` |
| Phát hiện khi ép `min_matched_frames >= 3` | **`0 / 5` (`0%`)** | **`5 / 5` (`100%`)** | **`+100%`** |
| Mean Query `tIoU` (khi `min_frames >= 3`) | `0.0000` | **`0.9862`** (`0.9827–1.0000`) | Rất chính xác biên |
| **Chi phí trích xuất DINOv2 CPU (tách riêng, đã ấm model)** | `2.225 ms / video` (`22.25s` / 10 video) | **`4.330 ms / video`** (`43.30s` / 10 video) | **`x1.946` thời gian & `2x` cache** |

> **Phát hiện vận hành thực tế:** Khi chạy `2 FPS` qua `cap.set(CAP_PROP_POS_FRAMES)` của V1, OpenCV báo lỗi giải mã EOF ở khung cuối `27.5s` của video `19409755`. Đọc tuần tự khung hình giải quyết triệt để lỗi này và nhanh hơn seek ngẫu nhiên. Khuyến nghị cho `VF-V2-003`: giữ mặc định **`1 FPS`** tái sử dụng cache cho toàn bộ Gallery, chỉ cân nhắc tái lấy mẫu `2 FPS` theo yêu cầu (on-demand) nếu tập `V2-Val` cho thấy rủi ro FP ở tầng `2-frame` của `1 FPS`.

---

## 3. WP3–WP6 — Đối chứng toàn bộ biến thể trên `10.376` cặp (`DEVELOPMENT`)

### 3.1. Bảng tổng hợp hiệu năng cấp cặp & cấp đoạn (`Stress 8.300 + Open-Set 2.000 + Hard-Neg 76`)

**Định nghĩa mẫu số bắt buộc (từ [metrics.py](file:///d:/Vifarm_App/research/vf_v2_local_matching/metrics.py)):**
- Pair-level Stress: `8.300` cặp (`99` dương, `8.201` âm). Short-Insert Focal Recall: mẫu số `11`. Multi-Segment Pair Recall: mẫu số `15`.
- Segment-level `All GT (strict)`: mẫu số **`120` đoạn GT** (`33` short-insert + `15` multi-reordered + `10` multi-2src + `62` single-clip); **mọi đoạn bị bỏ sót tính `tIoU = 0.0`**.
- `Start / End Error (s)`: trung bình sai số tuyệt đối biên tính trên các đoạn GT khớp được (`matched_only`).

| Biến thể (`DEVELOPMENT`) | Stress `TP/FP/FN/TN` | Precision | Recall | **F1** | ShortIns (`/11`) | Multi (`/15`) | All-GT `m-tIoU` *(strict)* | `R@IoU 0.5` | `R@IoU 0.7` | Focal `m-tIoU` | Multi `m-tIoU` | Start/End Err `(s)` | OS FP (`/2000`) | HN FP (`/76`) | Latency (`10.376` cặp / ms/q) | Peak Mem `(1q×100)` |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| **`V1` (Hybrid Union Baseline)** | `74 / 9 / 25 / 8192` | `89.16%` | `74.75%` | `81.32%` | `0 / 11` | `13 / 15` | `0.505` | `47.5%` | `42.5%` | `0.000` | `0.227` | `0.70 / 1.60` | `0` | `2` | `12.39s` (`119 ms/q`) | `0.09 MB` |
| **`V2-A` (V1 + Sliding Window `3s`)** | `82 / 9 / 17 / 8192` | `90.11%` | `82.83%` | `86.32%` | `6 / 11` | `15 / 15` | `0.706` | `73.3%` | `68.3%` | `0.424` | `0.640` | `0.49 / 0.76` | `0` | `3` | `11.54s` (`111 ms/q`) | `0.09 MB` |
| **`V2-A` (V1 + Sliding Window `2s`)** | `87 / 9 / 12 / 8192` | `90.62%` | `87.88%` | `89.23%` | **`11 / 11`** | **`15 / 15`** | **`0.771`** | **`81.7%`** | **`76.7%`** | **`0.854`** | **`0.789`** | `0.40 / 0.76` | `0` | **`2`** | `13.09s` (`126 ms/q`) | `0.09 MB` |
| **`V2-B` (V1 + Diagonal Clustering)** | `87 / 9 / 12 / 8192` | `90.62%` | `87.88%` | `89.23%` | **`11 / 11`** | **`15 / 15`** | `0.737` | `75.0%` | `73.3%` | `0.854` | `0.483` | `0.22 / 0.68` | `0` | `3` | `18.50s` (`178 ms/q`) | `0.09 MB` |
| **`V2-B` (V1 + Constrained Local DP)** | `87 / 9 / 12 / 8192` | `90.62%` | `87.88%` | `89.23%` | **`11 / 11`** | **`15 / 15`** | `0.631` | `60.0%` | `60.0%` | `0.854` | `0.454` | `0.05 / 1.44` | `0` | `2` | `15.78s` (`152 ms/q`) | `0.09 MB` |
| **`V2-C` (SW `2s` + DINO Sanity Floor `0.35`)** *(Tốt nhất Dev)* | **`87 / 0 / 12 / 8201`** | **`100.00%`** | **`87.88%`** | **`93.55%`** | **`11 / 11`** | **`15 / 15`** | **`0.771`** | **`81.7%`** | **`76.7%`** | **`0.854`** | **`0.789`** | `0.40 / 0.76` | **`0`** | **`2`** | `16.91s` (`163 ms/q`) | `0.09 MB` |
| **`V2-C` (Diagonal + Sanity Floor `0.35`)** | `87 / 0 / 12 / 8201` | `100.00%` | `87.88%` | `93.55%` | `11 / 11` | `15 / 15` | `0.737` | `75.0%` | `73.3%` | `0.854` | `0.483` | `0.22 / 0.68` | `0` | `3` | `21.74s` (`210 ms/q`) | `0.09 MB` |
| **`V2-C` (Local DP + Sanity Floor `0.35`)** | `87 / 0 / 12 / 8201` | `100.00%` | `87.88%` | `93.55%` | `11 / 11` | `15 / 15` | `0.631` | `60.0%` | `60.0%` | `0.854` | `0.454` | `0.05 / 1.44` | `0` | `2` | `12.41s` (`120 ms/q`) | `0.09 MB` |

*(Ghi chú đo bộ nhớ: `0.09 MB` là đỉnh cấp phát Python heap đo bằng `tracemalloc` cho 1 truy vấn quét `100` nguồn Gallery từ cache đã nạp sẵn; không tính ~`35 MB` toàn bộ cache `203` video nằm trên RAM khi chạy benchmark hàng loạt.)*

### 3.2. Kiểm tra đầy đủ 5 nhóm bắt buộc của WP6
1. **`11` focal short inserts bị V1 bỏ sót:** **`11/11` (`100%`) được phát hiện** bởi `V2-A (SW-2s)`, `V2-B (Diag/DP)` và `V2-C`; mọi ca đều đạt `query_tIoU` từ **`0.7143` đến `0.9817`** (trung bình `0.8539`).
2. **`2` FN thuộc nhóm `multi_segment` (`s_170025886_15850315_multi_2src` ref `15850315` và `s_18663049_123585137_multi_2src` ref `123585137`):** **`2/2` (`100%`) được phát hiện** với định vị đúng `[6.0s, 12.0s]` (`tIoU = 0.83–1.00`).
3. **`9` FP trên Stress Test của V1:** **`9/9` (`100%`) bị loại bỏ** bởi `V2-C` (`DINOv2 Sanity Floor = 0.35` trên nhánh `pHash-only`).
4. **`2` FP trên Hard-Negative (`51833130` vs `106640528` và `51833130` vs `new_45479793`):** **Vẫn còn `2/76` FP** trên `V2-C (SW-2s)` (không tăng thêm FP mới, trái với `Diagonal Clustering` tăng lên `3/76` do phát hiện thêm chiều ngược `106640528 -> 51833130`).
5. **Bảo toàn các TP Global của V1:** **`74 / 74` (`100%`)** TP của V1 được giữ nguyên hoàn toàn trên mọi biến thể V2 (`v1_tp_preserved = 74/74`).

### 3.3. Bảng Ablation WP4 — Đánh đổi FP / TP (Không mặc định Fusion tốt hơn Union)

#### (a) Khảo sát DINOv2 Sanity Floor (chỉ áp dụng cho cặp `pHash-only`, không chặn DINOv2)
| `dino_sanity_floor` | Trên V1: `TP / FP` | V1: `TP mất` | V1: `FP loại` | V1: `pHash-only TP mất (/11)` | Trên `V2-C (SW-2s)`: `TP / FP / F1` | `V2-C`: `pHash-only TP mất (/11)` |
|---:|---|---:|---:|---:|---|---:|
| `None` (tắt) | `74 / 9` | `0` | `0` | `0 / 11` | `87 / 9 / 89.23%` | `0 / 11` |
| `0.20` | `74 / 2` | `0` | `7` | `0 / 11` | `87 / 2 / 92.55%` | `0 / 11` |
| **`0.26 – 0.40`** *(chọn Dev `0.35`)* | **`74 / 0`** | **`0`** | **`9`** | **`0 / 11`** | **`87 / 0 / 93.55%`** | **`0 / 11`** |
| `0.50` | `71 / 0` | `3` | `9` | `3 / 11` | `87 / 0 / 93.55%` *(Local DINO cứu)* | `0 / 11` |
| `0.55 – 0.60` | `67 / 0` | `7` | `9` | `7 / 11` | `87 / 0 / 93.55%` *(Local DINO cứu)* | `0 / 11` |

#### (b) Đối chứng Score Fusion tuyến tính vs Hybrid Union
| Cấu hình Score Fusion (`w_dino * D + w_phash * P >= τ`) | Stress `TP / FP / FN` | F1 | `pHash-only TP mất (/11)` | `DINOv2-only TP mất (/18)` | HN FP (`/76`) |
|---|---|---:|---:|---:|---:|
| `0.50 D + 0.50 P >= 0.68` | `83 / 0 / 16` | `91.21%` | `0 / 11` | **`4 / 18`** | `2` |
| `0.50 D + 0.50 P >= 0.70` | `79 / 0 / 20` | `88.76%` | `1 / 11` | **`7 / 18`** | `1` |
| `0.65 D + 0.35 P >= 0.70` | `84 / 0 / 15` | `91.80%` | `1 / 11` | `2 / 18` | `2` |
| `0.75 D + 0.25 P >= 0.70` *(tốt nhất trong 12 cấu hình Fusion)* | `86 / 0 / 13` | `92.97%` | `1 / 11` | `0 / 18` | `2` |
| **Hybrid Union + Sanity Floor `0.35` (`V2-C`)** | **`87 / 0 / 12`** | **`93.55%`** | **`0 / 11`** | **`0 / 18`** | `2` |

-> **Kết luận thực nghiệm:** Score Fusion tuyến tính **không vượt** Hybrid Union + Sanity Floor vì kéo tụt điểm trên các ca chỉ 1 nhánh mạnh (`heavy_crop`, `mirror_crop`, `aspect_change`).

#### (c) Khảo sát Contrast Guard trên Hard-Negative (Báo cáo trung thực kết quả âm tính)
- Đặt `min_dino_contrast >= 0.03` cho nhánh DINOv2-only có `pHash < 0.65` chỉ loại được **`1 / 2`** ca Hard-Negative (`hn_51833130_vs_new_45479793`), nhưng làm **mất `4` TP thật** (`heavy_crop` & `mirror_crop`, `F1` giảm từ `93.55%` xuống `91.21%`).
- Ở `0.05` mất `8` TP (`F1 = 88.76%`); ở `0.10` mất `16` TP (`F1 = 83.53%`).
- -> **Quyết định:** **KHÔNG bật Contrast Guard**; giữ chính sách `candidate_only` để con người duyệt các ca Hard-Negative ngữ nghĩa.

---

## 4. Phân tích lỗi còn tồn tại của `V2-C` ([V2_FAILURE_ANALYSIS.csv](file:///d:/Vifarm_App/V2_FAILURE_ANALYSIS.csv))

Tổng số lỗi giảm từ **`36` ca (V1)** xuống **`14` ca (`V2-C`)**, trong đó `12` FN Stress và `2` FP Hard-Negative (`0` FP Stress, `0` FP Open-Set):
- `7` FN `heavy_crop` (`40%`): giới hạn nội tại của đặc trưng CLS token 1 vector/khung hình trong cache V1.
- `3` FN `aspect_change` (`portrait_border`): viền đen lớn chưa được tiền xử lý `auto-crop`.
- `1` FN `mirror_crop` (`s_147697554_mirror_crop`): thiếu DINOv2 embedding lật ngang phía query.
- `1` FN nền bị cắt đôi (`b06_19409755_161087167_insert2s` vs nền `161087167`): điểm khung hình nền `0.77–0.818` nằm dưới ngưỡng `0.85/0.88` của `SW-2s` (tuy nhiên nguồn chèn ngắn `19409755` trong video này đã được bắt đúng với `tIoU = 0.9817`).
- `2` FP Hard-Negative (`51833130` vs `106640528` và `new_45479793`): cùng cảnh flycam máy gặt khác tác giả.

---

## 5. Kiểm thử tự động & Danh sách Deliverables

- **Bộ Unit Test ([test_v2_local_matching.py](file:///d:/Vifarm_App/research/vf_v2_local_matching/tests/test_v2_local_matching.py)):** **`13 / 13` tests PASS (`0` failures, `0.87s`)** chạy trên dữ liệu cache thật + các bất biến toán học (clamping, tIoU, cấm gộp khác nguồn/rời rạc, cấm 1 khung hình kích hoạt, không dùng pHash hard-gate, bất biến V1 và `vf_v2_practice`).
- **Toàn bộ Deliverables đã bàn giao:**
  1. [VF_V2_002_PROTOTYPE_REPORT.md](file:///d:/Vifarm_App/VF_V2_002_PROTOTYPE_REPORT.md) — Báo cáo tổng hợp này.
  2. [LOCAL_MATCHING_DESIGN.md](file:///d:/Vifarm_App/LOCAL_MATCHING_DESIGN.md) — Thiết kế chi tiết WP2–WP5.
  3. [V2_EXPERIMENT_PROTOCOL.md](file:///d:/Vifarm_App/V2_EXPERIMENT_PROTOCOL.md) — Quy trình thực nghiệm & khóa cấu hình `VF-V2-003`.
  4. [V2_DEVELOPMENT_CONFIG.json](file:///d:/Vifarm_App/V2_DEVELOPMENT_CONFIG.json) — Cấu hình toàn bộ biến thể Development.
  5. [V2_DEVELOPMENT_PREDICTIONS.csv](file:///d:/Vifarm_App/V2_DEVELOPMENT_PREDICTIONS.csv) — Dự đoán cấp từng cặp (`10.376` dòng).
  6. [V2_SEGMENT_PREDICTIONS.csv](file:///d:/Vifarm_App/V2_SEGMENT_PREDICTIONS.csv) — Dự đoán cấp từng đoạn chuẩn schema WP5.
  7. [V2_DEVELOPMENT_METRICS.json](file:///d:/Vifarm_App/V2_DEVELOPMENT_METRICS.json) — Toàn bộ chỉ số, khảo sát cửa sổ, ablation WP4, audit WP6.
  8. [V2_FAILURE_ANALYSIS.csv](file:///d:/Vifarm_App/V2_FAILURE_ANALYSIS.csv) — Chi tiết `14` ca lỗi còn lại của `V2-C`.
  9. [V2_DATASET_REQUIREMENTS.md](file:///d:/Vifarm_App/V2_DATASET_REQUIREMENTS.md) — Thiết kế tập `V2-Val` & `V2-Test` tách `source_group` cho `VF-V2-003`.
  10. [CODE_WALKTHROUGH.md](file:///d:/Vifarm_App/CODE_WALKTHROUGH.md) — Hướng dẫn đọc code, dòng mã nguồn, ví dụ và tái lập.
  11. [DEFENSE_QA.md](file:///d:/Vifarm_App/DEFENSE_QA.md) — Câu hỏi phản biện hội đồng có dẫn chứng.
  12. [AI_CONTRIBUTION_LOG.md](file:///d:/Vifarm_App/AI_CONTRIBUTION_LOG.md) — Minh bạch đóng góp Agent vs Sinh viên.
  13. Mã nguồn prototype: [research/vf_v2_local_matching/](file:///d:/Vifarm_App/research/vf_v2_local_matching/) (`cache_loader.py`, `similarity.py`, `localization.py`, `sliding_window.py`, `local_alignment.py`, `hybrid_matcher.py`, `metrics.py`, `run_dev_experiments.py`, `experiment_2fps.py`, `results_2fps_dev.json`).
  14. Unit tests: [test_v2_local_matching.py](file:///d:/Vifarm_App/research/vf_v2_local_matching/tests/test_v2_local_matching.py).

---

## 6. Bàn giao cho `VF-V2-003` & Checklist Tuân thủ Ràng buộc

**Đề xuất bước tiếp theo cho `VF-V2-003`:**
1. Tạo tập `V2-Val` (`25` nguồn chưa dùng) và `V2-Test` (`33` nguồn `external_holdout` sạch + Open-Set/Hard-Negative mới) đúng theo [V2_DATASET_REQUIREMENTS.md](file:///d:/Vifarm_App/V2_DATASET_REQUIREMENTS.md) và chạy kiểm định `0` rò rỉ tác giả/nền.
2. Chọn và khóa cứng ngưỡng của `V2-C` (`SW-2s` vs `Diagonal Clustering` vs `Constrained DP`, ngưỡng `DINOv2 Sanity Floor`) **chỉ trên `V2-Val`**.
3. Chạy đánh giá mù **1 lần duy nhất** trên `V2-Test` để đối chứng chính thức `V1` vs `V2`.

**Checklist ràng buộc Section 13:**
- [x] Không huấn luyện lại DINOv2.
- [x] Không phát sinh chi phí mới (100% CPU local).
- [x] Không thay đổi Firebase production & không đổi Auto-Hold policy.
- [x] Không tự ý merge `master`.
- [x] Không phá vỡ pipeline V1 (`config.py`, `pipeline.py`, benchmark V1 bất biến).
- [x] Không tự động kết luận vi phạm từ similarity (`candidate_only`).
- [x] Không viết thay [research/vf_v2_practice/](file:///d:/Vifarm_App/research/vf_v2_practice/) và không ghi nhận sinh viên đã hoàn thành bài tập cá nhân.
- [x] Phân biệt rõ kết quả `DEVELOPMENT` với mục tiêu `FINAL TEST` của `VF-V2-003`.
