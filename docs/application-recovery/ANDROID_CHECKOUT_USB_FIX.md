# ViFarm — Bàn giao sửa checkout Android USB

Ngày kiểm tra: 26/12/2026. Phạm vi: cấu hình API, checkout, vận chuyển và kiểm thử cô lập. Không tạo/sửa giao dịch Firebase thật, không deploy Rules, không chạy Outbox, không cài ứng dụng/APK, không tạo bản Release. Không sửa báo cáo/slide.

## 1. Nguyên nhân P0 và đường gọi

Cấu hình IDE được đọc trước khi sửa trong `apps/mobile-flutter/.idea/workspace.xml` chọn `Flutter.main.dart`. Configuration `main.dart` chỉ có `filePath=lib/main.dart`, không có `additionalArgs`, nên không truyền `VIFARM_API_URL` và `ALLOW_LOCAL_API`.

Đường gọi thực tế:

```text
CheckoutScreen._placeOrder
  → OrderRepository.previewOrdersFromCart
  → ApplicationApi.post('/v1/checkout/quote')
  → kiểm tra endpoint trước FirebaseAuth/getIdToken và HTTP
  → endpoint native rỗng → StateError
  → màn hình thêm tiền tố “Không thể đặt hàng: …”
```

Nhấn xác nhận sau khi có bản tính giá hợp lệ mới gọi `/v1/checkout`. Cả hai dùng cùng lớp API. Thông báo gốc cũng có thể phát sinh nếu endpoint không đáp ứng chính sách an toàn; bằng chứng cấu hình IDE hiện có giải thích trường hợp thiếu endpoint trên điện thoại này. Chưa đọc được log Dart define trong tiến trình điện thoại đang chạy.

Đăng nhập, đọc sản phẩm, giỏ và địa chỉ dùng Firebase SDK trực tiếp nên vẫn có thể hoạt động. Tạo đơn/chuyển trạng thái dùng Node API có xác thực Firebase ID token nên cần endpoint riêng. Địa chỉ người nhận và địa chỉ API là hai dữ liệu độc lập.

Sau khi endpoint hợp lệ, `ApplicationApi` mới lấy `currentUser`, lấy ID token và gửi `Authorization: Bearer …`; nếu nhận HTTP 401 thì thử làm mới token một lần. Timeout mặc định 15 giây, kiểm tra UID trước/sau chờ phản hồi, không trả kết quả phiên cũ cho tài khoản mới. Chưa kiểm tra token/HTTP của chính điện thoại đang chạy vì ADB không truy cập được; lỗi trong ảnh xảy ra trước các bước này.

Đã sửa:

- Chọn configuration dùng chung **ViFarm Android USB** trong workspace IDE. IDE đang mở có thể giữ lựa chọn trong bộ nhớ: phải tự chọn tên này trên thanh Run.
- Configuration chạy `lib/main.dart` với `--no-pub --dart-define-from-file=config/local-android-usb.json`; bỏ route khởi động `/notifications` không cần thiết.
- File JSON USB giữ `VIFARM_API_URL=http://127.0.0.1:8081`, `ALLOW_LOCAL_API=true`, `USE_FIREBASE_EMULATORS=false`.
- `ApplicationApiConfiguration` tập trung phân giải/kiểm tra endpoint, giữ fallback Debug Web và không tự đoán host cho native.
- `main()` ghi chẩn đoán Debug đã lọc: platform, nguồn cấu hình, origin hợp lệ; không ghi token, credential, query hoặc URL không hợp lệ.
- Lỗi thiếu cấu hình hướng dẫn chọn configuration và Stop/Run. Lỗi mất kết nối hướng dẫn kiểm tra API/ADB reverse thay vì kết luận backend đã tắt.

Không đổi Firebase project, Rules đang deploy, Application ID, thông tin đăng nhập hoặc bảo mật Release. Manifest main có INTERNET và `usesCleartextTraffic=false`; manifest Debug dùng network security cho phép HTTP các host local đã liệt kê. Release không có ngoại lệ HTTP USB.

