# Checklist Phát Hành Demo (`DEMO_RELEASE_CHECKLIST.md`)

> Trạng thái kiểm tra cuối cùng trước buổi demo **06/12/2026** trên nhánh `feat/vf-ai-004`.

- [x] **WP1 — Bộ video đồng nhất `DEMO_LIVE/` & Runbook đồng bộ**
  - [x] Tạo đủ 6 video tại [`DEMO_LIVE/`](file:///D:/Vifarm_App/DEMO_LIVE): `A_original.mp4`, `B_exact_copy.mp4`, `B_watermark.mp4`, `B_reencode.mp4`, `B_mirror_crop.mp4` đều sinh trực tiếp từ `156720340.mp4`, cùng `C_unrelated.mp4` (`160504057.mp4`).
  - [x] Xác minh `A_original` và `C_unrelated` đạt `0` ứng viên với `100` nguồn Gallery; tất cả `B_*` bắt khớp `A_original`.
  - [x] Ghi [`DEMO_LIVE_MANIFEST.json`](file:///D:/Vifarm_App/DEMO_LIVE_MANIFEST.json), [`DEMO_LIVE/CHECKSUMS.sha256`](file:///D:/Vifarm_App/DEMO_LIVE/CHECKSUMS.sha256), [`DEMO_LIVE/LICENSES.md`](file:///D:/Vifarm_App/DEMO_LIVE/LICENSES.md).
- [x] **WP2 — Làm sạch runtime & Reset xác định**
  - [x] Thêm lệnh `reset-demo` ([`store.py`](file:///D:/Vifarm_App/services/video-fingerprint/store.py), [`video_fingerprint_worker.py`](file:///D:/Vifarm_App/services/video-fingerprint/video_fingerprint_worker.py)) xóa sạch dữ liệu thử nghiệm cũ, giữ nguyên `100/100` `gallery_index` + `5` `test_users`.
  - [x] Sao lưu DB sạch tại `services/video-fingerprint/runtime_clean_backup/coordinator.db` (`SHA-256: DC4E6BDF0F06E2B3333DE18B767729BE798BFECD3507162F6EDC8B9F3E322491`).
- [x] **WP3 — Làm cứng [`scripts/start_demo_local.ps1`](file:///D:/Vifarm_App/scripts/start_demo_local.ps1)**
  - [x] Khóa bind mặc định `127.0.0.1` (`-AllowUnsafeLanBind` bắt buộc nếu mở LAN).
  - [x] Kiểm tra quyền sở hữu `PID + CreationDate + CommandLine` trước khi dừng process (không kill mù theo port).
  - [x] Xác minh `worker_status.json` (`modelVerified=True`, PID thật) + `admin_web` `dist` freshness marker + `adb reverse` + không cần Python cho `stop`/`status`.
  - [x] Kiểm thử vòng đời `doctor -> reset -> start -> status -> stop -> start -> status -> stop` pass.
- [x] **WP4 — Kiểm thử độc lập & Độ bền/An toàn dữ liệu**
  - [x] Contract Tests: `9/9 PASS` (`tests/test_worker_contracts.py`).
  - [x] Backend E2E: `17/17 PASS` (`E2E_TEST_RESULTS.csv`).
  - [x] Resilience & Security QA: `8/8 PASS` (`qa_wp4_resilience_results.json`) + `2` Flutter resilience/session tests mới + `1` `VideoFeedScreen` empty-layout regression test mới.
  - [x] Flutter Analyze: `0 errors` (`164` info/warning có sẵn trên Flutter 3.50); Flutter Test: `82 PASS / 0 FAIL / 6 SKIP (RecSys)`.
  - [x] Admin Web `npm run lint` + `npm run build`: `PASS`.
  - [x] Android Debug APK build: `PASS` (`SHA-256: 32D3A05C256727EE0F92253A9FFDB2F0639E69EEFC74A5F117E250800BDF0992`).
- [x] **WP5 — Diễn tập trực tiếp trên Emulator & Chrome Admin Web thật**
  - [x] Creator A đăng `A_original.mp4` (bật bảo vệ) → pending ẩn khỏi Feed (`vid_1796411042960_7c41`).
  - [x] Admin duyệt & kích hoạt bảo vệ động (`Kho bảo vệ động (1)`) → Feed phát live `A_original`.
  - [x] Creator B đăng `B_exact_copy.mp4` (`vid_1796411833592_2572`, `exact=1.0`, `phash=1.0`, `dinov2=1.0`) và `B_watermark.mp4` (`vid_1796411978648_7337`, `dinov2=0.9541`, `phash=0.9320`) đều bắt trúng nguồn động `vid_1796411042960_7c41`.
  - [x] Admin mở modal đối chiếu 2 bên & từ chối cả 2 bản sao; Creator B thấy rõ lý do trên App.
  - [x] `C_unrelated.mp4` (`vid_1796412094134_aefa`) sạch `0` ứng viên.
  - [x] Admin thu hồi bảo vệ trên `vid_1796411042960_7c41` (`Đã thu hồi`, `Kho bảo vệ động (0)`).
- [x] **WP6 — Kiểm chứng hoạt động Offline (Không cần Internet)**
  - [x] Xác nhận `Coordinator`, `Worker`, `Admin Web` và `Home Feed` trên emulator chạy bình thường khi không có Internet (`ping 8.8.8.8` thất bại); ghi nhận rõ lưu ý tuyến `10.0.2.2` vs `127.0.0.1` (`adb reverse`) khi tắt cả NIC ảo của emulator.
- [x] **WP7 — Bộ Dự phòng (Fallback Kit)**
  - [x] `app-debug.apk` + checksum, `apps/admin-web/dist/`, `DEMO_LIVE/`, `runtime_clean_backup/coordinator.db`, video quay dự phòng `evidence/demo_rehearsal_backup.mp4` (`51.88 MB`), toàn bộ ảnh chụp `evidence/*.png` và log sạch `logs/*.log` (không lộ secret).
- [x] **WP8 — Đóng gói & Đóng băng Demo Release Candidate**
  - [x] Không commit ZIP, trọng số DINOv2, token/credentials, DB runtime hay raw MP4.
  - [x] Commit sạch trên `feat/vf-ai-004` và gắn tag `vifarm-copyright-demo-v1.0`.
