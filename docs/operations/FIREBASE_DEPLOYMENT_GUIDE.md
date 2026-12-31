# Hướng Dẫn Triển Khai & Vận Hành Firebase (`FIREBASE_DEPLOYMENT_GUIDE.md`)

> Tài liệu hướng dẫn khởi chạy hệ thống ViFarm Copyright AI kết nối trực tiếp tới Firebase Project `mytiktokclone-f9789` (không dùng Local Demo Mode).

---

## 1. Yêu cầu môi trường trên máy chạy Worker (Laptop)

1. **Python Virtual Environment:**
   - Đường dẫn mặc định: `D:\ViFarm-Research\VF-AI-001\.venv\Scripts\python.exe` (Python `3.12.15`, có `torch`, `cv2`, `numpy`, `pillow`, `firebase-admin`, `requests`).
   - Hoặc cài mới từ [requirements.txt](file:///d:/Vifarm_App/services/video-fingerprint/requirements.txt):
     ```powershell
     pip install -r D:\Vifarm_App\services\video-fingerprint\requirements.txt
     ```
2. **Trọng số DINOv2 ViT-S/14 & Kho Gallery v1.0:**
   - Trọng số: `D:\ViFarm-Research\vf-data-006\models\checkpoints\dinov2_vits14_pretrain.pth` (SHA-256 `b938bf1bc15cd2ec0feacfe3a1bb553fe8ea9ca46a7e1d8d00217f29aef60cd9`).
   - Gallery v1.0 (100 nguồn): `D:\Vifarm_App\services\video-fingerprint\runtime\coordinator.db` (`vf-gallery-v1.0-521bfa20896f`). Nếu chưa có, chạy:
     ```powershell
     D:\ViFarm-Research\VF-AI-001\.venv\Scripts\python.exe D:\Vifarm_App\services\video-fingerprint\video_fingerprint_worker.py index-gallery
     ```
3. **Thông tin xác thực Firebase (lưu ngoài repository):**
   - **Cách 1 (Khuyến nghị — ADC):** Đăng nhập Google Cloud CLI và cấp ADC:
     ```powershell
     gcloud auth application-default login
     gcloud config set project mytiktokclone-f9789
     ```
   - **Cách 2 (Service Account JSON):** Đặt file JSON ngoài repo (ví dụ `C:\Secrets\mytiktokclone-adminsdk.json`) và đặt biến môi trường `GOOGLE_APPLICATION_CREDENTIALS` hoặc `VF_FIREBASE_CREDENTIALS` (hoặc truyền `-CredentialsPath`).
   - Tuyệt đối không commit file key vào GitHub.

---

## 2. Triển khai Firestore Rules & Indexes

```powershell
# Sao lưu trước khi deploy (đã có bản sao tại firebase/backups/)
npx firebase-tools login
npx firebase-tools use mytiktokclone-f9789
npx firebase-tools deploy --only firestore:rules,firestore:indexes
```

*(Lưu ý: Nếu dự án được nâng cấp lên Blaze và bật `firebasestorage.googleapis.com`, deploy thêm `npx firebase-tools deploy --only storage` với [storage.rules](file:///d:/Vifarm_App/firebase/storage.rules).)*

---

## 3. Khởi chạy Copyright Worker (3 lệnh đơn giản)

```powershell
# 1. Khởi chạy Worker nền (tự kiểm tra project, ADC/key, SHA-256 weights, Gallery v1.0 & kết nối Firestore)
powershell -ExecutionPolicy Bypass -File D:\Vifarm_App\scripts\start_firebase_worker.ps1

# 2. Kiểm tra trạng thái & sức khỏe Worker
powershell -ExecutionPolicy Bypass -File D:\Vifarm_App\scripts\check_firebase_worker.ps1 -RunDoctor

# 3. Tắt Worker an toàn
powershell -ExecutionPolicy Bypass -File D:\Vifarm_App\scripts\stop_firebase_worker.ps1
```

---

## 4. Chạy Admin Web & Ứng dụng Flutter

1. **Admin Web (`apps/admin-web/`):**
   - Cấu hình `apps/admin-web/.env` (gitignored, tham khảo `apps/admin-web/.env.example`) với thông số Web App của `mytiktokclone-f9789`.
   - Build & chạy:
     ```powershell
     cd D:\Vifarm_App\apps\admin-web
     npm run build
     npm run preview -- --port 3000
     ```
   - Đăng nhập bằng tài khoản Google có `users/{uid}.role` là `'admin'` hoặc `'moderator'` trên Firestore.
2. **Flutter App (`apps/mobile-flutter/`):**
   - Build APK mặc định (không cần `LOCAL_DEMO_MODE=true`, không dùng `10.0.2.2:8010`):
     ```powershell
     cd D:\Vifarm_App\apps\mobile-flutter
     D:\Tools\flutter\bin\flutter.bat build apk --debug --no-pub
     ```
   - Cài APK lên điện thoại hoặc emulator, bật Worker bằng `start_firebase_worker.ps1` và sử dụng bình thường qua Firebase (hoạt động độc lập qua Internet, không cần cùng mạng LAN với Worker).