## 2. Khởi chạy lại trên điện thoại — thao tác cần làm ngay

Mở PowerShell bình thường trên host và chạy:

```powershell
Set-Location 'C:\Users\kaito\Downloads\Vifarm_App-master\Vifarm_App-master'
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\prepare_android_usb.ps1
```

`ExecutionPolicy Bypass` chỉ áp dụng tiến trình PowerShell này; không đổi policy hệ thống. Script không build/cài app, không restart dịch vụ và không ghi dữ liệu nghiệp vụ.

Script kiểm tra JSON/configuration USB, health/readiness, đúng project/contract/capabilities, runtime identity, Outbox OFF; chọn điện thoại USB đã được cấp quyền; kiểm tra xung đột reverse trước khi tạo ánh xạ và xác minh lại. Nếu có nhiều điện thoại:

```powershell
& "$env:LOCALAPPDATA\Android\sdk\platform-tools\adb.exe" devices -l
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\prepare_android_usb.ps1 -DeviceId '<serial-điện-thoại>'
```

Thay placeholder bằng serial thật trong danh sách. Script không tự chọn Android Emulator hoặc thiết bị mạng. Lệnh reverse tương ứng, chỉ khi cần tự kiểm tra:

```powershell
& "$env:LOCALAPPDATA\Android\sdk\platform-tools\adb.exe" -s '<serial-điện-thoại>' reverse tcp:8081 tcp:8081
```

Sau đó:

1. Trên điện thoại, dùng trình duyệt mở `http://127.0.0.1:8081/health`. JSON `ok:true` xác nhận đường USB đến backend; không tạo giao dịch. Nếu không mở được, kiểm tra quyền USB Debugging/cáp và kết quả script trước.
2. Android Studio mở **thư mục `apps/mobile-flutter`**, không chỉ thư mục `android`.
3. Chọn thiết bị Android thật đã kết nối. Nếu cần kiểm tra Flutter SDK, dự án dùng `.tooling/flutter` ở thư mục gốc workspace; không nâng SDK.
4. Chọn configuration **ViFarm Android USB**. Trong Edit Configurations, Dart entrypoint là `lib/main.dart`, Additional run args là `--no-pub --dart-define-from-file=config/local-android-usb.json`.
5. **Stop rồi Run Debug**. Hot Reload/Hot Restart không bổ sung Dart define cho lần chạy cũ. Người dùng tự nhấn Run; công cụ chưa cài/chạy lại app.
6. Trong Run console phải có:

```text
[ViFarm API] platform=native source=dart-define endpoint=http://127.0.0.1:8081 debug=true localHttp=true
```

7. Giữ tài khoản người mua hiện tại; mở lại giỏ/checkout và nhấn **Kiểm tra tổng tiền**. Chỉ sau khi bản tính giá được xác nhận mới nhấn **Đặt hàng (…)** khi thực sự muốn tạo giao dịch nghiệm thu.
8. Chạy lại script sau khi rút/cắm USB hoặc khởi động lại điện thoại. Không dùng `10.0.2.2` cho điện thoại thật và không hardcode IP LAN.

Nếu API không ready, script dừng, không tự restart hoặc chuyển sang môi trường khác. Runtime 8081 hiện đang khỏe nên không cần khởi động backend lại để sửa P0.

## 3. Hải Phòng và Lâm Đồng — logic thực tế

### Cấu hình cũ (V1, vẫn đang dùng trên runtime 8081)

