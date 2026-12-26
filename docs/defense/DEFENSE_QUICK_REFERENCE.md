# VF-DEFENSE-001 — Tra cứu nhanh trước buổi bảo vệ

**Nguồn:** `D:/Vifarm_App` — `24df31145915f47045561b0c44c0980c41aeb9fb` (07/12/2026 đối chiếu). Đây là source local, chưa đối chiếu deployment. **Phạm vi người dùng xác nhận:** một phần app, trọng tâm bản quyền và tối ưu video; **RecSys do nhóm khác xây dựng và tích hợp**. Không tự nhận viết toàn bộ các hàm dưới đây.

## 10 đoạn code học trước, theo thứ tự

| Ưu tiên | Đoạn thực tế | Điều phải giải thích | Tự hỏi |
|---|---|---|---|

| 1 | **Upload và trạng thái chờ** — [apps/mobile-flutter/lib/features/video_upload/services/firebase_copyright_service.dart:124–158](D:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/services/firebase_copyright_service.dart:124) | Tải xong vẫn pending_review/private; ghi request tách khỏi video. | Vì sao queued chưa chứng minh đã có job? |
| 2 | **SHA toàn tệp** — [services/video-fingerprint/pipeline.py:59–64](D:/Vifarm_App/services/video-fingerprint/pipeline.py:59) | Đọc theo khối, hash byte gốc; không hash URL hoặc kích thước. | Re-encode giống hình có SHA giống không? |
| 3 | **pHash và embedding** — [services/video-fingerprint/pipeline.py:217–221](D:/Vifarm_App/services/video-fingerprint/pipeline.py:217) | 63 hệ số AC; xem tiếp 276–283 để giải thích DINOv2 batch/L2. | Bit padding có phải thông tin ảnh không? |
| 4 | **Alignment và union** — [services/video-fingerprint/pipeline.py:380–388](D:/Vifarm_App/services/video-fingerprint/pipeline.py:380) | Coverage 80%, >=3 frame; xem union 517–520. | Vì sao điểm chia toàn query, không chỉ phần trong miền? |
| 5 | **Auto Hold** — [services/video-fingerprint/firebase_adapter.py:101–149](D:/Vifarm_App/services/video-fingerprint/firebase_adapter.py:101) | Exact nguồn động, kiểm miễn trừ, không dùng pHash/DINOv2 đơn lẻ. | Thiếu rights_verified đang được coi thế nào? |
| 6 | **Chặn worker cũ** — [services/video-fingerprint/firebase_adapter.py:1077–1118](D:/Vifarm_App/services/video-fingerprint/firebase_adapter.py:1077) | Token/epoch + assetVersion + generation, không chỉ heartbeat. | Worker A hoàn tất sau khi bản v2 xuất hiện thì sao? |
| 7 | **Khiếu nại và thay thế** — [apps/mobile-flutter/lib/features/video_upload/services/firebase_copyright_service.dart:360–399](D:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/services/firebase_copyright_service.dart:360) | Transaction version+1; đọc appeal 233–302; admin xét quyền. | Batch admin khác transaction thay thế thế nào? |
| 8 | **Rules video** — [firebase/firestore.rules:104–123](D:/Vifarm_App/firebase/firestore.rules:104) | Owner tạo pending/private, cấm tự gán trường kết quả. | Ẩn nút có ngăn client tự gửi approved không? |
| 9 | **Controller pool** — [apps/mobile-flutter/lib/features/video_feed/services/video_controller_pool.dart:549–571](D:/Vifarm_App/apps/mobile-flutter/lib/features/video_feed/services/video_controller_pool.dart:549) | Sau await phải kiểm generation; đọc thêm 746–786 về mute/pause/dispose. | Vì sao map cap=4 chưa chứng minh 4 decoder mọi lúc? |
| 10 | **Cache và tránh rebuild feed** — [apps/mobile-flutter/lib/features/video_feed/providers/video_provider.dart:78–85](D:/Vifarm_App/apps/mobile-flutter/lib/features/video_feed/providers/video_provider.dart:78) | read pool để cache không rebuild theo notify; callback evict khi revoke. | Nếu đổi read thành watch có thể reset state nào? |

