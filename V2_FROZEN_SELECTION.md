# V2 FROZEN SELECTION — Khóa Cấu Hình Chính Thức Từ Tập Validation (WP6)

**Thời điểm khóa (UTC):** `2026-12-18T15:08:58Z`  
**Git Branch / Commit:** `research/vf-v2-002` / `24df31145915f47045561b0c44c0980c41aeb9fb`  
**Trạng thái:** **`LOCKED_BEFORE_FINAL_TEST`** — Cấm thay đổi mọi siêu tham số sau khi chạy `wp7_final_benchmark.py`.

---

## 1. Cấu hình được chọn & khóa từ `V2_VAL_MANIFEST.json`

- **Ứng viên thắng trên Validation:** `SW2s_086_082_floor_035` (`local_engine = sliding_window`)
- **Algorithm Version:** `vf-hybrid-local-v2.0-frozen-rc1`
- **Model Weights SHA-256:** `b938bf1bc15cd2ec0feacfe3a1bb553fe8ea9ca46a7e1d8d00217f29aef60cd9` (DINOv2 ViT-S/14 nguyên bản, không huấn luyện lại)
- **Sampling Rate:** `1.0 FPS`
- **Window Size:** `2.0s`
- **Local Score Threshold:** `0.86`
- **Frame Floor:** `0.82`
- **DINOv2 Sanity Floor (chỉ áp dụng cho `pHash-only`):** `0.35`
- **Speed Hypotheses:** `[0.5, 0.67, 0.8, 1.0, 1.25, 1.5, 2.0]`
- **Candidate Retrieval:** `frame_peak_top2_local_aware_plus_exact_sha256`, `Top-K = 15`, `global_score_hard_gate = False`
- **Segment Merging:** `max_gap_sec = 1.0`, `speed_tol = 0.25`, `offset_tol_sec = 1.5`
- **Temporal NMS:** `iou_threshold = 0.5`, `containment_threshold = 0.85`

---

## 2. Bằng chứng lựa chọn trên Validation (Đối chứng với V1 trên cùng `V2_VAL_MANIFEST.json`)

| Chỉ số trên Validation | `V1_baseline` | **`SW2s_086_082_floor_035` (LOCKED)** | Ghi chú |
|---|---:|---:|---|
| **Pair Precision / Recall / F1 (All)** | `0.9800` / `0.4224` / **`0.5904`** | `0.9394` / `0.8017` / **`0.8651`** | `TP=93, FP=6, FN=23` |
| **Unseen-Source F1 / Held-Out F1** | `0.6792` / `0.4333` | **`0.9722`** / **`0.6479`** | Tách riêng 2 nhóm |
| **Focal Short-Insert Recall (All / 3-10s)** | `0/20` / `0/15` | **`16/20`** / **`12/15`** | Cải thiện mạnh từ V1 |
| **Multi-Source / Multi-Segment Pair Recall** | `0.2000` / `0.5000` | **`0.7200`** / **`0.7500`** | |
| **Mean Query tIoU (All GT, strict)** | `0.2236` | **`0.7652`** | Đoạn bỏ sót = `0.0` |
| **Local Temporal Recall@IoU 0.5** | `0.0472` | **`0.7874`** | Trên các đoạn cục bộ |
| **Open-Set FAR (Query / Pair)** | `4/15` / `4` | **`0/15`** / **`0`** | |
| **Hard-Negative FP (Directed)** | `0/44` | **`0/44`** | |
| **V1 `pHash-only` TP bị mất do Sanity Floor** | `0 / 14` | **`0 / 14`** | Bảo vệ nhánh pHash |

---

## 3. Lý do giữ `1 FPS` (không ép `2 FPS` toàn cục)

Đánh giá tách riêng trên các ca `short_insert_2s` của Validation:
- `1 FPS` (tầng 2-frame chặt): Recall = `0.8`, mean `tIoU = 0.64`, chi phí trích xuất = `1451.23 ms/video` (tái sử dụng `100%` cache V1).
- `2 FPS` (`min_frames >= 3`): Recall = `0.8`, mean `tIoU = 0.8`, chi phí trích xuất = `2802.85 ms/video` (**tăng `x1.931` thời gian CPU** và **`x2.0` dung lượng cache**).
- **Quyết định:** Khóa mặc định **`1 FPS`** để giữ 0 chi phí tái trích xuất trên Gallery V1 và latency CPU thấp; ghi nhận `2 FPS` on-demand là phương án mở rộng tùy chọn nếu cần biên cực sát trên đoạn `2s`.

---

## 4. Checksum khóa bất biến ([V2_FREEZE_CHECKSUMS.sha256](file:///d:/Vifarm_App/V2_FREEZE_CHECKSUMS.sha256))

- `V2_VAL_MANIFEST.json`: `8138fe70ebd02eff1ebfa0306516ebd17dc280ee0d6297047c84e6176186b255`
- `V2_TEST_MANIFEST.json`: `9a3c9c0b73661d6d69e4ea08f47ec72a17212cb5487070e8c2bfef447d4d058a`
- `V2_LEAKAGE_AUDIT.json`: `27a4b84507d3b5e59429651fee1f2dd9ab5733d1e7692f22e9bfa6846f96769b`
- `extended_eval.py`: `81b0acc55365c737a07cf47a6ffbf0b9eb5bdbc974e426ef99cd2439a05cf423`
- `hybrid_matcher.py`: `3c1d01145121d63b8b24847d8f3caf4c1e48d6fe5900cb52d265c5554544e5d9`