- `stores/{storeId}.shippingConfiguration.provinces` là danh sách CHUNG cho tất cả phương thức giao tận nơi.
- Chỉ phương thức có trong `methods` của gian hàng mới được sử dụng. Phí lấy từ `fee`, hoặc `baseFee` của dữ liệu cũ; không lấy phí mặc định để thay thế giá thật.
- Địa chỉ thuộc khu vực khi có `*` hoặc tên tỉnh khớp sau `trim().toLowerCase()`. Không tự bỏ dấu, không bỏ tiền tố Tỉnh/Thành phố và không ánh xạ địa giới sáp nhập trong V1.
- `farm_pickup` không phụ thuộc tỉnh người mua nhưng cần địa chỉ nhận tại vườn. Checkout hiện vẫn cần số điện thoại liên hệ thật, đang lấy từ địa chỉ đã lưu.
- Không tính khoảng cách GPS, không bắt buộc tọa độ, không so sánh tự động địa chỉ gian hàng với địa chỉ người mua. Phạm vi phục vụ do người bán cấu hình.
- `*` trong V1 áp dụng cho mọi phương thức giao tận nơi đang bật, kể cả `local_express`. Vì vậy không nên thêm `*` vào cấu hình chung chỉ để Hải Phòng đặt được nếu giao nhanh/tự giao không thực sự phục vụ toàn quốc.

Hiện tượng Lâm Đồng được chọn còn Hải Phòng không được là kết quả của bộ lọc khu vực này, tách biệt với lỗi endpoint. Các khả năng trực tiếp là danh sách không chứa Hải Phòng/`*`, hoặc khác cách ghi tên tỉnh. **Chưa đọc được chính document gian hàng của giỏ hiện tại:** truy vấn công khai bị chặn kết nối từ môi trường công cụ. Vì vậy không khẳng định đã xác nhận giá trị mảng `provinces` production.

Kiểm tra đọc bằng Chrome Seller: **Cài đặt vận chuyển** trong tổng quan người bán, hoặc **Cài đặt vận chuyển gian hàng** trong cài đặt gian hàng; route `/#/seller/shipping`. Xem các phương thức, phí và ô khu vực chung, không nhấn Lưu nếu chưa có quyết định nghiệp vụ. Không tự thay đổi phí/khu vực của gian hàng hiện tại.

Địa chỉ hợp lệ khi lưu qua `DeliveryRepository`: người nhận, số điện thoại dạng 9–15 chữ số (có thể có +), tỉnh/thành, phường/xã và địa chỉ chi tiết không rỗng; quận/huyện không bắt buộc. Tọa độ tùy chọn.

### Cấu hình mới (V2, source đã triển khai và kiểm thử; chưa kích hoạt production)

| Phương thức | Phạm vi | Phí |
|---|---|---|
| Giao hàng tiêu chuẩn | Danh sách tỉnh riêng hoặc `*` nếu người bán chủ động bật toàn quốc | Người bán nhập, không tự đổi |
| Giao nhanh nội vùng | Danh sách tỉnh riêng, không cho `*` | Riêng phương thức |
| Nhà vườn tự giao | Danh sách tỉnh riêng, không cho `*` | Riêng phương thức |
| Nhận trực tiếp tại nhà vườn | Không lọc tỉnh, bắt buộc địa chỉ nhận | Phí người bán cấu hình |

`coverageVersion:2`; mỗi method giao tận nơi có `provinces`; danh sách `provinces` cấp cấu hình phải rỗng. Việc để danh sách chung rỗng làm backend cũ từ chối giao tận nơi thay vì hiểu nhầm phạm vi riêng thành giao toàn quốc. Không tự chuyển phí hoặc khu vực V1 sang V2.

V2 chuẩn hóa chữ thường, dấu tiếng Việt dạng ghép/tách, khoảng trắng và tiền tố Tỉnh/Thành phố/TP. Không tự đồng nhất Bình Dương với Hồ Chí Minh hay tên địa giới cũ/mới khác. Source hiện không có bộ mã địa giới ổn định cho địa chỉ, nên chưa thêm mã giả. “Nội vùng” ở đây là phạm vi người bán khai báo, chưa phải kiểm tra địa lý tự động.

Flutter và Node dùng chung tập fixture `test-fixtures/shipping-regions.json` để đối chiếu. Backend là nơi kiểm tra cuối cùng, không tin phí từ client. V2 cũng yêu cầu snapshot địa chỉ giao tận nơi có người nhận, tỉnh, phường và chi tiết.

### Trình tự kích hoạt và rollback cần phê duyệt riêng

