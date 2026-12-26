# VF-DEFENSE-001 — 30 câu hỏi phản biện và đáp án

Nguồn: D:/Vifarm_App, commit `24df31145915f47045561b0c44c0980c41aeb9fb`, đối chiếu 07/12/2026. Đáp án do AI biên soạn từ code, không phải lời xác nhận tác giả. Trọng tâm: app/bản quyền/tối ưu video; RecSys do nhóm khác xây dựng và tích hợp.

Cách luyện: trả lời miệng 30–60 giây trước khi xem đáp án, mở nguồn chỉ đúng nhánh, rồi nêu một giới hạn. Không cần học thuộc tên biến nếu chưa hiểu vai trò. Câu 1–2 là phạm vi/bằng chứng; 3–28 là phần chính; 29–30 chỉ hiểu tích hợp.

## Câu 01. Em chịu trách nhiệm phần nào?

**Đáp án gợi ý:** Theo xác nhận của em: một phần app, tập trung bản quyền và tối ưu video. RecSys do nhóm khác xây dựng và tích hợp. Tài liệu phân tích không chứng minh em trực tiếp viết mọi dòng; khi nói về phần mình viết cần nêu commit hoặc nhiệm vụ thực tế.

**Mở để chứng minh:** [Phạm vi và kiểm kê](D:/Vifarm_App/docs/defense/DEFENSE_CODE_GUIDE.md).

## Câu 02. Phiên bản nào đang được báo cáo, có đúng là bản production không?

**Đáp án gợi ý:** Nguồn chọn là D:/Vifarm_App tại 24df31145915f47045561b0c44c0980c41aeb9fb, nhánh feat/copyright-firebase-integration. Trước soạn, tracked files không có diff; sáu tệp untracked tách riêng. Chưa kiểm phiên bản production nên chỉ khẳng định bản mã nguồn này.

**Mở để chứng minh:** [Phạm vi và kiểm kê](D:/Vifarm_App/docs/defense/DEFENSE_CODE_GUIDE.md).

## Câu 03. Upload đạt 100% có nghĩa được xuất bản chưa?

**Đáp án gợi ý:** Chưa. Tải tệp xong còn ghi metadata/request, phân tích và duyệt. Payload khởi tạo pending_review, queued, isPublic=false. Timeout đợi phân tích vẫn queued, không tự approved.

**Mở để chứng minh:** [apps/mobile-flutter/lib/features/video_upload/services/firebase_copyright_service.dart:124](D:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/services/firebase_copyright_service.dart:124).

## Câu 04. Vì sao dùng request ID theo video và version?

**Đáp án gợi ý:** ID xác định giúp retry cùng phiên bản trỏ cùng request. Nó không làm Cloudinary upload và hai lần ghi Firestore nguyên tử. Worker reconcile hỗ trợ phục hồi job thiếu; chưa được gọi toàn luồng exactly-once.

**Mở để chứng minh:** [apps/mobile-flutter/lib/features/video_upload/services/firebase_copyright_service.dart:138](D:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/services/firebase_copyright_service.dart:138).

## Câu 05. Nếu upload tệp thành công nhưng request bị permission-denied?

**Đáp án gợi ý:** Hiện catch bỏ qua permission-denied và already-exists. Vì vậy hàm có thể trả queued dù chưa xác nhận request ghi thành công. Worker có đường reconcile; cần giám sát job thiếu và không nói request luôn bền vững chỉ từ giá trị trả về.

**Mở để chứng minh:** [apps/mobile-flutter/lib/features/video_upload/services/firebase_copyright_service.dart:157](D:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/services/firebase_copyright_service.dart:157).

## Câu 06. Tối ưu upload giảm RAM bằng cách nào, progress có hoàn toàn chính xác không?

**Đáp án gợi ý:** Repository dùng đường multipart stream và slot giới hạn upload đồng thời. Nhánh service Cloudinary suy byte từ fraction; Storage ở đây chỉ callback sau hoàn tất. Do đó nên nói tiến độ gửi/tải, không khẳng định mỗi byte tệp đã được server lưu bền vững.

**Mở để chứng minh:** [apps/mobile-flutter/lib/features/video_upload/repositories/upload_repository.dart:104](D:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/repositories/upload_repository.dart:104).

## Câu 07. SHA-256 khác pHash ở đâu?

**Đáp án gợi ý:** sha256_file đọc toàn bộ byte theo khối 1 MiB và tạo digest. pHash lấy ảnh xám, resize, DCT và so với trung vị. SHA phát hiện giống byte; pHash tìm cấu trúc hình gần giống. Re-encode có thể đổi SHA nhưng pHash vẫn gần.

