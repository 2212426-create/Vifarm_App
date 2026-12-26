# V2 GO / NO-GO DECISION — Quyết Định Nghiệm Thu Chuyển Tiếp Sang VF-V2-006 & VF-V2-007 (WP10)

**Mã tác vụ:** `VF-V2-004 (WP10)`  
**Ngày ban hành:** `2026-12-18`  
**Cấu hình thẩm định:** `V2_FROZEN_SW2s_086_082_floor_035` ([V2_FROZEN_CONFIG.json](file:///d:/Vifarm_App/V2_FROZEN_CONFIG.json))  
**Bằng chứng đầu vào:** Single-Shot Locked Final Benchmark tại [V2_FINAL_METRICS.json](file:///d:/Vifarm_App/V2_FINAL_METRICS.json), [V2_PERFORMANCE_RESULTS.csv](file:///d:/Vifarm_App/V2_PERFORMANCE_RESULTS.csv), và [V2_LEAKAGE_AUDIT.json](file:///d:/Vifarm_App/V2_LEAKAGE_AUDIT.json).

---

## 1. QUYẾT ĐỊNH CHÍNH THỨC: **`CONDITIONAL GO`**

**Phê duyệt chuyển tiếp có điều kiện sang `VF-V2-006 — Firebase Integration` (triển khai dưới feature flag / shadow mode, bắt buộc dùng tầng `Frame-Peak Top-15 Retrieval` và chính sách `candidate_only`) và `VF-V2-007 — Copyright Inspector V2`.**

Không chọn `NO-GO` vì V2 đã vượt xa V1 một cách nhất quán trên cả nguồn mới hoàn toàn (`Unseen-Source F1: 60.38% -> 95.65%`) lẫn biến thể mới (`Held-Out F1: 62.16% -> 92.13%`), đạt `0%` Open-Set FAR và `0%` Hard-Negative FP trên Final Test.  
Chọn **`CONDITIONAL GO`** (thay vì `GO` vô điều kiện) vì còn 4 giới hạn vận hành đã được định lượng trung thực cần kiểm soát trong pha tích hợp.

---

## 2. Bảng đối soát tiêu chí Go/No-Go đã đăng ký trước Final Test

| # | Tiêu chí WP10 (đăng ký trước Final Test) | Kết quả V1 (Final Test) | Kết quả V2 Frozen (Final Test) | Trạng thái |
|---|---|---|---|---|
| 1 | **Short Insert Recall tăng rõ rệt; nhóm `3–10s` hướng tới `>= 80%`** | All: `0/20 (0.0%)`<br>`3–10s`: `0/15 (0.0%)` | All: **`17/20 (85.0%)`**<br>`2s`: **`5/5 (100.0%)`**<br>`3–10s`: **`12/15 (80.0%)`** *(Held-Out `5/6 = 83.3%`, Unseen `7/9 = 77.8%`)* | **PASS** *(lưu ý Unseen `3–10s` = `77.8%`, sát mốc `80%`)* |
| 2 | **Global detection không suy giảm đáng kể** | `55` TP (`Exact = 2/2`, `Std = 23/25`) | **`55/55` (`100.0%`) TP V1 bảo toàn** (`Exact = 2/2`, `Std = 24/25`) | **PASS** |
| 3 | **Temporal Recall@IoU 0.5 hướng tới `>= 70%` trên đoạn cục bộ** | Local Query `R@0.5`: `6.3%`<br>Local Joint `R@0.5`: `4.7%` | Local Query `R@0.5`: **`87.4%`** *(Unseen `88.5%`, Held `85.7%`)*<br>Local Joint `R@0.5`: **`76.4%`** *(Unseen `74.4%`, Held `79.6%`)* | **PASS** (vượt xa mục tiêu trên cả Query & Joint) |
| 4 | **Kiểm soát FP trên Hard-Negative & Open-Set (cả cấp truy vấn và cấp cặp)** | Open-Set: `0/15` q (`0.0%`), `0/1.740` p (`0.0%`)<br>HN: `0/34` (`0.0%`)<br>Stress FP: `9` | Open-Set: **`0/15` q (`0.0%`), `0/1.740` p (`0.0%`)**<br>HN: **`0/34` (`0.0%`)**<br>Stress FP: **`4`** *(giảm `55.6%`; `0` FP từ nhánh Local V2)* | **PASS** |
| 5 | **Matching latency `< 500 ms/query` trên Gallery `100` nguồn (không tính extraction)** | Exhaustive: `128.95 ms/q` | **`Ret+Match Top-15`: `35.74 ms` mean (`P95 = 68.33 ms`)**<br>Exhaustive (un-instrumented): `149.26 ms` mean<br>Load-stress `1.000` nguồn: `142.46 ms` (`P95 = 170.04 ms`) | **PASS** (dư biên lớn khi bật `Top-15 Retrieval`) |
| 6 | **Không rò rỉ dữ liệu & không sửa ngưỡng sau Final Test** | — | `PASS_ZERO_LEAKAGE`; `V2_FREEZE_CHECKSUMS.sha256` xác minh 100% | **PASS** |

---

## 3. Các điều kiện bắt buộc cho `VF-V2-006` & `VF-V2-007` (Lý do chọn `CONDITIONAL GO`)

1. **Triển khai dưới Feature Flag / Shadow Mode trước khi bật chính thức (`VF-V2-006`):**
   - Giữ pipeline V1 chạy nguyên bản làm nguồn quyết định chính trong giai đoạn shadow; ghi song song đầu ra đoạn V2 (`segments[]`) vào trường riêng để giám sát FP thực tế trên dữ liệu người dùng mới trước khi chuyển đổi hoàn toàn.
2. **Bắt buộc giữ chính sách `candidate_only` & không đổi Auto-Hold policy:**
   - **Tuyệt đối không tự động kết luận vi phạm hay từ chối video từ `similarity_score` của pHash/DINOv2** (dù V2 đạt `0/34` HN FP trên Final Test, trên tập V1 Development vẫn còn `2/76` HN FP trên cảnh flycam máy gặt cùng chủ đề và `4` V1-global FP trên Final Test).
   - Giữ nguyên Auto-Hold chỉ cho **Exact SHA-256** (`1.0`).
3. **Bắt buộc bật tầng `Frame-Peak Top-15 Candidate Retrieval` trong Worker V2:**
   - Không dùng global-mean retrieval (đã chứng minh làm rơi `20%` focal short inserts), và không chạy exhaustive không giới hạn khi Gallery vượt `250+` nguồn để giữ latency `< 150 ms/query` và RSS `< 460 MB`.
4. **Hạn chế kỹ thuật đã biết cần ghi chú rõ trong giao diện Inspector V2 (`VF-V2-007`) & lộ trình sau bảo vệ:**
   - Video dọc (portrait) có viền đen letterbox/pillarbox lớn (`155137190`) làm giảm điểm DINOv2 CLS -> khuyến nghị bổ sung tiền xử lý `auto-crop` viền đen phía query ở vòng cải tiến tiếp theo (không cần re-index Gallery).
   - Chưa có bộ kiểm thử quay màn hình bằng camera vật lý (`NOT_RUN`); các biến thể đã đánh giá là biến thể FFmpeg có kiểm soát trên video CC thực tế.
   - Tập Open-Set unseen hiện dùng `6` nguồn độc lập mỗi split (tạo `15` truy vấn); nên tiếp tục mở rộng kho nguồn Open-Set khi vận hành thực tế.

---

## 4. Kết luận bàn giao

Hệ thống Local-Global Matching V2 (`SW2s_086_082_floor_035` + `Frame-Peak Top-15 Retrieval`) đã hoàn tất đầy đủ chuỗi kiểm chứng khoa học độc lập (`WP1–WP10`) và **đủ điều kiện `CONDITIONAL GO`** để triển khai sang **`VF-V2-006 — Firebase Integration`** và **`VF-V2-007 — Copyright Inspector V2`**.
