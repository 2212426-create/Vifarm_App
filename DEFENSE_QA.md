# DEFENSE Q&A — Bộ Câu Hỏi Phản Biện & Trả Lời Có Bằng Chứng Cho VF-V2-002 (WP8)

> Mọi số liệu hiệu năng V2 trong tài liệu này được gắn nhãn rõ là **DEVELOPMENT** (trên dữ liệu V1 đã biết) và phân biệt rạch ròi với **FINAL TEST** sẽ thực hiện trên tập dữ liệu mới độc lập ở `VF-V2-003`.

---

### Câu 1: Tại sao V1 bỏ sót 11/11 đoạn chèn ngắn dù DINOv2 nhận ra hình ảnh tới `0.99`?
**Trả lời:** Trong [pipeline.py](file:///d:/Vifarm_App/services/video-fingerprint/pipeline.py#L387-L388), V1 dùng 2 ràng buộc toàn cục: (1) loại mọi giả thuyết căn chỉnh có độ phủ `< 80%` chiều dài query (`counts < 0.80 * q_len`), và (2) chia tổng điểm cho toàn bộ số khung hình `q_len` (`scores.sum(axis=1) / q_len`). Khi một đoạn chèn `2.0s–4.5s` nằm trong video dài `10s–17.5s`, tổng điểm của `2–4` khung hình khớp (`~0.95–0.99`) bị chia loãng cho `10–18` khung hình nên tụt xuống `0.18–0.41 << 0.7463`. V2 khắc phục bằng cách chấm điểm trên **độ dài đoạn cục bộ** và bỏ ràng buộc phủ 80%.

### Câu 2: Tại sao phương pháp đơn giản `Sliding Window W=2s + Segment Merging` lại đạt `tIoU` tốt hơn `Diagonal Clustering` và `Constrained DP`?
**Trả lời:** Trên cặp `multi_reordered` (3 đoạn cắt từ **cùng 1 video nông nghiệp** bị đảo thứ tự), tương đồng DINOv2 giữa các cảnh khác thời điểm trong cùng video vẫn khá cao (`0.82–0.88`). `Diagonal Clustering` (`frame_threshold=0.76`) và `Constrained DP` (`mu=0.68`) bị hiệu ứng *over-extension*: nối liền cả 3 đoạn đảo thứ tự thành 1 khoảng dài `[0, 10.5s]` (`multi_segment tIoU` chỉ đạt `0.483` và `0.454`). Trong khi đó, `Sliding Window W=2s` dùng ngưỡng cao hơn (`frame_floor=0.85, score_threshold=0.88`) chỉ giữ các đỉnh khớp chính xác, rồi `merge_consistent_segments` kiểm tra **tính nhất quán quỹ đạo offset** (`|predicted_ref_start - actual_ref_start| <= 1.5s`), tách gọn cả 3 đoạn đảo thứ tự (`multi_segment tIoU = 0.789`, `all-GT tIoU = 0.771`, và không làm tăng Hard-Negative FP từ `2` lên `3`). Điều này minh họa đúng nguyên tắc kỹ thuật: *phương pháp đơn giản, dễ giải thích đôi khi kiểm soát biên tốt hơn thuật toán phức tạp*.

### Câu 3: Dùng cửa sổ ngắn `2 giây` ở `1 FPS` (`2` khung hình) có vi phạm nguyên tắc "không dùng 1 khung hình làm bằng chứng đủ" và có dễ bị báo giả không?
**Trả lời:**
- **Không vi phạm:** Tại [sliding_window.py](file:///d:/Vifarm_App/research/vf_v2_local_matching/sliding_window.py#L78-L80), với `W=2`, luật yêu cầu **cả `2/2` khung hình liên tiếp** có thứ tự thời gian đồng biến đều phải vượt `frame_floor = 0.85` và trung bình `>= 0.88` (unit test `test_single_high_frame_never_triggers_any_local_matcher` chứng minh 1 khung hình `1.0` luôn bị từ chối `100%`).
- **Đánh đổi trung thực:** Ở `1 FPS`, đoạn chèn `2.0s` (hoặc `2.5s` lệch pha nửa giây `[6.5s, 9.0s]`) về mặt toán học chỉ chứa đúng `2` khung hình nguyên (`floor(2.0 * 1) = 2`). Nếu bắt buộc `min_matched_frames >= 3` ở `1 FPS`, Recall trên `5` ca `2.0s–2.5s` sẽ là `0/5`. Thực nghiệm `2 FPS` cô lập ([experiment_2fps.py](file:///d:/Vifarm_App/research/vf_v2_local_matching/experiment_2fps.py)) chứng minh nâng lên `2 FPS` giúp cả `5/5` ca đạt `4–5` khung hình khớp (`Recall = 5/5`, `tIoU = 0.9862`) mà vẫn giữ `min_frames >= 3`, nhưng đánh đổi tăng **`1.946x`** thời gian trích xuất CPU (`4.33s` vs `2.22s`/video) và gấp đôi bộ nhớ cache.

### Câu 4: Tại sao không dùng pHash làm bộ lọc (hard-gate) trước DINOv2 để chạy nhanh hơn, mà lại dùng "DINOv2 Sanity Floor" cho `pHash-only`?
**Trả lời:**
- Nếu dùng **pHash làm hard-gate cho DINOv2**, toàn bộ `18` ca TP mà chỉ DINOv2 bắt được (như `heavy_crop`, `mirror_crop`, `speed_change 1.35x` nơi pHash sụp xuống `0.50–0.63`) sẽ bị loại sạch — làm giảm nghiêm trọng Recall.
- Ngược lại, trong toàn bộ `8.300` cặp Stress Test, **`9/9` (`100%`) FP của V1** đều là ca **chỉ pHash khớp** với DINOv2 gần bằng 0 (`0.0000–0.2572`), trong khi **`11/11` ca `pHash-only TP`** của V1 đều có DINOv2 từ `0.4592` trở lên. Vì vậy, `DINOv2 Sanity Floor = 0.35` **chỉ áp dụng khi cặp chỉ có pHash khớp** giúp loại `9/9` FP mà **mất `0/11` TP** — đồng thời giữ nguyên nhánh DINOv2 chạy độc lập hoàn toàn.

### Câu 5: Tại sao không gộp điểm tuyến tính (Score Fusion: `w * DINOv2 + (1-w) * pHash`) thay cho Hybrid Union?
**Trả lời:** Bảng ablation WP4 trong [V2_DEVELOPMENT_METRICS.json](file:///d:/Vifarm_App/V2_DEVELOPMENT_METRICS.json) kiểm chứng trực tiếp 12 cấu hình Score Fusion (`w ∈ {0.5, 0.65, 0.75}`, `τ ∈ {0.68, 0.70, 0.72, 0.75}`): **mọi cấu hình Score Fusion đều cho F1 thấp hơn Hybrid Union + Sanity Floor (`93.55%`)**. Ví dụ ở `w=0.5, τ=0.70`, Score Fusion mất `7/18` ca `DINOv2-only TP` (`heavy_crop`/`mirror_crop` bị điểm pHash thấp kéo tụt) và `1/11` ca `pHash-only TP` (`F1 = 88.76%`). Do pHash và DINOv2 có điểm mạnh bổ trợ vuông góc, cơ chế Union bảo toàn Recall tốt hơn Fusion tuyến tính.

### Câu 6: V2-C có giải quyết được 2 ca Hard-Negative máy gặt Claas không? Tại sao không hạ ngưỡng hay lọc theo độ tương phản (contrast)?
**Trả lời:** **Không — và báo cáo thừa nhận thẳng điều này.** Cả 2 ca Hard-Negative (`51833130` vs `106640528` và `51833130` vs `new_45479793`) vẫn còn (`2/76` FP trên `V2-C SW-2s`, tăng nhẹ lên `3/76` trên `Diagonal Clustering` do chiều đảo ngược không còn bị chặn bởi coverage 80%). Khi thử bộ lọc `background_contrast >= 0.03` trong WP4, nó chỉ loại được `1/2` ca Hard-Negative nhưng lại làm mất **`4` TP thật** thuộc nhóm `heavy_crop`/`mirror_crop` (vì video lia máy đều có contrast thấp `0.01–0.02`). Vì vậy, giải pháp đúng đắn về kỹ thuật và sản phẩm là **không tự động kết luận vi phạm từ similarity**, giữ chặt chính sách `candidate_only` để kiểm duyệt viên đối chiếu trực quan 2 đoạn thời gian đã định vị.

### Câu 7: Kết quả `F1 = 93.55%` (so với `81.32%` của V1) có được phép kết luận ngay là V2 sẵn sàng lên production không?
**Trả lời:** **TUYỆT ĐỐI KHÔNG.** Toàn bộ kết quả trong `VF-V2-002` đều gắn nhãn **`DEVELOPMENT`** vì các siêu tham số (`W=2s`, `0.85/0.88`, `floor=0.35`) được khảo sát trên chính tập dữ liệu V1 đã biết lỗi. Để kết luận khoa học và đưa vào production, bắt buộc phải thực hiện `VF-V2-003`: chọn và khóa ngưỡng duy nhất trên tập **Validation độc lập** (`25` nguồn chưa từng dùng trong V1 Stress), sau đó đánh giá mù **1 lần duy nhất** trên tập **Final Test độc lập** (`33` nguồn `external_holdout` sạch + Hard-Negative/Open-Set mới).

### Câu 8: Hệ thống đảm bảo không gộp nhầm các đoạn rời rạc hoặc khác nguồn như thế nào?
**Trả lời:** Hàm `_are_segments_mergeable()` tại [localization.py](file:///d:/Vifarm_App/research/vf_v2_local_matching/localization.py#L175-L217) kiểm tra đồng thời 4 điều kiện cứng: (1) cùng `reference_video_id`, `branch`, `orientation`; (2) khoảng cách trên trục query `<= 1.0s`; (3) chênh lệch tốc độ `<= 0.25`; (4) sai lệch dự đoán quỹ đạo offset trên trục reference `<= 1.5s`. Unit test `test_merge_never_combines_different_sources_or_disjoint_segments` kiểm chứng trực tiếp 4 trường hợp cấm gộp này.

---

### Câu 9 (VF-V2-003/004): Làm sao chứng minh kết quả Final Test không bị rò rỉ dữ liệu hay overfit vào Gallery V1 cũ?
**Trả lời:** Chúng em áp dụng 3 lớp bảo vệ độc lập: (1) **Tách minh bạch 2 chế độ đánh giá:** không bao giờ gọi `100` nguồn Gallery V1 cũ là `unseen_source` (chỉ gọi là `held_out_transformation`), và tải mới hoàn toàn **`43` video thật có giấy phép CC từ Wikimedia Commons** làm nhóm `unseen_source` (`0` trùng ID, `0` trùng tác giả, `0` trùng SHA-256, `0` trùng video nền, `0` vi phạm near-duplicate qua `4.762` cặp quét tại [V2_LEAKAGE_AUDIT.json](file:///d:/Vifarm_App/V2_LEAKAGE_AUDIT.json)); (2) **Cô lập mã nguồn WP5:** `wp5_validation_selection.py` chỉ đọc `V2_VAL_MANIFEST.json`, khóa mật mã [V2_FREEZE_CHECKSUMS.sha256](file:///d:/Vifarm_App/V2_FREEZE_CHECKSUMS.sha256) trước khi chạy Final Test; (3) Trên nhóm **`unseen_source` mới 100%**, V2 Frozen vẫn đạt **`F1 = 95.65%`** (`Precision = 97.06%`, `Recall = 94.29%`, `Local R@0.5 = 88.5%`, `Open-Set FAR = 0%`, `Hard-Negative FP = 0/34`), chứng minh khả năng tổng quát hóa thật.

### Câu 10: Khi mở rộng lên nhiều video và thêm tầng Candidate Retrieval Top-K, liệu bước chọn ứng viên có vô tình trở thành "hard gate" làm rơi đoạn chèn ngắn như V1 không?
**Trả lời:** Nếu dùng **Naive Global-Mean Retrieval** (trung bình vector cả video), thực nghiệm trên Final Test cho thấy **`Focal Short-Insert Recall@15` tụt xuống chỉ còn `80%` (`16/20`)** — tức làm rơi `20%` đoạn chèn ngắn trước khi Local Matching kịp chạy! Để khắc phục, chúng em thiết kế **`FramePeakCandidateIndex`** ([extended_eval.py](file:///d:/Vifarm_App/research/vf_v2_benchmark/extended_eval.py#L51-L131)) chấm điểm ứng viên bằng trung bình **Top-2 đỉnh khung hình cục bộ** qua 1 phép nhân ma trận BLAS `(Q, 384) @ (384, M_total)`. Kết quả trên Final Test: đạt **`100.0%` Recall@5 / @10 / @15** trên cả toàn bộ `116` cặp dương lẫn `20/20` đoạn chèn ngắn, khớp **100% tuyệt đối** với Exhaustive (`107/4/9 = 107/4/9`), trong khi giảm độ trễ khớp `100` nguồn xuống chỉ **`35.74 ms/query` (`P95 = 68.33 ms`)** và mở rộng lên `1.000` nguồn chỉ mất `142.46 ms`.

### Câu 11: Tổng RAM thực tế của hệ thống là bao nhiêu? Con số `0.09 MB` ở báo cáo trước có đại diện cho RAM server không?
**Trả lời:** **Không.** Con số `0.09–0.27 MB` là `tracemalloc` Python heap gia tăng trong lúc đối chiếu, **không đại diện cho tổng RAM tiến trình**. Trong WP9 ([V2_PERFORMANCE_RESULTS.csv](file:///d:/Vifarm_App/V2_PERFORMANCE_RESULTS.csv)), chúng em đo trực tiếp **Process RSS của hệ điều hành Windows (`K32GetProcessMemoryInfo`)**: tiến trình Python khởi điểm `38.0 MB`, sau khi nạp PyTorch + DINOv2 ViT-S/14 tăng thêm **`+333.3 MB`** lên `372.4 MB`, và đạt đỉnh **Peak Process RSS = `445.8 MB`** khi vừa trích xuất vừa đối chiếu `100` nguồn (tăng lên `455.4 MB` ở bài kiểm thử tải `1.000` nguồn) — hoàn toàn chạy ổn định trên CPU máy cục bộ mà không phát sinh chi phí GPU.

### Câu 12: Tại sao Final Test đạt `F1 = 94.27%` (`Unseen = 95.65%`) mà quyết định WP10 vẫn là `CONDITIONAL GO` thay vì `GO` vô điều kiện?
**Trả lời:** Vì kỷ luật kỹ thuật không cho phép che giấu hạn chế: (1) Vẫn cần chạy dưới **feature flag / shadow mode** trong `VF-V2-006` để giám sát FP thực tế trên luồng upload thật; (2) Chính sách **`candidate_only`** bắt buộc phải giữ nguyên (không tự động từ chối hay kết luận vi phạm từ similarity, vì vẫn còn `4` ca FP kế thừa từ nhánh V1 global và `2/76` ca Hard-Negative máy gặt trên Development); (3) Các video dọc có viền đen letterbox lớn (`155137190`) vẫn gây `5/9` ca FN còn lại (cần thêm bước auto-crop viền đen phía query ở pha tiếp theo); và (4) dữ liệu quay màn hình bằng camera vật lý vẫn là `NOT_RUN`. Vì vậy `CONDITIONAL GO` phản ánh đúng độ chín kỹ thuật để tiến sang `VF-V2-006` và `VF-V2-007`.


---

## Phần 3 — Câu Hỏi Phản Biện Tích Hợp & Kiểm Duyệt (VF-V2-006/007)

1. **Hỏi:** Nếu thuật toán V2 gặp lỗi ngoại lệ khi chạy trên production, liệu hệ thống kiểm duyệt V1 có bị treo hay mất kết quả không?
   - **Đáp:** Không. Trong `firebase_worker.py`, nhánh V2 chạy hoàn toàn bên trong khối `try/except` tách biệt sau khi V1 hoàn tất. Lỗi V2 chỉ được ghi an toàn vào `copyright_evidence_v2/{jobId}.error` (`analysisStatus = "error"`), trong khi V1 vẫn commit `analysis_results`, `videos` và chính sách Auto-Hold SHA-256 bình thường (đã kiểm chứng thực tế qua ca `T12` trong `V2_E2E_TEST_RESULTS.csv`).

2. **Hỏi:** Tại sao không bật Auto-Hold cho V2 khi độ chính xác trên Final Test đạt trên 94%?
   - **Đáp:** Vì điểm tương đồng thị giác (pHash/DINOv2) là tín hiệu tương đồng kỹ thuật, **không phải bằng chứng sở hữu pháp lý hay quyền cấp phép sử dụng** (người đăng có thể đã mua giấy phép hoặc quay cảnh cùng chủ đề nông nghiệp như máy gặt/cánh đồng). Do đó, Auto-Hold chỉ áp dụng duy nhất cho **Exact SHA-256** đủ 5 điều kiện bảo vệ (`evaluate_auto_hold`), còn toàn bộ kết quả V2 là `candidate_only` để kiểm duyệt viên đối chiếu trực tiếp qua Inspector V2.

3. **Hỏi:** Làm thế nào để lùi ngay về V1 nếu phát sinh bất thường mà không cần build hay deploy lại code?
   - **Đáp:** Đổi trường `system_config/copyright_worker.processingMode` sang `"V1_ONLY"` trực tiếp trên giao diện Admin Web (chỉ quyền `admin`) hoặc Firestore Console. Trước mỗi job, Worker đọc cấu hình này; khi là `V1_ONLY`, toàn bộ nhánh V2 bị bỏ qua với `0 ms` chi phí và `0` tài liệu `copyright_evidence_v2` mới (đã kiểm chứng ca `T13`).

4. **Hỏi:** Tại sao không lưu embedding DINOv2 384 chiều vào `copyright_evidence_v2` trên Firestore?
   - **Đáp:** Lưu embedding làm phình dung lượng tài liệu Firestore (dễ chạm giới hạn 1 MiB và tăng chi phí đọc/ghi trên gói Spark) trong khi Admin Inspector chỉ cần khoảng thời gian khớp (`query_start/end`, `reference_start/end`), điểm tương đồng và tối đa `24` cặp khung hình đại diện (`evidence_frame_pairs`). Embedding tiếp tục được lưu cục bộ trong Private Blob Store của Worker.

5. **Hỏi:** Nếu người dùng thay thế video (`assetVersion` tăng `1 → 2`) ngay trong lúc Worker đang chạy V2 cho `v1` thì sao?
   - **Đáp:** Transaction `commit_success()` kiểm tra nguyên tử `videos/{videoId}.assetVersion == job.assetVersion`. Nếu lệch phiên bản, job `v1` bị đánh dấu `superseded` (`ASSET_VERSION_STALE`) và tài liệu `copyright_evidence_v2/{jobId_v1}` không được ghi. Ngay cả khi xem lại dữ liệu cũ, Inspector V2 vẫn so sánh `evidence.assetVersion !== item.asset_version` và hiện cảnh báo đỏ `Evidence Stale` (đã kiểm chứng ca `T09`).