**Mở để chứng minh:** [services/video-fingerprint/pipeline.py:59](D:/Vifarm_App/services/video-fingerprint/pipeline.py:59).

## Câu 08. Vì sao pHash ở đây là 63 bit chứ không phải 64?

**Đáp án gợi ý:** 8×8 có 64 hệ số, code reshape rồi bỏ DC đầu còn 63. packbits lưu đủ 8 byte với một bit padding; không tính padding là một đặc trưng độc lập. Không lấy thuật toán worker legacy để giải thích pipeline hiện hành.

**Mở để chứng minh:** [services/video-fingerprint/pipeline.py:217](D:/Vifarm_App/services/video-fingerprint/pipeline.py:217).

## Câu 09. DINOv2 làm gì và có do em huấn luyện không?

**Đáp án gợi ý:** DINOv2 ViT-S/14 trích embedding 384 chiều mỗi frame. Code load trọng số có sẵn ở local, kiểm SHA trọng số, eval CPU. Không có cơ sở nói em tự huấn luyện DINOv2; phần tích hợp sử dụng mô hình pretrained.

**Mở để chứng minh:** [services/video-fingerprint/pipeline.py:120](D:/Vifarm_App/services/video-fingerprint/pipeline.py:120).

## Câu 10. Vì sao normalize embedding trước khi nhân ma trận?

**Đáp án gợi ý:** Chuẩn hóa L2 làm vector có độ dài đơn vị; q_emb @ r_emb.T khi đó cho cosine giữa frame query và nguồn. Score là độ tương đồng đặc trưng, không phải phần trăm xác suất vi phạm.

**Mở để chứng minh:** [services/video-fingerprint/pipeline.py:276](D:/Vifarm_App/services/video-fingerprint/pipeline.py:276).

## Câu 11. DINOv2 có chỉ chạy sau khi pHash vượt ngưỡng không?

**Đáp án gợi ý:** Không. match_pair có nhánh DINOv2 độc lập, không có pHash hard gate. Sau đó mỗi nhánh lọc ngưỡng/top-K rồi hợp. Cách này tránh loại mất match DINOv2 chỉ vì pHash yếu.

**Mở để chứng minh:** [services/video-fingerprint/pipeline.py:439](D:/Vifarm_App/services/video-fingerprint/pipeline.py:439).

## Câu 12. Canh thời gian hỗ trợ video đổi tốc độ ra sao?

**Đáp án gợi ý:** align_temporal thử tập tốc độ khóa và offset theo t_source=offset+speed*t_query. Cần ít nhất ba frame, phủ ít nhất 80% query; điểm chia tổng số frame query. Không hỗ trợ đầy đủ biến tốc phi tuyến hoặc đoạn chèn rất ngắn.

**Mở để chứng minh:** [services/video-fingerprint/pipeline.py:355](D:/Vifarm_App/services/video-fingerprint/pipeline.py:355).

## Câu 13. Kho tham chiếu chỉ gồm video được bảo vệ của người dùng?

**Đáp án gợi ý:** Không. get_all_reference_items ghép frozen gallery với dynamic protected sources. Nguồn động kiểm active, video approved, không isPublic=false, assetVersion khớp. Auto Hold chỉ xét sourceKind dynamic_protected, không coi frozen gallery là quyền sở hữu.

**Mở để chứng minh:** [services/video-fingerprint/firebase_adapter.py:514](D:/Vifarm_App/services/video-fingerprint/firebase_adapter.py:514).

## Câu 14. Tại sao kết quả có tối đa 15 ứng viên?

**Đáp án gợi ý:** Mỗi exact/DINOv2/pHash lấy tối đa năm nguồn vượt ngưỡng, sau đó union theo ID/version. Trùng giữa các nhánh làm tổng nhỏ hơn 15. Top-K là giới hạn hiển thị sau quét, không có nghĩa chỉ đọc 15 nguồn.

**Mở để chứng minh:** [services/video-fingerprint/pipeline.py:504](D:/Vifarm_App/services/video-fingerprint/pipeline.py:504).

## Câu 15. Không có ứng viên có thể tự công nhận video gốc không?

**Đáp án gợi ý:** Không. Chỉ không có nguồn vượt ngưỡng trong kho/snapshot đã quét và theo phạm vi thuật toán. Kho thiếu, video ngắn, biến đổi mạnh hoặc audio chưa xử lý đều ảnh hưởng. commit_success không tự approved chỉ vì không match.

