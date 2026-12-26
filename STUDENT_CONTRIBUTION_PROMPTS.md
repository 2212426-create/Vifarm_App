# TỔNG HỢP CÁC PROMPT THỂ HIỆN ĐÓNG GÓP CHỦ ĐỘNG CỦA SINH VIÊN — DỰ ÁN VIFARM APP

> **Nguồn dẫn chứng:** Trích xuất nguyên văn từ lịch sử hội thoại thực tế (`transcript.jsonl`) của **5 phiên làm việc thuộc dự án ViFarm App** trong giai đoạn `21/10/2026 – 18/12/2026` (đã loại bỏ hoàn toàn các phiên thuộc dự án khác).  
> **Nguyên tắc minh bạch:** Không tạo sinh hoặc sửa nội dung câu lệnh gốc; phân định rõ giữa **nhóm prompt phản biện/kiểm thử/chỉ đạo trực tiếp** của sinh viên và **nhóm prompt đặc tả điều phối đa giai đoạn (Task Orchestration)**, kèm đầy đủ mã phiên (`conversationId`), thời gian (`UTC`) và số thứ tự bước (`step`).

---

## 1. Danh mục 5 phiên làm việc ViFarm được trích xuất

| STT | Mã phiên (`conversationId`) | Giai đoạn | Chủ đề trọng tâm |
|---:|---|---|---|
| 1 | `e87c9e81-5bc5-4f9f-be7a-b27e21fbf62c` | `2026-10-21` – `2026-10-29` | Khởi phát bài toán Bản quyền Video, phản biện tính khả thi & chính sách, định vị tên thương hiệu |
| 2 | `93299d59-ee07-4595-ae49-569149d5967a` | `2026-11-07` – `2026-12-04` | Kiểm thử thiết bị thật, phân tích APK TikTok không đoán mò, ban hành `AGENTS.md`, kiểm định QA độc lập, điều phối `VF-DATA-006` → `VF-AI-005` |
| 3 | `86b0c961-b5c0-40bb-b946-e71cd7bf4b41` | `2026-12-05` | Tự cấu hình Google Cloud CLI / Firebase CLI / ADC, đưa Copyright AI lên Firebase production (`VF-AI-006-R1/R2/R5`), quản trị bàn giao & slide |
| 4 | `9c73126d-21d3-4257-b29c-931def2f258e` | `2026-12-07` – `2026-12-08` | Chuẩn bị bảo vệ mã nguồn (`VF-DEFENSE-001`), tách bạch phạm vi không nhận công phần RecSys của nhóm khác |
| 5 | `44a58ef7-a698-4476-befb-9c97f5fb7037` | `2026-12-08` – `2026-12-18` | Kiểm thử bản Release trên điện thoại thật `V2352A` (bắt lỗi Firestore production), khởi tạo Final Sprint `VF-V2-001` & tách bài tập lập trình cá nhân WP5 |

---

## 2. Nhóm 1 — Phản biện kiến trúc, tính khả thi & chính sách Bản quyền Video

**Phiên:** `e87c9e81-5bc5-4f9f-be7a-b27e21fbf62c` (`2026-10-21`)

### 2.1. Xác định đúng bài toán kỹ thuật cốt lõi (thay thế mock hash bằng backend thật)
- **Thời gian / Step:** `2026-10-21T07:35Z` (`step 142`)
- **Prompt nguyên văn:**
  > *"Kiểm tra Bản quyền Video Tự động ở Backend (Automated Copyright Pipeline) — Hiện trạng: Phía Flutter (upload_provider.dart#L97) hiện đang tạo mock hash từ fileSize.hashCode. Dịch vụ Python video_fingerprint_worker.py đã viết xong thuật toán pHash nhưng chưa được dựng thành API/Worker để tự động chạy khi video tải lên Cloudinary. Cần bổ sung: Dựng Webhook Cloudinary → Worker trích xuất 5 keyframe → So khớp khoảng cách Hamming với kho video_fingerprints trên Firestore và tự động gắn cờ duyệt nếu độ tương đồng ≥ 70%. phần này cần bổ sung gì"*
- **Giá trị đóng góp:** Chỉ đích danh vị trí mã nguồn (`upload_provider.dart#L97`) đang dùng hash giả lập từ kích thước tệp, khởi phát toàn bộ hướng xây dựng hệ thống nhận diện bản quyền thực thụ.

