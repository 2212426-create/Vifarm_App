# VF-V2-003-R1 REVIEW RESPONSE — Dataset Audit Reconciliation & Final Test Gate

**Dự án:** ViFarm App (`research/vf-v2-002`)  
**Tác vụ gốc:** `VF-V2-003/004`  
**Ngày phản hồi:** `2026-12-18` (`2026-12-18T15:22:17Z`)  
**Script đối soát có thể chạy lại:** [wp4_reconcile_r1.py](file:///d:/Vifarm_App/research/vf_v2_benchmark/wp4_reconcile_r1.py)  
**Kết luận Gate tổng thể:** **`PASS`** (Trạng thái Leakage Gate: **`PASS_ZERO_LEAKAGE_WITH_HELD_OUT_DISCLOSURE`**; Final Test **HỢP LỆ**, không sửa đổi âm thầm).

---

## 1. Tóm Tắt Xử Lý Từng Finding

| Finding | Mức độ | Trạng thái | Tóm tắt kết quả xác minh & xử lý |
|---|---|---|---|
| **R01 — Manifest/Report Inconsistency** | P1 | **RESOLVED** | Xác định rõ nguyên nhân (CSV v1 sinh ở WP2 trước bước lọc WP3 + báo cáo cũ cộng tay nhầm `22/32/28`). Xuất lại [V2_SOURCE_MANIFEST.csv](file:///d:/Vifarm_App/V2_SOURCE_MANIFEST.csv) và [V2_DATASET_AUDIT.md](file:///d:/Vifarm_App/V2_DATASET_AUDIT.md) từ **cùng 1 script nguồn dữ liệu duy nhất**, ghi đủ thứ tự sinh, timestamp, phiên bản và SHA-256. |
| **R02 — Author Leakage Candidate** | P0 | **RESOLVED & DISCLOSED** | Xác minh trực tiếp trên `V2_VAL_MANIFEST.json` & `V2_TEST_MANIFEST.json`: **`André Götzmann` (`106642893`), `ŠJů` (`46927553`), và `RG72` (`98197543`) CHỈ nằm ở candidate inventory, KHÔNG được chọn sinh bất kỳ truy vấn Val/Test nào** (focal/background/multi/open-set/HN đều = `0`). Xuất [V2_SELECTED_SOURCES.csv](file:///d:/Vifarm_App/V2_SELECTED_SOURCES.csv) (`63` nguồn). Đồng thời công khai minh bạch việc `5/10` nguồn `held_out_transformation` của Test từng xuất hiện làm cặp TN trong `HARD_NEGATIVES.json` V1 và phân tích hậu nghiệm (chế độ `unseen_source` sạch `0` giao cắt ở mọi lớp). |
| **R03 — Agriculture Domain Distribution** | P1 | **RESOLVED & DISCLOSED** | Giải thích rõ cơ chế chia cụm Hard-Negative gây lệch phân bố (`Val unseen: 14/1` vs `Test unseen: 4/12`). Báo cáo đủ 4 cấp (`source`, `query`, `positive_pair`, `gt_segment`) và tách riêng hiệu năng Final Test cho **Agriculture** vs **Non-Agriculture** ở từng chế độ (không sửa tập Test đã khóa). |
| **R04 — Open-set Sample Independence** | P2 | **RESOLVED & DISCLOSED** | Công khai rõ `6` nguồn unseen độc lập -> `15` truy vấn có tương quan (`3×3 + 3×2`). Báo cáo riêng tỷ lệ False Accept ở cả 3 cấp: **Source-level (`0/6`)**, **Query-level (`0/15`)**, và **Pair-level (`0/1,725` Val & `0/1,740` Test)**. |
| **Evidence Verification (Mục 6)** | Bắt buộc | **VERIFIED** | Bàn giao đầy đủ [V2_CHECKSUMS.sha256](file:///d:/Vifarm_App/V2_CHECKSUMS.sha256), log giải mã `215/215` MP4, log Near-Duplicate `5,203` cặp + contact sheet cặp sát ngưỡng, 2 contact sheet Hard-Negative, log kiểm tra `308` GT segments, và script Leakage Gate chạy lại được. |

---

## 2. Trả Lời Chi Tiết Từng Finding

### 2.1. Finding R01 — Manifest/Report Inconsistency (P1)
- **Thứ tự sinh artifact thực tế:**
  1. `wp2_collect_unseen_sources.py` tạo `V2_SOURCE_MANIFEST.csv` bản `v1` (`sha256: 962d9504...`) chứa toàn bộ kho ứng viên (`153` nguồn).
  2. `wp3_generate_datasets.py` lọc loại `dev_exposed_authors` trong RAM trước khi chọn `10` nguồn held-out mỗi split, sau đó ghi ra các file đóng băng `V2_VAL_MANIFEST.json`, `V2_TEST_MANIFEST.json`, `V2_GROUND_TRUTH.csv` (`2026-12-18 22:08:53 +07:00`).
  3. `wp6_freeze_and_benchmark.py` khóa cấu hình (`V2_FROZEN_CONFIG.json`, `V2_FREEZE_CHECKSUMS.sha256`) và chạy Single-Shot Final Test (`V2_FINAL_*`, `2026-12-18 22:09:28 +07:00`).
  4. `V2_DATASET_AUDIT.md` bản cũ được soạn tay và ghi sai 3 con số (`22/32/28` thay vì `23/33/26` của CSV `v1`).
- **Khắc phục trong R1:** Chạy [wp4_reconcile_r1.py](file:///d:/Vifarm_App/research/vf_v2_benchmark/wp4_reconcile_r1.py) để đồng bộ hóa `V2_SOURCE_MANIFEST.csv` bản `v2.1-reconciled` (`sha256: 885d30ef...`) trực tiếp với 2 manifest đóng băng, bổ sung các cột `normalized_author`, `selected_in_v2_val`, `selected_in_v2_test`, `selected_split`, và viết lại [V2_DATASET_AUDIT.md](file:///d:/Vifarm_App/V2_DATASET_AUDIT.md) khớp `100%` số liệu máy sinh:
  - `dev_only_exposed`: **`23`**
  - `dev_author_excluded_from_held_out`: **`3`** (`98197543`, `46927553`, `106642893`)
  - `val_held_out_candidate`: **`16`** (`10` được chọn)
  - `test_held_out_candidate`: **`32`** (`10` được chọn)
  - `gallery_distractor_only`: **`26`**
  - `dev_openset_v1`: **`10`**
  - `val_unseen_gallery`: **`15`** (`15` được chọn)
  - `test_unseen_gallery`: **`16`** (`16` được chọn)
  - `val_unseen_openset`: **`6`** (`6` được chọn)
  - `test_unseen_openset`: **`6`** (`6` được chọn)
  - **Tổng:** **`153` nguồn** (`31` chọn cho Val + `32` chọn cho Test = **`63` nguồn** trong [V2_SELECTED_SOURCES.csv](file:///d:/Vifarm_App/V2_SELECTED_SOURCES.csv)).

### 2.2. Finding R02 — Author Leakage Candidate (P0)
- **Phân biệt Candidate Inventory vs Final Selected Dataset:**
  - `V2_SOURCE_MANIFEST.csv` (`153` dòng) là kho kiểm kê toàn bộ nguồn (gồm cả nguồn cấm, nguồn distractor nền và ứng viên dự phòng).
  - [V2_SELECTED_SOURCES.csv](file:///d:/Vifarm_App/V2_SELECTED_SOURCES.csv) (`63` dòng = `31` Val + `32` Test) là danh sách chính xác các nguồn **thực sự được sử dụng** để sinh truy vấn (`focal`, `background`, `multi_source`, `open_set`) và cặp `hard_negative`.
- **Kết quả kiểm tra trực tiếp cho các nguồn bị nghi ngờ ([V2_LEAKAGE_AUDIT.json](file:///d:/Vifarm_App/V2_LEAKAGE_AUDIT.json#L11-L25)):**
  - `106642893` (`André Götzmann`): `in_val_selected = false`, `in_test_selected = false` (`focal=0, bg=0, multi=0, openset=0, hn=0`). Chỉ nằm ở Gallery distractor V1; đã sửa nhãn thành `dev_author_excluded_from_held_out`.
  - `46927553` (`ŠJů`): `in_val_selected = false`, `in_test_selected = false`. Đã sửa nhãn thành `dev_author_excluded_from_held_out`.
  - `98197543` (`RG72`): `in_val_selected = false`, `in_test_selected = false`. Phát hiện cùng loại và đã sửa nhãn thành `dev_author_excluded_from_held_out`.
- **Kiểm tra 5 chiều (`source_id`, `normalized_author`, `source_group`, `sha256`, `background_source`) + Near-Duplicate nội dung:**
  - `unseen_val` (`21`) ∩ `dev_all_110`: **`0` giao cắt ở cả 5 chiều**.
  - `unseen_test` (`22`) ∩ `dev_all_110`: **`0` giao cắt ở cả 5 chiều**.
  - `val_selected_all` (`31`) ∩ `test_selected_all` (`32`): **`0` giao cắt ở cả 5 chiều**.
  - `held_out_val` / `held_out_test` ∩ `dev_queries + demo_kit`: **`0` giao cắt ở cả 5 chiều**.
- **Phát hiện công khai trung thực ở kiểm toán sâu R1 (không che giấu):**
  - Trong `10` nguồn `held_out_transformation` của Final Test, có **`5` nguồn** (`139883023`, `151657926`, `151913260`, `198897197`, `202926181`) từng mang cờ `in_hard_negative_v1 = 1` (xuất hiện trong các cặp **âm tính đúng TN** của V1 `HARD_NEGATIVES.json`, không phải Dev Stress queries và không phải 2 ca FP Hard-Negative của V1).
  - **Đánh giá ảnh hưởng trên kết quả Final Test đã khóa (không sửa tập/không chạy lại):**
    - Truy vấn `held_out` **không dùng** 5 nguồn này: `TP=8, FP=0, FN=3, TN=917` -> `P=100.00%, R=72.73%, F1=84.21%`.
    - Truy vấn `held_out` **có dùng** 5 nguồn này: `TP=33, FP=2, FN=2, TN=2,283` -> `P=94.29%, R=94.29%, F1=94.29%`.
    - Chế độ độc lập chính **`unseen_source`** (`22` nguồn mới 100%, `0` giao cắt với mọi tập V1 kể cả V1 Hard-Negative): `TP=66, FP=2, FN=4` -> **`P=97.06%, R=94.29%, F1=95.65%`**, `HN FP = 0/34`, `Open-Set FA = 0/15`.
- **Tình trạng Final Test:** Final Test đã chạy Single-Shot và **KHÔNG bị vô hiệu hóa** vì (a) 3 tác giả trùng Dev không hề tham gia sinh bất kỳ truy vấn Val/Test nào, (b) toàn bộ chế độ `unseen_source` đạt `PASS_STRICT_ZERO_LEAKAGE`, và (c) phần giao cắt V1-HN chỉ thuộc chế độ `held_out_transformation` (vốn đã được tách riêng khỏi `unseen_source` và không làm rò rỉ nhãn hay tham số). Trạng thái gate được đổi tên chính xác thành **`PASS_ZERO_LEAKAGE_WITH_HELD_OUT_DISCLOSURE`**.

### 2.3. Finding R03 — Agriculture Domain Distribution (P1)
- **Nguyên nhân chênh lệch:** Thuật toán chia split theo cụm chủ đề `>= 4` video của [wp2_collect_unseen_sources.py](file:///d:/Vifarm_App/research/vf_v2_benchmark/wp2_collect_unseen_sources.py) để đảm bảo đủ cặp Hard-Negative cùng chủ đề trong mỗi split đã đưa 3 cụm nông nghiệp (`coffee`, `chickens`, `tea_harvest`) vào Validation (`14` agri / `1` non-agri) và 1 cụm nông nghiệp (`goats`) cùng các cụm phi nông nghiệp (`rivers`, `food_processing`, `food`, `oceans`, `excavators`) vào Final Test (`4` agri / `12` non-agri).
- **Hiệu năng tách riêng Agriculture vs Non-Agriculture trên Final Test đã khóa ([domain_and_openset_breakdown.json](file:///d:/Vifarm_App/research/vf_v2_benchmark/logs/domain_and_openset_breakdown.json#L132-L277)):**
  - **`unseen_source` Agriculture (`4` nguồn, `15` pos pairs):** V1 `F1 = 58.33%` -> V2 Frozen **`F1 = 100.00%`** (`TP=15, FP=0, FN=0`, Focal Short-Insert `4/4`).
  - **`unseen_source` Non-Agriculture (`11` nguồn positive + `1` HN, `55` pos pairs):** V1 `F1 = 60.98%` -> V2 Frozen **`F1 = 94.44%`** (`TP=51, FP=2, FN=4`, Focal Short-Insert `6/8`).
  - **`held_out_transformation` Agriculture (`3` nguồn, `13` pos pairs):** V1 `F1 = 61.54%` -> V2 Frozen **`F1 = 92.86%`** (`TP=13, FP=2, FN=0`, Focal Short-Insert `2/2`).
  - **`held_out_transformation` Non-Agriculture (`7` nguồn, `33` pos pairs):** V1 `F1 = 62.50%` -> V2 Frozen **`F1 = 91.80%`** (`TP=28, FP=0, FN=5`, Focal Short-Insert `5/6`).
- **Tuyên bố giới hạn & hướng khắc phục không vi phạm khóa:** Không sửa đổi tập Final Test đã khóa. Cỡ mẫu `unseen_source` Agriculture trên Final Test nhỏ (`n = 4` nguồn, `15` cặp dương); đề xuất chạy bổ sung một bộ kiểm thử độc lập chuyên biệt nông nghiệp (trồng trọt/thu hoạch/chăn nuôi đa dạng) trong giai đoạn Shadow Evaluation (`VF-V2-006`) trước khi gỡ cờ thử nghiệm.

### 2.4. Finding R04 — Open-set Sample Independence (P2)
- Xác nhận và công khai rõ ràng: **`15` truy vấn Open-Set mỗi split được sinh từ `6` nguồn unseen độc lập** (`3` nguồn × `3` clip + `3` nguồn × `2` clip), nên các clip cùng nguồn có tương quan, **không được mô tả là `15` nguồn độc lập**.
- Kết quả tách theo 3 đơn vị đánh giá ([domain_and_openset_breakdown.json](file:///d:/Vifarm_App/research/vf_v2_benchmark/logs/domain_and_openset_breakdown.json#L299-L349)):
  - **Validation V2 Frozen:** Source-level **`0/6` (`0.00%`)**, Query-level **`0/15` (`0.00%`)**, Pair-level **`0/1,725` (`0.0000%`)** *(so với V1: `4/15` query FA, `4/1,725` pair FA)*.
  - **Final Test V2 Frozen:** Source-level **`0/6` (`0.00%`)**, Query-level **`0/15` (`0.00%`)**, Pair-level **`0/1,740` (`0.0000%`)** *(V1 cũng `0/6`, `0/15`, `0/1,740`)*.

---

## 3. Kiểm Chứng Bằng Chứng (Section 6 Checklist)

| Hạng mục yêu cầu | Trạng thái | Artifact / Bằng chứng dẫn chiếu |
|---|---|---|
| `V2_CHECKSUMS.sha256` | **PASS** | [V2_CHECKSUMS.sha256](file:///d:/Vifarm_App/V2_CHECKSUMS.sha256) (`12` file đối soát/log + `215` file MP4) |
| Log kiểm tra file MP4 thực tế | **PASS** | [mp4_integrity_check.log](file:///d:/Vifarm_App/research/vf_v2_benchmark/logs/mp4_integrity_check.log) (`215/215` tồn tại, khớp SHA-256, giải mã khung đầu/giữa/cuối thành công, `0` lỗi) |
| Log kiểm tra near-duplicate (phương pháp, ngưỡng, số cặp, xử lý sát ngưỡng) | **PASS** | [near_duplicate_audit.log](file:///d:/Vifarm_App/research/vf_v2_benchmark/logs/near_duplicate_audit.log) (`5,203` cặp across 5 groups, `0` vi phạm) + kiểm tra mắt thường [evidence_v2_borderline_neardup_sheet.jpg](file:///d:/Vifarm_App/evidence_v2_borderline_neardup_sheet.jpg) |
| Contact sheets của Hard Negative | **PASS** | [evidence_v2_val_hard_neg_sheet.jpg](file:///d:/Vifarm_App/evidence_v2_val_hard_neg_sheet.jpg) (`44` cặp có hướng) & [evidence_v2_test_hard_neg_sheet.jpg](file:///d:/Vifarm_App/evidence_v2_test_hard_neg_sheet.jpg) (`34` cặp có hướng) |
| Danh sách nguồn & giấy phép | **PASS** | [V2_SOURCE_MANIFEST.csv](file:///d:/Vifarm_App/V2_SOURCE_MANIFEST.csv) (`153` nguồn) & [V2_SELECTED_SOURCES.csv](file:///d:/Vifarm_App/V2_SELECTED_SOURCES.csv) (`63` nguồn được chọn) |
| Kết quả kiểm tra Ground Truth | **PASS** | [ground_truth_validation.log](file:///d:/Vifarm_App/research/vf_v2_benchmark/logs/ground_truth_validation.log) (`308` manifest segments, `416` CSV rows, `4/4` exact SHA-256 khớp byte, `0` lỗi) |
| Script Leakage Gate có thể chạy lại | **PASS** | [wp4_reconcile_r1.py](file:///d:/Vifarm_App/research/vf_v2_benchmark/wp4_reconcile_r1.py) + bộ unit test [test_v2_benchmark_integrity.py](file:///d:/Vifarm_App/research/vf_v2_benchmark/tests/test_v2_benchmark_integrity.py) |

---

## 4. Nghiệm Thu Acceptance Criteria & Bước Tiếp Theo

- **Báo cáo và manifest nhất quán:** Đạt (`100%` khớp giữa `V2_DATASET_AUDIT.md`, `V2_SOURCE_MANIFEST.csv`, `V2_SELECTED_SOURCES.csv`, `V2_LEAKAGE_AUDIT.json`).
- **Không giao cắt ngoài phạm vi từng regime:** Đạt (`unseen_source` và `Val ∩ Test` đạt `0` tuyệt đối; `held_out_transformation` có `0` giao cắt với Dev queries/Demo Kit và đã công khai rõ `5` nguồn trùng TN của V1 Hard-Negative).
- **Final selected sources được công khai:** Đạt (`V2_SELECTED_SOURCES.csv`, `63` nguồn, đủ cả focal và background).
- **Phân bố nông nghiệp & Open-Set minh bạch:** Đạt (tách rõ từng chế độ, từng đơn vị đánh giá, ghi rõ cỡ mẫu & giới hạn).
- **Tái lập Leakage Gate & bất biến V1/Final Test:** Đạt (`V2_VAL_MANIFEST.json`, `V2_TEST_MANIFEST.json`, `V2_FROZEN_CONFIG.json`, `V2_FINAL_*`, `services/video-fingerprint/`, `research/vf_v2_practice/` giữ nguyên `100%`).

**Kết luận Acceptance:** **`PASS`** — Tập dữ liệu và kết quả `VF-V2-003/004` (`CONDITIONAL GO`) đủ điều kiện nghiệm thu để chuyển tiếp sang giai đoạn tích hợp có kiểm soát (`VF-V2-006` Shadow Mode / Feature Flag, kèm khuyến nghị bổ sung tập kiểm thử độc lập chuyên sâu nông nghiệp).
