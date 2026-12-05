# Báo Cáo Nghiệm Thu Cuối Cùng `VF-AI-005` — Final QA, Demo Hardening & Release Candidate

- **Dự án:** ViFarm (`https://github.com/2212426-create/Vifarm_App`)
- **Nhánh phát triển:** `feat/vf-ai-004` (commit nền trước `VF-AI-005`: `adb4c181807cd404bf20d4aa19a2fd9932ce2244`; tag đóng băng: `vifarm-copyright-demo-v1.0`)
- **Thời điểm nghiệm thu:** `2026-12-05T02:31:00+07:00` (trước demo `06/12/2026`)
- **Phạm vi:** Local Demo Mode (`HTTP Coordinator + SQLite WAL + SHA-256 + pHash + DINOv2 + Admin Web + Flutter Android`) — **không triển khai Firebase/Cloud Production trước demo**
- **Kết luận phát hành:** **`DEMO_RELEASE_READY`**

---

## 1. Xác Minh Baseline & Môi Trường Thực Tế

- **Thuật toán khóa nguyên baseline:** Hybrid Union 3 nhánh độc lập (`SHA-256` exact `1.0`, `phash-dct63-v2` ngưỡng `0.6825396825396827`, `DINOv2 ViT-S/14` revision `7764ea0f912e53c92e82eb78a2a1631e92725fc8` ngưỡng `0.7462902665138245`, `1 FPS`, coverage `>= 80%`, tối thiểu `3` frame). Không sử dụng `pHash` làm hard gate trước `DINOv2`, không tự động duyệt/từ chối hay kết luận bản quyền.
- **Trọng số DINOv2 thực tế:** xác minh SHA-256 khớp `b938bf1bc15cd2ec0feacfe3a1bb553fe8ea9ca46a7e1d8d00217f29aef60cd9`.
- **Kho mẫu chuẩn hóa:** `100/100` nguồn Gallery trong SQLite (`vf-gallery-v1.0-521bfa20896f`) + `5` tài khoản demo (`admin_demo`, `mod_demo`, `creator_a`, `creator_b`, `viewer_demo`) + kho động `vf-protected-dynamic-v1`.
- **Môi trường kiểm thử trên máy trạm:** Windows (`D:\ViFarm-Research\VF-AI-001\.venv\Scripts\python.exe`), Flutter `3.50.1`, Node/Vite `6.4.2`, Android Emulator `Medium_Phone_API_37.0` (`1080x2400`, `emulator-5554`), Chrome (`http://127.0.0.1:3000`). Dung lượng trống ổ `D:`: `62.38 GB`.

---

## 2. Kết Quả Kiểm Thử Độc Lập Sau Mọi Chỉnh Sửa Cuối (`WP4` / `WP8`)

