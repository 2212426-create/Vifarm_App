# PERSONAL PRACTICE GUIDE — Bài Tập Lập Trình Nghiên Cứu Độc Lập (VF-V2-001 / WP5)

> **Phạm vi:** Hướng dẫn tự học, tự cài đặt và kiểm thử hai khối thuật toán cốt lõi cho nâng cấp V2 (Local Temporal Alignment & Temporal Localization).
> **Phân định đóng góp:**
> - **Agent thực hiện:** Xây dựng khung bài tập (`student_tasks.py` không chứa lời giải), bộ dữ liệu mẫu (`sample_data/*.json`), bộ unit test (`tests/test_*.py`), và tài liệu hướng dẫn lý thuyết này.
> - **Sinh viên tự thực hiện:** Đọc hiểu lý thuyết, tự cài đặt hoàn chỉnh hai hàm `compute_temporal_iou` và `sliding_window_best_match` trong [student_tasks.py](file:///d:/Vifarm_App/research/vf_v2_practice/student_tasks.py), tự chạy unit test, debug và giải thích kết quả.

---

## 1. Bối cảnh & Mục tiêu học tập

Trong phiên bản **V1 (`vf-hybrid-union-1fps-v1`)**, hàm `align_temporal()` trong [pipeline.py](file:///d:/Vifarm_App/services/video-fingerprint/pipeline.py#L355-L407) tính điểm tương đồng bằng cách lấy tổng điểm trên toàn bộ khung hình khớp rồi **chia cho tổng độ dài video truy vấn (`q_len`)**, đồng thời ép điều kiện phủ toàn cục `coverage >= 80%` (`MIN_QUERY_COVERAGE = 0.80`).

Hệ quả thực nghiệm trên tập Stress Test V1:
- Khi kẻ sao chép chỉ **chèn một đoạn ngắn 2–4.5 giây** vào giữa một video dài 10–15 giây (`short_insert`), tỷ lệ phủ thực tế chỉ vào khoảng `20%–40%`.
- Công thức V1 buộc điểm số bị pha loãng về mức `~0.18–0.41` (thấp hơn rất nhiều ngưỡng DINOv2 `0.7463`), dẫn đến **bỏ sót 11/11 (`100%`) đoạn chèn ngắn**.

Để khắc phục hạn chế này trong **V2**, sinh viên cần nắm vững và tự cài đặt 2 công cụ nền tảng:
1. **Temporal IoU (tIoU):** Thước đo định lượng xem hệ thống định vị mốc thời gian `[query_start, query_end]` (và `[reference_start, reference_end]`) chính xác đến mức nào so với nhãn chuẩn (ground truth).
2. **Sliding Window Local Alignment:** Cơ chế quét cửa sổ trượt độ dài cố định $W$ khung hình trên ma trận tương đồng khung hình $(Q \times R)$ để phát hiện các đoạn sao chép cục bộ mà không bị "pha loãng" bởi phần nền không sao chép.

---

## 2. Kiến thức nền cần nắm vững

### 2.1. Temporal Intersection over Union (tIoU)

Cho hai khoảng thời gian một chiều:
- Khoảng dự đoán: $P = [p_{\text{start}}, p_{\text{end}}]$ với $p_{\text{start}} \le p_{\text{end}}$
- Khoảng chuẩn (Ground Truth): $G = [g_{\text{start}}, g_{\text{end}}]$ với $g_{\text{start}} \le g_{\text{end}}$

Độ dài phần giao (*Intersection*) và phần hợp (*Union*) được định nghĩa:

$$\text{Intersection}(P, G) = \max\Big(0,\; \min(p_{\text{end}}, g_{\text{end}}) - \max(p_{\text{start}}, g_{\text{start}})\Big)$$

$$\text{Union}(P, G) = (p_{\text{end}} - p_{\text{start}}) + (g_{\text{end}} - g_{\text{start}}) - \text{Intersection}(P, G)$$

$$\text{tIoU}(P, G) = \begin{cases} 0.0 & \text{nếu } \text{Union}(P, G) \le 0 \\ \dfrac{\text{Intersection}(P, G)}{\text{Union}(P, G)} & \text{ngược lại} \end{cases}$$

**Trực giác bằng ví dụ thực tế của ViFarm:**
- Giả sử video truy vấn dài `12s`, trong đó chỉ có đoạn `[4.0, 7.0]` (`3s`) là sao chép.
- Nếu thuật toán dự đoán toàn bộ video `[0.0, 12.0]`:
  - $\text{Intersection} = 7.0 - 4.0 = 3.0\text{s}$
  - $\text{Union} = 12.0 + 3.0 - 3.0 = 12.0\text{s}$
  - $\text{tIoU} = 3.0 / 12.0 = 0.25$ (định vị kém, không đạt mốc chuẩn `tIoU >= 0.5`).
- Nếu Sliding Window dự đoán `[4.0, 7.0]`: $\text{tIoU} = 1.0$.

**Các trường hợp biên (Edge Cases) sinh viên bắt buộc phải xử lý:**
1. Khoảng không hợp lệ (`start > end`): ném `ValueError`.
2. Hai khoảng rời nhau (`[0, 3]` và `[5, 8]`) hoặc chỉ chạm một điểm biên (`[0, 4]` và `[4, 8]`): trả về `0.0`.
3. Khoảng có độ dài bằng `0` (`[4, 4]` và `[4, 4]`): tránh lỗi `ZeroDivisionError`, trả về `0.0`.
4. Tính đối xứng: $\text{tIoU}(P, G) = \text{tIoU}(G, P)$ và luôn nằm trong $[0.0, 1.0]$.

---

### 2.2. Ma trận tương đồng khung hình & Cửa sổ trượt (Sliding Window)

Với lấy mẫu `1 FPS`:
- Video truy vấn có $Q$ khung hình tại các mốc thời gian `query_times = [t_0, t_1, ..., t_{Q-1}]`.
- Video nguồn có $R$ khung hình tại các mốc thời gian `ref_times = [s_0, s_1, ..., s_{R-1}]`.
- Ma trận tương đồng $S \in \mathbb{R}^{Q \times R}$ chứa độ tương đồng từng cặp khung hình $S[q][r]$ (ví dụ cosine similarity giữa vector DINOv2 ViT-S/14 đã chuẩn hóa L2, hoặc $1 - \text{Hamming}/63$ với pHash).

**Khác biệt cốt lõi so với V1:**
- **V1 (Global Alignment):** Lấy trung bình trên toàn bộ $Q$ khung hình và yêu cầu ít nhất `80%` số khung hình của query phải khớp.
- **V2 (Sliding Window):** Xét từng cửa sổ con kích thước $W$ khung hình liên tiếp trên query, trượt với bước nhảy `stride` ($S_{\text{step}}$):
  $$q_0 \in \{0,\; S_{\text{step}},\; 2 S_{\text{step}},\; \dots\} \quad \text{sao cho } q_0 + W \le Q$$

Tại mỗi cửa sổ bắt đầu ở $q_0$, với mỗi tốc độ $v \in \text{speeds}$ và mỗi chỉ số bắt đầu nguồn $r_0 \in \{0, 1, \dots, R-1\}$:
- Các chỉ số query: $q_k = q_0 + k$ với $k = 0, 1, \dots, W - 1$.
- Các chỉ số reference tương ứng theo mô hình tuyến tính tốc độ $v$:
  $$r_k = r_0 + \operatorname{round}(k \cdot v)$$
- Một căn chỉnh hợp lệ khi và chỉ khi mọi $r_k$ đều nằm trong biên $0 \le r_k < R$.
- Điểm tương đồng cục bộ của cửa sổ:
  $$\text{score}(q_0, r_0, v) = \frac{1}{W} \sum_{k=0}^{W-1} S[q_0 + k][r_k]$$

**Cách quy đổi sang mốc thời gian đầu ra (giây):**
- `query_start = query_times[q0]`
- `query_end = query_times[q0 + W - 1] + query_step_sec`
- `reference_start = ref_times[r_0]`
- `reference_end = ref_times[r_{W-1}] + ref_step_sec`

**Độ phức tạp tính toán:**
- Số vị trí cửa sổ: $\approx \lceil (Q - W + 1) / \text{stride} \rceil$.
- Tổng số phép tính cho một cặp video: $O\big(\frac{Q}{\text{stride}} \cdot R \cdot |\text{speeds}| \cdot W\big)$.
- Với video ngắn 10–30 giây ở 1 FPS ($Q, R \le 30$, $W = 3$, $|\text{speeds}| \le 7$), số phép cộng chỉ vào khoảng vài nghìn — chạy chưa tới `1 ms` trên CPU!

---

## 3. Cấu trúc thư mục bài tập

Toàn bộ bài tập độc lập nằm tại: [research/vf_v2_practice/](file:///d:/Vifarm_App/research/vf_v2_practice/)

| Tệp | Vai trò |
|---|---|
| [student_tasks.py](file:///d:/Vifarm_App/research/vf_v2_practice/student_tasks.py) | Nơi sinh viên viết code cho `compute_temporal_iou` và `sliding_window_best_match` |
| [sample_data/temporal_iou_samples.json](file:///d:/Vifarm_App/research/vf_v2_practice/sample_data/temporal_iou_samples.json) | 8 ca hợp lệ + 2 ca lỗi biên cho Temporal IoU |
| [sample_data/sliding_window_samples.json](file:///d:/Vifarm_App/research/vf_v2_practice/sample_data/sliding_window_samples.json) | 5 ma trận mẫu (short insert 3s, stride=2, speed=2x, âm tính dưới ngưỡng, query ngắn hơn window) |
| [tests/test_temporal_iou.py](file:///d:/Vifarm_App/research/vf_v2_practice/tests/test_temporal_iou.py) | Unit test kiểm tra tự động hàm Temporal IoU |
| [tests/test_sliding_window.py](file:///d:/Vifarm_App/research/vf_v2_practice/tests/test_sliding_window.py) | Unit test kiểm tra tự động hàm Sliding Window |

---

## 4. Quy trình thực hiện từng bước cho sinh viên

### Bước 1: Chạy thử bộ test trước khi viết code (xác nhận môi trường)
Tại `d:\Vifarm_App\`:
```powershell
& "D:\ViFarm-Research\VF-AI-001\.venv\Scripts\python.exe" -m unittest discover -s research/vf_v2_practice/tests -v
```
Kết quả ban đầu phải báo lỗi `NotImplementedError` cho tất cả các ca test (chứng tỏ khung test đã nạp đúng).

### Bước 2: Tự cài đặt `compute_temporal_iou`
1. Mở [student_tasks.py](file:///d:/Vifarm_App/research/vf_v2_practice/student_tasks.py).
2. Đọc kỹ docstring và các ca mẫu trong [temporal_iou_samples.json](file:///d:/Vifarm_App/research/vf_v2_practice/sample_data/temporal_iou_samples.json).
3. Viết thân hàm `compute_temporal_iou`, sau đó chạy riêng test của hàm này:
   ```powershell
   & "D:\ViFarm-Research\VF-AI-001\.venv\Scripts\python.exe" -m unittest research/vf_v2_practice/tests/test_temporal_iou.py -v
   ```
4. Sửa lỗi cho đến khi toàn bộ 3 nhóm test (8 subTest hợp lệ + 2 subTest báo lỗi + tính đối xứng) đều `OK`.

### Bước 3: Tự cài đặt `sliding_window_best_match`
1. Mở [sliding_window_samples.json](file:///d:/Vifarm_App/research/vf_v2_practice/sample_data/sliding_window_samples.json) và tính nháp bằng tay ca `sw_01_short_insert_3s_speed_1x` để chắc chắn hiểu cách lấy chỉ số `q0 + k` và `r0 + round(k * speed)`.
2. Lưu ý thứ tự kiểm tra hợp lệ đầu vào (validate `window_size`, `stride`, `speeds`, `step_sec`, kích thước `sim_matrix`) trước khi xử lý `Q < window_size` hoặc `R == 0`.
3. Lưu ý cách dùng `int(round(k * speed))` và điều kiện biên `0 <= r_idx < R`.
4. Lưu ý tie-breaking: chỉ cập nhật `best` khi `score > best_score` (so sánh lớn hơn chặt) và `score >= min_score`.
5. Chạy riêng test Sliding Window:
   ```powershell
   & "D:\ViFarm-Research\VF-AI-001\.venv\Scripts\python.exe" -m unittest research/vf_v2_practice/tests/test_sliding_window.py -v
   ```

### Bước 4: Nghiệm thu toàn bộ bài tập cá nhân
```powershell
& "D:\ViFarm-Research\VF-AI-001\.venv\Scripts\python.exe" -m unittest discover -s research/vf_v2_practice/tests -v
```
Đạt yêu cầu khi kết quả in ra `OK` với `0` lỗi và `0` thất bại.

---

## 5. Câu hỏi tự kiểm tra (dành cho phần bảo vệ)

Sau khi pass 100% unit test, sinh viên nên tự trả lời được 4 câu hỏi sau:
1. Tại sao ở ca `sw_01_short_insert_3s_speed_1x`, trung bình toàn cục V1 chỉ khoảng `0.40` (bị bỏ sót) trong khi Sliding Window `W=3` đạt `0.9267`?
2. Khi tăng `stride` từ `1` lên `2` (như ca `sw_02_stride_2_steps`), ta đánh đổi gì giữa tốc độ tính toán và độ chính xác vị trí (tIoU)?
3. Điều gì xảy ra nếu đặt `window_size` quá nhỏ (ví dụ `W=1` hoặc `W=2`) trên tập `Hard-Negative` (hai video máy gặt khác nguồn)?
4. Tại sao `sliding_window_best_match` chỉ trả về **1 cửa sổ tốt nhất** (mức cơ bản), còn trong V2 hoàn chỉnh cần thêm bước **gom cụm / hợp nhất nhiều cửa sổ liên tiếp** (Segment Merging) để định vị đoạn sao chép dài hơn `W` giây hoặc video ghép nhiều nguồn?
