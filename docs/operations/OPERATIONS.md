# ViFarm — vận hành ứng dụng

Entry point Flutter: `apps/mobile-flutter/lib/main.dart`.

Mở `apps/mobile-flutter` trong Android Studio hoặc dùng Terminal tại thư mục đó. Giữ nguyên phiên bản SDK và dependency lockfile của dự án.

## API trên máy Windows hiện tại

Khi API đã chạy đúng revision và cấu hình thì tiếp tục sử dụng tiến trình đó. Khi thực sự cần nạp source API mới, dùng launcher từ thư mục gốc:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\start_vifarm_host.ps1 -ApiPort 8081 -ApiOnly -RestartApi -PrivateStorageProvider local -LocalPrivateStorageDir 'C:\Users\kaito\ViFarmPrivateStorage'
```

Launcher sử dụng thông tin xác thực host hiện có; các file credential không thuộc gói bàn giao. Provider local cần thư mục đã được cấp quyền riêng. Không thêm tham số bật Outbox khi chưa có quyết định vận hành riêng.

## Flutter

Các cấu hình kết nối local được launcher tạo trong `apps/mobile-flutter/config`. Chạy entry point chính với cấu hình đúng thiết bị; có thể dùng cùng `--dart-define-from-file` trong Run Configuration của Android Studio.

```powershell
flutter run -t lib/main.dart --dart-define-from-file=config/local-chrome.json -d chrome --web-port 8082
```

`config/local-android.json` sử dụng địa chỉ API dành cho Android Emulator; điện thoại thật dùng cấu hình USB bên dưới. Không tự giả định hai transport dùng chung địa chỉ loopback.

Giai đoạn Android đã được cho phép. Terminal có thể dùng launcher để nhận diện emulator/USB và chọn đúng transport, giữ nguyên SDK được Android Studio cấu hình:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\run_vifarm.ps1 -Target android -DeviceId DEVICE_ID -InitialRoute /notifications
```

`DEVICE_ID` là ID thiết bị thật từ `adb devices -l`. Chỉ định route thông báo trong giai đoạn chưa nghiệm thu media; không mở video để kiểm tra kết nối. Khi không truyền route, ứng dụng giữ hành vi khởi động bình thường.

Android Studio có cấu hình chạy Emulator và USB trong `apps/mobile-flutter/.run`, cùng dùng `lib/main.dart`. USB dùng `config/local-android-usb.json` và cần `adb -s DEVICE_ID reverse tcp:8081 tcp:8081` trước khi Run. Emulator dùng `config/local-android.json`. Chỉ debug cho phép HTTP loopback; release luôn yêu cầu HTTPS được cấu hình thực tế. Không thay chính sách cleartext của release.

Launcher vận hành không chứa nhánh Firebase Emulator. Công cụ phát triển tương ứng được bảo toàn riêng, ngoài danh sách đóng gói.

## Phạm vi bàn giao

Bản phát triển và bằng chứng kỹ thuật được giữ riêng. Manifest runtime dùng danh sách cho phép; không sao chép toàn bộ workspace, thư mục credential, cache SDK hoặc file môi trường. Artifact Flutter phát hành chỉ được thêm sau khi build và xác minh thực tế. Manifest partial không phải xác nhận hoàn tất bàn giao.