Không thực hiện các bước triển khai dưới đây trong nhiệm vụ này:

1. Triển khai API đã kiểm thử; `/health.capabilities.methodShippingScopes` phải `true`, `/ready` hợp lệ. Không bật Outbox. Chỉ cập nhật API cần thiết, giữ Web và dữ liệu hiện có.
2. Triển khai Rules đã kiểm thử sau khi duyệt diff. Rules vẫn nhận V1 và bổ sung V2, chặn người khác ghi cấu hình, chặn `*` nội vùng/tự giao và chặn client cũ ghi V1 đè cấu hình đã là V2.
3. Cập nhật các client đọc cấu hình (cả Flutter Web và Android) sang source hỗ trợ V2 trước khi có dữ liệu V2; phiên Web cũ có thể không đọc được phạm vi mới. Chỉ sau đó bật Dart define `ENABLE_METHOD_SHIPPING_V2=true` cho bản chạy cần dùng. File USB hiện tại **không bật** cờ này. Repository còn kiểm tra capability backend trước khi ghi V2.
4. Chủ gian hàng chủ động nhập lại phạm vi từng phương thức, xem phí hiện có và xác nhận lưu. Không migration hàng loạt.

Rollback trước khi có dữ liệu V2: tắt cờ, quay lại nguồn cũ theo quy trình host. Sau khi đã có V2: tắt cờ để ngừng tạo mới nhưng giữ API/Rules đọc V2 và chống ghi đè; không hạ backend/Rules mù quáng. Chỉ chuyển lại từng gian hàng sang V1 với chủ sở hữu xác nhận, phạm vi chung an toàn là giao của các phạm vi (không lấy hợp để tự mở rộng), giữ nguyên phí. Chưa thực hiện chuyển đổi nào.

Runtime hiện tại là bản đã xác minh `b743f32b…acea5000`, runtime ID `0b6f26f653284dff9b3328ab3766ce30`. Source API mới có revision khác do bổ sung V2; **không gọi runtime cũ là source mới nhất**. Script USB chấp nhận đúng runtime checkout V1 đã biết, cảnh báo rõ V2 chưa hoạt động; mismatch khác sẽ dừng. Dùng `-RequireLatestApi` để bắt buộc source mới nhất khi triển khai V2.

## 4. Các lỗi/rủi ro đã xử lý

| Mã | Vấn đề | Nguyên nhân | Giải pháp | Trạng thái |
|---|---|---|---|---|
| P0-API | Android không kiểm tra giá/đặt đơn được | Configuration main.dart thiếu Dart define; endpoint native rỗng | USB config, resolver chung, startup diagnostic, preflight | Đã sửa cấu hình/source; cần người dùng Run lại để nghiệm thu |
| SHIP-01 | Khó biết vì sao tỉnh không được giao | Bộ lọc khu vực + thông báo chung | Hiện tỉnh không được phục vụ, hướng dẫn chọn địa chỉ/liên hệ seller | Đã sửa UI, widget test đạt |
| SHIP-02 | Không cấu hình phạm vi riêng mỗi phương thức | Schema dùng chung provinces | Schema V2, editor opt-in, API và Rules kiểm tra | Đã sửa và test cô lập; chưa rollout |
| CHECK-01 | Chọn lại phương thức cũ có thể tái dùng quote cũ | Chỉ so sánh giá trị lựa chọn cuối | Xóa quote rõ ràng sau thay đổi; key gồm snapshot cấu hình vận chuyển | Đã sửa, widget test đạt |
| CHECK-02 | Báo giá hết hạn/thay đổi trả lỗi chung, khó tiếp tục | Chưa ánh xạ mã lỗi và làm mới quote | Thông báo cụ thể, bỏ quote cũ, tải lại shipping, giữ checkout ID | Đã sửa, test đạt |
| CHECK-03 | Có thể đổi địa chỉ/phương thức trong lúc request đang xử lý | Nút vẫn mở khi submitting | Khóa điều khiển trong lúc chờ kết quả | Đã sửa; kiểm thử UI và guard chống nhấn trùng |

