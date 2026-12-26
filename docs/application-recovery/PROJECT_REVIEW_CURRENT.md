# ViFarm — rà soát source và contract hiện tại

> Cập nhật tích hợp 26/12: API mới đã sẵn sàng; kết quả browser, PR01 và hướng dẫn
> bàn giao mới nhất ở [INTEGRATION_HANDOFF_CURRENT.md](INTEGRATION_HANDOFF_CURRENT.md).
> Các blocker runtime/ACL phía dưới là trạng thái của checkpoint trước.

Phạm vi: Flutter chính (`lib/main.dart` giữ nguyên), Admin React/Vite, Node API,
Firebase Auth/Firestore/RTDB/Storage Rules, launcher, giao tiếp RecSys và copyright.
Đối chiếu F01–F33 với đặc tả báo cáo đã trích và tài liệu nghiệm thu trong thư mục này.
Không sửa Word, Rules/IAM, dependency, thuật toán, dataset hoặc kết quả nghiên cứu.
Code vendor, build và bản sao lịch sử không được tính là tính năng ứng dụng chính.

## Danh sách vấn đề trước sửa

| ID | Phân hệ | Chức năng cụ thể | Mô tả vấn đề | Bằng chứng | File liên quan | Nguyên nhân gốc | Phạm vi ảnh hưởng | Ưu tiên |
|---|---|---|---|---|---|---|---|---|
| R01 | Chat | Hiển thị/tap thẻ APPEAL cũ | Thẻ không có khoảng trắng gây substring(-1); tap ghi reports bị Rules cấm | Parser và reports Rules; widget test không gọi Firebase | chat_bubble.dart; firebase/firestore.rules | Parser không an toàn và contract legacy | Hội thoại chứa thẻ; đường phản ánh cũ | P1 lỗi source |
| R02 | Dữ liệu riêng tư | Kho kỹ thuật, báo giá, đơn hàng | Một số family giữ listener/cache; thiếu ràng buộc UID tại nguồn phát | family không autoDispose; repository map không kiểm UID | saved_techniques_repository.dart; quote_repository.dart; order_repository.dart | Vòng đời dữ liệu chưa gắn đủ với phiên | Listener dư, rủi ro trạng thái cũ; chưa xác nhận lộ dữ liệu production | P1/P2 |
| R03 | Quan hệ/feed | Follow session, count/list/feed | ref.watch sau await | Thứ tự thực thi provider | profile_provider.dart; video_provider.dart | Dependency được đăng ký muộn | Rủi ro ref/callback cũ | P2 rủi ro source |
| R04 | Gian hàng | Lưu nháp và gửi hồ sơ | Public/private ghi hai bước; version xét duyệt không đổi khi lưu nháp; upload tài liệu cũng lưu public draft | Form, repository, API transaction | store_registration_screen.dart; store_repository.dart; store-registration.cjs | Thiếu preimage phối hợp và thao tác lưu dùng sai ngữ cảnh | Ghi đè/partial save; phiên khác sửa trước submit | P1 lỗi contract |
| R05 | Admin | Resolve báo cáo video | Từ chối video mới nhất mà không so snapshot Admin xác nhận | Transaction chỉ đọc target hiện tại | Reports.tsx; reportActions.ts | Quyết định không gắn snapshot/assetVersion | Có thể tác động bản thay thế mới | P1 lỗi contract |
| R06 | Media | Upload khi dịch vụ treo/lỗi | Chờ I/O không giới hạn; raw body đi vào log/lỗi | client.send/fromStream; response.body | cloudinary_media_service.dart | Thiếu giới hạn I/O và thông báo an toàn | Loading, chi tiết dịch vụ không cần thiết | P2 rủi ro source |
| R07 | API dùng chung | Chờ ID token | Timeout HTTP không bao phủ getIdToken | Thứ tự await trong hai client | application_api.dart; applicationApi.ts | Timeout thiếu giai đoạn | Rủi ro chờ vô hạn trước request | P2 rủi ro source |
| R08 | Vị trí | Chọn địa điểm | Nhãn (test) có trong bản Web debug sử dụng thực tế | defaultPresetRegions | location_provider.dart | Nhãn phát triển còn trong UI | Nội dung nghiệm thu | P2 UI |
| R09 | Admin | Làm mới báo cáo và phục hồi lỗi đọc | Nút RefreshCw thiếu onClick; không có cách đăng ký lại listener tại màn hình | JSX button và effect dependency rỗng | Reports.tsx | Điều khiển làm mới chưa nối với vòng đời truy vấn | Nút không hoạt động, khó thử lại sau lỗi kết nối | P2 lỗi chức năng xác nhận từ source |
| R10 | Host/private storage | Nạp API mới với local private storage | Thư mục có thêm Allow RX cho nhóm sandbox, ngoài ba principal được phép | ACL thật: SID -1003, mask1179817, explicit OI/CI; risk untrusted-leaf-access | private_storage_acl.ps1; start_vifarm_host.ps1; repair_vifarm_private_storage_acl.ps1 | ACL môi trường đã lệch policy; không phải lỗi nhận diện host/SID | Chặn restart trước Stop-Process; API cũ còn chạy; thư mục hiện rỗng | P1 bảo mật/cấu hình |

