# V2 EXPERIMENT PROTOCOL — Quy Trình Thực Nghiệm & Khóa Cấu Hình (VF-V2-002 -> VF-V2-003)

**Mã tác vụ:** `VF-V2-002 (WP7)`  
**Mục đích:** Chuẩn hóa quy trình đánh giá khoa học, định nghĩa thước đo thống nhất, cơ chế chống rò rỉ dữ liệu và điều kiện khóa cấu hình V2 cho `VF-V2-003`.

---

## 1. Phân định trạng thái kết quả giữa các giai đoạn

| Giai đoạn | Nhãn bắt buộc trên mọi bảng/CSV/JSON | Dữ liệu sử dụng | Ý nghĩa kết luận |
|---|---|---|---|
| **VF-V2-002 (Hiện tại)** | `DEVELOPMENT` (`DEVELOPMENT_ONLY_NOT_FINAL_TEST`) | Tập V1 đã biết (`8.300` Stress + `2.000` Open-Set + `76` Hard-Neg) | Chứng minh tính khả thi thuật toán, so sánh cấu trúc giữa các phương pháp (SW vs Diagonal vs DP), phân tích trade-off FP/FN/Latency. **Chưa đủ cơ sở kết luận V2 vượt trội tổng quát trên production.** |
| **VF-V2-003 — Pha A** | `VALIDATION_SELECTION` | Tập `V2-Val` mới độc lập hoàn toàn (`0` trùng tác giả/nguồn với `Development` và `V2-Test`) | So sánh cuối cùng các ứng viên (`SW-2s`, `Diagonal Clustering`, `Constrained DP`, `DINOv2 Sanity Floor`), chọn siêu tham số và **KHÓA CỨNG** vào `V2_FROZEN_CONFIG.json` + commit hash. |
| **VF-V2-003 — Pha B** | `FINAL_TEST_LOCKED` | Tập `V2-Test` mới mù hoàn toàn (chạy **1 lần duy nhất** sau khi khóa cấu hình) | Báo cáo hiệu năng đối chứng chính thức `V1` vs `V2` để quyết định có tích hợp shadow/production hay không. |

---

## 2. Quy trình 6 bước chuẩn cho `VF-V2-003`

```mermaid
flowchart TD
    S1["Bước 1: Tạo V2-Val & V2-Test tách source_group\n(chạy leakage assertion = 0)"] --> S2["Bước 2: Trích xuất cache 1 FPS (và nhánh 2 FPS nếu cần)\nkhông ghi đè cache V1"]
    S2 --> S3["Bước 3: Quét cấu hình & so sánh biến thể\nCHỈ TRÊN V2-Val"]
    S3 --> S4["Bước 4: Khóa cấu hình V2_FROZEN_CONFIG.json\n(ghi SHA-256 + git commit, CẤM sửa sau mốc này)"]
    S4 --> S5["Bước 5: Đánh giá mù 1 lần (single-shot)\ntrên V2-Test cho cả V1 và V2 đã khóa"]
    S5 --> S6["Bước 6: Nghiệm thu tiêu chí Go/No-Go\n(không tự động sửa threshold nếu kết quả thấp)"]
```

### Quy tắc kỷ luật cứng
1. **Không quay lại sửa ngưỡng sau Bước 5:** Nếu trên `V2-Test` phát sinh FP/FN mới, phải báo cáo trung thực trong bảng lỗi `FINAL_TEST`, tuyệt đối không tinh chỉnh lại ngưỡng rồi chạy lại trên `V2-Test`.
2. **Không đổi ngưỡng vì Demo Kit:** Mọi kiểm thử Demo Kit chỉ là smoke/integration check sau khi khóa cấu hình.
3. **Giữ nguyên chính sách Auto-Hold & Candidate-Only:** Không kết luận vi phạm tự động chỉ từ `similarity_score`; mọi phát hiện nhánh pHash/DINOv2 (global và local) đều giữ `reviewSignal = "candidate_only"` cho kiểm duyệt viên.

---

## 3. Định nghĩa chính thức các thước đo (Mẫu số & Xử lý đoạn bỏ sót)