Không thay đổi state machine nghiệp vụ để demo; không cho người bán hoàn thành thay người mua. Không ghi đơn trực tiếp từ client để vượt API.

## 5. Chức năng chịu ảnh hưởng cấu hình API

| Chức năng | Kênh thực tế | Ảnh hưởng khi thiếu VIFARM_API_URL |
|---|---|---|
| Đăng nhập/phiên | Firebase Authentication | Có thể đăng nhập bình thường; Node vẫn cần ID token khi gọi API |
| Hồ sơ công khai, sản phẩm/chợ, giỏ, địa chỉ | Firestore; ảnh Cloudinary theo chức năng | Có thể đọc/ghi phần được Rules cho phép dù checkout API chưa cấu hình |
| Đọc/sửa cấu hình vận chuyển V1 | Firestore stores | Không cần Node cho V1; lưu V2 mới kiểm tra capability API |
| Lưu nháp/gửi hồ sơ gian hàng, đọc hồ sơ riêng, upload/xem giấy tờ, Admin xét duyệt | ApplicationApi `/v1/stores/.../registration`, `/draft`, `/documents`, `/v1/admin/stores/.../review` | Bị chặn ở cấu hình API, cùng nguyên nhân P0 |
| Tạo yêu cầu báo giá và seller gửi phiên bản giá | Firestore transaction; chat thông báo qua luồng riêng | Bản ghi báo giá có thể lưu, tin nhắn liên quan có thể chưa gửi được |
| Chấp nhận báo giá tạo đơn | Node `/v1/quotes/{id}/accept` qua OrderRepository | Bị chặn |
| Từ chối báo giá | Node `/v1/quotes/{id}/reject`, kiểm tra capability | Bị chặn |
| Kiểm tra tổng tiền / đặt hàng | Node `/v1/checkout/quote`, `/v1/checkout` | Bị chặn |
| Đọc danh sách/chi tiết/lịch sử đơn | Firestore stream, kiểm tra vai trò | Có thể đọc đơn hiện có |
| Chuyển trạng thái, hủy, giao thất bại/giao lại, yêu cầu trả/nhận lại, hoàn kho | Node `/v1/orders/{id}/status`; hoàn kho trong transaction phía server | Bị chặn; không có API độc lập để client tùy ý hoàn kho |
| Chat cá nhân | Node session/receipt, Firebase RTDB cho membership/tin nhắn và stream | Có thể thấy lịch sử nhưng luồng xác thực quyền/gửi/xác nhận bị ảnh hưởng |
| Thông báo | Đọc/đánh dấu qua RTDB; sự kiện tin cậy và Outbox phía backend | Outbox đang OFF; không đánh đồng thấy đơn mới với đã nhận đủ push/thông báo |
| Sản phẩm liên quan, telemetry, hỗ trợ phân tích video | Node related products, analytics/events, ai/video-analysis | Bị ảnh hưởng endpoint chung |
| Gợi ý video | RecSys riêng: RECSYS_API_URL, prefs hoặc server_config/recsys_url, có kiểm tra health/fallback | Không được sửa chỉ nhờ VIFARM_API_URL; không tự reverse cổng khác khi chưa xác minh endpoint |
| Upload media / thời tiết / xử lý bản quyền | Cloudinary HTTPS / Open-Meteo HTTPS / worker độc lập | Không dùng endpoint checkout 8081 cho upload/thời tiết; không chạy worker trong nhiệm vụ này |

Các nhánh transaction local trong repository chỉ dành cho test cô lập; đường chạy ứng dụng bình thường tiếp tục dùng API cho tạo đơn và chuyển trạng thái.

## 6. Kết quả kiểm thử và giới hạn bằng chứng