### 2.2. Đặt câu hỏi về khả năng mở rộng, luồng trải nghiệm người dùng & tải duyệt thủ công
- **Thời gian / Steps:** `2026-10-21T08:27Z – 08:42Z` (`step 155`, `step 157`, `step 159`)
- **Prompts nguyên văn:**
  > - *"nếu có quá nhiều video thì sao, quá trình query sẽ gây chậm, lag khi tìm video gốc không"* (`step 155`)
  > - *"vậy thì phải tối ưu luồng upload bằng cách cho upload, admin check - cho lên xu hướng hoặc bị đánh bản quyền, trong suốt quá trính duyệt video vẫn được hiện đã đăng hoặc follower vẫn xem được chứu"* (`step 157`)
  > - *"vậy thì công việc admin cũng còn quá nhiều duyệt thủ công"* (`step 159`)
- **Giá trị đóng góp:** Định hình bài toán cân bằng giữa độ trễ tìm kiếm (scalability), trải nghiệm upload và khối lượng công việc của Moderator — dẫn tới thiết kế hàng đợi kiểm duyệt kết hợp xếp hạng ứng viên AI (`candidate_only` + `human-in-the-loop`).

### 2.3. Phản biện sắc bén tính khả thi, rủi ro hàng giả & kịch bản tấn công thực tế
- **Thời gian / Steps:** `2026-10-21T08:53Z – 09:13Z` (`step 161`, `step 163`, `step 165`, `step 167`, `step 169`)
- **Prompts nguyên văn:**
  > - *"về tự động kinh tế, nếu làm vậy gặp trường hợp bán hàng giả, hàng kém chất lượng sẽ ảnh hưởng đến tác giả video, KHÔNG ĐƯỢC"* (`step 161`)
  > - *"nhưng nếu video ViFarm bị người khác lấy, cắt ghép, xóa watermark rồi đăng nền tảng khác thì làm sao để nền tảng khác nhận biết và đánh dấu video đó là vi phạm, hoặc chủ video đăng lên nền tảng khác làm sao để không bị đánh bản quyền chính mình"* (`step 163`)
  > - *"không khả thi: Kết nối API bản quyền với Meta Rights Manager & YouTube Content ID / Bằng chứng mốc thời gian bất biến (Cryptographic Timestamp / DMCA Tool)"* (`step 165`)
  > - *"cũng chưa khả thi, không phải ai cũng thích việc đăng video phải nói theo khuôn mẫu, phải quay video có logo; lỡ kẻ gian cắt xén giọng nói hoặc Gen A.I giọng nói thì sao; cho water mark nhảy cũng không đảm bảo chúng không bị xóa bởi A,I hoặc công cụ chỉnh sửa chuyên nghiệp"* (`step 167`)
  > - *"vậy nếu là video hướng dẫn, xây dựng thương hiệu thì sao, không thể đưa mọi trường hợp về dạng thương mại, quan trọng là hình ảnh, danh tiếng của chính chủ video bị cắt ghép đăng nền tảng khác sẽ bị ảnh hưởng"* (`step 169`)
- **Giá trị đóng góp:** Chủ động bác bỏ các phương án AI đề xuất nhưng xa rời thực tế triển khai sinh viên (API Meta/YouTube, watermark dễ bị AI xóa, ép người dùng nói theo khuôn mẫu), xác lập đúng biên giới phạm vi nghiên cứu và bảo vệ danh tiếng nhà sáng tạo nông nghiệp.

---

## 3. Nhóm 2 — Thiết lập Kỷ luật Kỹ thuật, Chống AI Ảo giác & QA Độc lập

**Phiên:** `93299d59-ee07-4595-ae49-569149d5967a` (`2026-11-07 – 2026-11-11`)

### 3.1. Ban hành Bộ Quy tắc Làm việc toàn dự án ([AGENTS.md](file:///d:/Vifarm_App/AGENTS.md))
- **Thời gian / Step:** `2026-11-11T04:40Z` (`step 4559`)
- **Prompt nguyên văn:**
  > *"Thiết lập 1 rule cho làm việc*
  > *1. Thông tin phải có dẫn chứng, yêu cầu trích dẫn rõ ràng, nếu thông tin chưa có hoặc tự tạo phải ghi rõ làm do A.I gen hoặc chưa kiểm chứng*
  > *2. Không tự ý chỉnh sửa những gì ngoài yêu cầu, nếu có ảnh hưởng hoặc liên quan hãy hỏi trước khi chỉnh sửa*
  > *3. Tất cả các chỉnh sửa liên quan đều phải qua test case có kịch bản kiểm thử, đảm bảo ứng dụng không bị fail/failue*
  > *4. Các dữ liệu nạp vào phải là dữ liệu thực, không tự giả lập dữ liệu, nếu cần giả lập để test hãy báo trước*
  > *5. Làm xong phi viết báo cáo cho việc đã làm*
  > *6. Luật sẽ được bổ sung thêm trong quá trình làm việc*
  > *Hãy lưu file này lại làm 1 luật"*
