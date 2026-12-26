# V2 DATASET AUDIT (RECONCILED — VF-V2-003-R1)

**Mã tác vụ:** `VF-V2-003-R1` (Reconciliation của `VF-V2-003 WP2 & WP4`)  
**Phiên bản báo cáo:** `v2.1-reconciled`  
**Thời điểm đối soát (UTC):** `2026-12-18T15:22:17Z` (`2026-12-18 22:22:17 +07:00`)  
**Script sinh tự động (Single Source of Truth):** [wp4_reconcile_r1.py](file:///d:/Vifarm_App/research/vf_v2_benchmark/wp4_reconcile_r1.py)  
**Trạng thái Leakage Gate:** **`PASS_ZERO_LEAKAGE_WITH_HELD_OUT_DISCLOSURE`** ([V2_LEAKAGE_AUDIT.json](file:///d:/Vifarm_App/V2_LEAKAGE_AUDIT.json))  
**Inventory nguồn đầy đủ (`153` nguồn, `26` cột):** [V2_SOURCE_MANIFEST.csv](file:///d:/Vifarm_App/V2_SOURCE_MANIFEST.csv)  
**Danh sách nguồn thực sự được chọn (`63` nguồn: `31` Val + `32` Test):** [V2_SELECTED_SOURCES.csv](file:///d:/Vifarm_App/V2_SELECTED_SOURCES.csv)

> **Nguyên tắc bất biến sau khóa (Post-Freeze Immutability):** Các tập `V2_VAL_MANIFEST.json`, `V2_TEST_MANIFEST.json`, `V2_GROUND_TRUTH.csv`, `V2_FROZEN_CONFIG.json`, và toàn bộ kết quả `V2_FINAL_*` đã được khóa và chạy Single-Shot tại `VF-V2-004` (lúc `2026-12-18 22:08–22:09 +07:00`). Đợt đối soát `VF-V2-003-R1` **KHÔNG sửa đổi, KHÔNG chạy lại và KHÔNG thay thế** bất kỳ file đóng băng hay kết quả Final Test nào (xác minh 100% bit-exact qua bảng SHA-256 mục 1).

---

## 1. Thứ tự sinh Artifact, Phiên bản, Timestamp & SHA-256 (R01 Reconciliation)

### 1.1. Nguyên nhân sai lệch trước đối soát (Finding R01)
1. [V2_SOURCE_MANIFEST.csv](file:///d:/Vifarm_App/V2_SOURCE_MANIFEST.csv) bản `v1` (`sha256: 962d9504...`) được sinh bởi [wp2_collect_unseen_sources.py](file:///d:/Vifarm_App/research/vf_v2_benchmark/wp2_collect_unseen_sources.py) **trước khi** [wp3_generate_datasets.py](file:///d:/Vifarm_App/research/vf_v2_benchmark/wp3_generate_datasets.py) chạy bước lọc `dev_exposed_authors`. Vì vậy bản CSV `v1` vẫn giữ nhãn candidate cũ (`val_held_out_candidate` / `test_held_out_candidate`) cho 3 nguồn trùng tác giả với Dev (`98197543`, `46927553`, `106642893`), dù `wp3_generate_datasets.py` đã loại hoàn toàn chúng khi chọn nguồn sinh truy vấn.
2. Bản `V2_DATASET_AUDIT.md` cũ được biên soạn thủ công nên cộng nhầm số liệu bảng tổng hợp (`22/32/28` thay vì số thực trong CSV `v1` là `23/33/26`).
3. Trong `VF-V2-003-R1`, toàn bộ bảng số liệu dưới đây được xuất trực tiếp từ [wp4_reconcile_r1.py](file:///d:/Vifarm_App/research/vf_v2_benchmark/wp4_reconcile_r1.py) đọc cùng nguồn dữ liệu duy nhất (`V2_SOURCE_MANIFEST.csv` bản reconciled + `V2_VAL_MANIFEST.json` + `V2_TEST_MANIFEST.json`).

### 1.2. Chuỗi phiên bản & Checksum SHA-256

| Thứ tự | Artifact | Phiên bản / Vai trò | Timestamp (Local `+07:00`) | Size (bytes) | SHA-256 |
|---:|---|---|---|---:|---|
| 1 | `V2_SOURCE_MANIFEST.csv` (pre-R1) | `v1` (WP2 inventory gốc, lưu trong `V2_FREEZE_CHECKSUMS.sha256`) | `2026-12-18 22:08:53` | — | `962d95046f1d26a9090a22e92264c4bb7cab12a8d109a041cd728b87a9911df0` |
| 2 | [V2_VAL_MANIFEST.json](file:///d:/Vifarm_App/V2_VAL_MANIFEST.json) | **Frozen immutable** (WP3/WP6) | `2026-12-18 22:08:53` | `214,164` | `8138fe70ebd02eff1ebfa0306516ebd17dc280ee0d6297047c84e6176186b255` |
| 3 | [V2_TEST_MANIFEST.json](file:///d:/Vifarm_App/V2_TEST_MANIFEST.json) | **Frozen immutable** (WP3/WP6) | `2026-12-18 22:08:53` | `213,946` | `9a3c9c0b73661d6d69e4ea08f47ec72a17212cb5487070e8c2bfef447d4d058a` |
| 4 | [V2_GROUND_TRUTH.csv](file:///d:/Vifarm_App/V2_GROUND_TRUTH.csv) | **Frozen immutable** (WP3/WP6) | `2026-12-18 22:08:53` | `400,123` | `9a78c3fda9d4e8f4ec328da63a508babcf84f5323901f5088f774d9340a98067` |
| 5 | [V2_FROZEN_CONFIG.json](file:///d:/Vifarm_App/V2_FROZEN_CONFIG.json) | **Frozen immutable** (WP6) | `2026-12-18 22:08:59` | `6,697` | `374cbd4a50091171c23c4e4ca872fcaf5687b41e413f6a62cd2d63d2841cf3e4` |
| 6 | [V2_FREEZE_CHECKSUMS.sha256](file:///d:/Vifarm_App/V2_FREEZE_CHECKSUMS.sha256) | **Frozen snapshot** (WP6 pre-Final-Test) | `2026-12-18 22:08:59` | `1,395` | `47e0ec5862b1af3a03647d4a3086c20844fc0fb006b5de1a95ffe87339f6580d` |
| 7 | [V2_FINAL_PAIR_PREDICTIONS.csv](file:///d:/Vifarm_App/V2_FINAL_PAIR_PREDICTIONS.csv) | **Frozen Final Test output** (WP7) | `2026-12-18 22:09:28` | `2,035,550` | `14563a2f30ba9f11bb737a30b65c47cf374d1c1297ced1404c5d9650bdc2ffff` |
| 8 | [V2_FINAL_SEGMENT_PREDICTIONS.csv](file:///d:/Vifarm_App/V2_FINAL_SEGMENT_PREDICTIONS.csv) | **Frozen Final Test output** (WP7) | `2026-12-18 22:09:28` | `149,717` | `f29b98be80cefcda07164cdcd8a8335068ca0afabf359a2c21a10d14bcb60489` |
| 9 | [V2_FINAL_METRICS.json](file:///d:/Vifarm_App/V2_FINAL_METRICS.json) | **Frozen Final Test output** (WP7) | `2026-12-18 22:09:28` | `69,475` | `7202e2fa86ad891a1061c68225e76ce14135531ce06a6069b5e7eb8b18bfc7a6` |
| 10 | [V2_SOURCE_MANIFEST.csv](file:///d:/Vifarm_App/V2_SOURCE_MANIFEST.csv) | **`v2.1-reconciled`** (R1 — bổ sung `normalized_author`, `selected_in_v2_*`, cập nhật 3 nguồn loại trừ) | `2026-12-18 22:22:05` | `66,958` | `885d30ef565ef8de14788d9f7ab0d431d661ef62358ea5206006b52cb499832f` |
| 11 | [V2_SELECTED_SOURCES.csv](file:///d:/Vifarm_App/V2_SELECTED_SOURCES.csv) | **`v2.1-reconciled`** (R1 — danh sách `63` nguồn thực sự sử dụng) | `2026-12-18 22:22:05` | `20,029` | `730967869e93aff8fa5eb95ea6a974d2a01ee735642a3e9e570219e4aab2b6ef` |
| 12 | [V2_LEAKAGE_AUDIT.json](file:///d:/Vifarm_App/V2_LEAKAGE_AUDIT.json) | **`v2.1-reconciled`** (R1 — đầy đủ 5 chiều + `source_group` + V1 HN disclosure) | `2026-12-18 22:22:17` | `6,028` | `bb7eed818402eada448433347672682b18ca71c6c69c5b0f9bd563800756c860` |
| 13 | [V2_CHECKSUMS.sha256](file:///d:/Vifarm_App/V2_CHECKSUMS.sha256) | **`v2.1-reconciled`** (R1 — `12` file JSON/CSV + `215` file MP4) | `2026-12-18 22:22:17` | `25,273` | `94fe89f2e0f7f78d38c7feb3be5766546a9ce60bd65277de0d142d6201b4e388` |

---

## 2. Phân tách 2 Chế Độ Đánh Giá (Evaluation Regimes)

- **Chế độ A — `held_out_transformation`:** Nguồn từng có mặt trong Gallery nền `100` nguồn của V1 (`in_dev_gallery = 1`), chưa từng tạo truy vấn Stress Test V1 (`in_dev_queries = 0`) và chưa từng nằm trong Demo Kit (`in_demo_kit = 0`), `0` trùng tác giả/source_group với Dev queries và `0` trùng giữa Validation và Final Test. **Không bao giờ được gọi là `unseen_source`.**
- **Chế độ B — `unseen_source`:** `43` video thật mới 100% tải từ Wikimedia Commons dưới giấy phép mở Creative Commons / Public Domain (**không dùng AI sinh video**), có `0` trùng `source_id`, `0` trùng `normalized_author`, `0` trùng `source_group`, `0` trùng `sha256`, `0` trùng `background_source`, và `0` vi phạm near-duplicate với toàn bộ `110` nguồn V1 cũng như giữa Validation và Final Test.

---

## 3. Kiểm Kê Đối Soát `153` Nguồn (`V2_SOURCE_MANIFEST.csv` vs `V2_SELECTED_SOURCES.csv`)

Bảng dưới đây khớp **100% từng đơn vị** với [V2_SOURCE_MANIFEST.csv](file:///d:/Vifarm_App/V2_SOURCE_MANIFEST.csv) và [V2_SELECTED_SOURCES.csv](file:///d:/Vifarm_App/V2_SELECTED_SOURCES.csv):

| `assigned_v2_role` | Tổng nguồn | `in_dev_queries` | `in_dev_gallery` | `in_hard_negative_v1` | `in_demo_kit` | Chọn cho `v2_val` | Chọn cho `v2_test` | Giải thích vai trò (Candidate vs Selected) |
|---|---:|---:|---:|---:|---:|---:|---:|---|
| `dev_only_exposed` | `23` | `20` | `23` | `15` | `5` | `0` | `0` | Nguồn V1 đã dùng sinh Dev queries / Demo Kit / known-author — **CẤM chọn** |
| `dev_author_excluded_from_held_out` | `3` | `0` | `3` | `0` | `0` | `0` | `0` | **Loại khỏi candidate do trùng tác giả với `dev_only_exposed`** (`98197543` RG72, `46927553` ŠJů, `106642893` André Götzmann) |
| `val_held_out_candidate` | `16` | `0` | `16` | `0` | `0` | **`10`** | `0` | Kho ứng viên Held-Out Validation (`10/16` nguồn đủ `>= 10.5s` được chọn) |
| `test_held_out_candidate` | `32` | `0` | `32` | `13` | `0` | `0` | **`10`** | Kho ứng viên Held-Out Test (`10/32` nguồn đủ `>= 10.5s` được chọn; `5/10` có `in_hard_negative_v1 = 1` — xem Mục 4) |
| `gallery_distractor_only` | `26` | `0` | `26` | `4` | `0` | `0` | `0` | Chỉ giữ trong Gallery nền `100` nguồn làm nhiễu âm tính |
| `dev_openset_v1` | `10` | `10` | `0` | `0` | `0` | `0` | `0` | Nguồn Open-Set của V1 — **KHÔNG tái sử dụng** |
| `val_unseen_gallery` | `15` | `0` | `0` | `0` | `0` | **`15`** | `0` | Nguồn **Unseen 100%** cho Validation Gallery + Val Hard-Negatives |
| `test_unseen_gallery` | `16` | `0` | `0` | `0` | `0` | `0` | **`16`** | Nguồn **Unseen 100%** cho Final Test Gallery + Test Hard-Negatives (`15` nguồn sinh positive queries + `1` nguồn `wm_30535306` tham gia Gallery & Hard-Negative) |
| `val_unseen_openset` | `6` | `0` | `0` | `0` | `0` | **`6`** | `0` | Nguồn **Unseen 100%** tạo `15` truy vấn Validation Open-Set (không vào Gallery) |
| `test_unseen_openset` | `6` | `0` | `0` | `0` | `0` | `0` | **`6`** | Nguồn **Unseen 100%** tạo `15` truy vấn Final Test Open-Set (không vào Gallery) |
| **Tổng cộng** | **`153`** | **`30`** | **`100`** | **`32`** | **`5`** | **`31`** | **`32`** | **`153` nguồn kiểm kê (`110` V1 + `43` unseen); `63` nguồn thực sự được chọn (`31` Val + `32` Test)** |

**Ghi chú về URL nguồn gốc & giấy phép:**
- Toàn bộ **`43/43` nguồn `unseen_source`** và **`10/10` nguồn `test_held_out`** đều có đầy đủ `source_url` (Wikimedia Commons), `author`, `license` (CC0 / Public Domain / CC BY / CC BY-SA) và `sha256` trong [V2_SELECTED_SOURCES.csv](file:///d:/Vifarm_App/V2_SELECTED_SOURCES.csv).
- `10/10` nguồn `val_held_out` xuất phát từ tập V1 `vf001_validation`: có đầy đủ `author`, `license` (`CC BY-SA 4.0`, `CC0`, `CC BY 2.0`, `CC BY 4.0`, `CC BY-SA 3.0`, `CC BY 3.0`) và `sha256`, nhưng file siêu dữ liệu V1 gốc không lưu trường `source_url` (`None`).

---

## 4. Kiểm Toán Rò Rỉ Đầy Đủ (Finding R02 — Candidate vs Selected & Held-Out Disclosure)

### 4.1. Xác minh các tác giả trùng ở cấp Candidate Inventory
Kiểm toán đối chiếu trực tiếp trên `V2_VAL_MANIFEST.json` và `V2_TEST_MANIFEST.json` (cả **focal source**, **background source**, **multi-source**, **open-set** và **hard-negative**):
- **`106642893` (`André Götzmann`):** `selected_in_v2_val = 0`, `selected_in_v2_test = 0`. **Chưa từng được dùng sinh bất kỳ truy vấn Val hoặc Test nào** (chỉ tồn tại dưới dạng 1/100 video distractor nền của V1 Gallery). Đã chuyển vai trò trong CSV từ `test_held_out_candidate` -> `dev_author_excluded_from_held_out`.
- **`46927553` (`ŠJů`):** `selected_in_v2_val = 0`, `selected_in_v2_test = 0`. **Chưa từng được dùng sinh bất kỳ truy vấn Val hoặc Test nào.** Đã chuyển vai trò từ `val_held_out_candidate` -> `dev_author_excluded_from_held_out`.
- **`98197543` (`RG72`):** `selected_in_v2_val = 0`, `selected_in_v2_test = 0`. Phát hiện bổ sung cùng nguyên nhân trùng tác giả với Dev, đã chuyển vai trò từ `val_held_out_candidate` -> `dev_author_excluded_from_held_out`.

### 4.2. Ma trận giao cắt 5 chiều trên tập Final Selected Sources ([V2_LEAKAGE_AUDIT.json](file:///d:/Vifarm_App/V2_LEAKAGE_AUDIT.json))

| Cặp tập đối chiếu | `source_ids` | `normalized_authors` | `source_groups` | `sha256s` | `backgrounds` | Kết luận |
|---|---:|---:|---:|---:|---:|---|
| `unseen_val` (`21`) ∩ `dev_all_110` (`110`) | `0` | `0` | `0` | `0` | `0` | **PASS STRICT ZERO** |
| `unseen_test` (`22`) ∩ `dev_all_110` (`110`) | `0` | `0` | `0` | `0` | `0` | **PASS STRICT ZERO** |
| `val_selected_all` (`31`) ∩ `test_selected_all` (`32`) | `0` | `0` | `0` | `0` | `0` | **PASS STRICT ZERO** |
| `held_out_val` (`10`) ∩ `dev_queries + demo_kit` | `0` | `0` | `0` | `0` | `0` | **PASS STRICT ZERO** |
| `held_out_test` (`10`) ∩ `dev_queries + demo_kit` | `0` | `0` | `0` | `0` | `0` | **PASS STRICT ZERO** |
| `held_out_val` (`10`) ∩ `v1_hard_negatives` | `0` | `0` | `0` | `0` | `0` | **PASS STRICT ZERO** |
| `held_out_test` (`10`) ∩ `v1_hard_negatives` | **`5`** | **`5`** | **`5`** | **`5`** | `0` | **DISCLOSED (xem mục 4.3)** |

### 4.3. Công khai minh bạch phơi nhiễm V1 Hard-Negative trong nhóm `held_out_transformation` của Final Test
Kiểm toán sâu ở R1 phát hiện **`5/10` nguồn `held_out_transformation` của Final Test** (`139883023` Muunaa-Selva, `151657926` KaiKemmann, `151913260` 驭龙飞车手, `198897197` Nesnad, `202926181` Acabashi) từng có `in_hard_negative_v1 = 1` (chúng xuất hiện trong các cặp **âm tính đúng TN** của V1 `HARD_NEGATIVES.json`, không phải truy vấn Stress Test V1 và không thuộc 2 cặp FP Hard-Negative của V1).
- Vì `V2_FINAL_PAIR_PREDICTIONS.csv` đã khóa, ta phân tích ảnh hưởng hậu nghiệm (post-hoc slice, **không sửa tập/không chạy lại**) tại [domain_and_openset_breakdown.json](file:///d:/Vifarm_App/research/vf_v2_benchmark/logs/domain_and_openset_breakdown.json#L278-L298):
  - Truy vấn `held_out` **KHÔNG dùng** 5 nguồn trên: `TP=8, FP=0, FN=3, TN=917` -> `P=100.00%, R=72.73%, F1=84.21%`.
  - Truy vấn `held_out` **CÓ dùng** 5 nguồn trên: `TP=33, FP=2, FN=2, TN=2,283` -> `P=94.29%, R=94.29%, F1=94.29%`.
- **Ảnh hưởng tới tính hợp lệ của Final Test:** Chế độ đánh giá độc lập chính **`unseen_source` (`22` nguồn mới, `43` truy vấn positive + `15` Open-Set + `34` Hard-Negative) hoàn toàn sạch `0` giao cắt với mọi tập V1 (kể cả V1 Hard-Negative và V1 Gallery)** và đạt `F1 = 95.65%` (`TP=66, FP=2, FN=4`). Do đó, kết luận của `VF-V2-004` (`CONDITIONAL GO`) **vẫn hợp lệ**, đồng thời trạng thái Leakage Gate được hạ nhãn trung thực thành **`PASS_ZERO_LEAKAGE_WITH_HELD_OUT_DISCLOSURE`** (không tuyên bố `PASS_ZERO_LEAKAGE` chung cho cả chế độ held-out).

---

## 5. Phân Bố Miền Nông Nghiệp vs Phi Nông Nghiệp (Finding R03)

### 5.1. Nguyên nhân chênh lệch phân bố
Trong [wp2_collect_unseen_sources.py](file:///d:/Vifarm_App/research/vf_v2_benchmark/wp2_collect_unseen_sources.py), các cụm chủ đề có `>= 4` video (để đảm bảo tạo đủ cặp Hard-Negative cùng chủ đề trong mỗi split) được chia luân phiên theo kích thước cụm sang Validation và Final Test:
- Các cụm `Category:Videos of coffee` (`5`), `Category:Videos of chickens` (`4`), `tea_harvest` (`4`) cùng rơi vào **Validation** (`14` agriculture / `1` non-agriculture trong `val_unseen_gallery`).
- Cụm `Category:Videos of goats` (`4` agriculture) cùng các cụm `rivers` (`4`), `food_processing` (`3`), `food` (`2`), `oceans` (`2`), `excavators` (`1`) rơi vào **Final Test** (`4` agriculture / `12` non-agriculture trong `test_unseen_gallery`).

### 5.2. Phân bố chi tiết theo 4 cấp (Source, Query, Positive Pair, GT Segment)
Trích trực tiếp từ [domain_and_openset_breakdown.json](file:///d:/Vifarm_App/research/vf_v2_benchmark/logs/domain_and_openset_breakdown.json#L2-L131):

| Split / Regime | Selected Positive Sources (Agri / Non-Agri) | Positive Queries (Agri / Mixed / Non-Agri) | Positive Pairs (Agri / Non-Agri) | GT Segments (Agri / Non-Agri) |
|---|---|---|---|---|
| **Validation — `unseen_source`** | `14 / 1` (`15`) | `41 / 1 / 1` (`43`) | `68 / 2` (`70`) | `91 / 3` (`94`) |
| **Validation — `held_out_transformation`** | `3 / 7` (`10`) | `9 / 7 / 12` (`28`) | `18 / 28` (`46`) | `23 / 37` (`60`) |
| **Validation — Tổng** | `17 / 8` (`25`) | `50 / 8 / 13` (`71`) | `86 / 30` (`116`) | `114 / 40` (`154`) |
| **Final Test — `unseen_source`** | `4 / 11` (`15`) *(+1 non-agri HN `wm_30535306`)* | `8 / 4 / 31` (`43`) | `15 / 55` (`70`) | `18 / 76` (`94`) |
| **Final Test — `held_out_transformation`** | `3 / 7` (`10`) | `4 / 7 / 17` (`28`) | `13 / 33` (`46`) | `19 / 41` (`60`) |
| **Final Test — Tổng** | `7 / 18` (`25`) | `12 / 11 / 48` (`71`) | `28 / 88` (`116`) | `37 / 117` (`154`) |

### 5.3. Hiệu năng Final Test tách riêng Agriculture vs Non-Agriculture (từ `V2_FINAL_PAIR_PREDICTIONS.csv` đã khóa)

| Chế độ | Miền (`n` positive pairs) | V1 Baseline (`TP/FP/FN` — F1) | V2 Frozen (`TP/FP/FN` — P / R / F1) | V2 Focal Short-Insert |
|---|---|---|---|:---:|
| **`unseen_source`** | **Agriculture (`n = 15`)** | `7 / 2 / 8` — `58.33%` | **`15 / 0 / 0`** — `100.00% / 100.00% / 100.00%` | `4/4` |
| **`unseen_source`** | **Non-Agriculture (`n = 55`)** | `25 / 2 / 30` — `60.98%` | **`51 / 2 / 4`** — `96.23% / 92.73% / 94.44%` | `6/8` |
| **`held_out_transformation`** | **Agriculture (`n = 13`)** | `8 / 5 / 5` — `61.54%` | **`13 / 2 / 0`** — `86.67% / 100.00% / 92.86%` | `2/2` |
| **`held_out_transformation`** | **Non-Agriculture (`n = 33`)** | `15 / 0 / 18` — `62.50%` | **`28 / 0 / 5`** — `100.00% / 84.85% / 91.80%` | `5/6` |
| **Tổng hợp (`all_combined`)** | **Agriculture (`n = 28`)** | `15 / 7 / 13` — `60.00%` | **`28 / 2 / 0`** — `93.33% / 100.00% / 96.55%` | `6/6` |
| **Tổng hợp (`all_combined`)** | **Non-Agriculture (`n = 88`)** | `40 / 2 / 48` — `61.54%` | **`79 / 2 / 9`** — `97.53% / 89.77% / 93.49%` | `11/14` |

**Giới hạn trung thực:** Nhóm `unseen_source` Agriculture trên Final Test có cỡ mẫu nhỏ (`4` nguồn duy nhất, `15` positive pairs, chủ yếu là chủ đề chăn nuôi dê). Vì Final Test đã khóa, **không chỉnh sửa tập này**; đề xuất bổ sung một tập đánh giá độc lập chuyên biệt nông nghiệp (trồng trọt, thu hoạch lúa/cà phê/cây ăn trái) trong giai đoạn Shadow Evaluation (`VF-V2-006`) trước khi mở rộng production.

---

## 6. Tính Độc Lập Của Mẫu Open-Set (Finding R04)

- **Công khai tương quan mẫu:** Mỗi split sử dụng **`6` nguồn Open-Set unseen độc lập** (`3` agriculture + `3` non-agriculture) để sinh **`15` truy vấn Open-Set** (`3` nguồn × `3` clip + `3` nguồn × `2` clip, bằng cắt đoạn lệch thời gian và lật ngang). Do đó, **`15` truy vấn KHÔNG tương đương `15` nguồn độc lập thống kê** — các clip cùng nguồn có tương quan nội dung.
- **Kết quả báo cáo đủ 3 cấp đơn vị** ([domain_and_openset_breakdown.json](file:///d:/Vifarm_App/research/vf_v2_benchmark/logs/domain_and_openset_breakdown.json#L299-L349)):

| Split & Hệ thống | Source-level FA (`n = 6` nguồn) | Query-level FA (`n = 15` truy vấn) | Pair-level FA (`n = 1,725` Val / `1,740` Test) |
|---|---:|---:|---:|
| **Validation — V1 Baseline** | *(không ghi nhận theo nguồn trong bảng Val V1)* | `4 / 15` (`26.67%`) | `4 / 1,725` (`0.2319%`) |
| **Validation — V2 Frozen** | **`0 / 6` (`0.00%`)** | **`0 / 15` (`0.00%`)** | **`0 / 1,725` (`0.0000%`)** |
| **Final Test — V1 Baseline** | **`0 / 6` (`0.00%`)** | **`0 / 15` (`0.00%`)** | **`0 / 1,740` (`0.0000%`)** |
| **Final Test — V2 Frozen** | **`0 / 6` (`0.00%`)** | **`0 / 15` (`0.00%`)** | **`0 / 1,740` (`0.0000%`)** |

---

## 7. Kiểm Chứng Bằng Chứng Kỹ Thuật (MP4, Near-Duplicate, GT, Contact Sheets)

1. **Kiểm tra giải mã file MP4 thực tế trên đĩa (`215/215` file):** [mp4_integrity_check.log](file:///d:/Vifarm_App/research/vf_v2_benchmark/logs/mp4_integrity_check.log) (`mp4_integrity_check.json`):
   - Kiểm tra `43` nguồn unseen + `86` truy vấn Validation + `86` truy vấn Final Test = `215` file MP4.
   - Kết quả: `all_exist = true`, `all_sha256_match = true`, `all_decodable_first_mid_last = true`, **`failure_count = 0`**.
2. **Kiểm tra Ground Truth & Exact SHA-256:** [ground_truth_validation.log](file:///d:/Vifarm_App/research/vf_v2_benchmark/logs/ground_truth_validation.log):
   - `308` GT segments trong 2 manifest JSON và `416` dòng trong [V2_GROUND_TRUTH.csv](file:///d:/Vifarm_App/V2_GROUND_TRUTH.csv) đều nằm trong biên thời lượng video (`error_count = 0`).
   - `4/4` ca `exact_sha256` khớp byte-level `100%`; `0` lỗi trộn regime giữa focal/background.
3. **Kiểm tra Near-Duplicate nội dung thị giác (`5,203` cặp):** [near_duplicate_audit.log](file:///d:/Vifarm_App/research/vf_v2_benchmark/logs/near_duplicate_audit.log):
   - **Phương pháp:** So khớp ma trận tương đồng khung hình 1 FPS giữa DINOv2 ViT-S/14 (`top3_dino`: trung bình 3 giá trị lớn nhất theo hàng) kết hợp 63-bit DCT pHash (`max_frame_phash`).
   - **Ngưỡng áp dụng:** Vi phạm nếu `(top3_dino >= 0.88 AND max_frame_phash >= 0.78)` hoặc `top3_dino >= 0.92`. Các cặp nằm trong dải sát ngưỡng (`top3_dino >= 0.78`) bắt buộc kiểm tra mắt thường qua contact sheet.
   - **Kết quả 5 nhóm (`5,203` cặp):**
     - `unseen_val` × `dev_gallery` (`2,100` cặp): `max_top3_dino = 0.8920` (`wm_22754214` vs `74932623`, `max_pHash = 0.6825`), `0` vi phạm.
     - `unseen_test` × `dev_gallery` (`2,200` cặp): `max_top3_dino = 0.8425` (`wm_195840777` vs `74932623`), `0` vi phạm.
     - `unseen_val` × `unseen_test` (`462` cặp): `max_top3_dino = 0.7851` (`wm_22754214` vs `wm_195840777`), `0` vi phạm.
     - `unseen_val` nội bộ (`210` cặp): `max_top3_dino = 0.5958` (`wm_25955667` vs `wm_5590655`), `0` vi phạm.
     - `unseen_test` nội bộ (`231` cặp): `max_top3_dino = 0.6993` (`wm_19085862` vs `wm_2957142`), `0` vi phạm.
   - **Kiểm tra mắt thường các cặp sát ngưỡng ([evidence_v2_borderline_neardup_sheet.jpg](file:///d:/Vifarm_App/evidence_v2_borderline_neardup_sheet.jpg)):** Đã trực tiếp đối chiếu 6 cặp cao điểm nhất (`wm_22754214` thí nghiệm gà con găng tay tím vs `74932623` khay rau thủy canh News21; `wm_195840777` thẻ tiêu đề AFN-T "KISSATEN" vs `74932623`/`84311102` do có khung đen chuyển cảnh chung khiến `max_pHash = 1.0`; `wm_3579688` máy xúc phá dỡ vs `151657926` máy xúc Liebherr đào đất). Xác nhận **`100%` khác nội dung, khác bối cảnh và khác tác giả — không có bản sao trùng nội dung**.
4. **Kiểm tra nhãn trực quan Hard-Negative:**
   - [evidence_v2_val_hard_neg_sheet.jpg](file:///d:/Vifarm_App/evidence_v2_val_hard_neg_sheet.jpg) (`44` cặp có hướng): toàn bộ là cảnh quay độc lập. Lưu ý cặp nội bộ `wm_10106794` (`Kjetil_r`) và `wm_19180848` (`Kjetil Ree`) có thể cùng tác giả trên 2 máy pha cà phê khác nhau — cả hai đều nằm nội bộ Validation nên không gây rò rỉ sang Final Test.
   - [evidence_v2_test_hard_neg_sheet.jpg](file:///d:/Vifarm_App/evidence_v2_test_hard_neg_sheet.jpg) (`34` cặp có hướng): `100%` độc lập về cảnh quay và tác giả; lưu ý thẻ gốc Wikimedia `wm_39334710` (`UNWTO`) gắn danh mục sông ngòi nhưng cảnh giữa có bát đĩa, vẫn là cặp âm tính hợp lệ.

---

## 8. Hướng Dẫn Tái Lập Leakage Gate & Đối Soát (Reproducibility)

```powershell
& "D:\ViFarm-Research\VF-AI-001\.venv\Scripts\python.exe" -u -m research.vf_v2_benchmark.wp4_reconcile_r1
& "D:\ViFarm-Research\VF-AI-001\.venv\Scripts\python.exe" -m unittest discover -s research/vf_v2_benchmark/tests -v
```
Script [wp4_reconcile_r1.py](file:///d:/Vifarm_App/research/vf_v2_benchmark/wp4_reconcile_r1.py) hoàn toàn bất biến đối với các file đã đóng băng (`V2_VAL_MANIFEST.json`, `V2_TEST_MANIFEST.json`, `V2_GROUND_TRUTH.csv`, `V2_FROZEN_CONFIG.json`, `V2_FINAL_*`) và tái tạo đầy đủ toàn bộ bảng đối soát, log MP4, log Near-Duplicate, log GT và `V2_CHECKSUMS.sha256`.