| Hạng mục | Kết quả thực chạy | Bằng chứng |
|---|---|---|
| Flutter unit/widget liên quan | **103/103 đạt**, một lượt cuối, không cộng trùng lượt chạy trước | `.tooling/checkout-repair/flutter-final-test.log` |
| Dart define USB thực sự truyền vào resolver khi biên dịch test | **4/4 đạt**; trùng phạm vi một file trong bộ 103, không cộng thêm thành 107 | `usb-defines-test.log` |
| Node API logic/HTTP/transaction doubles | **89/89 đạt**; không gọi Firebase thật | `backend-test-final.log` |
| Firebase Rules Emulator | **13 assertion đạt** cho schema V1/V2, owner/outsider/guest, invalid scopes/fee, chống ghi đè V2 | `shipping-rules.log`, project `demo-vifarm-usb-shipping`, cổng 8217 |
| Analyzer toàn Flutter | Không error/warning; còn **325 info**. Lệnh mặc định exit 1; `--no-fatal-infos` exit 0 | `flutter-analyze.log`, `flutter-analyze-final.log` |
| Flutter Web Debug build | Đạt, output riêng, không ghi vào build/web của phiên đang chạy | `web-build-final.log`; output `.tooling/checkout-repair/web-build` |
| Build Web lần đầu | Thất bại do shader compiler không ghi được đường dẫn output tương đối; đã thử lại đường dẫn tuyệt đối và đạt | `web-build.log` giữ lại để đối chiếu |
| API live /health và /ready | ok/ready true; đúng runtime V1 đã biết; Outbox OFF | `prepare_android_usb.ps1 -HostOnly` |
| Dịch vụ Web hiện có | HTTP qua 127.0.0.1:63686/61208 và Admin3000 trả 200; không restart/reload | Chỉ kiểm tra tài nguyên HTTP, không phải nghiệm thu nghiệp vụ trình duyệt |
| Điện thoại thật, ADB reverse hiện tại | Chưa xác minh từ công cụ; `adb devices -l` lỗi `Cannot mkdir '\\.android': Permission denied` | Cần chạy script trên host; không kết luận điện thoại không được kết nối |
| Giao dịch thật mới từ đặt hàng đến hoàn thành | Chưa chạy và chưa PASS | Người dùng sẽ tự nghiệm thu; không có production business writes trong nhiệm vụ |

Emulator đã dừng sau kiểm thử. Một số trường hợp Rules bị từ chối có log chạm giới hạn 1000 expressions; cấu hình hợp lệ bốn phương thức đã ghi thành công trong Emulator. Đây không phải kiểm toán toàn bộ độ phức tạp Rules hay bằng chứng Rules đã được deploy.

### Ma trận tình huống

| Tình huống | Bằng chứng hiện có | Cần làm trên điện thoại |
|---|---|---|
| Cùng tỉnh Lâm Đồng | V1/V2 unit + API fixture | Kiểm tra đúng gian hàng thật và phí đang cấu hình |
| Hải Phòng, seller Lâm Đồng | V2 standard toàn quốc được; express/tự giao chỉ Lâm Đồng bị chặn | V1 hiện tại vẫn theo danh sách chung, không tự mở rộng |
| Khác tỉnh được hỗ trợ rõ ràng | V2 fixture Khánh Hòa và self delivery; Dart/Node cùng bộ quy tắc | Chỉ nghiệm thu sau rollout V2/chủ seller xác nhận khu vực |
| Standard toàn quốc / giao nhanh / tự giao | Test phạm vi riêng, phí riêng; wildcard nội vùng bị chặn V2 | Không bật bằng cách sửa dữ liệu trực tiếp |
| Nhận tại vườn | Unit/API lifecycle + địa chỉ nhận bắt buộc | Kiểm tra số điện thoại liên hệ và nhánh bàn giao thực tế |
| Thiếu địa chỉ | Validator và V2 API từ chối, không tạo đơn | Thử form trên điện thoại, không gửi địa chỉ thiếu |
| Đổi địa chỉ/phương thức | Widget xóa quote, xóa lựa chọn phương thức khi đổi địa chỉ, không dùng lại quote cũ | Kiểm tra dropdown/scroll/bàn phím thực tế |
| Nhiều sản phẩm cùng seller | API fixture một lần phí cho nhóm | Chọn đúng sản phẩm/quy cách trong giỏ thật |
| Nhiều seller | API fixture kiểm tra toàn bộ trước ghi; một seller không hợp lệ thì không ghi đơn nào | Chỉ tạo đơn khi sẵn sàng nghiệm thu giao dịch thật |
| Thiếu API / mất kết nối / timeout | Resolver + HTTP mock, hướng dẫn retry; không phát sinh dữ liệu thật | Ngắt/kết nối USB và kiểm tra thông báo, tránh đổi request sau kết quả chưa rõ |
| Quote hết hạn 120000ms / giá, tồn kho, phí thay đổi | API rejects trước stock writes; widget bỏ quote cũ | Kiểm tra thông báo rồi tính giá lại |
| Nhấn hai lần / retry | API concurrent fixture một đơn, một lần trừ kho; UI busy guard | Xác nhận một mã đơn trên cả hai tài khoản |
| Giao thất bại, giao lại, hủy/trả, hoàn kho | Transaction/lifecycle tests, kiểm tra quyền và hoàn kho một lần | Không chuyển trạng thái đơn cũ để lấy bằng chứng |
| Web so với Android | Chung resolver/checkout/shipping source, Web build và widget tests | Chưa có bằng chứng end-to-end trên Android thật |

