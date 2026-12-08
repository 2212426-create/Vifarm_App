# Định hướng hoàn thiện báo cáo ViFarm theo mẫu hiện có

Mẫu đối chiếu: `32_AppNongNghiep.docx`, SHA-256 `b615d8fed6960b9d9420eb5e44b0a16de3032eea966d5ef8ff8f248478e0de04`. Đã đọc cấu trúc tài liệu Word qua XML; không ghi lại hoặc sửa Word. Đây là bản chuẩn bị biên tập, chưa phải báo cáo hoàn chỉnh.

## Phạm vi đã chốt

Giai đoạn thu thập tài nguyên tạm kết thúc. Người dùng chấp nhận bàn giao `VIFARM_COPYRIGHT_RESEARCH_ASSETS.zip`. Việc chấp nhận gói tài liệu không thay thế nghiệm thu chức năng ứng dụng.

Giữ nguyên các mục NOT FOUND trong gói đã bàn giao. Người dùng xác nhận `SLIDE_SUMMARY_2_SLIDES.md` từng được tải trực tiếp lên ChatGPT và đã được thêm vào folder; chưa có căn cứ gắn file với repository hoặc commit. Không tiếp tục tìm file trong giai đoạn này. Khi có sử dụng sau này, file chỉ được xem là tài liệu tổng hợp do người dùng cung cấp; không dùng thay nguồn thuật toán hoặc artifact thực nghiệm.

Không sửa ứng dụng, Word, Rules hoặc cấu hình Firebase; không chạy benchmark, thu thập lại ảnh, tạo số liệu hoặc thay đổi dữ liệu production.

## Bố cục đối chiếu

| Phần của mẫu | Nội dung cần hoàn thiện | Nguồn chính | Điều kiện biên tập |
|---|---|---|---|
| Tóm tắt đề tài | Bài toán, hệ thống, phương pháp và kết quả trong phạm vi kiểm chứng | Baseline, feature inventory, evidence register | Tách ứng dụng hiện tại và nhánh nghiên cứu bản quyền |
| Chương I — Tổng quan | Bối cảnh, nghiên cứu liên quan, mục tiêu, phạm vi và phương pháp | Nội dung mẫu và references của bộ tài nguyên | Không tạo dữ liệu khảo sát hoặc tiến độ lịch sử không có nguồn |
| Chương II — Cơ sở lý thuyết và công nghệ sử dụng | Flutter/Dart, Riverpod, GoRouter, Firebase, Cloudinary; SHA-256, pHash, DINOv2 và Hybrid Union | Dependency/source mapping; algorithm_and_evaluation.md | Không trộn prototype 5 keyframe với pipeline 1 FPS; không suy đoán cách chọn threshold |
| Chương III — Phân tích và thiết kế hệ thống | Tác nhân, yêu cầu, use case, trạng thái, sequence/class, Firestore, giao diện và điều hướng | 29 đặc tả, 45 sơ đồ tổng thể và 3 sơ đồ nghiên cứu bổ sung | Chú thích riêng thiết kế đã triển khai, nghiên cứu ở nhánh khác và nghiệp vụ chưa nghiệm thu |
| Chương IV — Xây dựng hệ thống | Kiến trúc, hiện thực Mobile/Admin/Worker, ảnh giao diện và đánh giá | Source mapping, screenshot manifest, artifact CSV/JSON, báo cáo QA | Từng hình/bảng có phiên bản và môi trường; trạng thái lỗi/empty/form chưa lưu không minh chứng giao dịch thành công |
| Chương V — Kết luận và hướng phát triển | Kết quả đạt được, hạn chế và hướng nghiên cứu/phát triển | Feature inventory, limitations, availability register | Giữ OOM, indexes thiếu, nghiệp vụ chưa nghiệm thu và giới hạn nghiên cứu |
| Tài liệu tham khảo | Nguồn công nghệ và nghiên cứu; commit/artifact cho số liệu nội bộ | references.csv, source_manifest.csv | Chưa tự áp đặt chuẩn trích dẫn của trường nếu chưa được cung cấp |
| Phụ lục A–E | Cài đặt, ánh xạ source, bằng chứng kiểm thử, kịch bản nghiệp vụ và đặc tả | Hai bộ tài nguyên đã bàn giao | Không đưa secrets, UID thật, dataset/video/weights hoặc APK vào báo cáo |

