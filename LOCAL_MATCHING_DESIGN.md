# LOCAL MATCHING DESIGN — Thiết Kế Kỹ Thuật So Khớp Bản Quyền Cục Bộ - Toàn Cục (V2 Prototype)

**Mã tác vụ:** `VF-V2-002 (WP2–WP5)`  
**Gói mã nguồn:** [research/vf_v2_local_matching/](file:///d:/Vifarm_App/research/vf_v2_local_matching/)  
**Trạng thái:** `PROTOTYPE / DEVELOPMENT` (tách biệt hoàn toàn khỏi pipeline V1 tại [services/video-fingerprint/](file:///d:/Vifarm_App/services/video-fingerprint/)).

---

## 1. Kiến trúc tổng thể Local-Global Matching V2

V2 giữ nguyên hoàn toàn chuỗi trích xuất đặc trưng `1 FPS` của V1 (tái sử dụng `100%` feature cache `times[]`, `hashes[]`, `mirrored_hashes[]`, `embeddings[N, 384]`), giữ nguyên nhánh **Exact SHA-256** và **Global V1**, đồng thời bổ sung tầng so khớp cục bộ (**Local Matching Engine**) và tầng định vị chuẩn hóa (**Temporal Localization**):

```mermaid
flowchart LR
    Q["Query Features\n(SHA-256, pHash, DINOv2 N×384)"] --> T0["Tầng 0: Exact SHA-256\n(Bất biến so với V1)"]
    T0 -- "Match = 1.0" --> OUT["V2 Standardized Segments\n(8 trường bắt buộc + metadata)"]
    T0 -- "Không khớp byte" --> SIM["Ma trận tương đồng khung hình\nS_dino (Q×R), S_phash_norm, S_phash_mir"]
    SIM --> G1["Tầng 1: Global V1 Alignment\n(coverage ≥ 80%, mẫu số q_len)"]
    SIM --> L2["Tầng 2: Local V2 Engine (Độc lập, KHÔNG hard-gate)\n• WP2: Sliding Window (2s..10s)\n• WP3-1: Diagonal Clustering\n• WP3-2: Constrained Local DP"]
    G1 --> HYB["Tầng 3: Hybrid Union + Optional FP Guard\n(DINOv2 Sanity Floor chỉ lọc pHash-only)"]
    L2 --> HYB
    HYB --> LOC["Tầng 4: Temporal Localization (WP5)\nClamping -> Offset-Consistent Merge -> Per-Source t-NMS"]
    LOC --> OUT
```

### Nguyên tắc bất biến đã tuân thủ trong mã nguồn
1. **Không sửa đổi SHA-256 exact matching:** [hybrid_matcher.py](file:///d:/Vifarm_App/research/vf_v2_local_matching/hybrid_matcher.py#L170-L171).
2. **Không dùng pHash làm hard-gate cho DINOv2:** DINOv2 (cả Global lẫn Local) chạy hoàn toàn độc lập với pHash ([hybrid_matcher.py](file:///d:/Vifarm_App/research/vf_v2_local_matching/hybrid_matcher.py#L228-L300)).
3. **Không dùng 1 khung hình đơn lẻ làm bằng chứng đủ:** Mọi phương pháp cục bộ đều yêu cầu `>= 2` khung hình khớp liên tục có thứ tự thời gian và vượt ngưỡng khung hình (`frame_floor` / `short_2frame_min_frame`).
4. **Không tự động kết luận vi phạm:** Đầu ra chỉ là ứng viên (`candidate_only`) kèm khoảng thời gian bằng chứng cho kiểm duyệt viên.

---

## 2. Tầng Ma trận Tương đồng Khung hình ([similarity.py](file:///d:/Vifarm_App/research/vf_v2_local_matching/similarity.py))

Cho video truy vấn $Q$ có $N_q$ khung hình và video nguồn $R$ có $N_r$ khung hình:
- **DINOv2 Cosine Matrix** $S_{\text{dino}} \in [-1, 1]^{N_q \times N_r}$:
  $$S_{\text{dino}}[q, r] = \mathbf{e}_q^\top \mathbf{e}_r, \quad \|\mathbf{e}_q\|_2 = \|\mathbf{e}_r\|_2 = 1$$
- **pHash Hamming Similarity Matrices** $S_{\text{phash}}^{\text{normal}}, S_{\text{phash}}^{\text{mirrored}} \in [0, 1]^{N_q \times N_r}$:
  $$S_{\text{phash}}[q, r] = 1 - \frac{\operatorname{popcount}(h_q \oplus h_r)}{63}$$
- Tối ưu CPU: [PrecomputedFeatureView](file:///d:/Vifarm_App/research/vf_v2_local_matching/similarity.py#L41-L61) giải mã sẵn chuỗi hex `pHash` thành mảng `uint8 (N, 8)` một lần duy nhất; xây dựng đủ 3 ma trận cho cả `10.376` cặp chỉ mất **`~0.70 giây`** trên CPU.

---

## 3. WP2 — Sliding Window Matching ([sliding_window.py](file:///d:/Vifarm_App/research/vf_v2_local_matching/sliding_window.py))

### 3.1. Công thức chấm điểm cục bộ
Với kích thước cửa sổ thời gian $T_w \in \{2, 3, 5, 8, 10\}$ giây (tương ứng $W = \max(2, \operatorname{round}(T_w \cdot f_q))$ khung hình), bước trượt `stride = 1`, vị trí bắt đầu $q_0 \in [0, N_q - W]$, vị trí nguồn $r_0 \ge 0$, và tập giả thuyết tốc độ tương thích V1 $v \in \{0.5, 0.67, 0.8, 1.0, 1.25, 1.5, 2.0\}$:
$$r_k = r_0 + \operatorname{round}\!\big((t_q[q_0 + k] - t_q[q_0]) \cdot v \cdot f_r\big), \quad k \in \{0, \dots, W - 1\}$$
$$\text{score}_{\text{local}}(q_0, r_0, v) = \frac{1}{W} \sum_{k=0}^{W-1} S[q_0 + k,\, r_k]$$

Điểm khác biệt cốt lõi so với V1: mẫu số là **$W$ (độ dài đoạn cục bộ)**, không phải $N_q$ (toàn chiều dài video), và bỏ ràng buộc `coverage >= 80%`.

### 3.2. Kiểm soát chống nhiễu 1 khung hình & tính liên tục
1. **Số khung hình mạnh tối thiểu (`min_strong_frames`):**
   - Với $W = 2$: **cả `2/2` khung hình** phải đạt $S[q_0+k, r_k] \ge \tau_{\text{floor}}$ (ngăn tuyệt đối trường hợp 1 khung hình `0.99` kéo 1 khung hình nhiễu `0.78` vượt ngưỡng).
   - Với $W \ge 3$: ít nhất $\max(2, \lceil \text{min\_strong\_ratio} \cdot W \rceil)$ khung hình phải $\ge \tau_{\text{floor}}$.
2. **Kiểm soát tính liên tục (`consec_weak`):** Với $W \ge 3$, loại bỏ cửa sổ có 2 khung hình liên tiếp rơi dưới $\tau_{\text{floor}} - 0.10$.
3. **Cắt tỉa sớm tương đương toán học (Exact Row-Max Pruning):** Nếu tổng số hàng có $\max_r S[q, r] \ge \tau_{\text{floor}}$ nhỏ hơn `min_strong_frames`, trả về rỗng ngay ở $O(N_q N_r)$ — tăng tốc hơn `50x` trên các cặp âm tính mà không làm thay đổi kết quả toán học.

### 3.3. Phân tích giới hạn `1 FPS` trên đoạn ngắn `2.0s–2.5s` và đối chứng `2 FPS`
- Ở `1 FPS`, lưới lấy mẫu là các mốc nguyên $t \in \{0, 1, 2, \dots\}$.
  - Đoạn chèn `2.0s` tại $[4.0\text{s}, 6.0\text{s}]$ chỉ có đúng **`2` khung hình nội tại** ($t = 4.0, 5.0$); khung hình $t = 6.0$ đã chuyển sang cảnh nền sau (`DINOv2 = 0.016–0.127`).
  - Đoạn chèn `2.5s` lệch pha bán giây tại $[6.5\text{s}, 9.0\text{s}]$ (`s_18663049_123585137_insert_2.5s`) cũng chỉ rơi đúng **`2` mốc nguyên** ($t = 7.0, 8.0$).
  - Hệ quả: Ở `1 FPS`, mọi thuật toán yêu cầu `min_matched_frames >= 3` sẽ bỏ sót **100% (`5/5`)** các ca chèn `2.0s–2.5s`. Để phát hiện ở `1 FPS`, cần tầng `W=2` với ngưỡng chặt hơn (`frame_floor = 0.85, score_threshold = 0.88`).
- Thực nghiệm cô lập `2 FPS` ([experiment_2fps.py](file:///d:/Vifarm_App/research/vf_v2_local_matching/experiment_2fps.py), kết quả tại [results_2fps_dev.json](file:///d:/Vifarm_App/research/vf_v2_local_matching/results_2fps_dev.json)):
  - Khi nâng lên `2 FPS`, cả `5/5` ca chèn `2.0s–2.5s` đều có **`4–5` khung hình khớp liên tục**, đạt **`5/5` Recall** với `min_matched_frames >= 3` và **`mean tIoU = 0.9862`** (`0.9827–1.0000`).
  - **Chi phí trích xuất đo riêng:** trung bình `4.330 ms/video` ở `2 FPS` so với `2.225 ms/video` ở `1 FPS` (tăng **`1.946x`** thời gian CPU và `2x` dung lượng cache embedding). Ngoài ra phát hiện lỗi seek EOF của OpenCV `CAP_PROP_POS_FRAMES` trên video `19409755` tại `27.5s` dưới `2 FPS` — khắc phục bằng đọc khung hình tuần tự.

---

## 4. WP3 — Local Temporal Alignment ([local_alignment.py](file:///d:/Vifarm_App/research/vf_v2_local_matching/local_alignment.py))

Triển khai và đối chứng trực tiếp **2 phương pháp đối chiếu chuỗi cục bộ trên CPU**:

### 4.1. Phương pháp 1 — Diagonal Clustering / Affine Path Chaining (`align_local_diagonal_clustering`)
- **Nguyên lý:** Với mỗi tốc độ $v \in \{0.5, 0.67, 0.8, 1.0, 1.25, 1.5, 2.0\}$ và độ lệch $b$, xét dải đường chéo $r_{\text{nom}}(q) = \operatorname{round}(b + t_q[q] \cdot v \cdot f_r)$ với độ rung cho phép `ref_jitter = ±1` khung hình (giúp hấp thụ mượt các tốc độ nằm giữa lưới như `0.75x` và `1.35x` trong khi vẫn duy trì thứ tự đơn điệu $r_{q} \ge r_{q-1}$).
- Duyệt từng đường chéo có $\ge \text{min\_frames}$ khung hình kích hoạt, nối thành các chuỗi liên tục với dung sai `max_gap_frames = 1`, cắt tỉa biên yếu (`< edge_threshold`), kiểm tra quy tắc đa khung hình (`>= 3` khung hình với $\tau = 0.80$, hoặc `2` khung hình chặt với $\min \ge 0.85, \text{mean} \ge 0.88$).

### 4.2. Phương pháp 2 — Constrained Local Sequence Alignment (`align_local_constrained_dp`)
- **Nguyên lý (Smith-Waterman cục bộ có ràng buộc tốc độ):**
  $$H[q, r] = \max\!\Big(0,\; S[q, r] - \mu,\; \max_{(\Delta_q, \Delta_r, p) \in \mathcal{T}} \big(H[q - \Delta_q, r - \Delta_r] + (S[q, r] - \mu) - p\big)\Big)$$
  trong đó tập bước chuyển $\mathcal{T} = \{(1,1,0),\; (1,2,0.015),\; (2,1,0.015),\; (2,3,0.010),\; (3,2,0.010),\; (2,2,p_{\text{gap}})\}$ bao phủ giải tốc độ $[0.5\text{x}, 2.0\text{x}]$ và cho phép nhảy qua `1` khung hình nhiễu.
- **Truy vết lặp đa đoạn (Iterative Multi-Segment Traceback):** Sau khi truy vết đoạn có $H$ cực đại, đánh dấu che vùng query đã trích xuất và lặp tối đa `max_segments = 6` lần để tách tiếp các đoạn sao chép còn lại trong cùng cặp `(query, ref)`.

### 4.3. Tại sao Sliding Window `W=2s` + Offset-Consistent Merging lại vượt Diagonal Clustering & DP trên `multi_reordered`?
Một phát hiện thực nghiệm quan trọng trong WP3: trên các video `multi_reordered` (3 đoạn từ **cùng một cảnh quay nông nghiệp liên tục** bị đảo thứ tự), tương đồng DINOv2 ngoài đường chéo giữa các cảnh cùng video vẫn cao (`0.82–0.88`). Do đó:
- `Diagonal Clustering` (`frame_threshold = 0.76`) và `Constrained DP` (`mu_penalty = 0.68`) có xu hướng **kéo dài một mạch xuyên qua biên cắt** thành 1 đoạn duy nhất `[0, 10.5s]` thay vì tách 3 đoạn `[0, 3.5s]`, `[3.5, 7.0s]`, `[7.0, 10.5s]`, làm `multi_segment tIoU` tụt xuống `0.483` (Diagonal) và `0.454` (DP).
- Ngược lại, `Sliding Window W=2s` (ngưỡng chặt `frame_floor = 0.85, score_threshold = 0.88`) chỉ kích hoạt trên các đường chéo có độ khớp rất cao (`~0.90–0.99`), sau đó `merge_consistent_segments` **chỉ gộp các cửa sổ cùng quỹ đạo offset** — tách gọn cả 3 đoạn đảo thứ tự và đạt `multi_segment tIoU = 0.789`!

---

## 5. WP4 — Hybrid Local-Global & Cơ chế giảm FP ([hybrid_matcher.py](file:///d:/Vifarm_App/research/vf_v2_local_matching/hybrid_matcher.py))

Bốn biến thể đối chứng:
- **`V1`:** Hybrid Union nguyên bản (`Exact ∪ Global DINOv2 ∪ Global pHash`).
- **`V2-A`:** `V1 ∪ Local Sliding Window DINOv2` (khảo sát riêng `W=3s` và `W=2s`).
- **`V2-B`:** `V1 ∪ Local Temporal Alignment DINOv2` (khảo sát riêng `Diagonal Clustering` và `Constrained DP`).
- **`V2-C`:** Biến thể cục bộ tốt nhất kết hợp **DINOv2 Sanity Floor** (`0.35` trong Development) **chỉ áp dụng khi cặp chỉ khớp `pHash-only`** (`exact_hit = False` và `global/local dinov2_hit = False`).

### Điểm kiểm tra DINOv2 Sanity Floor
Với một cặp chỉ khớp nhánh pHash, tính độ hỗ trợ DINOv2:
$$s_{\text{dino\_support}} = \max\!\big(s_{\text{dino}}^{\text{global}},\; s_{\text{dino}}^{\text{local}},\; \text{mean}_{(q, r) \in E_{\text{phash}}} S_{\text{dino}}[q, r]\big)$$
Nếu $s_{\text{dino\_support}} < \tau_{\text{floor}}$, loại bỏ ứng viên `pHash-only` này. Cách định nghĩa này **không bao giờ chặn nhánh DINOv2** và bảo vệ nguyên vẹn `11/11` ca `pHash-only TP` của V1 (tất cả đều có $s_{\text{dino\_support}} \in [0.459, 0.714]$), đồng thời loại `9/9` ca `pHash-only FP` trên Stress Test ($s_{\text{dino\_support}} \in [0.000, 0.257]$).

---

## 6. WP5 — Temporal Localization ([localization.py](file:///d:/Vifarm_App/research/vf_v2_local_matching/localization.py))

### 6.1. Schema đoạn chuẩn hóa (`DetectedSegment`)
Gồm đủ **8 trường bắt buộc** (`reference_video_id`, `query_start`, `query_end`, `reference_start`, `reference_end`, `similarity_score`, `method`, `model_version`) + **5 trường khuyến nghị** (`matched_frames`, `playback_speed`, `query_coverage`, `reference_coverage`, `evidence_frame_pairs`) + `orientation`, `branch`, `background_contrast`. Mọi mốc thời gian tính bằng **giây** và bị kẹp cứng trong $[0, \text{duration}]$ bởi `clamp_interval()`.

### 6.2. Segment Merging có kiểm soát (`merge_consistent_segments`)
Hai đoạn $A, B$ ($A.\text{query\_start} \le B.\text{query\_start}$) **CHỈ được gộp** khi thỏa đồng thời cả 4 điều kiện:
1. Cùng `reference_video_id`, cùng `branch`, cùng `orientation` (**tuyệt đối không gộp khác nguồn**).
2. Liền kề hoặc chồng lấp trên trục query: $B.\text{query\_start} \le A.\text{query\_end} + \text{max\_gap\_sec}$ (`1.0s`) (**tuyệt đối không gộp đoạn rời rạc**).
3. Tốc độ tương thích: $|v_A - v_B| \le 0.25$.
4. Nhất quán quỹ đạo offset trên trục reference:
   $$|\big(A.\text{ref\_start} + \bar{v} \cdot (B.\text{query\_start} - A.\text{query\_start})\big) - B.\text{ref\_start}| \le 1.5\text{s}$$

### 6.3. Temporal NMS (`temporal_nms`)
Chạy độc lập cho từng `reference_video_id` (không bao giờ loại đoạn của nguồn khác), xếp hạng ưu tiên theo chất lượng điểm + độ dài bằng chứng (`similarity_score + 0.015 * min(matched_frames, 12)`), loại bỏ đoạn dư thừa nếu `query tIoU >= 0.50` hoặc bị chứa `>= 85%`.