**Mở để chứng minh:** [services/video-fingerprint/firebase_adapter.py:1315](D:/Vifarm_App/services/video-fingerprint/firebase_adapter.py:1315).

## Câu 16. Điều kiện nào thật sự kích hoạt Auto Hold?

**Đáp án gợi ý:** Exact byte match, nguồn dynamic protected đủ điều kiện, cho phép auto hold, không thuộc miễn trừ. Cùng tác giả thường bỏ qua trừ khi blockSameOwnerReupload. Kết quả là copyright_restricted/private, không xóa tệp hay khóa tài khoản.

**Mở để chứng minh:** [services/video-fingerprint/firebase_adapter.py:101](D:/Vifarm_App/services/video-fingerprint/firebase_adapter.py:101).

## Câu 17. Thiếu rightsVerified thì hệ thống có chặn Auto Hold không?

**Đáp án gợi ý:** Hiện không. Adapter chuyển rightsVerified is not False thành boolean; evaluate_auto_hold cũng default True khi thiếu rights_verified. Đây là mặc định cho phép cần giải thích trung thực, không gọi là bắt buộc xác minh True tường minh.

**Mở để chứng minh:** [services/video-fingerprint/firebase_adapter.py:373](D:/Vifarm_App/services/video-fingerprint/firebase_adapter.py:373).

## Câu 18. SHA giống hệt có chứng minh người đăng vi phạm quyền không?

**Đáp án gợi ý:** Không. Một người có thể được cấp quyền dùng đúng tệp. Code có miễn trừ theo người/video/SHA và đường khiếu nại. Auto Hold là hạn chế tạm thời theo chính sách kỹ thuật, không phải kết luận pháp lý.

**Mở để chứng minh:** [services/video-fingerprint/firebase_adapter.py:115](D:/Vifarm_App/services/video-fingerprint/firebase_adapter.py:115).

## Câu 19. Worker xử lý xong bản cũ sau khi người dùng thay video thì sao?

**Đáp án gợi ý:** commit_success đọc lại video trong transaction, so assetVersion; lệch trả ASSET_VERSION_STALE và đánh dấu job superseded. Nó cũng kiểm analysisGeneration, token và epoch để ngăn một lượt không còn quyền ghi.

**Mở để chứng minh:** [services/video-fingerprint/firebase_adapter.py:1077](D:/Vifarm_App/services/video-fingerprint/firebase_adapter.py:1077).

## Câu 20. Heartbeat khác kiểm token lúc commit như thế nào?

**Đáp án gợi ý:** Heartbeat duy trì lease trong lúc chạy và báo mất quyền cho worker. Kiểm token/epoch trong transaction mới là hàng rào lúc ghi. Chỉ heartbeat hoặc chỉ kiểm một lần lúc bắt đầu chưa đủ chống kết quả tới muộn.

**Mở để chứng minh:** [services/video-fingerprint/firebase_worker.py:96](D:/Vifarm_App/services/video-fingerprint/firebase_worker.py:96).

## Câu 21. Gửi khiếu nại có mở khóa video ngay không?

**Đáp án gợi ý:** Không. submitCopyrightAppeal ghi appeal pending, activeAppealId và audit bằng batch. Không đổi moderationStatus thành approved. Admin phải xét bằng chứng, xác nhận tiêu chí và ghi quyết định.

**Mở để chứng minh:** [apps/mobile-flutter/lib/features/video_upload/services/firebase_copyright_service.dart:263](D:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/services/firebase_copyright_service.dart:263).

## Câu 22. Bằng chứng khiếu nại được kiểm ở những lớp nào?

**Đáp án gợi ý:** Service yêu cầu reason không rỗng và ít nhất note hoặc URL. Rules kiểm owner/status, chiều dài và trường reviewer; Rules hiện chưa bắt note hoặc URL phải không rỗng. Vì vậy UI validation chưa bằng enforcement server đầy đủ.

**Mở để chứng minh:** [apps/mobile-flutter/lib/features/video_upload/services/firebase_copyright_service.dart:233](D:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/services/firebase_copyright_service.dart:233).

## Câu 23. Batch duyệt khiếu nại có chống duyệt nhầm version mới không?

**Đáp án gợi ý:** Batch đảm bảo phần ghi nguyên tử, nhưng hàm đọc video ngoài transaction rồi mới batch. Chưa thấy so appeal.assetVersion với version hiện tại. Đây là khoảng trống stale approval, cần gia cố trước khi tuyên bố xử lý cạnh tranh đầy đủ.