- **Giá trị đóng góp:** Tự thiết lập quy chế kỹ thuật ràng buộc chặt mọi phiên làm việc với AI (trích dẫn bằng chứng, kiểm soát phạm vi, cấm mock dữ liệu lén lút, bắt buộc chạy test và lập báo cáo nghiệm thu).

### 3.2. Áp đặt quy trình Staging (Local QA → Production) & Kiểm thử Hồi quy
- **Thời gian / Steps:** `2026-11-07T15:53Z` (`step 2018`), `2026-11-10T02:02Z – 02:30Z` (`step 2828`, `step 2840`, `step 3115`)
- **Prompts nguyên văn:**
  > - *"tập trung sửa ViFarm Local trước, sau khi Local oki mới push qua ViFarm"* (`step 2018`)
  > - *"có vấn đề gì cần khắc phục khi chuyển từ local test sang bản chính"* (`step 2828`)
  > - *"chuyển qua bản chính, các chức năng đảm bảo không xảy ra lỗi ở localtest, phải lập test case và chạy qua hết testcase"* (`step 2840`)
  > - *"đã test firebase chưa, upload, download, comment, lưu, tim...."* (`step 3115`)
- **Giá trị đóng góp:** Yêu cầu kiểm tra rủi ro chuyển môi trường và xác minh thực tế mọi luồng chức năng trước khi gộp vào ứng dụng chính.

### 3.3. Từ chối nghiệm thu & kiểm định chéo mã nguồn (phát hiện dữ liệu tọa độ giả lập)
- **Thời gian / Steps:** `2026-11-11T06:06Z` (`step 5446`) & `2026-11-11T06:28Z` (`step 5559`)
- **Prompt nguyên văn (trích đoạn):**
  > *"Báo cáo này chưa đủ điều kiện nghiệm thu. Mình đối chiếu với mã nguồn trong vifarm-current và thấy các điểm sau: 1. [P1] Khoảng cách 'thực tế' đang dùng tọa độ giả lập. `near_me_screen.dart` (line 185) tính khoảng cách đến `11.75 + index * 0.02`, `108.38 + index * 0.02`, không lấy tọa độ nhà vườn/sản phẩm..."*
- **Giá trị đóng góp:** Thiết lập cơ chế kiểm tra chéo độc lập (Antigravity triển khai — Codex kiểm định — sinh viên quyết định nghiệm thu), chặn triệt để báo cáo đạt chuẩn giả trên dữ liệu hardcode.

---

## 4. Nhóm 3 — Kiểm thử Thực tế trên Thiết bị Thật & Tối ưu Hiệu năng Thực chứng

**Phiên:** `93299d59-ee07-4595-ae49-569149d5967a` (`2026-11-07 – 2026-11-10`) và `44a58ef7-a698-4476-befb-9c97f5fb7037` (`2026-12-08`)

### 4.1. Đề xuất phân tích thực chứng APK thật thay vì suy đoán lý thuyết
- **Thời gian / Steps:** `2026-11-07T16:52Z – 16:59Z` (`step 2681`, `step 2689`, `step 2698`, `step 2713`), `2026-11-10T06:48Z` (`step 3776`)
- **Prompts nguyên văn:**
  > - *"lấy apk từ điện thoại được không, phân tích vì sao tisktok có thể vừa vào app là chạy video tốc độ lướt và tối ưu tốt là làm nhưu thế nào, kết quả thật không đoán mò, không tạo sinh"* (`step 2681`)
  > - *"xem lại các tiktok xử lý video từ màn hình ngang và màn hình dọc (rea) sau đó tối ưu lại load video, không cắt bìa ra để load gây khó chịu khi xem"* (`step 3776`)
- **Giá trị đóng góp:** Yêu cầu bằng chứng kỹ thuật từ phân tích thực tế (reverse engineering cơ chế preload/pool/rendering) để xử lý tận gốc lỗi giật lag và cắt khung hình video trên Flutter.

