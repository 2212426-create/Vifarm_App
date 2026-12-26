# Chạy Android thật qua USB — ViFarm Debug

Không xuất APK/AAB, không cần restart API/Web/Admin/RecSys. Script chỉ preflight
và ánh xạ cổng; không cài app hoặc ghi nghiệp vụ.

1. Android Studio → Open:
   `C:\Users\kaito\Downloads\Vifarm_App-master\Vifarm_App-master\apps\mobile-flutter`.
   Settings → Languages & Frameworks → Flutter: chọn
   `C:\Users\kaito\Downloads\Vifarm_App-master\Vifarm_App-master\.tooling\flutter`.
   Entrypoint `lib/main.dart`; Flutter3.44.5/Dart3.12.2.
2. Android SDK đã kiểm tra tại `C:\Users\kaito\AppData\Local\Android\sdk`;
   manifest offline thành công bằng JDK21. Giữ JDK/Gradle đúng dự án. Điện thoại
   cần Android7/API24 trở lên.
3. Bật Developer options → USB debugging; cắm USB có truyền dữ liệu; mở khóa và
   chấp nhận dấu vân tay RSA của đúng máy tính.
4. PowerShell **host thường**, chạy một lệnh:

```powershell
& 'C:\Users\kaito\Downloads\Vifarm_App-master\Vifarm_App-master\scripts\prepare_android_usb.ps1'
```

Script kiểm Health/Ready, project, revision source hiện tại, runtime ID,
capabilities, Outbox OFF và USB config. Chỉ chọn điện thoại USB authorized;
đọc reverse cũ, thêm8081 bằng --no-rebind nếu chưa có, rồi xác minh mapping.
Không ghi đè mapping xung đột hoặc đổi firewall/ACL/credential. Nếu nhiều máy:
thêm `-DeviceId '<serial do adb liệt kê>'`. `ANDROID_USB_READY` chỉ xác nhận
preflight/mapping, không xác nhận app đăng nhập/đặt đơn. Nếu execution policy host
chặn script, không tự hạ policy; dùng lệnh trực tiếp bên dưới với quyền hiện có.

Các lệnh chẩn đoán đúng đường dẫn dự án:

```powershell
Set-Location 'C:\Users\kaito\Downloads\Vifarm_App-master\Vifarm_App-master\apps\mobile-flutter'
& '..\..\.tooling\flutter\bin\flutter.bat' doctor -v
& "$env:LOCALAPPDATA\Android\sdk\platform-tools\adb.exe" devices -l
& '..\..\.tooling\flutter\bin\flutter.bat' devices
```

Nếu không chạy script được, xác nhận Health/Ready/revision/Outbox trước rồi kiểm
mapping. Runtime đang được bàn giao là `0b6f26f653284dff9b3328ab3766ce30`, revision
`b743f32bcdc432e4219f3a0dd43ca3fcf8ed8ece2381887b0820400dacea5000`, Outbox false.
Nếu khác, kiểm tra nguyên nhân, không tự restart. Với **một** điện thoại USB:

```powershell
Invoke-RestMethod 'http://127.0.0.1:8081/health'
Invoke-RestMethod 'http://127.0.0.1:8081/ready'
& "$env:LOCALAPPDATA\Android\sdk\platform-tools\adb.exe" -d reverse --list
# Chỉ thêm khi chưa có mapping8081; --no-rebind không ghi đè mapping đang có.
& "$env:LOCALAPPDATA\Android\sdk\platform-tools\adb.exe" -d reverse --no-rebind tcp:8081 tcp:8081
& "$env:LOCALAPPDATA\Android\sdk\platform-tools\adb.exe" -d reverse --list
```

Rút/cắm USB hoặc khởi động lại phone có thể mất mapping; chạy lại preflight.
Không dùng reverse --remove-all, adb kill-server hoặc đổi cổng các dịch vụ ổn định.

5. Trên trình duyệt **điện thoại** mở `http://127.0.0.1:8081/health` và `/ready`;
   xác nhận đúng runtime/ready. Bước này kiểm đường USB, chưa thay việc app gọi API.
6. Android Studio → Run configuration **ViFarm Android USB** → đúng điện thoại
   → Run/Debug. Không chọn Build APK hoặc Generate Signed Bundle. Cấu hình có sẵn:

```text
lib/main.dart
--no-pub --dart-define-from-file=config/local-android-usb.json --route=/notifications
```

