# ViFarm Flutter

Ứng dụng video nông nghiệp ViFarm, hỗ trợ QA trên Web, Android và iOS.

## Chạy cục bộ

### Chạy thống nhất cho cả nhóm

Mở thư mục `apps/mobile-flutter` trong Android Studio. Các cấu hình chia sẻ nằm trong `.run/` và đều dùng `lib/main.dart`:

Bạn không bắt buộc chọn một cấu hình riêng: mở `lib/main.dart`, chọn Chrome hoặc thiết bị Android trên thanh công cụ rồi nhấn **Run**. Trong debug, `ApplicationApi` tự chọn `http://127.0.0.1:8081` cho Web và `http://10.0.2.2:8081` cho Android. `VIFARM_API_URL` chỉ cần khi muốn ghi đè endpoint.

- `ViFarm Chrome`: API `127.0.0.1:8081`, Flutter Web `127.0.0.1:8082`.
- `ViFarm Android Emulator`: API `10.0.2.2:8081`.
- `ViFarm Android USB`: API `127.0.0.1:8081`; trước khi Run, chạy `adb reverse tcp:8081 tcp:8081`.
- `ViFarm QA Chrome`: chỉ dùng project Emulator `demo-vifarm-recovery`, không dùng dữ liệu production.

Cloudinary values in the run configurations are public unsigned upload settings. Do not add API key, API secret, ADC files or tokens to the repository. Team-specific values belong in a local environment file copied from `.env.example`; the file is ignored and must remain private.

Start the API from a repository terminal. The launcher refuses mixed Emulator/production variables, checks `/health`, `/ready`, exact CORS origins, and never stops an unowned process:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\start_vifarm_host.ps1 -ApiPort 8081 -ApiOnly
Invoke-RestMethod http://127.0.0.1:8081/health
Invoke-RestMethod http://127.0.0.1:8081/ready
```

Run the Admin Web separately when needed:

```powershell
npm.cmd --prefix apps/admin-web run dev -- --host 127.0.0.1 --strictPort
```

If `/health` or `/ready` fails, fix the API first; the Flutter run configuration does not silently substitute another backend.

The copyright worker is a separate, optional host process. Do not start its daemon for normal app development. To process one explicitly approved job, set the model directory and run the scoped launcher; it refuses a missing checkpoint and never reconciles other jobs:

```powershell
$env:VF_MODEL_DIR = '<local-approved-model-directory>'
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\run_firebase_worker_target.ps1 `
  -JobId '<approved-64-hex-job-id>'
```

The model path is intentionally a local environment value. Do not commit checkpoints, ADC files or service credentials. `scripts/check_firebase_worker.ps1` reports `BLOCKED` when the model path or worker dependencies are unavailable.

```bash
flutter pub get
flutter run --no-pub --target lib/main.dart -d chrome --web-hostname=127.0.0.1 --web-port=8082 --dart-define=VIFARM_API_URL=http://127.0.0.1:8081 --dart-define=ALLOW_LOCAL_API=true
flutter run -d <android-device-id>
```

Sau khi chạy lệnh Web, mở `http://localhost:8082` bằng Chrome. Trong VS Code, chọn launch profile **ViFarm Flutter Web (8082)** rồi nhấn `F5` để chạy Chrome debug ở cùng port.

Để dùng trình duyệt thông thường từ VS Code, mở `http://localhost:8082` bằng Chrome/Edge sau khi server đã khởi động.

Launcher chính thức `scripts/run_vifarm.ps1 -Target chrome` kiểm tra API/CORS và giữ cố định port `8082`.

Để build kiểm tra:

```bash
flutter test
flutter analyze
flutter build web
flutter build apk --debug
```

## Hành vi theo nền tảng

- **Web:** giao diện mobile-first, tối đa 600 px; chọn video từ máy và upload avatar/video được hỗ trợ. Browser không hiển thị nút quay camera.
- **Android/iOS:** có thể chọn video từ thư viện hoặc quay video bằng camera; app chỉ hỗ trợ màn hình dọc.
- Video được upload lên Cloudinary; avatar được lưu trong Firebase Storage.

## Firebase và Google Sign-In

Ứng dụng dùng Firebase project `mytiktokclone-f9789`. Các giá trị Firebase trong source chỉ phục vụ nhận diện app; trước khi QA Google Sign-In, người quản trị project phải hoàn tất các cấu hình sau:

1. Firebase Authentication: bật Email/Password và Google.
2. Google Cloud OAuth: thêm SHA-1 và SHA-256 của app Android `com.example.toptop_flutter`; sau đó tải lại `android/app/google-services.json`.
3. Firebase: đăng ký iOS bundle ID `com.example.toptopFlutter`, tải `GoogleService-Info.plist` và thêm vào target `Runner` trong Xcode. URL scheme và `GIDClientID` hiện được lấy từ iOS client đã có trong `firebase_options.dart`.
4. Firebase Authentication: thêm domain triển khai Web vào **Authorized domains**. Web dùng Firebase `signInWithPopup`; nếu Google báo **Authorization Error**, mở Google Cloud Console → Credentials → OAuth 2.0 Web client của Firebase và thêm chính xác origin đang chạy (ví dụ `http://localhost:8082` hoặc domain HTTPS production) vào **Authorized JavaScript origins**.

## Checklist QA

- Email/password và Google Sign-In trên Chrome, Android thật và iPhone thật.
- Từ chối/cho phép quyền camera, micro và thư viện trên mobile.
- Hủy chọn media, chọn tệp không hợp lệ hoặc lớn hơn 100 MB, upload avatar và video, xem preview rồi phát lại trong feed.
- Kiểm tra mất mạng và thử lại upload; app phải hiển thị lỗi tiếng Việt, không crash.
