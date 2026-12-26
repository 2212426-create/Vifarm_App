# Lộ Trình Học Tập & Nắm Vững Hệ Thống Copyright V2 (STUDENT_LEARNING_ROADMAP)

> **Dành cho:** Sinh viên chủ trì đề tài ViFarm Copyright V2 (chuẩn bị bảo vệ khóa luận ngày 24/12/2026)
> **Nhánh mã nguồn đóng băng:** `rc/copyright-v2-release` @ commit `9eac795d030fd25a033d84006f190a723df6c9bb`
> **Thuật toán đã khóa:** `vf-hybrid-local-v2.0-frozen-rc1` (`V2_CONFIG_HASH = 0f999393581233f14a80b1192c9692d12dcd5535dd102befde37ef7e3b516f90`)
> **Nguyên tắc học thuật:** AI Agent viết mã nguồn triển khai và test; **sinh viên phải đọc hiểu từng công thức, từng hàm, tự giải bài tập trong `research/vf_v2_practice/` và tự trả lời phản biện trước hội đồng.**

---

## 1. Kiến Trúc Tổng Thể Hệ Thống (End-to-End Flow)

```mermaid
flowchart LR
    M["Flutter Mobile App\nUpload MP4 -> Cloudinary\nTạo videos + analysis_requests"] --> F["Firestore Production\nmytiktokclone-f9789\nRuleset 64d1c281"]
    F --> W["Copyright Worker Python\n(firebase_worker.py + firebase_adapter.py)\nAllowlist WP2 + Mode V2_SHADOW"]
    W --> P["Trích Xuất Đặc Trưng (pipeline.py)\n1. SHA-256\n2. pHash-DCT63 (1 FPS, gốc + lật)\n3. DINOv2 ViT-S/14 (1 FPS, 384-D)"]
    P --> M1["Nhánh V1 Global (pipeline.py)\nExact SHA-256 + Global V1\n(Quyết định Auto-Hold SHA-256)"]
    P --> M2["Nhánh V2 Local-Global (v2_matcher.py)\nFrame-Peak Top-15 -> Sliding Window W=2\nSanity Floor 0.35 -> Merge -> Temporal NMS"]
    M1 --> F
    M2 --> E["Firestore copyright_evidence_v2/{jobId}\n(candidate_only, không Auto-Hold)"]
    E --> A["Admin Web Copyright Inspector V2\nĐối chiếu cạnh nhau + Dual Timeline\nKiểm duyệt thủ công (Approve/Reject/Appeal)"]
```

---

## 2. Lộ Trình 11 Khối Kiến Thức Cốt Lõi (Kèm Công Thức & Mã Nguồn Thực Tế)