## Phương án

| ID | Phương án sửa | Ưu điểm | Nhược điểm | Rủi ro | Phạm vi | Chọn | Lý do |
|---|---|---|---|---|---|---|---|
| R01 | Parse suffix an toàn, mở owner copyright flow / mở quyền reports | Không crash, dùng luồng hiện có / ít sửa UI | Không tự suy video từ report legacy / yếu quyền | Link legacy không có video ID | Chat UI | Parse + owner flow | Giữ Rules và không đoán ID |
| R02 | UID + autoDispose / xóa cache toàn cục | Giải phóng đúng consumer / đơn giản | Cần kiểm listener / mất cache hợp lệ | Tái tải khi mở lại | Private read providers/repositories | UID + autoDispose | Bảo vệ đúng ranh giới phiên |
| R03 | Capture dependency trước await / bỏ guard hoặc tái tạo app | Giữ kiến trúc và dependency / ít code | Cần regression async / ảnh hưởng rộng | Ordering | Provider | Capture đồng bộ | Sửa nguyên nhân cục bộ |
| R04 | Transaction API public+private + preimage / hai writes với version | Atomic và chống stale / tương thích cũ | Cần API nạp source mới / không chống concurrent draft | Client/server lệch phiên bản | API + repository + form | API atomic | Capability gate chặn client trên API cũ; không migration |
| R05 | Xác nhận snapshot hiện tại + transaction / tự dùng video mới nhất | Không xử lý nhầm bản thay thế / ít thay UI | Thêm xác nhận thật / có thể tác động sai phiên bản | Stale giữa xem và ghi | Reports UI/helper | Snapshot | Không suy provenance báo cáo cũ |
| R06 | Timeout + lỗi gọn, không auto retry / tự gửi lại upload | Chờ có hạn, giữ quota / có thể che lỗi mạng | Timeout không chứng minh upload bị hủy / tạo media trùng | ACK không chắc chắn | Media service | Timeout, không retry | Không tiêu quota khi kiểm tra; mock transport |
| R07 | Giới hạn token wait / chỉ timeout HTTP | Bao giai đoạn xác thực / ít code | Phải Retry nếu auth chậm / treo token | Token cũ hoàn tất muộn | Hai API clients | Token timeout | Không gửi HTTP sau timeout |
| R08 | Đổi nhãn sang địa điểm thật / xóa chức năng | Giữ dữ liệu tọa độ / ít lựa chọn | Không thay GPS acceptance | Không | Preset UI | Đổi nhãn | Không mở rộng phạm vi |
| R09 | Refresh key cho effect / reload cả trang | Tái dùng hai query hiện có, cleanup listener cũ / dễ triển khai | Cần chờ snapshot / tải lại toàn bộ ứng dụng | Không ghi dữ liệu | Reports.tsx | Refresh key + disabled loading + accessible label | Sửa đúng nút và khôi phục truy vấn, giữ nguyên moderation |

## Kế hoạch phụ thuộc

| Giai đoạn | ID | Công việc | Thành phần | Phụ thuộc | Tiêu chí |
|---|---|---|---|---|---|
| 1 | R01 | Parser và đường legacy | ChatBubble | Owner copyright route hiện có | Không RangeError, không write reports |
| 2 | R02/R03 | Vòng đời phiên và dependency | Provider/repository | Auth hiện có | Không emit dữ liệu phiên trước; hủy listener |
| 3 | R04 | Lưu atomic và preimage; bảo vệ khoảng save→submit | API/store form | API capability atomicStoreDraft | Conflict không partial write; retry cùng intent idempotent |
| 4 | R05 | Snapshot xác nhận quyết định | Admin Reports | Auth/Rules hiện có | Bản thay thế bị chặn; audit đúng version |
| 5 | R06/R07/R08 | I/O và UX | Clients/media/location | Không dependency mới | Timeout, không retry media, không raw body |
| 6 | Tất cả | Regression/analyzer/typecheck | Local fixtures | Source cuối | Không gọi production |
| 7 | Tất cả | Tích hợp Web đọc-only | Ba origin cũ | API revision mới, debug transport dùng được | Đúng UID/source/route, phân biệt lỗi công cụ |

## Giới hạn và trạng thái