### 4.2. Kiểm thử trực tiếp trên điện thoại thật & phát hiện lỗi Production
- **Thời gian / Steps:** `2026-11-07T13:12Z` (`step 308`), `2026-11-07T15:37Z` (`step 1873`), `2026-11-10T03:03Z – 08:08Z` (`step 3475`, `step 3619`, `step 3683`, `step 4340`), và `2026-12-08` (`conv 44a58ef7`)
- **Prompts nguyên văn:**
  > - *"test gps bằng cách tạo một cửa hàng trên thiết bị và kiểm tra khoảng cách bằng cách lấy gps từ điện thoại, giảm tối đa sai số hiện đúng tên địa chỉ"* (`step 308`)
  > - *"trên đt video bị load chậm, không load trước (lazy load), bị chuyển sang màn hình trắng không rõ lý do"* (`step 1873`)
  > - *"tốc độ upload có thể nhanh hơn không? cải thiện trên cơ sở nào"* (`step 3619`)
  > - *"tốc độ load video chưa mượt còn phải load trong môi trường wifi, phát video mang theo nút pause (lỗi ui)"* (`step 3683`)
  > - Ngày `2026-12-08` trên máy thật `V2352A` (`conv 44a58ef7`): trực tiếp cài bản Release, phát hiện 2 lỗi `PERMISSION_DENIED` trên Cloud Firestore production (query feed `videos` và tạo hồ sơ `profiles/{uid}` khi Sign Up) và chất vấn *"có ảnh hưởng gì không?"* trước khi cho phép sửa mã nguồn & deploy rules.
- **Giá trị đóng góp:** Phát hiện các lỗi thực tế trên thiết bị vật lý và môi trường Firestore production mà bộ kiểm thử emulator không phát hiện được; kiểm soát rủi ro tác động dây chuyền trước mỗi lần chỉnh sửa.

---

## 5. Nhóm 4 — Tự Cấu hình Hạ tầng Cloud, Điều phối Chuỗi Nghiên cứu & Trung thực Học thuật

**Phiên:** `93299d59-ee07-4595-ae49-569149d5967a` (`2026-12-04`), `86b0c961-b5c0-40bb-b946-e71cd7bf4b41` (`2026-12-05`), `9c73126d-21d3-4257-b29c-931def2f258e` (`2026-12-07 – 2026-12-08`), `44a58ef7-a698-4476-befb-9c97f5fb7037` (`2026-12-18`)

### 5.1. Tự triển khai xác thực hạ tầng Google Cloud / Firebase & giữ ràng buộc 0 chi phí
- **Thời gian / Step:** `2026-12-05T02:24Z` (`conv 86b0c961`, `step 123`)
- **Prompt nguyên văn:**
  > *"Đã cài Google Cloud CLI, đăng nhập Firebase CLI và Google Cloud bằng cùng tài khoản. Project mặc định là `mytiktokclone-f9789`. Đã thực hiện `gcloud auth application-default login`. Tiếp tục VF-AI-006-R2, sử dụng ADC để kiểm tra kết nối Firestore và quyền IAM thực tế. Không cần Compute Engine API, không nâng cấp Blaze, không tạo VPS. Nếu kết nối thành công, tiếp tục tích hợp Copyright Worker vào ứng dụng ViFarm chính thức. Không dừng ở Local Demo."*
- **Giá trị đóng góp:** Tự hoàn thiện khâu hạ tầng xác thực (`gcloud` + Firebase CLI + ADC), kiên quyết giữ chi phí bằng `0` (Spark plan, không VPS) và đưa hệ thống từ bản mô phỏng cục bộ lên ứng dụng Firebase chính thức.

### 5.2. Điều phối toàn bộ chuỗi đặc tả nghiên cứu — triển khai — kiểm định (`VF-DATA-006` → `VF-V2-001`)
- **Các mốc điều phối có cấu trúc (Task Orchestration):**
  1. `VF-DATA-006` & `VF-DATA-006-R1` (`2026-12-04`, `conv 93299d59` `step 6490`, `6831`): Mở rộng kho `100` nguồn Gallery + `20` Open-Set + `83` Stress Test, kiểm soát rò rỉ tác giả và kiểm định benchmark độc lập.
  2. `VF-AI-003-R1`, `VF-AI-004`, `VF-AI-005` (`2026-12-04`, `conv 93299d59` `step 6900`, `7109`, `7752`): Nghiệm thu Worker Copyright, tích hợp Flutter & Admin Web, QA và đóng gói Demo Candidate v1.0.
  3. `VF-AI-006-R1` & `/swarm VF-AI-006-R5` (`2026-12-05`, `conv 86b0c961` `step 0`, `849`): Tích hợp Firebase production, Auto-Hold có kiểm soát, luồng khiếu nại/thay thế video và tối ưu hiệu năng video feed.
  4. Quản trị tính liên tục phiên làm việc (`2026-12-05`, `conv 86b0c961` `step 967`): *"trước khi cạn quotar hãy viết 1 flie bàn giao công việc nhé"*.
  5. `VF-V2-001` (`2026-12-18`, `conv 44a58ef7` `step 271`): Khôi phục & khóa Baseline V1 không ghi đè, phân tích sai số 8 nhóm, chuẩn bị kiến trúc V2 (Temporal Localization) và **chủ động tách riêng bài tập WP5 yêu cầu AI không viết sẵn lời giải để sinh viên tự lập trình**.