Bảng chi tiết từng case được lưu đầy đủ tại [`FINAL_QA_RESULTS.csv`](file:///D:/Vifarm_App/FINAL_QA_RESULTS.csv).

| Hạng mục kiểm thử | Lệnh / Nguồn thực thi | PASS | FAIL | SKIP / NOT RUN | Ghi chú xác thực |
|---|---|---:|---:|---:|---|
| Backend Contract Tests | `python -m unittest tests/test_worker_contracts.py -v` ([`test_worker_contracts.py`](file:///D:/Vifarm_App/services/video-fingerprint/tests/test_worker_contracts.py)) | **9** | 0 | 0 | Chạy sau sửa cuối (`96.241s`), bao gồm idempotency, lease reclaim, tamper DINOv2 weights, role guards, dynamic protect + revoke |
| Backend E2E Tests | `python run_e2e_wp6.py` ([`E2E_TEST_RESULTS.csv`](file:///D:/Vifarm_App/E2E_TEST_RESULTS.csv)) | **17** | 0 | 0 | Chạy đủ 7 ca Demo Kit + WP3 dynamic flow + concurrent + retry + >60s + corrupt + auth isolation (`401`/`403`) |
| WP4 Resilience & Security | `python run_qa_wp4.py` ([`qa_wp4_resilience_results.json`](file:///D:/Vifarm_App/services/video-fingerprint/qa_wp4_resilience_results.json)) | **8** | 0 | 0 | Worker tắt trước/giữa job, Coordinator restart persistence, Worker reload dynamic index, revoke invalidate cache, model corrupt block approve `400`, kiểm tra tĩnh không còn mock/auto-approve |
| Flutter Analyze | `flutter analyze --no-pub --no-fatal-infos --no-fatal-warnings lib test` | **PASS** | 0 | 0 | **0 errors** (có `164` info/warning có sẵn của Flutter 3.50 / code cũ không thuộc phạm vi thay đổi) |
| Flutter Unit & Widget Tests | `flutter test --no-pub` (`apps/mobile-flutter/test/`) | **82** | 0 | **6** | Bao gồm **2** resilience/session test mới ([`copyright_coordinator_integration_test.dart`](file:///D:/Vifarm_App/apps/mobile-flutter/test/features/video_upload/copyright_coordinator_integration_test.dart)) + **1** layout test mới ([`video_feed_empty_layout_test.dart`](file:///D:/Vifarm_App/apps/mobile-flutter/test/features/video_feed/video_feed_empty_layout_test.dart)). `6` test `recsys_api_integration_test.dart` SKIP có chủ đích (cần `--dart-define=RECSYS_API_URL`, ngoài phạm vi demo) |
| Admin Web Lint & Build | `npm run lint` (`tsc --noEmit`) & `npm run build` (`vite build`) | **PASS** | 0 | 0 | Build thành công trong `22.82s` (`dist/assets/index-BQxvTvic.js`) |
| Android Debug APK Build | `flutter build apk --debug --no-pub --dart-define=LOCAL_DEMO_MODE=true --dart-define=COPYRIGHT_API_URL=http://10.0.2.2:8010` | **PASS** | 0 | 0 | APK build `94.0s`, `SHA-256: 32D3A05C256727EE0F92253A9FFDB2F0639E69EEFC74A5F117E250800BDF0992` |
| Startup Script Lifecycle | [`scripts/start_demo_local.ps1`](file:///D:/Vifarm_App/scripts/start_demo_local.ps1) | **PASS** | 0 | 0 | `doctor`, `reset`, `start -> status -> stop -> start -> status -> stop`, khóa bind `0.0.0.0` mặc định, `stop`/`status` không phụ thuộc Python, chống kill nhầm PID tái sử dụng |
| Live Rehearsal Emulator + Chrome (`WP5`) | Flutter App thật + Chrome `http://127.0.0.1:3000` | **7/7 bước** | 0 | 0 | Ghi nhận đầy đủ Video ID, Job ID, điểm thực tế, ảnh chụp & video quay diễn tập |
| Offline Readiness (`WP6`) | Ngắt mạng (`ping 8.8.8.8` lỗi) trên Local Demo Stack + Emulator | **PASS** | 0 | 0 | Cụm `Coordinator/Worker/AdminWeb` và `Home Feed` chạy 100% không cần Internet; ghi nhận lưu ý route `10.0.2.2` vs `127.0.0.1` (`adb reverse`) khi tắt hết NIC ảo trong emulator |

---

## 3. Lỗi Đã Phát Hiện & Khắc Phục Trong `VF-AI-005`

1. **Sửa lỗi P0 lệch nguồn video trong [`DEMO_RUNBOOK.md`](file:///D:/Vifarm_App/DEMO_RUNBOOK.md) (`WP1`):**
   - Trước đó kịch bản dùng `156720340` làm video A nhưng lại dùng biến thể của `191943030` làm video B.
   - Đã tạo bộ thống nhất [`DEMO_LIVE/`](file:///D:/Vifarm_App/DEMO_LIVE) nơi toàn bộ `B_exact_copy`, `B_watermark`, `B_reencode`, `B_mirror_crop` đều xuất phát trực tiếp từ `A_original.mp4` (`156720340.mp4`), đo thực nghiệm `0` ứng viên trên `A_original` và `C_unrelated` trong 100 Gallery, còn cả 4 biến thể `B_*` đều bắt khớp `A_original`.
2. **Dọn dữ liệu tồn dư & chuẩn hóa lệnh Reset an toàn (`WP2`):**
   - Phát hiện `11` bản ghi/job thử nghiệm cũ tồn đọng trong `services/video-fingerprint/runtime/`. Đã thêm `CoordinatorStore.reset_demo_state()` ([`store.py`](file:///D:/Vifarm_App/services/video-fingerprint/store.py)) và subcommand `reset-demo` ([`video_fingerprint_worker.py`](file:///D:/Vifarm_App/services/video-fingerprint/video_fingerprint_worker.py)), tạo bản sao dự phòng sạch tại `runtime_clean_backup/coordinator.db`.
3. **Làm cứng [`scripts/start_demo_local.ps1`](file:///D:/Vifarm_App/scripts/start_demo_local.ps1) & `worker_status.json` (`WP3`):**
   - Loại bỏ hoàn toàn logic kill theo port mù; lưu & xác minh `PID + CreationDate + CommandLine`; xử lý wrapper `uv` trampoline trên Windows qua `worker_status.json` ([`worker.py`](file:///D:/Vifarm_App/services/video-fingerprint/worker.py)) và `Get-ListenerPid`; gỡ phụ thuộc Python khỏi `-Action stop`/`status`; khóa bind `127.0.0.1` mặc định trừ khi truyền `-AllowUnsafeLanBind`; thêm `-Action doctor`, `-Action reset`, kiểm tra dung lượng đĩa, SHA-256 trọng số DINOv2 và freshness của `admin-web/dist`.
4. **Sửa lỗi bố cục Feed trống & thêm Pull-to-Refresh trong [`video_feed_screen.dart`](file:///D:/Vifarm_App/apps/mobile-flutter/lib/features/video_feed/layouts/video_feed_screen.dart) (`WP5`):**
   - Khi diễn tập trực tiếp trên APK thực tế phát hiện thông báo *"Chưa có video công khai đã được kiểm duyệt."* và biểu tượng `Stack` bị lệch lên góc trên `(0, 0)` chồng vào thanh trạng thái/header (`Follow | Lâm Đồng | Dành cho bạn`), đồng thời màn hình trống không kéo vuốt xuống để làm mới được.
   - Đã sửa `Stack(fit: StackFit.expand)` kết hợp `Positioned(top: 0, left: 0, right: 0)` cho Header và bọc `RefreshIndicator` + `LayoutBuilder` + `SingleChildScrollView(AlwaysScrollableScrollPhysics)` cho nhánh `items.isEmpty`, đồng thời viết test hồi quy [`video_feed_empty_layout_test.dart`](file:///D:/Vifarm_App/apps/mobile-flutter/test/features/video_feed/video_feed_empty_layout_test.dart) (`PASS`).
5. **Khắc phục xung đột thứ tự `Android Photo Picker` & đường dẫn `screenrecord` khi diễn tập (`WP5`):**
   - `adb push` giữ `mtime` gốc làm file render mới nhảy trước `A_original`, và `screenrecord` vào `/sdcard/` khiến MediaStore đưa nhầm video quay 179s vào ô đầu Photo Picker. Đã chuẩn hóa hướng dẫn đẩy file kèm `touch -t` tuần tự và quay màn hình vào `/data/local/tmp/` trong [`DEMO_RUNBOOK_FINAL.md`](file:///D:/Vifarm_App/DEMO_RUNBOOK_FINAL.md).

---

## 4. Kết Quả Diễn Tập Trực Tiếp (`WP5`) Trên App & Admin Web Thật

| Bước | Hành động & Tài khoản | Video ID / Job ID thực tế | Kết quả đo & Khẳng định | Bằng chứng |
|---|---|---|---|---|
| 1–4 | **Creator A** (`creator_a`) tải `A_original.mp4` (`Protect = ON`) | Video: `vid_1796411042960_7c41`<br>Job: `f9e50c4fd0e38713330de6f59c16fe8d2cb02ab064f12066e0a6a0f24e55b2fb` | `no_match_above_threshold` (`0` ứng viên, `10.29s`), `pending_review`, `pending_approval`, **ẩn khỏi Feed công khai** | [`wp5_02_a_outcome_dialog.png`](file:///D:/Vifarm_App/evidence/wp5_02_a_outcome_dialog.png), [`wp5_03_creator_a_my_videos.png`](file:///D:/Vifarm_App/evidence/wp5_03_creator_a_my_videos.png) |
| 5–6 | **Admin Web** (`admin_demo`) duyệt + cấp bảo vệ → **Home Feed** phát | `vid_1796411042960_7c41` trong `vf-protected-dynamic-v1` (`21f · 20.1s`, `SHA-256: bd498c19...`) | `Kho bảo vệ động (1)` active; Home Feed phát trực tiếp `@Nông dân A (@nongsach_a)` | [`wp5_admin_2_dynamic_a_active.png`](file:///D:/Vifarm_App/evidence/wp5_admin_2_dynamic_a_active.png), [`wp5_04_feed_playing_a.png`](file:///D:/Vifarm_App/evidence/wp5_04_feed_playing_a.png) |
| 7–8 | **Creator B** (`creator_b`) tải `B_exact_copy.mp4` | Video: `vid_1796411833592_2572`<br>Job: `ccdf13f98af77b034a86f5b4920a52cbfc23f2e63deef50b3db43e3b7268311c` | Khớp đúng nguồn động `vid_1796411042960_7c41`: `matchedBy=['exact','dinov2','phash']`, `exact=1.0`, `phash=1.0`, `dinov2=1.0` (`14.19s`) | [`wp5_06_b_exact_outcome.png`](file:///D:/Vifarm_App/evidence/wp5_06_b_exact_outcome.png) |
| 9–10 | **Creator B** tải `B_watermark.mp4` (`REUP STUDIO`) | Video: `vid_1796411978648_7337`<br>Job: `fa5c4cdad65c6e39d1d4e281b017fefa97f0f0a8ecc84ce90e39e4f36c50a610` | Khớp đúng nguồn động `vid_1796411042960_7c41`: `matchedBy=['dinov2','phash']`, `exact=0.0`, `phash=0.931973`, `dinov2=0.954141` (`11.76s`) | [`wp5_08_b_watermark_outcome.png`](file:///D:/Vifarm_App/evidence/wp5_08_b_watermark_outcome.png) |
| 11 | **Admin Web** mở đối chiếu 2 bên & từ chối cả 2 video của Creator B | `vid_1796411833592_2572` & `vid_1796411978648_7337` | Hai video (`0:20`) phát song song cùng đoạn khớp `100% (21f)`; từ chối thành công → App hiện badge đỏ + lý do rõ | [`wp5_admin_4_side_by_side_compare.png`](file:///D:/Vifarm_App/evidence/wp5_admin_4_side_by_side_compare.png), [`wp5_11_creator_b_my_videos_all.png`](file:///D:/Vifarm_App/evidence/wp5_11_creator_b_my_videos_all.png) |
| 12–13 | **Creator B** tải ca sạch `C_unrelated.mp4` | Video: `vid_1796412094134_aefa`<br>Job: `39ad8236b4deb2dcae10f7b43f038dd7dfdc2acb32e436bc1dd05a61101fe69c` | `no_match_above_threshold` (`0` ứng viên, `3.11s`), nằm hàng đợi kiểm duyệt | [`wp5_10_c_unrelated_outcome.png`](file:///D:/Vifarm_App/evidence/wp5_10_c_unrelated_outcome.png) |
| 14 | **Admin Web** thu hồi bảo vệ trên `vid_1796411042960_7c41` | `vid_1796411042960_7c41` | Chuyển `Đã thu hồi`, `Kho bảo vệ động (0)` | [`wp5_admin_6_revoked_a.png`](file:///D:/Vifarm_App/evidence/wp5_admin_6_revoked_a.png) |

---

## 5. Vấn Đề Còn Tồn Tại & Bộ Dự Phòng (`WP6` / `WP7`)

- **Giới hạn & tồn tại đã biết:** tổng hợp chi tiết tại [`KNOWN_LIMITATIONS_FINAL.md`](file:///D:/Vifarm_App/KNOWN_LIMITATIONS_FINAL.md) (short insert `<= 3s`, hard negative cần người kiểm duyệt, chưa có audio fingerprint, quy tắc Firebase production trong `firebase/firestore.rules` + thiếu `storage.rules` giữ nguyên chưa đụng trước demo, lưu ý route `10.0.2.2` vs `127.0.0.1` khi ngắt hết adapter trong Emulator).
- **Backlog chuyển tiếp Production:** chi tiết tại [`PRODUCTION_BACKLOG.md`](file:///D:/Vifarm_App/PRODUCTION_BACKLOG.md).
- **Bộ dự phòng (`Fallback Kit`):**
  - APK kiểm thử xong: `apps/mobile-flutter/build/app/outputs/flutter-apk/app-debug.apk` (`SHA-256: 32D3A05C256727EE0F92253A9FFDB2F0639E69EEFC74A5F117E250800BDF0992`).
  - Admin Web build sẵn: `apps/admin-web/dist/`.
  - Bộ video chuẩn [`DEMO_LIVE/`](file:///D:/Vifarm_App/DEMO_LIVE) + bản DB sạch `services/video-fingerprint/runtime_clean_backup/coordinator.db` (`SHA-256: DC4E6BDF0F06E2B3333DE18B767729BE798BFECD3507162F6EDC8B9F3E322491`).
  - Video ghi hình buổi chạy diễn tập (*được gắn nhãn rõ là bản ghi diễn tập dự phòng, không thay thế demo trực tiếp*): `evidence/demo_rehearsal_backup.mp4` (`51,881,158 bytes`, `SHA-256: DEBF92C1F4E10CFC23E6D215EE9FCF49D6023E2FEAB0E87370FE8F13C489DF79`) cùng 21 ảnh chụp từng bước tại `evidence/` và log sạch tại `logs/` (`LOG_SECRET_SCAN: CLEAN`, không lộ token/mật khẩu).

---

## 6. Lệnh Khởi Chạy / Reset Trước Giờ G (06/12/2026)

```powershell
# 1. Reset sạch & kiểm tra sức khỏe môi trường
powershell -ExecutionPolicy Bypass -File D:\Vifarm_App\scripts\start_demo_local.ps1 -Action reset
powershell -ExecutionPolicy Bypass -File D:\Vifarm_App\scripts\start_demo_local.ps1 -Action doctor

# 2. Khởi chạy Coordinator + Worker + Admin Web
powershell -ExecutionPolicy Bypass -File D:\Vifarm_App\scripts\start_demo_local.ps1 -Action start

# 3. Kiểm tra hoặc tắt an toàn sau demo
powershell -ExecutionPolicy Bypass -File D:\Vifarm_App\scripts\start_demo_local.ps1 -Action status
powershell -ExecutionPolicy Bypass -File D:\Vifarm_App\scripts\start_demo_local.ps1 -Action stop
```

Xem chi tiết kịch bản trình diễn từng bước tại [`DEMO_RUNBOOK_FINAL.md`](file:///D:/Vifarm_App/DEMO_RUNBOOK_FINAL.md) và checklist tại [`DEMO_RELEASE_CHECKLIST.md`](file:///D:/Vifarm_App/DEMO_RELEASE_CHECKLIST.md).