### Khối 1 — SHA-256 Exact Matching (Tầng 1 — Nhanh nhất, Chính xác tuyệt đối)
- **Nguyên lý:** Băm toàn bộ byte của tệp MP4 thành chuỗi hex `64` ký tự (`256` bit). Chỉ cần đổi 1 byte (re-encode, cắt 0.1s, thêm watermark) thì SHA-256 thay đổi hoàn toàn.
- **Vai trò nghiệp vụ:** Là nhánh **DUY NHẤT** được phép kích hoạt **Auto-Hold** (`copyright_restricted`) khi đủ 5 điều kiện pháp lý/nghiệp vụ trong `evaluate_auto_hold()`.
- **Đọc code:** [pipeline.py :: sha256_file](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/services/video-fingerprint/pipeline.py#L59-L66) và [firebase_adapter.py :: evaluate_auto_hold](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/services/video-fingerprint/firebase_adapter.py#L122-L171).

### Khối 2 — pHash-DCT63 & Khoảng Cách Hamming (Tầng 2a — Dấu vân tay cấu trúc)
- **Nguyên lý:** Lấy mẫu `1 FPS` (1 khung hình/giây), chuyển ảnh xám, thu nhỏ `32×32`, biến đổi Cosine rời rạc (`DCT`), lấy vùng tần số thấp `8×8` (bỏ hệ số DC đầu tiên -> còn `63` bit), so sánh với giá trị trung vị để tạo chuỗi nhị phân 63 bit (lưu dạng hex cho cả bản gốc và bản lật ngang `mirrored_hashes`).
- **Công thức tương đồng:**
  $$S_{\text{phash}}(h_q, h_r) = 1 - \frac{d_H(h_q, h_r)}{63}$$
  trong đó $d_H(h_q, h_r) = \text{popcount}(h_q \oplus h_r)$ là số bit khác nhau.
- **Điểm mạnh / Yếu:** Rất nhanh trên CPU, chịu được nén lại (re-encode), đổi độ phân giải, lật ngang; nhưng yếu khi bị **cắt khung nặng (heavy crop)** hoặc **đổi tỷ lệ có viền đen (letterbox)** (dễ gây báo giả vì viền đen tạo cấu trúc DCT giống nhau).
- **Đọc code:** [pipeline.py :: _compute_phash_hex](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/services/video-fingerprint/pipeline.py#L217-L222) và [v2_matcher.py :: _phash_similarity_matrix](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/services/video-fingerprint/v2_matcher.py#L157-L162).

### Khối 3 — DINOv2 ViT-S/14 & Cosine Similarity (Tầng 2b — Ngữ nghĩa thị giác)
- **Nguyên lý:** Mô hình Vision Transformer tự giám sát `DINOv2 ViT-S/14` (không huấn luyện lại, trọng số khóa SHA-256 `b938bf1b...`) biến mỗi khung hình `224×224` thành vector CLS chuẩn hóa L2 kích thước `384` chiều ($\|e\|_2 = 1$).
- **Công thức tương đồng:**
  $$S_{\text{dino}}[q, r] = e_q^\top e_r = \sum_{d=1}^{384} e_{q,d} \cdot e_{r,d} \in [-1, 1]$$
- **Điểm mạnh / Yếu:** Kháng mạnh với watermark, crop vừa phải, đổi màu, đổi tốc độ; nhưng có thể đạt điểm cao (`0.77–0.80`) trên hai video khác tác giả có cảnh cực kỳ giống nhau (Hard Negative như flycam máy gặt), nên **không bao giờ dùng để tự động từ chối**.
- **Đọc code:** [pipeline.py :: LockedDinov2Loader & extract_features](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/services/video-fingerprint/pipeline.py#L77-L347) và [v2_matcher.py :: _normalize_embeddings](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/services/video-fingerprint/v2_matcher.py#L579-L587).

### Khối 4 — Global Matching (V1) & Nguyên Nhân Bỏ Sót Đoạn Ngắn
- **Nguyên lý V1:** Thử `7` giả thuyết tốc độ khóa trong `ALIGN_SPEEDS` ([config.py:L40](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/services/video-fingerprint/config.py#L40) & [v2_config.py:L83](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/services/video-fingerprint/v2_config.py#L83)): **`(0.5, 0.67, 0.8, 1.0, 1.25, 1.5, 2.0)`** và mọi độ lệch thời gian $\delta$, bắt buộc số khung hình hợp lệ phủ **$\ge 80\%$ chiều dài video truy vấn** và chia tổng điểm cho toàn bộ số khung hình `q_len`. *(Lưu ý: `0.75x` / `1.35x` là tốc độ biến đổi ngoài lưới dùng trong tập kiểm thử Stress Test, được bắt nhờ sai số căn chỉnh của lưới 7 giả thuyết trên.)*
- **Hệ quả:** Đoạn sao chép `2s–5s` chèn vào video `15s` có điểm khung hình `0.99` nhưng bị chia cho `15` -> tụt xuống `~0.19–0.33`, thấp hơn ngưỡng toàn cục (`0.7463`) -> V1 bỏ sót `11/11` đoạn chèn ngắn.
- **Đọc code:** [pipeline.py :: align_temporal & match_pair](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/services/video-fingerprint/pipeline.py#L355-L470) và [v2_matcher.py :: _v1_align_temporal_with_pairs](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/services/video-fingerprint/v2_matcher.py#L164-L219).

### Khối 5 — Sliding Window Matching Cục Bộ (`W = 2` khung hình ở `1 FPS`)
- **Nguyên lý:** Thay vì chấm toàn video, trượt cửa sổ độ dài `W = 2` khung hình qua mọi cặp vị trí bắt đầu `(q_0, r_0)` và `7` giả thuyết tốc độ $v$:
  $$\text{score}(q_0, r_0, v) = \frac{1}{W} \sum_{k=0}^{W-1} S_{\text{dino}}\!\big[q_0 + k,\; \text{round}(r_0 + k \cdot v)\big]$$
- **Quy tắc chống báo giả 1 khung hình (Multi-frame Evidence Rule):** Cấm tuyệt đối 1 khung hình cao kích hoạt cảnh báo. Với `W = 2` đã khóa (`V2_FROZEN_CONFIG.json`), **cả 2/2 khung hình liên tiếp** phải đạt `frame_floor >= 0.82` và trung bình cửa sổ `score_threshold >= 0.86`.
- **Đọc code:** [v2_config.py](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/services/video-fingerprint/v2_config.py#L42-L96) và [v2_matcher.py :: sliding_window_match_v2](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/services/video-fingerprint/v2_matcher.py#L459-L576).

### Khối 6 — DINOv2 Sanity Floor (`0.35`) — Giảm FP Không Mất TP
- **Nguyên lý:** Tuyệt đối **KHÔNG** dùng pHash làm cổng chặn (hard gate) cho DINOv2. Ngược lại, chỉ khi một cặp khớp **duy nhất nhờ pHash** (`pHash-only`, DINOv2 không khớp) thì mới kiểm tra ngưỡng sàn ngữ nghĩa `DINOv2 >= 0.35`.
- **Hiệu quả thực chứng:** Loại `9/9` (`100%`) FP của V1 trên Stress Test (nơi DINOv2 thực tế chỉ `0.00–0.26`) mà không làm mất `0/11` TP thật của nhánh pHash-only (`DINOv2 >= 0.46`).
- **Đọc code:** [v2_matcher.py :: match_pair_v2](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/services/video-fingerprint/v2_matcher.py#L658-L851).

### Khối 7 — Frame-Peak Top-15 Candidate Retrieval (Tăng Tốc Không Rơi Đoạn Ngắn)
- **Vấn đề:** Nếu trung bình toàn bộ vector video để tìm Top-K (Global-Mean Retrieval), đoạn chèn `2s–5s` bị loãng và rơi mất `20%` (`Recall@15 = 80%`).
- **Giải pháp:** Xếp chồng toàn bộ vector khung hình Gallery thành ma trận $G$, nhân ma trận BLAS một lần $E_q G^\top$, rồi với mỗi video nguồn lấy trung bình **Top-2 đỉnh khung hình cao nhất** để chọn **Top-15 ứng viên**.
- **Hiệu quả:** Đạt `100.0%` Recall@5/@10/@15 trên cả toàn bộ cặp dương lẫn `20/20` đoạn chèn ngắn trên Final Test, độ trễ khớp `100` nguồn chỉ `35.74 ms/query`.
- **Đọc code:** [v2_matcher.py :: FramePeakRetriever](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/services/video-fingerprint/v2_matcher.py#L589-L656) và [match_against_gallery_v2](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/services/video-fingerprint/v2_matcher.py#L854-L905).

### Khối 8 — Định Vị Thời Gian: Segment Merging, Temporal NMS & Temporal IoU
- **Offset-Consistent Merging:** Chỉ gộp 2 cửa sổ kế tiếp khi cùng nguồn, cùng hướng, chênh lệch khoảng cách query `<= 1.0s`, chênh tốc độ `<= 0.25`, và sai số quỹ đạo offset trên reference `<= 1.5s`. Cấm tuyệt đối gộp các đoạn rời rạc hoặc khác nguồn.
- **Temporal NMS:** Khử đoạn trùng lặp theo từng `reference_video_id` độc lập (`tIoU >= 0.50` hoặc độ bao phủ `>= 85%`).
- **Công thức Temporal IoU 1D:**
  $$\text{tIoU}([a_s, a_e], [b_s, b_e]) = \frac{\max(0, \min(a_e, b_e) - \max(a_s, b_s))}{(a_e - a_s) + (b_e - b_s) - \max(0, \min(a_e, b_e) - \max(a_s, b_s))}$$
- **Đọc code:** [v2_matcher.py :: compute_temporal_iou](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/services/video-fingerprint/v2_matcher.py#L133-L139), [merge_consistent_segments_v2](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/services/video-fingerprint/v2_matcher.py#L339-L414), [temporal_nms_v2](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/services/video-fingerprint/v2_matcher.py#L417-L456).

### Khối 9 — Firebase Worker, Cô Lập Lỗi & Cô Lập Production (WP2)
- **Chế độ vận hành (`processingMode`):** `V1_ONLY` (rollback tức thời) | `V2_SHADOW` (mặc định an toàn — V1 quyết định trạng thái, V2 ghi bằng chứng riêng trong `try/except`) | `V2_ASSISTED_REVIEW` (chỉ bật sau nghiệm thu).
- **Cơ chế chống ghi đè & tái thử:** Kiểm tra `assetVersion` + `leaseEpoch` trong Firestore Transaction nguyên tử; cô lập lỗi từng nguồn bảo vệ vượt 60s (`indexingStatus = unsupported`) để không làm sập Worker; cổng fail-closed `allowed_video_ids` (`--allowlist-file`) bảo vệ 100% dữ liệu người dùng thật khi demo.
- **Đọc code:** [firebase_adapter.py](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/services/video-fingerprint/firebase_adapter.py#L256-L1774), [firebase_worker.py](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/services/video-fingerprint/firebase_worker.py#L52-L366), [video_fingerprint_worker.py](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/services/video-fingerprint/video_fingerprint_worker.py#L92-L242).

### Khối 10 — Nghiệp Vụ Auto Hold, Appeal, Replace Video & Security Rules
- **Auto Hold:** Chỉ kích hoạt với **Exact SHA-256** đủ 5 điều kiện (nguồn active, quyền sở hữu đã xác minh, khác chủ sở hữu, không có giấy phép hợp lệ, không bị miễn trừ). Tuyệt đối không mở rộng sang pHash/DINOv2.
- **Appeal:** Người đăng gửi khiếu nại vào `copyright_appeals`, Admin xử lý (`approveCopyrightAppeal` / `rejectCopyrightAppeal`), ghi nhật ký bất biến vào `moderation_audit_logs` (Rules chặn mọi client update/delete).
- **Replace Video:** Tăng `assetVersion` (`1 -> 2`), tạo `analysis_requests/{videoId}_v2`; Transaction của Worker đảm bảo job `v1` cũ bị `superseded` và không bao giờ ghi đè bằng chứng `v2`.
- **Firestore Rules (`64d1c281`, `1,246` dòng):** Chỉ bổ sung `+29` dòng thu hẹp cho `copyright_evidence_v2` (Admin/Moderator read-only) và `system_config/copyright_worker` (Admin đổi đúng 3 mode hợp lệ, cấm sửa `copyright_worker_status`, không dùng wildcard).
- **Đọc code:** [firebase/firestore.rules](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/firebase/firestore.rules#L1115-L1200) và [apps/admin-web/src/lib/firebaseModeration.ts](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/apps/admin-web/src/lib/firebaseModeration.ts#L487-L1250).

### Khối 11 — Admin Copyright Inspector V2
- Hiển thị tổng quan V1 vs V2, trình phát song song Query/Reference (seek đồng bộ hai video qua `seekBoth`), Dual Timeline chỉ tô đúng khoảng khớp cục bộ, danh sách evidence frame pairs, lịch sử Appeal, và banner cảnh báo nguồn bảo vệ `unsupported` (>60s).
- **Đọc code:** [CopyrightEvidenceV2Panel.tsx](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/apps/admin-web/src/components/CopyrightEvidenceV2Panel.tsx#L70-L859) và [Moderation.tsx](file:///d:/Vifarm_App/.worktrees/rc-copyright-v2/apps/admin-web/src/pages/Moderation.tsx#L80-L1309).

---

## 3. Kế Hoạch Tự Học 4 Ngày Trước Khi Bảo Vệ (20/12 → 24/12/2026)

| Ngày | Mục tiêu | Hành động cụ thể của Sinh viên |
|---|---|---|
| **Ngày 1** | Nắm vững toán học & thuật toán lõi | Đọc Khối 1–8 ở trên + [CODE_WALKTHROUGH.md](file:///d:/Vifarm_App/CODE_WALKTHROUGH.md). **Tự cài đặt** 2 hàm trong [research/vf_v2_practice/student_tasks.py](file:///d:/Vifarm_App/research/vf_v2_practice/student_tasks.py) (`sliding_window_best_match` và `compute_temporal_iou`) rồi chạy `python -m unittest discover -s research/vf_v2_practice/tests -v` cho tới khi tự pass 100%. *(Lưu ý: Thư mục bài tập này hiện giữ nguyên trạng, AI không giải thay.)* |
| **Ngày 2** | Nắm vững hệ thống Firebase, Rules & Inspector | Đọc Khối 9–11 + mở trực tiếp `firebase_adapter.py`, `firestore.rules`, `CopyrightEvidenceV2Panel.tsx`. Chạy thử `.\scripts\vifarm_demo_ops.ps1 -Action doctor` và `rollback-v1` để hiểu luồng vận hành. |
| **Ngày 3** | Ôn luyện toàn bộ câu hỏi phản biện & giới hạn | Học kỹ toàn bộ 4 phần trong [DEFENSE_QA.md](file:///d:/Vifarm_App/DEFENSE_QA.md) và bảng công khai trung thực ở [FINAL_RELEASE_HANDOFF.md](file:///d:/Vifarm_App/FINAL_RELEASE_HANDOFF.md). Tập trình bày thẳng thắn cả ưu điểm lẫn 6 giới hạn kỹ thuật. |
| **Ngày 4** | Tổng duyệt Demo trực tiếp (Dry Run) | Làm theo từng bước trong [FINAL_DEMO_CHECKLIST.md](file:///d:/Vifarm_App/FINAL_DEMO_CHECKLIST.md): seed demo -> mở Admin Web (không `?demo=1`) -> diễn tập đủ 6 kịch bản trong 10 phút -> chạy `cleanup-demo` -> xác minh `0` diff. |