Màn đầu `/notifications` tránh tự phát video; sau đăng nhập mở Cá nhân/Chợ.
Không dùng `config/local-android.json` cho phone: 10.0.2.2 là Android Emulator.
USB config dùng 127.0.0.1:8081, ALLOW_LOCAL_API=true, USE_FIREBASE_EMULATORS=false;
**ghi từ app sẽ vào Firebase đang sử dụng**, phải là dữ liệu được phép.
HTTP chỉ mở Debug cho localhost/127.0.0.1/10.0.2.2; Release cleartext=false.
Không hardcode LAN IP hoặc tắt bảo mật; validator hiện không nhận HTTP LAN.

7. Đăng nhập đúng tài khoản hiện có; phiên Web không tự chuyển sang phone.
   Không reset mật khẩu hoặc tạo tài khoản production để thử. Nếu Google Sign-In
   lỗi, chủ Firebase kiểm tra package `com.example.toptop_flutter` và Debug SHA
   của chính máy. File local chưa chứng minh console đủ cấu hình; không copy SHA
   package cũ hoặc tạo Firebase project mới.
8. API8081 là cổng cần reverse cho luồng mutation đã rà soát. Firebase/Cloudinary
   cần Internet. Chưa xác minh nhu cầu reverse local khác nên không tự reverse8000
   hoặc bật copyright worker; không đổi thuật toán nghiên cứu.
9. USB config đang thiếu `CLOUDINARY_CLOUD_NAME`, `CLOUDINARY_IMAGE_UPLOAD_PRESET`,
   `CLOUDINARY_VIDEO_UPLOAD_PRESET`. Chủ dịch vụ cung cấp giá trị unsigned công
   khai được phép vào cấu hình Debug phù hợp; `CLOUDINARY_UPLOAD_PRESET` là fallback
   chung nếu thực sự có. Không cần API secret. Dart-define là compile-time, đổi
   cần chạy lại app. Không upload khi chưa có cấu hình và quyền với media.
   Nhật ký/ghi chép/product văn bản không bắt buộc media.
10. Thực hiện checklist mới, không mở dữ liệu cũ thay cho tạo mới:

| Thứ tự | Thao tác trên phone | Dấu hiệu đạt |
|---|---|---|
| 1 | Login → nền/quay lại → Back | Đúng phiên, không trắng/treo/thoát bất ngờ |
| 2 | Tạo mùa vụ mới → ghi chép mới; mở bàn phím/cuộn tới Lưu | Ngày hợp lệ, nút thấy được; mở lại còn nội dung |
| 3 | Sửa; public/private; Buyer kiểm link trên Web | Không mất nội dung, không lộ dữ liệu riêng |
| 4 | Product mới với min/step/variant/lẻ; Retry | Validation rõ; không trùng intent; Admin duyệt đúng product thật |
| 5 | Picker ảnh/video; từ chối quyền/hủy/chọn lại | Không crash/loading vô hạn; không lưu giữa upload |
| 6 | Video đủ pipeline/duyệt → play/audio/đổi/background → chọn từng product | Đúng product, lifecycle tốt, không bỏ điều kiện public |
| 7 | Buyer tạo đơn mới, địa chỉ/phí thật; Seller Chrome xử lý | Đúng variant/lượng/giá/phí/mã đơn; không trừ tồn hai lần |
| 8 | Chỉ sau giao thật: Seller đã giao → Buyer Tôi đã nhận hàng | Hai bên completed, timeline đúng actor/thời gian |
| 9 | Quote mới → xem phiên bản → chấp nhận/từ chối | Chặn stale; đơn chấp nhận cùng luồng fulfillment |
| 10 | Mất mạng/Retry/resume; Back/dialog; dark/light; GPS từ chối | Lỗi rõ, không trùng/ghi đè; có lối quay lại; không giả dữ liệu |

Chi tiết từng menu/nút, vai trò và kết quả kỹ thuật ở
[NEW_DEMO_ANDROID_CURRENT.md](NEW_DEMO_ANDROID_CURRENT.md). Việc tạo nội dung,
đặt đơn, duyệt hoặc giao nhận production do chủ nội dung/đúng vai trò quyết định;
không đánh dấu đã giao cho đơn chưa giao và không xóa dữ liệu thật để dọn demo.
Dùng cô lập cho ngoại lệ mô phỏng. Khi lỗi, lưu màn hình/thời điểm/bước tái hiện
và log đã bỏ token/thông tin riêng. ADB trong môi trường agent lỗi quyền thư mục,
toàn bộ kiểm thử thiết bị thật ở đây **chưa PASS**.
