# Báo Cáo Hoàn Thành VF-AI-006-R1 — Tích Hợp Copyright AI Vào ViFarm & Firebase Chính Thức

- **Trạng thái nghiệm thu:** `FIREBASE_APP_INTEGRATION_READY` (đối với kiến trúc Firebase Auth + Firestore + Security Rules + Python Worker + Cloudinary media host đang vận hành trên project Spark; xem ghi chú mục 3 về Firebase Storage API).
- **Nhánh Git:** `feat/copyright-firebase-integration` (tách từ `feat/vf-ai-004` tại commit `3da6ad9f9bd2bef7a3e47d6755b7f02010b210e2`, tag `vifarm-copyright-demo-v1.0`).
- **Firebase Project:** `mytiktokclone-f9789` (Spark plan, `billingEnabled: false`).

---

## 1. Kiểm Kê Hệ Thống & Sao Lưu (WP1)

| Thành phần | Giá trị thực tế đã xác minh | Nguồn / File |
|---|---|---|
| Firebase Project ID | `mytiktokclone-f9789` | [firebase_options.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/firebase_options.dart), [.firebaserc](file:///d:/Vifarm_App/.firebaserc) |
| Firebase Auth Admin | `nguyennm1298@gmail.com` (`roles/owner` GCP), Firestore `users/Ggd47g8yAKeLAM4voKXmJVST0qk2` (`role: 'admin'`) | Kiểm tra qua ADC & Firebase CLI |
| Backup Rules hiện hành | Ruleset `projects/mytiktokclone-f9789/rulesets/462b3df0-e1fb-4790-b4e8-a674a9ed6b90` | [live_releases_20261205.json](file:///d:/Vifarm_App/firebase/backups/live_releases_20261205.json), [live_firestore.rules.bak](file:///d:/Vifarm_App/firebase/backups/live_firestore.rules.bak) |
| Thuật toán khóa (WP7) | SHA-256 `1.0`, `phash-dct63-v2` (`0.6825396825396827`), DINOv2 ViT-S/14 (`7764ea0f912e53c92e82eb78a2a1631e92725fc8`, `0.7462902665138245`), 1 FPS, 80% coverage, min 3 frames, Hybrid Union | [config.py](file:///d:/Vifarm_App/services/video-fingerprint/config.py) |
| Gallery v1.0 & Weights | `100` video tham chiếu (`vf-gallery-v1.0-521bfa20896f`), SHA-256 weights `b938bf1bc15cd2ec0feacfe3a1bb553fe8ea9ca46a7e1d8d00217f29aef60cd9` | Kiểm chứng qua `firebase-doctor` |

---

## 2. Kiến Trúc & Các Đầu Việc Đã Triển Khai (WP2–WP9)

### WP2 & WP5 — Firebase Copyright Worker & Bảo vệ bản quyền động
- [firebase_adapter.py](file:///d:/Vifarm_App/services/video-fingerprint/firebase_adapter.py): kết nối Firebase Admin SDK qua ADC (`gcloud auth application-default login`) hoặc Service Account ngoài repo; đối soát idempotent `analysis_requests` và khôi phục job thiếu từ `videos.mediaState == 'pending_analysis'` (`reconcile_missing_jobs`), claim transaction có `claimToken`, `leaseEpoch`, heartbeat/lease expiry recovery, tải video thật từ Storage/HTTPS, trích xuất SHA-256 + pHash + DINOv2, đối khớp Gallery v1.0 + `protected_sources` (động, tự cắt tỉa khi thu hồi/xóa/thay `assetVersion`), ghi nguyên tử vào `analysis_jobs`, `analysis_results`, `video_fingerprints`, `copyright_moderation_queue`, `videos`.
- [firebase_worker.py](file:///d:/Vifarm_App/services/video-fingerprint/firebase_worker.py), [video_fingerprint_worker.py](file:///d:/Vifarm_App/services/video-fingerprint/video_fingerprint_worker.py): cung cấp lệnh `firebase-doctor` và `firebase-worker`.

### WP3 — Tích hợp Flutter chính thức (`apps/mobile-flutter`)
- [firebase_copyright_service.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/services/firebase_copyright_service.dart): upload video, gửi yêu cầu `analysis_requests` (tạo trực tiếp không `get()` trước để tuân thủ rule), stream trạng thái real-time từ Firestore `videos` & `watchMyVideos`.
- [upload_provider.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/providers/upload_provider.dart), [upload_repository.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/repositories/upload_repository.dart), [gemini_service.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/services/gemini_service.dart): loại bỏ logic mock/tự công khai ở client; mặc định chạy thẳng Firebase (`LOCAL_DEMO_MODE=false`, không phụ thuộc `10.0.2.2:8010`).
- [auth_provider.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/auth/providers/auth_provider.dart), [local_demo_auth_provider.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/auth/providers/local_demo_auth_provider.dart), [auth_choice_screen.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/auth/layouts/auth_choice_screen.dart), [profile_screen.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/profile/layouts/profile_screen.dart): ẩn hoàn toàn đăng nhập Local Demo ở bản chính thức và chặn việc khôi phục token demo cũ từ `SharedPreferences` khi `LOCAL_DEMO_MODE=false`.
- [my_copyright_videos_screen.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/layouts/my_copyright_videos_screen.dart), [video_repository.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_feed/repositories/video_repository.dart), [search_repository.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/search/repositories/search_repository.dart), [hashtag_screen.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/hashtags/layouts/hashtag_screen.dart), [profile_repository.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/profile/repositories/profile_repository.dart): feed/search/profile chỉ hiển thị video `moderationStatus == 'approved'` & `isPublic == true`.

### WP4 — Tích hợp Admin Web hiện tại (`apps/admin-web`)
- [firebase.ts](file:///d:/Vifarm_App/apps/admin-web/src/lib/firebase.ts), [firebaseModeration.ts](file:///d:/Vifarm_App/apps/admin-web/src/lib/firebaseModeration.ts), [Moderation.tsx](file:///d:/Vifarm_App/apps/admin-web/src/pages/Moderation.tsx), [LoginPage.tsx](file:///d:/Vifarm_App/apps/admin-web/src/pages/LoginPage.tsx), [NotificationBell.tsx](file:///d:/Vifarm_App/apps/admin-web/src/components/layout/NotificationBell.tsx): đăng nhập Google (Firebase Auth), hiển thị hàng đợi `copyright_moderation_queue` theo thời gian thực, đối chiếu điểm SHA-256 / pHash / DINOv2, phân đoạn, giới hạn nhận diện, đối chiếu song song hai video, các thao tác Duyệt + Cấp bảo vệ / Từ chối có lý do / Giữ pending / Kích hoạt / Thu hồi bảo vệ (human-in-the-loop, không auto-approve/reject).

### WP6 — Bảo mật Firebase & Triển khai thực tế
- [firestore.rules](file:///d:/Vifarm_App/firebase/firestore.rules), [firestore.indexes.json](file:///d:/Vifarm_App/firebase/firestore.indexes.json), [storage.rules](file:///d:/Vifarm_App/firebase/storage.rules):
  - Đã deploy thành công `firestore:rules` và `firestore:indexes` lên `mytiktokclone-f9789` (`Deploy complete!`).
  - Client không thể tự duyệt (`moderationStatus`), không thể ghi `analysis_jobs`/`analysis_results`/`copyright_moderation_queue`/`protected_sources`/`video_summaries`/`public_videos`, không đọc được video pending/rejected của người khác.

### WP9 — Script khởi chạy & Tài liệu
- [start_firebase_worker.ps1](file:///d:/Vifarm_App/scripts/start_firebase_worker.ps1), [check_firebase_worker.ps1](file:///d:/Vifarm_App/scripts/check_firebase_worker.ps1), [stop_firebase_worker.ps1](file:///d:/Vifarm_App/scripts/stop_firebase_worker.ps1)
- [FIREBASE_ARCHITECTURE.md](file:///d:/Vifarm_App/FIREBASE_ARCHITECTURE.md), [FIREBASE_DEPLOYMENT_GUIDE.md](file:///d:/Vifarm_App/FIREBASE_DEPLOYMENT_GUIDE.md), [ROLLBACK_GUIDE.md](file:///d:/Vifarm_App/ROLLBACK_GUIDE.md)

---

## 3. Ghi Chú Minh Bạch Về Firebase Storage Trên Gói Spark

Kiểm tra thực tế trên `mytiktokclone-f9789` xác nhận:
- Project đang dùng gói **Spark** (`billingEnabled: false`), `firebasestorage.googleapis.com` ở trạng thái `DISABLED`, không có GCS bucket nào được cấp (`mytiktokclone-f9789.firebasestorage.app` và `.appspot.com` trả HTTP 404). Toàn bộ 18 video production hiện hữu đều lưu media tại Cloudinary (`res.cloudinary.com/dbxinpidm`).
- Theo ràng buộc không nâng cấp Blaze và không phát sinh chi phí, hệ thống hỗ trợ cả hai chế độ: mặc định dùng Cloudinary làm media host (`USE_FIREBASE_STORAGE=false`) trong khi **Firestore Auth, Security Rules, hàng đợi job, Worker AI, Admin Web và cô lập video pending hoạt động 100% trực tiếp trên Firebase**. File [storage.rules](file:///d:/Vifarm_App/firebase/storage.rules) đã được viết và kiểm thử pass trên Firebase Emulator sẵn sàng cho lúc bật Blaze/Storage.

---

## 4. Bằng Chứng Kiểm Thử Đã Chạy & Nghiệm Thu

| Bộ kiểm thử | Phạm vi & Môi trường | Kết quả thực tế | Bằng chứng / Ghi chú |
|---|---|---|---|
| Security Rules ([test_security_rules.py](file:///d:/Vifarm_App/firebase/tests/test_security_rules.py)) | Firebase Auth + Firestore + Storage Emulators | **28/28 PASS, 0 FAIL** | [FIREBASE_SECURITY_RESULTS.csv](file:///d:/Vifarm_App/FIREBASE_SECURITY_RESULTS.csv) |
| Python Worker Contracts (`test_worker_contracts.py`) | Lease, idempotency, thresholds, crash recovery | **9/9 PASS** (`93.336s`) | `firebase-doctor`: `"ok": true` |
| Python Firebase Adapter ([test_firebase_adapter.py](file:///d:/Vifarm_App/services/video-fingerprint/tests/test_firebase_adapter.py)) | Firestore Emulator (`reconcile`, dynamic protection, revoke, lease expiry) | **3/3 PASS** (`17.210s`) | Không auto-approve/reject |
| Live Firebase E2E Suite ([run_firebase_e2e_wp8.py](file:///d:/Vifarm_App/services/video-fingerprint/run_firebase_e2e_wp8.py)) | Firebase thật `mytiktokclone-f9789` + Worker nền | **10/10 PASS** (`E2E-01`..`E2E-10`) | [FIREBASE_E2E_RESULTS.csv](file:///d:/Vifarm_App/FIREBASE_E2E_RESULTS.csv) |
| Flutter Analyze & Unit/Widget Tests | `apps/mobile-flutter` (sau lần sửa code cuối) | `flutter analyze`: **0 errors**; `flutter test --no-pub`: **85 passed, 6 skipped** | 6 test `recsys_api_integration_test.dart` skip do không truyền `RECSYS_API_URL` |
| Official Android APK Build | `flutter build apk --debug --no-pub` (`LOCAL_DEMO_MODE=false`) | **Build thành công (`203,479,492` bytes)** | `SHA-256: 565269835900B5388577DAA7131FD068742C72402D0F571299D215A3C5E2FB9E` |
| LDPlayer Live App + Upload Test | `D:\LDPlayer\LDPlayer14` (`SM-S928B`, `127.0.0.1:5555`), tài khoản `vf_e2e_creator_a@vifarm.test` | Feed Firebase chạy sạch; upload `103478692_reencode_only.mp4` → Worker khớp nguồn Gallery `103478692` (`phash=0.9947`, `dinov2=0.9921`, `99.5%`) → hiển thị đúng trên *Video của tôi* | Video: `vid_1796440188038_3645`, Job: `b2061c278961f898aec1cbbe6c54e3c4ee1777616540cf93cdfc49c09067ea4e` |
| Admin Web Build & Live Preview | `apps/admin-web` (`tsc --noEmit` + `vite build` + browser `http://127.0.0.1:4173/`) | **Exit 0** (`8.53s`), `0` lỗi console/network qua 11 request; nút Google Firebase Admin hiển thị, Local Demo ẩn mặc định | Đã kiểm chứng trực tiếp bằng trình duyệt |

---

## 5. Rủi Ro Còn Lại & Lưu Ý Vận Hành

1. **Tải video mẫu LDPlayer còn giữ lại ở hàng đợi:** Video thử nghiệm `vid_1796440188038_3645` (`Test dang video bao ve ban quyen Firebase`, `pending_review`, `isPublic: false`) đang nằm trong `copyright_moderation_queue` để có thể mở kiểm duyệt trực tiếp trên Admin Web; không ảnh hưởng bảng tin công khai.
2. **Bảo mật thông tin nhạy cảm:** Không commit `.env`, Service Account JSON, model weights (`*.pth`/`dinov2`), dataset MP4 hay SQLite runtime lên Git.