Để loại bỏ mọi sai lệch cách tính giữa các phiên bản, `VF-V2-002` và `VF-V2-003` dùng cùng bộ định nghĩa cài đặt tại [metrics.py](file:///d:/Vifarm_App/research/vf_v2_local_matching/metrics.py):

### 3.1. Thước đo cấp từng cặp (Pair-Level)
- **Mẫu số:** Toàn bộ các cặp `(query_video_id, reference_video_id)` trong split (ví dụ `8.300` cặp Stress Test = `99` cặp dương + `8.201` cặp âm; `2.000` cặp Open-Set = `2.000` cặp âm; `76` cặp Hard-Negative có hướng = `76` cặp âm).
- Một cặp được dự đoán dương tính (`pred = 1`) khi có ít nhất 1 nhánh hợp lệ vượt ngưỡng và sinh `>= 1` đoạn (`DetectedSegment`).
- $\text{Precision} = \frac{TP}{TP + FP}$, $\text{Recall} = \frac{TP}{TP + FN}$, $F_1 = \frac{2 \cdot P \cdot R}{P + R}$.
- **Short Insert Focal Recall:** Mẫu số = tổng số cặp dương **chứa đoạn chèn ngắn (`focal_source`)** (ở tập Dev = `11` cặp).
- **Short Insert All-Positive Recall:** Mẫu số = toàn bộ cặp dương trong các truy vấn chèn ngắn (gồm cả `focal_source` và `background_source`; ở tập Dev = `22` cặp).
- **Multi-Segment Pair Recall:** Mẫu số = toàn bộ cặp dương trong nhóm `multi_segment` (ở tập Dev = `15` cặp).

### 3.2. Thước đo cấp từng đoạn (Segment-Level Localization)
- **Khớp 1-1 (Greedy 1-to-1 Matching):** Với mỗi cặp dương `(query, ref)`, ghép 1-1 các đoạn dự đoán với các đoạn Ground Truth của cùng `reference_video_id` theo thứ tự giảm dần `query_tIoU` (phá vỡ hòa bằng `ref_tIoU`, chỉ ghép nếu `query_tIoU > 0`).
- **Temporal IoU (1D):**
  $$\text{tIoU}([a_s, a_e], [b_s, b_e]) = \frac{\max(0, \min(a_e, b_e) - \max(a_s, b_s))}{(a_e - a_s) + (b_e - b_s) - \max(0, \min(a_e, b_e) - \max(a_s, b_s))}$$
- **Mean Temporal IoU (`strict_all_gt`):**
  - **Mẫu số:** Tổng số đoạn Ground Truth trong nhóm đánh giá (ví dụ toàn bộ `120` đoạn GT trên `83` truy vấn Dev, hoặc `11` đoạn GT focal short insert, hoặc `25` đoạn GT `multi_segment`).
  - **Xử lý đoạn bỏ sót:** Mọi đoạn GT không có đoạn dự đoán tương ứng (FN ở cấp cặp hoặc thiếu đoạn ở cấp multi-segment) nhận **`tIoU = 0.0`**.
- **Mean Temporal IoU (`matched_only`):**
  - **Mẫu số:** Chỉ các đoạn GT đã ghép được đoạn dự đoán (`tIoU > 0`). Luôn báo cáo song song với `matched_segment_count / gt_segment_count` để tránh che giấu đoạn bỏ sót.
- **Temporal Recall@IoU 0.5 và Recall@IoU 0.7:**
  - **Mẫu số:** Tổng số đoạn GT trong nhóm (cùng mẫu số `strict_all_gt`).
  - Một đoạn GT tính là đúng nếu được ghép 1-1 với `query_tIoU >= 0.50` (hoặc `>= 0.70`). Đoạn bỏ sót tính là `0`.
- **Start / End Localization Error (giây):**
  - $\text{StartErr} = |t^{\text{pred}}_{\text{start}} - t^{\text{gt}}_{\text{start}}|$, $\text{EndErr} = |t^{\text{pred}}_{\text{end}} - t^{\text{gt}}_{\text{end}}|$.
  - **Mẫu số:** Số đoạn GT ghép được (`matched_segment_count`), vì đoạn bỏ sót không có biên dự đoán — luôn đi kèm cột `missed_segment_count`.

### 3.3. Thước đo hệ thống (Latency & Peak Memory)
- **Latency:** Đo thời gian thực thi không bật profiler/tracemalloc (`time.perf_counter()`), báo cáo tổng thời gian, `ms/cặp` và ước lượng `ms/truy vấn` trên Gallery `100` nguồn (tách riêng thời gian trích xuất đặc trưng nếu chạy `2 FPS`).
- **Peak Memory:** Đo riêng đỉnh heap Python (`tracemalloc.get_traced_memory()`) trên 1 lần quét chuẩn `1 query x 100 gallery` để không làm méo số đo latency.

---

## 4. Tiêu chí nghiệm thu đề xuất cho quyết định Go/No-Go tại `VF-V2-003`

*(Lưu ý: Đây là **ngưỡng mục tiêu đề xuất cho Final Test ở VF-V2-003**, tách biệt hoàn toàn với kết quả thực nghiệm Development của VF-V2-002).*

1. **Short Insert Recall (`2s–10s`) trên `V2-Test`:** tăng rõ rệt so với V1 (`>= 80%` trên nhóm `3s–10s`, và đánh giá trung thực nhóm `2s` ở `1 FPS` vs `2 FPS`).
2. **Open-Set False Accept Rate trên `V2-Test`:** `0%` (hoặc `<= 1%` ở cấp cặp kèm ghi nhận nguyên nhân).
3. **Hard-Negative FP trên `V2-Test`:** không xấu đi đáng kể so với V1; mọi ca FP ngữ nghĩa được giữ ở mức `candidate_only`.
4. **Localization trên `V2-Test`:** `Temporal Recall@IoU 0.5 >= 0.70` trên các đoạn sao chép cục bộ (`short_insert` + `multi_segment`).
5. **Latency CPU:** thời gian so khớp `< 500 ms / truy vấn` trên Gallery `100` nguồn (không tính thời gian decode MP4/DINOv2 nếu giữ `1 FPS`).