## Mạch trình bày 90 giây (gợi ý do AI biên soạn)

“Em phụ trách một phần ứng dụng, tập trung bản quyền và tối ưu video. Trong bản mã đang báo cáo, app tải tệp gốc và tạo yêu cầu phân tích, chưa cho công khai. Worker tính SHA-256 để tìm bản giống byte, pHash và DINOv2 để tìm hình ảnh tương đồng, rồi canh theo thời gian và hợp ứng viên. Chỉ exact match với nguồn bảo vệ động đủ điều kiện và không miễn trừ mới được Auto Hold; tương đồng hình ảnh không tự kết luận quyền sở hữu. Người đăng có thể gửi bằng chứng khiếu nại hoặc thay tệp. Khi thay, assetVersion tăng; worker cũ không được ghi vào bản mới. Rules kiểm quyền phía dữ liệu. Phần phát video dùng URL nhẹ hơn, pool có giới hạn và preload, bỏ init lỗi thời khi vuốt nhanh. RecSys do nhóm khác xây dựng và tích hợp; app có đường fallback khi API không khả dụng.”

## Những con số được phép nhớ theo config

- SHA exact: 1; pHash: khoảng 0.682540; DINOv2: khoảng 0.746290.
- 1 FPS, tối thiểu 3 mẫu, coverage 80%; top 5 mỗi nhánh, union tối đa 15 trước trùng.
- DINOv2 ViT-S/14: 384 chiều; pHash: 63 bit có nghĩa.
- Upload mặc định 60 giây/100 MiB; không nhầm với gallery max duration 90 giây.
- Pool cấu hình 4, preload 2/1/0; page đầu 12, tiếp 10; TTL metadata 5 phút.

Nguồn: [config.py](D:/Vifarm_App/services/video-fingerprint/config.py:19), [video_feed_constants.dart](D:/Vifarm_App/apps/mobile-flutter/lib/features/video_feed/constants/video_feed_constants.dart:1). Đây là cấu hình, không phải kết quả đo hiệu năng hay độ chính xác mới.

## Chỉ cần hiểu RecSys ở mức tích hợp

App → recommend API → model thực sự sẵn có → danh sách video → lọc public; lỗi/timeout → Firestore. MF = tích vô hướng + bias; iDCF = MF + latent học từ exposure/proxy, hiện ở đường offline. Không gọi feed là iDCF: [TRAINABLE_MODELS](D:/Vifarm_App/services/recsys/src/api/service.py:34), [getRecommendations](D:/Vifarm_App/apps/mobile-flutter/lib/features/video_feed/services/recsys_service.dart:275).

## Bốn điểm phải chủ động nói thật

1. Thiếu rightsVerified hiện mặc định cho phép; không phải cờ True bắt buộc.
2. Admin duyệt appeal bằng đọc rồi batch, chưa có guard stale version tương đương worker.
3. Rules local và bộ lọc app không chứng minh mọi dữ liệu/URL production riêng tư.
4. Test và số đo R5 là lịch sử; VF-DEFENSE-001 chỉ kiểm code/tài liệu, không kiểm live.

## Lịch tự học gợi ý

45 phút: upload → features → match. 45 phút: Auto Hold → appeal → version → Rules. 30 phút: pool/URL/cache. 15 phút: điểm nối RecSys và phạm vi đóng góp. Sau đó luyện [30 câu](D:/Vifarm_App/docs/defense/DEFENSE_CODE_QA.md) và [5 bài tập](D:/Vifarm_App/docs/defense/DEFENSE_PRACTICE.md). Xem [hướng dẫn đầy đủ](D:/Vifarm_App/docs/defense/DEFENSE_CODE_GUIDE.md) khi cần giải thích từng dòng.
