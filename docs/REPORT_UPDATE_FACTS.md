# Dữ kiện cập nhật báo cáo — ViFarm nhóm 32

Cập nhật 19/12/2026 sau phản biện nội dung: bản hiện hành là `32_BaoCao_HocThuat_DoiChieuPhanBien.docx`. Đã nối mục tiêu quảng bá với vai trò duy trì đúng nguồn video; nêu rõ hiệu quả quảng bá chưa được đo. Bảng chỉ tiêu phi chức năng có cột kết quả/đạt; ghi Profile A P95 3.046,4 ms vượt mốc 3 giây. Bảng so sánh nhận diện tách SHA-256 khỏi bài toán video biến đổi; bổ sung ca minh họa trùng byte và ghi rõ chưa đủ bằng chứng xác nhận toàn bộ chính sách tự động hạn chế. Ngưỡng hiển thị làm tròn ở thân bài; báo cáo nêu chưa xác minh được tập hiệu chỉnh độc lập. Bổ sung 2/76 âm khó, giới hạn 0/20 truy vấn ngoài kho và cận 13,91% theo giả định rõ ràng. Chuyển bảng Debug/Profile sang Phụ lục C; thân bài giữ kết quả dung lượng 17 tài sản giảm 82,56%. Số đo API được giới hạn là bài thử nhỏ một sản phẩm, không đại diện dữ liệu thực tế. Không dùng tổng 28 ca như số chức năng người dùng; phân loại 4 logic giao dịch, 3 AI, 4 HTTP và 17 dữ liệu/chuyển đổi. Tuyên bố AI đặt ở Phụ lục E, phân công ở Phụ lục F. Hai DOCX gốc, số liệu nhận diện và 318 tệp nghiên cứu/tham chiếu được bảo vệ không đổi. Đóng góp cụ thể của Nghĩa vẫn cần cả nhóm xác nhận; cập nhật mục lục Word chưa thực hiện được trong sandbox do lỗi `0x80070520`. Đối chiếu và log nằm tại [hồ sơ nội bộ](report-review/DOI_CHIEU_VA_KIEM_THU_NOI_BO.md).