- **Giá trị đóng góp:** Thể hiện năng lực quản trị kỹ thuật theo Work Packages, kỷ luật khoa học (khóa ngưỡng trên validation, không tune trên tập test, báo cáo trung thực phần thiếu) và tách bạch rõ phần đóng góp tự lập trình của sinh viên.

### 5.3. Trung thực học thuật & Chuẩn bị bảo vệ mã nguồn trước hội đồng
- **Thời gian / Steps:** `2026-12-07T16:44Z` (`step 0`) & `2026-12-08T07:39Z – 08:12Z` (`conv 9c73126d`, `step 116`, `step 163`, `step 174`)
- **Prompts nguyên văn:**
  > - *"bỏ cái gợi ý nhé, vì đó là thuật toán của một nhóm khác tích hợp"* (`step 116`)
  > - *"à để cả đường dẫn file code vào nhé, số dòng cho dễ mở"* (`step 163`)
  > - *"file qa NÊN giải thích bằng lời tránh code nhiều sẽ dễ bị đào sâu gây khó cho việc trả lời"* (`step 174`)
- **Giá trị đóng góp:** Giữ vững tính trung thực học thuật (tự loại bỏ module RecSys của nhóm khác khỏi tài liệu bảo vệ cá nhân) và chủ động tổ chức tài liệu đối chiếu trực tiếp mã nguồn theo file + số dòng để làm chủ hệ thống khi vấn đáp.

---

## 6. Nhóm 5 — Định hướng Sản phẩm, Đặt tên Thương hiệu & Nhận diện Ứng dụng

**Phiên:** `e87c9e81-5bc5-4f9f-be7a-b27e21fbf62c` (`2026-10-29`) và `93299d59-ee07-4595-ae49-569149d5967a` (`2026-11-10`)

- **Định vị tên thương hiệu (`conv e87c9e81`, `step 212–235`):**
  > - *"với một dự án video ngắn về nông nghiệp hãy nghĩ ra một tên cho App, không ghép Anh - Việt, thuần Việt hoặc thuần Anh, không bị trùng, giống tên thương hiệu khác, mang được chất nông nghiệp và video ngắn"* (`step 212`)
  > - *"phân tích cách đặt tên của tiktok, douyin, và các nền tảng khác"* (`step 222`)
  > - *"nó không có liên quan đến video, công nghệ"* (`step 235`)
- **Thiết kế biểu tượng nhận diện (`conv 93299d59`, `step 4019`):**
  > *"tôi muốn logo là hình bông lúa màu sau chồi lên và vươn sang một bên sao đó trĩu xuống như logo làm vài mẫu để tôi chốt"*
- **Giá trị đóng góp:** Chủ động kiểm soát tiêu chí nhận diện sản phẩm, đối chiếu mô hình đặt tên nền tảng lớn và trực tiếp ra đề bài thiết kế biểu tượng thương hiệu.

---

## 7. Gợi ý cách trình bày đóng góp cá nhân trước hội đồng

Để hồ sơ đóng góp thuyết phục tối đa, sinh viên nên trình bày theo **3 trụ cột có bằng chứng kiểm chứng được**:
1. **Chủ nhiệm kỹ thuật & Phản biện bài toán (Product & Architecture Ownership):** Dẫn Nhóm 1 (`conv e87c9e81`) và Nhóm 4 (`gcloud`/ADC, giữ 0 chi phí, tách bạch không nhận phần RecSys).
2. **Quản trị chất lượng & Kiểm thử thực địa (QA Lead & Empirical Verification):** Dẫn Nhóm 2 ([AGENTS.md](file:///d:/Vifarm_App/AGENTS.md), từ chối báo cáo mock tọa độ `near_me_screen.dart`) và Nhóm 3 (kéo APK TikTok thực tế, test trực tiếp trên máy `V2352A` phát hiện lỗi Firestore production).
3. **Đóng góp thuật toán & Lập trình trực tiếp (Hands-on Engineering):** Kết hợp điều phối chuỗi benchmark tái lập `VF-DATA-006` → `VF-V2-001` cùng **mã nguồn do chính sinh viên tự cài đặt và vượt qua unit test** trong [research/vf_v2_practice/student_tasks.py](file:///d:/Vifarm_App/research/vf_v2_practice/student_tasks.py) (`compute_temporal_iou` & `sliding_window_best_match`).