**Mở để chứng minh:** [apps/admin-web/src/lib/firebaseModeration.ts:867](D:/Vifarm_App/apps/admin-web/src/lib/firebaseModeration.ts:867).

## Câu 24. Tại sao thay tệp phải transaction và tăng assetVersion?

**Đáp án gợi ý:** Version lấy từ bản đọc transaction rồi +1, đồng thời ghi request và audit. Retry transaction xử lý cạnh tranh trên tài liệu đọc. Nó ngăn dùng kết quả phân tích của tệp cũ; vẫn có media upload trước transaction nên không nguyên tử với CDN.

**Mở để chứng minh:** [apps/mobile-flutter/lib/features/video_upload/services/firebase_copyright_service.dart:360](D:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/services/firebase_copyright_service.dart:360).

## Câu 25. Ẩn nút admin có đủ phân quyền không? Worker bị Rules cấm ghi à?

**Đáp án gợi ý:** Không đủ. Rules kiểm Auth, role ở users, owner và trường được đổi. analysis_jobs/results cấm client ghi; worker Admin SDK dùng quyền server/IAM khác đường client. Phải bảo vệ quyền server, không coi allow write:false là chặn mọi writer.

**Mở để chứng minh:** [firebase/firestore.rules:13](D:/Vifarm_App/firebase/firestore.rules:13).

## Câu 26. Rules và ẩn video đã bảo mật hoàn toàn chưa?

**Đáp án gợi ý:** Không kết luận như vậy: users read cho user đăng nhập; campaign_analytics read/write true; số đếm chưa kiểm phép tăng; CDN URL đã biết không tự thu hồi khi isPublic=false. Tài liệu chỉ đối chiếu Rules local, không kiểm Rules production.

**Mở để chứng minh:** [firebase/firestore.rules:356](D:/Vifarm_App/firebase/firestore.rules:356).

## Câu 27. Pool giảm độ trễ và RAM như thế nào, con số bốn có tuyệt đối không?

**Đáp án gợi ý:** Giữ cửa sổ controller quanh trang active, preload tuần tự, dispose ngoài cửa sổ; cấu hình cap=4. Có ngoại lệ khi mọi entry còn lại pinned/active và dispose là async. Vì vậy cần đo decoder/RAM thực, không suy từ map length.

**Mở để chứng minh:** [apps/mobile-flutter/lib/features/video_feed/services/video_controller_pool.dart:712](D:/Vifarm_App/apps/mobile-flutter/lib/features/video_feed/services/video_controller_pool.dart:712).

## Câu 28. Vuốt nhanh hoặc app background tránh phát nhầm bằng cách nào?

**Đáp án gợi ý:** Generation kiểm sau initialize để bỏ kết quả lỗi thời. Điều kiện phát cần active/visible/resumed, không paused/ad. Controller khác mute/pause. Play/pause async và quảng cáo có đường riêng nên vẫn cần kiểm chồng âm trên thiết bị.

**Mở để chứng minh:** [apps/mobile-flutter/lib/features/video_feed/services/video_controller_pool.dart:549](D:/Vifarm_App/apps/mobile-flutter/lib/features/video_feed/services/video_controller_pool.dart:549).

## Câu 29. Điểm tích hợp RecSys em cần hiểu là gì?

**Đáp án gợi ý:** Nhóm khác xây dựng/tích hợp. App gửi token, k, model và exclude IDs; đọc recommendations, lọc public. Khi timeout/offline/rỗng trả null để fallback Firestore. Engine trả model_used/fallback_reason, do đó không mặc định gọi mọi kết quả là MF/iDCF.

**Mở để chứng minh:** [apps/mobile-flutter/lib/features/video_feed/services/recsys_service.dart:275](D:/Vifarm_App/apps/mobile-flutter/lib/features/video_feed/services/recsys_service.dart:275).

## Câu 30. MF và iDCF khác nhau, feed hiện có dùng iDCF không?

**Đáp án gợi ý:** MF chấm dot-product user/item cộng bias. iDCF offline thêm item×latent user học từ exposure/proxy bằng iVAE, train lấy mẫu và inference dùng mean. TRAINABLE_MODELS hiện conalign/mf/cdr, không có iDCF. Đây là hiểu biết tích hợp, không phải nhận phần nghiên cứu nhóm khác làm.

**Mở để chứng minh:** [services/recsys/src/models/idcf/idcf_model.py:33](D:/Vifarm_App/services/recsys/src/models/idcf/idcf_model.py:33).