Giữ cách tổ chức các mục chính của mẫu: 3.3 đặc tả, 3.4 luồng xử lý, 3.5 lớp và tương tác, 3.6 dữ liệu, 3.7 giao diện; 4.1 kiến trúc, 4.2 xây dựng ứng dụng, 4.3 đánh giá. Chỉ bổ sung tiểu mục bản quyền và nghiên cứu ở vị trí phù hợp, tránh tạo một báo cáo thứ hai lặp nội dung.

## Hai baseline phải tách biệt

1. **Ứng dụng hiện tại:** master tại `1b6c583efc876bca4da4321e6089a10ff900ff4c` cùng working tree có thay đổi. Hash nguồn trong gói tốt nghiệp xác định snapshot cụ thể. Flutter 263 PASS/6 SKIP, Analyze 0 error/0 warning/119 info và 135 kiểm tra Rules là các kết quả đã lưu ở những môi trường tương ứng, không phải chứng nhận an toàn toàn production.
2. **Nghiên cứu bản quyền:** nhánh `feat/copyright-firebase-integration`, commit `24df31145915f47045561b0c44c0980c41aeb9fb`. Có source và artifact thuật toán/tích hợp; chưa chứng minh đã merge vào working tree hoặc APK hiện tại. Kết quả thử nghiệm được trích từ artifact, không chạy lại trong giai đoạn tài liệu.

## Quy tắc sử dụng kết quả nghiên cứu

- Hybrid Union: TP=74, FP=9, FN=25, TN=8192 trên 8.300 cặp stress; Precision≈89,16%, Recall≈74,75%, F1≈81,32%. Gallery có 100 video, stress có 83 truy vấn; không viết thành “81,32% trên 100 video kiểm thử độc lập”.
- Threshold được khóa trong source; phương pháp calibration/chọn ngưỡng ban đầu vẫn NOT FOUND. Không gọi kết quả là kiểm định độc lập trên held-out test nếu thiếu căn cứ về cách chia dữ liệu.
- Open-Set, Hard-Negative và Recall@K có mẫu số và mục đích khác; không gộp chúng với confusion matrix stress.
- Bảng hiệu năng profile ghi 30 thao tác vuốt nhưng chỉ 8 lần ready và có ranh giới quảng cáo. Không viết thành 30 video chuyển thành công hoặc bằng chứng không có memory leak.
- Không dùng kết quả ở LDPlayer/nhánh nghiên cứu để phủ nhận OOM ExoPlayer trên baseline điện thoại/master hiện tại.
- Kết quả WP1–WP10 là báo cáo/CSV lịch sử có nguồn; không đổi thành nghiệm thu production mới do người biên tập trực tiếp thực hiện.

## Thứ tự biên tập

1. Chốt định dạng đầu ra của giai đoạn viết: bản thảo nội dung riêng hoặc một file Word mới từ mẫu. Hai Word gốc giữ nguyên.
2. Viết lại nội dung kết luận và bảng trạng thái theo bằng chứng trước, để xác định phạm vi trung thực cho toàn báo cáo.
3. Hoàn thiện Chương III–IV bằng ánh xạ đặc tả, sơ đồ và ảnh có manifest; bổ sung phần nghiên cứu bản quyền và đánh giá với nguồn cụ thể.
4. Đồng bộ Chương I–II và tóm tắt để mục tiêu, cơ sở lý thuyết, phương pháp và kết quả không mâu thuẫn.
5. Hoàn thiện tham khảo, phụ lục, thuật ngữ, chú thích hình/bảng và đối chiếu mẫu trình bày.

Không coi bước chuẩn bị này là đã hoàn thiện báo cáo hoặc đã chỉnh Word. Định dạng đầu ra đang chờ người dùng lựa chọn do yêu cầu hiện tại đồng thời giữ nguyên Word và chuyển sang giai đoạn hoàn thiện báo cáo.