- R04 thêm `capabilities.atomicStoreDraft` vào health. Client kiểm trước khi tạo/lưu draft.
  Hồ sơ đã có: public và private được cập nhật trong cùng API transaction.
  Hồ sơ mới vẫn cần tạo document public không có giấy tờ riêng tư trước, đúng contract hiện có;
  nếu bước sau thất bại, form giữ ID và baseline để thử lại, không báo đã lưu đầy đủ.
- Không tự nâng cấp dữ liệu cũ. Marker draftContractVersion=2 chỉ được ghi trong lần lưu thật sau này.
- Các client cũ cần reload; không tuyên bố có server CAS đối với client cũ cố ý ghi trực tiếp public fields bằng contract cũ.
- API cần khởi động lại có xác minh PID/start time bằng launcher hiện có để nạp source.
  Scope thông báo cũ khóa sourceRevision `75d2c301438353a583563bf6a914b6f3c9ec90ac644a3512edaf4a87d860a7b9`.
  Nó không khớp source API mới; runner phải từ chối. Không sửa file scope/hash đã duyệt,
  không gia hạn hoặc kích hoạt; cần phê duyệt scope mới trước lần chuyển phát thật sau này.
- Gallery/cache gốc vẫn thiếu. Không chạy worker, rebuild hoặc tải media.
- Popularity fallback hợp lệ khi thiếu hai nhãn; không đổi RecSys/model/dataset.
- Outbox OFF; không kích hoạt runner hoặc ghi thông báo. Legacy actor-less giữ nguyên.
- Mute/star direct chat và xóa tài khoản đồng bộ vẫn thiếu contract vận hành đã duyệt;
  không mở Rules hoặc dùng Admin bypass để làm nút có vẻ thành công.
- Browser/DWDS timeout và screenshot không dùng làm bằng chứng FAIL/PASS ứng dụng.

## Kết quả kỹ thuật đã thu

- Flutter regression liên quan: **158/158**, 0 fail/skip. Log:
  `.tooling/chrome-acceptance/project-review-regression.jsonl`.
- API store registration + HTTP boundary: **25/25**. Bao gồm concurrent draft,
  retry sau ACK không chắc chắn, private document failure không partial write,
  chống ghi đè giữa save và submit, capability theo contract service.
- Admin API/report action: **10/10**, gồm đổi phiên khi nhận response, token treo,
  stale/missing/replaced/self-owned video và bỏ qua counter Like không liên quan.
- Dart analyzer toàn bộ lib/test: 0 error, 0 warning (295 info lint/deprecation).
- TypeScript typecheck: exit 0.
- Các bài transaction mới dùng test double trong bộ test sẵn có: Flutter
  `test/support/memory_firestore.dart` và Node harness của store-registration.
  Chúng kiểm callback thật, preimage, rollback ở ranh giới fixture và tính idempotent;
  không mô phỏng đầy đủ retry/locking của SDK Firestore hoặc chứng nhận Security Rules.
  Không cộng chúng thành số ca Emulator/production hoặc coi là nghiệm thu hai phiên UI.
- Flutter Web debug build `lib/main.dart` với config local: exit 0, output
  `apps/mobile-flutter/build/source-review-web`; biên dịch Web 89.6 giây,
  Wasm dry-run thành công. Đây là compile verification, chưa thay bundle phiên đang mở.
  Không dùng build này để chứng nhận upload/media vì dart-define media phụ thuộc host.
- Cloudinary trong kiểm tra dùng MockClient và byte local; không có upload/playback thực.
- API source revision sau sửa: `683c2395a427967f86c822dfba72d9c482c5a8e76c2b1f79f54077a0d39774f0`.
  Health đang chạy vẫn công bố revision cũ, privateStorageProvider=local, Outbox=false.
  Không nạp Flutter mới để làm nghiệm thu contract lưu nháp trên API cũ.
- RecSys health HTTP 200; recommendation xác thực/fallback dùng kết quả được người dùng
  xác nhận trước đây, không chạy lại mô hình hoặc coi health là ConAlign PASS.
- Integration trên cùng source mới: chờ host restart đúng API bằng launcher đã có.
  Chưa tuyên bố browser PASS cho bản source này.

Đây là kiểm tra kỹ thuật và contract, không phải nghiệm thu production toàn F01–F33.

Danh mục bổ sung: [PROJECT_REVIEW_FUNCTIONS_CURRENT.md](PROJECT_REVIEW_FUNCTIONS_CURRENT.md)
gồm 174 dòng thao tác đã đối chiếu, bao phủ đủ 33 mã F, và 25 dòng checklist chỉ
dành cho thao tác cần chủ sở hữu/điều kiện thật. Đây là số dòng danh mục hiện tại,
không phải số nút đã bấm hoặc số chức năng PASS; không cộng các dòng checklist
trùng chức năng vào tổng. Cột trình duyệt còn chờ tích hợp trên cùng source.

## Quan sát tiếp nối và điểm chờ tích hợp

