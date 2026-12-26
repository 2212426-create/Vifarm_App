# Bảng Tra Cứu Nhanh Khi Bảo Vệ (`DEFENSE_QUICK_REFERENCE.md`)

> Tài liệu cầm tay dùng trực tiếp trong phòng bảo vệ. Mọi thông số dưới đây đã đối chiếu từ mã nguồn tại commit `24df311`.

---

## 1. Thông Tin Git & Dự Án
- **Nhánh:** `feat/copyright-firebase-integration`
- **Commit báo cáo:** `24df31145915f47045561b0c44c0980c41aeb9fb` (`24df311`, 2026-12-05)
- **Firebase Project:** `mytiktokclone-f9789` (Spark plan) | **Cloudinary:** `dbxinpidm` (preset `toptopclone`)

---

## 2. Các Con Số & Ngưỡng Khóa (Phải Nhớ Khi Hội Đồng Hỏi)

| Thông số | Giá trị thực tế trong code | File nguồn |
|---|---|---|
| Pipeline version | `vf-hybrid-union-1fps-v1` (`1.0 FPS`) | [config.py#L18-L19](file:///d:/Vifarm_App/services/video-fingerprint/config.py#L18-L19) |
| Ngưỡng SHA-256 (`exact`) | `1.0` | [config.py#L34](file:///d:/Vifarm_App/services/video-fingerprint/config.py#L34) |
| Ngưỡng pHash (`phash-dct63-v2`) | `0.6825396825396827` (63 bit AC, bỏ DC) | [config.py#L22-L35](file:///d:/Vifarm_App/services/video-fingerprint/config.py#L22-L35) |
| Ngưỡng DINOv2 (`vit-s/14`, 384d) | `0.7462902665138245` | [config.py#L30-L36](file:///d:/Vifarm_App/services/video-fingerprint/config.py#L30-L36) |
| Căn chỉnh thời gian | 7 tốc độ `(0.5..2.0)`, `>= 3` frame, `>= 80%` phủ | [config.py#L40-L42](file:///d:/Vifarm_App/services/video-fingerprint/config.py#L40-L42) |
| Top-K ứng viên | Top `5` mỗi nhánh -> tối đa `15` ứng viên | [config.py#L43](file:///d:/Vifarm_App/services/video-fingerprint/config.py#L43) |
| Giới hạn upload/probe | `<= 60s`, `<= 100 MiB`, `<= 1920x1920` | [config.py#L54-L58](file:///d:/Vifarm_App/services/video-fingerprint/config.py#L54-L58) |
| Worker Lease / Retry | Lease `120s`, heartbeat `30s`, max `3` lần (`5s, 20s, 60s`) | [config.py#L61-L64](file:///d:/Vifarm_App/services/video-fingerprint/config.py#L61-L64) |
| Video Controller Pool | Tối đa `4` controller, preload `+2` (tốt) / `+1` (chậm) / `0` (Data Saver) | [video_feed_constants.dart#L7-L16](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_feed/constants/video_feed_constants.dart#L7-L16) |
| Cloudinary Delivery | `f_mp4,vc_h264,q_auto:good,br_1500k,h_720,c_limit` | [video_feed_constants.dart#L26-L27](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_feed/constants/video_feed_constants.dart#L26-L27) |

---

## 3. Tóm Tắt 7 Luồng Trong 1 Câu / Luồng

1. **Upload video:** `UploadNotifier` stream từng chunk qua `file.openRead()` (`concurrency = 1`, tắt nén client để giữ nguyên SHA-256), ghi `videos/{id}` ở trạng thái `pending_review` (`isPublic: false`) + tạo `analysis_requests/{id}_v1`.
2. **Phân tích 3 tầng:** Worker claim job có lease `120s`, kiểm tra SHA-256 weights DINOv2 offline, trích xuất `SHA-256` + `pHash 63-bit` (kèm lật ngang) + `DINOv2 384d` ở `1 FPS` (batch 16).
3. **Đối chiếu kho bảo vệ:** Hợp nhất kho tĩnh (`frozen`) + kho động (`protected_sources` active), chạy `match_pair()` độc lập 3 nhánh (không dùng pHash chặn DINOv2) + `align_temporal()` 7 tốc độ.
4. **Auto Hold:** `evaluate_auto_hold()` **chỉ** khóa (`copyright_restricted`, `isPublic: false`) khi trùng `SHA-256` tuyệt đối với `dynamic_protected` hợp lệ, khác tác giả, không miễn trừ; pHash/DINOv2 chỉ gắn `candidate_only`.
5. **Khiếu nại & Thay thế:** Creator gửi `copyright_appeals` (kèm bằng chứng) để Admin duyệt/miễn trừ, HOẶC thay video mới qua `runTransaction` tăng `assetVersion + 1` và vô hiệu job cũ (`ASSET_VERSION_STALE`).
6. **Phân quyền Firebase:** `firestore.rules` chặn user tự nâng `role`, chặn staff `banned`, cô lập video chưa duyệt, khóa cứng `analysis_jobs`/`results`/`fingerprints`, và giữ `moderation_audit_logs` bất biến.
7. **Tối ưu phát video:** `VideoControllerPool` giới hạn 4 controller, hủy init lỗi thời (`_generation`), tự hạ preload khi chậm (`> 2000ms`), dùng URL Cloudinary H.264 720p (fallback URL gốc nếu lỗi), và `ref.read` tránh reset Feed.

---

## 4. Điểm Trung Thực Bắt Buộc Ghi Nhớ
- **Phân định phạm vi:** Module gợi ý video (`services/recsys/`) do nhóm khác tích hợp nên không thuộc phạm vi bảo vệ của bộ tài liệu này.
- **Giới hạn pipeline bản quyền:** Không xử lý âm thanh (`no_audio`), bỏ sót đoạn chèn ngắn `<= 3s` (`short_insert_not_supported`), có thể dương tính giả DINOv2 trên cảnh nông nghiệp giống nhau (nên chỉ để `candidate_only`).
- **Phân biệt bằng chứng:** Các số liệu đo LDPlayer (`-82.6%` dung lượng 17 video, `10/10` WP10 E2E, `45/45` security rules, `114 passed / 6 skipped` Flutter test) là **kết quả ghi nhận trong báo cáo cũ [VF_AI_006_R5_REPORT.md](file:///d:/Vifarm_App/VF_AI_006_R5_REPORT.md)**, không phải kết quả vừa chạy lại trong phiên chuẩn bị tài liệu này.