## 7. Checklist nghiệm thu giao dịch mới

Các bước **Kiểm tra tổng tiền** trở đi có thể ghi dữ liệu: preview lưu checkout quote kỹ thuật; Đặt hàng tạo đơn/giữ tồn kho; trạng thái tiếp theo thay đổi đơn. Chỉ người dùng trực tiếp thực hiện theo mục đích nghiệm thu đã nêu; phân biệt với giao dịch thương mại.

| Bước | Vai trò / màn hình | Nút hoặc thao tác | Kỳ vọng |
|---|---|---|---|
| 1 | Seller — quản lý sản phẩm | Tự đăng sản phẩm mới bằng dữ liệu/ảnh hợp lệ; đáp ứng trạng thái bán/kiểm duyệt hiện có | Không dùng sản phẩm cũ thay kiểm thử tạo mới |
| 2 | Buyer — Chợ nông sản | Tìm đúng sản phẩm mới, chọn quy cách/số lượng, thêm giỏ | Đúng giá/đơn vị/tồn kho |
| 3 | Buyer — Giỏ hàng `/cart` | Chọn sản phẩm cần đặt, mở xác nhận `/checkout` | Các dòng và nhóm seller đúng |
| 4 | Buyer — Xác nhận đặt hàng | **Thêm / thay đổi địa chỉ** | Hiện đúng thông tin; lựa chọn phương thức và quote cũ bị xóa |
| 5 | Buyer — từng nhóm seller | **Chọn phương thức giao hàng** | Chỉ phương thức hợp lệ, phí do seller cấu hình; nếu Hải Phòng chưa phục vụ thì dừng đúng lý do |
| 6 | Buyer | **Kiểm tra tổng tiền** | API trả tổng tiền thật, bản tính giá 2 phút; không còn lỗi thiếu endpoint |
| 7 | Buyer | **Đặt hàng (…)** một lần | Tạo đơn mới, lưu mã đơn, thông tin và tổng tiền chính xác |
| 8 | Seller Chrome — `/seller/orders` | **Đơn bán** → mở đúng mã đơn → **Xác nhận đơn hàng** | confirmed; không xử lý đơn có sẵn khác |
| 9 | Seller | **Chuẩn bị hàng** | preparing |
| 10 | Seller — giao tận nơi | **Bắt đầu giao hàng** | shipping; buyer thấy cùng trạng thái |
| 11 | Seller | **Xác nhận đã giao hàng** chỉ khi đã giao/bàn giao trong kịch bản nghiệm thu hợp lệ | delivered, chờ buyer |
| 12 | Buyer — `/orders` → đúng mã đơn | **Tôi đã nhận hàng**, xác nhận theo hộp thoại | completed; seller không có quyền thực hiện thay |
| 13 | Cả hai tài khoản | Xem timeline và tải lại/mở lại đúng đơn | Mã đơn/giá/quy cách/số lượng/trạng thái giữ nguyên, không trừ kho thêm |