- R09 đã nối nút làm mới với effect, xóa lỗi cũ khi tải lại, hủy subscription
  của lượt cũ, khóa nút khi loading và thêm nhãn truy cập. Không có quyết định
  quản trị hoặc dữ liệu production được ghi để xác minh.
  TypeScript typecheck sau thay đổi: exit 0.
- Đọc runtime phiên cũ Seller: đúng UID `occwZFk0lCSeTt2EjHOOrG8E4vG2`,
  đúng project `mytiktokclone-f9789`, route `/inbox`, có semantic tree Hộp thư
  và các hội thoại hiện có. Không chứng nhận source mới hoặc kết luận hiện tượng
  màn hình trắng đã hết chỉ dựa vào semantic tree.
- Đọc runtime phiên cũ Buyer: đúng UID `n0tpxji7SQb6Bq6Lla3LyGAnO9N2`,
  cùng project, route `/session?from=/cart`; DOM text/semantics trống trong lượt đọc.
  Chưa phân biệt được trạng thái render/background/debugger chỉ từ kết quả này;
  không kết luận PASS hay nguyên nhân lỗi ứng dụng.
- Tab Admin hiện tồn tại tại origin `http://localhost:3000`, nhưng Runtime.evaluate
  đơn giản timeout 8 giây. Ghi nhận giới hạn công cụ, không gán FAIL ứng dụng.
  **Quan sát sau đó:** kích hoạt lại chính tab hiện có giúp Runtime.evaluate hoạt động.
  Máy chủ Vite đã trả module mới nhưng giao diện còn giữ module cũ; reload riêng
  tab `/reports` đã nạp nút có nhãn `Làm mới báo cáo`. Sau reload và một lần bấm
  nút: cùng Admin UID `oDEFLz0xmtSE77uN4FzvoGBdWXu1`, cùng project,
  `/reports`, tiêu đề đúng, 10 dòng trên trang đầu, không có alert lỗi hoặc overflow
  ngang toàn trang. Ảnh chụp đã được xem trực tiếp, giao diện tối hiển thị đầy đủ.
  Bằng chứng `.tooling/chrome-acceptance/project-review-admin-reports.json` và
  `project-review-admin-reports.png`. R09 FIXED trong luồng làm mới bình thường;
  chưa gây lỗi mạng/quyền để nghiệm thu phục hồi lỗi; trạng thái loading thoáng qua
  không được ghi nhận trong lượt bấm này. Không suy từ kết quả này ra toàn Admin PASS.
- API health vẫn revision `75d2c301438353a583563bf6a914b6f3c9ec90ac644a3512edaf4a87d860a7b9`,
  chưa có capability mới. Không dùng phiên API này để nghiệm thu R04.
- Cần host `KIN\kaito` chạy launcher API-only đã có để nạp source. Sandbox không
  có cùng danh tính/ADC/quyền private storage; không đổi credential/ACL hoặc dừng
  tiến trình host từ sandbox để vượt giới hạn. Đây là yêu cầu quyền chạy host,
  không phải yêu cầu người dùng tự kiểm thử toàn bộ sản phẩm.
- Cập nhật blocker host: [PRIVATE_STORAGE_ACL_RECOVERY.md](PRIVATE_STORAGE_ACL_RECOVERY.md).
  Root cause là Allow RX ngoài trust list; chính sách launcher từ chối đúng.
  Đã chuẩn bị sửa giới hạn một ACE tại root đang rỗng, test25 case và plan thật
  trong bộ nhớ đạt; chưa sửa ACL trên đĩa, chờ host thực thi script repair riêng.
- Lượt chuyên sâu tiếp theo theo yêu cầu người dùng: xem
  [JOURNAL_COMMERCE_REVIEW_CURRENT.md](JOURNAL_COMMERCE_REVIEW_CURRENT.md).
  Đã sửa JC01/QC01/PC01/PC02, có hồi quy và Web build; revision API cần nạp mới nhất
  là `15a08c6f0b091e62f8ef9ba25d6d303d50cc8882a1023bc9b08fe56df8774c20`,
  thay mốc683c… của lượt trước. Health cần có cả `atomicStoreDraft=true` và
  `quoteActionPreimages=true`. Chưa có bằng chứng host/API/browser mới.
- Lượt hoàn thiện giao nhận tiếp theo: xem
  [ORDER_FULFILLMENT_CURRENT.md](ORDER_FULFILLMENT_CURRENT.md).
  Source/SDK Emulator/UI regression/Web build đã xác minh; API revision mới nhất
  cần nạp là `b743f32bcdc432e4219f3a0dd43ca3fcf8ed8ece2381887b0820400dacea5000`.
  Các mốc683c… và15a08… phía trên là lịch sử, không phải revision cuối hiện tại.
  Browser cùng source vẫn chờ host gate; không thay đổi nhật ký trong lượt giao nhận.
