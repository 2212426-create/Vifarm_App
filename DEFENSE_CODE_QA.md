# 30 Câu Hỏi Phản Biện Bảo Vệ ViFarm (`DEFENSE_CODE_QA.md`)

> Bộ 30 câu hỏi phản biện sát với hệ thống ViFarm tại commit `24df311`, được viết theo **văn phong giải thích bằng lời** (hạn chế thuật ngữ code chi tiết trong câu trả lời) để sinh viên dễ học thuộc, trình bày trôi chảy và hạn chế bị hội đồng đào sâu vào từng dòng code. Cuối mỗi câu có dòng tham chiếu nhỏ để tự đối chiếu khi cần.

---

## Phần A: Upload Video & Tối Ưu Tải Lên (Câu 1–4)

### Câu 1: Vì sao app không nén video trên điện thoại trước khi upload để tiết kiệm băng thông?
- **Trả lời bằng lời:** Nếu nén hoặc mã hóa lại ngay trên điện thoại thì chuỗi dữ liệu gốc (byte) của video sẽ bị thay đổi, làm mất khả năng đối chiếu trùng khớp tuyệt đối bằng mã băm SHA-256 với kho video được bảo vệ. Ngoài ra, nén video trên điện thoại cấu hình thấp còn gây nóng máy và tốn pin. Vì vậy nhóm tắt tính năng nén phía client để giữ nguyên file gốc cho việc kiểm tra bản quyền, còn phần tối ưu dung lượng khi phát lại sẽ do Cloudinary xử lý tự động ở đầu ra.
- *(Đối chiếu: [app_constants.dart#L33-L36](file:///d:/Vifarm_App/apps/mobile-flutter/lib/core/constants/app_constants.dart#L33-L36))*

### Câu 2: Làm sao app upload video dung lượng lớn (tới 100 MB) mà không bị tràn RAM trên điện thoại?
- **Trả lời bằng lời:** Thay vì đọc toàn bộ tệp video vào bộ nhớ RAM rồi mới gửi đi, app mở luồng đọc dữ liệu theo từng mảnh nhỏ liên tiếp từ bộ nhớ máy đẩy thẳng lên máy chủ lưu trữ. Nhờ vậy bộ nhớ RAM luôn giữ ở mức thấp ổn định, đồng thời app vẫn đo được chính xác phần trăm dung lượng thực tế đã gửi đi để hiển thị thanh tiến trình cho người dùng.
- *(Đối chiếu: [upload_repository.dart#L11-L36](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/repositories/upload_repository.dart#L11-L36), [#L173-L181](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/repositories/upload_repository.dart#L173-L181))*

### Câu 3: Nếu người dùng bấm nút Đăng hai lần liên tiếp hoặc bị rớt mạng giữa chừng thì có bị tạo 2 video trùng nhau không?
- **Trả lời bằng lời:** Không. Hệ thống chặn theo ba lớp: thứ nhất là khóa nút gửi ngay khi đang có một phiên tải lên chạy; thứ hai là sinh một mã định danh video cố định cho phiên đó và lưu tạm trạng thái phục hồi trên máy để nếu người dùng bấm thử lại thì vẫn dùng lại đúng mã video cũ; thứ ba là yêu cầu phân tích gửi lên Firestore cũng dùng khóa cố định theo phiên bản nên nếu gửi trùng sẽ được bỏ qua an toàn.
- *(Đối chiếu: [upload_provider.dart#L483-L495](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/providers/upload_provider.dart#L483-L495), [#L538-L541](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/providers/upload_provider.dart#L538-L541), [firebase_copyright_service.dart#L140-L161](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/services/firebase_copyright_service.dart#L140-L161))*

### Câu 4: Tại sao ứng dụng chỉ cho phép tải lên từng video một thay vì tải nhiều video cùng lúc?
- **Trả lời bằng lời:** Việc tải lên video chiếm rất nhiều băng thông mạng. Nếu cho nhiều tác vụ tải lên chạy song song, đường truyền sẽ bị nghẽn và làm giật, đứng các video đang phát trên bảng tin của người dùng. Do đó hệ thống xếp hàng tuần tự để mỗi thời điểm chỉ có tối đa một luồng tải lên nặng hoạt động.
- *(Đối chiếu: [upload_repository.dart#L95-L118](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/repositories/upload_repository.dart#L95-L118))*

---

## Phần B: Phân Tích SHA-256, pHash, DINOv2 & Đối Chiếu (Câu 5–10)

### Câu 5: Tại sao hệ thống phải dùng tới 3 tầng (SHA-256, pHash, DINOv2) thay vì chỉ dùng 1 thuật toán?
- **Trả lời bằng lời:** Vì mỗi phương pháp có điểm mạnh và điểm yếu riêng, cần bổ trợ cho nhau. SHA-256 phát hiện trùng lặp từng byte chỉ trong vài mili-giây nhưng chỉ cần đổi nhẹ định dạng file là không khớp nữa. pHash xử lý tốt việc nén lại video, đổi độ phân giải hay lật ngang khung hình, nhưng dễ trượt khi bị cắt cúp mạnh hoặc đổi màu. Còn DINOv2 hiểu được ngữ nghĩa hình ảnh nên nhận diện tốt ngay cả khi video bị cắt cúp, chèn chữ hoặc thay đổi ánh sáng.
- *(Đối chiếu: [pipeline.py#L410-L470](file:///d:/Vifarm_App/services/video-fingerprint/pipeline.py#L410-L470))*

### Câu 6: Khi tính dấu vân tay pHash, vì sao lại bỏ qua thành phần đầu tiên của kết quả biến đổi DCT?
- **Trả lời bằng lời:** Thành phần đầu tiên đó chỉ phản ánh độ sáng trung bình của toàn bộ khung hình. Nếu giữ lại nó, chỉ cần người đăng chỉnh video sáng hơn hoặc tối hơn một chút là giá trị băm bị lệch. Bỏ thành phần độ sáng chung này đi và giữ 63 bit còn lại giúp pHash chỉ tập trung vào cấu trúc hình khối của cảnh quay.
- *(Đối chiếu: [pipeline.py#L217-L221](file:///d:/Vifarm_App/services/video-fingerprint/pipeline.py#L217-L221), [config.py#L23](file:///d:/Vifarm_App/services/video-fingerprint/config.py#L23))*

### Câu 7: Mô hình DINOv2 chạy có phụ thuộc Internet để tải trọng số về không, và làm sao đảm bảo không bị sai phiên bản?
- **Trả lời bằng lời:** Mô hình chạy hoàn toàn ngoại tuyến từ bộ nhớ cục bộ của máy chủ Worker, không tải lại từ Internet mỗi lần chạy. Trước khi nạp mô hình vào bộ nhớ, Worker luôn kiểm tra mã băm SHA-256 của tệp trọng số để đảm bảo khớp tuyệt đối với phiên bản đã khóa. Nếu tệp trọng số bị thiếu hoặc sai lệch, Worker sẽ dừng xử lý và báo lỗi an toàn thay vì chạy sai kết quả.
- *(Đối chiếu: [pipeline.py#L90-L139](file:///d:/Vifarm_App/services/video-fingerprint/pipeline.py#L90-L139))*

### Câu 8: Tại sao hệ thống chạy DINOv2 song song với pHash mà không dùng pHash lọc trước cho nhanh?
- **Trả lời bằng lời:** Nếu dùng pHash làm cổng lọc trước, những video bị cắt cúp nhiều hoặc chỉnh màu mạnh sẽ có điểm pHash thấp và bị loại ngay từ vòng ngoài, khiến DINOv2 không bao giờ có cơ hội kiểm tra. Vì vậy hệ thống cho cả ba nhánh chạy độc lập trên các nguồn tham chiếu rồi mới hợp nhất các ứng viên đạt ngưỡng ở bước cuối.
- *(Đối chiếu: [pipeline.py#L439-L447](file:///d:/Vifarm_App/services/video-fingerprint/pipeline.py#L439-L447))*

### Câu 9: Nếu người khác lấy video gốc rồi tua nhanh hoặc làm chậm lại thì hệ thống đối chiếu thế nào?
- **Trả lời bằng lời:** Khi căn chỉnh hai chuỗi khung hình theo thời gian, thuật toán không chỉ so sánh ở tốc độ bình thường mà thử qua 7 mức tốc độ khác nhau từ chậm một nửa cho tới nhanh gấp đôi. Đồng thời một cặp video chỉ được tính là khớp khi có tối thiểu 3 khung hình khớp nhau và đoạn khớp phải bao phủ từ 80% thời lượng video tải lên trở lên.
- *(Đối chiếu: [config.py#L40-L42](file:///d:/Vifarm_App/services/video-fingerprint/config.py#L40-L42), [pipeline.py#L355-L407](file:///d:/Vifarm_App/services/video-fingerprint/pipeline.py#L355-L407))*

### Câu 10: Hạn chế lớn nhất của thuật toán đối chiếu bản quyền hiện tại là gì?
- **Trả lời bằng lời:** Hệ thống hiện có ba hạn chế đã được ghi nhận rõ: thứ nhất là chưa phân tích dấu vân tay âm thanh mà chỉ kiểm tra hình ảnh và mã byte; thứ hai là do lấy mẫu 1 khung hình mỗi giây và yêu cầu độ phủ 80% nên các đoạn chèn rất ngắn (dưới 3 giây) vào một video nền dài có thể bị bỏ sót; thứ ba là các cảnh quay nông nghiệp khác nguồn nhưng bối cảnh giống nhau (ví dụ hai máy gặt) có thể vượt ngưỡng tương đồng của DINOv2, nên AI chỉ đóng vai trò cảnh báo để con người xem lại.
- *(Đối chiếu: [config.py#L45-L51](file:///d:/Vifarm_App/services/video-fingerprint/config.py#L45-L51))*

---

## Phần C: Auto Hold, Khiếu Nại & Thay Thế Video (Câu 11–16)

### Câu 11: Nếu DINOv2 chấm điểm tương đồng rất cao (ví dụ 95%), hệ thống có tự động khóa video không?
- **Trả lời bằng lời:** Tuyệt đối không. Hệ thống chỉ tự động tạm khóa hiển thị công khai khi video tải lên trùng khớp chính xác từng byte (SHA-256) với một nguồn đang được bảo vệ hợp lệ trên hệ thống. Mọi trường hợp chỉ khớp theo hình ảnh pHash hay DINOv2 đều chỉ gắn nhãn gợi ý để kiểm duyệt viên xem đối chiếu trực tiếp hai video rồi mới quyết định, tránh khóa nhầm video hợp lệ.
- *(Đối chiếu: [firebase_adapter.py#L101-L149](file:///d:/Vifarm_App/services/video-fingerprint/firebase_adapter.py#L101-L149))*

### Câu 12: Nếu chính tác giả gốc tự đăng lại video của mình (trùng SHA-256) thì có bị hệ thống tự động khóa không?
- **Trả lời bằng lời:** Mặc định là không. Khi kiểm tra điều kiện tạm khóa tự động, nếu người tải lên trùng với tác giả của nguồn được bảo vệ và nguồn đó không bật cờ chặn chủ sở hữu đăng lại, hệ thống sẽ bỏ qua bước tạm khóa tự động và đưa video vào hàng đợi kiểm duyệt bình thường.
- *(Đối chiếu: [firebase_adapter.py#L132-L139](file:///d:/Vifarm_App/services/video-fingerprint/firebase_adapter.py#L132-L139))*

### Câu 13: Nếu Worker đang phân tích dở phiên bản cũ mà người dùng vừa kịp thay thế video mới thì có bị ghi đè nhầm kết quả không?
- **Trả lời bằng lời:** Không. Mỗi video có một số thứ tự phiên bản tài sản. Khi người dùng thay video mới, số phiên bản tăng lên ngay lập tức trong một giao dịch nguyên tử. Lúc Worker cũ phân tích xong và quay lại ghi kết quả, hệ thống đối chiếu thấy số phiên bản không còn khớp với hiện tại nên tự hủy kết quả cũ, không cho phép ghi đè.
- *(Đối chiếu: [firebase_adapter.py#L1070-L1132](file:///d:/Vifarm_App/services/video-fingerprint/firebase_adapter.py#L1070-L1132))*

### Câu 14: Khi video bị tạm khóa bản quyền, người đăng có những lựa chọn nào để xử lý?
- **Trả lời bằng lời:** Trong màn hình chi tiết bản quyền, người đăng thấy rõ lý do và thời điểm bị tạm khóa, cùng hai lựa chọn: một là gửi đơn khiếu nại kèm lý do và bằng chứng quyền sử dụng (ghi chú hoặc đường dẫn tài liệu) để kiểm duyệt viên xem xét mở lại; hai là chọn một tệp video MP4 mới (tối đa 100 MB) để thay thế trực tiếp video bị khóa và cho hệ thống kiểm tra lại từ đầu.
- *(Đối chiếu: [video_copyright_detail_sheet.dart#L122-L277](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/layouts/video_copyright_detail_sheet.dart#L122-L277))*

### Câu 15: Khi người đăng thay thế bằng video mới, hệ thống xử lý chuyển đổi trạng thái như thế nào?
- **Trả lời bằng lời:** Sau khi tải tệp video mới lên, ứng dụng thực hiện một giao dịch nguyên tử trên Firestore để tăng số phiên bản video lên 1, cập nhật đường dẫn video mới, đưa trạng thái kiểm duyệt về lại chờ duyệt, ẩn khỏi công khai, xóa lý do khóa cũ, đồng thời tạo yêu cầu phân tích mới và ghi nhật ký thay thế.
- *(Đối chiếu: [firebase_copyright_service.dart#L360-L442](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/services/firebase_copyright_service.dart#L360-L442))*

### Câu 16: Khi Admin chấp nhận khiếu nại và mở lại video, làm sao để lần sau Worker không tự khóa lại video đó nữa?
- **Trả lời bằng lời:** Khi duyệt chấp nhận khiếu nại trên trang quản trị, kiểm duyệt viên phải xác nhận đầy đủ các tiêu chí kiểm tra và có thể bật tùy chọn cấp miễn trừ kèm ghi chú lý do. Khi đó mã băm SHA-256 của video được lưu vào danh sách miễn trừ, nên ở các lần kiểm tra sau Worker sẽ bỏ qua bước tạm khóa tự động cho video này.
- *(Đối chiếu: [firebaseModeration.ts#L893-L907](file:///d:/Vifarm_App/apps/admin-web/src/lib/firebaseModeration.ts#L893-L907), [firebase_adapter.py#L115-L118](file:///d:/Vifarm_App/services/video-fingerprint/firebase_adapter.py#L115-L118))*

---

## Phần D: Phân Quyền Firebase & Bảo Mật (Câu 17–21)

### Câu 17: Nếu một người dùng cố tình sửa dữ liệu tài khoản của mình thành quyền Admin thì hệ thống có chặn được không?
- **Trả lời bằng lời:** Chặn được hoàn toàn ở phía máy chủ Firebase. Quy tắc bảo mật Firestore quy định chủ tài khoản chỉ được phép sửa các thông tin hồ sơ cá nhân thông thường như tên hiển thị, ảnh đại diện hay số điện thoại. Chỉ có một tài khoản Admin khác (không phải chính mình) mới được phép thay đổi vai trò hoặc trạng thái khóa của người dùng.
- *(Đối chiếu: [firestore.rules#L38-L49](file:///d:/Vifarm_App/firebase/firestore.rules#L38-L49))*

### Câu 18: Nếu một nhân viên kiểm duyệt hoặc Admin bị khóa tài khoản, họ có còn thực hiện được thao tác duyệt video nữa không?
- **Trả lời bằng lời:** Không. Khi kiểm tra quyền nhân sự trên Firestore, hệ thống luôn kiểm tra đồng thời hai điều kiện: tài khoản đó phải có vai trò là Admin hoặc Moderator, VÀ trạng thái tài khoản không được nằm trong diện bị khóa. Ngay khi bị đánh dấu khóa, mọi quyền quản trị bị vô hiệu hóa tức thì.
- *(Đối chiếu: [firestore.rules#L13-L17](file:///d:/Vifarm_App/firebase/firestore.rules#L13-L17))*

### Câu 19: Làm sao ngăn người dùng khác xem trộm video đang chờ duyệt hoặc video đã bị khóa bản quyền?
- **Trả lời bằng lời:** Quy tắc đọc trên Firestore chỉ cho phép người ngoài xem dữ liệu của những video đã được duyệt và đang ở trạng thái công khai. Video chờ duyệt hoặc bị tạm khóa bản quyền thì chỉ duy nhất chính chủ sở hữu hoặc kiểm duyệt viên mới đọc được. Đồng thời khi video bị tạm khóa, Worker cũng xóa luôn bản tóm tắt của video đó khỏi các danh sách công khai.
- *(Đối chiếu: [firestore.rules#L99-L102](file:///d:/Vifarm_App/firebase/firestore.rules#L99-L102), [firebase_adapter.py#L1369-L1377](file:///d:/Vifarm_App/services/video-fingerprint/firebase_adapter.py#L1369-L1377))*

### Câu 20: Nhật ký kiểm duyệt bản quyền có thể bị người dùng hay nhân viên tự ý sửa hoặc xóa để xóa dấu vết không?
- **Trả lời bằng lời:** Không thể sửa hay xóa. Nhật ký kiểm duyệt được thiết kế bất biến ở tầng quy tắc Firebase: mọi thao tác cập nhật hoặc xóa đều bị cấm tuyệt đối. Người dùng thường chỉ được phép ghi bổ sung nhật ký đúng hai sự kiện hợp lệ của chính video mình là gửi khiếu nại hoặc thay thế video, còn lại do Worker và Admin ghi nhận.
- *(Đối chiếu: [firestore.rules#L509-L527](file:///d:/Vifarm_App/firebase/firestore.rules#L509-L527))*

### Câu 21: Firebase Storage phân tách quyền truy cập giữa video chờ duyệt và video công khai như thế nào?
- **Trả lời bằng lời:** Vùng lưu trữ video chờ duyệt được chia theo mã từng người dùng; chỉ chính chủ tài khoản đó mới được tải lên (giới hạn tối đa 100 MB và đúng định dạng video) hoặc đọc lại tệp của mình, còn máy chủ Worker đọc qua quyền quản trị riêng. Trong khi đó vùng video công khai cho phép mọi người xem nhưng cấm hoàn toàn client ghi trực tiếp vào.
- *(Đối chiếu: [storage.rules#L13-L26](file:///d:/Vifarm_App/firebase/storage.rules#L13-L26))*

---

## Phần E: Vận Hành Worker, Admin Web & Xử Lý Lỗi (Câu 22–26)

### Câu 22: Làm sao Python Worker biết được có video mới tải lên để lấy về phân tích mà không bị sót?
- **Trả lời bằng lời:** Worker chạy vòng lặp kiểm tra định kỳ trên Firestore. Trước khi nhận việc mới, nó rà soát lại các yêu cầu phân tích hoặc video đang chờ duyệt nhưng chưa có tác vụ xử lý để tạo bù nếu bị sót, sau đó lần lượt nhận các tác vụ đang chờ, tác vụ lỗi đã đến lượt thử lại, hoặc tác vụ đang chạy nhưng bị hết hạn giữ chỗ.
- *(Đối chiếu: [firebase_worker.py#L246-L250](file:///d:/Vifarm_App/services/video-fingerprint/firebase_worker.py#L246-L250), [firebase_adapter.py#L702-L765](file:///d:/Vifarm_App/services/video-fingerprint/firebase_adapter.py#L702-L765))*

### Câu 23: Nếu Worker bị tắt đột ngột giữa chừng khi đang xử lý một video thì video đó có bị treo mãi mãi không?
- **Trả lời bằng lời:** Không. Khi nhận xử lý một video, Worker chỉ được giữ quyền xử lý trong 120 giây và phải gửi tín hiệu gia hạn định kỳ mỗi 30 giây. Nếu Worker bị tắt đột ngột, tín hiệu gia hạn dừng lại; sau khi hết hạn 120 giây, một Worker khác sẽ tự động phát hiện hết hạn và nhận lại tác vụ đó để xử lý tiếp.
- *(Đối chiếu: [config.py#L61-L62](file:///d:/Vifarm_App/services/video-fingerprint/config.py#L61-L62), [firebase_worker.py#L96-L112](file:///d:/Vifarm_App/services/video-fingerprint/firebase_worker.py#L96-L112))*

### Câu 24: Trang quản trị Admin Web kiểm tra quyền như thế nào trước khi cho duyệt hoặc từ chối video?
- **Trả lời bằng lời:** Ở phía giao diện web, mọi thao tác duyệt, từ chối hay giải quyết khiếu nại đều kiểm tra phiên đăng nhập và bắt buộc vai trò phải là Admin hoặc Moderator trước khi gửi lệnh. Quan trọng hơn, ngay cả khi ai đó vượt qua giao diện web thì tầng quy tắc bảo mật của Firestore vẫn chặn lại từ máy chủ nếu không đúng quyền nhân sự.
- *(Đối chiếu: [firebaseModeration.ts#L23-L31](file:///d:/Vifarm_App/apps/admin-web/src/lib/firebaseModeration.ts#L23-L31))*

### Câu 25: Khi Admin bấm duyệt công khai một video, những dữ liệu nào được cập nhật đồng thời?
- **Trả lời bằng lời:** Trang quản trị thực hiện một lô ghi đồng bộ nhiều bảng cùng lúc để dữ liệu nhất quán: chuyển trạng thái video sang đã duyệt và công khai, gắn đường dẫn phát tối ưu và ảnh thu nhỏ, đồng thời đưa video vào bảng tóm tắt chung, danh sách video công khai của tác giả, kho bảo vệ bản quyền (nếu tác giả yêu cầu và được duyệt), và ghi nhật ký kiểm duyệt.
- *(Đối chiếu: [firebaseModeration.ts#L458-L500](file:///d:/Vifarm_App/apps/admin-web/src/lib/firebaseModeration.ts#L458-L500))*

### Câu 26: Nếu một video gốc đang được bảo vệ bản quyền bị tác giả xóa đi hoặc thay thế bằng video mới thì kho bảo vệ xử lý ra sao?
- **Trả lời bằng lời:** Trước mỗi lượt đối chiếu, Worker đều đồng bộ lại kho bảo vệ động với dữ liệu video thực tế trên Firestore. Nếu video gốc đã bị xóa, mục bảo vệ tương ứng tự động chuyển sang trạng thái đã thu hồi. Nếu phiên bản video gốc đã bị thay thế, mục bảo vệ chuyển sang trạng thái lỗi thời và bị loại khỏi bộ nhớ đệm cục bộ để không đối chiếu nhầm bằng dấu vân tay cũ.
- *(Đối chiếu: [firebase_adapter.py#L343-L371](file:///d:/Vifarm_App/services/video-fingerprint/firebase_adapter.py#L343-L371))*

---

## Phần F: Tối Ưu Phát Video & Kiểm Chứng Thực Tế (Câu 27–30)

### Câu 27: Ứng dụng kiểm soát bộ nhớ và âm thanh thế nào khi người dùng vuốt nhanh qua nhiều video liên tục?
- **Trả lời bằng lời:** Ứng dụng sử dụng một bể quản lý trình phát video giới hạn cứng tối đa 4 trình phát hoạt động cùng lúc (giữ 1 video ngay trước đó, video hiện tại và tải trước tối đa 2 video kế tiếp). Khi người dùng vuốt sang trang mới, các trình phát nằm ngoài vùng giữ bị giải phóng ngay; những tác vụ tải trước của trang cũ nếu hoàn thành muộn cũng tự hủy để không rò rỉ bộ nhớ, và hệ thống luôn ép chỉ có đúng 1 video đang xem được phát tiếng.
- *(Đối chiếu: [video_feed_constants.dart#L7](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_feed/constants/video_feed_constants.dart#L7), [video_controller_pool.dart#L549-L576](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_feed/services/video_controller_pool.dart#L549-L576))*

### Câu 28: Nếu đường dẫn video tối ưu từ Cloudinary bị lỗi không phát được thì màn hình có bị đen vĩnh viễn không?
- **Trả lời bằng lời:** Không. Trong lúc khởi tạo trình phát, nếu đường dẫn đã tối ưu gặp lỗi, hệ thống sẽ tự động hủy trình phát lỗi đó và thử lại một lần nữa bằng đường dẫn video gốc ban đầu. Nhờ vậy video vẫn phát được bình thường mà người dùng không bị kẹt ở màn hình đen.
- *(Đối chiếu: [video_controller_pool.dart#L602-L618](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_feed/services/video_controller_pool.dart#L602-L618))*

### Câu 29: Vì sao trước khi sửa ở commit gần nhất, bảng tin video lại bị tải lại từ đầu sau khi vuốt khoảng 9 video?
- **Trả lời bằng lời:** Do một provider quản lý bộ nhớ đệm thông tin video trước đó đã đăng ký lắng nghe nhầm sự thay đổi trạng thái của bể trình phát video. Vì bể trình phát phát thông báo mỗi khi đổi trang hoặc tải xong video, việc lắng nghe nhầm này kéo theo cả danh sách bảng tin bị khởi tạo lại từ đầu. Khi sửa sang chỉ đọc tham chiếu một lần thay vì lắng nghe liên tục, lỗi tải lại bảng tin đã được khắc phục triệt để.
- *(Đối chiếu: [video_provider.dart#L78-L85](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_feed/providers/video_provider.dart#L78-L85))*

### Câu 30: Khi hội đồng hỏi về các con số kiểm thử như giảm 82.6% dung lượng hay vượt qua 10/10 kịch bản thực tế, nên trả lời thế nào cho trung thực?
- **Trả lời bằng lời:** Cần phân biệt rõ hai phần: các cơ chế kỹ thuật (như giới hạn 4 trình phát, chuyển mã H.264 720p trên Cloudinary, điều kiện tạm khóa SHA-256 hay quy tắc bảo mật Firebase) đều đang nằm trực tiếp trong mã nguồn hiện tại ở commit `24df311`. Còn các số liệu đo đạc hiệu năng trên giả lập LDPlayer và kết quả chạy bộ kiểm thử tự động (45/45 quy tắc bảo mật, 114 bài test Flutter đạt, 10/10 kịch bản E2E đạt) là kết quả đã được chạy và ghi nhận trong báo cáo hoàn thành trước đó của dự án.
- *(Đối chiếu: [VF_AI_006_R5_REPORT.md](file:///d:/Vifarm_App/VF_AI_006_R5_REPORT.md))*
