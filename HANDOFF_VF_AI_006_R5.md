# Tài Liệu Bàn Giao Công Việc — TASK VF-AI-006-R5

- **Thời điểm bàn giao:** `2026-12-05T11:37:30+07:00`
- **Lý do bàn giao:** Chuẩn bị trước khi model chính `gemini-4-hydrogen-high` cạn quota (còn ~16%, reset lúc `2026-12-05T07:34:19Z` / `14:34:19 +07:00`).
- **Repository & Nhánh làm việc:** `d:\Vifarm_App` — nhánh `feat/copyright-firebase-integration` (PR mở sẵn vào `master`: https://github.com/2212426-create/Vifarm_App/pull/26).
- **Firebase Project:** `mytiktokclone-f9789` (Spark plan, `billingEnabled: false`).

---

## 1. Trạng Thái Hiện Tại (Đã Hoàn Thành & Đã Commit Local)

Baseline **VF-AI-006-R1** (`f20e30b`) đã được push lên `origin/feat/copyright-firebase-integration`. Trên máy local (`feat/copyright-firebase-integration`), Swarm đã hoàn tất triển khai **WP1–WP9** và ghép 5 commit sạch (chưa push lên GitHub):

| Commit | Nhánh / Nguồn | Nội dung đã tích hợp vào `d:\Vifarm_App` | Trạng thái kiểm thử đã ghi nhận |
|---|---|---|---|
| `f20e30b` | `feat/copyright-firebase-integration` | VF-AI-006-R1 (đã push `origin` + PR #26) | Đã nghiệm thu & push |
| `257eb85` | `backend-worker` (`#25`) | **WP1 Auto Hold** (`evaluate_auto_hold`: chỉ `copyright_restricted` khi SHA-256 exact match với `protected_sources` hợp lệ & không miễn trừ; không xóa file/doc/tài khoản; pHash/DINOv2 giữ `pending_review`), **WP3/WP4** rules & indexes (`copyright_appeals`, `moderation_audit_logs`, thay thế `assetVersion + 1`), **WP7** Cloudinary non-destructive URLs (`playbackUrl`, `thumbnailUrl`, giữ nguyên `sourceVideoUri`) | `test_worker_contracts.py`: 9/9 PASS; `test_firebase_adapter.py`: 6/6 PASS; `test_security_rules.py`: **45/45 PASS** ([FIREBASE_SECURITY_RESULTS.csv](file:///d:/Vifarm_App/FIREBASE_SECURITY_RESULTS.csv)) |
| `57b08ef` | `admin-web` (`#15`) | Tab **Tạm khóa bản quyền (`copyright_restricted`)** & **Khiếu nại (`copyright_appeals`)**, drawer xem lý do/bằng chứng/audit logs, duyệt khiếu nại (bắt buộc xác nhận 3 tiêu chí kiểm duyệt) / từ chối có lý do, giữ tương thích `?demo=1` | `npm run lint` (`tsc --noEmit`) & `npm run build` exit 0 |
| `4f9fc85` | `flutter-feed-perf` (`#18`) | **WP6** `VideoControllerPool` giới hạn bộ nhớ/audio (tối đa 4 controller, hủy preload khi vuốt nhanh, `feedDataSaverProvider`, thu hồi cache khi mất quyền công khai), **WP7** đọc/chuyển đổi an toàn `playbackUrl`/`thumbnailUrl` Cloudinary (tránh 4K HEVC/no-faststart ở 17 video cũ), **WP9** phân trang cursor `startAfterDocument`, `FeedMetadataCache`, giới hạn timeout `RecSysService` | `flutter analyze`: 0 errors; `flutter test --no-pub`: **103 passed, 6 skipped** |
| `540126d` | `flutter-upload` (`#20`) | **WP2** đơn giản hóa UI upload đúng 6 trạng thái phi kỹ thuật theo byte thật, cho phép quay lại Feed sau khi ghi `analysis_requests`, lưu nháp `SharedPreferences`, **WP8** streaming upload `http.MultipartFile` (`readAsBytes` bị loại bỏ, pre-compression giữ OFF mặc định), **WP4** 7 trạng thái chủ video & `VideoCopyrightDetailSheet` (gửi khiếu nại `copyright_appeals`, bằng chứng, thay thế video tăng `assetVersion`) | `flutter analyze`: 0 errors; `flutter test --no-pub`: **96 passed, 6 skipped** |
| `3b42db0` | `verifier` (`#29`) | Sửa bug tích hợp phát hiện trên LDPlayer: đổi `ref.watch(videoControllerPoolProvider)` -> `ref.read(...)` trong `feedMetadataCacheProvider` (`video_provider.dart:79`) để `pool.notifyListeners()` không reset Feed về `ShimmerVideoFeed` sau swipe 9 | Đã verify hợp nhất toàn cục: `flutter analyze` 0 errors, `flutter test --no-pub` **114 passed, 6 skipped**, `firestore.rules` + `firestore.indexes.json` đã deploy lên `mytiktokclone-f9789` |

---

## 2. Dữ Liệu Baseline & Số Liệu Sau Tối Ưu Đã Đo Trên LDPlayer (`127.0.0.1:5555`)

1. **WP5 Baseline (`f20e30b`) — đã ghi ra [VIDEO_PERFORMANCE_BASELINE.csv](file:///d:/Vifarm_App/VIDEO_PERFORMANCE_BASELINE.csv) (87 dòng):**
   - **Debug APK (`203.5 MB`, 16 swipes):** Cold start first frame `19,137 ms`; RecSys offline probe `12,724 ms`; First frame success `13/16` (`1` timeout, `1` `MediaCodecVideoRenderer` error/HEVC `NoSupport`); Swipe-to-first-frame P50 `1,534.0 ms` / P95 `2,768.6 ms`; Network RX `603.10 MB`; Peak PSS `451.8 MB`; Active ExoPlayer `1`.
   - **Profile APK (`97.8 MB`, 16 swipes):** Cold start `TotalTime` `4,141 ms`, first frame `9,765 ms`, RecSys offline probe `5,774 ms`; First frame success `15/16`; Swipe-to-first-frame P50 `853.0 ms` / P95 `3,046.4 ms`; Network RX `669.996 MB`; Peak PSS `255.5 MB`; Active ExoPlayer `1`.
   - **Media root cause:** 17 video Cloudinary cũ tổng `~537.4 MB` thô (`4K H.264 18-30 Mbps`, `moov` sau `mdat`, 1 video `4K HEVC .mov` lỗi `NoSupport`). Chuyển sang WP7 `playbackUrl` giảm payload 17 video từ `521.685 MB` xuống `90.994 MB` (`5.73x`, đều hỗ trợ HTTP 206).
2. **Đo lại Debug APK sau sửa (`3b42db0`, `#32`, 16 swipes):**
   - Cold start first frame: `19.1s -> 8.8s` | RecSys probe: `12.7s -> 4.9s`
   - Swipe-to-first-frame: P50 `711.0 ms` / P95 `1,535.3 ms` (`0` lỗi codec)
   - Network RX: `603.10 MB -> 162.085 MB` (`3.72x` nhẹ hơn)
   - Peak PSS: `451.8 MB -> 365.0 MB` | `peak_active_exo = 4`.

---

## 3. Việc Đang Chạy Dở & Cần Làm Tiếp Ở Phiên Sau

Khi mở phiên mới (hoặc nếu `verifier` chưa kịp chốt trước khi quota cạn):

1. **Kiểm tra Swarm hiện tại & thành viên `verifier` (`6c1bd380-e30c-419b-be66-405163655363`):**
   - Tại thời điểm bàn giao, `verifier` đang `working` chạy tiếp Phase 3: build `--profile` APK, đo post-optimization `--profile` + stress test 30 video liên tục, kiểm thử sống WP10 (`WP10-02..08` + 2 tài khoản cùng máy + Worker offline + URL restriction), và viết các file bàn giao.
   - Kiểm tra xem [VIDEO_PERFORMANCE_AFTER.csv](file:///d:/Vifarm_App/VIDEO_PERFORMANCE_AFTER.csv), [COPYRIGHT_UX_TEST_RESULTS.csv](file:///d:/Vifarm_App/COPYRIGHT_UX_TEST_RESULTS.csv), [COPYRIGHT_APPEAL_FLOW.md](file:///d:/Vifarm_App/COPYRIGHT_APPEAL_FLOW.md) và [VF_AI_006_R5_REPORT.md](file:///d:/Vifarm_App/VF_AI_006_R5_REPORT.md) đã được `verifier` tạo xong chưa.
2. **Đồng bộ test hồi quy từ `flutter-feed-perf` (`#30`):**
   - Commit `e73ea4c28c42646991708067d61fa5111fb6ed16` trên worktree `swarm-flutter-feed-perf-30325b78` có thêm unit test hồi quy trong `apps/mobile-flutter/test/features/video_feed/feed_pagination_test.dart` cho lỗi #29. Hãy lấy/cherry-pick phần test đó vào `d:\Vifarm_App` (không để đụng `video_provider.dart` vốn đã sửa ở `3b42db0`).
3. **Chạy lại kiểm chứng cuối sau khi mọi file bàn giao hoàn chỉnh:**
   - Python tests: `test_worker_contracts.py` (`9/9`), `test_firebase_adapter.py` (`6/6`), `test_security_rules.py` (`45/45`).
   - Flutter: `flutter analyze --no-pub --no-fatal-infos --no-fatal-warnings lib test` & `flutter test --no-pub` (cũng kiểm tra build APK chính thức `--profile` & `--debug`).
   - Admin Web: `cd d:\Vifarm_App\apps\admin-web; npm run lint; npm run build`.
   - Kiểm tra Admin Web đang phục vụ (nếu cần xem trực tiếp): `http://127.0.0.1:4173/`.
4. **Dọn dẹp Swarm, Commit deliverables & Push GitHub:**
   - Sau khi kiểm chứng xong, `kill` các worker `share` để giải phóng worktree (chỉ sau khi xác nhận không còn thay đổi chưa merge), giữ nguyên `evidence_*.jpg` / `stage_b_*.jpg` chưa stage và không commit `.env` / weights / MP4 / APK / SQLite DBs.
   - Commit các file CSV/Markdown deliverables của VF-AI-006-R5 lên nhánh `feat/copyright-firebase-integration` và `git push origin feat/copyright-firebase-integration` (PR #26 sẽ tự động cập nhật).

---

## 4. Lưu Ý Ràng Buộc Tuyệt Đối (Cho Agent Tiếp Quản)

- Tuân thủ nghiêm [AGENTS.md](file:///d:/Vifarm_App/AGENTS.md): không bịa số liệu, không mock benchmark; mọi con số trong `VIDEO_PERFORMANCE_AFTER.csv`, `COPYRIGHT_UX_TEST_RESULTS.csv`, `VF_AI_006_R5_REPORT.md` phải đọc trực tiếp từ kết quả chạy thật.
- Giữ nguyên thuật toán & ngưỡng WP7 (`phash=0.6825396825396827`, `dinov2=0.7462902665138245`, `sha256=1.0`, 1 FPS, 80% coverage, min 3 frames, Hybrid Union).
- Không tự động reject theo pHash/DINOv2 đơn lẻ; không coi SHA-256 là bằng chứng quyền sở hữu pháp lý; không nâng cấp Blaze hay phát sinh chi phí Cloudinary/GCP mới.
- Đường dẫn công cụ cục bộ trên máy:
  - Flutter: `D:\Tools\flutter\bin\flutter.bat`
  - Python venv: `D:\ViFarm-Research\VF-AI-001\.venv\Scripts\python.exe`
  - Java 21 (Firebase Emulator): `D:\java21\jdk-21.0.8+9\bin`
  - LDPlayer ADB (`127.0.0.1:5555`): `D:\LDPlayer\LDPlayer14\adb.exe`
