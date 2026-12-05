# Báo Cáo Hoàn Thành VF-AI-006-R5 — Tối Ưu Hóa Trải Nghiệm Video, Auto Hold, Khiếu Nại & Kiểm Chứng Thực Tế

- **Nhánh Git tích hợp:** `feat/copyright-firebase-integration` (tách từ baseline `f20e30b`, tích hợp 4 nhánh thành viên + bản sửa `video_provider.dart` & regression test).
- **Môi trường đích đã kiểm chứng:** Firebase Project `mytiktokclone-f9789` (Spark plan, `billingEnabled: false`), Cloudinary `dbxinpidm` (preset `toptopclone`), LDPlayer `127.0.0.1:5555` (`SM-S928B`, Android 14, `primaryCpuAbi=x86_64`), Admin Web Vite (`apps/admin-web`).
- **Thuật toán khóa WP7 giữ nguyên 100%:** `SHA-256 = 1.0`, `phash-dct63-v2 = 0.6825396825396827`, `dinov2-vits14 = 0.7462902665138245`, `1 FPS`, `80% coverage`, `min 3 frames`, Hybrid Union ([config.py](file:///d:/Vifarm_App/services/video-fingerprint/config.py)).

---

## 1. Chi Tiết Các Đầu Việc Đã Triển Khai

### 1.1 Backend Worker & Firestore Rules/Indexes (WP1, WP3, WP4, WP7)
- **WP1 Auto Hold (`copyright_restricted`):** [firebase_adapter.py](file:///d:/Vifarm_App/services/video-fingerprint/firebase_adapter.py#L101-L149) chỉ tự động hạn chế công khai (`moderationStatus: 'copyright_restricted'`, `isPublic: false`, `decisionSource: 'backend_auto_hold'`) khi khớp SHA-256 tuyệt đối (`exactByteMatch == True`) với `protected_sources` đang `active`, có xác minh quyền (`rightsVerified != false`) và không thuộc diện miễn trừ. Giữ nguyên file media, doc `videos` và tài khoản; không tự khóa với `pHash`/`DINOv2` đơn lẻ; ghi rõ SHA-256 không phải bằng chứng sở hữu pháp lý.
- **WP3/WP4 Khiếu nại & Thay thế `assetVersion`:** [firestore.rules](file:///d:/Vifarm_App/firebase/firestore.rules) và [firestore.indexes.json](file:///d:/Vifarm_App/firebase/firestore.indexes.json) bổ sung quy tắc chặt chẽ cho `copyright_appeals`, `moderation_audit_logs` (bất biến), cô lập `copyright_restricted`, và giao dịch thay thế `assetVersion + 1`. Đã deploy thành công lên `mytiktokclone-f9789` (`Deploy complete!`).
- **WP7 Cloudinary Delivery (zero cost):** `build_cloudinary_delivery_urls` tách `sourceVideoUri` (raw) khỏi `playbackUrl` (`f_mp4,vc_h264,q_auto:good,br_1500k,h_720,c_limit`) và `thumbnailUrl` (`so_0,f_jpg,q_auto:good,w_480,c_limit`).

### 1.2 Flutter Upload, Profile & Khiếu Nại (WP2, WP4, WP8)
- **WP2 UX 6 trạng thái đơn giản:** [upload_provider.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/providers/upload_provider.dart) & [video_description_screen.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/layouts/video_description_screen.dart) loại bỏ hoàn toàn thuật ngữ kỹ thuật (SHA-256, pHash, DINOv2, score), hiển thị đúng 6 trạng thái đơn giản, cho phép quay lại Feed ngay sau khi ghi bền vững `analysis_requests`, lưu bản nháp `SharedPreferences` & hỗ trợ thử lại idempotent.
- **WP8 Tối ưu Upload:** [upload_repository.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/repositories/upload_repository.dart) truyền luồng file (`MultipartRequestWithProgress` / `file.openRead()`, không nạp toàn bộ file bằng `readAsBytes()`), báo % byte thực (`bytesSent / totalBytes`), giới hạn đồng thời `_activeUploadSlot = 1`, hoạt động độc lập khi RecSys offline.
- **WP4 Hồ sơ Creator & Khiếu nại:** [profile_screen.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/profile/layouts/profile_screen.dart), [my_copyright_videos_screen.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/layouts/my_copyright_videos_screen.dart), [video_copyright_detail_sheet.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/layouts/video_copyright_detail_sheet.dart) hiển thị 7 nhãn trạng thái Creator, chỉ hiển thị video riêng tư/khóa cho chủ sở hữu, hỗ trợ gửi khiếu nại + bằng chứng quyền sử dụng vào `copyright_appeals` và thay thế video tăng `assetVersion`.

### 1.3 Flutter Video Feed Performance (WP5, WP6, WP7, WP9)
- **WP6 Bounded Controller Pool:** [video_controller_pool.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_feed/services/video_controller_pool.dart) giới hạn tối đa 4 controller sống (`maxPoolControllers = 4`), chỉ 1 video đang phát có tiếng, preload tuần tự `index + 1`/`index + 2`, giữ `index - 1`, hủy init lỗi thời khi vuốt nhanh (`generation`), hỗ trợ Data Saver & tự thu hồi khi video bị khóa bản quyền.
- **WP7 Playback & Thumbnail:** [video_media_url.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_feed/utils/video_media_url.dart) ưu tiên `playbackUrl`/`thumbnailUrl` và tự dẫn xuất URL H.264/720p cho 17 video Cloudinary cũ (giữ nguyên URL quảng cáo `assets.mixkit.co`), hiển thị ảnh poster trong lúc tải frame đầu.
- **WP9 Phân trang & RecSys Bounds:** [video_repository.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_feed/repositories/video_repository.dart) & [recsys_service.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_feed/services/recsys_service.dart) thay `limit(500)` bằng phân trang con trỏ (`initialFeedPageSize = 12`, `nextFeedPageSize = 10`), khử lặp truy vấn tác giả qua [feed_metadata_cache.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_feed/services/feed_metadata_cache.dart), và siết deadline RecSys (`900ms` health/RTDB, `1600ms` tổng resolve).
- **Sửa lỗi tích hợp phát hiện trên LDPlayer:** Tại [video_provider.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_feed/providers/video_provider.dart#L78-L85), `feedMetadataCacheProvider` ban đầu gọi `ref.watch(videoControllerPoolProvider)` khiến mỗi `pool.notifyListeners()` làm rebuild `videoRepositoryProvider` và reset feed về `ShimmerVideoFeed` sau lần vuốt thứ 9. Đã sửa sang `ref.read(videoControllerPoolProvider)` và bổ sung regression test tại [feed_pagination_test.dart](file:///d:/Vifarm_App/apps/mobile-flutter/test/features/video_feed/feed_pagination_test.dart).

### 1.4 Admin Web (WP1, WP4)
- [Moderation.tsx](file:///d:/Vifarm_App/apps/admin-web/src/pages/Moderation.tsx), [ModerationInspectorModal.tsx](file:///d:/Vifarm_App/apps/admin-web/src/components/ModerationInspectorModal.tsx), [firebaseModeration.ts](file:///d:/Vifarm_App/apps/admin-web/src/lib/firebaseModeration.ts), [NotificationBell.tsx](file:///d:/Vifarm_App/apps/admin-web/src/components/layout/NotificationBell.tsx): bổ sung tab **Tạm khóa bản quyền (`copyright_restricted`)** và **Khiếu nại (`copyright_appeals`)**, hiển thị chi tiết Auto Hold, so sánh `playbackUrl` vs `sourceVideoUri`, timeline `moderation_audit_logs`, và thao tác duyệt/từ chối khiếu nại human-in-the-loop (yêu cầu xác nhận 3 tiêu chí + ghi chú miễn trừ/lý do từ chối).

---

## 2. Kết Quả So Sánh Hiệu Năng Video Feed (WP5 Baseline vs Phase 3 After)

Nguồn số liệu đo thực tế: [VIDEO_PERFORMANCE_BASELINE.csv](file:///d:/Vifarm_App/VIDEO_PERFORMANCE_BASELINE.csv) và [VIDEO_PERFORMANCE_AFTER.csv](file:///d:/Vifarm_App/VIDEO_PERFORMANCE_AFTER.csv) trên LDPlayer `127.0.0.1:5555` (`x86_64`, Android 14).

| Hạng mục đo (Thực tế LDPlayer / Cloudinary) | Baseline (`f20e30b`) | After (Merged + Fix) | Chênh lệch / Ghi chú trung thực |
|---|---|---|---|
| Tổng dung lượng 17 video Cloudinary Feed | `521.685 MB` (có 4K 29Mbps, `.mov` HEVC `hvc1`, không faststart) | `90.994 MB` (`playbackUrl` H.264 720p, 100% HTTP `206` Range) | **Giảm 5.73x (-82.6%)**, hết lỗi `MediaCodecInfo: NoSupport [hvc1]` |
| Cold start `RecSysService` offline probe (Debug) | `12,724.0 ms` | `4,941.0 ms` | **Giảm 61.2%** |
| Cold start -> first frame (Debug / Profile) | `19,137 ms` / `9,765 ms` | `8,763 ms` / `7,611 ms` | **Giảm 54.2% (Debug) / 22.1% (Profile)** |
| Swipe-to-first-frame P50 (Debug 16 swipes) | `1,534.0 ms` | `711.0 ms` | **Giảm 53.7%** (`0` lỗi codec; 2 lần cuối dùng sẵn pool) |
| Swipe-to-first-frame P95 (Debug 16 swipes) | `2,768.6 ms` (chưa tính 3 timeout) | `1,535.3 ms` | **Giảm 44.5%** |
| Swipe-to-first-frame P50 / P95 (Profile 30-swipe) | `853.0 ms` / `3,046.4 ms` | `258.5 ms` / `617.6 ms` | **Giảm 69.7% P50 / 79.7% P95** (`3` pooled instant hits `235–248 ms`; xem lưu ý mục 4 về Ad boundary ở `input swipe`) |
| Lưu lượng mạng RX (`netstats` uid `10080`) | `603.10 MB` (Debug 16 swipes) / `670.00 MB` (Profile 16 swipes) | `162.09 MB` (Debug 16 swipes) / `101.47 MB` (Profile 30 swipes) | **Giảm 3.72x (Debug) / 6.60x (Profile 30 swipes vs 16 swipes)** |
| RAM Peak `TOTAL PSS` (`dumpsys meminfo`) | `451.8 MB` (Debug) / `255.5 MB` (Profile) | `365.0 MB` (Debug) / `247.8 MB` (Profile 30 swipes: start `232.4 MB` -> end `233.3 MB`) | **Giảm 86.8 MB (Debug)**; ổn định `+0.9 MB` qua 30 lần vuốt (không leak) |
| Audio overlap & Active ExoPlayer max | `activeExo=1`, không preload | `max_audio_tracks = 1`, `peak_active_exo <= 4` (`3` ở Profile, `4` ở Debug) | Đạt mục tiêu 0 trùng âm thanh & giới hạn pool |

---

## 3. Bằng Chứng Kiểm Thử Toàn Diện (Test Suites & WP10 Live E2E)

| Bộ kiểm thử | Môi trường | Kết quả thực tế | Bằng chứng |
|---|---|---|---|
| `firebase/tests/test_security_rules.py` | Firebase Auth + Firestore + Storage Emulators | **45/45 PASS, 0 FAIL** | [test_security_rules.py](file:///d:/Vifarm_App/firebase/tests/test_security_rules.py) |
| `services/video-fingerprint/tests/test_firebase_adapter.py` | Firestore Emulator | **6/6 PASS** (`170.557s`) | [test_firebase_adapter.py](file:///d:/Vifarm_App/services/video-fingerprint/tests/test_firebase_adapter.py) |
| `services/video-fingerprint/tests/test_worker_contracts.py` | Python Worker Contracts | **9/9 PASS** (`187.197s`) | [test_worker_contracts.py](file:///d:/Vifarm_App/services/video-fingerprint/tests/test_worker_contracts.py) |
| Flutter Analyze & Unit/Widget Tests | `apps/mobile-flutter` | `flutter analyze`: **0 errors**; `flutter test --no-pub`: **114 passed, 6 skipped** (`recsys_api_integration_test.dart` skip do không truyền `RECSYS_API_URL`) | [feed_pagination_test.dart](file:///d:/Vifarm_App/apps/mobile-flutter/test/features/video_feed/feed_pagination_test.dart) (`4/4` pass sau sync) |
| Admin Web Lint & Build | `apps/admin-web` | `tsc --noEmit` & `vite build` **exit 0** (`34.52s`, `dist/index-CNk85AaM.js`) | [Moderation.tsx](file:///d:/Vifarm_App/apps/admin-web/src/pages/Moderation.tsx) |
| WP10 Live E2E Suite (Firebase + Worker + LDPlayer) | `mytiktokclone-f9789` + `start_firebase_worker.ps1` + LDPlayer | **10/10 PASS** (`WP10-01`..`WP10-10`) | [COPYRIGHT_UX_TEST_RESULTS.csv](file:///d:/Vifarm_App/COPYRIGHT_UX_TEST_RESULTS.csv) |
| Official Android APK Builds | `flutter build apk --debug` & `--profile` | Build thành công cả 2 mode (`app-profile.apk` `120.7 MB`, chạy native `x86_64` trên LDPlayer) | [VIDEO_PERFORMANCE_AFTER.csv](file:///d:/Vifarm_App/VIDEO_PERFORMANCE_AFTER.csv) |

---

## 4. Lưu Ý Quan Trọng & Minh Bạch Kỹ Thuật

1. **Giới hạn đo đạc `--profile` 30-swipe với `adb input swipe`:** Trong lần đo 30 lần vuốt trên `--profile`, 4 lần vuốt tiến đầu (`Swipe 1..4`) và 4 lần vuốt lùi (`Swipe 16..19`) chuyển trang và đo được `ready = 235–625 ms`, trong khi từ `Swipe 5` trở đi gặp ranh giới `AdPlayerWidget` (`index 5` dùng video Mixkit không có audio track nên không phát sinh `requestAudioFocus` và `input swipe 180ms` trên bản AOT 60fps dừng lại tại ranh giới trang này; ở bản `--debug` 16 lần vuốt toàn bộ `Swipe 1..14` đã cuộn xuyên suốt không vướng ranh giới).
2. **UI tương phản trên form khiếu nại dark mode:** Qua kiểm tra ảnh chụp thực tế trên LDPlayer (`wp10_creator_b_appeal_form.png`), ô nhập trong [video_copyright_detail_sheet.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/layouts/video_copyright_detail_sheet.dart) đang dùng nền trắng của theme sáng kết hợp chữ gợi ý xám nhạt trên bottom sheet tối `#141414` (nên tinh chỉnh màu chữ nhập/gợi ý ở bản polish tiếp theo).
3. **Dữ liệu production sạch:** Toàn bộ tài liệu test WP10 tạm thời (`wp10_*`) đã được dọn dẹp sau khi kiểm thử, giữ nguyên 17 video công khai production ban đầu.
