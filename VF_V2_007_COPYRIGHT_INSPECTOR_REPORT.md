# VF-V2-007 — BÁO CÁO NÂNG CẤP ADMIN WEB COPYRIGHT INSPECTOR V2

**Dự án:** ViFarm App — Admin Web (`apps/admin-web/`)  
**Nhánh tích hợp:** `feat/copyright-v2-integration`  
**Ngày hoàn thành:** `2026-12-18`  
**Kiểm chứng Build & Typecheck:** `npm run lint` (`tsc --noEmit`: `0` lỗi) & `npm run build` (`vite build`: thành công `8.85s`).

---

## 1. Kiến Trúc & Thành Phần Đã Triển Khai

| Tệp nguồn | Vai trò trong Copyright Inspector V2 |
|---|---|
| [CopyrightEvidenceV2Panel.tsx](file:///d:/Vifarm_App/apps/admin-web/src/components/CopyrightEvidenceV2Panel.tsx) | Component đối chiếu bằng chứng V2 hoàn chỉnh: Overview, Side-by-side synchronized video players, Dual Interactive Timeline, Evidence Frame Pairs, 9 trạng thái UI. |
| [ModerationInspectorModal.tsx](file:///d:/Vifarm_App/apps/admin-web/src/components/ModerationInspectorModal.tsx) | Nhúng `CopyrightEvidenceV2Panel` phía trên bảng kiểm duyệt chi tiết, bảo toàn nguyên vẹn toàn bộ quy trình Auto-Hold SHA-256, Khiếu nại (`copyright_appeals`), Miễn trừ và Nhật ký kiểm duyệt (`moderation_audit_logs`). |
| [Moderation.tsx](file:///d:/Vifarm_App/apps/admin-web/src/pages/Moderation.tsx) | Tự động nạp `copyright_evidence_v2/{evidenceId}` khi mở Inspector (hỗ trợ cả Firebase realtime và Local Coordinator `?demo=1`), theo dõi heartbeat Worker (`system_config/copyright_worker_status`) và cung cấp bộ chọn chế độ `V1_ONLY / V2_SHADOW / V2_ASSISTED_REVIEW` dành riêng cho Admin. |
| [firebaseModeration.ts](file:///d:/Vifarm_App/apps/admin-web/src/lib/firebaseModeration.ts) | Bổ sung `fetchFirebaseEvidenceV2()`, `fetchFirebaseWorkerStatus()`, `setFirebaseWorkerProcessingMode()` và ánh xạ không phá vỡ trường V2 trên `copyright_moderation_queue`. |
| [types.ts](file:///d:/Vifarm_App/apps/admin-web/src/types.ts) & [copyrightCoordinator.ts](file:///d:/Vifarm_App/apps/admin-web/src/lib/copyrightCoordinator.ts) | Định nghĩa đầy đủ kiểu dữ liệu `CopyrightEvidenceV2`, `EvidenceV2CandidateSource`, `EvidenceV2Segment`, `EvidenceV2FramePair`, `WorkerStatusSnapshot` và `fetchLocalEvidenceV2()`. |

---

## 2. Đối Soát Chi Tiết Yêu Cầu WP5 (Mục A–E)

### A. Tổng quan (Overview)
- Hiển thị đầy đủ: Video đang kiểm duyệt (`videoId`, `assetVersion`), danh sách nguồn tương đồng (hỗ trợ đa nguồn), `algorithmVersion` (`vf-hybrid-local-v2.0-frozen-rc1`), `configHash` (`cfg:0f99939358`), `processingMode` (`V1_ONLY` / `V2_SHADOW` / `V2_ASSISTED_REVIEW`), `analysisStatus`, phương pháp phát hiện, mức tương đồng cao nhất và so sánh đồng thuận/bất đồng giữa V1 vs V2.
- Hiển thị rõ cảnh báo nghiệp vụ bắt buộc: điểm tương đồng kỹ thuật (`candidate_only`) **KHÔNG phải xác suất vi phạm bản quyền** và không tự động hạn chế công khai ngoài Exact SHA-256.

### B. So sánh Video Cạnh Nhau (Video Comparison)
- Hiển thị trực tiếp 2 trình phát `<video>` thực tế (trái: Video truy vấn; phải: Video nguồn tham chiếu).
- Hỗ trợ chuyển nguồn tham chiếu (`v2-source-tab-*`), chuyển đoạn tương đồng, nút **"Nhảy tới mốc đoạn"** (`v2-seek-both-btn`) đồng bộ `currentTime` ở cả hai video, nút **"Phát đồng bộ"** (`v2-sync-play-btn`) tự điều chỉnh `playbackRate` theo `playback_speed` và tự dừng ở cuối đoạn khớp, cùng thanh chọn các cặp khung hình bằng chứng (`Q:5.0s ↔ R:2.0s · 0.992`).

### C. Timeline Đối Chiếu Hai Trục (Dual Timeline)
- **Timeline tổng quan đa nguồn trên Video Truy vấn:** Tô màu riêng theo từng nguồn và chỉ tô đúng khoảng `[query_start, query_end]` tương ứng thời lượng thực tế — **tuyệt đối không tô kín toàn thanh** đối với đoạn chèn ngắn 2–10s.
- **Dual Track (Query Timeline & Reference Timeline):** Hiển thị tách biệt từng đoạn trên cả trục Query và trục Reference (hỗ trợ nhiều đoạn từ cùng một nguồn và nhiều nguồn trong cùng video), kèm thời lượng đoạn và số khung hình khớp (`matched_frames`).

### D. Quyền Sử Dụng & Quyết Định Kiểm Duyệt
- Giữ đầy đủ thông tin chủ sở hữu nguồn, trạng thái bảo vệ xác minh (`protected_sources`), quyền miễn trừ, lịch sử khiếu nại (`copyright_appeals`), `assetVersion`, và các nút nghiệp vụ hiện hành (`Duyệt & Công khai`, `Từ chối & Không công khai`, `Giữ chờ xem xét`, xử lý khiếu nại 3 tiêu chí).

### E. Xử Lý Đủ 9 Trạng Thái Giao Diện
1. **Loading:** Spinner + thông báo tải `copyright_evidence_v2`.
2. **No evidence:** Trạng thái xanh sạch (`0 ứng viên / 0 đoạn trùng cục bộ`).
3. **Legacy V1 result:** Banner giải thích kết quả V1 cũ (đã chụp thực tế tại [evidence_v2_inspector_legacy_v1_state.png](file:///d:/Vifarm_App/evidence_v2_inspector_legacy_v1_state.png)).
4. **V2 processing:** Banner tiến độ khi job đang `queued`/`processing`/`retrying`.
5. **Worker offline:** Badge cảnh báo `Worker offline / chưa có heartbeat` khi heartbeat quá `120s` hoặc Worker dừng.
6. **Video unavailable:** Fallback thông báo lỗi kèm liên kết mở URL nguồn thay vì khung đen vỡ (đã chụp thực tế tại [evidence_v2_inspector_unavailable_state.png](file:///d:/Vifarm_App/evidence_v2_inspector_unavailable_state.png)).
7. **Invalid timestamp:** Kiểm tra biên `0 <= start < end <= duration + 0.5s`, vô hiệu hóa nút seek và hiện cảnh báo nếu mốc thời gian lỗi.
8. **Multiple candidates:** Bộ tab đa nguồn + timeline tổng quan phân màu theo nguồn.
9. **Evidence stale:** Cảnh báo đỏ khi `evidence.assetVersion !== item.asset_version` (video đã được thay thế sau khi tạo evidence).

---

## 3. Bằng Chứng Kiểm Thử Thực Tế Trên Trình Duyệt (`T16`) & Ảnh Chụp Màn Hình

Kiểm chứng trực tiếp trên ứng dụng Admin Web đã build (`http://127.0.0.1:4173/?demo=1`) kết nối với dữ liệu MP4 thật qua Coordinator (`http://127.0.0.1:8010`, **0 dữ liệu mock**):
- **Ca Short Insert 5s (`v2_demo_short_insert_5s` ↔ nguồn nông nghiệp `152022632`, `Hangman'sDeath`):**
  - V1 báo `0` ứng viên; V2 phát hiện và định vị chính xác đoạn `[5.0s → 10.0s]` ↔ `[2.0s → 7.0s]` (`DINO-Local: 0.9880`, `speed 1.15x`, `5` khung hình, `24.2 ms`).
  - Sau khi bấm **"Nhảy tới mốc đoạn #1"**: Video truy vấn nhảy chính xác tới **`0:05 / 0:15`** và video nguồn nhảy chính xác tới **`0:02 / 0:19`** hiển thị cùng một cảnh tưới tiêu cánh đồng lúc hoàng hôn, hai thanh `QUERY TIMELINE` (`5.0–10.0s / 15.5s`) và `REFERENCE TIMELINE` (`2.0–7.0s / 20.0s`) định vị cục bộ rõ ràng.
  - **Ảnh chụp thực tế:** [evidence_v2_inspector_side_by_side.png](file:///d:/Vifarm_App/evidence_v2_inspector_side_by_side.png)
- **Ca Multi-Source (`v2_demo_multi_source_3`):**
  - V1 báo `0` ứng viên; V2 phát hiện **`2 nguồn (Đa nguồn)`** (`152022632` tại `[0.0s–4.0s]` & `168173267` tại `[4.0s–8.0s]`, `22.3 ms`); chuyển tab nguồn #2 và seek xác minh thanh phát nhảy chính xác tới **`0:04 / 0:12`**.
- **Ảnh chụp trạng thái fallback thực tế:**
  - Trạng thái Legacy V1 + Worker offline: [evidence_v2_inspector_legacy_v1_state.png](file:///d:/Vifarm_App/evidence_v2_inspector_legacy_v1_state.png)
  - Trạng thái Reference Video Unavailable fallback: [evidence_v2_inspector_unavailable_state.png](file:///d:/Vifarm_App/evidence_v2_inspector_unavailable_state.png)
