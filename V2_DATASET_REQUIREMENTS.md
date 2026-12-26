# V2 DATASET REQUIREMENTS — Protocol Chuẩn Bị Dataset Độc Lập Cho VF-V2-003 (WP7)

**Mã tác vụ:** `VF-V2-002 (WP7)` -> Bàn giao thực thi cho `VF-V2-003`  
**Ngày lập:** `2026-12-18`  
**Nguồn kiểm kê thực tế:** [SPLIT_MANIFEST.json](file:///D:/ViFarm-Research/vf-data-006/SPLIT_MANIFEST.json), [DATASET_MANIFEST.json](file:///D:/ViFarm-Research/vf-data-006/DATASET_MANIFEST.json), [STRESS_TEST_MANIFEST.json](file:///D:/ViFarm-Research/vf-data-006/STRESS_TEST_MANIFEST.json), [HARD_NEGATIVES.json](file:///D:/ViFarm-Research/vf-data-006/HARD_NEGATIVES.json).

---

## 1. Phân tách 3 tập dữ liệu nghiêm ngặt (Chống rò rỉ dữ liệu)

Để kết quả đánh giá V2 ở `VF-V2-003` có giá trị khoa học thực sự (không overfit vào các ca lỗi V1 đã phân tích trong `VF-V2-001` và `VF-V2-002`), toàn bộ dữ liệu phải tách tuyệt đối thành 3 vai trò theo **`source_group` (tác giả + nguồn gốc)**:

| Tập dữ liệu | Mục đích sử dụng | Quyền điều chỉnh thuật toán / ngưỡng | Nguồn dữ liệu thực tế đề xuất |
|---|---|---|---|
| **1. Development** | Phân tích lỗi, thiết kế thuật toán, debug prototype (`VF-V2-001`, `VF-V2-002`) | Được phân tích sâu, **không dùng làm số liệu Final Test cho V2** | `83` truy vấn Stress Test V1 (`20` nguồn đã dùng: `19` từ `external_holdout` + `1` từ `known_author_expansion`) + `20` Open-Set V1 + `76` Hard-Negative V1. |
| **2. Validation (V2-Val)** | So sánh các ứng viên thuật toán (`SW-2s`, `Diagonal Clustering`, `Constrained DP`), chọn siêu tham số (`W`, `score_threshold`, `frame_floor`, `dino_sanity_floor`) và **KHÓA cấu hình** trước khi test | **Tập DUY NHẤT** được dùng để lựa chọn cấu hình và khóa ngưỡng V2 | **`25` nguồn chưa từng dùng trong V1 Stress Test** từ nhóm `vf001_validation` (`18` nguồn sau khi tách tác giả trùng `RG72`) + `vf001_train` (`3` nguồn) + `vf002_new_sources` (`4` nguồn). Bổ sung `>= 5` video Open-Set mới và `>= 10` cặp Hard-Negative mới không trùng tác giả. |
| **3. Final Test (V2-Test)** | Đánh giá mù **MỘT LẦN DUY NHẤT (single-shot)** sau khi đã khóa cấu hình tại `V2_FROZEN_SELECTION.md` | **CẤM TUYỆT ĐỐI** dùng để sửa ngưỡng, chọn thuật toán, hay chỉnh lại cho đẹp trên Demo Kit | **`33` nguồn `external_holdout` chưa từng dùng trong V1 Stress Test** (kiểm chứng `0` trùng tác giả với `vf001_*` và `0` trùng `20` nguồn Development) + **`>= 15` video mới CC-licensed** (ưu tiên quay thực địa / Wikimedia Commons cùng chủ đề nông nghiệp cho Hard-Negative mới và Open-Set mới). |

### Kiểm chứng thực tế hiện trạng phân bổ nguồn từ `SPLIT_MANIFEST.json`
Kiểm kê trực tiếp ngày `2026-12-18` trên `110` nguồn xác minh (`100` Gallery + `10` Open-Set-only):
- `vf001_validation`: `19` nguồn (`17` tác giả; `6` nông nghiệp, `13` phi nông nghiệp) — **`0` nguồn bị dùng trong V1 Stress Test**.
- `vf001_train`: `3` nguồn (`3` tác giả) — **`0` nguồn bị dùng trong V1 Stress Test**.
- `vf002_new_sources`: `4` nguồn (`4` tác giả) — **`0` nguồn bị dùng trong V1 Stress Test**.
- `vf001_test`: `19` nguồn (`16` tác giả) — **`0` nguồn bị dùng trong V1 Stress Test** (giữ làm nguồn nhiễu Gallery hoặc dự phòng độc lập; lưu ý tách tác giả `Fiver, der Hellseher` và `Wikideas1` vốn trùng với `known_author_expansion`).
- `external_holdout`: `52` nguồn (`50` tác giả) — `19` nguồn đã dùng trong V1 Stress Test (`Development`), còn lại **`33` nguồn hoàn toàn sạch** chưa từng sinh truy vấn Stress Test.
- `known_author_expansion`: `3` nguồn (`1` nguồn đã dùng trong V1 Stress Test, `2` nguồn còn lại trùng tác giả với `vf001_validation`/`vf001_test` nên **không đưa vào `Final Test`**).
- `open_set_only`: `10` nguồn (`10` tác giả) — đã dùng sinh `20` truy vấn Open-Set V1 (`Development`), do đó cần thu thập thêm nguồn Open-Set mới tách biệt hoàn toàn cho `V2-Val` và `V2-Test`.

---

## 2. Quy tắc kiểm soát rò rỉ dữ liệu bắt buộc (Anti-Leakage Rules)

1. **Khóa theo `author` & `source_group`:** Nếu một tác giả có `>= 2` video, **tất cả** video của tác giả đó phải nằm cùng một split (`Development` HOẶC `Validation` HOẶC `Final Test`), không bao giờ tách ngang.
   - Đã xác định sẵn 3 tác giả giao cắt từ `SPLIT_MANIFEST.json`: `Fiver, der Hellseher`, `RG72`, `Wikideas1` -> loại khỏi `Final Test` hoàn toàn.
2. **Kiểm soát CẢ nguồn sao chép (`focal_source`) VÀ video nền (`background_source`) trong truy vấn ghép:**
   - Khi tạo truy vấn `short_insert` hoặc `multi_source`, cả video bị cắt chèn lẫn video nền bọc ngoài **phải thuộc đúng split đó** (ví dụ truy vấn `V2-Test` chỉ được ghép từ các nguồn trong `V2-Test`, tuyệt đối không lấy video nền từ `Development` hay `Validation`).
   - Lý do: trong V1, chính video nền cũng là `positive_source` nếu nằm trong Gallery; nếu lấy nền từ `Validation` ghép vào `Final Test` sẽ gây rò rỉ trực tiếp.
3. **Không đụng Demo Kit khi chọn ngưỡng:**
   - **Cấm tuyệt đối** thay đổi ngưỡng chỉ nhằm làm đẹp kết quả trên `DEMO_KIT.zip`. Demo Kit chỉ dùng kiểm thử tích hợp end-to-end sau khi đã khóa cấu hình.
4. **Kiểm định tự động trước khi chạy benchmark:**
   - `VF-V2-003` bắt buộc chạy script kiểm định giao cắt:
     `assert set(dev_authors).isdisjoint(val_authors)`
     `assert set(dev_authors).isdisjoint(test_authors)`
     `assert set(val_authors).isdisjoint(test_authors)`
     `assert set(val_all_sources).isdisjoint(test_all_sources)` (bao gồm cả `focal_source` lẫn `background_source`).

---

## 3. Cấu trúc các nhóm biến đổi bắt buộc cho `V2-Val` và `V2-Test`

Mỗi tập `V2-Val` và `V2-Test` phải bao phủ đủ 6 nhóm sau (số lượng tối thiểu đề xuất cho **mỗi split**):

| # | Nhóm kiểm thử | Quy mô tối thiểu / split | Chi tiết tạo mẫu & Yêu cầu kiểm soát |
|---|---|---:|---|
| 1 | **Short Insert (`2s, 3s, 5s, 10s`)** | `20` truy vấn (`5` mỗi mốc `2s, 3s, 5s, 10s`) | Chèn đoạn cắt từ `focal_source` vào vị trí **ngẫu nhiên có kiểm soát** (đầu, giữa, cuối; bao gồm cả mốc bán giây như `4.5s`, `6.5s` để test lệch pha `1 FPS`) trên video nền dài `15s–30s` thuộc cùng split. |
| 2 | **Multi-Source Compilation** | `10` truy vấn | Ghép `2` đến `3` nguồn khác nhau (ví dụ `4s` nguồn A + `5s` nguồn B + `4s` nguồn C, có thể xen kẽ đoạn nền không thuộc Gallery). |
| 3 | **Multiple Segments (Cùng 1 nguồn)** | `8` truy vấn | Gồm 2 dạng: (a) **Reordered** (3 đoạn từ cùng 1 nguồn bị đảo thứ tự, mỗi đoạn `3s–5s`), (b) **Interrupted / Split** (cùng 1 nguồn bị ngắt quãng bởi `2s–4s` cảnh khác ở giữa) để kiểm thử quy tắc *không gộp đoạn rời rạc*. |
| 4 | **Biến đổi chuẩn + kết hợp** | `25` truy vấn (`5` mỗi loại) | `crop` (`20%` và `40%`), `watermark` (logo + text động), `mirror` (lật ngang thuần + lật ngang kèm crop), `reencode` (CRF cao + hạ độ phân giải `360p`), `speed_change` (`0.67x, 0.75x, 1.25x, 1.35x, 1.5x`). Ngoài ra nên có `>= 5` ca **kết hợp local + transform** (ví dụ short insert `3s` có kèm reencode hoặc speed `1.25x`). |
| 5 | **Hard Negative mới** | `>= 20` cặp có hướng (`>= 10` cặp vô hướng) | Các video **khác tác giả, khác nguồn quay** nhưng cùng chủ đề dễ nhầm ngữ nghĩa (flycam máy gặt, cánh đồng lúa, đàn bò/cừu, vườn rau nhà kính, người làm vườn). Lưu ý phân tách rõ `author_a != author_b` và kiểm tra trực quan để xác nhận không phải bản re-upload. |
| 6 | **Open-Set mới** | `>= 15` truy vấn (x `100+` gallery = `>= 1.500` cặp âm tính) | Video hoàn toàn ngoài Gallery (nông nghiệp + phi nông nghiệp), dùng để đo **Open-Set False Accept Rate** ở cấp truy vấn và cấp cặp. |

---

## 4. Schema Ground Truth bắt buộc cho V2 (Cả Query & Reference)

Mọi mục trong `V2_VAL_MANIFEST.json` và `V2_TEST_MANIFEST.json` phải ghi rõ khoảng thời gian trên **cả trục Query lẫn trục Reference** theo đơn vị **giây** (và chứa SHA-256 + thông số FFmpeg tái lập):

```json
{
  "case_id": "v2test_ins3s_001",
  "split": "v2_final_test",
  "kind": "short_insert_3s",
  "query_sha256": "<sha256>",
  "query_duration_sec": 18.0,
  "source_group_ids": ["group_focal_a", "group_bg_b"],
  "background_source_id": "bg_video_id_or_external",
  "background_in_gallery": true,
  "positive_sources": ["focal_video_id", "bg_video_id"],
  "ground_truth_segments": [
    {
      "segment_id": "seg_0",
      "reference_video_id": "bg_video_id",
      "role": "background_part_1",
      "query_start": 0.0,
      "query_end": 5.5,
      "reference_start": 0.0,
      "reference_end": 5.5,
      "playback_speed": 1.0,
      "transforms": ["reencode"]
    },
    {
      "segment_id": "seg_1",
      "reference_video_id": "focal_video_id",
      "role": "focal_short_insert",
      "query_start": 5.5,
      "query_end": 8.5,
      "reference_start": 2.0,
      "reference_end": 5.0,
      "playback_speed": 1.0,
      "transforms": ["short_insert_3s"]
    },
    {
      "segment_id": "seg_2",
      "reference_video_id": "bg_video_id",
      "role": "background_part_2",
      "query_start": 8.5,
      "query_end": 18.0,
      "reference_start": 5.5,
      "reference_end": 15.0,
      "playback_speed": 1.0,
      "transforms": ["reencode"]
    }
  ],
  "ffmpeg_recipe": "exact command string for reproducibility"
}
```

### Quy tắc kiểm tra chất lượng Ground Truth
- Mọi khoảng đều phải thỏa `0.0 <= query_start < query_end <= query_duration_sec` và `0.0 <= reference_start < reference_end <= reference_duration_sec`.
- Sai lệch độ dài do biến đổi tốc độ phải khớp công thức: `(reference_end - reference_start) ≈ playback_speed * (query_end - query_start)` (dung sai `<= 0.15s` do biên khung hình MP4).
- Mọi file MP4 tạo ra phải được kiểm tra bằng `probe_video()` (đọc được `fps > 0`, `frames > 0`, không lỗi seek/EOF) và lưu checksum vào `V2_CHECKSUMS.sha256`.
