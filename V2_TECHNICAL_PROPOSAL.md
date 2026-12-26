# V2 TECHNICAL PROPOSAL — Nhận Diện & Định Vị Đoạn Video Sao Chép Cục Bộ (VF-V2-001 / WP4)

> **Tài liệu thiết kế kỹ thuật (Chưa triển khai toàn bộ V2 trong task `VF-V2-001`).**  
> **Cơ sở thực nghiệm:** Kết quả tái lập trực tiếp Baseline V1 (`10.376` cặp, `FULL_EXACT_REPRODUCTION`) tại [BASELINE_RAW_PREDICTIONS.csv](file:///d:/Vifarm_App/BASELINE_RAW_PREDICTIONS.csv) và phân tích `36` ca lỗi tại [FAILURE_ANALYSIS.csv](file:///d:/Vifarm_App/FAILURE_ANALYSIS.csv).  
> **Ràng buộc:** Không phá vỡ ứng dụng hiện tại, không phát sinh chi phí mới (CPU-only, Firebase Spark, Cloudinary Free), không sử dụng tập test cuối để chọn ngưỡng.

---

## 1. Động lực nâng cấp từ V1 sang V2 (Dựa trên bằng chứng thực nghiệm)

Phân tích trực tiếp trên `8.300` cặp Stress Test và `76` cặp Hard-Negative cho thấy **5 điểm nghẽn có bằng chứng của V1**:

1. **Global Coverage `>= 80%` & mẫu số toàn chiều dài query làm mất `14/25` (`56%`) tổng số False Negative:**
   - Trong [pipeline.py](file:///d:/Vifarm_App/services/video-fingerprint/pipeline.py#L387-L388):
     ```python
     means = scores.sum(axis=1) / q_len
     means[(counts < MIN_MATCHED_FRAMES) | (counts < MIN_QUERY_COVERAGE * q_len)] = -1.0
     ```
   - Khi đối chiếu `11/11` ca `short_insert` (`2.0s–4.5s` trong query `9.96s–17.5s`), **điểm DINOv2 ở cấp từng khung hình bên trong đoạn chèn thực tế đạt `0.9189–0.9965`**, nhưng bị pha loãng xuống `0.1806–0.4129` do chia cho toàn `q_len` (`10–18` frames) -> **`0/11` (`0%`) Recall**.
   - Với `2` ca `multi_segment` 2 nguồn (`s_170025886_15850315_multi_2src` và `s_18663049_123585137_multi_2src`), **mean DINOv2 bên trong đoạn sao chép `[6s, 12s]` đạt `0.9863` và `0.9902`** (mean pHash `0.9841` và `0.9947`), nhưng bị chia đôi do chiếm `50%` chiều dài query -> `0.5139` và `0.5967` -> **bỏ sót (FN)**.
   - Ngay cả khi `pHash` bắt được `13/15` cặp `multi_segment`, `mean tIoU` chỉ đạt **`0.6920`** vì V1 gán nhãn toàn bộ khoảng `[0, 12s]` thay vì khoanh đúng nửa `[0, 6s]` hoặc `[6, 12s]`.
2. **Toàn bộ `9/9` (`100%`) False Positive trên tập `8.300` cặp đến từ nhánh `pHash-only` với DINOv2 rất thấp (`0.0000–0.2572`):**
   - `5/9` do viền đen letterbox/pillarbox (`aspect_change`), `4/9` va chạm 63-bit DCT với nguồn `98197543`.
3. **Thiếu `mirrored` DINOv2 cho query lật ngang (`1` FN sát ngưỡng ở `s_147697554_mirror_crop`, `DINOv2 = 0.7283` vs `0.7463`).**
4. **Crop mạnh `40%` làm mất `7/11` ca `heavy_crop` ở ngưỡng cố định CLS DINOv2** (mặc dù DINOv2 vẫn xếp đúng nguồn hạng `#1` trên `100%` ca).
5. **Hard-Negative cùng chủ đề (`2/76` FP trên 2 video máy gặt Claas khác nguồn):** DINOv2 CLS global thiên về ngữ nghĩa (semantic) nên cần cơ chế hậu kiểm hoặc giới hạn rủi ro rõ ràng, giữ nguyên vai trò `human-in-the-loop`.

---

## 2. Khảo sát khả năng tái sử dụng Feature Cache hiện tại

Kiểm kê thực tế trên ổ đĩa xác nhận **hệ thống V1 đã lưu đặc trưng ở cấp từng khung hình (frame-level)** chứ không nén gộp thành một vector duy nhất cho cả video:

| Kho cache hiện có | Đường dẫn | Quy mô thực tế | Cấu trúc lưu trữ | Khả năng tái sử dụng cho V2 |
|---|---|---|---|---|
| **Worker Runtime pHash Blobs** | `services/video-fingerprint/runtime/blobs/phash/` | `100` file (`144.1 KB`) | JSON: `times[]`, `hashes[]`, `mirrored_hashes[]`, `duration`, `sample_fps=1.0` | **Tái sử dụng 100%** ở `1 FPS` (chỉ cần đọc JSON, tính ma trận Hamming $Q \times R$). |
| **Worker Runtime DINOv2 Blobs** | `services/video-fingerprint/runtime/blobs/dinov2/` | `100` `.npy` + `100` `.meta.json` (`4.16 MB`) | `float32` NPY shape `(N, 384)` L2-normalized + `times[]`, `npy_sha256` | **Tái sử dụng 100%** cho toàn bộ thuật toán Sliding Window / Local Temporal Alignment / Localization ở `1 FPS`. |
| **Worker Firebase Dynamic Cache** | `services/video-fingerprint/runtime/firebase_cache/blobs/` | `1` dynamic source (`34.1 KB`) | Cùng định dạng `PrivateBlobStore` như trên | **Tái sử dụng 100%** cho `protected_sources` động. |
| **Research VF-DATA-006 Cache** | `D:\ViFarm-Research\vf-data-006\cache\{phash,embedding}\` | `203` pHash (`278 KB`) + `203` embedding (`34.7 MB`) | JSON chứa `times`, `hashes`/`mirrored_hashes`, `embeddings` cho đủ `100` Gallery + `83` Stress + `20` Open-Set | **Tái sử dụng 100%** cho chạy thí nghiệm lặp nhanh V2 ở `1 FPS` (không cần decode MP4 hay load model DINOv2 -> mỗi lần sweep tham số trên tập validation chỉ mất **vài giây**!). |

### Giới hạn tái sử dụng cache (khi nào cần trích xuất thêm?)
1. **Đoạn chèn rất ngắn `2.0s` (`b06_*_insert2s`):** Ở `1 FPS`, đoạn `2.0s` chỉ cho đúng `2` khung hình (`< MIN_MATCHED_FRAMES = 3`). Nếu V2 muốn phát hiện ổn định đoạn `2.0s` với ít nhất `3–4` điểm khớp, cần nhánh trích xuất tùy chọn **`2 FPS` (hoặc tái lấy mẫu cục bộ 2 FPS chỉ cho các cặp ứng viên có đỉnh đơn khung hình cao)** — khi đó cần bổ sung cache `2fps` riêng (không ghi đè cache `1fps` V1).
2. **Auto-crop viền đen (`aspect_change`) & DINOv2 mirrored query (`mirror_crop`):** Chỉ cần áp dụng phía **query** (khi người dùng upload) hoặc lưu thêm một tensor query lật ngang -> **không cần tái lập chỉ mục lại `100` nguồn Gallery**.
3. **Patch-level DINOv2 (nếu thử nghiệm cho `heavy_crop`):** Cache V1 chỉ lưu CLS token `(N, 384)`. Nếu mở rộng sang patch tokens trong tương lai, cần bản cache `v2-patch` riêng, nhưng **bước ưu tiên 1 của Final Sprint là khai thác triệt để cache CLS `(N, 384)` sẵn có cho Local Temporal Alignment** (tốn `0` chi phí trích xuất lại!).

---

## 3. Đề xuất kiến trúc kỹ thuật V2 (4 trụ cột)

```mermaid
flowchart LR
    Q["Query Video (MP4)"] --> A["Exact SHA-256 Fast Path"]
    A -- "Match = 1.0" --> OUT["V2 Standardized Localization Output"]
    A -- "No Exact Match" --> FE["Frame Features (1 FPS Cache / Optional Auto-Crop)"]
    FE --> SIM["Frame Similarity Matrices: S_dino (Q x R), S_phash (Q x R)"]
    SIM --> G["Branch 1: Global V1 Alignment (compat)"]
    SIM --> SW["Branch 2: Sliding Window Scanner"]
    SW --> LTA["Branch 3: Local Temporal Alignment (DP / Diagonal Clustering)"]
    G --> HYB["Hybrid Local-Global Fusion + pHash Sanity Floor"]
    LTA --> HYB
    HYB --> LOC["Temporal Localization (Segment Merge + NMS + tIoU Eval)"]
    LOC --> OUT
```

### 3.1. Phương án 1 — Sliding Window (Quét cửa sổ cục bộ)
- **Mục tiêu:** Loại bỏ hoàn toàn mẫu số `q_len` toàn cục và ràng buộc `coverage >= 80%`.
- **Cơ chế:**
  - Trượt cửa sổ kích thước $W$ khung hình (đề xuất khảo sát $W \in \{3, 4, 5\}$ ở `1 FPS`, tương ứng `3s–5s`; với đoạn `2s`, khảo sát $W = 2$ kết hợp ngưỡng chặt hơn hoặc lấy mẫu `2 FPS` với $W = 4$) với bước nhảy `stride = 1` (tối đa độ chính xác định vị).
  - Trên mỗi cửa sổ bắt đầu tại $q_0$, duyệt tập tốc độ $v \in \{0.5, 0.67, 0.8, 1.0, 1.25, 1.5, 2.0\}$ và vị trí nguồn $r_0 \in [0, R - 1]$:
    $$\text{score}(q_0, r_0, v) = \frac{1}{W} \sum_{k=0}^{W-1} S[q_0 + k,\; r_0 + \operatorname{round}(k \cdot v)]$$
  - Chỉ giữ các cửa sổ đạt $\text{score} \ge \tau_{\text{local}}$ (chọn trên tập validation riêng biệt).
- **Ưu điểm:** Trực tiếp xử lý được bài toán `short_insert` (`3.0s–4.5s`) và `multi_segment` (`6.0s` / `12.0s`); chi phí tính toán trên ma trận `(Q, R)` nhỏ (`Q, R <= 60`) có thể vector hóa bằng NumPy chỉ mất **< 2 ms/cặp**.
- **Nhược điểm nếu dùng đơn lẻ:** Cửa sổ độ dài cố định $W$ chỉ khoanh đúng đoạn dài `W` giây (ví dụ với đoạn sao chép dài `6s`, cửa sổ `W=3` sẽ chỉ trả về 1 lát cắt `3s`, khiến `tIoU = 0.5`). Vì vậy cần kết hợp với **Local Temporal Alignment** và **Temporal Localization (Segment Merging)**.

### 3.2. Phương án 2 — Local Temporal Alignment (Căn chỉnh chuỗi con cục bộ)
- **Mục tiêu:** Phát hiện các đoạn sao chép có **độ dài bất kỳ** ($L \ge L_{\min}$), kể cả khi một video chứa **nhiều đoạn từ cùng 1 nguồn bị cắt rời** (như ca `b06_19409755_161087167_insert2s` có nguồn nền `161087167` bị tách thành `[0, 4s]` và `[6, 10s]`) hoặc **ghép từ 2+ nguồn khác nhau** (`multi_segment`).
- **Hai hướng cài đặt khả thi (so sánh trên validation trong sprint tiếp theo):**
  1. **Diagonal Hough / Offset-Speed Clustering + Gap Tolerance:**
     - Lọc các cặp khung hình $(q, r)$ có $S[q, r] \ge \tau_{\text{frame}}$.
     - Gom nhóm các cặp theo đường thẳng $r - v \cdot q \approx b$ (với sai số lượng tử hóa $\pm 1$ frame do làm tròn tốc độ như `1.35x` giữa `1.25x` và `1.5x`).
     - Nối các điểm liên tiếp dọc theo cùng đường chéo $(v, b)$ với dung sai khoảng trống tối đa `max_gap = 1` frame (chịu được 1 khung hình chuyển cảnh/nhiễu) để thu được đoạn tối đa `[q_start, q_end] -> [r_start, r_end]`.
  2. **Local Smith-Waterman / Constrained Dynamic Programming (DP):**
     - Định nghĩa hàm điểm cục bộ có trừ phạt nền: $H[q, r] = \max\big(0,\; \max_{\Delta \in \mathcal{D}} H[q - \Delta_q, r - \Delta_r] + (S[q, r] - \mu_{\text{penalty}})\big)$.
     - Cho phép uốn tốc độ mềm (ví dụ `1.35x` không bị rời rạc hóa cứng theo lưới `1.25x`/`1.5x`) và truy vết (traceback) ra đúng điểm đầu & điểm cuối của từng đoạn sao chép.
- **Đề xuất chọn cho Final Sprint (`18/12–24/12`):** Triển khai **Sliding Window + Segment Merging / Diagonal Path Extension** làm V2-Core (dễ giải thích, dễ tái lập, gắn liền trực tiếp với bài tập sinh viên WP5), và so sánh đối chứng với **Constrained Local DP** trên cùng tập validation.

### 3.3. Phương án 3 — Hybrid Local-Global Matching (Kết hợp toàn cục & cục bộ)
Không xóa bỏ hay thay thế mù quáng V1; thiết kế hợp nhất 3 tầng có kiểm soát rủi ro:
1. **Tầng 0 — Exact SHA-256 (`1.0`):** Giữ nguyên fast-path V1 (`~0.35 ms/query`), đảm bảo WP1 Auto-Hold không thay đổi hành vi.
2. **Tầng 1 — Global V1 (`vf-hybrid-union-1fps-v1`):** Giữ khả năng bắt copy toàn phần (`reencode`, `watermark`, `speed_change`, `mirror_crop`).
3. **Tầng 2 — Local V2 (DINOv2 Local Alignment + optional pHash Local Verification):**
   - **Chính sách chống FP `pHash-only` (dựa trên bằng chứng `9/9` Stress FP):**
     - Không dùng pHash làm hard-gate trước DINOv2 (đã chứng minh làm mất `28.57%` TP của DINOv2).
     - Ngược lại, với các ứng viên **chỉ khớp pHash (`phash_hit == True` và `dinov2_hit == False`)**, áp dụng **DINOv2 Sanity Floor** $\tau_{\text{dino\_floor}}$ (chọn trên validation; quan sát trên V1 cho thấy cả `9/9` pHash FP đều có `DINOv2 <= 0.2572`, trong khi các ca `multi_segment` được pHash cứu có `DINOv2` cao hơn nhiều — cần xác minh tách biệt trên tập validation trước khi chốt giá trị).
   - **Kiểm soát Hard-Negative (`2/76` FP máy gặt):**
     - Các đoạn cục bộ chỉ dựa trên DINOv2 vẫn gán `reviewSignal = "candidate_only"` (không tự động khóa tài khoản hay chặn công khai).
     - Thử nghiệm điều kiện bổ sung: độ nhất quán độ dốc thời gian (temporal monotonicity variance) và tỷ lệ chênh lệch giữa điểm đường chéo khớp với điểm trung bình ngoài đường chéo (diagonal-to-background margin / contrast ratio) để giảm báo giả ở các cảnh quay lặp đồng nhất (flycam cánh đồng lúa mì).

### 3.4. Phương án 4 — Temporal Localization (Định vị mốc thời gian & Hậu xử lý)
Quy trình chuẩn hóa đầu ra định vị cho từng cặp `(query, reference)`:
1. **Window-to-Segment Merging:** Gộp các cửa sổ trượt dương tính liền kề hoặc chồng lấp có cùng `speed` (hoặc chênh lệch tốc độ $\le 0.25$) và cùng độ lệch offset (`|offset_1 - offset_2| <= 1` frame) thành một đoạn liên tục `[query_start, query_end] <-> [reference_start, reference_end]`.
2. **Temporal Non-Maximum Suppression (t-NMS):** Nếu hai đoạn đề xuất trên cùng một `reference_video_id` chồng lấp trên trục query với $\text{tIoU} \ge 0.5$, giữ đoạn có điểm cao hơn (hoặc đoạn đã hợp nhất có độ dài và tổng bằng chứng tốt hơn).
3. **Biên giới chính xác (Boundary Refinement):** Cắt gọn các khung hình rìa ở hai đầu đoạn nếu điểm từng khung hình rơi xuống dưới $\tau_{\text{edge}}$, giúp tăng `tIoU` trên biên chuyển cảnh.
4. **Thước đo đánh giá chuẩn cho V2 (bên cạnh Pair-level Precision / Recall / F1):**
   - **Segment-level Precision / Recall / F1** tại các mốc `tIoU >= 0.5` và `tIoU >= 0.7`.
   - **Mean Temporal IoU (`m-tIoU`)** trên các đoạn dương tính (cả `query` interval và `reference` interval).
   - **Open-Set False Accept Rate** (`0/20` bắt buộc giữ vững) và **Hard-Negative FP Rate** (`<= 2/76`, mục tiêu giảm về `0/76`).

---

## 4. Đề xuất Schema kết quả chuẩn V2 (Localization Output Schema)

Mọi đoạn sao chép được phát hiện bởi V2 phải tuân thủ schema JSON chuẩn hóa với **đầy đủ 8 trường bắt buộc**:

```json
{
  "reference_video_id": "191943030",
  "query_start": 6.5,
  "query_end": 9.5,
  "reference_start": 2.0,
  "reference_end": 5.0,
  "similarity_score": 0.918905,
  "method": "hybrid_local_sliding_window_dinov2",
  "model_version": "vf-hybrid-local-v2.0-dinov2-vits14-7764ea0f"
}
```

### Bảng đặc tả chi tiết từng trường

| Tên trường | Kiểu dữ liệu | Bắt buộc | Ràng buộc & Ý nghĩa |
|---|---|:---:|---|
| `reference_video_id` | `string` | Có | ID của video nguồn trong Gallery hoặc `protected_sources` động (ví dụ `"191943030"`). |
| `query_start` | `float` (giây) | Có | Mốc bắt đầu đoạn sao chép trên video truy vấn (`>= 0.0`, `<= query_end`). |
| `query_end` | `float` (giây) | Có | Mốc kết thúc đoạn sao chép trên video truy vấn (`<= query_duration`). |
| `reference_start` | `float` (giây) | Có | Mốc bắt đầu đoạn tương ứng trên video nguồn (`>= 0.0`, `<= reference_end`). |
| `reference_end` | `float` (giây) | Có | Mốc kết thúc đoạn tương ứng trên video nguồn (`<= reference_duration`). |
| `similarity_score` | `float` | Có | Điểm tương đồng cục bộ/hợp nhất của đoạn (`[0.0, 1.0]`, hữu hạn, không `NaN`/`Inf`). |
| `method` | `string` (enum) | Có | Phương pháp sinh đoạn: `"exact_sha256"`, `"global_phash_v1"`, `"global_dinov2_v1"`, `"local_sliding_window_dinov2"`, `"local_dp_dinov2"`, `"hybrid_local_global_v2"`. |
| `model_version` | `string` | Có | Chuỗi định danh phiên bản pipeline + revision trọng số (ví dụ `"vf-hybrid-local-v2.0-dinov2-vits14-7764ea0f"`) để truy xuất provenance và đảm bảo bất biến cache. |

### Tương thích ngược với hệ thống ViFarm hiện có
- Các trường mở rộng tùy chọn (như `speed`, `orientation`, `matched_frames`, `local_coverage`, `review_signal: "candidate_only"`) có thể đính kèm trong trường phụ `metadata` mà **không phá vỡ** cấu trúc `analysis_results` trên Firestore hay giao diện Admin Web [Moderation.tsx](file:///d:/Vifarm_App/apps/admin-web/src/pages/Moderation.tsx).
- Trong giai đoạn nghiên cứu V2, giữ nguyên nhánh V1 đang chạy trên production (`vf-hybrid-union-1fps-v1`), chỉ chạy V2 offline/shadow-benchmark cho đến khi nghiệm thu xong.

---

## 5. Kỷ luật chống rò rỉ dữ liệu & Lộ trình Final Sprint (18/12 – 24/12/2026)

### 5.1. Nguyên tắc chọn ngưỡng nghiêm ngặt
- **CẤM TUYỆT ĐỐI** sử dụng `83` truy vấn của `ViFarm_Dataset_v1.0_StressTest.zip` (`8.300` cặp) hoặc `20` truy vấn `OpenSet` để tune siêu tham số (`window_size`, `stride`, $\tau_{\text{local}}$, $\tau_{\text{dino\_floor}}$).
- **Quy trình đúng:**
  1. Tạo **tập Validation cục bộ độc lập** từ các nguồn `VF-AI-001` thuộc split `validation` trong `SPLIT_MANIFEST.json` (tách biệt hoàn toàn về `source_id` và `author` với các nguồn `external_holdout` của Stress Test v1.0).
  2. Chọn toàn bộ siêu tham số V2 (`W`, `stride`, `max_gap`, $\tau_{\text{local}}$, `DINOv2 floor`) **chỉ trên tập Validation** và khóa cấu hình trong `V2_FROZEN_SELECTION.md` **trước khi chạy lại trên tập Stress Test 8.300 cặp + OpenSet 2.000 cặp + Hard-Neg 76 cặp**.
  3. So sánh trực diện V2 (đã khóa) với V1 Baseline ([BASELINE_RAW_PREDICTIONS.csv](file:///d:/Vifarm_App/BASELINE_RAW_PREDICTIONS.csv)) trên cùng tập test bằng cả Pair-level F1 và Segment-level `tIoU`.

### 5.2. Kế hoạch triển khai đề xuất (18/12 – 24/12/2026)

| Giai đoạn | Thời gian | Nội dung chính | Phân công |
|---|---|---|---|
| **VF-V2-001 (Task hiện tại)** | 18/12/2026 | Kiểm kê, khóa & tái lập Baseline V1, phân tích 36 ca lỗi, đề xuất V2, tạo bài tập cá nhân WP5 | Agent (hạ tầng/kiểm kê/báo cáo) + Sinh viên (tiếp nhận bài tập WP5) |
| **VF-V2-002** | 19/12 – 20/12 | Sinh viên tự hoàn thành `compute_temporal_iou` & `sliding_window_best_match` (pass 100% unit test); tạo tập Validation cục bộ độc lập (không trùng tác giả Stress Test) | Sinh viên (lập trình WP5) + Agent (hỗ trợ kiểm định leakage validation) |
| **VF-V2-003** | 21/12 – 22/12 | Triển khai & so sánh Sliding Window + Segment Merging vs Local DP + DINOv2 Sanity Floor trên tập Validation; khóa cấu hình V2 | Sinh viên + Agent |
| **VF-V2-004** | 23/12/2026 | Chạy đánh giá mù một lần (single-shot locked eval) trên 8.300 Stress + 2.000 OpenSet + 76 Hard-Neg; xuất bảng so sánh V1 vs V2 (Pair F1 + `tIoU@0.5`) | Agent + Sinh viên đối soát |
| **VF-V2-005** | 24/12/2026 | Đóng gói báo cáo cuối kỳ, cập nhật slide bảo vệ (chỉ đưa kết quả đã thực nghiệm), kiểm thử hồi quy không phá vỡ app hiện tại | Sinh viên + Agent |
