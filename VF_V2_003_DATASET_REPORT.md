# VF-V2-003 — BÁO CÁO XÂY DỰNG DATASET ĐỘC LẬP & KIỂM ĐỊNH LEAKAGE GATE

**Mã tác vụ:** `VF-V2-003 (WP2–WP4)`  
**Ngày hoàn thành:** `2026-12-18`  
**Trạng thái Leakage Gate:** **`PASS_ZERO_LEAKAGE`**  
**Checksums bất biến:** [V2_CHECKSUMS.sha256](file:///d:/Vifarm_App/V2_CHECKSUMS.sha256)

---

## 1. Tóm tắt quy mô Dataset V2 đã xây dựng (Thực tế vs Mục tiêu WP3)

Toàn bộ video nguồn mới được lưu cô lập tại `D:\ViFarm-Research\vf-v2-dataset\` (tách biệt hoàn toàn khỏi kho V1 `D:\ViFarm-Research\vf-data-006\`). Toàn bộ manifest và Ground Truth được lưu tại thư mục gốc repo.

| Hạng mục kiểm thử (Mỗi split) | Mục tiêu WP3 | Validation (`V2_VAL_MANIFEST.json`) | Final Test (`V2_TEST_MANIFEST.json`) | Phân bổ `unseen_source` / `held_out_transformation` |
|---|---:|---:|---:|---|
| **Short Insert `2s, 3s, 5s, 10s`** | `20` (`5` mỗi mốc) | **`20`** (`5 / 5 / 5 / 5`) | **`20`** (`5 / 5 / 5 / 5`) | `12` unseen + `8` held-out mỗi split |
| **Multi-Source Compilation (`2–3` nguồn)** | `10` | **`10`** | **`10`** | `6` unseen + `4` held-out mỗi split |
| **Multiple Segments (`reordered` + `split`)** | `8` | **`8`** (`4` + `4`) | **`8`** (`4` + `4`) | `5` unseen + `3` held-out mỗi split |
| **Standard Transformations (`crop, wm, mirror, reenc, speed`)** | `25` (`5` mỗi loại) | **`25`** (`5×5`) | **`25`** (`5×5`) | `15` unseen + `10` held-out mỗi split |
| **Combined Local + Transformation** | `>= 5` | **`6`** | **`6`** | `4` unseen + `2` held-out mỗi split |
| **Exact SHA-256 Regression** | Bổ sung | **`2`** | **`2`** | `1` unseen + `1` held-out mỗi split |
| **Open-Set Queries** | `>= 15` | **`15`** *(từ `6` nguồn unseen)* | **`15`** *(từ `6` nguồn unseen)* | **`100%` unseen_source** |
| **Tổng truy vấn / split** | `~85` | **`86`** (`71` dương + `15` Open-Set) | **`86`** (`71` dương + `15` Open-Set) | `58` unseen + `28` held-out mỗi split |
| **Hard-Negative Pairs (có hướng)** | `>= 20` | **`44`** (`22` cặp vô hướng) | **`34`** (`17` cặp vô hướng) | **`100%` unseen_source** |
| **Kích thước Gallery đối chiếu** | `100+` | **`115`** (`100` V1 + `15` unseen Val) | **`116`** (`100` V1 + `16` unseen Test) | Gallery unseen tách rời tuyệt đối giữa Val và Test |

---

## 2. Xác minh siêu dữ liệu, bản quyền & Ground Truth ([V2_GROUND_TRUTH.csv](file:///d:/Vifarm_App/V2_GROUND_TRUTH.csv))

- Mọi nguồn mới (`43/43`) đều là video quay thực tế có giấy phép Creative Commons trên Wikimedia Commons (không sử dụng video sinh bởi AI), ghi đủ `source_id`, `author`, `source_group`, `source_url`, `license`, `sha256`, `duration_sec` trong [V2_SOURCE_MANIFEST.csv](file:///d:/Vifarm_App/V2_SOURCE_MANIFEST.csv).
- Mọi truy vấn sinh bằng FFmpeg đều ghi rõ `is_controlled_test_variant = 1`, câu lệnh `ffmpeg_recipe` đầy đủ, `query_sha256`, `playback_speed`, và khoảng thời gian Ground Truth trên **cả trục Query (`query_start`, `query_end`) lẫn trục Reference (`reference_start`, `reference_end`)** được kẹp chặt trong thời lượng thực tế (`probe_video`).
- Toàn bộ video nền ghép trong `short_insert`, `multi_segment_split`, và `local_plus_transform` đều lấy **cùng split và cùng `eval_regime`** — không bao giờ dùng video nền từ split khác.

---

## 3. Kết quả Leakage Gate bất biến ([V2_LEAKAGE_AUDIT.json](file:///d:/Vifarm_App/V2_LEAKAGE_AUDIT.json))

| Cặp giao cắt kiểm định | `source_id` | `author` | `sha256` | `background_source` | Near-Duplicate | Kết luận |
|---|---:|---:|---:|---:|---:|---|
| `Unseen Val` ∩ `Dev All (110)` | `0` | `0` | `0` | `0` | `0 / 2.100` | **PASS** |
| `Unseen Test` ∩ `Dev All (110)` | `0` | `0` | `0` | `0` | `0 / 2.200` | **PASS** |
| `Val All` ∩ `Test All` | `0` | `0` | `0` | `0` | `0 / 462` | **PASS** |
| `Held-Out Val` ∩ `Dev Queries` | `0` | `0` | `0` | `0` | N/A *(cùng Gallery V1)* | **PASS** *(công khai rõ là Held-Out)* |
| `Held-Out Test` ∩ `Dev Queries` | `0` | `0` | `0` | `0` | N/A *(cùng Gallery V1)* | **PASS** *(công khai rõ là Held-Out)* |

**SHA-256 khóa trước Validation Selection:**
- `V2_SOURCE_MANIFEST.csv`: `962d95046f1d26a9090a22e92264c4bb7cab12a8d109a041cd728b87a9911df0`
- `V2_VAL_MANIFEST.json`: `0503d2d8d21be0097ffc48a33b5b05c95e9009eb5952a6975a4dd748c796353e`
- `V2_TEST_MANIFEST.json`: `0ec33d28712fe823fd9288e309cb23c3c63df34926a24304a35d0e7d089a6741`
- `V2_GROUND_TRUTH.csv`: `43b9f6fd9a610b7d0717555f0354e10e602661f95dd568ae88cdb39992c0616a`

Chi tiết phân tích nguồn và kiểm tra trực quan Hard-Negative được ghi nhận đầy đủ tại [V2_DATASET_AUDIT.md](file:///d:/Vifarm_App/V2_DATASET_AUDIT.md).