| Phần báo cáo | Dữ kiện có thể ghi | Bằng chứng | Trạng thái |
|---|---|---|---|
| 2.1 / 2.4.4 kiến trúc | Flutter + React Admin → Firebase Auth/Rules; Node Express API đặc quyền; Firestore/RTDB; Cloudinary; Gemini server-only; Python fingerprint/RecSys giữ nguyên | [architecture.mmd](report-evidence/architecture.mmd), README API | Đã implement source; production deploy chưa làm |
| Chương III database | Contract users/videos/products/carts/orders/quotes/chat/outbox/analytics/campaigns; server UID/role/ownership; rules không mở root | [VIFARM_OUTLINE_ACCEPTANCE.md](VIFARM_OUTLINE_ACCEPTANCE.md), Rules source | Đã kiểm Emulator |
| Chương III commerce | Checkout server tính price/stock/fee, transaction reservation/receipt, state machine và notification outbox | `services/application-api/service.cjs`, `emulator-results.json` | PASS Emulator |
| Chương III chat | Trusted membership v2/lease; message + preview + delivery event atomic; processor deterministic notification và ACK | `service.cjs`, `firebase/database.rules.json`, `emulator-current.log` | PASS Emulator |
| Chương III upload/bản quyền | Upload byte stream, queue `analysis_requests`, `isPublic=false`, không client playback projection; status queue/analyzing/review/approved/restricted | Flutter upload tests, widget PNG | PASS fixture/Emulator; worker thật chưa chạy |
| Chương III Gemini | Node nhận inline media ≤8MiB, MIME/signature/SSRF/timeout/retry/schema; thiếu key/quota trả lỗi; Admin text qua Node | `services/application-api/ai.cjs`, `ai.test.cjs` | PASS unit; Gemini thật NOT RUN |
| Chương III gợi ý | RecSys adapter có timeout/cache/dedup/filter public approved; related products là truy vấn bounded theo category/store/region | `recsys_service.dart`, `outline.cjs` | Adapter source; online RecSys chưa đo |
| Chương IV Admin | Visits không còn sin/ước lượng; analytics daily UTC null khi thiếu; campaign CRUD admin; viewer read-only; local demo flag DEV-only | `Dashboard.tsx`, `AuthContext`, `Campaigns.tsx` | Typecheck/build PASS; production account chưa login |
| 5.2.3 truy vấn | 20 UID Auth Emulator, 5 đợt × 20 HTTP, 100 mẫu, một sản phẩm khớp: P50 68,48 ms, P95 101,77 ms, 0 lỗi | [search-20-sessions.json](report-evidence/search-20-sessions.json), thời điểm 2026-12-18T16:34:12.711Z | Chỉ API Emulator; thay số cũ không khớp JSON hiện tại |
| 5.2.1 Flutter | Hồ sơ lịch sử: toàn suite 308 đạt, 6 bỏ qua; lượt rà soát mới: checkout widget riêng 1 đạt; hai lần toàn suite mới chưa hoàn tất | `flutter-test-current.log`; `report-review/checkout-retest.log`, `flutter-tests*.log` | Không gọi số lịch sử là kết quả mới |
| Chương IV ảnh | Flutter fixture raster `flutter-feed-empty-widget.png`, `flutter-copyright-replacement-widget.png`; có thể dùng minh họa layout/test, không ghi là Firebase thật | `docs/report-evidence/` | Có ảnh thật, giới hạn rõ |
| Chương V / UAT | Chưa tuyển/nghiệm thu người dùng; số người 0, không có điểm hoặc tỷ lệ hoàn thành | mục M5 trong acceptance | NOT RUN |

## Không được ghi vào Word

- Không ghi Firebase production đã chạy, Admin SDK đã được nghiệm thu với credential thật, Gemini đã phân tích video thật, worker đã trả kết quả, hay Rules live đã publish.
- Không dùng 20 tài khoản Emulator làm 20 người dùng hoặc đưa P50/P95 API Emulator thành tốc độ Flutter/production.
- Không đưa kết quả fake/synthetic copyright, hashtag, visits, doanh thu, stock, tọa độ, provenance hoặc khảo sát vào báo cáo.
- Không sửa ngưỡng, model, dataset, benchmark hoặc nghiên cứu nhận diện bản quyền/RecSys.

## Tệp bàn giao

Source sửa nằm trong root Downloads. Rules canonical: `firebase/firestore.rules`, `firebase/database.rules.json`, `firebase/storage.rules`; indexes: `firebase/firestore.indexes.json`. Candidate copies đã đồng bộ bằng `scripts/sync_firebase_candidates.py`. Migration dry-run: `services/application-api/migration.cjs`. API startup/test: `services/application-api/README.md`. Gói review hiện tại là `docs/recovery-evidence/VIFARM_NHOM32_REVIEW_ONLY.zip`; không phải production publish.

Firebase Admin SDK `13.6.0` đã cài và kiểm tra nền tảng Emulator thành công trước đó. Bộ tích hợp 20 ca sử dụng lớp chuyển tiếp Firebase SDK tương thích cho phía dịch vụ, không phải phép kiểm adapter Admin SDK production. Inventory host mới đã thu dữ liệu production, Published Firestore Rules và indexes; không yêu cầu đăng nhập lại hay thay ADC/IAM. Những phần chưa có kết quả đầy đủ gồm Gemini thật, worker với tài sản được phép, UI nhiều tài khoản trên Chrome/Android và nghiên cứu người dùng có đồng ý. Các mục này tiếp tục được quản lý trong tracker ứng dụng, không chuyển thành kết quả đã đạt trong báo cáo.
