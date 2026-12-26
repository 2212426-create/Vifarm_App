# Tạo mới nghiệp vụ và chuẩn bị Android — checkpoint 26/12/2026

Không sửa slide hoặc báo cáo toàn văn. Không ghi nghiệp vụ production. Không lấy
việc đọc bản ghi cũ thay cho nghiệm thu tạo mới. Kết quả dưới đây sẽ được cập nhật
sau sửa và kiểm tra, không gán PASS cho source chưa chạy.

## Danh sách trước sửa

| ID | Chức năng | Hiện tượng / điều kiện | Nguyên nhân và bằng chứng | Mức độ | Phương án chọn | Trạng thái |
|---|---|---|---|---|---|---|
| ND01 | Tạo sản phẩm / Retry | Nếu write đã commit nhưng ACK mất, lưu lại có thể tạo document mới | Form gửi id rỗng mỗi lần; saveProduct cấp doc() mới cho từng request | P1 rủi ro source xác nhận | Giữ creation ID theo intent, reconcile chính xác dữ liệu đã lưu, không đụng sản phẩm đã đổi | Đang sửa |
| ND02 | Số lượng / quy cách sản phẩm mới | Không thiết lập được min/step/decimal/variants từ form | EditProductScreen chỉ lấy các trường này từ originalProduct, tạo mới dùng mặc định, không có input | P1 thiếu UI của contract đã có | Bổ sung đúng model hiện tại, giữ preimage và validation, không thêm database state | Đang sửa |
| ND03 | Lưu khi đang upload ảnh | Submit không kiểm _isUploadingImage; ảnh trả về muộn có thể không nằm trong product đã lưu | _submit guard và nút save chỉ kiểm _isLoading | P1 rủi ro source | Khóa lưu khi upload đang diễn ra; xử lý lỗi picker/permission | Đang sửa |
| ND04 | Phiên Web Emulator | Hai tài khoản Auth Emulator đăng nhập được nhưng bootstrap hồ sơ bị chặn | AuthRepository Web luôn dùng REST production SessionDocumentReader, không đi theo SDK đã cấu hình emulator | P1 lỗi tái hiện trên browser cô lập | Trong Debug Emulator dùng server read từ SDK đã trỏ emulator; production Web REST giữ nguyên | Đang xác minh bản sửa |
| ND05 | Điều kiện mở form sản phẩm | needs_changes/suspended có thể lọt form dù repository từ chối lưu | UI kiểm một vài chuỗi status thay vì StoreModel.canSell | P2 lỗi nhất quán UI/source | Dùng chung canSell, không nới quyền repository | Đã sửa source |
| AND01 | USB API | Cấu hình đã có loopback Debug và adb reverse; Release chặn HTTP | config/local-android-usb.json, debug network_security_config.xml, main usesCleartextTraffic=false | Không phải lỗi source | Giữ cấu hình, hướng dẫn chọn đúng run config và thiết bị | Đã rà soát; chưa chạy điện thoại |
| AND02 | Google Sign-In Android | Package đúng nhưng google-services client của app chưa có Android OAuth type 1 | com.example.toptop_flutter chỉ có OAuth type 3 trong file local; không chứng minh console hiện tại thiếu SHA | Rủi ro vận hành | Xác minh SHA debug bằng host/Firebase khi đăng nhập thiết bị; không tự đổi project/credential | USER CHECK |
| ENV01 | ADB trong sandbox | adb version/devices abort vì Cannot mkdir '\\.android' | Doctor nhận SDK/JDK nhưng device discovery crash; ANDROID_USER_HOME/SKD_HOME task-local không khắc phục | Giới hạn môi trường | Lệnh host một lượt, không đổi quyền hoặc thư mục người dùng | BLOCKED công cụ |

Không đổi checkout/order state machine đã đúng. Không chạy quảng cáo/notification
delivery hoặc tự duyệt nội dung thật để tạo minh chứng.