Nhánh pickup: sau **Chuẩn bị hàng** → **Sẵn sàng nhận tại vườn** → **Xác nhận đã bàn giao tại vườn** → buyer **Tôi đã nhận hàng**. Không qua shipping.

Nhánh giao lỗi: seller **Giao không thành công** → **Giao lại đơn hàng**; hủy/trả chỉ dùng khi đúng trạng thái và quyết định nghiệp vụ. Chưa thao tác các nhánh này trên giao dịch thật.

## 8. File đã thay đổi

Đường dẫn dưới đây tính từ workspace; không có commit/push.

- `apps/mobile-flutter/.run/ViFarm Android USB.run.xml`, `.idea/workspace.xml`: Run Configuration/selection USB.
- `apps/mobile-flutter/lib/core/config/application_api_configuration.dart` (mới), `lib/core/services/application_api.dart`, `lib/main.dart`: resolver, chẩn đoán, thông báo lỗi.
- `apps/mobile-flutter/lib/features/delivery/models/shipping_configuration.dart`, `shipping_method_model.dart`, `shipping_region.dart` (mới): schema V1/V2 và đối chiếu tỉnh.
- `apps/mobile-flutter/lib/features/delivery/layouts/shipping_settings_screen.dart`, `repositories/delivery_repository.dart`: editor có gate và bảo vệ cấu hình V2.
- `apps/mobile-flutter/lib/features/orders/layouts/checkout_screen.dart`: invalidation, khóa thay lựa chọn khi submitting, thông báo vùng/quote.
- `scripts/prepare_android_usb.ps1`: host/config/USB preflight, HostOnly, lựa chọn serial, runtime V1 tương thích và gate RequireLatestApi.
- `services/application-api/shipping.cjs` (mới), `service.cjs`, `server.cjs`, `runtime.cjs`: kiểm tra vùng V2, capability theo contract, đưa module mới vào revision.
- `firebase/firestore.rules`, `firestore.rules`, `firestore.production-candidate.rules`: source Rules đồng bộ; không deploy, không sửa `firestore.published.rules`.
- `test-fixtures/shipping-regions.json`; Flutter tests `android_usb_api_configuration_test.dart`, `shipping_coverage_test.dart`, `checkout_refresh_test.dart`, `store_api_errors_test.dart`; backend tests `checkout-money.test.cjs`, `http.test.cjs`, `shipping.test.cjs`, `shipping-rules-emulator.cjs`; backend `package.json` thêm shipping test.

## 9. Những gì còn cần xác minh

1. Người dùng chọn USB configuration và Stop/Run trên Android Studio thật; đối chiếu dòng diagnostic trong Run console.
2. Host nhận serial đúng, reverse đúng và điện thoại mở được health; môi trường công cụ chưa thực hiện được do quyền ADB.
3. Đọc danh sách tỉnh/phí của chính gian hàng trong giỏ để kết luận chính xác dữ liệu Hải Phòng; không tự sửa dữ liệu.
4. Tạo và hoàn thành giao dịch nghiệm thu mới bằng hai tài khoản theo checklist; chưa có kết quả end-to-end Android.
5. Kiểm tra bàn phím, cuộn, dropdown, lifecycle/background và mất mạng trên điện thoại thật. Web build không thay thế các kiểm tra này.
6. Vận chuyển V2 cần duyệt rollout API/Rules trước khi bật; hiện chưa có thay đổi hành vi khu vực/giá trên production.

Không cần restart API hoặc các phiên Web để xử lý cấu hình P0. Nếu console vẫn `source=unset` sau khi chọn cấu hình đúng, cần đối chiếu configuration thực sự được Android Studio chạy; không thể sửa bằng thay địa chỉ người nhận.
