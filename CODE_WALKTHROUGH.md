# CODE WALKTHROUGH — Hướng Dẫn Học & Hiểu Mã Nguồn Prototype V2 (WP8)

**Tài liệu bàn giao học tập cho sinh viên** sau khi đóng băng ứng dụng ViFarm V1.  
**Phạm vi:** Gói nghiên cứu độc lập [research/vf_v2_local_matching/](file:///d:/Vifarm_App/research/vf_v2_local_matching/) (không đụng chạm mã nguồn V1 tại [services/video-fingerprint/](file:///d:/Vifarm_App/services/video-fingerprint/) và không giải thay bài tập cá nhân tại [research/vf_v2_practice/](file:///d:/Vifarm_App/research/vf_v2_practice/)).

---

## 1. Sơ đồ luồng xử lý tổng thể

```mermaid
flowchart TD
    A["1. cache_loader.py\nNạp & xác minh 203 video cache 1 FPS\n(times, hashes, mirrored_hashes, embeddings N×384)"] --> B["2. similarity.py\nDựng 3 ma trận khung hình (Q×R)\nS_dino, S_phash_normal, S_phash_mirrored"]
    B --> C1["3a. hybrid_matcher.py :: v1_align_temporal\nNhánh Global V1 (coverage ≥ 80%, chia q_len)"]
    B --> C2["3b. sliding_window.py :: sliding_window_match\nNhánh WP2 Sliding Window (W = 2s..10s)"]
    B --> C3["3c. local_alignment.py\nNhánh WP3 Diagonal Clustering / Constrained DP"]
    C2 --> D["4. localization.py\nclamp_interval -> merge_consistent_segments -> temporal_nms"]
    C3 --> D
    C1 --> E["5. hybrid_matcher.py :: match_pair_hybrid\nHợp nhất V1/V2-A/V2-B/V2-C + DINOv2 Sanity Floor (chỉ pHash-only)"]
    D --> E
    E --> F["6. metrics.py & run_dev_experiments.py\nTính Pair F1, Short-Insert Recall, tIoU@0.5/0.7, Latency & xuất CSV/JSON"]
```

---

## 2. Bản đồ File, Hàm quan trọng và Số dòng mã nguồn chính xác

| File | Hàm / Lớp trọng tâm | Số dòng | Vai trò cốt lõi |
|---|---|---:|---|
| [cache_loader.py](file:///d:/Vifarm_App/research/vf_v2_local_matching/cache_loader.py) | `load_cached_feature` | [L99–L177](file:///d:/Vifarm_App/research/vf_v2_local_matching/cache_loader.py#L99-L177) | Đọc JSON cache pHash + DINOv2, kiểm tra SHA-256, phiên bản, kích thước `(N, 384)`, chuẩn L2 `≈ 1.0`, thứ tự đơn điệu `times[]`. |
| [cache_loader.py](file:///d:/Vifarm_App/research/vf_v2_local_matching/cache_loader.py) | `load_v1_dataset_from_cache` | [L237–L384](file:///d:/Vifarm_App/research/vf_v2_local_matching/cache_loader.py#L237-L384) | Xác minh `config.py`/`pipeline.py`/weights V1 bất biến, nạp đủ `203` video, đối chiếu chéo `100/100` runtime blobs (`max_diff = 0.0`). |
| [similarity.py](file:///d:/Vifarm_App/research/vf_v2_local_matching/similarity.py) | `phash_similarity_matrix_from_bytes` | [L24–L30](file:///d:/Vifarm_App/research/vf_v2_local_matching/similarity.py#L24-L30) | Tính ma trận pHash `1 - popcount(XOR) / 63.0` dạng vector NumPy. |
| [similarity.py](file:///d:/Vifarm_App/research/vf_v2_local_matching/similarity.py) | `dinov2_similarity_matrix` | [L41–L46](file:///d:/Vifarm_App/research/vf_v2_local_matching/similarity.py#L41-L46) | Tính ma trận cosine $S_{\text{dino}} = E_q E_r^\top$ shape `(Q, R)`. |
| [sliding_window.py](file:///d:/Vifarm_App/research/vf_v2_local_matching/sliding_window.py) | `sliding_window_match` | [L45–L183](file:///d:/Vifarm_App/research/vf_v2_local_matching/sliding_window.py#L45-L183) | Cửa sổ trượt vector hóa qua `W` giây và `7` giả thuyết tốc độ khóa `ALIGN_SPEEDS = (0.5, 0.67, 0.8, 1.0, 1.25, 1.5, 2.0)`, cắt tỉa sớm tương đương toán học, kiểm soát đa khung hình & tính liên tục. |
| [local_alignment.py](file:///d:/Vifarm_App/research/vf_v2_local_matching/local_alignment.py) | `_segment_passes_evidence_rules` | [L59–L81](file:///d:/Vifarm_App/research/vf_v2_local_matching/local_alignment.py#L59-L81) | Luật bằng chứng đa khung hình: cấm tuyệt đối 1 khung hình; đoạn 2 khung hình đòi hỏi cả `2/2 >= 0.85` và `mean >= 0.88`. |
| [local_alignment.py](file:///d:/Vifarm_App/research/vf_v2_local_matching/local_alignment.py) | `align_local_diagonal_clustering` | [L98–L273](file:///d:/Vifarm_App/research/vf_v2_local_matching/local_alignment.py#L98-L273) | WP3-1: Gom cụm đường chéo affine theo 7 tốc độ `(0.5, 0.67, 0.8, 1.0, 1.25, 1.5, 2.0)` kèm `±1` jitter (giúp dung nạp cả tốc độ kiểm thử ngoài lưới như `0.75x`, `1.35x`) và nối chuỗi với `max_gap = 1`. |
| [local_alignment.py](file:///d:/Vifarm_App/research/vf_v2_local_matching/local_alignment.py) | `align_local_constrained_dp` | [L276–L437](file:///d:/Vifarm_App/research/vf_v2_local_matching/local_alignment.py#L276-L437) | WP3-2: Quy hoạch động cục bộ Smith-Waterman có ràng buộc bước chuyển tốc độ và truy vết lặp đa đoạn (`max_segments = 6`). |
| [localization.py](file:///d:/Vifarm_App/research/vf_v2_local_matching/localization.py) | `DetectedSegment` & `build_segment_from_pairs` | [L11–L172](file:///d:/Vifarm_App/research/vf_v2_local_matching/localization.py#L11-L172) | Schema 8 trường bắt buộc + 5 trường khuyến nghị, kẹp biên `[0, duration]`, tính `background_contrast`. |
| [localization.py](file:///d:/Vifarm_App/research/vf_v2_local_matching/localization.py) | `_are_segments_mergeable` & `merge_consistent_segments` | [L175–L329](file:///d:/Vifarm_App/research/vf_v2_local_matching/localization.py#L175-L329) | Gộp cửa sổ cùng nguồn, cùng hướng, cùng tốc độ, cùng quỹ đạo offset; cấm gộp đoạn rời rạc hoặc khác nguồn. |
| [localization.py](file:///d:/Vifarm_App/research/vf_v2_local_matching/localization.py) | `temporal_nms` | [L332–L377](file:///d:/Vifarm_App/research/vf_v2_local_matching/localization.py#L332-L377) | Temporal NMS độc lập theo từng `reference_video_id` (`tIoU >= 0.50` hoặc chứa `>= 85%`). |
| [hybrid_matcher.py](file:///d:/Vifarm_App/research/vf_v2_local_matching/hybrid_matcher.py) | `v1_align_temporal` | [L43–L98](file:///d:/Vifarm_App/research/vf_v2_local_matching/hybrid_matcher.py#L43-L98) | Bản sao tương đương bit-exact với V1 (`pipeline.py:355-407`) để đối chứng. |
| [hybrid_matcher.py](file:///d:/Vifarm_App/research/vf_v2_local_matching/hybrid_matcher.py) | `match_pair_hybrid` | [L172–L518](file:///d:/Vifarm_App/research/vf_v2_local_matching/hybrid_matcher.py#L172-L518) | Điều phối đủ 4 tầng (`Exact`, `Global V1`, `Local V2`, `DINOv2 Sanity Floor`) cho mọi biến thể `V1`, `V2-A`, `V2-B`, `V2-C`. |
| [metrics.py](file:///d:/Vifarm_App/research/vf_v2_local_matching/metrics.py) | `match_predicted_to_gt_segments` & `evaluate_variant_results` | [L49–L327](file:///d:/Vifarm_App/research/vf_v2_local_matching/metrics.py#L49-L327) | Tính đủ Pair metrics + Segment metrics (`strict_all_gt` với đoạn bỏ sót = `0.0`, `R@IoU 0.5/0.7`, `Start/End Error`). |
| [run_dev_experiments.py](file:///d:/Vifarm_App/research/vf_v2_local_matching/run_dev_experiments.py) | `main` & `_run_wp4_ablations` | [L308–L798](file:///d:/Vifarm_App/research/vf_v2_local_matching/run_dev_experiments.py#L308-L798) | Chạy toàn bộ khảo sát cửa sổ, 8 biến thể, 3 bảng ablation WP4 và xuất đủ 5 file JSON/CSV. |
| [experiment_2fps.py](file:///d:/Vifarm_App/research/vf_v2_local_matching/experiment_2fps.py) | `_extract_dinov2_at_fps` & `main` | [L54–L287](file:///d:/Vifarm_App/research/vf_v2_local_matching/experiment_2fps.py#L54-L287) | Thực nghiệm cô lập `2 FPS` vs `1 FPS` trên 5 ca chèn `2.0s–2.5s`, tách riêng chi phí trích xuất. |

---

## 3. Giải thích các công thức chính

1. **Tương đồng khung hình DINOv2 (Cosine):**
   $$S_{\text{dino}}[q, r] = \sum_{d=1}^{384} e_{q, d} \cdot e_{r, d}$$
   Vì mọi vector đã chuẩn hóa L2 ($\|e\|_2 = 1$), tích vô hướng chính là cosine similarity trong $[-1, 1]$.
2. **Tương đồng khung hình pHash 63-bit:**
   $$S_{\text{phash}}[q, r] = 1 - \frac{d_H(h_q, h_r)}{63}$$
   Trong đó $d_H$ là khoảng cách Hamming trên 63 bit hệ số DCT (đã bỏ hệ số DC).
3. **Điểm Global V1 vs Điểm Local V2 (Lý do V1 bỏ sót đoạn ngắn):**
   - **V1:** $\text{score}_{\text{V1}} = \frac{1}{N_q} \sum_{q \in \text{valid}} S[q, r(q)]$ kèm điều kiện $|\text{valid}| \ge 0.80 N_q$. Với đoạn chèn 2s (`2` frames điểm `0.99`) trong video `10s` (`10` frames): $\text{score}_{\text{V1}} \approx \frac{1.98}{10} \approx 0.20 \ll 0.7463$.
   - **V2 Sliding Window:** $\text{score}_{\text{V2}}(q_0, r_0, v) = \frac{1}{W} \sum_{k=0}^{W-1} S[q_0+k, r_k]$. Với $W=2$: $\text{score}_{\text{V2}} = \frac{0.994 + 0.993}{2} = 0.9935 \ge 0.88$.
4. **Quy hoạch động cục bộ (Constrained Local DP):**
   $$H[q, r] = \max\!\Big(0,\; S[q,r] - \mu,\; \max_{(\Delta_q, \Delta_r, p)} \big(H[q-\Delta_q, r-\Delta_r] + S[q,r] - \mu - p\big)\Big)$$
   Hằng số trừ nền $\mu = 0.68$ đảm bảo các khung hình nền không khớp (có $S < 0.68$) làm giảm điểm tích lũy về `0`, tự động cắt đúng biên đoạn sao chép.
5. **Temporal IoU 1D:**
   $$\text{tIoU}([a_s, a_e], [b_s, b_e]) = \frac{\max(0, \min(a_e, b_e) - \max(a_s, b_s))}{(a_e - a_s) + (b_e - b_s) - \max(0, \min(a_e, b_e) - \max(a_s, b_s))}$$

---

## 4. Ví dụ đầu vào & đầu ra thực tế (Từ dữ liệu thật đã chạy)

### Ví dụ 1 — Đoạn chèn ngắn `2.0s` (`b06_49374604_148466901_insert2s` vs nguồn `49374604`)
- **Đầu vào:** Video truy vấn dài `9.96s` (`10` khung hình `1 FPS`) có chèn `2.0s` của nguồn `49374604` tại `[4.0s, 6.0s]` (ứng với `[1.0s, 3.0s]` của nguồn).
- **Ma trận DINOv2 tại vị trí chèn:** `q=4 (4.0s) -> r=1 (1.0s): 0.9936`, `q=5 (5.0s) -> r=2 (2.0s): 0.9934`; các khung hình nền xung quanh (`q=3`, `q=6`): `< 0.02`.
- **Đầu ra V1:** `predicted_positive = False` (`v1_dinov2_score = 0.1972`, `v1_phash_score = 0.5905`) -> **FN**.
- **Đầu ra V2-C (`V2C_sliding_window_2s_plus_dino_sanity_floor`):**
  ```json
  {
    "reference_video_id": "49374604",
    "query_start": 3.98,
    "query_end": 6.02,
    "reference_start": 1.0,
    "reference_end": 3.0,
    "similarity_score": 0.993521,
    "method": "local_sliding_window_dinov2_w2s",
    "model_version": "vf-hybrid-local-v2.0-dev-dinov2-vits14-7764ea0f",
    "matched_frames": 2,
    "playback_speed": 1.0,
    "query_coverage": 0.2048,
    "reference_coverage": 0.119,
    "evidence_frame_pairs": [[4, 1, 0.9936], [5, 2, 0.9934]]
  }
  ```
  -> **TP**, `query_tIoU = 0.9817`!

### Ví dụ 2 — Báo giả `pHash-only` bị lọc sạch (`s_15850315_aspect_change` vs `98197543`)
- **Đầu vào:** Video `s_15850315_aspect_change` có viền đen letterbox, khớp nhầm pHash `0.7354` với nguồn đài phun nước `98197543`, nhưng DINOv2 chỉ đạt `0.1692`.
- **Đầu ra V1:** `predicted_positive = True` (`matched_by = ["phash"]`) -> **FP**.
- **Đầu ra V2-C:** `s_dino_support = 0.1692 < 0.35` -> `phash_only_filtered_by_floor = True`, `predicted_positive = False` -> **TN** (loại bỏ FP).

---

## 5. Phân tích nhanh các trường hợp V2-C vẫn thất bại ([V2_FAILURE_ANALYSIS.csv](file:///d:/Vifarm_App/V2_FAILURE_ANALYSIS.csv))

Trên `10.376` cặp Development, `V2-C` giảm tổng số lỗi từ `36` ca của V1 xuống còn **`14` ca** (`12` FN trên Stress + `2` FP trên Hard-Negative, `0` FP trên Stress và Open-Set):
1. **`7` FN `heavy_crop` (`40%`):** Cache V1 chỉ lưu CLS token `(N, 384)` nên cắt mất 40% khung hình làm cosine CLS tụt xuống `0.506–0.675`. Giải quyết triệt để cần đặc trưng patch-level ở tương lai (nằm ngoài phạm vi tái sử dụng cache CLS).
2. **`3` FN `aspect_change` (`portrait_border`):** Viền đen pillarbox chiếm phần lớn khung `224×224`. Có thể khắc phục phía query bằng bước tự cắt viền đen (`auto-crop`) mà không cần lập lại chỉ mục Gallery.
3. **`1` FN `mirror_crop` (`s_147697554_mirror_crop`):** DINOv2 V1 chỉ trích xuất khung hình gốc, chưa trích xuất bản lật ngang (khác với pHash).
4. **`1` FN nền bị cắt đôi (`b06_19409755_161087167_insert2s` vs `161087167`):** Điểm từng khung hình nền chỉ đạt `0.77–0.818`, dưới ngưỡng chặt `0.85/0.88` của nhánh `W=2s` (nhưng chính nguồn chèn `19409755` trong video này ĐÃ được V2-C bắt đúng với `tIoU = 0.9817`).
5. **`2` FP Hard-Negative (`51833130` vs `106640528`, `51833130` vs `new_45479793`):** Hai cảnh flycam máy gặt Claas khác tác giả nhưng tương đồng ngữ nghĩa toàn khung (`DINOv2 = 0.776–0.802`). Thực nghiệm chứng minh lọc theo contrast sẽ làm mất `4` TP thật nên giữ nguyên chính sách `candidate_only` để con người duyệt.

---

## 6. Hướng dẫn tái lập thực nghiệm từng bước

```powershell
# 1. Đứng tại thư mục gốc repo (nhánh research/vf-v2-002)
cd D:\Vifarm_App

# 2. Xác minh toàn vẹn 203 cache 1 FPS & đối chiếu 100/100 runtime blobs
python -m research.vf_v2_local_matching.cache_loader

# 3. Chạy toàn bộ unit test (13 tests, dùng dữ liệu cache thật)
python -m unittest discover -s research/vf_v2_local_matching/tests -v

# 4. Tái lập toàn bộ benchmark Development (10.376 cặp, xuất 5 file JSON/CSV)
python -u -m research.vf_v2_local_matching.run_dev_experiments

# 5. (Tùy chọn) Tái lập thực nghiệm 2 FPS trên 5 ca chèn 2.0s-2.5s (cần venv có PyTorch)
& "D:\ViFarm-Research\VF-AI-001\.venv\Scripts\python.exe" -u research/vf_v2_local_matching/experiment_2fps.py
```

> **Lưu ý bài tập cá nhân sinh viên:** Thư mục [research/vf_v2_practice/](file:///d:/Vifarm_App/research/vf_v2_practice/) vẫn giữ nguyên trạng (`NotImplementedError` cho 2 hàm sinh viên tự làm). Sinh viên đọc tài liệu này để nắm nguyên lý, sau đó tự cài đặt trong `student_tasks.py` và tự chạy `python -m unittest discover -s research/vf_v2_practice/tests -v`.

---

## 7. Mở rộng VF-V2-003/004 — Chuỗi Dataset Độc Lập, Retrieval, Freeze & Final Benchmark

Gói đánh giá độc lập nằm tại [research/vf_v2_benchmark/](file:///d:/Vifarm_App/research/vf_v2_benchmark/):

| File | Hàm / Lớp trọng tâm | Số dòng | Vai trò |
|---|---|---:|---|
| [wp1_evidence_audit.py](file:///d:/Vifarm_App/research/vf_v2_local_matching/wp1_evidence_audit.py) | `run_wp1_audit` | [L31–L169](file:///d:/Vifarm_App/research/vf_v2_local_matching/wp1_evidence_audit.py#L31-L169) | Kiểm toán độc lập raw CSV & checksums của `VF-V2-002` (`PASS_EXACT_MATCH`). |
| [wp2_collect_unseen_sources.py](file:///d:/Vifarm_App/research/vf_v2_benchmark/wp2_collect_unseen_sources.py) | `build_existing_source_inventory`, `extract_1fps_to_v2_cache`, `main` | [L58–L647](file:///d:/Vifarm_App/research/vf_v2_benchmark/wp2_collect_unseen_sources.py#L58-L647) | Kiểm kê `110` nguồn V1 + tải & chuẩn hóa `43` nguồn Wikimedia CC mới (`unseen_source`) + lọc near-duplicate. |
| [wp3_generate_datasets.py](file:///d:/Vifarm_App/research/vf_v2_benchmark/wp3_generate_datasets.py) | `_run_ffmpeg_job`, `_plan_split_jobs`, `_build_hard_neg_contact_sheet` | [L76–L697](file:///d:/Vifarm_App/research/vf_v2_benchmark/wp3_generate_datasets.py#L76-L697) | Sinh `86` Val + `86` Test truy vấn có hash `.recipe.sha256`, `44` Val HN + `34` Test HN, và contact sheets kiểm nhãn trực quan. |
| [wp4_leakage_gate.py](file:///d:/Vifarm_App/research/vf_v2_benchmark/wp4_leakage_gate.py) | `_collect_split_sets`, `main` | [L56–L263](file:///d:/Vifarm_App/research/vf_v2_benchmark/wp4_leakage_gate.py#L56-L263) | Cổng chống rò rỉ 5 cấp (`source_id`, `author`, `sha256`, `background_source`, near-duplicate `4.762` cặp) -> `PASS_ZERO_LEAKAGE`. |
| [extended_eval.py](file:///d:/Vifarm_App/research/vf_v2_benchmark/extended_eval.py) | `FramePeakCandidateIndex`, `match_gt_and_pred_segments_extended`, `summarize_extended_evaluation` | [L51–L562](file:///d:/Vifarm_App/research/vf_v2_benchmark/extended_eval.py#L51-L562) | Tầng truy hồi `Frame-Peak Top-2` (không global hard-gate) + bộ thước đo mở rộng WP8 (Query/Ref/Joint tIoU, Segment P/R/F1, Duplicate/Unmatched, Recall@K). |
| [wp5_validation_selection.py](file:///d:/Vifarm_App/research/vf_v2_benchmark/wp5_validation_selection.py) | `build_validation_candidates`, `_run_val_2fps_cost_benefit`, `main` | [L89–L448](file:///d:/Vifarm_App/research/vf_v2_benchmark/wp5_validation_selection.py#L89-L448) | Chỉ đọc `V2_VAL_MANIFEST.json` (tuyệt đối không đọc Final Test), so sánh 11 ứng viên + đối chứng `2 FPS`. |
| [wp6_freeze_config.py](file:///d:/Vifarm_App/research/vf_v2_benchmark/wp6_freeze_config.py) | `main` | [L39–L227](file:///d:/Vifarm_App/research/vf_v2_benchmark/wp6_freeze_config.py#L39-L227) | Khóa mật mã `V2_FROZEN_CONFIG.json`, `V2_FROZEN_SELECTION.md`, `V2_FREEZE_CHECKSUMS.sha256`. |
| [wp7_final_benchmark.py](file:///d:/Vifarm_App/research/vf_v2_benchmark/wp7_final_benchmark.py) | `_verify_freeze_checksums`, `main` | [L56–L487](file:///d:/Vifarm_App/research/vf_v2_benchmark/wp7_final_benchmark.py#L56-L487) | Xác minh checksum khóa fail-closed, chạy Final Benchmark trên cấu hình đã khóa (`LOCKED_CONFIG_FINAL_TEST_AFTER_DATA_BUGFIX` — đã chạy lại sau khi vá 4 file MP4 lệch ground truth, không sửa ngưỡng; đối chứng `V1` vs `V2 Frozen` Exhaustive & Retrieval Top-15, tách riêng `unseen_source` vs `held_out_transformation`). |
| [wp9_performance_benchmark.py](file:///d:/Vifarm_App/research/vf_v2_benchmark/wp9_performance_benchmark.py) | `get_process_rss_mb`, `main` | [L74–L356](file:///d:/Vifarm_App/research/vf_v2_benchmark/wp9_performance_benchmark.py#L74-L356) | Đo Latency A/B/C/D/E (Mean/P50/P95), Process RSS Win32 64-bit thực (`445.8 MB` peak), DINOv2 Model RSS (`+333.3 MB`), và mở rộng Gallery `25..1.000` nguồn. |

### Hướng dẫn tái lập toàn bộ chuỗi `VF-V2-003/004`

```powershell
# Dùng Python trong venv có PyTorch + imageio_ffmpeg
$PY = "D:\ViFarm-Research\VF-AI-001\.venv\Scripts\python.exe"

# 1. WP1: Kiểm toán lại bằng chứng VF-V2-002
& $PY -m research.vf_v2_local_matching.wp1_evidence_audit

# 2. WP4: Kiểm định lại Leakage Gate & checksums bất biến
& $PY -m research.vf_v2_benchmark.wp4_leakage_gate

# 3. WP5: Tái lập lựa chọn trên tập Validation (KHÔNG đọc Final Test)
& $PY -m research.vf_v2_benchmark.wp5_validation_selection

# 4. WP6: Xác minh / khóa cấu hình V2_FROZEN_CONFIG.json
& $PY -m research.vf_v2_benchmark.wp6_freeze_config

# 5. WP7-WP8: Chạy Final Benchmark độc lập đối chứng V1 vs V2 Frozen
& $PY -m research.vf_v2_benchmark.wp7_final_benchmark

# 6. WP9: Đo lại latency A/B/C/D/E, Process RSS thực & Gallery scaling
& $PY -m research.vf_v2_benchmark.wp9_performance_benchmark

# 7. Chạy toàn bộ unit tests (prototype + benchmark integrity)
& $PY -m unittest discover -s research/vf_v2_local_matching/tests -v
& $PY -m unittest discover -s research/vf_v2_benchmark/tests -v
```


---

## Phần 3 — Bản Đồ Mã Nguồn Tích Hợp Đóng Băng (`rc/copyright-v2-release` @ `9eac795`)

Toàn bộ đường dẫn và số dòng dưới đây đã được đối chiếu trực tiếp trên nhánh Release Candidate đóng băng `rc/copyright-v2-release` (commit `9eac795d030fd25a033d84006f190a723df6c9bb`, đã push lên `origin/rc/copyright-v2-release`):

| Tệp mã nguồn (trên `rc/copyright-v2-release`) | Hàm / Lớp trọng tâm | Số dòng xác minh | Vai trò trong hệ thống tích hợp |
|---|---|---:|---|
| [services/video-fingerprint/v2_config.py](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/services/video-fingerprint/v2_config.py) | `V2_ALGORITHM_VERSION`, `V2_CONFIG_HASH`, `resolve_model_dir`, `resolve_processing_mode` | [L28–L123](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/services/video-fingerprint/v2_config.py#L28-L123) | Hằng số cấu hình khóa `vf-hybrid-local-v2.0-frozen-rc1` (`0.86 / 0.82 / 0.35`, `W=2`, `Top-15`) và chuẩn hóa 3 mode (`V1_ONLY`, `V2_SHADOW`, `V2_ASSISTED_REVIEW`). |
| [services/video-fingerprint/v2_matcher.py](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/services/video-fingerprint/v2_matcher.py) | `compute_temporal_iou`, `merge_consistent_segments_v2`, `temporal_nms_v2`, `sliding_window_match_v2`, `FramePeakRetriever`, `match_pair_v2`, `match_against_gallery_v2` | [L63–L971](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/services/video-fingerprint/v2_matcher.py#L63-L971) | Bản port tự chứa đạt parity **`86×116` (`0.0000000000` sai số)** so với bản nghiên cứu; bao gồm truy hồi `Frame-Peak Top-15` ([L589–L656](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/services/video-fingerprint/v2_matcher.py#L589-L656)) và đối chiếu cục bộ `Sliding Window W=2` ([L459–L576](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/services/video-fingerprint/v2_matcher.py#L459-L576)). |
| [services/video-fingerprint/pipeline.py](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/services/video-fingerprint/pipeline.py) | `sha256_file`, `LockedDinov2Loader`, `_compute_phash_hex`, `extract_features`, `align_temporal`, `match_pair` | [L59–L523](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/services/video-fingerprint/pipeline.py#L59-L523) | Pipeline trích xuất `1 FPS` (SHA-256 + pHash-DCT63 + DINOv2 ViT-S/14) và nhánh Global V1 giữ nguyên bất biến. |
| [services/video-fingerprint/firebase_adapter.py](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/services/video-fingerprint/firebase_adapter.py) | `classify_protected_source_error`, `evaluate_auto_hold`, `is_video_allowed`, `publish_worker_heartbeat`, `sync_dynamic_protected_sources`, `reconcile_missing_jobs`, `claim_next_job`, `commit_success`, `commit_failure` | [L75–L1774](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/services/video-fingerprint/firebase_adapter.py#L75-L1774) | Tầng giao tiếp Firestore: Auto-Hold Exact-only ([L122](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/services/video-fingerprint/firebase_adapter.py#L122)), cổng cô lập WP2 fail-closed `is_video_allowed` ([L362](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/services/video-fingerprint/firebase_adapter.py#L362)), phân loại lỗi nguồn >60s (`unsupported`) ([L75](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/services/video-fingerprint/firebase_adapter.py#L75), [L427](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/services/video-fingerprint/firebase_adapter.py#L427)), ghi nguyên tử `copyright_evidence_v2` kiểm tra `assetVersion` ([L1119](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/services/video-fingerprint/firebase_adapter.py#L1119)). |
| [services/video-fingerprint/firebase_worker.py](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/services/video-fingerprint/firebase_worker.py) | `FirebaseCopyrightWorker`, `process_one`, `write_status`, `run_daemon` | [L52–L366](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/services/video-fingerprint/firebase_worker.py#L52-L366) | Vòng lặp xử lý job: chạy V1 trước, bọc nhánh V2 trong `try/except` cô lập để lỗi V2 không bao giờ làm hỏng V1. |
| [services/video-fingerprint/video_fingerprint_worker.py](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/services/video-fingerprint/video_fingerprint_worker.py) | `_parse_allowlist`, `main` (`firebase-doctor`, `firebase-worker`) | [L92–L242](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/services/video-fingerprint/video_fingerprint_worker.py#L92-L242) | CLI vận hành hỗ trợ `--mode`, `--once`, `--allowed-video-ids`, `--allowlist-file` (fail-closed khi allowlist rỗng). |
| [firebase/firestore.rules](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/firebase/firestore.rules) | `copyright_evidence_v2`, `system_config/copyright_worker`, `system_config/copyright_worker_status`, `copyright_appeals`, `moderation_audit_logs` | [L1115–L1200](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/firebase/firestore.rules#L1115-L1200) | Bản Rules production đã triển khai (`Ruleset 64d1c281`, `1,246` dòng = `1,217` gốc + `29` dòng V2 thu hẹp). |
| [apps/admin-web/src/components/CopyrightEvidenceV2Panel.tsx](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/apps/admin-web/src/components/CopyrightEvidenceV2Panel.tsx) | `CopyrightEvidenceV2Panel`, `seekBoth`, nhãn `candidate_only` | [L70–L859](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/apps/admin-web/src/components/CopyrightEvidenceV2Panel.tsx#L70-L859) | Giao diện đối chiếu bằng chứng V2: chọn nguồn ứng viên, phát song song Cloudinary, `seekBoth` ([L175](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/apps/admin-web/src/components/CopyrightEvidenceV2Panel.tsx#L175)), Dual Timeline, Evidence Frame Pairs, xử lý đủ 9 trạng thái UI. |
| [apps/admin-web/src/lib/firebaseModeration.ts](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/apps/admin-web/src/lib/firebaseModeration.ts) | `fetchFirebaseEvidenceV2`, `fetchFirebaseWorkerStatus`, `setFirebaseWorkerProcessingMode`, `approveCopyrightAppeal`, `rejectCopyrightAppeal` | [L493–L1250](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/apps/admin-web/src/lib/firebaseModeration.ts#L493-L1250) | Tầng truy vấn Firestore cho Admin Web Inspector V2, điều khiển chế độ Worker và xử lý khiếu nại. |
| [apps/admin-web/src/pages/Moderation.tsx](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/apps/admin-web/src/pages/Moderation.tsx) | `Moderation`, thanh đổi `processingMode`, banner WP4 `unsupported` (>60s) | [L80–L1309](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/apps/admin-web/src/pages/Moderation.tsx#L80-L1309) | Trang kiểm duyệt chính tích hợp công tắc `V1_ONLY / V2_SHADOW / V2_ASSISTED_REVIEW` ([L558–L650](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/apps/admin-web/src/pages/Moderation.tsx#L558-L650)) và cảnh báo nguồn vượt 60s ([L863–L940](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/apps/admin-web/src/pages/Moderation.tsx#L863-L940)). |
| [services/video-fingerprint/tests/test_production_isolation.py](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/services/video-fingerprint/tests/test_production_isolation.py) & [test_protected_source_coverage.py](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/services/video-fingerprint/tests/test_protected_source_coverage.py) | `TestProductionIsolationGate`, `TestProtectedSourceCoverage` | `4/4 PASS` | Bộ kiểm thử tự động xác minh cổng cô lập WP2, read-only doctor và phân loại lỗi nguồn >60s. |
